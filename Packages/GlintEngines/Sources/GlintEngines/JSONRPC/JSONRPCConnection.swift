//  JSONRPCConnection.swift — one JSON-RPC session over one child process.
//
//  The client half of what `codex app-server` speaks (ENGINES §4.2), written
//  generically: it knows ids, calls, answers and timeouts, and no method
//  names. The Codex engine drives it; provider-specific code stays inside the
//  engine (CLAUDE.md).
//
//  **Calls.** `call` writes a request and suspends until the answer with the
//  same id arrives. Every call has its **own** timer, so one call's timeout
//  never resolves another's — the lesson of `waitForTurnToEnd`'s per-waiter
//  timers (ENGINES §3.7). An answer that arrives after its call timed out or
//  was abandoned is **late**: logged, reported as `.ignoredResponse`, and
//  never delivered to anyone. An answer to an id this connection never
//  issued is ignored the same way. When the process's output ends, every
//  call still waiting fails with `.processEnded` at once — none is left to
//  its timer.
//
//  **Server requests.** The server may ask the client something and wait for
//  the answer (`ServerRequest.json`: approvals, user input, token refresh).
//  A request left unanswered is a server left waiting — a turn that never
//  ends — so the connection answers **every** request it reads, **exactly
//  once**, at once, with what the owner's handler returns, and with JSON-RPC's
//  "Method not found" when there is no handler. The handler is synchronous on
//  purpose: it cannot wait, so it cannot forget to answer, answer twice, or
//  deadlock the reader by awaiting a call whose answer the reader would have
//  to read first. Read mode refuses every server request (PLAN §3.9, §4.4);
//  the owner learns of each one, and of the answer sent, from `events`.
//
//  **Deferred answers** (the ChatGPT act, build plan X0.6). An act must ask
//  the user before it answers Codex's approval question, so a connection made
//  with `deferringHandler:` may decide `.later`: it holds the request open and
//  hands the owner a `JSONRPCDeferred` in `events`, in wire order. That object
//  writes **exactly one** answer, whoever calls it first and from wherever,
//  and **nothing once the connection has ended**. `close(answeringDeferredWith:)`
//  answers every one still waiting before it ends — an act's Cancel on
//  shutdown — so a server is never left waiting by a close; one left waiting
//  when the output ends is logged, by count. The read engine keeps the
//  `answering:` initialiser, whose handler cannot defer.
//
//  A line that asks something but **cannot be read as a request** is a
//  different matter, and the 2026-10-05 review measured it. One that names a
//  method and an id the connection can echo — a method that is not a string,
//  or a `result` beside it — is answered "Invalid Request", once, without
//  asking the handler: there is no request to show it. The rest **cannot be
//  answered at all**: an over-long line is dropped unread (`LineFramer`), an
//  id of `null` or `1.5` cannot be echoed (`RequestId.json` allows neither),
//  and invalid JSON or a batch has no id to read. Those reach the owner only
//  as `.drift` — so an owner waiting on the server should take any drift as
//  fatal to what it waits on, because the server may be waiting too.
//
//  **Events** arrive in wire order: notifications, answered server requests,
//  drift, and ignored answers. Answers to calls do not appear there; they
//  resume their `call`. The stream finishes when the process's output ends
//  or `close()` is called.
//
//  **Reentrancy** (CLAUDE.md pattern 5). The connection is an actor; reading,
//  writing and the pending table all run on it, and nothing between a
//  check and its use crosses an `await`. A call is registered and written in
//  one synchronous step inside its continuation, so its answer can never be
//  read before the call is waiting for it.
//
//  It is the only writer to the process's stdin while it lives, and it never
//  writes on this actor: every line is handed to the process's one stdin
//  writer (`RunningProcess.enqueue`, `SerialLineWriter`), which writes them
//  off the actor in the order they were handed over. A `turn/start` carrying
//  a screenshot is a line of megabytes; written here, a server slow to read
//  it would hold the actor that reads its answers and fails its calls. A
//  line that cannot be handed over at all — the input already closed — fails
//  at once, as a write did; one that fails later fails its call when the
//  writer says so, or is logged.

