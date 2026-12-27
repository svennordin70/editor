// Vidar Editor

import AppKit

struct RestorableDocument {
  let recoveryIdentifier: UUID
  let originalURL: URL?
  let displayName: String
  let recoveredText: String?
  let shouldMarkModified: Bool
  let openedAt: Date?
  let sidebarColor: SidebarDocumentColor
}

final class RecoveryManager: @unchecked Sendable {
  private struct SessionManifest: Codable {
    let formatVersion: Int
    let savedAt: Date
    let documents: [SessionEntry]
  }

  private struct SessionEntry: Codable {
    let recoveryIdentifier: UUID
    let originalPath: String?
    let displayName: String
    let recoveryFileName: String?
    let wasModified: Bool
    let openedAtTimestamp: Double?
    let sidebarColor: String?
  }

  private struct RecoveryPayload: Codable {
    let formatVersion: Int
    let recoveryIdentifier: UUID
    let originalPath: String?
    let displayName: String
    let text: String
    let savedAt: Date
  }

  private struct DocumentSnapshot: Sendable {
    let recoveryIdentifier: UUID
    let originalPath: String?
    let displayName: String
    let text: String
    let isModified: Bool
    let openedAt: Date
    let sidebarColor: String
  }

  static let shared = RecoveryManager()

  private let fileManager = FileManager.default
  private let persistenceQueue = DispatchQueue(
    label: "com.local.MarkdownEditor.recovery",
    qos: .utility
  )
  private var autosaveTimer: Timer?
  private var persistWorkItem: DispatchWorkItem?

  private init() {}

