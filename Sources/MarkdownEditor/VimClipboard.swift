// Markdown Editor 1.5

import AppKit

enum VimRegisterKind {
  case character
  case line
  case block
}

struct VimRegister {
  let kind: VimRegisterKind
  let text: String
  let blockRows: [String]

  static func character(_ text: String) -> VimRegister {
    VimRegister(kind: .character, text: text, blockRows: [])
  }

  static func line(_ text: String) -> VimRegister {
    VimRegister(kind: .line, text: text, blockRows: [])
  }

  static func block(_ rows: [String]) -> VimRegister {
    VimRegister(kind: .block, text: rows.joined(separator: "\n"), blockRows: rows)
  }
}

final class VimClipboard {
  private var internalRegister: VimRegister?
  private var pasteboardChangeCount = -1

  func write(_ register: VimRegister) {
    internalRegister = register
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(register.text, forType: .string)
    pasteboardChangeCount = pasteboard.changeCount
  }

  func currentRegister() -> VimRegister? {
    let pasteboard = NSPasteboard.general
    guard let text = pasteboard.string(forType: .string) else {
      return internalRegister
    }

    if pasteboard.changeCount == pasteboardChangeCount, let internalRegister {
      return internalRegister
    }

    return .character(text)
  }
}
