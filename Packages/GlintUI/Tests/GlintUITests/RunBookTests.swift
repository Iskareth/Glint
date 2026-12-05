//  RunBookTests.swift — who goes when on each engine, as the interleavings
//  the M4 and M5 reviews kept finding (CLAUDE.md pattern 5; M5 lane C).
//
//  Each test plays one interleaving through the book's events and reads the
//  effects App would apply, in order.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let conversationA = UUID()
private let conversationB = UUID()

private func run(_ number: Int) -> RunID { RunID(number) }

/// A session that ran `id` on `engine`, handed it over, and was closed while
/// it streamed: `id` is live and detached.
private func detachedRun(_ book: inout RunBook, _ id: RunID, on engine: EngineID = .claude,
                         conversation: UUID = conversationA)
{
    #expect(book.handle(.requested(id, engine: engine, conversation: conversation)) == [.begin(id)])
    #expect(book.handle(.handedOver(id)).isEmpty)
    #expect(book.handle(.closed(.resignKey)) == [.detach(id)])
}

@Test func sameEngineRunsWaitInOrder() {
    var book = RunBook()
    // An answer finishing in the background holds the engine…
    detachedRun(&book, run(0))
    // …and the next session asks for three turns on it.
    for number in 1 ... 3 {
        #expect(book.handle(.requested(run(number), engine: .claude, conversation: conversationB))
            == [.showWaiting(run(number))])
    }
    // The background answer ends; its conversation is reset first.
    #expect(book.handle(.ended(run(0), .complete)) == [.record(run(0)), .persistIfPinned(run(0)),
                                                        .endSession(.claude)])
    #expect(book.handle(.resetFinished(.claude)) == [.begin(run(1))], "the first one asked for")
    #expect(book.handle(.handedOver(run(1))).isEmpty)
    #expect(book.handle(.ended(run(1), .complete)) == [.record(run(1)), .begin(run(2))])
    #expect(book.handle(.handedOver(run(2))).isEmpty)
    #expect(book.handle(.ended(run(2), .complete)) == [.record(run(2)), .begin(run(3))])
    #expect(book.handle(.handedOver(run(3))).isEmpty)
    #expect(book.handle(.ended(run(3), .complete)) == [.record(run(3)), .quiescent(.claude)])
}

@Test func otherEngineDoesNotWait() {
    var book = RunBook()
    detachedRun(&book, run(1), on: .claude)
    #expect(book.handle(.requested(run(2), engine: .chatgpt, conversation: conversationB)) == [.begin(run(2))])
    #expect(!book.isQuiescent(.claude))
    #expect(!book.isQuiescent(.chatgpt))
}

/// The next run on an engine never begins inside the previous session's
/// conversation: it waits for that session's reset to finish, not merely
/// for its answer to end.
@Test func nextRunWaitsForTheReset() {
    var book = RunBook()
    detachedRun(&book, run(1))
    #expect(book.handle(.requested(run(2), engine: .claude, conversation: conversationB)) == [.showWaiting(run(2))])
    let ending = book.handle(.ended(run(1), .complete))
    #expect(ending.contains(.endSession(.claude)))
    #expect(!ending.contains(.begin(run(2))), "not on the end — the reset is still running")
    #expect(book.state(of: run(2)) == .queued)
    #expect(book.handle(.resetFinished(.chatgpt)).isEmpty, "another engine's reset releases nothing here")
    #expect(book.handle(.resetFinished(.claude)) == [.begin(run(2))])
}

/// G7's own interleaving: dismissing and selecting again is fast enough for
/// the two to overlap. The close starts the reset with nothing queued behind
/// it, and the next turn on that engine is asked for while the reset runs —
/// it waits for the reset, not merely for a run to end.
@Test func aTurnAskedForDuringAResetWaitsForIt() {
    var book = RunBook()
    #expect(book.handle(.requested(run(1), engine: .claude, conversation: conversationA)) == [.begin(run(1))])
    #expect(book.handle(.handedOver(run(1))).isEmpty)
    #expect(book.handle(.ended(run(1), .complete)) == [.record(run(1)), .quiescent(.claude)])
    // The session closes with its answer on screen: its conversation is reset now.
    #expect(book.handle(.closed(.escape)) == [.endSession(.claude)])
    // The next popover asks at once, the reset still running.
    #expect(book.handle(.requested(run(2), engine: .claude, conversation: conversationB)) == [.showWaiting(run(2))])
    #expect(book.state(of: run(2)) == .queued)
    #expect(book.handle(.resetFinished(.claude)) == [.begin(run(2))])
}

