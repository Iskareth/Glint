//  ProcessHost.swift — the OS boundary for child processes (CLAUDE.md: every
//  OS boundary goes through a protocol so tests can fake it).
//
//  An engine never touches `Process` directly. It describes what to run as a
//  `SpawnSpec` — so a test can assert every flag, every environment variable
//  and the working directory the engine-spawn rule pins down (CLAUDE.md,
//  ENGINES §3.2–§3.3) — and talks to what is running through
//  `RunningProcess`. The real implementation is `FoundationProcessHost`;
//  nothing is downloaded for it (PLAN §4.11, the owner's decision of
//  2026-10-04).

import Foundation

/// Everything that decides what a child process can see and do.
public struct SpawnSpec: Sendable, Equatable {
    public var executable: URL
    public var arguments: [String]
    /// The **whole** environment: nothing is inherited from Glint's own. The
    /// login shell's captured environment, adjusted (ENGINES §3.2), is the
    /// usual value.
    public var environment: [String: String]
    /// Never inherited either. For the engines this is an empty, app-owned
    /// directory, so no `CLAUDE.md`, `.claude/` or `.mcp.json` from a real
    /// project can be picked up (CLAUDE.md, the engine-spawn rule).
    public var workingDirectory: URL
    /// Whether the process's first stderr bytes are kept for its start-up
    /// window (`RunningProcess.startupErrorNames`). Off unless a recipe asks:
    /// every other process's stderr is counted and never kept.
    public var keepsStartupError: Bool

    public init(executable: URL, arguments: [String], environment: [String: String], workingDirectory: URL,
                keepsStartupError: Bool = false)
    {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
        self.keepsStartupError = keepsStartupError
    }
}

public enum ProcessSignal: Sendable, Equatable {
    /// SIGINT — ends a Claude turn (ENGINES §3.7).
    case interrupt
    /// SIGTERM — the second step of a quit; leaves a turn unfinished.
    case terminate
    /// SIGKILL — the last step of a quit.
    case kill
}

/// What became of a line handed to a process's stdin writer
/// (`RunningProcess.enqueue`).
public enum WriteOutcome: Sendable {
    /// Every byte of it went into the pipe.
    case written
    /// The write was tried and failed — `EPIPE` once the reader has gone. A
    /// line may have gone in part before it failed.
    case failed(any Error)
    /// Never tried: the process's input was closed (`closeInput`, which every
    /// quit and every shutdown begins with) before its turn came. Nothing of
    /// it reached the process.
    case dropped

    /// `false` for `.failed` and `.dropped`: the line did not reach the
    /// process whole.
    public var isWritten: Bool {
        if case .written = self { true } else { false }
    }
}

