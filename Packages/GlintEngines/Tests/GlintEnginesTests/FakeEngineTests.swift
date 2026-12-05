//  FakeEngineTests.swift — the fake holds the engine contract.
//
//  Every test here is about a guarantee with a visible consequence in the UI.
//  If the fake did not hold them, M1 would sign off a feel that M3 cannot
//  deliver.
//
//  Nothing here spawns a process or touches the network, and the default
//  sleeper is replaced so the suite runs in milliseconds.

import Foundation
import Testing
@testable import GlintCore
@testable import GlintEngines

private let instantSleeper: @Sendable (Duration) async throws -> Void = { _ in }

private func collect(_ stream: AsyncThrowingStream<EngineEvent, Error>) async throws -> [EngineEvent] {
    var events: [EngineEvent] = []
    for try await event in stream { events.append(event) }
    return events
}

private extension [EngineEvent] {
    var text: String {
        compactMap { if case let .textDelta(delta) = $0 { delta } else { nil } }.joined()
    }

    var errors: [EngineError] {
        compactMap { if case let .error(error) = $0 { error } else { nil } }
    }

    var doneUsages: [Usage?] {
        compactMap { if case let .done(usage) = $0 { .some(usage) } else { nil } }
    }
}

// MARK: - The happy path

@Suite("FakeEngine: a well-formed stream")
struct FakeEngineStreamTests {
    @Test("a turn is deltas in order, then exactly one done with usage")
    func wellFormedStream() async throws {
        let engine = FakeEngine(script: .always(.stream(.rewrite)), sleeper: instantSleeper)
        let events = try await collect(await engine.start(Fixture.request()))

        #expect(events.count == FakeCapture.rewrite.deltas.count + 1)
        #expect(events.text == FakeCapture.rewrite.text)
        #expect(events.doneUsages.count == 1)
        #expect(events.doneUsages.first ?? nil == FakeCapture.rewrite.usage)
        #expect(events.errors.isEmpty)

        if case .done = events.last {} else {
            Issue.record("a stream must end with .done (G5)")
        }
    }

    @Test("the script advances, then repeats its last turn")
    func scriptAdvances() async throws {
        let engine = FakeEngine(script: .designPrototype, sleeper: instantSleeper)
        var answers: [String] = []
        for _ in 0 ..< 4 {
            answers.append(try await collect(await engine.start(Fixture.request())).text)
        }
        #expect(answers == [
            FakeCapture.rewrite.text,
            FakeCapture.reply.text,
            FakeCapture.summary.text,
            FakeCapture.summary.text,
        ])
    }

    @Test("a forced turn overrides the script exactly once")
    func overrideAppliesOnce() async throws {
        let engine = FakeEngine(script: .always(.stream(.rewrite)), sleeper: instantSleeper)
        await engine.setNextTurn(.failure(FakeEngine.sampleError(.rateLimit)))

        let first = try await collect(await engine.start(Fixture.request()))
        #expect(first.errors.map(\.kind) == [.rateLimit])

        let second = try await collect(await engine.start(Fixture.request()))
        #expect(second.text == FakeCapture.rewrite.text)
    }

    @Test("warm, endSession and listModels behave as the contract says")
    func sessionBookkeeping() async {
        let engine = FakeEngine(sleeper: instantSleeper)
        await engine.warm()
        await engine.warm()
        await engine.endSession()

        #expect(await engine.warmCount == 2) // G4: idempotent and repeatable
        #expect(await engine.endSessionCount == 1)
        #expect(await engine.listModels().contains { $0.isDefault })
        #expect(await engine.status() == .ready(Account(email: nil, plan: "max")))
        #expect(engine.id == .claude)
    }
}

// MARK: - The failure paths the UI has to render

