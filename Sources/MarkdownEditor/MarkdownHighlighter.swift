// Markdown Editor 1.5

import AppKit
import MarkdownCore

final class MarkdownHighlighter {
  private let parser = MarkdownParser()
  private weak var textView: NSTextView?
  private var pendingWorkItem: DispatchWorkItem?
  var markdownStylesEnabled = true
  var fontScale: CGFloat = 1.0

  init(textView: NSTextView) {
    self.textView = textView
  }

  func scheduleHighlighting() {
    pendingWorkItem?.cancel()

    let workItem = DispatchWorkItem { [weak self] in
      self?.highlightImmediately()
    }

    pendingWorkItem = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: workItem)
  }

  func highlightImmediately() {
    guard let textView,
      let textStorage = textView.textStorage
    else {
      return
    }

    let text = textView.string
    let result = parser.parse(text)
    let fullRange = NSRange(location: 0, length: textStorage.length)
    let theme = ThemeManager.shared
    let palette = theme.palette
    let baseFont = scaledFont(theme.editorFont)
    let viewport = captureViewport(for: textView)

    textStorage.beginEditing()
    textStorage.setAttributes(
      [
        .font: baseFont,
        .foregroundColor: palette.textColor,
      ],
      range: fullRange
    )

    if markdownStylesEnabled {
      applyMarkdownStyles(
        result.styles,
        to: textStorage,
        baseFont: baseFont,
        palette: palette
      )
    }

    applyLinks(result.links, to: textStorage, palette: palette)

    if markdownStylesEnabled {
      applyCodeStyles(
        result.styles,
        to: textStorage,
        baseFont: baseFont,
        palette: palette
      )
    }

    textStorage.endEditing()
    textView.typingAttributes = [
      .font: baseFont,
      .foregroundColor: palette.textColor,
    ]

    restoreViewport(viewport, for: textView)
  }

  private func captureViewport(for textView: NSTextView) -> NSPoint? {
    textView.enclosingScrollView?.contentView.bounds.origin
  }

  private func restoreViewport(_ origin: NSPoint?, for textView: NSTextView) {
    guard let origin,
      let scrollView = textView.enclosingScrollView
    else {
      return
    }

    if let textContainer = textView.textContainer {
      textView.layoutManager?.ensureLayout(for: textContainer)
    }

    let clipView = scrollView.contentView
    clipView.scroll(to: origin)
    scrollView.reflectScrolledClipView(clipView)
  }

  private func scaledFont(_ font: NSFont) -> NSFont {
    let size = max(7.0, font.pointSize * fontScale)
    return NSFont(descriptor: font.fontDescriptor, size: size) ?? font
  }

  private func applyMarkdownStyles(
    _ matches: [MarkdownStyleMatch],
    to textStorage: NSTextStorage,
    baseFont: NSFont,
    palette: EditorPalette
  ) {
    for match in matches where !isCodeStyle(match.kind) {
      guard NSMaxRange(match.range) <= textStorage.length else {
        continue
      }

      switch match.kind {
      case .heading(let level):
        let headingSize = min(
          baseFont.pointSize + CGFloat(max(0, 4 - level)), baseFont.pointSize + 3)
        let headingFont = font(from: baseFont, size: headingSize, traits: [.boldFontMask])
        textStorage.addAttributes(
          [
            .font: headingFont,
            .foregroundColor: palette.headingColor,
          ],
          range: match.range
        )

      case .bold:
        textStorage.addAttribute(
          .font,
          value: font(from: baseFont, size: baseFont.pointSize, traits: [.boldFontMask]),
          range: match.range
        )

      case .italic:
        textStorage.addAttribute(
          .font,
          value: font(from: baseFont, size: baseFont.pointSize, traits: [.italicFontMask]),
          range: match.range
        )

      case .strikethrough:
        textStorage.addAttribute(
          .strikethroughStyle,
          value: NSUnderlineStyle.single.rawValue,
          range: match.range
        )

      case .blockquote:
        textStorage.addAttribute(.foregroundColor, value: palette.quoteColor, range: match.range)

      case .listMarker, .horizontalRule:
        textStorage.addAttribute(
          .foregroundColor,
          value: palette.punctuationColor,
          range: match.range
        )

      case .checkbox:
        textStorage.addAttributes(
          [
            .foregroundColor: palette.linkColor,
            .font: font(from: baseFont, size: baseFont.pointSize, traits: [.boldFontMask]),
          ],
          range: match.range
        )

      case .inlineCode, .fencedCode:
        break
      }
    }
  }

  private func applyLinks(
    _ links: [MarkdownLinkMatch],
    to textStorage: NSTextStorage,
    palette: EditorPalette
  ) {
    for link in links {
      guard NSMaxRange(link.range) <= textStorage.length else {
        continue
      }

      textStorage.addAttributes(
        [
          .link: link.url,
          .foregroundColor: palette.linkColor,
          .underlineStyle: NSUnderlineStyle.single.rawValue,
        ],
        range: link.range
      )
    }
  }

  private func applyCodeStyles(
    _ matches: [MarkdownStyleMatch],
    to textStorage: NSTextStorage,
    baseFont: NSFont,
    palette: EditorPalette
  ) {
    for match in matches where isCodeStyle(match.kind) {
      guard NSMaxRange(match.range) <= textStorage.length else {
        continue
      }

      textStorage.removeAttribute(.link, range: match.range)
      textStorage.removeAttribute(.underlineStyle, range: match.range)
      textStorage.addAttributes(
        [
          .font: baseFont,
          .foregroundColor: palette.codeColor,
          .backgroundColor: palette.codeBackgroundColor,
        ],
        range: match.range
      )
    }
  }

  private func isCodeStyle(_ kind: MarkdownStyleKind) -> Bool {
    switch kind {
    case .inlineCode, .fencedCode:
      return true
    default:
      return false
    }
  }

  private func font(
    from baseFont: NSFont,
    size: CGFloat,
    traits: NSFontTraitMask
  ) -> NSFont {
    let resized = NSFont(descriptor: baseFont.fontDescriptor, size: size) ?? baseFont
    return NSFontManager.shared.convert(resized, toHaveTrait: traits)
  }
}
