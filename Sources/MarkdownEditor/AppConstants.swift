// Vidar Editor

import Foundation
import UniformTypeIdentifiers

struct AppConstants {
  static let applicationName = "Vidar Editor"
  static let version = "2.1.1"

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
    "zsh", "vidar",
  ]
  static let supportedExtensionlessNames: Set<String> = [
    ".gitignore", ".gitattributes", ".editorconfig", ".env", "brewfile", "dockerfile", "gemfile", "license", "makefile", "readme",
  ]

  static func isMarkdownDocumentURL(_ url: URL?) -> Bool {
    guard let url else {
      return true
    }

    return markdownDocumentExtensions.contains(url.pathExtension.lowercased())
  }

  // Can be called while drawing a row. Do not read file attributes here.
  static func isTextFilename(_ url: URL) -> Bool {
    let ext = url.pathExtension.lowercased()
    if ext.isEmpty { return supportedExtensionlessNames.contains(url.lastPathComponent.lowercased()) }
    return supportedDocumentExtensions.contains(ext) || UTType(filenameExtension: ext)?.conforms(to: .text) == true
  }

  static func isSupportedDocumentURL(_ url: URL) -> Bool {
    guard url.isFileURL else { return false }
    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentTypeKey])
    guard values?.isDirectory != true else { return false }
    return isTextFilename(url) || values?.contentType?.conforms(to: .text) == true
  }

  static func isProjectDirectory(_ url: URL) -> Bool {
    guard url.isFileURL else { return false }
    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
    return values?.isDirectory == true && values?.isPackage != true
  }
}
