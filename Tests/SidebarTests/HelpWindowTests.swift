import AppKit
import Testing

@testable import VidarEditor

@MainActor
@Suite("Help window")
struct HelpWindowTests {
  @Test("Opening fits the whole window on a MacBook or an offset display")
  func openingFrame() {
    let preferred = NSSize(width: 960, height: 708)
    for screen in [
      NSRect(x: 0, y: 70, width: 1280, height: 696),
      NSRect(x: -1920, y: -200, width: 1920, height: 1040),
      NSRect(x: 1512, y: 400, width: 850, height: 625),
    ] {
      let frame = HelpWindowController.openingFrame(preferred: preferred, visible: screen)
      #expect(screen.contains(frame))
      #expect(frame.width == min(screen.width - 40, preferred.width))
      #expect(frame.height == min(screen.height - 40, preferred.height))
      #expect(abs(frame.midX - screen.midX) <= 0.5)
      #expect(abs(frame.midY - screen.midY) <= 0.5)
    }
  }

  @Test("All four pages fit the clip view, reset the scroll origin and align wrapped descriptions")
  func readingPane() throws {
    _ = NSApplication.shared
    let controller = HelpWindowController()
    defer { controller.close() }
    let window = try #require(controller.window)
    let root = try #require(window.contentView)
    let views = descendants(of: root)
    let pages = try #require(views.compactMap { $0 as? NSOutlineView }.first)
    let text = try #require(views.compactMap { $0 as? NSTextView }.first)
    let scroll = try #require(text.enclosingScrollView)
    let clip = scroll.contentView
    let titles = ["App & Keyboard Shortcuts", "Projects", "Outline Mode", "Vim Keys"]
    #expect(pages.numberOfRows == titles.count)
    #expect(!scroll.hasHorizontalScroller)
    #expect(!text.isHorizontallyResizable)
    #expect(text.textContainerInset.width >= 16)
    #expect(text.textContainerInset.height >= 16)

    for size in [root.bounds.size, window.contentMinSize, NSSize(width: 820, height: 620)] {
      window.setContentSize(size)
      root.layoutSubtreeIfNeeded()
      for (row, title) in titles.enumerated() {
        pages.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        root.layoutSubtreeIfNeeded()
        #expect(text.string.hasPrefix(title))
        #expect(clip.bounds.width > 0)
        #expect(abs(clip.bounds.minX) < 1)
        #expect(abs(clip.bounds.minY) < 1)
        #expect(abs(text.frame.minX) < 1)
        #expect(abs(text.frame.width - clip.bounds.width) < 1)
        let container = try #require(text.textContainer)
        let expected = clip.bounds.width - 2 * text.textContainerInset.width
        #expect(abs(container.containerSize.width - expected) < 1)

        let storage = try #require(text.textStorage)
        let tab = (storage.string as NSString).range(of: "\t")
        try #require(tab.location != NSNotFound)
        let style = try #require(
          storage.attribute(.paragraphStyle, at: tab.location, effectiveRange: nil) as? NSParagraphStyle)
        let stop = try #require(style.tabStops.first)
        #expect(style.firstLineHeadIndent == 0)
        #expect(style.headIndent == stop.location)
        #expect(style.lineBreakMode == .byWordWrapping)

        // Leave a long page scrolled down before selecting the next one.
        if text.frame.height > clip.bounds.height + 60 {
          clip.scroll(to: NSPoint(x: 0, y: 60))
          scroll.reflectScrolledClipView(clip)
        }
      }
    }
  }

  private func descendants(of view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + descendants(of: $0) }
  }
}
