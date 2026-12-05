//  MenuBarAccessibilityTests.swift — the menu-bar item says `Glint` and the
//  state its mark draws (DESIGN §10; M6b lane A, item 5).
//
//  The item was an image and nothing else: VoiceOver had no name for it, and
//  its paused and needs-attention states — 40 % ink and a dot, judged by eye
//  — were never said. The label is `Glint`; the value comes from the same
//  `MenuBarIcon.State` the image is drawn from, so the two cannot disagree.
//  The words are `Copy`'s, tested here; `App/` has no test target, so
//  `MenuBarLabel`'s wiring is held by reading `GlintApp.swift`.

import Foundation
import Testing
@testable import GlintUI

/// The words, one per state, all different. Mutation: say `paused` for the
/// attention state.
@Test func theMenuBarItemSaysItsNameAndItsState() {
    #expect(Copy.AXLabel.menuBarItem == "Glint")
    #expect(Copy.AXLabel.menuBarValue(.normal) == "ready")
    #expect(Copy.AXLabel.menuBarValue(.paused) == "paused")
    #expect(Copy.AXLabel.menuBarValue(.needsAttention) == "needs attention")
}

/// DESIGN §10's table has the item's row, with these words. Mutation: drop
/// a state from the row.
@Test func theMenuBarRowIsDesigns() throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let design = try String(contentsOf: root.appendingPathComponent("docs/DESIGN.md"), encoding: .utf8)
    let row = try #require(design.components(separatedBy: .newlines).first { $0.hasPrefix("| Menu-bar item") },
                           "DESIGN §10 has no menu-bar row")
    for words in [Copy.AXLabel.menuBarItem, Copy.AXLabel.menuBarValue(.normal), Copy.AXLabel.menuBarValue(.paused),
                  Copy.AXLabel.menuBarValue(.needsAttention)]
    {
        #expect(row.contains("`\(words)`"), "DESIGN's menu-bar row does not say `\(words)`: \(row)")
    }
}

/// `MenuBarLabel` labels the image and values it from the state the image
/// is drawn from. Mutation: value it from `.normal`.
@Test func theMenuBarLabelIsWired() throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let lines = codeLines(of: try String(contentsOf: root.appendingPathComponent("App/GlintApp.swift"), encoding: .utf8))
    #expect(lines.count > 40, "GlintApp.swift was not read")
    let label = typeBlock("private struct MenuBarLabel", in: lines)
    #expect(label.contains("if let image = MenuBarIcon.image(model.menuBarState) {"), "\(label)")
    #expect(label.contains(".accessibilityLabel(Copy.AXLabel.menuBarItem)"), "\(label)")
    #expect(label.contains(".accessibilityValue(Copy.AXLabel.menuBarValue(model.menuBarState))"), "\(label)")
}