@Test func everyEndedSessionResetsOnce() {
    var book = RunBook()
    var effects: [RunBook.Effect] = []
    // Session one: a turn, closed while it streams.
    effects += book.handle(.requested(run(1), engine: .claude, conversation: conversationA))
    effects += book.handle(.handedOver(run(1)))
    effects += book.handle(.closed(.resignKey))
    // Session two: a turn queued behind it.
    effects += book.handle(.requested(run(2), engine: .claude, conversation: conversationB))
    effects += book.handle(.ended(run(1), .complete))
    effects += book.handle(.resetFinished(.claude))
    effects += book.handle(.handedOver(run(2)))
    effects += book.handle(.ended(run(2), .complete))
    effects += book.handle(.closed(.escape))
    effects += book.handle(.resetFinished(.claude))

    #expect(effects.filter { $0 == .endSession(.claude) }.count == 2, "one per session, none skipped")
    #expect(book.isQuiescent(.claude))
    // The second session's reset came after its own turn, never before.
    let reset = effects.lastIndex(of: .endSession(.claude)) ?? 0
    let record = effects.firstIndex(of: .record(run(2))) ?? .max
    #expect(record < reset)
}

/// The race behind "detach before clear": a new popover clears the result
/// store, and a run still attached would append its next delta into the new
/// session's answer.
@Test func openingDetachesBeforeClear() {
    var book = RunBook()
    #expect(book.handle(.requested(run(1), engine: .claude, conversation: conversationA)) == [.begin(run(1))])
    #expect(book.handle(.handedOver(run(1))).isEmpty)
    #expect(book.handle(.opening) == [.detach(run(1)), .mayClear])
    #expect(!book.isAttached(run(1)))
    #expect(book.detachedRuns == [run(1)])
    // With nothing attached, opening only clears.
    #expect(book.handle(.opening) == [.mayClear])
}

@Test func closeWhileStreamingDetaches() {
    var book = RunBook()
    _ = book.handle(.requested(run(1), engine: .claude, conversation: conversationA))
    _ = book.handle(.handedOver(run(1)))
    #expect(book.handle(.closed(.resignKey)) == [.detach(run(1))])
    #expect(book.knows(run(1)), "it finishes in the background")
    #expect(!book.hasAttachedSession)
    #expect(!book.isQuiescent(.claude))
    // Its session is reset by its end, once — not a second time for the close.
    #expect(book.handle(.ended(run(1), .complete)) == [.record(run(1)), .persistIfPinned(run(1)),
                                                        .endSession(.claude)])
    #expect(book.handle(.resetFinished(.claude)) == [.quiescent(.claude)])
}

/// L5: a turn not yet handed over ends with its popover — nothing may reach
/// a provider after the popover is gone without having been handed over
/// while it was open.
@Test func queuedTurnEndsOnClose() {
    var book = RunBook()
    detachedRun(&book, run(1))
    _ = book.handle(.requested(run(2), engine: .claude, conversation: conversationB))
    #expect(book.handle(.closed(.resignKey)) == [.endQueued(run(2))])
    #expect(!book.knows(run(2)))
    // Its engine's lane is the background answer's alone again.
    #expect(book.handle(.ended(run(1), .complete)) == [.record(run(1)), .persistIfPinned(run(1)),
                                                        .endSession(.claude)])
    #expect(book.handle(.resetFinished(.claude)) == [.quiescent(.claude)])
}

/// Begun, but its turn not yet in the engine's hands: a close ends it like a
/// queued one, and the engine is free at once.
@Test func aRunBegunButNotHandedOverEndsOnClose() {
    var book = RunBook()
    #expect(book.handle(.requested(run(1), engine: .claude, conversation: conversationA)) == [.begin(run(1))])
    #expect(book.handle(.closed(.resignKey)) == [.endQueued(run(1)), .quiescent(.claude)])
    #expect(book.handle(.handedOver(run(1))).isEmpty, "a hand-over that comes after is nobody's")
}

@Test func detachedEndRecordsPersistsThenEnds() {
    var book = RunBook()
    detachedRun(&book, run(1))
    #expect(book.handle(.ended(run(1), .stopped)) == [.record(run(1)), .persistIfPinned(run(1)),
                                                       .endSession(.claude)])
}

