# Changelog

## 2.2

- Added New File, New Folder, Rename, Duplicate, Move to Trash and full or relative path copying in Project Files. The + button works in empty projects.
- Added drag-and-drop moves within one project. Existing tabs follow file and folder changes across windows, along with local project history and recovery paths.
- Duplicate includes unsaved text. After a confirmed move to Trash, saved tabs close and modified tabs remain open as drafts.
- Added checks for conflicting names, changed items, linked paths, invalid drops and open nested projects. Updated Projects help and added portable and macOS tests.

## 2.1.1

- Center Help on the current display and fit the whole window within the available screen area.
- Size each Help page to the reading pane, restore the top and left margins on page changes and align wrapped shortcut descriptions.
- Added macOS tests for Help sizing, margins, scrolling and text wrapping on all four pages.

## 2.1

- Added optional directory projects alongside independent windows. ⇧⌘O opens a project folder without creating a file. New Project creates a visible JSON template and protects existing profiles.
- Added a shared, collapsible project file tree with background folder loading, hidden-file toggle, filename filtering, open-file indicators, automatic refresh and Reveal in Finder.
- Kept one editor per file across all windows. Projects may include outside tabs, and their new documents default to the project folder on first save.
- Kept empty projects open after the last tab closes. Added recent projects, local per-project layouts and compatibility with 2.0 session and recovery data.
- Added a Projects help page, portable project tests and native window lifecycle tests.

## 2.0.2

- Start AppKit from an explicit main-actor entry point. This fixes the Swift 5 language mode error when initializing AppDelegate and keeps the delegate alive through the event loop.
- Added `make verify` to build the app, verify the bundle and signature, and run the test suites on macOS.

## 2.0.1

- Import Core Graphics in the window session model and its tests on macOS. This fixes compilation of point and rectangle operations and their Codable and Equatable conformances. The session format and editor behavior are unchanged.

## 2.0

- Added independent windows, optional window names, local sidebars and per-window Open and Save locations.
- Added ⇧⌘N for New Window and ⇧⌘W for Close Window. ⌘N and ⌘T create a tab in the active window.
- Added Move to Window for single or multiple sidebar selections alongside native tab dragging.
- Routed duplicate opens to the existing document and delayed Finder requests until session restoration finishes.
- Added a versioned window layout and separate recovery store. Version 2.0 begins with a fresh layout and leaves all 1.x session and recovery files in place.
- Preserved the blue icon, border, highlights and gold arrow and replaced the M with a white V.
- Added portable session and recovery tests and macOS sidebar and tab movement tests.

## 1.6

- Renamed the app to Vidar Editor. Existing preferences, toolbar settings and recovery data stay in their original locations.
- Fixed a stack overflow when switching files from the Open Files sidebar. Restoring a selection can no longer activate another tab.
- Avoided rebuilding the document list on focus changes and repeatedly updating unchanged window titles, file URLs and save indicators.
- Combined repeated document-list updates and retained multiple selections for color operations.
- Added macOS sidebar tests for circular navigation, multiple selection and closed documents.

## 1.5

- Added File -> Print and Command-P using the native macOS Print panel
- Added hierarchical Outline mode toggled with Command-L and a toolbar button
- Added automatic sibling numbering when Return is pressed on an outline heading while Outline mode is active
- Added Command-I outline indent and Command-U outline outdent controls and toolbar buttons
- Indent/outdent moves the selected heading and its nested descendants as a subtree
- Added automatic renumbering of later headings in the same outline
- Ordinary body-text lines remain unchanged by outline renumbering
- Added app-wide setting to visually indent nested outline levels by four spaces; default off
- Added app-wide setting for a blank line between automatically created outline items; default on
- Added dedicated portable OutlineCore module and outline tests
- Added Outline Mode page to Help and documented Print/Outline shortcuts
- Existing document, recovery, session, sidebar, Vim, window-size, save, and Markdown behavior otherwise retained

## 1.4

- Replaces the deprecated Help sidebar `selectionHighlightStyle = .sourceList` assignment with the modern `NSTableView.style = .sourceList` API
- Removes an unused `textView` binding in Vim visual paste handling
- No functional behavior changes

