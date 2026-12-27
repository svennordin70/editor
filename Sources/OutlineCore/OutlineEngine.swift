// Markdown Editor 1.5

import Foundation

public struct OutlineHeading: Equatable, Sendable {
  public let depth: Int
  public let path: [Int]
  public let title: String
  public let prefixUTF16Length: Int

  public init(depth: Int, path: [Int], title: String, prefixUTF16Length: Int) {
    self.depth = depth
    self.path = path
    self.title = title
    self.prefixUTF16Length = prefixUTF16Length
  }
}

public struct OutlineEditResult: Equatable, Sendable {
  public let text: String
  public let caretLine: Int
  public let caretUTF16Column: Int

  public init(text: String, caretLine: Int, caretUTF16Column: Int) {
    self.text = text
    self.caretLine = caretLine
    self.caretUTF16Column = caretUTF16Column
  }
}

public enum OutlineEngine {
  public static let indentationWidth = 4

  public static func heading(in line: String) -> OutlineHeading? {
    guard let expression = headingExpression else {
      return nil
    }

    let source = line as NSString
    let wholeRange = NSRange(location: 0, length: source.length)
    guard let match = expression.firstMatch(in: line, range: wholeRange),
      match.range.location != NSNotFound,
      match.range.location == 0,
      match.range.length == wholeRange.length
    else {
      return nil
    }

    let numberString = source.substring(with: match.range(at: 2))
    let trailingDot = source.substring(with: match.range(at: 3))
    let title = source.substring(with: match.range(at: 4))
    let path = numberString.split(separator: ".").compactMap { Int($0) }

    guard !path.isEmpty else {
      return nil
    }

    if path.count == 1, trailingDot != "." {
      return nil
    }

    let titleRange = match.range(at: 4)
    return OutlineHeading(
      depth: path.count,
      path: path,
      title: title,
      prefixUTF16Length: titleRange.location
    )
  }

  public static func prefix(for path: [Int], indentSublevels: Bool) -> String {
    guard !path.isEmpty else {
      return ""
    }

    let indentation =
      indentSublevels
      ? String(repeating: " ", count: max(0, path.count - 1) * indentationWidth)
      : ""
    let number = path.count == 1 ? "\(path[0])." : path.map(String.init).joined(separator: ".")
    return "\(indentation)\(number) "
  }

  public static func startOutline(
    in text: String,
    atLine lineIndex: Int,
    indentSublevels: Bool
  ) -> OutlineEditResult {
    var lines = splitLines(text)
    let lineIndex = clampedLineIndex(lineIndex, lines: lines)

    if let current = heading(in: lines[lineIndex]) {
      let normalized = renumberBlock(
        lines: lines,
        containingLine: lineIndex,
        indentSublevels: indentSublevels
      )
      lines = normalized.lines
      let refreshed = heading(in: lines[lineIndex]) ?? current
      return OutlineEditResult(
        text: joinLines(lines),
        caretLine: lineIndex,
        caretUTF16Column: refreshed.prefixUTF16Length
      )
    }

    let previousHeading = previousHeading(before: lineIndex, lines: lines)
    let depth = previousHeading?.heading.depth ?? 1
    let provisionalPath = nextSiblingPath(after: previousHeading?.heading.path, depth: depth)
    let title = lines[lineIndex].trimmingCharacters(in: .whitespaces)
    lines[lineIndex] = prefix(for: provisionalPath, indentSublevels: indentSublevels) + title

    let normalized = renumberBlock(
      lines: lines,
      containingLine: lineIndex,
      indentSublevels: indentSublevels
    )
    lines = normalized.lines
    let refreshed = heading(in: lines[lineIndex])
    return OutlineEditResult(
      text: joinLines(lines),
      caretLine: lineIndex,
      caretUTF16Column: refreshed?.prefixUTF16Length ?? 0
    )
  }

