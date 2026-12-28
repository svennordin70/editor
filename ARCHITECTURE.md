# Vidar Editor 2.2 architecture

## Window ownership

One process has one document registry. Each tab is still an NSDocument with its existing EditorWindowController, text view and undo manager. The native NSWindowTabGroup is authoritative for tab membership, visual order and selection. A single tab also works without a native group.

- EditorWorkspace holds a stable ID, optional name, sidebar options and two directory URLs. Documents in the same window share it. Ordinary windows require no folder. A project adds optional folder settings.
- WindowCoordinator explicitly appends new tabs, opens independent windows, focuses existing tabs and moves existing controllers. It observes native tab arrays and reconciles changes after dragging settles. Surviving native groups keep their identities. A detached group inherits preferences with a new ID and no name.
- WindowCloseReview checks modified tabs with NSDocument before closing the group. It cancels the close if a reviewed tab was edited again.
- AppDelegate serializes open requests behind restoration. A batch retains its destination if an existing tab gains focus partway through. Paths are resolved on open. Switching tabs does no path lookup.
- WorkspaceCore contains the window and tab value types, membership rules, geometry handling, session normalization and atomic file store. It has no AppKit dependency.

## Project windows in 2.1

- ProjectFolder resolves the chosen directory. Only New Project creates a profile, using exclusive creation. The reader accepts an optional JSON name and ignores unknown fields. Invalid, linked and oversized profiles fall back to the folder name.
- AppDelegate queues folder requests with file opens after session restoration. Opening a project reuses a registered window or restores its most recent closed layout. If a folder is unavailable at launch, its remaining files and recoverable drafts can open in an ordinary window.
- WindowCoordinator retains project workspaces even with zero documents. ProjectHomeController owns a window without an NSDocument. SidebarHostController moves the single ProjectSidebarController to the selected tab or the empty window. The editor, undo manager and close review still belong to the document.
- ProjectCatalog reads only visible directories. Folder disclosure may reuse a cached parent listing. An explicit filename query performs a cancellable walk, limited to 500 matching files. It skips package descendants and symbolic links to directories. A generation check rejects old results on the main actor.
- ProjectMonitor coalesces filesystem events on a serial utility queue. It watches the root, the profile and up to 48 listed directories per project to bound descriptor use. The app also refreshes on activation and on demand. A refresh updates the tree and title only. Document changes remain under NSDocument control.
- The version 2 manifest now has optional project settings and closedProjects fields. ProjectHistory keeps up to 50 closed layouts with saved file paths and view state. The live session alone owns recovery copies. Hidden-file visibility, expansion and tab state stay in local application support.

## Project file operations in 2.2

- ProjectFileMenu captures the clicked entry before a background refresh can change row indices. ProjectSidebarController accepts a private drag token only from its own unfiltered outline. It reveals completed operations using the existing asynchronous listing.
- WorkspaceCore separates ProjectFilePlan from ProjectFileChange. A plan checks the boundaries of the project, source kind and destination availability. It rechecks the device and inode after any confirmation. Creation and Darwin renames require an unused destination. Only the system Trash handler can remove an item.
- ProjectFileActions serializes sidebar operations. AppDelegate queues opens and VidarApplication defers Quit until the operation finishes. The disk operation runs off the main actor. NSFileCoordinator broadcasts moves to file presenters. The main actor adjusts remaining document URLs after success, including descendants in ordinary windows.
- ProjectFileChange maps complete path components in project settings, open and save folders and closed project layouts. RecoveryManager immediately queues the updated session with the same tab IDs and honors the existing recovery preference. No schema change is required.
- The portable tests exercise real temporary directories and session manifests. The macOS suite checks menus, two live windows, edited duplication, cancellation, denied access and draft preservation. It substitutes a temporary directory for the system Trash. For a manual check, use a disposable folder and verify a confirmed move in Finder, then put the item back.

## 1.5 outline and printing additions

- `OutlineCore` is platform-neutral and owns outline parsing, hierarchical numbering, subtree depth changes, renumbering, and caret line/column mapping
- `OutlineController` is the narrow AppKit bridge. It owns per-tab Outline mode state and applies OutlineCore edits to the existing `NSTextView`
- Explicit outline commands are normal undoable text edits. Automatic renumber cleanup is applied without creating a separate undo step
- Outline mode does not auto-enable when the user clicks an existing numbered heading
- Printing delegates to the existing editor view and the native AppKit Print panel; no custom print subsystem was introduced


## Application structure

VidarEntryPoint.main runs on the main actor in Swift 5 language mode. It creates the shared document controller before the application, installs the application delegate and keeps the delegate alive for the full event loop.

