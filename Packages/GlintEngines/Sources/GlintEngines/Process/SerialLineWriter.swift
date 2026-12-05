//  SerialLineWriter.swift — one process's stdin, written off the engine's
//  actor, one line at a time, in the order the lines were handed over.
//
//  Why it exists (M5): a turn with a screenshot is one stdin line of four to
//  five megabytes, and a pipe holds 64 KB. A synchronous `FileHandle.write`
//  on the engine actor would hold the actor for as long as the reader takes
//  the rest — forever, if the reader has stalled — and the actor is what
//  `interrupt()`, `shutdown()` and the turn's own end need. So the write moves
//  to a serial queue of its own, and the actor only hands lines over.
//
//  **FIFO is the contract** (ENGINES §3, ARCHITECTURE §2.2). Nothing overtakes
//  a line handed over earlier: an interrupt's `control_request` written while
//  a turn's line is still going in arrives after that line, so the CLI reads
//  the turn and then its interrupt — never an interrupt for a turn it has not
//  seen, followed by a turn nobody is waiting for. There is no priority lane,
//  and there must not be one. A reader stalled under a long line therefore
//  holds the interrupt's request too; the interrupt ladder does not wait on
//  it — it escalates on its own timers to SIGINT and SIGTERM, which end the
//  process, and the stalled write then fails with `EPIPE` (SIGPIPE is ignored,
//  `FoundationProcessHost`).
//
//  **Closing** drops every line not yet begun (`.dropped`, at once) and closes
//  the input behind the line being written, if any: a close goes in after a
//  line, never through the middle of one.

import Dispatch
import Foundation

final class SerialLineWriter: @unchecked Sendable {
    typealias Write = @Sendable (String) throws -> Void
    typealias Close = @Sendable () -> Void
    typealias Completion = @Sendable (WriteOutcome) -> Void

    private struct Entry {
        let line: String
        let completion: Completion
    }

    // Every mutable field is guarded by `lock`. The queue runs one block per
    // line handed over, and each takes the oldest line still waiting, so the
    // order of the lines is the order of `pending`, whatever order the blocks
    // happen to find them in.
    private let lock = NSLock()
    private let queue: DispatchQueue
    private let writeLine: Write
    private let closeInput: Close
    private var pending: [Entry] = []
    private var closed = false
    private var writing = false
    /// The first write that failed: the pipe is broken, and every line after
    /// it fails the same way without being tried.
    private var broken: (any Error)?

    init(label: String, write: @escaping Write, close: @escaping Close) {
        queue = DispatchQueue(label: label, qos: .userInitiated)
        writeLine = write
        closeInput = close
    }

    /// Lines handed over and not yet begun; the tests read it.
    var waitingCount: Int { lock.withLock { pending.count } }

    /// Whether a line is being written at this moment; the tests read it.
    var isWriting: Bool { lock.withLock { writing } }

    /// Queues `line` and returns at once (`RunningProcess.enqueue`). Once
    /// closed, `completion` gets `.dropped` before this returns.
    func enqueue(_ line: String, completion: @escaping Completion) {
        let accepted = lock.withLock { () -> Bool in
            guard !closed else { return false }
            pending.append(Entry(line: line, completion: completion))
            return true
        }
        guard accepted else {
            completion(.dropped)
            return
        }
        queue.async { self.writeOldest() }
    }

    /// Drops every line not yet begun — each `completion` gets `.dropped`
    /// now, on the caller's thread — and closes the input once the line
    /// being written, if any, is done. A second close does nothing.
    func close() {
        let dropped = lock.withLock { () -> [Entry]? in
            guard !closed else { return nil }
            closed = true
            defer { pending = [] }
            return pending
        }
        guard let dropped else { return }
        for entry in dropped {
            entry.completion(.dropped)
        }
        queue.async { self.closeInput() }
    }

    private func writeOldest() {
        let next = lock.withLock { () -> (Entry, (any Error)?)? in
            guard !pending.isEmpty else { return nil }
            writing = true
            return (pending.removeFirst(), broken)
        }
        guard let (entry, broken) = next else { return }
        let outcome: WriteOutcome
        if let broken {
            outcome = .failed(broken)
        } else {
            do {
                try writeLine(entry.line)
                outcome = .written
            } catch {
                lock.withLock { self.broken = error }
                outcome = .failed(error)
            }
        }
        lock.withLock { writing = false }
        entry.completion(outcome)
    }
}
