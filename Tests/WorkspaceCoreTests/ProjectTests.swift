import Foundation
import Testing
import WorkspaceCore

#if canImport(CoreGraphics)
  import CoreGraphics
#endif

@Suite("Folder projects")
struct ProjectTests {
  private let fm = FileManager.default

  private func withFolder(_ body: (URL) throws -> Void) throws {
    let root = fm.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("Vidar #\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    try body(root)
  }

  private func write(_ relative: String, in folder: URL, content: String = "") throws {
    let file = folder.appendingPathComponent(relative, isDirectory: false)
    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(content.utf8).write(to: file)
  }

  @Test("Opening an ordinary folder writes nothing, even with a hidden .vidar file")
  func optionalProfile() throws {
    try withFolder { root in
      try write(".vidar", in: root, content: "untouched")
      let project = try ProjectFolder.open(root)
      #expect(project.root == root)
      #expect(project.name == root.lastPathComponent)
      #expect(project.profileWarning == nil)
      #expect(try fm.contentsOfDirectory(atPath: root.path) == [".vidar"])
      #expect(throws: (any Error).self) {
        try ProjectFolder.open(root.appendingPathComponent(".vidar"))
      }
    }
  }

  @Test("A blank name creates one visible, editable JSON template")
  func blankProfile() throws {
    try withFolder { root in
      let project = try ProjectFolder.create(at: root, name: "   ")
      #expect(project.name == root.lastPathComponent)
      #expect(try fm.contentsOfDirectory(atPath: root.path) == ["project.vidar"])
      let data = try Data(contentsOf: root.appendingPathComponent("project.vidar"))
      #expect(try JSONDecoder().decode([String: String].self, from: data) == ["name": ""])
      try write("project.vidar", in: root, content: #"{"name":"New title","other":42}"#)
      #expect(try ProjectFolder.open(root).name == "New title")
    }
  }

  @Test("Project names round-trip and an existing template survives repeated creation")
  func noOverwrite() throws {
    try withFolder { root in
      let name = "Ångström \"北\" / Notes"
      let project = try ProjectFolder.create(at: root, name: " \(name)\n")
      #expect(project.name == name)
      #expect(project.profileWarning == nil)
      let url = root.appendingPathComponent("project.vidar")
      let before = try Data(contentsOf: url)
      #expect(throws: (any Error).self) { try ProjectFolder.create(at: root, name: "Changed") }
      #expect(try Data(contentsOf: url) == before)
    }
  }

  @Test("Oversized project names fail before creating an unreadable template")
  func oversizedName() throws {
    try withFolder { root in
      let name = String(repeating: "a", count: 65_537)
      #expect(throws: (any Error).self) { try ProjectFolder.create(at: root, name: name) }
      let files = try fm.contentsOfDirectory(atPath: root.path)
      #expect(files.isEmpty)
    }
  }

  @Test("Malformed, empty and oversized profiles are ignored without rewriting them")
  func badProfile() throws {
    try withFolder { root in
      for value in ["", "{", #"{"name":7}"#, String(repeating: "a", count: 65_537)] {
        try write("project.vidar", in: root, content: value)
        let folder = try ProjectFolder.open(root)
        #expect(folder.name == root.lastPathComponent)
        #expect(folder.profileWarning != nil)
        #expect(
          try Data(contentsOf: root.appendingPathComponent("project.vidar")) == Data(value.utf8))
      }
    }
  }

