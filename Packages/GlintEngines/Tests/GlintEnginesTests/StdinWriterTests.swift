//  StdinWriterTests.swift — a process's stdin, written off the engine's
//  actor, one line at a time, in the order handed over (`SerialLineWriter`,
//  `RunningProcess.enqueue`).
//
//  Three levels: the writer on its own, with writes the test blocks and
//  releases; `FoundationProcess` against real children that do not read
//  yet, or ever; and `ClaudeCodeEngine` against a scripted `claude` whose
//  writes go through the real writer and stall where the test says — the
//  interleavings an interrupt, a reset and a shutdown meet when a turn's
//  message is a screenshot of megabytes (CLAUDE.md pattern 5).

import Darwin
import Foundation
@testable import GlintCore
@testable import GlintEngines
import Testing

/// What happened, in order, from whichever thread it happened on.
private final class Trace: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []

    func append(_ entry: String) { lock.withLock { stored.append(entry) } }
    var entries: [String] { lock.withLock { stored } }
}

/// A write that waits until the test opens it.
private final class Gate: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    func wait() { semaphore.wait() }
    func open() { semaphore.signal() }
}

private func describe(_ outcome: WriteOutcome) -> String {
    switch outcome {
    case .written: "written"
    case .failed: "failed"
    case .dropped: "dropped"
    }
}

// MARK: - The writer

@Suite("the stdin writer", .timeLimit(.minutes(1)))
struct SerialLineWriterTests {
    /// FIFO, one at a time, off the caller: `enqueue` returns while the
    /// first line is still blocked in its write, the others wait behind it,
    /// and they go in — and are reported — in the order handed over.
    @Test func linesGoInOneAtATimeInTheOrderHandedOver() async {
        let gate = Gate()
        let trace = Trace()
        let writer = SerialLineWriter(label: "test.stdin", write: { line in
            if line == "A" { gate.wait() }
            trace.append("write \(line)")
        }, close: { trace.append("close") })
        for line in ["A", "B", "C"] {
            writer.enqueue(line) { trace.append("\(line) \(describe($0))") }
        }
        #expect(await waitUntil { writer.isWriting && writer.waitingCount == 2 })
        #expect(trace.entries.isEmpty, "a line went in, or was reported, past the one still being written")

        gate.open()
        #expect(await waitUntil { trace.entries.count == 6 })
        #expect(trace.entries == ["write A", "A written", "write B", "B written", "write C", "C written"])
    }

    /// A close drops every line not yet begun, at once, and closes behind the
    /// line being written — never through it. A line handed over after the
    /// close is dropped before `enqueue` returns.
    @Test func aCloseDropsWhatHasNotBegunAndWaitsForTheLineInProgress() async {
        let gate = Gate()
        let trace = Trace()
        let writer = SerialLineWriter(label: "test.stdin", write: { line in
            if line == "A" { gate.wait() }
            trace.append("write \(line)")
        }, close: { trace.append("close") })
        for line in ["A", "B", "C"] {
            writer.enqueue(line) { trace.append("\(line) \(describe($0))") }
        }
        #expect(await waitUntil { writer.isWriting })

        writer.close()
        #expect(trace.entries == ["B dropped", "C dropped"],
                "the lines not yet begun are dropped as the close is asked")

        gate.open()
        #expect(await waitUntil { trace.entries.count == 5 })
        #expect(trace.entries == ["B dropped", "C dropped", "write A", "A written", "close"])

        writer.enqueue("D") { trace.append("D \(describe($0))") }
        #expect(trace.entries.last == "D dropped")
        writer.close()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(trace.entries.filter { $0 == "close" }.count == 1, "a second close closed again")
    }

    /// A write that fails breaks the pipe: every line behind it fails the
    /// same way, without being tried.
    @Test func aFailedWriteFailsEveryLineBehindIt() async {
        let trace = Trace()
        let writer = SerialLineWriter(label: "test.stdin", write: { line in
            trace.append("write \(line)")
            throw POSIXError(.EPIPE)
        }, close: {})
        for line in ["A", "B"] {
            writer.enqueue(line) { trace.append("\(line) \(describe($0))") }
        }
        #expect(await waitUntil { trace.entries.count == 3 })
        #expect(trace.entries == ["write A", "A failed", "B failed"])
    }

    /// `handOver` gives an outcome known before `enqueue` returned to the
    /// caller, and any other to `later` — one place, never both.
    @Test func handOverGivesEachOutcomeToOnePlace() async {
        let gate = Gate()
        let trace = Trace()
        let writer = SerialLineWriter(label: "test.stdin", write: { _ in gate.wait() }, close: {})
        let process = WriterOnly(writer)
        let atOnce = process.handOver("A") { trace.append("later \(describe($0))") }
        #expect(atOnce == nil, "a line on its way has no outcome yet")
        gate.open()
        #expect(await waitUntil { trace.entries == ["later written"] })

        writer.close()
        let dropped = process.handOver("B") { trace.append("later \(describe($0))") }
        #expect(dropped.map(describe) == "dropped")
        try? await Task.sleep(for: .milliseconds(50))
        #expect(trace.entries == ["later written"], "an outcome given at once also reached `later`")
    }
}

