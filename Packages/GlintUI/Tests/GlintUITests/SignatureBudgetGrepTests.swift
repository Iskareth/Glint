//  SignatureBudgetGrepTests.swift — **no hue anywhere in GlintUI** (M10a,
//  strictly monochrome: owner, 2026-11-16/17; PLAN §4.9; DESIGN decisions
//  300–304), and the companion and the Welcome hero still draw no mark
//  colour (D6, O1).
//
//  Until M10a this held DESIGN §6.3's signature budget: the violet → sky
//  gradient in exactly two places. M10a retired the gradient — the focus ring
//  is luminance, the selection grey, a warning its glyph — so the rule is now
//  that no colour in GlintUI's sources has a hue: no system hue
//  (`.systemOrange`, `controlAccentColor`, `Color.blue`, …) and no literal
//  whose channels differ by more than `greyTolerance`. Since the G3·2b mark
//  landed (lane L) the mark's own files are scanned too: the spark, the
//  capsule's glyph and the menu bar draw it flat and neutral. What is
//  outside the rule is named line by line in `exemptLines`, each with its
//  reason — the app icon's lit light, which keeps the pick's cool greys on
//  purpose until the owner says (OWNER-CHECKS 649), and the backdrops that
//  stand in for other apps' content behind the mark in its gallery and
//  contact sheet — and two demo files whose whole job is such stand-ins
//  (`DemoHarness`'s backdrop, `DemoScreenshot`'s bars), which are what Glint
//  is drawn over, not Glint. Read from the source, comment lines skipped.

import Foundation
import Testing

/// `Packages/GlintUI/Tests/GlintUITests/SignatureBudgetGrepTests.swift` → the
/// repository root.
private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

