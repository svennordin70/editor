// Vidar Editor

import AppKit
import WorkspaceCore

/// Serialize tree operations across all windows. File I/O runs off the main
/// actor. Only a committed operation may change a document or session.
@MainActor
final class ProjectFileActions {
  typealias Trash = @Sendable (URL) throws -> URL?
  static let shared = ProjectFileActions()
  private let trash: Trash
  private(set) var isBusy = false
  private var quitRequested = false

  init(
    trash: @escaping Trash = { url in
      var location: NSURL?
      try FileManager.default.trashItem(at: url, resultingItemURL: &location)
      return location as URL?
    }
  ) {
    self.trash = trash
  }

  private var documents: [MarkdownDocument] {
    NSDocumentController.shared.documents.compactMap { $0 as? MarkdownDocument }
  }

  func deferQuitIfBusy() -> Bool {
    guard isBusy else { return false }
    quitRequested = true
    return true
  }

  private func finish() {
    isBusy = false
    if quitRequested {
      quitRequested = false
      DispatchQueue.main.async { NSApp.terminate(nil) }
    } else {
      (NSApp.delegate as? AppDelegate)?.drainRequests()
    }
  }

  /// Snapshot edited text at the time the command is chosen. A binary or
  /// unedited file goes through FileManager's byte-for-byte copy path.
  func duplicate(_ entry: ProjectEntry) -> ProjectFileAction {
    let document = NSDocumentController.shared.document(for: entry.url) as? MarkdownDocument
    return .duplicate(entry, editedText: document?.isDocumentEdited == true ? document?.text : nil)
  }

  @discardableResult
  func perform(
    _ action: ProjectFileAction, in workspace: EditorWorkspace,
    confirmTrash: (URL, Int) -> Bool
  ) async throws -> ProjectFileChange? {
    guard !isBusy, (NSApp.delegate as? AppDelegate)?.canChangeProjectFiles != false,
      !workspace.restoringProject
    else { throw ProjectFileError.busy }
    guard let root = workspace.settings.project?.root else { throw ProjectFileError.outsideProject }
    isBusy = true
    defer { finish() }

    let plan = try await Task.detached(priority: .userInitiated) {
      try ProjectFilePlan(root: root, action: action)
    }.value
    guard WindowCoordinator.shared.project(at: root) === workspace else { return nil }
    let change = plan.change
    let open = documents
    try plan.checkOpenItems(
      documents: open.compactMap(\.fileURL),
      projects: WindowCoordinator.shared.projects.compactMap { $0.settings.project?.root })
    let affected = open.compactMap { document -> OpenItem? in
      guard let url = document.fileURL, change.affects(url) else { return nil }
      return OpenItem(document: document, original: url, wasModified: document.isDocumentEdited)
    }
    if case .trashed(let url) = change, !confirmTrash(url, affected.count) { return nil }

    let trashLocation = try await Task.detached(priority: .userInitiated) { [trash] in
      try ProjectDiskOperation.commit(plan, trash: trash)
    }.value

    // AppKit may already have delivered a presenter notification. Keep the
    // same NSDocument and never redirect a concurrent Save As to another file.
    let remaining = Set(documents.map(ObjectIdentifier.init))
    for item in affected where remaining.contains(ObjectIdentifier(item.document)) {
      item.apply(change, trashLocation: trashLocation)
    }
    updateWindows(after: change, originatingIn: workspace)
    return change
  }

  private struct OpenItem {
    let document: MarkdownDocument
    let original: URL
    let wasModified: Bool

    @MainActor
    func apply(_ change: ProjectFileChange, trashLocation: URL?) {
      let current = document.fileURL
      switch change {
      case .created:
        return
      case .moved:
        guard let next = change.updated(original), current == original || current == next else {
          return
        }
        if current != next { document.fileURL = next }
        NSDocumentController.shared.noteNewRecentDocumentURL(next)
      case .trashed(let source):
        let relocated = trashLocation.flatMap { location in
          ProjectFileChange.moved(from: source, to: location).updated(original)
        }
        guard current == original || current == relocated else { return }
        if document.isDocumentEdited || wasModified {
          // Detach from the old path and the Trash. A subsequent Save must
          // prompt for a destination. Preserve the text, undo stack and UUID.
          document.fileURL = nil
          document.fileModificationDate = nil
          document.displayName = original.lastPathComponent
          if !document.isDocumentEdited { document.updateChangeCount(.changeDone) }
        } else {
          document.close()
          return
        }
      }
      document.notifyOpenDocumentsChanged()
    }
  }

  func updateWindows(after change: ProjectFileChange, originatingIn source: EditorWorkspace?) {
    let windows = WindowCoordinator.shared
    var seen = Set<ObjectIdentifier>()
    let workspaces = windows.projects + documents.compactMap(\.workspace)
    for workspace in workspaces where seen.insert(ObjectIdentifier(workspace)).inserted {
      let old = workspace.settings
      if change.source != nil, let settings = change.updated(old), settings != old {
        workspace.settings = settings
        workspace.home?.updateTitle()
        workspace.sidebarSettingsChanged()
      }
      if let root = old.project?.root,
        change.affects(root)
          || [change.source, change.destination].compactMap({ $0 }).contains(
            where: { ProjectPath.contains($0, in: root) })
      {
        workspace.projectSidebar?.fileOperationCompleted(change, reveal: workspace === source)
      }
    }
    if change.source != nil {
      windows.history = change.updated(windows.history)
      RecoveryManager.shared.projectPathsChanged()
    } else {
      RecoveryManager.shared.scheduleSessionUpdate()
    }
  }
}

/// No AppKit state crosses this boundary. Coordinate the whole directory
/// move so other presenters see one relocation, including its descendants.
private enum ProjectDiskOperation {
  static func commit(_ plan: ProjectFilePlan, trash: ProjectFileActions.Trash) throws -> URL? {
    guard case .moved(let from, let to) = plan.change else {
      var location: URL?
      try plan.perform { location = try trash($0) }
      return location
    }

    let coordinator = NSFileCoordinator(filePresenter: nil)
    var error: NSError?
    var outcome: Result<Void, Error> = .failure(ProjectFileError.changed)
    coordinator.coordinate(
      writingItemAt: from, options: .forMoving, writingItemAt: to, options: [], error: &error
    ) { source, destination in
      outcome = Result {
        // Another presenter may have redirected a URL during coordination.
        // The user only authorized the pair we validated.
        guard ProjectPath.relative(source, to: from) == "",
          ProjectPath.relative(destination, to: to) == ""
        else { throw ProjectFileError.changed }
        coordinator.item(at: source, willMoveTo: destination)
        try plan.perform { _ in throw ProjectFileError.changed }
        coordinator.item(at: source, didMoveTo: destination)
      }
    }
    if let error { throw error }
    try outcome.get()
    return nil
  }
}
