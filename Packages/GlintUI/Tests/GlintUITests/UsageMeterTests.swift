//  UsageMeterTests.swift — one consumer per engine, and only the current one
//  writes (PLAN §7 M4; CLAUDE.md pattern 5, reproduced rather than argued).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private func usage(_ used: Double) -> UsageSnapshot {
    UsageSnapshot(primary: .init(usedFraction: used, windowMinutes: 300, resetsAt: nil), secondary: nil,
                  usageAllowed: true, limitReached: false, observedAt: Date(timeIntervalSince1970: 0))
}

/// Stands in for `Engine.usageUpdates`: each read is a stream of its own,
/// as the engines' are, and the test feeds whichever it likes.
@MainActor
private final class FakeMeterEngine {
    private(set) var reads: [AsyncStream<UsageSnapshot>.Continuation] = []

    func updates() -> AsyncStream<UsageSnapshot> {
        let (stream, continuation) = AsyncStream.makeStream(of: UsageSnapshot.self)
        reads.append(continuation)
        return stream
    }
}

/// An engine with no meter: every read ends at once.
@MainActor
private final class SilentMeterEngine {
    private(set) var reads = 0

    func updates() -> AsyncStream<UsageSnapshot> {
        reads += 1
        return AsyncStream { $0.finish() }
    }
}

/// Up to 500 main-actor yields. Each yield waits behind every main-actor job
/// already queued, so in a full parallel GlintUI run — where the M6a render
/// and contrast tests hold the main actor for seconds at a time — 500 of them
/// can take more than a minute although nothing is wrong: on 2026-10-14/15
/// all seven tests here hit a one-minute limit in parallel runs, on BASE too,
/// while passing alone in 0.02 s and in a `--no-parallel` run. The yield cap
/// is what bounds each test; the time limit below only catches a deadlock in
/// the meter, which five minutes still does.
@MainActor
private func settle(until condition: () -> Bool = { false }) async {
    for _ in 0 ..< 500 {
        if condition() { return }
        await Task.yield()
    }
}

@MainActor
@Test(.timeLimit(.minutes(5)))
func theNewestReportIsKeptPerEngine() async {
    let meter = UsageMeter()
    let claude = FakeMeterEngine()
    let chatgpt = FakeMeterEngine()
    meter.listen(.claude) { claude.updates() }
    meter.listen(.chatgpt) { chatgpt.updates() }
    await settle { claude.reads.count == 1 && chatgpt.reads.count == 1 }

    chatgpt.reads[0].yield(usage(0.1))
    chatgpt.reads[0].yield(usage(0.42))
    claude.reads[0].yield(usage(0.23))
    await settle { meter.snapshots[.chatgpt] == usage(0.42) && meter.snapshots[.claude] != nil }
    #expect(meter.snapshots[.chatgpt] == usage(0.42))
    #expect(meter.snapshots[.claude] == usage(0.23))
}

/// Activation calls `listen` every time; a consumer already running is left
/// alone rather than doubled.
@MainActor
@Test(.timeLimit(.minutes(5)))
func listeningAgainLeavesARunningConsumerAlone() async {
    let meter = UsageMeter()
    let engine = FakeMeterEngine()
    meter.listen(.chatgpt) { engine.updates() }
    await settle { engine.reads.count == 1 }
    meter.listen(.chatgpt) { engine.updates() }
    meter.listen(.chatgpt) { engine.updates() }
    await settle { engine.reads.count > 1 }
    #expect(engine.reads.count == 1)
    #expect(meter.isListening(.chatgpt))
}

/// An engine with no meter ends its stream at once (`Engine`'s default).
/// Its consumer goes, and nothing restarts it from inside the ending — that
/// would spin for ever — until the next `listen`.
@MainActor
@Test(.timeLimit(.minutes(5)))
func anEndedStreamIsNotRestartedByItself() async {
    let meter = UsageMeter()
    let engine = SilentMeterEngine()
    meter.listen(.claude) { engine.updates() }
    await meter.currentConsumer(for: .claude)?.value
    await settle { engine.reads > 1 }
    #expect(engine.reads == 1)
    #expect(!meter.isListening(.claude))

    // The next activation listens again.
    meter.listen(.claude) { engine.updates() }
    await meter.currentConsumer(for: .claude)?.value
    #expect(engine.reads == 2)
}

