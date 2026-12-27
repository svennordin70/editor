// Markdown Editor 1.5

import AppKit

extension NSColor {
  convenience init?(hex: String) {
    var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.hasPrefix("#") {
      value.removeFirst()
    }

    guard value.count == 6, let rgb = Int(value, radix: 16) else {
      return nil
    }

    let red = CGFloat((rgb >> 16) & 0xFF) / 255.0
    let green = CGFloat((rgb >> 8) & 0xFF) / 255.0
    let blue = CGFloat(rgb & 0xFF) / 255.0

    self.init(srgbRed: red, green: green, blue: blue, alpha: 1.0)
  }

  var hexString: String {
    guard let color = usingColorSpace(.sRGB) else {
      return "#000000"
    }

    return String(
      format: "#%02X%02X%02X",
      Int(round(color.redComponent * 255.0)),
      Int(round(color.greenComponent * 255.0)),
      Int(round(color.blueComponent * 255.0))
    )
  }

  var relativeLuminance: CGFloat {
    guard let color = usingColorSpace(.sRGB) else {
      return 0.5
    }

    func channel(_ value: CGFloat) -> CGFloat {
      value <= 0.03928
        ? value / 12.92
        : CGFloat(pow(Double((value + 0.055) / 1.055), 2.4))
    }

    return 0.2126 * channel(color.redComponent)
      + 0.7152 * channel(color.greenComponent)
      + 0.0722 * channel(color.blueComponent)
  }
}
