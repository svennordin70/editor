// Markdown Editor 1.5

import AppKit

struct WindowStateManager {
  private static let minimumSize = NSSize(width: 620, height: 400)
  private static let defaultScreenFraction: CGFloat = 0.60

  static func initialContentRect() -> NSRect {
    let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    let rememberedSize = AppSettings.shared.rememberedWindowSize
    let defaultSize = NSSize(
      width: max(minimumSize.width, screenFrame.width * defaultScreenFraction),
      height: max(minimumSize.height, screenFrame.height * defaultScreenFraction)
    )
    let requestedSize = rememberedSize ?? defaultSize
    let size = NSSize(
      width: min(max(requestedSize.width, minimumSize.width), screenFrame.width),
      height: min(max(requestedSize.height, minimumSize.height), screenFrame.height)
    )

    return NSRect(
      x: screenFrame.midX - size.width / 2,
      y: screenFrame.midY - size.height / 2,
      width: size.width,
      height: size.height
    )
  }

  static func remember(size: NSSize) {
    guard size.width >= minimumSize.width, size.height >= minimumSize.height else {
      return
    }

    AppSettings.shared.rememberedWindowSize = size
  }
}
