// Markdown Editor 1.5

import Testing

@testable import VimCore

@Suite("Vim command parser")
struct VimCommandParserTests {
  @Test("Basic motions and counts")
  func motionsAndCounts() {
    #expect(parse("j") == [.move(.down, count: 1)])
    #expect(parse("5j") == [.move(.down, count: 5)])
    #expect(parse("10l") == [.move(.right, count: 10)])
    #expect(parse("0") == [.move(.lineStart, count: 1)])
    #expect(parse("$") == [.move(.lineEnd, count: 1)])
  }

  @Test("Line destinations")
  func lineDestinations() {
    #expect(parse("gg") == [.move(.firstLine, count: 1)])
    #expect(parse("3gg") == [.goToLine(3)])
    #expect(parse("G") == [.move(.lastLine, count: 1)])
    #expect(parse("27G") == [.goToLine(27)])
  }

  @Test("Line operators and repeated counts")
  func lineOperators() {
    #expect(parse("dd") == [.operatorLine(.delete, count: 1)])
    #expect(parse("3dd") == [.operatorLine(.delete, count: 3)])
    #expect(parse("yy") == [.operatorLine(.yank, count: 1)])
    #expect(parse("2yy") == [.operatorLine(.yank, count: 2)])
    #expect(parse("==") == [.operatorLine(.format, count: 1)])
  }

  @Test("Operator motions")
  func operatorMotions() {
    #expect(parse("d$") == [.operatorMotion(.delete, .lineEnd, count: 1)])
    #expect(parse("dG") == [.operatorMotion(.delete, .lastLine, count: 1)])
    #expect(parse("y$") == [.operatorMotion(.yank, .lineEnd, count: 1)])
    #expect(parse("yG") == [.operatorMotion(.yank, .lastLine, count: 1)])
    #expect(parse("=G") == [.operatorMotion(.format, .lastLine, count: 1)])
    #expect(parse("2d3j") == [.operatorMotion(.delete, .down, count: 6)])
  }

  @Test("Insert commands")
  func insertCommands() {
    #expect(parse("i") == [.enterInsert(.beforeCursor)])
    #expect(parse("a") == [.enterInsert(.afterCursor)])
    #expect(parse("I") == [.enterInsert(.firstNonBlank)])
    #expect(parse("A") == [.enterInsert(.lineEnd)])
    #expect(parse("o") == [.enterInsert(.openBelow)])
    #expect(parse("O") == [.enterInsert(.openAbove)])
  }

  @Test("Delete, paste, undo, command line")
  func editCommands() {
    #expect(parse("3x") == [.deleteCharacterForward(count: 3)])
    #expect(parse("2X") == [.deleteCharacterBackward(count: 2)])
    #expect(parse("4p") == [.paste(after: true, count: 4)])
    #expect(parse("P") == [.paste(after: false, count: 1)])
    #expect(parse("u") == [.undo(count: 1)])
    #expect(parse(":") == [.enterCommandLine])
  }

  @Test("Section motions")
  func sectionMotions() {
    #expect(parse("[[") == [.move(.sectionBackward, count: 1)])
    #expect(parse("]]") == [.move(.sectionForward, count: 1)])
    #expect(parse("3[[") == [.move(.sectionBackward, count: 3)])
  }

  @Test("Visual commands")
  func visualCommands() {
    let parser = VimCommandParser()
    #expect(parser.feed(.character("v"), mode: .normal) == .command(.enterVisual(.character)))
    #expect(parser.feed(.character("V"), mode: .normal) == .command(.enterVisual(.line)))
    #expect(parser.feed(.control("v"), mode: .visualCharacter) == .command(.enterVisual(.block)))
    #expect(parser.feed(.character("d"), mode: .visualBlock) == .command(.visualOperator(.delete)))
    #expect(parser.feed(.character("y"), mode: .visualLine) == .command(.visualOperator(.yank)))
  }

  @Test("Insert mode passes through except escape")
  func insertMode() {
    let parser = VimCommandParser()
    #expect(parser.feed(.character("a"), mode: .insert) == .passThrough)
    #expect(parser.feed(.escape, mode: .insert) == .command(.escape))
  }

  @Test("Control R redo")
  func redo() {
    let parser = VimCommandParser()
    #expect(parser.feed(.control("r"), mode: .normal) == .command(.redo(count: 1)))
  }

  @Test("Control V enters block visual mode from Normal")
  func controlVBlockVisual() {
    let parser = VimCommandParser()
    #expect(parser.feed(.control("v"), mode: .normal) == .command(.enterVisual(.block)))
  }

  @Test("gg equals G produces move then format to end")
  func wholeFileFormatSequence() {
    #expect(
      parse("gg=G") == [
        .move(.firstLine, count: 1),
        .operatorMotion(.format, .lastLine, count: 1),
      ]
    )
  }

  private func parse(_ keys: String) -> [VimCommand] {
    let parser = VimCommandParser()
    var commands: [VimCommand] = []
    for character in keys {
      let result = parser.feed(.character(character), mode: .normal)
      if case .command(let command) = result {
        commands.append(command)
      }
    }
    return commands
  }
}
