//  SelfTestCopyTests.swift — DESIGN §9.5, string for string.

import Foundation
import GlintCore
@testable import GlintUI
import Testing

@Test func aPassReportsBothTimings() {
    let report = SelfTestReport(outcome: .passed, firstToken: .milliseconds(843), total: .milliseconds(1021),
                                simulated: false)
    let message = SelfTestCopy.message(for: report, engine: .claude)
    #expect(message.title == "Claude works")
    #expect(message.detail == "First word in 0.84 s, whole answer in 1.02 s, on a warm engine.")
    #expect(!message.isFailure)
}

/// A replayed run must never read as a measurement (`Engine.isSimulated`).
@Test func aReplayedRunSaysSo() {
    let report = SelfTestReport(outcome: .passed, firstToken: .milliseconds(700), total: .seconds(1),
                                simulated: true)
    #expect(SelfTestCopy.message(for: report, engine: .claude).detail.hasSuffix(
        "These timings are replayed from a recording, not measured."
    ))
}

@Test func anotherAnswerIsNotAFailure() {
    let report = SelfTestReport(outcome: .unexpectedAnswer, firstToken: .milliseconds(900),
                                total: .milliseconds(1500), simulated: false)
    let message = SelfTestCopy.message(for: report, engine: .claude)
    #expect(message.title == "Claude answered, but not as asked")
    #expect(!message.isFailure)
    #expect(message.detail.hasSuffix("First word in 0.90 s, whole answer in 1.50 s, on a warm engine."))
}

@Test(arguments: [
    (EngineStatus.notInstalled, "Claude isn't installed"),
    (EngineStatus.notSignedIn, "Claude isn't signed in"),
    (EngineStatus.error("claude auth status did not answer."), "Claude's status check failed"),
])
func notReadyNamesWhatIsMissing(status: EngineStatus, title: String) {
    let message = SelfTestCopy.message(for: SelfTestReport(outcome: .notReady(status), simulated: false),
                                       engine: .claude)
    #expect(message.title == title)
    #expect(message.isFailure)
}

/// M6a: the result is a row in Settings › AI, under the engine's card (D23),
/// so a missing install or sign-in points at that card — not at "Open Glint",
/// which the user is already in.
@Test func notReadyPointsAtTheCardAbove() {
    func detail(_ status: EngineStatus) -> String {
        SelfTestCopy.message(for: SelfTestReport(outcome: .notReady(status), simulated: false), engine: .claude).detail
    }
    #expect(detail(.notInstalled) == "Its card above shows how to install it.")
    #expect(detail(.notSignedIn) == "Its card above shows how to sign in.")
}

/// A failure says what the error row would have said for the same kind, so
/// the two surfaces never disagree about what went wrong.
@Test func aFailureUsesTheErrorRowsSentence() {
    let error = EngineError(kind: .invariantFailed, message: "init reported a tool")
    let message = SelfTestCopy.message(for: SelfTestReport(outcome: .failed(error), simulated: false),
                                       engine: .claude)
    #expect(message.title == "Claude self-test failed")
    #expect(message.detail == "Claude engine needs attention.")
    #expect(message.isFailure)
}

@Test func secondsHaveTwoDecimals() {
    #expect(SelfTestCopy.seconds(.milliseconds(1200)) == "1.20 s")
    #expect(SelfTestCopy.seconds(.microseconds(655_400)) == "0.66 s")
}
