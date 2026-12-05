//  CodexActTestSupport.swift — what the ChatGPT act session's tests share: a
//  scripted `codex app-server` in memory that answers the act pre-flight from
//  `Tools/fixtures/codex-act-preflight.json` (its placeholders filled from the
//  spawn it was given), every turn and every answer of Glint's as the test's
//  script says, and the lines a script writes.
//
//  Placeholders only: no connector's id or address, no account. The ids an
//  item carries are the tests' own words.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

/// A switch a test flips from any thread.
final class TestSwitch: @unchecked Sendable {
    private let lock = NSLock()
    private var on: Bool

    init(_ on: Bool) { self.on = on }

    var value: Bool {
        get { lock.withLock { on } }
        set { lock.withLock { on = newValue } }
    }
}

/// A path probe for gate 0b that says only `existing` exists.
struct ListedPaths: PathProbe {
    var existing: Set<String> = []
    func exists(_ path: String) -> Bool { existing.contains(path) }
}

/// What the fake server hears of Glint, in order.
enum CodexActHeard: Sendable {
    /// `turn/start`: the process's `index`th turn (from 1), its texts, and
    /// the id the fake gave it.
    case turnStart(index: Int, texts: [String], turnID: String)
    /// Glint's answer to the server's request `id`.
    case answer(id: String, result: JSONValue?)
    case steer(text: String, turnID: String?)
    case interrupt(turnID: String?)
}

/// A scripted act `codex app-server`, in memory.
final class FakeCodexActHost: ProcessHost, @unchecked Sendable {
    typealias Script = @Sendable (FakeCodexProcess, CodexActHeard) -> Void
    typealias Edit = @Sendable (JSONValue) -> JSONValue

    static let threadID = "thread-1"

    let paths: CodexRecipe.Paths
    private let lock = NSLock()
    private var made: [FakeCodexProcess] = []
    private var specs: [SpawnSpec] = []
    private var turns: [Int32: Int] = [:]
    private let script: Script
    /// Edits to the pre-flight's answers, by method; `experimentalFeature/
    /// list` and `mcpServerStatus/list` edit the entries.
    var edits: [String: Edit] = [:]
    /// What `codex_apps` says after `thread/start`.
    var appsStatuses = ["starting", "ready"]
    /// Notifications, by method and params, sent after those statuses and
    /// before the pre-flight's listings: what Codex may say before any turn.
    var preflightNotices: [(method: String, params: JSONValue)] = []
    /// Whether `turn/steer` is refused (`activeTurnNotSteerable`).
    var steerRefused = false
    /// Whether the pre-flight's answers are held until `answerPreflight`.
    var initializeAnswered = true

    init(paths: CodexRecipe.Paths = CodexTestbed.paths(), _ script: @escaping Script = { _, _ in }) {
        self.paths = paths
        self.script = script
    }

    var processes: [FakeCodexProcess] { lock.withLock { made } }
    var launches: [SpawnSpec] { lock.withLock { specs } }
    var last: FakeCodexProcess? { processes.last }