/// A process that is nothing but a writer, for `handOver`.
private final class WriterOnly: RunningProcess, @unchecked Sendable {
    let writer: SerialLineWriter
    init(_ writer: SerialLineWriter) { self.writer = writer }
    let processIdentifier: Int32 = 1
    let output = AsyncStream<Data> { $0.finish() }
    func enqueue(_ line: String, completion: @escaping @Sendable (WriteOutcome) -> Void) {
        writer.enqueue(line, completion: completion)
    }

    func write(_: String) throws {}
    func closeInput() { writer.close() }
    func send(_: ProcessSignal) {}
    var isRunning: Bool { true }
    func exitStatus() async -> Int32 { 0 }
}

// MARK: - Real children

@Suite("stdin of a real child", .serialized, .timeLimit(.minutes(1)))
struct FoundationStdinTests {
    /// A megabyte line to a child that does not read for a second: handing
    /// it over returns at once, the short line after it waits behind it, and
    /// both arrive whole and in order once the child reads.
    @Test func aLongLineDoesNotHoldTheCallerOrLetTheNextOvertakeIt() async throws {
        let process = try FoundationProcess(RealProcess.spec("/bin/sh", ["-c", "sleep 1; exec /bin/cat"]))
        let long = String(repeating: "x", count: 1 << 20) + "\n"
        let trace = Trace()
        let clock = ContinuousClock()
        let start = clock.now
        process.enqueue(long) { trace.append("long \(describe($0))") }
        process.enqueue("short\n") { trace.append("short \(describe($0))") }
        let handingOver = clock.now - start
        #expect(handingOver < .milliseconds(500), "enqueue waited \(handingOver) for a child that was not reading")

        let expected = Data((long + "short\n").utf8)
        let output = await RealProcess.within(.seconds(30)) { () -> Data in
            var collected = Data()
            for await chunk in process.output {
                collected.append(chunk)
                if collected.count >= expected.count { break }
            }
            return collected
        }
        #expect(output == expected)
        #expect(await waitUntil { trace.entries.count == 2 })
        #expect(trace.entries == ["long written", "short written"])
        process.closeInput()
        #expect(await RealProcess.within(.seconds(10)) { await process.exitStatus() } == 0)
    }

    /// `closeInput` while a long line is going in: the line after it is
    /// dropped at once, the long one goes in whole, and the end of file comes
    /// behind it — so the child reads the whole line, then exits 0.
    @Test func closingTheInputDropsWhatHasNotBegun() async throws {
        let process = try FoundationProcess(RealProcess.spec("/bin/sh", ["-c", "sleep 1; exec /bin/cat"]))
        let long = String(repeating: "y", count: 1 << 20) + "\n"
        let trace = Trace()
        process.enqueue(long) { trace.append("long \(describe($0))") }
        process.enqueue("after\n") { trace.append("after \(describe($0))") }
        #expect(await waitUntil { process.writer.isWriting })

        process.closeInput()
        #expect(trace.entries == ["after dropped"])
        let output = await RealProcess.within(.seconds(30)) { () -> Data in
            var collected = Data()
            for await chunk in process.output { collected.append(chunk) }
            return collected
        }
        #expect(output == Data(long.utf8), "the child did not read exactly the line in progress")
        #expect(trace.entries == ["after dropped", "long written"])
        #expect(await RealProcess.within(.seconds(10)) { await process.exitStatus() } == 0)
    }

