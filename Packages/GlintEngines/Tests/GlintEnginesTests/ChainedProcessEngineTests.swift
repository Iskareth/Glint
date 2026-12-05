//  ChainedProcessEngineTests.swift — the shared core, with no provider in it.
//
//  `ClaudeCodeEngine` reaches most of `ChainedProcessEngine` through Claude's
//  own hooks, and those hooks happen to cover for the core in places: Claude's
//  spawn checks the stop epoch again after the backoff's own check, Claude's
//  write is synchronous. Codex will not cover for it the same way, so these
//  run the core through `ProbeEngine`, the smallest conformer there can be —
//  processes that say nothing, a turn "written" by recording its text — and
//  pin what the core itself promises.

import Foundation
import GlintCore
@testable import GlintEngines
import os
import Testing

/// Opens once: every wait before then waits for it, every wait after returns
/// at once.
final class ProbeGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    var waiters: Int { lock.withLock { waiting.count } }

    func wait() async {
        await withCheckedContinuation { continuation in
            let now = lock.withLock { () -> Bool in
                if isOpen { return true }
                waiting.append(continuation)
                return false
            }
            if now { continuation.resume() }
        }
    }

    func open() {
        let waiting = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            isOpen = true
            defer { self.waiting = [] }
            return self.waiting
        }
        for continuation in waiting { continuation.resume() }
    }
}

/// The smallest `ChainedProcessEngine`. Its processes are `FakeClaudeProcess`es
/// nobody answers for; a turn is written by recording its text, and ends when
/// the test says. It forwards **none** of `shutdown`, `interrupt` or
/// `endSession`: what runs is the core's default, which is the point.
actor ProbeEngine: ChainedProcessEngine {
    nonisolated let id: EngineID = .chatgpt

    struct TurnState: ProviderTurnState {}
    final class Session: ProcessSession {}

    var core = EngineCore<TurnState>()
    var session: Session?
    let timings: EngineTimings
    nonisolated var log: Logger { Logger(subsystem: "com.iskareth.glint.tests", category: "probe") }
    nonisolated var providerName: String { "Probe" }
    nonisolated var processName: String { "probe" }

    /// What `prepareSession` waits for before anything else, when given.
    private let gate: ProbeGate?
    private let ignoresInputClosing: Bool
    /// Each turn's text, in the order it reached the "CLI".
    private(set) var written: [String] = []
    private(set) var launched: [FakeClaudeProcess] = []
    private(set) var resets = 0
    /// Spawns asked for, counted before the backoff.
    private(set) var spawnsAsked = 0

    init(gate: ProbeGate? = nil, respawnBackoff: [Duration] = [.zero], ignoresInputClosing: Bool = false) {
        self.gate = gate
        self.ignoresInputClosing = ignoresInputClosing
        timings = EngineTimings(receiptTimeout: .milliseconds(300), quitGrace: .milliseconds(200),
                                idleTeardown: .seconds(30 * 60), respawnBackoff: respawnBackoff)
    }

    // MARK: Hooks

    func prepareSession(for _: Request, epoch: Int) async throws {
        if let gate { await gate.wait() }
        if let session, session.process.isRunning { return }
        try await spawn(epoch: epoch)
    }

    var conversationCanContinue: Bool { session?.process.isRunning == true }

    func writeTurn(_ kind: TurnKind, turnID _: Int) throws {
        guard let session else { throw EngineError(kind: .processDied, message: "no process") }
        markWritten(kind, generation: session.generation)
        written.append(kind.user)
    }

    func resetConversation() async {
        resets += 1
        core.conversation += 1
    }

    /// No rung answers: the ladder goes straight to its end (G5).
    func requestInterrupt(_: Int) async -> Bool { false }
    func signalInterrupt() -> Bool { false }
    func receive(_: Data, generation _: Int) {}
    func drainOutput(of _: Session) {}
    func failPendingRequests(of _: Int, endedByGlint _: Bool) {}

    // MARK: What the tests drive

    /// The backoff and the stop epoch's checks, then a launch — nothing of
    /// its own in between, so what holds is the core's.
    func spawn(epoch: Int) async throws {
        spawnsAsked += 1
        try await waitBeforeSpawning(epoch: epoch)
        launch()
    }

    func spawnNow() async throws { try await spawn(epoch: core.epoch) }

    /// A launch whatever is installed: `installSession`'s backstop.
    func launch() {
        let process = FakeClaudeProcess()
        process.exitsWhenInputCloses = !ignoresInputClosing
        launched.append(process)
        installSession { Session(generation: $0, process: process) }
    }

    /// The live turn ends as a CLI would end it.
    func completeTurn() {
        if let id = core.turn?.id { finishTurn(id, with: .done(nil)) }
    }

    /// The process `beginEnding()` began to end.
    private var ending: Session?

    /// Begins ending the live process, without waiting for it to go.
    func beginEnding() {
        ending = session
        detach()
    }

    /// Ends, again, the process `beginEnding()` began to end.
    func endItAgain() async {
        if let ending { await shutdownSession(ending) }
    }

    var epoch: Int { core.epoch }

    // MARK: Engine

    func status() async -> EngineStatus { .ready(Account(email: nil, plan: nil)) }
    func warm() async {}
    func start(_ req: Request) -> AsyncThrowingStream<EngineEvent, Error> { begin(.first(req)) }
    func followUp(_ req: FollowUp) -> AsyncThrowingStream<EngineEvent, Error> { begin(.followUp(req)) }
    func listModels() async -> [ModelInfo] { [] }
}

private func request(_ user: String) -> Request {
    ClaudeTestbed.request(user: user)
}

// MARK: - A turn is written only while it is live

