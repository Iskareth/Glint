// swift-tools-version: 6.0
import PackageDescription

// GlintCore imports no other Glint module and no AppKit UI (ARCHITECTURE §2.1
// rule 1). It deliberately has no external dependencies either: every value
// type that crosses a module boundary lives here, so anything added here is
// added to every module at once.
let package = Package(
    name: "GlintCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "GlintCore", targets: ["GlintCore"])],
    targets: [
        .target(name: "GlintCore", swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(
            name: "GlintCoreTests",
            dependencies: ["GlintCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