@Test func attachedEndDoesNotEndSession() {
    var book = RunBook()
    _ = book.handle(.requested(run(1), engine: .claude, conversation: conversationA))
    _ = book.handle(.handedOver(run(1)))
    let effects = book.handle(.ended(run(1), .complete))
    #expect(effects == [.record(run(1)), .quiescent(.claude)])
    #expect(!effects.contains(.endSession(.claude)), "the session goes on with follow-ups")
    #expect(book.attachedEngine == .claude, "and still holds its conversation")
    // It ends when the session does.
    #expect(book.handle(.closed(.escape)) == [.endSession(.claude)])
}

@Test func quiescentOnlyWithNoRunAndNoReset() {
    var book = RunBook()
    #expect(book.isQuiescent(.claude))
    detachedRun(&book, run(1))
    #expect(!book.isQuiescent(.claude), "a background answer")
    _ = book.handle(.ended(run(1), .complete))
    #expect(!book.isQuiescent(.claude), "its reset")
    #expect(book.handle(.resetFinished(.claude)) == [.quiescent(.claude)])
    #expect(book.isQuiescent(.claude))
}

/// Sleep ends every engine process, and with them every run — attached or
/// in the background, live or waiting. What arrived of a handed-over one is
/// still kept.
@Test func sleepEndsEveryRun() {
    var book = RunBook()
    detachedRun(&book, run(1), on: .chatgpt)
    _ = book.handle(.requested(run(2), engine: .claude, conversation: conversationB))
    _ = book.handle(.handedOver(run(2)))
    _ = book.handle(.requested(run(3), engine: .claude, conversation: conversationB))
    #expect(book.state(of: run(3)) == .queued)

    let effects = book.handle(.enginesWillStop)
    #expect(effects == [
        .endForSleep(run(1)), .record(run(1)), .persistIfPinned(run(1)),
        .endForSleep(run(2)), .record(run(2)),
        .endForSleep(run(3)),
        .quiescent(.chatgpt), .quiescent(.claude),
    ])
    #expect(!effects.contains { if case .endSession = $0 { true } else { false } },
            "the conversations go with the processes")
    for number in 1 ... 3 {
        #expect(!book.knows(run(number)))
    }
    #expect(book.attachedEngine == nil)
    // The session is still open; its close resets nothing that is gone.
    #expect(book.handle(.closed(.escape)).isEmpty)
}

// MARK: - Stop

@Test func stopInterruptsALiveRunAttachedOrDetached() {
    var book = RunBook()
    detachedRun(&book, run(1), on: .chatgpt)
    _ = book.handle(.requested(run(2), engine: .claude, conversation: conversationB))
    _ = book.handle(.handedOver(run(2)))
    #expect(book.handle(.stopRequested(run(1))) == [.interrupt(run(1))])
    #expect(book.handle(.stopRequested(run(2))) == [.interrupt(run(2))])
    #expect(book.knows(run(1)), "it ends when its stream does")
}

/// Esc on a turn waiting for the engine ends that turn only.
@Test func stopEndsOnlyAQueuedRun() {
    var book = RunBook()
    detachedRun(&book, run(1))
    _ = book.handle(.requested(run(2), engine: .claude, conversation: conversationB))
    #expect(book.handle(.stopRequested(run(2))) == [.endQueued(run(2))])
    #expect(book.knows(run(1)))
    #expect(book.hasAttachedSession)
    #expect(book.handle(.stopRequested(run(9))).isEmpty)
}

@Test func stopOnABegunRunFreesItsLane() {
    var book = RunBook()
    _ = book.handle(.requested(run(1), engine: .claude, conversation: conversationA))
    _ = book.handle(.requested(run(2), engine: .claude, conversation: conversationA))
    #expect(book.handle(.stopRequested(run(1))) == [.endQueued(run(1)), .begin(run(2))])
}

// MARK: - The session's conversation

@Test func aSessionHoldsTheEngineItsTurnWentTo() {
    var book = RunBook()
    _ = book.handle(.requested(run(1), engine: .claude, conversation: conversationA))
    #expect(book.attachedEngine == nil, "nothing handed over yet")
    _ = book.handle(.handedOver(run(1)))
    #expect(book.attachedEngine == .claude)
    _ = book.handle(.ended(run(1), .complete))

    // A menu switch, then ⌘R: the conversation on Claude is over.
    #expect(book.handle(.conversationMoved(from: .claude)) == [.endSession(.claude)])
    #expect(book.attachedEngine == nil)
    #expect(book.handle(.requested(run(2), engine: .chatgpt, conversation: conversationA)) == [.begin(run(2))])
    #expect(book.handle(.conversationMoved(from: .claude)).isEmpty, "only the engine it holds")
}

