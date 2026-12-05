//  JSONRPCConnectionTests.swift — calls, timeouts, late answers, the end of
//  a process, and server requests answered exactly once.
//
//  Against `ScriptedPeer`, an in-memory process the test speaks for, and once
//  against a real `/bin/cat`, which proves the pipes and the framing in both
//  directions at no cost. Method names are placeholders: the connection is
//  generic.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

private func connection(
    _ peer: ScriptedPeer,
    timers: TestTimers = TestTimers(),
    maxLineBytes: Int = JSONRPCDecoder.defaultMaxLineBytes,
    answering handler: JSONRPCConnection.RequestHandler? = nil
) -> JSONRPCConnection {
    JSONRPCConnection(process: peer, label: "test", maxLineBytes: maxLineBytes, timer: timers.timer, answering: handler)
}

/// Answers every request the connection writes with `result(method, params)`,
/// echoing its id.
private func autoAnswer(_ peer: ScriptedPeer, _ result: @escaping @Sendable (String, JSONValue?) -> JSONValue) {
    peer.onWrite { peer, value in
        guard let method = value["method"]?.stringValue, let id = value["id"], let idValue = JSONRPCID(id),
              let line = JSONRPCOutbound.response(id: idValue, result: result(method, value["params"]))
        else { return }
        peer.emitRaw(line)
    }
}

/// Counts handler invocations, so "exactly once" is measured, not assumed.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func increment() { lock.withLock { value += 1 } }
    var count: Int { lock.withLock { value } }
}

// Every wait on a call is bounded by `settled`: a call that is never
// resolved fails its test rather than hanging the suite.
@Suite("JSON-RPC connection: calls", .timeLimit(.minutes(1)))
struct JSONRPCCallTests {
    @Test("a call writes one request and returns the result answered under its id")
    func callAndAnswer() async throws {
        let peer = ScriptedPeer()
        autoAnswer(peer) { method, params in ["echo": .string(method), "params": params ?? "none"] }
        let rpc = connection(peer)

        let result = await outcome(rpc, "peer/do", params: ["x": 1])
        #expect(result == .success(["echo": "peer/do", "params": ["x": 1]]))
        #expect(peer.written == [#"{"id":1,"method":"peer/do","params":{"x":1}}"# + "\n"])
        #expect(await rpc.pendingCallCount == 0)
    }

    @Test("ids start at 1, rise by one, and are never reused — not even after a failure")
    func idsAreNeverReused() async {
        let peer = ScriptedPeer()
        autoAnswer(peer) { _, _ in .null }
        let rpc = connection(peer)
        _ = await outcome(rpc, "a")
        _ = await outcome(rpc, "b", params: ["bad": .double(.nan)]) // not encodable
        _ = await outcome(rpc, "c")
        #expect(peer.writtenValues.map { $0["id"] } == [.int(1), .int(3)])
    }