  public static func insertNextSibling(
    in text: String,
    afterLine lineIndex: Int,
    blankLineBetweenItems: Bool,
    indentSublevels: Bool
  ) -> OutlineEditResult? {
    var lines = splitLines(text)
    let lineIndex = clampedLineIndex(lineIndex, lines: lines)
    guard let current = heading(in: lines[lineIndex]) else {
      return nil
    }

    let provisionalPath = nextSiblingPath(after: current.path, depth: current.depth)
    let newHeading = prefix(for: provisionalPath, indentSublevels: indentSublevels)
    let insertionLine = lineIndex + (blankLineBetweenItems ? 2 : 1)

    if blankLineBetweenItems {
      lines.insert("", at: min(lineIndex + 1, lines.count))
      lines.insert(newHeading, at: min(lineIndex + 2, lines.count))
    } else {
      lines.insert(newHeading, at: min(lineIndex + 1, lines.count))
    }

    let normalized = renumberBlock(
      lines: lines,
      containingLine: insertionLine,
      indentSublevels: indentSublevels
    )
    lines = normalized.lines
    let refreshed = heading(in: lines[insertionLine])
    return OutlineEditResult(
      text: joinLines(lines),
      caretLine: insertionLine,
      caretUTF16Column: refreshed?.prefixUTF16Length ?? 0
    )
  }

  public static func indent(
    in text: String,
    atLine lineIndex: Int,
    indentSublevels: Bool
  ) -> OutlineEditResult? {
    var lines = splitLines(text)
    let lineIndex = clampedLineIndex(lineIndex, lines: lines)
    guard let current = heading(in: lines[lineIndex]),
      let previous = previousHeading(before: lineIndex, lines: lines)
    else {
      return nil
    }

    let requestedDepth = current.depth + 1
    let maximumDepth = previous.heading.depth + 1
    let newDepth = min(requestedDepth, maximumDepth)
    guard newDepth > current.depth else {
      return nil
    }

    let blockLines = blockHeadingLines(lines: lines, containingLine: lineIndex)
    let delta = newDepth - current.depth
    let subtreeLines = subtreeHeadingLines(startingAt: lineIndex, lines: lines)
    for index in subtreeLines {
      guard let item = heading(in: lines[index]) else {
        continue
      }
      lines[index] = provisionalLine(title: item.title, depth: item.depth + delta)
    }

    let normalized = renumberBlock(
      lines: lines,
      headingLines: blockLines,
      indentSublevels: indentSublevels
    )
    lines = normalized.lines
    let refreshed = heading(in: lines[lineIndex])
    return OutlineEditResult(
      text: joinLines(lines),
      caretLine: lineIndex,
      caretUTF16Column: refreshed?.prefixUTF16Length ?? 0
    )
  }

  public static func outdent(
    in text: String,
    atLine lineIndex: Int,
    indentSublevels: Bool
  ) -> OutlineEditResult? {
    var lines = splitLines(text)
    let lineIndex = clampedLineIndex(lineIndex, lines: lines)
    guard let current = heading(in: lines[lineIndex]), current.depth > 1 else {
      return nil
    }

    let blockLines = blockHeadingLines(lines: lines, containingLine: lineIndex)
    let subtreeLines = subtreeHeadingLines(startingAt: lineIndex, lines: lines)
    for index in subtreeLines {
      guard let item = heading(in: lines[index]) else {
        continue
      }
      lines[index] = provisionalLine(title: item.title, depth: max(1, item.depth - 1))
    }

    let normalized = renumberBlock(
      lines: lines,
      headingLines: blockLines,
      indentSublevels: indentSublevels
    )
    lines = normalized.lines
    let refreshed = heading(in: lines[lineIndex])
    return OutlineEditResult(
      text: joinLines(lines),
      caretLine: lineIndex,
      caretUTF16Column: refreshed?.prefixUTF16Length ?? 0
    )
  }

  public static func renumberNearestOutline(
    in text: String,
    nearLine lineIndex: Int,
    caretUTF16Column: Int,
    indentSublevels: Bool
  ) -> OutlineEditResult? {
    var lines = splitLines(text)
    let lineIndex = clampedLineIndex(lineIndex, lines: lines)
    guard let targetLine = nearestHeadingLine(to: lineIndex, lines: lines) else {
      return nil
    }

    let oldHeading = heading(in: lines[lineIndex])
    let oldTitleOffset = oldHeading.map { max(0, caretUTF16Column - $0.prefixUTF16Length) }

    let normalized = renumberBlock(
      lines: lines,
      containingLine: targetLine,
      indentSublevels: indentSublevels
    )
    guard normalized.changed else {
      return nil
    }

    lines = normalized.lines
    var newColumn = caretUTF16Column
    if let oldTitleOffset, let newHeading = heading(in: lines[lineIndex]) {
      newColumn = newHeading.prefixUTF16Length + oldTitleOffset
    }

    let maxColumn = (lines[lineIndex] as NSString).length
    return OutlineEditResult(
      text: joinLines(lines),
      caretLine: lineIndex,
      caretUTF16Column: min(max(0, newColumn), maxColumn)
    )
  }