    /// A child that never reads: the line stalls in the pipe, and ending the
    /// child fails it — `EPIPE`, not a trap and not a write that waits
    /// forever. What the interrupt ladder relies on when a reader stalls
    /// under a screenshot (ENGINES §3.7).
    @Test func aStalledLineFailsWhenTheChildEnds() async throws {
        let process = try FoundationProcess(RealProcess.spec("/bin/sleep", ["30"]))
        let trace = Trace()
        process.enqueue(String(repeating: "z", count: 1 << 20) + "\n") { trace.append(describe($0)) }
        #expect(await waitUntil { process.writer.isWriting })
        try await Task.sleep(for: .milliseconds(200))
        #expect(trace.entries.isEmpty, "a megabyte went into a pipe nobody reads")

        process.send(.kill)
        #expect(await waitUntil(.seconds(10)) { trace.entries == ["failed"] })
        #expect(await RealProcess.isGone(process.processIdentifier))
    }
}

// MARK: - The engine, with a writer that stalls

/// A turn whose message is longer than any fixed command: a screenshot.
private func screenshotRequest() throws -> Request {
    Request(profile: .readOnly, system: "System A",
            user: "Rewrite the text inside <selection>.\n\n<selection>hi</selection>",
            model: "sonnet", effort: .low, images: [try TestImages.attachment(bytes: 150_000)])
}

private let longLine = ClaudeBehaviour.longerThan(100_000)

