//  EngineSelfTestTests.swift — "Run self-test", against `FakeEngine`.

import Foundation
@testable import GlintCore
@testable import GlintEngines
import Testing

private func capture(_ chunks: [String]) -> FakeCapture {
    FakeCapture(
        deltas: chunks.enumerated().map { FakeCapture.Delta(text: $1, offset: .milliseconds(10 * ($0 + 1))) },
        completion: .milliseconds(10 * (chunks.count + 1)),
        usage: nil,
        provenance: "self-test fixture"
    )
}

private func engine(_ turn: FakeTurn, status: EngineStatus = .ready(Account(email: nil, plan: "max"))) -> FakeEngine {
    FakeEngine(script: FakeScript(turns: [turn]), status: status, sleeper: { _ in })
}

@Test func theWordComingBackPasses() async {
    let fake = engine(.stream(capture(["O", "K"])))
    let report = await EngineSelfTest.run(on: fake)

    #expect(report.outcome == .passed)
    #expect(report.simulated)
    guard let first = report.firstToken, let total = report.total else {
        Issue.record("a passing self-test reports both timings")
        return
    }
    #expect(first <= total)
    // Warmed before the timed turn, and the conversation reset after it.
    #expect(await fake.warmCount == 1)
    #expect(await fake.endSessionCount == 1)
}

@Test(arguments: ["OK", "ok", "OK.", "  \"OK\"\n"])
func punctuationAndCaseAreForgiven(answer: String) {
    #expect(EngineSelfTest.isExpected(answer))
}

@Test(arguments: ["Sure, OK", "OKAY", "Not OK", ""])
func anythingElseIsNotTheWord(answer: String) {
    #expect(!EngineSelfTest.isExpected(answer))
}

@Test func anotherAnswerIsReportedAsSuch() async {
    let report = await EngineSelfTest.run(on: engine(.stream(capture(["Sure", ", OK"]))))
    #expect(report.outcome == .unexpectedAnswer)
}

/// Not signed in means no turn at all — nothing is warmed, nothing is sent.
@Test func anEngineThatIsNotReadyIsNotAsked() async {
    let fake = engine(.stream(capture(["OK"])), status: .notSignedIn)
    let report = await EngineSelfTest.run(on: fake)

    #expect(report.outcome == .notReady(.notSignedIn))
    #expect(await fake.warmCount == 0)
    #expect(await fake.turnsStarted == 0)
}

/// G1 refusing to send is a self-test failure, reported with its kind — the
/// error row's "Run self-test" leads here.
@Test func aRefusalIsAFailureWithItsKind() async {
    let fake = engine(.failure(FakeEngine.sampleError(.invariantFailed)))
    let report = await EngineSelfTest.run(on: fake)

    guard case let .failed(error) = report.outcome else {
        Issue.record("expected a failure, got \(report.outcome)")
        return
    }
    #expect(error.kind == .invariantFailed)
    #expect(await fake.endSessionCount == 1)
}

@Test func nothingBackIsAnEmptyResult() async {
    let report = await EngineSelfTest.run(on: engine(.empty))
    guard case let .failed(error) = report.outcome else {
        Issue.record("expected a failure, got \(report.outcome)")
        return
    }
    #expect(error.kind == .emptyResult)
}

/// Holds a `FakeEngine`'s playback until opened: a turn that is still live.
private actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        for waiter in waiting { waiter.resume() }
        waiting = []
    }
}

/// A self-test asked for while a popover's turn is live gets `.busy` (G12) —
/// and leaves that turn alone: no reset, so nothing interrupts it or clears
/// the conversation it is in.
@Test(.timeLimit(.minutes(1))) func aSelfTestThatIsBusyLeavesTheLiveTurnAlone() async {
    let gate = Gate()
    let fake = FakeEngine(script: FakeScript(turns: [.stream(capture(["Hello", " there"]))]),
                          sleeper: { _ in await gate.wait() })
    let live = await fake.start(EngineSelfTest.request(model: "sonnet"))
    let consumer = Task { await ClaudeTestbed.collect(live) }

    let report = await EngineSelfTest.run(on: fake)
    guard case let .failed(error) = report.outcome else {
        Issue.record("expected a failure, got \(report.outcome)")
        return
    }
    #expect(error.kind == .busy)
    #expect(await fake.endSessionCount == 0)

    await gate.open()
    let events = await consumer.value
    #expect(ClaudeTestbed.text(events) == "Hello there")
    #expect(events.last?.isDone == true)
}

