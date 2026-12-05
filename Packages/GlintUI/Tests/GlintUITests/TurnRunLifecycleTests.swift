//  TurnRunLifecycleTests.swift — one run's stream, attached or finishing in
//  the background (M5 lane C).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let t0 = ContinuousClock.now

private func live() -> TurnRunLifecycle {
    var life = TurnRunLifecycle()
    #expect(life.handle(.handedOver(at: t0)).isEmpty)
    return life
}

/// A background answer that stalls must still be ended, or it holds its
/// engine's lane for good — M4's deadline fired only while the popover said
/// Streaming.
@Test func detachedRunStillTimesOutAt20s() {
    var life = live()
    _ = life.handle(.detached)
    #expect(life.handle(.tick(t0 + .seconds(19))).isEmpty)
    #expect(life.handle(.tick(t0 + .seconds(20))) == [.interruptForTimeout])
    #expect(life.handle(.streamEnded) == [.finished(.incomplete(.timedOut))], "nothing for the popover")
}

@Test func noAppendAfterDetach() {
    var life = live()
    #expect(life.handle(.delta("Hello", at: t0)) == [.append("Hello")])
    _ = life.handle(.detached)
    #expect(life.handle(.delta(", Sam", at: t0)).isEmpty)
    #expect(life.handle(.done) == [.finished(.complete)])
    #expect(life.answer == "Hello, Sam", "everything is kept for recall")
}

@Test func anAttachedRunTimesOutIntoTheErrorRow() {
    var life = live()
    _ = life.handle(.delta("Partial", at: t0 + .seconds(5)))
    #expect(life.handle(.tick(t0 + .seconds(24))).isEmpty, "a delta re-arms the deadline")
    #expect(life.handle(.tick(t0 + .seconds(25))) == [.interruptForTimeout])
    let actions = life.handle(.done)
    #expect(actions.count == 2)
    guard case let .fail(error) = actions.first else {
        Issue.record("the error row")
        return
    }
    #expect(error.kind == .timedOut)
    #expect(actions.last == .finished(.incomplete(.timedOut)))
}

@Test func theDeadlineStartsAtTheHandOver() {
    var life = TurnRunLifecycle()
    #expect(life.handle(.tick(t0 + .seconds(60))).isEmpty, "a queued turn is not the engine's yet")
    _ = life.handle(.handedOver(at: t0 + .seconds(60)))
    #expect(life.handle(.tick(t0 + .seconds(79))).isEmpty)
    #expect(life.handle(.tick(t0 + .seconds(80))) == [.interruptForTimeout])
}

@Test func aFinishedAnswerGoesToResult() {
    var life = live()
    _ = life.handle(.delta("Done.", at: t0))
    #expect(life.handle(.done) == [.finish, .finished(.complete)])
    #expect(life.handle(.delta("late", at: t0)).isEmpty, "nothing after the end")
    #expect(life.answer == "Done.")
    #expect(life.outcome == .complete)
}

@Test func anEmptyAnswerGoesToError() {
    var life = live()
    _ = life.handle(.delta("  \n", at: t0))
    let actions = life.handle(.done)
    guard case let .fail(error) = actions.first else {
        Issue.record("the error row")
        return
    }
    #expect(error.kind == .emptyResult)
    #expect(actions.last == .finished(.incomplete(.emptyResult)))
}

@Test func aStoppedAnswerKeepsWhatArrived() {
    var life = live()
    _ = life.handle(.delta("Half", at: t0))
    #expect(life.handle(.stopRequested).isEmpty)
    #expect(life.handle(.streamEnded) == [.finish, .finished(.stopped)])

    var early = live()
    _ = early.handle(.stopRequested)
    let actions = early.handle(.streamEnded)
    guard case let .fail(error) = actions.first else {
        Issue.record("nothing arrived: the error row")
        return
    }
    #expect(error.kind == .emptyResult)
    #expect(actions.last == .finished(.stopped))
}

/// An error that arrives as the stop lands is the stop's: what arrived is
/// the answer, as M4's Esc made it.
@Test func anErrorAfterStopIsTheStop() {
    var life = live()
    _ = life.handle(.delta("Half", at: t0))
    _ = life.handle(.stopRequested)
    #expect(life.handle(.error(EngineError(kind: .processDied, message: ""))) == [.finish, .finished(.stopped)])
}

/// A refused turn's text came from a turn an engine stopped for a tool or
/// an approval (T19): it is dropped, even under a stop, and shown nowhere.
@Test func aRefusalDiscardsWhatArrivedEvenUnderAStop() {
    let refusal = EngineError(kind: .invariantFailed, message: "")
    var life = live()
    _ = life.handle(.delta("Leaked", at: t0))
    _ = life.handle(.stopRequested)
    #expect(life.handle(.error(refusal)) == [.fail(refusal), .finished(.incomplete(.invariantFailed))])
    #expect(life.answer.isEmpty)
}

