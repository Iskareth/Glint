//  ChainedProcessEngine+Process.swift — a process, from spawn to its end.
//
//  ENGINES §3.8: a process is spawned on the chain after any backoff its
//  predecessors' deaths have earned, read until its stdout closes, and ended
//  by the quit ladder — close stdin, wait, SIGTERM, wait, SIGKILL — or torn
//  down when nobody has used it for a while. Whichever way it goes, everything
//  tied to it goes too: its conversation, a turn written to it, whatever the
//  engine was still waiting for from it.

import Foundation
import GlintCore

extension ChainedProcessEngine {
    /// The stop epoch's check, then the respawn backoff (§3.3: "re-spawn on
    /// exit with exponential backoff"), then the check again: a spawn asked
    /// for before `shutdown()` is one nobody wants any more, however long it
    /// waited.
    func waitBeforeSpawning(epoch stopEpoch: Int) async throws {
        try stillWanted(stopEpoch)
        if core.consecutiveDeaths > 0, !timings.respawnBackoff.isEmpty {
            let index = min(core.consecutiveDeaths, timings.respawnBackoff.count - 1)
            try? await Task.sleep(for: timings.respawnBackoff[index])
            try stillWanted(stopEpoch)
        }
    }

    /// Makes a freshly launched process the live one: `make` builds its
    /// session for the next generation, which starts a new conversation and
    /// is read from at once.
    @discardableResult
    func installSession(_ make: (_ generation: Int) -> Session) -> Session {
        if let older = session {
            // Two spawns cannot overlap — the chain runs them one at a time —
            // so this is a backstop, not a path: a process still installed is
            // one that died unnoticed, or a bug. Either way it is ended, never
            // overwritten: its reader would keep it, and this engine, alive
            // past `shutdown()`.
            if older.process.isRunning {
                log.error("a \(self.processName, privacy: .public) was spawned over a running one; ending the older")
            }
            detach(older)
        }
        core.generation += 1
        let session = make(core.generation)
        self.session = session
        core.conversation += 1
        let process = session.process
        let generation = session.generation
        // Strong, deliberately: the engine lives as long as its process does.
        // A weak reference let an engine nobody else held be freed while its
        // process was still answering, and the turn's stream then never ended
        // (G5). The loop ends when the process does, which breaks the cycle.
        session.reader = Task {
            for await chunk in process.output {
                self.receive(chunk, generation: generation)
            }
            self.processExited(generation: generation)
        }
        return session
    }

    /// Ends `target` — the current process by default — and returns once it
    /// has gone.
    func shutdownSession(_ target: Session? = nil) async {
        await detach(target)?.value
    }

    /// Takes `target` (the current process by default) out of use at once:
    /// nothing more is written to it or read from it, what the engine waits
    /// on from it is abandoned and a turn written to it ends (`processEnded`).
    /// The task it returns closes stdin and escalates (§3.8); `shutdown()`
    /// waits for every one still running.
    @discardableResult
    func detach(_ target: Session? = nil) -> Task<Void, Never>? {
        guard let session = target ?? self.session else { return nil }
        if self.session === session { self.session = nil }
        if let stop = core.stopping[session.generation] { return stop }
        guard !session.ended else { return nil }
        session.ended = true
        session.expectingExit = true
        processEnded(session.generation, endedByGlint: true)
        let process = session.process
        let grace = timings.quitGrace
        let generation = session.generation
        let stop = Task {
            if !(await process.exits(within: grace)) {
                process.send(.terminate)
                if !(await process.exits(within: .seconds(1))) {
                    process.send(.kill)
                }
            }
            session.reader?.cancel()
            self.core.stopping[generation] = nil
        }
        core.stopping[generation] = stop
        process.closeInput()
        return stop
    }

    /// The process of `generation` closed its stdout: it has gone, or is
    /// going. Unless Glint ended it, that is a death the backoff counts.
    func processExited(generation: Int) {
        guard let session, session.generation == generation else { return }
        drainOutput(of: session)
        // Draining may have ended it already — a last `init` that failed G1.
        guard self.session === session else { return }
        self.session = nil
        guard !session.ended else { return }
        session.ended = true
        if !session.expectingExit {
            core.consecutiveDeaths += 1
            log.error("""
            \(self.processName, privacy: .public) exited unexpectedly \
            (\(self.core.consecutiveDeaths, privacy: .public) in a row)
            """)
        }
        processEnded(generation, endedByGlint: false)
    }

    /// Everything tied to a process that has gone, whether Glint ended it or
    /// it ended on its own: what the engine waited on from it is answered, its
    /// conversation is over, and a turn written to it ends now — not when
    /// `Coordinator`'s watchdog gives up on it.
    func processEnded(_ generation: Int, endedByGlint: Bool) {
        core.conversation += 1
        failPendingRequests(of: generation, endedByGlint: endedByGlint)
        if let current = core.turn, current.written, current.generation == generation {
            finishTurn(current.id, with: current.interruptRequested ? .done(nil) : .error(EngineError(
                kind: .processDied, message: "The \(providerName) engine stopped before finishing."
            )))
        }
    }

    // MARK: - Idle teardown (ENGINES §3.8)

    /// The default after a turn: the warm process's teardown.
    func scheduleTeardownAfterTurn() {
        scheduleIdleTeardown()
    }

    func scheduleIdleTeardown() {
        core.idleTask?.cancel()
        let delay = timings.idleTeardown
        core.idleTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.idleExpired()
        }
    }

    private func idleExpired() async {
        guard core.turn == nil, session != nil else { return }
        // A notice, so `log show` without `--info` has it.
        log.notice("tearing down the warm \(self.processName, privacy: .public) after the idle timeout")
        await shutdown()
    }
}
