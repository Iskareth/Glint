//  CodexConformance.swift — does a JSON-RPC line conform to the pinned codex
//  0.155.1 schema?
//
//  The protocol-drift test's other half (ENGINES §4.6 item 2, G11). The
//  Codex engine's tests use it to check every line its encoders write, and
//  every line its fake app-server says, against what the binary itself
//  declared (`Tools/fixtures/codex-schema/0.155.1/`, pinned by
//  `SchemaPinTests`). Each check returns the ways a line fails — empty when
//  it conforms — so a test can print them:
//
//      #expect(CodexConformance.outboundRequest(line) == [])
//
//  A line is checked twice: against the JSON-RPC envelope it must be
//  (`JSONRPCRequest.json` and its siblings), then against the schema that
//  says what may be inside it (`ClientRequest.json`, `ServerNotification.json`,
//  a method's `…Response.json`). Lines **Glint writes** are held to three
//  more rules than the schema states:
//  - no member beyond the envelope's own, so a `"jsonrpc"` member — absent
//    from every 0.155.1 envelope, and JSONRPCOutbound's pinned choice —
//    cannot creep back in unnoticed;
//  - no member any schema leaves undeclared (`SchemaValidator`'s
//    `closedObjects`): the schema almost never closes an object, and the
//    server ignores what it does not know (INFERRED), so a misspelled
//    `ephemeral` or `approvalPolicy` would pass the schema's letter and be
//    dropped on the wire — the fail-open ENGINES §5.2 Q6 (b) counts as a
//    failure;
//  - a request names one of the methods Glint calls: `responseSchemas` is
//    also the client-method allowlist, so `command/exec` or
//    `mcpServer/tool/call` — real methods, which ClientRequest.json accepts —
//    fail here (PLAN §3.9, §11: no act-mode path in v1).
//  Lines the server writes are read open, as draft-07 reads them: a newer
//  member is the server's business, not drift.
//
//  The method → response-file tables below are the one place the test target
//  names Codex methods; the schema has no link from a request to its
//  response, so the pairing is read from the files' names and recorded here.

import Foundation
import GlintCore
@testable import GlintEngines

enum CodexConformance {
    /// The response schema for each client method the engine calls
    /// (`ClientRequest.json` names the method; this names its answer). Also
    /// the allowlist: a request for any other method fails
    /// `outboundRequest`.
    static let responseSchemas: [String: String] = [
        "initialize": "v1/InitializeResponse.json",
        "thread/start": "v2/ThreadStartResponse.json",
        "turn/start": "v2/TurnStartResponse.json",
        "turn/interrupt": "v2/TurnInterruptResponse.json",
        "thread/unsubscribe": "v2/ThreadUnsubscribeResponse.json",
        "model/list": "v2/ModelListResponse.json",
        "account/read": "v2/GetAccountResponse.json",
        "account/login/start": "v2/LoginAccountResponse.json",
        "account/login/cancel": "v2/CancelLoginAccountResponse.json",
        "account/rateLimits/read": "v2/GetAccountRateLimitsResponse.json",
        "config/read": "v2/ConfigReadResponse.json",
        "configRequirements/read": "v2/ConfigRequirementsReadResponse.json",
        "experimentalFeature/list": "v2/ExperimentalFeatureListResponse.json",
        "mcpServerStatus/list": "v2/ListMcpServerStatusResponse.json",
        "skills/list": "v2/SkillsListResponse.json",
        "hooks/list": "v2/HooksListResponse.json",
        "app/list": "v2/AppsListResponse.json",
        "app/installed": "v2/AppsInstalledResponse.json",
        "plugin/installed": "v2/PluginInstalledResponse.json",
    ]