  public static func renumberAllOutlines(
    in text: String,
    caretLine: Int,
    caretUTF16Column: Int,
    indentSublevels: Bool
  ) -> OutlineEditResult? {
    var lines = splitLines(text)
    let safeCaretLine = clampedLineIndex(caretLine, lines: lines)
    let oldHeading = heading(in: lines[safeCaretLine])
    let oldTitleOffset = oldHeading.map { max(0, caretUTF16Column - $0.prefixUTF16Length) }
    let headings = allHeadings(lines: lines)
    guard !headings.isEmpty else {
      return nil
    }

    var groups: [[Int]] = []
    var currentGroup: [Int] = []
    for indexed in headings {
      if indexed.heading.depth == 1, indexed.heading.path.first == 1, !currentGroup.isEmpty {
        groups.append(currentGroup)
        currentGroup = []
      }
      currentGroup.append(indexed.line)
    }
    if !currentGroup.isEmpty {
      groups.append(currentGroup)
    }

    var changed = false
    for group in groups {
      let result = renumberBlock(
        lines: lines,
        headingLines: group,
        indentSublevels: indentSublevels
      )
      lines = result.lines
      changed = changed || result.changed
    }

    guard changed else {
      return nil
    }

    var newColumn = caretUTF16Column
    if let oldTitleOffset, let newHeading = heading(in: lines[safeCaretLine]) {
      newColumn = newHeading.prefixUTF16Length + oldTitleOffset
    }
    let maxColumn = (lines[safeCaretLine] as NSString).length
    return OutlineEditResult(
      text: joinLines(lines),
      caretLine: safeCaretLine,
      caretUTF16Column: min(max(0, newColumn), maxColumn)
    )
  }

  public static func lineAndUTF16Column(
    in text: String,
    utf16Offset: Int
  ) -> (line: Int, column: Int) {
    let source = text as NSString
    let safeOffset = min(max(0, utf16Offset), source.length)
    var line = 0
    var lineStart = 0

    if safeOffset > 0 {
      for index in 0..<safeOffset where source.character(at: index) == 10 {
        line += 1
        lineStart = index + 1
      }
    }

    return (line, safeOffset - lineStart)
  }

  public static func utf16Offset(in text: String, line: Int, column: Int) -> Int {
    let lines = splitLines(text)
    let line = clampedLineIndex(line, lines: lines)
    var offset = 0

    if line > 0 {
      for index in 0..<line {
        offset += (lines[index] as NSString).length + 1
      }
    }

    return offset + min(max(0, column), (lines[line] as NSString).length)
  }

  private struct IndexedHeading {
    let line: Int
    let heading: OutlineHeading
  }

  private struct RenumberResult {
    let lines: [String]
    let changed: Bool
  }

  private static let headingExpression = try? NSRegularExpression(
    pattern: #"^([ \t]*)([0-9]+(?:\.[0-9]+)*)(\.?)[ \t]+(.*)$"#
  )

  private static func splitLines(_ text: String) -> [String] {
    text.components(separatedBy: "\n")
  }

  private static func joinLines(_ lines: [String]) -> String {
    lines.joined(separator: "\n")
  }

  private static func clampedLineIndex(_ lineIndex: Int, lines: [String]) -> Int {
    guard !lines.isEmpty else {
      return 0
    }
    return min(max(0, lineIndex), lines.count - 1)
  }

  private static func previousHeading(before lineIndex: Int, lines: [String]) -> IndexedHeading? {
    guard lineIndex > 0 else {
      return nil
    }

    for index in stride(from: lineIndex - 1, through: 0, by: -1) {
      if let item = heading(in: lines[index]) {
        return IndexedHeading(line: index, heading: item)
      }
    }
    return nil
  }

