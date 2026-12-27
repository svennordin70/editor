# Vidar Editor 1.6 architecture

## 1.5 outline and printing additions

- `OutlineCore` is platform-neutral and owns outline parsing, hierarchical numbering, subtree depth changes, renumbering, and caret line/column mapping
- `OutlineController` is the narrow AppKit bridge. It owns per-window Outline mode state and applies OutlineCore edits to the existing `NSTextView`
- Explicit outline commands are normal undoable text edits. Automatic renumber cleanup is applied without creating a separate undo step
- Outline mode does not auto-enable when the user clicks an existing numbered heading
- Printing delegates to the existing editor view and the native AppKit Print panel; no custom print subsystem was introduced


## Application structure

```text
AppDelegate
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

`VimController` owns per-window Vim state and translates parsed commands into `NSTextView` edits and selections. Insert mode passes ordinary typing back to AppKit. Normal and Visual modes consume the Vim command keys before `NSTextView` can insert them

`VimClipboard` mirrors Vim yanks and deletes to `NSPasteboard.general`. It retains characterwise, linewise, or blockwise metadata while that pasteboard entry remains current, but external clipboard content is intentionally accepted as ordinary characterwise text

Visual Block mode uses `NSTextView.selectedRanges` to display the rectangular selection as multiple independent ranges. The Vim controller keeps its own anchor/cursor state so selection rendering does not become the command-state source of truth

The `:` command field temporarily replaces the normal status-bar contents. `EditorWindowController` delegates save/close operations back to `NSDocument`, including its native save panel and dirty-document close confirmation

Vim mode is off by default and is local to each editor window. Disabling it removes the Vim status indicator and returns keyboard input directly to the existing editor path


## Help system

`HelpWindowController` owns a native resizable Help window with a persistent left-side page list and a scrollable rich-text content area

The Help window provides three pages

- App & Shortcuts
- Outline Mode
- Vim Keys

Help content is generated in code with dynamic AppKit colors so it remains readable in Light and Dark appearance. The page model is intentionally small and extensible; adding another Help topic requires adding a page case and its attributed-text builder without changing the editor or document architecture

## Open-files sidebar

`OpenDocumentsSidebarViewController` uses `NSOutlineView`, currently as a one-level tree of open documents

The sidebar

- Reads the global open-document set from `NSDocumentController`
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

The app bundle and executable use the Vidar Editor name. The bundle identifier, document types, toolbar identifiers and application support directory retain their original values. Existing preferences, file associations and recovery data stay in place.

`RecoveryManager` stores a manifest at

```text
~/Library/Application Support/Markdown Editor/OpenDocuments.json
```

The manifest records

- Recovery identifier
- Original path when one exists
- Display name
- Modified state
- Associated recovery file when one exists
- Document open time
- Sidebar label color

At launch, `AppDelegate` restores the manifest sequentially before deciding whether a new blank document is needed

## Recovery copies

Modified documents are serialized to separate JSON recovery files under

```text
~/Library/Application Support/Markdown Editor/Recovery/
```

The recovery interval is configurable from 1 to 120 minutes and defaults to five minutes

For a previously saved document, recovery stores the current editor text and the original path. It never writes to the original path. On restoration, the original is opened first and recovered text is applied as a modified document

For an unsaved document, recovery stores the complete text and display name, then recreates an untitled modified document on the next launch

Session-manifest updates are debounced independently from recovery-copy writes so changing the open-document list does not alter the configured recovery interval

## Settings

`ThemeManager` owns visual and editor settings

- Theme
- Custom colors
- Font name and size
- Word wrap

`AppSettings` owns application-state settings

- Recovery enabled state and interval
- Line-number visibility
- Last save directory
- Last window size
- Sidebar sort order

## Future preview

A rendered preview can be added without changing the document model

- Keep `MarkdownDocument.text` as the single source of truth
- Add an HTML or attributed-text preview controller
- Reuse `MarkdownCore`
- Add an Edit/Preview toolbar item and keyboard shortcut
- Keep recovery, sidebar state, and session restoration independent of view mode

## Session restoration ownership (0.8)

`RecoveryManager` owns session restoration in Vidar Editor.
AppKit Resume is disabled for this application and editor windows are marked
non-restorable. This prevents `NSDocumentController` from recreating windows
that `RecoveryManager` has already restored. Recovery identifiers remain the
stable identity for untitled documents, while normalized file paths provide an
additional uniqueness guard for saved documents.
