//  StreamJSONMessage.swift — the wire shapes of the `claude` stream-json
//  protocol, as values.
//
//  Every shape here was read off a real capture (ENGINES §4a, recorded
//  2026-09-19, Claude Code 2.1.278) or off the 2.1.278 output-schema
//  constructor where no capture exists (ENGINES S20). Nothing here is
//  guessed; where a field is present in one source and absent in the other,
//  the comment says which.
//
//  These types stay inside GlintEngines. A provider changing its JSON must not
//  ripple past the engine that speaks it (ARCHITECTURE §3.2), so the mapping
//  from these to `EngineEvent` [Core] happens in the engine, not here.

import Foundation
import GlintCore

// MARK: - The router's output

/// One recognised line of the stream, or one honest admission that a line was
/// not recognised.
///
/// The set is deliberately open at the bottom: 2.1.278's own schema says
/// consumers "should ignore types and subtypes they do not recognize: the set
/// grows over time" (ENGINES S21). `.ignored` is that ignore path made
/// visible; `.drift` is the separate, loud case where a shape we *do* claim to
/// understand did not hold (G11).
public enum StreamJSONMessage: Sendable, Equatable {
    /// `system`/`init` — the event the G1 invariants are asserted on.
    case initialized(InitEvent)
    /// `system`/`api_retry` — the provider error surface (ENGINES §3.11).
    case apiRetry(APIRetryEvent)
    /// `system`/`status`. Read mode ignores it; the act invariant reads its
    /// `permissionMode` (M8).
    case status(StatusEvent)
    /// Any other `system` subtype: `post_turn_summary`, `thinking_tokens`,
    /// `permission_denied`. Carried rather than dropped so the Inspector can
    /// count them; the engine ignores them.
    case systemOther(subtype: String?)

    /// `stream_event` → `content_block_delta` → `text_delta`. The only source
    /// of user-visible text.
    case textDelta(String)
    /// `stream_event` → `content_block_delta` → `thinking_delta`. Emitted by
    /// thinking models (30 of them in the Haiku capture, none in Sonnet's).
    /// **Never** user-visible output.
    case thinkingDelta(String)
    /// `stream_event` → `message_start`.
    case messageStart(model: String?)
    /// `stream_event` → `message_stop`. There is no top-level `message_stop`
    /// line — it is an `event.type` (ENGINES S21).
    case messageStop
    /// `stream_event` → `content_block_start`, with its block's `type`
    /// (`nil` when it carries none). Read mode lets only text and thinking
    /// blocks pass (CR-16, `ClaudeContentBlocks`); the act session reads the
    /// whole message's blocks instead (`ActRules.blocks(of:)`).
    case contentBlockStart(blockType: String?)
    /// A `stream_event` whose event or delta type we do not consume
    /// (`content_block_stop`, `message_delta`, `signature_delta`, …).
    case streamEventIgnored(eventType: String?, deltaType: String?)

    /// A complete `assistant` message. Carries `isSynthetic`, because a
    /// CLI-handled slash command produces one with `message.model ==
    /// "<synthetic>"` that never reached the model (ENGINES §5.1 Q11).
    case assistantMessage(AssistantMessage)

    /// `result` — the end of a turn. Its `text` is **optional**: an
    /// interrupted turn ends with `subtype: "error_during_execution"`,
    /// `is_error: true` and **no `result` field at all** (measured, ENGINES
    /// §4a L6 / M13).
    case result(ResultEvent)

    /// `rate_limit_event` — where a reset time and a utilisation percentage
    /// actually come from; not `api_retry`, which carries no reset field
    /// (ENGINES §3.11, §4a L9).
    case rateLimit(RateLimitEvent)

    /// `conversation_reset` — emitted by `/clear`, carrying the id the next
    /// turn runs under (ENGINES §3.6).
    case conversationReset(newConversationID: String?)

    /// A receipt for a `control_request` we sent (ENGINES §3.7).
    case controlResponse(ControlResponse)

