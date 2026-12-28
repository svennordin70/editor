// Vidar Editor

import Foundation

/// Path comparisons here are lexical. They are also used after a move, when
/// the original directory no longer exists. Disk validation is separate.
package enum ProjectPath {
  package static func relative(_ item: URL, to root: URL) -> String? {
    guard item.isFileURL, root.isFileURL else { return nil }
    // The project root and open documents are canonicalized on open. Do
    // not standardize a new path through a link or fold a ".." at drop time.
    let base = root.pathComponents
    let path = item.pathComponents
    guard !path.contains(".."), !path.contains(".") else { return nil }
    guard path.starts(with: base, by: { $0.utf8.elementsEqual($1.utf8) }) else { return nil }
    return path.dropFirst(base.count).joined(separator: "/")
  }

  package static func contains(_ item: URL, in folder: URL) -> Bool {
    relative(item, to: folder) != nil
  }

  package static func canMove(_ source: URL, into folder: URL, root: URL) -> Bool {
    guard let tail = relative(source, to: root), !tail.isEmpty,
      contains(folder, in: root), !contains(folder, in: source)
    else { return false }
    return relative(folder, to: source.deletingLastPathComponent()) != ""
  }

  /// Ancestors in the project, excluding the always-visible root.
  package static func parents(of url: URL, in root: URL) -> [URL] {
    guard let path = relative(url, to: root) else { return [] }
    var current = root
    return path.split(separator: "/").dropLast().map {
      current.appendPathComponent(String($0), isDirectory: true)
      return current
    }
  }
}

package enum ProjectFileChange: Equatable, Sendable {
  case created(URL)
  case moved(from: URL, to: URL)
  case trashed(URL)

  package var source: URL? {
    switch self {
    case .created: return nil
    case .moved(let url, _), .trashed(let url): return url
    }
  }

  package var destination: URL? {
    switch self {
    case .created(let url), .moved(_, let url): return url
    case .trashed: return nil
    }
  }

  package func affects(_ url: URL) -> Bool {
    guard let source else { return false }
    return ProjectPath.contains(url, in: source)
  }

  /// Returns the original URL for unaffected items and nil for removed ones.
  package func updated(_ url: URL) -> URL? {
    guard let source, let tail = ProjectPath.relative(url, to: source) else { return url }
    guard let destination else { return nil }
    if tail.isEmpty { return destination }
    return destination.appendingPathComponent(tail, isDirectory: url.hasDirectoryPath)
  }

  // A removed project drops out of recent projects. The app checks for
  // live project roots before asking the user to confirm a Trash operation.
  package func updated(_ settings: WindowSettings) -> WindowSettings? {
    var result = settings
    result.openDirectory = settings.openDirectory.flatMap { updated($0) }
    result.saveDirectory = settings.saveDirectory.flatMap { updated($0) }
    if var project = settings.project {
      guard let newRoot = updated(project.root) else { return nil }
      if newRoot != project.root && settings.name == project.root.lastPathComponent {
        result.name = newRoot.lastPathComponent
      }
      project.root = newRoot
      project.expanded = project.expanded.compactMap { updated($0) }
        .filter { ProjectPath.contains($0, in: newRoot) }
      result.project = project
    }
    return result
  }

  package func updated(_ history: ProjectHistory) -> ProjectHistory {
    ProjectHistory(
      history.windows.compactMap { state in
        guard let settings = updated(state.settings) else { return nil }
        var result = state
        result.settings = settings
        result.tabs = state.tabs.compactMap { tab in
          guard let old = tab.fileURL, let path = updated(old) else { return nil }
          var copy = tab
          copy.fileURL = path
          if path != old { copy.displayName = path.lastPathComponent }
          return copy
        }
        return result
      })
  }
}
