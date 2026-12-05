//  EngineAdditionsTests.swift — what M4 adds to `Engine`: a synchronous id,
//  in-app sign-in and the usage meter.
//
//  Each addition has a default, so an engine with nothing to offer — a test's
//  recorder, `FakeEngine`, Claude's sign-in — conforms by saying nothing.

import Foundation
@testable import GlintCore
@testable import GlintEngines
import Testing

/// An engine that implements only what M3 required of it.
private actor BareEngine: Engine {
    nonisolated let id: EngineID = .chatgpt

    func status() async -> EngineStatus { .ready(Account(email: nil, plan: nil)) }
    func warm() async {}
    func start(_: Request) -> AsyncThrowingStream<EngineEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(.textDelta("OK"))
            continuation.yield(.done(nil))
            continuation.finish()
        }
    }

    func followUp(_: FollowUp) -> AsyncThrowingStream<EngineEvent, Error> { AsyncThrowingStream { $0.finish() } }
    func interrupt() async {}
    func endSession() async {}
    func listModels() async -> [ModelInfo] { [] }
}

// MARK: - The id

/// Read without `await`: `Coordinator` labels a turn with the engine that ran
/// it the moment the turn begins, not after a hop.
@Test func anEnginesIDIsReadSynchronously() {
    let engines: [any Engine] = [BareEngine(), FakeEngine(id: .chatgpt), ClaudeTestbed.engine(FakeClaudeHost())]
    #expect(engines.map { $0.id } == [.chatgpt, .chatgpt, .claude])
}

// MARK: - Sign-in

/// An engine that signs in elsewhere — Claude, in Terminal (ENGINES §3.9) —
/// has nothing to report in the app: the stream ends at once, and cancelling
/// is harmless.
@Test(.timeLimit(.minutes(1))) func signInDefaultsToNothingToReport() async {
    for engine in [BareEngine(), FakeEngine(), ClaudeTestbed.engine(FakeClaudeHost())] as [any Engine] {
        var events: [SignInEvent] = []
        for await event in await engine.beginSignIn(.deviceCode) { events.append(event) }
        #expect(events.isEmpty)
        await engine.cancelSignIn()
    }
}

/// THREAT-MODEL T6: a device code is a bearer credential until redeemed, so
/// no way of printing it — on its own or inside the event that carries it —
/// shows the code or where it is redeemed.
@Test func aDeviceCodeNeverPrints() throws {
    let url = try #require(URL(string: "https://example.invalid/device"))
    let challenge = DeviceCodeChallenge(verificationURL: url, userCode: "WXYZ-1234")
    let printed = [
        String(describing: challenge), String(reflecting: challenge), "\(challenge)",
        String(describing: SignInEvent.challenge(challenge)), String(reflecting: SignInEvent.challenge(challenge)),
        "\(SignInEvent.challenge(challenge))",
    ]
    for text in printed {
        #expect(!text.contains("WXYZ"), "printed: \(text)")
        #expect(!text.contains("example.invalid"), "printed: \(text)")
    }
}

// MARK: - Usage

/// An engine with no meter reports none: its stream ends at once, and asking
/// it to refresh does nothing.
@Test(.timeLimit(.minutes(1))) func usageDefaultsToNoReports() async {
    for engine in [BareEngine(), FakeEngine()] as [any Engine] {
        await engine.refreshUsage()
        var snapshots: [UsageSnapshot] = []
        for await snapshot in engine.usageUpdates { snapshots.append(snapshot) }
        #expect(snapshots.isEmpty)
    }
}

// MARK: - Claude's usage

/// ENGINES §4a L9: the captured `rate_limit_event` — five hours 9 % used,
/// seven days 21 %, status "allowed" — is the meter's snapshot, window by
/// window.
@Test func aRateLimitEventBecomesAUsageSnapshot() {
    let fiveHours = Date(timeIntervalSince1970: 1_789_862_400)
    let sevenDays = Date(timeIntervalSince1970: 1_790_226_000)
    let event = RateLimitEvent(status: "allowed", rateLimitType: "five_hour", resetsAt: fiveHours,
                               fiveHour: .init(utilization: 0.09, resetsAt: fiveHours),
                               sevenDay: .init(utilization: 0.21, resetsAt: sevenDays))
    let now = Date(timeIntervalSince1970: 1_789_850_000)

    #expect(ClaudeCodeEngine.usage(from: event, observedAt: now) == UsageSnapshot(
        primary: .init(usedFraction: 0.09, windowMinutes: 300, resetsAt: fiveHours),
        secondary: .init(usedFraction: 0.21, windowMinutes: 10080, resetsAt: sevenDays),
        usageAllowed: true, limitReached: false, observedAt: now
    ))
}