    @Test("an error answer fails the call with the server's error, data and all")
    func serverError() async {
        let peer = ScriptedPeer()
        peer.onWrite { peer, value in
            guard let id = value["id"]?.intValue else { return }
            peer.emit(#"{"id":\#(id),"error":{"code":-32000,"message":"nope","data":{"k":1}}}"#)
        }
        let rpc = connection(peer)
        let result = await outcome(rpc, "m")
        #expect(result == .failure(.server(JSONRPCErrorObject(code: -32000, message: "nope", data: ["k": 1]))))
    }

    @Test("answers out of order reach their own calls")
    func outOfOrder() async throws {
        let peer = ScriptedPeer()
        let rpc = connection(peer)
        let first = start(rpc, "first")
        let second = start(rpc, "second")
        #expect(await waitUntil { peer.written.count == 2 })
        let firstID = try #require(peer.requestID(for: "first")?.intValue)
        let secondID = try #require(peer.requestID(for: "second")?.intValue)
        peer.emit(#"{"id":\#(secondID),"result":"for second"}"#)
        peer.emit(#"{"id":\#(firstID),"result":"for first"}"#)
        #expect(await settled(first) == .success("for first"))
        #expect(await settled(second) == .success("for second"))
    }

    @Test("an answer under the same number as a string does not answer an int id")
    func idKindMustMatch() async throws {
        let peer = ScriptedPeer()
        let rpc = connection(peer)
        let log = EventLog(rpc)
        let call = start(rpc, "m")
        #expect(await waitUntil { peer.written.count == 1 })
        peer.emit(#"{"id":"1","result":"wrong kind"}"#)
        #expect(await waitUntil { log.events.map(\.tag) == [#"unknown:"1""#] })
        #expect(await rpc.pendingCallCount == 1)
        peer.emit(#"{"id":1,"result":"right kind"}"#)
        #expect(await settled(call) == .success("right kind"))
    }

    @Test("each call has its own timer: one timing out leaves the other waiting, then answered")
    func perCallTimeouts() async throws {
        let peer = ScriptedPeer()
        let timers = TestTimers()
        let rpc = connection(peer, timers: timers)
        let slow = start(rpc, "slow", timeout: .seconds(3))
        #expect(await waitUntil { timers.started == 1 })
        let other = start(rpc, "other", timeout: .seconds(7))
        #expect(await waitUntil { timers.started == 2 })
        #expect(timers.durations == [.seconds(3), .seconds(7)])

        timers.fire(0)
        #expect(await settled(slow) == .failure(.timedOut))
        #expect(await rpc.pendingCallCount == 1)

        let otherID = try #require(peer.requestID(for: "other")?.intValue)
        peer.emit(#"{"id":\#(otherID),"result":"still answered"}"#)
        #expect(await settled(other) == .success("still answered"))
    }

    @Test("an answer after its call timed out is late: reported, delivered to no one")
    func lateAnswer() async throws {
        let peer = ScriptedPeer()
        let timers = TestTimers()
        let rpc = connection(peer, timers: timers)
        let log = EventLog(rpc)
        let call = start(rpc, "slow/method", timeout: .seconds(1))
        #expect(await waitUntil { timers.started == 1 })
        timers.fire(0)
        #expect(await settled(call) == .failure(.timedOut))

        peer.emit(#"{"id":1,"result":"too late"}"#)
        #expect(await waitUntil { log.events.count == 1 })
        #expect(log.events == [.ignoredResponse(id: .int(1), reason: .late(method: "slow/method"))])

        // The connection is unharmed: the next call gets the next id and works.
        autoAnswer(peer) { _, _ in "fresh" }
        #expect(await outcome(rpc, "again") == .success("fresh"))
        #expect(peer.requestID(for: "again") == .int(2))
    }

    @Test("a second answer to an answered call, or one to an id never issued, is ignored as unknown")
    func unknownIDs() async {
        let peer = ScriptedPeer()
        autoAnswer(peer) { _, _ in "once" }
        let rpc = connection(peer)
        let log = EventLog(rpc)
        #expect(await outcome(rpc, "m") == .success("once"))
        peer.emit(#"{"id":1,"result":"twice"}"#)
        peer.emit(#"{"id":99,"error":{"code":1,"message":"stray"}}"#)
        #expect(await waitUntil { log.events.count == 2 })
        #expect(log.events.map(\.tag) == ["unknown:1", "unknown:99"])
    }

    @Test("when the process's output ends, every waiting call fails at once and the events finish")
    func processEndFailsEveryCall() async {
        let peer = ScriptedPeer()
        let timers = TestTimers()
        let rpc = connection(peer, timers: timers)
        let log = EventLog(rpc)
        let a = start(rpc, "a")
        let b = start(rpc, "b")
        let c = start(rpc, "c")
        #expect(await waitUntil { peer.written.count == 3 })
        peer.end()
        // No timer was fired: the end of the process, not a timeout, ended them.
        #expect(await settled(a) == .failure(.processEnded))
        #expect(await settled(b) == .failure(.processEnded))
        #expect(await settled(c) == .failure(.processEnded))
        #expect(await rpc.hasEnded)
        #expect(await waitUntil { log.hasFinished })
        // And a call made afterwards fails without writing anything.
        #expect(await outcome(rpc, "d") == .failure(.processEnded))
        #expect(peer.written.count == 3)
    }

    @Test("a closed input fails the call at once, and leaves nothing pending")
    func writeFailure() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer)
        peer.closeInput()
        #expect(await outcome(rpc, "m") == .failure(.writeFailed))
        #expect(await rpc.pendingCallCount == 0)
    }

    @Test("params that cannot be JSON are refused before anything is written")
    func notEncodable() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer)
        #expect(await outcome(rpc, "m", params: ["x": .double(.infinity)]) == .failure(.notEncodable))
        #expect(peer.written.isEmpty)
        #expect(await rpc.pendingCallCount == 0)
    }

    @Test("a mangled answer fails its call at once — the call is not left to its timer")
    func malformedAnswerFailsTheCall() async {
        let peer = ScriptedPeer()
        peer.onWrite { peer, value in
            guard let id = value["id"]?.intValue else { return }
            peer.emit(#"{"id":\#(id),"error":"not an object"}"#)
        }
        let timers = TestTimers()
        let rpc = connection(peer, timers: timers)
        let log = EventLog(rpc)
        #expect(await outcome(rpc, "m") == .failure(.malformedResponse(.malformedError)))
        #expect(await waitUntil { log.events.count == 1 })
        #expect(log.events == [.drift(.malformedResponse(id: .int(1), problem: .malformedError))])
    }

    @Test("a cancelled caller gets .cancelled, and the answer that follows is late")
    func cancellation() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer)
        let log = EventLog(rpc)
        let task = start(rpc, "m")
        #expect(await waitUntil { await rpc.pendingCallCount == 1 })
        task.cancel()
        #expect(await settled(task) == .failure(.cancelled))
        #expect(await rpc.pendingCallCount == 0)
        peer.emit(#"{"id":1,"result":"after"}"#)
        #expect(await waitUntil { log.events.count == 1 })
        #expect(log.events == [.ignoredResponse(id: .int(1), reason: .late(method: "m"))])
    }

    @Test("a caller already cancelled writes nothing")
    func cancelledBeforeTheCall() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await rpc.call("m", timeout: .seconds(60))
        }
        #expect(await settled(task) == .failure(.cancelled))
        #expect(peer.written.isEmpty)
    }

    @Test("close() fails every waiting call and finishes the events")
    func close() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer)
        let log = EventLog(rpc)
        let call = start(rpc, "m")
        #expect(await waitUntil { await rpc.pendingCallCount == 1 })
        await rpc.close()
        #expect(await settled(call) == .failure(.processEnded))
        #expect(await waitUntil { log.hasFinished })
        #expect(await outcome(rpc, "n") == .failure(.processEnded))
    }

    /// A request of megabytes — a `turn/start` with a screenshot — into a
    /// server that is not reading: the connection keeps reading what the
    /// server says meanwhile, and a second call goes in behind the first,
    /// never ahead of it. Written on the actor, the stalled write held the
    /// reader too.
    @Test("a stalled write does not hold the connection, and nothing overtakes it")
    func aStalledWriteDoesNotHoldTheConnection() async {
        let peer = ScriptedPeer()
        peer.stallLines { $0.utf8.count > 100_000 }
        let rpc = connection(peer)
        let log = EventLog(rpc)
        let big = start(rpc, "peer/big", params: ["text": .string(String(repeating: "x", count: 200_000))])
        #expect(await waitUntil { peer.stalledWrites == 1 })

        // Heard through the event log, never by awaiting the connection: a
        // write held on its actor would hold that await too, and the run.
        peer.emit(#"{"method":"peer/said","params":{"n":1}}"#)
        let heard = await waitUntil { log.events.count == 1 }
        if !heard { peer.releaseStall() }
        #expect(heard, "the connection stopped reading while a write stalled")

        let small = start(rpc, "peer/small")
        #expect(await waitUntil { await rpc.pendingCallCount == 2 })
        #expect(peer.written.count == 0, "a line went in past the one still stalled")

        peer.releaseStall()
        #expect(await waitUntil { peer.written.count == 2 })
        #expect(peer.writtenValues.map { $0["method"]?.stringValue } == ["peer/big", "peer/small"])
        peer.emit(#"{"id":1,"result":"big"}"#)
        peer.emit(#"{"id":2,"result":"small"}"#)
        #expect(await settled(big) == .success("big"))
        #expect(await settled(small) == .success("small"))
    }

    /// A write the writer fails after the call was handed over fails that
    /// call at once — not at its timeout, which here never fires.
    @Test("a write that fails later fails its call, not its timer")
    func aLaterWriteFailureFailsTheCall() async {
        let peer = ScriptedPeer()
        peer.stallLines { $0.utf8.count > 100_000 }
        let timers = TestTimers()
        let rpc = connection(peer, timers: timers)
        let big = start(rpc, "peer/big", params: ["text": .string(String(repeating: "x", count: 200_000))])
        #expect(await waitUntil { peer.stalledWrites == 1 })
        // The input closes under the write; the server's output stays open,
        // so nothing but the writer can fail the call.
        peer.closeInput()
        #expect(await settled(big) == .failure(.writeFailed))
        #expect(await rpc.pendingCallCount == 0)
        #expect(timers.started == 1, "the call's timer is not what failed it")
    }

    /// The real call timer sleeps as long as asked, ends early when its task
    /// is cancelled — how every answered call ends its timer — and does not
    /// sleep at all for no time.
    @Test("the call timer sleeps its duration, and a cancel ends it early")
    func theCallTimerSleeps() async {
        let clock = ContinuousClock()
        let start = clock.now
        await JSONRPCConnection.sleep(for: .milliseconds(80))
        #expect(clock.now - start >= .milliseconds(75))

        let long = Task { await JSONRPCConnection.sleep(for: .seconds(60)) }
        let cancelledAt = clock.now
        long.cancel()
        #expect(await settled(long, within: .seconds(5)) != nil, "a cancelled timer slept on")
        #expect(clock.now - cancelledAt < .seconds(5))

        for none in [Duration.zero, .seconds(-3)] {
            let began = clock.now
            await JSONRPCConnection.sleep(for: none)
            #expect(clock.now - began < .milliseconds(50))
        }
    }

    @Test("notify writes a notification, and refuses once the connection has ended")
    func notify() async throws {
        let peer = ScriptedPeer()
        let rpc = connection(peer)
        try await rpc.notify("peer/ready")
        try await rpc.notify("peer/said", params: ["n": 1])
        #expect(peer.written == [#"{"method":"peer/ready"}"# + "\n", #"{"method":"peer/said","params":{"n":1}}"# + "\n"])
        peer.end()
        #expect(await waitUntil { await rpc.hasEnded })
        await #expect(throws: JSONRPCFailure.processEnded) { try await rpc.notify("late") }
    }
}

@Suite("JSON-RPC connection: what the server sends", .timeLimit(.minutes(1)))
struct JSONRPCServerTrafficTests {
    @Test("notifications arrive in wire order, interleaved with the drift and answers around them")
    func wireOrder() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer) { _ in .result(.null) }
        let log = EventLog(rpc)
        peer.emit(#"{"method":"one"}"#)
        peer.emit("{broken")
        peer.emit(#"{"id":5,"method":"ask"}"#)
        peer.emit(#"{"method":"two","params":{"k":"v"}}"#)
        peer.emit(#"{"id":77,"result":1}"#)
        peer.emit(#"{"method":"three"}"#)
        #expect(await waitUntil { log.events.count == 6 })
        #expect(log.events.map(\.tag) == [
            "notification:one", "drift:invalid JSON", "request:ask",
            "notification:two", "unknown:77", "notification:three",
        ])
        #expect(log.events[3] == .notification(JSONRPCNotification(method: "two", params: ["k": "v"])))
    }

    /// The decoder's counts, readable without waiting on the connection, so
    /// its owner can log them the moment it learns the process has ended
    /// (`CodexEngine.failPendingRequests`).
    @Test("the lines read, and those that carried a jsonrpc member, are counted for the owner to log")
    func linesAreCounted() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer) { _ in .result(.null) }
        #expect(rpc.lineCounts.snapshot == JSONRPCLineCounts.Snapshot(read: 0, withJSONRPCMember: 0))
        #expect(rpc.processIdentifier == peer.processIdentifier)
        peer.emit(#"{"method":"one"}"#)
        peer.emit(#"{"jsonrpc":"2.0","method":"two"}"#)
        peer.emit(#"{"jsonrpc":"2.0","id":5,"method":"ask"}"#)
        peer.emit("{broken")
        #expect(await waitUntil { rpc.lineCounts.snapshot.read == 4 })
        #expect(rpc.lineCounts.snapshot == JSONRPCLineCounts.Snapshot(read: 4, withJSONRPCMember: 2))
        // A last line with no newline is counted when the output ends.
        peer.emitRaw(#"{"jsonrpc":"2.0","method":"three"}"#)
        peer.end()
        #expect(await waitUntil { await rpc.hasEnded })
        #expect(rpc.lineCounts.snapshot == JSONRPCLineCounts.Snapshot(read: 5, withJSONRPCMember: 3))
    }

    @Test("a server request is answered with the handler's answer, echoing its id exactly")
    func handlerAnswers() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer) { request in
            request.method == "peer/approve" ? .result(["decision": "cancel"]) : .error(JSONRPCErrorObject(code: -32601, message: "no"))
        }
        let log = EventLog(rpc)
        peer.emit(#"{"id":12,"method":"peer/approve","params":{"what":"x"}}"#)
        peer.emit(#"{"id":"s-1","method":"peer/approve"}"#)
        peer.emit(#"{"id":13,"method":"peer/other"}"#)
        #expect(await waitUntil { peer.answers.count == 3 })
        #expect(peer.written == [
            #"{"id":12,"result":{"decision":"cancel"}}"# + "\n",
            #"{"id":"s-1","result":{"decision":"cancel"}}"# + "\n",
            #"{"error":{"code":-32601,"message":"no"},"id":13}"# + "\n",
        ])
        #expect(await waitUntil { log.events.count == 3 })
        #expect(log.events.first == .request(
            JSONRPCRequest(id: .int(12), method: "peer/approve", params: ["what": "x"]),
            answer: .result(["decision": "cancel"]),
            delivered: true
        ))
    }

    @Test("with no handler, every server request is answered \"Method not found\"")
    func noHandler() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer, answering: nil)
        let log = EventLog(rpc)
        peer.emit(#"{"id":1,"method":"peer/ask"}"#)
        peer.emit(#"{"id":"two","method":"peer/ask","params":{}}"#)
        #expect(await waitUntil { peer.answers.count == 2 })
        #expect(peer.written == [
            #"{"error":{"code":-32601,"message":"Method not found"},"id":1}"# + "\n",
            #"{"error":{"code":-32601,"message":"Method not found"},"id":"two"}"# + "\n",
        ])
        #expect(await waitUntil { log.events.count == 2 })
        #expect(log.events.allSatisfy {
            if case let .request(_, answer, delivered) = $0 { answer == .methodNotFound && delivered } else { false }
        })
    }

