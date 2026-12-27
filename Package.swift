// swift-tools-version: 5.9
// Vidar Editor

import PackageDescription

var products: [Product] = [
  .library(name: "MarkdownCore", targets: ["MarkdownCore"]),
  .library(name: "VimCore", targets: ["VimCore"]),
  .library(name: "OutlineCore", targets: ["OutlineCore"]),
]

var targets: [Target] = [
  .target(name: "WorkspaceCore"),
  .testTarget(name: "WorkspaceCoreTests", dependencies: ["WorkspaceCore"]),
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
    .executable(name: "VidarEditor", targets: ["VidarEditor"])
  )

  targets.insert(
    .executableTarget(
      name: "VidarEditor",
      dependencies: ["MarkdownCore", "VimCore", "OutlineCore", "WorkspaceCore"],
      path: "Sources/MarkdownEditor"
    ),
    at: 2
  )
  targets.append(
    .testTarget(name: "SidebarTests", dependencies: ["VidarEditor", "WorkspaceCore"])
  )
#endif

let package = Package(
  name: "VidarEditor",
  platforms: [
    .macOS(.v13)
  ],
  products: products,
  targets: targets
)
