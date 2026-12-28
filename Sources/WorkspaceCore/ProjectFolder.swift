// Vidar Editor

import Foundation

/// A directory defines membership. The optional profile is portable and carries
/// no machine-specific paths, history, permissions or executable instructions.
package struct ProjectFolder: Sendable {
  package static let profileName = "project.vidar"
  private static let maxBytes = 65_536

  private struct Profile: Codable {
    let name: String?
  }

  package let root: URL
  package let name: String
  package let profileWarning: String?

  private static func directory(_ url: URL) throws -> URL {
    guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
    let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
    let root = URL(fileURLWithPath: resolved.path, isDirectory: true)
    guard try root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
      throw CocoaError(.fileReadUnknown, userInfo: [NSURLErrorKey: url])
    }
    return root
  }

  package static func create(at url: URL, name: String?) throws -> Self {
    let root = try directory(url)
    let profile = Profile(name: name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    var data = try encoder.encode(profile)
    data.append(0x0A)
    guard data.count <= maxBytes else { throw CocoaError(.fileWriteInvalidFileName) }
    // Exclusive creation also handles races and an existing dangling symlink.
    try data.write(
      to: root.appendingPathComponent(profileName, isDirectory: false), options: .withoutOverwriting
    )
    return try open(root)
  }

  package static func open(_ url: URL) throws -> Self {
    let root = try directory(url)
    let fallback = root.lastPathComponent
    let file = root.appendingPathComponent(profileName, isDirectory: false)
    do {
      let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
      guard values.isRegularFile == true, values.isSymbolicLink != true else {
        throw CocoaError(.fileReadCorruptFile)
      }
      let handle = try FileHandle(forReadingFrom: file)
      defer { try? handle.close() }
      guard let data = try handle.read(upToCount: maxBytes + 1), data.count <= maxBytes else {
        throw CocoaError(.fileReadCorruptFile)
      }
      let profile = try JSONDecoder().decode(Profile.self, from: data)
      let name = profile.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      return Self(root: root, name: name.isEmpty ? fallback : name, profileWarning: nil)
    } catch let error as CocoaError
      where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
    {
      return Self(root: root, name: fallback, profileWarning: nil)
    } catch {
      return Self(root: root, name: fallback, profileWarning: error.localizedDescription)
    }
  }
}

package struct ProjectSettings: Codable, Equatable, Sendable {
  package var root: URL
  package var showHidden = false
  package var openFilesExpanded = true
  package var projectFilesExpanded = true
  package var expanded: [URL] = []

  package init(root: URL) { self.root = root }
}

extension WindowSettings {
  package mutating func setProject(_ folder: ProjectFolder) {
    if project?.root != folder.root {
      project = ProjectSettings(root: folder.root)
      sidebarWidth = 265
      openDirectory = folder.root
      saveDirectory = nil
    }
    name = folder.name
  }

  package var defaultSaveDirectory: URL? {
    project?.root ?? saveDirectory ?? openDirectory
  }
}

/// Only explicitly closed projects go in this list. Reusable layout metadata
/// never holds draft contents. The live session owns all recovery copies.
package struct ProjectHistory {
  private(set) package var windows: [WindowState] = []

  package init(_ layouts: [WindowState] = []) {
    for state in layouts.reversed() { remember(state) }
  }

  package mutating func remember(_ layout: WindowState) {
    guard let root = layout.settings.project?.root, root.isFileURL else { return }
    windows.removeAll { $0.settings.project?.root == root }
    var saved = layout
    saved.tabs = layout.tabs.compactMap { tab in
      guard tab.fileURL?.isFileURL == true else { return nil }
      var clean = tab
      clean.isModified = false
      return clean
    }
    if !saved.tabs.contains(where: { $0.id == saved.selected }) {
      saved.selected = saved.tabs.first?.id ?? saved.settings.id
    }
    windows.insert(saved, at: 0)
    windows = Array(windows.prefix(50))
  }

  package mutating func take(_ root: URL) -> WindowState? {
    guard let i = windows.firstIndex(where: { $0.settings.project?.root == root }) else {
      return nil
    }
    return windows.remove(at: i)
  }
}