    /// The act's slot, from the spawn's `sqlite_home` flag.
    static func slot(in spec: SpawnSpec) -> URL {
        let flag = spec.arguments.first { $0.hasPrefix("sqlite_home=") } ?? "sqlite_home=\"/tmp/none/sqlite\""
        let value = String(flag.dropFirst("sqlite_home=".count)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        return URL(fileURLWithPath: value, isDirectory: true).deletingLastPathComponent()
    }

    /// The direct namespaces the spawn listed, from its one array flag, or
    /// `nil` on a process that lists none (discovery).
    static func namespaces(in spec: SpawnSpec) -> [String]? {
        let key = CodexRecipe.directNamespacesKey + "="
        guard let flag = spec.arguments.first(where: { $0.hasPrefix(key) }) else { return nil }
        return JSONValue(parsing: String(flag.dropFirst(key.count)))?.arrayValue?.compactMap(\.stringValue)
    }

    func fixture(slot: URL, namespaces: [String]? = nil) -> JSONValue {
        guard var text = try? String(contentsOf: CodexActPreflightFixture.url, encoding: .utf8) else { return .null }
        let values = [
            "{{CONFIG_FILE}}": paths.configFile.path, "{{CODEX_HOME}}": paths.codexHome.path,
            "{{CWD}}": paths.workingDirectory.path, "{{SLOT}}": slot.path, "{{THREAD_ID}}": Self.threadID,
        ]
        for (name, value) in values { text = text.replacingOccurrences(of: name, with: value) }
        let answers = JSONValue(parsing: text)?["answers"] ?? .null
        guard let namespaces, let config = answers["config/read"] else { return answers }
        return answers.with("config/read", Self.listing(namespaces, in: config))
    }

    /// `config/read` as Codex 0.172.0 reports a spawn with the direct list
    /// (run 707-2): in the session-flag layer and in effect, beside
    /// `enabled`, and its origin the session flags.
    static func listing(_ namespaces: [String], in config: JSONValue) -> JSONValue {
        let list = JSONValue.array(namespaces.map(JSONValue.string))
        let key = "direct_only_tool_namespaces"
        let effective = config.editing(["config", "features", "code_mode"]) { $0.with(key, list) }
        let layered = CodexActPreflightFixture.editingSession(effective) {
            $0.editing(["features", "code_mode"]) { $0.with(key, list) }
        }
        return layered.editing(["origins"]) {
            $0.with(CodexRecipe.directNamespacesKey, ["name": ["type": "sessionFlags"], "version": "3"])
        }
    }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        let pid = lock.withLock { Int32(7000 + made.count) }
        let process = FakeCodexProcess(pid: pid)
        let answers = fixture(slot: Self.slot(in: spec), namespaces: Self.namespaces(in: spec))
        lock.withLock {
            made.append(process)
            specs.append(spec)
        }
        process.onWrite = { [weak self] process, written in
            self?.respond(process, written, answers: answers)
        }
        return process
    }

    private func respond(_ process: FakeCodexProcess, _ written: JSONValue, answers: JSONValue) {
        guard let id = written["id"] else { return }
        guard let method = written["method"]?.stringValue else {
            script(process, .answer(id: id.stringValue ?? id.encoded() ?? "", result: written["result"]))
            return
        }
        let params = written["params"] ?? .null
        func result(_ value: JSONValue) {
            process.emit(CodexActLines.line(["id": id, "result": value]))
        }
        switch method {
        case "turn/start":
            let index = lock.withLock { () -> Int in
                turns[process.processIdentifier, default: 0] += 1
                return turns[process.processIdentifier] ?? 1
            }
            let turnID = "turn-\(index)"
            result(["turn": ["id": .string(turnID), "items": [], "status": "inProgress"]])
            let texts = params["input"]?.arrayValue?.compactMap { $0.text("text") } ?? []
            script(process, .turnStart(index: index, texts: texts, turnID: turnID))
        case "turn/steer":
            if steerRefused {
                process.emit(CodexActLines.line(["id": id, "error": ["code": -32600,
                                                                     "message": "activeTurnNotSteerable"]]))
            } else {
                result(["turnId": params["expectedTurnId"] ?? .null])
            }
            script(process, .steer(text: params["input"]?.arrayValue?.first?.text("text") ?? "",
                                   turnID: params.text("expectedTurnId")))
        case "turn/interrupt":
            result([:])
            script(process, .interrupt(turnID: params.text("turnId")))
        case "experimentalFeature/list", "mcpServerStatus/list":
            let entries = edits[method].map { $0(answers[method] ?? .array([])) } ?? answers[method] ?? .array([])
            result(["data": entries, "nextCursor": .null])
        default:
            guard let answer = answers[method] else {
                process.emit(CodexActLines.line(["id": id, "error": ["code": -32601, "message": "Method not found"]]))
                return
            }
            result(edits[method].map { $0(answer) } ?? answer)
            if method == "thread/start" {
                process.emit(CodexActLines.notification("thread/started",
                                                        ["thread": ["id": .string(Self.threadID)]]))
                for status in appsStatuses {
                    process.emit(CodexActLines.notification("mcpServer/startupStatus/updated", [
                        "threadId": .string(Self.threadID), "name": "codex_apps", "status": .string(status),
                    ]))
                }
                for notice in preflightNotices {
                    process.emit(CodexActLines.notification(notice.method, notice.params))
                }
            }
        }
    }
}

/// The lines a script writes, as Codex 0.172.0 shapes them.
enum CodexActLines {
    static let thread = FakeCodexActHost.threadID

    static func line(_ value: JSONValue) -> String { value.encoded() ?? "{}" }

    static func notification(_ method: String, _ params: JSONValue) -> String {
        line(["method": .string(method), "params": params])
    }

