//  CodexFakes.swift — a scripted `codex app-server`, for `CodexEngine`'s
//  tests.
//
//  It decodes every line the engine writes, answers by method from
//  `CodexWireFixtures` — the probe's own answers for the pre-flight, the
//  schema's shapes for the turn — and has a knob for every failure the
//  engine must survive or refuse. Every line the engine writes is kept, so a
//  test can hold all of them to the pinned schema with its objects closed
//  and its methods allow-listed (`nonConformingLines`). Nothing here spawns
//  anything.

import Foundation
import GlintCore
@testable import GlintEngines

/// One fake `codex app-server` process.
final class FakeCodexProcess: RunningProcess, @unchecked Sendable {
    let processIdentifier: Int32
    let output: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation
    private let lock = NSLock()
    private var running = true
    private var inputOpen = true
    private var status: Int32?
    private var waiters: [CheckedContinuation<Int32, Never>] = []
    private var lines: [String] = []
    private var sentSignals: [ProcessSignal] = []
    private var held: [[String]]?
    private var asked: [String: String] = [:]
    /// What it wrote to stderr while its start-up window was open.
    private var startupError = ""
    private var startupWindowOpen = true
    /// Called with each line written, parsed, after it is recorded.
    var onWrite: (@Sendable (FakeCodexProcess, JSONValue) -> Void)?
    /// Whether closing stdin ends it, as it is believed to end the real
    /// server (**INFERRED**, m4-architecture §3.9). Off for a server deaf to
    /// it, which only the quit ladder's signals end.
    var exitsWhenInputCloses = true

    init(pid: Int32) {
        processIdentifier = pid
        (output, continuation) = AsyncStream<Data>.makeStream(bufferingPolicy: .unbounded)
    }

    /// Every line written, verbatim.
    var written: [String] { lock.withLock { lines } }
    var values: [JSONValue] { written.compactMap { JSONValue(parsing: $0) } }
    var signals: [ProcessSignal] { lock.withLock { sentSignals } }
    /// The methods of the requests written, in order.
    var methods: [String] {
        values.compactMap { $0["id"] != nil ? $0["method"]?.stringValue : nil }
    }

    /// The `index`th request for `method`, if written.
    ///
    /// Not a ternary: `cond ? matching[index] : nil` types the `nil` as
    /// `JSONValue.null` — a value, not an absence — and every `!= nil` on a
    /// request never written passed (found by a test that expected `nil`).
    func request(_ method: String, _ index: Int = 0) -> JSONValue? {
        let matching = values.filter { $0["id"] != nil && $0["method"]?.stringValue == method }
        guard matching.count > index else { return nil }
        return matching[index]
    }

    /// The answers written to the server's request `id`.
    func answers(to id: String) -> [JSONValue] {
        values.filter { $0["method"] == nil && $0["id"]?.stringValue == id }
    }

    /// The method of the server's request `id`, if this process sent one.
    func serverRequestMethod(_ id: String) -> String? { lock.withLock { asked[id] } }

    func write(_ text: String) throws {
        let alive = lock.withLock { () -> Bool in
            guard inputOpen, running else { return false }
            lines.append(text)
            return true
        }
        guard alive else { throw POSIXError(.EPIPE) }
        if let value = JSONValue(parsing: text) { onWrite?(self, value) }
    }

    func emit(_ line: String) {
        if let value = JSONValue(parsing: line), let id = value["id"]?.stringValue,
           let method = value["method"]?.stringValue
        {
            lock.withLock { asked[id] = method }
        }
        continuation.yield(Data((line + "\n").utf8))
    }

    /// Answers in the order given — at once, or after every answer held
    /// before them, on `release()`.
    func answer(_ lines: [String]) {
        let now = lock.withLock { () -> Bool in
            guard held != nil else { return true }
            held?.append(lines)
            return false
        }
        if now { lines.forEach(emit) }
    }

    func hold() { lock.withLock { if held == nil { held = [] } } }

    func release() {
        while true {
            let next = lock.withLock { () -> [String]? in
                guard let queue = held, let first = queue.first else {
                    held = nil
                    return nil
                }
                held = Array(queue.dropFirst())
                return first
            }
            guard let next else { return }
            next.forEach(emit)
        }
    }

    /// A line on stderr: kept, as the real process keeps it, only while
    /// the start-up window is open.
    func writeError(_ line: String) {
        lock.withLock { if startupWindowOpen { startupError += line + "\n" } }
    }

    /// Whether the engine has closed the start-up window.
    var startupWindowIsClosed: Bool { lock.withLock { !startupWindowOpen } }

    func startupErrorNames(among words: [String]) async -> Set<String> {
        let text = lock.withLock { startupError }
        return Set(words.filter { !$0.isEmpty && text.contains($0) })
    }

    func closeStartupWindow() {
        lock.withLock {
            startupWindowOpen = false
            startupError = ""
        }
    }

    func exit(_ code: Int32) {
        let waiting = lock.withLock { () -> [CheckedContinuation<Int32, Never>]? in
            guard running else { return nil }
            running = false
            inputOpen = false
            status = code
            defer { waiters = [] }
            return waiters
        }
        guard let waiting else { return }
        continuation.finish()
        for waiter in waiting { waiter.resume(returning: code) }
    }

