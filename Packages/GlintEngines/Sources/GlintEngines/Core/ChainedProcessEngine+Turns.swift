//  ChainedProcessEngine+Turns.swift — a turn, from `start` to its stream's end.
//
//  G8 (on the turn's text) and G12 are checked before anything is queued, and
//  G12's mark is set synchronously, so a second `start` made without awaiting
//  gets `.busy`. A screenshot travels with its turn: each engine encodes it in
//  `writeTurn`, and refuses it there, before anything of the turn is written,
//  where the model cannot read one (Codex's `inputModalities`). A consumer
//  that abandons the stream reaches `interrupt` (G6), and every way a turn can
//  end goes through `finishTurn`, which ends the stream (G5) — a message the
//  stdin writer could not write included (`turnMessageLost`).

import Foundation
import GlintCore

extension ChainedProcessEngine {
    /// How many waits on a turn's end are running; the tests wait on it
    /// rather than on a sleep.
    var turnWaiterCount: Int { core.turnWaiters.values.reduce(0) { $0 + $1.count } }

    /// The live turn's id, for the tests that wait on it directly.
    var liveTurnID: Int? { core.turn?.id }

    /// How many `interrupt(turnID:)` calls joined a ladder already running;
    /// the tests wait on it rather than on a sleep.
    var joinedInterrupts: Int { core.joinedInterrupts }

    /// `start`'s and `followUp`'s body.
    func begin(_ kind: TurnKind) -> AsyncThrowingStream<EngineEvent, Error> {
        // The act profile is the act session's alone (`ReadModeProfileGuard`):
        // a Glint bug like G8, refused before anything is queued.
        if case let .first(request) = kind, ReadModeProfileGuard.refuses(request.profile) {
            log.error("refusing a request for the act profile: only the act session runs it")
            return Self.single(.error(ReadModeProfileGuard.refusal))
        }
        // G8, on the text — a Glint bug, never something the user can cause.
        guard !UserMessageGuard.isInterceptedAsCommand(kind.user) else {
            log.error("refusing a turn whose message begins with a slash (G8)")
            return Self.single(.error(UserMessageGuard.refusal))
        }
        // One screenshot a turn, the most the inbound line cap was checked
        // for (`ImageInputGuard`) — a Glint bug too, refused before G12.
        guard !ImageInputGuard.carriesTooMany(kind.images.count) else {
            log.error("refusing a turn with \(kind.images.count, privacy: .public) screenshots")
            return Self.single(.error(ImageInputGuard.tooMany(kind.images.count)))
        }
        // G12 — marked live synchronously, before returning, so a second call
        // made without awaiting gets `.busy`.
        guard core.turn == nil else {
            return Self.single(.error(EngineError(kind: .busy, message: "A turn is already in flight (G12).")))
        }
        let (stream, continuation) = AsyncThrowingStream<EngineEvent, Error>.makeStream()
        core.turnCounter += 1
        let id = core.turnCounter
        core.turn = LiveTurn(id: id, continuation: continuation)
        core.idleTask?.cancel()
        continuation.onTermination = { [weak self] termination in
            // G6: a consumer that abandons the stream must reach interrupt().
            guard case .cancelled = termination else { return }
            Task { await self?.interrupt(turnID: id) }
        }
        let stopEpoch = core.epoch
        chain { await self.runTurn(kind, turnID: id, epoch: stopEpoch) }
        return stream
    }

    /// The turn's op on the chain: ready the session for it — or check its
    /// conversation, for a follow-up — then write its message.
    private func runTurn(_ kind: TurnKind, turnID: Int, epoch stopEpoch: Int) async {
        // Abandoned while it waited its turn: `interrupt` has already ended it.
        guard core.turn?.id == turnID else { return }
        do {
            switch kind {
            case let .first(request):
                try await prepareSession(for: request, epoch: stopEpoch)
            case .followUp:
                guard conversationCanContinue, let followable = core.followable,
                      followable == core.conversation
                else {
                    throw EngineError(kind: .processDied, message: """
                    There is no conversation to follow up: it was reset, or the engine restarted.
                    """)
                }
                try await prepareFollowUp(epoch: stopEpoch)
                // It may suspend (CLAUDE.md pattern 5): the conversation is
                // checked again.
                guard conversationCanContinue, core.followable == followable, followable == core.conversation else {
                    throw EngineError(kind: .processDied, message: """
                    There is no conversation to follow up: it was reset, or the engine restarted.
                    """)
                }
            }
            if let refusal = core.refusal { throw refusal }
            // Abandoned during its own spawn: the CLI must never see it. No
            // suspension from here to the write (`writeTurn`'s contract).
            guard core.turn?.id == turnID else { return }
            try writeTurn(kind, turnID: turnID)
        } catch let error as EngineError {
            finishTurn(turnID, with: .error(error))
        } catch {
            finishTurn(turnID, with: .error(EngineError(kind: .processDied, message: String(describing: error))))
        }
    }