/// CLAUDE.md pattern 5, "a turn written into a reset", in the core: turn A is
/// abandoned while its session is being readied — Codex's `thread/start`
/// awaits there — and B begun. A's op wakes to find B live. It must write
/// nothing: written, A's message would reach the CLI after its stream ended,
/// and `markWritten` would mark *B* written by it, so A's answer would
/// stream into B's popover. The core checks after the last suspension, and
/// `writeTurn` is synchronous so that none can come after the check — an
/// `async` hook that awaited before `markWritten` reopened exactly this
/// (review, 2026-10-05).
@Test(.timeLimit(.minutes(1))) func aTurnAbandonedWhileItsSessionIsReadiedIsNeverWritten() async throws {
    let gate = ProbeGate()
    let engine = ProbeEngine(gate: gate)
    let first = await engine.start(request("A"))
    let firstConsumer = Task { await ClaudeTestbed.collect(first) }
    #expect(await ClaudeTestbed.until { gate.waiters == 1 })

    await engine.interrupt()   // unwritten, so it just ends
    #expect(await firstConsumer.value.map(\.isDone) == [true])
    let second = await engine.start(request("B"))
    let secondConsumer = Task { await ClaudeTestbed.collect(second) }
    gate.open()
    #expect(await ClaudeTestbed.until { await engine.chainDepth == 0 })

    #expect(await engine.written == ["B"], "the abandoned turn's message was sent")
    await engine.completeTurn()
    #expect(await secondConsumer.value.map(\.isDone) == [true])
}

// MARK: - The core's defaults are what a conformer gets

/// A conformer that writes none of `shutdown`, `interrupt` or `endSession`
/// still has the core's — `Engine`'s own `shutdown()` is a no-op, and a
/// conformer that fell back on it would never end its process, on quit, on
/// sleep or when idle (ENGINES §3.8). Called through `any Engine`, as
/// `AppDelegate` and `Coordinator` call them.
@Test(.timeLimit(.minutes(1))) func aConformerThatForwardsNothingStillEndsThings() async throws {
    let engine = ProbeEngine()
    let any: any Engine = engine

    let first = await engine.start(request("A"))
    let firstConsumer = Task { await ClaudeTestbed.collect(first) }
    #expect(await ClaudeTestbed.until { await engine.written == ["A"] })
    let process = try #require(await engine.launched.first)
    await any.interrupt()
    #expect(await firstConsumer.value.map(\.isDone) == [true])
    #expect(!process.isRunning, "no rung answered, so the ladder ends the process (G5)")

    await any.endSession()
    #expect(await engine.resets == 1)

    let second = await engine.start(request("B"))
    let secondConsumer = Task { await ClaudeTestbed.collect(second) }
    #expect(await ClaudeTestbed.until { await engine.written == ["A", "B"] })
    let next = try #require(await engine.launched.last)
    await any.shutdown()
    #expect(await engine.epoch == 1, "shutdown() was Engine's no-op, not the core's")
    #expect(await secondConsumer.value.map(\.isDone) == [true])
    #expect(!next.isRunning)
}

// MARK: - The process's end

/// ENGINES §3.8: a spawn asked for before `shutdown()` is not wanted after it,
/// however long its backoff kept it waiting. The core checks the epoch again
/// once the backoff is over — Claude's spawn checks it once more on its own,
/// which is why only a conformer with no check of its own can show this.
@Test(.timeLimit(.minutes(1))) func aShutdownDuringTheBackoffLaunchesNothing() async throws {
    let engine = ProbeEngine(respawnBackoff: [.zero, .seconds(1)])
    let first = await engine.start(request("A"))
    let firstConsumer = Task { await ClaudeTestbed.collect(first) }
    #expect(await ClaudeTestbed.until { await engine.written == ["A"] })
    try #require(await engine.launched.first).exit(1)   // a death the backoff counts
    #expect(await firstConsumer.value.last?.errorKind == .processDied)

    let second = await engine.start(request("B"))
    let secondConsumer = Task { await ClaudeTestbed.collect(second) }
    #expect(await ClaudeTestbed.until { await engine.spawnsAsked == 2 })
    await engine.shutdown()
    #expect(await secondConsumer.value.map(\.isDone) == [true])
    #expect(await ClaudeTestbed.until { await engine.chainDepth == 0 })

    #expect(await engine.launched.count == 1, "a spawn asked for before shutdown() launched after its backoff")
}

/// `shutdownSession(_:)` returns once its target has gone — also when another
/// path already began ending it and its quit ladder is still running: here a
/// process deaf to stdin closing, which goes only at SIGTERM.
@Test(.timeLimit(.minutes(1))) func endingAProcessAlreadyEndingWaitsForIt() async throws {
    let engine = ProbeEngine(ignoresInputClosing: true)
    try await engine.spawnNow()
    let process = try #require(await engine.launched.first)
    await engine.beginEnding()
    #expect(process.isRunning, "meant to be still in its grace period")

    await engine.endItAgain()
    #expect(!process.isRunning, "returned while the process was still going")
    #expect(process.signals == [.terminate])
}

/// `installSession`'s backstop: a process installed over one still running
/// ends the older, never overwrites it — its reader would keep it, and the
/// engine, alive past `shutdown()`.
@Test(.timeLimit(.minutes(1))) func aSpawnOverARunningProcessEndsTheOlder() async throws {
    let engine = ProbeEngine()
    try await engine.spawnNow()
    await engine.launch()
    let launched = await engine.launched
    try #require(launched.count == 2)

    #expect(await ClaudeTestbed.until { !launched[0].isRunning }, "the older process was left running")
    #expect(launched[1].isRunning)
    await engine.shutdown()
    #expect(!launched[1].isRunning)
}