    // The inbound half of the control channel, and the tool lines — M8's, for
    // the act session (`StreamJSONActMessages.swift`). A Read-mode engine
    // refuses each one (`ClaudeCodeEngine.handle`): with no tool, no server
    // and no permission host in its recipe, a CLI that sends one has already
    // left that recipe.

    /// `control_request {subtype: "can_use_tool"}`.
    case permissionRequest(PermissionRequest)
    /// `control_request {subtype: "elicitation"}`.
    case elicitation(ElicitationRequest)
    /// `control_cancel_request` — the CLI withdrawing a request it sent.
    /// Shape from the SDK source, never captured (the review's P14).
    case controlCancel(requestID: String?)
    /// A `user` line: the CLI echoing a tool's result, or a note of its own.
    case user(UserLine)

    /// A top-level type we do not consume. The forward-compatible path.
    case ignored(type: String, subtype: String?)

    /// A shape we claim to understand did not hold. G11: drift fails loudly,
    /// and the engine never degrades to a less-constrained path silently.
    case drift(ProtocolDrift)
}

// MARK: - Drift

/// Why a line could not be taken at face value. Each case names the thing that
/// did not hold, because "protocol drift" on its own is not actionable in a
/// bug report.
public enum ProtocolDrift: Sendable, Equatable {
    /// The line was not JSON. `bytes` is a length, never the content.
    case invalidJSON(bytes: Int)
    /// Valid JSON, but not an object.
    case notAnObject(bytes: Int)
    /// An object with no usable `type` discriminator.
    case missingType(bytes: Int)
    /// A line longer than the framer's cap; it was dropped, not buffered.
    case oversizedLine(bytes: Int)
    /// `system`/`init` did not decode. **A missing `tools`, `mcp_servers` or
    /// `plugins` key lands here** — they are required fields, and an
    /// optional-with-default would fail open on a hard rule (ENGINES §3.4) —
    /// and so does a `plugins` entry that is neither a string (2.1.278) nor
    /// an object (2.1.323).
    ///
    /// `listsToolOrServer`: the `init` holds something in `tools` or in
    /// `mcp_servers` — anything but nothing, an empty list or `null`,
    /// whatever its shape and whatever else failed. Read mode refuses that as
    /// a safety failure, never as Claude Code having changed: a tool or a
    /// server was listed, and a shape Glint cannot read must not hide it
    /// (`ReadModeStop.unreadableInitListingToolOrServer`).
    case undecodableInit(reason: String, listsToolOrServer: Bool = false)
    /// A `result` line that was not an object we could read at all.
    case undecodableResult(reason: String)
    /// The control channel carried a subtype this version does not handle.
    /// Inbound, only `can_use_tool` and `elicitation` are typed (M8, for the
    /// act session); any other — `hook_callback`, `mcp_message`, sampling —
    /// lands here, and both the act session and a Read-mode engine end the
    /// process for it.
    case unknownControlSubtype(direction: ControlDirection, subtype: String?)

    public enum ControlDirection: String, Sendable, Equatable {
        case request, response
    }

    /// How drift reaches the UI: `.cliChanged` — Claude Code changed in a
    /// way this Glint does not know (the owner, 2026-11-17) — except a
    /// request of an unknown subtype, which the CLI asked of Glint and is
    /// refused as a safety failure (`ReadModeStop`). The engine never
    /// degrades to a less-constrained path instead (G11), and `message` stays
    /// diagnostic — it is for the Inspector and the redacted log, never for
    /// the popover.
    public var engineError: EngineError {
        ReadModeStop.lineDrift(self).engineError
    }

    var diagnostic: String {
        switch self {
        case let .invalidJSON(bytes): "a \(bytes)-byte line was not JSON"
        case let .notAnObject(bytes): "a \(bytes)-byte line was JSON but not an object"
        case let .missingType(bytes): "a \(bytes)-byte object carried no `type`"
        case let .oversizedLine(bytes): "a line of at least \(bytes) bytes was dropped"
        case let .undecodableInit(reason, lists):
            "system/init did not decode: \(reason)" + (lists ? ", and it lists a tool or a server" : "")
        case let .undecodableResult(reason): "a result did not decode: \(reason)"
        case let .unknownControlSubtype(direction, subtype):
            "an unknown control \(direction.rawValue) subtype: \(subtype ?? "none")"
        }
    }
}

