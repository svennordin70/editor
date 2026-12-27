// Vidar Editor

import AppKit
import WorkspaceCore

// One instance belongs to a visible editor window, shared by all of its tabs.
// It owns no documents. NSDocumentController remains their sole registry.
@MainActor
final class EditorWorkspace {
  var settings: WindowSettings
  fileprivate var activity: UInt64 = 0
  fileprivate weak var group: NSWindowTabGroup?
  private var observation: NSKeyValueObservation?

  init(settings: WindowSettings = WindowSettings()) {
    self.settings = settings
  }

  fileprivate func observe(_ newGroup: NSWindowTabGroup?) {
    guard group !== newGroup else { return }
    group = newGroup
    observation = newGroup?.observe(\.windows, options: []) { _, _ in
      // Native tab dragging can generate intermediate, incomplete groups.
      DispatchQueue.main.async { WindowCoordinator.shared.scheduleReconciliation() }
    }
  }

  func sidebarSettingsChanged() {
    NotificationCenter.default.post(
      name: AppConstants.sidebarSettingsChangedNotification, object: self)
    RecoveryManager.shared.scheduleSessionUpdate()
  }
}

@MainActor
final class WindowCoordinator {
  static let shared = WindowCoordinator()
  private var activity: UInt64 = 0
  private var reconciliationPending = false
  private var reviews: [UUID: WindowCloseReview] = [:]

  private var editors: [EditorWindowController] {
    NSDocumentController.shared.documents.compactMap { document in
      guard let editor = (document as? MarkdownDocument)?.editor,
        !editor.isClosing, editor.window != nil
      else { return nil }
      return editor
    }
  }

  var activeEditor: EditorWindowController? {
    for window in [NSApp.keyWindow, NSApp.mainWindow] {
      if let editor = window?.windowController as? EditorWindowController, !editor.isClosing {
        return editor
      }
    }
    return editors.max { $0.lastActivation < $1.lastActivation }
  }

  func activated(_ editor: EditorWindowController) {
    guard !editor.isClosing, let workspace = editor.markdownDocument?.workspace else { return }
    activity &+= 1
    editor.lastActivation = activity
    workspace.activity = activity
    if workspace.group !== editor.window?.tabGroup { scheduleReconciliation() }
    RecoveryManager.shared.scheduleSessionUpdate()
  }

  // Preserve native tab order even if the sidebar is ordered by open time.
  private func tabs(of anchor: EditorWindowController) -> [EditorWindowController] {
    guard let window = anchor.window else { return [] }
    let windows = window.tabGroup?.windows ?? [window]
    return windows.compactMap {
      guard let editor = $0.windowController as? EditorWindowController, !editor.isClosing
      else { return nil }
      return editor
    }
  }

  private func groups() -> [[EditorWindowController]] {
    var seen = Set<ObjectIdentifier>()
    var result: [[EditorWindowController]] = []
    for editor in editors where !seen.contains(ObjectIdentifier(editor)) {
      let members = tabs(of: editor)
      guard !members.isEmpty else { continue }
      seen.formUnion(members.map { ObjectIdentifier($0) })
      result.append(members)
    }
    return result
  }

