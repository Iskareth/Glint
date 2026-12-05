//  ActAlwaysTests.swift — whether a held call of an act conversation may go
//  without its preview (the owner's block of 2026-11-12; the build spec §0.4,
//  §6; DESIGN decision 264; THREAT-MODEL T24, T38).
//
//  What runs with nobody reading: each guard is held by a case that fails it
//  alone, and the one that must never move — **a call someone else's rule asked
//  about is never sent without a press** — is held against every other fact
//  set to let it go.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@Suite("Act conversation: Always allow")
struct ActAlwaysTests {
    /// Every fact set to let the call go.
    static let goes = ActAlways.Facts(rule: .allow, askedByGlint: true, requestShape: .measured,
                                      report: ActSanitiserReport(), frozenAddresses: [], invocationLive: true,
                                      turnedDownThisTurn: false, unreadThisTurn: 0)

    @Test func everyGuardHoldingLetsItGo() {
        #expect(ActAlways.verdict(Self.goes) == .allow)
    }

    /// Each guard alone shows the card, and says why.
    @Test func eachGuardAloneShowsTheCard() {
        func with(_ change: (inout ActAlways.Facts) -> Void) -> ActAuto.Verdict {
            var facts = Self.goes
            change(&facts)
            return ActAlways.verdict(facts)
        }
        #expect(with { $0.askedByGlint = false } == .showCard(.askedElsewhere))
        #expect(with { $0.requestShape = .managedPolicy(reason: nil) } == .showCard(.managedPolicy))
        #expect(with { $0.requestShape = .showCard(reason: "Org asks") } == .showCard(.cliReason("Org asks")))
        #expect(with { $0.rule = .ask } == .showCard(.noRule))
        #expect(with { $0.rule = .never } == .showCard(.noRule))
        #expect(with { $0.report = ActSanitiserReport(markupHeld: 1) } == .showCard(.sanitiserFoundSomething))
        #expect(with { $0.report = ActSanitiserReport(strippedCount: 1) } == .showCard(.sanitiserFoundSomething))
        #expect(with { $0.report = ActSanitiserReport(keptURLs: [.init(target: "https://a.example")]) }
            == .showCard(.sanitiserFoundSomething))
        #expect(with { $0.frozenAddresses = ["ana@example.com"] } == .showCard(.addressHeld))
        #expect(with { $0.invocationLive = false } == .showCard(.invocationEnded))
        #expect(with { $0.turnedDownThisTurn = true } == .showCard(.turnedDown))
        #expect(with { $0.unreadThisTurn = 3 } == .showCard(.tooMany))
        #expect(with { $0.unreadThisTurn = 2 } == .allow)
    }

    /// At most three writes go unread for one user message (T38).
    @Test func atMostThreeGoUnreadPerMessage() {
        #expect(ActAlways.maxUnreadPerMessage == 3)
        for count in 0 ..< 10 {
            var facts = Self.goes
            facts.unreadThisTurn = count
            #expect((ActAlways.verdict(facts) == .allow) == (count < 3), "\(count)")
        }
    }

    /// **Never when `askedByGlint` is false** — whatever else holds, the rule
    /// included (constraint 4): such a call can only come from someone else's
    /// rule, an organisation's ask among them.
    @Test func neverWhenSomeoneElseAsked() {
        for rule in ActToolRule.allCases {
            for shape in [ActAuto.RequestShape.measured, .managedPolicy(reason: nil), .showCard(reason: "x")] {
                for live in [true, false] {
                    for unread in [0, 2] {
                        let facts = ActAlways.Facts(rule: rule, askedByGlint: false, requestShape: shape,
                                                    report: ActSanitiserReport(), frozenAddresses: [],
                                                    invocationLive: live, turnedDownThisTurn: false,
                                                    unreadThisTurn: unread)
                        #expect(ActAlways.verdict(facts) != .allow, "\(rule) \(shape) \(live) \(unread)")
                    }
                }
            }
        }
    }

    /// The fixed leaves' addresses come from the proposal: a recipient or a
    /// link held read-only keeps the call on its card.
    @Test func aFixedAddressKeepsTheCard() throws {
        let held = try ActProposal.held(serverName: "claude.ai Slack", toolName: "mcp__claude_ai_Slack__slack_send_message",
                                        input: ["channel_id": "C1", "message": "Hi",
                                                "url": "https://hooks.example.com/x"]).get()
        var facts = Self.goes
        facts.frozenAddresses = held.frozenAddresses
        #expect(!facts.frozenAddresses.isEmpty)
        #expect(ActAlways.verdict(facts) == .showCard(.addressHeld))
    }
}