    /// The process has exited — its status resolves, it is no longer running
    /// — while its output is still open: a pipe still holding a CLI's last
    /// lines after the CLI was reaped. `closeOutput()` ends the output.
    func markExited(_ code: Int32) {
        let waiting = lock.withLock { () -> [CheckedContinuation<Int32, Never>] in
            running = false
            inputOpen = false
            status = code
            defer { waiters = [] }
            return waiters
        }
        for waiter in waiting { waiter.resume(returning: code) }
    }

    func closeOutput() { continuation.finish() }

    func closeInput() {
        lock.withLock { inputOpen = false }
        if exitsWhenInputCloses { exit(0) }
    }

    func send(_ signal: ProcessSignal) {
        lock.withLock { sentSignals.append(signal) }
        switch signal {
        case .interrupt: break
        case .terminate: exit(143)
        case .kill: exit(137)
        }
    }

    var isRunning: Bool { lock.withLock { running } }

    func exitStatus() async -> Int32 {
        await withCheckedContinuation { continuation in
            let done = lock.withLock { () -> Int32? in
                if let status { return status }
                waiters.append(continuation)
                return nil
            }
            if let done { continuation.resume(returning: done) }
        }
    }
}

/// How a turn goes on the fake server.
enum CodexTurnScript: Sendable {
    /// The whole turn: deltas, usage, a completion.
    case answer
    /// The first `lines` of the turn, then nothing until `turn/interrupt`.
    case hold(lines: Int)
    /// `turn/started` and the first deltas before `turn/start`'s answer
    /// (m4-architecture §3.5 case a).
    case deltasBeforeResponse
    /// An item of this type begins mid-turn.
    case toolItem(String)
    /// The server asks this, mid-turn.
    case serverRequest(String)
    /// This notification (placeholders filled), then the rest of the turn.
    case notification(String)
    /// A turn the account's usage limit ends.
    case rateLimited
    /// The first `lines` of the turn, then the process dies.
    case dieMidTurn(lines: Int)
    /// A dropped thread's and a finished turn's late events, then the turn.
    case lateEventsFirst
    /// `turn/start` answered, then nothing at all.
    case silent
    /// The whole turn, and the process exits right behind its completion.
    case answerThenExit
    /// Mid-turn, a delta for another thread that carries the live turn's
    /// own id — a server whose turn ids are counted per process, not per
    /// thread — then the rest of the turn.
    case otherThreadMidTurn
    /// The whole turn — with its text, or without — completed with this
    /// status (XR-20).
    case endsWith(status: String, text: Bool)
}

/// How the fake server answers.
struct CodexBehaviour: Sendable {
    // MARK: The pre-flight

    /// The `codexHome` `initialize` reports; `nil` reports the one the
    /// process was given.
    var reportedCodexHome: String?
    var requirements: JSONValue = .null
    var webSearch = "disabled"
    /// Added to `config/read`'s layers.
    var extraLayers: [JSONValue] = []
    /// One setting's origin names another file.
    var foreignOrigin = false
    var enabledSkill = false
    var hook = false
    var plugin = false
    var account = Account.chatgpt
    /// Edits `thread/start`'s answer.
    var threadEdit: (@Sendable (JSONValue) -> JSONValue)?
    /// Reported enabled by `experimentalFeature/list` — added when the
    /// fixture does not list it.
    var enabledFeatures: [String] = []
    /// Reported disabled.
    var disabledFeatures: [String] = []
    /// `experimentalFeature/list` answers in this many pages.
    var featurePages = 1
    /// Edits the whole feature list before it is paged: an empty list, one
    /// that leaves a feature out.
    var featureEdit: (@Sendable ([JSONValue]) -> [JSONValue])?
    var mcpServer = false
    var app = false
    /// From this `app/installed` call on (1 for the first), an app is
    /// enabled: one the pre-flight did not see, enabled on a live server.
    var appFromCall: Int?
    /// The same for `skills/list` and an enabled skill.
    var skillFromCall: Int?
    /// From this `account/read` call on, signed out: an account that
    /// changed under a running process (`account/updated`, XR-22).
    var accountSignedOutFromCall: Int?
    /// From this `config/read` call on, these layers are loaded too: a
    /// managed layer that lands on a live process.
    var layersFromCall: (call: Int, layers: [JSONValue])?
    /// Lines sent once `initialized` arrives, besides the fixture's.
    var afterInitialized: [String] = []
    /// A later Codex: its version on every thread, its default-on flags and
    /// bundled skills, each honouring the `config.toml` Glint wrote for the
    /// spawn (`CodexVersionShape`).
    var version: CodexVersionShape?

    enum Account: Sendable { case chatgpt, signedOut, apiKey }

    // MARK: The turn and the rest