/// Only what the event says: a window with no utilisation is no window, and a
/// status word never seen on the wire is unknown — not a limit reached.
@Test(arguments: [("allowed", true), ("rejected", false), ("allowed_warning", nil), (nil, nil)] as [(String?, Bool?)])
func aRateLimitStatusIsReadOnlyWhereItIsKnown(status: String?, allowed: Bool?) {
    let event = RateLimitEvent(status: status, rateLimitType: nil, resetsAt: nil,
                               fiveHour: .init(utilization: nil, resetsAt: Date(timeIntervalSince1970: 1)),
                               sevenDay: nil)
    let snapshot = ClaudeCodeEngine.usage(from: event, observedAt: Date(timeIntervalSince1970: 0))

    #expect(snapshot.primary == nil && snapshot.secondary == nil)
    #expect(snapshot.usageAllowed == allowed)
    #expect(snapshot.limitReached == (allowed == false))
}

/// The real path: the `rate_limit_event` a turn carries reaches
/// `usageUpdates` as it arrives — nothing asked, nothing spent — and the meter
/// keeps it for a consumer that starts iterating later.
@Test(.timeLimit(.minutes(1))) func claudeReportsUsageFromItsTurns() async throws {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    let before = Date()
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)

    var updates = engine.usageUpdates.makeAsyncIterator()
    let snapshot = try #require(await updates.next())
    #expect(snapshot.primary == .init(usedFraction: 0.09, windowMinutes: 300,
                                      resetsAt: Date(timeIntervalSince1970: 1_789_862_400)))
    #expect(snapshot.secondary == .init(usedFraction: 0.21, windowMinutes: 10080,
                                        resetsAt: Date(timeIntervalSince1970: 1_790_226_000)))
    #expect(snapshot.usageAllowed == true)
    #expect(snapshot.observedAt >= before && snapshot.observedAt <= Date())
}

// MARK: - The engine's own default model

/// Records the model of every turn it is asked for.
private actor ModelRecorder: Engine {
    nonisolated let id: EngineID = .chatgpt
    private(set) var prepared: [String] = []
    private(set) var started: [String] = []

    func status() async -> EngineStatus { .ready(Account(email: nil, plan: nil)) }
    func warm() async {}
    func prepare(for request: Request) async { prepared.append(request.model) }
    func start(_ req: Request) -> AsyncThrowingStream<EngineEvent, Error> {
        started.append(req.model)
        return AsyncThrowingStream { continuation in
            continuation.yield(.textDelta("OK"))
            continuation.yield(.done(nil))
            continuation.finish()
        }
    }

    func followUp(_: FollowUp) -> AsyncThrowingStream<EngineEvent, Error> { AsyncThrowingStream { $0.finish() } }
    func interrupt() async {}
    func endSession() async {}
    func listModels() async -> [ModelInfo] { [] }
}

/// The self-test names no model unless it is given one: which model is the
/// default is provider knowledge, and stays in the engine (ARCHITECTURE §2.1
/// rule 2).
@Test(.timeLimit(.minutes(1))) func theSelfTestLeavesTheModelToTheEngine() async {
    let engine = ModelRecorder()
    let report = await EngineSelfTest.run(on: engine)

    #expect(report.outcome == .passed)
    #expect(Request.engineDefaultModel.isEmpty)
    #expect(await engine.prepared == [Request.engineDefaultModel])
    #expect(await engine.started == [Request.engineDefaultModel])
}

private func modelArgument(_ spec: SpawnSpec?) -> String? {
    spec.flatMap { spec in spec.arguments.firstIndex(of: "--model").map { spec.arguments[$0 + 1] } }
}

/// Claude resolves the engine's own choice to its default before anything
/// else has been preferred …
@Test(.timeLimit(.minutes(1))) func claudeResolvesTheEngineDefaultToItsDefault() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    let events = await ClaudeTestbed.collect(
        await engine.start(ClaudeTestbed.request(model: Request.engineDefaultModel))
    )

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(host.launches.count == 1)
    #expect(modelArgument(host.launches.first) == ClaudeRecipe.Settings().model)
}

/// … and to the user's choice after it: a request that names no model runs
/// in the warm process rather than respawning it on another.
@Test(.timeLimit(.minutes(1))) func claudeResolvesTheEngineDefaultToThePreferredModel() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    await engine.preferModel("opus")
    await engine.warm()
    let events = await ClaudeTestbed.collect(
        await engine.start(ClaudeTestbed.request(model: Request.engineDefaultModel))
    )

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(host.launches.count == 1, "the engine's own choice respawned the warm process")
    #expect(modelArgument(host.launches.first) == "opus")
}

/// The whole self-test on Claude with no model given: the timed turn runs in
/// the process `warm()` started, on the model it was started with.
@Test(.timeLimit(.minutes(1))) func claudesSelfTestRunsOnTheWarmProcess() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    await engine.preferModel("haiku")
    _ = await EngineSelfTest.run(on: engine)

    #expect(host.launches.filter { $0.arguments != ["auth", "status"] }.count == 1)
    #expect(modelArgument(host.launches.last { $0.arguments != ["auth", "status"] }) == "haiku")
}

// MARK: - The meter's fan-out

private func snapshot(_ fraction: Double) -> UsageSnapshot {
    UsageSnapshot(primary: .init(usedFraction: fraction, windowMinutes: 300, resetsAt: nil), secondary: nil,
                  usageAllowed: true, limitReached: false, observedAt: Date(timeIntervalSince1970: 0))
}

