//  CodexProtocol.swift — what Glint says to `codex app-server`, and how it
//  reads what comes back.
//
//  Every shape here is the pinned 0.155.1 schema's (`Tools/fixtures/
//  codex-schema/0.155.1/`, ENGINES §4.8), not the older docs': the delta is
//  `delta`, `turn/interrupt` needs a `turnId`, `thread/start` has no
//  `disabledPluginIds`. The tests hold every line built here to the schema
//  with its objects closed and its methods allow-listed
//  (`CodexConformance`), so a misspelled safety param — which the server
//  would ignore and leave at its default — fails a test instead of the wire.
//
//  The builders are typed so a forbidden variant cannot be built at all:
//  there is no way to ask for an API-key sign-in, a tool, a structured
//  output, a writable sandbox or a looser approval policy from here
//  (PLAN §3.9, §5, §11).

import Foundation
import GlintCore

enum CodexProtocol {
    // MARK: - Methods Glint calls

    /// The client methods, by name. `CodexConformance.responseSchemas` is the
    /// test-side allow-list these must stay within.
    enum Method {
        static let initialize = "initialize"
        static let initialized = "initialized"
        static let configRequirementsRead = "configRequirements/read"
        static let configRead = "config/read"
        static let skillsList = "skills/list"
        static let hooksList = "hooks/list"
        static let pluginInstalled = "plugin/installed"
        static let accountRead = "account/read"
        static let modelList = "model/list"
        static let threadStart = "thread/start"
        static let experimentalFeatureList = "experimentalFeature/list"
        static let mcpServerStatusList = "mcpServerStatus/list"
        static let appInstalled = "app/installed"
        static let turnStart = "turn/start"
        static let turnInterrupt = "turn/interrupt"
        static let threadUnsubscribe = "thread/unsubscribe"
        static let rateLimitsRead = "account/rateLimits/read"
        static let loginStart = "account/login/start"
        static let loginCancel = "account/login/cancel"
    }

    // MARK: - Params

    /// `clientInfo` names Glint; `experimentalApi` stays off, so the server
    /// speaks exactly the stable surface the schema pins. Attestation and
    /// notification opt-outs are left at their defaults (off, none): no
    /// tripwire may be opted out of.
    static func initialize(clientVersion: String) -> JSONValue {
        [
            "clientInfo": ["name": "glint", "title": "Glint", "version": .string(clientVersion)],
            "capabilities": ["experimentalApi": false],
        ]
    }

    /// The effective config as seen from Glint's cwd, with every layer it
    /// came from (`ConfigReadParams`).
    static func configRead(cwd: URL) -> JSONValue {
        ["cwd": .string(cwd.path), "includeLayers": true]
    }

    /// `skills/list`, `hooks/list` and `plugin/installed` for Glint's cwd
    /// alone.
    static func cwds(_ cwd: URL) -> JSONValue {
        ["cwds": [.string(cwd.path)]]
    }

    /// Never a token refresh: `refreshToken` asks Codex to refresh one, and
    /// a status check has no business doing that.
    static let accountRead: JSONValue = ["refreshToken": false]

    static func modelList(cursor: String?) -> JSONValue {
        var params: [String: JSONValue] = ["includeHidden": false]
        if let cursor { params["cursor"] = .string(cursor) }
        return .object(params)
    }

    /// PLAN §4.4: read-only, approvals routed to Glint — which refuses every
    /// one — reviewed by the user (never a reviewing subagent), ephemeral,
    /// in the empty cwd, with Glint's system prompt as developer
    /// instructions (never base instructions, U3). `model` is omitted for
    /// the server's own default.
    static func threadStart(cwd: URL, developerInstructions: String, model: String?) -> JSONValue {
        var params: [String: JSONValue] = [
            "sandbox": "read-only",
            "approvalPolicy": "untrusted",
            "approvalsReviewer": "user",
            "ephemeral": true,
            "cwd": .string(cwd.path),
            "developerInstructions": .string(developerInstructions),
        ]
        if let model { params["model"] = .string(model) }
        return .object(params)
    }

    /// The turn's input — each screenshot, then the text — and, where the
    /// model advertises it, the effort. Nothing else: every other
    /// `turn/start` field overrides the thread's settings "for this turn and
    /// subsequent turns" (the schema), and Glint never sends one.
    static func turnStart(threadID: String, text: String, images: [ImageAttachment] = [],
                          effort: String?) -> JSONValue
    {
        let input = images.map(TurnInput.image) + [TurnInput.text(text)]
        var params: [String: JSONValue] = [
            "threadId": .string(threadID),
            "input": .array(input.map(\.json)),
        ]
        if let effort { params["effort"] = .string(effort) }
        return .object(params)
    }