  func startAutosaveTimer() {
    autosaveTimer?.invalidate()
    autosaveTimer = nil

    let settings = AppSettings.shared
    guard settings.recoveryAutosaveEnabled else {
      return
    }

    let interval = max(60.0, settings.recoveryAutosaveIntervalMinutes * 60.0)
    autosaveTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) {
      [weak self] _ in
      self?.persistCurrentSession(includeRecoveryCopies: true)
    }
  }

  func settingsDidChange() {
    startAutosaveTimer()
  }

  func scheduleSessionUpdate() {
    persistWorkItem?.cancel()
    let workItem = DispatchWorkItem { [weak self] in
      self?.persistCurrentSession(includeRecoveryCopies: false)
    }
    persistWorkItem = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: workItem)
  }

  func persistCurrentSession(
    includeRecoveryCopies: Bool,
    synchronously: Bool = false
  ) {
    var seenRecoveryIdentifiers = Set<UUID>()
    var seenSavedPaths = Set<String>()

    let snapshots = NSDocumentController.shared.documents.compactMap {
      document -> DocumentSnapshot? in
      guard let document = document as? MarkdownDocument else {
        return nil
      }

      guard seenRecoveryIdentifiers.insert(document.recoveryIdentifier).inserted else {
        return nil
      }

      let originalPath = document.fileURL?.standardizedFileURL.path
      if let originalPath, !seenSavedPaths.insert(originalPath).inserted {
        return nil
      }

      return DocumentSnapshot(
        recoveryIdentifier: document.recoveryIdentifier,
        originalPath: originalPath,
        displayName: document.displayName,
        text: document.text,
        isModified: document.isDocumentEdited,
        openedAt: document.openedAt,
        sidebarColor: document.sidebarColor.rawValue
      )
    }

    let work: @Sendable () -> Void = { [weak self] in
      guard let self else {
        return
      }

      self.persist(
        snapshots: snapshots,
        includeRecoveryCopies: includeRecoveryCopies
      )
    }

    if synchronously {
      persistenceQueue.sync(execute: work)
    } else {
      persistenceQueue.async(execute: work)
    }
  }

  func loadRestorationPlan() -> [RestorableDocument] {
    guard let data = try? Data(contentsOf: manifestURL),
      let manifest = try? decoded(SessionManifest.self, from: data)
    else {
      return []
    }

    var seenRecoveryIdentifiers = Set<UUID>()
    var seenSavedPaths = Set<String>()

    return manifest.documents.enumerated().compactMap { index, entry in
      guard seenRecoveryIdentifiers.insert(entry.recoveryIdentifier).inserted else {
        return nil
      }

      let originalURL = entry.originalPath.map { URL(fileURLWithPath: $0).standardizedFileURL }
      if let originalURL, !seenSavedPaths.insert(originalURL.path).inserted {
        return nil
      }

      var recoveredText: String?

      if let recoveryFileName = entry.recoveryFileName {
        let recoveryURL = recoveryDirectoryURL.appendingPathComponent(recoveryFileName)
        if let data = try? Data(contentsOf: recoveryURL),
          let payload = try? decoded(RecoveryPayload.self, from: data)
        {
          recoveredText = payload.text
        }
      }

      if originalURL == nil, recoveredText == nil, entry.wasModified {
        return nil
      }

      if let originalURL, !fileManager.fileExists(atPath: originalURL.path), recoveredText == nil {
        return nil
      }

      let legacyOpenedAt = manifest.savedAt.addingTimeInterval(Double(index))
      return RestorableDocument(
        recoveryIdentifier: entry.recoveryIdentifier,
        originalURL: originalURL,
        displayName: entry.displayName,
        recoveredText: recoveredText,
        shouldMarkModified: entry.wasModified && recoveredText != nil,
        openedAt: entry.openedAtTimestamp.map(Date.init(timeIntervalSinceReferenceDate:))
          ?? legacyOpenedAt,
        sidebarColor: SidebarDocumentColor(rawValue: entry.sidebarColor ?? "") ?? .none
      )
    }
  }

  private func persist(snapshots: [DocumentSnapshot], includeRecoveryCopies: Bool) {
    do {
      try fileManager.createDirectory(
        at: recoveryDirectoryURL,
        withIntermediateDirectories: true
      )

      var retainedRecoveryFiles = Set<String>()
      let entries = try snapshots.map { snapshot -> SessionEntry in
        let identifier = snapshot.recoveryIdentifier
        let recoveryFileName = "\(identifier.uuidString).json"
        let recoveryURL = recoveryDirectoryURL.appendingPathComponent(recoveryFileName)
        let shouldWriteRecovery = includeRecoveryCopies && snapshot.isModified
        let shouldRetainExistingRecovery =
          snapshot.isModified && fileManager.fileExists(atPath: recoveryURL.path)

        if shouldWriteRecovery {
          let payload = RecoveryPayload(
            formatVersion: 1,
            recoveryIdentifier: identifier,
            originalPath: snapshot.originalPath,
            displayName: snapshot.displayName,
            text: snapshot.text,
            savedAt: Date()
          )
          let data = try encodedData(payload)
          try data.write(to: recoveryURL, options: .atomic)
          retainedRecoveryFiles.insert(recoveryFileName)
        } else if shouldRetainExistingRecovery {
          retainedRecoveryFiles.insert(recoveryFileName)
        } else {
          try? fileManager.removeItem(at: recoveryURL)
        }

        let hasRecoveryFile = shouldWriteRecovery || shouldRetainExistingRecovery
        return SessionEntry(
          recoveryIdentifier: identifier,
          originalPath: snapshot.originalPath,
          displayName: snapshot.displayName,
          recoveryFileName: hasRecoveryFile ? recoveryFileName : nil,
          wasModified: snapshot.isModified,
          openedAtTimestamp: snapshot.openedAt.timeIntervalSinceReferenceDate,
          sidebarColor: snapshot.sidebarColor
        )
      }

      let manifest = SessionManifest(
        formatVersion: 2,
        savedAt: Date(),
        documents: entries
      )
      try encodedData(manifest).write(to: manifestURL, options: .atomic)
      removeOrphanedRecoveryFiles(retaining: retainedRecoveryFiles)
    } catch {
      NSLog("%@ recovery save failed: %@", AppConstants.applicationName, error.localizedDescription)
    }
  }

  private func decoded<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(type, from: data)
  }

  private func encodedData<T: Encodable>(_ value: T) throws -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(value)
  }

  private func removeOrphanedRecoveryFiles(retaining fileNames: Set<String>) {
    guard
      let urls = try? fileManager.contentsOfDirectory(
        at: recoveryDirectoryURL,
        includingPropertiesForKeys: nil
      )
    else {
      return
    }

    for url in urls where url.pathExtension == "json" && !fileNames.contains(url.lastPathComponent)
    {
      try? fileManager.removeItem(at: url)
    }
  }

  private var applicationSupportURL: URL {
    let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return baseURL.appendingPathComponent(
      AppConstants.applicationSupportDirectoryName, isDirectory: true)
  }

  private var recoveryDirectoryURL: URL {
    applicationSupportURL.appendingPathComponent("Recovery", isDirectory: true)
  }

  private var manifestURL: URL {
    applicationSupportURL.appendingPathComponent("OpenDocuments.json")
  }
}
