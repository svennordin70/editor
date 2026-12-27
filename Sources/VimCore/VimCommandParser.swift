// Markdown Editor 1.5

import Foundation

public final class VimCommandParser: @unchecked Sendable {
  private var leadingCount = ""
  private var motionCount = ""
  private var pendingOperator: VimOperator?
  private var pendingPrefix: Character?

  public init() {}

  public var pendingDisplay: String {
    var value = leadingCount
    if let pendingOperator {
      value += operatorCharacter(pendingOperator)
      value += motionCount
    }
    if let pendingPrefix {
      value.append(pendingPrefix)
    }
    return value
  }

  public func reset() {
    leadingCount = ""
    motionCount = ""
    pendingOperator = nil
    pendingPrefix = nil
  }

  public func feed(_ key: VimKey, mode: VimMode) -> VimParseResult {
    switch mode {
    case .insert:
      return parseInsert(key)
    case .normal:
      return parseNormal(key)
    case .visualCharacter, .visualLine, .visualBlock:
      return parseVisual(key, mode: mode)
    case .commandLine:
      return .passThrough
    }
  }

  private func parseInsert(_ key: VimKey) -> VimParseResult {
    if key == .escape || key == .control("[") {
      reset()
      return .command(.escape)
    }
    return .passThrough
  }

  private func parseNormal(_ key: VimKey) -> VimParseResult {
    if key == .escape || key == .control("[") {
      reset()
      return .command(.escape)
    }

    if key == .control("r") {
      let count = effectiveCount()
      reset()
      return .command(.redo(count: count))
    }

    if key == .control("v") {
      reset()
      return .command(.enterVisual(.block))
    }

    guard case .character(let character) = key else {
      reset()
      return .invalid
    }

    if let pendingPrefix {
      return finishPrefix(pendingPrefix, with: character, mode: .normal)
    }

    if let pendingOperator {
      return continueOperator(pendingOperator, with: character)
    }

    if consumeCountDigit(character, into: &leadingCount) {
      return .pending
    }

    switch character {
    case "h":
      return finish(.move(.left, count: effectiveCount()))
    case "j":
      return finish(.move(.down, count: effectiveCount()))
    case "k":
      return finish(.move(.up, count: effectiveCount()))
    case "l":
      return finish(.move(.right, count: effectiveCount()))
    case "0":
      return finish(.move(.lineStart, count: 1))
    case "$":
      return finish(.move(.lineEnd, count: effectiveCount()))
    case "H":
      return finish(.move(.screenTop, count: effectiveCount()))
    case "M":
      return finish(.move(.screenMiddle, count: effectiveCount()))
    case "L":
      return finish(.move(.screenBottom, count: effectiveCount()))
    case "G":
      if let count = explicitLeadingCount() {
        return finish(.goToLine(count))
      }
      return finish(.move(.lastLine, count: 1))
    case "g", "[", "]":
      self.pendingPrefix = character
      return .pending
    case "i":
      return finish(.enterInsert(.beforeCursor))
    case "a":
      return finish(.enterInsert(.afterCursor))
    case "I":
      return finish(.enterInsert(.firstNonBlank))
    case "A":
      return finish(.enterInsert(.lineEnd))
    case "o":
      return finish(.enterInsert(.openBelow))
    case "O":
      return finish(.enterInsert(.openAbove))
    case "v":
      return finish(.enterVisual(.character))
    case "V":
      return finish(.enterVisual(.line))
    case "x":
      return finish(.deleteCharacterForward(count: effectiveCount()))
    case "X":
      return finish(.deleteCharacterBackward(count: effectiveCount()))
    case "p":
      return finish(.paste(after: true, count: effectiveCount()))
    case "P":
      return finish(.paste(after: false, count: effectiveCount()))
    case "u":
      return finish(.undo(count: effectiveCount()))
    case ":":
      return finish(.enterCommandLine)
    case "d":
      pendingOperator = .delete
      return .pending
    case "y":
      pendingOperator = .yank
      return .pending
    case "=":
      pendingOperator = .format
      return .pending
    default:
      reset()
      return .invalid
    }
  }

