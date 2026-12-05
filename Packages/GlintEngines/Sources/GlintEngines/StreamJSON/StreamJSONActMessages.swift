//  StreamJSONActMessages.swift — the stream-json shapes act mode reads (M8).
//
//  Read mode needs none of these: with no tool, no server and no permission
//  host, a CLI that sends one has already left Read mode's recipe, and the
//  Read-mode engine refuses it (`ClaudeCodeEngine.handle`). The act session
//  (`ClaudeActSession`) is the one reader that acts on them, through the act
//  invariant (`ActInvariant`) and the gate (`ActRules`).
//
//  PROVENANCE, per shape (M8's act-mode threat-model review, P14):
//    - `can_use_tool`, its `tool_use_id`, `mcp_server {name, source}` and
//      `input`; the `user` line carrying a `tool_result`; the `elicitation`
//      request; `mcp_servers` entries as `{name, status, source}`: CAPTURED,
//      the permission probe of 2026-10-23 (ENGINES §4e L1–L3, F5), against the
//      spike's own echo server, CLI 2.1.278.
//    - `control_cancel_request {request_id}`: DERIVED FROM THE SDK SOURCE,
//      never captured on the wire (the review's P14). An owner check records
//      the first one seen (OWNER-CHECKS item 405).
//    - `system/status` carrying `permissionMode`: DOC (agent-sdk/permissions,
//      the review's S9), never captured with that key.
//    - `decision_reason` and the other reason fields of `can_use_tool`: absent
//      for a plain tool (L1); under Glint's own `permissions.ask`,
//      `decision_reason_type: "rule"` alone, and no `permission_suggestions`
//      (the act-recipe probe of 2026-10-26, §4e L4a and L4b) — the shape
//      `ActRules`' auto guard goes on.
//
//  WHAT IS NEVER DECODED. A server entry yields its `name`, `status` and
//  `source` only: whatever else a CLI puts there (a `url`, an `id`, a
//  `config`) is never read into a value, so it cannot be kept, logged, shown
//  or sent (PLAN §3.9, the review's S9, THREAT-MODEL T29). A permission
//  request keeps its routing fields, its input and its reason fields — the
//  server's own `display_name`, `title` and `description` are not kept, nor are
//  `permission_suggestions` (Glint never sends `updatedPermissions`). An
//  elicitation keeps its id, server and mode, never its message, schema or
//  url. A tool result keeps its id, its `is_error` and its text: the vendor's
//  reply, shown inert and logged `.private`.

import Foundation
import GlintCore

/// One entry of `init.mcp_servers`, as 2.1.278 and 2.1.323 send it —
/// `{name, status, source}` (ENGINES §4e F5, §4f). A bare string, the shape the
/// M0 captures' empty array could not rule out, is read as a name with no
/// status and no source, which the act invariant refuses.
public struct MCPServerEntry: Sendable, Equatable {
    public let name: String
    /// `"connected"`, `"pending"`, `"needs-auth"`, `"failed"`, `"disabled"`;
    /// `nil` when absent or not a string.
    public let status: String?
    /// **A closed word, never the wire's value**: `"claudeai"` when the entry
    /// says exactly that — an account connector (168 of 168 on 2.1.278, F5) —
    /// `"other"` for any other string, `nil` when absent or not a string.
    /// Whatever else a CLI puts in `source` — 2.1.278 put `"dynamic"` there
    /// for an `--mcp-config` server, and a later one could put a connector's
    /// url or id — is compared with that one word as the line is parsed and
    /// dropped, so it is never kept, logged or shown (PLAN §3.9; the
    /// 2026-11-16 fix round, ENGINES §4f).
    public let source: String?

    public init(name: String, status: String?, source: String?) {
        self.name = name
        self.status = status
        self.source = source
    }

    /// The one source the act invariant accepts.
    public static let accountConnectorSource = "claudeai"
    /// What `source` holds for any other string.
    public static let otherSource = "other"

    /// The wire's `source`, as the closed word `source` holds.
    static func closedSource(_ any: Any?) -> String? {
        guard let raw = any as? String else { return nil }
        return raw == accountConnectorSource ? accountConnectorSource : otherSource
    }
}

/// `system/status`. The act invariant reads its `permissionMode`: a status
/// that names any mode but the one asserted refuses and kills (the review's
/// S9).
public struct StatusEvent: Sendable, Equatable {
    /// `"requesting"`, `"compacting"`, … — the CLI's word.
    public let status: String?
    /// Absent on every captured status line; present, per the docs, when the
    /// mode changes.
    public let permissionMode: String?