    /// An `mcpToolCall` item on `codex_apps`, as `item/started` carries it.
    static func call(_ id: String, tool: String = "linear_create_issue", app: String = "Linear",
                     arguments: JSONValue? = ["team": "Engineering", "title": "Login fails on Safari"],
                     status: String = "inProgress", server: String = "codex_apps", link: String? = "link-a",
                     readOnlyHint: JSONValue = .null, result: JSONValue = .null, error: JSONValue = .null,
                     appContext: Bool = true) -> JSONValue
    {
        var item: [String: JSONValue] = [
            "id": .string(id), "type": "mcpToolCall", "server": .string(server), "tool": .string(tool),
            "status": .string(status), "readOnlyHint": readOnlyHint, "result": result, "error": error,
            "durationMs": .null,
        ]
        if let arguments { item["arguments"] = arguments }
        if appContext {
            var context: [String: JSONValue] = ["connectorId": "connector-placeholder", "appName": .string(app),
                                                "resourceUri": .null]
            context["linkId"] = link.map(JSONValue.string) ?? .null
            item["appContext"] = .object(context)
        } else {
            item["appContext"] = .null
        }
        return .object(item)
    }

    /// The same item, completed with a result (Allowed and ran).
    static func ran(_ item: JSONValue, text: String = "Created ENG-1 (fixture).") -> JSONValue {
        item.editingMembers {
            $0["status"] = "completed"
            $0["result"] = ["content": [["type": "text", "text": .string(text)]]]
        }
    }

    /// The same item, ended with `message` and no result.
    static func failed(_ item: JSONValue, message: String = CodexActWire.Ended.cancelText) -> JSONValue {
        item.editingMembers {
            $0["status"] = "failed"
            $0["error"] = ["message": .string(message)]
        }
    }

    static func started(_ item: JSONValue, turn: String) -> String {
        notification("item/started", ["item": item, "threadId": .string(thread), "turnId": .string(turn)])
    }

    static func completed(_ item: JSONValue, turn: String) -> String {
        notification("item/completed", ["item": item, "threadId": .string(thread), "turnId": .string(turn)])
    }

    static func progress(_ itemID: String, turn: String) -> String {
        notification("item/mcpToolCall/progress", ["threadId": .string(thread), "turnId": .string(turn),
                                                   "itemId": .string(itemID), "message": "calling"])
    }

    /// Codex's approval question about `itemID`, as server request `id`.
    static func question(_ id: String, itemID: String, turn: String, labels: [String] = ["Allow", "Cancel"],
                         questionID: String? = nil,
                         edit: (@Sendable (inout [String: JSONValue]) -> Void)? = nil) -> String
    {
        // The members 708 measured (`CodexActWire.Measured.requestKeys`).
        var params: [String: JSONValue] = [
            "threadId": .string(thread), "turnId": .string(turn), "itemId": .string(itemID), "isBlocking": true,
            "autoResolutionMs": .null,
            "questions": [[
                "id": .string(questionID ?? CodexActWire.Approval.questionID(itemID: itemID)),
                "header": .string(CodexActWire.Approval.questionHeader),
                "question": "Allow Linear to run tool \"x\"?", "isOther": false, "isSecret": false,
                "options": .array(labels.map { ["label": .string($0), "description": "d"] }),
            ]],
        ]
        edit?(&params)
        return line(["id": .string(id), "method": .string(CodexActWire.Approval.method), "params": .object(params)])
    }

    static func delta(_ text: String, item: String = "msg-1", turn: String) -> String {
        notification("item/agentMessage/delta", ["threadId": .string(thread), "turnId": .string(turn),
                                                 "itemId": .string(item), "delta": .string(text)])
    }

    static func turnCompleted(_ turn: String, status: String = "completed") -> String {
        notification("turn/completed", ["threadId": .string(thread),
                                        "turn": ["id": .string(turn), "items": [], "status": .string(status),
                                                 "error": .null]])
    }

    /// The answer Glint wrote to request `id`: the one label, or nil.
    static func label(_ result: JSONValue?, questionID: String) -> String? {
        result?["answers"]?[questionID]?["answers"]?.arrayValue?.first?.stringValue
    }
}

