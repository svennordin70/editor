// Markdown Editor 1.5

import AppKit

final class EditorTextView: NSTextView {
  var vimKeyHandler: ((NSEvent) -> Bool)?

  override func keyDown(with event: NSEvent) {
    if vimKeyHandler?(event) == true {
      return
    }
    super.keyDown(with: event)
  }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    droppedDocumentURLs(from: sender).isEmpty ? super.draggingEntered(sender) : .copy
  }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let urls = droppedDocumentURLs(from: sender)
    guard !urls.isEmpty else {
      return super.performDragOperation(sender)
    }

    let target = (window?.windowController as? EditorWindowController)?.markdownDocument?.workspace
    (NSApp.delegate as? AppDelegate)?.openDocumentURLs(urls, in: target)
    return true
  }

  override func mouseDown(with event: NSEvent) {
    if event.modifierFlags.contains(.command), let url = link(at: event) {
      NSWorkspace.shared.open(url)
      return
    }

    super.mouseDown(with: event)
  }

  @objc func insertMarkdownLink(_ sender: Any?) {
    let selection = selectedRange()
    let source = string as NSString
    let selectedText = selection.length > 0 ? source.substring(with: selection) : ""

    let alert = NSAlert()
    alert.messageText = "Insert Markdown Link"
    alert.informativeText =
      selectedText.isEmpty
      ? "Enter the link text and destination URL."
      : "Enter the destination URL for the selected text."
    alert.addButton(withTitle: "Insert")
    alert.addButton(withTitle: "Cancel")

    let accessoryView = NSView(
      frame: NSRect(x: 0, y: 0, width: 390, height: selectedText.isEmpty ? 72 : 34))
    let titleField = NSTextField(string: selectedText)
    let urlField = NSTextField(string: "https://")

    titleField.placeholderString = "Link text"
    urlField.placeholderString = "https://example.com"

    if selectedText.isEmpty {
      titleField.frame = NSRect(x: 0, y: 40, width: 390, height: 24)
      urlField.frame = NSRect(x: 0, y: 4, width: 390, height: 24)
      accessoryView.addSubview(titleField)
    } else {
      urlField.frame = NSRect(x: 0, y: 4, width: 390, height: 24)
    }

    accessoryView.addSubview(urlField)
    alert.accessoryView = accessoryView
    alert.window.initialFirstResponder = selectedText.isEmpty ? titleField : urlField

    guard alert.runModal() == .alertFirstButtonReturn else {
      return
    }

    let title =
      selectedText.isEmpty
      ? titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) : selectedText
    var destination = urlField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

    guard !title.isEmpty, !destination.isEmpty else {
      NSSound.beep()
      return
    }

    if !destination.contains("://") {
      destination = "https://\(destination)"
    }

    let markdown = "[\(title)](\(destination))"
    insertText(markdown, replacementRange: selection)
  }

  private func droppedDocumentURLs(from sender: NSDraggingInfo) -> [URL] {
    let options: [NSPasteboard.ReadingOptionKey: Any] = [
      .urlReadingFileURLsOnly: true
    ]

    let objects =
      sender.draggingPasteboard.readObjects(
        forClasses: [NSURL.self],
        options: options
      ) as? [NSURL] ?? []

    return
      objects
      .map { $0 as URL }
      .filter { AppConstants.isSupportedDocumentURL($0) || AppConstants.isProjectDirectory($0) }
  }

  private func link(at event: NSEvent) -> URL? {
    guard let layoutManager,
      let textContainer,
      let textStorage,
      textStorage.length > 0
    else {
      return nil
    }

    var point = convert(event.locationInWindow, from: nil)
    point.x -= textContainerOrigin.x
    point.y -= textContainerOrigin.y

    let glyphIndex = layoutManager.glyphIndex(
      for: point,
      in: textContainer,
      fractionOfDistanceThroughGlyph: nil
    )

    guard glyphIndex < layoutManager.numberOfGlyphs else {
      return nil
    }

    let glyphBounds = layoutManager.boundingRect(
      forGlyphRange: NSRange(location: glyphIndex, length: 1),
      in: textContainer
    )
    guard glyphBounds.insetBy(dx: -2, dy: -2).contains(point) else {
      return nil
    }

    let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
    guard characterIndex < textStorage.length else {
      return nil
    }

    let value = textStorage.attribute(.link, at: characterIndex, effectiveRange: nil)
    if let url = value as? URL {
      return url
    }

    if let string = value as? String {
      return URL(string: string)
    }

    return nil
  }
}