  private func parseVisual(_ key: VimKey, mode: VimMode) -> VimParseResult {
    if key == .escape || key == .control("[") {
      reset()
      return .command(.escape)
    }

    if key == .control("v") {
      return finish(.enterVisual(.block))
    }

    guard case .character(let character) = key else {
      reset()
      return .invalid
    }

    if let pendingPrefix {
      return finishPrefix(pendingPrefix, with: character, mode: mode)
    }

    if consumeCountDigit(character, into: &leadingCount) {
      return .pending
    }

    switch character {
    case "h":
      return finish(.move(.left, count: effectiveCount()))
    case "j":
      return finish(.move(.down, count: effectiveCount()))
    case "k":
      return finish(.move(.up, count: effectiveCount()))
    case "l":
      return finish(.move(.right, count: effectiveCount()))
    case "0":
      return finish(.move(.lineStart, count: 1))
    case "$":
      return finish(.move(.lineEnd, count: effectiveCount()))
    case "H":
      return finish(.move(.screenTop, count: effectiveCount()))
    case "M":
      return finish(.move(.screenMiddle, count: effectiveCount()))
    case "L":
      return finish(.move(.screenBottom, count: effectiveCount()))
    case "G":
      if let count = explicitLeadingCount() {
        return finish(.goToLine(count))
      }
      return finish(.move(.lastLine, count: 1))
    case "g", "[", "]":
      pendingPrefix = character
      return .pending
    case "v":
      return finish(.enterVisual(.character))
    case "V":
      return finish(.enterVisual(.line))
    case "d", "x":
      return finish(.visualOperator(.delete))
    case "y":
      return finish(.visualOperator(.yank))
    case "=":
      return finish(.visualOperator(.format))
    case "p":
      return finish(.visualPaste(after: true, count: effectiveCount()))
    case "P":
      return finish(.visualPaste(after: false, count: effectiveCount()))
    default:
      reset()
      return .invalid
    }
  }

  private func continueOperator(_ op: VimOperator, with character: Character) -> VimParseResult {
    if consumeCountDigit(character, into: &motionCount) {
      return .pending
    }

    if character == operatorCharacter(op).first {
      let count = combinedOperatorCount()
      return finish(.operatorLine(op, count: count))
    }

    switch character {
    case "h":
      return finish(.operatorMotion(op, .left, count: combinedOperatorCount()))
    case "j":
      return finish(.operatorMotion(op, .down, count: combinedOperatorCount()))
    case "k":
      return finish(.operatorMotion(op, .up, count: combinedOperatorCount()))
    case "l":
      return finish(.operatorMotion(op, .right, count: combinedOperatorCount()))
    case "0":
      return finish(.operatorMotion(op, .lineStart, count: combinedOperatorCount()))
    case "$":
      return finish(.operatorMotion(op, .lineEnd, count: combinedOperatorCount()))
    case "G":
      return finish(.operatorMotion(op, .lastLine, count: combinedOperatorCount()))
    case "g", "[", "]":
      pendingPrefix = character
      return .pending
    default:
      reset()
      return .invalid
    }
  }

  private func finishPrefix(
    _ prefix: Character,
    with character: Character,
    mode: VimMode
  ) -> VimParseResult {
    guard character == prefix else {
      reset()
      return .invalid
    }

    let motion: VimMotion
    switch prefix {
    case "g":
      motion = .firstLine
    case "[":
      motion = .sectionBackward
    case "]":
      motion = .sectionForward
    default:
      reset()
      return .invalid
    }

    pendingPrefix = nil

    if let op = pendingOperator {
      return finish(.operatorMotion(op, motion, count: combinedOperatorCount()))
    }

    if motion == .firstLine, let count = explicitLeadingCount() {
      return finish(.goToLine(count))
    }

    return finish(.move(motion, count: effectiveCount()))
  }

  private func consumeCountDigit(_ character: Character, into storage: inout String) -> Bool {
    guard character.isNumber else {
      return false
    }

    if storage.isEmpty && character == "0" {
      return false
    }

    storage.append(character)
    return true
  }

  private func explicitLeadingCount() -> Int? {
    guard !leadingCount.isEmpty else {
      return nil
    }
    return max(1, Int(leadingCount) ?? 1)
  }

  private func effectiveCount() -> Int {
    max(1, Int(leadingCount) ?? 1)
  }

  private func combinedOperatorCount() -> Int {
    let first = max(1, Int(leadingCount) ?? 1)
    let second = max(1, Int(motionCount) ?? 1)
    return first * second
  }

  private func finish(_ command: VimCommand) -> VimParseResult {
    reset()
    return .command(command)
  }

  private func operatorCharacter(_ op: VimOperator) -> String {
    switch op {
    case .delete:
      return "d"
    case .yank:
      return "y"
    case .format:
      return "="
    }
  }
}
