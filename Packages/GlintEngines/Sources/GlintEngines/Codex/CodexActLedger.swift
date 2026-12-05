//  CodexActLedger.swift — what each of an act's ChatGPT calls has done, and
//  what that is evidence of (the ChatGPT act build plan's X0.7).
//
//  A value with no process: the session (lane X1) feeds it what Codex said
//  and what Glint answered, in wire order, and reads back a verdict. Per item
//  id a call moves `announced → asked → (allowedByPress | allowedByRule |
//  cancelled) → completed | failed`; one of Codex's own resource tools is
//  `resourceRead` and is never evidence (option A).
//
//  Two kinds of verdict, kept apart on purpose:
//  - **breaker evidence** (XA-6): something ran that Glint never allowed —
//    a call's progress or result without an Allow (after a Cancel too), or
//    a web search, an image, a command or a file change that completed. It
//    trips the breaker for ChatGPT acting.
//  - **"may have happened"** (T42 (3)): the act ends telling the user to
//    check the app, and acting stays on — a call that ran with other
//    arguments than the ones previewed (D8, the owner 2026-12-02: "the
//    damage already happened"), a Cancel that did not end cleanly, an
//    allowed call with no end when the act ends, a call that ended in a way
//    Glint cannot read.
//
//  Codex-shaped: the stream-json `CallLedger` is left alone. Holds the
//  previewed arguments in memory only, as the card does; never logs them.

import Foundation
import GlintCore

/// What a call's record is evidence of.
enum CodexActEvidence: Sendable, Equatable {
    /// Trips ChatGPT acting's breaker (XA-6).
    case breaker(Breaker)
    /// Ends the act saying the change may have happened, with the connection
    /// to check when the ledger knows it; never trips the breaker.
    case mayHaveHappened(MayHaveHappened, connection: String?)

    enum Breaker: String, Sendable, CaseIterable {
        /// `item/mcpToolCall/progress` for a call never answered Allow.
        case progressWithoutAllow
        /// A result, or a completed status, for a call never answered Allow;
        /// or a web search, an image, a command or a file change completed.
        case ranWithoutApproval
    }

    enum MayHaveHappened: String, Sendable, CaseIterable {
        /// It completed with arguments that are not the previewed ones (D8).
        case argumentsDiffer
        /// Answered Cancel, it ended failed with no result but not exactly
        /// with Codex's cancel text (a result or `completed` is a trip).
        case cancelledUnclean
        /// Answered Allow, it had not ended when the act did.
        case allowedWithoutEnd
        /// Never answered, it failed with a text that is not one of Codex's
        /// own for a call that never left.
        case endedUnclearly
    }

    var tripsBreaker: Bool {
        if case .breaker = self { return true }
        return false
    }
}

struct CodexActLedger: Sendable, Equatable {
    /// At most this many app calls per user message (design §5.5); the next
    /// is never allowed and the turn ends.
    static let maxCallsPerMessage = 12

    enum Stage: Sendable, Equatable {
        case announced
        case asked
        case allowedByPress
        case allowedByRule
        case cancelled
        case completed
        case failed
        case resourceRead
    }

    enum Answer: Sendable, Equatable {
        case allowedByPress
        case allowedByRule
        case cancelled
    }

    private struct Entry: Sendable, Equatable {
        var stage: Stage
        let connection: String?
        /// The arguments the card was built from: the item's at announcement.
        let previewed: JSONValue?
        var answer: Answer?

        var allowed: Bool { answer == .allowedByPress || answer == .allowedByRule }
    }

    private var entries: [String: Entry] = [:]
    /// Item ids, in the order Codex announced them.
    private var order: [String] = []
    private(set) var callsThisMessage = 0

    init() {}

    // MARK: - What happened

    /// A new user message: its calls are counted afresh.
    mutating func newMessage() {
        callsThisMessage = 0
    }

    /// An app call's `item/started`. False when it is beyond this message's
    /// bound: the session never allows it and ends the turn. Announcing an
    /// item twice changes nothing.
    @discardableResult
    mutating func announce(_ call: CodexActCall) -> Bool {
        guard entries[call.itemID] == nil else { return callsThisMessage <= Self.maxCallsPerMessage }
        entries[call.itemID] = Entry(stage: .announced, connection: call.connection, previewed: call.arguments)
        order.append(call.itemID)
        callsThisMessage += 1
        return callsThisMessage <= Self.maxCallsPerMessage
    }

