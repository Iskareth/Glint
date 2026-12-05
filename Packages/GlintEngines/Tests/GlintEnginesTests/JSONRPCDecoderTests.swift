//  JSONRPCDecoderTests.swift — lines in, envelopes out, and the lines Glint
//  writes.
//
//  The envelopes are the four in the codex 0.155.1 schema
//  (`Tools/fixtures/codex-schema/0.155.1/JSONRPCMessage.json`). The method
//  names below are placeholders, not Codex's: the decoder is generic, and a
//  test that used Codex's names would suggest it knew them.

import Foundation
import Testing
@testable import GlintEngines

private func decodeAll(_ text: String, chunkedBy size: Int? = nil, maxLineBytes: Int = 1 << 20)
    -> [JSONRPCMessage]
{
    var decoder = JSONRPCDecoder(maxLineBytes: maxLineBytes)
    var messages: [JSONRPCMessage] = []
    var data = Data(text.utf8)
    if let size {
        while !data.isEmpty {
            let take = min(size, data.count)
            messages += decoder.feed(data.prefix(take))
            data = data.dropFirst(take)
        }
    } else {
        messages += decoder.feed(data)
    }
    return messages + decoder.finish()
}

private func decode(_ line: String) -> JSONRPCMessage {
    JSONRPCDecoder.message(fromLine: Data(line.utf8))
}