    @Test("every server request is answered exactly once — a burst, both id kinds, chunked byte by byte")
    func exactlyOnce() async throws {
        let peer = ScriptedPeer()
        let calls = Counter()
        let rpc = connection(peer) { request in
            calls.increment()
            return .result(["seen": request.id.json])
        }
        var expectedIDs: [JSONValue] = []
        var burst = ""
        for index in 0 ..< 40 {
            let id: JSONValue = index.isMultiple(of: 2) ? .int(Int64(index)) : .string("r\(index)")
            expectedIDs.append(id)
            burst += #"{"id":\#(try #require(id.encoded())),"method":"peer/ask"}"# + "\n"
            burst += #"{"method":"peer/noise"}"# + "\n"
        }
        for byte in burst.utf8 {
            peer.emitRaw(String(decoding: [byte], as: UTF8.self))
        }
        #expect(await waitUntil { peer.answers.count == 40 })
        // Give a duplicate answer every chance to appear before counting.
        try await Task.sleep(for: .milliseconds(50))
        #expect(peer.answers.count == 40)
        #expect(calls.count == 40)
        #expect(peer.answers.map { $0["id"] } == expectedIDs.map { Optional($0) })
        #expect(peer.answers.allSatisfy { $0["result"]?["seen"] == $0["id"] })
        #expect(await rpc.pendingCallCount == 0)
    }