/// The same against the real engine: the live turn's answer arrives whole,
/// rather than cut short by the self-test's reset.
@Test(.timeLimit(.minutes(1))) func aSelfTestThatIsBusyDoesNotCutTheLiveAnswerShort() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.emitFirst = 6   // streaming: two deltas so far
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let live = await engine.start(ClaudeTestbed.request(system: PromptBuilder.systemPrompt()))
    let consumer = Task { await ClaudeTestbed.collect(live) }
    #expect(await ClaudeTestbed.until { host.processes.last?.userTexts.count == 3 })
    let process = try #require(host.processes.last)

    let report = await EngineSelfTest.run(on: engine)
    guard case let .failed(error) = report.outcome else {
        Issue.record("expected a failure, got \(report.outcome)")
        return
    }
    #expect(error.kind == .busy)
    process.emit(Array(WireFixtures.rewriteTurn.dropFirst(6)))   // the rest of the answer
    let events = await consumer.value

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(events.last?.isDone == true)
    #expect(process.isRunning)
    #expect(!process.written.contains(.control(subtype: "interrupt")))
}

/// The request is a real one — built by `PromptBuilder`, the word inside
/// `<selection>` — and carries the system prompt `warm()` spawns with, so the
/// timed turn is warm rather than a `/clear` in disguise.
@Test func theRequestIsBuiltLikeEveryOther() {
    let request = EngineSelfTest.request(model: "sonnet")
    #expect(request.user.hasPrefix(PromptBuilder.instructionLine))
    #expect(request.user.contains("<selection>\nOK\n</selection>"))
    #expect(request.system == PromptBuilder.systemPrompt())
    #expect(request.profile == .readOnly)
    #expect(request.model == "sonnet")
}

/// Records what the self-test asks of an engine, in order.
private actor RecordingEngine: Engine {
    nonisolated let id: EngineID = .claude
    private(set) var calls: [String] = []
    private(set) var prepared: [String] = []
    private(set) var started: [String] = []

    func status() async -> EngineStatus { .ready(Account(email: nil, plan: "max")) }
    func warm() async { calls.append("warm") }
    func prepare(for request: Request) async {
        calls.append("prepare")
        prepared.append(request.user)
    }

    func start(_ req: Request) -> AsyncThrowingStream<EngineEvent, Error> {
        calls.append("start")
        started.append(req.user)
        return AsyncThrowingStream { continuation in
            continuation.yield(.textDelta("OK"))
            continuation.yield(.done(nil))
            continuation.finish()
        }
    }

    func followUp(_: FollowUp) -> AsyncThrowingStream<EngineEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    func interrupt() async {}
    func endSession() async { calls.append("endSession") }
    func listModels() async -> [ModelInfo] { [] }
}

/// The clock starts on a ready engine: warmed, then readied for the very
/// request it times — so a process left on another app's system prompt
/// changes back before, not during, the measurement (review finding 6).
@Test func theSelfTestReadiesTheEngineForItsRequestBeforeTiming() async {
    let engine = RecordingEngine()
    let report = await EngineSelfTest.run(on: engine)

    #expect(report.outcome == .passed)
    #expect(await engine.calls == ["warm", "prepare", "start", "endSession"])
    #expect(await engine.prepared == engine.started)
}

/// The same rule, timed: the self-test's clock moves only inside `warm()`
/// and `prepare(for:)` — 5 s each, as a cold spawn and a pre-flight would —
/// so a timing that took in either reads 5 s or more. The test above checks
/// the order of the calls, not where the clock starts: moving the start
/// above `warm()` left every test green (the M4 review), and `firstToken`
/// and `total` are what the owner reads off for "first token ≤ 1.2 s,
/// warm", Codex's acceptance number as well as Claude's.
@Test(.timeLimit(.minutes(1))) func theSelfTestsClockStartsOnceTheEngineIsReady() async throws {
    let clock = SteppedClock()
    let engine = SlowToReadyEngine(clock: clock)
    let report = await EngineSelfTest.run(on: engine, model: "sonnet", clock: clock)

    #expect(report.outcome == .passed)
    #expect(await engine.readied == 2, "warmed and prepared, each moving the clock")
    let total = try #require(report.total)
    let firstToken = try #require(report.firstToken)
    #expect(total < .seconds(5), "the timed turn took in readying the engine: \(total)")
    #expect(firstToken < .seconds(5), "the first token took in readying the engine: \(firstToken)")
}

/// A clock that moves only when the engine moves it, and whose sleeps
/// return at once: `ManualClock`'s wait for the test, and would hold the
/// self-test's deadline loop until the time limit.
private final class SteppedClock: Clock, @unchecked Sendable {
    typealias Instant = ManualClock.Instant

