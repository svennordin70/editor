// Vidar Editor

import AppKit

private enum HelpPage: Int, CaseIterable {
  case appShortcuts
  case projects
  case outlineMode
  case vimKeys

  var title: String {
    switch self {
    case .appShortcuts:
      return "App & Shortcuts"
    case .projects:
      return "Projects"
    case .outlineMode:
      return "Outline Mode"
    case .vimKeys:
      return "Vim Keys"
    }
  }
}

final class HelpWindowController: NSWindowController, NSOutlineViewDataSource, NSOutlineViewDelegate
{
  private static let preferredContentSize = NSSize(width: 960, height: 680)
  private static let minimumContentSize = NSSize(width: 640, height: 430)
  private let outlineView = NSOutlineView()
  private let contentTextView = NSTextView()
  private let contentScrollView = NSScrollView()
  private var selectedPage: HelpPage = .appShortcuts

  init() {
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: Self.preferredContentSize),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )

    super.init(window: window)
    window.title = "\(AppConstants.applicationName) Help"
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    window.contentMinSize = Self.minimumContentSize
    configureContent()
    select(page: .appShortcuts)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func showWindow(_ sender: Any?) {
    // Use the editor's display and include the title bar in the fit. Opening
    // another help topic in a visible window should leave a user's resize alone.
    if let window, !window.isVisible, !window.isMiniaturized,
      let screen = NSApp.keyWindow?.screen ?? NSApp.mainWindow?.screen ?? NSScreen.main
    {
      let preferred = window.frameRect(
        forContentRect: NSRect(origin: .zero, size: Self.preferredContentSize))
      let frame = Self.openingFrame(preferred: preferred.size, visible: screen.visibleFrame)
      let available = window.contentRect(forFrameRect: frame).size
      window.contentMinSize = NSSize(
        width: min(Self.minimumContentSize.width, available.width),
        height: min(Self.minimumContentSize.height, available.height))
      window.setFrame(frame, display: false)
      window.contentView?.layoutSubtreeIfNeeded()
      scrollToStart()
    }
    super.showWindow(sender)
    NSApp.activate(ignoringOtherApps: true)
  }

  static func openingFrame(preferred: NSSize, visible: NSRect) -> NSRect {
    let area = visible.insetBy(dx: min(20, visible.width * 0.05), dy: min(20, visible.height * 0.05))
    let width = min(preferred.width, area.width)
    let height = min(preferred.height, area.height)
    return NSRect(
      x: (area.midX - width / 2).rounded(), y: (area.midY - height / 2).rounded(),
      width: width, height: height)
  }

  func showVimKeys() {
    show(page: .vimKeys)
  }

  func showAppShortcuts() {
    show(page: .appShortcuts)
  }

  func showOutlineHelp() {
    show(page: .outlineMode)
  }

  private func show(page: HelpPage) {
    select(page: page)
    showWindow(nil)
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    numberOfChildrenOfItem item: Any?
  ) -> Int {
    item == nil ? HelpPage.allCases.count : 0
  }

  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    false
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    child index: Int,
    ofItem item: Any?
  ) -> Any {
    NSNumber(value: index)
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    viewFor tableColumn: NSTableColumn?,
    item: Any
  ) -> NSView? {
    guard let number = item as? NSNumber,
      HelpPage.allCases.indices.contains(number.intValue)
    else {
      return nil
    }

    let identifier = NSUserInterfaceItemIdentifier("HelpPageCell")
    let cell =
      outlineView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView
      ?? NSTableCellView()
    cell.identifier = identifier

    let label: NSTextField
    if let existing = cell.textField {
      label = existing
    } else {
      label = NSTextField(labelWithString: "")
      label.translatesAutoresizingMaskIntoConstraints = false
      label.lineBreakMode = .byTruncatingTail
      cell.addSubview(label)
      cell.textField = label
      NSLayoutConstraint.activate([
        label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
        label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
        label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
      ])
    }

    label.stringValue = HelpPage.allCases[number.intValue].title
    return cell
  }

  func outlineViewSelectionDidChange(_ notification: Notification) {
    let row = outlineView.selectedRow
    guard HelpPage.allCases.indices.contains(row) else {
      return
    }

    let page = HelpPage.allCases[row]
    guard page != selectedPage else { return }
    selectedPage = page
    updateContent()
  }

  private func configureContent() {
    guard let contentView = window?.contentView else {
      return
    }

    let splitView = NSSplitView(frame: contentView.bounds)
    splitView.isVertical = true
    splitView.dividerStyle = .thin
    splitView.translatesAutoresizingMaskIntoConstraints = false

    let sidebarScrollView = NSScrollView()
    sidebarScrollView.hasVerticalScroller = true
    sidebarScrollView.hasHorizontalScroller = false
    sidebarScrollView.horizontalScrollElasticity = .none
    sidebarScrollView.autohidesScrollers = true
    sidebarScrollView.borderType = .noBorder

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("HelpPages"))
    column.title = "Help"
    column.resizingMask = .autoresizingMask
    outlineView.addTableColumn(column)
    outlineView.outlineTableColumn = column
    outlineView.headerView = nil
    outlineView.rowHeight = 28
    outlineView.style = .sourceList
    outlineView.dataSource = self
    outlineView.delegate = self
    outlineView.backgroundColor = .windowBackgroundColor

    contentScrollView.hasVerticalScroller = true
    contentScrollView.hasHorizontalScroller = false
    contentScrollView.horizontalScrollElasticity = .none
    contentScrollView.autohidesScrollers = true
    contentScrollView.borderType = .noBorder

    let sidebarContainer = NSView()
    sidebarContainer.addSubview(sidebarScrollView)
    sidebarScrollView.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      sidebarScrollView.leadingAnchor.constraint(equalTo: sidebarContainer.leadingAnchor),
      sidebarScrollView.trailingAnchor.constraint(equalTo: sidebarContainer.trailingAnchor),
      sidebarScrollView.topAnchor.constraint(equalTo: sidebarContainer.topAnchor),
      sidebarScrollView.bottomAnchor.constraint(equalTo: sidebarContainer.bottomAnchor),
      sidebarContainer.widthAnchor.constraint(equalToConstant: 190),
    ])

    let contentContainer = NSView()
    contentContainer.addSubview(contentScrollView)
    contentScrollView.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      contentScrollView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
      contentScrollView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
      contentScrollView.topAnchor.constraint(equalTo: contentContainer.topAnchor),
      contentScrollView.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
    ])

    splitView.addArrangedSubview(sidebarContainer)
    splitView.addArrangedSubview(contentContainer)
    contentView.addSubview(splitView)

    NSLayoutConstraint.activate([
      splitView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      splitView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      splitView.topAnchor.constraint(equalTo: contentView.topAnchor),
      splitView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])

    // Start both document views at their clip views' actual widths. The
    // width autoresizing mask preserves any initial difference on every resize.
    contentView.layoutSubtreeIfNeeded()
    let sidebarSize = sidebarScrollView.contentView.bounds.size
    outlineView.frame = NSRect(origin: .zero, size: sidebarSize)
    outlineView.autoresizingMask = [.width]
    column.width = sidebarSize.width
    sidebarScrollView.documentView = outlineView
    outlineView.reloadData()
    window?.initialFirstResponder = outlineView
    configureReadingPane()
  }

  private func configureReadingPane() {
    let viewport = contentScrollView.contentView.bounds.size
    let inset = NSSize(width: 24, height: 24)
    contentTextView.isEditable = false
    contentTextView.isSelectable = true
    contentTextView.isRichText = true
    contentTextView.drawsBackground = false
    contentTextView.minSize = .zero
    contentTextView.maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    contentTextView.isHorizontallyResizable = false
    contentTextView.isVerticallyResizable = true
    contentTextView.frame = NSRect(origin: .zero, size: viewport)
    contentTextView.autoresizingMask = [.width]
    contentTextView.textContainerInset = inset
    if let container = contentTextView.textContainer {
      container.lineFragmentPadding = 0
      container.heightTracksTextView = false
      container.containerSize = NSSize(
        width: max(1, viewport.width - 2 * inset.width), height: CGFloat.greatestFiniteMagnitude)
      container.widthTracksTextView = true
    }
    contentScrollView.documentView = contentTextView
  }

  private func select(page: HelpPage) {
    selectedPage = page
    guard let row = HelpPage.allCases.firstIndex(of: page) else {
      return
    }
    outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    updateContent()
  }

  private func updateContent() {
    let content: NSAttributedString
    switch selectedPage {
    case .appShortcuts:
      content = appHelp()
    case .projects:
      content = projectHelp()
    case .outlineMode:
      content = outlineHelp()
    case .vimKeys:
      content = vimHelp()
    }

    contentTextView.textStorage?.setAttributedString(content)
    contentTextView.setSelectedRange(NSRange(location: 0, length: 0))
    scrollToStart()
  }

  private func scrollToStart() {
    // Revealing the first glyph can leave the leading and top padding offscreen.
    let clip = contentScrollView.contentView
    clip.scroll(to: .zero)
    contentScrollView.reflectScrolledClipView(clip)
  }

  private func vimHelp() -> NSAttributedString {
    let builder = HelpTextBuilder()
    builder.title("Vim Keys")
    builder.paragraph(
      "Toggle Vim mode with ⇧⌘V or the Vim toolbar button. Vim mode is off by default and is maintained independently for each editor window."
    )

    builder.heading("Modes")
    builder.keyRows([
      ("i", "Insert before the cursor"),
      ("a", "Insert after the cursor"),
      ("I", "Insert at the first nonblank character"),
      ("A", "Insert at the end of the line"),
      ("o", "Open a line below and enter Insert mode"),
      ("O", "Open a line above and enter Insert mode"),
      ("v", "Visual character mode"),
      ("V", "Visual line mode"),
      ("Ctrl-V", "Visual block mode"),
      ("Esc / Ctrl-[", "Return to Normal mode"),
      (":", "Open the Vim command line"),
    ])

    builder.heading("Movement")
    builder.keyRows([
      ("h", "Move left"),
      ("j", "Move down"),
      ("k", "Move up"),
      ("l", "Move right"),
      ("0", "Beginning of line"),
      ("$", "End of line"),
      ("H", "Top visible line"),
      ("M", "Middle visible line"),
      ("L", "Bottom visible line"),
      ("gg", "First line"),
      ("G", "Last line"),
      ("nG", "Go to line n, for example 125G"),
      ("[[", "Previous Vim-style section"),
      ("]]", "Next Vim-style section"),
    ])

    builder.heading("Editing")
    builder.keyRows([
      ("x", "Delete character under/after cursor"),
      ("X", "Delete character before cursor"),
      ("yy", "Yank line to the macOS clipboard"),
      ("dd", "Delete line to the macOS clipboard"),
      ("p", "Paste after cursor/current line"),
      ("P", "Paste before cursor/current line"),
      ("d$", "Delete through end of line"),
      ("dG", "Delete through end of document"),
      ("y$", "Yank through end of line"),
      ("yG", "Yank through end of document"),
      ("u", "Undo using the native macOS undo manager"),
      ("Ctrl-R", "Redo using the native macOS undo manager"),
      ("=", "Indent/format an implemented range"),
      ("gg=G", "Reindent the complete document"),
    ])

    builder.heading("Counts")
    builder.paragraph(
      "Counts work with common motions and operators. Examples include 5j, 10l, 3x, 3dd, 2yy, 4p, 12G, and combined operator counts such as 2d3j."
    )

    builder.heading("Visual mode")
    builder.paragraph(
      "Character, line, and block Visual modes support implemented movement commands, counts, delete, yank, paste, and = formatting. Yanks and deletes use the macOS system clipboard so text can move between \(AppConstants.applicationName) and other applications."
    )

    builder.heading("Colon commands")
    builder.keyRows([
      (":w", "Save the current document"),
      (":q", "Close only the current document; normal unsaved-change protection applies"),
      (":wq", "Save and close only the current document"),
      (":q!", "Close only the current document without saving changes"),
    ])

    builder.heading("Not yet implemented")
    builder.paragraph(
      "Vim search commands /, n, and N are intentionally deferred to a later version. Vim mode is a focused implementation rather than a complete Vim emulator."
    )
    return builder.result
  }

  private func outlineHelp() -> NSAttributedString {
    let builder = HelpTextBuilder()
    builder.title("Outline Mode")
    builder.paragraph(
      "Outline mode creates literal hierarchical numbering in the document, such as 1., 1.1, 1.1.1, and 2. The numbering is plain text and remains readable in any text editor."
    )

    builder.heading("Controls")
    builder.keyRows([
      (
        "⌘L",
        "Start or stop Outline mode. Starting it converts the current line into an outline heading."
      ),
      (
        "⌘I",
        "Indent the current heading one level when the hierarchy allows it; descendants move with it."
      ),
      ("⌘U", "Outdent the current heading one level; descendants move with it."),
      (
        "Return",
        "While Outline mode is active on an outline heading, create the next sibling heading."
      ),
    ])

    builder.heading("Automatic numbering")
    builder.paragraph(
      "Outline operations automatically renumber later headings in the same outline while leaving ordinary body-text lines unchanged. Indenting or outdenting a heading treats its nested descendants as a subtree."
    )

    builder.heading("Body text")
    builder.paragraph(
      "Only lines with recognized hierarchical number prefixes are outline headings. Ordinary lines remain body text. Clicking an existing outline heading does not automatically enable Outline mode; use ⌘L or the toolbar button."
    )

    builder.heading("Settings")
    builder.paragraph(
      "Indent outline sublevels is off by default. When enabled, each nested level receives four additional leading spaces when that outline is edited by the outline tools. Blank line between outline items is on by default and can also be changed in Settings."
    )
    return builder.result
  }

  private func projectHelp() -> NSAttributedString {
    let builder = HelpTextBuilder()
    builder.title("Projects")
    builder.heading("Start with a folder")
    builder.paragraph(
      "Use File → Open Project Folder (⇧⌘O) to browse any folder without adding files. Opening the same folder again brings its window forward. Use ⇧⌘N for a separate ordinary window."
    )
    builder.paragraph(
      "File → New Project lets you choose or create a folder and enter an optional name. It creates a visible project.vidar file. Vidar keeps existing files intact. A blank name uses the folder name. Double-click project.vidar in Project Files to edit its JSON name."
    )
    builder.heading("Browse and open")
    builder.paragraph(
      "Open Files shows tabs in this window. Project Files shows the folder tree. Click either heading to collapse it. Double-click a file to open it or switch to its existing tab. A colored dot marks an open file. Dimmed items open in their usual application or appear in Finder."
    )
    builder.paragraph(
      "Type part of a filename to look inside subfolders. Clear the filter to return to the tree. Use the eye to include hidden items and the circular arrow to refresh. Right-click a row for Reveal in Finder."
    )
    builder.heading("Manage project files")
    builder.paragraph(
      "Click + beside Project Files to create a file or folder at the top level. Right-click a folder to create an item inside it. Right-click a file to create an item alongside it. A new text file opens for editing."
    )
    builder.paragraph(
      "Right-click an item to rename it or copy its full path or its path relative to the project folder. Duplicate makes a separate file and includes any edits you have not saved."
    )
    builder.paragraph(
      "Clear the filename filter, then drag one file or folder onto a folder in the same project to move it on disk. Drop at the top level to move it back. Open tabs follow the move in every window."
    )
    builder.paragraph(
      "Move to Trash asks for confirmation and includes everything in a selected folder. Saved tabs close after the move. Edited tabs stay open as drafts. Use Save to choose a new location."
    )
    builder.heading("Save and return")
    builder.paragraph(
      "New documents start in the project folder when you save. You can open and save files elsewhere. Moving tabs between windows leaves the files on disk in place."
    )
    builder.keyRows([
      ("⌘W", "Close a tab. After the last tab, the project stays open."),
      ("⇧⌘W", "Close the project window and review unsaved changes."),
      ("⌥⌘S", "Show or hide the sidebar while editing."),
    ])
    builder.paragraph(
      "File → Open Recent Project brings back the saved files you left open when closing that window. Quit with a project open to restore it on launch. Vidar stores your tabs and sidebar settings locally."
    )
    return builder.result
  }

  private func appHelp() -> NSAttributedString {
    let builder = HelpTextBuilder()
    builder.title("App & Keyboard Shortcuts")
    builder.paragraph(
      "\(AppConstants.applicationName) is a native UTF-8 Markdown and plain-text editor for macOS. It supports Markdown files, common source-code and script formats, multiple documents, recovery copies, and optional Vim keyboard behavior."
    )

    builder.heading("File")
    builder.keyRows([
      ("⌘N", "New document in this window"),
      ("⌘T", "New tab in this window"),
      ("⇧⌘N", "New independent window"),
      ("⌘O", "Open one or more supported text files"),
      ("⇧⌘O", "Open a project folder"),
      ("⌘S", "Save"),
      ("⇧⌘S", "Save As"),
      ("⌘P", "Print using the standard macOS Print panel"),
      ("⌘W", "Close current tab"),
      ("⇧⌘W", "Close all tabs in this window"),
      ("⌘Q", "Quit \(AppConstants.applicationName)"),
    ])

    builder.heading("Editing")
    builder.keyRows([
      ("⌘Z", "Undo"),
      ("⇧⌘Z", "Redo"),
      ("⌘X", "Cut"),
      ("⌘C", "Copy"),
      ("⌘V", "Paste"),
      ("⌘A", "Select All"),
      ("⌘K", "Insert a Markdown link"),
      ("⌘L", "Start or stop Outline mode"),
      ("⌘I", "Indent the current outline heading and its subtree"),
      ("⌘U", "Outdent the current outline heading and its subtree"),
      ("⌘F", "Find"),
      ("⌥⌘F", "Find and Replace"),
      ("⌘G", "Find Next"),
      ("⇧⌘G", "Find Previous"),
    ])

    builder.heading("View")
    builder.keyRows([
      ("⌘+", "Zoom In"),
      ("⌘-", "Zoom Out"),
      ("⌘0", "Actual Size"),
      ("⌥⌘S", "Toggle Open Files sidebar"),
      ("⇧⌘V", "Toggle Vim mode"),
      ("⌃⌘F", "Enter or leave Full Screen"),
      ("⇧⌘\\", "Show All Tabs"),
      ("⌥⌘T", "Show or hide the toolbar"),
    ])

    builder.heading("Toolbar")
    builder.paragraph(
      "The compact toolbar provides New Tab, Open, Save, Undo/Redo, Cut/Copy/Paste, Find, Link, Zoom Out/In, Center Current Line, Line Numbers, Outline Mode, Outline Indent/Outdent, Open Files Sidebar, and Vim Mode controls. The toolbar is customizable from View → Customize Toolbar."
    )

    builder.heading("Links")
    builder.keyRows([
      ("⌘-click", "Open a Markdown link or bare URL in the default browser"),
      ("⌘K", "Create a Markdown link around the current selection"),
    ])

    builder.heading("Independent windows")
    builder.paragraph(
      "In an ordinary window, use Window → Name Window to label a group of tabs. Leave the name blank to clear it. The name appears in the status bar and Window menu. Opening a file that is already open switches to its existing tab."
    )
    builder.heading("Open Files sidebar")
    builder.paragraph(
      "Each window lists its own files. The sidebar appears automatically in projects and with a second tab in ordinary windows until you toggle it manually. Sort by filename or open time. Right-click one or more files to assign a color or use Move to Window. You can also drag tabs between windows."
    )

    builder.heading("Documents and recovery")
    builder.paragraph(
      "Quit to restore open windows, tab order, active tabs and positions on your next launch. Windows you close first stay closed. Modified saved documents and new unsaved documents can receive periodic recovery copies without overwriting the original file. Recovery is enabled by default at a five-minute interval and is configurable in Settings."
    )

    builder.heading("Appearance")
    builder.paragraph(
      "Settings provide Light, Dark, and Custom themes, configurable foreground/background colors, font and font size, word wrap, outline spacing options, and recovery options. Fira Code is the preferred default font with a system monospaced fallback."
    )

    builder.heading("Status bar")
    builder.paragraph(
      "The status bar shows word count, character count, saved/modified state, line count, current line and column, selection counts, file size, encoding, and the current Vim mode when Vim mode is enabled."
    )
    return builder.result
  }
}