    /// Marks the live turn written to the process of `generation` — called by
    /// `writeTurn` once nothing but the write itself is left, with no
    /// suspension since the core found the turn live. From here an
    /// interrupt has something to stop, and the process's end ends the turn.
    /// A first turn opens the conversation its follow-ups may continue.
    func markWritten(_ kind: TurnKind, generation: Int) {
        core.turn?.written = true
        core.turn?.generation = generation
        if case .first = kind { core.followable = core.conversation }
    }

    /// The stdin writer could not write turn `turnID`'s message to the
    /// process of `generation` — the pipe broke, or the input was closed
    /// before the message's turn came. Called on the actor, from the
    /// writer's completion (`RunningProcess.enqueue`). If it is still the
    /// live turn, written to that process, it ends now rather than at the
    /// watchdog — the way `processEnded` ends a turn whose process has gone:
    /// `.done` when an interrupt was asked for (the user stopped it; G5),
    /// `.processDied` otherwise. A turn that has ended since is left alone.
    func turnMessageLost(_ turnID: Int, generation: Int) {
        guard let current = core.turn, current.id == turnID, current.written,
              current.generation == generation
        else { return }
        log.error("""
        turn \(turnID, privacy: .public)'s message could not be written to its \
        \(self.processName, privacy: .public); ending the turn
        """)
        finishTurn(turnID, with: current.interruptRequested ? .done(nil) : .error(EngineError(
            kind: .processDied, message: "\(providerName) stopped before the message could be sent."
        )))
    }

    func finishTurn(_ id: Int, with event: EngineEvent) {
        guard let current = core.turn, current.id == id else { return }
        turnEnding(current, with: event)
        core.turn = nil
        current.continuation.yield(event)
        current.continuation.finish()
        for waiter in (core.turnWaiters.removeValue(forKey: id) ?? [:]).values {
            waiter.resume()
        }
        scheduleTeardownAfterTurn()
    }

    // MARK: - Interrupting (ENGINES §3.7)

    /// `interrupt()`'s body: the live turn, if there is one.
    func interruptLiveTurn() async {
        guard let id = core.turn?.id else { return }
        await interrupt(turnID: id)
    }

    func interrupt(turnID id: Int) async {
        guard var current = core.turn, current.id == id else { return }
        if let ladder = current.interrupting {
            core.joinedInterrupts += 1
            await ladder.value
            return
        }
        guard current.written else {
            // Nothing of this turn reached the CLI — it is waiting its turn on
            // the chain, or inside its own spawn. The turn just ends; a signal
            // here would end a process in the middle of its pre-flight. Its op
            // sees the turn gone and writes nothing.
            finishTurn(id, with: .done(nil))
            return
        }
        let ladder = Task { await self.interruptLadder(id) }
        current.interruptRequested = true
        current.interrupting = ladder
        core.turn = current
        await ladder.value
    }

    private func interruptLadder(_ id: Int) async {
        // Rung 1, the protocol's own interrupt — for Claude the measured path:
        // a control request, answered in 1–13 ms and followed by a `result`
        // with no `result` field (ENGINES §3.7, L6).
        if await requestInterrupt(id) {
            await waitForTurnToEnd(id, within: timings.receiptTimeout)
        }
        // Fallbacks, in order: SIGINT ends the turn, where it does; then the
        // stream is ended regardless (G5) and the process with it.
        if core.turn?.id == id, signalInterrupt() {
            await waitForTurnToEnd(id, within: timings.receiptTimeout)
        }
        if core.turn?.id == id {
            // A notice, so `log show` without `--info` has it: the owner's
            // log read takes it as `receiptTimeout` too short, or a CLI that
            // never ends an interrupted turn (OWNER-CHECKS item 37).
            let pid = session.flatMap { $0.generation == core.turn?.generation ? $0.process.processIdentifier : nil }
            log.notice("""
            no end for turn \(id, privacy: .public) after its interrupt: ending it, and its \
            \(self.processName, privacy: .public) pid \(pid.map(String.init) ?? "?", privacy: .public)
            """)
            finishTurn(id, with: .done(nil))
            await shutdownSession()
        }
    }

    /// Returns when turn `id` ends, or when this wait's own timer fires —
    /// never another's. Not private: a test pins that against two waits.
    func waitForTurnToEnd(_ id: Int, within timeout: Duration) async {
        guard core.turn?.id == id else { return }
        core.waiterCounter += 1
        let waiter = core.waiterCounter
        let timer = timings.turnWaitTimer
        Task { [weak self] in
            await timer(timeout)
            await self?.releaseTurnWaiter(waiter, of: id)
        }
        await withCheckedContinuation { continuation in
            core.turnWaiters[id, default: [:]][waiter] = continuation
        }
    }

    private func releaseTurnWaiter(_ waiter: Int, of id: Int) {
        guard let continuation = core.turnWaiters[id]?.removeValue(forKey: waiter) else { return }
        if core.turnWaiters[id]?.isEmpty == true { core.turnWaiters[id] = nil }
        continuation.resume()
    }

    /// The default: an engine that logs nothing of a turn's end.
    func turnEnding(_: LiveTurn<TurnState>, with _: EngineEvent) {}

    static func single(_ event: EngineEvent) -> AsyncThrowingStream<EngineEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(event)
            continuation.finish()
        }
    }
}
