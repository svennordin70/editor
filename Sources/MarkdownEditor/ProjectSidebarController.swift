// Vidar Editor

import AppKit
import WorkspaceCore

/// One browser per project window, regardless of how many tabs are open.
final class ProjectSidebarController: NSViewController, NSOutlineViewDataSource,
  NSOutlineViewDelegate, NSSearchFieldDelegate, NSMenuDelegate
{
  private final class Node: NSObject {
    let entry: ProjectEntry
    init(_ entry: ProjectEntry) { self.entry = entry }
  }

  private weak var workspace: EditorWorkspace?
  private weak var current: MarkdownDocument?
  private let openFiles = OpenDocumentsSidebarViewController()
  private let disclosure = NSButton()
  private let createButton = NSButton()
  private let fileMenu: ProjectFileMenu
  private var pendingSelection: URL?
  private static let dragType = NSPasteboard.PasteboardType("com.local.vidar.project-item")
  private var drag: (token: String, entry: ProjectEntry)?
  private let hiddenButton = NSButton()
  private let refreshButton = NSButton()
  private let divider = NSBox()
  private let filter = NSSearchField()
  private let scroll = NSScrollView()
  private let outline = NSOutlineView()
  private let status = NSTextField(labelWithString: "")
  private var tabCount = 0
  private var openURLs = Set<URL>()
  private var listing = ProjectCatalog.Listing()
  private var matches: ProjectCatalog.Matches?
  private var nodes: [URL: Node] = [:]
  private var reloading = false
  private var request: Task<Void, Never>?
  private var generation = UUID()
  private var stopped = false
  private var cacheValid = false
  private lazy var monitor = ProjectMonitor { [weak self] in self?.refresh() }

  init(workspace: EditorWorkspace) {
    self.workspace = workspace
    fileMenu = ProjectFileMenu(workspace: workspace)
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("Programmatic sidebar") }

  override func loadView() {
    let root = NSView()
    view = root
    openFiles.projectWorkspace = workspace
    openFiles.currentDocumentProvider = { [weak self] in self?.current }
    openFiles.toggleSection = { [weak self] in self?.toggleOpenFiles() }
    addChild(openFiles)
    divider.boxType = .separator
    disclosure.font = .systemFont(ofSize: 12, weight: .semibold)
    disclosure.alignment = .left
    disclosure.target = self
    disclosure.action = #selector(toggleProjectFiles(_:))
    createButton.imagePosition = .imageOnly
    createButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "New file or folder")
    createButton.toolTip = "New file or folder at the project root"
    createButton.target = self
    createButton.action = #selector(showCreateMenu(_:))
    hiddenButton.imagePosition = .imageOnly
    refreshButton.imagePosition = .imageOnly
    hiddenButton.target = self
    hiddenButton.action = #selector(toggleHidden(_:))
    refreshButton.target = self
    refreshButton.action = #selector(refreshClicked(_:))
    refreshButton.image = NSImage(
      systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh project")
    refreshButton.toolTip = "Refresh project files"
    for button in [disclosure, createButton, hiddenButton, refreshButton] {
      button.isBordered = false
      button.imageScaling = .scaleProportionallyDown
    }
    filter.placeholderString = "Filter by filename"
    filter.setAccessibilityLabel("Filter project files by name")
    filter.controlSize = .small
    filter.delegate = self
    status.font = .systemFont(ofSize: 11)
    status.textColor = .secondaryLabelColor
    status.lineBreakMode = .byTruncatingTail
    configureTree()
    for part in [
      openFiles.view, divider, disclosure, createButton, hiddenButton, refreshButton, filter, scroll, status,
    ] {
      root.addSubview(part)
    }
    let center = NotificationCenter.default
    for name in [
      AppConstants.openDocumentsChangedNotification,
      AppConstants.sidebarSettingsChangedNotification,
    ] {
      center.addObserver(self, selector: #selector(documentsChanged(_:)), name: name, object: nil)
    }
    center.addObserver(
      self, selector: #selector(applicationActivated(_:)),
      name: NSApplication.didBecomeActiveNotification, object: nil)
    reloadDocuments()
    if let rootURL = workspace?.settings.project?.root {
      monitor.watch(root: rootURL, directories: [])
    }
    refresh()
  }

  private func configureTree() {
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ProjectFiles"))
    column.resizingMask = .autoresizingMask
    outline.addTableColumn(column)
    outline.outlineTableColumn = column
    outline.headerView = nil
    outline.rowHeight = 21
    outline.indentationPerLevel = 12
    outline.allowsMultipleSelection = false
    outline.allowsColumnResizing = false
    outline.dataSource = self
    outline.delegate = self
    outline.target = self
    outline.doubleAction = #selector(openClicked(_:))
    outline.registerForDraggedTypes([Self.dragType])
    outline.setDraggingSourceOperationMask(.move, forLocal: true)
    outline.setDraggingSourceOperationMask([], forLocal: false)
    outline.setAccessibilityLabel("Project Files")
    let menu = NSMenu(title: "Project File")
    menu.delegate = self
    outline.menu = menu
    scroll.documentView = outline
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.borderType = .noBorder
  }

  override func viewDidLayout() {
    super.viewDidLayout()
    guard let settings = workspace?.settings.project else { return }
    let width = view.bounds.width
    let height = view.bounds.height
    // Let Open Files use the whole sidebar if the tree is collapsed. With
    // both visible, limit the list to six rows before it begins scrolling.
    let rows = CGFloat(min(tabCount, 6))
    let available = max(0, height - 34)
    var top = min(available, 36)
    if settings.openFilesExpanded {
      top = settings.projectFilesExpanded ? min(available, 36 + rows * 23) : available
    }
    let y = height - top
    openFiles.view.frame = NSRect(x: 0, y: y, width: width, height: top)
    divider.frame = NSRect(x: 0, y: y - 1, width: width, height: 1)
    disclosure.frame = NSRect(x: 10, y: y - 29, width: max(0, width - 94), height: 24)
    createButton.frame = NSRect(x: width - 82, y: y - 29, width: 24, height: 24)
    hiddenButton.frame = NSRect(x: width - 56, y: y - 29, width: 24, height: 24)
    refreshButton.frame = NSRect(x: width - 30, y: y - 29, width: 24, height: 24)
    filter.frame = NSRect(x: 8, y: y - 55, width: max(0, width - 16), height: 22)
    let footer: CGFloat = status.stringValue.isEmpty ? 0 : 22
    status.frame = NSRect(x: 9, y: 2, width: max(0, width - 18), height: 17)
    scroll.frame = NSRect(x: 0, y: footer, width: width, height: max(0, y - 61 - footer))
  }

  func select(_ document: MarkdownDocument?) {
    let previous = current
    current = document
    if previous !== document {
      openFiles.updateCurrentDocument(from: previous)
    }
    openFiles.selectCurrentDocument()
  }

  @objc private func documentsChanged(_ note: Notification) {
    if let source = note.object as? EditorWorkspace, source !== workspace { return }
    reloadDocuments()
  }

  func reloadDocuments() {
    guard isViewLoaded, !stopped, let workspace else { return }
    let documents = NSDocumentController.shared.documents.compactMap { $0 as? MarkdownDocument }
      .filter { $0.editor?.isClosing != true }
    tabCount = documents.filter { $0.workspace === workspace }.count
    openFiles.reloadDocuments()
    openFiles.selectCurrentDocument()
    let urls = Set(documents.compactMap(\.fileURL))
    if openURLs != urls {
      openURLs = urls
      let visible = outline.rows(in: outline.visibleRect)
      if visible.location != NSNotFound && visible.length > 0 {
        outline.reloadData(
          forRowIndexes: IndexSet(integersIn: visible.location..<NSMaxRange(visible)),
          columnIndexes: IndexSet(integer: 0))
      }
    }
    updateControls()
  }

  private func updateControls() {
    guard let settings = workspace?.settings.project else { return }
    openFiles.setExpanded(settings.openFilesExpanded)
    disclosure.title = settings.projectFilesExpanded ? "▾ Project Files" : "▸ Project Files"
    let action = settings.showHidden ? "Hide hidden files" : "Show hidden files"
    hiddenButton.toolTip = action
    hiddenButton.image = NSImage(
      systemSymbolName: settings.showHidden ? "eye.slash" : "eye", accessibilityDescription: action)
    for part in [createButton, hiddenButton, refreshButton, filter, scroll, status] as [NSView] {
      part.isHidden = !settings.projectFilesExpanded
    }
    view.needsLayout = true
  }

  private func toggleOpenFiles() {
    workspace?.settings.project?.openFilesExpanded.toggle()
    updateControls()
    RecoveryManager.shared.scheduleSessionUpdate()
  }

  @objc private func toggleProjectFiles(_ sender: Any?) {
    workspace?.settings.project?.projectFilesExpanded.toggle()
    updateControls()
    RecoveryManager.shared.scheduleSessionUpdate()
    refresh()
  }

  @objc private func toggleHidden(_ sender: Any?) {
    workspace?.settings.project?.showHidden.toggle()
    updateControls()
    RecoveryManager.shared.scheduleSessionUpdate()
    refresh()
  }

  func controlTextDidChange(_ notification: Notification) {
    pendingSelection = nil
    refresh(debounce: true)
  }
  @objc private func refreshClicked(_ sender: Any?) { refresh() }
  @objc private func applicationActivated(_ note: Notification) { refresh() }

  func stop() {
    stopped = true
    generation = UUID()
    request?.cancel()
    monitor.stop()
    NotificationCenter.default.removeObserver(self)
  }

  // Only a disclosure change may reuse a listing. Always invalidate it on
  // filesystem events, hidden-file toggles or a return from search.
  private func refresh(reuse: Bool = false, debounce: Bool = false) {
    guard !stopped, let settings = workspace?.settings.project else { return }
    request?.cancel()
    let id = UUID()
    generation = id
    if !reuse { cacheValid = false }
    guard settings.projectFilesExpanded else {
      monitor.watch(root: settings.root, directories: [])
      return
    }
    let query = filter.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    let cache = cacheValid ? listing : nil
    if debounce || !query.isEmpty || listing.contents.isEmpty {
      setStatus(query.isEmpty ? "Loading…" : "Searching…")
    }
    request = Task.detached(priority: .userInitiated) { [weak self] in
      do {
        if debounce { try await Task.sleep(nanoseconds: 200_000_000) }
        try Task.checkCancellation()
        let catalog = ProjectCatalog(root: settings.root, showHidden: settings.showHidden)
        let profile = try? ProjectFolder.open(settings.root)
        let tree =
          try query.isEmpty ? catalog.listing(expanded: Set(settings.expanded), cached: cache) : nil
        let found = try query.isEmpty ? nil : catalog.search(query)
        try Task.checkCancellation()
        await self?.apply(tree: tree, found: found, profile: profile, generation: id)
      } catch is CancellationError {
        return
      } catch {
        await self?.report(error.localizedDescription, generation: id)
      }
    }
  }

  private func report(_ message: String, generation id: UUID) {
    guard id == generation else { return }
    matches = nil
    listing = ProjectCatalog.Listing()
    nodes.removeAll()
    reloading = true
    outline.reloadData()
    reloading = false
    setStatus(message)
  }

  private func setStatus(_ message: String) {
    status.stringValue = message
    status.toolTip = message
    view.needsLayout = true
  }

  private func apply(
    tree: ProjectCatalog.Listing?, found: ProjectCatalog.Matches?, profile: ProjectFolder?,
    generation id: UUID
  ) {
    guard generation == id, let workspace, let settings = workspace.settings.project else { return }
    if let profile, profile.root == settings.root, profile.name != workspace.settings.name {
      workspace.settings.name = profile.name
      workspace.home?.updateTitle()
      workspace.sidebarSettingsChanged()
    }
    let selected =
      outline.selectedRow >= 0 && outline.selectedRow < outline.numberOfRows
      ? (outline.item(atRow: outline.selectedRow) as? Node)?.entry.url : nil
    reloading = true
    if let tree {
      listing = tree
      cacheValid = true
      monitor.watch(root: settings.root, directories: Set(tree.contents.keys))
    }
    matches = found
    nodes.removeAll(keepingCapacity: true)
    outline.reloadData()
    if found == nil {
      // Reuse the same node object the data source supplies to AppKit.
      // The background listing already ordered all ancestors before children.
      for entry in listing.expandedFolders { outline.expandItem(node(for: entry)) }
    }
    let reveal = pendingSelection
    pendingSelection = nil
    if let target = reveal ?? selected, let node = nodes[target], outline.row(forItem: node) >= 0 {
      let row = outline.row(forItem: node)
      outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
      if reveal != nil { outline.scrollRowToVisible(row) }
    } else {
      outline.deselectAll(nil)
    }
    reloading = false
    if let error = tree?.errors[settings.root] ?? tree?.errors.values.first {
      setStatus(error)
    } else if let found {
      var message =
        found.truncated ? "First \(found.files.count) matches" : "\(found.files.count) matches"
      if found.skipped > 0 { message += " · \(found.skipped) skipped" }
      setStatus(message)
    } else if profile?.profileWarning != nil {
      setStatus("Cannot read project.vidar. Using folder name.")
    } else {
      setStatus(listing.contents[settings.root]?.isEmpty == true ? "Empty folder" : "")
    }
  }

  private func children(_ item: Any?) -> [ProjectEntry] {
    if let matches { return item == nil ? matches.files : [] }
    guard let url = (item as? Node)?.entry.url ?? workspace?.settings.project?.root else {
      return []
    }
    return listing.contents[url] ?? []
  }

  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
    children(item).count
  }

  func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
    let entries = children(item)
    guard entries.indices.contains(index) else { return NSObject() }
    return node(for: entries[index])
  }

  private func node(for entry: ProjectEntry) -> Node {
    if let node = nodes[entry.url] { return node }
    let node = Node(entry)
    nodes[entry.url] = node
    return node
  }

  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    (item as? Node)?.entry.kind == .folder
  }

  func outlineView(_ outlineView: NSOutlineView, shouldExpandItem item: Any) -> Bool {
    if !reloading, let node = item as? Node { setExpanded(node, true) }
    return true
  }

  func outlineView(_ outlineView: NSOutlineView, shouldCollapseItem item: Any) -> Bool {
    if !reloading, let node = item as? Node { setExpanded(node, false) }
    return true
  }

  private func setExpanded(_ node: Node, _ expanded: Bool) {
    guard let project = workspace?.settings.project, node.entry.kind == .folder else { return }
    var paths = Set(project.expanded)
    if expanded {
      guard paths.insert(node.entry.url).inserted else { return }
    } else {
      guard paths.remove(node.entry.url) != nil else { return }
    }
    workspace?.settings.project?.expanded = paths.sorted { $0.absoluteString < $1.absoluteString }
    RecoveryManager.shared.scheduleSessionUpdate()
    refresh(reuse: true)
  }

  func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any)
    -> NSView?
  {
    guard let entry = (item as? Node)?.entry else { return nil }
    let key = NSUserInterfaceItemIdentifier("ProjectFileCell")
    let cell: ProjectFileCell
    if let reused = outlineView.makeView(withIdentifier: key, owner: self) as? ProjectFileCell {
      cell = reused
    } else {
      cell = ProjectFileCell(frame: .zero)
      cell.identifier = key
    }
    let text =
      (entry.kind == .file || entry.kind == .link) && AppConstants.isTextFilename(entry.url)
    var label = entry.name
    if matches != nil, let root = workspace?.settings.project?.root {
      let relative = entry.url.deletingLastPathComponent().pathComponents.dropFirst(
        root.pathComponents.count)
      if !relative.isEmpty { label += "  —  " + relative.joined(separator: "/") }
    }
    cell.configure(entry, label: label, isText: text, isOpen: openURLs.contains(entry.url))
    return cell
  }

  private var clickedNode: Node? {
    guard outline.clickedRow >= 0, outline.clickedRow < outline.numberOfRows else { return nil }
    return outline.item(atRow: outline.clickedRow) as? Node
  }

  @objc private func openClicked(_ sender: Any?) {
    guard let node = clickedNode, let workspace else { return }
    let entry = node.entry
    switch entry.kind {
    case .folder:
      if outline.isItemExpanded(node) {
        outline.collapseItem(node)
        setExpanded(node, false)
      } else {
        outline.expandItem(node)
        setExpanded(node, true)
      }
    case .file, .link:
      if AppConstants.isSupportedDocumentURL(entry.url) {
        (NSApp.delegate as? AppDelegate)?.openDocumentURLs([entry.url], in: workspace)
      } else {
        openExternal(entry)
      }
    case .package, .unavailable:
      NSWorkspace.shared.activateFileViewerSelecting([entry.url])
    }
  }

  private func openExternal(_ entry: ProjectEntry) {
    let url = entry.url
    let service = NSWorkspace.shared
    // Never launch executable files or ambiguous links from a project tree.
    guard entry.kind == .file, !FileManager.default.isExecutableFile(atPath: url.path),
      !["command", "app", "pkg", "dmg", "workflow", "scpt"].contains(
        url.pathExtension.lowercased()),
      let app = service.urlForApplication(toOpen: url), app != Bundle.main.bundleURL,
      service.open(url)
    else {
      service.activateFileViewerSelecting([url])
      return
    }
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    fileMenu.populate(menu, entry: clickedNode?.entry)
  }

  @objc private func showCreateMenu(_ button: NSButton) {
    let menu = NSMenu(title: "New at Project Root")
    fileMenu.populate(menu, entry: nil, createOnly: true)
    menu.popUp(positioning: nil, at: .zero, in: button)
  }

  func fileOperationCompleted(_ change: ProjectFileChange, reveal: Bool) {
    guard !stopped, let workspace, var project = workspace.settings.project else { return }
    if reveal, let target = change.destination, ProjectPath.contains(target, in: project.root) {
      pendingSelection = target
      // Reveal the result even if it is in a previously collapsed directory.
      let parents = ProjectPath.parents(of: target, in: project.root)
      let paths = Set(project.expanded).union(parents)
      project.expanded = paths.sorted { $0.absoluteString < $1.absoluteString }
      if ([target] + parents).contains(where: { $0.lastPathComponent.hasPrefix(".") }) {
        project.showHidden = true
      }
      workspace.settings.project = project
      if !filter.stringValue.isEmpty { filter.stringValue = "" }
    }
    reloadDocuments()
    refresh()
  }

  // The drag pasteboard carries a short-lived token, never a file path from
  // another window or application. Validate the destination again on drop.
  func outlineView(
    _ outlineView: NSOutlineView, pasteboardWriterForItem item: Any
  ) -> NSPasteboardWriting? {
    guard let node = item as? Node, node.entry.kind == .file || node.entry.kind == .folder,
      matches == nil, !ProjectFileActions.shared.isBusy else { return nil }
    let pasteboard = NSPasteboardItem()
    let token = UUID().uuidString
    guard pasteboard.setString(token, forType: Self.dragType) else { return nil }
    drag = (token, node.entry)
    return pasteboard
  }

  private func proposedMove(_ info: NSDraggingInfo, parent item: Any?) -> ProjectFileAction? {
    guard !stopped, matches == nil, !ProjectFileActions.shared.isBusy,
      let root = workspace?.settings.project?.root, let drag,
      let source = info.draggingSource as? NSOutlineView, source === outline,
      info.draggingPasteboard.string(forType: Self.dragType) == drag.token,
      nodes[drag.entry.url]?.entry == drag.entry
    else { return nil }
    let directory: URL
    if let item {
      guard let node = item as? Node, node.entry.kind == .folder,
        nodes[node.entry.url] === node else { return nil }
      directory = node.entry.url
    } else {
      directory = root
    }
    guard ProjectPath.canMove(drag.entry.url, into: directory, root: root) else { return nil }
    return .move(drag.entry, into: directory)
  }

  func outlineView(
    _ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo,
    proposedItem item: Any?, proposedChildIndex index: Int
  ) -> NSDragOperation {
    guard proposedMove(info, parent: item) != nil else { return [] }
    // The tree stays sorted. Show a drop into the parent, never a reorder.
    outlineView.setDropItem(item, dropChildIndex: NSOutlineViewDropOnItemIndex)
    return .move
  }

  func outlineView(
    _ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo,
    item: Any?, childIndex index: Int
  ) -> Bool {
    guard let action = proposedMove(info, parent: item) else { return false }
    drag = nil
    fileMenu.run(action)
    return true
  }
}

