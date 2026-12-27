// Vidar Editor

import AppKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
  let documentController: MarkdownDocumentController
  let recentDocumentsMenu = NSMenu(title: "Open Recent")

  private lazy var preferencesWindowController = PreferencesWindowController()
  private lazy var helpWindowController = HelpWindowController()
  private var applicationFinishedLaunching = false
  private var sessionRestorationFinished = false
  private var pendingExternalOpenCount = 0
  private var externalOpenSucceeded = true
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
    applicationFinishedLaunching = true
    loadApplicationIcon()

    settingsObserver = NotificationCenter.default.addObserver(
      forName: AppConstants.recoverySettingsChangedNotification,
      object: nil,
      queue: .main
    ) { _ in
      RecoveryManager.shared.settingsDidChange()
    }

    RecoveryManager.shared.startAutosaveTimer()
    NSApp.activate(ignoringOtherApps: true)

    restorePreviousSession { [weak self] in
      guard let self else {
        return
      }

      self.sessionRestorationFinished = true
      self.openUntitledDocumentWhenIdleIfNeeded()
      RecoveryManager.shared.scheduleSessionUpdate()
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    guard !documentController.documents.isEmpty else {
      return
    }

    RecoveryManager.shared.persistCurrentSession(
      includeRecoveryCopies: AppSettings.shared.recoveryAutosaveEnabled,
      synchronously: true
    )
  }

  func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
    false
  }

  func application(_ sender: NSApplication, openFile filename: String) -> Bool {
    let url = URL(fileURLWithPath: filename)
    guard AppConstants.isSupportedDocumentURL(url) else {
      return false
    }

    beginExternalOpen(count: 1)
    open(url: url, asTab: false) { [weak self] succeeded in
      self?.finishExternalOpen(replySender: nil, succeeded: succeeded)
    }
    return true
  }

  func application(_ sender: NSApplication, openFiles filenames: [String]) {
    let urls =
      filenames
      .map { URL(fileURLWithPath: $0) }
      .filter(AppConstants.isSupportedDocumentURL)

    guard !urls.isEmpty else {
      sender.reply(toOpenOrPrint: .failure)
      openUntitledDocumentWhenIdleIfNeeded()
      return
    }

    beginExternalOpen(count: urls.count)

    for url in urls {
      open(url: url, asTab: false) { [weak self] succeeded in
        self?.finishExternalOpen(replySender: sender, succeeded: succeeded)
      }
    }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !flag, documentController.documents.isEmpty {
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
    do {
      let document = try documentController.openUntitledDocumentAndDisplay(false)
      try show(document: document, sender: sender)
      RecoveryManager.shared.scheduleSessionUpdate()
    } catch {
      NSApp.presentError(error)
    }
  }

  @objc func newTab(_ sender: Any?) {
    do {
      let currentWindow = NSApp.keyWindow
      let document = try documentController.openUntitledDocumentAndDisplay(false)
      let windowController = try editorWindowController(for: document)

      guard let newWindow = windowController.window else {
        throw documentWindowError()
      }

      if let currentWindow, currentWindow !== newWindow {
        currentWindow.addTabbedWindow(newWindow, ordered: .above)
      }

      windowController.showWindow(sender)
      newWindow.makeKeyAndOrderFront(sender)
      NSApp.activate(ignoringOtherApps: true)
      RecoveryManager.shared.scheduleSessionUpdate()
    } catch {
      NSApp.presentError(error)
    }
  }

  @objc func openDocument(_ sender: Any?) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.resolvesAliases = true
    panel.allowedContentTypes = supportedContentTypes()

    guard panel.runModal() == .OK else {
      return
    }

    openDocumentURLs(panel.urls)
  }

  func openDocumentURLs(_ urls: [URL]) {
    for url in urls where AppConstants.isSupportedDocumentURL(url) {
      open(url: url, asTab: false)
    }
  }

  @objc func openRecentDocument(_ sender: NSMenuItem) {
    guard let url = sender.representedObject as? URL else {
      return
    }

    open(url: url, asTab: false)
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

  private func beginExternalOpen(count: Int) {
    if pendingExternalOpenCount == 0 {
      externalOpenSucceeded = true
    }

    pendingExternalOpenCount += count
  }

  private func finishExternalOpen(replySender: NSApplication?, succeeded: Bool) {
    externalOpenSucceeded = externalOpenSucceeded && succeeded
    pendingExternalOpenCount = max(0, pendingExternalOpenCount - 1)

    guard pendingExternalOpenCount == 0 else {
      return
    }

    if let replySender {
      replySender.reply(toOpenOrPrint: externalOpenSucceeded ? .success : .failure)
    }

    openUntitledDocumentWhenIdleIfNeeded()
  }

  private func open(
    url: URL,
    asTab: Bool,
    completion: ((Bool) -> Void)? = nil
  ) {
    guard AppConstants.isSupportedDocumentURL(url) else {
      NSSound.beep()
      completion?(false)
      return
    }

    documentController.openDocument(withContentsOf: url, display: false) {
      [weak self] document, alreadyOpen, error in
      guard let self else {
        completion?(false)
        return
      }

      if let error {
        NSApp.presentError(error)
        completion?(false)
        return
      }

      guard let document else {
        completion?(false)
        return
      }

      self.documentController.noteNewRecentDocumentURL(url)

      do {
        let windowController = try self.editorWindowController(for: document)

        if asTab, !alreadyOpen,
          let currentWindow = NSApp.keyWindow,
          let newWindow = windowController.window,
          currentWindow !== newWindow
        {
          currentWindow.addTabbedWindow(newWindow, ordered: .above)
        }

        try self.show(document: document, sender: nil)
        RecoveryManager.shared.scheduleSessionUpdate()
      } catch {
        NSApp.presentError(error)
        completion?(false)
        return
      }
      completion?(true)
    }
  }

  private func openUntitledDocumentWhenIdleIfNeeded() {
    guard applicationFinishedLaunching,
      sessionRestorationFinished,
      pendingExternalOpenCount == 0,
      documentController.documents.isEmpty
    else {
      return
    }

    newDocument(nil)
  }

  private func restorePreviousSession(completion: @escaping () -> Void) {
    let plans = RecoveryManager.shared.loadRestorationPlan()
    guard !plans.isEmpty else {
      completion()
      return
    }

    restore(plans: plans, index: 0, completion: completion)
  }

  private func restore(
    plans: [RestorableDocument],
    index: Int,
    completion: @escaping () -> Void
  ) {
    guard index < plans.count else {
      completion()
      return
    }

    let plan = plans[index]
    let continueRestoring: () -> Void = { [weak self] in
      guard let self else {
        completion()
        return
      }
      self.restore(plans: plans, index: index + 1, completion: completion)
    }

    if let originalURL = plan.originalURL,
      FileManager.default.fileExists(atPath: originalURL.path),
      AppConstants.isSupportedDocumentURL(originalURL)
    {
      documentController.openDocument(withContentsOf: originalURL, display: false) {
        [weak self] document, _, error in
        guard let self else {
          continueRestoring()
          return
        }

        if let error {
          NSLog(
            "%@ session restore failed: %@", AppConstants.applicationName,
            error.localizedDescription)
          continueRestoring()
          return
        }

        guard let document = document as? MarkdownDocument else {
          continueRestoring()
          return
        }

        self.finishRestoring(document: document, plan: plan)
        continueRestoring()
      }
      return
    }

    do {
      guard
        let document = try documentController.openUntitledDocumentAndDisplay(false)
          as? MarkdownDocument
      else {
        continueRestoring()
        return
      }

      finishRestoring(document: document, plan: plan)
    } catch {
      NSLog(
        "%@ untitled restore failed: %@", AppConstants.applicationName, error.localizedDescription)
    }

    continueRestoring()
  }

  private func finishRestoring(document: MarkdownDocument, plan: RestorableDocument) {
    document.restore(
      text: plan.recoveredText,
      recoveryIdentifier: plan.recoveryIdentifier,
      displayName: plan.displayName,
      markModified: plan.shouldMarkModified,
      openedAt: plan.openedAt,
      sidebarColor: plan.sidebarColor
    )

    do {
      try show(document: document, sender: nil)
    } catch {
      NSLog(
        "%@ restored window failed: %@", AppConstants.applicationName, error.localizedDescription)
    }
  }

  private func show(document: NSDocument, sender: Any?) throws {
    let windowController = try editorWindowController(for: document)
    guard let window = windowController.window else {
      throw documentWindowError()
    }

    windowController.showWindow(sender)
    window.makeKeyAndOrderFront(sender)
    NSApp.activate(ignoringOtherApps: true)
  }

  private func editorWindowController(for document: NSDocument) throws -> EditorWindowController {
    guard let markdownDocument = document as? MarkdownDocument else {
      throw NSError(
        domain: "MarkdownEditor",
        code: 2,
        userInfo: [
          NSLocalizedDescriptionKey:
            "\(AppConstants.applicationName) received an unsupported document class."
        ]
      )
    }

    return markdownDocument.ensureEditorWindowController()
  }

  private func documentWindowError() -> NSError {
    NSError(
      domain: "MarkdownEditor",
      code: 1,
      userInfo: [
        NSLocalizedDescriptionKey:
          "\(AppConstants.applicationName) could not create a document window."
      ]
    )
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
    if let controller = NSApp.keyWindow?.windowController as? EditorWindowController {
      return controller
    }

    return documentController.currentDocument?.windowControllers
      .compactMap { $0 as? EditorWindowController }
      .first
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