// MARK: - system/init

/// The `system`/`init` payload. 23 keys were present on all 29 captured init
/// events (ENGINES §5.1 Q6); this decodes the ones Glint uses.
public struct InitEvent: Sendable, Equatable {
    public let sessionID: String?
    public let model: String?
    /// Wire key `claude_code_version`. Logged on every spawn, never compared
    /// as a version (G11 — feature-detect on `capabilities` instead).
    public let cliVersion: String?
    /// Wire key `apiKeySource`. `"none"` on all 29 captured events: the
    /// on-wire confirmation that the env stripping left the run on
    /// subscription auth (ENGINES §5.1 Q6).
    public let apiKeySource: String?

    /// Required. Absent ⇒ `.undecodableInit`, never an empty default. An
    /// entry of another shape is still an entry (CR-3): an object's string
    /// `name`, else `""` — which no name check passes, so it is never learned
    /// and always fails G1.
    public let tools: [String]
    /// Required. Wire key `mcp_servers`, not `mcp` (ENGINES §3.4): the
    /// entries' names, in order. `servers` holds the entries themselves.
    public let mcpServers: [String]
    /// The `mcp_servers` entries — `{name, status, source}` on 2.1.278 (F5),
    /// those three keys and nothing else decoded (`MCPServerEntry`).
    public let servers: [MCPServerEntry]
    /// Required. Strings on 2.1.278 (never seen non-empty), objects
    /// `{name, path, source}` on 2.1.323 (ENGINES §4f) — read as
    /// `InitPlugin`, each one an entry whatever it says, so any entry at all
    /// fails G1.
    public let plugins: [InitPlugin]
    /// Optional: 2.1.278 emits it conditionally. Absent means "no advertised
    /// capabilities", not an error.
    public let capabilities: [String]
    /// `permissionMode` — `"default"` on every captured init. The act
    /// invariant asserts it (M8); Read mode does not read it.
    public let permissionMode: String?
    /// `cwd`, as the CLI resolved it. The act invariant asserts it is the
    /// act's own folder.
    public let cwd: String?
    /// How many entries `memory_paths` holds — an object of paths on 2.1.278
    /// (`{"auto": …}`, F2), never the paths themselves. 0 when absent; a
    /// value of any other shape counts as one, so it cannot pass as empty.
    public let memoryPathCount: Int
    /// How many entries `skills` and `agents` hold (2.1.323 lists 16 built-in
    /// skills, ENGINES §4f) — counts for the log (CR-13), never the names,
    /// which may be the user's own. Counted as `memory_paths` is.
    public let skillCount: Int
    public let agentCount: Int

    public init(
        sessionID: String?,
        model: String?,
        cliVersion: String?,
        apiKeySource: String?,
        tools: [String],
        mcpServers: [String],
        plugins: [InitPlugin],
        capabilities: [String],
        servers: [MCPServerEntry]? = nil,
        permissionMode: String? = nil,
        cwd: String? = nil,
        memoryPathCount: Int = 0,
        skillCount: Int = 0,
        agentCount: Int = 0
    ) {
        self.sessionID = sessionID
        self.model = model
        self.cliVersion = cliVersion
        self.apiKeySource = apiKeySource
        self.tools = tools
        self.mcpServers = mcpServers
        self.servers = servers ?? mcpServers.map { MCPServerEntry(name: $0, status: nil, source: nil) }
        self.plugins = plugins
        self.capabilities = capabilities
        self.permissionMode = permissionMode
        self.cwd = cwd
        self.memoryPathCount = memoryPathCount
        self.skillCount = skillCount
        self.agentCount = agentCount
    }