  private static func nextSiblingPath(after path: [Int]?, depth: Int) -> [Int] {
    guard var path, !path.isEmpty else {
      return Array(repeating: 1, count: max(1, depth))
    }

    if path.count > depth {
      path = Array(path.prefix(depth))
    }
    while path.count < depth {
      path.append(1)
    }
    path[path.count - 1] += 1
    return path
  }

  private static func provisionalLine(title: String, depth: Int) -> String {
    let path = Array(repeating: 1, count: max(1, depth))
    return prefix(for: path, indentSublevels: false) + title
  }

  private static func allHeadings(lines: [String]) -> [IndexedHeading] {
    lines.enumerated().compactMap { index, line in
      guard let item = heading(in: line) else {
        return nil
      }
      return IndexedHeading(line: index, heading: item)
    }
  }

  private static func nearestHeadingLine(to lineIndex: Int, lines: [String]) -> Int? {
    if heading(in: lines[lineIndex]) != nil {
      return lineIndex
    }

    let headings = allHeadings(lines: lines)
    guard !headings.isEmpty else {
      return nil
    }

    if let previous = headings.last(where: { $0.line < lineIndex }) {
      return previous.line
    }
    return headings.first?.line
  }

  private static func subtreeHeadingLines(startingAt lineIndex: Int, lines: [String]) -> [Int] {
    guard let root = heading(in: lines[lineIndex]) else {
      return []
    }

    let headings = allHeadings(lines: lines)
    guard let rootPosition = headings.firstIndex(where: { $0.line == lineIndex }) else {
      return []
    }

    var result = [lineIndex]
    if rootPosition + 1 < headings.count {
      for position in (rootPosition + 1)..<headings.count {
        let candidate = headings[position]
        if candidate.heading.depth <= root.depth {
          break
        }
        result.append(candidate.line)
      }
    }
    return result
  }

  private static func blockHeadingPositions(
    headings: [IndexedHeading],
    containingLine lineIndex: Int
  ) -> Range<Int>? {
    guard let currentPosition = headings.firstIndex(where: { $0.line == lineIndex }) else {
      return nil
    }

    var start = 0
    for position in stride(from: currentPosition, through: 0, by: -1) {
      let item = headings[position].heading
      if item.depth == 1, item.path.first == 1 {
        start = position
        break
      }
    }

    var end = headings.count
    if currentPosition + 1 < headings.count {
      for position in (currentPosition + 1)..<headings.count {
        let item = headings[position].heading
        if item.depth == 1, item.path.first == 1 {
          end = position
          break
        }
      }
    }

    return start..<end
  }

  private static func blockHeadingLines(lines: [String], containingLine lineIndex: Int) -> [Int] {
    let headings = allHeadings(lines: lines)
    guard let positions = blockHeadingPositions(headings: headings, containingLine: lineIndex)
    else {
      return []
    }
    return positions.map { headings[$0].line }
  }

  private static func renumberBlock(
    lines: [String],
    containingLine lineIndex: Int,
    indentSublevels: Bool
  ) -> RenumberResult {
    renumberBlock(
      lines: lines,
      headingLines: blockHeadingLines(lines: lines, containingLine: lineIndex),
      indentSublevels: indentSublevels
    )
  }

  private static func renumberBlock(
    lines: [String],
    headingLines: [Int],
    indentSublevels: Bool
  ) -> RenumberResult {
    var lines = lines
    guard !headingLines.isEmpty else {
      return RenumberResult(lines: lines, changed: false)
    }

    var counters: [Int] = []
    var changed = false

    for lineIndex in headingLines {
      guard let original = heading(in: lines[lineIndex]) else {
        continue
      }
      let maximumDepth = max(1, counters.count + 1)
      let depth = min(max(1, original.depth), maximumDepth)

      if counters.isEmpty {
        counters = [1]
      } else if depth > counters.count {
        counters.append(1)
      } else {
        counters = Array(counters.prefix(depth))
        counters[depth - 1] += 1
      }

      let replacement = prefix(for: counters, indentSublevels: indentSublevels) + original.title
      if replacement != lines[lineIndex] {
        lines[lineIndex] = replacement
        changed = true
      }
    }

    return RenumberResult(lines: lines, changed: changed)
  }
}