/// One running child process, as an engine sees it.
public protocol RunningProcess: AnyObject, Sendable {
    var processIdentifier: Int32 { get }
    /// stdout in the chunks it arrives in. Finishes when the pipe closes,
    /// which is when the process has exited or closed its output.
    var output: AsyncStream<Data> { get }
    /// Hands `line` to the process's **one** stdin writer and returns at once:
    /// synchronous, it never suspends and never waits for the pipe. The writer
    /// writes lines one at a time, in the order they were handed over, off
    /// the caller's thread — so a line of several megabytes (a screenshot)
    /// that a stalled reader leaves half-written never blocks the actor that
    /// handed it over, and so nothing handed over later can overtake it: a
    /// `control_request` or a `/clear` goes in behind the turn it follows.
    ///
    /// `completion` is called once, on the writer's own thread — or at once,
    /// on the caller's thread, when the outcome is already known: an input
    /// already closed drops the line before `enqueue` returns, `closeInput`
    /// drops the lines not yet begun as it is called, and an in-memory test
    /// process writes inline. An engine hops back to its actor from it, and
    /// must not assume it runs later than `enqueue` returns.
    ///
    /// Every conformer in the app sends its lines through `SerialLineWriter`
    /// (`FoundationProcess`) or to a process that does (`CodexProcess`);
    /// there is deliberately no default here, so a new one cannot fall back to
    /// writing on its caller's thread unnoticed.
    func enqueue(_ line: String, completion: @escaping @Sendable (WriteOutcome) -> Void)
    /// One write to stdin, **blocking** until it is done: what a writer runs
    /// on its own thread. Throws if the pipe is closed — never traps. Never
    /// called from an actor: a reader that has stopped reading holds it for
    /// as long as it stops. Engines and the JSON-RPC connection use `enqueue`.
    func write(_ text: String) throws
    /// Closes stdin: the CLI's cue to finish and exit (ENGINES §3.8). Lines
    /// handed to `enqueue` and not yet begun are dropped (`.dropped`); the one
    /// being written finishes first, so the close goes in behind it, never
    /// through it.
    func closeInput()
    /// To the process alone. The engine's quit sequence (ENGINES §3.8)
    /// signals only the CLI it spawned.
    func send(_ signal: ProcessSignal)
    /// SIGKILL to the process **and every process it started**: what `run`
    /// does to a command it gives up on. A login shell whose profile hangs
    /// on a job it started — the job, not the shell, holding the output pipe
    /// — would otherwise leave that job running, and the pipe's read handler
    /// open, after the shell was killed (`FoundationProcessHostTests`).
    /// A process with no group of its own to end — every in-memory fake — is
    /// simply killed: the default.
    func killGroup()
    var isRunning: Bool { get }
    /// The exit status, once the process has ended.
    func exitStatus() async -> Int32
    /// Which of `words` the process's stderr named while its start-up window
    /// was open (`closeStartupWindow`; only for a spec that
    /// `keepsStartupError`): **Glint's own constants** — a flag it passed, a
    /// config key it wrote — and never the CLI's text, which does not leave
    /// the process object (resilience design XR-7, CR-12a).
    /// Asked once the process has ended at start-up; waits a moment for
    /// stderr to close, so a last line written as it died is read. In-memory
    /// processes with no stderr name nothing: the default.
    func startupErrorNames(among words: [String]) async -> Set<String>
    /// Ends the start-up window: what stderr said is dropped, and nothing it
    /// says later is kept. An engine calls it once the CLI has answered its
    /// first request — before any line of the user's can be written.
    func closeStartupWindow()
}

public protocol ProcessHost: Sendable {
    func launch(_ spec: SpawnSpec) throws -> any RunningProcess
}

public enum ProcessHostError: Error, Sendable, Equatable {
    case timedOut
    case outputTooLarge
}

/// How long `run` keeps reading after its command has exited, for output the
/// command wrote before it went. Past this, an output that has still not
/// closed is held open by something else: see `run`.
private let drainAfterExit: Duration = .milliseconds(500)

/// What `run`'s racers report.
private enum RunEvent: Sendable {
    case output(Data)
    case exited(Int32)
    case drained
    case timedOut
    case stopped
}

public extension ProcessHost {
    /// Runs a short command to completion — `claude auth status`,
    /// `claude --version` — and returns its status and stdout.
    ///
    /// Bounded twice: by `timeout`, after which the process is killed, and by
    /// `outputLimit`, past which it is killed too. A status command that hangs
    /// or floods must not take the caller with it. A caller that gives up —
    /// a cancelled status check — kills it as well, rather than waiting for
    /// it to end by itself. Each of the three kills takes the command's whole
    /// process group (`killGroup`): a job it started dies with it.
    ///
    /// It ends when the command has exited **and** either its output has
    /// closed or `drainAfterExit` has passed. Not at end of file alone: a
    /// login profile that starts a background job hands it the shell's
    /// stdout, and the pipe then stays open after the shell has printed
    /// everything and gone. Waiting for that end of file threw away a
    /// complete environment at the timeout (measured, `LoginShellProcessTests`).
    func run(_ spec: SpawnSpec, timeout: Duration, outputLimit: Int = 1 << 20) async throws
        -> (status: Int32, output: Data)
    {
        let process = try launch(spec)
        process.closeInput()
        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: RunEvent.self) { group in
                group.addTask {
                    var collected = Data()
                    // Ends at end of file, or when cancelled once the command
                    // has exited and drained: either way, what arrived is all.
                    for await chunk in process.output {
                        collected.append(chunk)
                        if collected.count > outputLimit {
                            process.killGroup()
                            throw ProcessHostError.outputTooLarge
                        }
                    }
                    return .output(collected)
                }
                group.addTask {
                    // Every way out of this group kills the process or follows
                    // its exit, so this wait — which cannot be cancelled — ends.
                    .exited(await process.exitStatus())
                }
                group.addTask {
                    do {
                        try await Task.sleep(for: timeout)
                        return .timedOut
                    } catch {
                        return .stopped
                    }
                }
                defer { group.cancelAll() }
                var output: Data?
                var status: Int32?
                while let event = try await group.next() {
                    switch event {
                    case let .output(data):
                        output = data
                    case let .exited(code):
                        status = code
                        if output == nil {
                            group.addTask {
                                try? await Task.sleep(for: drainAfterExit)
                                return .drained
                            }
                        }
                    case .drained:
                        if output == nil {
                            EngineLog.process.info("a command exited with its output still open; keeping what it wrote")
                            group.cancelAll()
                        }
                    case .timedOut:
                        process.killGroup()
                        throw ProcessHostError.timedOut
                    case .stopped:
                        break
                    }
                    if let output, let status {
                        // A caller that gave up gets that, not what its killed
                        // command managed to print.
                        try Task.checkCancellation()
                        return (status, output)
                    }
                }
                throw ProcessHostError.timedOut
            }
        } onCancel: {
            process.killGroup()
        }
    }
}