import Foundation
import GlintCore

/// What a call comes back with.
public typealias JSONRPCOutcome = Result<JSONValue, JSONRPCFailure>

/// Why a call has no result.
public enum JSONRPCFailure: Error, Sendable, Equatable {
    /// The server answered with an error.
    case server(JSONRPCErrorObject)
    /// No answer within the call's own timeout.
    case timedOut
    /// The process's output ended — or `close()` was called — before an
    /// answer; or before the call was made.
    case processEnded
    /// The request could not be written: the process's input is closed.
    case writeFailed
    /// The params could not be JSON (a NaN or an infinity); nothing was
    /// written.
    case notEncodable
    /// The server answered this call with something that is neither a result
    /// nor a well-formed error.
    case malformedResponse(JSONRPCDrift.ResponseProblem)
    /// The calling task was cancelled; an answer that comes later is ignored
    /// as late.
    case cancelled
}

/// What the connection writes back to a server's request.
public enum JSONRPCAnswer: Sendable, Equatable {
    case result(JSONValue)
    case error(JSONRPCErrorObject)

    /// The answer when the owner supplied no handler.
    public static let methodNotFound = JSONRPCAnswer.error(
        JSONRPCErrorObject(code: JSONRPCErrorObject.methodNotFoundCode, message: "Method not found")
    )

    /// The answer when the handler's own answer cannot be encoded: still an
    /// answer, so the server is never left waiting.
    static let unencodable = JSONRPCAnswer.error(
        JSONRPCErrorObject(code: JSONRPCErrorObject.internalErrorCode, message: "Internal error")
    )

    /// The answer to a line that asked under an id but is no request
    /// (`JSONRPCDrift.unreadableRequestID`). JSON-RPC 2.0's own: "The JSON
    /// sent is not a valid Request object."
    public static let invalidRequest = JSONRPCAnswer.error(
        JSONRPCErrorObject(code: JSONRPCErrorObject.invalidRequestCode, message: "Invalid Request")
    )

    /// The answer to a request its owner would answer later, read once the
    /// connection has ended with no closing answer: nobody is left to answer
    /// it, so it is refused at once rather than left waiting.
    public static let closed = JSONRPCAnswer.error(
        JSONRPCErrorObject(code: JSONRPCErrorObject.internalErrorCode, message: "Closed")
    )
}

/// What a deferring connection's owner decides for a server's request.
public enum JSONRPCDecision: Sendable, Equatable {
    /// Answer now, as a read connection's handler does.
    case now(JSONRPCAnswer)
    /// Hold the request open: the connection makes its `JSONRPCDeferred`
    /// and hands it to the owner in `events` (`.deferred`), in wire order.
    /// The handler runs on the connection and cannot reach the process, so
    /// the connection, not the handler, makes the object that answers.
    case later
}

/// One server request held open for its owner's answer
/// (`JSONRPCDecision.later`). Locked: the answer is written exactly once,
/// whoever calls first and from whatever thread, and nothing is written once
/// its connection has ended.
public final class JSONRPCDeferred: @unchecked Sendable, Hashable {
    public let request: JSONRPCRequest
    private let process: any RunningProcess
    private let label: String
    private let lock = NSLock()
    private var state = State.waiting

    private enum State {
        case waiting
        case answered
        case closed
    }

    init(request: JSONRPCRequest, process: any RunningProcess, label: String) {
        self.request = request
        self.process = process
        self.label = label
    }

