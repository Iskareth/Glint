//  SparkWindowGrepTests.swift — the spark window's rules that a value test
//  cannot reach, held by reading `SparkWindow.swift` (M6b, lane B).
//
//  **The plate's outline is stated once** (K2, DESIGN §6.2, decision 134):
//  `SparkIcon.plateShape(side:)` is the plate's squircle and, at the hit
//  area's 30 pt, SwiftUI's hit shape. `SparkIconTests.theHitShapeIsThePlateShape`
//  compares the shapes the window draws and hit-tests with it; this file holds
//  the other half — that the window states no outline of its own, so a shape
//  added beside those two cannot drift from them unseen. The one restatement
//  allowed is `SparkHit`'s, whose circular-corner arithmetic runs on every
//  mouse event and is the window's own clickable area (`SparkWindow.swift`).
//
//  Read from the source, comment lines skipped (`codeLines`).

import Foundation
import Testing

/// `Packages/GlintUI/Tests/GlintUITests/SparkWindowGrepTests.swift` → the
/// repository root.
private let checkout = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

private let sparkWindowPath = "Packages/GlintUI/Sources/GlintUI/Windows/SparkWindow.swift"

private func lines(of path: String) throws -> [String] {
    let source = try String(contentsOf: checkout.appendingPathComponent(path), encoding: .utf8)
    let lines = codeLines(of: source)
    #expect(lines.count > 100, "\(path) was not read: \(lines.count) code lines")
    return lines
}

/// The indices of the block that opens on the first line containing
/// `opening` — a type's declaration, which `functionBody` cannot find by
/// `func` — from that line to its closing brace.
private func blockIndices(opening: String, in lines: [String]) -> Range<Int> {
    guard let start = lines.firstIndex(where: { $0.contains(opening) }) else { return 0 ..< 0 }
    let renamed = ["func block() {"] + lines[(start + 1)...]
    return start ..< start + functionBody("block", in: renamed).count
}

/// K2: the window draws and hit-tests the plate through `plateShape`, and
/// restates its corner only in `SparkHit`.
@Test func theSparkWindowStatesNoOutlineOfItsOwn() throws {
    let source = try lines(of: sparkWindowPath)
    for line in source where line.contains("SparkBadge") {
        Issue.record("SparkWindow.swift still reaches the plate through the retired shim: \(line)")
    }
    for line in source where line.contains("RoundedRectangle(") {
        Issue.record("SparkWindow.swift builds a rounded rectangle of its own: \(line)")
    }
    // By index, not by text: `SparkHit`'s `let radius = side * …` line is
    // word for word what a restated plate would write.
    let hit = blockIndices(opening: "enum SparkHit", in: source)
    #expect(hit.count > 5, "SparkHit was not found: \(hit)")
    #expect(source[hit].contains { $0.contains("SparkIcon.cornerFraction") },
            "SparkHit no longer reads the plate's corner — the clickable area may have left the drawn one")
    for index in source.indices where !hit.contains(index) && source[index].contains("cornerFraction") {
        Issue.record("SparkWindow.swift restates the plate's corner outside SparkHit: \(source[index])")
    }
    #expect(source.contains { $0.contains("SparkIcon.plateShape(") },
            "SparkWindow.swift no longer draws the plate from SparkIcon.plateShape")
}

/// DESIGN §7.1 says the spark rests at 0.65 and rises to 1.0 on hover; the
/// spark the owner approved on 2026-10-04 appears at full opacity and hovers
/// by scale alone, and §7.1 records that difference, pending his choice
/// (OWNER-CHECKS 234). This holds the record true: if the spark starts
/// drawing either opacity, the note in DESIGN §7.1 and the owner check are
/// stale and this fails first.
@Test func theShippedSparkRestsAtFullOpacity() throws {
    let source = try lines(of: sparkWindowPath)
    let view = blockIndices(opening: "struct SparkView: View", in: source)
    #expect(view.count > 10, "SparkView was not found: \(view)")
    #expect(source[view].contains { $0.contains(".opacity(appeared ? 1 : 0)") },
            "the spark's glyph no longer appears at full opacity — update DESIGN §7.1 and OWNER-CHECKS 234")

    let directory = checkout.appendingPathComponent("Packages/GlintUI/Sources")
    let walker = try #require(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil))
    for case let url as URL in walker where url.pathExtension == "swift" {
        for line in codeLines(of: try String(contentsOf: url, encoding: .utf8))
            where (line.contains("sparkRestingOpacity") || line.contains("sparkHoverOpacity"))
            && !line.contains("public static let") {
            Issue.record("\(url.lastPathComponent) draws a §7.1 spark opacity — update DESIGN §7.1: \(line)")
        }
    }
}

/// **The plate under the white mark is dark in every appearance** (M10a,
/// DESIGN decision 344): `SparkGlassPlate` lays `SparkPlateTint` over its
/// material and draws it as its opaque substitute, and never the window
/// background, which is light in the light appearance.
/// `SparkIconTests.theWhiteMarkClearsTheFloorOnThePlateAsDrawn` measures the
/// tint; this holds the window to drawing it, both ways.
@Test func theSparkPlateDrawsItsDarkTint() throws {
    let source = try lines(of: sparkWindowPath)
    let plate = blockIndices(opening: "struct SparkGlassPlate", in: source)
    #expect(plate.count > 10, "SparkGlassPlate was not found: \(plate)")
    let tints = source[plate].count { $0.contains("SparkPlateTint(side: side, design: design)") }
    #expect(tints == 2, "SparkGlassPlate draws SparkPlateTint \(tints) times — once over the material, once as the opaque plate")
    for line in source[plate] where line.contains("opaqueBackground") {
        Issue.record("SparkGlassPlate draws the light window background under the white mark: \(line)")
    }
    let view = blockIndices(opening: "struct SparkView: View", in: source)
    #expect(source[view].contains { $0.contains("SparkGlyph(size: Tokens.Shape.sparkDiameter * SparkIcon.markFraction)") },
            "the spark's glyph is no longer the plate's white glyph")
}

/// The shim is gone from the product, not only from the window.
@Test func theRetiredBadgeShimIsGone() throws {
    let directory = checkout.appendingPathComponent("Packages/GlintUI/Sources")
    let walker = try #require(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil))
    var read = 0
    for case let url as URL in walker where url.pathExtension == "swift" {
        let source = try String(contentsOf: url, encoding: .utf8)
        read += 1
        for line in codeLines(of: source) where line.contains("enum SparkBadge") {
            Issue.record("\(url.lastPathComponent) still declares the SparkBadge shim: \(line)")
        }
    }
    #expect(read > 100, "the sources were not read: \(read) files")
}
