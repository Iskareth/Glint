//  StreamJSONActTests.swift — the parser reads act mode's lines (M8).
//
//  The shapes are `ActWireFixtures`' (captured on the permission probe of
//  2026-10-23, or derived where it says). What these pin beyond the shapes is
//  what the parser does NOT keep: a server entry's `url`, `id` or `config`, a
//  server's own prose, an elicitation's message (M8's act-mode threat-model
//  review, S9; THREAT-MODEL T29).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("stream-json: act mode's lines")
struct StreamJSONActTests {
    private static func one(_ line: String) -> StreamJSONMessage? {
        var parser = StreamJSONParser()
        return parser.feed(line + "\n").first
    }

    // MARK: system/init

    @Test func anActInitDecodesItsServersModeCwdAndMemory() throws {
        let event = try #require(parseAll(ActWireFixtures.actInit).inits.first)
        #expect(event.tools == [ActWireFixtures.toolName])
        #expect(event.mcpServers == [ActWireFixtures.serverName])
        #expect(event.servers == [MCPServerEntry(name: ActWireFixtures.serverName, status: "connected",
                                                 source: "claudeai")])
        #expect(event.permissionMode == "default")
        #expect(event.cwd == ActWireFixtures.cwdPlaceholder)
        #expect(event.memoryPathCount == 0)
        #expect(event.plugins.isEmpty)
        #expect(event.model == "claude-haiku-4-5-20251001")
    }

    /// `memory_paths` is an object on 2.1.278 (`{"auto": …}`, F2). Its paths
    /// are never kept, only how many there are — and a value of any other
    /// shape counts as one, so it never passes as empty.
    @Test func memoryPathsAreCountedNeverKept() throws {
        let base = #"{"type":"system","subtype":"init","tools":[],"mcp_servers":[],"plugins":[]"#
        let cases: [(String, Int)] = [
            (base + "}", 0),
            (base + #","memory_paths":null}"#, 0),
            (base + #","memory_paths":{}}"#, 0),
            (base + #","memory_paths":{"auto":"/Users/tester/.claude/projects/x/memory/"}}"#, 1),
            (base + #","memory_paths":["/a","/b"]}"#, 2),
            (base + #","memory_paths":"/a"}"#, 1),
        ]
        for (line, count) in cases {
            guard case let .initialized(event) = Self.one(line) else {
                Issue.record("did not decode: \(line)")
                continue
            }
            #expect(event.memoryPathCount == count, "\(line)")
            #expect(!String(describing: event).contains("/Users/tester"), "a memory path was kept")
        }
    }

    /// The review's S9 test: only `name`, `status` and `source` are decoded
    /// from a server entry. A `url`, an `id` or a `config` a later CLI might
    /// add is never read into a value, so nothing can keep, log or show it.
    @Test func serverEntryExtraKeysNotRetained() throws {
        let line = #"{"type":"system","subtype":"init","tools":[],"plugins":[],"mcp_servers":[{"name":"claude.ai Linear","status":"connected","source":"claudeai","url":"https://mcp.linear.app/mcp?secret=glint-url-marker","id":"mcpsrv_glintIdMarker","config":{"type":"claudeai-proxy","url":"https://glint-config-marker.invalid","id":"mcpsrv_glintConfigMarker"}}]}"#
        guard case let .initialized(event) = Self.one(line) else {
            Issue.record("the init did not decode")
            return
        }
        #expect(event.servers == [MCPServerEntry(name: "claude.ai Linear", status: "connected", source: "claudeai")])
        let everything = String(describing: event) + String(reflecting: event)
        for marker in ["glint-url-marker", "glintIdMarker", "glint-config-marker", "glintConfigMarker", "mcp.linear.app"] {
            #expect(!everything.contains(marker), "\(marker) survived the parse")
        }
    }

    @Test func bareServerNamesHaveNoStatusOrSource() throws {
        guard case let .initialized(event) = Self.one(
            #"{"type":"system","subtype":"init","tools":[],"plugins":[],"mcp_servers":["glintspike"]}"#
        ) else {
            Issue.record("the init did not decode")
            return
        }
        #expect(event.servers == [MCPServerEntry(name: "glintspike", status: nil, source: nil)])
    }

    /// A missing `mcp_servers` does not decode, which is a refusal (ENGINES
    /// §3.4). An entry with no string `name`, or one that is neither object
    /// nor string, decodes since lane A as a server named `""` (CR-3): counted,
    /// so G1 and the act invariant refuse it — never a server quietly dropped.
    @Test func aServerEntryWithoutANameIsCountedNeverDropped() {
        guard case let .drift(drift) = Self.one(#"{"type":"system","subtype":"init","tools":[],"plugins":[]}"#) else {
            Issue.record("an init with no mcp_servers decoded")
            return
        }
        #expect(drift.tag == "undecodable_init")
        let lines = [
            #"{"type":"system","subtype":"init","tools":[],"plugins":[],"mcp_servers":[{"status":"connected"}]}"#,
            #"{"type":"system","subtype":"init","tools":[],"plugins":[],"mcp_servers":[{"name":7}]}"#,
            #"{"type":"system","subtype":"init","tools":[],"plugins":[],"mcp_servers":[3]}"#,
        ]
        for line in lines {
            guard case let .initialized(event) = Self.one(line) else {
                Issue.record("did not decode: \(line)")
                continue
            }
            #expect(event.servers == [MCPServerEntry(name: "", status: nil, source: nil)])
            #expect(event.invariantFailure(for: .readOnly) != nil)
        }
    }

    // MARK: can_use_tool

    @Test func canUseToolIsTypedWithItsRoutingFieldsAndInput() throws {
        guard case let .permissionRequest(request) = Self.one(ActWireFixtures.permissionRequest[0]) else {
            Issue.record("can_use_tool was not typed")
            return
        }
        #expect(request.requestID == ActWireFixtures.requestID)
        #expect(request.toolName == ActWireFixtures.toolName)
        #expect(request.toolUseID == ActWireFixtures.toolUseID)
        #expect(request.serverName == ActWireFixtures.serverName)
        #expect(request.serverSource == "claudeai")
        #expect(request.input == JSONValue(parsing: ActWireFixtures.constantInput))
        // L4's measured keys under Glint's own ask rule, exactly, and its one
        // reason field.
        #expect(request.keys == ["decision_reason_type", "display_name", "input", "mcp_server", "subtype",
                                 "tool_name", "tool_use_id"])
        #expect(request.reasonFields == ["decision_reason_type": "rule"])
    }

    /// L1's plain tool, with no ask rule: its keys, and no reason.
    @Test func aPlainToolsRequestCarriesNoReason() {
        guard case let .permissionRequest(request) = Self.one(ActWireFixtures.permissionRequestWithoutRule[0]) else {
            Issue.record("can_use_tool was not typed")
            return
        }
        #expect(request.keys == ["display_name", "input", "mcp_server", "permission_suggestions", "subtype",
                                 "tool_name", "tool_use_id"])
        #expect(request.reasonFields.isEmpty, "a plain tool carries no reason (L1)")
    }

    /// The server's own prose and the suggestions are not kept.
    @Test func canUseToolKeepsNoServerProse() {
        for line in ActWireFixtures.permissionRequest + ActWireFixtures.permissionRequestWithoutRule {
            guard case let .permissionRequest(request) = Self.one(line) else {
                Issue.record("can_use_tool was not typed")
                return
            }
            let everything = String(reflecting: request)
            #expect(!everything.contains("Save issue"), "display_name was kept")
            #expect(!everything.contains("localSettings"), "permission_suggestions were kept")
        }
    }

    @Test func anOrganisationsReasonIsKeptVerbatim() {
        guard case let .permissionRequest(request) = Self.one(ActWireFixtures.orgAskPermissionRequest[0]) else {
            Issue.record("can_use_tool was not typed")
            return
        }
        #expect(request.reasonFields == ["decision_reason": "Your organization requires approval for this tool",
                                         "decision_reason_type": "rule"])
        #expect(request.keys.contains("decision_reason"))
    }

    // MARK: Other inbound control

    @Test func anElicitationIsTypedWithoutItsMessage() {
        guard case let .elicitation(elicitation) = Self.one(ActWireFixtures.elicitation[0]) else {
            Issue.record("the elicitation was not typed")
            return
        }
        #expect(elicitation.requestID == "cccccccc-0000-4000-8000-000000000003")
        #expect(elicitation.serverName == ActWireFixtures.serverName)
        #expect(elicitation.mode == "form")
        #expect(!String(reflecting: elicitation).contains("A test form elicitation"))
    }

    @Test func aCancelIsTyped() {
        #expect(Self.one(ActWireFixtures.cancel[0]) == .controlCancel(requestID: ActWireFixtures.requestID))
    }

    /// Any other inbound subtype is drift, which both readers end the process
    /// for.
    @Test func anUnknownInboundSubtypeIsDrift() {
        #expect(Self.one(ActWireFixtures.hookCallback[0])
            == .drift(.unknownControlSubtype(direction: .request, subtype: "hook_callback")))
        #expect(Self.one(#"{"type":"control_request","request_id":"r","request":{}}"#)
            == .drift(.unknownControlSubtype(direction: .request, subtype: nil)))
    }

    // MARK: Tool lines

    @Test func aToolUseIsReadFromTheAssistantMessage() {
        guard case let .assistantMessage(message) = Self.one(ActWireFixtures.toolUse[0]) else {
            Issue.record("the assistant line was not read")
            return
        }
        #expect(message.messageID == "msg_glint_fixture_1")
        #expect(message.text.isEmpty)
        #expect(message.toolUses == [ToolUse(id: ActWireFixtures.toolUseID, name: ActWireFixtures.toolName,
                                             input: JSONValue(parsing: ActWireFixtures.constantInput))])
    }

    /// L1's successful result has no `is_error`; L2's denial has `true` and a
    /// string content.
    @Test func toolResultsCarryTheirIDErrorAndText() {
        guard case let .user(line) = Self.one(ActWireFixtures.toolResult[0]) else {
            Issue.record("the user line was not read")
            return
        }
        #expect(line.toolResults == [ToolResult(toolUseID: ActWireFixtures.toolUseID, isError: nil,
                                                text: "Created issue ENG-1 (fixture).")])
        #expect(line.toolResults.first?.succeeded == true)

        guard case let .user(denied) = Self.one(ActWireFixtures.denied[0]) else {
            Issue.record("the denied result was not read")
            return
        }
        #expect(denied.toolResults.first?.isError == true)
        #expect(denied.toolResults.first?.succeeded == false)
        #expect(denied.toolResults.first?.text?.hasPrefix("The user doesn't want to proceed") == true)
    }

    @Test func aNoteOfTheCLIsCarriesNoToolResult() {
        #expect(Self.one(ActWireFixtures.denied[1]) == .user(UserLine(toolResults: [])))
        #expect(parseAll(WireFixtures.interruptTurn).tags.contains("user"))
    }

    // MARK: system/status

    @Test func aStatusLineCarriesItsPermissionMode() {
        #expect(Self.one(ActWireFixtures.statusModeChange[0])
            == .status(StatusEvent(status: nil, permissionMode: "acceptEdits")))
        // The measured status line names none.
        #expect(Self.one(WireFixtures.rewriteTurn[1]) == .status(StatusEvent(status: "requesting",
                                                                             permissionMode: nil)))
    }

    /// L4b: under `--max-turns 1` the turn ends `error_max_turns` after the
    /// allowed call's result — an error result with no `result` text.
    @Test func theMaxTurnsEndIsAResult() {
        guard case let .result(result) = Self.one(ActWireFixtures.maxTurnsResult[0]) else {
            Issue.record("error_max_turns was not typed as a result")
            return
        }
        #expect(result.subtype == "error_max_turns")
        #expect(result.isError)
        #expect(result.numTurns == 2)
        #expect(result.terminalReason == "max_turns")
    }

    /// Every act fixture line parses, and none is drift but the one meant to
    /// be.
    @Test func everyActFixtureLineParses() {
        let all = ActWireFixtures.actInit + ActWireFixtures.clearAnswer + ActWireFixtures.toolUse
            + ActWireFixtures.permissionRequest + ActWireFixtures.toolResult + ActWireFixtures.closingText
            + ActWireFixtures.denied + ActWireFixtures.elicitation + ActWireFixtures.cancel
            + ActWireFixtures.statusModeChange + ActWireFixtures.orgAskPermissionRequest
            + ActWireFixtures.secondPermissionRequest + ActWireFixtures.discoveryInit + ActWireFixtures.learnToolUse
            + ActWireFixtures.vendorError + ActWireFixtures.permissionRequestWithoutRule
            + ActWireFixtures.spilledToolResult + ActWireFixtures.maxTurnsResult + ActWireFixtures.learnDenied
        let messages = parseAll(all)
        #expect(messages.count == all.count)
        #expect(messages.drifts.isEmpty)
    }
}
