//  ConversationLedgerTests.swift — an unpinned conversation never reaches the
//  disk; a pinned one is written as it changes and unlinked at once on Forget
//  (CLAUDE.md's storage rule, M5 lane C).

import Foundation
import Testing
@testable import GlintCore

private typealias Fixture = ConversationFixture
private let t0 = Fixture.t0

private func started(_ id: UUID, at time: Date = t0) -> ConversationLedger.Event {
    .turnStarted(id, title: "Reply to Sam", at: time)
}

private func finished(_ id: UUID, _ turn: ConversationTurn? = Fixture.turn(), at time: Date = t0)
    -> ConversationLedger.Event
{
    .turnFinished(id, turn, at: time)
}

/// The rule the ledger exists for. Every event an unpinned conversation can
/// go through produces no effect — and with every effect handed to a real
/// store, no folder appears.
@Test func unpinnedNeverWrites() async throws {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("glint-ledger-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let store = PinnedConversationStore(folder: scratch.appendingPathComponent("pinned", isDirectory: true))

    var ledger = ConversationLedger()
    let id = UUID()
    var effects: [ConversationLedger.Effect] = []
    effects += ledger.handle(started(id))
    effects += ledger.handle(finished(id))
    effects += ledger.handle(started(id, at: t0 + 1))
    effects += ledger.handle(finished(id, Fixture.turn(asked: "Warmer", outcome: .stopped), at: t0 + 2))
    effects += ledger.handle(started(id, at: t0 + 3))
    effects += ledger.handle(finished(id, Fixture.turn(outcome: .incomplete(.timedOut)), at: t0 + 4))
    effects += ledger.handle(.persist(id))
    effects += ledger.handle(.used(id, at: t0 + 5))
    effects += ledger.handle(.expire(now: t0 + 6))
    effects += ledger.handle(.forgotten(id))
    #expect(effects.isEmpty)

    for effect in effects {
        switch effect {
        case let .write(conversation): try await store.save(conversation)
        case let .unlink(id): try await store.forget(id)
        }
    }
    #expect(!FileManager.default.fileExists(atPath: scratch.appendingPathComponent("pinned").path))
}

@Test func aRecentConversationKeepsItsTurnsInMemory() throws {
    var ledger = ConversationLedger()
    let id = UUID()
    _ = ledger.handle(started(id))
    #expect(ledger.isInFlight(id))
    #expect(ledger.recall.isInFlight(id))
    _ = ledger.handle(finished(id))
    #expect(!ledger.isInFlight(id))
    let conversation = try #require(ledger.conversation(id))
    #expect(conversation.turns.count == 1)
    #expect(conversation.title == "Reply to Sam")
    #expect(!conversation.isPinned)
    #expect(ledger.recent.map(\.id) == [id])
}

@Test func aPinnedConversationIsWrittenAsItChanges() throws {
    var ledger = ConversationLedger()
    let id = UUID()
    _ = ledger.handle(started(id))
    _ = ledger.handle(finished(id))
    let pinning = ledger.handle(.pinned(id))
    #expect(pinning.count == 1)
    guard case let .write(written) = pinning.first else {
        Issue.record("pinning writes")
        return
    }
    #expect(written.id == id)
    #expect(written.isPinned)
    #expect(ledger.isPinned(id))
    #expect(ledger.recent.isEmpty, "a pinned conversation leaves the recent list")

    _ = ledger.handle(started(id, at: t0 + 1))
    let next = ledger.handle(finished(id, Fixture.turn(asked: "Warmer"), at: t0 + 2))
    guard case let .write(again) = next.first else {
        Issue.record("a pinned conversation's turn is written")
        return
    }
    #expect(again.turns.map(\.asked) == ["Shorter", "Warmer"])
    #expect(ledger.handle(.persist(id)).isEmpty, "nothing is left unwritten")
}

/// Unpinning is Forget (DESIGN decision 71): the file goes, and so does the
/// conversation from recall.
@Test func unpinUnlinksAndLeavesRecall() {
    var ledger = ConversationLedger()
    let id = UUID()
    _ = ledger.handle(started(id))
    _ = ledger.handle(finished(id))
    _ = ledger.handle(.pinned(id))
    #expect(ledger.handle(.unpinned(id)) == [.unlink(id)])
    #expect(ledger.conversation(id) == nil)
    #expect(!ledger.recall.contains(id))
    #expect(!ledger.hasPinned)
}

@Test func forgettingARecentConversationTouchesNoDisk() {
    var ledger = ConversationLedger()
    let id = UUID()
    _ = ledger.handle(started(id))
    _ = ledger.handle(finished(id))
    #expect(ledger.handle(.forgotten(id)).isEmpty)
    #expect(ledger.conversation(id) == nil)
}

/// A refused turn's text came from a turn an engine stopped (T19), and a
/// turn with no answer has nothing to recall: neither is kept, and a
/// conversation left with no turn is no conversation.
@Test func refusedAndEmptyTurnsRecordNothing() {
    var ledger = ConversationLedger()
    let refused = UUID()
    _ = ledger.handle(started(refused))
    _ = ledger.handle(finished(refused, Fixture.turn(answer: "partial", outcome: .incomplete(.invariantFailed))))
    #expect(ledger.conversation(refused) == nil)

    let empty = UUID()
    _ = ledger.handle(started(empty))
    _ = ledger.handle(finished(empty, Fixture.turn(answer: " \n ")))
    #expect(ledger.conversation(empty) == nil)

    let queued = UUID()
    _ = ledger.handle(started(queued))
    _ = ledger.handle(finished(queued, nil))
    #expect(ledger.conversation(queued) == nil)
    #expect(!ledger.isInFlight(queued))

    // A pinned one: nothing to write either.
    let pinned = UUID()
    _ = ledger.handle(started(pinned))
    _ = ledger.handle(finished(pinned))
    _ = ledger.handle(.pinned(pinned))
    _ = ledger.handle(started(pinned, at: t0 + 1))
    #expect(ledger.handle(finished(pinned, Fixture.turn(outcome: .incomplete(.invariantFailed)))).isEmpty)
    #expect(ledger.conversation(pinned)?.turns.count == 1)
    #expect(ConversationLedger.records(Fixture.turn(answer: "x", outcome: .incomplete(.timedOut))))
    // A turn on a Claude Code that changed is refused too: its text is never
    // kept (2026-11-17). Mutation: drop the `.cliChanged` line in `records`.
    #expect(!ConversationLedger.records(Fixture.turn(answer: "x", outcome: .incomplete(.cliChanged))))
    // And a turn in which the CLI used a tool (2026-11-26). Mutation: drop
    // the `.toolInAnswer` line in `records`.
    #expect(!ConversationLedger.records(Fixture.turn(answer: "x", outcome: .incomplete(.toolInAnswer))))
    // And a turn a managed Codex stopped after its text had streamed: a
    // configWarning's re-read found an MDM layer (F5, 2026-11-29).
    // Mutation: drop the `.managed` line in `records`.
    #expect(!ConversationLedger.records(Fixture.turn(answer: "x", outcome: .incomplete(.managed))))
    _ = ledger.handle(started(pinned, at: t0 + 2))
    #expect(ledger.handle(finished(pinned, Fixture.turn(outcome: .incomplete(.cliChanged)))).isEmpty)
    #expect(ledger.conversation(pinned)?.turns.count == 1, "a changed CLI's turn was kept")
}

/// A background answer stopped by its conversation's Forget still ends, and
/// its end must not bring the conversation back.
@Test func aTurnThatEndsAfterItsForgetBringsNothingBack() {
    var ledger = ConversationLedger()
    let id = UUID()
    _ = ledger.handle(started(id))
    _ = ledger.handle(finished(id))
    _ = ledger.handle(.pinned(id))
    _ = ledger.handle(started(id, at: t0 + 1))
    #expect(ledger.handle(.forgotten(id)) == [.unlink(id)])
    #expect(ledger.handle(finished(id, Fixture.turn(asked: "late"), at: t0 + 2)).isEmpty)
    #expect(ledger.handle(started(id, at: t0 + 3)).isEmpty)
    #expect(ledger.handle(.pinned(id)).isEmpty)
    #expect(ledger.conversation(id) == nil)
    #expect(ledger.isForgotten(id))
}

@Test func forgetRecentAnswersKeepsThePinned() {
    var ledger = ConversationLedger()
    let recent = UUID(), pinned = UUID()
    for id in [recent, pinned] {
        _ = ledger.handle(started(id))
        _ = ledger.handle(finished(id))
    }
    _ = ledger.handle(.pinned(pinned))
    #expect(ledger.handle(.forgetAllRecent).isEmpty)
    #expect(ledger.conversation(recent) == nil)
    #expect(ledger.conversation(pinned) != nil)
    #expect(ledger.recent.isEmpty)
}

@Test func theLoadedConversationsArePinnedAndTheUnreadableListed() {
    var ledger = ConversationLedger()
    let readable = Fixture.conversation(pinned: false)
    let unreadable = UUID()
    #expect(!ledger.hasPinned)
    _ = ledger.handle(.loaded([readable], unreadable: [unreadable]))
    #expect(ledger.hasPinned)
    #expect(ledger.isPinned(readable.id))
    #expect(ledger.conversation(readable.id)?.isPinned == true)
    #expect(ledger.unreadable == [unreadable])
    // An unreadable file is forgotten only by the user, and then unlinked.
    #expect(ledger.handle(.forgotten(unreadable)) == [.unlink(unreadable)])
    #expect(ledger.unreadable.isEmpty)
}

@Test func aPinnedConversationsNewTurnIsInFlightUntilItEnds() {
    var ledger = ConversationLedger()
    let conversation = Fixture.conversation()
    _ = ledger.handle(.loaded([conversation], unreadable: []))
    _ = ledger.handle(started(conversation.id))
    #expect(ledger.isInFlight(conversation.id))
    let effects = ledger.handle(finished(conversation.id, Fixture.turn(asked: "Again", at: t0 + 9), at: t0 + 9))
    #expect(effects.count == 1)
    #expect(ledger.conversation(conversation.id)?.updatedAt == t0 + 9)
    #expect(!ledger.isInFlight(conversation.id))
}

@Test func expiryDropsTheUnusedRecentOnes() {
    var ledger = ConversationLedger()
    let id = UUID()
    _ = ledger.handle(started(id))
    _ = ledger.handle(finished(id))
    _ = ledger.handle(.expire(now: t0 + 86_400 - 1))
    #expect(ledger.conversation(id) != nil)
    _ = ledger.handle(.expire(now: t0 + 86_400 + 1))
    #expect(ledger.conversation(id) == nil)
}

/// Pinned while its first turn streams, and that turn kept nothing — refused,
/// empty, or ended before it was handed over (the 2026-10-08 review, finding
/// 4). The pin stands for the session's next turn, but a conversation with no
/// turn is listed nowhere: its row would open nothing, a ⏎ that does nothing
/// (DESIGN decision 82). Nothing was written, so there is nothing on disk to
/// forget.
@Test func aPinBeforeAFirstTurnThatKeptNothingListsNothing() {
    let endings: [ConversationTurn?] = [
        Fixture.turn(answer: "partial", outcome: .incomplete(.invariantFailed)),
        Fixture.turn(answer: " \n"),
        nil,
    ]
    for ending in endings {
        var ledger = ConversationLedger()
        let id = UUID()
        _ = ledger.handle(started(id))
        #expect(ledger.handle(.pinned(id)).isEmpty, "nothing to write yet")
        #expect(ledger.pinned.map(\.id) == [id], "listed while its turn runs, as Finishing…")
        #expect(ledger.handle(finished(id, ending)).isEmpty)
        #expect(ledger.pinned.isEmpty)
        #expect(!ledger.hasPinned)
        #expect(ledger.recent.isEmpty)
        #expect(ledger.isPinned(id), "the pin stands for the session's next turn")

        _ = ledger.handle(started(id, at: t0 + 1))
        let effects = ledger.handle(finished(id, Fixture.turn(asked: "Again"), at: t0 + 2))
        guard case let .write(written)? = effects.first else {
            Issue.record("written with its first kept turn")
            continue
        }
        #expect(written.turns.map(\.asked) == ["Again"])
        #expect(ledger.pinned.map(\.id) == [id])
    }
}
