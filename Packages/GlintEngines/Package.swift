// swift-tools-version: 6.0
import PackageDescription

// GlintEngines depends on GlintCore and nothing else in this repository
// (ARCHITECTURE §2.1).
let package = Package(
    name: "GlintEngines",
    platforms: [.macOS(.v14)],
    products: [.library(name: "GlintEngines", targets: ["GlintEngines"])],
    dependencies: [.package(path: "../GlintCore")],
    targets: [
        .target(
            name: "GlintEngines",
            dependencies: [.product(name: "GlintCore", package: "GlintCore")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "GlintEnginesTests",
            // GlintCore is named explicitly, not only inherited through
            // GlintEngines, because the tests build a `FollowUp` — whose
            // initialiser is internal to GlintCore on purpose, so that only
            // PromptBuilder can produce one (ARCHITECTURE §3.1). A test
            // reaches it with `@testable import GlintCore`; product code
            // cannot, which is the point.
            dependencies: [
                "GlintEngines",
                .product(name: "GlintCore", package: "GlintCore"),
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
