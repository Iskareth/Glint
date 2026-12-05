//  StreamJSONTests.swift — the parser against real lines, and against inputs
//  no CLI would ever produce.
//
//  The fixtures are scrubbed lines from the live M0 capture (see
//  `WireFixtures.swift`). The point of every assertion below is the *shape* of
//  the stream, which the scrub did not touch.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

// MARK: - A real turn

@Suite("stream-json: a recorded turn")
struct RecordedTurnTests {
    @Test("the rewrite turn parses into the recorded event sequence")
    func rewriteTurnSequence() {
        let messages = parseAll(WireFixtures.rewriteTurn)

        #expect(messages.tags == [
            "init",
            "system:status",
            "message_start",
            "block:text", // content_block_start, judged by read mode (CR-16)
            "delta", "delta", "delta", "delta", "delta", "delta",
            "delta", "delta", "delta", "delta", "delta",
            "assistant",
            "stream:ignored", // content_block_stop
            "stream:ignored", // message_delta
            "message_stop",
            "rate_limit",
            "system:post_turn_summary",
            "result",
        ])
        #expect(messages.drifts.isEmpty)
    }

    @Test("the deltas reassemble the answer, and nothing else is user-visible text")
    func deltasReassemble() {
        let messages = parseAll(WireFixtures.rewriteTurn)
        #expect(messages.deltaText == WireFixtures.rewriteAnswer)

        // The same text appears in the `assistant` message and in `result`;
        // neither is a delta, so neither is double-counted by a consumer that
        // appends `.textDelta` only.
        #expect(messages.filter { $0.tag == "delta" }.count == 11)
    }

    @Test("init decodes the fields the invariants are asserted on")
    func initFields() throws {
        let event = try #require(parseAll(WireFixtures.rewriteTurn).inits.first)

        #expect(event.tools.isEmpty)
        #expect(event.mcpServers.isEmpty)
        #expect(event.plugins.isEmpty)
        #expect(event.invariantFailure(for: .readOnly) == nil)
        #expect(event.cliVersion == "2.1.278")
        #expect(event.apiKeySource == "none")
        #expect(event.model == "claude-sonnet-5")
        // Feature detection, never a version comparison (G11).
        #expect(event.advertises(ControlRequest.receiptCapability))
        #expect(event.capabilities.count == 3)
    }

    @Test("the result carries per-turn usage, not the cumulative modelUsage")
    func resultUsage() throws {
        let result = try #require(parseAll(WireFixtures.rewriteTurn).results.first)

        #expect(result.subtype == "success")
        #expect(result.isError == false)
        #expect(result.text == WireFixtures.rewriteAnswer)
        #expect(result.usage == Usage(inputTokens: 2, outputTokens: 47, cacheReadTokens: 0))
        #expect(result.isLocalCommand == false)
        #expect(result.numTurns == 1)
        #expect(result.terminalReason == "completed")
    }

    @Test("rate_limit_event is where a reset time comes from")
    func rateLimitEvent() throws {
        let messages = parseAll(WireFixtures.rewriteTurn)
        let event = try #require(messages.compactMap { message -> RateLimitEvent? in
            if case let .rateLimit(event) = message { event } else { nil }
        }.first)

        #expect(event.status == "allowed")
        #expect(event.rateLimitType == "five_hour")
        #expect(event.resetsAt == Date(timeIntervalSince1970: 1_789_862_400))
        #expect(event.fiveHour?.utilization == 0.09)
        #expect(event.sevenDay?.resetsAt == Date(timeIntervalSince1970: 1_790_226_000))
    }
}

// MARK: - The interrupt

