//  CopyActClaudeGoldenTests.swift — every Claude act sentence, taken word
//  for word before acting with ChatGPT made the copy engine-aware (lane U of
//  the ChatGPT-acting build, §6 and §8). Each line below was copied from the
//  source at the seam's merge (012d3466); the ChatGPT sentences go through
//  `Copy.label(engine)`, and none of these may move. This file must pass
//  unmodified after the change.

import Foundation
import GlintCore
@testable import GlintUI
import Testing

@Suite("The Claude act copy, word for word")
struct CopyActClaudeGoldenTests {
    @Test func everyStopSentenceIsUnchanged() {
        let expected: [(Copy.Act.Stop, String)] = [
            (.busy, "Another action is still running. Nothing was sent."),
            (.couldNotStart, "Glint couldn't start Claude Code. Nothing was sent."),
            (.connectorNotReady(vendor: "Linear"), "Linear didn't connect in time. Nothing was sent."),
            (.reconnect(vendor: "Linear"), "Reconnect Linear at claude.ai › Settings › Connectors. Nothing was sent."),
            (.toolMissing(vendor: "Linear"),
             "Linear no longer offers this tool. Connect the action again in Settings › Actions. Nothing was sent."),
            (.cliChanged,
             "Claude Code changed in a way this version of Glint doesn't know yet, so actions are off until Glint updates. Nothing was sent."),
            (.setupDiffered, "Claude Code didn't set up the action as Glint asked. Nothing was sent."),
            (.stalled, "Claude Code stopped answering, so Glint ended the action. Nothing was sent."),
            (.callDiffered, "Claude didn't make exactly the call Glint asked for. Nothing was sent."),
            (.noCall, "Claude answered without making the call. Nothing was sent."),
            (.cancelled, "Cancelled. Nothing was sent."),
            (.withdrawn, "Claude Code withdrew the request. Nothing was sent."),
            (.processDied, "Claude Code stopped before anything was sent."),
            (.inputRejected, "These values don't fit the action. Nothing was sent."),
            (.valuesRefused, "Claude's draft of the fields wasn't usable. Nothing was sent."),
            (.valuesFailed, "Claude couldn't write the fields. Nothing was sent."),
            (.overCap, "The text is over the action's limit. Nothing was sent, and nothing was cut."),
            (.hiddenCharacters, "A field holds characters that can't be seen. Remove them first."),
            (.bindingUnusable, "This action can't be used as it is. Connect it again in Settings › Actions."),
            (.engineNotReady, "Actions run on Claude, which isn't ready. Nothing was sent."),
            (.connectionNotListed(vendor: "Linear"),
             "Linear isn't connected. Connect it in Settings › Connections. Nothing was sent."),
            (.breakerTripped,
             "Claude may have made a change without asking you, so Glint has turned off Claude actions until its next update. Nothing was sent."),
        ]
        for (stop, sentence) in expected {
            #expect(Copy.Act.stopped(stop) == sentence, "\(stop)")
        }
    }