  @Test("Profile symlinks cannot redirect creation or provide settings")
  func linkProfile() throws {
    try withFolder { root in
      let link = root.appendingPathComponent("project.vidar")
      let target = root.appendingPathComponent("other")
      try fm.createSymbolicLink(at: link, withDestinationURL: target)
      #expect(throws: (any Error).self) { try ProjectFolder.create(at: root, name: "x") }
      #expect(!fm.fileExists(atPath: target.path))
      try write("other", in: root, content: #"{"name":"should not be read"}"#)
      #expect(try ProjectFolder.open(root).profileWarning != nil)
      #expect(try ProjectFolder.open(root).name == root.lastPathComponent)
      #expect(throws: (any Error).self) { try ProjectFolder.create(at: root, name: "x") }
    }
  }

  @Test("Directory links and real paths use a single canonical project root")
  func projectAliases() throws {
    try withFolder { root in
      try write("folder/a.txt", in: root)
      let actual = root.appendingPathComponent("folder", isDirectory: true)
      let alias = root.appendingPathComponent("alias")
      try fm.createSymbolicLink(at: alias, withDestinationURL: actual)
      let first = try ProjectFolder.create(at: alias, name: "Only once")
      #expect(first.root == actual)
      #expect(try ProjectFolder.open(actual).name == first.name)
    }
  }

  @Test("Only expanded children are enumerated, with natural order and a fresh listing on refresh")
  func lazyTree() throws {
    try withFolder { root in
      for file in [
        "abc.txt", "item10.md", "item2.md", "folder/sub/deep.md", ".git/index", "Z/other.txt",
      ] {
        try write(file, in: root)
      }
      let catalog = ProjectCatalog(root: root, showHidden: false)
      let initial = try catalog.listing(expanded: [])
      #expect(initial.contents.count == 1)
      #expect(
        initial.contents[root]?.map(\.name) == ["folder", "Z", "abc.txt", "item2.md", "item10.md"])
      let folder = root.appendingPathComponent("folder", isDirectory: true)
      let sub = folder.appendingPathComponent("sub", isDirectory: true)
      let outside = root.deletingLastPathComponent()
      let partial = try catalog.listing(expanded: [sub, outside], cached: initial)
      #expect(partial.contents.count == 1)
      let expanded = try catalog.listing(expanded: [folder, sub, outside], cached: partial)
      #expect(expanded.contents.count == 3)
      #expect(expanded.expandedFolders.map(\.url) == [folder, sub])
      #expect(expanded.contents[sub]?.first?.name == "deep.md")
      try write("folder/new.md", in: root)
      let updated = try catalog.listing(expanded: [folder])
      #expect(updated.contents[folder]?.map(\.name) == ["sub", "new.md"])
      #expect(updated.contents[sub] == nil)
      #expect(updated.expandedFolders.map(\.url) == [folder])
      let all = try ProjectCatalog(root: root, showHidden: true).children(of: root)
      #expect(all.contains { $0.name == ".git" })
    }
  }

  @Test("Filename search finds unopened descendants, handles duplicates and stops at the cap")
  func filter() throws {
    try withFolder { root in
      for file in [
        "a/Notes.md", "b/Notes.md", "c/other.NOTES", "notes/ignored.md", ".hide/notes.md",
      ] {
        try write(file, in: root, content: "notes")
      }
      let catalog = ProjectCatalog(root: root, showHidden: false)
      let matches = try catalog.search(" nOtes ")
      #expect(Set(matches.files.map(\.url)).count == 3)
      #expect(!matches.truncated)
      let limited = try catalog.search("Notes", limit: 2)
      #expect(limited.files.count == 2)
      #expect(limited.truncated)
      #expect(try catalog.search("  ").files.isEmpty)
      #expect(try ProjectCatalog(root: root, showHidden: true).search("notes").files.count == 4)
    }
  }

  @Test(
    "Search and expansion stop at symlinks and never traverse a cycle or linked external directory")
  func noCycles() throws {
    try withFolder { root in
      try write("project/a/one.txt", in: root)
      try write("other/two.txt", in: root)
      let folder = root.appendingPathComponent("project", isDirectory: true)
      let back = folder.appendingPathComponent("loop")
      let outside = folder.appendingPathComponent("outside")
      try fm.createSymbolicLink(at: back, withDestinationURL: folder)
      try fm.createSymbolicLink(
        at: outside, withDestinationURL: root.appendingPathComponent("other"))
      let catalog = ProjectCatalog(root: folder, showHidden: true)
      let tree = try catalog.listing(expanded: [back, outside])
      #expect(tree.contents[folder]?.filter { $0.kind == .link }.count == 2)
      #expect(tree.contents.count == 1)
      #expect(try catalog.search("txt").files.map(\.name) == ["one.txt"])
    }
  }

  @Test("A missing folder reports an error without presenting an old listing")
  func removedFolder() throws {
    try withFolder { root in
      let catalog = ProjectCatalog(root: root.appendingPathComponent("missing"), showHidden: false)
      let tree = try catalog.listing(expanded: [])
      #expect(tree.contents.isEmpty)
      #expect(tree.errors[catalog.root] != nil)
    }
  }

  @Test("A superseded request can be cancelled before touching the disk")
  func cancellation() async {
    let catalog = ProjectCatalog(root: URL(fileURLWithPath: "/missing"), showHidden: false)
    let cancelled = await Task {
      withUnsafeCurrentTask { $0?.cancel() }
      do {
        _ = try catalog.listing(expanded: [])
        return false
      } catch { return error is CancellationError }
    }.value
    #expect(cancelled)
  }

  private func tab(_ file: URL?) -> TabState {
    TabState(
      id: UUID(), fileURL: file, displayName: file?.lastPathComponent ?? "Draft",
      openedAt: Date(timeIntervalSince1970: 45), color: "green", isModified: true)
  }

  private func state(_ project: ProjectFolder?, _ tabs: [TabState]) -> WindowState {
    var settings = WindowSettings()
    if let project { settings.setProject(project) }
    return WindowState(
      settings: settings, frame: CGRect(x: 4, y: 4, width: 720, height: 540),
      selected: tabs.last?.id ?? settings.id, tabs: tabs)
  }