@Suite("stream-json: an interrupted turn")
struct InterruptedTurnTests {
    @Test("the turn ends with a result that has no `result` field")
    func resultFieldIsAbsent() throws {
        let messages = parseAll(WireFixtures.interruptTurn)
        let result = try #require(messages.results.first)

        // This is the measured shape (ENGINES §4a L6 / M13). A parser that
        // modelled `result` as required would throw here, and the engine would
        // report a protocol error on an ordinary Esc.
        #expect(result.text == nil)
        #expect(result.isError)
        #expect(result.subtype == "error_during_execution")
        #expect(result.isInterruptedTurn)
        #expect(result.terminalReason == "aborted_streaming")
        #expect(messages.drifts.isEmpty)
    }

    @Test("the control receipt is routed on response.subtype")
    func controlReceipt() throws {
        let messages = parseAll(WireFixtures.interruptTurn)
        let response = try #require(messages.compactMap { message -> ControlResponse? in
            if case let .controlResponse(response) = message { response } else { nil }
        }.first)

        #expect(response == .success(requestID: "glint-fixture-1", stillQueued: []))
    }

    @Test("the echoed user line is read as one with no tool result, not drift")
    func userEchoCarriesNoToolResult() {
        // M8 reads `user` lines for the act session's `tool_result`; the
        // interrupt's own note is one without any.
        let messages = parseAll(WireFixtures.interruptTurn)
        #expect(messages.tags.contains("user"))
        #expect(!messages.tags.contains("user:tool_result"))
        #expect(messages.drifts.isEmpty)
    }
}

// MARK: - CLI-local messages

@Suite("stream-json: messages the model never saw")
struct LocalCommandTests {
    @Test("/clear is a conversation_reset plus a local_command result")
    func clearResponse() throws {
        let messages = parseAll(WireFixtures.clearResponse)
        #expect(messages.tags == ["conversation_reset", "result"])

        let result = try #require(messages.results.first)
        // The triple that proves no model turn happened — never the cost
        // field, which carries the conversation's running total
        // (ENGINES §5.1).
        #expect(result.localCommand == "clear")
        #expect(result.numTurns == 0)
        #expect(result.durationAPIMilliseconds == 0)
        #expect(result.isLocalCommand)
    }

    @Test("a synthetic assistant message is marked as such")
    func syntheticAssistant() {
        let messages = parseAll(WireFixtures.slashModelProbe)
        #expect(messages.tags == ["assistant:synthetic", "result"])
    }
}

// MARK: - Framing

@Suite("stream-json: framing")
struct FramingTests {
    @Test("a line split across many reads produces exactly one message")
    func partialLines() {
        let oneByteAtATime = parseAll(WireFixtures.rewriteTurn, chunkedBy: 1)
        let allAtOnce = parseAll(WireFixtures.rewriteTurn)
        #expect(oneByteAtATime.tags == allAtOnce.tags)
        #expect(oneByteAtATime.deltaText == WireFixtures.rewriteAnswer)
    }

