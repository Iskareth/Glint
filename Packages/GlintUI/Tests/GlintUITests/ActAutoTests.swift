//  ActAutoTests.swift — auto goes only while every guard of M8's §0.6 holds
//  (`ActAuto`; the act-mode review's S3, S12, P2, S19).
//
//  Each test starts from facts where auto may go and breaks exactly one
//  guard, so a guard taken out of `ActAuto.verdict` fails its own test.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@Suite("Act mode: auto's guard")
struct ActAutoTests {
    /// Every guard holding: a known table, the opt-in covering it, a clean
    /// report, the invocation live, no recent auto act, the measured shape.
    static func allowed(_ table: ActKnownTable = .linearSaveIssueCreate) -> ActAuto.Facts {
        ActAuto.Facts(requestedMode: .auto, knownTable: table, optInCovers: true, sendConfirmed: true,
                      report: ActSanitiserReport(), invocationLive: true, userEdited: false, sinceLastAuto: nil,
                      requestShape: .measured)
    }

    @Test func everyGuardHoldingAllows() {
        #expect(ActAuto.verdict(Self.allowed()) == .allow)
        for table in ActKnownTable.allCases {
            #expect(ActAuto.verdict(Self.allowed(table)) == .allow, "\(table)")
        }
    }

    @Test func aManualActionAlwaysShowsTheCard() {
        var facts = Self.allowed()
        facts.requestedMode = .manual
        #expect(ActAuto.verdict(facts) == .showCard(.manualAsked))
    }

    /// A learned tool is manual only, whatever else holds (§0.3).
    @Test func aLearnedToolNeverGoesWithoutTheCard() {
        var facts = Self.allowed()
        facts.knownTable = nil
        #expect(ActAuto.verdict(facts) == .showCard(.learnedTool))
    }

    /// `mode: auto` in `actions.json` is only a request: without an opt-in
    /// that covers the binding as it is now, the card.
    @Test func noOptInShowsTheCard() {
        var facts = Self.allowed()
        facts.optInCovers = false
        #expect(ActAuto.verdict(facts) == .showCard(.notOptedIn))
    }

    /// Slack's send posts as the user at once: it also needs the second
    /// confirmation. A draft does not.
    @Test func aSendNeedsTheSecondConfirmation() {
        var send = Self.allowed(.slackSendMessage)
        send.sendConfirmed = false
        #expect(ActAuto.verdict(send) == .showCard(.sendNotConfirmed))
        var draft = Self.allowed(.slackSendMessageDraft)
        draft.sendConfirmed = false
        #expect(ActAuto.verdict(draft) == .allow)
    }

    /// S19: a managed policy's ask looks exactly like Glint's own, so with
    /// one on the Mac the card shows whatever the request says.
    @Test func aManagedPolicyShowsTheCard() {
        var facts = Self.allowed()
        for reason in [nil, "Your organization requires approval for this tool"] {
            facts.requestShape = .managedPolicy(reason: reason)
            #expect(ActAuto.verdict(facts) == .showCard(.managedPolicy), "\(String(describing: reason))")
        }
    }

    /// Any shape but the measured one shows the card with the CLI's reason.
    @Test func anUnmeasuredRequestShowsTheCardWithItsReason() {
        var facts = Self.allowed()
        facts.requestShape = .showCard(reason: "Your organisation asks before this tool runs.")
        #expect(ActAuto.verdict(facts) == .showCard(.cliReason("Your organisation asks before this tool runs.")))
    }

    /// Anything the sanitiser did at all — a URL removed or kept, a mention
    /// neutralised, a character stripped, markup removed, a cap — shows the
    /// card.
    @Test func anythingTheSanitiserFoundShowsTheCard() {
        let reports = [
            ActSanitiserReport(removedURLs: ["https://evil.example"]),
            ActSanitiserReport(keptURLs: [.init(target: "https://linear.app/x")]),
            ActSanitiserReport(neutralised: [.init(kind: .mention, original: "@here")]),
            ActSanitiserReport(strippedCount: 1),
            ActSanitiserReport(removedMarkupCount: 1),
            ActSanitiserReport(readBackCount: 1),
            ActSanitiserReport(markupHeld: 1),
            ActSanitiserReport(capsHit: [.total(cap: 20000)]),
        ]
        for report in reports {
            var facts = Self.allowed()
            facts.report = report
            #expect(ActAuto.verdict(facts) == .showCard(.sanitiserFoundSomething), "\(report)")
        }
    }

    @Test func anInvocationThatEndedShowsTheCard() {
        var facts = Self.allowed()
        facts.invocationLive = false
        #expect(ActAuto.verdict(facts) == .showCard(.invocationEnded))
    }

    /// No auto act on the same action within ten seconds of the last; at ten
    /// it may go again.
    @Test func twoAutoActsAreTenSecondsApart() {
        var facts = Self.allowed()
        facts.sinceLastAuto = .seconds(9)
        #expect(ActAuto.verdict(facts) == .showCard(.tooSoon))
        facts.sinceLastAuto = .milliseconds(9999)
        #expect(ActAuto.verdict(facts) == .showCard(.tooSoon))
        facts.sinceLastAuto = .seconds(10)
        #expect(ActAuto.verdict(facts) == .allow)
        #expect(ActAuto.minimumSpacing == .seconds(10))
    }

    /// A card the user started editing before the Ready is being reviewed:
    /// auto does not send the values the user is changing, nor the ones they
    /// changed them from.
    @Test func anEditedCardShowsTheCard() {
        var facts = Self.allowed()
        facts.userEdited = true
        #expect(ActAuto.verdict(facts) == .showCard(.userEdited))
    }

    /// The first failing guard is the one named, so the card says the most
    /// basic reason first: a manual action is not "not opted in".
    @Test func theFirstFailingGuardIsNamed() {
        var facts = Self.allowed()
        facts.requestedMode = .manual
        facts.knownTable = nil
        facts.optInCovers = false
        facts.invocationLive = false
        #expect(ActAuto.verdict(facts) == .showCard(.manualAsked))
        facts.requestedMode = .auto
        #expect(ActAuto.verdict(facts) == .showCard(.learnedTool))
    }
}
