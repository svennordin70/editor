// Vidar Editor

import AppKit
import UniformTypeIdentifiers
import WorkspaceCore

@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
  var workspace: EditorWorkspace?
  var editor: EditorWindowController? {
    windowControllers.compactMap { $0 as? EditorWindowController }.first
  }
  var text = ""
  var recoveryIdentifier = UUID()
  var openedAt = Date()
  var sidebarColor: SidebarDocumentColor = .none
  private static var openDocumentsChangePending = false

  override init() {
    super.init()
    hasUndoManager = true
  }

  override class var autosavesInPlace: Bool {
    false
  }

  override class var readableTypes: [String] {
    [AppConstants.documentType]
  }

  override class var writableTypes: [String] {
    [AppConstants.documentType]
  }

  var usesMarkdownHighlighting: Bool {
    AppConstants.isMarkdownDocumentURL(fileURL)
  }

  var sidebarDisplayName: String {
    fileURL?.lastPathComponent ?? displayName
  }

  // Save As can change the name, sort position and icon without opening
  // another window. Refresh on that change instead of every tab switch.
  override var fileURL: URL? {
    didSet {
      guard oldValue != fileURL else { return }
      // NSDocument can set its URL off the main thread.
      DispatchQueue.main.async { [weak self] in
        guard let self, !self.windowControllers.isEmpty else { return }
        RecoveryManager.shared.scheduleSessionUpdate()
        self.notifyOpenDocumentsChanged()
      }
    }
  }

  override func makeWindowControllers() {
    _ = ensureEditorWindowController()
  }

  @discardableResult
  func ensureEditorWindowController() -> EditorWindowController {
    if let editor { return editor }
    if workspace == nil { workspace = EditorWorkspace() }
    let windowController = EditorWindowController()
    addWindowController(windowController)
    windowController.loadDocumentContents(from: self)
    notifyOpenDocumentsChanged()
    return windowController
  }

  func renameDocument(to proposedName: String, completion: @escaping (Error?) -> Void) {
    guard !ProjectFileActions.shared.isBusy else {
      completion(ProjectFileError.busy)
      return
    }
    let trimmedName = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let validatedName = validatedDocumentName(trimmedName) else {
      completion(
        NSError(
          domain: "MarkdownEditor",
          code: 20,
          userInfo: [NSLocalizedDescriptionKey: "Please enter a valid file name."]
        ))
      return
    }

    guard let currentURL = fileURL else {
      displayName = validatedName
      for controller in windowControllers {
        controller.window?.title = validatedName
      }
      RecoveryManager.shared.scheduleSessionUpdate()
      notifyOpenDocumentsChanged()
      completion(nil)
      return
    }

    var finalName = validatedName
    if URL(fileURLWithPath: finalName).pathExtension.isEmpty,
      !currentURL.pathExtension.isEmpty
    {
      finalName += ".\(currentURL.pathExtension)"
    }

    let destinationURL = currentURL.deletingLastPathComponent().appendingPathComponent(finalName)
    if destinationURL.standardizedFileURL == currentURL.standardizedFileURL {
      completion(nil)
      return
    }

    if FileManager.default.fileExists(atPath: destinationURL.path) {
      completion(
        NSError(
          domain: "MarkdownEditor",
          code: 21,
          userInfo: [
            NSLocalizedDescriptionKey:
              "A file named \"\(finalName)\" already exists in this folder."
          ]
        ))
      return
    }

    move(to: destinationURL) { error in
      if error == nil {
        NSDocumentController.shared.noteNewRecentDocumentURL(destinationURL)
        // A title-bar rename may also affect another project's stored tabs.
        ProjectFileActions.shared.updateWindows(
          after: .moved(from: currentURL, to: destinationURL), originatingIn: self.workspace)
        self.notifyOpenDocumentsChanged()
      }
      completion(error)
    }
  }

  func restore(
    text recoveredText: String?,
    recoveryIdentifier: UUID,
    displayName: String,
    markModified: Bool,
    openedAt: Date?,
    sidebarColor: SidebarDocumentColor
  ) {
    self.recoveryIdentifier = recoveryIdentifier
    self.openedAt = openedAt ?? Date()
    self.sidebarColor = sidebarColor
    if fileURL == nil {
      self.displayName = displayName
    }

    if let recoveredText {
      text = recoveredText
    }

    if markModified {
      updateChangeCount(.changeDone)
    }
  }

  func setSidebarColor(_ color: SidebarDocumentColor) {
    guard sidebarColor != color else {
      return
    }

    sidebarColor = color
    RecoveryManager.shared.scheduleSessionUpdate()
    notifyOpenDocumentsChanged()
  }

  override func data(ofType typeName: String) throws -> Data {
    guard let data = text.data(using: .utf8) else {
      throw NSError(
        domain: NSCocoaErrorDomain,
        code: NSFileWriteInapplicableStringEncodingError,
        userInfo: [NSLocalizedDescriptionKey: "The document could not be encoded as UTF-8."]
      )
    }

    return data
  }

  override func read(from data: Data, ofType typeName: String) throws {
    guard let decodedText = String(data: data, encoding: .utf8) else {
      throw NSError(
        domain: NSCocoaErrorDomain,
        code: NSFileReadInapplicableStringEncodingError,
        userInfo: [NSLocalizedDescriptionKey: "The file is not valid UTF-8 text."]
      )
    }

    text = decodedText
  }

  // write(to:) may receive a temporary safe-save URL. Remember the actual
  // destination only after the full save succeeds.
  override func writeSafely(
    to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType
  ) throws {
    try super.writeSafely(to: url, ofType: typeName, for: operation)
    DispatchQueue.main.async { [weak self] in
      self?.workspace?.settings.saveDirectory = url.deletingLastPathComponent()
      RecoveryManager.shared.scheduleSessionUpdate()
    }
  }

  override func fileNameExtension(
    forType typeName: String,
    saveOperation: NSDocument.SaveOperationType
  ) -> String? {
    if let existingExtension = fileURL?.pathExtension, !existingExtension.isEmpty {
      return existingExtension
    }

    return "txt"
  }

  override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool {
    var contentTypes: [UTType] = [.plainText]
    if let markdownType = UTType(filenameExtension: "md") {
      contentTypes.append(markdownType)
    }
    if let markdownLongType = UTType(filenameExtension: "markdown") {
      contentTypes.append(markdownLongType)
    }
    contentTypes.append(.sourceCode)

    savePanel.allowedContentTypes = contentTypes
    savePanel.allowsOtherFileTypes = true
    savePanel.isExtensionHidden = false

    if fileURL == nil {
      if let directoryURL = workspace?.settings.defaultSaveDirectory {
        savePanel.directoryURL = directoryURL
      }

      var proposedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
      if proposedName.isEmpty || proposedName == "Untitled" {
        proposedName = "Untitled.txt"
      } else if URL(fileURLWithPath: proposedName).pathExtension.isEmpty {
        proposedName += ".txt"
      }
      savePanel.nameFieldStringValue = proposedName
    }

    return true
  }

  func notifyOpenDocumentsChanged() {
    // A batch of opens or color changes needs just one list refresh per
    // window. Observers always read the complete current document list.
    guard !Self.openDocumentsChangePending else {
      return
    }
    Self.openDocumentsChangePending = true
    DispatchQueue.main.async {
      Self.openDocumentsChangePending = false
      NotificationCenter.default.post(
        name: AppConstants.openDocumentsChangedNotification,
        object: nil
      )
    }
  }

  private func validatedDocumentName(_ name: String) -> String? {
    guard !name.isEmpty,
      name != ".",
      name != "..",
      !name.contains("/"),
      !name.contains(":")
    else {
      return nil
    }

    return name
  }
}
