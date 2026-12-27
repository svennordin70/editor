import AppKit
import Testing

@testable import VidarEditor

@Suite("Application startup")
struct StartupTests {
  @MainActor
  @Test("The app bundle names the correct principal class, executable and version")
  func bundleMetadata() throws {
    let project = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()  // SidebarTests
      .deletingLastPathComponent()  // Tests
      .deletingLastPathComponent()  // package root
    let data = try Data(contentsOf: project.appendingPathComponent("Resources/Info.plist"))
    let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
    let info = try #require(plist as? [String: Any])
    let principal = try #require(info["NSPrincipalClass"] as? String)
    let executable = try #require(info["CFBundleExecutable"] as? String)
    let version = try #require(info["CFBundleShortVersionString"] as? String)
    #expect(principal == NSStringFromClass(VidarApplication.self))
    #expect(executable == "VidarEditor")
    #expect(version == AppConstants.version)
  }
}
