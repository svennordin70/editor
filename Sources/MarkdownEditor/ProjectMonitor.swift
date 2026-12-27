// Vidar Editor

import Darwin
import Dispatch
import Foundation
import WorkspaceCore

/// Watch directories, not individual project documents. Reconcile the watches
/// on a serial queue so a slow volume cannot block the editor. Coalesce event
/// bursts from atomic saves, builds and source control.
final class ProjectMonitor: @unchecked Sendable {
  private let queue = DispatchQueue(label: "com.local.MarkdownEditor.projectMonitor", qos: .utility)
  private var sources: [URL: DispatchSourceFileSystemObject] = [:]
  private var pending: DispatchWorkItem?
  private let changed: @MainActor @Sendable () -> Void

  init(changed: @escaping @MainActor @Sendable () -> Void) { self.changed = changed }

  func watch(root: URL, directories: Set<URL>) {
    queue.async { [self] in
      // Leave descriptor headroom for documents and other project windows.
      var wanted: Set<URL> = [
        root, root.appendingPathComponent(ProjectFolder.profileName, isDirectory: false),
      ]
      for url in directories.sorted(by: { $0.path < $1.path }).prefix(48) { wanted.insert(url) }
      for url in Array(sources.keys) where !wanted.contains(url) {
        sources.removeValue(forKey: url)?.cancel()
      }
      for url in wanted where sources[url] == nil {
        let fd = url.withUnsafeFileSystemRepresentation { path -> Int32 in
          guard let path else { return -1 }
          return Darwin.open(path, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW)
        }
        guard fd >= 0 else { continue }
        let source = DispatchSource.makeFileSystemObjectSource(
          fileDescriptor: fd, eventMask: [.write, .rename, .delete, .revoke, .attrib], queue: queue)
        source.setCancelHandler { _ = Darwin.close(fd) }
        source.setEventHandler { [weak self] in self?.receivedEvent(at: url) }
        sources[url] = source
        source.resume()
      }
    }
  }

  private func receivedEvent(at url: URL) {
    guard let source = sources[url] else { return }
    if !source.data.intersection([.rename, .delete, .revoke]).isEmpty {
      sources.removeValue(forKey: url)?.cancel()
    }
    pending?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let change = self?.changed else { return }
      DispatchQueue.main.async { change() }
    }
    pending = work
    queue.asyncAfter(deadline: .now() + 0.25, execute: work)
  }

  func stop() {
    queue.async { [self] in
      pending?.cancel()
      sources.values.forEach { $0.cancel() }
      sources.removeAll()
    }
  }
}
