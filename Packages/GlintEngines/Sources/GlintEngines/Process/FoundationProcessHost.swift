//  FoundationProcessHost.swift — `ProcessHost` on Foundation's `Process`.
//
//  Chosen over `swiftlang/swift-subprocess` by the owner on 2026-10-04:
//  nothing downloaded (PLAN §4.11). What that library would have given —
//  streaming output and a clean SIGTERM → SIGKILL teardown — is the few lines
//  below plus the engine's own quit sequence (ENGINES §3.8).

import Darwin
import Foundation

public struct FoundationProcessHost: ProcessHost {
    public init() {
        _ = Self.ignoringBrokenPipes
    }

    /// A write to the stdin of a CLI that has just exited raises SIGPIPE, whose
    /// default action ends **Glint**. Ignored once, process-wide, so the write
    /// throws `EPIPE` instead and the engine reports `.processDied`. Every
    /// `FoundationProcess` makes sure of it too: its writer is what writes,
    /// on a thread of its own, and a process made without the host must not
    /// end Glint either.
    fileprivate static let ignoringBrokenPipes: Void = {
        signal(SIGPIPE, SIG_IGN)
    }()

    public func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        try FoundationProcess(spec)
    }
}

final class FoundationProcess: RunningProcess, @unchecked Sendable {
    // Every mutable field is guarded by `lock`; `Process` itself is only
    // touched to start it, read its pid, ask if it runs, and signal it.
    private let process = Process()
    private let input = Pipe()
    private let outputPipe = Pipe()
    private let errorPipe = Pipe()
    private let lock = NSLock()
    private var status: Int32?
    private var waiters: [CheckedContinuation<Int32, Never>] = []
    private var errorBytes = 0
    /// stderr's first `startupErrorLimit` bytes, kept only while the start-up
    /// window is open (`closeStartupWindow`) and only ever matched against
    /// Glint's own words (`startupErrorNames`): never logged, never returned,
    /// dropped when the window closes.
    private var startupError = Data()
    private var startupWindowOpen: Bool
    private var errorClosed = false
    private var errorCloseWaiters: [OnceResumed] = []
    /// stdin's one writer: every line goes through it, `write` included, so
    /// no two lines are ever written at once and none overtakes another.
    let writer: SerialLineWriter

    let output: AsyncStream<Data>

