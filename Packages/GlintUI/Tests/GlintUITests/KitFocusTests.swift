//  KitFocusTests.swift — every focusable control in the companion window
//  draws the Obsidian focus ring and turns the system's own effect off
//  (DESIGN §13.5, §13.3; M6a review, finding 17).
//
//  The system's accent ring measures 2.13:1 over the bright end of the
//  glass, under DESIGN §10's 3:1 floor for a focus indicator, so the window
//  draws its own luminance ring (`ObsidianFocusRing`) and switches the
//  system's off. The kit's styles do both; a control built outside them — a
//  SwiftUI `Menu`, or a `Button` in the plain style — must do both itself.
//  The engine tile and the picker did neither, and with Full Keyboard Access
//  their focus showed as the dim blue ring or as nothing. A focused `Menu`
//  cannot be drawn here (`ImageRenderer` leaves an AppKit-backed control
//  blank), so the picker is held by reading its source; the tile's ring is
//  drawn (`AIRenderTests.aFocusedTilesRingDrawsInsideTheColumn`). Comment lines
//  are skipped (`codeLines`).

import Foundation
import Testing

/// `Packages/GlintUI/Tests/GlintUITests/KitFocusTests.swift` → GlintUI's
/// sources.
private let sources = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .appendingPathComponent("Sources/GlintUI")

/// The companion's views: every pane, step and kit control, and the engine
/// card both surfaces draw.
private let scanned = ["Views/Companion", "Views/EngineSetupCard.swift"]

/// Controls built outside the kit's styles that are allowed no ring, each
/// with its reason.
private let exceptions: [String: String] = [
    // A key equivalent for Esc, zero-sized, drawn as nothing, hidden from
    // VoiceOver: the card around it takes focus and turns the effect off.
    "Views/Companion/Kit/CompanionConfirmation.swift": "the zero-sized Esc button",
]

/// Each scanned Swift file's code lines, by its path under the sources.
private func companionFiles() -> [String: [String]] {
    var files: [String: [String]] = [:]
    for entry in scanned {
        let url = sources.appendingPathComponent(entry)
        let urls: [URL] = if url.pathExtension == "swift" {
            [url]
        } else {
            (FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
                .filter { $0.pathExtension == "swift" }
        }
        for file in urls {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let relative = String(file.standardizedFileURL.path.dropFirst(sources.standardizedFileURL.path.count + 1))
            files[relative] = codeLines(of: text)
        }
    }
    return files
}

/// Whether a line builds a focusable control outside the kit's styles — or
/// declares a style of its own, which must then draw the ring itself.
private func buildsAnUnstyledControl(_ line: String) -> Bool {
    line.contains(".buttonStyle(.plain)") || line.contains("Menu {") || line.contains("Menu(")
        || line.contains(": ButtonStyle {") || line.contains(": ToggleStyle {")
}

/// Every file that builds a `Menu` or a plain-styled `Button`, or declares a
/// button or toggle style, turns the system's focus effect off and draws the
/// companion's ring — the kit's rule (DESIGN §13.5), held where the kit's
/// own styles do not reach.
@Test func everyUnstyledCompanionControlDrawsTheObsidianRing() {
    let files = companionFiles()
    #expect(files.count >= 30, "the companion's views were not read: \(files.count) files")
    var builders: Set<String> = []
    for (path, lines) in files where lines.contains(where: buildsAnUnstyledControl) {
        builders.insert(path)
        guard exceptions[path] == nil else { continue }
        #expect(lines.contains { $0.contains(".focusEffectDisabled()") },
                "\(path) builds a Menu or a plain Button and leaves the system's focus effect on")
        #expect(lines.contains { $0.contains("obsidianFocusRing(") || $0.contains("obsidianFocusable(") },
                "\(path) builds a Menu or a plain Button and draws no Obsidian focus ring")
    }
    // The scan sees what it is for: the picker builds a `Menu`, the switch a
    // plain button.
    #expect(builders.contains("Views/Companion/Kit/ObsidianPickerButton.swift"))
    #expect(builders.contains("Views/Companion/Kit/ObsidianToggleStyle.swift"))
    #expect(builders.contains("Views/Companion/AI/EngineTile.swift"))
}

/// The picker — the double-tap picker in General, the model picker on the
/// engine card — tracks its own focus on the `Menu`, turns the system's
/// effect off and draws the ring around the label's own well.
@Test func thePickerDrawsTheObsidianRing() throws {
    let lines = try #require(companionFiles()["Views/Companion/Kit/ObsidianPickerButton.swift"])
    let body = functionBody("body", in: lines.map { $0.replacingOccurrences(of: "var body:", with: "func body(") })
        .map { $0.line.trimmingCharacters(in: .whitespaces) }
    #expect(lines.contains { $0.trimmingCharacters(in: .whitespaces) == "@FocusState private var focused: Bool" },
            "the picker tracks no focus of its own")
    for modifier in [".focused($focused)", ".focusEffectDisabled()",
                     ".obsidianFocusRing(ObsidianPickerLabel.shape, isFocused: focused)"]
    {
        #expect(body.contains(modifier), "the picker's body does not say \(modifier): \(body)")
    }
}

/// The tile's button is the tile's own style, never the plain one; the
/// style hands the environment's focus to `EngineTileFocus`, whose body turns
/// the system's effect off and draws the ring on the tile's own shape, inset
/// so the column cannot clip it (`aFocusedTilesRingDrawsInsideTheColumn`).
@Test func theTileUsesItsOwnFocusStyle() throws {
    let lines = try #require(companionFiles()["Views/Companion/AI/EngineTile.swift"])
    let statements = lines.map { $0.trimmingCharacters(in: .whitespaces) }
    #expect(statements.contains(".buttonStyle(EngineTileButtonStyle())"),
            "the tile's button is not in EngineTileButtonStyle")
    #expect(!lines.contains { $0.contains(".buttonStyle(.plain)") }, "the tile's button is plain")
    #expect(statements.contains(#"@Environment(\.isFocused) private var isFocused"#)
        && statements.contains("EngineTileFocus(isFocused: isFocused) { label }"),
            "the tile's style does not hand the environment's focus to EngineTileFocus")
    let start = try #require(lines.firstIndex { $0.contains("struct EngineTileFocus<") })
    let focus = functionBody("body", in: Array(lines[start...]).map {
        $0.replacingOccurrences(of: "var body:", with: "func body(")
    }).map { $0.line.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    #expect(focus.contains(".focusEffectDisabled()"), "EngineTileFocus leaves the system's effect on: \(focus)")
    #expect(focus.contains(
        ".obsidianFocusRing(RoundedRectangle(cornerRadius: Tokens.Obsidian.Panel.radius, style: .continuous) "
            + ".inset(by: EngineTileLayout.focusInset), isFocused: isFocused)"
    ), "EngineTileFocus does not ring the tile's own shape, inside its edge, while focused: \(focus)")
}

/// The check sees a plain button and a menu, and nothing in a comment.
@Test func theFocusCheckSeesWhatItNames() {
    #expect(buildsAnUnstyledControl("        .buttonStyle(.plain)"))
    #expect(buildsAnUnstyledControl("        Menu {"))
    #expect(!buildsAnUnstyledControl("        .buttonStyle(ObsidianButtonStyle(.secondary))"))
    #expect(codeLines(of: "// Menu { in prose").isEmpty)
}
