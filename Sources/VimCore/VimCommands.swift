// Markdown Editor 1.5

import Foundation

public enum VimMode: String, Equatable, Sendable {
  case normal
  case insert
  case visualCharacter
  case visualLine
  case visualBlock
  case commandLine

  public var statusText: String {
    switch self {
    case .normal:
      return "VIM NORMAL"
    case .insert:
      return "VIM INSERT"
    case .visualCharacter:
      return "VIM VISUAL"
    case .visualLine:
      return "VIM V-LINE"
    case .visualBlock:
      return "VIM V-BLOCK"
    case .commandLine:
      return "VIM COMMAND"
    }
  }
}

public enum VimVisualKind: Equatable, Sendable {
  case character
  case line
  case block
}

public enum VimInsertPosition: Equatable, Sendable {
  case beforeCursor
  case afterCursor
  case firstNonBlank
  case lineEnd
  case openBelow
  case openAbove
}

public enum VimOperator: Equatable, Sendable {
  case delete
  case yank
  case format
}

public enum VimMotion: Equatable, Sendable {
  case left
  case down
  case up
  case right
  case lineStart
  case lineEnd
  case firstNonBlank
  case firstLine
  case lastLine
  case screenTop
  case screenMiddle
  case screenBottom
  case sectionBackward
  case sectionForward
}

public enum VimCommand: Equatable, Sendable {
  case move(VimMotion, count: Int)
  case goToLine(Int)
  case enterInsert(VimInsertPosition)
  case enterVisual(VimVisualKind)
  case escape
  case deleteCharacterForward(count: Int)
  case deleteCharacterBackward(count: Int)
  case operatorLine(VimOperator, count: Int)
  case operatorMotion(VimOperator, VimMotion, count: Int)
  case visualOperator(VimOperator)
  case paste(after: Bool, count: Int)
  case visualPaste(after: Bool, count: Int)
  case undo(count: Int)
  case redo(count: Int)
  case enterCommandLine
}

public enum VimKey: Equatable, Sendable {
  case character(Character)
  case escape
  case control(Character)
}

public enum VimParseResult: Equatable, Sendable {
  case command(VimCommand)
  case pending
  case passThrough
  case invalid
}