/// A refusal is a refusal whatever its words (the 2026-11-29 fix round's
/// WORDS-OLDER): on a Claude Code older than every verified version a safety
/// refusal reads "How to update" (`.protocolDrift`). What it streamed is
/// dropped and nothing of it is recorded; the same kind from a turn that
/// merely failed — a retry's `max_output_tokens` — keeps what arrived.
/// Mutation: ask `discardsStreamedText(error.kind)` here, as before — red.
@Test func aRefusalInAnotherKindsWordsDiscardsWhatArrived() {
    let refusal = EngineError(kind: .protocolDrift, message: "", isRefusal: true)
    var life = live()
    _ = life.handle(.delta("Leaked", at: t0))
    #expect(life.handle(.error(refusal)) == [.fail(refusal), .finished(.incomplete(.protocolDrift))])
    #expect(life.answer.isEmpty)
    let turn = ConversationTurn(kind: .first, time: Date(), engine: "claude", model: "", app: "Mail", mode: .ask,
                                selection: "", asked: "q", answer: life.answer, outcome: .incomplete(.protocolDrift))
    #expect(!ConversationLedger.records(turn), "a refused turn was recorded")

    let failed = EngineError(kind: .protocolDrift, message: "")
    var kept = live()
    _ = kept.handle(.delta("Partial", at: t0))
    #expect(kept.handle(.error(failed)) == [.fail(failed), .finished(.incomplete(.protocolDrift))])
    #expect(kept.answer == "Partial")
}

@Test func anErrorEndsTheTurnAsIncomplete() {
    let limit = EngineError(kind: .rateLimit, message: "")
    var life = live()
    _ = life.handle(.delta("Some", at: t0))
    #expect(life.handle(.error(limit)) == [.fail(limit), .finished(.incomplete(.rateLimit))])
    #expect(life.answer == "Some")
}

@Test func sleepEndsItAsCutOff() {
    var life = live()
    let actions = life.handle(.enginesStopped)
    guard case let .fail(error) = actions.first else {
        Issue.record("the error row")
        return
    }
    #expect(error.kind == .processDied)
    #expect(actions.last == .finished(.incomplete(.processDied)))

    var detached = live()
    _ = detached.handle(.detached)
    #expect(detached.handle(.enginesStopped) == [.finished(.incomplete(.processDied))])
}

@Test func aQueuedTurnEndedByEscSaysNothingArrived() {
    var life = TurnRunLifecycle()
    let actions = life.handle(.endedBeforeHandOver)
    #expect(actions.last == .finished(.stopped))
    #expect(!life.wasHandedOver)
    if case let .fail(error) = actions.first {
        #expect(error.kind == .emptyResult)
    } else {
        Issue.record("M4's row for Esc on a queued turn")
    }
}

@Test func aStreamThatFailsIsAProcessThatDied() {
    var life = live()
    let actions = life.handle(.failedToStream)
    #expect(actions.last == .finished(.incomplete(.processDied)))
}

/// Quit cancels every run's task with no stop asked for (the 2026-10-08
/// review, finding 0). What had arrived is kept as cut off — never as a
/// finished answer, which a pinned conversation would keep on disk and ⏎
/// could write into a document from recall after the next launch.
@Test func aCancellationNothingAskedForIsCutOff() {
    var life = live()
    _ = life.handle(.delta("Half an answ", at: t0))
    let actions = life.handle(.cancelled)
    #expect(actions.last == .finished(.incomplete(.processDied)))
    if case let .fail(error) = actions.first {
        #expect(error.kind == .processDied)
    } else {
        Issue.record("cut off: the error row, never Result")
    }
    #expect(life.answer == "Half an answ", "what arrived is still kept for recall")
    #expect(!ConversationRules.mayApplyRecalled(life.outcome ?? .complete))

    var detached = live()
    _ = detached.handle(.delta("Half", at: t0))
    _ = detached.handle(.detached)
    #expect(detached.handle(.cancelled) == [.finished(.incomplete(.processDied))])

    // Stop and a passed deadline cancel on purpose, and end as what they
    // asked for.
    var stopped = live()
    _ = stopped.handle(.delta("Half", at: t0))
    _ = stopped.handle(.stopRequested)
    #expect(stopped.handle(.cancelled) == [.finish, .finished(.stopped)])
    var timedOut = live()
    _ = timedOut.handle(.delta("Half", at: t0))
    #expect(timedOut.handle(.tick(t0 + .seconds(20))) == [.interruptForTimeout])
    #expect(timedOut.handle(.cancelled).last == .finished(.incomplete(.timedOut)))
}
