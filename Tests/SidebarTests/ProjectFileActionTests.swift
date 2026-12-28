import AppKit
import Testing
import WorkspaceCore

@testable import VidarEditor

// Keep these in the serialized suite that owns the shared document registry.
extension SidebarTests {
  @Test("An empty project offers creation, and folder, file and link menus are distinct")
  func projectFileMenus() throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("Menu \(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let workspace = EditorWorkspace()
    workspace.settings.setProject(try ProjectFolder.open(root))
    let commands = ProjectFileMenu(workspace: workspace)
    let menu = NSMenu(title: "Test")
    commands.populate(menu, entry: nil, createOnly: true)
    #expect(menu.items.map(\.title) == ["New File…", "New Folder…"])
    let file = root.appendingPathComponent("hello.txt")
    try Data().write(to: file)
    try FileManager.default.createDirectory(
      at: root.appendingPathComponent("folder"), withIntermediateDirectories: false)
    try FileManager.default.createSymbolicLink(
      at: root.appendingPathComponent("alias"), withDestinationURL: file)
    let items = try ProjectCatalog(root: root, showHidden: false).children(of: root)
    #expect(items.count == 3)
    for entry in items {
      commands.populate(menu, entry: entry)
      let titles = menu.items.map(\.title)
      #expect(titles.contains("Copy Full Path"))
      #expect(titles.contains("Copy Relative Path"))
      #expect(titles.contains("Reveal in Finder"))
      #expect(titles.contains("Duplicate") == (entry.kind == .file))
      #expect(titles.contains("Rename…") == (entry.kind != .link))
      #expect(titles.contains("Move to Trash…") == (entry.kind != .link))
    }
    commands.populate(menu, entry: nil)
    #expect(menu.item(withTitle: "Move to Trash…") == nil)
    #expect(menu.item(withTitle: "Rename…") == nil)
  }

  @Test("Move and Trash affect the right documents across project and independent windows")
  func projectChangesAcrossWindows() async throws {
    _ = NSApplication.shared
    let windows = WindowCoordinator.shared
    let registry = NSDocumentController.shared
    let originalHistory = windows.history
    let originalSize = AppSettings.shared.rememberedWindowSize
    let project = EditorWorkspace()
    let ordinary = EditorWorkspace()
    let temp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("Vidar actions \(UUID().uuidString)", isDirectory: true)
    let root = temp.appendingPathComponent("Project", isDirectory: true)
    let dir = root.appendingPathComponent("Notes", isDirectory: true)
    let bin = temp.appendingPathComponent("Test Trash", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let dirty = MarkdownDocument()
    let clean = MarkdownDocument()
    defer {
      for doc in [clean, dirty] where registry.documents.contains(where: { $0 === doc }) {
        doc.updateChangeCount(.changeCleared)
        doc.close()
      }
      project.home?.close()
      if windows.projects.contains(where: { $0 === project }) { windows.homeClosed(project) }
      windows.history = originalHistory
      AppSettings.shared.rememberedWindowSize = originalSize
      try? FileManager.default.removeItem(at: temp)
    }
    let first = dir.appendingPathComponent("draft.md")
    let second = dir.appendingPathComponent("saved.txt")
    let saved = Data("disk".utf8)
    let edits = "unsaved 🐾"
    try saved.write(to: first)
    try saved.write(to: second)
    project.settings.setProject(try ProjectFolder.open(root))
    windows.registerProject(project)
    for (doc, url, owner) in [(dirty, first, ordinary), (clean, second, project)] {
      doc.fileURL = url
      doc.fileType = AppConstants.documentType
      doc.fileModificationDate = try url.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate
      doc.text = doc === dirty ? edits : "disk"
      registry.addDocument(doc)
      windows.show(doc, in: owner)
    }
    windows.finishProjectRestore(project)
    dirty.updateChangeCount(.changeDone)
    let id = dirty.recoveryIdentifier
    let editor = try #require(dirty.editor)
    let undo = try #require(dirty.undoManager)
    let catalog = ProjectCatalog(root: root, showHidden: false)
    let folders = try catalog.children(of: root)
    let source = try #require(folders.first { $0.name == "Notes" })
    let actions = ProjectFileActions { url in
      // Never put test data in the user's Trash.
      try FileManager.default.moveItem(at: url, to: bin)
      return bin
    }
    let moved = try await actions.perform(.rename(source, to: "Journal"), in: project) { _, _ in
      false
    }
    let destination = try #require(moved?.destination)
    let newURL = destination.appendingPathComponent("draft.md")
    #expect(dirty.fileURL == newURL)
    #expect(clean.fileURL == destination.appendingPathComponent("saved.txt"))
    #expect(dirty.editor === editor)
    #expect(dirty.undoManager === undo)
    #expect(dirty.isDocumentEdited)
    #expect(dirty.text == edits)
    #expect(dirty.workspace === ordinary)
    #expect(clean.workspace === project)
    #expect(try Data(contentsOf: newURL) == saved)
    let tabs = windows.snapshot().windows.flatMap(\.tabs)
    #expect(tabs.first { $0.id == id }?.fileURL == newURL)
    let entries = try catalog.children(of: destination)
    let file = try #require(entries.first { $0.name == "draft.md" })
    let copy = try await actions.perform(actions.duplicate(file), in: project) { _, _ in false }
    let copyURL = try #require(copy?.destination)
    #expect(try Data(contentsOf: copyURL) == Data(edits.utf8))
    #expect(try Data(contentsOf: newURL) == saved)
    let updated = try catalog.children(of: root)
    let folder = try #require(updated.first { $0.name == "Journal" })
    let cancelled = try await actions.perform(.trash(folder), in: project) { url, affected in
      #expect(url == destination)
      #expect(affected == 2)
      return false
    }
    #expect(cancelled == nil)
    #expect(dirty.fileURL == newURL)
    #expect(clean.editor != nil)
    #expect(try Data(contentsOf: newURL) == saved)
    let failed = ProjectFileActions { _ in throw CocoaError(.fileWriteNoPermission) }
    do {
      try await failed.perform(.trash(folder), in: project) { _, _ in true }
      Issue.record("A denied Trash operation must fail")
    } catch let error as CocoaError {
      #expect(error.code == .fileWriteNoPermission)
    }
    #expect(!failed.isBusy)
    #expect(dirty.fileURL == newURL)
    #expect(clean.editor != nil)
    try await actions.perform(.trash(folder), in: project) { _, affected in affected == 2 }
    #expect(!registry.documents.contains { $0 === clean })
    #expect(dirty.fileURL == nil)
    #expect(dirty.editor === editor)
    #expect(dirty.undoManager === undo)
    #expect(dirty.text == edits)
    #expect(dirty.isDocumentEdited)
    #expect(dirty.recoveryIdentifier == id)
    #expect(try Data(contentsOf: bin.appendingPathComponent("draft.md")) == saved)
    let result = windows.snapshot().windows.flatMap(\.tabs)
    let draft = try #require(result.first { $0.id == id })
    #expect(draft.fileURL == nil)
    #expect(draft.isModified)
    #expect(!result.contains { $0.id == clean.recoveryIdentifier })
    #expect(windows.project(at: root) === project)
  }
}
