//  ActAlways.swift — whether a held call of an act conversation may go without
//  its preview (the owner's block of 2026-11-12; the build spec §0.4 and §6;
//  DESIGN decision 264; THREAT-MODEL T24, T38).
//
//  **This is what runs with nobody reading.** The user sets a tool to Always
//  allow — in Settings › Connections, or with the preview's button — and a write
//  of that tool then goes on Glint's own answer, with the sanitised values,
//  only while every guard holds at the moment it is held. Any one that fails
//  shows the preview, saying why:
//
//    1. Glint's own rules asked about the call (`askedByGlint`): a call of a
//       tool the CLI should have run unasked was asked about by someone else's
//       rule — an organisation's ask — and **is never sent without a press**,
//       whatever the user set (constraint 4);
//    2. the request is exactly the measured shape, on a Mac with no managed
//       policy (`ActRules.autoVerdict` [Engines], as App maps it);
//    3. the tool's rule is Always allow;
//    4. no fixed value holds a web or email address (`ActProposal
//       .frozenAddresses`): a link or an address the card shows read-only —
//       asked before the report, which counts the same link, so the card
//       says which it is;
//    5. the sanitiser found nothing at all, and every value is plain text —
//       the fixed values too, read and never rewritten (`ActSanitiser
//       .sanitise(_:sentSelection:typedPrompt:)`, the act review's
//       AC-FROZEN-SANITISE);
//    6. the popover is still live — no Esc, close, `resignKey` or sleep;
//    7. no held call of this user message was turned down — a change typed,
//       Cancel, or a card left past its timeout: a selection that steered
//       Claude into one call steers the next (the act review's AC-DECLINE);
//    8. fewer than three writes went unread for this user message: a selection
//       that steers Claude into a mass write sends three at most (T38).
//
//  **What it does not guard: where the call goes.** A destination or an id
//  Claude chose — a Slack user's id that makes `slack_send_message` a direct
//  message, a channel shared with another organisation, the id of an issue
//  `save_issue` then updates — goes unread under the tool's rule like any
//  other value, unless it is a web or email address (guard 4) or something
//  the sanitiser counts, such as an issue key (guard 5). Which tools may do
//  that is the user's per-tool choice, as in Claude (THREAT-MODEL T38; the act
//  review's AC-RECIPIENT).
//
//  This value decides; App runs it (`ActWiring.holdArrived`), and stores a rule
//  only once the call the press approved has gone (`.callEnded(.sent)`).

import Foundation
import GlintCore

public enum ActAlways {
    /// The most writes that go unread for one user message.
    public static let maxUnreadPerMessage = 3

    /// Everything the guard reads, at the moment the call is held and sanitised.
    public struct Facts: Sendable, Equatable {
        /// The tool's rule as it stands: the user's, or its kind's default
        /// (`ActToolRules.rule`).
        public var rule: ActToolRule
        /// `ActReady.askedByGlint` [Engines].
        public var askedByGlint: Bool
        public var requestShape: ActAuto.RequestShape
        public var report: ActSanitiserReport
        /// Every URL and address in the fixed leaves (`ActProposal.frozenAddresses`).
        public var frozenAddresses: [String]
        /// No Esc, close, `resignKey` or sleep since the conversation began.
        public var invocationLive: Bool
        /// A held call of this message was changed, cancelled or left to
        /// expire (`ActConversationModel.turnedDownThisTurn`).
        public var turnedDownThisTurn: Bool
        /// Writes that went unread for this user message so far.
        public var unreadThisTurn: Int

        public init(rule: ActToolRule, askedByGlint: Bool, requestShape: ActAuto.RequestShape,
                    report: ActSanitiserReport, frozenAddresses: [String], invocationLive: Bool,
                    turnedDownThisTurn: Bool, unreadThisTurn: Int)
        {
            self.rule = rule
            self.askedByGlint = askedByGlint
            self.requestShape = requestShape
            self.report = report
            self.frozenAddresses = frozenAddresses
            self.invocationLive = invocationLive
            self.turnedDownThisTurn = turnedDownThisTurn
            self.unreadThisTurn = unreadThisTurn
        }
    }

    /// The guard, in the file header's order: the first that fails shows the
    /// preview. It answers as `ActAuto` does, so App has one switch.
    public static func verdict(_ facts: Facts) -> ActAuto.Verdict {
        guard facts.askedByGlint else { return .showCard(.askedElsewhere) }
        switch facts.requestShape {
        case .managedPolicy: return .showCard(.managedPolicy)
        case let .showCard(reason): return .showCard(.cliReason(reason))
        case .measured: break
        }
        guard facts.rule == .allow else { return .showCard(.noRule) }
        guard facts.frozenAddresses.isEmpty else { return .showCard(.addressHeld) }
        // A withheld step (acting with ChatGPT, M4) is never clean, so guard 5
        // refuses it too; this says so on its own, so it stays refused if what
        // `isClean` counts ever changes.
        guard !facts.report.isWithheld else { return .showCard(.withheld) }
        guard facts.report.isClean else { return .showCard(.sanitiserFoundSomething) }
        guard facts.invocationLive else { return .showCard(.invocationEnded) }
        guard !facts.turnedDownThisTurn else { return .showCard(.turnedDown) }
        guard facts.unreadThisTurn < maxUnreadPerMessage else { return .showCard(.tooMany) }
        return .allow
    }

    // MARK: - On the preview

    /// Whether pressing `Always allow` on `card` approves its call: a live
    /// preview that offers it, Ready, nothing the last ⌘⏎ would refuse, and a
    /// press `ActRules.keyMayCommit` [Engines] lets through — the rule ⌘⏎ is
    /// judged by. **It approves this call as a press**, with the card's values
    /// as they stand; the rule follows only once the call has gone.
    public static func pressApproves(card: ActCardModel, keyMayCommit: Bool) -> Bool {
        card.style == .typed && !card.isSuperseded && card.status == .ready && card.alwaysAllowOffered
            && card.withheld == nil && card.commitProblem == nil && keyMayCommit
    }
}