    var turn = CodexTurnScript.answer
    /// Whether `turn/interrupt` is followed by the turn's interrupted end.
    var interruptCompletes = true
    /// Methods never answered.
    var unanswered: Set<String> = []
    /// Methods answered with a JSON-RPC error of this code.
    var refused: [String: Int64] = [:]
    var login = Login.waits
    var verificationURL = CodexWireFixtures.verificationURL
    /// The browser sign-in's page, as `account/login/start {type:
    /// "chatgpt"}` answers it.
    var authURL = CodexWireFixtures.authURL
    /// A browser start answered as the device code's is: a shape the
    /// browser sign-in cannot read.
    var browserAnswersAsDeviceCode = false
    /// `model/list` answers in two pages, the second with a hidden model.
    var pagedModels = false
    /// `model/list`'s `inputModalities` for these model ids, in place of the
    /// fixture's `["text","image"]`; `nil` leaves the member out.
    var modalities: [String: [String]?] = [:]
    /// Deaf to stdin closing: only SIGTERM or SIGKILL ends it.
    var ignoresInputClosing = false
    /// Ends at start-up, before answering `initialize`, when spawned with
    /// `--strict-config`, writing `strictConfigError` to stderr — a Codex
    /// that refuses the flag, or a key Glint writes, under it (XR-7).
    var rejectsStrictConfig = false
    /// What clap says of a flag a CLI no longer takes.
    var strictConfigError = "error: unexpected argument '--strict-config' found"
    /// Under `--strict-config`, ends at start-up when this gives a stderr
    /// line for the config Glint wrote: a key the CLI refuses under it.
    var strictConfigDeath: (@Sendable (WrittenCodexConfig) -> String?)?
    /// Ends at start-up, before answering `initialize`, however it is
    /// spawned, writing `startupError` to stderr.
    var diesAtStartup = false
    /// A start-up death that names nothing of Glint's: a binary built for a
    /// newer macOS.
    var startupError = "dyld[6000]: Symbol not found: _NSNewerThing\n  Referenced from: <codex>"
    /// The version `initialize` and `thread/start` report, when `version`
    /// names none: 0.155.1's answers under another number.
    var reportsVersion: String?
    /// `turn/start` carrying an `effort` is refused with −32602 (XR-21).
    var refusesEffort = false
    /// `model/list` lists nothing (MD-2).
    var emptyModels = false
    /// Edits `model/list`'s entries: a later Codex that renames a field.
    var modelEdit: (@Sendable ([JSONValue]) -> [JSONValue])?
    /// `thread/start` reports this model, whatever was asked (XR-23).
    var reportsModel: String?
    /// `initialize` reports this `userAgent` whole.
    var userAgent: String?

    enum Login: Sendable {
        /// Nothing until the test calls `completeLogin`.
        case waits
        case completes
        case fails(String)
        /// The completion is written before the start's answer: the two
        /// reach the engine in no fixed order (CLAUDE.md pattern 5).
        case failsBeforeAnswer(String)
    }

    static let standard = CodexBehaviour()
}

/// The fake server behind one process: answers by method, and keeps the
/// threads and turns it has started.
final class FakeCodexServer: @unchecked Sendable {
    let behaviour: CodexBehaviour
    private let codexHome: String
    private let cwd: String
    /// The `config.toml` Glint wrote before this process was launched.
    let written: WrittenCodexConfig
    /// Spawned with `--strict-config`.
    let strictConfig: Bool
    private let lock = NSLock()
    private var threadCount = 0
    private var turnCount = 0
    private var requestCount = 0
    private var live: (thread: String, turn: String)?
    private var calls: [String: Int] = [:]
    private(set) var lastLoginID: String?
    /// A sign-in completed on this server: its `account/read` reads the
    /// ChatGPT account from then on, whatever the behaviour began with, as
    /// Codex's own does once it has stored one.
    private var signedInByLogin = false

    init(behaviour: CodexBehaviour, spec: SpawnSpec) {
        self.behaviour = behaviour
        codexHome = spec.environment["CODEX_HOME"] ?? "/missing-codex-home"
        cwd = spec.workingDirectory.path
        written = WrittenCodexConfig.read(codexHome: codexHome)
        strictConfig = spec.arguments.contains(CodexRecipe.strictConfigFlag)
    }

    /// The turn the server is running, if any.
    var liveTurn: (thread: String, turn: String)? { lock.withLock { live } }

    func values(thread: String? = nil, turn: String? = nil, model: String? = nil) -> [String: String] {
        [
            "CODEX_HOME": codexHome, "CWD": cwd,
            "CONFIG_FILE": (codexHome as NSString).appendingPathComponent("config.toml"),
            "THREAD_ID": thread ?? "thread-0", "TURN_ID": turn ?? "turn-0",
            "MODEL": model ?? CodexWireFixtures.defaultModel,
            "LOGIN_ID": CodexWireFixtures.loginID, "USER_CODE": CodexWireFixtures.userCode,
        ]
    }

    func received(_ process: FakeCodexProcess, _ value: JSONValue) {
        guard let method = value["method"]?.stringValue else { return }
        guard let id = value["id"] else {
            if method == "initialized" {
                process.answer(CodexWireFixtures.afterInitialized + behaviour.afterInitialized)
            }
            return
        }
        let call = lock.withLock { () -> Int in
            calls[method, default: 0] += 1
            return calls[method] ?? 0
        }
        if method == "initialize", let death = startupDeath() {
            process.writeError(death)
            process.exit(1)
            return
        }
        if behaviour.unanswered.contains(method) { return }
        if let code = behaviour.refused[method] {
            process.answer([line(id: id, error: code)])
            return
        }
        let params = value["params"] ?? .null
        switch method {
        case "thread/start":
            threadStart(process, id: id, params: params)
        case "turn/start" where behaviour.refusesEffort && params["effort"] != nil:
            process.answer([line(id: id, error: -32602)])
        case "turn/start":
            turnStart(process, id: id, params: params)
        case "turn/interrupt":
            process.answer([line(id: id, result: [:])])
            if behaviour.interruptCompletes, let live = liveTurn {
                lock.withLock { self.live = nil }
                process.answer(filled(CodexWireFixtures.interrupted, thread: live.thread, turn: live.turn))
            }
        case "thread/unsubscribe":
            let thread = params["threadId"]?.stringValue ?? "?"
            process.answer([line(id: id, result: ["status": "unsubscribed"])]
                + filled(CodexWireFixtures.afterUnsubscribe, thread: thread))
        case "account/login/start" where params["type"]?.stringValue == "chatgpt" && !behaviour.browserAnswersAsDeviceCode:
            var result = CodexWireFixtures.browserLoginResult(values()) ?? .null
            result = result.with("authUrl", .string(behaviour.authURL))
            loginStarted(process, id: id, result: result)
        case "account/login/start":
            var result = CodexWireFixtures.result(for: method, values()) ?? .null
            result = result.with("verificationUrl", .string(behaviour.verificationURL))
            loginStarted(process, id: id, result: result)
        default:
            guard let result = answer(method, params: params, call: call) else {
                process.answer([line(id: id, error: JSONRPCErrorObject.methodNotFoundCode)])
                return
            }
            process.answer([line(id: id, result: result)])
        }
    }

