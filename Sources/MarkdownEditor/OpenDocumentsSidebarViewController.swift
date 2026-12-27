// Vidar Editor

import AppKit
import WorkspaceCore

extension SidebarSortOrder {
  var displayName: String {
    switch self {
    case .alphabetical:
      return "Alphabetical"
    case .openTime:
      return "Open Time"
    }
  }
}

enum SidebarDocumentColor: String, CaseIterable {
  case none
  case blue
  case green
  case yellow
  case orange
  case red
  case purple

  var displayName: String {
    rawValue.capitalized
  }

  var backgroundColor: NSColor {
    switch self {
    case .none:
      return .clear
    case .blue:
      return NSColor(calibratedRed: 0.03, green: 0.27, blue: 0.57, alpha: 0.92)
    case .green:
      return NSColor(calibratedRed: 0.12, green: 0.45, blue: 0.22, alpha: 0.92)
    case .yellow:
      return NSColor(calibratedRed: 1.00, green: 0.82, blue: 0.25, alpha: 0.96)
    case .orange:
      return NSColor(calibratedRed: 0.90, green: 0.32, blue: 0.04, alpha: 0.94)
    case .red:
      return NSColor(calibratedRed: 0.67, green: 0.08, blue: 0.10, alpha: 0.94)
    case .purple:
      return NSColor(calibratedRed: 0.40, green: 0.10, blue: 0.57, alpha: 0.94)
    }
  }

  var foregroundColor: NSColor {
    switch self {
    case .none:
      return .labelColor
    case .yellow:
      return .black
    case .blue, .green, .orange, .red, .purple:
      return .white
    }
  }
}