@Suite("ClaudeCodeEngine with a stdin writer that stalls", .timeLimit(.minutes(1)))
struct StalledWriteEngineTests {
    /// The reader stops under the turn's message. `interrupt()` still
    /// returns — its control request waits behind the message, the ladder
    /// escalates on its own timers to SIGINT and then ends the turn and the
    /// process — and the stream ends `.done`, within the ladder's bound.
    /// Before the writer, the write held the actor, and nothing that needs
    /// it — `interrupt()` above all — could run until the reader read.
    @Test func interruptReturnsWhileAWriteStalls() async throws {
        var behaviour = ClaudeBehaviour.standard
        behaviour.writesOffActor = true
        behaviour.stallsLine = longLine
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let stream = await engine.start(try screenshotRequest())
        let consumer = Task { await ClaudeTestbed.collect(stream) }
        #expect(await ClaudeTestbed.until { host.last?.stalledWrites == 1 }, "the message never stalled")
        let process = try #require(host.last)

        let interrupted: Void? = await RealProcess.within(.seconds(15)) { await engine.interrupt() }
        if interrupted == nil { process.exit(137) }   // unblock a write held on the actor
        #expect(interrupted != nil, "interrupt() did not return while the turn's message was stalled")
        let events = await RealProcess.within(.seconds(15)) { await consumer.value }
        #expect(events?.last?.isDone == true)
        #expect(process.signals == [.interrupt, .terminate], "the ladder's SIGINT, then the quit's SIGTERM")
        #expect(!process.written.contains(.control(subtype: "interrupt")),
                "the control request overtook the message it was behind")
        #expect(!process.isRunning)
    }

    /// The interrupt's control request is handed over while the turn's
    /// message is still going in: it reaches the process after the message,
    /// never before — the CLI reads the turn, then its interrupt, and ends
    /// the turn with the measured receipt.
    @Test func controlRequestFollowsPendingLine() async throws {
        let timers = ManualTimers()
        var behaviour = ClaudeBehaviour.standard
        behaviour.writesOffActor = true
        behaviour.stallsLine = longLine
        behaviour.turn = WireFixtures.interruptTurn
        behaviour.emitFirst = 5
        behaviour.interruptAnswer = Array(WireFixtures.interruptTurn.dropFirst(5))
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host, turnWaitTimers: timers)
        let stream = await engine.start(try screenshotRequest())
        let consumer = Task { await ClaudeTestbed.collect(stream) }
        #expect(await ClaudeTestbed.until { host.last?.stalledWrites == 1 })
        let process = try #require(host.last)

        let interrupting = Task { await engine.interrupt() }
        // Rung 1's wait has begun: its control request has been handed over.
        #expect(await ClaudeTestbed.until { timers.started >= 1 })
        process.releaseStall()

        let events = await RealProcess.within(.seconds(15)) { await consumer.value }
        timers.fireAll()
        _ = await interrupting.value
        #expect(events?.last?.isDone == true)
        #expect(ClaudeTestbed.text(events ?? []) == "The plan has three parts")
        let lines = process.log.compactMap { if case let .line(written) = $0 { written } else { nil } }
        guard let message = lines.firstIndex(where: { if case .userWithImages = $0 { true } else { false } }),
              let interrupt = lines.firstIndex(of: .control(subtype: "interrupt"))
        else {
            Issue.record("expected the message and the interrupt, got \(lines)")
            return
        }
        #expect(message < interrupt, "the control request overtook the turn's message")
        await engine.shutdown()
    }

    /// The pipe breaks under the turn's message while the process runs on:
    /// the turn ends `.processDied` from the writer's word, not at the
    /// watchdog — its process never says anything about it.
    @Test func failedTurnWriteEndsTurnAsProcessDied() async throws {
        var behaviour = ClaudeBehaviour.standard
        behaviour.writesOffActor = true
        behaviour.failsLine = longLine
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let stream = await engine.start(try screenshotRequest())
        let events = await RealProcess.within(.seconds(30)) { await ClaudeTestbed.collect(stream) }
        #expect(events.map { $0.map(\.errorKind) } == [.processDied], "the turn did not end on the failed write")
        #expect(host.last?.isRunning == true, "the turn ended with the process, not with its message")
        await engine.shutdown()
    }

    /// The user asked to stop, and then the pipe broke under the turn's
    /// message while the process ran on: the turn ends `.done` — the stop
    /// the user asked for, as a process's end after an interrupt does (G5)
    /// — not `.processDied`, and it ends from the writer's word, before the
    /// ladder's first timer has fired or any signal is sent.
    @Test func failedTurnWriteAfterAnInterruptEndsDone() async throws {
        let timers = ManualTimers()
        var behaviour = ClaudeBehaviour.standard
        behaviour.writesOffActor = true
        behaviour.stallsLine = longLine
        behaviour.failsLine = longLine
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host, turnWaitTimers: timers)
        let stream = await engine.start(try screenshotRequest())
        let consumer = Task { await ClaudeTestbed.collect(stream) }
        #expect(await ClaudeTestbed.until { host.last?.stalledWrites == 1 }, "the message never stalled")
        let process = try #require(host.last)

        let interrupting = Task { await engine.interrupt() }
        // Rung 1's wait has begun: the interrupt is asked for, and its
        // control request is behind the message.
        #expect(await ClaudeTestbed.until { timers.started >= 1 })
        process.releaseStall()

        let events = await RealProcess.within(.seconds(15)) { await consumer.value }
        #expect(events?.map(\.errorKind) == [nil], "expected one event, .done; got \(events ?? [])")
        #expect(events?.last?.isDone == true)
        #expect(process.isRunning, "the turn ended with the process, not with its message")
        #expect(process.signals.isEmpty, "the ladder reached a signal before the failed write ended the turn")
        timers.fireAll()
        _ = await interrupting.value
        await engine.shutdown()
    }

    /// The writer has dropped the turn's message before handing it over
    /// returned — its input closed while the process still ran. The turn
    /// ends `.processDied` at once: that outcome goes to the caller and to no
    /// one else (`handOver`), so a `writeTurn` that let it pass would leave
    /// the turn marked written with nothing coming to end it.
    @Test func turnMessageDroppedAtOnceEndsTheTurn() async throws {
        var behaviour = ClaudeBehaviour.standard
        behaviour.dropsLine = longLine
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let stream = await engine.start(try screenshotRequest())
        let events = await RealProcess.within(.seconds(10)) { await ClaudeTestbed.collect(stream) }
        #expect(events?.map(\.errorKind) == [.processDied], "the turn did not end on the dropped message")
        #expect(host.last?.isRunning == true, "the turn ended with the process, not with its message")
        #expect(host.last?.written.contains { if case .userWithImages = $0 { true } else { false } } == false,
                "the dropped message was written")
        await engine.shutdown()
    }

    /// A fixed command the writer drops — the input closed before its turn
    /// came — is `.abandoned` at once: the pre-flight's `/clear` ends the
    /// start-up as stopped, not after the command timeout as unanswered.
    @Test func droppedCommandIsAbandoned() async throws {
        var behaviour = ClaudeBehaviour.standard
        behaviour.writesOffActor = true
        behaviour.dropsLine = { FakeClaudeProcess.decode($0) == .user(ClaudeRecipe.clear) }
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host, commandTimeout: .seconds(90))
        let stream = await engine.start(ClaudeTestbed.request())
        let events = await RealProcess.within(.seconds(30)) { await ClaudeTestbed.collect(stream) }
        let only = try #require(events?.first, "the start-up waited for the dropped /clear's timeout")
        guard case let .error(error) = only else {
            Issue.record("expected an error, got \(only)")
            return
        }
        #expect(events?.count == 1)
        #expect(error.kind == .processDied)
        #expect(error.message == "Claude was stopped during start-up.")
        #expect(host.last?.rawLines.isEmpty == true, "the dropped /clear was written")
        await engine.shutdown()
    }
}