@Suite("JSON-RPC: classification")
struct JSONRPCClassificationTests {
    @Test("id and method: a request, with its id kept as the JSON type it came with")
    func requestsKeepTheirIdKind() {
        #expect(decode(#"{"id":7,"method":"peer/ask","params":{"x":1}}"#)
            == .request(JSONRPCRequest(id: .int(7), method: "peer/ask", params: ["x": 1])))
        #expect(decode(#"{"id":"7","method":"peer/ask"}"#)
            == .request(JSONRPCRequest(id: .string("7"), method: "peer/ask", params: nil)))
        #expect(JSONRPCID.int(7) != JSONRPCID.string("7"))
        #expect(decode(#"{"id":-1,"method":"m"}"#) == .request(JSONRPCRequest(id: .int(-1), method: "m")))
        #expect(decode(#"{"id":"","method":"m"}"#) == .request(JSONRPCRequest(id: .string(""), method: "m")))
    }

    @Test("method alone: a notification; params absent is nil, params null is .null")
    func notifications() {
        #expect(decode(#"{"method":"peer/said"}"#) == .notification(JSONRPCNotification(method: "peer/said")))
        #expect(decode(#"{"method":"peer/said","params":null}"#)
            == .notification(JSONRPCNotification(method: "peer/said", params: .null)))
        #expect(decode(#"{"method":"peer/said","params":[1,2]}"#)
            == .notification(JSONRPCNotification(method: "peer/said", params: [1, 2])))
    }

    @Test("id and result: a response — and a null result is a result")
    func responses() {
        #expect(decode(#"{"id":3,"result":{"ok":true}}"#) == .response(id: .int(3), result: ["ok": true]))
        #expect(decode(#"{"id":3,"result":null}"#) == .response(id: .int(3), result: .null))
        #expect(decode(#"{"id":"abc","result":[]}"#) == .response(id: .string("abc"), result: []))
    }

    @Test("id and error: an error response, data optional")
    func errorResponses() {
        #expect(decode(#"{"id":4,"error":{"code":-32601,"message":"Method not found"}}"#)
            == .errorResponse(id: .int(4), error: JSONRPCErrorObject(code: -32601, message: "Method not found")))
        #expect(decode(#"{"id":4,"error":{"code":1,"message":"m","data":{"why":"x"}}}"#)
            == .errorResponse(id: .int(4), error: JSONRPCErrorObject(code: 1, message: "m", data: ["why": "x"])))
    }

    @Test("a jsonrpc member is neither required nor read — present, absent, or odd")
    func versionMemberIsTolerated() {
        let expected = JSONRPCMessage.response(id: .int(1), result: "r")
        #expect(decode(#"{"id":1,"result":"r"}"#) == expected)
        #expect(decode(#"{"jsonrpc":"2.0","id":1,"result":"r"}"#) == expected)
        #expect(decode(#"{"jsonrpc":"1.0","id":1,"result":"r"}"#) == expected)
    }

    /// Not read, but counted: whether a member the probe never saw starts
    /// to appear during a turn or a sign-in is ENGINES §4.9 item 8, settled
    /// from the per-process count the engine logs (OWNER-CHECKS item 37).
    /// Only a top-level member counts; a line that is not an object has none.
    @Test("every line read is counted, and the ones that carry a jsonrpc member")
    func versionMembersAreCounted() {
        var decoder = JSONRPCDecoder()
        let lines = [
            #"{"id":1,"result":"r"}"#,
            #"{"jsonrpc":"2.0","id":2,"result":"r"}"#,
            #"{"jsonrpc":"2.0","method":"peer/said"}"#,
            #"{"method":"peer/said","params":{"jsonrpc":"2.0"}}"#,
            #"not json, "jsonrpc":"2.0""#,
            #"[{"jsonrpc":"2.0","method":"peer/said"}]"#,
            #"{"jsonrpc":null,"id":3,"result":1}"#,
        ]
        _ = decoder.feed(lines.joined(separator: "\n") + "\n")
        #expect(decoder.linesRead == 7)
        #expect(decoder.linesWithJSONRPCMember == 3)
        // A last line with no newline counts when the output ends.
        _ = decoder.feed(#"{"jsonrpc":"2.0","method":"peer/said"}"#)
        #expect(decoder.linesRead == 7)
        _ = decoder.finish()
        #expect(decoder.linesRead == 8)
        #expect(decoder.linesWithJSONRPCMember == 4)
    }

    @Test("a trace member on a request is ignored")
    func traceIsIgnored() {
        #expect(decode(#"{"id":1,"method":"m","trace":{"traceparent":"00-ab-cd-01"}}"#)
            == .request(JSONRPCRequest(id: .int(1), method: "m")))
    }

    @Test("an id that is not a string or an int64 is drift — null, 1.0, 1.5, true, an object")
    func invalidIDs() {
        for id in ["null", "1.0", "1.5", "true", "{}", "[1]", "9223372036854775808"] {
            #expect(decode(#"{"id":\#(id),"result":1}"#).drift?.kind == "invalid id", "id \(id)")
            #expect(decode(#"{"id":\#(id),"method":"m"}"#).drift?.kind == "invalid id", "id \(id)")
        }
    }

    @Test("a method that is not a non-empty string is drift")
    func invalidMethods() {
        for method in ["1", "null", "\"\"", "[\"m\"]"] {
            #expect(decode(#"{"method":\#(method)}"#).drift?.kind == "invalid method", "method \(method)")
        }
    }

    @Test("a line that both asks and answers is drift, never one of the two")
    func ambiguous() {
        #expect(decode(#"{"id":1,"method":"m","result":1}"#).drift?.kind == "ambiguous")
        #expect(decode(#"{"method":"m","error":{"code":1,"message":"x"}}"#).drift?.kind == "ambiguous")
    }

    @Test("a line that asks under an id it cannot be read with keeps that id, as the type it came with")
    func unreadableRequestsKeepTheirID() {
        #expect(decode(#"{"id":9,"method":5}"#).drift?.unreadableRequestID == .int(9))
        #expect(decode(#"{"id":"9","method":""}"#).drift?.unreadableRequestID == .string("9"))
        #expect(decode(#"{"id":9,"method":"m","result":null}"#).drift?.unreadableRequestID == .int(9))
        #expect(decode(#"{"id":"s","method":"m","error":{"code":1,"message":"x"}}"#).drift?.unreadableRequestID
            == .string("s"))
        // No id, or one that cannot be echoed: nothing to answer under.
        for line in [#"{"method":5}"#, #"{"id":null,"method":5}"#, #"{"id":1.5,"method":"m","result":1}"#,
                     #"{"method":"m","result":1}"#]
        {
            let message = decode(line)
            #expect(message.drift != nil && message.drift?.unreadableRequestID == nil, "\(line)")
        }
        // Drift that never asked anything names no request.
        for line in [#"{"id":null,"method":"m"}"#, #"{"id":2}"#, #"{"id":2,"result":1,"error":{"code":1,"message":"x"}}"#,
                     "{}", "1", "[]", "{nope"]
        {
            let message = decode(line)
            #expect(message.drift != nil && message.drift?.unreadableRequestID == nil, "\(line)")
        }
    }

    @Test("an answer that is not a result or a well-formed error names the call it answers")
    func malformedResponses() {
        #expect(decode(#"{"id":2,"result":1,"error":{"code":1,"message":"x"}}"#)
            == .drift(.malformedResponse(id: .int(2), problem: .resultAndError)))
        #expect(decode(#"{"id":2}"#) == .drift(.malformedResponse(id: .int(2), problem: .noResultOrError)))
        for error in [#""boom""#, #"{"message":"x"}"#, #"{"code":1}"#, #"{"code":1.0,"message":"x"}"#,
                      #"{"code":"1","message":"x"}"#, #"{"code":1,"message":2}"#, "null"]
        {
            let message = decode(#"{"id":2,"error":\#(error)}"#)
            #expect(message == .drift(.malformedResponse(id: .int(2), problem: .malformedError)), "error \(error)")
            #expect(message.drift?.answeredID == .int(2))
        }
    }

    @Test("neither method nor id: unclassifiable")
    func unclassifiable() {
        #expect(decode("{}").drift?.kind == "unclassifiable")
        #expect(decode(#"{"result":1}"#).drift?.kind == "unclassifiable")
        #expect(decode(#"{"params":{}}"#).drift?.kind == "unclassifiable")
    }

    @Test("not JSON, not an object, or a batch: drift, and the stream goes on")
    func lineLevelDrift() {
        let messages = decodeAll("""
        {not json
        "a string"
        42
        [{"id":1,"result":1},{"id":2,"result":2}]
        []
        {"method":"still/here"}

        """)
        #expect(messages.map(\.tag) == [
            "drift:invalid JSON", "drift:not an object", "drift:not an object",
            "drift:batch", "drift:batch", "notification:still/here",
        ])
        #expect(messages[3] == .drift(.batch(count: 2)))
        #expect(messages[4] == .drift(.batch(count: 0)))
    }
}

