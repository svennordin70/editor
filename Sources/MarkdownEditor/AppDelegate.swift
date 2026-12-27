// Vidar Editor

import AppKit
import UniformTypeIdentifiers
import WorkspaceCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
  let documentController: MarkdownDocumentController
  let recentDocumentsMenu = NSMenu(title: "Open Recent")

  private lazy var preferencesWindowController = PreferencesWindowController()
  private lazy var helpWindowController = HelpWindowController()
  private let windows = WindowCoordinator.shared
  private var sessionRestorationFinished = false
  private var needsInitialDocument = true
  private var requests: [OpenRequest] = []
  private var draining = false
  private var settingsObserver: NSObjectProtocol?

  init(documentController: MarkdownDocumentController) {
    self.documentController = documentController
    super.init()
  }

  deinit {
    if let settingsObserver {
      NotificationCenter.default.removeObserver(settingsObserver)
    }
  }

  func applicationWillFinishLaunching(_ notification: Notification) {
    NSWindow.allowsAutomaticWindowTabbing = true
    recentDocumentsMenu.delegate = self
    NSApp.mainMenu = MenuBuilder(appDelegate: self).buildMainMenu()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    loadApplicationIcon()

    settingsObserver = NotificationCenter.default.addObserver(
      forName: AppConstants.recoverySettingsChangedNotification,
      object: nil,
      queue: .main
    ) { _ in
      Task { @MainActor in RecoveryManager.shared.settingsDidChange() }
    }

    NSApp.activate(ignoringOtherApps: true)
    Task { @MainActor in await restorePreviousSession() }
  }

  func applicationWillTerminate(_ notification: Notification) {
    RecoveryManager.shared.finishTermination()
  }

  func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
    false
  }

  func application(_ sender: NSApplication, openFile filename: String) -> Bool {
    let url = URL(fileURLWithPath: filename)
    guard AppConstants.isSupportedDocumentURL(url) else {
      return false
    }

    enqueue([url])
    return true
  }

  func application(_ sender: NSApplication, openFiles filenames: [String]) {
    enqueue(filenames.map { URL(fileURLWithPath: $0) }, sender: sender)
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !flag, sessionRestorationFinished, !draining, documentController.documents.isEmpty {
      newDocument(nil)
    }
    return true
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    guard menu === recentDocumentsMenu else {
      return
    }

    rebuildRecentDocumentsMenu()
  }

  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    if menuItem.action == #selector(nameWindow(_:)) {
      return NSApp.keyWindow?.windowController is EditorWindowController
    }
    if menuItem.action == #selector(closeWindow(_:)) { return NSApp.keyWindow != nil }
    if menuItem.action == #selector(toggleLineNumbers(_:)) {
      menuItem.state = AppSettings.shared.showLineNumbers ? .on : .off
    } else if menuItem.action == #selector(toggleOpenFilesSidebar(_:)) {
      let visible = currentEditorWindowController()?.isOpenFilesSidebarVisible ?? false
      menuItem.state = visible ? .on : .off
      menuItem.title = visible ? "Hide Open Files Sidebar" : "Show Open Files Sidebar"
    } else if menuItem.action == #selector(toggleVimMode(_:)) {
      let enabled = currentEditorWindowController()?.isVimModeEnabled ?? false
      menuItem.state = enabled ? .on : .off
      menuItem.title = enabled ? "Disable Vim Mode" : "Enable Vim Mode"
    } else if menuItem.action == #selector(toggleOutlineMode(_:)) {
      let enabled = currentEditorWindowController()?.isOutlineModeEnabled ?? false
      menuItem.state = enabled ? .on : .off
      menuItem.title = enabled ? "Stop Outline Mode" : "Start Outline Mode"
    }
    return true
  }

  @objc func newDocument(_ sender: Any?) {
    newDocument(in: windows.activeEditor?.markdownDocument?.workspace ?? EditorWorkspace())
  }

  @objc func newTab(_ sender: Any?) {
    newDocument(sender)
  }

  // The native tab bar's + button uses this responder action.
  @objc func newWindowForTab(_ sender: Any?) {
    newDocument(sender)
  }

  @objc func newWindow(_ sender: Any?) {
    newDocument(in: EditorWorkspace())
  }

  private func newDocument(in workspace: EditorWorkspace) {
    do {
      windows.show(try untitled(), in: workspace)
    } catch {
      NSApp.presentError(error)
    }
  }

  private func untitled() throws -> MarkdownDocument {
    guard
      let document = try documentController.openUntitledDocumentAndDisplay(false)
        as? MarkdownDocument
    else { throw CocoaError(.fileReadUnknown) }
    return document
  }

  @objc func closeWindow(_ sender: Any?) {
    if let editor = NSApp.keyWindow?.windowController as? EditorWindowController {
      windows.closeWindow(containing: editor)
    } else {
      NSApp.keyWindow?.performClose(sender)
    }
  }

  @objc func nameWindow(_ sender: Any?) {
    guard let editor = NSApp.keyWindow?.windowController as? EditorWindowController,
      let workspace = editor.markdownDocument?.workspace
    else { return }
    let prompt = NSAlert()
    prompt.messageText = "Name Window"
    prompt.informativeText = "Leave the name blank to use the current filename."
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 290, height: 24))
    field.stringValue = workspace.settings.name ?? ""
    prompt.accessoryView = field
    prompt.addButton(withTitle: "OK")
    prompt.addButton(withTitle: "Cancel")
    prompt.window.initialFirstResponder = field
    guard prompt.runModal() == .alertFirstButtonReturn else { return }
    let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    workspace.settings.name = name.isEmpty ? nil : name
    workspace.sidebarSettingsChanged()
  }

  @objc func openDocument(_ sender: Any?) {
    let workspace = windows.activeEditor?.markdownDocument?.workspace ?? EditorWorkspace()
    let panel = NSOpenPanel()
    panel.directoryURL = workspace.settings.openDirectory ?? workspace.settings.saveDirectory
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.resolvesAliases = true
    panel.allowedContentTypes = supportedContentTypes()
    guard panel.runModal() == .OK else { return }
    workspace.settings.openDirectory = panel.directoryURL
    openDocumentURLs(panel.urls, in: workspace)
  }

  func openDocumentURLs(_ urls: [URL], in workspace: EditorWorkspace? = nil) {
    enqueue(urls, target: workspace ?? windows.activeEditor?.markdownDocument?.workspace)
  }

  @objc func openRecentDocument(_ sender: NSMenuItem) {
    if let url = sender.representedObject as? URL { openDocumentURLs([url]) }
  }

  @objc func clearRecentDocuments(_ sender: Any?) {
    documentController.clearRecentDocuments(sender)
    rebuildRecentDocumentsMenu()
  }

  @objc func toggleLineNumbers(_ sender: Any?) {
    AppSettings.shared.showLineNumbers.toggle()
  }

  @objc func toggleOpenFilesSidebar(_ sender: Any?) {
    currentEditorWindowController()?.toggleOpenFilesSidebar(sender)
  }

  @objc func toggleVimMode(_ sender: Any?) {
    currentEditorWindowController()?.toggleVimMode(sender)
  }

  @objc func toggleOutlineMode(_ sender: Any?) {
    currentEditorWindowController()?.toggleOutlineMode(sender)
  }

  @objc func indentOutline(_ sender: Any?) {
    currentEditorWindowController()?.indentOutline(sender)
  }

  @objc func outdentOutline(_ sender: Any?) {
    currentEditorWindowController()?.outdentOutline(sender)
  }

  @objc func printCurrentDocument(_ sender: Any?) {
    currentEditorWindowController()?.printDocument(sender)
  }

  @objc func zoomIn(_ sender: Any?) {
    currentEditorWindowController()?.zoomIn(sender)
  }

  @objc func zoomOut(_ sender: Any?) {
    currentEditorWindowController()?.zoomOut(sender)
  }

  @objc func actualSize(_ sender: Any?) {
    currentEditorWindowController()?.actualSize(sender)
  }

  @objc func centerCurrentLine(_ sender: Any?) {
    currentEditorWindowController()?.centerCurrentLine(sender)
  }

  @objc func renameCurrentDocument(_ sender: Any?) {
    currentEditorWindowController()?.beginTitleRename(sender)
  }

  @objc func showPreferences(_ sender: Any?) {
    preferencesWindowController.showWindow(sender)
  }

  @objc func showAbout(_ sender: Any?) {
    NSApp.orderFrontStandardAboutPanel(options: [
      .applicationName: AppConstants.applicationName,
      .applicationVersion: AppConstants.version,
      .version: AppConstants.version,
      .credits: NSAttributedString(
        string: "A lightweight native Markdown and plain-text editor for macOS."
      ),
    ])
  }

  @objc func showHelp(_ sender: Any?) {
    helpWindowController.showWindow(sender)
  }

  @objc func showVimHelp(_ sender: Any?) {
    helpWindowController.showVimKeys()
  }

  @objc func showAppHelp(_ sender: Any?) {
    helpWindowController.showAppShortcuts()
  }

  @objc func showOutlineHelp(_ sender: Any?) {
    helpWindowController.showOutlineHelp()
  }

  // Keep each multi-open together, even if the first URL focuses an existing
  // tab in another window. Launch events wait until restoration has finished.
  private struct OpenRequest {
    let urls: [URL]
    let target: EditorWorkspace?
    let sender: NSApplication?
  }

  private func enqueue(_ urls: [URL], target: EditorWorkspace? = nil, sender: NSApplication? = nil)
  {
    let destination =
      target
      ?? (sessionRestorationFinished ? windows.activeEditor?.markdownDocument?.workspace : nil)
    requests.append(OpenRequest(urls: urls, target: destination, sender: sender))
    drainRequests()
  }

  private func drainRequests() {
    guard sessionRestorationFinished, !draining else { return }
    draining = true
    Task { @MainActor in
      while !requests.isEmpty {
        let request = requests.removeFirst()
        let target =
          request.target ?? windows.activeEditor?.markdownDocument?.workspace ?? EditorWorkspace()
        var success = !request.urls.isEmpty
        for url in request.urls {
          guard AppConstants.isSupportedDocumentURL(url) else {
            success = false
            continue
          }
          do {
            let document = try await read(url)
            documentController.noteNewRecentDocumentURL(url)
            windows.show(document, in: target)
          } catch {
            NSApp.presentError(error)
            success = false
          }
        }
        request.sender?.reply(toOpenOrPrint: success ? .success : .failure)
      }
      draining = false
      if needsInitialDocument {
        needsInitialDocument = false
        if documentController.documents.isEmpty { newDocument(nil) }
      }
    }
  }

  private func read(_ url: URL) async throws -> MarkdownDocument {
    // Only resolve paths on actual opens. Tab selection never touches disk.
    let canonical = url.standardizedFileURL.resolvingSymlinksInPath()
    if let existing = documentController.document(for: canonical) as? MarkdownDocument {
      return existing
    }
    let (opened, _) = try await documentController.openDocument(
      withContentsOf: canonical, display: false)
    guard let document = opened as? MarkdownDocument else { throw CocoaError(.fileReadUnknown) }
    return document
  }

  private func restorePreviousSession() async {
    do {
      let saved = try await RecoveryManager.shared.restore()
      for layout in saved.session.windows.reversed() {
        await restore(layout, copies: saved.copies)
      }
      if !saved.unreadableCopies.isEmpty {
        let warning = NSAlert()
        warning.messageText = "Vidar could not read every recovery copy."
        warning.informativeText =
          "The affected tabs could only be restored from saved files. Any unreadable copies were left in the Windows-v2/Recovery folder."
        warning.runModal()
      }
      RecoveryManager.shared.restorationFinished()
    } catch {
      // Do not overwrite a damaged or newer manifest. The user can still
      // open, edit and save ordinary documents in this launch.
      let alert = NSAlert(error: error)
      alert.messageText = "Vidar could not read the previous session."
      alert.informativeText =
        "Session saving and recovery are paused for this launch to protect the existing copies. \(error.localizedDescription)"
      alert.runModal()
    }
    sessionRestorationFinished = true
    drainRequests()
  }

  private func restore(_ layout: WindowState, copies: [UUID: String]) async {
    let workspace = EditorWorkspace(settings: layout.settings)
    var restored: [(editor: EditorWindowController, state: TabState)] = []
    for state in layout.tabs {
      let recovered = copies[state.id]
      do {
        let document: MarkdownDocument
        if let url = state.fileURL {
          do {
            document = try await read(url)
          } catch {
            // A missing or unreadable original should never cost a draft.
            guard recovered != nil else { throw error }
            document = try untitled()
          }
        } else {
          guard !state.isModified || recovered != nil else { continue }
          document = try untitled()
        }
        // A symlink or a second launch request can refer to the same file.
        guard document.editor == nil else { continue }
        document.restore(
          text: recovered, recoveryIdentifier: state.id, displayName: state.displayName,
          markModified: recovered != nil, openedAt: state.openedAt,
          sidebarColor: SidebarDocumentColor(rawValue: state.color) ?? .none)
        windows.show(document, in: workspace)
        if let editor = document.editor { restored.append((editor, state)) }
      } catch {
        NSLog("Vidar could not restore %@: %@", state.displayName, error.localizedDescription)
      }
    }
    guard let front = restored.first(where: { $0.state.id == layout.selected }) ?? restored.first
    else { return }
    windows.focus(front.editor)
    if let window = front.editor.window, let fallback = NSScreen.main?.visibleFrame {
      let frame = layout.fittedFrame(on: NSScreen.screens.map(\.visibleFrame), fallback: fallback)
      window.setFrame(frame, display: true)
    }
    for (editor, state) in restored { editor.restoreViewState(state) }
  }

  private func rebuildRecentDocumentsMenu() {
    recentDocumentsMenu.removeAllItems()

    let recentURLs = documentController.recentDocumentURLs
    if recentURLs.isEmpty {
      let emptyItem = NSMenuItem(title: "No Recent Documents", action: nil, keyEquivalent: "")
      emptyItem.isEnabled = false
      recentDocumentsMenu.addItem(emptyItem)
      return
    }

    for url in recentURLs.prefix(12) {
      let item = NSMenuItem(
        title: url.lastPathComponent,
        action: #selector(openRecentDocument(_:)),
        keyEquivalent: ""
      )
      item.target = self
      item.representedObject = url
      item.toolTip = url.path
      recentDocumentsMenu.addItem(item)
    }

    recentDocumentsMenu.addItem(.separator())
    let clearItem = NSMenuItem(
      title: "Clear Menu",
      action: #selector(clearRecentDocuments(_:)),
      keyEquivalent: ""
    )
    clearItem.target = self
    recentDocumentsMenu.addItem(clearItem)
  }

  private func currentEditorWindowController() -> EditorWindowController? {
    windows.activeEditor
  }

  private func supportedContentTypes() -> [UTType] {
    var types: [UTType] = [.text, .sourceCode, .plainText]
    if let markdown = UTType(filenameExtension: "md") {
      types.append(markdown)
    }
    if let markdownLong = UTType(filenameExtension: "markdown") {
      types.append(markdownLong)
    }
    return types
  }

  private func loadApplicationIcon() {
    guard let iconURL = Bundle.main.url(forResource: "AppIcon-1024", withExtension: "png"),
      let icon = NSImage(contentsOf: iconURL)
    else {
      return
    }

    NSApp.applicationIconImage = icon
  }
}
