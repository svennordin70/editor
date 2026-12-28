# Vidar Editor 2.2

A lightweight native Markdown and plain-text editor for macOS, written in Swift and AppKit

## Upgrading to 2.2

Save your work and quit the previous version first. Vidar 2.2 reads existing 2.0 and 2.1 window layouts and recovery copies. Preferences, toolbar settings and the project profile format are unchanged. Avoid running both versions at once.

## Windows and tabs

Use several independent windows in one copy of Vidar. Each can contain any combination of files and unnamed drafts. No project or folder is required.

| Shortcut | Action |
| --- | --- |
| ⌘N or ⌘T | Add a blank tab to the active editor window |
| ⇧⌘N | Create a separate window |
| ⌘O | Open one or several files in this window |
| ⇧⌘O | Browse a folder in a project window |
| ⌘W | Close the current tab |
| ⇧⌘W | Close this window and review unsaved changes |
| ⌘Q | Quit and remember the remaining windows |

**Window → Name Window…** labels a group of tabs in the status bar and Window menu. Clear the field to remove the label. Clicking the filename still renames the file.

Drag a tab to another window or out to the desktop. To move multiple tabs, select their rows in Open Files with ⌘ or ⇧ and right-click **Move to Window**. The menu offers other windows and a new window. Moving a tab preserves its text, undo history and editor state.

Opening the same file again takes you to its existing tab. Finder and Dock opens of individual files use the most recent ordinary window or create one. Files dropped onto an editor open there. Closing the last tab closes an ordinary window. Vidar stays running after the last window closes.

## Projects

**File → Open Project Folder…** (⇧⌘O) opens a directory in its own window without writing anything to it. Selecting an open project again brings that window forward. Keep several projects and ordinary windows open together.

**File → New Project…** lets you choose or create a directory and optionally enter a name. It creates one visible file called `project.vidar`. If the file already exists, use Open Project Folder to keep it. The blank template is valid JSON.

```json
{
  "name" : ""
}
```

An empty or missing name uses the folder name. Double-click the profile in Project Files to edit it as text. A malformed profile is left untouched. The folder determines membership, so you never need to maintain a list of filenames.

- **Open Files** lists the current tabs, including any files you opened outside the folder. Click to switch. The existing color, sort and Move to Window commands work here.
- **Project Files** lists directories first. Expand a directory to load it. A dot marks an open file. Double-click a text file to edit it or focus its existing tab anywhere in Vidar. Dimmed files open with their default app where possible. Executables, packages and unsupported links are revealed in Finder. Right-click any row for **Reveal in Finder**.
- Collapse either section by clicking its heading. The eye toggles hidden files. A filename filter searches subfolders on demand and shows up to 500 matches with their relative folders. Clear the filter to return to the tree.
- Changes to visible folders refresh automatically on supported volumes. Use the refresh arrow for a manual rescan, including after changes inside unexpanded folders during a filtered search.
- New tabs start the first Save dialog in the project folder. You can still save anywhere. Moving or closing a tab never moves or deletes the underlying file.
- **⌘W** closes the current tab. With no tabs the project stays open for browsing. **⇧⌘W** closes the whole window after reviewing unsaved changes. **File → Open Recent Project** restores its saved tabs, order, selection and sidebar settings.
- Quit with a project open to restore it at launch. Vidar keeps session and recovery data on this Mac, separate from the profile.

### Manage files in Project Files

Use **+** beside Project Files to create an item at the top level, even in an empty project. Right-click a folder to create an item inside it or a file to create a sibling. **New File** starts with `Untitled.txt` and selects the name before the extension. Supported text files open when created.

- **Rename** changes the name on disk. To change only capitalization on a case-insensitive volume, use a temporary name first.
- **Duplicate** makes a separate file beside the original, adding “copy” and a number as needed. If the file has unsaved changes, the duplicate contains the current editor text. The original stays unsaved.
- **Copy Full Path** copies the absolute path. **Copy Relative Path** starts inside the project folder, for example `Sources/main.swift`.
- **Drag** one file or folder onto another folder in this project to move it. Drop at the top level to move it back to the project root. Clear the filter before dragging. The other commands also work in filtered results.
- **Move to Trash** asks before moving an item and all its contents. It closes saved tabs and keeps modified tabs open as drafts. Save prompts for a new location. Close any project rooted inside the folder first. If the volume has no Trash, the operation fails without deleting the item.

Renames and moves keep existing tabs, unsaved text and undo history in place across all windows. Vidar updates recent project layouts and follows changes to nested project folders. It refuses to replace existing items. The project root, symbolic links and packages cannot be renamed, moved or trashed directly in the tree. Use Finder for moves between projects or volumes.

