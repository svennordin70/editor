import Foundation
import Testing
import WorkspaceCore

#if canImport(CoreGraphics)
  import CoreGraphics
#endif

@Suite("Project file operations")
struct ProjectFileTests {
  private let fm = FileManager.default

  private func withProject(_ body: (URL) throws -> Void) throws {
    let parent = fm.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("Vidar files #\(UUID().uuidString)", isDirectory: true)
    let root = parent.appendingPathComponent("Source", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: parent) }
    try body(root)
  }

  private func entry(_ url: URL) throws -> ProjectEntry {
    let catalog = ProjectCatalog(root: url.deletingLastPathComponent(), showHidden: true)
    let items = try catalog.children(of: catalog.root)
    return try #require(items.first { $0.name == url.lastPathComponent })
  }

  @discardableResult
  private func run(_ action: ProjectFileAction, in root: URL) throws -> URL {
    let plan = try ProjectFilePlan(root: root, action: action)
    try plan.perform { _ in throw ProjectFileError.changed }
    return try #require(plan.change.destination)
  }

  @Test("Create folders and files with literal spaces, Unicode, number signs and percent signs")
  func create() throws {
    try withProject { root in
      let dir = try run(.newFolder(in: root, name: "Malmö #2"), in: root)
      let url = try run(.newFile(in: dir, name: "100% yes?.txt"), in: root)
      #expect(try Data(contentsOf: url) == Data())
      #expect(ProjectPath.relative(url, to: root) == "Malmö #2/100% yes?.txt")
      #expect(ProjectPath.relative(url, to: dir) == "100% yes?.txt")
      #expect(ProjectPath.parents(of: url, in: root) == [dir])
      #expect(ProjectPath.parents(of: dir, in: root).isEmpty)
      #expect(try entry(dir).kind == .folder)
      #expect(try entry(url).kind == .file)
    }
  }

  @Test("Names must describe a single child, including when renaming an existing file")
  func nameValidation() throws {
    try withProject { root in
      let original = try run(.newFile(in: root, name: "untouched"), in: root)
      let target = try entry(original)
      for name in ["", "  ", ".", "..", "../escape", "a/b", "/outside", "a:b", "a\u{0}b", "a\nb"] {
        #expect(throws: ProjectFileError.invalidName) {
          try ProjectFilePlan(root: root, action: .newFolder(in: root, name: name))
        }
        #expect(throws: ProjectFileError.invalidName) {
          try ProjectFilePlan(root: root, action: .rename(target, to: name))
        }
      }
      #expect(try fm.contentsOfDirectory(atPath: root.path) == ["untouched"])
    }
  }

  @Test("Duplicate keeps the extension, skips used names and copies binary data exactly")
  func duplicate() throws {
    try withProject { root in
      let url = root.appendingPathComponent("archive.tar.gz")
      let bytes = Data([0, 255, 11, 240, 3])
      try bytes.write(to: url)
      let file = try entry(url)
      let a = try run(.duplicate(file, editedText: nil), in: root)
      let b = try run(.duplicate(file, editedText: nil), in: root)
      #expect(a.lastPathComponent == "archive.tar copy.gz")
      #expect(b.lastPathComponent == "archive.tar copy 2.gz")
      #expect(try Data(contentsOf: b) == bytes)
      try Data("edited".utf8).write(to: a)
      #expect(try Data(contentsOf: url) == bytes)
      let hidden = try run(.newFile(in: root, name: ".gitignore"), in: root)
      let copy = try run(.duplicate(entry(hidden), editedText: nil), in: root)
      #expect(copy.lastPathComponent == ".gitignore copy")
    }
  }

  @Test("Duplicate uses the edited UTF-8 buffer without changing the saved original")
  func dirtyCopy() throws {
    try withProject { root in
      let url = root.appendingPathComponent("README")
      try Data("saved".utf8).write(to: url)
      let copy = try run(.duplicate(entry(url), editedText: "Unsaved å🐾\n"), in: root)
      #expect(copy.lastPathComponent == "README copy")
      #expect(try Data(contentsOf: copy) == Data("Unsaved å🐾\n".utf8))
      #expect(try Data(contentsOf: url) == Data("saved".utf8))
    }
  }

  @Test("Existing destinations, including dangling links, survive every write")
  func collisions() throws {
    try withProject { root in
      let dir = try run(.newFolder(in: root, name: "lib"), in: root)
      let file = try run(.newFile(in: root, name: "readme.txt"), in: root)
      let clash = dir.appendingPathComponent("readme.txt")
      try Data("never replace".utf8).write(to: clash)
      let link = root.appendingPathComponent("occupied")
      try fm.createSymbolicLink(
        at: link, withDestinationURL: root.appendingPathComponent("not-here"))
      let actions: [ProjectFileAction] = [
        .newFile(in: dir, name: "readme.txt"), .newFile(in: root, name: "occupied"),
        .newFolder(in: root, name: "lib"), .move(try entry(file), into: dir),
        .rename(try entry(file), to: "lib"), .rename(try entry(file), to: "occupied"),
      ]
      for action in actions {
        #expect(throws: (any Error).self) { try ProjectFilePlan(root: root, action: action) }
      }
      #expect(try Data(contentsOf: clash) == Data("never replace".utf8))
      #expect(fm.fileExists(atPath: file.path))
      #expect(try fm.destinationOfSymbolicLink(atPath: link.path).hasSuffix("not-here") == true)
    }
  }

  @Test("The destination is checked again at commit")
  func concurrentDestination() throws {
    try withProject { root in
      let source = try run(.newFile(in: root, name: "note"), in: root)
      let plan = try ProjectFilePlan(root: root, action: .rename(entry(source), to: "taken"))
      let target = try #require(plan.change.destination)
      try Data("someone else".utf8).write(to: target)
      #expect(throws: ProjectFileError.conflict("taken")) { try plan.perform { _ in } }
      #expect(fm.fileExists(atPath: source.path))
      #expect(try Data(contentsOf: target) == Data("someone else".utf8))
    }
  }

  @Test("A replaced item cannot inherit an old Trash confirmation")
  func staleSource() throws {
    try withProject { root in
      let original = try run(.newFile(in: root, name: "note"), in: root)
      let plan = try ProjectFilePlan(root: root, action: .trash(entry(original)))
      try fm.moveItem(at: original, to: root.appendingPathComponent("old"))
      try Data("unrelated".utf8).write(to: original)
      #expect(throws: ProjectFileError.changed) {
        try plan.perform { _ in Issue.record("Replacement must never reach the Trash handler") }
      }
      #expect(try Data(contentsOf: original) == Data("unrelated".utf8))
    }
  }

  @Test("A replaced row with a different creation time is rejected before a rename")
  func replacedRow() throws {
    try withProject { root in
      let file = try run(.newFile(in: root, name: "note"), in: root)
      let old = try entry(file)
      try fm.moveItem(at: file, to: root.appendingPathComponent("previous"))
      try Data("other".utf8).write(to: file)
      // Some volumes do not report a birth time or have whole-second precision.
      if let first = old.creationDate, first != (try entry(file)).creationDate {
        #expect(throws: ProjectFileError.changed) {
          try ProjectFilePlan(root: root, action: .rename(old, to: "moved"))
        }
      }
      #expect(try Data(contentsOf: file) == Data("other".utf8))
    }
  }

  @Test("Changing a destination directory after planning cancels the operation")
  func staleDirectory() throws {
    try withProject { root in
      let folder = try run(.newFolder(in: root, name: "folder"), in: root)
      let plan = try ProjectFilePlan(root: root, action: .newFile(in: folder, name: "notes"))
      try fm.moveItem(at: folder, to: root.appendingPathComponent("other"))
      try fm.createDirectory(at: folder, withIntermediateDirectories: false)
      #expect(throws: ProjectFileError.changed) { try plan.perform { _ in } }
      #expect(!fm.fileExists(atPath: folder.appendingPathComponent("notes").path))
    }
  }

  @Test("Links and linked ancestors never redirect a project operation outside the project")
  func linkBoundary() throws {
    try withProject { root in
      let external = root.deletingLastPathComponent().appendingPathComponent(
        "Source-old", isDirectory: true)
      try fm.createDirectory(at: external, withIntermediateDirectories: false)
      let file = external.appendingPathComponent("valuable.txt")
      try Data("safe".utf8).write(to: file)
      let link = root.appendingPathComponent("link", isDirectory: true)
      try fm.createSymbolicLink(at: link, withDestinationURL: external)
      let linked = try entry(link)
      #expect(ProjectPath.relative(file, to: root) == nil)
      #expect(throws: ProjectFileError.outsideProject) {
        try ProjectFilePlan(root: root, action: .newFile(in: link, name: "bad.txt"))
      }
      #expect(throws: ProjectFileError.outsideProject) {
        try ProjectFilePlan(root: root, action: .newFile(in: external, name: "bad.txt"))
      }
      #expect(throws: ProjectFileError.unavailable) {
        try ProjectFilePlan(root: root, action: .trash(linked))
      }
      let outside = try entry(file)
      #expect(throws: ProjectFileError.outsideProject) {
        try ProjectFilePlan(root: root, action: .rename(outside, to: "new"))
      }
      #expect(try fm.contentsOfDirectory(atPath: external.path) == ["valuable.txt"])
      #expect(try Data(contentsOf: file) == Data("safe".utf8))
    }
  }

  @Test("Reject moves into self, descendants, the current parent or another project")
  func invalidDrops() throws {
    try withProject { root in
      let folder = try run(.newFolder(in: root, name: "Notes"), in: root)
      let child = try run(.newFolder(in: folder, name: "nested"), in: root)
      let similar = try run(.newFolder(in: root, name: "Notes-old"), in: root)
      let source = try entry(folder)
      for target in [folder, child, root, root.deletingLastPathComponent()] {
        #expect(!ProjectPath.canMove(folder, into: target, root: root))
        #expect(throws: ProjectFileError.invalidMove) {
          try ProjectFilePlan(root: root, action: .move(source, into: target))
        }
      }
      #expect(ProjectPath.canMove(folder, into: similar, root: root))
      #expect(!ProjectPath.canMove(root, into: child, root: root))
      #expect(throws: ProjectFileError.unavailable) {
        try ProjectFilePlan(root: root, action: .duplicate(source, editedText: nil))
      }
    }
  }

  @Test("Move a folder, rename its contents, then drag a file back to the root")
  func moveAndRename() throws {
    try withProject { root in
      let a = try run(.newFolder(in: root, name: "A"), in: root)
      let b = try run(.newFolder(in: root, name: "B"), in: root)
      let sub = try run(.newFolder(in: a, name: "sub"), in: root)
      let file = sub.appendingPathComponent("before.md")
      try Data("same bytes".utf8).write(to: file)
      let moved = try run(.move(entry(a), into: b), in: root)
      #expect(!fm.fileExists(atPath: a.path))
      let renamed = try run(.rename(entry(moved), to: "Project #2"), in: root)
      let child = renamed.appendingPathComponent("sub/before.md")
      let new = try run(.rename(entry(child), to: "after.txt"), in: root)
      let back = try run(.move(entry(new), into: root), in: root)
      #expect(back == root.appendingPathComponent("after.txt"))
      #expect(try Data(contentsOf: back) == Data("same bytes".utf8))
      #expect(!fm.fileExists(atPath: child.path))
    }
  }

  @Test("Unsupported Trash leaves the entire tree untouched. Success calls only the Trash handler")
  func trash() throws {
    try withProject { root in
      let folder = try run(.newFolder(in: root, name: "drafts"), in: root)
      let file = try run(.newFile(in: folder, name: "open.md"), in: root)
      let plan = try ProjectFilePlan(root: root, action: .trash(entry(folder)))
      #expect(throws: ProjectFileError.openProject) {
        try plan.checkOpenItems(documents: [], projects: [folder])
      }
      #expect(throws: (any Error).self) {
        try plan.perform { _ in throw CocoaError(.fileWriteNoPermission) }
      }
      #expect(fm.fileExists(atPath: file.path))
      let bin = root.deletingLastPathComponent().appendingPathComponent("simulated Trash")
      try plan.perform { try fm.moveItem(at: $0, to: bin) }
      #expect(fm.fileExists(atPath: bin.appendingPathComponent("open.md").path))
      #expect(!fm.fileExists(atPath: folder.path))
    }
  }

  @Test("An open tab at a missing destination still prevents a conflicting move")
  func openDestination() throws {
    try withProject { root in
      let folder = try run(.newFolder(in: root, name: "before"), in: root)
      let plan = try ProjectFilePlan(root: root, action: .rename(entry(folder), to: "after"))
      let missing = root.appendingPathComponent("after/note.md")
      #expect(throws: ProjectFileError.openDestination) {
        try plan.checkOpenItems(documents: [missing], projects: [root])
      }
    }
  }
}

