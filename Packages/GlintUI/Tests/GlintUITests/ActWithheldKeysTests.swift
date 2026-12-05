//  ActWithheldKeysTests.swift — a withheld step has no approve path at all
//  (acting with ChatGPT, M4): `ActAlways`' explicit guard and `pressApproves`,
//  and the key table's rows for ⌘⏎, ⏎ and ␣ on a withheld card.
//  `ActAlwaysTests` and `ActCardKeyTests` hold Claude's, unmodified.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@MainActor
@Suite("Acting with ChatGPT: withheld means no approve path")
struct ActWithheldKeysTests {
    /// The explicit guard says `.withheld` itself: with it removed, `isClean`
    /// would still refuse — this asks for the reason, so it goes red then.
    @Test func alwaysAllowSaysWithheld() {
        for reason in ActSanitiserReport.Withheld.allCases {
            var facts = ActAlwaysTests.goes
            facts.report = ActSanitiserReport(withheld: [reason])
            #expect(ActAlways.verdict(facts) == .showCard(.withheld), "\(reason)")
        }
        #expect(Copy.Act.autoNote(.withheld) == nil)
        #expect(Copy.Act.autoNote(.withheld, engine: .chatgpt) == nil)
    }

    /// `pressApproves` is false on a withheld card, whatever else it says.
    @Test func alwaysAllowsPressNeverApprovesAWithheldCard() throws {
        var card = try ActCardModelChatGPTTests.card(report: ActSanitiserReport(withheld: [.linkNotFromYou]))
        #expect(!ActAlways.pressApproves(card: card, keyMayCommit: true))
        // Even forced to offer it, and with nothing for ⌘⏎ to refuse.
        card.alwaysAllowOffered = true
        #expect(!ActAlways.pressApproves(card: card, keyMayCommit: true))
        let open = try ActCardModelChatGPTTests.card()
        #expect(ActAlways.pressApproves(card: open, keyMayCommit: true))
    }

    static func chat(withheld: Bool, focus: FocusTarget = .field) -> KeyContext {
        KeyContext(state: .act, mode: .read, focus: focus, hasResultArea: true, fieldHasText: true, actCard: .ready,
                   actCommitLabel: "Approve", actPhase: .working,
                   actButtons: withheld ? [.cancel] : [.cancel, .alwaysAllow, .approve])
            .withAct(routeEngine: .chatgpt, cardWithheld: withheld)
    }

    /// ⌘⏎ is inert on a withheld card, and approves an open one.
    @Test func commandReturnIsInertOnAWithheldCard() {
        let commit = KeyChord(.enterOrReturn, command: true)
        for focus in [FocusTarget.field, .actButton(.cancel), .actButton(.approve)] {
            #expect(KeyMap.action(for: commit, in: Self.chat(withheld: true, focus: focus)) == .inert, "\(focus)")
            #expect(KeyMap.action(for: commit, in: Self.chat(withheld: false, focus: focus)) == .commitAct, "\(focus)")
        }
    }

    /// ⏎ and ␣ press Cancel only; Approve and Always allow are inert even if
    /// focus is left on them. A typed change still goes.
    @Test func onlyCancelPresses() {
        for key in [KeyChord(.enterOrReturn), KeyChord(.space)] {
            #expect(KeyMap.action(for: key, in: Self.chat(withheld: true, focus: .actButton(.cancel))) == .declineAct)
            #expect(KeyMap.action(for: key, in: Self.chat(withheld: true, focus: .actButton(.approve))) == .inert)
            #expect(KeyMap.action(for: key, in: Self.chat(withheld: true, focus: .actButton(.alwaysAllow))) == .inert)
        }
        // With Approve still in the list, the withheld flag alone keeps it inert.
        var stale = Self.chat(withheld: true, focus: .actButton(.approve))
        stale.actButtons = [.cancel, .approve]
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: stale) == .inert)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: Self.chat(withheld: true)) == .actTypedChange)
    }

    /// Nor does the field: a withheld head card's placeholder asks for words,
    /// and its sanitising list is not "Nothing needed removing" beside the
    /// line that says why it is withheld. Claude's say what they said.
    @Test func theFieldNeverNamesCommandReturn() throws {
        let session = SessionModel()
        session.beginActConversation(sentPrompt: "add this to linear", connections: ["Linear"], engine: .chatgpt)
        session.enqueueActCard(try ActCardModelChatGPTTests.card(report: ActSanitiserReport(withheld: [.didNotSettle])))
        #expect(session.placeholder == Copy.Act.Conversation.placeholderWithheld)
        #expect(!session.placeholder.contains("⌘⏎"))
        let open = SessionModel()
        open.beginActConversation(sentPrompt: "add this to linear", connections: ["Linear"], engine: .chatgpt)
        open.enqueueActCard(try ActCardModelChatGPTTests.card())
        #expect(open.placeholder == Copy.Act.Conversation.placeholderCard)
        let withheld = ActSanitiserReport(withheld: [.linkNotFromYou])
        #expect(Copy.Act.sanitising(withheld, engine: .chatgpt).isEmpty)
        #expect(Copy.Act.sanitising(withheld) == [Copy.Act.nothingRemoved])
        #expect(Copy.Act.sanitising(ActSanitiserReport(), engine: .chatgpt) == [Copy.Act.nothingRemoved])
    }

    /// The footer never names ⌘⏎ on a withheld card, so it is never spoken.
    @Test func theFooterNeverNamesCommandReturn() {
        let withheld = Copy.footer(Self.chat(withheld: true)) ?? ""
        let open = Copy.footer(Self.chat(withheld: false)) ?? ""
        #expect(!withheld.contains("⌘⏎"))
        #expect(open.contains("⌘⏎ Approve"))
    }
}
