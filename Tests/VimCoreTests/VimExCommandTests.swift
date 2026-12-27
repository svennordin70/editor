// Markdown Editor 1.5

import Testing

@testable import VimCore

@Suite("Vim Ex commands")
struct VimExCommandTests {
  @Test("Supported commands")
  func supportedCommands() {
    #expect(VimExCommand.parse("w") == .write)
    #expect(VimExCommand.parse(" q ") == .quit)
    #expect(VimExCommand.parse("q!") == .forceQuit)
    #expect(VimExCommand.parse("wq") == .writeQuit)
  }

  @Test("Unsupported commands are rejected")
  func unsupportedCommands() {
    #expect(VimExCommand.parse("qa") == nil)
    #expect(VimExCommand.parse("write") == nil)
    #expect(VimExCommand.parse("") == nil)
  }
}