```text
VidarApplication
AppDelegate
  WindowCoordinator
    EditorWorkspace
  MarkdownDocumentController
    MarkdownDocument
      EditorWindowController
        NSSplitViewController
          OpenDocumentsSidebarViewController
            NSOutlineView
          EditorTextView / NSScrollView
          StatusBarView
        MarkdownHighlighter
        LineNumberRulerView
        VimController
          VimClipboard
          VimCore

AppSettings
ThemeManager
RecoveryManager
  WorkspaceCore
WindowStateManager
PreferencesWindowController
HelpWindowController
MenuBuilder
MarkdownCore
```

## Document model

`MarkdownDocument` is the UTF-8 `NSDocument` subclass. It owns the plain-text string and creates one `EditorWindowController` when needed

The original file is written only through an explicit AppKit document save operation. `autosavesInPlace` remains disabled because recovery is implemented separately

Each document also carries session-only navigation metadata

- Recovery identifier
- Open timestamp
- Sidebar label color

Those values are included in the session manifest so restored documents retain their sidebar organization

## Editor windows

`EditorWindowController` builds the complete interface programmatically

- `NSSplitViewController` for sidebar plus editor content
- `NSTextView` source editor inside `NSScrollView`
- Compact customizable `NSToolbar`
- Editable document name as a centered toolbar item
- Status bar
- Optional `NSRulerView` line-number gutter

Using a centered toolbar item for the filename lets AppKit reserve toolbar space instead of manually overlaying a text field on the title bar

`WindowStateManager` calculates a first-run content size from 60 percent of the main screen's visible frame. Later windows use the last remembered content size

## Vim mode

Vim support is intentionally separated into a platform-neutral parser/navigation layer and a thin AppKit execution layer

`VimCore` contains

- `VimCommandParser` for counts, operators, motions, and multi-key prefixes
- `VimTextLayout` for UTF-16 text positions and logical-line navigation compatible with `NSTextView` ranges
- `VimIndentFormatter` for conservative brace-based indentation
- `VimExCommand` for the supported `:` command vocabulary

`VimController` owns per-tab Vim state and translates parsed commands into `NSTextView` edits and selections. Insert mode passes ordinary typing back to AppKit. Normal and Visual modes consume the Vim command keys before `NSTextView` can insert them

`VimClipboard` mirrors Vim yanks and deletes to `NSPasteboard.general`. It retains characterwise, linewise, or blockwise metadata while that pasteboard entry remains current, but external clipboard content is intentionally accepted as ordinary characterwise text

Visual Block mode uses `NSTextView.selectedRanges` to display the rectangular selection as multiple independent ranges. The Vim controller keeps its own anchor/cursor state so selection rendering does not become the command-state source of truth

The `:` command field temporarily replaces the normal status-bar contents. `EditorWindowController` delegates save/close operations back to `NSDocument`, including its native save panel and dirty-document close confirmation

Vim mode is off by default and is local to each tab. Disabling it removes the Vim status indicator and returns keyboard input directly to the existing editor path


## Help system

`HelpWindowController` owns a native resizable Help window with a persistent left-side page list and a scrollable rich-text content area

The split view lays out both scroll views before the page list and text view take their initial widths. The text container tracks the reading pane as it resizes. A hanging indent aligns wrapped descriptions with their shortcut tab stop.

The Help window provides four pages

- App & Shortcuts
- Projects
- Outline Mode
- Vim Keys

Help uses dynamic AppKit colors for Light and Dark appearance. Add a topic with a new page case and its attributed-text builder.

## Open-files sidebar

`OpenDocumentsSidebarViewController` uses `NSOutlineView`, currently as a one-level tree of open documents

The sidebar

- Filters the document registry to the current workspace and excludes closing tabs
- Sorts alphabetically or by `MarkdownDocument.openedAt`
- Supports multiple selection
- Activates a document on ordinary single selection
- Applies a predefined foreground/background label color to all selected documents through the context menu
- Uses an automatic visibility rule based on the open-document count unless the user manually toggles that window's sidebar

Document and sort notifications update the list. Multiple opens or color changes in one turn of the main queue share one notification. Save As changes also invalidate the list. Window activation only synchronizes the current row, preserving multi-selection.

AppKit posts selection notifications even when code restores a selection. In 1.5, a previous click in another tab could cause that tab to activate a third tab during its own activation, eventually looping until the main thread exhausted its stack. Only an explicit sidebar action can now order a window. It checks that the document is still open and uses its existing window controller.

When checking for regressions, open 15 files, alternate A → B → A, then cycle through the full list and return via the tab bar. Sort, color several rows, close a file and use Save As. Each unmodified click should switch exactly once. Refreshing or coloring the list should leave the current window in front.