    @Test("a request read after the input closed is still answered once — the write fails, and says so")
    func answerAfterInputClosed() async {
        let peer = ScriptedPeer()
        let calls = Counter()
        let rpc = connection(peer) { _ in
            calls.increment()
            return .result(.null)
        }
        let log = EventLog(rpc)
        peer.closeInput()
        peer.emit(#"{"id":1,"method":"peer/ask"}"#)
        #expect(await waitUntil { log.events.count == 1 })
        #expect(log.events == [.request(
            JSONRPCRequest(id: .int(1), method: "peer/ask"), answer: .result(.null), delivered: false
        )])
        #expect(calls.count == 1)
        #expect(peer.written.isEmpty)
    }

    @Test("an answer the handler cannot encode becomes \"Internal error\" — still one answer")
    func unencodableAnswer() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer) { _ in .result(["x": .double(.nan)]) }
        let log = EventLog(rpc)
        peer.emit(#"{"id":3,"method":"peer/ask"}"#)
        #expect(await waitUntil { peer.answers.count == 1 })
        #expect(peer.written == [#"{"error":{"code":-32603,"message":"Internal error"},"id":3}"# + "\n"])
        #expect(await waitUntil { log.events.count == 1 })
        if case let .request(_, answer, delivered) = log.events.first {
            #expect(answer == JSONRPCAnswer.unencodable)
            #expect(delivered)
        } else {
            Issue.record("expected the request event, got \(log.events)")
        }
    }

    @Test("a server request after close() is still answered, though no event reports it")
    func answeredAfterClose() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer) { _ in .error(JSONRPCErrorObject(code: -32601, message: "refused")) }
        let log = EventLog(rpc)
        await rpc.close()
        peer.emit(#"{"id":4,"method":"peer/ask"}"#)
        #expect(await waitUntil { peer.answers.count == 1 })
        #expect(await waitUntil { log.hasFinished })
        #expect(log.events.isEmpty)
    }

    @Test("a request the connection cannot read an id from — one the schema does not allow, or one too long — is drift, unanswered")
    func invalidIDIsNotAnswered() async throws {
        let peer = ScriptedPeer()
        let calls = Counter()
        let rpc = connection(peer, maxLineBytes: 256) { _ in
            calls.increment()
            return .result(.null)
        }
        let log = EventLog(rpc)
        peer.emit(#"{"id":null,"method":"peer/ask"}"#)
        peer.emit(#"{"id":1.5,"method":"peer/ask"}"#)
        // Dropped unread (`LineFramer`): its id is never seen. The owner
        // learns of it as drift, and must take it as fatal to what it is
        // waiting on (`JSONRPCConnection.Event.drift`).
        peer.emit(#"{"id":9,"method":"peer/ask","params":""# + String(repeating: "x", count: 1000) + #""}"#)
        #expect(await waitUntil { log.events.count == 3 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(log.events.map(\.tag) == ["drift:invalid id", "drift:invalid id", "drift:oversized line"])
        #expect(calls.count == 0)
        #expect(peer.written.isEmpty)
    }

    @Test("a line that asks under an id but is no request is answered Invalid Request, once — the handler is not asked")
    func unreadableRequestIsAnsweredInvalid() async throws {
        let peer = ScriptedPeer()
        let calls = Counter()
        let rpc = connection(peer) { _ in
            calls.increment()
            return .result(.null)
        }
        let log = EventLog(rpc)
        peer.emit(#"{"id":9,"method":5}"#)
        peer.emit(#"{"id":"s","method":"peer/ask","result":null}"#)
        // Nothing to answer under: no id, or one that cannot be echoed.
        peer.emit(#"{"method":5}"#)
        peer.emit(#"{"id":null,"method":5}"#)
        #expect(await waitUntil { log.events.count == 4 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(peer.written == [
            #"{"error":{"code":-32600,"message":"Invalid Request"},"id":9}"# + "\n",
            #"{"error":{"code":-32600,"message":"Invalid Request"},"id":"s"}"# + "\n",
        ])
        #expect(log.events.map(\.tag)
            == ["drift:invalid method", "drift:ambiguous", "drift:invalid method", "drift:invalid method"])
        #expect(calls.count == 0)

        // Still answered after close(), as a readable request is.
        await rpc.close()
        peer.emit(#"{"id":10,"method":[]}"#)
        #expect(await waitUntil { peer.written.count == 3 })
        #expect(peer.written.last == #"{"error":{"code":-32600,"message":"Invalid Request"},"id":10}"# + "\n")
    }

    @Test("an over-long line is drift, and the connection carries on")
    func oversizedLine() async {
        let peer = ScriptedPeer()
        autoAnswer(peer) { _, _ in "fine" }
        let rpc = connection(peer, maxLineBytes: 256)
        let log = EventLog(rpc)
        peer.emit(#"{"method":"huge","params":""# + String(repeating: "h", count: 2000) + #""}"#)
        #expect(await waitUntil { log.events.count == 1 })
        #expect(log.events.map(\.tag) == ["drift:oversized line"])
        #expect(await outcome(rpc, "m") == .success("fine"))
    }

    @Test("a last line with no newline is read when the output ends")
    func lastLineWithoutNewline() async {
        let peer = ScriptedPeer()
        let rpc = connection(peer)
        let log = EventLog(rpc)
        peer.emitRaw(#"{"method":"bye"}"#)
        peer.end()
        #expect(await waitUntil { log.hasFinished })
        #expect(log.events.map(\.tag) == ["notification:bye"])
    }
}

@Suite("JSON-RPC connection: through a real pipe", .timeLimit(.minutes(1)))
struct JSONRPCRealPipeTests {
    /// `/bin/cat` reflects every line: the call's request comes back as a
    /// server request, which the connection answers; `cat` reflects the
    /// answer, which resolves the call. Both directions, real pipes, real
    /// framing, nothing provider-specific — and nothing that costs anything.
    @Test("a call through /bin/cat is answered by the connection's own handler")
    func throughCat() async throws {
        let folder = try RealProcess.temporaryFolder("jsonrpc-cat")
        defer { try? FileManager.default.removeItem(at: folder) }
        let process = try FoundationProcessHost().launch(SpawnSpec(
            executable: URL(fileURLWithPath: "/bin/cat"),
            arguments: [],
            environment: [:],
            workingDirectory: folder
        ))
        let rpc = JSONRPCConnection(process: process, label: "cat") { request in
            .result(["reflected": .string(request.method), "params": request.params ?? .null])
        }
        let big = String(repeating: "é", count: 100_000) // past a pipe buffer, multi-byte
        let result = await settled(start(rpc, "peer/ping", params: ["text": .string(big)], timeout: .seconds(10)), within: .seconds(10))
        #expect(result == .success(["reflected": "peer/ping", "params": ["text": .string(big)]]))

        process.closeInput()
        #expect(await waitUntil(.seconds(10)) { await rpc.hasEnded })
        #expect(await RealProcess.isGone(process.processIdentifier))
    }
}