@Test func aSessionThatSentNothingResetsNothing() {
    var book = RunBook()
    #expect(book.handle(.closed(.escape)).isEmpty)
    // One whose only turn never reached the engine either.
    detachedRun(&book, run(1))
    _ = book.handle(.requested(run(2), engine: .claude, conversation: conversationB))
    #expect(book.handle(.closed(nil)) == [.endQueued(run(2))])
}

@Test func runsOfAConversation() {
    var book = RunBook()
    detachedRun(&book, run(1), conversation: conversationA)
    _ = book.handle(.requested(run(2), engine: .chatgpt, conversation: conversationB))
    #expect(book.runs(of: conversationA) == [run(1)])
    #expect(book.runs(of: conversationB) == [run(2)])
}

// MARK: - Exclusive work (the self-test)

@Test func theSelfTestTakesItsTurnInTheLane() {
    var book = RunBook()
    detachedRun(&book, run(1))
    #expect(book.handle(.exclusiveRequested(.claude)).isEmpty, "behind the background answer")
    _ = book.handle(.ended(run(1), .complete))
    #expect(book.handle(.resetFinished(.claude)) == [.beginExclusive(.claude)])
    // A popover's turn asked for meanwhile waits for it.
    #expect(book.handle(.requested(run(2), engine: .claude, conversation: conversationB)) == [.showWaiting(run(2))])
    #expect(book.handle(.exclusiveFinished(.claude)) == [.begin(run(2))])
}

@Test func theSelfTestOnAQuietEngineBeginsAtOnce() {
    var book = RunBook()
    #expect(book.handle(.exclusiveRequested(.chatgpt)) == [.beginExclusive(.chatgpt)])
    #expect(!book.isQuiescent(.chatgpt))
    #expect(book.handle(.exclusiveFinished(.chatgpt)) == [.quiescent(.chatgpt)])
    #expect(book.handle(.exclusiveFinished(.chatgpt)).isEmpty, "a second finish is nobody's")
}

/// Rule 3's trigger: a popover session opens when the panel shows from a
/// phase with no session in it — before `beginPrompt` clears the result
/// store. Not when it comes back from a screenshot (that would close the
/// session the capture returns to), nor from a failed write.
@Test func aSessionOpensOnlyIntoThePanelFromNoSession() {
    let opens: Set<RunBook.Surface> = [.idle, .spark, .opening, .notice]
    for old in RunBook.Surface.allCases {
        for new in RunBook.Surface.allCases {
            #expect(RunBook.opensSession(from: old, to: new) == (new == .panel && opens.contains(old)),
                    "\(old) → \(new)")
        }
    }
}

/// Forget on the conversation a popover is in (finding 3 of the 2026-10-08
/// review): its answer is stopped, and the engine's conversation is reset
/// in its lane — after that answer, never into it — so the next turn on the
/// engine begins only once the reset is done, and the close resets nothing
/// more.
@Test func aForgottenConversationIsResetAfterItsStoppedAnswer() {
    var book = RunBook()
    #expect(book.handle(.requested(run(1), engine: .claude, conversation: conversationA)) == [.begin(run(1))])
    #expect(book.handle(.handedOver(run(1))).isEmpty)
    #expect(book.handle(.stopRequested(run(1))) == [.interrupt(run(1))])
    #expect(book.handle(.conversationMoved(from: .claude)).isEmpty, "not under the live answer")
    #expect(book.handle(.ended(run(1), .stopped)) == [.record(run(1)), .endSession(.claude)])
    #expect(book.handle(.requested(run(2), engine: .claude, conversation: conversationB)) == [.showWaiting(run(2))])
    #expect(book.handle(.resetFinished(.claude)) == [.begin(run(2))])
    #expect(book.handle(.handedOver(run(2))).isEmpty)
    #expect(book.handle(.ended(run(2), .complete)) == [.record(run(2)), .quiescent(.claude)])
    #expect(book.handle(.closed(.escape)) == [.endSession(.claude)], "one reset for the new conversation")
}
