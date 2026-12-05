//  JSONRPCTestSupport.swift — a scripted JSON-RPC peer, for the connection's
//  tests.
//
//  Generic, like the connection: the peer knows ids and envelopes, no Codex
//  method. The Codex engine's own fake app-server belongs to the engine's
//  tests; this one exists so the client underneath it is pinned on its own.
//  Nothing here spawns anything.

import Foundation
import GlintCore
@testable import GlintEngines

/// One fake child process that speaks whatever the test tells it to.
final class ScriptedPeer: RunningProcess, @unchecked Sendable {
    let processIdentifier: Int32 = 5151
    let output: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation
    private let lock = NSLock()
    private var inputOpen = true
    private var running = true
    private var lines: [String] = []
    private var statusWaiters: [CheckedContinuation<Int32, Never>] = []
    private var writeHook: (@Sendable (ScriptedPeer, JSONValue) -> Void)?

    init() {
        (output, continuation) = AsyncStream<Data>.makeStream(bufferingPolicy: .unbounded)
    }

    /// Called with each line written, parsed — after it is recorded, outside
    /// the lock, so the hook may answer at once.
    func onWrite(_ hook: @escaping @Sendable (ScriptedPeer, JSONValue) -> Void) {
        lock.withLock { writeHook = hook }
    }

    // A writer of its own, off the connection's actor, and a stall, when a
    // test asks (`stallLines`): nothing of it otherwise.
    private var offActor: SerialLineWriter?
    private var stallsLine: (@Sendable (String) -> Bool)?
    private let stall = NSCondition()
    private var stallReleased = false
    private var stalledNow = 0

    /// From now on lines go through a real `SerialLineWriter`, as a real
    /// process's do, and a line `predicate` matches blocks in its write —
    /// a server that is not reading — until `releaseStall()` or `end()`.
    func stallLines(where predicate: @escaping @Sendable (String) -> Bool) {
        let writer = SerialLineWriter(label: "glint.tests.peer.stdin", write: { [weak self] text in
            guard let self else { throw POSIXError(.EPIPE) }
            try self.write(text)
        }, close: {})
        lock.withLock {
            offActor = writer
            stallsLine = predicate
        }
    }

    func releaseStall() {
        stall.lock()
        stallReleased = true
        stall.broadcast()
        stall.unlock()
    }

    /// How many writes are blocked in a stall at this moment.
    var stalledWrites: Int { stall.withLock { stalledNow } }

    func enqueue(_ line: String, completion: @escaping @Sendable (WriteOutcome) -> Void) {
        guard let writer = lock.withLock({ offActor }) else {
            do {
                try write(line)
                completion(.written)
            } catch {
                completion(.failed(error))
            }
            return
        }
        writer.enqueue(line, completion: completion)
    }

    /// Every line written, verbatim, newline included.
    var written: [String] { lock.withLock { lines } }

    /// Every line written, parsed.
    var writtenValues: [JSONValue] {
        written.compactMap { JSONValue(parsing: $0) }
    }

    /// The written lines that answer a request: they carry `result` or
    /// `error` and no `method`.
    var answers: [JSONValue] {
        writtenValues.filter { $0["method"] == nil && ($0["result"] != nil || $0["error"] != nil) }
    }

    func write(_ text: String) throws {
        if lock.withLock({ stallsLine })?(text) == true {
            stall.lock()
            stalledNow += 1
            while !stallReleased, lock.withLock({ inputOpen }) {
                stall.wait()
            }
            stalledNow -= 1
            stall.unlock()
        }
        let hook = try lock.withLock { () throws -> (@Sendable (ScriptedPeer, JSONValue) -> Void)? in
            guard inputOpen else { throw POSIXError(.EPIPE) }
            lines.append(text)
            return writeHook
        }
        if let hook, let value = JSONValue(parsing: text) { hook(self, value) }
    }

    /// Closes the input; a write stalled in it fails, as a write into a pipe
    /// whose reader has gone does.
    func closeInput() {
        lock.withLock { inputOpen = false }
        stall.lock()
        stall.broadcast()
        stall.unlock()
    }

    func send(_: ProcessSignal) {}

    var isRunning: Bool { lock.withLock { running } }

    func exitStatus() async -> Int32 {
        await withCheckedContinuation { continuation in
            let done = lock.withLock { () -> Bool in
                guard running else { return true }
                statusWaiters.append(continuation)
                return false
            }
            if done { continuation.resume(returning: 0) }
        }
    }

    /// One line from the "server", newline added.
    func emit(_ line: String) {
        continuation.yield(Data((line + "\n").utf8))
    }

    /// Raw bytes from the "server", exactly as given.
    func emitRaw(_ text: String) {
        continuation.yield(Data(text.utf8))
    }

