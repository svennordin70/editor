// Markdown Editor 1.5

import AppKit

final class PreferencesWindowController: NSWindowController {
  private let themeControl = NSSegmentedControl(
    labels: ThemeMode.allCases.map(\.displayName),
    trackingMode: .selectOne,
    target: nil,
    action: nil
  )
  private let textColorWell = NSColorWell()
  private let backgroundColorWell = NSColorWell()
  private let fontNameField = NSTextField()
  private let fontSizeField = NSTextField()
  private let fontSizeStepper = NSStepper()
  private let wordWrapButton = NSButton(
    checkboxWithTitle: "Wrap long lines",
    target: nil,
    action: nil
  )
  private let recoveryAutosaveButton = NSButton(
    checkboxWithTitle: "Save recovery copies",
    target: nil,
    action: nil
  )
  private let recoveryIntervalField = NSTextField()
  private let recoveryIntervalStepper = NSStepper()
  private let outlineIndentButton = NSButton(
    checkboxWithTitle: "Indent outline sublevels",
    target: nil,
    action: nil
  )
  private let outlineBlankLineButton = NSButton(
    checkboxWithTitle: "Blank line between outline items",
    target: nil,
    action: nil
  )

  init() {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 520, height: 470),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )

    super.init(window: window)
    window.title = "Settings"
    window.isReleasedWhenClosed = false
    configureContent()
    loadValues()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func showWindow(_ sender: Any?) {
    loadValues()
    super.showWindow(sender)
    window?.center()
    NSApp.activate(ignoringOtherApps: true)
  }

  @objc private func themeChanged(_ sender: NSSegmentedControl) {
    guard let selectedMode = ThemeMode(rawValue: sender.selectedSegment) else {
      return
    }

    ThemeManager.shared.mode = selectedMode
    updateColorWellState()
  }

  @objc private func textColorChanged(_ sender: NSColorWell) {
    ThemeManager.shared.customTextColor = sender.color
  }

  @objc private func backgroundColorChanged(_ sender: NSColorWell) {
    ThemeManager.shared.customBackgroundColor = sender.color
  }

  @objc private func fontNameChanged(_ sender: NSTextField) {
    let value = sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    ThemeManager.shared.fontName = value.isEmpty ? "Fira Code" : value
  }

  @objc private func fontSizeChanged(_ sender: Any?) {
    let value: Double
    if let stepper = sender as? NSStepper {
      value = stepper.doubleValue
      fontSizeField.doubleValue = value
    } else {
      value = fontSizeField.doubleValue
      fontSizeStepper.doubleValue = value
    }

    ThemeManager.shared.fontSize = CGFloat(value)
  }

  @objc private func wordWrapChanged(_ sender: NSButton) {
    ThemeManager.shared.wordWrap = sender.state == .on
  }

  @objc private func recoveryAutosaveChanged(_ sender: NSButton) {
    AppSettings.shared.recoveryAutosaveEnabled = sender.state == .on
    updateRecoveryIntervalState()
  }

  @objc private func outlineIndentChanged(_ sender: NSButton) {
    AppSettings.shared.outlineIndentSublevels = sender.state == .on
  }

  @objc private func outlineBlankLineChanged(_ sender: NSButton) {
    AppSettings.shared.outlineBlankLineBetweenItems = sender.state == .on
  }

  @objc private func recoveryIntervalChanged(_ sender: Any?) {
    let value: Double
    if let stepper = sender as? NSStepper {
      value = stepper.doubleValue
      recoveryIntervalField.doubleValue = value
    } else {
      value = recoveryIntervalField.doubleValue
      recoveryIntervalStepper.doubleValue = value
    }

    AppSettings.shared.recoveryAutosaveIntervalMinutes = value
  }

  private func configureContent() {
    guard let contentView = window?.contentView else {
      return
    }

    themeControl.target = self
    themeControl.action = #selector(themeChanged(_:))
    textColorWell.target = self
    textColorWell.action = #selector(textColorChanged(_:))
    backgroundColorWell.target = self
    backgroundColorWell.action = #selector(backgroundColorChanged(_:))
    fontNameField.target = self
    fontNameField.action = #selector(fontNameChanged(_:))
    fontSizeField.target = self
    fontSizeField.action = #selector(fontSizeChanged(_:))
    wordWrapButton.target = self
    wordWrapButton.action = #selector(wordWrapChanged(_:))
    recoveryAutosaveButton.target = self
    recoveryAutosaveButton.action = #selector(recoveryAutosaveChanged(_:))
    recoveryIntervalField.target = self
    recoveryIntervalField.action = #selector(recoveryIntervalChanged(_:))
    outlineIndentButton.target = self
    outlineIndentButton.action = #selector(outlineIndentChanged(_:))
    outlineBlankLineButton.target = self
    outlineBlankLineButton.action = #selector(outlineBlankLineChanged(_:))

    fontNameField.placeholderString = "Fira Code"
    fontSizeField.alignment = .right
    fontSizeField.formatter = integerFormatter(minimum: 9, maximum: 36)

    fontSizeStepper.minValue = 9
    fontSizeStepper.maxValue = 36
    fontSizeStepper.increment = 1
    fontSizeStepper.target = self
    fontSizeStepper.action = #selector(fontSizeChanged(_:))

    recoveryIntervalField.alignment = .right
    recoveryIntervalField.formatter = integerFormatter(minimum: 1, maximum: 120)
    recoveryIntervalStepper.minValue = 1
    recoveryIntervalStepper.maxValue = 120
    recoveryIntervalStepper.increment = 1
    recoveryIntervalStepper.target = self
    recoveryIntervalStepper.action = #selector(recoveryIntervalChanged(_:))

    let recoveryIntervalStack = horizontalStack([
      recoveryIntervalField,
      recoveryIntervalStepper,
      NSTextField(labelWithString: "minutes"),
    ])

    let form = NSGridView(views: [
      [label("Theme"), themeControl],
      [label("Text color"), textColorWell],
      [label("Background color"), backgroundColorWell],
      [label("Font"), fontNameField],
      [label("Font size"), horizontalStack([fontSizeField, fontSizeStepper])],
      [label("Editing"), wordWrapButton],
      [label("Outline"), outlineIndentButton],
      [label("Outline spacing"), outlineBlankLineButton],
      [label("Recovery"), recoveryAutosaveButton],
      [label("Recovery interval"), recoveryIntervalStack],
    ])

    form.translatesAutoresizingMaskIntoConstraints = false
    form.rowSpacing = 14
    form.columnSpacing = 16
    form.xPlacement = .fill
    form.yPlacement = .center
    form.column(at: 0).xPlacement = .trailing
    form.column(at: 1).xPlacement = .fill

    let recoveryNote = NSTextField(
      wrappingLabelWithString:
        "Recovery copies are stored separately and never overwrite the original document."
    )
    recoveryNote.textColor = .secondaryLabelColor
    recoveryNote.translatesAutoresizingMaskIntoConstraints = false

    contentView.addSubview(form)
    contentView.addSubview(recoveryNote)

    NSLayoutConstraint.activate([
      form.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 28),
      form.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -28),
      form.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 28),

      recoveryNote.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 150),
      recoveryNote.trailingAnchor.constraint(equalTo: form.trailingAnchor),
      recoveryNote.topAnchor.constraint(equalTo: form.bottomAnchor, constant: 14),
    ])
  }

  private func loadValues() {
    let theme = ThemeManager.shared
    let appSettings = AppSettings.shared
    themeControl.selectedSegment = theme.mode.rawValue
    textColorWell.color = theme.customTextColor
    backgroundColorWell.color = theme.customBackgroundColor
    fontNameField.stringValue = theme.fontName
    fontSizeField.doubleValue = Double(theme.fontSize)
    fontSizeStepper.doubleValue = Double(theme.fontSize)
    wordWrapButton.state = theme.wordWrap ? .on : .off
    recoveryAutosaveButton.state = appSettings.recoveryAutosaveEnabled ? .on : .off
    recoveryIntervalField.doubleValue = appSettings.recoveryAutosaveIntervalMinutes
    recoveryIntervalStepper.doubleValue = appSettings.recoveryAutosaveIntervalMinutes
    outlineIndentButton.state = appSettings.outlineIndentSublevels ? .on : .off
    outlineBlankLineButton.state = appSettings.outlineBlankLineBetweenItems ? .on : .off
    updateColorWellState()
    updateRecoveryIntervalState()
  }

  private func updateColorWellState() {
    let customEnabled = ThemeManager.shared.mode == .custom
    textColorWell.isEnabled = customEnabled
    backgroundColorWell.isEnabled = customEnabled
  }

  private func updateRecoveryIntervalState() {
    let enabled = AppSettings.shared.recoveryAutosaveEnabled
    recoveryIntervalField.isEnabled = enabled
    recoveryIntervalStepper.isEnabled = enabled
  }

  private func label(_ string: String) -> NSTextField {
    let field = NSTextField(labelWithString: string)
    field.alignment = .right
    return field
  }

  private func horizontalStack(_ views: [NSView]) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 6
    return stack
  }

  private func integerFormatter(minimum: Int, maximum: Int) -> NumberFormatter {
    let formatter = NumberFormatter()
    formatter.numberStyle = .none
    formatter.minimum = NSNumber(value: minimum)
    formatter.maximum = NSNumber(value: maximum)
    formatter.allowsFloats = false
    return formatter
  }
}
