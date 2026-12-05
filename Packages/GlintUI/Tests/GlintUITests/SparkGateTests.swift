//  SparkGateTests.swift — when a selection may raise the spark (D20, LD5),
//  and how often a dropped gesture may re-check the engine.

import GlintCore
import Testing
@testable import GlintUI

private let ready = EngineStatus.ready(Account(email: "a@example.com", plan: "max"))

private func verdict(paused: Bool = false, trusted: Bool = true, registered: Bool = true,
                     status: EngineStatus? = ready) -> SparkGate.Verdict
{
    SparkGate.verdict(paused: paused, trusted: trusted, engineRegistered: registered, engineStatus: status)
}

@Test func aReadyEngineAllowsTheSpark() {
    #expect(verdict() == .allowed)
}

@Test func pausedTurnsItOff() {
    #expect(verdict(paused: true) == .off(.paused))
    // The pause is the user's own choice and wins over every other reason.
    #expect(verdict(paused: true, trusted: false, registered: false, status: .notInstalled) == .off(.paused))
}

@Test func untrustedTurnsItOff() {
    #expect(verdict(trusted: false) == .off(.untrusted))
}

@Test func noEngineTurnsItOff() {
    #expect(verdict(registered: false, status: nil) == .off(.noEngine))
}

@Test func notInstalledTurnsItOff() {
    #expect(verdict(status: .notInstalled) == .off(.engineNotInstalled))
}

@Test func notSignedInTurnsItOff() {
    #expect(verdict(status: .notSignedIn) == .off(.notSignedIn))
}

@Test func anUnknownStatusKeepsTheSpark() {
    #expect(verdict(status: nil) == .allowed)
}

/// A check that failed — a CLI that errored once, a slow login shell — must
/// not hide the spark for hours (D20).
@Test func anErrorKeepsTheSpark() {
    #expect(verdict(status: .error("claude auth status did not answer.")) == .allowed)
}

@Test func onlyTheEnginesOwnStateAsksForARecheck() {
    #expect(SparkGate.asksForRecheck(.off(.engineNotInstalled)))
    #expect(SparkGate.asksForRecheck(.off(.notSignedIn)))
    for verdict: SparkGate.Verdict in [.allowed, .off(.paused), .off(.untrusted), .off(.noEngine)] {
        #expect(!SparkGate.asksForRecheck(verdict), "\(verdict)")
    }
}

@Test func aClaudeRecheckIsDueAfterThirtySeconds() {
    let start = ContinuousClock.now
    #expect(SparkGate.recheckDue(last: nil, now: start, engine: .claude))
    #expect(!SparkGate.recheckDue(last: start, now: start.advanced(by: .seconds(29)), engine: .claude))
    #expect(SparkGate.recheckDue(last: start, now: start.advanced(by: .seconds(30)), engine: .claude))
}

/// A ChatGPT status check starts `codex app-server`, which stays about 60 s.
@Test func aChatGPTRecheckIsRare() {
    let start = ContinuousClock.now
    #expect(SparkGate.recheckInterval(for: .chatgpt) == .seconds(300))
    #expect(!SparkGate.recheckDue(last: start, now: start.advanced(by: .seconds(30)), engine: .chatgpt))
    #expect(!SparkGate.recheckDue(last: start, now: start.advanced(by: .seconds(299)), engine: .chatgpt))
    #expect(SparkGate.recheckDue(last: start, now: start.advanced(by: .seconds(300)), engine: .chatgpt))
    #expect(SparkGate.recheckDue(last: nil, now: start, engine: .chatgpt))
}
