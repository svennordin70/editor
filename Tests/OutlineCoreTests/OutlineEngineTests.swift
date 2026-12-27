// Markdown Editor 1.5

import OutlineCore
import XCTest

final class OutlineEngineTests: XCTestCase {
  func testParsesTopLevelAndNestedHeadings() {
    XCTAssertEqual(OutlineEngine.heading(in: "1. thing")?.path, [1])
    XCTAssertEqual(OutlineEngine.heading(in: "1.1 sub")?.path, [1, 1])
    XCTAssertEqual(OutlineEngine.heading(in: "    1.1.1 deep")?.depth, 3)
    XCTAssertNil(OutlineEngine.heading(in: "1 not an outline heading"))
  }

  func testStartsOutlineOnExistingText() {
    let result = OutlineEngine.startOutline(
      in: "thing",
      atLine: 0,
      indentSublevels: false
    )
    XCTAssertEqual(result.text, "1. thing")
    XCTAssertEqual(result.caretUTF16Column, 3)
  }

  func testEnterCreatesNextSibling() {
    let result = OutlineEngine.insertNextSibling(
      in: "1. thing",
      afterLine: 0,
      blankLineBetweenItems: false,
      indentSublevels: false
    )
    XCTAssertEqual(result?.text, "1. thing\n2. ")
    XCTAssertEqual(result?.caretLine, 1)
  }

  func testBlankLineBetweenItems() {
    let result = OutlineEngine.insertNextSibling(
      in: "1. thing",
      afterLine: 0,
      blankLineBetweenItems: true,
      indentSublevels: false
    )
    XCTAssertEqual(result?.text, "1. thing\n\n2. ")
    XCTAssertEqual(result?.caretLine, 2)
  }

  func testIndentCreatesChildAndRenumbersFollowingItems() {
    let text = "1. first\n2. second\n3. third"
    let result = OutlineEngine.indent(in: text, atLine: 1, indentSublevels: false)
    XCTAssertEqual(result?.text, "1. first\n1.1 second\n2. third")
  }

  func testOutdentCreatesNextParent() {
    let text = "1. first\n1.1 child\n1.2 sibling\n2. second"
    let result = OutlineEngine.outdent(in: text, atLine: 2, indentSublevels: false)
    XCTAssertEqual(result?.text, "1. first\n1.1 child\n2. sibling\n3. second")
  }

  func testIndentAndOutdentMoveSubtree() {
    let text = "1. first\n2. second\n2.1 child\n3. third"
    let indented = OutlineEngine.indent(in: text, atLine: 1, indentSublevels: false)
    XCTAssertEqual(indented?.text, "1. first\n1.1 second\n1.1.1 child\n2. third")

    let outdented = OutlineEngine.outdent(
      in: indented?.text ?? "",
      atLine: 1,
      indentSublevels: false
    )
    XCTAssertEqual(outdented?.text, text)
  }

  func testVisualIndentationUsesFourSpacesPerLevel() {
    let text = "1. first\n1.1 child\n1.1.1 deep"
    let result = OutlineEngine.renumberNearestOutline(
      in: text,
      nearLine: 1,
      caretUTF16Column: 0,
      indentSublevels: true
    )
    XCTAssertEqual(result?.text, "1. first\n    1.1 child\n        1.1.1 deep")
  }

  func testRenumberLeavesBodyTextUntouched() {
    let text = "1. first\nstuff about first\n\n1.4 child\ndetails\n3. next"
    let result = OutlineEngine.renumberNearestOutline(
      in: text,
      nearLine: 3,
      caretUTF16Column: 4,
      indentSublevels: false
    )
    XCTAssertEqual(result?.text, "1. first\nstuff about first\n\n1.1 child\ndetails\n2. next")
  }

  func testSeparateOutlineStartingAtOneIsNotMerged() {
    let text = "1. first\n2. second\nnotes\n1. another\n4. another second"
    let result = OutlineEngine.renumberNearestOutline(
      in: text,
      nearLine: 4,
      caretUTF16Column: 0,
      indentSublevels: false
    )
    XCTAssertEqual(result?.text, "1. first\n2. second\nnotes\n1. another\n2. another second")
  }

  func testOffsetRoundTrip() {
    let text = "one\ntwø\nthree"
    let position = OutlineEngine.lineAndUTF16Column(in: text, utf16Offset: 6)
    XCTAssertEqual(position.line, 1)
    XCTAssertEqual(
      OutlineEngine.utf16Offset(in: text, line: position.line, column: position.column),
      6
    )
  }
  func testStartOutlineContinuesPreviousHeadingDepth() {
    let text = "1. parent\n1.1 child\nnext child"
    let result = OutlineEngine.startOutline(
      in: text,
      atLine: 2,
      indentSublevels: false
    )
    XCTAssertEqual(result.text, "1. parent\n1.1 child\n1.2 next child")
  }

  func testRenumberAfterDeletedHeadingClosesGap() {
    let text = "1. first\n3. third"
    let result = OutlineEngine.renumberNearestOutline(
      in: text,
      nearLine: 1,
      caretUTF16Column: 0,
      indentSublevels: false
    )
    XCTAssertEqual(result?.text, "1. first\n2. third")
  }

  func testIndentFirstHeadingIsRejected() {
    XCTAssertNil(
      OutlineEngine.indent(
        in: "1. first\n2. second",
        atLine: 0,
        indentSublevels: false
      )
    )
  }

  func testRenumberCanRemoveVisualIndentation() {
    let text = "1. first\n    1.1 child"
    let result = OutlineEngine.renumberNearestOutline(
      in: text,
      nearLine: 1,
      caretUTF16Column: 8,
      indentSublevels: false
    )
    XCTAssertEqual(result?.text, "1. first\n1.1 child")
  }

  func testSubtreeIndentPreservesBodyLines() {
    let text = "1. first\n2. second\nbody text\n2.1 child\nchild body\n3. third"
    let result = OutlineEngine.indent(in: text, atLine: 1, indentSublevels: false)
    XCTAssertEqual(
      result?.text,
      "1. first\n1.1 second\nbody text\n1.1.1 child\nchild body\n2. third"
    )
  }

  func testRenumberAllOutlinesAppliesIndentationWithoutMergingBlocks() {
    let text = "1. first\n1.1 child\n2. second\nnotes\n1. another\n1.1 child two"
    let result = OutlineEngine.renumberAllOutlines(
      in: text,
      caretLine: 0,
      caretUTF16Column: 0,
      indentSublevels: true
    )
    XCTAssertEqual(
      result?.text,
      "1. first\n    1.1 child\n2. second\nnotes\n1. another\n    1.1 child two"
    )
  }

  func testRenumbersRepresentativeNestedOutline() {
    let text = """
      1. thing
      stuff about thing

      1.4 sub thing

      1.4.8 sub sub thing
      details about sub sub thing

      1.4.9 kind of

      1.4.9.7 really detailed
      stuff here

      1.8 alt sub thing

      6. next

      9. third

      9.4 sub of third
      """
    let result = OutlineEngine.renumberAllOutlines(
      in: text,
      caretLine: 0,
      caretUTF16Column: 0,
      indentSublevels: false
    )
    let expected = """
      1. thing
      stuff about thing

      1.1 sub thing

      1.1.1 sub sub thing
      details about sub sub thing

      1.1.2 kind of

      1.1.2.1 really detailed
      stuff here

      1.2 alt sub thing

      2. next

      3. third

      3.1 sub of third
      """
    XCTAssertEqual(result?.text, expected)
  }

}