/// A figure outlives its consumer: the line dates it once it is not fresh
/// (`UsageCopy`), it does not vanish.
@MainActor
@Test(.timeLimit(.minutes(5)))
func aSnapshotStaysWhenItsStreamEnds() async {
    let meter = UsageMeter()
    let engine = FakeMeterEngine()
    meter.listen(.chatgpt) { engine.updates() }
    await settle { engine.reads.count == 1 }
    engine.reads[0].yield(usage(0.42))
    await settle { meter.snapshots[.chatgpt] != nil }
    let consumer = meter.currentConsumer(for: .chatgpt)
    engine.reads[0].finish()
    await consumer?.value
    #expect(!meter.isListening(.chatgpt))
    #expect(meter.snapshots[.chatgpt] == usage(0.42))
}

/// The interleaving the token exists for. A report reaches the old consumer
/// — it is resumed with the figure in hand — and before it runs, the meter
/// is restarted. The replaced consumer must write nothing: by the time it
/// runs, the engine's figures are the new consumer's to deliver, and a late
/// write would put an older figure over whatever the new one has shown.
@MainActor
@Test(.timeLimit(.minutes(5)))
func aReplacedConsumerWritesNothingItHadInHand() async {
    let meter = UsageMeter()
    let engine = FakeMeterEngine()
    meter.listen(.chatgpt) { engine.updates() }
    await settle { engine.reads.count == 1 }
    let replaced = meter.currentConsumer(for: .chatgpt)

    engine.reads[0].yield(usage(0.42)) // In hand; the consumer has not run yet.
    meter.listen(.chatgpt, restart: true) { engine.updates() }
    await replaced?.value
    await settle { engine.reads.count == 2 }

    #expect(meter.snapshots[.chatgpt] == nil)
    engine.reads[1].yield(usage(0.5))
    await settle { meter.snapshots[.chatgpt] != nil }
    #expect(meter.snapshots[.chatgpt] == usage(0.5))
}

/// The other half: a replaced consumer's loop ends after the restart, and
/// its ending must not unregister the consumer that replaced it — or the
/// next activation would start a second one beside it.
@MainActor
@Test(.timeLimit(.minutes(5)))
func aReplacedConsumersEndingLeavesItsReplacementRegistered() async {
    let meter = UsageMeter()
    let engine = FakeMeterEngine()
    meter.listen(.chatgpt) { engine.updates() }
    await settle { engine.reads.count == 1 }
    let replaced = meter.currentConsumer(for: .chatgpt)

    meter.listen(.chatgpt, restart: true) { engine.updates() }
    await replaced?.value
    await settle { engine.reads.count == 2 }
    #expect(meter.isListening(.chatgpt))

    meter.listen(.chatgpt) { engine.updates() }
    await settle { engine.reads.count > 2 }
    #expect(engine.reads.count == 2)
}

@MainActor
@Test(.timeLimit(.minutes(5)))
func stoppingEndsTheConsumerAndKeepsTheFigure() async {
    let meter = UsageMeter()
    let engine = FakeMeterEngine()
    meter.listen(.chatgpt) { engine.updates() }
    await settle { engine.reads.count == 1 }
    engine.reads[0].yield(usage(0.42))
    await settle { meter.snapshots[.chatgpt] != nil }
    let consumer = meter.currentConsumer(for: .chatgpt)
    meter.stop(.chatgpt)
    await consumer?.value
    engine.reads[0].yield(usage(0.9))
    await settle()
    #expect(!meter.isListening(.chatgpt))
    #expect(meter.snapshots[.chatgpt] == usage(0.42))
}
