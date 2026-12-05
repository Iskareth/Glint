//  ActAuto.swift — whether an act may go without the Review card (M8 design
//  §0.6; the act-mode threat-model review's S3, S12, P2, S19).
//
//  Manual is the card, every time. Auto sends what the values turn wrote, as
//  the user, with nobody reading it first — residue sentence 6 — so it goes
//  only while **every** guard holds at the moment of the act, and any one
//  that fails shows the card instead, saying why:
//
//    1. the action asks for auto (`ActBinding.mode`, a request only);
//    2. it is bound to a **known table** — never a learned tool;
//    3. an opt-in set in Settings, kept outside `actions.json` and bound to a
//       digest of the binding, still covers it (`ActAutoOptIn.covers`), so an
//       edited or copied binding is manual again;
//    4. a send-class tool (`ActKnownTable.sendsAtOnce`) also had the second
//       confirmation, "Sends without review to <label> as you";
//    5. no Claude Code managed policy is on this Mac — its own `ask` looks
//       exactly like Glint's on the wire (S19) — and
//    6. the request is exactly the measured shape of Glint's own ask rule;
//       any other reason is shown verbatim (constraint 4). Both come from
//       GlintEngines' `ActRules.autoVerdict`, asked at every Ready
//       (`ActReady.autoVerdict`): auto goes **only** on `.mayAllow`;
//    7. the sanitiser found nothing at all and every value is plain text
//       (`ActSanitiserReport.isClean`);
//    8. the invocation is still live — no Esc, close, `resignKey`, sleep or
//       selection change since the chip was pressed — and the user has not
//       started editing the card, which is a review under way;
//    9. no auto act on this action in the last ten seconds.
//
//  GlintUI cannot import GlintEngines (ARCHITECTURE §2.1 rule 4), so App maps
//  `ActRules.AutoVerdict` into `RequestShape` with an exhaustive switch —
//  `.mayAllow` to `.measured` and nothing else to it (`ActWiringGrepTests`)
//  — and passes the rest as plain facts. This value decides; App runs it.

import Foundation
import GlintCore

public enum ActAuto {
    /// `ActRules.AutoVerdict` [Engines], as App hands it over — GlintCore's
    /// `ActRequestShape` since lane N of acting with ChatGPT (2026-12-01), so
    /// every engine's request reaches the card, Always allow and auto in the
    /// same words, the same three cases as ever:
    ///   - `.measured` — `.mayAllow`: exactly the shape L4 measured for
    ///     Glint's own ask rule, on a Mac with no managed policy;
    ///   - `.showCard(reason:)` — an organisation's ask, a request that needs
    ///     a person, anything unmeasured: the CLI's reason, verbatim;
    ///   - `.managedPolicy(reason:)` — Claude Code's managed settings are on
    ///     this Mac, and their ask cannot be told from Glint's: with the
    ///     CLI's own reason, verbatim, when it gave one other than the
    ///     measured shape (constraint 4; the M8 review's CARD-1).
    public typealias RequestShape = ActRequestShape

    /// Everything the guard reads, at the moment both the values and the
    /// bound call are ready.
    public struct Facts: Sendable, Equatable {
        /// What the action asks for (`ActBinding.mode`).
        public var requestedMode: ActMode
        /// The binding's table; `nil` for a learned tool.
        public var knownTable: ActKnownTable?
        /// An opt-in kept outside `actions.json` covers this binding, as it
        /// is now (`ActAutoOptIn.covers`).
        public var optInCovers: Bool
        /// That opt-in carries the send-class confirmation.
        public var sendConfirmed: Bool
        /// What the sanitiser did to the values.
        public var report: ActSanitiserReport
        /// No Esc, close, `resignKey`, sleep or selection change since the
        /// chip was pressed.
        public var invocationLive: Bool
        /// The user changed a field of the card before the Ready came: they
        /// are reviewing it, and auto sends neither their words nor the ones
        /// they changed.
        public var userEdited: Bool
        /// How long since the last auto act on this action; `nil` for never.
        public var sinceLastAuto: Duration?
        public var requestShape: RequestShape

