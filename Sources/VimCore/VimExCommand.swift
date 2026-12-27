// Markdown Editor 1.5

import Foundation

public enum VimExCommand: Equatable, Sendable {
  case write
  case quit
  case forceQuit
  case writeQuit

  public static func parse(_ input: String) -> VimExCommand? {
    let command = input.trimmingCharacters(in: .whitespacesAndNewlines)
    switch command {
    case "w":
      return .write
    case "q":
      return .quit
    case "q!":
      return .forceQuit
    case "wq":
      return .writeQuit
    default:
      return nil
    }
  }
}