## 1.3

- Changes the Vim-mode toggle shortcut to Shift-Command-V
- Adds a Vim Mode toggle button to the customizable toolbar
- Shows the Vim toolbar button in the accent color while Vim mode is enabled
- Adds a native multi-page Help window with a page sidebar
- Adds a Vim Keys Help page documenting every Vim command currently implemented
- Adds an App & Shortcuts Help page covering application functionality and keyboard shortcuts
- Adds direct Help-menu entries for Vim Keys and App & Keyboard Shortcuts
- Changes the toolbar configuration identifier so the new Vim button appears on existing installations
- Leaves the Vim command engine and existing editor/document behavior unchanged

## 1.2

- Adds optional Vim keyboard mode toggled with Option-V
- Keeps ordinary macOS editor behavior unchanged while Vim mode is disabled
- Adds Vim Normal, Insert, Visual, Visual Line, Visual Block, and command-line states
- Adds a Vim mode indicator to the status bar
- Adds a status-bar `:` command field with `:w`, `:q`, `:wq`, and `:q!`
- Makes `:q` close only the current document and retain the normal unsaved-document prompt
- Uses the existing native undo manager for `u` and Ctrl-R
- Uses the macOS system clipboard for Vim yank, delete, and paste operations
- Implements `h`, `j`, `k`, `l`, `0`, `$`, `H`, `M`, `L`, `[[`, `]]`, `i`, `a`, `I`, `A`, `o`, `O`, Esc, `x`, `X`, `yy`, `dd`, `p`, `P`, `gg`, `G`, `nG`, `d$`, `dG`, `y$`, and `yG`
- Implements repeat counts across common motions/operators, including `3dd`, `5j`, `2yy`, and `4p`
- Implements `v`, `V`, and Ctrl-V Visual modes using native NSTextView selections, including multiple ranges for block selection
- Implements conservative brace-based `=` indentation so sequences such as `gg=G` work on supported source formats
- Adds a platform-neutral `VimCore` package target so command grammar, text navigation, indentation, and Ex commands can be tested without AppKit
- Adds 20 Vim-core tests while retaining all 5 existing Markdown parser tests
- Search commands `/`, `n`, and `N` remain intentionally deferred
- No changes to recovery, session restoration, sidebar behavior, window sizing, save defaults, themes, Markdown highlighting, or toolbar behavior

## 1.1

- Fixed macOS 13 build failure caused by use of `NSSavePanel.currentContentType`, which requires macOS 15
- Kept `.txt` as the default Save extension by relying on `.plainText` as the first `allowedContentTypes` entry and the proposed `.txt` filename
- Replaced two dynamically constructed selectors with `#selector` to remove Swift compiler warnings
- Corrected stale 0.9/1.0 version strings in build and application metadata
- No functional changes to window sizing, sidebar, recovery, editor behavior, toolbar behavior, or document restoration

## 1.0

- New unsaved documents explicitly set the Save panel's active content type to plain text (`.txt`)
- Reapplies the remembered/default window size after the split-view content controller and toolbar are installed
- Ignores transient resize notifications during initial window construction so they cannot overwrite the remembered size
- No other functional changes

## 0.9

- New unsaved documents default to `.txt` when saved
- Window content size is explicitly persisted when a window closes, restoring the version 0.5 reopen-size behavior

## 0.8

- Fixes duplicate documents appearing after quit and relaunch
- Makes `RecoveryManager` the sole owner of document/session restoration
- Disables AppKit Resume for Markdown Editor with the app-specific `NSQuitAlwaysKeepsWindows` preference
- Marks editor windows as non-restorable so `NSDocumentController` does not recreate a second copy of each document
- Deduplicates session snapshots by recovery identifier and normalized saved-file path
- Deduplicates restoration manifests when reading them, providing cleanup protection for older session data
- Preserves recovery autosave, untitled-document recovery, open order, sidebar colors, and session reopening behavior

## 0.7