public extension RunningProcess {
    func killGroup() {
        send(.kill)
    }

    /// Nothing named: a process with no stderr to read — every in-memory
    /// fake that does not model one. An engine reads that as a death that
    /// named nothing of Glint's, the conservative answer.
    func startupErrorNames(among _: [String]) async -> Set<String> { [] }

    func closeStartupWindow() {}

    /// `enqueue`, for a caller that must act on a line that could not be
    /// handed over: the outcome when `enqueue` gave it before returning — an
    /// input already closed drops the line at once, an in-memory process
    /// writes inline — and `nil` when the line is on its way, in which case
    /// `later` gets the outcome from the writer. Exactly one of the two
    /// carries it, never both and never neither.
    func handOver(_ line: String, later: @escaping @Sendable (WriteOutcome) -> Void) -> WriteOutcome? {
        let handoff = Handoff()
        enqueue(line) { outcome in
            if !handoff.keepIfStillHandingOver(outcome) { later(outcome) }
        }
        return handoff.handedOver()
    }

    /// Whether the process exits within `timeout` — answered by then, whatever
    /// the process does.
    ///
    /// Not a task group: a group waits for all its children before returning,
    /// and `exitStatus()` cannot be cancelled, so a group-based wait outlived
    /// its timeout for exactly the process it exists for, one that does not
    /// exit. Measured: against a `claude` stand-in that ignores stdin closing,
    /// `shutdown()` never reached SIGTERM (`ClaudeProcessTests`). The waiter
    /// left behind ends when the process does — and the quit sequence that
    /// asks this question ends with SIGKILL.
    func exits(within timeout: Duration) async -> Bool {
        let answer = FirstAnswer()
        return await withCheckedContinuation { continuation in
            Task {
                _ = await self.exitStatus()
                answer.give(true, to: continuation)
            }
            Task {
                try? await Task.sleep(for: timeout)
                answer.give(false, to: continuation)
            }
        }
    }
}

/// Whether a write's outcome came while `handOver` was still in `enqueue`,
/// decided under one lock, so an outcome arriving on the writer's thread at
/// that very moment goes to exactly one of the two places.
private final class Handoff: @unchecked Sendable {
    private let lock = NSLock()
    private var returned = false
    private var atOnce: WriteOutcome?

    /// Keeps `outcome` for `handedOver()` if `enqueue` has not returned yet;
    /// `false` once it has, so the caller's `later` gets it.
    func keepIfStillHandingOver(_ outcome: WriteOutcome) -> Bool {
        lock.withLock {
            guard !returned else { return false }
            atOnce = outcome
            return true
        }
    }

    func handedOver() -> WriteOutcome? {
        lock.withLock {
            returned = true
            return atOnce
        }
    }
}

/// Resumes a continuation once, with whichever answer comes first.
private final class FirstAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var given = false

    func give(_ value: Bool, to continuation: CheckedContinuation<Bool, Never>) {
        lock.lock()
        let first = !given
        given = true
        lock.unlock()
        if first { continuation.resume(returning: value) }
    }
}
