//  ActBreakerGuard.swift — an act session's breaker (the resilience design's
//  §5.5 and CA-14; the owner's O4 and O5 of 2026-11-26).
//
//  Before an act, a conversation or a learn spawns anything, the guard asks
//  the engine's kept trip (`ActBreakerStore` [Core]) whether acting is off:
//  it is while a trip holds, and only a Glint build whose breaker generation
//  for that engine is higher lifts it (`ActBreaker.holds`) — never a CLI
//  version, never another Glint build at the same generation. When an act
//  ends on evidence that a call ran that Glint never allowed, the guard
//  records the trip.
//
//  WHAT IS EVIDENCE (`ActViolation.tripsBreaker`). Claude Code reports no
//  progress for a call, so on Claude the evidence is a result: a
//  `tool_result` for a call Glint never answered with an allow that is not
//  the CLI's own measured denial (`resultWithoutAllow`, or
//  `unknownNonExecutionKind` when the CLI marked it with a word Glint has not
//  measured), or one for a call other than the allowed one, or one Glint
//  never saw (`foreignResult`). A
//  call that is out with nobody having asked Glint, a second call, an allowed
//  call that ended without its result — each "may have happened", none is a
//  sign that something ran unasked, and none trips. Learn's example call is
//  never allowed, so there a result that is not the CLI's own `dontAsk`
//  denial trips as `resultWithoutAllow` (`ActLearnOutcome.breakerEvidence`);
//  a call seen with no result, or a `can_use_tool` Glint denied, does not.
//
//  A call the provider ran on its side is evidence too (the safety-core
//  review's ACT-1): an assistant message's `server_tool_use`, `mcp_tool_use`,
//  any other `*_tool_use` or any `*_tool_result` (`ActRules.blocks(of:)`)
//  trips as `resultWithoutAllow` — an API-side search as much as a write
//  (T24's residue). Evidence the process writes while Glint ends it counts
//  whatever the act's word already said (ACT-2), and a call that ran in the
//  pre-flight, before any message of Glint's, trips too (ACT-3).
//
//  A result for a call Glint never allowed whose
//  `tool_result_meta.non_execution_kind` this build has never measured reads
//  "may have happened" (CA-13, `unknownNonExecutionKind`) and trips too: the
//  design has an unknown kind "feed the breaker", since the CLI's word for
//  why a call did not run is the only sign it did not. A Claude Code that
//  renamed a measured kind would therefore turn acting off until a Glint
//  update — accepted (lane A's judgement call, T42's residue). In learn the
//  same result is no denial at all, so it trips as `resultWithoutAllow`.
//
//  The session that runs this keeps nothing of the user's in it: the record
//  is a generation, a CLI version, a Glint build, a date and the schema word
//  of what tripped it. ChatGPT's act session (lane X) runs the same guard
//  with `engine: .chatgpt` and XA-6's evidence.

import Foundation
import GlintCore

extension ActViolation {
    /// The breaker's reason, when this is evidence that a call ran that Glint
    /// never allowed; `nil` for every other "may have happened".
    public var breakerReason: ActBreaker.Reason? {
        switch self {
        case .resultWithoutAllow: .resultWithoutAllow
        case .foreignResult: .foreignResult
        case .unknownNonExecutionKind: .unknownNonExecutionKind
        // XA-6's evidence, which ChatGPT's act session reads off Codex's
        // items: Claude's session never says either.
        case .progressWithoutAllow: .progressWithoutAllow
        case .ranWithoutApproval: .ranWithoutApproval
        case .secondCallAfterAllow, .withdrawnUnresolved, .withdrawnAfterAllow, .endedAfterAllow, .noResultAfterAllow,
             .unansweredCall:
            nil
        }
    }

    /// Whether this trips the breaker.
    public var tripsBreaker: Bool { breakerReason != nil }
}

/// One engine's breaker, as an act session runs it.
public struct ActBreakerGuard: Sendable {
    public let engine: EngineID
    let store: any ActBreakerStore
    /// This build's generation for `engine` (`ActBreaker.generation`).
    let generation: Int
    /// This Glint's build, kept in a trip for the owner.
    let glintBuild: String
    let date: @Sendable () -> Date

    public init(engine: EngineID, store: any ActBreakerStore, generation: Int, glintBuild: String,
                date: @escaping @Sendable () -> Date)
    {
        self.engine = engine
        self.store = store
        self.generation = generation
        self.glintBuild = glintBuild
        self.date = date
    }

    /// The breaker's refusal before anything spawns, or `nil` when acting
    /// may go on. A trip a raised generation no longer holds is removed
    /// here, and logged, so a later trip records afresh.
    public func refusal() -> ActRefusal? {
        guard let trip = store.trip(for: engine) else { return nil }
        if ActBreaker.holds(trip, generation: generation) {
            EngineLog.act.error("""
            acting with \(self.engine.rawValue, privacy: .public) is off: its breaker tripped at generation \
            \(trip.generation, privacy: .public) (\(trip.reason?.rawValue ?? "unknown", privacy: .public)); \
            this build's is \(self.generation, privacy: .public)
            """)
            return .breakerTripped
        }
        store.remove(for: engine)
        EngineLog.act.notice("""
        acting with \(self.engine.rawValue, privacy: .public) resumes: this build's breaker generation \
        \(self.generation, privacy: .public) is above the trip's \(trip.generation, privacy: .public)
        """)
        return nil
    }

    /// The act's last word was `violation`, on a CLI that named `cliVersion`:
    /// a trip is recorded when it is evidence a call ran unasked. Whether it
    /// tripped.
    @discardableResult
    public func observe(_ violation: ActViolation, cliVersion: String?) -> Bool {
        guard let reason = violation.breakerReason else { return false }
        let trip = ActBreaker.Trip(generation: generation, cliVersion: cliVersion, glintBuild: glintBuild,
                                   since: date(), reason: reason)
        store.record(trip, for: engine)
        EngineLog.act.error("""
        tripped the breaker for acting with \(self.engine.rawValue, privacy: .public) \
        (\(reason.rawValue, privacy: .public), generation \(self.generation, privacy: .public), \
        CLI \(trip.cliVersion ?? "unknown", privacy: .public)): acting stays off until a Glint build raises it
        """)
        return true
    }
}
