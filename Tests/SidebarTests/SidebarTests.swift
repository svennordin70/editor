import AppKit
import Testing
import WorkspaceCore

@testable import VidarEditor

// Exercise the real NSOutlineView notifications and actions. Replace only
// the last step (ordering a window) to avoid stealing focus from the user.
@MainActor
@Suite("Open Files sidebar", .serialized)
struct SidebarTests {
  private final class RecordingController: NSWindowController {
    var showCount = 0
    var onShow: (() -> Void)?

    override func showWindow(_ sender: Any?) {
      showCount += 1
      onShow?()
    }
  }

  private struct Tab {
    let document: MarkdownDocument
    let controller: RecordingController
    let sidebar: OpenDocumentsSidebarViewController
    let outline: NSOutlineView

    @MainActor
    init(_ index: Int) throws {
      let document = MarkdownDocument()
      document.displayName = "File-\(index)" + (index.isMultiple(of: 2) ? ".md" : ".txt")
      let controller = RecordingController(window: NSWindow())
      document.addWindowController(controller)
      let sidebar = OpenDocumentsSidebarViewController()
      sidebar.currentDocumentProvider = { [weak document] in document }
      let scroll = try #require(sidebar.view.subviews.first { $0 is NSScrollView } as? NSScrollView)
      let outline = try #require(scroll.documentView as? NSOutlineView)
      self.document = document
      self.controller = controller
      self.sidebar = sidebar
      self.outline = outline
    }

    @MainActor
    func select(_ documents: [MarkdownDocument]) throws {
      let rows = documents.map { outline.row(forItem: $0) }
      try #require(rows.allSatisfy { $0 >= 0 })
      outline.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
    }

    @MainActor
    func activateSelection() throws {
      let action = try #require(outline.action)
      let delivered = outline.sendAction(action, to: outline.target)
      try #require(delivered)
    }
  }

  private func withTabs(_ count: Int, test: ([Tab]) throws -> Void) throws {
    _ = NSApplication.shared
    let registry = NSDocumentController.shared
    let tabs = try (0..<count).map { try Tab($0) }
    for tab in tabs {
      registry.addDocument(tab.document)
    }
    defer {
      for tab in tabs {
        tab.controller.onShow = nil
        if registry.documents.contains(where: { $0 === tab.document }) {
          registry.removeDocument(tab.document)
        }
        tab.document.removeWindowController(tab.controller)
      }
    }
    for tab in tabs {
      tab.sidebar.reloadDocuments()
    }
    try test(tabs)
  }

