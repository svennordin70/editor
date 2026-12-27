// Markdown Editor 1.5

import AppKit

final class AppSettings {
  static let shared = AppSettings()

  private enum Key {
    static let recoveryAutosaveEnabled = "recoveryAutosaveEnabled"
    static let recoveryAutosaveIntervalMinutes = "recoveryAutosaveIntervalMinutes"
    static let showLineNumbers = "showLineNumbers"
    static let lastSaveDirectory = "lastSaveDirectory"
    static let lastWindowWidth = "lastWindowWidth"
    static let lastWindowHeight = "lastWindowHeight"
    static let sidebarSortOrder = "sidebarSortOrder"
    static let outlineIndentSublevels = "outlineIndentSublevels"
    static let outlineBlankLineBetweenItems = "outlineBlankLineBetweenItems"
  }

  private let defaults = UserDefaults.standard

  private init() {
    defaults.register(defaults: [
      Key.recoveryAutosaveEnabled: true,
      Key.recoveryAutosaveIntervalMinutes: 5.0,
      Key.showLineNumbers: false,
      Key.sidebarSortOrder: SidebarSortOrder.alphabetical.rawValue,
      Key.outlineIndentSublevels: false,
      Key.outlineBlankLineBetweenItems: true,
    ])
  }

  var recoveryAutosaveEnabled: Bool {
    get {
      defaults.bool(forKey: Key.recoveryAutosaveEnabled)
    }
    set {
      defaults.set(newValue, forKey: Key.recoveryAutosaveEnabled)
      notifyRecoveryChanged()
    }
  }

  var recoveryAutosaveIntervalMinutes: Double {
    get {
      let value = defaults.double(forKey: Key.recoveryAutosaveIntervalMinutes)
      return value > 0 ? value : 5.0
    }
    set {
      defaults.set(min(max(newValue, 1.0), 120.0), forKey: Key.recoveryAutosaveIntervalMinutes)
      notifyRecoveryChanged()
    }
  }

  var showLineNumbers: Bool {
    get {
      defaults.bool(forKey: Key.showLineNumbers)
    }
    set {
      defaults.set(newValue, forKey: Key.showLineNumbers)
      notifyChanged()
    }
  }

  var sidebarSortOrder: SidebarSortOrder {
    get {
      guard let rawValue = defaults.string(forKey: Key.sidebarSortOrder),
        let order = SidebarSortOrder(rawValue: rawValue)
      else {
        return .alphabetical
      }
      return order
    }
    set {
      defaults.set(newValue.rawValue, forKey: Key.sidebarSortOrder)
      NotificationCenter.default.post(
        name: AppConstants.sidebarSettingsChangedNotification,
        object: self
      )
    }
  }

  var outlineIndentSublevels: Bool {
    get {
      defaults.bool(forKey: Key.outlineIndentSublevels)
    }
    set {
      defaults.set(newValue, forKey: Key.outlineIndentSublevels)
      notifyChanged()
    }
  }

  var outlineBlankLineBetweenItems: Bool {
    get {
      defaults.bool(forKey: Key.outlineBlankLineBetweenItems)
    }
    set {
      defaults.set(newValue, forKey: Key.outlineBlankLineBetweenItems)
      notifyChanged()
    }
  }

  var lastSaveDirectoryURL: URL? {
    get {
      guard let path = defaults.string(forKey: Key.lastSaveDirectory), !path.isEmpty else {
        return nil
      }

      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
        isDirectory.boolValue
      else {
        return nil
      }

      return URL(fileURLWithPath: path, isDirectory: true)
    }
    set {
      defaults.set(newValue?.path, forKey: Key.lastSaveDirectory)
    }
  }

  var rememberedWindowSize: NSSize? {
    get {
      let width = defaults.double(forKey: Key.lastWindowWidth)
      let height = defaults.double(forKey: Key.lastWindowHeight)
      guard width >= 620, height >= 400 else {
        return nil
      }

      return NSSize(width: CGFloat(width), height: CGFloat(height))
    }
    set {
      guard let newValue else {
        defaults.removeObject(forKey: Key.lastWindowWidth)
        defaults.removeObject(forKey: Key.lastWindowHeight)
        return
      }

      defaults.set(Double(newValue.width), forKey: Key.lastWindowWidth)
      defaults.set(Double(newValue.height), forKey: Key.lastWindowHeight)
    }
  }

  private func notifyChanged() {
    NotificationCenter.default.post(name: AppConstants.settingsChangedNotification, object: self)
  }

  private func notifyRecoveryChanged() {
    notifyChanged()
    NotificationCenter.default.post(
      name: AppConstants.recoverySettingsChangedNotification,
      object: self
    )
  }
}