        public init(requestedMode: ActMode, knownTable: ActKnownTable?, optInCovers: Bool, sendConfirmed: Bool,
                    report: ActSanitiserReport, invocationLive: Bool, userEdited: Bool, sinceLastAuto: Duration?,
                    requestShape: RequestShape)
        {
            self.requestedMode = requestedMode
            self.knownTable = knownTable
            self.optInCovers = optInCovers
            self.sendConfirmed = sendConfirmed
            self.report = report
            self.invocationLive = invocationLive
            self.userEdited = userEdited
            self.sinceLastAuto = sinceLastAuto
            self.requestShape = requestShape
        }
    }

    /// Why the card is shown — the first guard that failed.
    public enum Why: Sendable, Equatable {
        /// The action is manual: the card is simply how it runs.
        case manualAsked
        /// A learned tool is manual only (§0.3).
        case learnedTool
        /// No opt-in covers the binding as it is now — never set, or the
        /// binding changed since.
        case notOptedIn
        /// A send-class tool without the second confirmation.
        case sendNotConfirmed
        /// Claude Code's managed policy is on this Mac (S19).
        case managedPolicy
        /// The request was not the measured shape: the CLI's reason.
        case cliReason(String)
        /// The sanitiser removed, kept, neutralised, stripped or capped
        /// something, or a value is not plain text (`markupHeld`).
        case sanitiserFoundSomething
        /// The invocation ended before the act could go.
        case invocationEnded
        /// The user started editing the card.
        case userEdited
        /// An auto act on this action less than ten seconds ago.
        case tooSoon

        // A conversation's Always allow (`ActAlways`; the build spec §0.4, §6).

        /// The tool is not set to Always allow: the preview is simply how it
        /// runs.
        case noRule
        /// Someone else's rule asked about this call — the tool runs unasked
        /// by Glint's own, so an organisation's ask or a managed hook did
        /// (constraint 4): never without a press.
        case askedElsewhere
        /// A fixed value — a recipient, a link, a webhook — holds a web or
        /// email address, which the card shows read-only.
        case addressHeld
        /// A held call of this message was changed, cancelled or left to
        /// expire: a review under way, or a call the user did not want.
        case turnedDown
        /// Three writes already went unread for this message (T38).
        case tooMany
        /// The step has no approve path at all (acting with ChatGPT's withheld
        /// rule, `ActSanitiserReport.isWithheld`): never unread, never
        /// approved; the card says why in place of Approve.
        case withheld
    }

    public enum Verdict: Sendable, Equatable {
        /// Every guard holds: allow without the card.
        case allow
        /// The card, and why.
        case showCard(Why)
    }

    /// The least time between two auto acts on one action (§0.6).
    public static let minimumSpacing: Duration = .seconds(10)

    /// The guard, in the file header's order: the first that fails shows the
    /// card.
    public static func verdict(_ facts: Facts) -> Verdict {
        guard facts.requestedMode == .auto else { return .showCard(.manualAsked) }
        guard let table = facts.knownTable else { return .showCard(.learnedTool) }
        guard facts.optInCovers else { return .showCard(.notOptedIn) }
        if table.sendsAtOnce, !facts.sendConfirmed { return .showCard(.sendNotConfirmed) }
        if let why = sharedGuards(requestShape: facts.requestShape, report: facts.report,
                                  invocationLive: facts.invocationLive, userEdited: facts.userEdited,
                                  sinceLastAuto: facts.sinceLastAuto)
        {
            return .showCard(why)
        }
        return .allow
    }

    /// The guards 5–9 above, the first that fails: what anything going without a
    /// card must also pass, a typed act's Always allow among them (`ActAlways`).
    public static func sharedGuards(requestShape: RequestShape, report: ActSanitiserReport, invocationLive: Bool,
                                    userEdited: Bool, sinceLastAuto: Duration?) -> Why?
    {
        switch requestShape {
        case .managedPolicy: return .managedPolicy
        case let .showCard(reason): return .cliReason(reason)
        case .measured: break
        }
        guard report.isClean else { return .sanitiserFoundSomething }
        guard invocationLive else { return .invocationEnded }
        guard !userEdited else { return .userEdited }
        if let since = sinceLastAuto, since < minimumSpacing { return .tooSoon }
        return nil
    }
}