    @Test("odd chunk sizes do not change the result")
    func arbitraryChunking() {
        for size in [3, 7, 64, 997] {
            #expect(parseAll(WireFixtures.rewriteTurn, chunkedBy: size).tags
                == parseAll(WireFixtures.rewriteTurn).tags)
        }
    }

    @Test("a half-written line yields nothing until its newline arrives")
    func noMessageBeforeNewline() throws {
        var parser = StreamJSONParser()
        let line = try #require(WireFixtures.clearResponse.first)
        let half = String(line.prefix(line.count / 2))

        #expect(parser.feed(half).isEmpty)
        #expect(parser.bufferedByteCount > 0)
        #expect(parser.feed(String(line.dropFirst(half.count)) + "\n").tags == ["conversation_reset"])
        #expect(parser.bufferedByteCount == 0)
    }

    @Test("finish() flushes a last line that has no trailing newline")
    func finishFlushes() throws {
        var parser = StreamJSONParser()
        let line = try #require(WireFixtures.clearResponse.first)
        #expect(parser.feed(line).isEmpty)
        #expect(parser.finish().tags == ["conversation_reset"])
        #expect(parser.finish().isEmpty)
    }

    @Test("blank lines and CRLF are tolerated")
    func blankLinesAndCRLF() throws {
        var parser = StreamJSONParser()
        let line = try #require(WireFixtures.clearResponse.first)
        let messages = parser.feed("\n\n" + line + "\r\n   \n")
        #expect(messages.tags == ["conversation_reset"])
    }

    @Test("a 1 MB line parses")
    func oneMegabyteLine() throws {
        let payload = String(repeating: "x", count: 1_000_000)
        let line = #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"# + "\"\(payload)\"" + #"}}}"#

        var parser = StreamJSONParser()
        let messages = parser.feed(line + "\n")
        #expect(messages.tags == ["delta"])
        #expect(messages.deltaText.count == 1_000_000)
    }

    @Test("a line past the cap is dropped, and the stream recovers on the next one")
    func oversizedLineIsDropped() throws {
        var parser = StreamJSONParser(limits: .init(maxLineBytes: 4096))
        let runaway = String(repeating: "x", count: 20_000)
        let good = try #require(WireFixtures.clearResponse.first)

        var messages = parser.feed(runaway)
        #expect(messages.drifts.map(\.tag) == ["oversized_line"])
        // The tail of the dropped line is discarded, not parsed as a fragment.
        messages = parser.feed(runaway + "\n" + good + "\n")
        #expect(messages.tags == ["conversation_reset"])
    }
}

// MARK: - Degrading

@Suite("stream-json: broken input degrades, never throws")
struct DegradationTests {
    @Test("invalid JSON becomes drift, not a lost stream")
    func invalidJSON() {
        var parser = StreamJSONParser()
        let messages = parser.feed("{not json at all\n[1,2,3]\n\"a string\"\n{\"no\":\"type\"}\n{\"type\":\"\"}\n")
        // A bare JSON string is a *fragment*, which the top level of this
        // protocol never carries — JSONSerialization rejects it outright, so
        // it lands in `invalid_json` rather than `not_an_object`.
        #expect(messages.drifts.map(\.tag) == [
            "invalid_json", "not_an_object", "invalid_json", "missing_type", "missing_type",
        ])
    }

    @Test("good lines around a broken one still parse")
    func brokenLineIsIsolated() throws {
        let good = try #require(WireFixtures.clearResponse.first)
        var parser = StreamJSONParser()
        let messages = parser.feed(good + "\n{oops\n" + good + "\n")
        #expect(messages.tags == ["conversation_reset", "drift:invalid_json", "conversation_reset"])
    }

    @Test("an unknown top-level type is ignored, because the set grows over time")
    func unknownTypeIsIgnored() {
        var parser = StreamJSONParser()
        let messages = parser.feed(
            #"{"type":"tombstone","uuid":"x"}"# + "\n" + #"{"type":"api_metrics","subtype":"flush"}"# + "\n"
        )
        #expect(messages.tags == ["ignored:tombstone", "ignored:api_metrics"])
        #expect(messages.drifts.isEmpty)
    }

    @Test("an unknown system subtype is ignored, not drift")
    func unknownSystemSubtype() {
        var parser = StreamJSONParser()
        #expect(parser.feed(#"{"type":"system","subtype":"weather_report"}"# + "\n").tags
            == ["system:weather_report"])
    }

    @Test("an unknown stream_event or delta type is never treated as text")
    func unknownStreamEvent() {
        var parser = StreamJSONParser()
        let messages = parser.feed(
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"signature_delta","signature":"x"}}}"#
                + "\n"
                + #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"hmm"}}}"#
                + "\n"
                + #"{"type":"stream_event","event":{"type":"brand_new_event"}}"# + "\n"
        )
        #expect(messages.tags == ["stream:ignored", "thinking", "stream:ignored"])
        // A thinking delta is not user-visible output.
        #expect(messages.deltaText.isEmpty)
    }

    @Test("an init missing one of the three required arrays is drift, never an empty default")
    func initMissingRequiredArray() {
        // A fail-open here would pass the G1 assertion on a CLI version that
        // simply stopped emitting the key (ENGINES §3.4).
        for missing in ["tools", "mcp_servers", "plugins"] {
            var object: [String: Any] = [
                "type": "system", "subtype": "init",
                "tools": [], "mcp_servers": [], "plugins": [],
            ]
            object.removeValue(forKey: missing)
            let data = try? JSONSerialization.data(withJSONObject: object)
            var parser = StreamJSONParser()
            let messages = parser.feed((data.flatMap { String(data: $0, encoding: .utf8) } ?? "") + "\n")
            #expect(messages.drifts.map(\.tag) == ["undecodable_init"], "missing \(missing) must not decode")
        }
    }

    @Test("an init with a non-empty tools array fails the profile's declared set")
    func initWithToolsFailsG1() throws {
        var parser = StreamJSONParser()
        let messages = parser.feed(
            #"{"type":"system","subtype":"init","tools":["Bash"],"mcp_servers":[],"plugins":[]}"# + "\n"
        )
        let event = try #require(messages.inits.first)
        let failure = try #require(event.invariantFailure(for: .readOnly))
        #expect(failure.contains("tools"))
    }

    @Test("capabilities may be absent; the other three may not")
    func capabilitiesAreOptional() throws {
        var parser = StreamJSONParser()
        let messages = parser.feed(
            #"{"type":"system","subtype":"init","tools":[],"mcp_servers":[],"plugins":[]}"# + "\n"
        )
        let event = try #require(messages.inits.first)
        #expect(event.capabilities.isEmpty)
        #expect(event.advertises(ControlRequest.receiptCapability) == false)
        #expect(event.invariantFailure(for: .readOnly) == nil)
    }
}

