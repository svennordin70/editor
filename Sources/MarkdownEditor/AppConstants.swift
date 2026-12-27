// Vidar Editor

import Foundation
import UniformTypeIdentifiers

struct AppConstants {
  static let applicationName = "Vidar Editor"
  static let version = "2.0.2"

  // Keep the existing support root. The 2.0 session lives in its own subdirectory.
  static let applicationSupportDirectoryName = "Markdown Editor"
  static let documentType = "com.local.markdown-editor.text"
  static let tabbingIdentifier = "com.local.MarkdownEditor.documents"
  static let settingsChangedNotification = Notification.Name("MarkdownEditorSettingsChanged")
  static let recoverySettingsChangedNotification = Notification.Name(
    "MarkdownEditorRecoverySettingsChanged"
  )
  static let openDocumentsChangedNotification = Notification.Name(
    "MarkdownEditorOpenDocumentsChanged"
  )
  static let sidebarSettingsChangedNotification = Notification.Name(
    "MarkdownEditorSidebarSettingsChanged"
  )

  static let markdownDocumentExtensions: Set<String> = ["md", "markdown"]
  static let supportedDocumentExtensions: Set<String> = [
    "bash", "c", "cc", "conf", "cpp", "css", "csv", "go", "h", "hpp", "html", "ini",
    "java", "js", "json", "log", "markdown", "md", "mjs", "mm", "objc", "pl", "pm", "py",
    "rb", "rs", "sh", "sql", "swift", "toml", "ts", "tsv", "txt", "xml", "yaml", "yml",
    "zsh",
  ]
  static let supportedExtensionlessNames: Set<String> = [
    "brewfile", "dockerfile", "gemfile", "license", "makefile", "readme",
  ]

  static func isMarkdownDocumentURL(_ url: URL?) -> Bool {
    guard let url else {
      return true
    }

    return markdownDocumentExtensions.contains(url.pathExtension.lowercased())
  }

  static func isSupportedDocumentURL(_ url: URL) -> Bool {
    guard url.isFileURL else {
      return false
    }

    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentTypeKey])
    if values?.isDirectory == true {
      return false
    }

    let fileExtension = url.pathExtension.lowercased()
    if supportedDocumentExtensions.contains(fileExtension) {
      return true
    }

    if fileExtension.isEmpty,
      supportedExtensionlessNames.contains(url.lastPathComponent.lowercased())
    {
      return true
    }

    return values?.contentType?.conforms(to: .text) == true
  }
}
