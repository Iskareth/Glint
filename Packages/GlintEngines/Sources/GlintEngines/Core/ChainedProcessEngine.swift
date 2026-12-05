//  ChainedProcessEngine.swift — the machinery every CLI-backed engine shares.
//
//  ARCHITECTURE §3.4 is the guarantees (G1–G12) and ENGINES §3.6–§3.8 the
//  ordering, interrupt and lifecycle rules; this protocol's extension is where
//  they are kept once, for Claude (M3) and Codex (M4) alike. An engine
//  conforms, supplies its provider's hooks — how a session is readied, how a
//  turn is written, how a conversation is reset, how a turn is asked to stop —
//  and calls the shared rules from its `Engine` methods; `shutdown()`,
//  `interrupt()` and `endSession()` are the core's by default.
//
//  **Everything that changes the process or its conversation runs on one
//  chain, one at a time, in the order asked** (ARCHITECTURE §3.4 G7): a warm
//  spawn and its pre-flight, a settings respawn, a system-prompt change, a
//  reset, and the write of a turn's message. A turn begun while anything is
//  queued waits its turn, so it can never be written into an unanswered
//  command or a reset, and two spawns can never overlap. `shutdown()` is the
//  exception — quit, sleep and idle cannot wait in a queue — so it bumps a
//  **stop epoch** instead, which every queued spawn checks before launching:
//  nothing spawns after `shutdown()` has returned until something asks again.
//
//  Why a protocol and not a helper actor: an extension of a protocol that
//  refines `Actor` is isolated to the conforming actor, so these rules run on
//  the engine's own executor with no `await` added. `begin` must mark a turn
//  live before it returns (G12); a call into another actor would put a
//  suspension point there, and a second `start` made without awaiting could
//  slip through it.

import Foundation
import GlintCore
import os

protocol ChainedProcessEngine: Engine {
    associatedtype TurnState: ProviderTurnState
    associatedtype Session: ProcessSession

    /// The shared bookkeeping (`EngineCore`).
    var core: EngineCore<TurnState> { get set }
    /// The live process, if any.
    var session: Session? { get set }
    var timings: EngineTimings { get }
    nonisolated var log: Logger { get }
    /// Names the provider in Glint's own diagnostic messages: "Claude".
    nonisolated var providerName: String { get }
    /// Names the process in the log: "claude".
    nonisolated var processName: String { get }

    // MARK: Hooks run on the chain

    /// Readies a session for `request` — a spawn and its checks, a settings
    /// respawn, a new system prompt — before its first turn is written.
    /// Checks the stop epoch before anything it launches.
    func prepareSession(for request: Request, epoch: Int) async throws

    /// Whether the conversation a follow-up would continue is still there:
    /// its process running, and whatever else the protocol needs for it.
    var conversationCanContinue: Bool { get }

    /// What a follow-up checks again on the chain, once
    /// `conversationCanContinue` holds and before its message is written:
    /// Codex asks the account again after `account/updated` (XR-22). Throws
    /// to refuse the follow-up. The core checks the conversation again
    /// after it, since it may suspend. None by default.
    func prepareFollowUp(epoch: Int) async throws

    /// Writes the user's message of turn `turnID` — `kind.user` and
    /// `kind.images`, the screenshots in front of the text — which is live
    /// and has not been abandoned. Throws, before anything is written, a turn
    /// it cannot send: `.imagesUnsupported` for a screenshot the model cannot
    /// read. Then calls `markWritten` and hands the message to the process's
    /// stdin writer (`RunningProcess.enqueue`), throwing if it could not be
    /// handed over; a write that fails later ends the turn from the writer's
    /// completion (`turnMessageLost`).
    ///
    /// **Synchronous on purpose.** The core checks that the turn is still
    /// live, then calls this; `markWritten` marks whichever turn is live when
    /// it runs. A suspension in between would let the turn be abandoned and
    /// the next begun, and the abandoned turn's message would then be sent
    /// with the next turn marked written by it — its answer streaming into
    /// the next popover (CLAUDE.md pattern 5: "a turn written into a
    /// reset"). Whatever must be awaited first — Codex's `thread/start` —
    /// belongs in `prepareSession`, before the core's check; a response that
    /// follows the write is the engine's to correlate as it arrives. Handing
    /// the message over is not a suspension and never waits for the pipe, so
    /// a message of megabytes cannot hold the actor either.
    func writeTurn(_ kind: TurnKind, turnID: Int) throws

