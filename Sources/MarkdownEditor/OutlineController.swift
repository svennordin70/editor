// Markdown Editor 1.5

import AppKit
import OutlineCore

protocol OutlineControllerDelegate: AnyObject {
  func outlineControllerDidChangeMode(_ controller: OutlineController)
}

final class OutlineController {
  weak var delegate: OutlineControllerDelegate?

  private weak var textView: NSTextView?
  private var renumberWorkItem: DispatchWorkItem?
  private var isApplyingEdit = false
  private var lastIndentSublevels = AppSettings.shared.outlineIndentSublevels
  private var applyIndentSettingOnNextEdit = false

  private(set) var isEnabled = false

  init(textView: NSTextView) {
    self.textView = textView
  }

  deinit {
    renumberWorkItem?.cancel()
  }

  func toggle() {
    isEnabled.toggle()
    renumberWorkItem?.cancel()

    if isEnabled {
      startOutlineAtCursor()
    }

    delegate?.outlineControllerDidChangeMode(self)
  }

  func indentCurrentHeading() {
    guard let textView else {
      return
    }

    let position = cursorPosition(in: textView)
    guard
      let result = OutlineEngine.indent(
        in: textView.string,
        atLine: position.line,
        indentSublevels: AppSettings.shared.outlineIndentSublevels
      )
    else {
      NSSound.beep()
      return
    }

    apply(result, registerUndo: true)
  }

  func outdentCurrentHeading() {
    guard let textView else {
      return
    }

    let position = cursorPosition(in: textView)
    guard
      let result = OutlineEngine.outdent(
        in: textView.string,
        atLine: position.line,
        indentSublevels: AppSettings.shared.outlineIndentSublevels
      )
    else {
      NSSound.beep()
      return
    }

    apply(result, registerUndo: true)
  }

  func handleCommand(_ commandSelector: Selector) -> Bool {
    guard isEnabled,
      commandSelector == #selector(NSResponder.insertNewline(_:)),
      let textView
    else {
      return false
    }

    let position = cursorPosition(in: textView)
    let lines = textView.string.components(separatedBy: "\n")
    guard lines.indices.contains(position.line),
      OutlineEngine.heading(in: lines[position.line]) != nil
    else {
      return false
    }

    guard
      let result = OutlineEngine.insertNextSibling(
        in: textView.string,
        afterLine: position.line,
        blankLineBetweenItems: AppSettings.shared.outlineBlankLineBetweenItems,
        indentSublevels: AppSettings.shared.outlineIndentSublevels
      )
    else {
      return false
    }

    apply(result, registerUndo: true)
    return true
  }

  func textDidChange() {
    guard !isApplyingEdit else {
      return
    }

    if applyIndentSettingOnNextEdit {
      applyIndentSettingOnNextEdit = false
      applyIndentationSettingToAllOutlines()
    }

    guard isEnabled else {
      return
    }

    renumberWorkItem?.cancel()
    let workItem = DispatchWorkItem { [weak self] in
      self?.renumberNearCursorIfNeeded()
    }
    renumberWorkItem = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: workItem)
  }

  func settingsDidChange(documentIsEdited: Bool) {
    let currentIndentSetting = AppSettings.shared.outlineIndentSublevels
    guard currentIndentSetting != lastIndentSublevels else {
      return
    }

    lastIndentSublevels = currentIndentSetting
    if documentIsEdited {
      applyIndentationSettingToAllOutlines()
    } else {
      applyIndentSettingOnNextEdit = true
    }
  }

  private func applyIndentationSettingToAllOutlines() {
    guard !isApplyingEdit, let textView else {
      return
    }

    let position = cursorPosition(in: textView)
    guard
      let result = OutlineEngine.renumberAllOutlines(
        in: textView.string,
        caretLine: position.line,
        caretUTF16Column: position.column,
        indentSublevels: AppSettings.shared.outlineIndentSublevels
      )
    else {
      return
    }

    apply(result, registerUndo: false)
  }

  private func startOutlineAtCursor() {
    guard let textView else {
      return
    }

    let position = cursorPosition(in: textView)
    let result = OutlineEngine.startOutline(
      in: textView.string,
      atLine: position.line,
      indentSublevels: AppSettings.shared.outlineIndentSublevels
    )
    apply(result, registerUndo: true)
  }

  private func renumberNearCursorIfNeeded() {
    guard isEnabled, !isApplyingEdit, let textView else {
      return
    }

    let position = cursorPosition(in: textView)
    guard
      let result = OutlineEngine.renumberNearestOutline(
        in: textView.string,
        nearLine: position.line,
        caretUTF16Column: position.column,
        indentSublevels: AppSettings.shared.outlineIndentSublevels
      )
    else {
      return
    }

    apply(result, registerUndo: false)
  }

  private func cursorPosition(in textView: NSTextView) -> (line: Int, column: Int) {
    OutlineEngine.lineAndUTF16Column(
      in: textView.string,
      utf16Offset: textView.selectedRange().location
    )
  }

  private func apply(_ result: OutlineEditResult, registerUndo: Bool) {
    guard let textView else {
      return
    }

    let oldText = textView.string
    let newText = result.text
    let newCaret = OutlineEngine.utf16Offset(
      in: newText,
      line: result.caretLine,
      column: result.caretUTF16Column
    )

    guard oldText != newText else {
      textView.setSelectedRange(NSRange(location: newCaret, length: 0))
      return
    }

    let change = minimalChange(from: oldText, to: newText)
    isApplyingEdit = true
    defer {
      isApplyingEdit = false
    }

    if registerUndo {
      textView.insertText(change.replacement, replacementRange: change.range)
    } else if let textStorage = textView.textStorage {
      textStorage.replaceCharacters(in: change.range, with: change.replacement)
      textView.didChangeText()
    }

    textView.setSelectedRange(NSRange(location: newCaret, length: 0))
    textView.scrollRangeToVisible(NSRange(location: newCaret, length: 0))
  }

  private func minimalChange(from oldText: String, to newText: String) -> (
    range: NSRange, replacement: String
  ) {
    let oldSource = oldText as NSString
    let newSource = newText as NSString
    let minimumLength = min(oldSource.length, newSource.length)

    var prefixLength = 0
    while prefixLength < minimumLength,
      oldSource.character(at: prefixLength) == newSource.character(at: prefixLength)
    {
      prefixLength += 1
    }

    var suffixLength = 0
    let oldRemaining = oldSource.length - prefixLength
    let newRemaining = newSource.length - prefixLength
    let maximumSuffix = min(oldRemaining, newRemaining)

    while suffixLength < maximumSuffix,
      oldSource.character(at: oldSource.length - suffixLength - 1)
        == newSource.character(at: newSource.length - suffixLength - 1)
    {
      suffixLength += 1
    }

    let oldChangeLength = oldSource.length - prefixLength - suffixLength
    let newChangeLength = newSource.length - prefixLength - suffixLength
    let replacement = newSource.substring(
      with: NSRange(location: prefixLength, length: newChangeLength)
    )

    return (
      NSRange(location: prefixLength, length: oldChangeLength),
      replacement
    )
  }
}