private final class HelpTextBuilder {
  private let value = NSMutableAttributedString(string: "")
  private let paragraphStyle: NSMutableParagraphStyle = {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byWordWrapping
    style.paragraphSpacing = 9
    style.lineSpacing = 2
    return style
  }()

  var result: NSAttributedString {
    NSAttributedString(attributedString: value)
  }

  func title(_ text: String) {
    append(
      text + "\n",
      font: NSFont.systemFont(ofSize: 24, weight: .bold),
      color: .labelColor,
      spacingAfter: 14
    )
  }

  func heading(_ text: String) {
    append(
      text + "\n",
      font: NSFont.systemFont(ofSize: 16, weight: .semibold),
      color: .labelColor,
      spacingBefore: 8,
      spacingAfter: 6
    )
  }

  func paragraph(_ text: String) {
    append(
      text + "\n",
      font: NSFont.systemFont(ofSize: 13),
      color: .labelColor,
      spacingAfter: 10
    )
  }

  func keyRows(_ rows: [(String, String)]) {
    // A hanging indent keeps wrapped lines in the description column.
    let descriptionStart: CGFloat = 120
    let keyStyle = NSMutableParagraphStyle()
    keyStyle.lineBreakMode = .byWordWrapping
    keyStyle.firstLineHeadIndent = 0
    keyStyle.headIndent = descriptionStart
    keyStyle.tabStops = [NSTextTab(textAlignment: .left, location: descriptionStart, options: [:])]
    keyStyle.defaultTabInterval = descriptionStart
    keyStyle.paragraphSpacing = 4

    for (key, description) in rows {
      let line = NSMutableAttributedString()

      line.append(
        NSAttributedString(
          string: key,
          attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .semibold),
            .foregroundColor: NSColor.controlAccentColor,
            .paragraphStyle: keyStyle,
          ]
        ))
      line.append(
        NSAttributedString(
          string: "\t\(description)\n",
          attributes: [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: keyStyle,
          ]
        ))
      value.append(line)
    }

    value.append(NSAttributedString(string: "\n"))
  }

  private func append(
    _ text: String,
    font: NSFont,
    color: NSColor,
    spacingBefore: CGFloat = 0,
    spacingAfter: CGFloat = 0
  ) {
    let style = paragraphStyle.mutableCopy() as! NSMutableParagraphStyle
    style.paragraphSpacingBefore = spacingBefore
    style.paragraphSpacing = spacingAfter
    value.append(
      NSAttributedString(
        string: text,
        attributes: [
          .font: font,
          .foregroundColor: color,
          .paragraphStyle: style,
        ]
      ))
  }
}