    private let lock = NSLock()
    private var current = Instant(offset: .zero)

    var now: Instant { lock.withLock { current } }
    var minimumResolution: Duration { .zero }

    func sleep(until _: Instant, tolerance _: Duration?) async throws {
        await Task.yield()
    }

    func advance(by duration: Duration) {
        lock.withLock { current = current.advanced(by: duration) }
    }
}

/// A ready engine whose readying takes 5 s of `clock`'s time per call, and
/// whose one turn says the word at once.
private actor SlowToReadyEngine: Engine {
    nonisolated let id: EngineID = .claude
    private let clock: SteppedClock
    private(set) var readied = 0

    init(clock: SteppedClock) { self.clock = clock }

    func status() async -> EngineStatus { .ready(Account(email: nil, plan: "max")) }

    func warm() async {
        clock.advance(by: .seconds(5))
        readied += 1
    }

    func prepare(for _: Request) async {
        clock.advance(by: .seconds(5))
        readied += 1
    }

    func start(_: Request) -> AsyncThrowingStream<EngineEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(.textDelta("OK"))
            continuation.yield(.done(nil))
            continuation.finish()
        }
    }

    func followUp(_: FollowUp) -> AsyncThrowingStream<EngineEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    func interrupt() async {}
    func endSession() async {}
    func listModels() async -> [ModelInfo] { [] }
}

/// A stalled turn ends the self-test at the popover's own no-delta deadline:
/// `.timedOut`, its turn interrupted, its session still reset as its own.
/// The self-test runs where a session ending runs, so a popover's first turn
/// waits behind it — unbounded, it held that turn until the popover's own
/// watchdog interrupted the self-test's turn instead.
@Test(.timeLimit(.minutes(1))) func aStalledSelfTestEndsAtTheDeadline() async {
    let fake = FakeEngine(
        script: FakeScript(turns: [.stalls(capture(["O"]), afterDeltas: 1, silence: .seconds(3600))]),
        sleeper: { try await Task.sleep(for: $0) }
    )
    let report = await EngineSelfTest.run(on: fake, model: "sonnet", clock: ContinuousClock(),
                                          noDeltaDeadline: .milliseconds(300))

    guard case let .failed(error) = report.outcome else {
        Issue.record("expected a failure, got \(report.outcome)")
        return
    }
    #expect(error.kind == .timedOut)
    #expect(await fake.interruptCount >= 1)
    #expect(await fake.endSessionCount == 1)
}

/// The deadline restarts at each event, as a popover's does: a turn whose
/// deltas keep coming, each well inside it, passes however long it takes in
/// all. Counted from the request alone it would be cut off part-way.
///
/// On a clock the test moves (`ManualClock`) and a stream it feeds one event
/// at a time (`SteppedEngine`): every gap is exactly 200 ms against a 300 ms
/// deadline, and each step waits for what it needs to have happened — the
/// event noted, the deadline loop back asleep — rather than for a real sleep
/// to be long enough. The real-time version left 100 ms of slack and failed
/// under load (the 2026-10-06 review; load average about 25).
@Test(.timeLimit(.minutes(1))) func aSlowButSteadySelfTestIsNotCutOff() async throws {
    let clock = ManualClock()
    let feed = Feed()
    let engine = SteppedEngine(feed: feed)
    let finished = Flag()
    let run = Task {
        let report = await EngineSelfTest.run(on: engine, model: "sonnet", clock: clock,
                                              noDeltaDeadline: .milliseconds(300))
        finished.set()
        return report
    }
    // The turn is live: its consumer waits for the first event, and the
    // deadline loop sleeps.
    try #require(await ClaudeTestbed.until(.seconds(20)) { feed.asked == 1 && clock.sleepers == 1 })

    let events: [(at: Int, event: EngineEvent)] = [(200, .textDelta("O")), (400, .textDelta("K")), (600, .done(nil))]
    for (index, step) in events.enumerated() {
        // 200 ms with nothing arriving: the loop wakes, checks the deadline
        // and sleeps again — or, cut off, ends the self-test.
        clock.advance(to: .milliseconds(step.at))
        try #require(await ClaudeTestbed.until(.seconds(20)) { clock.sleepers == 1 || finished.isSet })
        if finished.isSet { break }
        // The event arrives now, and is noted before time moves on: the
        // consumer has asked for the next one.
        feed.send(step.event)
        try #require(await ClaudeTestbed.until(.seconds(20)) { feed.asked == index + 2 })
    }
    if !finished.isSet {
        feed.send(nil) // The stream ends after `.done`.
    }
    // The loop notices the finished turn when it next wakes; each nudge is
    // well inside the deadline.
    while !finished.isSet {
        clock.advance(by: .milliseconds(20))
        try #require(await ClaudeTestbed.until(.seconds(20)) { clock.sleepers == 1 || finished.isSet })
    }

    let report = await run.value
    #expect(report.outcome == .passed)
    #expect(await engine.ended)
}