extension ProjectFileTests {
  private func tab(_ url: URL) -> TabState {
    TabState(
      id: UUID(), fileURL: url, displayName: url.lastPathComponent,
      openedAt: Date(timeIntervalSince1970: 1_000), color: "green", isModified: true)
  }

  @Test("Renaming a nested project follows its directories and preserves a custom name")
  func nestedProject() throws {
    try withProject { root in
      let old = try run(.newFolder(in: root, name: "Notes"), in: root)
      let nested = try run(.newFolder(in: old, name: "Chapter 1"), in: root)
      let unrelated = try run(.newFolder(in: root, name: "Notes-old"), in: root)
      var settings = WindowSettings()
      settings.setProject(try ProjectFolder.open(old))
      settings.project?.expanded = [nested]
      settings.project?.showHidden = true
      settings.saveDirectory = unrelated
      let next = try run(.rename(entry(old), to: "Journal"), in: root)
      let change = ProjectFileChange.moved(from: old, to: next)
      let updated = try #require(change.updated(settings))
      #expect(updated.name == "Journal")
      #expect(updated.project?.root == next)
      #expect(updated.project?.showHidden == true)
      #expect(
        updated.project?.expanded == [next.appendingPathComponent("Chapter 1", isDirectory: true)])
      #expect(updated.openDirectory == next)
      #expect(updated.saveDirectory == unrelated)
      #expect(updated.id == settings.id)
      #expect(!change.affects(unrelated))
      settings.name = "Field notes"
      #expect(change.updated(settings)?.name == settings.name)
      let movedOut = ProjectFileChange.moved(from: nested, to: unrelated)
      #expect(movedOut.updated(settings)?.project?.expanded == [])
      #expect(ProjectFileChange.trashed(old).updated(settings) == nil)
    }
  }

  @Test("Reopening a closed project follows moved files and skips removed tabs and projects")
  func historyAfterChanges() throws {
    try withProject { root in
      let dir = try run(.newFolder(in: root, name: "Part"), in: root)
      let file = try run(.newFile(in: dir, name: "lesson.md"), in: root)
      let second = try run(.newFile(in: root, name: "index.txt"), in: root)
      let first = tab(file)
      let other = tab(second)
      var settings = WindowSettings()
      settings.setProject(try ProjectFolder.open(root))
      settings.project?.expanded = [dir]
      settings.saveDirectory = dir
      let parent = WindowState(
        settings: settings, frame: .zero, selected: first.id, tabs: [first, other])
      var nested = WindowSettings()
      nested.setProject(try ProjectFolder.open(dir))
      let child = WindowState(settings: nested, frame: .zero, selected: first.id, tabs: [first])
      let history = ProjectHistory([parent, child])
      let moved = try run(.rename(entry(dir), to: "Folder"), in: root)
      let change = ProjectFileChange.moved(from: dir, to: moved)
      let paths = change.updated(history)
      #expect(paths.windows.count == 2)
      #expect(paths.windows.first?.tabs.first?.fileURL == moved.appendingPathComponent("lesson.md"))
      #expect(paths.windows.first?.selected == first.id)
      #expect(paths.windows.last?.settings.project?.root == moved)
      #expect(paths.windows.first?.tabs.first?.isModified == false)
      let removed = ProjectFileChange.trashed(moved).updated(paths)
      #expect(removed.windows.count == 1)
      #expect(removed.windows.first?.settings.project?.expanded == [])
      #expect(removed.windows.first?.settings.saveDirectory == nil)
      #expect(removed.windows.first?.selected == other.id)
      #expect(removed.windows.first?.tabs.map(\.id) == [other.id])
      let empty = ProjectFileChange.trashed(second).updated(removed)
      #expect(empty.windows.first?.tabs.isEmpty == true)
      #expect(empty.windows.first?.selected == settings.id)
    }
  }

  @Test("Session recovery follows a directory move and survives a transition to an untitled draft")
  func movedRecovery() throws {
    try withProject { root in
      let dir = try run(.newFolder(in: root, name: "Drafts"), in: root)
      let file = try run(.newFile(in: dir, name: "Chapter #1.txt"), in: root)
      try Data("original".utf8).write(to: file)
      let recovery = SessionStore(
        directory: root.deletingLastPathComponent().appendingPathComponent("State"))
      let text = "unsaved 🐕\n"
      var draft = tab(file)
      draft.cursor = 3
      draft.zoom = 1.25
      draft.vimEnabled = true
      var settings = WindowSettings()
      settings.setProject(try ProjectFolder.open(root))
      settings.project?.expanded = [dir]
      var state = WindowState(settings: settings, frame: .zero, selected: draft.id, tabs: [draft])
      try recovery.save(WindowSession(windows: [state]), updates: [draft.id: text])
      let move = try ProjectFilePlan(root: root, action: .rename(entry(dir), to: "Edited"))
      try move.perform { _ in Issue.record("Unexpected Trash") }
      state.settings = try #require(move.change.updated(settings))
      let next = try #require(move.change.updated(file))
      state.tabs[0].fileURL = next
      try recovery.save(WindowSession(windows: [state]))
      let restored = try recovery.load()
      #expect(restored.session.windows == [state])
      #expect(restored.copies[draft.id] == text)
      #expect(try Data(contentsOf: next) == Data("original".utf8))
      let trash = try ProjectFilePlan(root: root, action: .trash(entry(next)))
      let bin = root.deletingLastPathComponent().appendingPathComponent("Simulated Trash")
      try trash.perform { try fm.moveItem(at: $0, to: bin) }
      state.tabs[0].fileURL = trash.change.updated(next)
      try recovery.save(WindowSession(windows: [state]))
      let detached = try recovery.load()
      #expect(detached.session.windows == [state])
      #expect(detached.session.windows.first?.tabs.first?.fileURL == nil)
      #expect(detached.copies[draft.id] == text)
      #expect(try Data(contentsOf: bin) == Data("original".utf8))
    }
  }
}