  func scheduleReconciliation() {
    guard !reconciliationPending else { return }
    reconciliationPending = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
      self.reconciliationPending = false
      guard NSEvent.pressedMouseButtons == 0 else {
        self.scheduleReconciliation()
        return
      }
      self.reconcile(self.groups())
      RecoveryManager.shared.scheduleSessionUpdate()
    }
  }

  // Handle tab bar drags, Move Tab to New Window and Merge All Windows.
  // Never order a window or change the selected tab from this path.
  private func reconcile(_ groups: [[EditorWindowController]]) {
    var known: [UUID: EditorWorkspace] = [:]
    let membership = groups.map { members -> TabGroupMembership in
      let native = members.first?.window?.tabGroup
      let previous = members.compactMap { $0.markdownDocument?.workspace }
      for owner in previous { known[owner.settings.id] = owner }
      let retained = previous.first { native != nil && $0.group === native }
      return TabGroupMembership(
        retained: retained?.settings.id, previous: previous.map { $0.settings.id })
    }
    let owners = TabGroupMembership.owners(of: membership)
    for (members, owner) in zip(groups, owners) {
      guard let first = members.first, let original = first.markdownDocument?.workspace else {
        continue
      }
      let workspace =
        owner.flatMap { known[$0] }
        ?? EditorWorkspace(settings: original.settings.detached())
      workspace.observe(first.window?.tabGroup)
      workspace.activity = members.map(\.lastActivation).max() ?? 0
      for editor in members {
        guard let document = editor.markdownDocument, document.workspace !== workspace else {
          continue
        }
        document.workspace = workspace
        document.notifyOpenDocumentsChanged()
      }
    }
  }

  private func append(_ window: NSWindow, to anchor: NSWindow) {
    if let group = anchor.tabGroup {
      if window.tabGroup !== group { group.addWindow(window) }
    } else {
      if let source = window.tabGroup, source.windows.contains(where: { $0 === window }) {
        source.removeWindow(window)
      }
      anchor.addTabbedWindow(window, ordered: .above)
    }
  }

  func show(_ document: MarkdownDocument, in workspace: EditorWorkspace) {
    if let existing = document.editor {
      focus(existing)
      return
    }
    let anchor = editors.first { $0.markdownDocument?.workspace === workspace }?.window
    document.workspace = workspace
    let editor = document.ensureEditorWindowController()
    guard let window = editor.window else { return }
    if let anchor {
      window.tabbingMode = .automatic
      append(window, to: anchor)
    } else {
      // Override the user's system-wide "Always" preference for this first
      // presentation only. Afterwards the tab can be dragged to other windows.
      window.tabbingMode = .disallowed
      if let other = activeEditor?.window, other !== window {
        let point = NSPoint(x: other.frame.minX + 22, y: other.frame.maxY - 22)
        window.setFrameTopLeftPoint(point)
        window.setFrame(window.constrainFrameRect(window.frame, to: other.screen), display: false)
      }
    }
    editor.showWindow(nil)
    window.tabbingMode = .automatic
    focus(editor)
    workspace.observe(window.tabGroup)
    RecoveryManager.shared.scheduleSessionUpdate()
  }

  func focus(_ editor: EditorWindowController) {
    guard !editor.isClosing, let window = editor.window else { return }
    if window.isMiniaturized { window.deminiaturize(nil) }
    if let group = window.tabGroup, group.selectedWindow !== window {
      group.selectedWindow = window
    }
    if !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
  }

  func destinations(excluding source: EditorWorkspace) -> [(String, EditorWorkspace)] {
    let windows = groups()
    reconcile(windows)
    let targets: [(String, EditorWorkspace)] = windows.compactMap { members in
      guard let selected = selectedEditor(in: members), let document = selected.markdownDocument,
        let workspace = document.workspace, workspace !== source
      else { return nil }
      let title =
        workspace.settings.name.map { "\($0) — \(document.sidebarDisplayName)" }
        ?? document.sidebarDisplayName
      return (title, workspace)
    }
    return targets.sorted { $0.1.activity > $1.1.activity }
  }

  func move(
    _ documents: [MarkdownDocument], from source: EditorWorkspace, to destination: EditorWorkspace?
  ) {
    let windows = groups()
    reconcile(windows)
    guard let members = windows.first(where: { $0.first?.markdownDocument?.workspace === source }),
      source !== destination, reviews[source.settings.id] == nil
    else { return }
    let ids = Set(documents.map(\.recoveryIdentifier))
    let moving = members.filter { editor in
      guard let document = editor.markdownDocument else { return false }
      return ids.contains(document.recoveryIdentifier)
    }
    guard let first = moving.first, let firstWindow = first.window else { return }
    let target: EditorWorkspace
    let anchor: NSWindow
    if let destination {
      guard
        let other = editors.first(where: { $0.markdownDocument?.workspace === destination })?
          .window,
        reviews[destination.settings.id] == nil
      else { return }
      target = destination
      anchor = other
    } else {
      // Moving the entire window to itself should not reset its name or layout.
      guard moving.count < members.count else { return }
      target = EditorWorkspace(settings: source.settings.detached())
      anchor = firstWindow
      if let group = anchor.tabGroup, group.windows.contains(where: { $0 === anchor }) {
        group.removeWindow(anchor)
      }
      anchor.tabbingMode = .disallowed
      anchor.setFrameOrigin(NSPoint(x: anchor.frame.minX + 22, y: anchor.frame.minY - 22))
      anchor.makeKeyAndOrderFront(nil)
      anchor.tabbingMode = .automatic
    }
    for editor in moving {
      guard let window = editor.window, let document = editor.markdownDocument else { continue }
      if window !== anchor { append(window, to: anchor) }
      document.workspace = target
    }
    target.observe(anchor.tabGroup)
    first.markdownDocument?.notifyOpenDocumentsChanged()
    focus(first)
    scheduleReconciliation()
  }

  func closeWindow(containing editor: EditorWindowController) {
    reconcile(groups())
    guard let workspace = editor.markdownDocument?.workspace else { return }
    let id = workspace.settings.id
    guard reviews[id] == nil else { return }
    let review = WindowCloseReview(
      workspace: workspace, documents: tabs(of: editor).compactMap(\.markdownDocument))
    reviews[id] = review
    review.start { [weak self] in self?.reviews[id] = nil }
  }

  private func selectedEditor(in members: [EditorWindowController]) -> EditorWindowController? {
    if let window = members.first?.window?.tabGroup?.selectedWindow,
      let current = members.first(where: { $0.window === window })
    {
      return current
    }
    return members.max { $0.lastActivation < $1.lastActivation }
  }

  func snapshot() -> WindowSession {
    let windows = groups()
    reconcile(windows)
    let ordered = windows.sorted {
      ($0.first?.markdownDocument?.workspace?.activity ?? 0)
        > ($1.first?.markdownDocument?.workspace?.activity ?? 0)
    }
    return WindowSession(
      windows: ordered.compactMap { members in
        guard let selected = selectedEditor(in: members), let frame = selected.window?.frame,
          let document = selected.markdownDocument, let workspace = document.workspace
        else { return nil }
        return WindowState(
          settings: workspace.settings, frame: frame, selected: document.recoveryIdentifier,
          tabs: members.compactMap { $0.tabState() })
      })
  }
}