    /// A sign-in's start answered with `result`, then completed as the
    /// behaviour says — either method's.
    private func loginStarted(_ process: FakeCodexProcess, id: JSONValue, result: JSONValue) {
        lock.withLock { lastLoginID = CodexWireFixtures.loginID }
        if case let .failsBeforeAnswer(message) = behaviour.login {
            completeLogin(process, success: false, error: message)
        }
        process.answer([line(id: id, result: result)])
        switch behaviour.login {
        case .waits, .failsBeforeAnswer: break
        case .completes: completeLogin(process, success: true)
        case let .fails(message): completeLogin(process, success: false, error: message)
        }
    }

    /// The stderr line this process dies at start-up with, if it does.
    private func startupDeath() -> String? {
        if strictConfig {
            if behaviour.rejectsStrictConfig { return behaviour.strictConfigError }
            if let line = behaviour.strictConfigDeath?(written) { return line }
        }
        return behaviour.diesAtStartup ? behaviour.startupError : nil
    }

    /// `account/login/completed` for the last sign-in started.
    func completeLogin(_ process: FakeCodexProcess, success: Bool, error: String? = nil, loginID: String? = nil) {
        if success { lock.withLock { signedInByLogin = true } }
        let params: JSONValue = [
            "loginId": .string(loginID ?? CodexWireFixtures.loginID), "success": .bool(success),
            "error": error.map { JSONValue.string($0) } ?? .null,
        ]
        process.answer([encoded(["method": "account/login/completed", "params": params])])
    }

    private func answer(_ method: String, params: JSONValue, call: Int) -> JSONValue? {
        let lateSkill = behaviour.skillFromCall.map { call >= $0 } ?? false
        let lateApp = behaviour.appFromCall.map { call >= $0 } ?? false
        guard var result = CodexWireFixtures.result(for: method, values()) else { return nil }
        switch method {
        case "initialize":
            if let home = behaviour.reportedCodexHome { result = result.with("codexHome", .string(home)) }
            if let agent = behaviour.userAgent { result = result.with("userAgent", .string(agent)) }
            if let version = behaviour.version?.cliVersion ?? behaviour.reportsVersion, let agent = result.text("userAgent") {
                result = result.with("userAgent", .string(agent.replacingOccurrences(
                    of: "/\(CodexRecipe.testedVersion) ", with: "/\(version) ")))
            }
        case "configRequirements/read":
            result = ["requirements": behaviour.requirements]
        case "config/read":
            result = config(result)
            if let late = behaviour.layersFromCall, call >= late.call {
                result = result.with("layers", .array((result["layers"]?.arrayValue ?? []) + late.layers))
            }
        case "skills/list" where behaviour.enabledSkill || lateSkill:
            result = result.editingFirst(["data", "skills"]) { $0.with("enabled", true) }
        case "skills/list" where behaviour.version != nil:
            result = skills(result, call: call)
        case "hooks/list" where behaviour.hook:
            result = ["data": [["cwd": .string(cwd), "errors": [], "warnings": [], "hooks": [[
                "handlerType": "command", "command": "echo", "eventName": "preToolUse", "key": "h",
            ]]]]]
        case "plugin/installed" where behaviour.plugin:
            result = ["marketplaces": [["name": "local", "plugins": [[
                "id": "p", "name": "p", "installed": true, "enabled": true,
            ]]]], "marketplaceLoadErrors": []]
        case "account/read" where behaviour.accountSignedOutFromCall.map { call >= $0 } ?? false:
            result = ["account": nil, "requiresOpenaiAuth": true]
        case "account/read" where lock.withLock({ signedInByLogin }):
            break
        case "account/read":
            switch behaviour.account {
            case .chatgpt: break
            case .signedOut: result = ["account": nil, "requiresOpenaiAuth": true]
            case .apiKey: result = ["account": ["type": "apiKey"], "requiresOpenaiAuth": true]
            }
        case "experimentalFeature/list":
            result = features(result, cursor: params["cursor"]?.stringValue)
        case "mcpServerStatus/list" where behaviour.mcpServer:
            result = ["data": [["name": "files", "authStatus": "unsupported", "tools": [:], "resources": [],
                                "resourceTemplates": []]], "nextCursor": nil]
        case "app/installed" where behaviour.app || lateApp:
            result = ["apps": [["id": "connector", "enabled": true, "callable": true]]]
        case "model/list" where behaviour.modelEdit != nil:
            if let edit = behaviour.modelEdit { result = result.with("data", .array(edit(result["data"]?.arrayValue ?? []))) }
        case "model/list" where behaviour.emptyModels:
            result = ["data": [], "nextCursor": nil]
        case "model/list" where behaviour.pagedModels:
            let data = result["data"]?.arrayValue ?? []
            if params["cursor"]?.stringValue == "models-2" {
                let hidden = data[0].with("id", "gpt-hidden").with("model", "gpt-hidden").with("hidden", true)
                result = ["data": .array(Array(data.dropFirst(2)) + [hidden]), "nextCursor": nil]
            } else {
                result = ["data": .array(Array(data.prefix(2))), "nextCursor": "models-2"]
            }
        case "model/list" where !behaviour.modalities.isEmpty:
            let data = (result["data"]?.arrayValue ?? []).map { model -> JSONValue in
                guard let id = model["id"]?.stringValue, let modalities = behaviour.modalities[id],
                      case var .object(members) = model
                else { return model }
                members["inputModalities"] = modalities.map { .array($0.map { JSONValue.string($0) }) }
                return .object(members)
            }
            result = result.with("data", .array(data))
        default:
            break
        }
        return result
    }