private final class ProjectFileCell: NSTableCellView {
  private let symbol = NSImageView()
  private let label = NSTextField(labelWithString: "")

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    symbol.translatesAutoresizingMaskIntoConstraints = false
    label.translatesAutoresizingMaskIntoConstraints = false
    label.lineBreakMode = .byTruncatingMiddle
    label.font = .systemFont(ofSize: 12)
    addSubview(symbol)
    addSubview(label)
    NSLayoutConstraint.activate([
      symbol.leadingAnchor.constraint(equalTo: leadingAnchor),
      symbol.widthAnchor.constraint(equalToConstant: 16),
      symbol.heightAnchor.constraint(equalToConstant: 16),
      symbol.centerYAnchor.constraint(equalTo: centerYAnchor),
      label.leadingAnchor.constraint(equalTo: symbol.trailingAnchor, constant: 5),
      label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  required init?(coder: NSCoder) { fatalError("Programmatic cell") }

  func configure(_ entry: ProjectEntry, label text: String, isText: Bool, isOpen: Bool) {
    let folder = entry.kind == .folder
    let icon = folder ? "folder" : (isOpen ? "circle.fill" : (isText ? "doc.text" : "doc"))
    symbol.image = NSImage(systemSymbolName: icon, accessibilityDescription: isOpen ? "Open" : nil)
    symbol.contentTintColor = folder || isOpen ? .controlAccentColor : .secondaryLabelColor
    label.stringValue = text
    label.textColor = folder || isText ? .labelColor : .secondaryLabelColor
    toolTip = entry.url.path
  }
}