/// The gradient's entry points, as patterns over a code line.
private let entryPoints: [(name: String, pattern: String)] = [
    ("SparkGlyph(", #"SparkGlyph\("#),
    ("markOnChrome(", #"markOnChrome\("#),
    (".signature", #"\.signature\b"#),
    ("iconPrism", #"iconPrism"#),
    ("AppIconArtwork(", #"AppIconArtwork\("#),
    ("SparkIconGallery(", #"SparkIconGallery\("#),
    ("SparkStandIn(", #"SparkStandIn\("#),
]

/// The companion's files, which may name none.
private let companionPaths = [
    "Packages/GlintUI/Sources/GlintUI/Views/Companion/",
    "Packages/GlintUI/Sources/GlintUI/DesignSystem/Companion/",
    "Packages/GlintUI/Sources/GlintUI/Windows/CompanionWindowChrome.swift",
]

private let heroBadge = "Packages/GlintUI/Sources/GlintUI/DesignSystem/Mark/HeroBadge.swift"

/// Every Swift file under the scanned roots, by its path from the root.
private func swiftFiles() -> [String: String] {
    var files: [String: String] = [:]
    for scanned in ["Packages/GlintUI/Sources", "App"] {
        let directory = root.appendingPathComponent(scanned)
        guard let walker = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { continue }
        for case let url as URL in walker where url.pathExtension == "swift" {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let relative = String(url.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
            files[relative] = text
        }
    }
    return files
}

/// The entry points a file's code lines name.
private func entryPointsNamed(in source: String) -> [String] {
    let lines = codeLines(of: source)
    return entryPoints.compactMap { entry in
        lines.contains { $0.range(of: entry.pattern, options: .regularExpression) != nil } ? entry.name : nil
    }
}

/// A near-neutral grey the companion was designed with counts as a grey:
/// the Obsidian smoke `#0B0B10` and the primary button's `#E4E4EA` differ by
/// 5 and 6 of 255 between their channels — a cast decision D42 recorded as
/// a grey's — and nothing above 8 is a grey.
private let greyTolerance = 8.0 / 255

/// Files outside the rule as a whole: the demo's stand-ins for other apps'
/// content behind the popover, which is all they draw.
private func isExempt(_ path: String) -> Bool {
    path.hasSuffix("Demo/DemoHarness.swift")
        || path.hasSuffix("Demo/DemoScreenshot.swift")
}

/// The lines outside the rule, each exactly, by the file it is in (a path
/// suffix) and the code it holds, with the reason. Every entry must still
/// match a line (`noHueAnywhereInGlintUI`), so one the code no longer needs
/// fails rather than lingering as a hole.
private let exemptLines: [(path: String, code: String, why: String)] = [
    // The app icon's light, `MarkLight`: the pick's far and mid greys,
    // 12/255 and 6/255 bluer than red — a steel cast kept as picked until the
    // owner keeps it or takes the neutral `#828282` / `#DDDDDD` (OWNER-CHECKS
    // 649; DESIGN 346). Only the lit app icon draws them; the spark, the
    // capsule and the menu bar draw the mark flat.
    ("DesignSystem/Mark/GlintMark.swift", "public static let far = (red: 0x80, green: 0x82, blue: 0x8C)",
     "the lit icon's far grey, OWNER-CHECKS 649"),
    ("DesignSystem/Mark/GlintMark.swift", "public static let mid = (red: 0xDC, green: 0xDD, blue: 0xE2)",
     "the lit icon's mid grey, OWNER-CHECKS 649"),
    // DESIGN §11 step 6's backgrounds the mark's gallery is judged over:
    // paper, a colour field and a stand-in photograph — other apps' content,
    // not Glint's.
    ("DesignSystem/SparkIcon.swift", #"case "paper": Color(red: 0.98, green: 0.97, blue: 0.94)"#,
     "the gallery's paper backdrop"),
    ("DesignSystem/SparkIcon.swift", "colors: [Color(red: 0.13, green: 0.35, blue: 0.85),",
     "the gallery's colour backdrop"),
    ("DesignSystem/SparkIcon.swift", "Color(red: 0.55, green: 0.15, blue: 0.55)],",
     "the gallery's colour backdrop"),
    ("DesignSystem/SparkIcon.swift", "with: .color(Color(red: 0.35, green: 0.32, blue: 0.28))",
     "the gallery's stand-in photograph"),
    ("GlintUIDemo/MarkRenders.swift", #"("paper", AnyView(Color(red: 0.98, green: 0.97, blue: 0.94))),"#,
     "the contact sheet's paper ground"),
]

/// The exemption a code line falls under, if any.
private func exemption(for path: String, line: String) -> Int? {
    let code = line.trimmingCharacters(in: .whitespaces)
    return exemptLines.firstIndex { path.hasSuffix($0.path) && code == $0.code }
}

/// The hued colours a line names: a system hue, the accent, or a literal
/// whose channels differ by more than `greyTolerance`.
func huesNamed(in line: String) -> [String] {
    var found: [String] = []
    let system = #"\.system(Red|Orange|Yellow|Green|Mint|Teal|Cyan|Blue|Indigo|Purple|Pink|Brown)\b|controlAccentColor|\baccentColor\b|Color\.(red|orange|yellow|green|mint|teal|cyan|blue|indigo|purple|pink|brown)\b|[(:,\[]\s*\.(red|orange|yellow|green|mint|teal|cyan|blue|indigo|purple|pink|brown)\b"#
    if let range = line.range(of: system, options: .regularExpression) { found.append(String(line[range])) }
    for match in line.matches(of: /hex\(0x([0-9A-Fa-f]{6})/) {
        guard let value = UInt32(match.1, radix: 16) else { continue }
        let channels = [Double((value >> 16) & 0xFF), Double((value >> 8) & 0xFF), Double(value & 0xFF)].map { $0 / 255 }
        if (channels.max() ?? 0) - (channels.min() ?? 0) > greyTolerance { found.append("hex 0x\(match.1)") }
    }
    for match in line.matches(of: /[Rr]ed: ([0-9.x\/ A-Fa-f]+), green: ([0-9.x\/ A-Fa-f]+), blue: ([0-9.x\/ A-Fa-f]+)[,)]/) {
        let channels = [match.1, match.2, match.3].compactMap { channel(String($0)) }
        guard channels.count == 3 else { continue }
        if (channels.max() ?? 0) - (channels.min() ?? 0) > greyTolerance { found.append("rgb \(channels)") }
    }
    return found
}

/// A channel literal: `0.5`, or `0xA4 / 255`.
private func channel(_ text: String) -> Double? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    if let value = Double(trimmed) { return value }
    if let match = trimmed.wholeMatch(of: /0x([0-9A-Fa-f]+)\s*\/\s*255(\.0)?/), let byte = Int(match.1, radix: 16) {
        return Double(byte) / 255
    }
    return nil
}

/// No hue anywhere in GlintUI's sources, the companion's and the mark's
/// included, but for `exemptLines` — each of which must still be used.
/// Mutations: `Palette.focus` back to `controlAccentColor`; `Palette.warning`
/// back to `.systemOrange`; a `Color(red: 0.42, green: 0.30, blue: 0.95)` in a
/// view; the spark's ink given the light's far grey; `MarkLight.far` made
/// neutral without its exemption going (the stale-entry check).
@Test func noHueAnywhereInGlintUI() {
    let files = swiftFiles().filter { $0.key.hasPrefix("Packages/GlintUI/Sources/") }
    #expect(files.count > 150, "GlintUI's sources were not read: \(files.count) files")
    var used = Set<Int>()
    for (path, source) in files where !isExempt(path) {
        for line in codeLines(of: source) {
            let hues = huesNamed(in: line)
            guard !hues.isEmpty else { continue }
            if let index = exemption(for: path, line: line) {
                used.insert(index)
                continue
            }
            #expect(hues.isEmpty, "\(path) draws a hue: \(hues) — \(line.trimmingCharacters(in: .whitespaces))")
        }
    }
    for (index, entry) in exemptLines.enumerated() where !used.contains(index) {
        Issue.record("the exemption for \(entry.why) (\(entry.path)) matches no hued line any more: remove it")
    }
}

/// The violet → sky signature is gone from the tokens: nothing of it is
/// left to draw (lane L's mark is white). Mutation: `signatureGradient`
/// restored.
@Test func theSignatureIsRetired() throws {
    let tokens = try #require(swiftFiles()["Packages/GlintUI/Sources/GlintUI/DesignSystem/Tokens.swift"])
    for retired in ["signatureGradient(", "signatureStops", "dispersionOnChrome(", "chromeDispersionLuminance"] {
        #expect(!codeLines(of: tokens).contains { $0.contains(retired) }, "Tokens still declares \(retired)")
    }
}

/// The scan finds what it is for, and only that.
@Test func theHueScanFindsHuesAndOnlyHues() {
    #expect(!huesNamed(in: "    public static let focus = Color(nsColor: .controlAccentColor)").isEmpty)
    #expect(!huesNamed(in: "    public static let warning = Color(nsColor: .systemOrange)").isEmpty)
    #expect(!huesNamed(in: "    .foregroundStyle(.blue)").isEmpty)
    #expect(!huesNamed(in: "    Color(red: 0x6C / 255, green: 0x4C / 255, blue: 0xF1 / 255)").isEmpty)
    #expect(!huesNamed(in: "    ObsidianRGBA.hex(0x35B6FF)").isEmpty)
    #expect(huesNamed(in: "    ObsidianRGBA.hex(0x0B0B10, alpha: 0.62)").isEmpty, "a grey's cast")
    #expect(huesNamed(in: "    Color(red: 0xA4 / 255, green: 0xA4 / 255, blue: 0xA4 / 255)").isEmpty)
    #expect(huesNamed(in: "    Color(white: 0.85)").isEmpty)
}

@Test func theCompanionNamesNoneOfIt() {
    let files = swiftFiles()
    let companion = files.filter { path, _ in companionPaths.contains { path.hasPrefix($0) } }
    #expect(companion.count >= 20, "the companion's kit was not read: \(companion.count) files")
    for (path, source) in companion {
        let named = entryPointsNamed(in: source)
        #expect(named.isEmpty, "\(path) names \(named.joined(separator: ", ")): no gradient in onboarding (O1)")
    }
}

@Test func theWelcomeHeroIsMonochrome() throws {
    let source = try #require(swiftFiles()[heroBadge], "HeroBadge.swift was not read at \(heroBadge)")
    let named = entryPointsNamed(in: source)
    #expect(named.isEmpty, "HeroBadge names \(named.joined(separator: ", ")): the hero is monochrome (D6)")
}

/// The macOS 26 SDK declares `Glass`, `GlassButtonStyle` and
/// `GlassEffectContainer`; a GlintUI type of the same name would shadow the
/// system's inside the module and make the 26 paths call the wrong thing
/// (D36). None is declared.
@Test func noGlintUITypeTakesASystemGlassName() {
    let declaration = #"\b(struct|class|enum|actor|protocol|typealias)\s+(Glass|GlassButtonStyle|GlassEffectContainer)\b"#
    let files = swiftFiles().filter { $0.key.hasPrefix("Packages/GlintUI/Sources/") }
    #expect(files.count > 50, "GlintUI's sources were not read: \(files.count) files")
    for (path, source) in files {
        for line in codeLines(of: source) where line.range(of: declaration, options: .regularExpression) != nil {
            Issue.record("\(path) declares a system glass name: \(line.trimmingCharacters(in: .whitespaces))")
        }
    }
}

/// The patterns find what they are for, and only that.
@Test func theEntryPointsAreWholeNames() {
    #expect(entryPointsNamed(in: "    SparkGlyph(size: 16)") == ["SparkGlyph("])
    #expect(entryPointsNamed(in: "    .fill(design.signature)") == [".signature"])
    #expect(entryPointsNamed(in: "    // SparkGlyph( in a comment").isEmpty)
    #expect(entryPointsNamed(in: "    .fill(AppIconArtwork.iconPrism)") == ["iconPrism"])
    #expect(entryPointsNamed(in: "    AppIconArtwork(pixels: Int(Self.badgeSide))") == ["AppIconArtwork("])
    #expect(entryPointsNamed(in: "    SparkStandIn(side: 18, design: context)") == ["SparkStandIn("])
    #expect(entryPointsNamed(in: "    SparkIconGallery()") == ["SparkIconGallery("])
    // The type named without drawing it — a doc reference, a type check — is
    // not an entry point.
    #expect(entryPointsNamed(in: "    let artwork: AppIconArtwork.Type = AppIconArtwork.self").isEmpty)
}
