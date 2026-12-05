//  CodexActSession+Map.swift — X0's Codex-shaped values in the seam's words,
//  in one place (the ChatGPT act build plan's §4: "X1 maps X0's enums to the
//  seam's types in one place"). `CodexActMapTests` holds every row.
//
//  Two rules every row keeps:
//  - **Only XA-6's evidence trips the breaker.** A breaker verdict maps to
//    `.progressWithoutAllow` or `.ranWithoutApproval`, the two violations
//    whose `breakerReason` is set for ChatGPT. Every "may have happened"
//    (D8's differing arguments among them) maps to a violation with no
//    breaker reason: the act ends, acting stays on.
//  - **A must-stop never trips**: it refuses, and the session records the
//    version pause (D11).

import Foundation
import GlintCore

extension CodexActSession {
    // MARK: - Evidence

    /// A breaker verdict (XA-6): the two violations that trip ChatGPT's
    /// breaker.
    static func violation(for kind: CodexActEvidence.Breaker) -> ActViolation {
        switch kind {
        case .progressWithoutAllow: .progressWithoutAllow
        case .ranWithoutApproval: .ranWithoutApproval
        }
    }

    /// Any ledger verdict, as the conversation's last word reads it. "May
    /// have happened" never trips (D8, the owner's answer of 2026-12-02):
    /// differing arguments, a Cancel that did not end cleanly and an allowed
    /// call with no end are `endedAfterAllow`, each with its own label; an
    /// unanswered call that ended in a way Glint cannot read is
    /// `unansweredCall` (the lead's answer of 2026-12-03 to X0's third open
    /// question).
    static func violation(for evidence: CodexActEvidence) -> ActViolation {
        switch evidence {
        case let .breaker(kind):
            violation(for: kind)
        case let .mayHaveHappened(reason, _):
            switch reason {
            case .argumentsDiffer: .endedAfterAllow("argumentsDiffer")
            case .cancelledUnclean: .endedAfterAllow("cancelledUnclean")
            case .allowedWithoutEnd: .endedAfterAllow("allowedWithoutEnd")
            case .endedUnclearly: .unansweredCall
            }
        }
    }

    // MARK: - Refusals

    /// Read mode's stop, as an act's refusal. The reason is Glint's own
    /// words, never the server's (`CodexStop`).
    static func refusal(for stop: CodexStop) -> ActRefusal {
        switch stop {
        case .cliChanged, .toolInAnswer, .unknownItem: .cliChanged
        case let .safety(reason), let .managed(reason): .unexpectedSetup(reason)
        }
    }

    /// A must-stop's refusal (D11). The session records the pause beside it;
    /// none of these trips the breaker.
    static func refusal(for reason: CodexActMustStop) -> ActRefusal {
        switch reason {
        case .connectorlessTool, .noAppContext, .configChanged: .cliChanged
        case .approvalLabelsMissing: .unexpectedRequest("approval labels")
        case .unknownItem: .protocolDrift("unknownItem")
        }
    }

    /// A gate's refusal (0a–0d). A file parameter and a path value are both
    /// a file from the Mac (T41 (1), (2)); a tool not in the start list and a
    /// second link end the act as a setup Glint did not see at its start.
    static func refusal(for gate: CodexActGateRefusal) -> ActRefusal {
        switch gate {
        case .fileFromMac, .pathValue: .fileFromMac
        case .notInCatalogue: .unexpectedSetup("a tool the act's start did not list")
        case .secondLink: .unexpectedSetup("a second link for one connection")
        }
    }

    /// Whether a gate's refusal ends the act (0c, 0d) or turns the one call
    /// down and lets the turn go on (0a, 0b).
    static func endsTheAct(_ gate: CodexActGateRefusal) -> Bool {
        switch gate {
        case .fileFromMac, .pathValue: false
        case .notInCatalogue, .secondLink: true
        }
    }

    // MARK: - The card's shape (D5, I3)

    /// How Codex asked, in no engine's words: on a workspace plan always
    /// the managed shape, so no stored rule answers a write (I3, D10);
    /// otherwise `.measured` only for exactly the request keys 708 records,
    /// and until then the card with Always allow off (D5).
    static func requestShape(plan: CodexActPlan, requestKeys: Set<String>,
                             measured: Set<String>? = CodexActWire.Measured.requestKeys) -> ActRequestShape
    {
        if plan == .workspace { return .managedPolicy(reason: nil) }
        if let measured, requestKeys == measured { return .measured }
        return .showCard(reason: "")
    }

    // MARK: - Discovery

    /// One `DiscoveredServer` per connector **name**, its tools by name —
    /// never an id or an address (Design §4.1). None is bindable: a chip is
    /// Claude's. Built from the act's catalogue, which holds the user's own
    /// apps only (decision A), so a built-in or left-out app never shows in
    /// Connections.
    static func discovered(_ catalogue: CodexActCatalogue) -> [DiscoveredServer] {
        var byConnection: [String: [String]] = [:]
        for tool in catalogue.tools.values {
            byConnection[tool.connection, default: []].append(tool.name)
        }
        return byConnection.keys.sorted().map { name in
            DiscoveredServer(name: name, status: "connected", tools: (byConnection[name] ?? []).sorted(),
                             bindable: false)
        }
    }

    // MARK: - A turn's end

    /// `turn/completed`'s status: completed or interrupted is an answer —
    /// or `.maxTurns` when Glint stopped the turn at its call bound — and
    /// failed an error. Codex's error text is never repeated.
    static func turnEnd(status: String?, stoppedAtBound: Bool) -> ActTurnEnd {
        if stoppedAtBound { return .maxTurns }
        switch status {
        case "completed", "interrupted": return .answered
        default: return .error(nil)
        }
    }

    /// The reply a completed call's `result` shows, inert: its text
    /// contents, joined. Too long to show past 50,000 characters, as
    /// Claude's (L4a); the reply is then never quoted.
    static func reply(of result: JSONValue?) -> (text: String?, tooLong: Bool) {
        guard let content = result?["content"]?.arrayValue else { return (nil, false) }
        let texts = content.compactMap { $0["type"]?.stringValue == "text" ? $0.text("text") : nil }
        guard !texts.isEmpty else { return (nil, false) }
        let joined = texts.joined(separator: "\n")
        return joined.count > 50000 ? (nil, true) : (joined, false)
    }
}

/// What runs is what was previewed (M3): an Allow for a held call is written
/// only for the card's own values — the item's `arguments`, every leaf fixed
/// — under a token for this process, this request and exactly those values.
enum CodexActEquality {
    static func mayAllow(_ token: ActRules.CommitToken, values: JSONValue, ready: ActReady, arguments: JSONValue,
                         epoch: Int) -> Bool
    {
        guard ActRules.sameJSON(values, arguments) else { return false }
        guard let expected = ActRules.token(for: ready, values: arguments), expected == token else { return false }
        return ActRules.mayCommit(token, values: values, epoch: epoch, waiting: ready.requestID)
    }
}