    /// The G1 assertion, confirmed from what the provider reports back rather
    /// than from what Glint asked for (ARCHITECTURE §3.4 G1).
    ///
    /// Returns `nil` when the init passes, or a diagnostic sentence naming
    /// what was reported when it does not. The sentence is diagnostic only —
    /// the user-facing string is DESIGN §9.4, keyed on `EngineError.Kind`.
    public func invariantFailure(for profile: EngineProfile) -> String? {
        // The act profile's one server and tool are the binding's, so only
        // the act invariant (`ActInvariant`) can pass its `init`; G1 fails it
        // closed whatever the `init` says.
        guard !profile.isCheckedByActInvariantOnly else {
            return "the act profile is checked by the act invariant only, never by G1"
        }
        var failures: [String] = []
        if Set(tools) != profile.expectedTools {
            failures.append("tools reported \(tools.count) entries, profile declares \(profile.expectedTools.count)")
        }
        if Set(mcpServers) != profile.expectedServers {
            failures.append(
                "mcp_servers reported \(mcpServers.count) entries, profile declares \(profile.expectedServers.count)"
            )
        }
        if !plugins.isEmpty {
            failures.append("plugins reported \(plugins.count) entries, expected 0")
        }
        return failures.isEmpty ? nil : failures.joined(separator: "; ")
    }

    /// Feature detection, never a version comparison (G11).
    public func advertises(_ capability: String) -> Bool { capabilities.contains(capability) }
}

// MARK: - init.plugins

/// One entry of `init.plugins`. 2.1.278 declared an array of strings and was
/// never seen to fill it (§5.1 Q6); 2.1.323 sends objects `{name, path,
/// source}` and lists its **built-in** plugins there even under `--safe-mode`
/// and `--setting-sources ""` (ENGINES §4f, measured 2026-11-16). Either way an
/// entry is an entry: G1 and the act invariant refuse any. What is kept is
/// only what decides whether one respawn may turn it off — whether its `path`
/// is the word `builtin`, and its `source` — never the path itself, which for
/// an installed plugin is a folder on the user's disk.
///
/// A BUILT-IN WITH NO SOURCE (CR-4, lane A's fix round, 2026-11-27). A later
/// Claude Code may list a built-in as `{"name", "path": "builtin"}` and leave
/// `source` out. Such an entry is **tried** as `<name>@builtin` — the CLI's own
/// `name@marketplace` rule, and the key `enabledPlugins` turns 2.1.323's
/// built-ins off by — so the one respawn turns it off as it would a listed
/// source. Tried, never trusted: the word must pass
/// `ClaudeBuiltInPlugins.isBuiltInSource`, or nothing is kept and the entry is
/// one that is not a built-in; and the respawn's own `init` must list no
/// plugin, or the word is stuck (§5.1 d) and the version refused. Only a
/// `source` that is absent or `null` is tried so: a listed one that fails the
/// check is never swapped for the name.
public struct InitPlugin: Sendable, Equatable {
    /// `source` when it is a string; for a built-in listed without one,
    /// `<name>@builtin` when that passes `isBuiltInSource`
    /// (`sourceIsFromName`); `nil` for the 2.1.278 string shape and for any
    /// other object without one.
    public let source: String?
    /// Whether `path` is exactly `"builtin"`, as 2.1.323 reports a built-in.
    public let pathIsBuiltIn: Bool
    /// Whether `source` was not listed and is the entry's `name` with
    /// `@builtin` after it (CR-4) — said in the log, as a schema change.
    public let sourceIsFromName: Bool

    public init(source: String?, pathIsBuiltIn: Bool, sourceIsFromName: Bool = false) {
        self.source = source
        self.pathIsBuiltIn = pathIsBuiltIn
        self.sourceIsFromName = sourceIsFromName
    }