## Build

Extract 2.2 into a fresh folder. The Swift entry point moved from `main.swift` to `VidarApplication.swift`. Overlaying an older source tree can leave two entry points.

Requirements

- macOS 13 or newer
- Xcode Command Line Tools or Xcode with Swift 5.9 or newer

Build and create the application bundle

```bash
./build-app.sh
```

Launch it

```bash
open "dist/Vidar Editor.app"
```

To build the app, check its bundle and signature, and run all Swift and AppKit tests in one command, use `make verify` on macOS with Swift 6.

Other commands

```bash
make app
make run
make test
make clean
```

The app still targets macOS 13 or later. Use a Swift 6 toolchain to run the tests, which include Swift Testing suites. On macOS, `swift test` also exercises 1,500 sidebar actions across 15 documents, plus multi-selection, stale rows, independent sidebars and moves between real editor windows. The move and project tests briefly open test windows.

## Current features

- Native Swift and AppKit document application
- Command-line SwiftPM build
- New, Open, Open Recent, Save, Save As, Print, and Close
- Independent windows with native tabs and optional names
- Drag supported text files onto the app, Dock icon, or editor
- UTF-8 reading and writing
- Markdown syntax highlighting for `.md` and `.markdown`
- Bare URL and Markdown-link detection
- Command-click opens links in the default browser
- Command-K inserts a Markdown link
- Native undo, redo, cut, copy, paste, Find, and Find and Replace
- Compact customizable icon toolbar
- Editable filename centered as a real toolbar item
- Zoom In, Zoom Out, and Actual Size
- Center Current Line command similar to Vim `zz`
- Line-number toolbar toggle and View menu toggle, off by default
- Open-files sidebar with toolbar toggle and Option-Command-S shortcut
- Sidebar defaults off with one document and on with multiple documents
- Sidebar sorting by filename or document open time
- Multi-select sidebar file coloring with basic contrasting color pairs
- Sidebar colors and open times retained through session restoration
- Dark, Light, and Custom themes
- Fira Code default with monospaced system-font fallback
- Word wrap enabled by default
- Status bar with words, characters, saved state, lines, cursor location, selection counts, file size, and encoding
- First window opens at approximately 60 percent of the available screen
- The most recently used window size is remembered
- Open and Save directories are remembered separately for each window
- Open documents are remembered and restored on the next launch
- A new blank document is created only when no document was restored or requested
- Recovery copies for modified saved and unsaved documents
- Configurable recovery interval, enabled at five minutes by default
- Recovery never overwrites the original document
- Duke-blue, white, and gold application icon
- Optional Vim keyboard mode toggled with Shift-Command-V or the toolbar button
- Vim Normal, Insert, Visual, Visual Line, and Visual Block modes
- Vim mode indicator in the status bar
- Vim-style `:` command entry for `:w`, `:q`, `:wq`, and `:q!`
- Native multi-page Help window with App & Shortcuts, Outline Mode, and Vim Keys pages
- Hierarchical outline mode with automatic numbering, indent/outdent, and configurable spacing

## Outline mode

Use Command-L or the Outline toolbar button to start or stop Outline mode. Starting Outline mode converts the current line into a numbered outline heading. While the mode is active, Return on an outline heading creates the next sibling heading automatically

Outline numbering is stored as literal plain text

```text
1. first
1.1 child
1.1.1 grandchild
2. second
```

Use Command-I to indent the current heading and its descendants one level. Use Command-U to outdent the current heading and its descendants one level. Later headings in the same outline are renumbered automatically. Ordinary body-text lines are left unchanged

Settings includes two app-wide outline preferences

- Indent outline sublevels - off by default; when enabled, nested levels receive four leading spaces per level
- Blank line between outline items - on by default

Clicking an existing outline heading does not enable Outline mode. The mode is enabled only with Command-L, the Outline menu, or the toolbar button

## Printing

Use File -> Print or Command-P. Printing uses the standard macOS Print panel, including normal printer selection, PDF output, page ranges, orientation, and other system print options

## Vim mode

Vim mode is off by default. Use Shift-Command-V, the Vim toolbar button, or View -> Enable Vim Mode to toggle it for the current tab. Disabling Vim mode returns the editor to normal macOS text-editing behavior

Implemented Normal-mode commands include

```text
h j k l
0 $ H M L [[ ]]
i a I A o O
u Ctrl-R Esc
x X yy dd p P
gg G nG
d$ dG y$ yG
=
[count] with common motions and operators, including 3dd, 5j, 2yy, and 4p
```