    /// The only two inputs Glint sends: text, and a screenshot held in memory.
    ///
    /// Typed so nothing else can be said: the schema's `UserInput` also
    /// names inputs that point at a file on disk, audio, skills and mentions,
    /// and none of them has a case here. A screenshot is never a path — the
    /// capture is never written to disk, not even as a temporary file (PLAN
    /// §3.11) — so it goes as the schema's `ImageUserInput`, a base64 data
    /// URL built from the attachment's bytes, which can only come from an
    /// `ImageAttachment`.
    enum TurnInput {
        case text(String)
        case image(ImageAttachment)

        /// How much detail the model may spend on a screenshot. `high`:
        /// small UI text must stay legible. `original` against it on a dense
        /// capture is an owner check (lane E); `auto` and `low` are never
        /// sent.
        static let imageDetail = "high"

        var json: JSONValue {
            switch self {
            case let .text(text):
                ["type": "text", "text": .string(text)]
            case let .image(image):
                ["type": "image", "url": .string(image.dataURL), "detail": .string(Self.imageDetail)]
            }
        }
    }

    static func turnInterrupt(threadID: String, turnID: String) -> JSONValue {
        ["threadId": .string(threadID), "turnId": .string(turnID)]
    }

    static func threadOnly(_ threadID: String) -> JSONValue {
        ["threadId": .string(threadID)]
    }

    static func experimentalFeatures(threadID: String, cursor: String?) -> JSONValue {
        var params: [String: JSONValue] = ["threadId": .string(threadID)]
        if let cursor { params["cursor"] = .string(cursor) }
        return .object(params)
    }

    /// Tools and auth only: the inventory is what is asserted empty, and the
    /// resources a server lists would only cost time.
    static func mcpServerStatus(threadID: String, cursor: String?) -> JSONValue {
        var params: [String: JSONValue] = ["threadId": .string(threadID), "detail": "toolsAndAuthOnly"]
        if let cursor { params["cursor"] = .string(cursor) }
        return .object(params)
    }

    /// An act's listing (the build plan's X0.4): the full inventory, so the
    /// apps' resources are counted (DC10). They are never read.
    static func actMcpServerStatus(threadID: String, cursor: String?) -> JSONValue {
        var params: [String: JSONValue] = ["threadId": .string(threadID), "detail": "full"]
        if let cursor { params["cursor"] = .string(cursor) }
        return .object(params)
    }

    /// The schema's own words: "for background usage polls". Never
    /// `supportsLunaReserve`, which lets the backend record an experiment
    /// exposure.
    static let rateLimitsRead: JSONValue = ["excludeResetCreditDetails": true]

    /// The two sign-ins Glint can start (THREAT-MODEL T6): Codex's own
    /// browser sign-in, first since 2026-11-29, and the device code as the
    /// fallback. The API-key and token variants of the same request cannot be
    /// built here.
    static func loginStart(_ method: SignInMethod) -> JSONValue {
        switch method {
        case .browser: browserLogin
        case .deviceCode: deviceCodeLogin
        }
    }

    /// The browser sign-in, as `codex login` and the Codex app start it: the
    /// type alone. The schema's `appBrand`, `codexStreamlinedLogin` and
    /// `useHostedLoginSuccessPage` are left out — none is measured, and each
    /// would change the page or where it ends (ENGINES §4.2).
    static let browserLogin: JSONValue = ["type": "chatgpt"]

    static let deviceCodeLogin: JSONValue = ["type": "chatgptDeviceCode"]

    static func loginCancel(loginID: String) -> JSONValue {
        ["loginId": .string(loginID)]
    }

    // MARK: - What the server asks

    /// Glint's answer to each request the server may send
    /// (`ServerRequest.json`): its typed refusal where the schema has one —
    /// cancel, decline, abort, a failed tool call; never an approval — and
    /// JSON-RPC's "Method not found" where it has none: an empty grant or an
    /// empty answer would be a reply, not a refusal. Synchronous, so the
    /// connection answers each request exactly once, at once
    /// (`JSONRPCConnection`); the engine then treats the request itself as
    /// a tripwire (THREAT-MODEL T19).
    @Sendable
    static func answer(_ request: JSONRPCRequest) -> JSONRPCAnswer {
        switch request.method {
        case "item/commandExecution/requestApproval", "item/fileChange/requestApproval":
            // "The turn will also be immediately interrupted" (the schema).
            .result(["decision": "cancel"])
        case "mcpServer/elicitation/request":
            .result(["action": "decline"])
        case "applyPatchApproval", "execCommandApproval":
            .result(["decision": "abort"])
        case "item/tool/call":
            .result(["success": false, "contentItems": []])
        default:
            // item/tool/requestUserInput, item/permissions/requestApproval,
            // account/chatgptAuthTokens/refresh, attestation/generate, and
            // anything the schema does not name.
            .methodNotFound
        }
    }

    // MARK: - What the server says

