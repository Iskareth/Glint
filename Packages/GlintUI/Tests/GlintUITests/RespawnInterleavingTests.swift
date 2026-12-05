//  RespawnInterleavingTests.swift — a popover's turn and the work Settings ›
//  AI puts in an engine's exclusive lane: the respawn after a sign-in and the
//  keep-warm teardown (M6a lane I; D24, D26; CLAUDE.md pattern 5).
//
//  Both end the engine's process with `shutdown()`, which is not on the
//  engine's chain and ends a live turn (ENGINES §3.8). They are safe only
//  because they run as exclusive work in the engine's lane — the self-test's
//  lane — so the interleavings are reproduced where that rule lives: in
//  `RunBook`, the value `Coordinator` [App] applies. That the App seam really
//  sends this work to the lane is held by `CompanionGrepTests
//  .theExclusiveSeamUsesTheExclusiveLane`, and that the registry uses the seam
//  by `RespawnGrepTests`.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let first = UUID()
private let second = UUID()

/// The respawn (or the teardown) has begun on Claude when a popover hands
/// Claude a turn: the turn waits, and the status line says so, until the
/// work in the lane is done — it never begins on a process about to be
/// ended, nor in the middle of the new one's spawn.
@Test func aTurnHandedToTheEngineDuringTheRespawnWaitsForIt() {
    var book = RunBook()
    let turn = RunID(1)
    #expect(book.handle(.exclusiveRequested(.claude)) == [.beginExclusive(.claude)])
    #expect(book.handle(.requested(turn, engine: .claude, conversation: first)) == [.showWaiting(turn)],
            "the turn began beside the respawn")
    #expect(book.state(of: turn) == .queued)
    // A hand-over can only follow a begin: nothing is on its way yet.
    #expect(book.handle(.handedOver(turn)).isEmpty)
    #expect(book.state(of: turn) == .queued)
    #expect(book.handle(.exclusiveFinished(.claude)) == [.begin(turn)])
    #expect(book.state(of: turn) == .begun)
    // Another engine's turn never waits for Claude's lane.
    #expect(book.handle(.requested(RunID(2), engine: .chatgpt, conversation: second)) == [.begin(RunID(2))])
}

/// The work was asked for while a popover was open, so it waited for the
/// popover to close (`runExclusivelyWhenIdle`) — and meanwhile that popover's
/// turn was handed over and is still running in the background. The work
/// waits for that answer and its reset; a turn from the next popover waits
/// behind the work. Nothing is cut off, and nothing runs on a process the
/// work is ending.
@Test func aTurnHandedOverBeforeTheRespawnIsQueuedFinishesFirst() {
    var book = RunBook()
    let running = RunID(1)
    let next = RunID(2)
    #expect(book.handle(.requested(running, engine: .claude, conversation: first)) == [.begin(running)])
    #expect(book.handle(.handedOver(running)).isEmpty)
    #expect(book.handle(.closed(.resignKey)) == [.detach(running)])
    // The idle flush hands the work to the lane: behind the live answer.
    #expect(book.handle(.exclusiveRequested(.claude)).isEmpty, "the respawn began under a live answer")
    // The next popover asks for a turn on the same engine.
    #expect(book.handle(.opening) == [.mayClear])
    #expect(book.handle(.requested(next, engine: .claude, conversation: second)) == [.showWaiting(next)])
    // The background answer ends; its conversation is reset first…
    #expect(book.handle(.ended(running, .complete)) == [.record(running), .persistIfPinned(running),
                                                         .endSession(.claude)])
    // …then the work runs, and only then the waiting turn.
    #expect(book.handle(.resetFinished(.claude)) == [.beginExclusive(.claude)])
    #expect(book.state(of: next) == .queued)
    #expect(book.handle(.exclusiveFinished(.claude)) == [.begin(next)])
}

/// Two pieces of work for one engine — the teardown, then a respawn after a
/// sign-in — run one after the other, and a turn asked for between them
/// waits for both.
@Test func twoPiecesOfWorkRunInOrderAndATurnWaitsForBoth() {
    var book = RunBook()
    let turn = RunID(1)
    #expect(book.handle(.exclusiveRequested(.claude)) == [.beginExclusive(.claude)])
    #expect(book.handle(.exclusiveRequested(.claude)).isEmpty, "the second ran beside the first")
    #expect(book.handle(.requested(turn, engine: .claude, conversation: first)) == [.showWaiting(turn)])
    #expect(book.handle(.exclusiveFinished(.claude)) == [.beginExclusive(.claude)])
    #expect(book.state(of: turn) == .queued)
    #expect(book.handle(.exclusiveFinished(.claude)) == [.begin(turn)])
}