final class OpenDocumentsSidebarViewController: NSViewController, NSOutlineViewDataSource,
  NSOutlineViewDelegate, NSMenuDelegate
{
  private let outlineView = OpenDocumentsOutlineView()
  private let scrollView = NSScrollView()
  private let sortButton = NSPopUpButton(frame: .zero, pullsDown: false)
  private let contextMenu = NSMenu(title: "Open File")
  private let moveMenu = NSMenu(title: "Move to Window")

  weak var projectWorkspace: EditorWorkspace?
  var toggleSection: (() -> Void)?
  private weak var sectionButton: NSButton?
  private var workspace: EditorWorkspace? { projectWorkspace ?? currentDocumentProvider?()?.workspace }

  func setExpanded(_ expanded: Bool) {
    scrollView.isHidden = !expanded
    sortButton.isHidden = !expanded
    sectionButton?.title = expanded ? "▾ Open Files" : "▸ Open Files"
    sectionButton?.setAccessibilityLabel(expanded ? "Collapse Open Files" : "Expand Open Files")
  }

  @objc private func toggleOpenSection(_ sender: Any?) { toggleSection?() }
  private var sortOrder: SidebarSortOrder { workspace?.settings.sortOrder ?? .alphabetical }
  private var documents: [MarkdownDocument] = []

  var currentDocumentProvider: (() -> MarkdownDocument?)?

  override func loadView() {
    let rootView = NSView()
    view = rootView

    configureHeader(in: rootView)
    configureOutlineView(in: rootView)
    configureContextMenu()
    reloadDocuments()
  }

  func reloadDocuments() {
    guard isViewLoaded else {
      return
    }

    let selectedIdentifiers = Set(selectedDocuments().map(\.recoveryIdentifier))
    documents = sortedDocuments()
    outlineView.reloadData()

    let selectedIndexes = IndexSet(
      documents.enumerated().compactMap { index, document in
        selectedIdentifiers.contains(document.recoveryIdentifier) ? index : nil
      })
    if selectedIndexes != outlineView.selectedRowIndexes {
      outlineView.selectRowIndexes(selectedIndexes, byExtendingSelection: false)
    }
    updateSortButtonSelection()
  }

  // The project shares its list between tabs. Only the old and new rows
  // need a weight change when the selected tab changes.
  func updateCurrentDocument(from previous: MarkdownDocument?) {
    guard isViewLoaded else { return }
    let current = currentDocumentProvider?()
    let rows = IndexSet(documents.indices.filter { documents[$0] === previous || documents[$0] === current })
    if !rows.isEmpty { outlineView.reloadData(forRowIndexes: rows, columnIndexes: IndexSet(integer: 0)) }
  }

  // The last row clicked in a sidebar may
  // belong to a different tab. Keep multi-selections intact for coloring.
  func selectCurrentDocument() {
    guard isViewLoaded, outlineView.numberOfSelectedRows <= 1,
      let current = currentDocumentProvider?(),
      let index = documents.firstIndex(where: { $0 === current }),
      index != outlineView.selectedRow
    else {
      return
    }

    outlineView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    numberOfChildrenOfItem item: Any?
  ) -> Int {
    item == nil ? documents.count : 0
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    child index: Int,
    ofItem item: Any?
  ) -> Any {
    documents[index]
  }

  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    false
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    viewFor tableColumn: NSTableColumn?,
    item: Any
  ) -> NSView? {
    guard let document = item as? MarkdownDocument else {
      return nil
    }

    let identifier = NSUserInterfaceItemIdentifier("OpenDocumentCell")
    let cell: OpenDocumentCellView
    if let reused = outlineView.makeView(withIdentifier: identifier, owner: self)
      as? OpenDocumentCellView
    {
      cell = reused
    } else {
      cell = OpenDocumentCellView(frame: .zero)
      cell.identifier = identifier
    }

    cell.configure(
      document: document,
      isCurrent: document === currentDocumentProvider?()
    )
    return cell
  }

  func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
    let rowView = OpenDocumentRowView(frame: .zero)
    if let document = item as? MarkdownDocument {
      rowView.documentColor = document.sidebarColor
    }
    return rowView
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    guard menu === contextMenu else {
      return
    }

    let clickedRow = outlineView.clickedRow
    if clickedRow >= 0, !outlineView.selectedRowIndexes.contains(clickedRow) {
      outlineView.selectRowIndexes(IndexSet(integer: clickedRow), byExtendingSelection: false)
    }
    moveMenu.autoenablesItems = false
    moveMenu.removeAllItems()
    guard let workspace else { return }
    let choices = WindowCoordinator.shared.destinations(excluding: workspace)
    for (name, target) in choices {
      let item = moveMenu.addItem(
        withTitle: name, action: #selector(moveSelection(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = target
    }
    if !choices.isEmpty { moveMenu.addItem(.separator()) }
    let newItem = moveMenu.addItem(
      withTitle: "New Window", action: #selector(moveSelection(_:)), keyEquivalent: "")
    newItem.target = self
    newItem.isEnabled = projectWorkspace != nil || outlineView.numberOfSelectedRows < documents.count
  }

  @objc private func moveSelection(_ sender: NSMenuItem) {
    guard let workspace else { return }
    WindowCoordinator.shared.move(
      selectedDocuments(), from: workspace, to: sender.representedObject as? EditorWorkspace)
  }

  private func configureHeader(in rootView: NSView) {
    let titleLabel = NSTextField(labelWithString: "Open Files")
    titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
    titleLabel.textColor = .secondaryLabelColor
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    sortButton.removeAllItems()
    for order in SidebarSortOrder.allCases {
      sortButton.addItem(withTitle: order.displayName)
      sortButton.lastItem?.representedObject = order.rawValue
    }
    sortButton.controlSize = .small
    sortButton.font = NSFont.systemFont(ofSize: 11)
    sortButton.target = self
    sortButton.action = #selector(sortOrderChanged(_:))
    sortButton.translatesAutoresizingMaskIntoConstraints = false
    updateSortButtonSelection()

    let heading: NSView
    if toggleSection != nil {
      let button = NSButton(title: "▾ Open Files", target: self, action: #selector(toggleOpenSection(_:)))
      button.isBordered = false
      button.font = titleLabel.font
      button.translatesAutoresizingMaskIntoConstraints = false
      button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      sectionButton = button
      heading = button
    } else {
      heading = titleLabel
    }
    rootView.addSubview(heading)
    rootView.addSubview(sortButton)

    NSLayoutConstraint.activate([
      heading.leadingAnchor.constraint(equalTo: rootView.leadingAnchor, constant: 10),
      heading.trailingAnchor.constraint(
        lessThanOrEqualTo: sortButton.leadingAnchor, constant: -6),
      heading.centerYAnchor.constraint(equalTo: sortButton.centerYAnchor),

      sortButton.topAnchor.constraint(equalTo: rootView.topAnchor, constant: 7),
      sortButton.trailingAnchor.constraint(equalTo: rootView.trailingAnchor, constant: -8),
      sortButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 104),
    ])
  }

  private func configureOutlineView(in rootView: NSView) {
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("OpenDocuments"))
    column.resizingMask = .autoresizingMask
    outlineView.addTableColumn(column)
    outlineView.outlineTableColumn = column
    outlineView.headerView = nil
    outlineView.rowSizeStyle = .small
    outlineView.selectionHighlightStyle = .regular
    outlineView.allowsEmptySelection = true
    outlineView.allowsMultipleSelection = true
    outlineView.allowsColumnResizing = false
    outlineView.allowsColumnReordering = false
    outlineView.indentationPerLevel = 12
    outlineView.dataSource = self
    outlineView.delegate = self
    // Selection notifications also fire during reload, sorting and context
    // menus. Only a user action may change the key window.
    outlineView.target = self
    outlineView.action = #selector(activateSelection(_:))

    scrollView.documentView = outlineView
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.borderType = .noBorder
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    rootView.addSubview(scrollView)

    NSLayoutConstraint.activate([
      scrollView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
      scrollView.topAnchor.constraint(equalTo: sortButton.bottomAnchor, constant: 7),
      scrollView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
    ])
  }

  private func configureContextMenu() {
    contextMenu.delegate = self

    let colorItem = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")
    let colorMenu = NSMenu(title: "Color")
    for color in SidebarDocumentColor.allCases {
      let item = NSMenuItem(
        title: color.displayName,
        action: #selector(applyDocumentColor(_:)),
        keyEquivalent: ""
      )
      item.target = self
      item.representedObject = color.rawValue
      colorMenu.addItem(item)
    }
    colorItem.submenu = colorMenu
    contextMenu.addItem(colorItem)
    let moveItem = NSMenuItem(title: "Move to Window", action: nil, keyEquivalent: "")
    moveItem.submenu = moveMenu
    contextMenu.addItem(moveItem)
    outlineView.menu = contextMenu
  }

  @objc private func sortOrderChanged(_ sender: NSPopUpButton) {
    guard let rawValue = sender.selectedItem?.representedObject as? String,
      let order = SidebarSortOrder(rawValue: rawValue)
    else {
      return
    }

    workspace?.settings.sortOrder = order
    workspace?.sidebarSettingsChanged()
  }

  @objc private func applyDocumentColor(_ sender: NSMenuItem) {
    guard let rawValue = sender.representedObject as? String,
      let color = SidebarDocumentColor(rawValue: rawValue)
    else {
      return
    }

    let selected = selectedDocuments()
    guard !selected.isEmpty else {
      return
    }

    for document in selected {
      document.setSidebarColor(color)
    }

    let rows = outlineView.selectedRowIndexes
    outlineView.reloadData(forRowIndexes: rows, columnIndexes: IndexSet(integer: 0))
  }

  private func sortedDocuments() -> [MarkdownDocument] {
    let source = workspace
    let openDocuments = NSDocumentController.shared.documents.compactMap { $0 as? MarkdownDocument }
      .filter { $0.workspace === source && $0.editor?.isClosing != true }
    switch sortOrder {
    case .alphabetical:
      return openDocuments.sorted { first, second in
        let comparison = first.sidebarDisplayName.localizedCaseInsensitiveCompare(
          second.sidebarDisplayName
        )
        if comparison == .orderedSame {
          return first.openedAt < second.openedAt
        }
        return comparison == .orderedAscending
      }
    case .openTime:
      return openDocuments.sorted { first, second in
        if first.openedAt == second.openedAt {
          return first.sidebarDisplayName.localizedCaseInsensitiveCompare(second.sidebarDisplayName)
            == .orderedAscending
        }
        return first.openedAt < second.openedAt
      }
    }
  }

  private func selectedDocuments() -> [MarkdownDocument] {
    outlineView.selectedRowIndexes.compactMap { index in
      guard documents.indices.contains(index) else {
        return nil
      }
      return documents[index]
    }
  }

  @objc private func activateSelection(_ sender: NSOutlineView) {
    let modifiers = NSApp.currentEvent?.modifierFlags ?? []
    guard modifiers.isDisjoint(with: [.command, .shift, .control]),
      sender.numberOfSelectedRows == 1,
      documents.indices.contains(sender.selectedRow)
    else {
      return
    }

    let document = documents[sender.selectedRow]
    // A close can precede the next list refresh. Never recreate a closed
    // window from an out-of-date row or ask the current window to refocus.
    guard document !== currentDocumentProvider?(), document.workspace === workspace,
      document.editor?.isClosing != true,
      NSDocumentController.shared.documents.contains(where: { $0 === document }),
      let controller = document.windowControllers.first,
      controller.window?.isKeyWindow != true
    else {
      return
    }

    controller.showWindow(nil)
  }

  private func updateSortButtonSelection() {
    guard isViewLoaded else {
      return
    }

    let rawValue = sortOrder.rawValue
    if let index = sortButton.itemArray.firstIndex(where: {
      ($0.representedObject as? String) == rawValue
    }) {
      sortButton.selectItem(at: index)
    }
  }
}

