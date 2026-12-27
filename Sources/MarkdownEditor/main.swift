// Vidar Editor

import AppKit

@objc(VidarApplication)
final class VidarApplication: NSApplication {
  override func terminate(_ sender: Any?) {
    RecoveryManager.shared.beginTermination()
    super.terminate(sender)
  }
}

// Vidar Editor owns document/session restoration through RecoveryManager.
// Disable AppKit Resume for this app so the same documents are not restored twice.
UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")

// The first NSDocumentController created becomes AppKit's shared controller.
// Create it before NSApplication.shared so Finder open events, File > New,
// File > Open, recent documents, and document tracking use this subclass.
let documentController = MarkdownDocumentController()
let application = VidarApplication.shared
let applicationDelegate = AppDelegate(documentController: documentController)

application.setActivationPolicy(.regular)
application.delegate = applicationDelegate
application.run()
