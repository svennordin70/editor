// Vidar Editor

import AppKit
import UniformTypeIdentifiers
import WorkspaceCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
  let documentController: MarkdownDocumentController
  let recentProjectsMenu = NSMenu(title: "Open Recent Project")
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
    recentProjectsMenu.delegate = self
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
    guard AppConstants.isSupportedDocumentURL(url) || AppConstants.isProjectDirectory(url) else {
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
    if !flag, sessionRestorationFinished, !draining, documentController.documents.isEmpty, windows.projects.isEmpty {
      newDocument(nil)
    }
    return true
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    if menu === recentProjectsMenu {
      rebuildRecentProjectsMenu()
      return
    }
    guard menu === recentDocumentsMenu else {
      return
    }

    rebuildRecentDocumentsMenu()
  }

  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    if menuItem.action == #selector(nameWindow(_:)) {
      return NSApp.keyWindow?.windowController is EditorWindowController && windows.activeWorkspace?.settings.project == nil
    }
    if menuItem.action == #selector(closeWindow(_:)) { return NSApp.keyWindow != nil }
    if menuItem.action == #selector(toggleLineNumbers(_:)) {
      menuItem.state = AppSettings.shared.showLineNumbers ? .on : .off
    } else if menuItem.action == #selector(toggleOpenFilesSidebar(_:)) {
      guard let editor = currentEditorWindowController() else { return false }
      let visible = editor.isOpenFilesSidebarVisible
      let label = editor.markdownDocument?.workspace?.settings.project == nil ? "Open Files Sidebar" : "Project Sidebar"
      menuItem.state = visible ? .on : .off
      menuItem.title = (visible ? "Hide " : "Show ") + label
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
    newDocument(in: windows.activeWorkspace ?? EditorWorkspace())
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
      let workspace = editor.markdownDocument?.workspace, workspace.settings.project == nil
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

  @objc func newProject(_ sender: Any?) { chooseProjectFolder(create: true) }

  @objc func openProjectFolder(_ sender: Any?) { chooseProjectFolder(create: false) }

  private func chooseProjectFolder(create: Bool) {
    let panel = NSOpenPanel()
    panel.title = create ? "New Project" : "Open Project Folder"
    panel.message = create
      ? "Choose or create a folder. Vidar will add project.vidar without replacing an existing file."
      : "Choose a folder to browse its files. No project file is required."
    panel.prompt = create ? "Create Project" : "Open Project"
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = create
    panel.allowsMultipleSelection = false
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
    if create {
      field.placeholderString = "Project name (optional)"
      field.setAccessibilityLabel("Project name")
      panel.accessoryView = field
      panel.isAccessoryViewDisclosed = true
    }
    guard panel.runModal() == .OK, let url = panel.url else { return }
    enqueueProject(url, createWithName: create ? field.stringValue : nil)
  }

  private func enqueueProject(_ folder: URL, createWithName name: String? = nil) {
    let action: ProjectAction = name.map(ProjectAction.create) ?? .open
    requests.append(OpenRequest(urls: [folder], target: nil, sender: nil, project: action))
    drainRequests()
  }

  @objc private func openRecentProject(_ sender: NSMenuItem) {
    if let url = sender.representedObject as? URL { enqueueProject(url) }
  }

  private func rebuildRecentProjectsMenu() {
    recentProjectsMenu.removeAllItems()
    let settings = windows.projects.map(\.settings) + windows.history.windows.map(\.settings)
    for item in settings.prefix(15) {
      guard let root = item.project?.root else { continue }
      let entry = recentProjectsMenu.addItem(
        withTitle: item.name ?? root.lastPathComponent, action: #selector(openRecentProject(_:)),
        keyEquivalent: "")
      entry.target = self
      entry.representedObject = root
      entry.toolTip = root.path
    }
    if recentProjectsMenu.items.isEmpty {
      recentProjectsMenu.addItem(withTitle: "No Recent Projects", action: nil, keyEquivalent: "").isEnabled = false
    }
  }

  @objc func openDocument(_ sender: Any?) {
    let workspace = windows.activeWorkspace ?? EditorWorkspace()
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
    enqueue(urls, target: workspace ?? windows.activeWorkspace ?? EditorWorkspace())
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
  private enum ProjectAction { case open, create(String) }

  private struct OpenRequest {
    let urls: [URL]
    let target: EditorWorkspace?
    let sender: NSApplication?
    var project: ProjectAction?
  }

  private func enqueue(_ urls: [URL], target: EditorWorkspace? = nil, sender: NSApplication? = nil)
  {
    // A nil target is an external (Finder/Dock) open. Pick an ordinary
    // window after restoration, even if a project happens to be in front.
    requests.append(OpenRequest(urls: urls, target: target, sender: sender))
    drainRequests()
  }

  var canChangeProjectFiles: Bool { sessionRestorationFinished && !draining }

  func drainRequests() {
    guard canChangeProjectFiles, !ProjectFileActions.shared.isBusy,
      needsInitialDocument || !requests.isEmpty else { return }
    draining = true
    Task { @MainActor in
      while !requests.isEmpty {
        let request = requests.removeFirst()
        let target = request.target ?? windows.ordinaryWorkspace ?? EditorWorkspace()
        var success = !request.urls.isEmpty
        for url in request.urls {
          do {
            if let action = request.project {
              try await openProject(at: url, action: action)
              continue
            }
            if AppConstants.isProjectDirectory(url) {
              try await openProject(at: url)
              continue
            }
            if request.target == nil, url.lastPathComponent == ProjectFolder.profileName {
              try await openProject(at: url.deletingLastPathComponent())
              continue
            }
            guard AppConstants.isSupportedDocumentURL(url) else {
              success = false
              continue
            }
            let document = try await read(url)
            documentController.noteNewRecentDocumentURL(url)
            // If a project was closed while the open panel or read was in
            // flight, do not attach a tab to an unregistered workspace.
            if let project = target.settings.project, windows.project(at: project.root) !== target {
              windows.show(document, in: windows.ordinaryWorkspace ?? EditorWorkspace())
            } else {
              windows.show(document, in: target)
            }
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
        if documentController.documents.isEmpty, windows.projects.isEmpty { newDocument(nil) }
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

  private func openProject(
    at url: URL, action: ProjectAction = .open, restoring layout: WindowState? = nil,
    copies: [UUID: String] = [:]
  ) async throws {
    let folder = try await Task.detached(priority: .userInitiated) {
      switch action {
      case .open: return try ProjectFolder.open(url)
      case .create(let name):
        do {
          return try ProjectFolder.create(at: url, name: name)
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
          throw CocoaError(.fileWriteFileExists, userInfo: [
            NSLocalizedDescriptionKey: "This folder already contains project.vidar.",
            NSLocalizedRecoverySuggestionErrorKey: "Use File → Open Project Folder to open it."
          ])
        }
      }
    }.value
    if let existing = windows.project(at: folder.root) {
      // Two persisted paths can become aliases between launches. Preserve any
      // distinct tabs and recovery copies from the second layout.
      if var other = layout {
        other.settings = other.settings.detached()
        await restore(other, copies: copies)
        return
      }
      existing.settings.setProject(folder)
      existing.home?.updateTitle()
      existing.sidebarSettingsChanged()
      windows.focusProject(existing)
      return
    }
    let previous = windows.history.take(folder.root)
    let state = layout ?? previous
    let workspace = EditorWorkspace(settings: state?.settings ?? WindowSettings())
    workspace.settings.setProject(folder)
    windows.registerProject(workspace)
    if let state {
      await restore(state, copies: copies, in: workspace)
    }
    windows.finishProjectRestore(workspace)
  }

  private func restorePreviousSession() async {
    do {
      let saved = try await RecoveryManager.shared.restore()
      windows.history = ProjectHistory(saved.session.closedProjects ?? [])
      for var layout in saved.session.windows.reversed() {
        if let project = layout.settings.project {
          do {
            try await openProject(at: project.root, restoring: layout, copies: saved.copies)
            continue
          } catch {
            // An unmounted volume must not take drafts or unrelated tabs with it.
            NSLog("Vidar could not reopen project %@: %@", project.root.path, error.localizedDescription)
            windows.history.remember(layout)
            layout.settings = layout.settings.detached()
          }
        }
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

  private func restore(
    _ layout: WindowState, copies: [UUID: String], in existing: EditorWorkspace? = nil
  ) async {
    let workspace = existing ?? EditorWorkspace(settings: layout.settings)
    if let fallback = NSScreen.main?.visibleFrame {
      workspace.lastFrame = layout.fittedFrame(on: NSScreen.screens.map(\.visibleFrame), fallback: fallback)
    }
    var restored: [(editor: EditorWindowController, state: TabState)] = []
    for state in layout.tabs {
      if let root = workspace.settings.project?.root, windows.project(at: root) !== workspace { break }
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
        if let root = workspace.settings.project?.root, windows.project(at: root) !== workspace {
          document.close()
          break
        }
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