    /// One object entry of `init.plugins`, as the parser reads it: its
    /// `source` when that is a string, and whether `path` is the word
    /// `builtin`. For a built-in whose `source` is absent or `null` — and only
    /// then — its `name` is read too, and kept as `<name>@builtin` only when
    /// that passes `ClaudeBuiltInPlugins.isBuiltInSource` (CR-4). A `source`
    /// of any other shape is never one, and never tried as the name.
    static func reading(_ object: [String: Any]) -> InitPlugin {
        let pathIsBuiltIn = object["path"] as? String == "builtin"
        let listed = object["source"]
        if let source = listed as? String {
            return InitPlugin(source: source, pathIsBuiltIn: pathIsBuiltIn)
        }
        guard pathIsBuiltIn, listed == nil || listed is NSNull, let name = object["name"] as? String else {
            return InitPlugin(source: nil, pathIsBuiltIn: pathIsBuiltIn)
        }
        let tried = name + ClaudeBuiltInPlugins.suffix
        guard ClaudeBuiltInPlugins.isBuiltInSource(tried) else {
            return InitPlugin(source: nil, pathIsBuiltIn: true)
        }
        return InitPlugin(source: tried, pathIsBuiltIn: true, sourceIsFromName: true)
    }

    /// A built-in, as 2.1.323 lists one: `{"name": …, "path": "builtin",
    /// "source": "<name>@builtin"}`.
    public static func builtIn(_ source: String) -> InitPlugin {
        InitPlugin(source: source, pathIsBuiltIn: true)
    }

    /// An entry of the 2.1.278 shape, a string — never a built-in Glint can
    /// recognise, so never one a respawn turns off.
    public static let named = InitPlugin(source: nil, pathIsBuiltIn: false)
}

// MARK: - assistant

public struct AssistantMessage: Sendable, Equatable {
    public let model: String?
    /// The concatenated `text` blocks of `message.content`.
    public let text: String
    /// The `tool_use` blocks of `message.content` (M8: the act model's call,
    /// and the example call learn-the-fields reads its field names from).
    /// 2.1.278 sends one content block per `assistant` event, the message id
    /// repeated across them (the spike's 22 October capture).
    public let toolUses: [ToolUse]
    /// `message.id`.
    public let messageID: String?
    /// The `type` of every block of `message.content`, in order — `nil` for a
    /// block that carries none. Read mode lets only text and thinking blocks
    /// pass (CR-16, `ClaudeContentBlocks`); an act reads any tool block but
    /// `tool_use` as a call the provider ran ungated (`ActRules.blocks(of:)`,
    /// ACT-1). Empty when `content` is a bare string, which is text.
    public let blockTypes: [String?]
    /// `message.model == "<synthetic>"` — a CLI-authored message that never
    /// reached the model. Exactly one per run in both captures, produced by
    /// the `/model` probe (ENGINES §5.1 Q11). An engine must not count it as
    /// model output.
    public var isSynthetic: Bool { model == "<synthetic>" }

    public init(model: String?, text: String, toolUses: [ToolUse] = [], messageID: String? = nil,
                blockTypes: [String?]? = nil)
    {
        self.model = model
        self.text = text
        self.toolUses = toolUses
        self.messageID = messageID
        self.blockTypes = blockTypes ?? (text.isEmpty ? [] : ["text"]) + toolUses.map { _ in "tool_use" }
    }
}

// MARK: - result

public struct ResultEvent: Sendable, Equatable {
    /// `"success"`, `"error_during_execution"`, … Tolerated when absent.
    public let subtype: String?
    public let isError: Bool
    /// The `result` field. **Absent after an interrupt** (ENGINES §4a L6).
    public let text: String?
    /// Per-turn usage. `modelUsage` is cumulative over the conversation and is
    /// deliberately not read here (ENGINES §5.1 Q9 (a)).
    public let usage: Usage?
    /// Present when the CLI handled the message itself: `"clear"`, `"model"`.
    /// Such a result carries `num_turns: 0` and `duration_api_ms: 0` and cost
    /// no model turn (ENGINES §5.1 Q3, Q11).
    public let localCommand: String?
    public let numTurns: Int?
    public let durationAPIMilliseconds: Int?
    public let durationMilliseconds: Int?
    /// `"completed"`, `"aborted_streaming"`, …
    public let terminalReason: String?

