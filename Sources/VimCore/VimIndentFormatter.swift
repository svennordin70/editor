// Markdown Editor 1.5

import Foundation

public enum VimIndentFormatter {
  public static func reindent(
    text: String,
    fromLine firstLine: Int,
    throughLine lastLine: Int,
    fallbackWidth: Int = 2
  ) -> String {
    let layout = VimTextLayout(text)
    guard !layout.lines.isEmpty else {
      return text
    }

    let first = min(max(0, min(firstLine, lastLine)), layout.lineCount - 1)
    let last = min(max(0, max(firstLine, lastLine)), layout.lineCount - 1)
    let indentUnit = inferredIndentUnit(text: text, fallbackWidth: fallbackWidth)
    let source = text as NSString

    var nesting = 0
    if first > 0 {
      for lineIndex in 0..<first {
        let content = source.substring(with: layout.lineInfo(lineIndex).contentRange)
        nesting = updatedNesting(after: content, startingAt: nesting)
      }
    }

    var replacements: [(NSRange, String)] = []
    for lineIndex in first...last {
      let range = layout.lineInfo(lineIndex).contentRange
      let original = source.substring(with: range)
      let stripped = original.drop(while: { $0 == " " || $0 == "\t" })

      guard !stripped.isEmpty else {
        replacements.append((range, ""))
        continue
      }

      let strippedString = String(stripped)
      let leadingClosers = leadingClosingDelimiterCount(in: strippedString)
      let lineIndent = max(0, nesting - leadingClosers)
      let replacement = String(repeating: indentUnit, count: lineIndent) + strippedString
      replacements.append((range, replacement))
      nesting = updatedNesting(after: strippedString, startingAt: nesting)
    }

    let mutable = NSMutableString(string: text)
    for (range, replacement) in replacements.reversed() {
      mutable.replaceCharacters(in: range, with: replacement)
    }
    return mutable as String
  }

  private static func inferredIndentUnit(text: String, fallbackWidth: Int) -> String {
    let layout = VimTextLayout(text)
    let source = text as NSString
    var spaceCounts: [Int] = []

    for line in layout.lines {
      let value = source.substring(with: line.contentRange)
      if value.hasPrefix("\t") {
        return "\t"
      }
      let count = value.prefix(while: { $0 == " " }).count
      if count > 0 {
        spaceCounts.append(count)
      }
    }

    guard let first = spaceCounts.first else {
      return String(repeating: " ", count: max(1, fallbackWidth))
    }

    let gcdValue = spaceCounts.dropFirst().reduce(first) { gcd($0, $1) }
    let width = (2...8).contains(gcdValue) ? gcdValue : max(1, fallbackWidth)
    return String(repeating: " ", count: width)
  }

  private static func updatedNesting(after line: String, startingAt nesting: Int) -> Int {
    let counts = delimiterCounts(in: line)
    return max(0, nesting + counts.open - counts.close)
  }

  private static func leadingClosingDelimiterCount(in line: String) -> Int {
    var count = 0
    for character in line {
      if character == "}" || character == "]" || character == ")" {
        count += 1
      } else if character == " " || character == "\t" {
        continue
      } else {
        break
      }
    }
    return count
  }

  private static func delimiterCounts(in line: String) -> (open: Int, close: Int) {
    var open = 0
    var close = 0
    var quote: Character?
    var escaped = false
    var iterator = line.makeIterator()

    while let character = iterator.next() {
      if escaped {
        escaped = false
        continue
      }
      if character == "\\" && quote != nil {
        escaped = true
        continue
      }
      if let activeQuote = quote {
        if character == activeQuote {
          quote = nil
        }
        continue
      }
      if character == "\"" || character == "'" {
        quote = character
        continue
      }
      if character == "/" {
        // Do not attempt to count delimiters after a // comment. The simple
        // scanner intentionally avoids language-specific parsing beyond this.
        if let next = iterator.next() {
          if next == "/" {
            break
          }
          if next == "{" || next == "[" || next == "(" {
            open += 1
          } else if next == "}" || next == "]" || next == ")" {
            close += 1
          }
        }
        continue
      }
      if character == "{" || character == "[" || character == "(" {
        open += 1
      } else if character == "}" || character == "]" || character == ")" {
        close += 1
      }
    }

    return (open, close)
  }

  private static func gcd(_ lhs: Int, _ rhs: Int) -> Int {
    var a = abs(lhs)
    var b = abs(rhs)
    while b != 0 {
      let remainder = a % b
      a = b
      b = remainder
    }
    return max(1, a)
  }
}
