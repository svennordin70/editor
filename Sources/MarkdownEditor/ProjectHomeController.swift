// Vidar Editor

import AppKit
import WorkspaceCore

/// The same project sidebar follows the selected native tab. Reparenting
/// its view preserves expansion, filter and scroll position without duplicating
/// the file tree, file watches or search work for every open document.
final class SidebarHostController: NSViewController {
  override func loadView() { view = NSView() }

  func install(_ child: NSViewController) {
    if child.parent === self { return }
    for existing in children {
      existing.view.removeFromSuperview()
      existing.removeFromParent()
    }
    if child.parent != nil {
      child.view.removeFromSuperview()
      child.removeFromParent()
    }
    addChild(child)
    let content = child.view
    content.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(content)
    NSLayoutConstraint.activate([
      content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      content.topAnchor.constraint(equalTo: view.topAnchor),
      content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
  }
}

final class ProjectHomeController: NSWindowController, NSWindowDelegate {
  weak var workspace: EditorWorkspace?
  private let host = SidebarHostController()
  private let split = NSSplitViewController()
  private let titleLabel = NSTextField(labelWithString: "")

  init(workspace: EditorWorkspace) {
    self.workspace = workspace
    let rect = WindowStateManager.initialContentRect()
    let window = NSWindow(
      contentRect: rect, styleMask: [.titled, .closable, .resizable, .miniaturizable],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.tabbingMode = .disallowed
    window.contentMinSize = NSSize(width: 620, height: 400)
    super.init(window: window)
    let sidebar = NSSplitViewItem(sidebarWithViewController: host)
    sidebar.minimumThickness = 200
    sidebar.maximumThickness = 360
    sidebar.canCollapse = false
    split.splitView.isVertical = true
    split.splitView.dividerStyle = .thin
    split.addSplitViewItem(sidebar)
    split.addSplitViewItem(NSSplitViewItem(viewController: homeContent()))
    window.contentViewController = split
    if let tree = workspace.projectSidebar {
      host.install(tree)
      tree.select(nil)
      tree.reloadDocuments()
    }
    updateTitle()
    window.setContentSize(rect.size)
    if let frame = workspace.lastFrame {
      window.setFrame(frame, display: false)
    } else {
      window.center()
    }
    window.contentView?.layoutSubtreeIfNeeded()
    split.splitView.setPosition(workspace.settings.sidebarWidth, ofDividerAt: 0)
    window.delegate = self
    NotificationCenter.default.addObserver(
      self, selector: #selector(resized(_:)), name: NSSplitView.didResizeSubviewsNotification,
      object: split.splitView)
  }

  required init?(coder: NSCoder) { fatalError("Programmatic window") }

  func updateTitle() {
    titleLabel.stringValue = workspace?.settings.name ?? "Project"
    window?.title = titleLabel.stringValue
  }

  private func homeContent() -> NSViewController {
    let controller = NSViewController()
    let root = NSView()
    controller.view = root
    let folder = NSImageView()
    folder.image = NSImage(systemSymbolName: "folder", accessibilityDescription: "Project")
    folder.contentTintColor = .controlAccentColor
    folder.imageScaling = .scaleProportionallyUpOrDown
    titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingMiddle
    let hint = NSTextField(
      wrappingLabelWithString: "Double-click a file in the sidebar or start a new document.")
    hint.alignment = .center
    hint.textColor = .secondaryLabelColor
    let create = NSButton(
      title: "New Document", target: self, action: #selector(newDocumentInProject(_:)))
    let open = NSButton(title: "Open File…", target: self, action: #selector(openFile(_:)))
    let stack = NSStackView(views: [folder, titleLabel, hint, create, open])
    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 12
    stack.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: root.centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: root.centerYAnchor),
      stack.widthAnchor.constraint(lessThanOrEqualTo: root.widthAnchor, constant: -34),
      hint.widthAnchor.constraint(lessThanOrEqualToConstant: 290),
      folder.widthAnchor.constraint(equalToConstant: 52),
      folder.heightAnchor.constraint(equalToConstant: 45),
    ])
    return controller
  }

  @objc private func newDocumentInProject(_ sender: Any?) {
    (NSApp.delegate as? AppDelegate)?.newDocument(sender)
  }

  @objc private func openFile(_ sender: Any?) {
    (NSApp.delegate as? AppDelegate)?.openDocument(sender)
  }

  @objc private func resized(_ notification: Notification) {
    guard NSApp.currentEvent?.type == .leftMouseDragged,
      let width = split.splitView.subviews.first?.frame.width, width >= 200
    else { return }
    workspace?.settings.sidebarWidth = min(360, width)
    RecoveryManager.shared.scheduleSessionUpdate()
  }

  func windowDidBecomeKey(_ notification: Notification) {
    if let workspace { WindowCoordinator.shared.homeActivated(workspace) }
  }

  func windowDidMove(_ notification: Notification) {
    RecoveryManager.shared.scheduleSessionUpdate()
  }
  func windowDidResize(_ notification: Notification) {
    RecoveryManager.shared.scheduleSessionUpdate()
  }

  func windowWillClose(_ notification: Notification) {
    if let workspace, workspace.home === self { WindowCoordinator.shared.homeClosed(workspace) }
  }
}