    public init(
        subtype: String?,
        isError: Bool,
        text: String?,
        usage: Usage?,
        localCommand: String?,
        numTurns: Int?,
        durationAPIMilliseconds: Int?,
        durationMilliseconds: Int?,
        terminalReason: String?
    ) {
        self.subtype = subtype
        self.isError = isError
        self.text = text
        self.usage = usage
        self.localCommand = localCommand
        self.numTurns = numTurns
        self.durationAPIMilliseconds = durationAPIMilliseconds
        self.durationMilliseconds = durationMilliseconds
        self.terminalReason = terminalReason
    }

    /// True when the CLI answered locally and no model turn happened. The
    /// triple `local_command` + `num_turns: 0` + `duration_api_ms: 0` is what
    /// settles it — never `total_cost_usd`, which carries the conversation's
    /// running total and is not zeroed on a local command (ENGINES §5.1).
    public var isLocalCommand: Bool { localCommand != nil }

    /// True when this result ends an interrupted turn: the shape measured in
    /// ENGINES §4a L6 — an error result with no `result` field.
    public var isInterruptedTurn: Bool {
        isError && text == nil && subtype == "error_during_execution"
    }
}

// MARK: - rate_limit_event

public struct RateLimitEvent: Sendable, Equatable {
    public struct Window: Sendable, Equatable {
        /// 0…1.
        public let utilization: Double?
        public let resetsAt: Date?

        public init(utilization: Double?, resetsAt: Date?) {
            self.utilization = utilization
            self.resetsAt = resetsAt
        }
    }

    /// `"allowed"`, … — the provider's own word, unmodified.
    public let status: String?
    /// `"five_hour"`, `"seven_day"`, …
    public let rateLimitType: String?
    /// Epoch seconds on the wire, a `Date` here.
    public let resetsAt: Date?
    public let fiveHour: Window?
    public let sevenDay: Window?

    public init(
        status: String?,
        rateLimitType: String?,
        resetsAt: Date?,
        fiveHour: Window?,
        sevenDay: Window?
    ) {
        self.status = status
        self.rateLimitType = rateLimitType
        self.resetsAt = resetsAt
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
    }
}

// MARK: - system/api_retry

/// The provider error surface. Field names and the 13-value `error` enum are
/// STATIC (ENGINES S20, read off the 2.1.278 constructor); **no wire capture
/// exists** (U7 — zero `api_retry` lines in either capture). Treat the shape
/// as tolerated-on-arrival, never as verified.
public struct APIRetryEvent: Sendable, Equatable {
    public let attempt: Int?
    public let maxRetries: Int?
    public let retryDelayMilliseconds: Int?
    /// `null` for connection errors that had no HTTP response.
    public let errorStatus: Int?
    public let error: Reason

    /// The 13 documented values, plus the one case that keeps an unknown value
    /// from failing a turn. ENGINES §3.5 makes this explicit: "an `api_retry`
    /// with an `error` the parser does not know, including `unknown` itself,
    /// must not fail the turn".
    public enum Reason: Sendable, Equatable {
        case authenticationFailed
        case oauthOrgNotAllowed
        case accountOnHold
        case verificationRequired
        case billingError
        case rateLimit
        case overloaded
        case invalidRequest
        case modelNotFound
        case serverError
        case unknown
        case maxOutputTokens
        case cloudCredentialError
        /// A value outside S20's enum, or a missing one. Carried, not dropped.
        case unrecognised(String?)

        init(wire: String?) {
            switch wire {
            case "authentication_failed": self = .authenticationFailed
            case "oauth_org_not_allowed": self = .oauthOrgNotAllowed
            case "account_on_hold": self = .accountOnHold
            case "verification_required": self = .verificationRequired
            case "billing_error": self = .billingError
            case "rate_limit": self = .rateLimit
            case "overloaded": self = .overloaded
            case "invalid_request": self = .invalidRequest
            case "model_not_found": self = .modelNotFound
            case "server_error": self = .serverError
            case "unknown": self = .unknown
            case "max_output_tokens": self = .maxOutputTokens
            case "cloud_credential_error": self = .cloudCredentialError
            default: self = .unrecognised(wire)
            }
        }

