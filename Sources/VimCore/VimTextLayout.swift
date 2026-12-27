// Markdown Editor 1.5

import Foundation

public struct VimLineInfo: Equatable, Sendable {
  public let fullRange: NSRange
  public let contentRange: NSRange

  public init(fullRange: NSRange, contentRange: NSRange) {
    self.fullRange = fullRange
    self.contentRange = contentRange
  }
}

public struct VimTextLayout: Sendable {
  public let text: String
  public let lines: [VimLineInfo]

  private let utf16Length: Int

  public init(_ text: String) {
    self.text = text
    let source = text as NSString
    utf16Length = source.length

    if source.length == 0 {
      lines = [
        VimLineInfo(
          fullRange: NSRange(location: 0, length: 0), contentRange: NSRange(location: 0, length: 0))
      ]
      return
    }

    var builtLines: [VimLineInfo] = []
    var position = 0
    while position < source.length {
      var start = 0
      var end = 0
      var contentsEnd = 0
      source.getLineStart(
        &start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: position, length: 0))
      builtLines.append(
        VimLineInfo(
          fullRange: NSRange(location: start, length: end - start),
          contentRange: NSRange(location: start, length: contentsEnd - start)
        )
      )
      guard end > position else {
        break
      }
      position = end
    }

    lines =
      builtLines.isEmpty
      ? [
        VimLineInfo(
          fullRange: NSRange(location: 0, length: 0), contentRange: NSRange(location: 0, length: 0))
      ]
      : builtLines
  }

  public var length: Int {
    utf16Length
  }

  public var lineCount: Int {
    lines.count
  }

  public func lineIndex(containing position: Int) -> Int {
    guard !lines.isEmpty else {
      return 0
    }

    let clamped = min(max(0, position), max(0, utf16Length - 1))
    for (index, line) in lines.enumerated() {
      if NSLocationInRange(clamped, line.fullRange) {
        return index
      }
      if line.fullRange.length == 0 && clamped == line.fullRange.location {
        return index
      }
    }
    return lines.count - 1
  }

  public func lineInfo(_ index: Int) -> VimLineInfo {
    lines[min(max(0, index), lines.count - 1)]
  }

  public func lineStart(_ index: Int) -> Int {
    lineInfo(index).contentRange.location
  }

  public func lineInsertionEnd(_ index: Int) -> Int {
    NSMaxRange(lineInfo(index).contentRange)
  }

  public func lineEndCursor(_ index: Int) -> Int {
    let range = lineInfo(index).contentRange
    guard range.length > 0 else {
      return range.location
    }
    return previousCharacterPosition(before: NSMaxRange(range), lowerBound: range.location)
  }

  public func firstNonBlank(_ index: Int) -> Int {
    let range = lineInfo(index).contentRange
    guard range.length > 0 else {
      return range.location
    }

    let source = text as NSString
    var position = range.location
    let limit = NSMaxRange(range)
    while position < limit {
      let characterRange = source.rangeOfComposedCharacterSequence(at: position)
      let value = source.substring(with: characterRange)
      if value != " " && value != "\t" {
        return position
      }
      position = NSMaxRange(characterRange)
    }
    return range.location
  }

  public func column(at position: Int) -> Int {
    let line = lineInfo(lineIndex(containing: position))
    return min(max(0, position - line.contentRange.location), line.contentRange.length)
  }

  public func cursorPosition(line index: Int, column: Int) -> Int {
    let range = lineInfo(index).contentRange
    guard range.length > 0 else {
      return range.location
    }
    let candidate = range.location + max(0, column)
    if candidate >= NSMaxRange(range) {
      return lineEndCursor(index)
    }
    return candidate
  }

  public func insertionPosition(line index: Int, column: Int) -> Int {
    let range = lineInfo(index).contentRange
    return min(NSMaxRange(range), range.location + max(0, column))
  }

  public func nextCharacterPosition(after position: Int, upperBound: Int? = nil) -> Int {
    let source = text as NSString
    let limit = min(upperBound ?? source.length, source.length)
    guard position < limit, position < source.length else {
      return min(position, limit)
    }
    let range = source.rangeOfComposedCharacterSequence(at: position)
    return min(NSMaxRange(range), limit)
  }

  public func previousCharacterPosition(before position: Int, lowerBound: Int = 0) -> Int {
    let source = text as NSString
    guard position > lowerBound, source.length > 0 else {
      return max(lowerBound, min(position, source.length))
    }
    let probe = min(source.length - 1, position - 1)
    let range = source.rangeOfComposedCharacterSequence(at: probe)
    return max(lowerBound, range.location)
  }

  public func fullLineRange(startingAt startLine: Int, count: Int) -> NSRange {
    let first = min(max(0, startLine), lines.count - 1)
    let last = min(lines.count - 1, first + max(1, count) - 1)
    let start = lines[first].fullRange.location
    let end = NSMaxRange(lines[last].fullRange)
    return NSRange(location: start, length: max(0, end - start))
  }

  public func fullLineRange(from firstLine: Int, through secondLine: Int) -> NSRange {
    let first = min(max(0, min(firstLine, secondLine)), lines.count - 1)
    let last = min(max(0, max(firstLine, secondLine)), lines.count - 1)
    let start = lines[first].fullRange.location
    let end = NSMaxRange(lines[last].fullRange)
    return NSRange(location: start, length: max(0, end - start))
  }

  public func previousSectionLine(from currentLine: Int, count: Int) -> Int {
    var line = min(max(0, currentLine), lines.count - 1)
    var remaining = max(1, count)
    while remaining > 0 {
      var found: Int?
      if line > 0 {
        for candidate in stride(from: line - 1, through: 0, by: -1) {
          if isSectionStart(candidate) {
            found = candidate
            break
          }
        }
      }
      guard let found else {
        return 0
      }
      line = found
      remaining -= 1
    }
    return line
  }

  public func nextSectionLine(from currentLine: Int, count: Int) -> Int {
    var line = min(max(0, currentLine), lines.count - 1)
    var remaining = max(1, count)
    while remaining > 0 {
      var found: Int?
      if line + 1 < lines.count {
        for candidate in (line + 1)..<lines.count {
          if isSectionStart(candidate) {
            found = candidate
            break
          }
        }
      }
      guard let found else {
        return lines.count - 1
      }
      line = found
      remaining -= 1
    }
    return line
  }

  public func isSectionStart(_ index: Int) -> Bool {
    let range = lineInfo(index).contentRange
    guard range.length > 0 else {
      return false
    }
    let source = text as NSString
    let first = source.substring(with: NSRange(location: range.location, length: 1))
    return first == "{" || first == "\u{000C}"
  }
}