enum CodexActTestbed {
    /// A session on `host`, every timer the test's, the act pool in a
    /// folder of the test's own.
    static func session(_ host: any ProcessHost, paths: CodexRecipe.Paths, experimental: TestSwitch = TestSwitch(true),
                        learnStore: any CodexLearnStore = InMemoryCodexLearnStore(),
                        breakers: any ActBreakerStore = InMemoryActBreakerStore(),
                        shell: any ProcessHost = CodexShellHost(), locates: Bool = true,
                        locator: CLILocator? = nil,
                        beforeCommit: Duration = .seconds(60), afterAllow: Duration = .seconds(60),
                        turnSilence: Duration = .seconds(60), idle: Duration = .seconds(60),
                        appsReadyWait: Duration = .seconds(5), requestTimeout: Duration = .seconds(5),
                        probe: any PathProbe = ListedPaths(),
                        sanitise: (@Sendable (ActProposal, String, String) -> ActSanitised)? = nil) -> CodexActSession
    {
        var configuration = CodexActSession.Configuration(
            paths: paths, experimental: { experimental.value }, learnStore: learnStore, actBreakers: breakers,
            clientVersion: "0.4.0-test", requestTimeout: requestTimeout, appsReadyWait: appsReadyWait,
            beforeCommit: beforeCommit, afterAllow: afterAllow, turnSilence: turnSilence, conversationIdle: idle,
            quitGrace: .milliseconds(200), temporaryDirectory: ActSessionTestbed.temporary()
        )
        configuration.glintBuild = "0.4.0 (1)"
        configuration.breakerGeneration = 1
        configuration.pathProbe = probe
        if let sanitise { configuration.sanitise = sanitise }
        return CodexActSession(
            host: host,
            locator: locator ?? CLILocator(fileProbe: CLILocator.FileProbe { locates && $0.hasSuffix("/.local/bin/codex") }),
            shell: LoginShell(host: shell), configuration: configuration
        )
    }

    static func session(_ host: FakeCodexActHost, experimental: TestSwitch = TestSwitch(true),
                        learnStore: any CodexLearnStore = InMemoryCodexLearnStore(),
                        breakers: any ActBreakerStore = InMemoryActBreakerStore(),
                        beforeCommit: Duration = .seconds(60), afterAllow: Duration = .seconds(60),
                        probe: any PathProbe = ListedPaths(),
                        sanitise: (@Sendable (ActProposal, String, String) -> ActSanitised)? = nil) -> CodexActSession
    {
        session(host, paths: host.paths, experimental: experimental, learnStore: learnStore, breakers: breakers,
                beforeCommit: beforeCommit, afterAllow: afterAllow, probe: probe, sanitise: sanitise)
    }

    /// ChatGPT's scope: the connections the words named, the rules by
    /// default unless given.
    static func scope(_ connections: [String] = ["Linear"],
                      rules: ActToolRuleSet = .byDefault(.chatgpt)) -> ActChatGPTScope
    {
        ActChatGPTScope(connections: connections, rules: rules)
    }

    static let typed = "create a linear issue out of this"

    static func request(_ scope: ActChatGPTScope = scope(), typed: String = typed) -> ActConversationRequest {
        ActConversationRequest(scope: .chatgpt(scope), message: ActChat.message, sentSelection: ActChat.selection,
                               typedPrompt: typed)
    }

    /// The user's rule for `tool` on Linear.
    static func rules(_ rule: ActToolRule, tool: String, connection: String = "Linear",
                      webReads: Bool = false) -> ActToolRuleSet
    {
        var overrides: [ActToolRef.Key: ActToolRule] = [:]
        if let ref = ActToolRef(engine: .chatgpt, connection: connection, tool: tool) { overrides[ref.key] = rule }
        return ActToolRuleSet(engine: .chatgpt, overrides: overrides, webReadsUnasked: webReads)
    }

    /// A request's id as the session names it (`JSONRPCID.description`).
    static func id(_ text: String) -> String { JSONRPCID.string(text).description }

    /// The token and values ⌘⏎ commits for `ready`: the card's own.
    static func allow(_ ready: ActReady, values: JSONValue) -> ActDecision? {
        ActRules.token(for: ready, values: values).map { .allow($0, values: values) }
    }

    /// The answers Glint wrote to the server's requests, by request id.
    static func labels(_ process: FakeCodexProcess?, request id: String, itemID: String) -> [String] {
        (process?.answers(to: id) ?? []).compactMap {
            CodexActLines.label($0["result"], questionID: CodexActWire.Approval.questionID(itemID: itemID))
        }
    }

    /// The plan the pre-flight's `account/read` names.
    static func workspace(_ answer: JSONValue) -> JSONValue {
        answer.editing(["account", "planType"]) { _ in "business" }
    }
}
