//  SelfTestReport.swift — what "Run self-test" found (PLAN §3.6, M3).
//
//  A value in GlintCore so that `EngineSelfTest` [Engines], which produces it,
//  and `Copy` [UI], which says it, depend on it and not on each other
//  (ARCHITECTURE §2.1).

import Foundation

public struct SelfTestReport: Sendable, Equatable {
    public enum Outcome: Sendable, Equatable {
        /// The engine answered, and with what it was asked for.
        case passed
        /// The engine answered, but not with the expected word. The pipe
        /// works; the model chose to say something else.
        case unexpectedAnswer
        /// The engine is not installed, not signed in, or its status command
        /// failed. No turn was attempted.
        case notReady(EngineStatus)
        /// The turn ended in an error — `invariantFailed` included, which is
        /// the G1 check refusing to send.
        case failed(EngineError)
    }

    public var outcome: Outcome
    /// From writing the request to the first delta, against a process that
    /// was already warm.
    public var firstToken: Duration?
    /// From writing the request to the end of the turn.
    public var total: Duration?
    /// True when the engine replays a recording, so a replayed timing is never
    /// mistaken for a measured one.
    public var simulated: Bool

    public init(outcome: Outcome, firstToken: Duration? = nil, total: Duration? = nil, simulated: Bool) {
        self.outcome = outcome
        self.firstToken = firstToken
        self.total = total
        self.simulated = simulated
    }

    public var passed: Bool { outcome == .passed }
}
