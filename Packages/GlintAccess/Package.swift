// swift-tools-version: 6.0
import PackageDescription

// GlintAccess depends on GlintCore and nothing else in this repository
// (ARCHITECTURE §2.1).
let package = Package(
    name: "GlintAccess",
    platforms: [.macOS(.v14)],
    products: [.library(name: "GlintAccess", targets: ["GlintAccess"])],
    dependencies: [.package(path: "../GlintCore")],
    targets: [
        .target(
            name: "GlintAccess",
            dependencies: [.product(name: "GlintCore", package: "GlintCore")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "GlintAccessTests",
            dependencies: ["GlintAccess"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