## Plain-text and Markdown modes

All documents use the same UTF-8 data model

`MarkdownHighlighter.markdownStylesEnabled` is enabled for new documents and files ending in `.md` or `.markdown`. Other supported text files receive base text styling and clickable URL attributes without Markdown heading, list, quote, or code styling

## Session restoration

Vidar keeps the existing bundle ID, file associations and preferences. Its independent window layout starts fresh. The 1.x files are never migrated or deleted. The new store lives under

~~~text
~/Library/Application Support/Markdown Editor/Windows-v2/Session.json
~/Library/Application Support/Markdown Editor/Windows-v2/Recovery/
~~~

The manifest stores windows in front-to-back order. Each records its frame, settings, selected tab ID and ordered tabs. Each tab records its ID, original URL, title, modified flag, open date, label color, UTF-16 cursor offset, scroll origin, zoom and Vim enablement. Duplicate IDs and duplicate standardized file URLs are filtered while distinct unnamed drafts survive. Frames are constrained to available displays. The active tab is restored after its siblings. Background tabs restore their scroll position when first displayed.

VidarApplication captures the layout before native quit review. The final save URLs are applied to that snapshot before committing on successful termination. Cancel leaves the live session active. Closing individual windows before Quit excludes them from the snapshot. Successful native review discards obsolete recovery text. A blank startup tab is created only after restore and queued opens finish.

## Recovery copies

RecoveryManager snapshots AppKit state on the main actor. SessionStore performs file operations on a serial queue. The regular snapshot debounce is 1.5 seconds. Only the independent recovery timer captures modified text, by default every five minutes. No manifest writes occur during partial restoration.

Each new copy is staged under a unique filename. An atomic manifest write commits the references. Metadata-only writes carry forward existing copies for dirty tabs, including across window moves. Cleanup removes superseded copies after commit. A failed commit leaves the prior manifest and its copies readable. An unreadable manifest pauses persistence for that launch. An unreadable recovery copy is retained and reported.

Recovered content overlays an existing document as unsaved changes. If the original cannot open, its recovered text appears in a modified untitled tab. A missing file without a copy is skipped. No recovery operation writes to an original.

## Settings

`ThemeManager` owns visual and editor settings

- Theme
- Custom colors
- Font name and size
- Word wrap

`AppSettings` owns application-state settings

- Recovery enabled state and interval
- Line-number visibility
- Fallback content size for newly created windows

Each EditorWorkspace stores its own sidebar settings and last Open and Save directories.

## Future preview

A rendered preview can be added without changing the document model

- Keep `MarkdownDocument.text` as the single source of truth
- Add an HTML or attributed-text preview controller
- Reuse `MarkdownCore`
- Add an Edit/Preview toolbar item and keyboard shortcut
- Keep recovery, sidebar state, and session restoration independent of view mode

## Session restoration ownership

`RecoveryManager` owns session restoration in Vidar Editor.
AppKit Resume is disabled for this application and editor windows are marked
non-restorable. This prevents `NSDocumentController` from recreating windows
that `RecoveryManager` has already restored. Recovery identifiers remain the
stable identity for untitled documents, while normalized file paths provide an
additional uniqueness guard for saved documents.

## macOS release checks

1. Run `make verify` on macOS. Try the macOS setting that always prefers tabs. Verify ⇧⌘N still creates an independent window.
2. Create two named windows with different sidebar settings, including a hidden sidebar. Open 15 mixed Markdown and plain text files. Repeatedly alternate tabs and open one of the same files from Finder.
3. Change text, zoom and Vim mode. Move several tabs with the context menu, then drag one out and back. Verify Undo and the cursor in the moved file.
4. Try ⇧⌘W with multiple dirty tabs and cancel on a later prompt. Then close only that group. Quit with the others open, relaunch and check order, selection, geometry and names.
5. With disposable files, set recovery to one minute, modify one named and one untitled tab in different windows and wait for the timer. Force quit, relaunch and verify the drafts and original file. Discard the edits and confirm they stay discarded on the following launch.
6. Open a large existing folder with ⇧⌘O. Check for no writes, then use New Project on a separate empty folder with and without a name. Try creating it a second time and compare the original profile.
7. Browse nested folders. Toggle hidden files, type a filter quickly, clear it, create a file in Finder and verify a refresh. Open a file already in another window and confirm it stays there.
8. Close the last project tab. Save a new draft from the empty window and check its default directory. Close with ⇧⌘W and reopen from Open Recent Project. Relaunch with both an empty and a populated project alongside an ordinary window.
