//  StreamJSONParser.swift — the `claude` stream-json line protocol, parsed.
//
//  Two jobs, deliberately separated:
//
//  1. **Framing.** stdout arrives in arbitrary chunks. A line may be split
//     across three reads, and one line can be megabytes long. `LineFramer`
//     holds the tail until a newline arrives and caps the buffer so a runaway
//     line cannot exhaust memory; it is shared with the JSON-RPC decoder, so
//     both engines frame their output the same way.
//  2. **Routing.** One line → one `StreamJSONMessage`, keyed on the top-level
//     `type` and, for control messages, on `request.subtype` /
//     `response.subtype`, with an explicit unknown-subtype → `.drift` branch.
//
//  Written as a **router, not as "the interrupt case"** (ENGINES §3.7). The
//  control channel is bidirectional and `interrupt` is merely its first
//  subtype; a parser written as a closed enum over a handful of `type` values
//  would have to be opened later, and opening a parser that is already
//  fixture-tested is exactly the change that breaks things quietly. This is
//  the forward-compatibility hook that stops M3 from needing parser surgery.
//
//  It **degrades, never throws**: every input, including invalid JSON, a
//  truncated line and a 16 MB line, produces messages. 2.1.278's own schema
//  requires it — consumers "should ignore types and subtypes they do not
//  recognize: the set grows over time" (ENGINES S21).
//
//  JSONSerialization rather than Codable on purpose: a `Decodable` struct
//  throws on the first shape it did not expect, which is the opposite of what
//  this parser owes its caller. Required-vs-optional is then a decision per
//  field, and §3.4's three init arrays are the fields that are required.

import Foundation
import GlintCore

public struct StreamJSONParser: Sendable {
    public struct Limits: Sendable, Equatable {
        /// Lines longer than this are dropped with `.drift(.oversizedLine)`
        /// rather than buffered. A real line is ~1.8 KB (`system/init` is the
        /// largest in the captures); 8 MiB is four orders of magnitude of
        /// headroom and still bounded.
        public var maxLineBytes: Int

        public init(maxLineBytes: Int = 8 * 1024 * 1024) {
            self.maxLineBytes = maxLineBytes
        }

        public static let `default` = Limits()
    }

    public let limits: Limits
    private var framer: LineFramer

    public init(limits: Limits = .default) {
        self.limits = limits
        framer = LineFramer(maxLineBytes: limits.maxLineBytes)
    }

    /// Bytes held back waiting for a newline. The engine logs this on a stall;
    /// it is a count, never content.
    public var bufferedByteCount: Int { framer.bufferedByteCount }

    // MARK: Framing

    public mutating func feed(_ data: Data) -> [StreamJSONMessage] {
        framer.feed(data).map(Self.message(for:))
    }

    public mutating func feed(_ text: String) -> [StreamJSONMessage] {
        feed(Data(text.utf8))
    }

    /// Flush whatever is left when the process's stdout closes.
    ///
    /// A final line without a trailing newline is a complete line: the CLI
    /// exits 0 on stdin close (ENGINES §4a L4) and the last write need not end
    /// in `\n`. A partial line that is not valid JSON degrades to
    /// `.drift(.invalidJSON)` here, which is what a mid-stream process death
    /// looks like from the parser's side.
    public mutating func finish() -> [StreamJSONMessage] {
        framer.finish().map(Self.message(for:))
    }

    private static func message(for frame: LineFramer.Frame) -> StreamJSONMessage {
        switch frame {
        case let .line(line):
            return message(from: line)
        case let .oversized(bytes):
            EngineLog.stream.error("dropping an over-long stream-json line: \(bytes, privacy: .public) bytes")
            return .drift(.oversizedLine(bytes: bytes))
        }
    }

    // MARK: Routing