  @Test("Project defaults, ordinary windows and detached tabs are independent")
  func independentDefaults() throws {
    try withFolder { root in
      var settings = WindowSettings()
      settings.setProject(try ProjectFolder.open(root))
      settings.saveDirectory = root.deletingLastPathComponent()
      #expect(settings.defaultSaveDirectory == root)
      #expect(settings.openDirectory == root)
      #expect(settings.showsSidebar(tabCount: 0))
      #expect(settings.showsSidebar(tabCount: 1))
      let detached = settings.detached()
      #expect(detached.id != settings.id)
      #expect(detached.project == nil)
      #expect(detached.defaultSaveDirectory == nil)
      #expect(!detached.showsSidebar(tabCount: 1))
      settings.sidebarVisible = false
      #expect(!settings.showsSidebar(tabCount: 3))
    }
  }

  @Test("An empty project survives session cleanup without a phantom draft or duplicate window")
  func emptyProject() throws {
    try withFolder { root in
      let project = try ProjectFolder.open(root)
      let empty = state(project, [])
      let session = WindowSession(windows: [empty, state(nil, []), state(project, [])])
      #expect(session.normalized().windows == [empty])
      #expect(session.afterSuccessfulQuit().windows == [empty])
      let afterDiscard = WindowSession(windows: [state(project, [tab(nil)])]).afterSuccessfulQuit()
      #expect(afterDiscard.windows.count == 1)
      #expect(afterDiscard.windows.first?.tabs.isEmpty == true)
    }
  }

  @Test("One global file identity and one window per project, preserving distinct drafts")
  func duplicates() throws {
    try withFolder { root in
      let project = try ProjectFolder.open(root)
      let path = root.appendingPathComponent("same.md")
      let first = state(nil, [tab(path)])
      let second = state(project, [tab(path)])
      let third = state(project, [tab(nil)])
      let result = WindowSession(windows: [first, second, third]).normalized()
      #expect(result.windows.count == 3)
      #expect(result.windows[1].tabs.isEmpty)
      #expect(result.windows[1].settings.project?.root == root)
      #expect(result.windows[2].settings.project == nil)
      #expect(result.windows[2].tabs == third.tabs)
    }
  }

  @Test("Closed projects keep disk files, tab order and local view state without discarded drafts")
  func rememberedProjects() throws {
    try withFolder { root in
      let folder = try ProjectFolder.open(root)
      var one = tab(root.appendingPathComponent("one.md"))
      one.zoom = 1.6
      let two = tab(root.deletingLastPathComponent().appendingPathComponent("external.txt"))
      let project = state(folder, [one, tab(nil), two])
      var history = ProjectHistory([project, project])
      #expect(history.windows.count == 1)
      let first = history.take(root)
      let saved = try #require(first)
      #expect(saved.tabs.map(\.id) == [one.id, two.id])
      #expect(saved.tabs[0].zoom == 1.6)
      #expect(saved.tabs.allSatisfy { !$0.isModified })
      #expect(saved.selected == two.id)
      #expect(history.windows.isEmpty)
      let next = history.take(root)
      #expect(next == nil)
    }
  }

  @Test(
    "The local manifest preserves expanded folders, dirty drafts, empty projects and recent layouts"
  )
  func roundTrip() throws {
    try withFolder { root in
      try write("a/sub/one.md", in: root)
      try write("b/two.md", in: root)
      try write("c/three.md", in: root)
      let a = try ProjectFolder.create(at: root.appendingPathComponent("a"), name: "Test")
      let b = try ProjectFolder.open(root.appendingPathComponent("b"))
      let c = try ProjectFolder.open(root.appendingPathComponent("c"))
      let draft = tab(nil)
      var window = state(a, [draft])
      window.settings.project?.expanded = [a.root.appendingPathComponent("sub", isDirectory: true)]
      window.settings.project?.showHidden = true
      window.settings.project?.openFilesExpanded = false
      let history = ProjectHistory([state(c, [tab(c.root.appendingPathComponent("three.md"))])])
      let session = WindowSession(
        windows: [window, state(b, []), state(nil, [tab(nil)])], closedProjects: history.windows)
      let store = SessionStore(directory: root.appendingPathComponent("local-session"))
      try store.save(session, updates: [draft.id: "unsaved"])
      let restored = try store.load()
      #expect(restored.session == session)
      #expect(restored.copies == [draft.id: "unsaved"])
      #expect(try fm.contentsOfDirectory(atPath: a.root.path).sorted() == ["project.vidar", "sub"])
    }
  }

  @Test("Existing 2.0.2 session data needs no migration")
  func oldSession() throws {
    try withFolder { root in
      let session = WindowSession(windows: [state(nil, [tab(nil)])])
      let data = try JSONEncoder().encode(session)
      let json = String(decoding: data, as: UTF8.self)
      #expect(!json.contains("\"project\""))
      #expect(!json.contains("\"closedProjects\""))
      #expect(try JSONDecoder().decode(WindowSession.self, from: data) == session)
    }
  }
}
