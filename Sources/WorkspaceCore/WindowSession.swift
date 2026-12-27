// Vidar Editor

import Foundation
#if canImport(CoreGraphics)
  // The macOS SDK supplies the geometry extensions and conformances here.
  import CoreGraphics
#endif

package enum SidebarSortOrder: String, CaseIterable, Codable, Sendable {
  case alphabetical
  case openTime
}

package struct WindowSettings: Codable, Equatable, Sendable {
  package var id = UUID()
  package var name: String?
  package var project: ProjectSettings?
  package var sidebarVisible: Bool?
  package var sidebarWidth: CGFloat = 230
  package var sortOrder = SidebarSortOrder.alphabetical
  package var openDirectory: URL?
  package var saveDirectory: URL?

  package init() {}

  package func showsSidebar(tabCount: Int) -> Bool {
    sidebarVisible ?? (project != nil || tabCount > 1)
  }

  package func detached() -> Self {
    var copy = self
    copy.id = UUID()
    copy.name = nil
    if project != nil {
      copy.project = nil
      copy.openDirectory = nil
      copy.saveDirectory = nil
    }
    return copy
  }
}

package struct TabState: Codable, Equatable, Sendable {
  package let id: UUID
  package var fileURL: URL?
  package var displayName: String
  package var openedAt: Date
  package var color: String
  package var isModified: Bool
  package var cursor: Int = 0
  package var scrollOrigin = CGPoint.zero
  package var zoom: CGFloat = 1
  package var vimEnabled = false

  package init(
    id: UUID, fileURL: URL?, displayName: String, openedAt: Date, color: String,
    isModified: Bool
  ) {
    self.id = id
    self.fileURL = fileURL
    self.displayName = displayName
    self.openedAt = openedAt
    self.color = color
    self.isModified = isModified
  }

  package func safeCursor(in text: String) -> Int {
    let string = text as NSString
    guard cursor > 0 else { return 0 }
    guard cursor < string.length else { return string.length }
    return string.rangeOfComposedCharacterSequence(at: cursor).location
  }
}

package struct WindowState: Codable, Equatable, Sendable {
  package var settings: WindowSettings
  package var frame: CGRect
  package var selected: UUID
  package var tabs: [TabState]

  package init(settings: WindowSettings, frame: CGRect, selected: UUID, tabs: [TabState]) {
    self.settings = settings
    self.frame = frame
    self.selected = selected
    self.tabs = tabs
  }

  // Keep the title bar reachable when a display has been removed or resized.
  package func fittedFrame(on screens: [CGRect], fallback: CGRect) -> CGRect {
    func overlap(_ screen: CGRect) -> CGFloat {
      let rect = screen.intersection(frame)
      return rect.isNull ? 0 : rect.width * rect.height
    }
    let best = screens.max { overlap($0) < overlap($1) }
    let screen = best.flatMap { overlap($0) > 0 ? $0 : nil } ?? fallback
    let width = min(max(620, frame.width), screen.width)
    let height = min(max(400, frame.height), screen.height)
    return CGRect(
      x: min(max(screen.minX, frame.minX), screen.maxX - width),
      y: min(max(screen.minY, frame.minY), screen.maxY - height),
      width: width, height: height)
  }
}

package struct WindowSession: Codable, Equatable, Sendable {
  // Frontmost window first. Tab order is independent of sidebar sorting.
  package var windows: [WindowState]

  // Optional for backward decoding of 2.0 manifests.
  package var closedProjects: [WindowState]?

  package init(windows: [WindowState], closedProjects: [WindowState]? = nil) {
    self.closedProjects = closedProjects
    self.windows = windows
  }

  package func normalized() -> Self {
    var windowIDs = Set<UUID>()
    var tabIDs = Set<UUID>()
    var paths = Set<URL>()
    var result: [WindowState] = []
    var roots = Set<URL>()
    for var window in windows {
      window.tabs = window.tabs.filter { tab in
        guard !tabIDs.contains(tab.id) else { return false }
        if let url = tab.fileURL {
          guard url.isFileURL, paths.insert(url.standardizedFileURL).inserted else { return false }
        }
        tabIDs.insert(tab.id)
        return true
      }
      if let root = window.settings.project?.root,
        !root.isFileURL || !roots.insert(root.standardizedFileURL).inserted {
        window.settings = window.settings.detached()
      }
      guard !window.tabs.isEmpty || window.settings.project != nil else { continue }
      if !windowIDs.insert(window.settings.id).inserted {
        window.settings.id = UUID()
      }
      if !window.tabs.contains(where: { $0.id == window.selected }) {
        window.selected = window.tabs.first?.id ?? window.settings.id
      }
      window.settings.sidebarWidth = min(360, max(200, window.settings.sidebarWidth))
      result.append(window)
    }
    let history = closedProjects.map { ProjectHistory($0).windows.filter { state in
      guard let root = state.settings.project?.root else { return false }
      return !roots.contains(root.standardizedFileURL)
    }}
    return Self(windows: result, closedProjects: history)
  }
}

// A native drag can split one window into two or merge several. Reserve the
// surviving tab groups first, then give each remaining identity to one window.
package struct TabGroupMembership {
  package let retained: UUID?
  package let previous: [UUID]

  package init(retained: UUID?, previous: [UUID]) {
    self.retained = retained
    self.previous = previous
  }

  package static func owners(of groups: [Self]) -> [UUID?] {
    var result = [UUID?](repeating: nil, count: groups.count)
    var used = Set<UUID>()
    for (index, group) in groups.enumerated() {
      if let id = group.retained, used.insert(id).inserted { result[index] = id }
    }
    // A lone remaining tab keeps its name when another tab joins a
    // previously single-tab window. Resolve unambiguous claims first.
    let pending = groups.indices.filter { result[$0] == nil }.sorted {
      let lhs = groups[$0].previous
      let rhs = groups[$1].previous
      let l = Set(lhs).count
      let r = Set(rhs).count
      return l == r ? lhs.count > rhs.count : l < r
    }
    for index in pending {
      let ids = groups[index].previous.filter { !used.contains($0) }
      let counts = Dictionary(grouping: ids, by: { $0 }).mapValues(\.count)
      if let id = ids.max(by: { counts[$0, default: 0] < counts[$1, default: 0] }) {
        result[index] = id
        used.insert(id)
      }
    }
    return result
  }
}

extension WindowSession {
  // Native save review has completed. Reopen saved documents from disk,
  // and never resurrect discarded edits or a discarded untitled document.
  package func afterSuccessfulQuit() -> Self {
    var result = self
    for index in result.windows.indices {
      result.windows[index].tabs = windows[index].tabs.compactMap { state in
        guard state.fileURL != nil || !state.isModified else { return nil }
        var clean = state
        clean.isModified = false
        return clean
      }
    }
    return result.normalized()
  }
}
