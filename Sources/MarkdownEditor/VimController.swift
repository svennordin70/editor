// Markdown Editor 1.5

import AppKit
import VimCore

protocol VimControllerDelegate: AnyObject {
  func vimController(_ controller: VimController, didChangeMode mode: VimMode?)
  func vimControllerDidRequestCommandLine(_ controller: VimController)
  func vimControllerDocumentExtension(_ controller: VimController) -> String?
}

final class VimController {
  weak var delegate: VimControllerDelegate?

  private weak var textView: EditorTextView?
  private let parser = VimCommandParser()
  private let clipboard = VimClipboard()

  private(set) var isEnabled = false
  private(set) var mode: VimMode = .normal
  private var visualAnchor = 0
  private var visualCursor = 0
  private var preferredColumn: Int?
  private var isUpdatingSelection = false

  private let formattableExtensions: Set<String> = [
    "c", "cc", "cpp", "css", "go", "h", "hpp", "java", "js", "json", "mjs", "mm",
    "objc", "pl", "pm", "rs", "swift", "ts",
  ]

  init(textView: EditorTextView) {
    self.textView = textView
  }

  func toggle() {
    setEnabled(!isEnabled)
  }

  func setEnabled(_ enabled: Bool) {
    guard isEnabled != enabled else {
      return
    }

    isEnabled = enabled
    parser.reset()
    preferredColumn = nil

    if enabled {
      mode = .normal
      collapseSelectionToCursor()
      normalizeNormalCursor()
      delegate?.vimController(self, didChangeMode: mode)
    } else {
      if isVisualMode {
        collapseSelectionToCursor()
      }
      mode = .normal
      delegate?.vimController(self, didChangeMode: nil)
    }
  }

  func handleKeyDown(_ event: NSEvent) -> Bool {
    guard isEnabled else {
      return false
    }

    if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option)
      || event.modifierFlags.contains(.function)
    {
      return false
    }

    guard let key = vimKey(from: event) else {
      return mode != .insert
    }

