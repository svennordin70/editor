// Vidar Editor

import Foundation

package struct ProjectEntry: Equatable, Sendable {
  package enum Kind: Sendable { case folder, file, link, package, unavailable }
  package let url: URL
  package let name: String
  package let kind: Kind
  // A prefetched timestamp can flag a replaced row before a command
  // starts. ProjectFilePlan also checks the device and inode at commit.
  package let creationDate: Date?

  fileprivate init(_ url: URL, keys: Set<URLResourceKey>) {
    self.url = url
    name = url.lastPathComponent
    guard let values = try? url.resourceValues(forKeys: keys) else {
      kind = .unavailable
      creationDate = nil
      return
    }
    creationDate = values.creationDate
    if values.isSymbolicLink == true {
      kind = .link
    } else if values.isDirectory == true {
      kind = values.isPackage == true ? .package : .folder
    } else {
      kind = values.isRegularFile == true ? .file : .unavailable
    }
  }

  fileprivate static func ordered(_ a: Self, _ b: Self) -> Bool {
    if (a.kind == .folder) != (b.kind == .folder) { return a.kind == .folder }
    let order = a.name.localizedStandardCompare(b.name)
    if order != .orderedSame { return order == .orderedAscending }
    return a.url.absoluteString.utf8.lexicographicallyPrecedes(b.url.absoluteString.utf8)
  }
}

/// All directory I/O, filtering and sorting run outside the AppKit main actor.
/// Never follow directory links or enumerate descendants merely to draw a row.
package struct ProjectCatalog: Sendable {
  package let root: URL
  package let showHidden: Bool
  private static let keys: Set<URLResourceKey> = [
    .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey, .creationDateKey,
  ]

  package init(root: URL, showHidden: Bool) {
    self.root = root
    self.showHidden = showHidden
  }

  package func children(of folder: URL) throws -> [ProjectEntry] {
    try Task.checkCancellation()
    let urls = try FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: Array(Self.keys),
      options: showHidden ? [] : [.skipsHiddenFiles])
    var entries = [ProjectEntry]()
    entries.reserveCapacity(urls.count)
    for url in urls {
      try Task.checkCancellation()
      entries.append(ProjectEntry(url, keys: Self.keys))
    }
    return entries.sorted(by: ProjectEntry.ordered)
  }

  package struct Listing: Sendable {
    package var contents: [URL: [ProjectEntry]] = [:]
    package var errors: [URL: String] = [:]
    // Parents precede their children, including a child which could not be read.
    package var expandedFolders: [ProjectEntry] = []
    package init() {}
  }

  // Only descend through a matching child of a listed directory. An old
  // expansion path in a session cannot introduce another root.
  package func listing(expanded: Set<URL>, cached: Listing? = nil) throws -> Listing {
    var pending = [root]
    var result = Listing()
    while let folder = pending.popLast() {
      try Task.checkCancellation()
      guard result.contents[folder] == nil else { continue }
      do {
        let entries = try cached?.contents[folder] ?? children(of: folder)
        result.contents[folder] = entries
        for entry in entries where entry.kind == .folder && expanded.contains(entry.url) {
          result.expandedFolders.append(entry)
          pending.append(entry.url)
        }
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        result.errors[folder] = error.localizedDescription
      }
    }
    return result
  }

  package struct Matches: Sendable {
    package let files: [ProjectEntry]
    package let truncated: Bool
    package let skipped: Int
  }

  // The recursive walk is opt-in, only while a filename filter has text.
  // Do not read file contents or build a full-project index.
  package func search(_ query: String, limit: Int = 500) throws -> Matches {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty, limit > 0 else {
      return Matches(files: [], truncated: false, skipped: 0)
    }
    try Task.checkCancellation()
    var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
    if !showHidden { options.insert(.skipsHiddenFiles) }
    var skipped = 0
    guard
      let items = FileManager.default.enumerator(
        at: root, includingPropertiesForKeys: Array(Self.keys), options: options,
        errorHandler: { _, _ in
          skipped += 1
          return true
        })
    else { throw CocoaError(.fileReadUnknown) }
    var results = [ProjectEntry]()
    var truncated = false
    for case let url as URL in items {
      try Task.checkCancellation()
      let entry = ProjectEntry(url, keys: Self.keys)
      if entry.kind == .package || entry.kind == .link {
        items.skipDescendants()
      }
      guard entry.kind != .folder && entry.name.localizedCaseInsensitiveContains(needle) else {
        continue
      }
      if results.count == limit {
        truncated = true
        break
      }
      results.append(entry)
    }
    return Matches(
      files: results.sorted(by: ProjectEntry.ordered), truncated: truncated, skipped: skipped)
  }
}