/// A consumer cancelled — an engine switch, a view's task gone — ends its
/// own stream only: a meter started afterwards hears the newest report and
/// the next. One shared `AsyncStream` ended for good on the first
/// cancellation, and every later consumer heard nothing.
@Test(.timeLimit(.minutes(1))) func aCancelledMeterDoesNotSilenceTheNext() async {
    let broadcaster = UsageBroadcaster()
    broadcaster.publish(snapshot(0.1))
    let first = Task {
        var heard: [UsageSnapshot] = []
        for await snapshot in broadcaster.stream() { heard.append(snapshot) }
        return heard
    }
    #expect(await ClaudeTestbed.until { broadcaster.consumerCount == 1 })
    first.cancel()
    #expect(await first.value.first == snapshot(0.1))
    #expect(await ClaudeTestbed.until { broadcaster.consumerCount == 0 })

    var next = broadcaster.stream().makeAsyncIterator()
    #expect(await next.next() == snapshot(0.1), "a new meter starts with the newest report")
    broadcaster.publish(snapshot(0.2))
    #expect(await next.next() == snapshot(0.2), "and hears the next")
}

/// Two meters at once both hear every report; the engine going ends both.
@Test(.timeLimit(.minutes(1))) func everyMeterHearsEveryReport() async {
    let broadcaster = UsageBroadcaster()
    var a = broadcaster.stream().makeAsyncIterator()
    var b = broadcaster.stream().makeAsyncIterator()
    broadcaster.publish(snapshot(0.3))
    #expect(await a.next() == snapshot(0.3))
    #expect(await b.next() == snapshot(0.3))
    broadcaster.finish()
    #expect(await a.next() == nil)
    #expect(await b.next() == nil)
    var late = broadcaster.stream().makeAsyncIterator()
    #expect(await late.next() == nil, "a stream asked for after the engine went ends at once")
}

/// A meter that starts while a report is being published ends on the newer
/// report, never the older: `Engine.usageUpdates` starts "with the newest
/// snapshot". The seed was yielded after the lock was let go, so a publish
/// in between delivered the newer report first and the older seed then
/// landed on top of it in the one-report buffer (the M4 review). The
/// interleaving, made to happen: the publish runs the moment the new stream
/// is registered (`afterRegistering`), where one from another thread can
/// land. With the seed yielded under the lock it is already in the buffer
/// by then, and the publish replaces it.
@Test(.timeLimit(.minutes(1))) func aPublishTheMomentAMeterIsRegisteredIsTheOneItKeeps() async {
    let broadcaster = UsageBroadcaster(afterRegistering: { $0.publish(snapshot(0.2)) })
    broadcaster.publish(snapshot(0.1))
    let stream = broadcaster.stream()
    broadcaster.finish()
    var heard: [UsageSnapshot] = []
    for await report in stream { heard.append(report) }
    #expect(heard == [snapshot(0.2)], "the older seed landed on top of the newer report")
}

/// The same race, left to the scheduler: `stream()` and `publish` on two
/// threads at once, many times — the review's probe (11 to 29 rounds in
/// 20,000 ended on the older report). A few instructions wide, so a run
/// that misses it proves little; the test above is the pin, this one that
/// the real race is gone too, and that nothing deadlocks under the lock.
@Test(.timeLimit(.minutes(1))) func aMeterStartedBesideAPublishEndsOnTheNewerReport() async {
    let rounds = 20000
    var stale = 0
    for _ in 0 ..< rounds {
        let broadcaster = UsageBroadcaster()
        broadcaster.publish(snapshot(0.1))
        let starting = Task.detached { broadcaster.stream() }
        let publishing = Task.detached { broadcaster.publish(snapshot(0.2)) }
        let stream = await starting.value
        await publishing.value
        broadcaster.finish()
        var last: UsageSnapshot?
        for await report in stream { last = report }
        if last != snapshot(0.2) { stale += 1 }
    }
    #expect(stale == 0, "\(stale) of \(rounds) meters ended on the older report")
}

/// The engine's own meter, through the same scenario: a consumer cancelled,
/// then a new one, which still hears the next turn's report.
@Test(.timeLimit(.minutes(1))) func claudesMeterSurvivesACancelledConsumer() async throws {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    let first = Task { for await _ in engine.usageUpdates {} }
    first.cancel()
    await first.value
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

    var updates = engine.usageUpdates.makeAsyncIterator()
    let report = try #require(await updates.next())
    #expect(report.usageAllowed == true)
}

/// Preferring "the engine's own choice" puts the configured default back,
/// rather than storing the empty model for the next warm spawn's `--model`.
@Test(.timeLimit(.minutes(1))) func preferringTheEnginesOwnChoiceRestoresTheDefault() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    await engine.preferModel("opus")
    await engine.preferModel(Request.engineDefaultModel)
    await engine.warm()

    let spawned = host.launches.first.flatMap { spec in
        spec.arguments.firstIndex(of: "--model").map { spec.arguments[$0 + 1] }
    }
    #expect(spawned == ClaudeRecipe.Settings().model)
}