    /// The item types a text-only turn produces. Anything else on an
    /// `item/started` or `item/completed` is a tool, a plan, a hook or a
    /// review — the T19 tripwire.
    static let allowedItemTypes: Set<String> = ["userMessage", "agentMessage", "reasoning", "contextCompaction"]

    /// Notifications that only a tool, a hook, an approval, MCP activity or a
    /// method Glint never calls produce (m4-protocol §7.4; THREAT-MODEL T19).
    /// Any of them ends the turn as an invariant failure.
    static let tripwireMethods: Set<String> = [
        "hook/started", "hook/completed",
        "turn/plan/updated", "turn/diff/updated", "item/plan/delta",
        "mcpServer/startupStatus/updated", "mcpServer/oauthLogin/completed", "mcpServer/event/stream/notification",
        "item/autoApprovalReview/started", "item/autoApprovalReview/completed",
        "autoApprovalReview/strictReviewRequired", "guardianWarning",
        "command/exec/outputDelta", "process/outputDelta", "process/exited", "fs/changed",
    ]

    /// Whole families: every notification about a command, a file change, an
    /// MCP tool call or a realtime session.
    static let tripwirePrefixes = [
        "item/commandExecution/", "item/fileChange/", "item/mcpToolCall/", "hook/", "thread/realtime/",
    ]

    static func isTripwire(_ method: String) -> Bool {
        tripwireMethods.contains(method) || tripwirePrefixes.contains { method.hasPrefix($0) }
    }

    // MARK: - The act's profile (the ChatGPT act build plan's X0.5)

    // One table, switched by profile. `.read` is read mode's rows exactly —
    // the three functions above, which the read engine calls directly — and
    // `.act` changes only what an act must read itself.

    /// The item types `profile` reads as its own. An act adds `mcpToolCall`,
    /// which `CodexActItemClass` classifies before anything else reads it.
    static func allowedItemTypes(profile: CodexLearn.Profile) -> Set<String> {
        switch profile {
        case .read: allowedItemTypes
        case .act: allowedItemTypes.union([CodexActWire.Item.type])
        }
    }

    /// The notifications an act reads itself instead of tripping on: a
    /// call's progress (the ledger's evidence) and a startup status
    /// (`CodexActNotice`: `codex_apps` starting, or its catalogue moving;
    /// any other server is still a tripwire).
    static let actRoutedMethods: Set<String> = [
        CodexActWire.Item.progressMethod, CodexActWire.CatalogueSignal.startupStatusUpdated,
    ]

    static func isTripwire(_ method: String, profile: CodexLearn.Profile) -> Bool {
        switch profile {
        case .read: isTripwire(method)
        case .act: !actRoutedMethods.contains(method) && isTripwire(method)
        }
    }

    /// The answer to a server request under `profile`. An act holds Codex's
    /// approval question for the user (`JSONRPCDeferred`); everything else
    /// gets read mode's refusal at once — every elicitation still declined.
    static func answer(_ request: JSONRPCRequest, profile: CodexLearn.Profile) -> JSONRPCDecision {
        switch profile {
        case .read: .now(answer(request))
        case .act where request.method == CodexActWire.Approval.method: .later
        case .act: .now(answer(request))
        }
    }

    /// The environment a thread on this Mac runs in: the id the probe's
    /// `thread/started` gave its one environment (ENGINES §4.8). A thread
    /// connected to any other is a tripwire.
    static let localEnvironment = "local"

    /// The flags of `thread/status/changed` that mean the thread is waiting
    /// on an approval or on the user — something only a tool asks for.
    static let waitingFlags: Set<String> = ["waitingOnApproval", "waitingOnUserInput"]

    // MARK: - What may be logged of what the server said

    /// A server-chosen word — a method, an item, layer or account type, a
    /// feature name — for a log line or a refusal's message. The schema's own
    /// words are short and plain; anything else becomes a stand-in, so no
    /// string of the server's is repeated in the clear (CLAUDE.md, logging).
    static func word(_ text: String) -> String {
        let plain = !text.isEmpty && text.count <= 64 && text.unicodeScalars.allSatisfy {
            ("a" ... "z").contains($0) || ("A" ... "Z").contains($0) || ("0" ... "9").contains($0)
                || "/_-.".unicodeScalars.contains($0)
        }
        return plain ? text : "something it did not name"
    }

    /// A version, an id or a model the server reported, for the log: kept
    /// when it is short and plain — `0.155.1`, a UUID, `gpt-6-astra`,
    /// `glint/0.155.1 (Mac OS 15.7.7; x86_64)` — and `?` otherwise.
    static func loggable(_ text: String?) -> String {
        guard let text, !text.isEmpty, text.count <= 120, text.unicodeScalars.allSatisfy({
            ("a" ... "z").contains($0) || ("A" ... "Z").contains($0) || ("0" ... "9").contains($0)
                || " ._-/();:+".unicodeScalars.contains($0)
        }) else { return "?" }
        return text
    }