        /// How the UI is allowed to see this (ARCHITECTURE §3.2: `Kind` is the
        /// only thing the UI switches on). `resetAt` never comes from here —
        /// this event has no reset field; hold the last `rate_limit_event`
        /// instead (ENGINES §3.11).
        public var engineErrorKind: EngineError.Kind {
            switch self {
            case .authenticationFailed, .cloudCredentialError: .authFailed
            case .oauthOrgNotAllowed, .accountOnHold, .verificationRequired: .noPlanAccess
            case .billingError: .billing
            case .rateLimit: .rateLimit
            case .overloaded: .overloaded
            // Everything else is a transport-shaped problem from the UI's
            // point of view: one sentence, one action, no other-engine offer.
            case .invalidRequest, .modelNotFound, .serverError, .unknown,
                 .maxOutputTokens, .unrecognised: .protocolDrift
            }
        }
    }

    public init(
        attempt: Int?,
        maxRetries: Int?,
        retryDelayMilliseconds: Int?,
        errorStatus: Int?,
        error: Reason
    ) {
        self.attempt = attempt
        self.maxRetries = maxRetries
        self.retryDelayMilliseconds = retryDelayMilliseconds
        self.errorStatus = errorStatus
        self.error = error
    }
}

// MARK: - the control channel

/// A receipt for a `control_request` we sent.
///
/// Measured shape (ENGINES §4a L6, recorded as M13):
/// `{"type":"control_response","response":{"subtype":"success",
///   "request_id":"…","response":{"still_queued":[]}}}`
/// delivered 1–13 ms after the request and **before** `result`.
public enum ControlResponse: Sendable, Equatable {
    case success(requestID: String?, stillQueued: [String])
    case failure(requestID: String?, message: String?)
}

// MARK: - Content blocks (CR-16)

/// Which content blocks a plain answer may carry. Text and thinking pass; a
/// tool's block — one the model calls, one the provider runs on its side, one
/// a server's tool runs, or any of their results — is a tool in a plain
/// answer; anything else is a block Glint does not know.
public enum ClaudeContentBlocks {
    public enum Verdict: Sendable, Equatable {
        case passes, tool, unknown
    }

    /// What a plain answer is made of.
    public static let textTypes: Set<String> = ["text", "thinking", "redacted_thinking"]
    /// A tool's blocks, by name (the Messages API's: `tool_use`,
    /// `server_tool_use`, `mcp_tool_use`, `tool_result`). Any type ending in
    /// `_tool_use` or `_tool_result` is one too — `web_search_tool_result`,
    /// `code_execution_tool_result` — so a new tool's block pauses rather
    /// than refusing one turn.
    public static let toolTypes: Set<String> = ["tool_use", "server_tool_use", "mcp_tool_use", "tool_result"]

    public static func verdict(_ type: String?) -> Verdict {
        guard let type else { return .unknown }
        if textTypes.contains(type) { return .passes }
        if toolTypes.contains(type) || type.hasSuffix("_tool_use") || type.hasSuffix("_tool_result") { return .tool }
        return .unknown
    }

    /// The first block of `types` that does not pass, with its verdict; a
    /// tool wins over an unknown block wherever it is.
    public static func firstFailure(_ types: [String?]) -> (type: String?, verdict: Verdict)? {
        if let tool = types.first(where: { verdict($0) == .tool }) { return (tool, .tool) }
        if let unknown = types.first(where: { verdict($0) == .unknown }) { return (unknown, .unknown) }
        return nil
    }

    /// A block type as the log may carry it: the word when it is a schema
    /// word (letters, digits and `_`, at most 40), else a placeholder.
    public static func loggable(_ type: String?) -> String {
        guard let type else { return "(none)" }
        let scalars = type.unicodeScalars
        guard !scalars.isEmpty, scalars.count <= 40,
              scalars.allSatisfy({ ("a" ... "z").contains($0) || ("A" ... "Z").contains($0)
                      || ("0" ... "9").contains($0) || $0 == "_" })
        else { return "(another word)" }
        return type
    }
}