/// A clock only the test moves. `EngineSelfTest` reads it for every
/// timestamp and sleeps on it between deadline checks; a sleep returns when
/// the test advances past its deadline, or throws when cancelled.
private final class ManualClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        let offset: Duration
        func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Duration { other.offset - offset }
        static func < (lhs: Instant, rhs: Instant) -> Bool { lhs.offset < rhs.offset }
    }

    private let lock = NSLock()
    private var current = Instant(offset: .zero)
    private var waiting: [Int: (deadline: Instant, continuation: CheckedContinuation<Void, Error>)] = [:]
    private var cancelled: Set<Int> = []
    private var counter = 0

    var now: Instant { lock.withLock { current } }
    var minimumResolution: Duration { .zero }

    /// How many sleeps are waiting for the clock to move.
    var sleepers: Int { lock.withLock { waiting.count } }

    func sleep(until deadline: Instant, tolerance _: Duration?) async throws {
        let id = lock.withLock { () -> Int in
            counter += 1
            return counter
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let outcome = lock.withLock { () -> Bool? in
                    if cancelled.contains(id) { return false }
                    if deadline <= current { return true }
                    waiting[id] = (deadline, continuation)
                    return nil
                }
                switch outcome {
                case true?: continuation.resume()
                case false?: continuation.resume(throwing: CancellationError())
                case nil: break
                }
            }
        } onCancel: {
            let continuation = lock.withLock { () -> CheckedContinuation<Void, Error>? in
                cancelled.insert(id)
                return waiting.removeValue(forKey: id)?.continuation
            }
            continuation?.resume(throwing: CancellationError())
        }
    }

    func advance(to offset: Duration) {
        let due = lock.withLock { () -> [CheckedContinuation<Void, Error>] in
            current = Instant(offset: offset)
            let ready = waiting.filter { $0.value.deadline <= current }
            for id in ready.keys { waiting[id] = nil }
            return ready.values.map(\.continuation)
        }
        for continuation in due { continuation.resume() }
    }

    func advance(by duration: Duration) {
        advance(to: now.offset + duration)
    }
}

/// The turn's events, handed over one at a time by the test. `asked` counts
/// the consumer's requests for the next one: it has noted every earlier
/// event by the time it asks again.
private final class Feed: @unchecked Sendable {
    private let lock = NSLock()
    private var requests = 0
    private var pending: CheckedContinuation<EngineEvent?, Error>?
    private var isCancelled = false

    var asked: Int { lock.withLock { requests } }

    func next() async throws -> EngineEvent? {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<EngineEvent?, Error>) in
                let cancelledAlready = lock.withLock { () -> Bool in
                    requests += 1
                    if isCancelled { return true }
                    pending = continuation
                    return false
                }
                if cancelledAlready { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let continuation = lock.withLock { () -> CheckedContinuation<EngineEvent?, Error>? in
                isCancelled = true
                defer { pending = nil }
                return pending
            }
            continuation?.resume(throwing: CancellationError())
        }
    }

    func send(_ event: EngineEvent?) {
        let continuation = lock.withLock { () -> CheckedContinuation<EngineEvent?, Error>? in
            defer { pending = nil }
            return pending
        }
        continuation?.resume(returning: event)
    }
}

/// A ready engine whose one turn is whatever the test feeds it.
private actor SteppedEngine: Engine {
    nonisolated let id: EngineID = .claude
    private let feed: Feed
    private(set) var ended = false

    init(feed: Feed) { self.feed = feed }

    func status() async -> EngineStatus { .ready(Account(email: nil, plan: "max")) }
    func warm() async {}

    func start(_: Request) -> AsyncThrowingStream<EngineEvent, Error> {
        let feed = feed
        return AsyncThrowingStream(unfolding: { try await feed.next() })
    }

    func followUp(_: FollowUp) -> AsyncThrowingStream<EngineEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    func interrupt() async {}
    func endSession() async { ended = true }
    func listModels() async -> [ModelInfo] { [] }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
