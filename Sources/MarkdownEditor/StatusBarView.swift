// Vidar Editor

import AppKit

struct EditorStatistics {
  let wordCount: Int
  let characterCount: Int
  let lineCount: Int
  let line: Int
  let column: Int
  let selectedWordCount: Int
  let selectedCharacterCount: Int
  let byteCount: Int
  let isModified: Bool
}

final class StatusBarView: NSView {
  private let stackView = NSStackView()
  private let commandStackView = NSStackView()
  private let vimModeLabel = NSTextField(labelWithString: "")
  private let windowNameLabel = NSTextField(labelWithString: "")
  private let wordsLabel = NSTextField(labelWithString: "0 words")
  private let charactersLabel = NSTextField(labelWithString: "0 characters")
  private let stateLabel = NSTextField(labelWithString: "Saved")
  private let linesLabel = NSTextField(labelWithString: "1 line")
  private let locationLabel = NSTextField(labelWithString: "Ln 1, Col 1")
  private let selectionLabel = NSTextField(labelWithString: "Selection 0 words, 0 characters")
  private let sizeLabel = NSTextField(labelWithString: "0 bytes")
  private let encodingLabel = NSTextField(labelWithString: "UTF-8")
  private let commandPromptLabel = NSTextField(labelWithString: ":")
  private lazy var vimSeparator = separator()

  let vimCommandTextField = NSTextField()

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    configureView()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    configureView()
  }

  func setWindowName(_ name: String?) {
    windowNameLabel.stringValue = name ?? ""
    windowNameLabel.toolTip = name
    windowNameLabel.isHidden = name == nil
  }

  func updateModifiedState(_ isModified: Bool) {
    let state = isModified ? "Modified" : "Saved"
    if stateLabel.stringValue != state {
      stateLabel.stringValue = state
    }
  }

  func update(with statistics: EditorStatistics) {
    wordsLabel.stringValue =
      "\(statistics.wordCount) \(statistics.wordCount == 1 ? "word" : "words")"
    charactersLabel.stringValue = "\(statistics.characterCount) characters"
    updateModifiedState(statistics.isModified)
    linesLabel.stringValue =
      "\(statistics.lineCount) \(statistics.lineCount == 1 ? "line" : "lines")"
    locationLabel.stringValue = "Ln \(statistics.line), Col \(statistics.column)"
    selectionLabel.stringValue =
      "Selection \(statistics.selectedWordCount) words, \(statistics.selectedCharacterCount) characters"
    sizeLabel.stringValue = ByteCountFormatter.string(
      fromByteCount: Int64(statistics.byteCount), countStyle: .file)
    encodingLabel.stringValue = "UTF-8"
  }

  func setVimMode(_ text: String?) {
    if let text, !text.isEmpty {
      vimModeLabel.stringValue = text
      vimModeLabel.isHidden = false
      vimSeparator.isHidden = false
    } else {
      vimModeLabel.stringValue = ""
      vimModeLabel.isHidden = true
      vimSeparator.isHidden = true
    }
  }

  func showVimCommandLine(delegate: NSTextFieldDelegate) {
    vimCommandTextField.delegate = delegate
    vimCommandTextField.stringValue = ""
    stackView.isHidden = true
    commandStackView.isHidden = false
  }

  func hideVimCommandLine() {
    commandStackView.isHidden = true
    stackView.isHidden = false
    vimCommandTextField.stringValue = ""
    vimCommandTextField.delegate = nil
  }

  private func configureView() {
    translatesAutoresizingMaskIntoConstraints = false
    wantsLayer = true

    configureStatisticsStack()
    configureCommandStack()

    addSubview(stackView)
    addSubview(commandStackView)

    NSLayoutConstraint.activate([
      heightAnchor.constraint(greaterThanOrEqualToConstant: 25),

      stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
      stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
      stackView.topAnchor.constraint(equalTo: topAnchor),
      stackView.bottomAnchor.constraint(equalTo: bottomAnchor),

      commandStackView.leadingAnchor.constraint(equalTo: leadingAnchor),
      commandStackView.trailingAnchor.constraint(equalTo: trailingAnchor),
      commandStackView.topAnchor.constraint(equalTo: topAnchor),
      commandStackView.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  private func configureStatisticsStack() {
    stackView.orientation = .horizontal
    stackView.alignment = .centerY
    stackView.spacing = 8
    stackView.edgeInsets = NSEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
    stackView.translatesAutoresizingMaskIntoConstraints = false

    windowNameLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
    windowNameLabel.textColor = .controlAccentColor
    windowNameLabel.lineBreakMode = .byTruncatingMiddle
    windowNameLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 150).isActive = true
    windowNameLabel.isHidden = true
    stackView.addArrangedSubview(windowNameLabel)

    let labels = [
      wordsLabel,
      charactersLabel,
      stateLabel,
      linesLabel,
      locationLabel,
      selectionLabel,
      sizeLabel,
      encodingLabel,
    ]

    for (index, label) in labels.enumerated() {
      label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
      label.textColor = .secondaryLabelColor
      label.lineBreakMode = .byTruncatingTail
      label.setContentCompressionResistancePriority(
        index == 5 ? .defaultLow : .defaultHigh, for: .horizontal)

      if index > 0 {
        stackView.addArrangedSubview(separator())
      }
      stackView.addArrangedSubview(label)
    }

    vimModeLabel.font = NSFont.monospacedSystemFont(
      ofSize: NSFont.smallSystemFontSize,
      weight: .semibold
    )
    vimModeLabel.textColor = .controlAccentColor
    vimModeLabel.isHidden = true
    vimModeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
    vimSeparator.isHidden = true
    stackView.addArrangedSubview(vimSeparator)
    stackView.addArrangedSubview(vimModeLabel)
  }

  private func configureCommandStack() {
    commandStackView.orientation = .horizontal
    commandStackView.alignment = .centerY
    commandStackView.spacing = 2
    commandStackView.edgeInsets = NSEdgeInsets(top: 2, left: 8, bottom: 2, right: 8)
    commandStackView.translatesAutoresizingMaskIntoConstraints = false
    commandStackView.isHidden = true

    commandPromptLabel.font = NSFont.monospacedSystemFont(
      ofSize: NSFont.smallSystemFontSize,
      weight: .semibold
    )
    commandPromptLabel.textColor = .controlAccentColor

    vimCommandTextField.isBordered = false
    vimCommandTextField.drawsBackground = false
    vimCommandTextField.focusRingType = .none
    vimCommandTextField.font = NSFont.monospacedSystemFont(
      ofSize: NSFont.smallSystemFontSize,
      weight: .regular
    )
    vimCommandTextField.placeholderString = "w, q, wq, q!"
    vimCommandTextField.translatesAutoresizingMaskIntoConstraints = false

    commandStackView.addArrangedSubview(commandPromptLabel)
    commandStackView.addArrangedSubview(vimCommandTextField)
  }

  private func separator() -> NSView {
    let view = NSView()
    view.translatesAutoresizingMaskIntoConstraints = false
    view.wantsLayer = true
    view.layer?.backgroundColor = NSColor.separatorColor.cgColor
    NSLayoutConstraint.activate([
      view.widthAnchor.constraint(equalToConstant: 1),
      view.heightAnchor.constraint(equalToConstant: 13),
    ])
    return view
  }
}