  @Test("Restoring circular selections never orders another window")
  func switchRepeatedly() throws {
    try withTabs(15) { tabs in
      for (index, tab) in tabs.enumerated() {
        try tab.select([tabs[(index + 1) % tabs.count].document])
        tab.sidebar.reloadDocuments()
        #expect(tab.controller.showCount == 0)
        tab.controller.onShow = { [weak sidebar = tab.sidebar] in
          sidebar?.selectCurrentDocument()
        }
      }

      for step in 0..<1500 {
        let source = tabs[step % tabs.count]
        let destination = tabs[(step + 1) % tabs.count]
        try source.select([destination.document])
        try source.activateSelection()
        try #require(
          destination.outline.selectedRow == destination.outline.row(forItem: destination.document))
      }
      for tab in tabs {
        #expect(tab.controller.showCount == 100)
      }
    }
  }

  @Test("Multi-selection survives row changes and never activates a file")
  func multipleSelection() throws {
    try withTabs(4) { tabs in
      let tab = tabs[0]
      let selected = [tabs[1].document, tabs[3].document]
      try tab.select(selected)
      NSDocumentController.shared.removeDocument(tabs[2].document)
      tab.sidebar.reloadDocuments()
      tab.sidebar.selectCurrentDocument()
      let rows = IndexSet(selected.map { tab.outline.row(forItem: $0) })
      #expect(tab.outline.selectedRowIndexes == rows)
      try tab.activateSelection()
      #expect(tabs.allSatisfy { $0.controller.showCount == 0 })
    }
  }

  @Test("The current document and a stale row from a closed tab are inert")
  func currentAndClosed() throws {
    try withTabs(2) { tabs in
      let tab = tabs[0]
      tab.sidebar.selectCurrentDocument()
      try tab.activateSelection()
      try tab.select([tabs[1].document])
      NSDocumentController.shared.removeDocument(tabs[1].document)
      try tab.activateSelection()
      #expect(tabs.allSatisfy { $0.controller.showCount == 0 })
    }
  }

  @Test("Each sidebar sees only its own group and ignores a stale row after a move")
  func scopedRows() throws {
    try withTabs(5) { tabs in
      let left = EditorWorkspace()
      let right = EditorWorkspace()
      right.settings.sortOrder = .openTime
      for (index, tab) in tabs.enumerated() {
        tab.document.workspace = index < 2 ? left : right
        tab.document.openedAt = Date(timeIntervalSince1970: Double(10 - index))
      }
      for tab in tabs { tab.sidebar.reloadDocuments() }
      #expect(tabs[0].outline.numberOfRows == 2)
      #expect(tabs[2].outline.numberOfRows == 3)
      #expect(tabs[0].outline.row(forItem: tabs[0].document) == 0)
      #expect(tabs[2].outline.row(forItem: tabs[4].document) == 0)
      #expect(tabs[2].outline.row(forItem: tabs[0].document) == -1)
      try tabs[0].select([tabs[1].document])
      tabs[1].document.workspace = right
      try tabs[0].activateSelection()
      #expect(tabs.allSatisfy { $0.controller.showCount == 0 })
      for tab in tabs { tab.sidebar.reloadDocuments() }
      #expect(tabs[0].outline.numberOfRows == 1)
      #expect(tabs[2].outline.numberOfRows == 4)
    }
  }

  @Test("A multi-tab move retains the real editor, undo manager, draft, cursor, zoom and Vim state")
  func moveNativeTabs() throws {
    _ = NSApplication.shared
    let originalSize = AppSettings.shared.rememberedWindowSize
    let auto = NSWindow.allowsAutomaticWindowTabbing
    NSWindow.allowsAutomaticWindowTabbing = true
    let windows = WindowCoordinator.shared
    let left = EditorWorkspace()
    left.settings.name = "Personal"
    let right = EditorWorkspace()
    right.settings.name = "Work"
    let docs = (0..<4).map { index -> MarkdownDocument in
      let document = MarkdownDocument()
      document.displayName = "Draft \(index)"
      document.text = "A draft with unsaved changes"
      NSDocumentController.shared.addDocument(document)
      return document
    }
    defer {
      for document in docs where document.editor != nil {
        document.updateChangeCount(.changeCleared)
        document.close()
      }
      AppSettings.shared.rememberedWindowSize = originalSize
      NSWindow.allowsAutomaticWindowTabbing = auto
    }
    for document in docs.prefix(3) { windows.show(document, in: left) }
    windows.show(docs[3], in: right)
    let editor = try #require(docs[1].editor)
    let undo = try #require(docs[1].undoManager)
    docs[1].updateChangeCount(.changeDone)
    var state = try #require(editor.tabState())
    state.cursor = 5
    state.zoom = 1.5
    state.vimEnabled = true
    editor.restoreViewState(state)

    // Reopening from a different window should only activate the original.
    windows.show(docs[1], in: right)
    #expect(docs[1].workspace === left)
    #expect(docs[1].windowControllers.count == 1)
    windows.move([docs[2], docs[1]], from: left, to: right)
    let moved = windows.snapshot()
    let group = try #require(moved.windows.first { $0.settings.id == right.settings.id })
    #expect(group.tabs.map(\.id) == [docs[3], docs[1], docs[2]].map(\.recoveryIdentifier))
    #expect(moved.windows.first { $0.settings.id == left.settings.id }?.tabs.count == 1)
    #expect(docs[1].editor === editor)
    #expect(docs[1].undoManager === undo)
    #expect(docs[1].isDocumentEdited)
    #expect(docs[1].text == "A draft with unsaved changes")
    #expect(editor.tabState()?.cursor == 5)
    #expect(editor.tabState()?.zoom == 1.5)
    #expect(editor.isVimModeEnabled)

    windows.move([docs[1], docs[2]], from: right, to: nil)
    let split = windows.snapshot()
    #expect(split.windows.count == 3)
    #expect(docs[1].workspace === docs[2].workspace)
    #expect(docs[1].workspace?.settings.name == nil)
    #expect(docs[1].editor === editor)
    let clean = try #require(docs[3].editor)
    windows.closeWindow(containing: clean)
    #expect(!windows.snapshot().windows.contains { $0.settings.id == right.settings.id })
    #expect(docs[1].isDocumentEdited)
  }

  @Test("An empty project has its own sidebar, no untitled document and one instance per folder")
  func emptyProjectLifecycle() async throws {
    _ = NSApplication.shared
    let registry = NSDocumentController.shared
    let originalSize = AppSettings.shared.rememberedWindowSize
    let windows = WindowCoordinator.shared
    let originalHistory = windows.history
    let originalCount = registry.documents.count
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("Vidar Project \(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let workspace = EditorWorkspace()
    let draft = MarkdownDocument()
    defer {
      if draft.editor != nil { draft.close() }
      if workspace.home != nil { workspace.home?.close() }
      if windows.projects.contains(where: { $0 === workspace }) { windows.homeClosed(workspace) }
      windows.history = originalHistory
      AppSettings.shared.rememberedWindowSize = originalSize
      try? FileManager.default.removeItem(at: root)
    }
    let folder = try ProjectFolder.create(at: root, name: "Test project")
    workspace.settings.setProject(folder)
    windows.registerProject(workspace)
    windows.finishProjectRestore(workspace)
    let duplicate = EditorWorkspace(settings: workspace.settings)
    windows.registerProject(duplicate)
    #expect(windows.project(at: folder.root) === workspace)
    #expect(duplicate.projectSidebar == nil)
    #expect(registry.documents.count == originalCount)
    let home = try #require(workspace.home)
    #expect(home.window?.title == "Test project")
    let sidebar = try #require(workspace.projectSidebar)
    #expect(sidebar.view.window === home.window)
    let scroll = try #require(sidebar.view.subviews.compactMap { $0 as? NSScrollView }.first)
    let tree = try #require(scroll.documentView as? NSOutlineView)
    for _ in 0..<100 where tree.numberOfRows == 0 {
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(tree.numberOfRows == 1)
    let initial = try #require(windows.snapshot().windows.first { $0.settings.id == workspace.settings.id })
    #expect(initial.tabs.isEmpty)
    registry.addDocument(draft)
    windows.show(draft, in: workspace)
    #expect(workspace.home == nil)
    #expect(draft.workspace === workspace)
    #expect(workspace.projectSidebar === sidebar)
    let panel = NSSavePanel()
    _ = draft.prepareSavePanel(panel)
    #expect(panel.directoryURL?.resolvingSymlinksInPath().path == folder.root.path)
    windows.show(draft, in: EditorWorkspace())
    #expect(draft.workspace === workspace)
    #expect(draft.windowControllers.count == 1)
    draft.close()
    for _ in 0..<100 where workspace.home == nil {
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(workspace.home != nil)
    #expect(workspace.projectSidebar === sidebar)
    #expect(registry.documents.count == originalCount)
    workspace.home?.close()
    #expect(windows.project(at: folder.root) == nil)
    #expect(windows.history.windows.first?.settings.project?.root == folder.root)
    #expect(windows.history.windows.first?.tabs.isEmpty == true)
  }

  @Test("Moving into a project preserves the existing tab and closing the project keeps the ordinary window")
  func moveToProject() throws {
    _ = NSApplication.shared
    let windows = WindowCoordinator.shared
    let originalHistory = windows.history
    let originalSize = AppSettings.shared.rememberedWindowSize
    let ordinary = EditorWorkspace()
    let project = EditorWorkspace()
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("Vidar Move \(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let first = MarkdownDocument()
    let second = MarkdownDocument()
    defer {
      for doc in [first, second] where doc.editor != nil { doc.close() }
      project.home?.close()
      if windows.projects.contains(where: { $0 === project }) { windows.homeClosed(project) }
      windows.history = originalHistory
      AppSettings.shared.rememberedWindowSize = originalSize
      try? FileManager.default.removeItem(at: root)
    }
    let folder = try ProjectFolder.open(root)
    project.settings.setProject(folder)
    for doc in [first, second] {
      NSDocumentController.shared.addDocument(doc)
      windows.show(doc, in: ordinary)
    }
    let editor = try #require(second.editor)
    windows.registerProject(project)
    windows.finishProjectRestore(project)
    windows.move([second], from: ordinary, to: project)
    #expect(second.editor === editor)
    #expect(second.workspace === project)
    #expect(first.workspace === ordinary)
    #expect(project.home == nil)
    #expect(windows.snapshot().windows.filter { $0.settings.project != nil }.count == 1)
    windows.closeWindow(containing: editor)
    #expect(windows.project(at: folder.root) == nil)
    #expect(first.editor?.isClosing == false)
    let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
    #expect(files.isEmpty)
  }
}