    let result = parser.feed(key, mode: mode)
    switch result {
    case .command(let command):
      execute(command)
      return true
    case .pending:
      return true
    case .passThrough:
      return false
    case .invalid:
      NSSound.beep()
      return true
    }
  }

  func selectionDidChange() {
    guard isEnabled, !isUpdatingSelection else {
      return
    }

    preferredColumn = nil
    if isVisualMode {
      // A mouse click or another native selection change should not leave the
      // Vim engine pointing at stale visual anchors.
      visualAnchor = textView?.selectedRange().location ?? 0
      visualCursor = visualAnchor
      updateVisualSelection()
    }
  }

  func beginCommandLineFinished() {
    guard isEnabled else {
      return
    }
    mode = .normal
    parser.reset()
    delegate?.vimController(self, didChangeMode: mode)
    textView?.window?.makeFirstResponder(textView)
  }

  private var isVisualMode: Bool {
    mode == .visualCharacter || mode == .visualLine || mode == .visualBlock
  }

  private func execute(_ command: VimCommand) {
    switch command {
    case .move(let motion, let count):
      move(motion, count: count)
    case .goToLine(let lineNumber):
      goToLine(lineNumber)
    case .enterInsert(let position):
      enterInsert(at: position)
    case .enterVisual(let kind):
      enterVisual(kind)
    case .escape:
      escape()
    case .deleteCharacterForward(let count):
      deleteCharacterForward(count: count)
    case .deleteCharacterBackward(let count):
      deleteCharacterBackward(count: count)
    case .operatorLine(let op, let count):
      performLineOperator(op, count: count)
    case .operatorMotion(let op, let motion, let count):
      performOperator(op, motion: motion, count: count)
    case .visualOperator(let op):
      performVisualOperator(op)
    case .paste(let after, let count):
      paste(after: after, count: count)
    case .visualPaste(let after, let count):
      pasteOverVisualSelection(after: after, count: count)
    case .undo(let count):
      undo(count: count)
    case .redo(let count):
      redo(count: count)
    case .enterCommandLine:
      enterCommandLine()
    }
  }

  private func move(_ motion: VimMotion, count: Int) {
    guard let textView else {
      return
    }

    let layout = VimTextLayout(textView.string)
    var cursor = currentCursor(in: layout)
    let currentLine = layout.lineIndex(containing: cursor)

    switch motion {
    case .left:
      preferredColumn = nil
      for _ in 0..<max(1, count) {
        let line = layout.lineInfo(layout.lineIndex(containing: cursor))
        cursor = layout.previousCharacterPosition(
          before: cursor, lowerBound: line.contentRange.location)
      }
    case .right:
      preferredColumn = nil
      for _ in 0..<max(1, count) {
        let line = layout.lineInfo(layout.lineIndex(containing: cursor))
        let limit = layout.lineInsertionEnd(layout.lineIndex(containing: cursor))
        let next = layout.nextCharacterPosition(after: cursor, upperBound: limit)
        if next >= limit {
          cursor = layout.lineEndCursor(layout.lineIndex(containing: cursor))
          break
        }
        cursor = next
        if line.contentRange.length == 0 {
          break
        }
      }
    case .down:
      cursor = verticalDestination(from: cursor, delta: max(1, count), layout: layout)
    case .up:
      cursor = verticalDestination(from: cursor, delta: -max(1, count), layout: layout)
    case .lineStart:
      preferredColumn = nil
      cursor = layout.lineStart(currentLine)
    case .lineEnd:
      preferredColumn = nil
      let targetLine = min(layout.lineCount - 1, currentLine + max(1, count) - 1)
      cursor = layout.lineEndCursor(targetLine)
    case .firstNonBlank:
      preferredColumn = nil
      cursor = layout.firstNonBlank(currentLine)
    case .firstLine:
      preferredColumn = nil
      let target = min(layout.lineCount - 1, max(0, count - 1))
      cursor = layout.firstNonBlank(target)
    case .lastLine:
      preferredColumn = nil
      cursor = layout.firstNonBlank(layout.lineCount - 1)
    case .sectionBackward:
      preferredColumn = nil
      let target = layout.previousSectionLine(from: currentLine, count: count)
      cursor = layout.lineStart(target)
    case .sectionForward:
      preferredColumn = nil
      let target = layout.nextSectionLine(from: currentLine, count: count)
      cursor = layout.lineStart(target)
    case .screenTop, .screenMiddle, .screenBottom:
      preferredColumn = nil
      cursor = screenDestination(for: motion, count: count, layout: layout)
    }

    setCursor(cursor, extendingVisualSelection: isVisualMode)
  }

  private func goToLine(_ lineNumber: Int) {
    guard let textView else {
      return
    }
    let layout = VimTextLayout(textView.string)
    let lineIndex = min(layout.lineCount - 1, max(0, lineNumber - 1))
    preferredColumn = nil
    setCursor(layout.firstNonBlank(lineIndex), extendingVisualSelection: isVisualMode)
  }

  private func enterInsert(at position: VimInsertPosition) {
    guard let textView else {
      return
    }

    let layout = VimTextLayout(textView.string)
    let cursor = currentCursor(in: layout)
    let lineIndex = layout.lineIndex(containing: cursor)
    var insertion = cursor

    switch position {
    case .beforeCursor:
      insertion = cursor
    case .afterCursor:
      let end = layout.lineInsertionEnd(lineIndex)
      insertion = layout.nextCharacterPosition(after: cursor, upperBound: end)
    case .firstNonBlank:
      insertion = layout.firstNonBlank(lineIndex)
    case .lineEnd:
      insertion = layout.lineInsertionEnd(lineIndex)
    case .openBelow:
      insertion = openLine(below: true, lineIndex: lineIndex, layout: layout)
    case .openAbove:
      insertion = openLine(below: false, lineIndex: lineIndex, layout: layout)
    }

    mode = .insert
    parser.reset()
    preferredColumn = nil
    setRawSelection(NSRange(location: insertion, length: 0))
    delegate?.vimController(self, didChangeMode: mode)
  }

  private func enterVisual(_ kind: VimVisualKind) {
    guard let textView else {
      return
    }

    let requestedMode: VimMode
    switch kind {
    case .character:
      requestedMode = .visualCharacter
    case .line:
      requestedMode = .visualLine
    case .block:
      requestedMode = .visualBlock
    }

    if mode == requestedMode {
      escape()
      return
    }

    let layout = VimTextLayout(textView.string)
    if !isVisualMode {
      let cursor = currentCursor(in: layout)
      visualAnchor = cursor
      visualCursor = cursor
    }

    mode = requestedMode
    parser.reset()
    preferredColumn = nil
    updateVisualSelection()
    delegate?.vimController(self, didChangeMode: mode)
  }

  private func escape() {
    guard isEnabled, let textView else {
      return
    }

    parser.reset()
    preferredColumn = nil

    if mode == .insert {
      let layout = VimTextLayout(textView.string)
      let insertion = min(textView.selectedRange().location, layout.length)
      let probe = layout.length == 0 ? 0 : min(insertion, layout.length - 1)
      let lineIndex = layout.lineIndex(containing: probe)
      let lineStart = layout.lineStart(lineIndex)
      let cursor = layout.previousCharacterPosition(before: insertion, lowerBound: lineStart)
      mode = .normal
      setRawSelection(NSRange(location: cursor, length: 0))
    } else if isVisualMode {
      mode = .normal
      setRawSelection(NSRange(location: visualCursor, length: 0))
    } else {
      mode = .normal
      collapseSelectionToCursor()
      normalizeNormalCursor()
    }

    delegate?.vimController(self, didChangeMode: mode)
  }

  private func deleteCharacterForward(count: Int) {
    guard mode == .normal, let textView else {
      return
    }

    let layout = VimTextLayout(textView.string)
    let cursor = currentCursor(in: layout)
    let lineIndex = layout.lineIndex(containing: cursor)
    let end = layout.lineInsertionEnd(lineIndex)
    guard cursor < end else {
      NSSound.beep()
      return
    }

    var deletionEnd = cursor
    for _ in 0..<max(1, count) {
      guard deletionEnd < end else {
        break
      }
      deletionEnd = layout.nextCharacterPosition(after: deletionEnd, upperBound: end)
    }

    let range = NSRange(location: cursor, length: max(0, deletionEnd - cursor))
    guard range.length > 0 else {
      NSSound.beep()
      return
    }

    clipboard.write(.character((textView.string as NSString).substring(with: range)))
    replaceText(in: range, with: "")
    normalizeCursorAfterEdit(at: cursor)
  }

  private func deleteCharacterBackward(count: Int) {
    guard mode == .normal, let textView else {
      return
    }

    let layout = VimTextLayout(textView.string)
    let cursor = currentCursor(in: layout)
    let lineIndex = layout.lineIndex(containing: cursor)
    let lineStart = layout.lineStart(lineIndex)
    guard cursor > lineStart else {
      NSSound.beep()
      return
    }

    var start = cursor
    for _ in 0..<max(1, count) {
      guard start > lineStart else {
        break
      }
      start = layout.previousCharacterPosition(before: start, lowerBound: lineStart)
    }

    let range = NSRange(location: start, length: cursor - start)
    clipboard.write(.character((textView.string as NSString).substring(with: range)))
    replaceText(in: range, with: "")
    normalizeCursorAfterEdit(at: start)
  }

  private func performLineOperator(_ op: VimOperator, count: Int) {
    guard let textView else {
      return
    }

    let layout = VimTextLayout(textView.string)
    let cursor = currentCursor(in: layout)
    let startLine = layout.lineIndex(containing: cursor)
    let lastLine = min(layout.lineCount - 1, startLine + max(1, count) - 1)

    if op == .format {
      formatLines(from: startLine, through: lastLine)
      return
    }

    let range = layout.fullLineRange(from: startLine, through: lastLine)
    let source = textView.string as NSString
    var text = source.substring(with: range)
    if !text.hasSuffix("\n") && !text.hasSuffix("\r") {
      text += "\n"
    }
    clipboard.write(.line(text))

    if op == .delete {
      replaceText(in: range, with: "")
      normalizeCursorAfterEdit(at: range.location, preferLineStart: true)
    }
  }

  private func performOperator(_ op: VimOperator, motion: VimMotion, count: Int) {
    guard let textView else {
      return
    }

    let layout = VimTextLayout(textView.string)
    let cursor = currentCursor(in: layout)
    let currentLine = layout.lineIndex(containing: cursor)

    if op == .format {
      let targetLine = operatorTargetLine(
        motion: motion, count: count, cursor: cursor, layout: layout)
      formatLines(from: currentLine, through: targetLine)
      return
    }

    if isLinewiseOperatorMotion(motion) {
      let targetLine = operatorTargetLine(
        motion: motion, count: count, cursor: cursor, layout: layout)
      performLinewiseOperator(op, from: currentLine, through: targetLine)
      return
    }

    guard
      let range = characterwiseOperatorRange(
        motion: motion,
        count: count,
        cursor: cursor,
        layout: layout
      ), range.length > 0
    else {
      NSSound.beep()
      return
    }

    let value = (textView.string as NSString).substring(with: range)
    clipboard.write(.character(value))
    if op == .delete {
      replaceText(in: range, with: "")
      normalizeCursorAfterEdit(at: range.location)
    }
  }

  private func performLinewiseOperator(
    _ op: VimOperator, from firstLine: Int, through lastLine: Int
  ) {
    guard let textView else {
      return
    }

    let layout = VimTextLayout(textView.string)
    let range = layout.fullLineRange(from: firstLine, through: lastLine)
    var value = (textView.string as NSString).substring(with: range)
    if !value.hasSuffix("\n") && !value.hasSuffix("\r") {
      value += "\n"
    }
    clipboard.write(.line(value))

    if op == .delete {
      replaceText(in: range, with: "")
      normalizeCursorAfterEdit(at: range.location, preferLineStart: true)
    }
  }

  private func performVisualOperator(_ op: VimOperator) {
    guard isVisualMode, let textView else {
      return
    }

    if op == .format {
      let layout = VimTextLayout(textView.string)
      let firstLine = layout.lineIndex(containing: min(visualAnchor, visualCursor))
      let lastLine = layout.lineIndex(containing: max(visualAnchor, visualCursor))
      formatLines(from: firstLine, through: lastLine)
      mode = .normal
      normalizeNormalCursor()
      delegate?.vimController(self, didChangeMode: mode)
      return
    }

    switch mode {
    case .visualCharacter:
      guard let range = visualCharacterRange(), range.length > 0 else {
        escape()
        return
      }
      let value = (textView.string as NSString).substring(with: range)
      clipboard.write(.character(value))
      if op == .delete {
        replaceText(in: range, with: "")
      }
      mode = .normal
      normalizeCursorAfterEdit(at: range.location)

    case .visualLine:
      guard let range = visualLineRange() else {
        escape()
        return
      }
      var value = (textView.string as NSString).substring(with: range)
      if !value.hasSuffix("\n") && !value.hasSuffix("\r") {
        value += "\n"
      }
      clipboard.write(.line(value))
      if op == .delete {
        replaceText(in: range, with: "")
      }
      mode = .normal
      normalizeCursorAfterEdit(at: range.location, preferLineStart: true)

    case .visualBlock:
      let rowsAndRanges = visualBlockRowsAndRanges()
      clipboard.write(.block(rowsAndRanges.rows))
      if op == .delete {
        replaceMultipleRanges(rowsAndRanges.ranges, with: "")
      }
      mode = .normal
      normalizeCursorAfterEdit(at: rowsAndRanges.cursor)

    default:
      return
    }

    parser.reset()
    delegate?.vimController(self, didChangeMode: mode)
  }

  private func paste(after: Bool, count: Int) {
    guard mode == .normal, let register = clipboard.currentRegister() else {
      NSSound.beep()
      return
    }

    switch register.kind {
    case .character:
      pasteCharacterRegister(register, after: after, count: count)
    case .line:
      pasteLineRegister(register, after: after, count: count)
    case .block:
      pasteBlockRegister(register, after: after, count: count)
    }
  }

  private func pasteCharacterRegister(_ register: VimRegister, after: Bool, count: Int) {
    guard let textView else {
      return
    }
    let layout = VimTextLayout(textView.string)
    let cursor = currentCursor(in: layout)
    let lineIndex = layout.lineIndex(containing: cursor)
    let insertion =
      after
      ? layout.nextCharacterPosition(after: cursor, upperBound: layout.lineInsertionEnd(lineIndex))
      : cursor
    let value = String(repeating: register.text, count: max(1, count))
    replaceText(in: NSRange(location: insertion, length: 0), with: value)

    let newLayout = VimTextLayout(textView.string)
    let end = insertion + (value as NSString).length
    let finalCursor = newLayout.previousCharacterPosition(before: end, lowerBound: insertion)
    setRawSelection(NSRange(location: finalCursor, length: 0))
  }

  private func pasteLineRegister(_ register: VimRegister, after: Bool, count: Int) {
    guard let textView else {
      return
    }

    let layout = VimTextLayout(textView.string)
    let cursor = currentCursor(in: layout)
    let lineIndex = layout.lineIndex(containing: cursor)
    let repeated = String(repeating: normalizedLineRegister(register.text), count: max(1, count))
    let line = layout.lineInfo(lineIndex)
    let hasLineTerminator = line.fullRange.length > line.contentRange.length

    let insertion: Int
    let value: String
    if after {
      insertion = NSMaxRange(line.fullRange)
      value = hasLineTerminator ? repeated : "\n" + repeated
    } else {
      insertion = line.fullRange.location
      value = repeated
    }

    replaceText(in: NSRange(location: insertion, length: 0), with: value)
    let newLayout = VimTextLayout(textView.string)
    let targetLine = after ? min(newLayout.lineCount - 1, lineIndex + 1) : lineIndex
    setRawSelection(NSRange(location: newLayout.firstNonBlank(targetLine), length: 0))
  }

  private func pasteBlockRegister(_ register: VimRegister, after: Bool, count: Int) {
    guard let textView else {
      return
    }

    let layout = VimTextLayout(textView.string)
    let cursor = currentCursor(in: layout)
    let lineIndex = layout.lineIndex(containing: cursor)
    let column = layout.column(at: cursor) + (after ? 1 : 0)
    let rows = register.blockRows.map { String(repeating: $0, count: max(1, count)) }
    let updated = blockPastedText(textView.string, rows: rows, startLine: lineIndex, column: column)
    replaceText(
      in: NSRange(location: 0, length: (textView.string as NSString).length), with: updated)
    let newLayout = VimTextLayout(textView.string)
    setRawSelection(
      NSRange(location: newLayout.cursorPosition(line: lineIndex, column: column), length: 0))
  }

  private func pasteOverVisualSelection(after: Bool, count: Int) {
    guard isVisualMode, let register = clipboard.currentRegister() else {
      NSSound.beep()
      return
    }

    let targetMode = mode
    let anchor = min(visualAnchor, visualCursor)

    switch targetMode {
    case .visualCharacter:
      if let range = visualCharacterRange() {
        let value = String(repeating: register.text, count: max(1, count))
        replaceText(in: range, with: value)
        mode = .normal
        normalizeCursorAfterEdit(at: range.location)
      }
    case .visualLine:
      if let range = visualLineRange() {
        let value =
          register.kind == .line
          ? String(repeating: normalizedLineRegister(register.text), count: max(1, count))
          : String(repeating: register.text, count: max(1, count))
        replaceText(in: range, with: value)
        mode = .normal
        normalizeCursorAfterEdit(at: range.location, preferLineStart: true)
      }
    case .visualBlock:
      let block = visualBlockRowsAndRanges()
      replaceMultipleRanges(block.ranges, with: "")
      mode = .normal
      normalizeCursorAfterEdit(at: block.cursor)
      if register.kind == .block {
        pasteBlockRegister(register, after: after, count: count)
      } else {
        let value = String(repeating: register.text, count: max(1, count))
        replaceText(in: NSRange(location: anchor, length: 0), with: value)
        normalizeCursorAfterEdit(at: anchor)
      }
    default:
      break
    }

    parser.reset()
    delegate?.vimController(self, didChangeMode: mode)
  }

  private func undo(count: Int) {
    guard mode == .normal else {
      NSSound.beep()
      return
    }
    for _ in 0..<max(1, count) {
      guard textView?.undoManager?.canUndo == true else {
        break
      }
      textView?.undoManager?.undo()
    }
    normalizeNormalCursor()
  }

  private func redo(count: Int) {
    guard mode == .normal else {
      NSSound.beep()
      return
    }
    for _ in 0..<max(1, count) {
      guard textView?.undoManager?.canRedo == true else {
        break
      }
      textView?.undoManager?.redo()
    }
    normalizeNormalCursor()
  }

  private func enterCommandLine() {
    guard mode == .normal else {
      return
    }
    mode = .commandLine
    parser.reset()
    delegate?.vimController(self, didChangeMode: mode)
    delegate?.vimControllerDidRequestCommandLine(self)
  }

  private func verticalDestination(from cursor: Int, delta: Int, layout: VimTextLayout) -> Int {
    let currentLine = layout.lineIndex(containing: cursor)
    if preferredColumn == nil {
      preferredColumn = layout.column(at: cursor)
    }
    let targetLine = min(layout.lineCount - 1, max(0, currentLine + delta))
    return layout.cursorPosition(line: targetLine, column: preferredColumn ?? 0)
  }

  private func screenDestination(for motion: VimMotion, count: Int, layout: VimTextLayout) -> Int {
    guard let textView else {
      return currentCursor(in: layout)
    }

    let visible = textView.visibleRect
    let x = textView.textContainerOrigin.x + 1
    let topPosition = textView.characterIndexForInsertion(at: NSPoint(x: x, y: visible.minY + 1))
    let bottomPosition = textView.characterIndexForInsertion(
      at: NSPoint(x: x, y: max(visible.minY + 1, visible.maxY - 2)))
    let topLine = layout.lineIndex(containing: topPosition)
    let bottomLine = layout.lineIndex(containing: bottomPosition)

    let targetLine: Int
    switch motion {
    case .screenTop:
      targetLine = min(bottomLine, topLine + max(1, count) - 1)
    case .screenMiddle:
      targetLine = (topLine + bottomLine) / 2
    case .screenBottom:
      targetLine = max(topLine, bottomLine - max(1, count) + 1)
    default:
      targetLine = layout.lineIndex(containing: currentCursor(in: layout))
    }
    return layout.firstNonBlank(targetLine)
  }

  private func operatorTargetLine(
    motion: VimMotion,
    count: Int,
    cursor: Int,
    layout: VimTextLayout
  ) -> Int {
    let current = layout.lineIndex(containing: cursor)
    switch motion {
    case .down:
      return min(layout.lineCount - 1, current + max(1, count))
    case .up:
      return max(0, current - max(1, count))
    case .firstLine:
      return 0
    case .lastLine:
      return layout.lineCount - 1
    case .sectionBackward:
      return layout.previousSectionLine(from: current, count: count)
    case .sectionForward:
      return layout.nextSectionLine(from: current, count: count)
    default:
      return current
    }
  }

  private func isLinewiseOperatorMotion(_ motion: VimMotion) -> Bool {
    switch motion {
    case .down, .up, .firstLine, .lastLine, .sectionBackward, .sectionForward:
      return true
    default:
      return false
    }
  }

  private func characterwiseOperatorRange(
    motion: VimMotion,
    count: Int,
    cursor: Int,
    layout: VimTextLayout
  ) -> NSRange? {
    let lineIndex = layout.lineIndex(containing: cursor)
    let line = layout.lineInfo(lineIndex)

    switch motion {
    case .lineStart:
      return NSRange(
        location: line.contentRange.location, length: max(0, cursor - line.contentRange.location))
    case .lineEnd:
      let targetLine = min(layout.lineCount - 1, lineIndex + max(1, count) - 1)
      let end = layout.lineInsertionEnd(targetLine)
      return NSRange(location: cursor, length: max(0, end - cursor))
    case .left:
      var start = cursor
      for _ in 0..<max(1, count) {
        start = layout.previousCharacterPosition(
          before: start, lowerBound: line.contentRange.location)
      }
      return NSRange(location: start, length: max(0, cursor - start))
    case .right:
      let endLimit = layout.lineInsertionEnd(lineIndex)
      var end = cursor
      for _ in 0..<max(1, count) {
        guard end < endLimit else {
          break
        }
        end = layout.nextCharacterPosition(after: end, upperBound: endLimit)
      }
      return NSRange(location: cursor, length: max(0, end - cursor))
    default:
      return nil
    }
  }

  private func openLine(below: Bool, lineIndex: Int, layout: VimTextLayout) -> Int {
    guard let textView else {
      return 0
    }

    let source = textView.string as NSString
    let content = source.substring(with: layout.lineInfo(lineIndex).contentRange)
    let indentation = String(content.prefix(while: { $0 == " " || $0 == "\t" }))
    let line = layout.lineInfo(lineIndex)
    let hasTerminator = line.fullRange.length > line.contentRange.length

    if below {
      if hasTerminator {
        let insertion = NSMaxRange(line.fullRange)
        replaceText(in: NSRange(location: insertion, length: 0), with: indentation + "\n")
        return insertion + (indentation as NSString).length
      }
      let insertion = NSMaxRange(line.contentRange)
      replaceText(in: NSRange(location: insertion, length: 0), with: "\n" + indentation)
      return insertion + 1 + (indentation as NSString).length
    }

    let insertion = line.fullRange.location
    replaceText(in: NSRange(location: insertion, length: 0), with: indentation + "\n")
    return insertion + (indentation as NSString).length
  }

  private func formatLines(from firstLine: Int, through lastLine: Int) {
    guard let textView else {
      return
    }

    let fileExtension = delegate?.vimControllerDocumentExtension(self)?.lowercased() ?? ""
    guard formattableExtensions.contains(fileExtension) else {
      NSSound.beep()
      return
    }

    let oldText = textView.string
    let oldLayout = VimTextLayout(oldText)
    let cursor = currentCursor(in: oldLayout)
    let cursorLine = oldLayout.lineIndex(containing: cursor)
    let cursorColumn = oldLayout.column(at: cursor)
    let newText = VimIndentFormatter.reindent(
      text: oldText,
      fromLine: firstLine,
      throughLine: lastLine
    )
    guard newText != oldText else {
      return
    }

    replaceText(in: NSRange(location: 0, length: (oldText as NSString).length), with: newText)
    let newLayout = VimTextLayout(newText)
    let newCursor = newLayout.cursorPosition(
      line: min(newLayout.lineCount - 1, cursorLine),
      column: cursorColumn
    )
    setRawSelection(NSRange(location: newCursor, length: 0))
  }

  private func updateVisualSelection() {
    guard let textView else {
      return
    }

    switch mode {
    case .visualCharacter:
      if let range = visualCharacterRange() {
        setRawSelection(range)
      }
    case .visualLine:
      if let range = visualLineRange() {
        setRawSelection(range)
      }
    case .visualBlock:
      let ranges = visualBlockRowsAndRanges().ranges
      if ranges.isEmpty {
        setRawSelection(NSRange(location: visualCursor, length: 0))
      } else {
        isUpdatingSelection = true
        textView.selectedRanges = ranges.map { NSValue(range: $0) }
        isUpdatingSelection = false
      }
    default:
      break
    }
  }

  private func visualCharacterRange() -> NSRange? {
    guard let textView else {
      return nil
    }
    let layout = VimTextLayout(textView.string)
    let first = min(visualAnchor, visualCursor)
    let last = max(visualAnchor, visualCursor)
    if layout.length == 0 {
      return NSRange(location: 0, length: 0)
    }
    let lineIndex = layout.lineIndex(containing: last)
    let end = layout.nextCharacterPosition(
      after: last, upperBound: layout.lineInsertionEnd(lineIndex))
    return NSRange(location: first, length: max(0, end - first))
  }

  private func visualLineRange() -> NSRange? {
    guard let textView else {
      return nil
    }
    let layout = VimTextLayout(textView.string)
    let firstLine = layout.lineIndex(containing: min(visualAnchor, visualCursor))
    let lastLine = layout.lineIndex(containing: max(visualAnchor, visualCursor))
    return layout.fullLineRange(from: firstLine, through: lastLine)
  }

  private func visualBlockRowsAndRanges() -> (rows: [String], ranges: [NSRange], cursor: Int) {
    guard let textView else {
      return ([], [], 0)
    }

    let layout = VimTextLayout(textView.string)
    let source = textView.string as NSString
    let anchorLine = layout.lineIndex(containing: visualAnchor)
    let cursorLine = layout.lineIndex(containing: visualCursor)
    let firstLine = min(anchorLine, cursorLine)
    let lastLine = max(anchorLine, cursorLine)
    let anchorColumn = layout.column(at: visualAnchor)
    let cursorColumn = layout.column(at: visualCursor)
    let firstColumn = min(anchorColumn, cursorColumn)
    let lastColumn = max(anchorColumn, cursorColumn)

    var rows: [String] = []
    var ranges: [NSRange] = []
    for lineIndex in firstLine...lastLine {
      let line = layout.lineInfo(lineIndex).contentRange
      let lineLength = line.length
      guard firstColumn < lineLength else {
        rows.append("")
        continue
      }
      let start = line.location + firstColumn
      let end = min(NSMaxRange(line), line.location + lastColumn + 1)
      let range = NSRange(location: start, length: max(0, end - start))
      rows.append(source.substring(with: range))
      if range.length > 0 {
        ranges.append(range)
      }
    }

    let topLeft = layout.insertionPosition(line: firstLine, column: firstColumn)
    return (rows, ranges, topLeft)
  }

  private func setCursor(_ position: Int, extendingVisualSelection: Bool) {
    if extendingVisualSelection {
      visualCursor = position
      updateVisualSelection()
    } else {
      setRawSelection(NSRange(location: position, length: 0))
    }
    textView?.scrollRangeToVisible(NSRange(location: max(0, position), length: 0))
  }

  private func setRawSelection(_ range: NSRange) {
    guard let textView else {
      return
    }
    isUpdatingSelection = true
    textView.setSelectedRange(range)
    isUpdatingSelection = false
  }

  private func collapseSelectionToCursor() {
    guard let textView else {
      return
    }
    let range = textView.selectedRange()
    setRawSelection(NSRange(location: range.location, length: 0))
  }

  private func normalizeNormalCursor() {
    guard isEnabled, mode == .normal, let textView else {
      return
    }
    let layout = VimTextLayout(textView.string)
    let selection = textView.selectedRange()
    let position = min(selection.location, layout.length)
    if layout.length == 0 {
      setRawSelection(NSRange(location: 0, length: 0))
      return
    }
    let line = layout.lineIndex(containing: max(0, min(position, layout.length - 1)))
    let cursor = min(position, layout.lineEndCursor(line))
    setRawSelection(NSRange(location: max(layout.lineStart(line), cursor), length: 0))
  }

  private func normalizeCursorAfterEdit(at requestedPosition: Int, preferLineStart: Bool = false) {
    guard let textView else {
      return
    }
    let layout = VimTextLayout(textView.string)
    guard layout.length > 0 else {
      setRawSelection(NSRange(location: 0, length: 0))
      return
    }
    let position = min(max(0, requestedPosition), layout.length - 1)
    let line = layout.lineIndex(containing: position)
    let cursor =
      preferLineStart ? layout.firstNonBlank(line) : min(position, layout.lineEndCursor(line))
    setRawSelection(NSRange(location: cursor, length: 0))
  }

  private func currentCursor(in layout: VimTextLayout) -> Int {
    if isVisualMode {
      return min(max(0, visualCursor), layout.length)
    }
    guard let textView else {
      return 0
    }
    if layout.length == 0 {
      return 0
    }
    let position = min(textView.selectedRange().location, layout.length - 1)
    let line = layout.lineIndex(containing: position)
    return min(position, layout.lineEndCursor(line))
  }

  private func replaceText(in range: NSRange, with replacement: String) {
    guard let textView else {
      return
    }
    textView.insertText(replacement, replacementRange: range)
  }

  private func replaceMultipleRanges(_ ranges: [NSRange], with replacement: String) {
    guard let textView, !ranges.isEmpty else {
      return
    }
    textView.undoManager?.beginUndoGrouping()
    for range in ranges.sorted(by: { $0.location > $1.location }) {
      textView.insertText(replacement, replacementRange: range)
    }
    textView.undoManager?.endUndoGrouping()
  }

  private func normalizedLineRegister(_ text: String) -> String {
    if text.hasSuffix("\n") || text.hasSuffix("\r") {
      return text
    }
    return text + "\n"
  }

  private func blockPastedText(
    _ text: String,
    rows: [String],
    startLine: Int,
    column: Int
  ) -> String {
    let layout = VimTextLayout(text)
    let source = text as NSString
    var logicalLines: [(content: String, terminator: String)] = layout.lines.map { line in
      let content = source.substring(with: line.contentRange)
      let terminatorRange = NSRange(
        location: NSMaxRange(line.contentRange),
        length: NSMaxRange(line.fullRange) - NSMaxRange(line.contentRange)
      )
      let terminator = terminatorRange.length > 0 ? source.substring(with: terminatorRange) : ""
      return (content, terminator)
    }

    if logicalLines.isEmpty {
      logicalLines = [("", "")]
    }

    for (offset, row) in rows.enumerated() {
      let target = startLine + offset
      while logicalLines.count <= target {
        let last = logicalLines.count - 1
        if logicalLines[last].terminator.isEmpty {
          logicalLines[last].terminator = "\n"
        }
        logicalLines.append(("", ""))
      }

      let mutable = NSMutableString(string: logicalLines[target].content)
      if mutable.length < column {
        mutable.append(String(repeating: " ", count: column - mutable.length))
      }
      mutable.insert(row, at: column)
      logicalLines[target].content = mutable as String
    }

    return logicalLines.map { $0.content + $0.terminator }.joined()
  }

  private func vimKey(from event: NSEvent) -> VimKey? {
    if event.keyCode == 53 {
      return .escape
    }

    if event.modifierFlags.contains(.control) {
      guard let characters = event.charactersIgnoringModifiers,
        let character = characters.lowercased().first
      else {
        return nil
      }
      return .control(character)
    }

    guard let characters = event.characters, characters.count == 1, let character = characters.first
    else {
      return nil
    }
    return .character(character)
  }
}
