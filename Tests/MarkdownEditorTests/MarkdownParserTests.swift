// Markdown Editor 0.7

import XCTest

@testable import MarkdownCore

final class MarkdownParserTests: XCTestCase {
  func testMarkdownLinkIsDetectedOnce() throws {
    let parser = MarkdownParser()
    let result = parser.parse("Read [OpenAI](https://openai.com) today")

    XCTAssertEqual(result.links.count, 1)
    XCTAssertEqual(result.links.first?.url.absoluteString, "https://openai.com")
  }

  func testBareURLTrimsTrailingPunctuation() throws {
    let parser = MarkdownParser()
    let result = parser.parse("Visit https://example.com/docs.")

    XCTAssertEqual(result.links.count, 1)
    XCTAssertEqual(result.links.first?.url.absoluteString, "https://example.com/docs")
  }

  func testFencedCodeIsDetected() throws {
    let parser = MarkdownParser()
    let result = parser.parse("```swift\nprint(\"hello\")\n```")

    XCTAssertTrue(
      result.styles.contains { match in
        if case .fencedCode = match.kind {
          return true
        }
        return false
      })
  }

  func testHeadingLevelIsDetected() throws {
    let parser = MarkdownParser()
    let result = parser.parse("### Heading")

    XCTAssertTrue(
      result.styles.contains { match in
        match.kind == .heading(level: 3)
      })
  }
}

extension MarkdownParserTests {
  func testBasicMarkdownStylesAreDetected() throws {
    let parser = MarkdownParser()
    let source = """
      **bold** and *italic* and ~~strike~~ and `code`
      > quote
      - [x] task
      1. item
      ---
      """
    let result = parser.parse(source)
    let kinds = result.styles.map(\.kind)

    XCTAssertTrue(kinds.contains(.bold))
    XCTAssertTrue(kinds.contains(.italic))
    XCTAssertTrue(kinds.contains(.strikethrough))
    XCTAssertTrue(kinds.contains(.inlineCode))
    XCTAssertTrue(kinds.contains(.blockquote))
    XCTAssertTrue(kinds.contains(.checkbox))
    XCTAssertTrue(kinds.contains(.listMarker))
    XCTAssertTrue(kinds.contains(.horizontalRule))
  }
}