    init(_ spec: SpawnSpec) throws {
        _ = FoundationProcessHost.ignoringBrokenPipes
        startupWindowOpen = spec.keepsStartupError
        let (stream, continuation) = AsyncStream<Data>.makeStream(bufferingPolicy: .unbounded)
        output = stream
        let stdin = input.fileHandleForWriting
        writer = SerialLineWriter(
            label: "glint.engines.stdin",
            write: { text in try stdin.write(contentsOf: Data(text.utf8)) },
            close: { try? stdin.close() }
        )

        process.executableURL = spec.executable
        process.arguments = spec.arguments
        process.environment = spec.environment
        process.currentDirectoryURL = spec.workingDirectory
        process.standardInput = input
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                continuation.finish()
            } else {
                continuation.yield(data)
            }
        }
        // stderr is drained so a chatty CLI cannot fill the pipe and block,
        // and **counted, never logged**: it is the provider's text and may
        // echo anything (CLAUDE.md, logging). For a spec that asks
        // (`keepsStartupError`), its first bytes are kept in memory only
        // until the start-up window closes, for one question — which of
        // Glint's own words a start-up death named (XR-7, CR-12a) — asked
        // before any line of the user's is written.
        errorPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                self?.errorEnded()
            } else {
                self?.readError(data)
            }
        }
        process.terminationHandler = { [weak self] finished in
            self?.finished(with: finished.terminationStatus)
        }
        try process.run()
    }

    var processIdentifier: Int32 { process.processIdentifier }

    var isRunning: Bool { process.isRunning }

    /// Off the caller's thread, behind every line handed over before it
    /// (`SerialLineWriter`).
    func enqueue(_ line: String, completion: @escaping @Sendable (WriteOutcome) -> Void) {
        writer.enqueue(line, completion: completion)
    }

    /// The blocking form, through the same writer and in the same order:
    /// returns once the line is in the pipe, and throws if it could not be.
    /// Nothing in the engines calls it (`RunningProcess.write`).
    func write(_ text: String) throws {
        let done = DispatchSemaphore(value: 0)
        let result = WriteResult()
        writer.enqueue(text) { outcome in
            result.outcome = outcome
            done.signal()
        }
        done.wait()
        switch result.outcome {
        case .written?: return
        case let .failed(error)?: throw error
        case .dropped?, nil: throw POSIXError(.EPIPE)
        }
    }

    /// Behind the line being written, if any; the lines not yet begun are
    /// dropped (`SerialLineWriter.close`).
    func closeInput() {
        writer.close()
    }

    func send(_ signal: ProcessSignal) {
        guard process.isRunning else { return }
        let number: Int32 = switch signal {
        case .interrupt: SIGINT
        case .terminate: SIGTERM
        case .kill: SIGKILL
        }
        kill(process.processIdentifier, number)
    }

    /// Only while the child runs, as `send`: once it has been reaped its pid
    /// is free for another process to take. (A job it left behind keeps the
    /// group, and so the pid, from being reused — but nothing here can tell
    /// that from a group that has gone.)
    func killGroup() {
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        guard let target = Self.groupKillTarget(pid: pid, group: getpgid(pid)) else {
            EngineLog.process.error("not signalling process \(pid, privacy: .public): no such child")
            return
        }
        kill(target, SIGKILL)
    }

    /// What to signal to kill `pid` and its jobs: `-pid`, the whole group,
    /// when `pid` leads one. Foundation's `Process` starts every child that
    /// way, and a job the child starts joins it — measured on macOS 15.7 on
    /// 2026-10-04 with `/bin/sh` (`aChildLeadsAProcessGroupItsJobsJoin`).
    /// The login shell is `zsh -lic`, and an interactive zsh would move its
    /// jobs to groups of their own if it had job control; with no terminal,
    /// as for an app launchd started, it cannot turn it on, even for a
    /// profile that asks, so the profile's jobs stay in the group too
    /// (`anInteractiveZshWithNoTerminalKeepsItsJobsInItsGroup`). Given a
    /// terminal — Glint run from one — zsh stops trying to take it and never
    /// answers, so the capture times out; SIGKILL to the group ends a
    /// stopped one (both measured under `script`).
    /// Checked, not trusted: were the child ever not a leader, `-pid` would
    /// name no group and the child itself would live, so it is then killed
    /// alone. Never for pid 0 or 1: `kill(0)` would end Glint's own group,
    /// and `kill(-1)` every process the user owns.
    static func groupKillTarget(pid: pid_t, group: pid_t) -> pid_t? {
        guard pid > 1 else { return nil }
        return group == pid ? -pid : pid
    }

    func exitStatus() async -> Int32 {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let status {
                lock.unlock()
                continuation.resume(returning: status)
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }

    private func finished(with status: Int32) {
        lock.lock()
        self.status = status
        let waiting = waiters
        waiters = []
        let errorBytes = self.errorBytes
        lock.unlock()
        EngineLog.process.info("""
        process \(self.processIdentifier, privacy: .public) exited with status \(status, privacy: .public) \
        after \(errorBytes, privacy: .public) bytes of stderr
        """)
        for waiter in waiting {
            waiter.resume(returning: status)
        }
    }

    /// Enough for any start-up error a CLI prints — a flag or a key and the
    /// file it is in — and no more: past it nothing is kept.
    static let startupErrorLimit = 16 * 1024
    /// How long a start-up death's question waits for stderr to close: the
    /// process has ended, so only a job it left holding the pipe keeps it
    /// open.
    static let errorCloseWait: Duration = .milliseconds(500)

    func startupErrorNames(among words: [String]) async -> Set<String> {
        await errorClosed(within: Self.errorCloseWait)
        // Empty once the window has closed: the close drops it, and nothing
        // is kept after.
        let text = lock.withLock { String(decoding: startupError, as: UTF8.self) }
        return Set(words.filter { !$0.isEmpty && text.contains($0) })
    }

    func closeStartupWindow() {
        lock.withLock {
            startupWindowOpen = false
            startupError = Data()
        }
    }

    private func readError(_ data: Data) {
        lock.lock()
        errorBytes += data.count
        if startupWindowOpen, startupError.count < Self.startupErrorLimit {
            startupError.append(data.prefix(Self.startupErrorLimit - startupError.count))
        }
        lock.unlock()
    }

    private func errorEnded() {
        lock.lock()
        errorClosed = true
        let waiting = errorCloseWaiters
        errorCloseWaiters = []
        lock.unlock()
        waiting.forEach { $0.resume() }
    }

    /// Returns once stderr has closed, or after `timeout`, whichever is
    /// first. Not a task group, for `exits(within:)`'s reason: the wait for
    /// the close cannot be cancelled.
    private func errorClosed(within timeout: Duration) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = OnceResumed(continuation)
            let waiting = lock.withLock { () -> Bool in
                guard !errorClosed else { return false }
                errorCloseWaiters.append(once)
                return true
            }
            guard waiting else {
                once.resume()
                return
            }
            Task {
                try? await Task.sleep(for: timeout)
                once.resume()
            }
        }
    }
}

/// A continuation resumed once, by whichever of its resumers comes first.
private final class OnceResumed: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?

    init(_ continuation: CheckedContinuation<Void, Never>) { self.continuation = continuation }

    func resume() {
        let waiting = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume()
    }
}

/// `write`'s outcome, handed from the writer's thread to the one waiting.
private final class WriteResult: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: WriteOutcome?

    var outcome: WriteOutcome? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