    /// The provider's reset, run once the turn that was live when
    /// `endSession()` was asked for has ended. Moves `core.conversation` on,
    /// or ends the process — a fresh process is a reset nobody has to take on
    /// trust.
    func resetConversation() async

    // MARK: Hooks of the interrupt ladder (ENGINES §3.7)

    /// Rung 1: asks the CLI, through its own protocol, to end turn `turnID`.
    /// Whether it was asked — the ladder then waits for the turn's end.
    func requestInterrupt(_ turnID: Int) async -> Bool

    /// Rung 2: SIGINT, where it ends a turn rather than the process. Whether
    /// it was sent — the ladder then waits for the turn's end.
    func signalInterrupt() -> Bool

    // MARK: Hooks for what the process says

    /// A chunk of the process's stdout, for the process of `generation`.
    func receive(_ chunk: Data, generation: Int)

    /// The process's stdout has closed: whatever it held back — a final line
    /// with no newline — is handled now.
    func drainOutput(of session: Session)

    /// The process of `generation` has gone — Glint ended it, or it ended on
    /// its own: whatever the engine still waits on from it is answered now.
    func failPendingRequests(of generation: Int, endedByGlint: Bool)

    /// Turn `turn` is ending with `event`, whichever way it ends — its own
    /// end, the interrupt ladder's last rung, its process's end, a reset or
    /// an abandonment. Called once per turn by `finishTurn`, before its
    /// stream ends, so the engine can log it; the default does nothing.
    /// Codex once logged a turn's end from its own handlers only, and the
    /// turns the core ends — the ladder's last rung, the very case the
    /// owner's log read times `receiptTimeout` by — left no end line (the
    /// third M4 review).
    func turnEnding(_ turn: LiveTurn<TurnState>, with event: EngineEvent)

    // MARK: Hooks for the process's lifetime

    /// A turn has ended: the process it leaves is torn down after the
    /// engine's idle timeout. The core's default is the warm teardown
    /// (`scheduleIdleTeardown`); an engine whose process may not be the warm
    /// one — Codex's control process, which a signed-out turn leaves behind —
    /// arms its own. Both use the one `core.idleTask` slot, so whichever is
    /// armed last is the one that runs: the core arming the warm teardown
    /// here once undid the control teardown the engine had just armed (the
    /// M4 review).
    func scheduleTeardownAfterTurn()
}

extension ChainedProcessEngine {
    /// Nothing to check again by default: Claude Code's follow-up needs only
    /// its conversation (`conversationCanContinue`).
    func prepareFollowUp(epoch: Int) async throws {}
}

// MARK: - Engine's methods that end things

/// `Engine`'s own extension makes `shutdown()` a no-op, for an engine with no
/// process; a conformer here that forgot to forward to the core would compile
/// and never end its process — nor its idle one, which `shutdown()` ends too.
/// So the core is the default: more specialised than `Engine`'s, it is the
/// one every conformer gets unless it writes its own. `public`, because a
/// witness of a public requirement must be; the protocol stays internal.
extension ChainedProcessEngine {
    /// Quit, sleep and the idle teardown (ENGINES §3.8): `shutdownProcess`.
    public func shutdown() async {
        await shutdownProcess()
    }

    /// The live turn, through the interrupt ladder (G6, ENGINES §3.7).
    public func interrupt() async {
        await interruptLiveTurn()
    }