// Ask AppKit to review one document at a time. Defer the actual closes until
// the entire group has consented, so Cancel leaves the window together.
@MainActor
private final class WindowCloseReview: NSObject {
  private let workspace: EditorWorkspace
  private let documents: [MarkdownDocument]
  private var index = 0
  private var completion: (() -> Void)?
  private var revisions: [UUID: UInt64] = [:]

  init(workspace: EditorWorkspace, documents: [MarkdownDocument]) {
    self.workspace = workspace
    self.documents = documents
  }

  func start(completion: @escaping () -> Void) {
    self.completion = completion
    reviewNext()
  }

  private func reviewNext() {
    while index < documents.count {
      let document = documents[index]
      index += 1
      guard document.workspace === workspace, let editor = document.editor, !editor.isClosing else {
        continue
      }
      revisions[document.recoveryIdentifier] = editor.editRevision
      if document.isDocumentEdited {
        WindowCoordinator.shared.focus(editor)
        document.canClose(
          withDelegate: self, shouldClose: #selector(reviewed(_:shouldClose:contextInfo:)),
          contextInfo: nil)
        return
      }
    }

    let open = documents.filter { $0.workspace === workspace && $0.editor?.isClosing == false }
    if open.allSatisfy({ revisions[$0.recoveryIdentifier] == $0.editor?.editRevision }) {
      for document in open { document.close() }
    }
    completion?()
  }

  @objc private func reviewed(
    _ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?
  ) {
    if shouldClose { reviewNext() } else { completion?() }
  }
}