    /// Writes `answer`, once. True when this call's answer was handed to the
    /// process's writer; false, with nothing written, when the request was
    /// already answered, its connection has ended, or the process's input
    /// had closed.
    @discardableResult
    public func answer(_ answer: JSONRPCAnswer) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard state == .waiting else { return false }
        let delivered = write(answer)
        state = .answered
        return delivered
    }

    /// Whether it still waits for its answer.
    public var isWaiting: Bool {
        lock.withLock { state == .waiting }
    }

    /// Its connection is ending: `final`, when given, is written first if it
    /// still waits — the owner's closing answer — and nothing is written
    /// after. Whether it was still waiting.
    func close(answering final: JSONRPCAnswer?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let wasWaiting = state == .waiting
        if wasWaiting, let final { _ = write(final) }
        state = .closed
        return wasWaiting
    }

    /// Under the lock. The process's completion only logs: it must never
    /// call back into this object.
    private func write(_ answer: JSONRPCAnswer) -> Bool {
        var answer = answer
        var line = JSONRPCConnection.line(answering: request.id, with: answer)
        if line == nil {
            answer = .unencodable
            line = JSONRPCConnection.line(answering: request.id, with: answer)
        }
        let label = self.label
        let method = request.method
        let delivered = line.map { line in
            process.handOver(line) { outcome in
                guard !outcome.isWritten else { return }
                EngineLog.jsonrpc.error("""
                \(label, privacy: .public): the held answer to the server's \(method, privacy: .public) \
                could not be written; the process's input closed under it
                """)
            }?.isWritten ?? true
        } ?? false
        let outcome = switch answer {
        case .result: "a result"
        case let .error(error): "error \(error.code)"
        }
        if delivered {
            EngineLog.jsonrpc.notice("""
            \(label, privacy: .public): answered the server's held \(method, privacy: .public) \
            (id \(self.request.id.description, privacy: .public)) with \(outcome, privacy: .public)
            """)
        } else {
            EngineLog.jsonrpc.error("""
            \(label, privacy: .public): could not answer the server's held \(method, privacy: .public) \
            (id \(self.request.id.description, privacy: .public)); the process's input is closed
            """)
        }
        return delivered
    }

    public static func == (lhs: JSONRPCDeferred, rhs: JSONRPCDeferred) -> Bool { lhs === rhs }

    public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// What the decoder has counted of the lines read (`JSONRPCDecoder`),
/// readable from anywhere at once — so the connection's owner can log them
/// the moment it learns the process has ended, without waiting on the
/// connection for them.
public final class JSONRPCLineCounts: @unchecked Sendable {
    public struct Snapshot: Sendable, Equatable {
        public let read: Int
        public let withJSONRPCMember: Int
    }

    private let lock = NSLock()
    private var current = Snapshot(read: 0, withJSONRPCMember: 0)

    public var snapshot: Snapshot { lock.withLock { current } }

    func record(_ decoder: JSONRPCDecoder) {
        let next = Snapshot(read: decoder.linesRead, withJSONRPCMember: decoder.linesWithJSONRPCMember)
        lock.withLock { current = next }
    }
}