private final class OpenDocumentsOutlineView: NSOutlineView {
  override func keyDown(with event: NSEvent) {
    let previousSelection = selectedRowIndexes
    super.keyDown(with: event)

    // Preserve keyboard navigation without observing programmatic selection.
    if let action, window?.isKeyWindow == true, selectedRowIndexes != previousSelection,
      event.modifierFlags.isDisjoint(with: [.command, .shift, .control])
    {
      _ = sendAction(action, to: target)
    }
  }
}

private final class OpenDocumentCellView: NSTableCellView {
  private let iconView = NSImageView()
  private let nameField = NSTextField(labelWithString: "")

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    configureLayout()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func configure(document: MarkdownDocument, isCurrent: Bool) {
    nameField.stringValue = document.sidebarDisplayName
    nameField.textColor = document.sidebarColor.foregroundColor
    nameField.font = NSFont.systemFont(
      ofSize: 12,
      weight: isCurrent ? .semibold : .regular
    )
    toolTip = document.fileURL?.path ?? document.sidebarDisplayName

    let symbolName = document.usesMarkdownHighlighting ? "doc.richtext" : "doc.text"
    iconView.image = NSImage(
      systemSymbolName: symbolName,
      accessibilityDescription: document.sidebarDisplayName
    )
    iconView.contentTintColor = document.sidebarColor.foregroundColor
  }

  private func configureLayout() {
    iconView.translatesAutoresizingMaskIntoConstraints = false
    iconView.imageScaling = .scaleProportionallyDown
    nameField.translatesAutoresizingMaskIntoConstraints = false
    nameField.lineBreakMode = .byTruncatingMiddle
    nameField.maximumNumberOfLines = 1

    addSubview(iconView)
    addSubview(nameField)

    NSLayoutConstraint.activate([
      iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 15),
      iconView.heightAnchor.constraint(equalToConstant: 15),

      nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
      nameField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      nameField.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }
}

private final class OpenDocumentRowView: NSTableRowView {
  var documentColor: SidebarDocumentColor = .none

  override func drawBackground(in dirtyRect: NSRect) {
    if documentColor == .none {
      super.drawBackground(in: dirtyRect)
      return
    }

    documentColor.backgroundColor.setFill()
    NSBezierPath(rect: bounds).fill()
  }

  override func drawSelection(in dirtyRect: NSRect) {
    guard selectionHighlightStyle != .none else {
      return
    }

    let selectionColor = NSColor.controlAccentColor.withAlphaComponent(0.34)
    selectionColor.setFill()
    NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 1), xRadius: 4, yRadius: 4).fill()
  }
}
