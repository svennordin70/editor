// Vidar Editor

import Foundation

package struct RestoredSession: Sendable {
  package var session: WindowSession
  package var copies: [UUID: String]
  package fileprivate(set) var unreadableCopies = Set<UUID>()

  package init(session: WindowSession = WindowSession(windows: []), copies: [UUID: String] = [:]) {
    self.session = session
    self.copies = copies
  }
}

// Call on one serial queue. A snapshot is staged under a fresh UUID, then
// committed by atomically replacing the manifest. A failed write leaves
// every file referenced by the last committed manifest intact.
package struct SessionStore: Sendable {
  private struct Manifest: Codable {
    let version: Int
    let session: WindowSession
    let copies: [UUID: UUID]
  }

  private struct Recovery: Codable {
    let tabID: UUID
    let text: String
  }

  private let directory: URL
  private var manifestURL: URL { directory.appendingPathComponent("Session.json") }
  private var recoveryDirectory: URL {
    directory.appendingPathComponent("Recovery", isDirectory: true)
  }

  package init(directory: URL) {
    self.directory = directory
  }

  private func file(_ id: UUID) -> URL {
    recoveryDirectory.appendingPathComponent(id.uuidString + ".json")
  }

  private func readManifest() throws -> Manifest {
    guard FileManager.default.fileExists(atPath: manifestURL.path) else {
      return Manifest(version: 2, session: WindowSession(windows: []), copies: [:])
    }
    let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL))
    guard manifest.version == 2 else { throw CocoaError(.fileReadCorruptFile) }
    return manifest
  }

  package func load() throws -> RestoredSession {
    let manifest = try readManifest()
    var result = RestoredSession(session: manifest.session.normalized())
    for tab in result.session.windows.flatMap(\.tabs) where tab.isModified {
      guard let id = manifest.copies[tab.id] else { continue }
      do {
        let copy = try JSONDecoder().decode(Recovery.self, from: Data(contentsOf: file(id)))
        guard copy.tabID == tab.id else { throw CocoaError(.fileReadCorruptFile) }
        result.copies[tab.id] = copy.text
      } catch {
        // Preserve the unreadable file for manual recovery and continue
        // restoring all other documents.
        result.unreadableCopies.insert(id)
        NSLog("Vidar recovery failed for %@: %@", id.uuidString, error.localizedDescription)
      }
    }
    return result
  }

  package func save(
    _ snapshot: WindowSession, updates: [UUID: String] = [:], preserving: Set<UUID> = []
  ) throws {
    let session = snapshot.normalized()
    let old = try readManifest()
    let manager = FileManager.default
    try manager.createDirectory(at: recoveryDirectory, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    var copies: [UUID: UUID] = [:]
    var staged: [UUID] = []
    do {
      for tab in session.windows.flatMap(\.tabs) where tab.isModified {
        if let text = updates[tab.id] {
          let id = UUID()
          let data = try encoder.encode(Recovery(tabID: tab.id, text: text))
          try data.write(to: file(id), options: .atomic)
          staged.append(id)
          copies[tab.id] = id
        } else {
          copies[tab.id] = old.copies[tab.id]
        }
      }
      let manifest = Manifest(version: 2, session: session, copies: copies)
      try encoder.encode(manifest).write(to: manifestURL, options: .atomic)
    } catch {
      for id in staged { try? manager.removeItem(at: file(id)) }
      throw error
    }
    for id in Set(old.copies.values).subtracting(copies.values).subtracting(preserving) {
      try? manager.removeItem(at: file(id))
    }
  }
}