public actor JSONRPCConnection {
    /// Decides the answer to a server's request. Called once per request
    /// read, on the connection, and must not block.
    public typealias RequestHandler = @Sendable (JSONRPCRequest) -> JSONRPCAnswer
    /// Decides, for a connection that may hold a request open, whether to
    /// answer now or later. Called once per request read, on the connection,
    /// and must not block.
    public typealias DeferringHandler = @Sendable (JSONRPCRequest) -> JSONRPCDecision
    /// Sleeps for a call's timeout. A seam, so a test can decide when a
    /// timeout happens; it may return early when its task is cancelled.
    public typealias Timer = @Sendable (Duration) async -> Void

    public enum Event: Sendable, Equatable {
        case notification(JSONRPCNotification)
        /// A request from the server, already answered with `answer`.
        /// `delivered` is false when the answer could not be handed to the
        /// process's writer: its input had closed. One handed over is
        /// written behind the lines before it; a write that fails then is
        /// logged.
        case request(JSONRPCRequest, answer: JSONRPCAnswer, delivered: Bool)
        /// A request from the server its owner decided to answer later: not
        /// answered yet, and answered only through `JSONRPCDeferred` — once.
        /// Only a connection made with `deferringHandler:` reports one.
        case deferred(JSONRPCRequest, JSONRPCDeferred)
        /// A line that is not a message this client can read. One that asked
        /// under an id it could echo (`JSONRPCDrift.unreadableRequestID`) has
        /// already been answered "Invalid Request"; any other may have been a
        /// request nobody can answer (the file header), so an owner waiting
        /// on the server should take drift as fatal to what it waits on.
        case drift(JSONRPCDrift)
        /// An answer no call was waiting for.
        case ignoredResponse(id: JSONRPCID, reason: IgnoredResponse)
    }

    public enum IgnoredResponse: Sendable, Equatable {
        /// To a call that had already timed out or been abandoned.
        case late(method: String)
        /// To an id this connection never issued — or one already answered.
        case unknownID
    }

    public nonisolated let events: AsyncStream<Event>
    /// The lines read so far, and how many carried a `jsonrpc` member.
    public nonisolated let lineCounts = JSONRPCLineCounts()
    private let eventSink: AsyncStream<Event>.Continuation
    private let process: any RunningProcess
    private let decide: DeferringHandler?
    private let timer: Timer
    private let label: String
    private var decoder: JSONRPCDecoder

    private struct Pending {
        let method: String
        let continuation: CheckedContinuation<JSONRPCOutcome, Never>
        let timer: Task<Void, Never>
    }

    /// Ids are issued from 1 and never reused on a connection.
    private var nextID: Int64 = 1
    private var pending: [JSONRPCID: Pending] = [:]
    /// Calls that gave up — timed out or abandoned — by id, with their
    /// method, so a late answer is recognised as late. Bounded: only the most
    /// recent `rememberedExpiries` are kept, and an older late answer reads as
    /// an unknown id, which is ignored all the same.
    private var expired: [Int64: String] = [:]
    private static let rememberedExpiries = 256
    /// A request at least this long has the time it took to go in logged.
    static let longLineBytes = 1 << 20
    private var ended = false
    /// The requests held open for the owner, answered or not; pruned as new
    /// ones arrive, closed when the connection ends.
    private var held: [JSONRPCDeferred] = []
    /// The owner's closing answer (`close(answeringDeferredWith:)`), for a
    /// request still held when it closes and one read after.
    private var closingAnswer: (@Sendable (JSONRPCRequest) -> JSONRPCAnswer)?

    /// Starts reading `process`'s output at once, so nothing the server
    /// writes is missed, and keeps reading until it ends. The connection
    /// lives as long as the process's output does.
    ///
    /// - Parameters:
    ///   - label: names this connection in the log ("codex").
    ///   - answering: answers each request the server sends. `nil` answers
    ///     every one with "Method not found".
    public init(
        process: any RunningProcess,
        label: String,
        maxLineBytes: Int = JSONRPCDecoder.defaultMaxLineBytes,
        timer: Timer? = nil,
        answering handler: RequestHandler?
    ) {
        let decide: DeferringHandler?
        if let handler {
            decide = { request in JSONRPCDecision.now(handler(request)) }
        } else {
            decide = nil
        }
        self.init(process: process, label: label, maxLineBytes: maxLineBytes, timer: timer, deciding: decide)
    }

    /// A connection whose owner may answer a server's request later: each
    /// one `deferringHandler` decides `.later` reaches `events` as
    /// `.deferred` with the one object that can answer it. Everything else
    /// is as the `answering:` initialiser's.
    public init(
        process: any RunningProcess,
        label: String,
        maxLineBytes: Int = JSONRPCDecoder.defaultMaxLineBytes,
        timer: Timer? = nil,
        deferringHandler: @escaping DeferringHandler
    ) {
        self.init(process: process, label: label, maxLineBytes: maxLineBytes, timer: timer,
                  deciding: deferringHandler)
    }

    private init(
        process: any RunningProcess,
        label: String,
        maxLineBytes: Int,
        timer: Timer?,
        deciding decide: DeferringHandler?
    ) {
        self.process = process
        self.label = label
        self.decide = decide
        // Real time when nil — built here, never as the parameter's default
        // (`sleep(for:)` below has why).
        self.timer = timer ?? { await JSONRPCConnection.sleep(for: $0) }
        decoder = JSONRPCDecoder(maxLineBytes: maxLineBytes)
        (events, eventSink) = AsyncStream<Event>.makeStream(bufferingPolicy: .unbounded)
        // Strong, deliberately, as `ClaudeCodeEngine`'s reader is: the
        // connection lives while the process's output does, and the loop
        // ends when that output does.
        Task { await self.read() }
    }

    /// The real timer: a sleep of `duration`, ended early by its task's
    /// cancellation — which is how every answered call ends its timer.
    ///
    /// Until M6b, `Task.sleep(nanoseconds:)`, not `Task.sleep(for:)`: with
    /// `init`'s default timer the closure `{ try? await Task.sleep(for: $0) }`, a
    /// call's timer cancelled by its answer aborted the test process —
    /// `swift_task_dealloc`: "freed pointer was not the last allocation", in
    /// the timer task, as it returned from the sleep — on every run of the
    /// real pipe test (`JSONRPCRealPipeTests`) once this actor had a static
    /// stored property, even an unused one. Reproduced on the M5 base too
    /// (1151617 plus `private static let probe = 1 << 20`); debug builds only
    /// — `swift test -c release -Xswiftc -enable-testing` passed. Swift
    /// 6.2.4, macOS 15.7, 2026-10-07/08. Not seen elsewhere: that closure's
    /// `Task.sleep(for:)` moved into this function, and the same probe in
    /// `ClaudeCodeEngine` and `CodexEngine`, whose idle teardowns are
    /// cancelled `Task.sleep(for:)` calls, both ran green (one run each).
    /// The cause was not found; this form never crashed.
    ///
    /// M6b (2026-10-18, same toolchain and Mac) found what the cause was
    /// not: the form of the sleep. Putting `init`'s old default back aborted
    /// the real pipe test on its first call; `FakeEngine`'s default sleeper,
    /// the same shape, aborted on an interrupt — and so did both once they
    /// called this form, moved to GlintCore's `TaskSleep` (this forwarding
    /// to it, `{ await JSONRPCConnection.sleep(for: $0) }` still the
    /// default). What ended every abort was moving the closure literal out
    /// of the parameter's default and into `init`'s body — in `FakeEngine`'s
    /// body even `{ try await Task.sleep(for: $0) }` ran clean. So `timer` is an
    /// optional whose real value `init` builds, and no async closure is a
    /// default argument anywhere in the product (`TaskSleepGrepTests`).
    ///
    /// The clock changed twice. `Task.sleep(nanoseconds:)` is on the uptime
    /// clock — time the Mac spends asleep does not count — where
    /// `Task.sleep(for:)` is on the continuous one, so from 2026-10-07 this
    /// timer ran on another clock than every other timer here, as a side
    /// effect nobody chose. Since M6b's review (2026-10-19) `TaskSleep` sleeps
    /// on the continuous clock, and this timer with it: a call's timeout
    /// counts time asleep again, as the engines' turn waits, idle teardown
    /// and respawn backoff do.
    public static func sleep(for duration: Duration) async {
        await TaskSleep.sleep(for: duration)
    }

    /// Calls still waiting for an answer.
    public var pendingCallCount: Int { pending.count }

    /// Server requests held open that still wait for their owner's answer.
    public var waitingDeferredCount: Int { held.filter(\.isWaiting).count }

    /// The process's pid, for its owner's log lines.
    public nonisolated var processIdentifier: Int32 { process.processIdentifier }

    /// Whether the process's output has ended or `close()` was called.
    public var hasEnded: Bool { ended }

    // MARK: - Calls

    /// Writes a request and returns its answer, or why there is none.
    public func call(_ method: String, params: JSONValue? = nil, timeout: Duration) async -> JSONRPCOutcome {
        guard !ended else { return .failure(.processEnded) }
        guard !Task.isCancelled else { return .failure(.cancelled) }
        let id = JSONRPCID.int(nextID)
        nextID += 1
        guard let line = JSONRPCOutbound.request(id: id, method: method, params: params) else {
            return .failure(.notEncodable)
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Registered before it is handed over, and both in this one
                // synchronous step on the actor: the answer cannot be read
                // before the call is waiting for it.
                let timer = self.timer
                let timeoutTask = Task {
                    await timer(timeout)
                    self.expire(id)
                }
                pending[id] = Pending(method: method, continuation: continuation, timer: timeoutTask)
                if let atOnce = handOverRequest(line, id: id, method: method), !atOnce.isWritten {
                    pending[id] = nil
                    timeoutTask.cancel()
                    EngineLog.jsonrpc.error("""
                    \(self.label, privacy: .public): could not write \(method, privacy: .public) \
                    (id \(id.description, privacy: .public)); the process's input is closed
                    """)
                    continuation.resume(returning: .failure(.writeFailed))
                }
            }
        } onCancel: {
            Task { await self.abandon(id) }
        }
    }

    /// Hands call `id`'s request to the writer: the outcome if it was known
    /// at once, else `nil` — a write that fails later fails the call then
    /// (`writeFailed`), and one that succeeds with a line of `longLineBytes`
    /// or more logs how long it took to go in (a screenshot's `turn/start`,
    /// for the owner's log read: a size and a time).
    private func handOverRequest(_ line: String, id: JSONRPCID, method: String) -> WriteOutcome? {
        let bytes = line.utf8.count
        let handedOver = ContinuousClock.now
        let label = self.label
        return process.handOver(line) { [weak self] outcome in
            guard !outcome.isWritten else {
                if bytes >= Self.longLineBytes {
                    EngineLog.jsonrpc.notice("""
                    \(label, privacy: .public): a line of \(bytes, privacy: .public) bytes for \
                    \(method, privacy: .public) went in after \
                    \(EngineLog.milliseconds(since: handedOver), privacy: .public) ms
                    """)
                }
                return
            }
            Task { await self?.writeFailed(id) }
        }
    }

    /// Hands a notification to the writer. Throws `.processEnded` once the
    /// connection has ended, `.notEncodable` or `.writeFailed` when it cannot
    /// be handed over; a write that fails later is logged — the process's
    /// input has closed under it, and its next call fails as well.
    public func notify(_ method: String, params: JSONValue? = nil) throws {
        guard !ended else { throw JSONRPCFailure.processEnded }
        guard let line = JSONRPCOutbound.notification(method: method, params: params) else {
            throw JSONRPCFailure.notEncodable
        }
        guard write(line, what: "the notification \(method)") else {
            EngineLog.jsonrpc.error("""
            \(self.label, privacy: .public): could not write the notification \(method, privacy: .public); \
            the process's input is closed
            """)
            throw JSONRPCFailure.writeFailed
        }
    }

    /// The writer could not write call `id`'s request: the call fails now,
    /// not at its timeout. One already answered, timed out or abandoned is
    /// left as it is.
    private func writeFailed(_ id: JSONRPCID) {
        guard let call = pending.removeValue(forKey: id) else { return }
        call.timer.cancel()
        remember(id, method: call.method)
        EngineLog.jsonrpc.error("""
        \(self.label, privacy: .public): could not write \(call.method, privacy: .public) \
        (id \(id.description, privacy: .public)); the process's input closed under it
        """)
        call.continuation.resume(returning: .failure(.writeFailed))
    }

    /// The owner is done with this process: every waiting call fails with
    /// `.processEnded` now, and `events` finishes. Output still arriving is
    /// read and dropped — except a server's request, or a line that asked
    /// under an id, which is still answered: a request is never left
    /// unanswered while it can be answered.
    public func close() {
        end(reason: "closed by its owner")
    }

    /// As `close()`, and first answers every server request still held open
    /// with `final` — once each, through its `JSONRPCDeferred` — so no
    /// request is left waiting on a closed connection. A request read after,
    /// that the owner would answer later, is answered with `final` at once.
    public func close(answeringDeferredWith final: @escaping @Sendable (JSONRPCRequest) -> JSONRPCAnswer) {
        closingAnswer = final
        end(reason: "closed by its owner")
    }

    private func expire(_ id: JSONRPCID) {
        guard let call = pending.removeValue(forKey: id) else { return }
        remember(id, method: call.method)
        EngineLog.jsonrpc.error("""
        \(self.label, privacy: .public): \(call.method, privacy: .public) \
        (id \(id.description, privacy: .public)) timed out
        """)
        call.continuation.resume(returning: .failure(.timedOut))
    }

    private func abandon(_ id: JSONRPCID) {
        guard let call = pending.removeValue(forKey: id) else { return }
        call.timer.cancel()
        remember(id, method: call.method)
        EngineLog.jsonrpc.info("""
        \(self.label, privacy: .public): \(call.method, privacy: .public) \
        (id \(id.description, privacy: .public)) abandoned by its caller
        """)
        call.continuation.resume(returning: .failure(.cancelled))
    }

    private func remember(_ id: JSONRPCID, method: String) {
        guard case let .int(number) = id else { return }
        expired[number] = method
        if expired.count > Self.rememberedExpiries, let oldest = expired.keys.min() {
            expired[oldest] = nil
        }
    }

    // MARK: - Reading

    private func read() async {
        for await chunk in process.output {
            let messages = decoder.feed(chunk)
            lineCounts.record(decoder)
            for message in messages {
                handle(message)
            }
        }
        let last = decoder.finish()
        lineCounts.record(decoder)
        for message in last {
            handle(message)
        }
        end(reason: "its output ended")
    }

    private func handle(_ message: JSONRPCMessage) {
        switch message {
        case let .response(id, result):
            resolve(id, with: .success(result))
        case let .errorResponse(id, error):
            EngineLog.jsonrpc.notice("""
            \(self.label, privacy: .public): error \(error.code, privacy: .public) for id \
            \(id.description, privacy: .public): \(error.message, privacy: .private)
            """)
            resolve(id, with: .failure(.server(error)))
        case let .notification(notification):
            emit(.notification(notification))
        case let .request(request):
            answer(request)
        case let .drift(drift):
            EngineLog.jsonrpc.error("\(self.label, privacy: .public): protocol drift — \(drift.kind, privacy: .public)")
            if let id = drift.answeredID, case let .malformedResponse(_, problem) = drift,
               let call = pending.removeValue(forKey: id)
            {
                call.timer.cancel()
                call.continuation.resume(returning: .failure(.malformedResponse(problem)))
            }
            if let id = drift.unreadableRequestID {
                answerUnreadable(id, kind: drift.kind)
            }
            emit(.drift(drift))
        }
    }

    private func resolve(_ id: JSONRPCID, with outcome: JSONRPCOutcome) {
        if let call = pending.removeValue(forKey: id) {
            call.timer.cancel()
            call.continuation.resume(returning: outcome)
            return
        }
        if case let .int(number) = id, let method = expired.removeValue(forKey: number) {
            EngineLog.jsonrpc.notice("""
            \(self.label, privacy: .public): late answer to \(method, privacy: .public) \
            (id \(id.description, privacy: .public)); ignored
            """)
            emit(.ignoredResponse(id: id, reason: .late(method: method)))
            return
        }
        EngineLog.jsonrpc.error("\(self.label, privacy: .public): answer to unknown id \(id.description, privacy: .public); ignored")
        emit(.ignoredResponse(id: id, reason: .unknownID))
    }

    /// Exactly one write per request read: the handler's answer, or "Method
    /// not found" without one, or "Internal error" if the handler's answer
    /// cannot be encoded — or, decided `.later`, one `JSONRPCDeferred` handed
    /// to the owner, which writes it once.
    private func answer(_ request: JSONRPCRequest) {
        switch decide?(request) ?? .now(.methodNotFound) {
        case let .now(now):
            answer(request, now: now)
        case .later:
            guard !ended else {
                // Nobody is left to answer it later: never leave the server
                // waiting.
                answer(request, now: closingAnswer?(request) ?? .closed)
                return
            }
            held.removeAll { !$0.isWaiting }
            let deferred = JSONRPCDeferred(request: request, process: process, label: label)
            held.append(deferred)
            EngineLog.jsonrpc.notice("""
            \(self.label, privacy: .public): holds the server's \(request.method, privacy: .public) \
            (id \(request.id.description, privacy: .public)) for its owner's answer
            """)
            emit(.deferred(request, deferred))
        }
    }

    private func answer(_ request: JSONRPCRequest, now answer: JSONRPCAnswer) {
        var answer = answer
        var line = Self.line(answering: request.id, with: answer)
        if line == nil {
            answer = .unencodable
            line = Self.line(answering: request.id, with: answer)
        }
        let delivered = line.map { write($0, what: "the answer to the server's \(request.method)") } ?? false
        let outcome = switch answer {
        case .result: "a result"
        case let .error(error): "error \(error.code)"
        }
        if delivered {
            EngineLog.jsonrpc.notice("""
            \(self.label, privacy: .public): answered the server's \(request.method, privacy: .public) \
            (id \(request.id.description, privacy: .public)) with \(outcome, privacy: .public)
            """)
        } else {
            EngineLog.jsonrpc.error("""
            \(self.label, privacy: .public): could not answer the server's \(request.method, privacy: .public) \
            (id \(request.id.description, privacy: .public)); the process's input is closed
            """)
        }
        emit(.request(request, answer: answer, delivered: delivered))
    }

    /// Exactly one write per line that asked under an id but is no request:
    /// "Invalid Request". The handler is not asked — there is no request to
    /// show it — and the owner learns of the line from `.drift`.
    private func answerUnreadable(_ id: JSONRPCID, kind: String) {
        let delivered = Self.line(answering: id, with: .invalidRequest)
            .map { write($0, what: "the answer to an unreadable request") } ?? false
        if delivered {
            EngineLog.jsonrpc.notice("""
            \(self.label, privacy: .public): answered an unreadable request (\(kind, privacy: .public), \
            id \(id.description, privacy: .public)) with error \(JSONRPCErrorObject.invalidRequestCode, privacy: .public)
            """)
        } else {
            EngineLog.jsonrpc.error("""
            \(self.label, privacy: .public): could not answer an unreadable request (id \
            \(id.description, privacy: .public)); the process's input is closed
            """)
        }
    }

    /// One line handed to the process's writer; false when it could not be —
    /// the input already closed. A write that fails later is logged by
    /// `what`, a schema word or Glint's own description, never content.
    private func write(_ line: String, what: String) -> Bool {
        let label = self.label
        let atOnce = process.handOver(line) { outcome in
            guard !outcome.isWritten else { return }
            EngineLog.jsonrpc.error("""
            \(label, privacy: .public): \(what, privacy: .public) could not be written; \
            the process's input closed under it
            """)
        }
        return atOnce?.isWritten ?? true
    }

    static func line(answering id: JSONRPCID, with answer: JSONRPCAnswer) -> String? {
        switch answer {
        case let .result(result): JSONRPCOutbound.response(id: id, result: result)
        case let .error(error): JSONRPCOutbound.errorResponse(id: id, error: error)
        }
    }

    /// Every request still held is answered with the closing answer, or
    /// left — and from now on nothing more is written for any of them.
    private func closeHeld(reason: String) {
        let closing = held
        held = []
        var waited = 0
        for deferred in closing where deferred.close(answering: closingAnswer?(deferred.request)) {
            waited += 1
        }
        guard waited > 0 else { return }
        if closingAnswer != nil {
            EngineLog.jsonrpc.notice("""
            \(self.label, privacy: .public): \(reason, privacy: .public); \
            \(waited, privacy: .public) held request(s) answered with the closing answer
            """)
        } else {
            EngineLog.jsonrpc.error("""
            \(self.label, privacy: .public): \(reason, privacy: .public); \
            \(waited, privacy: .public) held request(s) left unanswered
            """)
        }
    }

    private func emit(_ event: Event) {
        guard !ended else { return }
        eventSink.yield(event)
    }

    private func end(reason: String) {
        guard !ended else { return }
        ended = true
        let waiting = pending
        pending = [:]
        if !waiting.isEmpty {
            EngineLog.jsonrpc.notice("""
            \(self.label, privacy: .public): \(reason, privacy: .public); \
            \(waiting.count, privacy: .public) call(s) failed unanswered
            """)
        }
        for (_, call) in waiting {
            call.timer.cancel()
            call.continuation.resume(returning: .failure(.processEnded))
        }
        closeHeld(reason: reason)
        eventSink.finish()
    }
}