@Suite("FakeEngine: simulated failures")
struct FakeEngineFailureTests {
    @Test("every engine-side error kind can be produced, one event and no text")
    func everyErrorKind() async throws {
        let engine = FakeEngine(script: .everyErrorKind, sleeper: instantSleeper)
        var kinds: [EngineError.Kind] = []

        for _ in FakeScript.everyErrorKind.turns {
            let events = try await collect(await engine.start(Fixture.request()))
            #expect(events.count == 1, "an error turn emits exactly one event")
            #expect(events.text.isEmpty, "no user-visible text comes out of a failed turn")
            kinds += events.errors.map(\.kind)
        }

        #expect(kinds == [
            .notInstalled, .notSignedIn, .noPlanAccess, .shellUnavailable, .rateLimit, .overloaded,
            .billing, .authFailed, .invariantFailed, .processDied, .protocolDrift, .cliChanged, .busy,
            .imagesUnsupported,
        ])
    }

    @Test("the three rendered messages read like a provider, not like a log line")
    func renderedErrorMessages() {
        // `message` is diagnostic everywhere except the usage-limit card, which
        // renders the provider's own text and carries `.overloaded` and
        // `.billing` onto the same card (DESIGN §9.4, ARCHITECTURE §3.2). So
        // these three, and only these three, have to survive being read aloud.
        for kind in [EngineError.Kind.rateLimit, .overloaded, .billing] {
            let message = FakeEngine.sampleError(kind).message
            #expect(!message.contains("_"), "no underscored enum value belongs in \(kind)'s message")
            #expect(!message.contains("/"), "no wire path belongs in \(kind)'s message")
            #expect(message.hasSuffix("."), "\(kind)'s message is a sentence")
        }

        // The usage-limit sample has to overflow **both** cuts — first sentence,
        // then 140 characters — or the branch DESIGN §6.5 and check 58 ask the
        // M1 sign-off to judge cannot be reached during the walkthrough.
        let limit = FakeEngine.sampleError(.rateLimit).message
        let firstSentence = limit.firstIndex(of: ".")
            .map { limit.distance(from: limit.startIndex, to: $0) + 1 } ?? limit.count
        #expect(firstSentence > 140, "the 140-character cap never bites on a \(firstSentence)-character sentence")
        #expect(limit.count > firstSentence, "a second sentence is what the first-sentence trim removes")
    }

    @Test("a rate-limit error carries a reset time, which is what the card shows")
    func rateLimitCarriesResetAt() async throws {
        let engine = FakeEngine(
            script: .always(.failure(FakeEngine.sampleError(.rateLimit))),
            sleeper: instantSleeper
        )
        let error = try #require(try await collect(await engine.start(Fixture.request())).errors.first)
        #expect(error.kind == .rateLimit)
        #expect(error.resetAt != nil)
    }

    @Test("an empty result is a well-formed done, not an error")
    func emptyResult() async throws {
        // `.emptyResult` is Coordinator's to synthesise; the engine's job is
        // to finish the turn honestly (ARCHITECTURE §3.2).
        let engine = FakeEngine(script: .always(.empty), sleeper: instantSleeper)
        let events = try await collect(await engine.start(Fixture.request()))

        #expect(events.errors.isEmpty)
        #expect(events.doneUsages.count == 1)
        #expect(events.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @Test("a stalled turn goes quiet for a measurable silence and still terminates")
    func stalledStream() async throws {
        let recorder = SleepRecorder()
        let engine = FakeEngine(
            script: .always(.stalls(.rewrite, afterDeltas: 2, silence: .seconds(30))),
            sleeper: recorder.sleeper
        )
        let events = try await collect(await engine.start(Fixture.request()))

        #expect(events.filter { if case .textDelta = $0 { true } else { false } }.count == 2)
        #expect(recorder.durations.contains(.seconds(30)), "the 20 s deadline needs a silence longer than it")
        // G5 has no exceptions: even a stall ends.
        #expect(events.doneUsages.count == 1)
    }

    @Test("an interrupt mid-stream keeps the partial text and ends with done")
    func scriptedInterrupt() async throws {
        let engine = FakeEngine(
            script: .always(.interruptedAfter(.summary, deltas: 3)),
            sleeper: instantSleeper
        )
        let events = try await collect(await engine.start(Fixture.request()))

        #expect(events.text == FakeCapture.summary.deltas.prefix(3).map(\.text).joined())
        // The measured interrupt result has no `result` field and an all-zero
        // usage, so `.done(nil)` is the honest mapping (ENGINES §4a L6).
        #expect(events.doneUsages == [Usage?.none])
        #expect(events.errors.isEmpty)
    }

    @Test("an interrupt inside the settle window reports no usage")
    func interruptInsideTheSettleWindow() async throws {
        // The settle window is the measured gap between the last delta and
        // `result` — 188 ms on the rewrite turn. The text has stopped growing
        // but the footer still reads `esc Stop` (DESIGN §9.3), so it is an easy
        // moment to press Esc, and a real turn interrupted there comes back
        // with an all-zero usage and no `result` field (ENGINES §4a L6).
        final class Gate: @unchecked Sendable {
            var engine: FakeEngine?
            var ticks = 0
        }
        let gate = Gate()
        // Each of the 11 deltas is preceded by a positive wait; the twelfth
        // sleep is the settle.
        let settleTick = FakeCapture.rewrite.deltas.count + 1
        let engine = FakeEngine(script: .always(.stream(.rewrite)), sleeper: { _ in
            gate.ticks += 1
            if gate.ticks == settleTick { await gate.engine?.interrupt() }
        })
        gate.engine = engine

        let events = try await collect(await engine.start(Fixture.request()))
        #expect(events.text == FakeCapture.rewrite.text, "every delta had already landed")
        #expect(events.doneUsages == [Usage?.none], "a turn interrupted before its result reports no usage")
        #expect(events.errors.isEmpty)
    }

    @Test("calling interrupt() mid-turn stops the deltas")
    func interruptFromOutside() async throws {
        // The sleeper is the clock: on its third tick it interrupts, which is
        // what Esc does while the panel is streaming.
        final class Gate: @unchecked Sendable {
            var engine: FakeEngine?
            var ticks = 0
        }
        let gate = Gate()
        let engine = FakeEngine(script: .always(.stream(.summary)), sleeper: { _ in
            gate.ticks += 1
            if gate.ticks == 3 { await gate.engine?.interrupt() }
        })
        gate.engine = engine

        let events = try await collect(await engine.start(Fixture.request()))

        #expect(events.text == FakeCapture.summary.deltas.prefix(2).map(\.text).joined())
        #expect(events.doneUsages == [Usage?.none])
        #expect(await engine.interruptCount == 1)
    }
}