    private func config(_ result: JSONValue) -> JSONValue {
        var result = result.editing(["config"]) { $0.with("web_search", .string(behaviour.webSearch)) }
        if !behaviour.extraLayers.isEmpty {
            result = result.with("layers", .array((result["layers"]?.arrayValue ?? []) + behaviour.extraLayers))
        }
        if behaviour.foreignOrigin {
            result = result.editing(["origins", "web_search", "name"]) { $0.with("file", "/Users/tester/.codex/config.toml") }
        }
        return result
    }

    /// A later Codex's skills: the ones it no longer seeds gone, the ones it
    /// seeds since enabled unless the config names them off, and a skill of
    /// the user's own if asked for.
    private func skills(_ result: JSONValue, call: Int) -> JSONValue {
        guard let version = behaviour.version else { return result }
        return result.editingFirst(["data"]) { entry in
            var skills = (entry["skills"]?.arrayValue ?? []).filter {
                !version.goneSkills.contains($0["name"]?.stringValue ?? "")
            }
            for name in version.newSkills + (call >= 2 ? version.lateSkills : []) {
                skills.append(["description": "A skill Codex ships with.", "enabled": .bool(!written.skillsOff.contains(name)),
                               "name": .string(name),
                               "path": .string("\(codexHome)/skills/.system/\(name)/SKILL.md"), "pluginId": nil,
                               "scope": "system"])
            }
            if version.userSkill {
                skills.append(["description": "A skill of the user's.", "enabled": true, "name": "my-notes",
                               "path": "/Users/tester/.agents/skills/my-notes/SKILL.md", "pluginId": nil,
                               "scope": "user"])
            }
            return entry.with("skills", .array(skills))
        }
    }

    /// A later Codex's flags over the fixture's: each of its flags on by
    /// default unless the config sets it `false` — a removed one, and one
    /// stuck on, whatever the config says.
    private func versionFeatures(_ data: [JSONValue]) -> [JSONValue] {
        guard let version = behaviour.version else { return data }
        var data = data
        func set(_ name: String, stage: String, enabled: Bool) {
            let entry: JSONValue = ["name": .string(name), "stage": .string(stage), "displayName": nil,
                                    "description": nil, "announcement": nil, "enabled": .bool(enabled),
                                    "defaultEnabled": true]
            if let index = data.firstIndex(where: { $0["name"]?.stringValue == name }) {
                data[index] = entry
            } else {
                data.append(entry)
            }
        }
        for flag in version.flags {
            let stage = version.graduated.contains(flag.name) ? "removed" : flag.stage
            let switchedOff = written.features[flag.name] == false && stage != "removed"
                && !version.stuckOn.contains(flag.name)
            set(flag.name, stage: stage, enabled: !switchedOff)
        }
        for name in version.removedEnabled { set(name, stage: "removed", enabled: true) }
        for name in version.graduated where !version.flags.contains(where: { $0.name == name }) {
            set(name, stage: "removed", enabled: true)
        }
        return data
    }

    private func features(_ result: JSONValue, cursor: String?) -> JSONValue {
        var data = versionFeatures(result["data"]?.arrayValue ?? [])
        for name in behaviour.enabledFeatures {
            if let index = data.firstIndex(where: { $0["name"]?.stringValue == name }) {
                data[index] = data[index].with("enabled", true)
            } else {
                data.append(["name": .string(name), "stage": "stable", "displayName": nil, "description": nil,
                             "announcement": nil, "enabled": true, "defaultEnabled": true])
            }
        }
        for name in behaviour.disabledFeatures {
            if let index = data.firstIndex(where: { $0["name"]?.stringValue == name }) {
                data[index] = data[index].with("enabled", false)
            }
        }
        if let edit = behaviour.featureEdit { data = edit(data) }
        guard behaviour.featurePages > 1 else { return ["data": .array(data), "nextCursor": nil] }
        let page = cursor.flatMap { Int($0.dropFirst("page-".count)) } ?? 0
        let size = (data.count + behaviour.featurePages - 1) / behaviour.featurePages
        let slice = Array(data.dropFirst(page * size).prefix(size))
        let next: JSONValue = page + 1 < behaviour.featurePages ? .string("page-\(page + 1)") : nil
        return ["data": .array(slice), "nextCursor": next]
    }