// MARK: - The control router

@Suite("stream-json: the control router")
struct ControlRouterTests {
    @Test("an unknown response subtype is drift, in the response direction")
    func unknownResponseSubtype() {
        var parser = StreamJSONParser()
        let messages = parser.feed(
            #"{"type":"control_response","response":{"subtype":"cancelled","request_id":"r1"}}"# + "\n"
        )
        #expect(messages.drifts == [.unknownControlSubtype(direction: .response, subtype: "cancelled")])
    }

    @Test("a control error response is carried, not dropped")
    func errorResponse() {
        var parser = StreamJSONParser()
        let messages = parser.feed(
            #"{"type":"control_response","response":{"subtype":"error","request_id":"r1","error":"no such turn"}}"#
                + "\n"
        )
        #expect(messages == [.controlResponse(.failure(requestID: "r1", message: "no such turn"))])
    }

    /// A shape Glint cannot read is Claude Code having changed (the owner,
    /// 2026-11-17); a request the CLI makes of Glint is refused as a safety
    /// failure, whatever its subtype (`ReadModeStop`).
    @Test("drift reaches the UI as Claude Code changed, a request as a refusal, with a diagnostic message")
    func driftMapsToOneKind() {
        let drifts: [ProtocolDrift] = [
            .invalidJSON(bytes: 12),
            .notAnObject(bytes: 12),
            .missingType(bytes: 12),
            .oversizedLine(bytes: 9_000_000),
            .undecodableInit(reason: "tools missing"),
            .undecodableResult(reason: "not an object"),
            .unknownControlSubtype(direction: .response, subtype: "elsewhere"),
        ]
        for drift in drifts {
            #expect(drift.engineError.kind == .cliChanged, "\(drift)")
            #expect(!drift.engineError.message.isEmpty)
            // Diagnostics carry shapes and byte counts, never content.
            #expect(drift.engineError.resetAt == nil)
        }
        let request = ProtocolDrift.unknownControlSubtype(direction: .request, subtype: "hook_callback")
        #expect(request.engineError.kind == .invariantFailed)
    }

