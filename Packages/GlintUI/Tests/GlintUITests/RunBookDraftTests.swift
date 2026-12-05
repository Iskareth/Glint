//  RunBookDraftTests.swift — ⌘S's draft is a run of its own kind: never
//  recorded, never persisted, never detached (M9 lane M; the plan critique's
//  blocking finding). Each rule decides whether a model's words reach recall
//  or a pinned file on disk: mutation-tested.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let conversation = UUID()
private func run(_ number: Int) -> RunID { RunID(number) }

/// A session whose answer finished on `.claude`, holding its conversation.
private func answered(_ book: inout RunBook) {
    #expect(book.handle(.requested(run(1), engine: .claude, conversation: conversation)) == [.begin(run(1))])
    #expect(book.handle(.handedOver(run(1))).isEmpty)
    #expect(book.handle(.ended(run(1), .complete)) == [.record(run(1)), .quiescent(.claude)])
    #expect(book.attachedEngine == .claude)
}

@Test func aDraftIsNeverRecordedOrPersisted() {
    var book = RunBook()
    answered(&book)
    #expect(book.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation)) == [.begin(run(2))])
    #expect(book.isDraft(run(2)))
    #expect(book.handle(.handedOver(run(2))).isEmpty)
    let ending = book.handle(.ended(run(2), .complete))
    #expect(!ending.contains(.record(run(2))), "a draft went into recall")
    #expect(!ending.contains(.persistIfPinned(run(2))), "a draft went into a pinned file")
    #expect(ending == [.endSession(.claude)], "\(ending)")
    #expect(book.handle(.resetFinished(.claude)) == [.quiescent(.claude)])
}

/// The review of lane M, important finding 2: a draft that reached its
/// engine left the draft request and the model's draft in the session's
/// conversation, and the next first turn on that engine — ⌘R on the
/// answer, or a turn typed below it once the card has gone — went into it
/// with no reset, while What's sent described a fresh first turn. So the
/// draft's end ends that conversation: reset in its lane before anything
/// queued there, and held by no one.
@Test func theNextTurnAfterADraftStartsAFreshConversation() {
    var book = RunBook()
    answered(&book)
    _ = book.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation))
    _ = book.handle(.handedOver(run(2)))
    #expect(book.handle(.ended(run(2), .complete)) == [.endSession(.claude)])
    #expect(book.attachedEngine == nil, "the draft's conversation is still held")
    // ⌘R once the card has gone: it waits for the reset, then begins.
    #expect(book.handle(.requested(run(3), engine: .claude, conversation: conversation)) == [.showWaiting(run(3))])
    #expect(book.handle(.resetFinished(.claude)) == [.begin(run(3))])
    #expect(book.handle(.handedOver(run(3))).isEmpty)
    #expect(book.attachedEngine == .claude, "the fresh first turn holds its own conversation")

    // A turn already waiting in the lane when the draft ends waits for the
    // reset too: it goes first.
    var waiting = RunBook()
    answered(&waiting)
    _ = waiting.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation))
    _ = waiting.handle(.handedOver(run(2)))
    #expect(waiting.handle(.requested(run(3), engine: .claude, conversation: conversation)) == [.showWaiting(run(3))])
    #expect(waiting.handle(.ended(run(2), .complete)) == [.endSession(.claude)])
    #expect(waiting.handle(.resetFinished(.claude)) == [.begin(run(3))])

    // However the draft ended: stopped, cut off, failed.
    for outcome in [TurnOutcome.stopped, .incomplete(.processDied)] {
        var ended = RunBook()
        answered(&ended)
        _ = ended.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation))
        _ = ended.handle(.handedOver(run(2)))
        #expect(ended.handle(.ended(run(2), outcome)) == [.endSession(.claude)], "\(outcome)")
        #expect(ended.attachedEngine == nil)
    }
}

/// A draft stopped before it reached its engine wrote nothing into the
/// conversation, so nothing is reset for it.
@Test func aDraftThatNeverReachedItsEngineResetsNothing() {
    var book = RunBook()
    answered(&book)
    _ = book.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation))
    #expect(book.handle(.stopRequested(run(2))) == [.endQueued(run(2)), .quiescent(.claude)])
    #expect(book.attachedEngine == .claude)
    // Nor one whose end comes before its hand-over.
    var early = RunBook()
    answered(&early)
    _ = early.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation))
    #expect(early.handle(.ended(run(2), .incomplete(.processDied))) == [.quiescent(.claude)])
    #expect(early.attachedEngine == .claude)
}

/// Closing the popover over a draft stops it — never lets it finish in the
/// background — and the session's conversation is reset behind it.
@Test func aCloseInterruptsADraftAndNeverDetachesIt() {
    var book = RunBook()
    answered(&book)
    _ = book.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation))
    _ = book.handle(.handedOver(run(2)))
    let closing = book.handle(.closed(.resignKey))
    #expect(closing == [.interrupt(run(2))], "\(closing)")
    #expect(!closing.contains(.detach(run(2))))
    #expect(!book.isAttached(run(2)))
    // The draft's stream ends; the reset that waited behind it goes, and
    // nothing of the draft is kept.
    let ending = book.handle(.ended(run(2), .stopped))
    #expect(ending == [.endSession(.claude)], "\(ending)")
    #expect(book.handle(.resetFinished(.claude)) == [.quiescent(.claude)])
}

