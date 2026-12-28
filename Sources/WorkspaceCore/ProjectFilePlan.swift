// Vidar Editor

import Foundation

#if os(macOS)
  import Darwin
#endif

package enum ProjectFileError: LocalizedError, Equatable {
  case invalidName, outsideProject, unavailable, changed, invalidMove
  case conflict(String)
  case openProject, openDestination, busy

  package var errorDescription: String? {
    switch self {
    case .invalidName: return "Enter one name without a slash, colon or control character."
    case .outsideProject: return "The item must be inside this project."
    case .unavailable:
      return "Choose a regular file or folder. Links and packages are read-only here."
    case .changed: return "The item or its parent changed. Refresh Project Files and try again."
    case .invalidMove: return "Choose a different folder outside the item being moved."
    case .conflict(let name): return "An item named “\(name)” already exists. Nothing was replaced."
    case .openProject:
      return "Close the project inside this folder before moving the folder to Trash."
    case .openDestination: return "That destination is already open in Vidar. Choose another name."
    case .busy: return "Wait for the current file operation to finish."
    }
  }
}

package enum ProjectFileAction: Sendable {
  case newFile(in: URL, name: String)
  case newFolder(in: URL, name: String)
  case rename(ProjectEntry, to: String)
  case move(ProjectEntry, into: URL)
  case duplicate(ProjectEntry, editedText: String?)
  case trash(ProjectEntry)

  package var entry: ProjectEntry? {
    switch self {
    case .newFile, .newFolder: return nil
    case .rename(let entry, _), .move(let entry, _), .duplicate(let entry, _), .trash(let entry):
      return entry
    }
  }
}

