// Vidar Editor

import AppKit
import VimCore
import WorkspaceCore

final class EditorWindowController: NSWindowController, NSTextViewDelegate, NSWindowDelegate,
  NSToolbarDelegate, NSTextFieldDelegate, VimControllerDelegate, OutlineControllerDelegate
{
  private let scrollView = NSScrollView()
  private let textView = EditorTextView()
  private let statusBar = StatusBarView()
  private let titleField = NSTextField()
  private let splitViewController = NSSplitViewController()
  private let sidebarHost = SidebarHostController()
  private let openDocumentsSidebarController = OpenDocumentsSidebarViewController()
  private var highlighter: MarkdownHighlighter!
  private var vimController: VimController!
  private var outlineController: OutlineController!
  private var lineNumberRulerView: LineNumberRulerView?
  private weak var lineNumberButton: NSButton?
  private weak var sidebarButton: NSButton?
  private weak var vimModeButton: NSButton?
  private weak var outlineModeButton: NSButton?
  private var settingsObserver: NSObjectProtocol?
  private var openDocumentsObserver: NSObjectProtocol?
  private var sidebarSettingsObserver: NSObjectProtocol?
  private weak var loadedDocument: MarkdownDocument?
  private var titleWidthConstraint: NSLayoutConstraint?
  private var titleBeforeEditing = ""
  private var isEditingTitle = false
  private var isRenamingTitle = false
  private var zoomScale: CGFloat = 1.0
  private var sidebarSplitViewItem: NSSplitViewItem?
  private var applyingSidebarWidth = false
  private var pendingScrollOrigin: NSPoint?
  private(set) var isClosing = false
  private(set) var editRevision: UInt64 = 0
  var lastActivation: UInt64 = 0
  private var windowConfigurationComplete = false
  private var vimCloseAfterSave = false

  private let minimumZoomScale: CGFloat = 0.6
  private let maximumZoomScale: CGFloat = 3.0
  private let zoomStep: CGFloat = 0.1

  var markdownDocument: MarkdownDocument? {
    loadedDocument ?? document as? MarkdownDocument
  }

  init() {
    let initialContentRect = WindowStateManager.initialContentRect()
    let window = NSWindow(
      contentRect: initialContentRect,
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )

    // RecoveryManager is the single source of truth for session restoration.
    // AppKit otherwise associates NSDocumentController with restorable document
    // windows and can recreate the same document a second time at launch.
    window.isRestorable = false
    window.restorationClass = nil

    super.init(window: window)
    configureWindow(window)
    configureEditor()
    configureDocumentTitleField()
    configureLayout()
    configureToolbar()

    // Assigning contentViewController resizes an NSWindow to the controller's
    // current view size. Reapply the size selected by WindowStateManager after
    // the split-view controller and toolbar have been installed.
    window.setContentSize(initialContentRect.size)
    window.center()
    windowConfigurationComplete = true

    highlighter = MarkdownHighlighter(textView: textView)
    vimController = VimController(textView: textView)
    vimController.delegate = self
    outlineController = OutlineController(textView: textView)
    outlineController.delegate = self
    textView.vimKeyHandler = { [weak self] event in
      self?.vimController.handleKeyDown(event) ?? false
    }
    textView.delegate = self
    applySettings()
    highlighter.highlightImmediately()
    window.makeFirstResponder(textView)

    settingsObserver = NotificationCenter.default.addObserver(
      forName: AppConstants.settingsChangedNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      guard let self else {
        return
      }
      self.applySettings()
      self.outlineController?.settingsDidChange(
        documentIsEdited: self.markdownDocument?.isDocumentEdited ?? false
      )
    }

    openDocumentsObserver = NotificationCenter.default.addObserver(
      forName: AppConstants.openDocumentsChangedNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.handleOpenDocumentsChanged()
    }

    sidebarSettingsObserver = NotificationCenter.default.addObserver(
      forName: AppConstants.sidebarSettingsChangedNotification,
      object: nil,
      queue: .main
    ) { [weak self] notification in
      guard let self, let workspace = notification.object as? EditorWorkspace,
        self.markdownDocument?.workspace === workspace
      else { return }
      self.handleOpenDocumentsChanged()
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(splitResized(_:)), name: NSSplitView.didResizeSubviewsNotification,
      object: splitViewController.splitView)
    scrollView.contentView.postsBoundsChangedNotifications = true
    NotificationCenter.default.addObserver(
      self, selector: #selector(clipScrolled(_:)), name: NSView.boundsDidChangeNotification,
      object: scrollView.contentView)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    if let settingsObserver {
      NotificationCenter.default.removeObserver(settingsObserver)
    }
    if let openDocumentsObserver {
      NotificationCenter.default.removeObserver(openDocumentsObserver)
    }
    if let sidebarSettingsObserver {
      NotificationCenter.default.removeObserver(sidebarSettingsObserver)
    }
  }

  override func windowDidLoad() {
    super.windowDidLoad()
    window?.makeFirstResponder(textView)
  }

  func loadDocumentContents(from document: MarkdownDocument) {
    guard loadedDocument !== document else {
      updateStatusBar()
      return
    }

    loadedDocument = document
    highlighter.markdownStylesEnabled = document.usesMarkdownHighlighting

    if textView.string != document.text {
      textView.string = document.text
    }

    document.undoManager?.removeAllActions()
    highlighter.highlightImmediately()
    updateDocumentTitleField(force: true)
    updateStatusBar()
    handleOpenDocumentsChanged()
    window?.makeFirstResponder(textView)
  }

  func textDidChange(_ notification: Notification) {
    guard let document = markdownDocument else {
      return
    }

    editRevision &+= 1
    document.text = textView.string
    document.updateChangeCount(.changeDone)
    highlighter.scheduleHighlighting()
    outlineController?.textDidChange()
    lineNumberRulerView?.needsDisplay = true
    updateStatusBar()
    RecoveryManager.shared.scheduleSessionUpdate()
  }

  func undoManager(for view: NSTextView) -> UndoManager? {
    markdownDocument?.undoManager
  }

  func textView(
    _ textView: NSTextView,
    clickedOnLink link: Any,
    at charIndex: Int
  ) -> Bool {
    guard NSApp.currentEvent?.modifierFlags.contains(.command) == true else {
      return false
    }

    let url: URL?
    if let directURL = link as? URL {
      url = directURL
    } else if let string = link as? String {
      url = URL(string: string)
    } else {
      url = nil
    }

    guard let url else {
      return false
    }

    NSWorkspace.shared.open(url)
    return true
  }

  func textViewDidChangeSelection(_ notification: Notification) {
    vimController?.selectionDidChange()
    RecoveryManager.shared.scheduleSessionUpdate()
    updateStatusBar()
  }

  func textView(
    _ textView: NSTextView,
    doCommandBy commandSelector: Selector
  ) -> Bool {
    outlineController?.handleCommand(commandSelector) ?? false
  }

  func controlTextDidBeginEditing(_ notification: Notification) {
    guard let field = notification.object as? NSTextField, field === titleField else {
      return
    }

    isEditingTitle = true
    titleBeforeEditing = titleField.stringValue
  }

  func controlTextDidEndEditing(_ notification: Notification) {
    guard let field = notification.object as? NSTextField, field === titleField else {
      return
    }

    isEditingTitle = false
    commitDocumentTitleRename()
  }

  func control(
    _ control: NSControl,
    textView fieldEditor: NSTextView,
    doCommandBy commandSelector: Selector
  ) -> Bool {
    if control === titleField {
      if commandSelector == #selector(NSResponder.insertNewline(_:)) {
        window?.makeFirstResponder(textView)
        return true
      }

      if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
        titleField.stringValue = titleBeforeEditing
        window?.makeFirstResponder(textView)
        return true
      }

      return false
    }

    if control === statusBar.vimCommandTextField {
      if commandSelector == #selector(NSResponder.insertNewline(_:)) {
        executeVimCommandLine(statusBar.vimCommandTextField.stringValue)
        return true
      }

      if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
        finishVimCommandLine()
        return true
      }
    }

    return false
  }

  func windowDidBecomeKey(_ notification: Notification) {
    WindowCoordinator.shared.activated(self)
    installSidebar()
    if let visible = markdownDocument?.workspace?.settings.sidebarVisible {
      setOpenFilesSidebarVisible(visible)
    }
    applySidebarWidth()
    applyPendingScroll()
    if isOpenFilesSidebarVisible, markdownDocument?.workspace?.projectSidebar == nil {
      openDocumentsSidebarController.selectCurrentDocument()
    }
  }

  func windowDidMove(_ notification: Notification) {
    if windowConfigurationComplete { RecoveryManager.shared.scheduleSessionUpdate() }
  }

  func windowDidResize(_ notification: Notification) {
    guard windowConfigurationComplete,
      let contentSize = window?.contentView?.bounds.size
    else {
      return
    }

    WindowStateManager.remember(size: contentSize)
    RecoveryManager.shared.scheduleSessionUpdate()
    lineNumberRulerView?.needsDisplay = true
  }

  func windowDidUpdate(_ notification: Notification) {
    let isModified = markdownDocument?.isDocumentEdited ?? false
    statusBar.updateModifiedState(isModified)
    if window?.isDocumentEdited != isModified {
      window?.isDocumentEdited = isModified
    }
    updateDocumentTitleField()

    if let document = markdownDocument,
      highlighter.markdownStylesEnabled != document.usesMarkdownHighlighting
    {
      highlighter.markdownStylesEnabled = document.usesMarkdownHighlighting
      highlighter.highlightImmediately()
    }
  }

  func windowWillClose(_ notification: Notification) {
    isClosing = true
    if let workspace = markdownDocument?.workspace, workspace.settings.project != nil {
      workspace.lastFrame = window?.frame
      workspace.returnToHome = window?.isKeyWindow == true
    }
    if let contentSize = window?.contentView?.bounds.size {
      WindowStateManager.remember(size: contentSize)
    }
    if let document = markdownDocument {
      RecoveryManager.shared.noteFinalURL(of: document)
      document.notifyOpenDocumentsChanged()
    }
    WindowCoordinator.shared.scheduleReconciliation()
    RecoveryManager.shared.scheduleSessionUpdate()
  }

  @objc func saveDocument(_ sender: Any?) {
    markdownDocument?.save(sender)
    updateAfterSave()
  }

  @objc func saveDocumentAs(_ sender: Any?) {
    markdownDocument?.saveAs(sender)
    updateAfterSave()
  }

  @objc func insertMarkdownLink(_ sender: Any?) {
    textView.insertMarkdownLink(sender)
  }

  @objc func focusFind(_ sender: Any?) {
    textView.performTextFinderAction(NSTextFinder.Action.showFindInterface.rawValue)
  }

  @objc func toggleLineNumbers(_ sender: Any?) {
    AppSettings.shared.showLineNumbers.toggle()
  }

  @objc func toggleOpenFilesSidebar(_ sender: Any?) {
    guard let workspace = markdownDocument?.workspace else { return }
    workspace.settings.sidebarVisible = !isOpenFilesSidebarVisible
    workspace.sidebarSettingsChanged()
  }

  @objc func toggleVimMode(_ sender: Any?) {
    vimController.toggle()
    RecoveryManager.shared.scheduleSessionUpdate()
    if !vimController.isEnabled {
      statusBar.hideVimCommandLine()
    }
    updateVimModeButtonState()
    window?.makeFirstResponder(textView)
  }

  @objc func toggleOutlineMode(_ sender: Any?) {
    outlineController.toggle()
    updateOutlineModeButtonState()
    window?.makeFirstResponder(textView)
  }

  @objc func indentOutline(_ sender: Any?) {
    outlineController.indentCurrentHeading()
    window?.makeFirstResponder(textView)
  }

  @objc func outdentOutline(_ sender: Any?) {
    outlineController.outdentCurrentHeading()
    window?.makeFirstResponder(textView)
  }

  @objc func printDocument(_ sender: Any?) {
    textView.printView(sender)
  }

  var isVimModeEnabled: Bool {
    vimController?.isEnabled ?? false
  }

  var isOutlineModeEnabled: Bool {
    outlineController?.isEnabled ?? false
  }

  var isOpenFilesSidebarVisible: Bool {
    guard let sidebarSplitViewItem else {
      return false
    }
    return !sidebarSplitViewItem.isCollapsed
  }

  @objc func zoomIn(_ sender: Any?) {
    setZoomScale(zoomScale + zoomStep)
  }

  @objc func zoomOut(_ sender: Any?) {
    setZoomScale(zoomScale - zoomStep)
  }

  @objc func actualSize(_ sender: Any?) {
    setZoomScale(1.0)
  }

  @objc func centerCurrentLine(_ sender: Any?) {
    guard let layoutManager = textView.layoutManager,
      let textContainer = textView.textContainer,
      !textView.string.isEmpty
    else {
      return
    }

    layoutManager.ensureLayout(for: textContainer)

    let textLength = (textView.string as NSString).length
    let characterIndex = min(textView.selectedRange().location, max(0, textLength - 1))
    let glyphIndex = layoutManager.glyphIndexForCharacter(at: characterIndex)
    let lineRect = layoutManager.lineFragmentUsedRect(
      forGlyphAt: glyphIndex,
      effectiveRange: nil
    )

    let lineCenterY = lineRect.midY + textView.textContainerOrigin.y
    let clipView = scrollView.contentView
    var proposedBounds = clipView.bounds
    proposedBounds.origin.y = lineCenterY - proposedBounds.height / 2
    let constrainedBounds = clipView.constrainBoundsRect(proposedBounds)

    clipView.scroll(to: constrainedBounds.origin)
    scrollView.reflectScrolledClipView(clipView)
  }

  @objc func beginTitleRename(_ sender: Any?) {
    guard markdownDocument != nil else {
      return
    }

    updateDocumentTitleField(force: true)
    window?.makeFirstResponder(titleField)
    titleField.currentEditor()?.selectAll(sender)
  }

  func toolbar(
    _ toolbar: NSToolbar,
    itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
    willBeInsertedIntoToolbar flag: Bool
  ) -> NSToolbarItem? {
    switch itemIdentifier {
    case .sidebar:
      return sidebarToolbarItem(identifier: itemIdentifier, willBeInserted: flag)

    case .newTab:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "New Tab",
        symbolName: "plus.square.on.square",
        action: #selector(AppDelegate.newTab(_:)),
        target: NSApp.delegate as AnyObject?
      )

    case .open:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Open",
        symbolName: "folder",
        action: #selector(AppDelegate.openDocument(_:)),
        target: NSApp.delegate as AnyObject?
      )

    case .save:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Save",
        symbolName: "square.and.arrow.down",
        action: #selector(saveDocument(_:)),
        target: self
      )

    case .documentTitle:
      return documentTitleToolbarItem(identifier: itemIdentifier, willBeInserted: flag)

    case .undo:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Undo",
        symbolName: "arrow.uturn.backward",
        action: Selector(("undo:")),
        target: nil
      )

    case .redo:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Redo",
        symbolName: "arrow.uturn.forward",
        action: Selector(("redo:")),
        target: nil
      )

    case .cut:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Cut",
        symbolName: "scissors",
        action: #selector(NSText.cut(_:)),
        target: nil
      )

    case .copy:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Copy",
        symbolName: "doc.on.doc",
        action: #selector(NSText.copy(_:)),
        target: nil
      )

    case .paste:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Paste",
        symbolName: "doc.on.clipboard",
        action: #selector(NSText.paste(_:)),
        target: nil
      )

    case .find:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Find",
        symbolName: "magnifyingglass",
        action: #selector(focusFind(_:)),
        target: self
      )

    case .link:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Link",
        symbolName: "link",
        action: #selector(insertMarkdownLink(_:)),
        target: self
      )

    case .zoomOut:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Zoom Out",
        symbolName: "minus.magnifyingglass",
        action: #selector(zoomOut(_:)),
        target: self
      )

    case .zoomIn:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Zoom In",
        symbolName: "plus.magnifyingglass",
        action: #selector(zoomIn(_:)),
        target: self
      )

    case .centerLine:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Center Current Line",
        symbolName: "scope",
        action: #selector(centerCurrentLine(_:)),
        target: self
      )

    case .outlineMode:
      return outlineModeToolbarItem(identifier: itemIdentifier, willBeInserted: flag)

    case .outlineIndent:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Indent Outline",
        symbolName: "increase.indent",
        fallbackSymbolName: "arrow.right.to.line",
        action: #selector(indentOutline(_:)),
        target: self
      )

    case .outlineOutdent:
      return toolbarItem(
        identifier: itemIdentifier,
        label: "Outdent Outline",
        symbolName: "decrease.indent",
        fallbackSymbolName: "arrow.left.to.line",
        action: #selector(outdentOutline(_:)),
        target: self
      )

    case .lineNumbers:
      return lineNumberToolbarItem(identifier: itemIdentifier, willBeInserted: flag)

    case .vimMode:
      return vimModeToolbarItem(identifier: itemIdentifier, willBeInserted: flag)

    default:
      return nil
    }
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [
      .sidebar,
      .newTab,
      .open,
      .save,
      .documentTitle,
      .flexibleSpace,
      .undo,
      .redo,
      .space,
      .cut,
      .copy,
      .paste,
      .flexibleSpace,
      .find,
      .link,
      .space,
      .outlineMode,
      .outlineIndent,
      .outlineOutdent,
      .space,
      .zoomOut,
      .zoomIn,
      .centerLine,
      .lineNumbers,
      .vimMode,
    ]
  }

  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [
      .sidebar,
      .newTab,
      .open,
      .save,
      .flexibleSpace,
      .documentTitle,
      .flexibleSpace,
      .undo,
      .redo,
      .space,
      .cut,
      .copy,
      .paste,
      .flexibleSpace,
      .find,
      .link,
      .space,
      .outlineMode,
      .outlineIndent,
      .outlineOutdent,
      .space,
      .zoomOut,
      .zoomIn,
      .centerLine,
      .lineNumbers,
      .vimMode,
    ]
  }

  func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    []
  }

  func outlineControllerDidChangeMode(_ controller: OutlineController) {
    updateOutlineModeButtonState()
  }

  func vimController(_ controller: VimController, didChangeMode mode: VimMode?) {
    statusBar.setVimMode(mode?.statusText)
    updateVimModeButtonState()
  }

  func vimControllerDidRequestCommandLine(_ controller: VimController) {
    statusBar.showVimCommandLine(delegate: self)
    window?.makeFirstResponder(statusBar.vimCommandTextField)
  }

  func vimControllerDocumentExtension(_ controller: VimController) -> String? {
    if let fileExtension = markdownDocument?.fileURL?.pathExtension, !fileExtension.isEmpty {
      return fileExtension
    }
    return URL(fileURLWithPath: markdownDocument?.displayName ?? "").pathExtension
  }

  private func executeVimCommandLine(_ rawCommand: String) {
    let command = VimExCommand.parse(rawCommand)
    finishVimCommandLine()

    switch command {
    case .write:
      saveFromVim(closeAfterSave: false)
    case .quit:
      closeFromVim(force: false)
    case .writeQuit:
      saveFromVim(closeAfterSave: true)
    case .forceQuit:
      closeFromVim(force: true)
    case nil:
      NSSound.beep()
    }
  }

  private func finishVimCommandLine() {
    statusBar.hideVimCommandLine()
    vimController.beginCommandLineFinished()
    window?.makeFirstResponder(textView)
  }

  private func saveFromVim(closeAfterSave: Bool) {
    guard let document = markdownDocument else {
      return
    }

    vimCloseAfterSave = closeAfterSave
    document.save(
      withDelegate: self,
      didSave: #selector(vimDocumentDidSave(_:didSave:contextInfo:)),
      contextInfo: nil
    )
  }

  private func closeFromVim(force: Bool) {
    guard let document = markdownDocument else {
      return
    }

    if force {
      document.close()
      return
    }

    document.canClose(
      withDelegate: self,
      shouldClose: #selector(vimDocumentShouldClose(_:shouldClose:contextInfo:)),
      contextInfo: nil
    )
  }

  @objc private func vimDocumentDidSave(
    _ document: NSDocument,
    didSave: Bool,
    contextInfo: UnsafeMutableRawPointer?
  ) {
    let shouldClose = vimCloseAfterSave
    vimCloseAfterSave = false

    if didSave {
      updateAfterSave()
      if shouldClose {
        document.close()
      }
    }
  }

  @objc private func vimDocumentShouldClose(
    _ document: NSDocument,
    shouldClose: Bool,
    contextInfo: UnsafeMutableRawPointer?
  ) {
    if shouldClose {
      document.close()
    }
  }

  private func configureWindow(_ window: NSWindow) {
    window.delegate = self
    window.title = AppConstants.applicationName
    window.tabbingMode = .automatic
    window.tabbingIdentifier = AppConstants.tabbingIdentifier
    window.titleVisibility = .hidden
    window.isReleasedWhenClosed = false
    window.contentMinSize = NSSize(width: 620, height: 400)
  }

  private func configureEditor() {
    textView.isRichText = false
    textView.importsGraphics = false
    textView.isAutomaticQuoteSubstitutionEnabled = false
    textView.isAutomaticDashSubstitutionEnabled = false
    textView.isAutomaticTextReplacementEnabled = false
    textView.isAutomaticSpellingCorrectionEnabled = false
    textView.isContinuousSpellCheckingEnabled = false
    textView.minSize = NSSize(width: 0, height: 0)
    textView.maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude,
      height: CGFloat.greatestFiniteMagnitude
    )
    textView.isVerticallyResizable = true
    textView.autoresizingMask = [.width]
    textView.frame = scrollView.contentView.bounds
    textView.allowsUndo = true
    textView.isEditable = true
    textView.isSelectable = true
    textView.usesFindPanel = true
    textView.isIncrementalSearchingEnabled = true
    textView.textContainerInset = NSSize(width: 14, height: 12)
    textView.registerForDraggedTypes([.fileURL])

    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.borderType = .noBorder
    scrollView.documentView = textView
  }

  private func configureLayout() {
    let editorViewController = NSViewController()
    let editorContentView = NSView()
    editorViewController.view = editorContentView

    scrollView.translatesAutoresizingMaskIntoConstraints = false
    statusBar.translatesAutoresizingMaskIntoConstraints = false
    editorContentView.addSubview(scrollView)
    editorContentView.addSubview(statusBar)

    let divider = NSBox()
    divider.boxType = .separator
    divider.translatesAutoresizingMaskIntoConstraints = false
    editorContentView.addSubview(divider)

    NSLayoutConstraint.activate([
      scrollView.leadingAnchor.constraint(equalTo: editorContentView.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: editorContentView.trailingAnchor),
      scrollView.topAnchor.constraint(equalTo: editorContentView.topAnchor),
      scrollView.bottomAnchor.constraint(equalTo: divider.topAnchor),

      divider.leadingAnchor.constraint(equalTo: editorContentView.leadingAnchor),
      divider.trailingAnchor.constraint(equalTo: editorContentView.trailingAnchor),
      divider.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

      statusBar.leadingAnchor.constraint(equalTo: editorContentView.leadingAnchor),
      statusBar.trailingAnchor.constraint(equalTo: editorContentView.trailingAnchor),
      statusBar.bottomAnchor.constraint(equalTo: editorContentView.bottomAnchor),
    ])

    openDocumentsSidebarController.currentDocumentProvider = { [weak self] in
      self?.markdownDocument
    }

    sidebarHost.install(openDocumentsSidebarController)
    let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarHost)
    sidebarItem.canCollapse = true
    sidebarItem.minimumThickness = 200
    sidebarItem.maximumThickness = 360
    sidebarItem.isCollapsed = true
    sidebarSplitViewItem = sidebarItem

    let editorItem = NSSplitViewItem(viewController: editorViewController)
    splitViewController.splitView.isVertical = true
    splitViewController.splitView.dividerStyle = .thin
    splitViewController.addSplitViewItem(sidebarItem)
    splitViewController.addSplitViewItem(editorItem)
    window?.contentViewController = splitViewController
  }

  private func configureToolbar() {
    let toolbar = NSToolbar(identifier: "MarkdownEditorToolbar.v15")
    toolbar.delegate = self
    toolbar.displayMode = .iconOnly
    toolbar.sizeMode = .small
    toolbar.allowsUserCustomization = true
    toolbar.autosavesConfiguration = true
    toolbar.centeredItemIdentifiers = [.documentTitle]
    window?.toolbar = toolbar
  }

  private func configureDocumentTitleField() {
    titleField.translatesAutoresizingMaskIntoConstraints = false
    titleField.isEditable = true
    titleField.isSelectable = true
    titleField.isBordered = false
    titleField.drawsBackground = false
    titleField.focusRingType = .none
    titleField.alignment = .center
    titleField.lineBreakMode = .byTruncatingMiddle
    titleField.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    titleField.toolTip = "Click the file name to rename the document"
    titleField.delegate = self

    let widthConstraint = titleField.widthAnchor.constraint(equalToConstant: 140)
    titleWidthConstraint = widthConstraint
    NSLayoutConstraint.activate([
      widthConstraint,
      titleField.heightAnchor.constraint(equalToConstant: 22),
    ])
  }

  private func applySettings() {
    let theme = ThemeManager.shared
    let palette = theme.palette

    highlighter?.fontScale = zoomScale
    textView.font = effectiveEditorFont()
    textView.textColor = palette.textColor
    textView.backgroundColor = palette.backgroundColor
    scrollView.backgroundColor = palette.backgroundColor
    textView.insertionPointColor = palette.insertionPointColor
    textView.selectedTextAttributes = [
      .backgroundColor: palette.selectionColor,
      .foregroundColor: palette.textColor,
    ]
    textView.linkTextAttributes = [
      .foregroundColor: palette.linkColor,
      .underlineStyle: NSUnderlineStyle.single.rawValue,
    ]

    if theme.wordWrap {
      textView.autoresizingMask = [.width]
      textView.isHorizontallyResizable = false
      textView.textContainer?.widthTracksTextView = true
      textView.textContainer?.containerSize = NSSize(
        width: scrollView.contentSize.width,
        height: CGFloat.greatestFiniteMagnitude
      )
      scrollView.hasHorizontalScroller = false
    } else {
      textView.autoresizingMask = []
      textView.isHorizontallyResizable = true
      textView.textContainer?.widthTracksTextView = false
      textView.textContainer?.containerSize = NSSize(
        width: CGFloat.greatestFiniteMagnitude,
        height: CGFloat.greatestFiniteMagnitude
      )
      scrollView.hasHorizontalScroller = true
    }

    updateLineNumberVisibility()
    highlighter?.highlightImmediately()
  }

  private func updateLineNumberVisibility() {
    let visible = AppSettings.shared.showLineNumbers

    if lineNumberRulerView == nil {
      lineNumberRulerView = LineNumberRulerView(textView: textView)
    }

    scrollView.verticalRulerView = lineNumberRulerView
    scrollView.hasVerticalRuler = visible
    scrollView.rulersVisible = visible
    lineNumberButton?.state = visible ? .on : .off
    lineNumberButton?.contentTintColor = visible ? .controlAccentColor : .labelColor
    lineNumberButton?.toolTip = visible ? "Hide Line Numbers" : "Show Line Numbers"
    lineNumberRulerView?.needsDisplay = true
  }

  func tabState() -> TabState? {
    guard let document = markdownDocument, !isClosing else { return nil }
    var state = TabState(
      id: document.recoveryIdentifier, fileURL: document.fileURL,
      displayName: document.sidebarDisplayName, openedAt: document.openedAt,
      color: document.sidebarColor.rawValue, isModified: document.isDocumentEdited)
    state.cursor = textView.selectedRange().location
    state.scrollOrigin = pendingScrollOrigin ?? scrollView.contentView.bounds.origin
    state.zoom = zoomScale
    state.vimEnabled = vimController.isEnabled
    return state
  }

  func restoreViewState(_ state: TabState) {
    handleOpenDocumentsChanged()
    setZoomScale(state.zoom)
    textView.setSelectedRange(NSRange(location: state.safeCursor(in: textView.string), length: 0))
    vimController.setEnabled(state.vimEnabled)
    pendingScrollOrigin = state.scrollOrigin
    applyPendingScroll()
  }

  private func applyPendingScroll() {
    // Background tabs do not have their final viewport until selected.
    guard pendingScrollOrigin != nil, window?.isKeyWindow == true else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self, let origin = self.pendingScrollOrigin, self.window?.isKeyWindow == true else {
        return
      }
      self.pendingScrollOrigin = nil
      self.window?.contentView?.layoutSubtreeIfNeeded()
      let clip = self.scrollView.contentView
      let bounds = NSRect(origin: origin, size: clip.bounds.size)
      clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
      self.scrollView.reflectScrolledClipView(clip)
    }
  }

  func installSidebar() {
    guard let document = markdownDocument, !isClosing else { return }
    if let sidebar = document.workspace?.projectSidebar {
      guard let window, window.isKeyWindow || window.tabGroup?.selectedWindow === window
        || (window.tabGroup == nil && window.isVisible) else { return }
      sidebarHost.install(sidebar)
      sidebar.select(document)
    } else {
      sidebarHost.install(openDocumentsSidebarController)
    }
  }

  private func handleOpenDocumentsChanged() {
    guard !isClosing, let workspace = markdownDocument?.workspace else { return }
    let count = NSDocumentController.shared.documents.compactMap { $0 as? MarkdownDocument }
      .filter { $0.workspace === workspace && $0.editor?.isClosing != true }.count
    setOpenFilesSidebarVisible(workspace.settings.showsSidebar(tabCount: count))
    applySidebarWidth()
    statusBar.setWindowName(workspace.settings.name)
    updateDocumentTitleField()
    installSidebar()
    if workspace.projectSidebar == nil {
      openDocumentsSidebarController.reloadDocuments()
      if window?.isKeyWindow == true { openDocumentsSidebarController.selectCurrentDocument() }
    }
  }

  private func applySidebarWidth() {
    let split = splitViewController.splitView
    guard isOpenFilesSidebarVisible, let workspace = markdownDocument?.workspace,
      let current = split.subviews.first?.frame.width, split.bounds.width > 0,
      abs(current - workspace.settings.sidebarWidth) > 1
    else { return }
    applyingSidebarWidth = true
    split.setPosition(workspace.settings.sidebarWidth, ofDividerAt: 0)
    applyingSidebarWidth = false
  }

  @objc private func splitResized(_ notification: Notification) {
    guard !applyingSidebarWidth, window?.isKeyWindow == true, window?.inLiveResize == false,
      NSApp.currentEvent?.type == .leftMouseDragged, let workspace = markdownDocument?.workspace,
      let width = splitViewController.splitView.subviews.first?.frame.width
    else { return }
    if isOpenFilesSidebarVisible && width >= 200 {
      workspace.settings.sidebarWidth = min(360, width)
    }
    workspace.settings.sidebarVisible = isOpenFilesSidebarVisible
    updateSidebarButtonState()
    RecoveryManager.shared.scheduleSessionUpdate()
  }

  @objc private func clipScrolled(_ notification: Notification) {
    if window?.isKeyWindow == true { RecoveryManager.shared.scheduleSessionUpdate() }
  }

  private func setOpenFilesSidebarVisible(_ visible: Bool) {
    guard let sidebarSplitViewItem, visible != isOpenFilesSidebarVisible else {
      return
    }

    sidebarSplitViewItem.isCollapsed = !visible
    updateSidebarButtonState()
  }

  private func updateSidebarButtonState() {
    let visible = isOpenFilesSidebarVisible
    sidebarButton?.state = visible ? .on : .off
    sidebarButton?.contentTintColor = visible ? .controlAccentColor : .labelColor
    let sidebar = markdownDocument?.workspace?.settings.project == nil ? "Open Files Sidebar" : "Project Sidebar"
    sidebarButton?.toolTip = (visible ? "Hide " : "Show ") + sidebar + " (⌥⌘S)"
  }

  private func updateAfterSave() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
      guard let self else {
        return
      }

      if let document = self.markdownDocument {
        self.highlighter.markdownStylesEnabled = document.usesMarkdownHighlighting
      }
      self.highlighter.highlightImmediately()
      self.updateDocumentTitleField(force: true)
      self.updateStatusBar()
      RecoveryManager.shared.scheduleSessionUpdate()
    }
  }

  private func setZoomScale(_ requestedScale: CGFloat) {
    let clampedScale = min(maximumZoomScale, max(minimumZoomScale, requestedScale))
    let roundedScale = (clampedScale * 10).rounded() / 10
    guard abs(roundedScale - zoomScale) > 0.001 else {
      return
    }

    zoomScale = roundedScale
    RecoveryManager.shared.scheduleSessionUpdate()
    highlighter.fontScale = zoomScale
    textView.font = effectiveEditorFont()
    highlighter.highlightImmediately()
    lineNumberRulerView?.needsDisplay = true
  }

  private func effectiveEditorFont() -> NSFont {
    let baseFont = ThemeManager.shared.editorFont
    let size = max(7.0, baseFont.pointSize * zoomScale)
    return NSFont(descriptor: baseFont.fontDescriptor, size: size) ?? baseFont
  }

  private func updateDocumentTitleField(force: Bool = false) {
    guard force || (!isEditingTitle && !isRenamingTitle) else {
      return
    }

    // AppKit sends windowDidUpdate frequently, including to background tabs.
    // Avoid invalidating the entire title bar and proxy icon on every event.
    let url = markdownDocument?.fileURL
    let displayName =
      url?.lastPathComponent
      ?? markdownDocument?.displayName
      ?? "Untitled"
    if force || titleField.stringValue != displayName {
      titleField.stringValue = displayName
      updateTitleFieldWidth()
    }
    let title =
      markdownDocument?.workspace?.settings.name.map { "\($0) — \(displayName)" } ?? displayName
    if window?.title != title || force {
      window?.title = title
      window?.tab.title = displayName
    }
    if window?.representedURL != url {
      window?.representedURL = url
    }
  }

  private func updateTitleFieldWidth() {
    guard let font = titleField.font else {
      return
    }

    let measuredWidth = (titleField.stringValue as NSString).size(
      withAttributes: [.font: font]
    ).width
    titleWidthConstraint?.constant = min(300, max(80, measuredWidth + 22))
    titleField.superview?.needsLayout = true
  }

  private func commitDocumentTitleRename() {
    guard let document = markdownDocument else {
      return
    }

    let proposedName = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard proposedName != titleBeforeEditing else {
      updateDocumentTitleField(force: true)
      return
    }

    isRenamingTitle = true
    document.renameDocument(to: proposedName) { [weak self] error in
      DispatchQueue.main.async {
        guard let self else {
          return
        }

        self.isRenamingTitle = false
        if let error {
          NSApp.presentError(error)
        }
        self.updateDocumentTitleField(force: true)
        self.highlighter.markdownStylesEnabled = document.usesMarkdownHighlighting
        self.highlighter.highlightImmediately()
        RecoveryManager.shared.scheduleSessionUpdate()
      }
    }
  }

  private func updateStatusBar() {
    guard let document = markdownDocument else {
      return
    }

    let text = textView.string
    let selectedRange = textView.selectedRange()
    let source = text as NSString
    let safeSelection = NSIntersectionRange(
      selectedRange,
      NSRange(location: 0, length: source.length)
    )
    let selectedText =
      safeSelection.location == NSNotFound ? "" : source.substring(with: safeSelection)

    let beforeCursorLength = min(max(selectedRange.location, 0), source.length)
    let beforeCursor = source.substring(to: beforeCursorLength) as NSString
    let line = text.isEmpty ? 1 : beforeCursor.components(separatedBy: "\n").count
    let lastNewlineRange = beforeCursor.range(of: "\n", options: .backwards)
    let column =
      lastNewlineRange.location == NSNotFound
      ? beforeCursor.length + 1
      : beforeCursor.length - NSMaxRange(lastNewlineRange) + 1
    let lineCount = text.isEmpty ? 1 : text.components(separatedBy: "\n").count

    let statistics = EditorStatistics(
      wordCount: Self.wordCount(in: text),
      characterCount: text.count,
      lineCount: lineCount,
      line: line,
      column: max(column, 1),
      selectedWordCount: Self.wordCount(in: selectedText),
      selectedCharacterCount: selectedText.count,
      byteCount: text.lengthOfBytes(using: .utf8),
      isModified: document.isDocumentEdited
    )

    statusBar.update(with: statistics)
    window?.isDocumentEdited = document.isDocumentEdited
  }

  private func toolbarItem(
    identifier: NSToolbarItem.Identifier,
    label: String,
    symbolName: String,
    fallbackSymbolName: String? = nil,
    action: Selector,
    target: AnyObject?
  ) -> NSToolbarItem {
    let item = NSToolbarItem(itemIdentifier: identifier)
    item.label = label
    item.paletteLabel = label
    item.toolTip = label
    item.image =
      NSImage(systemSymbolName: symbolName, accessibilityDescription: label)
      ?? fallbackSymbolName.flatMap {
        NSImage(systemSymbolName: $0, accessibilityDescription: label)
      }
    item.action = action
    item.target = target
    return item
  }

  private func documentTitleToolbarItem(
    identifier: NSToolbarItem.Identifier,
    willBeInserted: Bool
  ) -> NSToolbarItem {
    let item = NSToolbarItem(itemIdentifier: identifier)
    item.label = "Document Name"
    item.paletteLabel = "Document Name"
    item.toolTip = "Click the file name to rename the document"
    if willBeInserted {
      item.view = titleField
    } else {
      let paletteField = NSTextField(labelWithString: "Document Name")
      paletteField.alignment = .center
      paletteField.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
      item.view = paletteField
    }
    item.visibilityPriority = .high
    return item
  }

  private func sidebarToolbarItem(
    identifier: NSToolbarItem.Identifier,
    willBeInserted: Bool
  ) -> NSToolbarItem {
    let item = NSToolbarItem(itemIdentifier: identifier)
    item.label = "Open Files Sidebar"
    item.paletteLabel = "Open Files Sidebar"

    let image =
      NSImage(
        systemSymbolName: "sidebar.left",
        accessibilityDescription: "Open Files Sidebar"
      ) ?? NSImage()
    let button = NSButton(image: image, target: self, action: #selector(toggleOpenFilesSidebar(_:)))
    button.setButtonType(.toggle)
    button.bezelStyle = .texturedRounded
    button.isBordered = false
    if willBeInserted {
      sidebarButton = button
    }
    item.view = button
    updateSidebarButtonState()
    return item
  }

  private func lineNumberToolbarItem(
    identifier: NSToolbarItem.Identifier,
    willBeInserted: Bool
  ) -> NSToolbarItem {
    let item = NSToolbarItem(itemIdentifier: identifier)
    item.label = "Line Numbers"
    item.paletteLabel = "Line Numbers"

    let image =
      NSImage(
        systemSymbolName: "list.number",
        accessibilityDescription: "Line Numbers"
      ) ?? NSImage()
    let button = NSButton(image: image, target: self, action: #selector(toggleLineNumbers(_:)))
    button.setButtonType(.toggle)
    button.bezelStyle = .texturedRounded
    button.isBordered = false
    button.state = AppSettings.shared.showLineNumbers ? .on : .off
    button.toolTip = button.state == .on ? "Hide Line Numbers" : "Show Line Numbers"
    if willBeInserted {
      lineNumberButton = button
    }
    item.view = button
    return item
  }

  private func outlineModeToolbarItem(
    identifier: NSToolbarItem.Identifier,
    willBeInserted: Bool
  ) -> NSToolbarItem {
    let item = NSToolbarItem(itemIdentifier: identifier)
    item.label = "Outline Mode"
    item.paletteLabel = "Outline Mode"

    let image =
      NSImage(
        systemSymbolName: "list.bullet.indent",
        accessibilityDescription: "Outline Mode"
      )
      ?? NSImage(
        systemSymbolName: "list.number",
        accessibilityDescription: "Outline Mode"
      )
      ?? NSImage()
    let button = NSButton(image: image, target: self, action: #selector(toggleOutlineMode(_:)))
    button.setButtonType(.toggle)
    button.bezelStyle = .texturedRounded
    button.isBordered = false
    if willBeInserted {
      outlineModeButton = button
    }
    item.view = button
    updateOutlineModeButtonState()
    return item
  }

  private func updateOutlineModeButtonState() {
    let enabled = outlineController?.isEnabled ?? false
    outlineModeButton?.state = enabled ? .on : .off
    outlineModeButton?.contentTintColor = enabled ? .controlAccentColor : .labelColor
    outlineModeButton?.toolTip = enabled ? "Stop Outline Mode (⌘L)" : "Start Outline Mode (⌘L)"
  }

  private func vimModeToolbarItem(
    identifier: NSToolbarItem.Identifier,
    willBeInserted: Bool
  ) -> NSToolbarItem {
    let item = NSToolbarItem(itemIdentifier: identifier)
    item.label = "Vim Mode"
    item.paletteLabel = "Vim Mode"

    let image =
      NSImage(
        systemSymbolName: "v.square",
        accessibilityDescription: "Vim Mode"
      )
      ?? NSImage(
        systemSymbolName: "keyboard",
        accessibilityDescription: "Vim Mode"
      )
      ?? NSImage()
    let button = NSButton(image: image, target: self, action: #selector(toggleVimMode(_:)))
    button.setButtonType(.toggle)
    button.bezelStyle = .texturedRounded
    button.isBordered = false
    if willBeInserted {
      vimModeButton = button
    }
    item.view = button
    updateVimModeButtonState()
    return item
  }

  private func updateVimModeButtonState() {
    let enabled = vimController?.isEnabled ?? false
    vimModeButton?.state = enabled ? .on : .off
    vimModeButton?.contentTintColor = enabled ? .controlAccentColor : .labelColor
    vimModeButton?.toolTip = enabled ? "Disable Vim Mode (⇧⌘V)" : "Enable Vim Mode (⇧⌘V)"
  }

  private static func wordCount(in text: String) -> Int {
    guard !text.isEmpty else {
      return 0
    }

    let pattern = #"[\p{L}\p{N}]+(?:['’_-][\p{L}\p{N}]+)*"#
    guard let expression = try? NSRegularExpression(pattern: pattern) else {
      return 0
    }

    return expression.numberOfMatches(
      in: text,
      range: NSRange(location: 0, length: (text as NSString).length)
    )
  }
}

extension NSToolbarItem.Identifier {
  fileprivate static let sidebar = NSToolbarItem.Identifier("MarkdownEditor.Sidebar")
  fileprivate static let documentTitle = NSToolbarItem.Identifier("MarkdownEditor.DocumentTitle")
  fileprivate static let newTab = NSToolbarItem.Identifier("MarkdownEditor.NewTab")
  fileprivate static let open = NSToolbarItem.Identifier("MarkdownEditor.Open")
  fileprivate static let save = NSToolbarItem.Identifier("MarkdownEditor.Save")
  fileprivate static let undo = NSToolbarItem.Identifier("MarkdownEditor.Undo")
  fileprivate static let redo = NSToolbarItem.Identifier("MarkdownEditor.Redo")
  fileprivate static let cut = NSToolbarItem.Identifier("MarkdownEditor.Cut")
  fileprivate static let copy = NSToolbarItem.Identifier("MarkdownEditor.Copy")
  fileprivate static let paste = NSToolbarItem.Identifier("MarkdownEditor.Paste")
  fileprivate static let find = NSToolbarItem.Identifier("MarkdownEditor.Find")
  fileprivate static let link = NSToolbarItem.Identifier("MarkdownEditor.Link")
  fileprivate static let zoomOut = NSToolbarItem.Identifier("MarkdownEditor.ZoomOut")
  fileprivate static let zoomIn = NSToolbarItem.Identifier("MarkdownEditor.ZoomIn")
  fileprivate static let centerLine = NSToolbarItem.Identifier("MarkdownEditor.CenterLine")
  fileprivate static let lineNumbers = NSToolbarItem.Identifier("MarkdownEditor.LineNumbers")
  fileprivate static let outlineMode = NSToolbarItem.Identifier("MarkdownEditor.OutlineMode")
  fileprivate static let outlineIndent = NSToolbarItem.Identifier("MarkdownEditor.OutlineIndent")
  fileprivate static let outlineOutdent = NSToolbarItem.Identifier("MarkdownEditor.OutlineOutdent")
  fileprivate static let vimMode = NSToolbarItem.Identifier("MarkdownEditor.VimMode")
}