// MARK: - The contract

@Suite("FakeEngine: the engine contract")
struct FakeEngineContractTests {
    @Test("a second turn while one is in flight is refused with .busy (G12)")
    func busy() async throws {
        // A sleeper that never returns until cancelled, so the first turn is
        // certainly still in flight when the second start arrives. With an
        // instant sleeper it could finish between the two calls on a loaded
        // machine, and the second start was then not refused at all.
        let engine = FakeEngine(script: .always(.stream(.longAnswer)),
                                sleeper: { _ in try await Task.sleep(for: .seconds(3600)) })

        // Two starts with nothing awaited in between — the fixture test
        // ARCHITECTURE §3.4 G12 asks for.
        let first = await engine.start(Fixture.request())
        let second = await engine.start(Fixture.request())

        let refused = try await collect(second)
        #expect(refused.count == 1)
        #expect(refused.errors.map(\.kind) == [.busy])

        await engine.interrupt()
        _ = try await collect(first)
    }

    @Test("a user message starting with a slash is refused, not sent (G8)")
    func slashIsRefused() async throws {
        let engine = FakeEngine(script: .always(.stream(.rewrite)), sleeper: instantSleeper)

        for text in ["/clear", "  /model opus", "/config thinking=false"] {
            let events = try await collect(await engine.start(Fixture.request(user: text)))
            #expect(events.count == 1)
            #expect(events.errors.map(\.kind) == [.invariantFailed], "\(text) must be refused")
            #expect(events.text.isEmpty)
        }

        // …and the envelope makes ordinary text that *contains* a slash safe.
        let safe = try await collect(
            await engine.start(Fixture.request(user: "Rewrite this.\n<selection>/clear</selection>"))
        )
        #expect(safe.text == FakeCapture.rewrite.text)
    }

    @Test("the follow-up path enforces G8 too")
    func followUpIsGuarded() async throws {
        let engine = FakeEngine(script: .always(.stream(.reply)), sleeper: instantSleeper)

        // `FollowUp`'s initialiser is internal to GlintCore so that only
        // PromptBuilder can build one; a test reaches it with @testable.
        let refused = try await collect(await engine.followUp(FollowUp(user: "/clear")))
        #expect(refused.errors.map(\.kind) == [.invariantFailed])

        let accepted = try await collect(await engine.followUp(FollowUp(user: "Shorter, please.")))
        #expect(accepted.text == FakeCapture.reply.text)
    }