    @Test("inbound, can_use_tool and elicitation are typed; every other subtype is drift")
    func inboundControlRequests() {
        // M8 types the two the act session answers. A Read-mode engine refuses
        // them as it refuses drift (`ReadModeActLineTests`): its recipe has no
        // permission host, so a `can_use_tool` arriving there still means the
        // invariants failed.
        var parser = StreamJSONParser()
        let messages = parser.feed(
            #"{"type":"control_request","request_id":"r1","request":{"subtype":"can_use_tool","tool_name":"Bash"}}"#
                + "\n"
                + #"{"type":"control_request","request_id":"r2","request":{"subtype":"mcp_message","server_name":"x"}}"#
                + "\n"
        )
        #expect(messages.tags == ["can_use_tool", "drift:control_request:mcp_message"])
        #expect(messages.drifts == [.unknownControlSubtype(direction: .request, subtype: "mcp_message")])
    }

    @Test("the outbound interrupt request is the shape the CLI answered")
    func outboundInterrupt() throws {
        let line = try #require(StreamJSONOutbound.controlRequest(ControlRequest(id: "r1", subtype: .interrupt)))
        #expect(line == #"{"request":{"subtype":"interrupt"},"request_id":"r1","type":"control_request"}"# + "\n")

        // And it round-trips through the parser's own reading of a receipt.
        var parser = StreamJSONParser()
        let receipt = parser.feed(
            #"{"type":"control_response","response":{"subtype":"success","request_id":"r1","response":{"still_queued":[]}}}"#
                + "\n"
        )
        #expect(receipt == [.controlResponse(.success(requestID: "r1", stillQueued: []))])
    }

    @Test("a user message line is JSON, one line, newline-terminated")
    func userMessageEncoding() throws {
        let line = try #require(StreamJSONOutbound.userMessage("Rewrite this.\n<selection>hi</selection>"))
        #expect(line.hasSuffix("\n"))
        #expect(line.dropLast().contains("\n") == false)

        let object = try #require(
            try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
        )
        #expect(object["type"] as? String == "user")
        let message = try #require(object["message"] as? [String: Any])
        #expect(message["role"] as? String == "user")
        #expect(message["content"] as? String == "Rewrite this.\n<selection>hi</selection>")
    }
}

// MARK: - api_retry

@Suite("stream-json: api_retry")
struct APIRetryTests {
    @Test("the documented values map onto the kinds the UI switches on")
    func knownReasons() {
        let cases: [(String, EngineError.Kind)] = [
            ("rate_limit", .rateLimit),
            ("overloaded", .overloaded),
            ("billing_error", .billing),
            ("authentication_failed", .authFailed),
            ("account_on_hold", .noPlanAccess),
        ]
        for (wire, kind) in cases {
            var parser = StreamJSONParser()
            let line = #"{"type":"system","subtype":"api_retry","attempt":1,"max_retries":3,"retry_delay_ms":500,"error_status":429,"error":"# + "\"\(wire)\"}"
            let messages = parser.feed(line + "\n")
            guard case let .apiRetry(event) = messages.first else {
                Issue.record("\(wire) did not parse as api_retry")
                continue
            }
            #expect(event.error.engineErrorKind == kind)
            #expect(event.attempt == 1)
            #expect(event.retryDelayMilliseconds == 500)
        }
    }

    @Test("an unknown error value is carried, and does not fail the turn")
    func unknownReason() {
        var parser = StreamJSONParser()
        let messages = parser.feed(
            #"{"type":"system","subtype":"api_retry","error":"teapot","error_status":null}"# + "\n"
        )
        guard case let .apiRetry(event) = messages.first else {
            Issue.record("an unknown api_retry value must still parse")
            return
        }
        #expect(event.error == .unrecognised("teapot"))
        #expect(event.errorStatus == nil)
        #expect(messages.drifts.isEmpty)
    }
}