    /// One line → one message. The framer has already stripped a trailing
    /// `\r` and skipped blank lines, which are not drift.
    static func message(from line: Data) -> StreamJSONMessage {
        guard let parsed = try? JSONSerialization.jsonObject(with: line) else {
            return .drift(.invalidJSON(bytes: line.count))
        }
        guard let object = parsed as? [String: Any] else {
            return .drift(.notAnObject(bytes: line.count))
        }
        guard let type = object["type"] as? String, !type.isEmpty else {
            return .drift(.missingType(bytes: line.count))
        }

        let subtype = object["subtype"] as? String

        switch type {
        case "system":
            switch subtype {
            case "init": return initMessage(object)
            case "api_retry": return .apiRetry(apiRetry(object))
            case "status":
                return .status(StatusEvent(status: object["status"] as? String,
                                           permissionMode: object["permissionMode"] as? String))
            default: return .systemOther(subtype: subtype)
            }

        case "stream_event":
            return streamEvent(object)

        case "assistant":
            let message = object["message"] as? [String: Any]
            return .assistantMessage(
                AssistantMessage(model: message?["model"] as? String, text: textBlocks(message?["content"]),
                                 toolUses: toolUses(message?["content"]), messageID: message?["id"] as? String,
                                 blockTypes: blockTypes(message?["content"]))
            )

        case "user":
            // The CLI's echo of what went into the conversation: a tool's
            // result, or a note of its own (`[Request interrupted by user]`).
            let message = object["message"] as? [String: Any]
            return .user(UserLine(toolResults: toolResults(message?["content"], meta: object["tool_result_meta"])))

        case "control_cancel_request":
            // The CLI withdrawing a request it sent. The shape is the SDK's,
            // never captured (M8 review, P14).
            return .controlCancel(requestID: object["request_id"] as? String)

        case "result":
            return resultMessage(object)

        case "rate_limit_event":
            return .rateLimit(rateLimit(object["rate_limit_info"]))

        case "conversation_reset":
            return .conversationReset(newConversationID: object["new_conversation_id"] as? String)

        case "control_response":
            return controlResponse(object)

        case "control_request":
            // The inbound half of the router, keyed on `request.subtype`
            // (ENGINES §3.7). M8 types the two the act session answers —
            // `can_use_tool` and `elicitation` — and every other subtype stays
            // drift, which both the act session and a Read-mode engine end the
            // process for. A Read-mode engine refuses the typed two as well:
            // its recipe has no tool, no server and no permission host, so
            // either one means the recipe no longer holds.
            let request = object["request"] as? [String: Any]
            let requestID = object["request_id"] as? String
            switch request?["subtype"] as? String {
            case "can_use_tool":
                return .permissionRequest(permissionRequest(request ?? [:], requestID: requestID))
            case "elicitation":
                return .elicitation(ElicitationRequest(
                    requestID: requestID,
                    serverName: request?["mcp_server_name"] as? String,
                    mode: request?["mode"] as? String
                ))
            case let other:
                return .drift(.unknownControlSubtype(direction: .request, subtype: other))
            }

        default:
            // Forward-compatible ignore path (ENGINES S21): `tombstone`,
            // `api_metrics`, `refusal_continuation`, and whatever 2.1.279
            // adds.
            return .ignored(type: type, subtype: subtype)
        }
    }

    // MARK: Act mode's shapes (M8, `StreamJSONActMessages.swift`)

    /// `can_use_tool`'s routing fields, its input and its reason fields — and
    /// nothing a server wrote: no `display_name`, `title` or `description`,
    /// no `permission_suggestions`.
    private static func permissionRequest(_ request: [String: Any], requestID: String?) -> PermissionRequest {
        let server = request["mcp_server"] as? [String: Any]
        var reasons: [String: JSONValue] = [:]
        for key in PermissionRequest.reasonKeys {
            guard let raw = request[key], let value = JSONValue(foundation: raw) else { continue }
            reasons[key] = value
        }
        return PermissionRequest(
            requestID: requestID,
            toolName: request["tool_name"] as? String,
            toolUseID: request["tool_use_id"] as? String,
            serverName: server?["name"] as? String,
            serverSource: server?["source"] as? String,
            input: request["input"].flatMap { JSONValue(foundation: $0) },
            keys: Set(request.keys),
            reasonFields: reasons
        )
    }

    /// The `tool_use` blocks of an `assistant` message's content.
    private static func toolUses(_ any: Any?) -> [ToolUse] {
        guard let blocks = any as? [Any] else { return [] }
        return blocks.compactMap { block in
            guard let object = block as? [String: Any], object["type"] as? String == "tool_use" else { return nil }
            return ToolUse(id: object["id"] as? String, name: object["name"] as? String,
                           input: object["input"].flatMap { JSONValue(foundation: $0) })
        }
    }