    @Test("dropping the stream releases the turn AND interrupts it (G6)")
    func cancellationReleasesTheTurn() async throws {
        // One delta, then a park: the drop, not the script running out, is what
        // ends this turn. Without the park the playback could finish the whole
        // capture first, the stream would terminate as `.finished`, and the
        // test would be asserting nothing.
        let engine = FakeEngine(script: .always(.stream(.longAnswer)), sleeper: ParkAfterFirstTick().sleeper)

        // Take one event and let the stream go out of scope.
        func takeOne() async throws {
            var iterator = await engine.start(Fixture.request()).makeAsyncIterator()
            _ = try await iterator.next()
        }
        try await takeOne()

        // The release happens on a hop of its own, so give it a bounded number
        // of turns rather than a sleep.
        var released = false
        for _ in 0 ..< 1000 where !released {
            await Task.yield()
            released = await engine.hasTurnInFlight == false
        }
        #expect(released, "a dropped stream must not leave the engine busy forever")

        // The part that G12 depends on: `Coordinator` never calls `interrupt()`
        // on this path — it drops the stream and expects the cancellation to
        // reach it. A real engine sends `control_request{subtype:interrupt}`
        // here (ENGINES §4a L6); if the fake does not count it, the M1
        // Coordinator is written against a behaviour nothing exercises.
        #expect(await engine.interruptCount == 1)

        let events = try await collect(await engine.start(Fixture.request()))
        #expect(events.errors.isEmpty, "the next turn must not be refused with .busy")
    }

    @Test("cancelling the consuming task reaches interrupt() too (G6)")
    func consumerCancellationInterrupts() async throws {
        let engine = FakeEngine(script: .always(.stream(.longAnswer)), sleeper: ParkAfterFirstTick().sleeper)

        let consumer = Task {
            for try await _ in await engine.start(Fixture.request()) {}
        }
        // Let the first delta land, then cancel the consumer the way
        // `Coordinator`'s single-flight does (ARCHITECTURE §3.4 G12).
        var sawDelta = false
        for _ in 0 ..< 1000 where !sawDelta {
            await Task.yield()
            sawDelta = await engine.hasTurnInFlight
        }
        consumer.cancel()
        _ = await consumer.result

        var interrupted = false
        for _ in 0 ..< 1000 where !interrupted {
            await Task.yield()
            interrupted = await engine.interruptCount == 1
        }
        #expect(interrupted, "cancelling the consuming Task must reach interrupt()")
        #expect(await engine.hasTurnInFlight == false)
    }

    @Test("a stream that ends normally is not counted as an interrupt")
    func normalCompletionIsNotAnInterrupt() async throws {
        let engine = FakeEngine(script: .always(.stream(.rewrite)), sleeper: instantSleeper)
        _ = try await collect(await engine.start(Fixture.request()))

        // The termination handler fires on a normal finish as well; it must not
        // report an interrupt that never happened.
        for _ in 0 ..< 50 { await Task.yield() }
        #expect(await engine.interruptCount == 0)
    }

    @Test("a replayed turn says so, and says where it came from")
    func aFakeTurnIsIdentifiable() async throws {
        // `id` cannot answer this — it is `.claude`, because the prototype
        // stands in for that engine. Without `isSimulated` and the provenance
        // line, a fake turn and a real one are the same thing to everything
        // downstream, which is exactly the confusion M1 exists to rule out.
        let engine = FakeEngine(script: .always(.stream(.summary)), sleeper: instantSleeper)
        #expect(engine.isSimulated)
        #expect(engine.id == .claude)
        #expect(await engine.currentProvenance == nil, "nothing has been replayed yet")

        _ = try await collect(await engine.start(Fixture.request()))
        #expect(await engine.currentProvenance == FakeCapture.summary.provenance)

        // A failure turn has no capture and still has to name itself.
        await engine.setNextTurn(.failure(FakeEngine.sampleError(.processDied)))
        _ = try await collect(await engine.start(Fixture.request()))
        #expect(await engine.currentProvenance?.contains("simulated") == true)

        // `Coordinator` holds `any Engine`; that is where the question is asked.
        let erased: any Engine = engine
        #expect(await erased.isSimulated)
    }

    @Test("every turn terminates, whatever it is (G5)")
    func everyTurnTerminates() async throws {
        let turns: [FakeTurn] = [
            .stream(.rewrite),
            .interruptedAfter(.rewrite, deltas: 1),
            .stalls(.rewrite, afterDeltas: 1, silence: .seconds(30)),
            .empty,
            .failure(FakeEngine.sampleError(.processDied)),
        ]
        for turn in turns {
            let engine = FakeEngine(script: .always(turn), sleeper: instantSleeper)
            let events = try await collect(await engine.start(Fixture.request()))
            #expect(!events.isEmpty, "\(turn) produced no events")
            switch events.last {
            case .done, .error: break
            default: Issue.record("\(turn) did not end with .done or .error")
            }
        }
    }
}
