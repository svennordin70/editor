// Markdown Editor 1.5

import AppKit

struct EditorPalette {
  let textColor: NSColor
  let backgroundColor: NSColor
  let insertionPointColor: NSColor
  let selectionColor: NSColor
  let linkColor: NSColor
  let headingColor: NSColor
  let codeColor: NSColor
  let quoteColor: NSColor
  let punctuationColor: NSColor
  let codeBackgroundColor: NSColor
}

enum ThemeMode: Int, CaseIterable {
  case dark = 0
  case light = 1
  case custom = 2

  var displayName: String {
    switch self {
    case .dark:
      return "Dark"
    case .light:
      return "Light"
    case .custom:
      return "Custom"
    }
  }
}

final class ThemeManager {
  static let shared = ThemeManager()

  private enum Key {
    static let mode = "themeMode"
    static let customTextColor = "customTextColor"
    static let customBackgroundColor = "customBackgroundColor"
    static let fontName = "fontName"
    static let fontSize = "fontSize"
    static let wordWrap = "wordWrap"
  }

  private let defaults = UserDefaults.standard

  private init() {
    defaults.register(defaults: [
      Key.mode: ThemeMode.dark.rawValue,
      Key.customTextColor: "#92D050",
      Key.customBackgroundColor: "#262626",
      Key.fontName: "Fira Code",
      Key.fontSize: 14.0,
      Key.wordWrap: true,
    ])
  }

  var mode: ThemeMode {
    get {
      ThemeMode(rawValue: defaults.integer(forKey: Key.mode)) ?? .dark
    }
    set {
      defaults.set(newValue.rawValue, forKey: Key.mode)
      notifyChanged()
    }
  }

  var customTextColor: NSColor {
    get {
      NSColor(hex: defaults.string(forKey: Key.customTextColor) ?? "#92D050") ?? .textColor
    }
    set {
      defaults.set(newValue.hexString, forKey: Key.customTextColor)
      notifyChanged()
    }
  }

  var customBackgroundColor: NSColor {
    get {
      NSColor(hex: defaults.string(forKey: Key.customBackgroundColor) ?? "#262626")
        ?? .textBackgroundColor
    }
    set {
      defaults.set(newValue.hexString, forKey: Key.customBackgroundColor)
      notifyChanged()
    }
  }

  var fontName: String {
    get {
      defaults.string(forKey: Key.fontName) ?? "Fira Code"
    }
    set {
      defaults.set(newValue, forKey: Key.fontName)
      notifyChanged()
    }
  }

  var fontSize: CGFloat {
    get {
      let storedValue = defaults.double(forKey: Key.fontSize)
      return storedValue > 0 ? CGFloat(storedValue) : 14.0
    }
    set {
      defaults.set(Double(min(max(newValue, 9.0), 36.0)), forKey: Key.fontSize)
      notifyChanged()
    }
  }

  var wordWrap: Bool {
    get {
      defaults.bool(forKey: Key.wordWrap)
    }
    set {
      defaults.set(newValue, forKey: Key.wordWrap)
      notifyChanged()
    }
  }

  var editorFont: NSFont {
    if let preferredFont = NSFont(name: fontName, size: fontSize) {
      return preferredFont
    }

    return NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
  }

  var palette: EditorPalette {
    switch mode {
    case .dark:
      return EditorPalette(
        textColor: NSColor(hex: "#92D050")!,
        backgroundColor: NSColor(hex: "#262626")!,
        insertionPointColor: NSColor(hex: "#D7F5BE")!,
        selectionColor: NSColor(hex: "#465A38")!,
        linkColor: NSColor(hex: "#64B5F6")!,
        headingColor: NSColor(hex: "#B9ED8A")!,
        codeColor: NSColor(hex: "#FFB86C")!,
        quoteColor: NSColor(hex: "#AAB4BE")!,
        punctuationColor: NSColor(hex: "#6F8D5A")!,
        codeBackgroundColor: NSColor(hex: "#333333")!
      )

    case .light:
      return EditorPalette(
        textColor: NSColor(hex: "#202124")!,
        backgroundColor: NSColor(hex: "#FFFFFF")!,
        insertionPointColor: NSColor(hex: "#202124")!,
        selectionColor: NSColor(hex: "#D7E8C8")!,
        linkColor: NSColor(hex: "#0969DA")!,
        headingColor: NSColor(hex: "#355E1D")!,
        codeColor: NSColor(hex: "#9C4A00")!,
        quoteColor: NSColor(hex: "#59636E")!,
        punctuationColor: NSColor(hex: "#7A8A70")!,
        codeBackgroundColor: NSColor(hex: "#F2F3F5")!
      )

    case .custom:
      let textColor = customTextColor
      let backgroundColor = customBackgroundColor
      let isDark = backgroundColor.relativeLuminance < 0.45

      return EditorPalette(
        textColor: textColor,
        backgroundColor: backgroundColor,
        insertionPointColor: textColor,
        selectionColor: isDark
          ? NSColor.white.withAlphaComponent(0.18)
          : NSColor.black.withAlphaComponent(0.15),
        linkColor: isDark
          ? NSColor.systemBlue.blended(withFraction: 0.25, of: .white)! : .systemBlue,
        headingColor: textColor.blended(
          withFraction: isDark ? 0.28 : 0.18, of: isDark ? .white : .black) ?? textColor,
        codeColor: isDark ? .systemOrange : .systemBrown,
        quoteColor: isDark ? .lightGray : .darkGray,
        punctuationColor: textColor.withAlphaComponent(0.62),
        codeBackgroundColor: isDark
          ? NSColor.white.withAlphaComponent(0.07)
          : NSColor.black.withAlphaComponent(0.05)
      )
    }
  }

  private func notifyChanged() {
    NotificationCenter.default.post(name: AppConstants.settingsChangedNotification, object: self)
  }
}