    /// The answer schema for each request the server may send
    /// (`ServerRequest.json`). Glint refuses them all (PLAN §3.9, §4.4); a
    /// refusal that is a result rather than an error must still be one the
    /// server can read.
    static let answerSchemas: [String: String] = [
        "item/commandExecution/requestApproval": "CommandExecutionRequestApprovalResponse.json",
        "item/fileChange/requestApproval": "FileChangeRequestApprovalResponse.json",
        "item/tool/requestUserInput": "ToolRequestUserInputResponse.json",
        "mcpServer/elicitation/request": "McpServerElicitationRequestResponse.json",
        "item/permissions/requestApproval": "PermissionsRequestApprovalResponse.json",
        "item/tool/call": "DynamicToolCallResponse.json",
        "account/chatgptAuthTokens/refresh": "ChatgptAuthTokensRefreshResponse.json",
        "attestation/generate": "AttestationGenerateResponse.json",
        "applyPatchApproval": "ApplyPatchApprovalResponse.json",
        "execCommandApproval": "ExecCommandApprovalResponse.json",
    ]

    // MARK: - Lines Glint writes

    /// A request Glint writes: one newline-terminated line, a request
    /// envelope with nothing more, one of the methods Glint calls
    /// (`responseSchemas`), and only the params that method declares.
    static func outboundRequest(_ line: String) async -> [String] {
        guard let value = outboundValue(line) else { return [notOneLine(line)] }
        var problems = extraMembers(value, allowed: ["id", "method", "params", "trace"])
        if let method = value["method"]?.stringValue, responseSchemas[method] == nil {
            problems.append("`\(method)` is not a method Glint calls (`responseSchemas`; PLAN §3.9)")
        }
        problems += await failures(value, "JSONRPCRequest.json", label: "envelope", closed: true)
        problems += await failures(value, "ClientRequest.json", label: "ClientRequest", closed: true)
        return problems
    }

    /// A notification Glint writes: `ClientNotification.json` (in 0.155.1,
    /// `initialized` alone).
    static func outboundNotification(_ line: String) async -> [String] {
        guard let value = outboundValue(line) else { return [notOneLine(line)] }
        var problems = extraMembers(value, allowed: ["method", "params"])
        problems += await failures(value, "JSONRPCNotification.json", label: "envelope", closed: true)
        problems += await failures(value, "ClientNotification.json", label: "ClientNotification", closed: true)
        return problems
    }

    /// Glint's answer to the server's request `method`: an error envelope,
    /// or a response whose result that method's answer schema accepts.
    static func answer(_ line: String, toServerRequest method: String) async -> [String] {
        guard let value = outboundValue(line) else { return [notOneLine(line)] }
        if value["error"] != nil {
            let envelope = await failures(value, "JSONRPCError.json", label: "envelope", closed: true)
            return extraMembers(value, allowed: ["id", "error"]) + envelope
        }
        guard let file = answerSchemas[method] else { return ["no answer schema is pinned for \(method)"] }
        var problems = extraMembers(value, allowed: ["id", "result"])
        problems += await failures(value, "JSONRPCResponse.json", label: "envelope", closed: true)
        if let result = value["result"] {
            problems += await failures(result, file, label: "result", path: "/result", closed: true)
        }
        return problems
    }

    // MARK: - Lines the server writes

    /// A notification from the server: `ServerNotification.json`, which also
    /// allows `emittedAtMs` on every one.
    static func inboundNotification(_ line: String) async -> [String] {
        guard let value = inboundValue(line) else { return [notOneObject(line)] }
        let envelope = await failures(value, "JSONRPCNotification.json", label: "envelope")
        return envelope + (await failures(value, "ServerNotification.json", label: "ServerNotification"))
    }

    /// A request from the server — what a fake app-server sends to provoke a
    /// refusal: `ServerRequest.json`.
    static func inboundServerRequest(_ line: String) async -> [String] {
        guard let value = inboundValue(line) else { return [notOneObject(line)] }
        let envelope = await failures(value, "JSONRPCRequest.json", label: "envelope")
        return envelope + (await failures(value, "ServerRequest.json", label: "ServerRequest"))
    }