/// Prepare and commit are separate so that a confirmation can be tied to
/// the selected filesystem object, including when a menu has been open.
package struct ProjectFilePlan: Sendable {
  package let change: ProjectFileChange
  private let root: URL
  private let action: ProjectFileAction
  private let original: Identity?
  private let parent: Identity?

  private struct Identity: Equatable, Sendable {
    let device: UInt64
    let inode: UInt64

    init(_ url: URL, directory: Bool) throws {
      let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
      guard let type = attributes[.type] as? FileAttributeType,
        type == (directory ? .typeDirectory : .typeRegular),
        let device = attributes[.systemNumber] as? NSNumber,
        let inode = attributes[.systemFileNumber] as? NSNumber
      else { throw ProjectFileError.unavailable }
      self.device = device.uint64Value
      self.inode = inode.uint64Value
    }
  }

  package init(root: URL, action: ProjectFileAction) throws {
    self.root = root
    self.action = action
    if let entry = action.entry {
      original = try Self.validate(entry, root: root)
      if let listed = entry.creationDate {
        var url = entry.url
        url.removeAllCachedResourceValues()
        let current = try url.resourceValues(forKeys: [.creationDateKey])
        guard current.creationDate == listed else { throw ProjectFileError.changed }
      }
    } else {
      original = nil
    }

    switch action {
    case .newFile(let folder, let name):
      change = .created(try Self.child(named: name, in: folder, directory: false))
    case .newFolder(let folder, let name):
      change = .created(try Self.child(named: name, in: folder, directory: true))
    case .rename(let entry, let name):
      let url = try Self.child(
        named: name, in: entry.url.deletingLastPathComponent(), directory: entry.kind == .folder)
      change = .moved(from: entry.url, to: url)
    case .move(let entry, let folder):
      guard ProjectPath.canMove(entry.url, into: folder, root: root) else {
        throw ProjectFileError.invalidMove
      }
      let url = folder.appendingPathComponent(entry.name, isDirectory: entry.kind == .folder)
      change = .moved(from: entry.url, to: url)
    case .duplicate(let entry, _):
      guard entry.kind == .file else { throw ProjectFileError.unavailable }
      change = .created(try Self.copyURL(for: entry.url))
    case .trash(let entry):
      change = .trashed(entry.url)
    }

    if let destination = change.destination {
      parent = try Self.validateParent(of: destination, root: root)
      try Self.requireUnused(destination)
    } else {
      parent = nil
    }
  }

  private static func child(named name: String, in directory: URL, directory isFolder: Bool) throws
    -> URL
  {
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      name != ".", name != "..", !name.contains("/"), !name.contains(":"),
      name.rangeOfCharacter(from: .controlCharacters) == nil
    else { throw ProjectFileError.invalidName }
    return directory.appendingPathComponent(name, isDirectory: isFolder)
  }

  private static func validateParent(of url: URL, root: URL) throws -> Identity {
    guard let tail = ProjectPath.relative(url, to: root), !tail.isEmpty else {
      throw ProjectFileError.outsideProject
    }
    let folder = url.deletingLastPathComponent()
    // Never follow a linked ancestor, even if the visible row predates it.
    guard ProjectPath.relative(folder.resolvingSymlinksInPath(), to: folder) == "",
      ProjectPath.relative(root.resolvingSymlinksInPath(), to: root) == ""
    else { throw ProjectFileError.outsideProject }
    if folder != root, try folder.resourceValues(forKeys: [.isPackageKey]).isPackage == true {
      throw ProjectFileError.unavailable
    }
    return try Identity(folder, directory: true)
  }

  private static func validate(_ entry: ProjectEntry, root: URL) throws -> Identity {
    guard entry.kind == .file || entry.kind == .folder else { throw ProjectFileError.unavailable }
    _ = try validateParent(of: entry.url, root: root)
    return try Identity(entry.url, directory: entry.kind == .folder)
  }

  // attributesOfItem also sees dangling symlinks. A permissions error is
  // not evidence that a destination is free.
  private static func requireUnused(_ url: URL) throws {
    do {
      _ = try FileManager.default.attributesOfItem(atPath: url.path)
    } catch let error as CocoaError
      where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
    {
      return
    }
    throw ProjectFileError.conflict(url.lastPathComponent)
  }

  private static func copyURL(for source: URL) throws -> URL {
    let folder = source.deletingLastPathComponent()
    let stem = source.deletingPathExtension().lastPathComponent
    let suffix = source.pathExtension.isEmpty ? "" : "." + source.pathExtension
    for index in 1...10000 {
      let number = index == 1 ? "" : " \(index)"
      let url = folder.appendingPathComponent(stem + " copy" + number + suffix, isDirectory: false)
      do {
        try requireUnused(url)
        return url
      } catch ProjectFileError.conflict { continue }
    }
    throw ProjectFileError.conflict(stem + " copy" + suffix)
  }

  package func checkOpenItems(documents: [URL], projects: [URL]) throws {
    if case .trashed = change, projects.contains(where: change.affects) {
      throw ProjectFileError.openProject
    }
    if let destination = change.destination,
      (documents + projects).contains(where: { ProjectPath.contains($0, in: destination) })
    {
      throw ProjectFileError.openDestination
    }
  }

  /// The caller supplies the system Trash operation. There is deliberately
  /// no fallback to deleting a file if the volume cannot provide a Trash.
  package func perform(trash: (URL) throws -> Void) throws {
    if let entry = action.entry, try Self.validate(entry, root: root) != original {
      throw ProjectFileError.changed
    }
    if let destination = change.destination {
      guard try Self.validateParent(of: destination, root: root) == parent else {
        throw ProjectFileError.changed
      }
      try Self.requireUnused(destination)
    }
    switch (action, change) {
    case (.newFile, .created(let url)):
      try Data().write(to: url, options: .withoutOverwriting)
    case (.newFolder, .created(let url)):
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    case (.duplicate(let entry, let text), .created(let url)):
      if let text {
        try Data(text.utf8).write(to: url, options: .withoutOverwriting)
      } else {
        try FileManager.default.copyItem(at: entry.url, to: url)
      }
    case (_, .moved(let old, let new)):
      try Self.moveExclusively(from: old, to: new)
    case (.trash, .trashed(let url)):
      try trash(url)
    default:
      throw ProjectFileError.changed
    }
  }

  private static func moveExclusively(from old: URL, to new: URL) throws {
    #if os(macOS)
      // Check and rename in one filesystem operation. A second process
      // creating the destination after preflight must never be overwritten.
      let result = old.withUnsafeFileSystemRepresentation { source in
        new.withUnsafeFileSystemRepresentation { destination -> Int32 in
          guard let source, let destination else { return EINVAL }
          return Darwin.renamex_np(source, destination, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
        }
      }
      if result == EEXIST { throw ProjectFileError.conflict(new.lastPathComponent) }
      if result != 0 {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(result), userInfo: [NSURLErrorKey: old])
      }
    #else
      try FileManager.default.moveItem(at: old, to: new)
    #endif
  }
}
