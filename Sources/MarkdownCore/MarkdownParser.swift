// Markdown Editor 1.5

import Foundation

public enum MarkdownStyleKind: Equatable {
  case heading(level: Int)
  case bold
  case italic
  case strikethrough
  case inlineCode
  case fencedCode
  case blockquote
  case listMarker
  case checkbox
  case horizontalRule
}

public struct MarkdownStyleMatch: Equatable {
  public let kind: MarkdownStyleKind
  public let range: NSRange
}

public struct MarkdownLinkMatch: Equatable {
  public let range: NSRange
  public let url: URL
}

public struct MarkdownParseResult {
  public let styles: [MarkdownStyleMatch]
  public let links: [MarkdownLinkMatch]
}

public final class MarkdownParser {
  private struct Pattern {
    let expression: NSRegularExpression
    let kind: MarkdownStyleKind
    let captureGroup: Int
  }

  private let stylePatterns: [Pattern]
  private let markdownLinkExpression: NSRegularExpression
  private let bareURLExpression: NSRegularExpression

  public init() {
    stylePatterns = [
      Pattern(
        expression: Self.expression(#"(?m)^(#{1,6})[\t ]+.*$"#),
        kind: .heading(level: 1),
        captureGroup: 0
      ),
      Pattern(
        expression: Self.expression(
          #"(?s)(?m)^```[^\n]*\n.*?^```[\t ]*$|^~~~[^\n]*\n.*?^~~~[\t ]*$"#),
        kind: .fencedCode,
        captureGroup: 0
      ),
      Pattern(
        expression: Self.expression(#"`[^`\n]+`"#),
        kind: .inlineCode,
        captureGroup: 0
      ),
      Pattern(
        expression: Self.expression(#"(?<!\*)\*\*[^*\n]+\*\*(?!\*)|(?<!_)__[^_\n]+__(?!_)"#),
        kind: .bold,
        captureGroup: 0
      ),
      Pattern(
        expression: Self.expression(
          #"(?<!\*)\*(?!\*)[^*\n]+(?<!\*)\*(?!\*)|(?<!_)_(?!_)[^_\n]+(?<!_)_(?!_)"#),
        kind: .italic,
        captureGroup: 0
      ),
      Pattern(
        expression: Self.expression(#"~~[^~\n]+~~"#),
        kind: .strikethrough,
        captureGroup: 0
      ),
      Pattern(
        expression: Self.expression(#"(?m)^>[\t ]?.*$"#),
        kind: .blockquote,
        captureGroup: 0
      ),
      Pattern(
        expression: Self.expression(#"(?m)^[\t ]*(?:[-+*]|\d+\.)[\t ]+"#),
        kind: .listMarker,
        captureGroup: 0
      ),
      Pattern(
        expression: Self.expression(#"(?m)^[\t ]*[-+*][\t ]+\[[ xX]\]"#),
        kind: .checkbox,
        captureGroup: 0
      ),
      Pattern(
        expression: Self.expression(#"(?m)^[\t ]{0,3}(?:-{3,}|\*{3,}|_{3,})[\t ]*$"#),
        kind: .horizontalRule,
        captureGroup: 0
      ),
    ]

    markdownLinkExpression = Self.expression(#"\[([^\]\n]+)\]\((https?://[^\s)]+)\)"#)
    bareURLExpression = Self.expression(#"https?://[^\s<>\[\]{}\"']+"#)
  }

  public func parse(_ text: String) -> MarkdownParseResult {
    let fullRange = NSRange(location: 0, length: (text as NSString).length)
    var styles: [MarkdownStyleMatch] = []
    var links: [MarkdownLinkMatch] = []
    var markdownLinkRanges: [NSRange] = []

    for pattern in stylePatterns {
      pattern.expression.enumerateMatches(in: text, range: fullRange) { match, _, _ in
        guard let match else {
          return
        }

        let range = match.range(at: pattern.captureGroup)
        guard range.location != NSNotFound else {
          return
        }

        var kind = pattern.kind
        if case .heading = pattern.kind {
          let line = (text as NSString).substring(with: range)
          let level = min(line.prefix { $0 == "#" }.count, 6)
          kind = .heading(level: max(level, 1))
        }

        styles.append(MarkdownStyleMatch(kind: kind, range: range))
      }
    }

    markdownLinkExpression.enumerateMatches(in: text, range: fullRange) { match, _, _ in
      guard let match else {
        return
      }

      let fullLinkRange = match.range(at: 0)
      let destinationRange = match.range(at: 2)
      guard fullLinkRange.location != NSNotFound,
        destinationRange.location != NSNotFound
      else {
        return
      }

      let destination = (text as NSString).substring(with: destinationRange)
      guard let url = URL(string: destination) else {
        return
      }

      markdownLinkRanges.append(fullLinkRange)
      links.append(MarkdownLinkMatch(range: fullLinkRange, url: url))
    }

    bareURLExpression.enumerateMatches(in: text, range: fullRange) { match, _, _ in
      guard let match else {
        return
      }

      var range = match.range(at: 0)
      guard range.location != NSNotFound,
        !markdownLinkRanges.contains(where: { NSIntersectionRange($0, range).length > 0 })
      else {
        return
      }

      let source = text as NSString
      while range.length > 0 {
        let finalCharacter = source.substring(
          with: NSRange(location: NSMaxRange(range) - 1, length: 1))
        if ".,;:!?".contains(finalCharacter) {
          range.length -= 1
        } else {
          break
        }
      }

      guard range.length > 0 else {
        return
      }

      let destination = source.substring(with: range)
      guard let url = URL(string: destination) else {
        return
      }

      links.append(MarkdownLinkMatch(range: range, url: url))
    }

    return MarkdownParseResult(styles: styles, links: links)
  }

  private static func expression(_ pattern: String) -> NSRegularExpression {
    do {
      return try NSRegularExpression(pattern: pattern)
    } catch {
      fatalError("Invalid regular expression: \(pattern) - \(error)")
    }
  }
}
