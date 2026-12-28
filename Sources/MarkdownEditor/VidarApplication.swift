// Vidar Editor

import AppKit

@objc(VidarApplication)
final class VidarApplication: NSApplication {
  override func terminate(_ sender: Any?) {
    if ProjectFileActions.shared.deferQuitIfBusy() { return }
    RecoveryManager.shared.beginTermination()
    super.terminate(sender)
  }
}

// Keep all startup calls under the same isolation as AppDelegate, including
// with Swift 5 language mode. AppKit keeps a weak reference to its delegate.
@main
enum VidarEntryPoint {
  @MainActor
  static func main() {
    // RecoveryManager owns restoration. Disable a second restore by AppKit.
    UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")

    // The first document controller created becomes AppKit's shared controller.
    let documentController = MarkdownDocumentController()
    let application = VidarApplication.shared
    let delegate = AppDelegate(documentController: documentController)

    application.setActivationPolicy(.regular)
    application.delegate = delegate
    withExtendedLifetime(delegate) {
      application.run()
    }
  }
}