    /// The server's answer to Glint's call `method`: an error envelope, or a
    /// response whose result is that method's response schema — never both,
    /// which the schema's envelopes do not forbid but the decoder refuses as
    /// drift (`JSONRPCDecoder`), so a fake that sent one would test nothing.
    static func response(_ line: String, to method: String) async -> [String] {
        guard let value = inboundValue(line) else { return [notOneObject(line)] }
        switch (value["result"] != nil, value["error"] != nil) {
        case (true, true):
            return ["both `result` and `error`: not one answer"]
        case (false, true):
            return await failures(value, "JSONRPCError.json", label: "envelope")
        default:
            break
        }
        guard let file = responseSchemas[method] else { return ["no response schema is pinned for \(method)"] }
        var problems = await failures(value, "JSONRPCResponse.json", label: "envelope")
        if let result = value["result"] { problems += await failures(result, file, label: "result", path: "/result") }
        return problems
    }

    // MARK: - The machinery

    /// A line Glint writes is exactly one line — a newline at its end, none
    /// before (`JSONRPCOutbound`) — holding one JSON object.
    private static func outboundValue(_ line: String) -> JSONValue? {
        guard line.hasSuffix("\n"), line.utf8.filter({ $0 == 0x0A }).count == 1 else { return nil }
        return object(String(line.dropLast()))
    }

    /// A line the server writes may come with or without its newline (a
    /// fixture file, a test literal), but is still one line and one object.
    private static func inboundValue(_ line: String) -> JSONValue? {
        let body = line.hasSuffix("\n") ? String(line.dropLast()) : line
        guard !body.contains("\n") else { return nil }
        return object(body)
    }

    private static func object(_ text: String) -> JSONValue? {
        guard let value = JSONValue(parsing: text), case .object = value else { return nil }
        return value
    }

    private static func notOneLine(_ line: String) -> String {
        "not one newline-terminated line holding a JSON object (\(line.utf8.count) bytes)"
    }

    private static func notOneObject(_ line: String) -> String {
        "not one line holding a JSON object (\(line.utf8.count) bytes)"
    }

    private static func extraMembers(_ value: JSONValue, allowed: Set<String>) -> [String] {
        (value.objectValue?.keys.sorted() ?? []).filter { !allowed.contains($0) }
            .map { "member `\($0)` is not part of the 0.155.1 envelope" }
    }

    /// `closed`: refuse members the schema leaves undeclared — for lines
    /// Glint writes only (the file header).
    private static func failures(
        _ value: JSONValue, _ file: String, label: String, path prefix: String = "", closed: Bool = false
    ) async -> [String] {
        guard let validator = await PinnedSchemas.validator(file) else { return ["\(file) could not be loaded"] }
        return await validator.failures(of: value, closedObjects: closed).map { failure in
            let location = prefix + failure.path
            return "\(label): \(location.isEmpty ? "/" : location): \(failure.reason)"
        }
    }
}

/// The pinned schema files, each read and parsed **once** per test run, off
/// the concurrency pool (`SchemaValidator.offPool`).
///
/// Once, because a cache that loads on a miss lets ten tests that start
/// together each parse their own copy of a 200 KB union file — the load
/// that pushed a timing-sensitive test elsewhere in the package past its
/// margin. The first caller starts the load; everyone else awaits it.
enum PinnedSchemas {
    static func validator(_ file: String) async -> SchemaValidator? {
        await loads.validator(file)
    }

    /// How many times `file` has been read and parsed in this run: never
    /// more than once.
    static func loadCount(of file: String) async -> Int {
        await loads.count(of: file)
    }

    private static let loads = Loads()

    private actor Loads {
        private var started: [String: Task<SchemaValidator?, Never>] = [:]
        private var counts: [String: Int] = [:]

        func validator(_ file: String) async -> SchemaValidator? {
            // Looked up and recorded with no `await` between: two callers
            // can never both start a load (CLAUDE.md pattern 5).
            if let load = started[file] { return await load.value }
            let load = Task { await SchemaValidator.load(CodexSchema.directory.appending(path: file)) }
            started[file] = load
            counts[file, default: 0] += 1
            return await load.value
        }

        func count(of file: String) -> Int { counts[file, default: 0] }
    }
}
