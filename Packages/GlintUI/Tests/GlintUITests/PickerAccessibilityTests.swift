//  PickerAccessibilityTests.swift — a companion picker says its setting,
//  then its choice (DESIGN §10; M6b lane A, item 3).
//
//  `ObsidianPickerButton` used its visible choice — `Sonnet`,
//  `Double-tap Control` — as its VoiceOver label, so the model picker said
//  "Sonnet, pop-up button" and never what it chose; the double-tap picker
//  set a second label from outside, and which of two labels SwiftUI keeps
//  was not something any test could see. The setting's name is now the
//  label and the choice the value, set in one place. A SwiftUI `Menu` is
//  AppKit-backed and publishes nothing a test can read (`KitFocusTests`), so
//  the picker and its two call sites are held by reading their source.

import Foundation
import Testing
@testable import GlintUI

private let sources = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Sources/GlintUI")

private func code(_ path: String) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: sources.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 20, "\(path) was not read")
    return lines
}

/// All of a file's code as one line, whitespace runs squeezed to a space,
/// so a call split over lines reads as it would on one.
private func squeezed(_ lines: [String]) -> String {
    lines.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// The picker labels itself with the setting and values itself with the
/// choice, and nothing else. Mutation: label it with the choice again.
@Test func thePickerIsLabelledWithItsSettingAndValuedWithItsChoice() throws {
    let lines = try code("Views/Companion/Kit/ObsidianPickerButton.swift")
    let body = squeezed(typeBlock("public struct ObsidianPickerButton", in: lines))
    #expect(body.contains("public init(keycaps: [String], label: String, accessibilityTitle: String,"),
            "the picker takes no accessibility title")
    #expect(body.contains(".accessibilityLabel(accessibilityTitle)"), "the picker is not labelled with its setting")
    #expect(body.contains(".accessibilityValue(label)"), "the picker's value is not its choice")
    #expect(!body.contains(".accessibilityLabel(label)"), "the picker is still labelled with its choice")
}

/// Each picker names its setting with DESIGN §9.5's words — `Double-tap
/// key`, `Model` — and no second label is set from outside. Mutation: pass
/// the choice as the title.
@Test func eachPickerNamesItsSetting() throws {
    let general = squeezed(typeBlock("struct DoubleTapPicker", in: try code("Views/Companion/General/GeneralPane.swift")))
    #expect(general.contains("ObsidianPickerButton( keycaps: Self.keycaps(state.doubleTap), "
            + "label: Copy.General.doubleTapChoice(state.doubleTap), accessibilityTitle: Copy.General.doubleTapPicker )"),
            "the double-tap picker does not name its setting")
    #expect(!general.contains(".accessibilityLabel("), "the double-tap picker still sets a label from outside")
    #expect(!general.contains(".accessibilityValue("), "the double-tap picker still sets a value from outside")

    let card = squeezed(try code("Views/EngineSetupCard.swift"))
    #expect(card.contains("ObsidianPickerButton( keycaps: [], label: card.modelLabel ?? Copy.AI.engineDefaultModel, "
            + "accessibilityTitle: Copy.AI.model )"),
            "the model picker does not name its setting")
    #expect(Copy.General.doubleTapPicker == "Double-tap key")
    #expect(Copy.AI.model == "Model")
}

/// Every picker in the product names a setting: there is no other call.
@Test func thereAreTwoPickers() throws {
    var calls = 0
    let walk = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    for case let file as URL in walk where file.pathExtension == "swift" {
        let text = squeezed(codeLines(of: try String(contentsOf: file, encoding: .utf8)))
        calls += text.components(separatedBy: "ObsidianPickerButton(").count - 1
    }
    #expect(calls == 2, "\(calls) pickers: a new one must name its setting, and be added here")
}
