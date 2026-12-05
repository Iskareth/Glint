//  JSONRPCDeferredTests.swift — a server request held open for its owner's
//  answer (the ChatGPT act build plan's X0.6): answered exactly once, whoever
//  calls first; never written once the connection has ended; answered with
//  the owner's closing answer when it closes. Read mode's synchronous path is
//  pinned unchanged by `JSONRPCConnectionTests`, and once more here against
//  the deferring initialiser deciding `.now`.
//
//  Against `ScriptedPeer`; method names are placeholders, as the
//  connection's are.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

private func deferring(_ peer: ScriptedPeer,
                       _ decide: @escaping JSONRPCConnection.DeferringHandler) -> JSONRPCConnection
{
    JSONRPCConnection(process: peer, label: "test", timer: TestTimers().timer, deferringHandler: decide)
}

/// Defers `ask/later`, answers anything else now.
private let decideByMethod: JSONRPCConnection.DeferringHandler = { request in
    request.method == "ask/later" ? .later : .now(.result("now"))
}

/// The held request the log has for `id`, once it has arrived.
private func held(_ log: EventLog, id: Int64) async -> JSONRPCDeferred? {
    var found: JSONRPCDeferred?
    _ = await waitUntil {
        for event in log.events {
            if case let .deferred(request, deferred) = event, request.id == .int(id) { found = deferred }
        }
        return found != nil
    }
    return found
}

/// The lines written that answer `id`.
private func answers(_ peer: ScriptedPeer, id: Int64) -> [JSONValue] {
    peer.answers.filter { $0["id"] == .int(id) }
}

private final class Tally: @unchecked Sendable {
    private let lock = NSLock()
    private var trues = 0
    func record(_ value: Bool) { if value { lock.withLock { trues += 1 } } }
    var count: Int { lock.withLock { trues } }
}