    public init(status: String?, permissionMode: String?) {
        self.status = status
        self.permissionMode = permissionMode
    }
}

/// `control_request {subtype: "can_use_tool"}` — the CLI asking the host
/// whether a tool call may run (`--permission-prompt-tool stdio`, ENGINES §4e
/// L1).
public struct PermissionRequest: Sendable, Equatable {
    /// The control request's own id, echoed byte for byte in the answer.
    public let requestID: String?
    public let toolName: String?
    public let toolUseID: String?
    /// `mcp_server.name` and `mcp_server.source`.
    public let serverName: String?
    public let serverSource: String?
    /// The call's input as the model wrote it. `nil` when absent or not JSON.
    public let input: JSONValue?
    /// Every key of the `request` object, for the auto guard's "a subset of
    /// the measured set" (the review's S3).
    public let keys: Set<String>
    /// The reason fields, verbatim, when present: `decision_reason`,
    /// `decision_reason_type`, `decision_reason_code`,
    /// `requires_user_interaction`, `default_to_no`,
    /// `suppress_always_allow_rule`. Shown on the card as they are (PLAN §3.9
    /// constraint 4), and compared byte for byte by the auto guard.
    public let reasonFields: [String: JSONValue]

    /// The keys `reasonFields` keeps.
    public static let reasonKeys: Set<String> = [
        "decision_reason", "decision_reason_type", "decision_reason_code",
        "requires_user_interaction", "default_to_no", "suppress_always_allow_rule",
    ]

    public init(requestID: String?, toolName: String?, toolUseID: String?, serverName: String?,
                serverSource: String?, input: JSONValue?, keys: Set<String>,
                reasonFields: [String: JSONValue] = [:])
    {
        self.requestID = requestID
        self.toolName = toolName
        self.toolUseID = toolUseID
        self.serverName = serverName
        self.serverSource = serverSource
        self.input = input
        self.keys = keys
        self.reasonFields = reasonFields
    }
}

/// `control_request {subtype: "elicitation"}` — a server asking the user
/// something through the CLI (ENGINES §4e L3). Declined in 1.0 (decision D5);
/// its message, schema and any url are server text and are never kept.
public struct ElicitationRequest: Sendable, Equatable {
    public let requestID: String?
    public let serverName: String?
    /// `"form"` or `"url"`.
    public let mode: String?

    public init(requestID: String?, serverName: String?, mode: String?) {
        self.requestID = requestID
        self.serverName = serverName
        self.mode = mode
    }
}

/// A `tool_use` block of an `assistant` message.
public struct ToolUse: Sendable, Equatable {
    public let id: String?
    public let name: String?
    public let input: JSONValue?

    public init(id: String?, name: String?, input: JSONValue?) {
        self.id = id
        self.name = name
        self.input = input
    }
}

/// A `tool_result` block of a `user` line: what a tool returned to the model.
public struct ToolResult: Sendable, Equatable {
    public let toolUseID: String?
    /// `true` for a denied or failed call; **absent** on the measured
    /// successful one (L1), so `nil` is not an error.
    public let isError: Bool?
    /// The result's text blocks joined, or its string content. The vendor's
    /// reply: shown inert, never sent to a model by Glint, logged `.private`.
    public let text: String?
    /// Why the CLI did not run the call, from the line's `tool_result_meta`
    /// beside the content: `user-rejected` on L2's denial. The CLI writes it,
    /// outside anything a tool returns. `nil` on a line without it.
    public let nonExecutionKind: String?

    public init(toolUseID: String?, isError: Bool?, text: String?, nonExecutionKind: String? = nil) {
        self.toolUseID = toolUseID
        self.isError = isError
        self.text = text
        self.nonExecutionKind = nonExecutionKind
    }

    /// Succeeded: `is_error` false or absent (L1's successful result had
    /// none).
    public var succeeded: Bool { isError != true }
}

/// A `user` line: the CLI echoing what went into the conversation — a tool's
/// result, or a note such as "[Request interrupted by user]".
public struct UserLine: Sendable, Equatable {
    public let toolResults: [ToolResult]

    public init(toolResults: [ToolResult]) {
        self.toolResults = toolResults
    }
}