- Moves the editable filename into a centered toolbar item so toolbar controls cannot overlap the document name
- Keeps ordinary toolbar/title-bar background available for normal macOS window double-click behavior
- Refines Center Current Line using the actual used line fragment and the clip view's constrained bounds
- Adds a collapsible Open Files sidebar built with `NSSplitViewController` and `NSOutlineView`
- Adds a sidebar toolbar toggle and Option-Command-S keyboard shortcut
- Defaults the sidebar off with one open document and on with multiple open documents
- Allows a manual sidebar toggle to override the automatic rule for that window until the next app session
- Sorts sidebar documents alphabetically by default
- Adds an Open Time sort option
- Adds Command-click and Shift-click multiple selection in the sidebar
- Adds right-click Color labels for one or multiple selected documents
- Provides None, Blue, Green, Yellow, Orange, Red, and Purple labels with contrasting text/background colors
- Persists sidebar colors and document open times in the session manifest
- Changes the toolbar configuration identifier so the 0.7 toolbar layout appears instead of an autosaved 0.6 layout

## 0.6

- Prevents the editor viewport from shifting during Markdown highlight refreshes
- Preserves the exact scroll origin across syntax-highlighting passes
- Removes the unnecessary selection reset that could contribute to visual movement while typing
- Adds an editable document name in the title bar
- Renaming a saved document uses AppKit document moving/renaming so the file is renamed on disk without losing unsaved edits
- Renaming an unsaved document changes its proposed save name
- Keeps the rest of the title bar untouched so normal macOS title-bar double-click behavior still works outside the file-name field
- Adds Zoom In and Zoom Out toolbar buttons
- Adds View-menu Zoom In, Zoom Out, and Actual Size commands
- Zoom changes only the current window's viewing size and does not alter the saved font preference
- Adds a Center Current Line toolbar button, similar to Vim `zz`
- Adds a View-menu Center Current Line command
- Changes the toolbar configuration identifier so the new 0.6 toolbar controls appear even when an older toolbar layout was autosaved

## 0.5

- Remembers the most recently used save directory
- Opens the first window at approximately 60 percent of the available screen
- Remembers the most recent window size for future windows and launches
- Remembers and restores open documents on application launch
- Suppresses the automatic blank document when a previous session or requested file is restored
- Adds periodic recovery copies for modified saved and unsaved documents
- Adds Settings controls to enable recovery and select a 1 to 120 minute interval
- Uses a five-minute recovery interval by default
- Keeps recovery files separate from original documents
- Restores recovered text as unsaved changes without overwriting the original
- Adds a line-number toolbar toggle and View menu toggle, off by default
- Adds a custom Duke-blue, white, and gold application icon
- Adds support for Swift, shell, Perl, Python, configuration, log, web, and common source-code text files
- Restricts Markdown styling to Markdown files while retaining bare URL links in other text files
- Adds extensionless support for README, LICENSE, Makefile, Dockerfile, Brewfile, and Gemfile
- Adds recovery and session architecture components without changing the document file format

## 0.4

- Reworked document window creation so each `MarkdownDocument` deterministically creates and retains its own `EditorWindowController`
- Registered `MarkdownDocument` with an explicit Objective-C runtime name for AppKit document creation
- Added the document class name to `MarkdownDocumentController.documentClassNames`
- Updated `Info.plist` to use the same exact runtime document class name
- Removed reliance on `NSDocumentController` display side effects when creating and opening documents
- Removed direct assignment of `NSWindowController.document`; `NSDocument.addWindowController(_:)` now owns that association
- New, New Tab, Open, Finder open events, and dropped files all use the same window-controller creation path
- Existing document controllers are reused without reloading the editor or clearing undo history
- Added clearer handling for an unexpected document class

## 0.3

- Corrected the shared `NSDocumentController` initialization order
- Added automatic creation of an untitled document at launch
- Added native Finder and Dock file-open handling
- Added direct drag-and-drop opening for `.md`, `.markdown`, and `.txt` files
- Expanded Launch Services document registration
- Registered the built application bundle with Launch Services

## 0.2

- Resolved ambiguous AppKit `save` method selection
- Explicitly typed unbounded text dimensions as `CGFloat`

## 0.1

- Initial native Swift and AppKit Markdown editor implementation
