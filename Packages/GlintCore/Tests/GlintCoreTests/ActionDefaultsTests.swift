//  ActionDefaultsTests.swift — the actions Glint ships: DESIGN §5's chips in
//  its order, one Translate for Read and Edit, nothing pinned, and a set the
//  validator takes back unchanged (M5 lane A1).

import Foundation
import Testing
@testable import GlintCore

private let defaults = ActionDefaults.actions

private func titles(_ mode: Mode) -> [String] {
    ActionAvailability.offered(defaults, in: mode).map(\.title)
}

/// DESIGN §5, in order — the order ⌘1…⌘5 address them.
@Test func titlesPerModeMatchDesign() {
    #expect(titles(.read) == ["Reply", "Summarize", "Explain", "Action items", "Translate"])
    #expect(titles(.edit) == ["Polish", "Shorter", "Friendlier", "More formal", "Fix grammar", "Translate"])
    #expect(titles(.compose) == ["Draft…"])
    #expect(titles(.ask).isEmpty)
}

/// Every default's template parses: one that did not would be dropped
/// without a word.
@Test func everyDefaultParses() {
    #expect(defaults.count == ActionDefaults.specCount)
    #expect(defaults.count == 11)
}

/// What Reveal writes is a file the validator takes whole, and it reads back
/// as the same actions. Its one warning is DESIGN §5's own choice: Edit has
/// six chips, and ⌘1–⌘5 reach the first five (the plan asked for zero
/// issues, which the six Edit defaults and the more-than-five warning cannot
/// both give; both are kept, and the warning is pinned here).
@Test func encodeThenParseGivesZeroIssues() {
    let back = ActionsFile.parse(ActionsFile.encode(defaults))
    #expect(back.errors.isEmpty)
    #expect(back.warnings == [ActionsIssue(severity: .warning, path: "$.actions",
                                           problem: .moreThanFiveInMode(.edit, count: 6))])
    #expect(back.actions == defaults)
}

/// One action, in Read and in Edit, so its answer goes where the mode's ⏎
/// sends it: Copy in Read, Replace in Edit.
@Test func translateIsOneActionInReadAndEdit() throws {
    let translate = defaults.filter { $0.title == "Translate" }
    #expect(translate.count == 1)
    let action = try #require(translate.first)
    #expect(action.id == "translate")
    #expect(action.modes == [.read, .edit])
    #expect(action.output == nil)
    #expect(action.template.source
        == "Translate {selection} into {language}, unless the user names another language below. Keep line breaks.")
    #expect(Destination.resolve(mode: .read, output: action.output) == .copy)
    #expect(Destination.resolve(mode: .edit, output: action.output) == .replace)
}

@Test func noDefaultPinsAnEngineOrNarrowsTheAnswer() {
    for action in defaults {
        #expect(action.pin == nil, "\(action.id)")
        #expect(action.output == nil, "\(action.id)")
        #expect(action.effect == .text, "\(action.id)")
    }
}

/// No default is built on the text around the selection: `Continue writing`
/// went with D1 in M10a (THREAT-MODEL T12), and nothing Glint ships may name
/// `{context}`, which no turn carries any more.
@Test func noDefaultUsesTheSurroundings() {
    #expect(defaults.allSatisfy { !$0.template.usesContext })
    #expect(!defaults.contains { $0.id == "continue-writing" })
    #expect(titles(.compose) == ["Draft…"])
}

/// Read and Edit run on the selection; Compose has none to run on.
@Test func readAndEditDefaultsNameTheSelection() {
    for action in defaults where action.modes.contains(.read) || action.modes.contains(.edit) {
        #expect(action.template.usesSelection, "\(action.id)")
    }
    for action in defaults where action.modes.contains(.compose) {
        #expect(!action.template.usesSelection, "\(action.id)")
    }
}
