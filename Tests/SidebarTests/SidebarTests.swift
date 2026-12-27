import AppKit
import Testing

@testable import MarkdownEditor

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
}
