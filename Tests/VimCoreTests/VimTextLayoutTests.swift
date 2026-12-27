// Markdown Editor 1.5

import Foundation
import Testing

@testable import VimCore

@Suite("Vim text layout")
struct VimTextLayoutTests {
  @Test("Line layout does not invent a trailing empty line")
  func lineLayout() {
    #expect(VimTextLayout("").lineCount == 1)
    #expect(VimTextLayout("one\n").lineCount == 1)
    #expect(VimTextLayout("one\ntwo").lineCount == 2)
  }

  @Test("Cursor and insertion endpoints")
  func endpoints() {
    let layout = VimTextLayout("abc\n\nxy")
    #expect(layout.lineStart(0) == 0)
    #expect(layout.lineEndCursor(0) == 2)
    #expect(layout.lineInsertionEnd(0) == 3)
    #expect(layout.lineEndCursor(1) == 4)
    #expect(layout.lineEndCursor(2) == 6)
  }

  @Test("First nonblank")
  func firstNonBlank() {
    let layout = VimTextLayout("   abc\n\t\txyz")
    #expect(layout.firstNonBlank(0) == 3)
    #expect(layout.firstNonBlank(1) == 9)
  }

  @Test("Full line ranges")
  func fullLineRanges() {
    let layout = VimTextLayout("a\nb\nc")
    #expect(layout.fullLineRange(startingAt: 0, count: 2) == NSRange(location: 0, length: 4))
    #expect(layout.fullLineRange(from: 1, through: 2) == NSRange(location: 2, length: 3))
  }

  @Test("Section movement follows Vim column-one brace convention")
  func sections() {
    let layout = VimTextLayout("head\n{\none\n}\nmid\n{\ntwo\n}")
    #expect(layout.nextSectionLine(from: 0, count: 1) == 1)
    #expect(layout.nextSectionLine(from: 1, count: 1) == 5)
    #expect(layout.previousSectionLine(from: 7, count: 1) == 5)
    #expect(layout.previousSectionLine(from: 5, count: 1) == 1)
  }

  @Test("Brace formatter infers two-space indentation")
  func formatter() {
    let input = "func Test() {\nprint(\"x\")\nif ok {\nrun()\n}\n}\n"
    let expected = "func Test() {\n  print(\"x\")\n  if ok {\n    run()\n  }\n}\n"
    #expect(VimIndentFormatter.reindent(text: input, fromLine: 0, throughLine: 5) == expected)
  }
}