    @Test func everyMayHaveHappenedSentenceIsUnchanged() {
        let expected: [(Copy.Act.MayHaveHappened, String)] = [
            (.approvedElsewhere, "Something other than Glint approved the call."),
            (.otherCall, "Claude Code ran a call Glint didn't approve."),
            (.secondCall, "Claude Code made a second call."),
            (.withdrawn, "Claude Code withdrew the request as Glint sent it."),
            (.endedBeforeAnswer, "Glint stopped waiting before the answer came."),
            (.noAnswer, "The answer never came back."),
        ]
        for (why, detail) in expected {
            #expect(Copy.Act.mayHaveHappened(why, label: "Linear")
                == "This may have happened — check Linear. " + detail, "\(why)")
        }
    }

    @Test func everyAutoNoteIsUnchanged() {
        let expected: [(ActAuto.Why, String?)] = [
            (.manualAsked, nil),
            (.learnedTool, "Not sent automatically: a learned tool always shows this card."),
            (.notOptedIn, "Not sent automatically: auto is not on for this action as it is now."),
            (.sendNotConfirmed, "Not sent automatically: sending without review was not confirmed."),
            (.managedPolicy, "Not sent automatically: Claude Code's managed settings are on this Mac."),
            (.cliReason("x"), "Not sent automatically: Claude Code asked in a way Glint did not expect."),
            (.sanitiserFoundSomething, "Not sent automatically: this isn't plain text — read it first."),
            (.invocationEnded, "Not sent automatically: the selection or the popover changed."),
            (.userEdited, "Not sent automatically: you started editing the card."),
            (.tooSoon, "Not sent automatically: this action ran moments ago."),
            (.noRule, nil),
            (.askedElsewhere, "Claude Code's settings on this Mac ask for this one, so Glint asks every time."),
            (.addressHeld, "Not sent automatically: it goes to a web or email address — check it first."),
            (.turnedDown, "Not sent automatically: a call in this message was changed, cancelled or left unanswered."),
            (.tooMany, "Not sent automatically: three changes already went without asking for this message."),
        ]
        for (why, note) in expected {
            #expect(Copy.Act.autoNote(why) == note, "\(why)")
        }
    }

    @Test func theConversationWordsAreUnchanged() {
        typealias C = Copy.Act.Conversation
        #expect(C.working == "Claude is working…")
        #expect(C.maxTurns == "Claude stopped after 12 steps — say how to go on.")
        #expect(C.turnError(nil) == "Claude Code ended the turn with an error.")
        #expect(C.turnError("") == "Claude Code ended the turn with an error.")
        #expect(C.turnError("rate limited") == "Claude Code ended the turn with an error. It said: rate limited")
        #expect(C.askWith(["Linear"]) == "Ask Claude with Linear")
        #expect(C.askWith(["Linear", "Slack"]) == "Ask Claude with Linear and Slack")
        #expect(C.notSent(.withdrawn) == "Not sent — Claude Code withdrew it.")
        #expect(C.notSent(.refused("x")) == "Not sent — x")
        #expect(C.ended(.closed) == "This conversation has ended.")
        #expect(C.ended(.idle) == "This conversation ended after ten minutes without a reply.")
        #expect(C.ended(.refused("A.")) == "A.")
        #expect(C.ended(.mayHaveHappened("B.")) == "B.")
    }

    @Test func theSanitisingAndCardLinesAreUnchanged() {
        #expect(Copy.Act.fixedNotPlain(1) == "1 fixed line isn't plain text and goes as Claude wrote it. Read it first.")
        #expect(Copy.Act.fixedNotPlain(2) == "2 fixed lines aren't plain text and go as Claude wrote them. Read them first.")
        #expect(Copy.Act.cliReason("why") == "Claude Code says: why")
        #expect(Copy.Act.withdrawing == "Claude Code withdrew the request. Checking that nothing ran…")
        var report = ActSanitiserReport()
        report.fixedLinks = ["https://example.com/a"]
        #expect(Copy.Act.sanitising(report).contains("1 link in the fixed lines, sent as Claude wrote them: https://example.com/a"))
        #expect(Copy.Cards.lockedFactHint
            == "To change it, type the change for Claude, such as “use the Platform team”.")
        #expect(Copy.Cards.cancelHint == "Doesn't run this call. Claude carries on without it.")
    }

    @Test func theConnectionsWordsAreUnchanged() {
        #expect(Copy.Act.Connections.intro
            == "Glint acts through the connectors you added at claude.ai. Name one when you type and Claude works with it: it looks things up without asking, and asks before it changes anything — unless you set a tool otherwise below.")
        #expect(Copy.Act.Connections.residue[5]
            == "Claude reads what you selected and what your tools send back, and text someone else wrote can steer which tool it picks, where, and with which words: the preview, which shows every field before a change, is the guard.")
        #expect(Copy.Act.Connections.residue(for: .claude) == Copy.Act.Connections.residue)
        #expect(Copy.Context.canUse(connections: "Linear")
            == "Claude can use: Linear (looks things up without asking; asks before changing anything)")
    }

    @Test func theConnectCardWordsAreUnchanged() {
        let subject = ActConnectSubject(service: "Linear", product: nil, kind: .notConnected, listedAs: [])
        let again = ActConnectSubject(service: "Linear", product: nil, kind: .signInAgain, listedAs: [])
        typealias K = Copy.Act.Connect
        #expect(K.sentence(subject) == "Linear isn't connected to your Claude account yet.")
        #expect(K.sentence(again) == "Linear needs you to sign in again at claude.ai.")
        #expect(K.howToCarryOn(subject, wayIn: nil)
            == "Connect it at claude.ai, then come back to this text and open Glint to carry on.")
        #expect(K.button(.connect, subject) == "Connect Linear")
        #expect(K.button(.askWithout, subject) == "Ask without Linear")
        #expect(K.button(.connect, again) == "Reconnect Linear")
        #expect(K.buttonHint(.connect) == "Opens claude.ai's connectors page in your browser and closes Glint.")
        #expect(K.buttonHint(.askWithout) == "Sends your words as an ordinary question instead.")
        #expect(K.footerStatement(subject) == "Linear isn't connected yet")
        #expect(K.footerStatement(again) == "Linear needs signing in again")
        #expect(K.footerNext == "Next")
    }
}