    /// The process ends: its output closes, its input with it.
    func end() {
        let waiters = lock.withLock { () -> [CheckedContinuation<Int32, Never>] in
            running = false
            inputOpen = false
            defer { statusWaiters = [] }
            return statusWaiters
        }
        stall.lock()
        stall.broadcast()
        stall.unlock()
        continuation.finish()
        for waiter in waiters {
            waiter.resume(returning: 0)
        }
    }

    /// The id of the `index`th request written for `method`, once written.
    func requestID(for method: String, index: Int = 0) -> JSONValue? {
        let matching = writtenValues.filter { $0["method"]?.stringValue == method && $0["id"] != nil }
        return matching.count > index ? matching[index]["id"] : nil
    }
}

/// Timers that run until a test fires them — or until their task is
/// cancelled, as a real sleep returns early, so a call that is answered does
/// not leave a timer behind.
final class TestTimers: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [Int: CheckedContinuation<Void, Never>] = [:]
    private var begun = 0
    private var asked: [Duration] = []

    /// How many timers have begun, fired or not.
    var started: Int { lock.withLock { begun } }
    /// The timeout each timer was given, in order.
    var durations: [Duration] { lock.withLock { asked } }

    var timer: JSONRPCConnection.Timer {
        { [self] duration in await sleep(duration) }
    }

    private func sleep(_ duration: Duration) async {
        let index = lock.withLock { () -> Int in
            asked.append(duration)
            begun += 1
            return begun - 1
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let now = lock.withLock { () -> Bool in
                    if Task.isCancelled { return true }
                    waiting[index] = continuation
                    return false
                }
                if now { continuation.resume() }
            }
        } onCancel: {
            self.fire(index)
        }
    }

    /// Times out the timer that began `index`th, from 0.
    func fire(_ index: Int) {
        lock.withLock { waiting.removeValue(forKey: index) }?.resume()
    }
}

/// Everything a connection reports, collected as it arrives.
final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var collected: [JSONRPCConnection.Event] = []
    private var finished = false

    init(_ connection: JSONRPCConnection) {
        let events = connection.events
        Task {
            for await event in events {
                self.lock.withLock { self.collected.append(event) }
            }
            self.lock.withLock { self.finished = true }
        }
    }

    var events: [JSONRPCConnection.Event] { lock.withLock { collected } }
    var hasFinished: Bool { lock.withLock { finished } }
}

/// Polls until `condition` holds, for at most `limit`: waiting on what can be
/// observed rather than on a sleep being long enough. Whether it held.
@discardableResult
func waitUntil(_ limit: Duration = .seconds(5), _ condition: () async -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + limit
    while clock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(2))
    }
    return await condition()
}

/// Starts a call and returns its task, so the test can bound its wait.
func start(_ rpc: JSONRPCConnection, _ method: String, params: JSONValue? = nil,
           timeout: Duration = .seconds(60)) -> Task<JSONRPCOutcome, Never>
{
    Task { await rpc.call(method, params: params, timeout: timeout) }
}

/// Makes a call and waits for its outcome, bounded by `settled`.
func outcome(_ rpc: JSONRPCConnection, _ method: String, params: JSONValue? = nil,
             timeout: Duration = .seconds(60)) async -> JSONRPCOutcome?
{
    await settled(start(rpc, method, params: params, timeout: timeout))
}

/// The task's value if it finishes within `limit`; `nil` if it does not.
///
/// A call that is never resolved then fails its test instead of hanging the
/// suite. Neither a time limit nor cancellation can end a wait on a
/// continuation nobody resumes — found by mutating the connection so that the
/// end of the process failed no call (2026-10-05): `.timeLimit` recorded
/// nothing and the run hung.
func settled<T: Sendable>(_ task: Task<T, Never>, within limit: Duration = .seconds(5)) async -> T? {
    let answer = FirstValue<T?>()
    return await withCheckedContinuation { continuation in
        Task { answer.give(await task.value, to: continuation) }
        Task {
            try? await Task.sleep(for: limit)
            answer.give(nil, to: continuation)
        }
    }
}

/// Resumes a continuation once, with whichever value comes first.
private final class FirstValue<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var given = false

    func give(_ value: T, to continuation: CheckedContinuation<T, Never>) {
        let first = lock.withLock { () -> Bool in
            defer { given = true }
            return !given
        }
        if first { continuation.resume(returning: value) }
    }
}

extension JSONRPCConnection.Event {
    /// A one-word name, for asserting a sequence.
    var tag: String {
        switch self {
        case let .notification(notification): "notification:\(notification.method)"
        case let .request(request, _, delivered): "request:\(request.method)\(delivered ? "" : "(undelivered)")"
        case let .deferred(request, _): "deferred:\(request.method)"
        case let .drift(drift): "drift:\(drift.kind)"
        case let .ignoredResponse(id, .late): "late:\(id)"
        case let .ignoredResponse(id, .unknownID): "unknown:\(id)"
        }
    }
}