    /// G7: ordered after the turn, never into it (`endConversation`).
    public func endSession() async {
        await endConversation()
    }
}

// MARK: - The chain and the stop epoch

extension ChainedProcessEngine {
    /// Ops asked for and not yet finished; the tests wait on it rather than
    /// on a sleep.
    var chainDepth: Int { core.chainDepth }

    /// How many `endSession()` calls joined a reset already queued or running.
    var joinedResets: Int { core.joinedResets }

    /// Runs `op` after every op asked for before it (file header). The op is
    /// one actor-isolated call, so it checks on entry whatever it needs —
    /// whatever ran before it may have changed the world.
    @discardableResult
    func chain(_ op: @escaping @Sendable () async -> Void) -> Task<Void, Never> {
        let previous = core.chainTail
        core.chainDepth += 1
        core.tailReset = nil
        let task = Task {
            await previous?.value
            await op()
            self.core.chainDepth -= 1
        }
        core.chainTail = task
        return task
    }

    /// The error a start-up abandoned by `shutdown()` ends with.
    var stoppedDuringStartUp: EngineError {
        EngineError(kind: .processDied, message: "\(providerName) was stopped during start-up.")
    }

    /// The stop epoch's check: a spawn asked for before `shutdown()` is one
    /// nobody wants any more.
    func stillWanted(_ stopEpoch: Int) throws {
        guard stopEpoch == core.epoch else { throw stoppedDuringStartUp }
    }

    /// G7: ordered after the turn, never into it. `endSession()`'s body.
    func endConversation() async {
        // A reset with nothing asked for since is ending the conversation this
        // call means to end; a second one would only reset it again.
        if let tailReset = core.tailReset {
            core.joinedResets += 1
            await tailReset.task.value
            return
        }
        // The turn live *now* belongs to the conversation being ended, written
        // or not; one begun after this call belongs to the next, and waits
        // behind this reset. One not yet written ends here, at once: its op is
        // ahead on the chain — waiting, or inside its own spawn — and finds it
        // gone, so nothing of it ever reaches the CLI.
        let ending = core.turn.flatMap { $0.written ? $0.id : nil }
        if let current = core.turn, !current.written {
            finishTurn(current.id, with: .done(nil))
        }
        core.resetCounter += 1
        let id = core.resetCounter
        let task = chain { await self.runReset(ending: ending, reset: id) }
        core.tailReset = (id, task)
        await task.value
    }

    /// The reset's op on the chain.
    private func runReset(ending: Int?, reset id: Int) async {
        defer { if core.tailReset?.id == id { core.tailReset = nil } }
        // Only the turn that was live, and written, when the reset was asked
        // for. A turn begun since is queued behind this reset; waiting for it
        // here would be each waiting for the other. The natural end first;
        // then the whole interrupt ladder — joined, if an abandoned stream has
        // already started it — so the reset follows the turn's end, or the
        // process it ran in has gone.
        if let ending, core.turn?.id == ending {
            await waitForTurnToEnd(ending, within: timings.receiptTimeout)
            await interrupt(turnID: ending)
        }
        await resetConversation()
    }

    /// Quit, sleep and the idle teardown (ENGINES §3.8): `shutdown()`'s body.
    /// Not on the chain — none of the three can wait behind a reset or a slow
    /// pre-flight — so it bumps the stop epoch instead: an op already asked
    /// for checks it before launching anything, and a start-up it interrupts
    /// is abandoned rather than read as an unanswered command. Ends the live
    /// turn first (G5), then the process that was there when it was called,
    /// and returns only once every process it or anything before it ended is
    /// gone.
    func shutdownProcess() async {
        core.epoch += 1
        core.idleTask?.cancel()
        core.idleTask = nil
        let ending = session
        if let id = core.turn?.id { await interrupt(turnID: id) }
        if let ending { await shutdownSession(ending) }
        for stop in core.stopping.values { await stop.value }
    }
}