    /// The `tool_result` blocks of a `user` line's content. A result's
    /// `content` is a string (a denial, measured) or a list of text blocks
    /// (a success, measured).
    private static func toolResults(_ any: Any?, meta: Any?) -> [ToolResult] {
        guard let blocks = any as? [Any] else { return [] }
        // The CLI's note on each call, by id, beside the content (L2).
        var kinds: [String: String] = [:]
        for entry in meta as? [Any] ?? [] {
            guard let entry = entry as? [String: Any], let id = entry["id"] as? String,
                  let kind = entry["non_execution_kind"] as? String else { continue }
            kinds[id] = kind
        }
        return blocks.compactMap { block in
            guard let object = block as? [String: Any], object["type"] as? String == "tool_result" else {
                return nil
            }
            let content = object["content"]
            let text: String? = if let string = content as? String {
                string
            } else if content is [Any] {
                textBlocks(content)
            } else {
                nil
            }
            let toolUseID = object["tool_use_id"] as? String
            return ToolResult(toolUseID: toolUseID, isError: object["is_error"] as? Bool, text: text,
                              nonExecutionKind: toolUseID.flatMap { kinds[$0] })
        }
    }

    /// `mcp_servers`: entries as objects (`{name, status, source}`, 2.1.278
    /// and 2.1.323), or bare names. Only those three keys are read, and
    /// `source` only as a closed word. `nil` — the init does not decode — for
    /// a missing key or a value that is not an array. An entry of any other
    /// shape — an object with no string `name`, a number — is still an entry
    /// (CR-3): it is kept as one named `""`, which no profile declares, so it
    /// fails G1 and the act invariant as a server. A key a later CLI adds to
    /// an entry is never read.
    private static func serverEntries(_ any: Any?) -> [MCPServerEntry]? {
        guard let array = any as? [Any] else { return nil }
        var entries: [MCPServerEntry] = []
        entries.reserveCapacity(array.count)
        for element in array {
            if let name = element as? String {
                entries.append(MCPServerEntry(name: name, status: nil, source: nil))
            } else if let object = element as? [String: Any], let name = object["name"] as? String {
                // `source` becomes a closed word here and the wire's value is
                // dropped: it is never kept (`MCPServerEntry.closedSource`).
                entries.append(MCPServerEntry(name: name, status: object["status"] as? String,
                                              source: MCPServerEntry.closedSource(object["source"])))
            } else {
                entries.append(MCPServerEntry(name: "", status: nil, source: nil))
            }
        }
        return entries
    }

    /// `tools`: strings on every captured version. `nil` — the init does not
    /// decode — for a missing key or a value that is not an array. An entry
    /// of another shape is still an entry (CR-3): an object's string `name`,
    /// else `""` — counted, so it fails G1, and never learned, since no name
    /// check passes `""`.
    private static func toolEntries(_ any: Any?) -> [String]? {
        guard let array = any as? [Any] else { return nil }
        return array.map { element in
            if let name = element as? String { return name }
            return (element as? [String: Any])?["name"] as? String ?? ""
        }
    }

    /// The `type` of each block of a message's `content`; empty for a bare
    /// string, which is text.
    private static func blockTypes(_ any: Any?) -> [String?] {
        guard let blocks = any as? [Any] else { return [] }
        return blocks.map { ($0 as? [String: Any])?["type"] as? String }
    }

    /// How many entries a list or an object holds, as `memory_paths` is
    /// counted: 0 when absent, one for any other value.
    private static func entryCount(_ any: Any?) -> Int {
        memoryPathCount(any)
    }

    /// `plugins`: strings (2.1.278) or objects `{name, path, source}`
    /// (2.1.323), in any mix. Of an object only `source` and whether `path`
    /// is the word `builtin` are read — and `name` only for a built-in that
    /// lists no `source`, tried as `<name>@builtin` (`InitPlugin.reading`,
    /// CR-4) — never the path, which for an installed plugin is a folder on
    /// the user's disk. `nil` — the init does not decode — for a missing key
    /// or a value that is not an array; an entry of any other shape is
    /// counted as one that is not a built-in (CR-3).
    private static func pluginEntries(_ any: Any?) -> [InitPlugin]? {
        guard let array = any as? [Any] else { return nil }
        var entries: [InitPlugin] = []
        entries.reserveCapacity(array.count)
        for element in array {
            if let object = element as? [String: Any] {
                entries.append(InitPlugin.reading(object))
            } else {
                // A string (2.1.278's shape) or anything else: an entry all
                // the same (CR-3), never a built-in a respawn turns off.
                entries.append(.named)
            }
        }
        return entries
    }

    /// Whether a value holds anything: absent, `null`, an empty list and an
    /// empty object hold nothing; everything else — a list of any entries, an
    /// object with keys, a string, a number — holds something.
    private static func holdsSomething(_ any: Any?) -> Bool {
        switch any {
        case nil, is NSNull: false
        case let array as [Any]: !array.isEmpty
        case let object as [String: Any]: !object.isEmpty
        default: true
        }
    }

