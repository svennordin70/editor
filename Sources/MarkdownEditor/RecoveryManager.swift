// Vidar Editor

import AppKit
import WorkspaceCore

@MainActor
final class RecoveryManager {
  static let shared = RecoveryManager()

  private let store: SessionStore
  private let persistenceQueue = DispatchQueue(
    label: "com.local.MarkdownEditor.recovery", qos: .utility)
  private var timer: Timer?
  private var pending: DispatchWorkItem?
  private var ready = false
  private var protectedCopies = Set<UUID>()
  private var quitting: WindowSession?

  private init() {
    let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent(AppConstants.applicationSupportDirectoryName, isDirectory: true)
      .appendingPathComponent("Windows-v2", isDirectory: true)
    store = SessionStore(directory: root)
  }

  func restore() async throws -> RestoredSession {
    let result: RestoredSession = try await withCheckedThrowingContinuation { continuation in
      persistenceQueue.async { [store] in
        continuation.resume(with: Result { try store.load() })
      }
    }
    protectedCopies = result.unreadableCopies
    return result
  }

  // A partial restore must never replace the last complete manifest.
  func restorationFinished() {
    ready = true
    settingsDidChange()
    scheduleSessionUpdate()
  }

  func settingsDidChange() {
    timer?.invalidate()
    timer = nil
    let settings = AppSettings.shared
    guard ready, settings.recoveryAutosaveEnabled else { return }
    let interval = max(60.0, settings.recoveryAutosaveIntervalMinutes * 60.0)
    let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.persist(includeCopies: true) }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func scheduleSessionUpdate() {
    guard ready else { return }
    pending?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.persist(includeCopies: false) }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
  }

  // Commit the new paths without waiting for the normal edit debounce.
  // Keep the same recovery identifiers and honor the user's copy preference.
  func projectPathsChanged() {
    pending?.cancel()
    persist(includeCopies: AppSettings.shared.recoveryAutosaveEnabled)
  }

  private func persist(includeCopies: Bool) {
    guard ready else { return }
    let session = WindowCoordinator.shared.snapshot()
    var copies: [UUID: String] = [:]
    if includeCopies {
      for case let document as MarkdownDocument in NSDocumentController.shared.documents
      where document.isDocumentEdited {
        copies[document.recoveryIdentifier] = document.text
      }
    }
    persistenceQueue.async { [store, copies, protectedCopies] in
      do {
        try store.save(session, updates: copies, preserving: protectedCopies)
      } catch {
        NSLog("Vidar session write failed: %@", error.localizedDescription)
      }
    }
  }

  // AppKit may close documents while reviewing changes on Quit. Capture
  // the order before those prompts and final URLs as each document closes.
  // A cancelled Quit never commits this layout. The next attempt replaces it.
  func beginTermination() {
    guard ready else { return }
    quitting = WindowCoordinator.shared.snapshot()
  }

  func noteFinalURL(of document: MarkdownDocument) {
    guard let url = document.fileURL, var session = quitting else { return }
    for w in session.windows.indices {
      if let i = session.windows[w].tabs.firstIndex(where: { $0.id == document.recoveryIdentifier })
      {
        session.windows[w].tabs[i].fileURL = url
        session.windows[w].tabs[i].displayName = url.lastPathComponent
        session.windows[w].settings = document.workspace?.settings ?? session.windows[w].settings
        quitting = session
        return
      }
    }
  }

  func finishTermination() {
    guard ready else { return }
    ready = false
    pending?.cancel()
    timer?.invalidate()
    for case let document as MarkdownDocument in NSDocumentController.shared.documents {
      noteFinalURL(of: document)
    }
    let session = (quitting ?? WindowCoordinator.shared.snapshot()).afterSuccessfulQuit()
    persistenceQueue.sync {
      do {
        try store.save(session, preserving: protectedCopies)
      } catch {
        NSLog("Vidar could not save the final layout: %@", error.localizedDescription)
      }
    }
  }
}
