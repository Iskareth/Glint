//  EngineSelfTest.swift — "Run self-test" (PLAN §3.6, M3; ARCHITECTURE §3.5).
//
//  One tiny turn through the whole path a real request takes — status, the
//  warm process, the `init` checks, a streamed answer, the reset — timed, so
//  the user can see that an engine works after a CLI update without selecting
//  anything, and so the M3 acceptance number ("first token ≤ 1.2 s, warm") is
//  something the owner can read off rather than something a log has to be
//  searched for.
//
//  **It spends a little of the user's subscription**, like any turn: it runs
//  only when the user asks for it, once, and never on a timer or a retry.
//
//  Engine-agnostic: it speaks to `any Engine`, so it serves Codex in M4
//  unchanged, and its rules are tested here against `FakeEngine` rather than
//  in `App/`, which has no tests.

import Foundation
import GlintCore

public enum EngineSelfTest {
    /// The value lives in GlintCore, so `Copy` [UI] can phrase it.
    public typealias Report = SelfTestReport

    /// The one word the self-test asks to have repeated back. Selected text,
    /// not an instruction: it travels inside `<selection>` like any other
    /// (PLAN §4.5), so the path under test is the real one.
    static let word = "OK"
    static let prompt = "Reply with the selected text exactly, and nothing else."

    /// A selection with no source app: the self-test is not attached to one.
    static var selection: Selection {
        Selection(text: word, range: nil, bounds: nil, isEditable: false, pid: 0,
                  bundleID: "com.iskareth.glint.self-test", windowTitle: nil,
                  boundsSource: .windowCentre, strategyUsed: .none)
    }

    /// The request, built by `PromptBuilder` like every other one, with the
    /// default system prompt: no voice and no app hints, so neither a voice
    /// nor a warm system prompt preferred for one can bend the "reply OK"
    /// the self-test checks. `run` readies the engine for exactly this
    /// request before the clock starts (`Engine.prepare(for:)`): after a turn
    /// in an app with prompt hints (Slack, Mail), or with a voice, the
    /// process still has that system prompt, and without that step the timed
    /// turn would include the change back — a `/clear` and the thinking
    /// setting (ENGINES §3.4). `engine` names the route; the envelope is the
    /// same for every engine.
    static func request(model: String, engine: EngineID = .claude) -> Request {
        let inputs = TurnInputs(mode: .read, selection: selection,
                                context: PromptBuilder.Context(appName: "Glint self-test"), typedPrompt: prompt)
        return PromptBuilder.request(inputs, route: TurnRoute(engine: engine, model: model, acceptsImages: false))
    }

    /// Whether an answer counts as the word coming back: case and the
    /// punctuation a model may add around it are forgiven, anything else is not.
    static func isExpected(_ answer: String) -> Bool {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return trimmed.caseInsensitiveCompare(word) == .orderedSame
    }

    /// DESIGN §4.2's no-delta deadline — the one a popover turn has. The
    /// self-test runs where a session ending runs, so a popover's first turn
    /// waits behind it; a self-test whose turn stalls must end.
    static let noDeltaDeadline: Duration = .seconds(20)

    /// Runs the self-test on `engine`, with `model` — by default the engine's
    /// own choice (`Request.engineDefaultModel`), so the self-test names no
    /// provider's model and times the process `warm()` started.
    public static func run(on engine: any Engine, model: String = Request.engineDefaultModel) async -> Report {
        await run(on: engine, model: model, clock: ContinuousClock())
    }

