// swift-tools-version: 5.9
// Markdown Editor 1.5

import PackageDescription

var products: [Product] = [
  .library(name: "MarkdownCore", targets: ["MarkdownCore"]),
  .library(name: "VimCore", targets: ["VimCore"]),
  .library(name: "OutlineCore", targets: ["OutlineCore"]),
]

var targets: [Target] = [
  .target(
    name: "MarkdownCore",
    path: "Sources/MarkdownCore"
  ),
  .target(
    name: "VimCore",
    path: "Sources/VimCore"
  ),
  .target(
    name: "OutlineCore",
    path: "Sources/OutlineCore"
  ),
  .testTarget(
    name: "MarkdownEditorTests",
    dependencies: ["MarkdownCore"],
    path: "Tests/MarkdownEditorTests"
  ),
  .testTarget(
    name: "VimCoreTests",
    dependencies: ["VimCore"],
    path: "Tests/VimCoreTests"
  ),
  .testTarget(
    name: "OutlineCoreTests",
    dependencies: ["OutlineCore"],
    path: "Tests/OutlineCoreTests"
  ),
]

#if os(macOS)
  products.append(
    .executable(name: "MarkdownEditor", targets: ["MarkdownEditor"])
  )

  targets.insert(
    .executableTarget(
      name: "MarkdownEditor",
      dependencies: ["MarkdownCore", "VimCore", "OutlineCore"],
      path: "Sources/MarkdownEditor"
    ),
    at: 2
  )
  targets.append(
    .testTarget(name: "SidebarTests", dependencies: ["MarkdownEditor"])
  )
#endif

let package = Package(
  name: "MarkdownEditor",
  platforms: [
    .macOS(.v13)
  ],
  products: products,
  targets: targets
)
