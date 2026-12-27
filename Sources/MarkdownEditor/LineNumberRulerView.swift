// Markdown Editor 1.5

import AppKit

final class LineNumberRulerView: NSRulerView {
  private weak var textView: NSTextView?
  private var textObserver: NSObjectProtocol?
  private var frameObserver: NSObjectProtocol?

  init(textView: NSTextView) {
    self.textView = textView
    super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
    clientView = textView
    ruleThickness = 48

    textObserver = NotificationCenter.default.addObserver(
      forName: NSText.didChangeNotification,
      object: textView,
      queue: .main
    ) { [weak self] _ in
      self?.needsDisplay = true
    }

    frameObserver = NotificationCenter.default.addObserver(
      forName: NSView.frameDidChangeNotification,
      object: textView,
      queue: .main
    ) { [weak self] _ in
      self?.needsDisplay = true
    }

    textView.postsFrameChangedNotifications = true
  }

  required init(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    if let textObserver {
      NotificationCenter.default.removeObserver(textObserver)
    }
    if let frameObserver {
      NotificationCenter.default.removeObserver(frameObserver)
    }
  }

  override func drawHashMarksAndLabels(in rect: NSRect) {
    guard let textView,
      let layoutManager = textView.layoutManager,
      let textContainer = textView.textContainer
    else {
      return
    }

    textView.backgroundColor.setFill()
    rect.fill()

    let visibleRect = scrollView?.contentView.bounds ?? textView.visibleRect
    let textOrigin = textView.textContainerOrigin
    let containerVisibleRect = visibleRect.offsetBy(dx: -textOrigin.x, dy: -textOrigin.y)
    let glyphRange = layoutManager.glyphRange(
      forBoundingRect: containerVisibleRect,
      in: textContainer
    )
    let text = textView.string as NSString
    let labelColor = (textView.textColor ?? .labelColor).withAlphaComponent(0.58)
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
      .foregroundColor: labelColor,
    ]

    if text.length == 0 {
      drawLineNumber(1, y: textView.textContainerInset.height, attributes: attributes)
      drawSeparator(color: labelColor.withAlphaComponent(0.25))
      return
    }

    guard glyphRange.length > 0, glyphRange.location < layoutManager.numberOfGlyphs else {
      drawSeparator(color: labelColor.withAlphaComponent(0.25))
      return
    }

    var glyphIndex = glyphRange.location
    let firstCharacterIndex = min(
      layoutManager.characterIndexForGlyph(at: glyphIndex),
      text.length
    )
    var lineNumber = 1 + newlineCount(in: text, before: firstCharacterIndex)

    while glyphIndex < NSMaxRange(glyphRange) {
      let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
      let lineRange = text.lineRange(for: NSRange(location: characterIndex, length: 0))
      let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
      let y = lineRect.minY + textOrigin.y - visibleRect.minY
      drawLineNumber(lineNumber, y: y, attributes: attributes)

      let nextGlyphIndex = NSMaxRange(
        layoutManager.glyphRange(
          forCharacterRange: lineRange,
          actualCharacterRange: nil
        )
      )
      guard nextGlyphIndex > glyphIndex else {
        break
      }

      glyphIndex = nextGlyphIndex
      lineNumber += 1
    }

    drawSeparator(color: labelColor.withAlphaComponent(0.25))
  }

  private func drawLineNumber(
    _ lineNumber: Int,
    y: CGFloat,
    attributes: [NSAttributedString.Key: Any]
  ) {
    let label = "\(lineNumber)" as NSString
    let labelSize = label.size(withAttributes: attributes)
    let labelRect = NSRect(
      x: ruleThickness - labelSize.width - 8,
      y: y,
      width: labelSize.width,
      height: labelSize.height
    )
    label.draw(in: labelRect, withAttributes: attributes)
  }

  private func drawSeparator(color: NSColor) {
    color.setStroke()
    let path = NSBezierPath()
    path.move(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.minY))
    path.line(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.maxY))
    path.lineWidth = 1
    path.stroke()
  }

  private func newlineCount(in text: NSString, before location: Int) -> Int {
    guard location > 0 else {
      return 0
    }

    let prefix = text.substring(to: min(location, text.length))
    return prefix.reduce(into: 0) { count, character in
      if character == "\n" {
        count += 1
      }
    }
  }
}