    /// The Codex version `initialize`'s `userAgent` names — `glint/0.155.1
    /// (Mac OS 15.7.7; x86_64) unknown (glint; 0)`: the first word's part
    /// after its slash — when it is a version (`EnginePause.isCLIVersion`).
    /// Used for the words and the next spawn's comfort flags, never to decide
    /// what is checked (G11).
    static func version(fromUserAgent agent: String?) -> String? {
        guard let agent, let first = agent.split(separator: " ").first,
              let slash = first.firstIndex(of: "/")
        else { return nil }
        let version = String(first[first.index(after: slash)...])
        return EnginePause.isCLIVersion(version) ? version : nil
    }

    /// A call's outcome, as a shape for the log: "answered", or how it
    /// failed.
    static func shape(of outcome: JSONRPCOutcome) -> String {
        switch outcome {
        case .success: "answered"
        case let .failure(failure): shape(of: failure)
        }
    }

    /// The settings a `thread/settings/updated` reports, for the log: the
    /// ones the owner's log read checks (ENGINES §4.9 item 7) — the sandbox
    /// and its network, the approval policy, the reviewer and the
    /// collaboration mode — each as the schema's word. Never the folder or
    /// the model.
    static func settingsSummary(_ settings: JSONValue?) -> String {
        let sandbox = settings?["sandboxPolicy"]
        let network = switch sandbox?["networkAccess"] {
        case .bool(true)?: "on"
        case .bool(false)?, .null?, nil: "off"
        case let .string(mode)?: word(mode)
        default: "unreadable"
        }
        let policy: String = switch settings?["approvalPolicy"] {
        case let .string(policy)?: word(policy)
        case let .object(members)? where members.count == 1: members.keys.first.map(word) ?? "unreadable"
        case nil: "absent"
        default: "unreadable"
        }
        return [
            "sandbox \(wordOrAbsent(sandbox?["type"]))",
            "network \(network)",
            "approvalPolicy \(policy)",
            "approvalsReviewer \(wordOrAbsent(settings?["approvalsReviewer"]))",
            "collaborationMode \(wordOrAbsent(settings?["collaborationMode"]?["mode"]))",
        ].joined(separator: ", ")
    }

    private static func wordOrAbsent(_ value: JSONValue?) -> String {
        guard let value else { return "absent" }
        return value.stringValue.map(word) ?? "unreadable"
    }

    /// What a notification heard during a turn is, for that turn's census
    /// in the log: its method, and an item's type with it — schema words
    /// only, so whatever a removed-stage flag or a later Codex adds to a
    /// turn shows up by name (ENGINES §4.9 item 2).
    static func censusKey(_ method: String, params: JSONValue) -> String {
        guard method == "item/started" || method == "item/completed" else { return word(method) }
        return "\(word(method))(\(word(params["item"]?["type"]?.stringValue ?? "untyped")))"
    }

    /// A refused sign-in page's host for the log, whole — the one part of a
    /// sign-in that is logged (THREAT-MODEL T6): it is what the owner reads
    /// to widen the allow-list when the card cannot hold it (OWNER-CHECKS
    /// item 27), and `loggable` would turn a host past 120 characters into
    /// `?`. Kept only when `DeviceCodeChallenge.refusedHost` could have named
    /// it — a lowercase plain DNS name of at most 253 characters, off the
    /// allow-list; the engine passes nothing else, and that function has
    /// already refused one that holds the code. `not named` otherwise.
    static func loggableRefusedHost(_ host: String?) -> String {
        guard let host, DeviceCodeChallenge.isNameableRefusedHost(host) else { return "not named" }
        return host
    }

    /// A call that failed, as a shape for the log: never the server's
    /// message, which can echo anything.
    static func shape(of failure: JSONRPCFailure) -> String {
        switch failure {
        case let .server(error): "error \(error.code)"
        case .timedOut: "timed out"
        case .processEnded: "the process ended"
        case .writeFailed: "the write failed"
        case .notEncodable: "not encodable"
        case let .malformedResponse(problem): "a malformed answer (\(problem.rawValue))"
        case .cancelled: "cancelled"
        }
    }
}

// MARK: - Reading results

extension JSONValue {
    /// A non-empty string member.
    func text(_ key: String) -> String? {
        guard let value = self[key]?.stringValue, !value.isEmpty else { return nil }
        return value
    }
}

/// Paths the server reports, compared as the same folder: standardised and
/// with symlinks resolved, since the temporary folder is `/var/…` to Glint
/// and `/private/var/…` to a process asked where it is.
enum CodexPath {
    static func same(_ reported: String, _ expected: URL) -> Bool {
        canonical(URL(fileURLWithPath: reported)) == canonical(expected)
    }

    static func canonical(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}