    private func threadStart(_ process: FakeCodexProcess, id: JSONValue, params: JSONValue) {
        let thread = lock.withLock { () -> String in
            threadCount += 1
            return "thread-\(threadCount)"
        }
        let model = params["model"]?.stringValue
        let values = values(thread: thread, model: model)
        guard var result = CodexWireFixtures.result(for: "thread/start", values) else { return }
        var started = CodexWireFixtures.afterThreadStart.map { CodexWireFixtures.filled($0, values) }
        if let version = behaviour.version?.cliVersion ?? behaviour.reportsVersion {
            result = result.editing(["thread"]) { $0.with("cliVersion", .string(version)) }
            started = started.map {
                $0.replacingOccurrences(of: #""cliVersion":"\#(CodexRecipe.testedVersion)""#,
                                        with: #""cliVersion":"\#(version)""#)
            }
        }
        if let model = behaviour.reportsModel { result = result.with("model", .string(model)) }
        if let edit = behaviour.threadEdit { result = edit(result) }
        process.answer([line(id: id, result: result)] + started)
    }

    private func turnStart(_ process: FakeCodexProcess, id: JSONValue, params: JSONValue) {
        let thread = params["threadId"]?.stringValue ?? "?"
        let turn = lock.withLock { () -> String in
            turnCount += 1
            live = (thread, "turn-\(turnCount)")
            return "turn-\(turnCount)"
        }
        let response = line(id: id, result: CodexWireFixtures.result(for: "turn/start", values(turn: turn)) ?? .null)
        let lines = Self.echoingImages(filled(CodexWireFixtures.turn, thread: thread, turn: turn),
                                       input: params["input"])
        let started = Array(lines.prefix(1))
        switch behaviour.turn {
        case .answer:
            finished()
            process.answer([response] + lines)
        case let .hold(count):
            process.answer([response] + lines.prefix(count))
        case .deltasBeforeResponse:
            finished()
            process.answer(Array(lines.prefix(6)) + [response] + lines.dropFirst(6))
        case let .toolItem(type):
            let item = filled(CodexWireFixtures.toolItem, thread: thread, turn: turn)
                .map { $0.replacingOccurrences(of: #""type":"commandExecution""#, with: #""type":"\#(type)""#) }
            process.answer([response] + started + item)
        case let .serverRequest(method):
            process.answer([response] + started + [serverRequest(method, thread: thread, turn: turn)])
        case let .notification(raw):
            finished()
            process.answer([response] + started
                + [CodexWireFixtures.filled(raw, values(thread: thread, turn: turn))] + lines.dropFirst())
        case .rateLimited:
            finished()
            process.answer([response] + filled(CodexWireFixtures.rateLimitedTurn, thread: thread, turn: turn))
        case let .dieMidTurn(count):
            process.answer([response] + lines.prefix(count))
            process.exit(1)
        case .lateEventsFirst:
            finished()
            let stale = filled([CodexWireFixtures.turn[4], CodexWireFixtures.turn[9],
                                CodexWireFixtures.turn[11]], thread: "thread-dropped", turn: "turn-old")
            let earlier = filled([CodexWireFixtures.turn[9], CodexWireFixtures.turn[4]],
                                 thread: thread, turn: "turn-earlier")
            process.answer(stale + earlier + [response] + lines)
        case .silent:
            process.answer([response])
        case .answerThenExit:
            finished()
            process.answer([response] + lines)
            process.exit(0)
        case .otherThreadMidTurn:
            finished()
            let other = filled([CodexWireFixtures.turn[4]], thread: "thread-other", turn: turn)
            process.answer([response] + lines.prefix(5) + other + lines.dropFirst(5))
        case let .endsWith(status, text):
            finished()
            let kept = text ? lines : lines.filter { !$0.contains("item/agentMessage/delta") }
            process.answer([response] + kept.map {
                $0.contains(#""method":"turn/completed""#)
                    ? $0.replacingOccurrences(of: #""status":"completed""#, with: #""status":"\#(status)""#) : $0
            })
        }
    }

    private func finished() { lock.withLock { live = nil } }

    /// A turn whose input carries an image: its `userMessage` item — started
    /// and completed — echoes that input, the image's data URL whole, as
    /// `fake-codex.sh` does and the real server is believed to (INFERRED,
    /// ENGINES §4b I7). A text-only turn keeps the fixture's lines.
    static func echoingImages(_ lines: [String], input: JSONValue?) -> [String] {
        guard let items = input?.arrayValue, items.contains(where: { $0["type"]?.stringValue == "image" }) else {
            return lines
        }
        let echo = JSONValue.array(items.map { item in
            item["type"]?.stringValue == "text" && item["text_elements"] == nil ? item.with("text_elements", []) : item
        })
        return lines.map { line in
            guard let value = JSONValue(parsing: line), value["params"]?["item"]?["type"]?.stringValue == "userMessage"
            else { return line }
            return value.editing(["params", "item"]) { $0.with("content", echo) }.encoded() ?? line
        }
    }

    func serverRequest(_ method: String, thread: String, turn: String) -> String {
        let id = lock.withLock { () -> String in
            requestCount += 1
            return "srv-\(requestCount)"
        }
        let ids: [String: JSONValue] = ["threadId": .string(thread), "turnId": .string(turn)]
        let params: JSONValue = switch method {
        case "item/commandExecution/requestApproval", "item/fileChange/requestApproval":
            .object(ids.merging(["itemId": "item-tool", "startedAtMs": 1_791_229_700_600]) { $1 })
        case "item/tool/requestUserInput":
            .object(ids.merging(["itemId": "item-tool", "isBlocking": true, "questions": []]) { $1 })
        case "mcpServer/elicitation/request":
            ["serverName": "files", "threadId": .string(thread), "turnId": .string(turn), "mode": "form",
             "message": "?", "requestedSchema": ["type": "object", "properties": [:]]]
        case "item/permissions/requestApproval":
            .object(ids.merging(["itemId": "item-tool", "startedAtMs": 1, "cwd": .string(cwd),
                                 "permissions": [:]]) { $1 })
        case "item/tool/call":
            .object(ids.merging(["callId": "call-1", "tool": "t", "arguments": [:]]) { $1 })
        case "account/chatgptAuthTokens/refresh":
            ["reason": "unauthorized"]
        case "applyPatchApproval":
            ["callId": "call-1", "conversationId": .string(thread), "fileChanges": [:]]
        case "execCommandApproval":
            ["callId": "call-1", "conversationId": .string(thread), "command": ["ls"], "cwd": .string(cwd),
             "parsedCmd": []]
        default:
            [:]
        }
        return encoded(["id": .string(id), "method": .string(method), "params": params])
    }

    func filled(_ lines: [String], thread: String, turn: String = "turn-0") -> [String] {
        lines.map { CodexWireFixtures.filled($0, values(thread: thread, turn: turn)) }
    }

    private func line(id: JSONValue, result: JSONValue) -> String {
        encoded(["id": id, "result": result])
    }

    private func line(id: JSONValue, error code: Int64) -> String {
        encoded(["id": id, "error": ["code": .int(code), "message": "refused by the fake"]])
    }

    private func encoded(_ value: JSONValue) -> String { value.encoded() ?? "{}" }
}

/// Launches fake app-servers and remembers what it was asked to run.
final class FakeCodexHost: ProcessHost, @unchecked Sendable {
    private let lock = NSLock()
    private var specs: [SpawnSpec] = []
    private var made: [(process: FakeCodexProcess, server: FakeCodexServer)] = []
    /// The behaviour of the next process, and of every one after it.
    var behaviour: CodexBehaviour
    /// Every process launched from now on holds its answers until `release()`.
    var holdsAnswers = false
    /// Launches fail: the binary is there but cannot be started.
    var failsToLaunch = false

    init(_ behaviour: CodexBehaviour = .standard) { self.behaviour = behaviour }

    var launches: [SpawnSpec] { lock.withLock { specs } }
    var processes: [FakeCodexProcess] { lock.withLock { made.map(\.process) } }
    var servers: [FakeCodexServer] { lock.withLock { made.map(\.server) } }
    var last: FakeCodexProcess? { processes.last }
    var lastServer: FakeCodexServer? { servers.last }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        let (behaviour, holds, fails) = lock.withLock { (self.behaviour, holdsAnswers, failsToLaunch) }
        if fails { throw POSIXError(.ENOEXEC) }
        let process = FakeCodexProcess(pid: Int32(6000 + lock.withLock { made.count }))
        let server = FakeCodexServer(behaviour: behaviour, spec: spec)
        lock.withLock {
            specs.append(spec)
            made.append((process, server))
        }
        if holds { process.hold() }
        process.exitsWhenInputCloses = !behaviour.ignoresInputClosing
        process.onWrite = { process, value in server.received(process, value) }
        return process
    }

    /// Every line any process was written that the pinned schema refuses,
    /// read closed and against the method allow-list (`CodexConformance`):
    /// requests, notifications, and answers to the server's requests.
    func nonConformingLines() async -> [String] {
        var problems: [String] = []
        for process in processes {
            for line in process.written {
                guard let value = JSONValue(parsing: line) else {
                    problems.append("not JSON: \(line.utf8.count) bytes")
                    continue
                }
                if value["method"] != nil {
                    problems += value["id"] != nil
                        ? await CodexConformance.outboundRequest(line)
                        : await CodexConformance.outboundNotification(line)
                } else if let id = value["id"]?.stringValue, let method = process.serverRequestMethod(id) {
                    problems += await CodexConformance.answer(line, toServerRequest: method)
                } else {
                    problems.append("an answer to a request the server never sent")
                }
            }
        }
        return problems
    }
}

/// A login shell whose environment has what Codex must never be given —
/// API keys, an access token, the user's own CODEX_HOME — and what it must
/// keep.
final class CodexShellHost: ProcessHost, @unchecked Sendable {
    func launch(_: SpawnSpec) throws -> any RunningProcess {
        let process = FakeClaudeProcess()
        let entries = ["PATH=/usr/bin:/bin", "HOME=/Users/tester", "CODEX_HOME=/Users/tester/.codex",
                       "OPENAI_API_KEY=sk-not-a-real-key", "CODEX_API_KEY=not-a-real-key",
                       "CODEX_ACCESS_TOKEN=not-a-real-token", "HTTPS_PROXY=http://proxy.example:8080"]
        // `\0MARKER\0`, then `env -0`'s NUL-ended entries (`LoginShell.parse`).
        let body = "\u{0}\(LoginShell.marker)\u{0}" + entries.joined(separator: "\u{0}") + "\u{0}"
        process.emit([body])
        process.exit(0)
        return process
    }
}

/// A clock that moves only when the test says.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant = ContinuousClock.now

    func now() -> ContinuousClock.Instant { lock.withLock { instant } }
    func advance(_ duration: Duration) { lock.withLock { instant = instant.advanced(by: duration) } }
}

enum CodexTestbed {
    /// How long a Codex engine test waits for what it can observe — a line
    /// written, a stream ended, a process gone. Each wait returns as soon as
    /// its condition holds, so this costs a passing run nothing; it only
    /// decides how long a broken engine takes to fail.
    ///
    /// Measured on this Mac, 2026-10-10 to 10-15, while other lanes built at
    /// load averages of 18 to 78: in full parallel runs of the 589 tests the
    /// pre-flight alone took longer than 10 s, so the 5 s waits ran out with
    /// nothing heard at all (the sign-in test "a completion read before the
    /// start's answer still comes after the challenge…" on every one of its
    /// 20 cases), 10 s waits for `turn/start` ran out in the interrupt,
    /// tripwire, conversation, ordering and log-read suites (87 issues in one
    /// run), and the interrupt test that then went on out of order passed
    /// its one-minute limit. Every one passes alone in about 1 s, and the
    /// whole run passed at loads under 15. A minute, with five-minute time
    /// limits around it, keeps these tests for engine bugs, not for the
    /// Mac's load.
    ///
    /// Every engine timer a wait must tell apart from — an idle teardown, a
    /// turn-start timeout the test means not to reach — is set at least ten
    /// times longer than this, so a wider wait never lets the wrong timer
    /// pass for the right ending.
    static let wait: Duration = .seconds(60)

    /// A fresh, empty support folder per test.
    static func paths() -> CodexRecipe.Paths {
        CodexRecipe.Paths(support: FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-codex-tests-\(UUID().uuidString)", isDirectory: true))
    }

    static func engine(_ host: FakeCodexHost, paths: CodexRecipe.Paths = paths(),
                       requestTimeout: Duration = .seconds(2),
                       turnStartTimeout: Duration = .seconds(2),
                       receiptTimeout: Duration = .milliseconds(300),
                       controlIdleTeardown: Duration = .seconds(600),
                       idleTeardown: Duration = .seconds(30 * 60),
                       turnWaitTimers: ManualTimers? = nil,
                       clock: TestClock? = nil,
                       locates: Bool = true,
                       learnStore: any CodexLearnStore = InMemoryCodexLearnStore(),
                       glintBuild: String = "0.4.0 (1)",
                       browserSignInTimeout: Duration = .seconds(15 * 60)) -> CodexEngine
    {
        var configuration = CodexEngine.Configuration(
            paths: paths,
            clientVersion: "0.4.0-test",
            requestTimeout: requestTimeout,
            turnStartTimeout: turnStartTimeout,
            receiptTimeout: receiptTimeout,
            quitGrace: .milliseconds(200),
            statusTimeout: .seconds(2),
            idleTeardown: idleTeardown,
            controlIdleTeardown: controlIdleTeardown,
            learnStore: learnStore,
            respawnBackoff: [.zero]
        )
        configuration.glintBuild = glintBuild
        configuration.browserSignInTimeout = browserSignInTimeout
        if let turnWaitTimers {
            configuration.turnWaitTimer = { await turnWaitTimers.sleep($0) }
        }
        if let clock { configuration.now = { clock.now() } }
        return CodexEngine(
            host: host,
            locator: CLILocator(fileProbe: CLILocator.FileProbe { locates && $0.hasSuffix("/.local/bin/codex") }),
            shell: LoginShell(host: CodexShellHost()),
            configuration: configuration
        )
    }

    /// Glint's own system prompt by default — no skill on — so a fresh
    /// process starts one thread for it (XR-22); a test about a prompt of
    /// the user's names one, and sees the checking thread before it.
    static func request(user: String = "Rewrite the text inside <selection>.\n\n<selection>hi</selection>",
                        system: String = PromptBuilder.systemPrompt(), model: String = Request.engineDefaultModel,
                        effort: Effort = .low) -> Request
    {
        Request(profile: .readOnly, system: system, user: user, model: model, effort: effort)
    }

    /// The pre-flight's calls on a fresh process, in order: the handshake,
    /// then the server checks.
    static let serverChecks = ["initialize", "configRequirements/read", "config/read", "skills/list",
                               "hooks/list", "plugin/installed"]
    /// A new thread's on a fresh process: the models (once per spawn, MD-2),
    /// the thread and its checks, then the account (XR-22). With Glint's own
    /// prompt — the warm thread's, and a request's that carries no skill.
    static let threadChecks = ["model/list", "thread/start", "experimentalFeature/list", "mcpServerStatus/list",
                               "app/installed", "account/read"]
    /// The same for a request with a prompt of the user's: the checking
    /// thread carries Glint's own, then is dropped once the account passes,
    /// and the conversation's thread is started with the user's and checked
    /// again.
    static let userPromptThreadChecks = threadChecks + ["thread/unsubscribe", "thread/start",
                                                        "experimentalFeature/list", "mcpServerStatus/list",
                                                        "app/installed"]
}