@Suite("JSON-RPC connection: deferred answers", .timeLimit(.minutes(1)))
struct JSONRPCDeferredTests {
    @Test("a request decided later reaches events in wire order, unanswered; its one answer echoes its id")
    func heldInWireOrder() async throws {
        let peer = ScriptedPeer()
        let rpc = deferring(peer, decideByMethod)
        let log = EventLog(rpc)
        peer.emit(#"{"method":"n/one"}"#)
        peer.emit(#"{"id":7,"method":"ask/later","params":{"q":1}}"#)
        peer.emit(#"{"method":"n/two"}"#)
        peer.emit(#"{"id":8,"method":"ask/now"}"#)
        #expect(await waitUntil { log.events.count == 4 })
        #expect(log.events.map(\.tag) == ["notification:n/one", "deferred:ask/later", "notification:n/two",
                                          "request:ask/now"])
        // Only the one decided now is answered.
        #expect(peer.written == [#"{"id":8,"result":"now"}"# + "\n"])
        #expect(await rpc.waitingDeferredCount == 1)

        let deferred = try #require(await held(log, id: 7))
        #expect(deferred.request == JSONRPCRequest(id: .int(7), method: "ask/later", params: ["q": 1]))
        #expect(deferred.isWaiting)
        #expect(deferred.answer(.result(["ok": true])))
        #expect(peer.written.last == #"{"id":7,"result":{"ok":true}}"# + "\n")
        // A second answer writes nothing.
        #expect(!deferred.answer(.result(["ok": false])))
        #expect(!deferred.answer(.error(JSONRPCErrorObject(code: 1, message: "late"))))
        #expect(answers(peer, id: 7).count == 1)
        #expect(!deferred.isWaiting)
        #expect(await rpc.waitingDeferredCount == 0)
    }

    @Test("a hundred answers at once write exactly one line")
    func exactlyOnceUnderContention() async throws {
        let peer = ScriptedPeer()
        // Each write takes a moment, so an answer that is not locked has
        // every chance to be written twice.
        peer.onWrite { _, _ in usleep(2000) }
        let rpc = deferring(peer, decideByMethod)
        let log = EventLog(rpc)
        peer.emit(#"{"id":7,"method":"ask/later"}"#)
        let deferred = try #require(await held(log, id: 7))
        let tally = Tally()
        DispatchQueue.concurrentPerform(iterations: 100) { index in
            tally.record(deferred.answer(.result(.int(Int64(index)))))
        }
        #expect(tally.count == 1)
        #expect(answers(peer, id: 7).count == 1)
        #expect(peer.written.count == 1)
        _ = rpc
    }

    @Test("nothing is written once the connection has closed; a request held later is refused at once")
    func nothingAfterClose() async throws {
        let peer = ScriptedPeer()
        let rpc = deferring(peer, decideByMethod)
        let log = EventLog(rpc)
        peer.emit(#"{"id":7,"method":"ask/later"}"#)
        let deferred = try #require(await held(log, id: 7))
        await rpc.close()
        // The input is still open: only the connection stops the write.
        #expect(!deferred.answer(.result("too late")))
        #expect(!deferred.isWaiting)
        #expect(peer.written.isEmpty)
        #expect(await rpc.waitingDeferredCount == 0)
        // One read after the close that would be held is answered at once:
        // nobody is left to answer it later.
        peer.emit(#"{"id":9,"method":"ask/later"}"#)
        #expect(await waitUntil { answers(peer, id: 9).count == 1 })
        #expect(peer.written == [#"{"error":{"code":-32603,"message":"Closed"},"id":9}"# + "\n"])
        // Only the first was ever handed out to be answered later.
        #expect(log.events.map(\.tag) == ["deferred:ask/later"])
    }

    @Test("closing with a closing answer answers each held request once, and none already answered")
    func closingAnswerOnShutdown() async throws {
        let peer = ScriptedPeer()
        let rpc = deferring(peer, decideByMethod)
        let log = EventLog(rpc)
        peer.emit(#"{"id":7,"method":"ask/later"}"#)
        peer.emit(#"{"id":8,"method":"ask/later"}"#)
        let first = try #require(await held(log, id: 7))
        let second = try #require(await held(log, id: 8))
        #expect(first.answer(.result("allowed")))
        await rpc.close(answeringDeferredWith: { request in .result(["cancelled": .string(request.method)]) })
        #expect(answers(peer, id: 7) == [["id": 7, "result": "allowed"]])
        #expect(answers(peer, id: 8) == [["id": 8, "result": ["cancelled": "ask/later"]]])
        #expect(peer.answers.count == 2)
        // The owner's own answer after the close writes nothing.
        #expect(!second.answer(.result("allowed")))
        #expect(answers(peer, id: 8).count == 1)
        // One read after is answered with the closing answer at once.
        peer.emit(#"{"id":9,"method":"ask/later"}"#)
        #expect(await waitUntil { answers(peer, id: 9).count == 1 })
        #expect(answers(peer, id: 9) == [["id": 9, "result": ["cancelled": "ask/later"]]])
    }

    @Test("the process's output ending closes a held request: it no longer waits, and is never written")
    func outputEndClosesHeld() async throws {
        let peer = ScriptedPeer()
        let rpc = deferring(peer, decideByMethod)
        let log = EventLog(rpc)
        peer.emit(#"{"id":7,"method":"ask/later"}"#)
        let deferred = try #require(await held(log, id: 7))
        peer.end()
        #expect(await waitUntil { await rpc.hasEnded })
        #expect(!deferred.isWaiting)
        #expect(!deferred.answer(.result("late")))
        #expect(peer.written.isEmpty)
    }

    @Test("an answer the held request cannot encode becomes \"Internal error\" — still one answer")
    func unencodableHeldAnswer() async throws {
        let peer = ScriptedPeer()
        let rpc = deferring(peer, decideByMethod)
        let log = EventLog(rpc)
        peer.emit(#"{"id":7,"method":"ask/later"}"#)
        let deferred = try #require(await held(log, id: 7))
        #expect(deferred.answer(.result(["x": .double(.nan)])))
        #expect(peer.written == [#"{"error":{"code":-32603,"message":"Internal error"},"id":7}"# + "\n"])
        #expect(!deferred.answer(.result("again")))
        _ = rpc
    }

    @Test("an answer into a closed input is not delivered, and the request is answered all the same")
    func answerIntoClosedInput() async throws {
        let peer = ScriptedPeer()
        let rpc = deferring(peer, decideByMethod)
        let log = EventLog(rpc)
        peer.emit(#"{"id":7,"method":"ask/later"}"#)
        let deferred = try #require(await held(log, id: 7))
        peer.closeInput()
        #expect(!deferred.answer(.result("allowed")))
        #expect(!deferred.isWaiting)
        #expect(peer.written.isEmpty)
        _ = rpc
    }

    @Test("decided now, the deferring connection answers as the read connection does, byte for byte")
    func nowIsReadModes() async {
        let lines = [
            #"{"method":"n/one"}"#, #"{"id":3,"method":"peer/ask","params":{"a":1}}"#,
            #"{"id":"r4","method":"peer/other"}"#, #"{"id":5,"method":"peer/nan"}"#,
        ]
        let answer: @Sendable (JSONRPCRequest) -> JSONRPCAnswer = { request in
            switch request.method {
            case "peer/ask": .result(["seen": .string(request.method)])
            case "peer/nan": .result(["x": .double(.nan)])
            default: .error(JSONRPCErrorObject(code: -32601, message: "refused"))
            }
        }
        let readPeer = ScriptedPeer()
        let read = JSONRPCConnection(process: readPeer, label: "test", timer: TestTimers().timer, answering: answer)
        let readLog = EventLog(read)
        let actPeer = ScriptedPeer()
        let act = deferring(actPeer) { .now(answer($0)) }
        let actLog = EventLog(act)
        for line in lines {
            readPeer.emit(line)
            actPeer.emit(line)
        }
        #expect(await waitUntil { readLog.events.count == 4 && actLog.events.count == 4 })
        #expect(actPeer.written == readPeer.written)
        #expect(actPeer.written.count == 3)
        #expect(actLog.events == readLog.events)
        #expect(await act.waitingDeferredCount == 0)
    }
}
