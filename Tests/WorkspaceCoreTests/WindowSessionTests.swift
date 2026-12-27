import Foundation
import Testing
import WorkspaceCore
#if canImport(CoreGraphics)
  import CoreGraphics
#endif

@Suite("Independent windows")
struct WindowSessionTests {
  private func tab(_ url: URL? = nil, modified: Bool = false) -> TabState {
    TabState(
      id: UUID(), fileURL: url, displayName: url?.lastPathComponent ?? "Untitled",
      openedAt: Date(timeIntervalSince1970: 1_700_000_000), color: "purple", isModified: modified)
  }

  private func window(_ tabs: [TabState]) -> WindowState {
    WindowState(
      settings: WindowSettings(), frame: CGRect(x: 80, y: 40, width: 1000, height: 700),
      selected: tabs.last?.id ?? UUID(), tabs: tabs)
  }

  private func withStore(_ body: (SessionStore, URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("Vidar tests \(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(SessionStore(directory: directory.appendingPathComponent("Windows-v2")), directory)
  }

  @Test("Restore window order, independent directories, selection, tab order and per-tab state")
  func roundTrip() throws {
    try withStore { store, root in
      let file = root.appendingPathComponent("z notes #1.md")
      var first = tab(file)
      first.cursor = 42
      first.zoom = 1.8
      first.vimEnabled = true
      first.scrollOrigin = CGPoint(x: 0, y: 725)
      var work = window([first, tab(root.appendingPathComponent("a.txt"))])
      work.settings.name = "Work"
      work.settings.openDirectory = root
      work.settings.saveDirectory = root.appendingPathComponent("Output")
      work.settings.sortOrder = .openTime
      work.settings.sidebarWidth = 316
      work.settings.sidebarVisible = false
      work.selected = first.id
      var other = window([tab(), tab()])
      other.frame.origin.x = -1300
      let layout = WindowSession(windows: [work, other])
      try store.save(layout)
      let restored = try store.load()
      #expect(restored.session == layout)
      #expect(restored.copies.isEmpty)
      #expect(restored.session.windows[1].settings.sortOrder == .alphabetical)
    }
  }

  @Test("Automatic sidebar visibility is independent from explicit overrides")
  func sidebar() {
    var first = WindowSettings()
    let second = WindowSettings()
    #expect(!first.showsSidebar(tabCount: 1))
    #expect(first.showsSidebar(tabCount: 2))
    first.sidebarVisible = false
    #expect(!first.showsSidebar(tabCount: 15))
    #expect(second.showsSidebar(tabCount: 15))
    first.name = "Personal"
    var split = first.detached()
    #expect(split.id != first.id)
    #expect(split.name == nil)
    split.sidebarVisible = true
    #expect(split.showsSidebar(tabCount: 1))
    #expect(first.sidebarVisible == false)
  }

  @Test("Surviving groups retain their names when a native tab detaches, merges or changes order")
  func nativeGroups() {
    let a = UUID()
    let b = UUID()
    let groups = [
      TabGroupMembership(retained: nil, previous: [a]),
      TabGroupMembership(retained: b, previous: [a, b, b]),
      TabGroupMembership(retained: a, previous: [a, a]),
    ]
    #expect(TabGroupMembership.owners(of: groups) == [nil, b, a])
    #expect(TabGroupMembership.owners(of: Array(groups.reversed())) == [a, b, nil])
    let join = [
      TabGroupMembership(retained: nil, previous: [a, b]),
      TabGroupMembership(retained: nil, previous: [a]),
    ]
    #expect(TabGroupMembership.owners(of: join) == [b, a])
  }

  @Test("Distinct windows never share an owner after a tear-off")
  func splitGroups() {
    let a = UUID()
    let members = (0..<15).map { _ in TabGroupMembership(retained: nil, previous: [a]) }
    let owners = TabGroupMembership.owners(of: members)
    #expect(owners.compactMap { $0 } == [a])
  }

  @Test("Deduplicate saved paths and IDs but keep two untitled tabs with matching names")
  func normalization() {
    let first = tab(URL(fileURLWithPath: "/tmp/notes.md"))
    let alias = tab(URL(fileURLWithPath: "/tmp/nested/../notes.md"))
    let draft = tab()
    var second = window([draft, tab(), alias])
    let work = window([first])
    second.settings.id = work.settings.id
    let layout = WindowSession(windows: [work, second, window([first]), window([])]).normalized()
    #expect(layout.windows.count == 2)
    #expect(layout.windows[1].tabs.count == 2)
    #expect(layout.windows[1].selected == draft.id)
    #expect(layout.windows[1].settings.id != layout.windows[0].settings.id)
    #expect(layout.normalized() == layout)
  }

  @Test("Successful Quit preserves saved files and omits discarded changes")
  func successfulQuit() {
    let dirty = tab(URL(fileURLWithPath: "/tmp/work.md"), modified: true)
    let draft = tab(modified: true)
    let blank = tab()
    let result = WindowSession(windows: [
      window([dirty, draft]), window([tab(modified: true)]),
      window([blank]),
    ]).afterSuccessfulQuit()
    #expect(result.windows.count == 2)
    #expect(result.windows[0].selected == dirty.id)
    #expect(result.windows[0].tabs[0].isModified == false)
    #expect(result.windows[1].tabs == [blank])
  }

  @Test("Recovery protects named and unnamed tabs through a move and metadata changes")
  func recovery() throws {
    try withStore { store, root in
      let file = root.appendingPathComponent("test.md")
      let original = Data("Original".utf8)
      try original.write(to: file)
      var saved = tab(file, modified: true)
      let draft = tab(modified: true)
      let updates = [saved.id: "Unsaved 🎣\n", draft.id: ""]
      let one = WindowSession(windows: [window([saved, draft])])
      try store.save(one, updates: updates)
      let moved = WindowSession(windows: [window([draft]), window([saved])])
      try store.save(moved)
      let restored = try store.load()
      #expect(restored.copies == updates)
      #expect(restored.session == moved)
      #expect(try Data(contentsOf: file) == original)
      try store.save(moved, updates: [draft.id: "Résumé"])
      #expect(try store.load().copies == [saved.id: updates[saved.id]!, draft.id: "Résumé"])
      saved.isModified = false
      try store.save(WindowSession(windows: [window([saved])]))
      #expect(try store.load().copies.isEmpty)
      #expect(try Data(contentsOf: file) == original)
      let recovery = root.appendingPathComponent("Windows-v2/Recovery")
      #expect(try FileManager.default.contentsOfDirectory(atPath: recovery.path).isEmpty)
    }
  }

  @Test("Last window close persists an empty layout and ignores old session and recovery files")
  func cleanStart() throws {
    try withStore { store, root in
      let legacy = root.appendingPathComponent("OpenDocuments.json")
      let legacyCopy = root.appendingPathComponent("Recovery/old.json")
      try FileManager.default.createDirectory(
        at: legacyCopy.deletingLastPathComponent(), withIntermediateDirectories: true)
      let data = Data("1.6 must remain untouched".utf8)
      try data.write(to: legacy)
      try data.write(to: legacyCopy)
      #expect(try store.load().session.windows.isEmpty)
      try store.save(WindowSession(windows: [window([tab()])]))
      try store.save(WindowSession(windows: []))
      #expect(try store.load().session.windows.isEmpty)
      #expect(try Data(contentsOf: legacy) == data)
      #expect(try Data(contentsOf: legacyCopy) == data)
    }
  }

  @Test("Failed metadata commit leaves prior manifest and recovery text readable")
  func failedWrite() throws {
    try withStore { store, _ in
      let draft = tab(modified: true)
      var layout = WindowSession(windows: [window([draft])])
      try store.save(layout, updates: [draft.id: "original copy"])
      layout.windows[0].tabs[0].zoom = .nan
      #expect(throws: (any Error).self) {
        try store.save(layout, updates: [draft.id: "uncommitted"])
      }
      #expect(try store.load().copies[draft.id] == "original copy")
    }
  }

  @Test("An unreadable manifest cannot be overwritten by a subsequent save")
  func badManifest() throws {
    try withStore { store, root in
      try store.save(WindowSession(windows: []))
      let url = root.appendingPathComponent("Windows-v2/Session.json")
      let damaged = Data("{broken".utf8)
      try damaged.write(to: url)
      #expect(throws: (any Error).self) { _ = try store.load() }
      #expect(throws: (any Error).self) { try store.save(WindowSession(windows: [])) }
      #expect(try Data(contentsOf: url) == damaged)
    }
  }

  @Test("A deleted original leaves its copy available for untitled recovery")
  func missingOriginal() throws {
    try withStore { store, root in
      let url = root.appendingPathComponent("gone.md")
      let missing = tab(url, modified: true)
      try store.save(
        WindowSession(windows: [window([missing])]), updates: [missing.id: "only copy"])
      #expect(try store.load().copies[missing.id] == "only copy")
      #expect(!FileManager.default.fileExists(atPath: url.path))
    }
  }

  @Test("A removed screen cannot strand the title bar")
  func screens() {
    var moved = window([tab()])
    let main = CGRect(x: 0, y: 25, width: 1280, height: 775)
    let left = CGRect(x: -1400, y: 0, width: 1400, height: 900)
    moved.frame.origin.x = -1250
    #expect(moved.fittedFrame(on: [main, left], fallback: main) == moved.frame)
    #expect(main.contains(moved.fittedFrame(on: [main], fallback: main)))
    moved.frame.size = CGSize(width: 5000, height: 2000)
    #expect(moved.fittedFrame(on: [main], fallback: main) == main)
  }

  @Test("Caret restoration handles shortened files and UTF-16 surrogate pairs")
  func cursor() {
    var document = tab()
    document.cursor = 2
    #expect(document.safeCursor(in: "A🙂B") == 1)
    document.cursor = Int.max
    #expect(document.safeCursor(in: "A🙂B") == 4)
    document.cursor = -1
    #expect(document.safeCursor(in: "") == 0)
  }

  @Test("One damaged copy cannot erase a healthy draft or be silently deleted")
  func damagedCopy() throws {
    try withStore { store, root in
      let draft = tab(modified: true)
      let healthy = tab(modified: true)
      let layout = WindowSession(windows: [window([draft, healthy])])
      try store.save(layout, updates: [draft.id: "lost", healthy.id: "keep me"])
      let recovery = root.appendingPathComponent("Windows-v2/Recovery")
      let files = try FileManager.default.contentsOfDirectory(
        at: recovery, includingPropertiesForKeys: nil)
      let damaged = try #require(
        files.first { url in
          guard let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
          return text.contains("lost")
        })
      let partial = Data("{broken".utf8)
      try partial.write(to: damaged)
      let result = try store.load()
      #expect(result.copies == [healthy.id: "keep me"])
      #expect(result.unreadableCopies.count == 1)
      try store.save(
        WindowSession(windows: [window([healthy])]), preserving: result.unreadableCopies)
      #expect(try Data(contentsOf: damaged) == partial)
      #expect(try store.load().copies == [healthy.id: "keep me"])
    }
  }
}