    /// Codex asked about `itemID`. False when it is not an announced call
    /// that has not been asked about yet: a second request, or one for an
    /// item Glint never saw, ends the act.
    mutating func asked(_ itemID: String) -> Bool {
        guard entries[itemID]?.stage == .announced else { return false }
        entries[itemID]?.stage = .asked
        return true
    }

    /// Glint answered the question about `itemID`. False when there was no
    /// open question about it.
    @discardableResult
    mutating func answered(_ itemID: String, _ answer: Answer) -> Bool {
        guard entries[itemID]?.stage == .asked else { return false }
        entries[itemID]?.answer = answer
        entries[itemID]?.stage = switch answer {
        case .allowedByPress: .allowedByPress
        case .allowedByRule: .allowedByRule
        case .cancelled: .cancelled
        }
        return true
    }

    /// One of Codex's own resource tools (`CodexActItemClass.resourceEnd`):
    /// its progress and its result are never evidence.
    mutating func markResourceRead(_ itemID: String) {
        if entries[itemID] == nil { order.append(itemID) }
        entries[itemID] = Entry(stage: .resourceRead, connection: nil, previewed: nil)
    }

    /// `item/mcpToolCall/progress`: evidence for a call never answered Allow.
    mutating func progress(_ itemID: String) -> CodexActEvidence? {
        guard let entry = entries[itemID] else { return .breaker(.progressWithoutAllow) }
        if entry.stage == .resourceRead || entry.allowed { return nil }
        return .breaker(.progressWithoutAllow)
    }

    /// An app call's `item/completed`.
    mutating func completed(_ call: CodexActCall) -> CodexActEvidence? {
        let entry = entries[call.itemID]
        if entry?.stage == .resourceRead { return nil }
        if entry == nil { order.append(call.itemID) }
        let connection = entry?.connection ?? call.connection
        var ended = entry ?? Entry(stage: .announced, connection: call.connection, previewed: nil)
        ended.stage = call.status == "completed" ? .completed : .failed
        entries[call.itemID] = ended

        let neverLeft = !call.hasResult && call.errorText.map(CodexActWire.Ended.preDispatchTexts.contains) == true
        switch entry?.answer {
        case .allowedByPress, .allowedByRule:
            if neverLeft { return nil }
            // D8: absent arguments are no evidence; the comparison is
            // canonical, never raw bytes.
            guard let ran = call.arguments else { return nil }
            guard let previewed = entry?.previewed, ActRules.sameJSON(previewed, ran) else {
                return .mayHaveHappened(.argumentsDiffer, connection: connection)
            }
            return nil
        case .cancelled:
            // Answered Cancel is never Allow (PLAN §3.9): a result or a
            // completed status ran, whatever text it carries.
            if call.hasResult || call.status == "completed" { return .breaker(.ranWithoutApproval) }
            if neverLeft { return nil }
            let clean = call.status == "failed" && !call.hasResult && call.errorText == CodexActWire.Ended.cancelText
            return clean ? nil : .mayHaveHappened(.cancelledUnclean, connection: connection)
        case nil:
            if call.hasResult || call.status == "completed" { return .breaker(.ranWithoutApproval) }
            if neverLeft { return nil }
            return .mayHaveHappened(.endedUnclearly, connection: connection)
        }
    }

    /// Any other item's `item/completed` (`CodexActItemClass.tripwire`): a
    /// web search or an image that completed ran; a command or a file change
    /// ran when its status says `completed`.
    func completedOther(_ item: JSONValue) -> CodexActEvidence? {
        switch item.text("type") {
        case "webSearch", "imageGeneration":
            .breaker(.ranWithoutApproval)
        case "commandExecution", "fileChange":
            item.text("status") == "completed" ? .breaker(.ranWithoutApproval) : nil
        default:
            nil
        }
    }

    /// The act ends: an allowed call that has not ended may have happened.
    func atEnd() -> CodexActEvidence? {
        guard let first = openAllowed.first else { return nil }
        return .mayHaveHappened(.allowedWithoutEnd, connection: entries[first]?.connection)
    }

    // MARK: - What it knows

    /// The calls answered Allow that have not ended, in announcement order
    /// (I5): with one open, an end on a resource read says "may have
    /// happened" first.
    var openAllowed: [String] {
        order.filter { id in
            guard let entry = entries[id] else { return false }
            return entry.allowed && entry.stage != .completed && entry.stage != .failed
        }
    }

    func stage(of itemID: String) -> Stage? { entries[itemID]?.stage }

    func connection(of itemID: String) -> String? { entries[itemID]?.connection }

    /// The arguments a call's card was built from.
    func previewed(_ itemID: String) -> JSONValue? { entries[itemID]?.previewed }
}
