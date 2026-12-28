// Vidar Editor

import AppKit
import WorkspaceCore

/// Capture the clicked entry when building the menu. An asynchronous tree
/// refresh must never make an action apply to a different row.
@MainActor
final class ProjectFileMenu: NSObject {
  private enum Command {
    case newFile, newFolder, rename, duplicate, trash, fullPath, relativePath, reveal
  }

  private struct Selection {
    let command: Command
    let root: URL
    let entry: ProjectEntry?
  }

  private weak var workspace: EditorWorkspace?

  init(workspace: EditorWorkspace) {
    self.workspace = workspace
    super.init()
  }

  func populate(_ menu: NSMenu, entry: ProjectEntry?, createOnly: Bool = false) {
    menu.removeAllItems()
    menu.autoenablesItems = false
    guard let root = workspace?.settings.project?.root else { return }
    let available = !ProjectFileActions.shared.isBusy && workspace?.restoringProject == false
    func add(_ title: String, _ command: Command, enabled: Bool = true) {
      let item = menu.addItem(withTitle: title, action: #selector(choose(_:)), keyEquivalent: "")
      item.target = self
      item.isEnabled = enabled
      item.representedObject = Selection(command: command, root: root, entry: entry)
    }

    add("New File…", .newFile, enabled: available)
    add("New Folder…", .newFolder, enabled: available)
    if createOnly { return }
    if let entry, entry.kind == .folder || entry.kind == .file {
      menu.addItem(.separator())
      add("Rename…", .rename, enabled: available)
      if entry.kind == .file { add("Duplicate", .duplicate, enabled: available) }
      add("Move to Trash…", .trash, enabled: available)
    }
    menu.addItem(.separator())
    add("Copy Full Path", .fullPath)
    if entry != nil { add("Copy Relative Path", .relativePath) }
    add("Reveal in Finder", .reveal)
  }

  @objc private func choose(_ sender: NSMenuItem) {
    guard let selection = sender.representedObject as? Selection,
      let workspace, workspace.settings.project?.root == selection.root
    else { return }
    let entry = selection.entry
    let url = entry?.url ?? selection.root
    let folder = entry == nil || entry?.kind == .folder ? url : url.deletingLastPathComponent()
    switch selection.command {
    case .newFile, .newFolder:
      let directory = selection.command == .newFolder
      guard
        let name = askName(
          title: directory ? "New Folder" : "New File", folder: folder,
          initial: directory ? "New Folder" : "Untitled.txt", directory: directory, creating: true
        )
      else { return }
      run(directory ? .newFolder(in: folder, name: name) : .newFile(in: folder, name: name))
    case .rename:
      guard let entry,
        let name = askName(
          title: entry.kind == .folder ? "Rename Folder" : "Rename File",
          folder: url.deletingLastPathComponent(), initial: entry.name,
          directory: entry.kind == .folder, creating: false
        ), !name.utf8.elementsEqual(entry.name.utf8)
      else { return }
      run(.rename(entry, to: name))
    case .duplicate:
      if let entry { run(ProjectFileActions.shared.duplicate(entry)) }
    case .trash:
      if let entry { run(.trash(entry)) }
    case .fullPath:
      copyPath(url.path)
    case .relativePath:
      if let path = ProjectPath.relative(url, to: selection.root) { copyPath(path) }
    case .reveal:
      NSWorkspace.shared.activateFileViewerSelecting([url])
    }
  }

  private func copyPath(_ path: String) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(path, forType: .string)
  }

  private func askName(
    title: String, folder: URL, initial: String, directory: Bool, creating: Bool
  ) -> String? {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = folder.path
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
    field.stringValue = initial
    field.setAccessibilityLabel(directory ? "Folder name" : "File name")
    alert.accessoryView = field
    alert.addButton(withTitle: creating ? "Create" : "Rename")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    // Let the user type over the stem without losing the existing extension.
    let stem = directory ? initial : (initial as NSString).deletingPathExtension
    DispatchQueue.main.async {
      guard let editor = field.currentEditor() as? NSTextView, editor.string == initial else {
        return
      }
      editor.setSelectedRange(NSRange(location: 0, length: stem.utf16.count))
    }
    return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
  }

  private func confirmTrash(_ url: URL, openCount: Int) -> Bool {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Move “\(url.lastPathComponent)” to the Trash?"
    var detail = url.path
    if url.hasDirectoryPath { detail += "\n\nThis includes everything inside the folder." }
    if openCount > 0 {
      let count = openCount == 1 ? "1 open tab" : "\(openCount) open tabs"
      detail +=
        "\n\nThis affects \(count). Saved tabs will close. Edited tabs will stay open as unsaved drafts."
    }
    alert.informativeText = detail
    alert.addButton(withTitle: "Cancel")
    alert.addButton(withTitle: "Move to Trash").hasDestructiveAction = true
    return alert.runModal() == .alertSecondButtonReturn
  }

  func run(_ action: ProjectFileAction) {
    guard let workspace else { return }
    Task { @MainActor in
      do {
        let change = try await ProjectFileActions.shared.perform(
          action, in: workspace, confirmTrash: self.confirmTrash)
        if case .newFile = action, let url = change?.destination,
          let root = workspace.settings.project?.root,
          WindowCoordinator.shared.project(at: root) === workspace,
          AppConstants.isSupportedDocumentURL(url)
        {
          (NSApp.delegate as? AppDelegate)?.openDocumentURLs([url], in: workspace)
        }
      } catch {
        NSApp.presentError(error)
      }
    }
  }
}
