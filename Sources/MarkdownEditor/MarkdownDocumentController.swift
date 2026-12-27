// Markdown Editor 1.5

import AppKit

final class MarkdownDocumentController: NSDocumentController {
  override var documentClassNames: [String] {
    [NSStringFromClass(MarkdownDocument.self)]
  }

  override var defaultType: String? {
    AppConstants.documentType
  }

  override func documentClass(forType typeName: String) -> AnyClass? {
    MarkdownDocument.self
  }

  override func typeForContents(of url: URL) throws -> String {
    guard AppConstants.isSupportedDocumentURL(url) else {
      let suffix = url.pathExtension.isEmpty ? url.lastPathComponent : ".\(url.pathExtension)"
      throw NSError(
        domain: NSCocoaErrorDomain,
        code: NSFileReadUnknownError,
        userInfo: [NSLocalizedDescriptionKey: "Unsupported or non-text file type: \(suffix)"]
      )
    }

    return AppConstants.documentType
  }
}