@Suite("JSON-RPC: framing")
struct JSONRPCFramingTests {
    static let stream = """
    {"method":"a","params":{"text":"one"}}
    {"id":1,"result":{"long":"\(String(repeating: "z", count: 3000))"}}
    {"id":"s","method":"b"}
    {"id":2,"error":{"code":-1,"message":"no"}}

    """

    @Test("chunking never changes what comes out — down to one byte at a time")
    func chunking() {
        let whole = decodeAll(Self.stream)
        #expect(whole.map(\.tag) == ["notification:a", "response:1", "request:b", "error:2"])
        for size in [1, 2, 7, 64, 1000, 4096] {
            #expect(decodeAll(Self.stream, chunkedBy: size) == whole, "chunk size \(size)")
        }
    }

    @Test("CRLF line ends and blank lines are tolerated")
    func crlf() {
        let messages = decodeAll("\r\n{\"method\":\"a\"}\r\n\r\n  \n{\"id\":1,\"result\":0}\r\n")
        #expect(messages.map(\.tag) == ["notification:a", "response:1"])
    }

    @Test("a line past the cap is drift, its tail discarded, and the next line parses")
    func oversized() {
        let long = #"{"method":"big","params":""# + String(repeating: "x", count: 5000) + #""}"#
        let text = long + "\n" + #"{"method":"after"}"# + "\n"
        for size in [nil, 1, 100] as [Int?] {
            let messages = decodeAll(text, chunkedBy: size, maxLineBytes: 1024)
            #expect(messages.map(\.tag) == ["drift:oversized line", "notification:after"], "chunk size \(String(describing: size))")
        }
    }

    @Test("finish() flushes a last line with no newline; a partial one is invalid JSON")
    func finish() {
        #expect(decodeAll(#"{"id":9,"result":true}"#).map(\.tag) == ["response:9"])
        #expect(decodeAll(#"{"id":9,"res"#).map(\.tag) == ["drift:invalid JSON"])
    }
}

@Suite("JSON-RPC: outbound lines")
struct JSONRPCOutboundTests {
    @Test("the version member is omitted, as the 0.155.1 schema and the no-usage probe have none — pinned")
    func versionMemberIsPinned() throws {
        #expect(JSONRPCOutbound.includesVersionMember == false)
        let line = try #require(JSONRPCOutbound.request(id: .int(1), method: "m"))
        #expect(!line.contains("jsonrpc"))
    }