    static func run<C: Clock>(on engine: any Engine, model: String, clock: C,
                              noDeltaDeadline: Duration = noDeltaDeadline) async -> Report
        where C.Duration == Duration
    {
        let simulated = await engine.isSimulated
        let status = await engine.status()
        guard case .ready = status else {
            return Report(outcome: .notReady(status), simulated: simulated)
        }
        // Untimed: the number the acceptance asks for is the warm one — a
        // process running, its checks passed, and its system prompt the one
        // this request carries, so the timed turn is the request and nothing
        // else.
        let request = request(model: model, engine: engine.id)
        await engine.warm()
        await engine.prepare(for: request)

        let started = clock.now
        let turn = TurnRecord(started: started)
        let stream = await engine.start(request)
        let consumer = Task {
            do {
                for try await event in stream {
                    turn.note(event, at: clock.now)
                }
            } catch let error as EngineError {
                turn.fail(error)
            } catch is CancellationError {
                // The deadline's own cancellation; it records `.timedOut`.
            } catch {
                turn.fail(EngineError(kind: .processDied, message: String(describing: error)))
            }
            turn.finish()
        }
        // The deadline counts from the request and from each event since, as a
        // popover's does. Cancelling the consumer ends the stream, which
        // interrupts the engine's turn (G6).
        while !turn.isFinished {
            if turn.lastActivity.duration(to: clock.now) >= noDeltaDeadline {
                consumer.cancel()
                turn.fail(EngineError(kind: .timedOut, message: "No delta within \(noDeltaDeadline) of the last."))
                break
            }
            try? await clock.sleep(for: .milliseconds(20))
        }
        await consumer.value

        let firstToken = turn.firstToken.map { started.duration(to: $0) }
        let answer = turn.answer
        let failure = turn.failure
        let firstEvent = turn.firstEvent
        let total = started.duration(to: clock.now)
        // The self-test's conversation is not the user's: it is reset at once,
        // ordered after the turn (G7) because the stream has ended by now. But
        // only if the turn was the self-test's own. Refused with `.busy`, it
        // never ran — another turn is live, a popover's — and `endSession()`
        // would interrupt that turn and reset its conversation (G12).
        if case let .error(error) = firstEvent, error.kind == .busy {
            EngineLog.engine.info("self-test refused: another turn is in flight; nothing of it was reset")
        } else {
            await engine.endSession()
        }

        if let failure {
            return Report(outcome: .failed(failure), firstToken: firstToken, total: total, simulated: simulated)
        }
        guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Report(outcome: .failed(EngineError(kind: .emptyResult, message: "The self-test got no text back.")),
                          firstToken: firstToken, total: total, simulated: simulated)
        }
        return Report(outcome: isExpected(answer) ? .passed : .unexpectedAnswer,
                      firstToken: firstToken, total: total, simulated: simulated)
    }
}

/// What the self-test's turn has produced so far, shared by the task that
/// consumes the stream and the loop that watches its deadline.
private final class TurnRecord<Instant: InstantProtocol>: @unchecked Sendable {
    private let lock = NSLock()
    private var _firstToken: Instant?
    private var _lastActivity: Instant
    private var _answer = ""
    private var _failure: EngineError?
    private var _firstEvent: EngineEvent?
    private var _finished = false

    init(started: Instant) { _lastActivity = started }

    func note(_ event: EngineEvent, at now: Instant) {
        lock.withLock {
            if _firstEvent == nil { _firstEvent = event }
            _lastActivity = now
            switch event {
            case let .textDelta(text):
                if _firstToken == nil { _firstToken = now }
                _answer += text
            case .done:
                break
            case let .error(error):
                _failure = error
            }
        }
    }

    /// The first failure stands: a deadline that fired is not overwritten by
    /// the stream's ending, and a stream's error not by the deadline.
    func fail(_ error: EngineError) { lock.withLock { if _failure == nil { _failure = error } } }
    func finish() { lock.withLock { _finished = true } }

    var isFinished: Bool { lock.withLock { _finished } }
    var lastActivity: Instant { lock.withLock { _lastActivity } }
    var firstToken: Instant? { lock.withLock { _firstToken } }
    var answer: String { lock.withLock { _answer } }
    var failure: EngineError? { lock.withLock { _failure } }
    var firstEvent: EngineEvent? { lock.withLock { _firstEvent } }
}