Visual support includes character Visual with `v`, line Visual with `V`, and block Visual with `Ctrl-V`. Delete, yank, format, paste, movement, counts, and mode switching are supported in the implemented Visual modes

Yanks and deletes are mirrored to the macOS system clipboard. Text copied in another application can therefore be pasted with Vim `p` or `P`. The editor retains linewise and blockwise register metadata while its own clipboard entry remains current

Press `:` in Normal mode to open the command field in the status bar. Supported commands include

```text
:w
:q
:wq
:q!
```

`:q` applies only to the current document/window/tab and uses the normal unsaved-document prompt. `:q!` closes that document without saving

`gg=G` and other `=` ranges provide conservative brace-based reindentation for supported brace-delimited source formats, including Swift, C/C++, Java, JavaScript/TypeScript, Go, Rust, JSON, Objective-C, and Perl. This is an indentation engine, not a language-specific source formatter such as `swift-format` or `perltidy`

Search commands `/`, `n`, and `N` are intentionally deferred to a later version. Vim mode is deliberately a focused implementation of the commonly used command set rather than a complete Vim emulator


## Help

Use Help → Vidar Editor Help to open Help on the current display. The window fits the available screen space. Resize it to adjust the reading width. Switching pages keeps the window in place and starts at the top of the new page.

Current pages

- App & Shortcuts - application features, keyboard shortcuts, toolbar controls, sidebar, recovery, appearance, links, and status-bar information
- Projects - folder setup, file management, saving and reopening
- Outline Mode - numbering, automatic continuation, indent/outdent, body text, and outline settings
- Vim Keys - implemented Vim modes, motions, editing commands, counts, Visual modes, clipboard behavior, and `:` commands

The Help menu also contains direct entries for Outline Mode, Vim Keys, and App & Keyboard Shortcuts

## Open-files sidebar

Use the sidebar toolbar button or Option-Command-S to toggle the open-files sidebar

The sidebar

- Uses alphabetical order by default
- Can switch to Open Time order with the popup at the top
- Lists the tabs in the current window
- Single-clicks activate an open document
- Supports Command-click and Shift-click multiple selection
- Supports right-click -> Color for one or several selected documents
- Offers None, Blue, Green, Yellow, Orange, Red, and Purple labels
- Uses contrasting foreground/background colors for each label

Each window remembers its sidebar width, sort order and manual visibility override. With no override, the sidebar opens in a project or when an ordinary window has two or more tabs. Changing the sort order leaves the tab bar alone.

## Recovery behavior

Recovery copies and the open-document session are stored under

```text
~/Library/Application Support/Markdown Editor/Windows-v2/
```

Quit with the windows you want to reopen. Vidar remembers names, window positions and sizes, tab order, active tabs, cursor and scroll positions, zoom, Vim enablement and color labels. Closed windows stay closed. If nothing is open or requested at launch, Vidar starts with one blank document.

Save or discard changes in the normal macOS prompts. Discarded edits do not return on relaunch. Crash recovery is limited to the latest completed recovery interval. If a saved file is missing but a recovery copy exists, Vidar opens its contents as an unsaved document.

The recovery system

- Periodically writes modified document contents to separate JSON recovery files
- Includes documents that have never been named or saved
- Keeps the original saved file untouched until Save is explicitly used
- Reopens clean named documents from their original paths
- Reopens modified named documents from the original path and overlays the recovered text as unsaved changes
- Recreates unsaved documents from recovery data
- Remembers sidebar color and document open time for session restoration
- Removes obsolete recovery copies after a document is saved or removed from the remembered session

The interval can be changed from 1 to 120 minutes in Settings. Recovery copies can also be disabled

## Supported text files

```text
.md .markdown .txt
.swift
.sh .bash .zsh
.pl .pm .py .rb
.js .mjs .ts
.json .yaml .yml .toml .ini .conf
.log .csv .tsv
.html .css .xml .sql
.c .h .cc .cpp .hpp .objc .mm
.java .go .rs
```

It also recognizes common extensionless text files such as `README`, `LICENSE`, `Makefile`, `Dockerfile`, `Brewfile`, and `Gemfile`

Markdown styling is intentionally applied only to `.md`, `.markdown`, and new unsaved documents. Other text formats remain visually plain, although bare URLs remain clickable with Command-click

## Application icon

The editable vector source is

```text
Resources/AppIcon.svg
```

The build script converts `Resources/AppIcon-1024.png` into a complete macOS `.icns` file using `sips` and `iconutil`

## Planned later

- Rendered Markdown preview with toolbar and keyboard switching
- Reopen Last Closed Window
- Optional syntax highlighting for programming languages
- Recovery-management interface
- Optional spell checking