    /// How many entries `memory_paths` holds, never the paths.
    private static func memoryPathCount(_ any: Any?) -> Int {
        switch any {
        case nil, is NSNull: 0
        case let object as [String: Any]: object.count
        case let array as [Any]: array.count
        default: 1
        }
    }

    // MARK: Per-type decoding

    private static func initMessage(_ object: [String: Any]) -> StreamJSONMessage {
        // Whether `tools` or `mcp_servers` holds anything at all, of any
        // shape: an `init` that fails to decode with a tool or a server in it
        // is a safety refusal, never "Claude Code changed" (the review of
        // 2026-11-17; `ProtocolDrift.undecodableInit`).
        let listsToolOrServer = holdsSomething(object["tools"]) || holdsSomething(object["mcp_servers"])
        func undecodable(_ reason: String) -> StreamJSONMessage {
            .drift(.undecodableInit(reason: reason, listsToolOrServer: listsToolOrServer))
        }
        // `tools`, `mcp_servers` and `plugins` are **required**. An
        // optional-with-default would pass the G1 assertion on a CLI version
        // that simply stopped emitting the key — a fail-open on a hard rule
        // (ENGINES §3.4). A missing one is drift, and drift is a refusal.
        guard let tools = toolEntries(object["tools"]) else {
            return undecodable("tools missing or not an array")
        }
        // Entries are objects on 2.1.278 (`{name, status, source}`, ENGINES
        // §4e F5); a bare name is read too. Only the three keys are decoded:
        // a `url`, an `id` or a `config` a later CLI might add is never read.
        guard let servers = serverEntries(object["mcp_servers"]) else {
            return undecodable("mcp_servers missing or not an array")
        }
        // Strings on 2.1.278, objects on 2.1.323 (ENGINES §4f); either way
        // every entry is kept, so any entry at all fails the invariants.
        guard let plugins = pluginEntries(object["plugins"]) else {
            return undecodable("plugins missing or not an array")
        }

        return .initialized(
            InitEvent(
                sessionID: object["session_id"] as? String,
                model: object["model"] as? String,
                cliVersion: object["claude_code_version"] as? String,
                apiKeySource: object["apiKeySource"] as? String,
                tools: tools,
                mcpServers: servers.map(\.name),
                plugins: plugins,
                // Optional by design: 2.1.278 emits it conditionally, and an
                // absent array means "nothing advertised", not an error.
                capabilities: stringArray(object["capabilities"]) ?? [],
                servers: servers,
                permissionMode: object["permissionMode"] as? String,
                cwd: object["cwd"] as? String,
                memoryPathCount: memoryPathCount(object["memory_paths"]),
                skillCount: entryCount(object["skills"]),
                agentCount: entryCount(object["agents"])
            )
        )
    }

    private static func streamEvent(_ object: [String: Any]) -> StreamJSONMessage {
        guard let event = object["event"] as? [String: Any] else {
            return .streamEventIgnored(eventType: nil, deltaType: nil)
        }
        let eventType = event["type"] as? String

        switch eventType {
        case "content_block_delta":
            let delta = event["delta"] as? [String: Any]
            let deltaType = delta?["type"] as? String
            switch deltaType {
            case "text_delta":
                guard let text = delta?["text"] as? String else {
                    return .streamEventIgnored(eventType: eventType, deltaType: deltaType)
                }
                return .textDelta(text)
            case "thinking_delta":
                guard let text = delta?["thinking"] as? String ?? delta?["text"] as? String else {
                    return .streamEventIgnored(eventType: eventType, deltaType: deltaType)
                }
                return .thinkingDelta(text)
            default:
                // `signature_delta` and anything later. Never user-visible.
                return .streamEventIgnored(eventType: eventType, deltaType: deltaType)
            }

        case "message_start":
            let message = event["message"] as? [String: Any]
            return .messageStart(model: message?["model"] as? String)

        case "content_block_start":
            let block = event["content_block"] as? [String: Any]
            return .contentBlockStart(blockType: block?["type"] as? String)

        case "message_stop":
            return .messageStop

        default:
            return .streamEventIgnored(eventType: eventType, deltaType: nil)
        }
    }

