// swift-tools-version: 6.0
import PackageDescription

// GlintUI depends on GlintCore and nothing else in this repository
// (ARCHITECTURE §2.1). In particular it must not import GlintEngines or
// GlintAccess: it never consumes an engine stream and never reaches for AX or
// the pasteboard. `GlintUIDemo` is a local executable that shows every state of
// DESIGN §4.2 without the app target; it ships with nothing.
let package = Package(
    name: "GlintUI",
    platforms: [.macOS(.v14)],
    products: [.library(name: "GlintUI", targets: ["GlintUI"])],
    dependencies: [.package(path: "../GlintCore")],
    targets: [
        .target(
            name: "GlintUI",
            dependencies: [.product(name: "GlintCore", package: "GlintCore")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "GlintUIDemo",
            dependencies: ["GlintUI"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "GlintUITests",
            dependencies: ["GlintUI"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
