//  ActResidueDocTests.swift — act mode's residue, word for word (M8).
//
//  Plan §3.9 constraint 5: state the irreducible residue plainly. The act-mode
//  threat-model review gave the sentences (its §4.4, S14 and P13); the threat
//  model publishes them in §6, and Settings shows them beside the actions
//  (lane C's copy, pinned to this same list). A sentence changed in one place
//  and not the other fails here.

import Foundation
import Testing

@Suite("Act mode's residue")
struct ActResidueDocTests {
    /// The sentences, in the threat model's order.
    static let sentences = [
        "A perfectly bound action still writes text whose substance came from whoever wrote what you selected, into a place your colleagues read, under your name.",
        "Notifications go out the moment the action runs, and deleting what it made does not recall them.",
        "Text left in a workspace is read later by other software, other AI agents among it.",
        "Integrations between your tools can carry the text further than the card can show.",
        "A link or address you keep on the card is live; Glint removes only what the model invented.",
        "In auto, nobody reads it before it is sent: text hidden in what you selected can choose the words posted as you.",
        "On a work account, your organisation's Claude Code policy can approve or change an action before Glint is asked; Glint can only tell you afterwards that it may have happened.",
        "Glint trusts the connector's server with what each field means.",
        "Learning a tool's fields runs one small Claude turn on your plan; Glint refuses any call it makes.",
        "Deleting the message does not recall notifications or link previews already fetched.",
        "Claude Code may repeat a call once on a new connection for a tool its server marks as safe to repeat, and Glint cannot see that mark.",
    ]

    @Test func residueSentencesAreInTheThreatModelWordForWord() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/THREAT-MODEL.md")
        let text = try String(contentsOf: url, encoding: .utf8)
        for (index, sentence) in Self.sentences.enumerated() {
            #expect(text.contains("\n\(index + 1). \(sentence)\n"), "residue sentence \(index + 1) is not in §6 as written")
        }
        // The review's own words for the auto sentence (plan §0.9), exactly.
        #expect(Self.sentences.contains(
            "In auto, nobody reads it before it is sent: text hidden in what you selected can choose the words posted as you."
        ))
    }
}