    @Test("a request is one sorted line, params omitted when nil and kept when null")
    func requests() {
        #expect(JSONRPCOutbound.request(id: .int(1), method: "peer/do", params: ["b": 2, "a": "x/y"])
            == #"{"id":1,"method":"peer/do","params":{"a":"x/y","b":2}}"# + "\n")
        #expect(JSONRPCOutbound.request(id: .int(2), method: "peer/do") == #"{"id":2,"method":"peer/do"}"# + "\n")
        #expect(JSONRPCOutbound.request(id: .int(3), method: "peer/do", params: .null)
            == #"{"id":3,"method":"peer/do","params":null}"# + "\n")
    }

    @Test("a notification has no id")
    func notifications() {
        #expect(JSONRPCOutbound.notification(method: "peer/ready") == #"{"method":"peer/ready"}"# + "\n")
    }

    @Test("an answer echoes the id with its own JSON type")
    func answersEchoTheID() {
        #expect(JSONRPCOutbound.response(id: .string("7"), result: ["ok": true])
            == #"{"id":"7","result":{"ok":true}}"# + "\n")
        #expect(JSONRPCOutbound.response(id: .int(7), result: .null) == #"{"id":7,"result":null}"# + "\n")
        #expect(JSONRPCOutbound.errorResponse(id: .int(8), error: JSONRPCErrorObject(code: -32601, message: "Method not found"))
            == #"{"error":{"code":-32601,"message":"Method not found"},"id":8}"# + "\n")
        #expect(JSONRPCOutbound.errorResponse(id: .string("e"), error: JSONRPCErrorObject(code: 1, message: "m", data: [1]))
            == #"{"error":{"code":1,"data":[1],"message":"m"},"id":"e"}"# + "\n")
    }

    @Test("a NaN in the params is refused, never sent half-encoded")
    func nonFiniteIsRefused() {
        #expect(JSONRPCOutbound.request(id: .int(1), method: "m", params: ["x": .double(.nan)]) == nil)
        #expect(JSONRPCOutbound.response(id: .int(1), result: .double(.infinity)) == nil)
    }

    @Test("every line is exactly one line, whatever the strings carry")
    func oneLine() throws {
        let line = try #require(JSONRPCOutbound.request(
            id: .int(1), method: "m", params: ["text": "a\nb\r\nc\u{2028}d\u{0}"]
        ))
        #expect(line.hasSuffix("\n"))
        #expect(line.utf8.filter { $0 == 0x0A }.count == 1)
    }

    @Test("what Glint writes, its own decoder reads back as the same envelope")
    func roundTrip() throws {
        let request = try #require(JSONRPCOutbound.request(id: .string("q"), method: "m", params: ["k": [1, 2.5]]))
        #expect(decode(request) == .request(JSONRPCRequest(id: .string("q"), method: "m", params: ["k": [1, 2.5]])))
        let notification = try #require(JSONRPCOutbound.notification(method: "n", params: .null))
        #expect(decode(notification) == .notification(JSONRPCNotification(method: "n", params: .null)))
        let response = try #require(JSONRPCOutbound.response(id: .int(5), result: "done"))
        #expect(decode(response) == .response(id: .int(5), result: "done"))
        let error = JSONRPCErrorObject(code: -32603, message: "Internal error", data: ["d": nil])
        let errorLine = try #require(JSONRPCOutbound.errorResponse(id: .int(6), error: error))
        #expect(decode(errorLine) == .errorResponse(id: .int(6), error: error))
    }
}

extension JSONRPCMessage {
    var drift: JSONRPCDrift? {
        if case let .drift(drift) = self { drift } else { nil }
    }

    /// A one-word name, for asserting a sequence.
    var tag: String {
        switch self {
        case let .request(request): "request:\(request.method)"
        case let .notification(notification): "notification:\(notification.method)"
        case let .response(id, _): "response:\(id)"
        case let .errorResponse(id, _): "error:\(id)"
        case let .drift(drift): "drift:\(drift.kind)"
        }
    }
}