    private static func resultMessage(_ object: [String: Any]) -> StreamJSONMessage {
        // Everything here is optional on purpose — including `result` itself,
        // which an interrupted turn omits entirely (ENGINES §4a L6). The only
        // way this line fails to decode is if it is not an object, which the
        // caller has already established.
        .result(
            ResultEvent(
                subtype: object["subtype"] as? String,
                isError: object["is_error"] as? Bool ?? false,
                text: object["result"] as? String,
                usage: usage(object["usage"]),
                localCommand: object["local_command"] as? String,
                numTurns: int(object["num_turns"]),
                durationAPIMilliseconds: int(object["duration_api_ms"]),
                durationMilliseconds: int(object["duration_ms"]),
                terminalReason: object["terminal_reason"] as? String
            )
        )
    }

    private static func rateLimit(_ any: Any?) -> RateLimitEvent {
        let info = any as? [String: Any] ?? [:]
        let windows = info["unifiedWindows"] as? [String: Any]
        return RateLimitEvent(
            status: info["status"] as? String,
            rateLimitType: info["rateLimitType"] as? String,
            resetsAt: date(info["resetsAt"]),
            fiveHour: window(windows?["five_hour"]),
            sevenDay: window(windows?["seven_day"])
        )
    }

    private static func window(_ any: Any?) -> RateLimitEvent.Window? {
        guard let object = any as? [String: Any] else { return nil }
        return RateLimitEvent.Window(
            utilization: double(object["utilization"]),
            resetsAt: date(object["resetsAt"])
        )
    }

    private static func apiRetry(_ object: [String: Any]) -> APIRetryEvent {
        APIRetryEvent(
            attempt: int(object["attempt"]),
            maxRetries: int(object["max_retries"]),
            retryDelayMilliseconds: int(object["retry_delay_ms"]),
            errorStatus: int(object["error_status"]),
            error: APIRetryEvent.Reason(wire: object["error"] as? String)
        )
    }

    private static func controlResponse(_ object: [String: Any]) -> StreamJSONMessage {
        guard let response = object["response"] as? [String: Any] else {
            return .drift(.unknownControlSubtype(direction: .response, subtype: nil))
        }
        let requestID = response["request_id"] as? String

        // Keyed on `response.subtype`, with the explicit unknown branch. This
        // is the shape ENGINES §3.7 asks for; `interrupt` is one subtype of
        // many that may arrive over the channel's life.
        switch response["subtype"] as? String {
        case "success":
            let body = response["response"] as? [String: Any]
            return .controlResponse(
                .success(requestID: requestID, stillQueued: stringArray(body?["still_queued"]) ?? [])
            )
        case "error":
            let message = response["error"] as? String ?? response["message"] as? String
            return .controlResponse(.failure(requestID: requestID, message: message))
        case let other:
            return .drift(.unknownControlSubtype(direction: .response, subtype: other))
        }
    }

    // MARK: Primitives

    private static func stringArray(_ any: Any?) -> [String]? {
        guard let array = any as? [Any] else { return nil }
        var strings: [String] = []
        strings.reserveCapacity(array.count)
        for element in array {
            guard let string = element as? String else { return nil }
            strings.append(string)
        }
        return strings
    }

    private static func textBlocks(_ any: Any?) -> String {
        // `content` is an array of blocks; a CLI-authored message may use a
        // bare string instead, so both are accepted.
        if let string = any as? String { return string }
        guard let blocks = any as? [Any] else { return "" }
        var text = ""
        for block in blocks {
            guard let object = block as? [String: Any],
                  object["type"] as? String == "text",
                  let part = object["text"] as? String
            else { continue }
            text += part
        }
        return text
    }

    private static func usage(_ any: Any?) -> Usage? {
        guard let object = any as? [String: Any] else { return nil }
        let input = int(object["input_tokens"])
        let output = int(object["output_tokens"])
        let cacheRead = int(object["cache_read_input_tokens"])
        if input == nil, output == nil, cacheRead == nil { return nil }
        return Usage(inputTokens: input, outputTokens: output, cacheReadTokens: cacheRead)
    }

    private static func int(_ any: Any?) -> Int? {
        switch any {
        case let value as Int: value
        case let value as NSNumber: value.intValue
        case let value as Double: Int(value)
        default: nil
        }
    }

    private static func double(_ any: Any?) -> Double? {
        switch any {
        case let value as Double: value
        case let value as NSNumber: value.doubleValue
        case let value as Int: Double(value)
        default: nil
        }
    }

    /// Epoch **seconds** on the wire (`resetsAt: 1789862400`, ENGINES §4a L9).
    private static func date(_ any: Any?) -> Date? {
        guard let seconds = double(any) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }
}
