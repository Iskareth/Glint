//  EngineCore.swift — the state every process-backed engine keeps.
//
//  M3 wrote this bookkeeping once, inside `ClaudeCodeEngine`, and its review
//  found three reentrancy bugs in it (CLAUDE.md pattern 5): a turn written
//  into a reset, a reset that cleared nothing, a spin on a finished task. A
//  second engine with a hand-written copy would drift from the fixed one, so
//  the state lives here and the rules that move it live in
//  `ChainedProcessEngine`'s extension. What a provider adds on top — a parser,
//  a verified `init`, a thread — stays in its own engine (PLAN §11).
//
//  These are plain values held by the engine actor; nothing here is shared
//  across actors or touched off the actor that owns it.

import Foundation
import GlintCore

/// What an engine keeps about a turn beyond the shared bookkeeping — Claude's
/// held deltas and last `api_retry`, say. A new turn starts with `init()`.
protocol ProviderTurnState: Sendable {
    init()
}

/// The kind of turn a `start` or `followUp` begins, carrying what the turn
/// sends: its text, which G8 is checked on, and any screenshot.
enum TurnKind: Sendable {
    case first(Request)
    case followUp(FollowUp)

    /// The text part of the turn's message.
    var user: String {
        switch self {
        case let .first(request): request.user
        case let .followUp(followUp): followUp.user
        }
    }

    /// The screenshots the turn carries.
    var images: [ImageAttachment] {
        switch self {
        case let .first(request): request.images
        case let .followUp(followUp): followUp.images
        }
    }

    /// For the log: which kind, never the request.
    var label: String {
        switch self {
        case .first: "first"
        case .followUp: "follow-up"
        }
    }
}

/// The turn in flight, from `start`/`followUp` until its stream ends.
///
/// The provider's own state is reached through it by name — `turn.buffered`
/// reads the engine's `ProviderTurnState` — so the shared fields and the
/// provider's read alike at every call site.
@dynamicMemberLookup
struct LiveTurn<State: ProviderTurnState> {
    let id: Int
    let continuation: AsyncThrowingStream<EngineEvent, Error>.Continuation
    /// The provider's own state for this turn.
    var state = State()
    var interruptRequested = false
    /// The interrupt ladder, once begun: a second `interrupt(turnID:)`
    /// awaits it rather than returning while it is still escalating.
    var interrupting: Task<Void, Never>?
    /// Whether the user's message has been written. Until it is, the CLI
    /// knows nothing of this turn and there is nothing there to interrupt.
    var written = false
    /// The process it was written to: when that process ends, so does the
    /// turn (`processEnded`).
    var generation: Int?

    init(id: Int, continuation: AsyncThrowingStream<EngineEvent, Error>.Continuation) {
        self.id = id
        self.continuation = continuation
    }

    subscript<Value>(dynamicMember keyPath: WritableKeyPath<State, Value>) -> Value {
        get { state[keyPath: keyPath] }
        set { state[keyPath: keyPath] = newValue }
    }
}

/// Everything `ChainedProcessEngine`'s shared rules read and move, in one
/// stored property of the engine (`core`).
struct EngineCore<TurnState: ProviderTurnState> {
    // MARK: The chain (ENGINES §3.6, ARCHITECTURE §3.4 G7)

    /// The last op asked for. Each new one awaits it, and awaiting a finished
    /// task returns at once.
    var chainTail: Task<Void, Never>?
    /// Ops asked for and not yet finished; the tests wait on it rather than
    /// on a sleep.
    var chainDepth = 0
    /// The reset at the tail of the chain, while nothing has been asked for
    /// after it: a second `endSession()` then joins it rather than queueing a
    /// second reset that would reset nothing new.
    var tailReset: (id: Int, task: Task<Void, Never>)?
    var resetCounter = 0
    /// How many `endSession()` calls joined a reset already queued or running.
    var joinedResets = 0

    // MARK: The stop epoch (ENGINES §3.8)

    /// Bumped by `shutdown()`. An op checks the epoch it was asked under
    /// before every launch.
    var epoch = 0

    // MARK: Turns (G5, G6, G8, G12)

    var turn: LiveTurn<TurnState>?
    var turnCounter = 0
    /// Waiters on a turn's end, each with its own id, so one waiter's timeout
    /// resumes only that waiter: a shared release once let the interrupt's
    /// timer cut a reset's own wait short and its `/clear` into a live turn.
    var turnWaiters: [Int: [Int: CheckedContinuation<Void, Never>]] = [:]
    var waiterCounter = 0
    /// How many `interrupt(turnID:)` calls joined a ladder already running;
    /// the tests wait on it rather than on a sleep.
    var joinedInterrupts = 0

    // MARK: The conversation (ENGINES §3.6)

    /// Which conversation the process is in: bumped by every new process,
    /// every process end and every confirmed reset. A follow-up is written
    /// only into the conversation its first turn was written in — a reset, a
    /// sleep or a respawn in between leaves nothing for it to follow.
    var conversation = 0
    /// The conversation the last first turn was written in.
    var followable: Int?
    /// Set when G1 fails. Every later turn is refused with it until a
    /// respawned process passes the checks again (ARCHITECTURE §3.5).
    var refusal: EngineError?

    // MARK: The process (ENGINES §3.8)

    /// The last process's generation; each spawn takes the next.
    var generation = 0
    var consecutiveDeaths = 0
    /// The quit sequences still running, by generation — `shutdown()` waits
    /// for every one, so no process outlives it.
    var stopping: [Int: Task<Void, Never>] = [:]
    var idleTask: Task<Void, Never>?
}

/// One spawned process and what the shared rules need to know about it. An
/// engine subclasses it with whatever its protocol adds — a parser, a
/// verified `init`, a JSON-RPC connection.
class ProcessSession {
    let generation: Int
    let process: any RunningProcess
    /// Glint ended it, so its exit is not a death that counts towards the
    /// respawn backoff.
    var expectingExit = false
    /// Its end has been accounted for — by `detach` or by `processExited` —
    /// so it never is twice.
    var ended = false
    var reader: Task<Void, Never>?

    init(generation: Int, process: any RunningProcess) {
        self.generation = generation
        self.process = process
    }
}