@Test func aNewPopoverStopsADraftAsACloseDoes() {
    var book = RunBook()
    answered(&book)
    _ = book.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation))
    _ = book.handle(.handedOver(run(2)))
    #expect(book.handle(.opening) == [.interrupt(run(2)), .mayClear])
}

@Test func escStopsADraftAndKeepsNothing() {
    var book = RunBook()
    answered(&book)
    _ = book.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation))
    _ = book.handle(.handedOver(run(2)))
    #expect(book.handle(.stopRequested(run(2))) == [.interrupt(run(2))])
    // The stopped draft reached the engine: its conversation is reset
    // (`theNextTurnAfterADraftStartsAFreshConversation`).
    #expect(book.handle(.ended(run(2), .stopped)) == [.endSession(.claude)])
    #expect(book.attachedEngine == nil)
}

/// A draft that never reached its engine ends with the close, as a turn
/// does — and keeps nothing either.
@Test func aDraftNotYetHandedOverEndsWithTheClose() {
    var book = RunBook()
    answered(&book)
    _ = book.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation))
    let closing = book.handle(.closed(.escape))
    #expect(closing.contains(.endQueued(run(2))))
    #expect(!closing.contains(.record(run(2))))
}

@Test func sleepEndsADraftWithoutKeepingIt() {
    var book = RunBook()
    answered(&book)
    _ = book.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation))
    _ = book.handle(.handedOver(run(2)))
    let stopping = book.handle(.enginesWillStop)
    #expect(stopping.contains(.endForSleep(run(2))))
    #expect(!stopping.contains(.record(run(2))))
    #expect(!stopping.contains(.persistIfPinned(run(2))))
}

/// A draft's hand-over moves no conversation: an ordinary turn's does.
@Test func aDraftsHandOverHoldsNothingNew() {
    var book = RunBook()
    // A draft asked for on another engine — never what App does, which
    // drafts only where the conversation is held — still moves nothing.
    answered(&book)
    _ = book.handle(.requestedDraft(run(2), engine: .chatgpt, conversation: conversation))
    _ = book.handle(.handedOver(run(2)))
    #expect(book.attachedEngine == .claude)
}

/// A draft waits its turn in its engine's lane like any run.
@Test func aDraftWaitsForItsLane() {
    var book = RunBook()
    #expect(book.handle(.requested(run(1), engine: .claude, conversation: conversation)) == [.begin(run(1))])
    _ = book.handle(.handedOver(run(1)))
    #expect(book.handle(.requestedDraft(run(2), engine: .claude, conversation: conversation)) == [.showWaiting(run(2))])
    #expect(book.handle(.ended(run(1), .complete)) == [.record(run(1)), .begin(run(2))])
}

/// M8: an act's values turn is a draft in a session that holds no
/// conversation — the session's first and only run (`Coordinator
/// .beginActValues`). Closed under it, by any close, it is still reset
/// behind it: the values request and its selection are in that engine's
/// conversation, nothing else would end it, and the next popover's first
/// turn would go into it (G7).
@Test func aDraftInASessionHoldingNothingIsResetBehindItsClose() {
    for close in [RunBook.Event.closed(.resignKey), .closed(.escape), .closed(nil), .opening] {
        var book = RunBook()
        #expect(book.handle(.requestedDraft(run(1), engine: .claude, conversation: conversation)) == [.begin(run(1))])
        _ = book.handle(.handedOver(run(1)))
        #expect(book.attachedEngine == nil, "a draft held the conversation")
        let closing = book.handle(close)
        #expect(closing.first == .interrupt(run(1)), "\(close): \(closing)")
        #expect(!closing.contains(.detach(run(1))))
        // The next popover asks for its first turn before the draft's stream
        // has ended: it waits behind the reset.
        #expect(book.handle(.requested(run(2), engine: .claude, conversation: UUID())) == [.showWaiting(run(2))])
        #expect(book.handle(.ended(run(1), .stopped)) == [.endSession(.claude)], "\(close)")
        #expect(book.handle(.resetFinished(.claude)) == [.begin(run(2))], "\(close)")
    }
    // Stopped first, then closed — the act's own stop (`stopActValues`) and
    // its popover going together.
    var stopped = RunBook()
    _ = stopped.handle(.requestedDraft(run(1), engine: .claude, conversation: conversation))
    _ = stopped.handle(.handedOver(run(1)))
    #expect(stopped.handle(.stopRequested(run(1))) == [.interrupt(run(1))])
    _ = stopped.handle(.closed(.escape))
    #expect(stopped.handle(.ended(run(1), .stopped)) == [.endSession(.claude)])
    // One that never reached its engine wrote nothing: no reset.
    var queued = RunBook()
    _ = queued.handle(.requestedDraft(run(1), engine: .claude, conversation: conversation))
    let early = queued.handle(.closed(.escape))
    #expect(early.contains(.endQueued(run(1))) && !early.contains(.endSession(.claude)), "\(early)")
}
