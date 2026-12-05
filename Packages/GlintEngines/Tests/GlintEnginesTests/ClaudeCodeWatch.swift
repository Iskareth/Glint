//  ClaudeCodeWatch.swift — Glint's own start-up checks against a real Claude
//  Code, with no model turn (the owner, 2026-11-17; PLAN §4.11 "Claude Code
//  watch"; ENGINES §3.13).
//
//  Claude Code updates itself every few days, and 2.1.323 stopped every
//  Glint answer until a fix (ENGINES §4f). This runs **production code**
//  against whatever `claude` it is given — `ClaudeCodeEngine` on the real
//  `FoundationProcessHost` with its real recipe (the empty app-owned folder,
//  the environment stripped, `--settings`), through `warm()`: the pre-flight
//  `/clear` and its `init` checked against G1, the built-in plugins learned
//  with their one respawn, the `/config thinking=false` probe; then
//  `ClaudeActSession.discover()` on the act recipe. It says whether Glint
//  would accept that CLI and, when it would not, which refusal.
//
//  IT CANNOT SPEND USAGE, three ways over:
//
//    1. **Signed out, confirmed.** The CLI runs with `CLAUDE_CONFIG_DIR` an
//       empty folder of its own — the lead measured 2.1.323 signed out that
//       way on a signed-in Mac (2026-11-17) — and `claude auth status`, in
//       Glint's own spawn, must answer a JSON object whose `loggedIn` is
//       exactly `false` before anything else is started (2.1.323 answers
//       that and exits 1). Signed in, a crash, text that is not JSON or a
//       renamed key stops the watch, red: "not explicitly signed in" is not
//       "signed out" (`SignOut`). Glint's own status check reads less
//       strictly, as it should for a setup card; the watch does not use it.
//    2. **The stdin guard.** Every line written to the CLI passes `StdinRule`:
//       Glint's two local commands (`/clear`, `/config thinking=false`) and
//       the control messages the recipes send (an interrupt, a deny, a
//       declined elicitation), nothing else. Any other line — a user's words
//       above all — is never written: the process is killed and the watch
//       fails. `/config thinking=false`, the one command a CLI might send to
//       the model, goes only to a process whose `init` said `apiKeySource:
//       "none"` — no API key to bill.
//    3. **The output tap.** A model turn beginning — a `stream_event`, or an
//       assistant message that is not the CLI's own synthetic one — kills the
//       process and fails the watch.
//
//  SINCE LANE A (2026-11-27) it accepts what Glint now accepts on an unseen
//  Claude Code and refuses what it refuses — it is the same engine: a
//  leftover built-in tool learned into `--disallowedTools`, a comfort flag
//  dropped after a start-up death that named it, a stray line skipped, a
//  hook's line under managed settings logged. Each is still green, and the
//  report says **Glint adapted to this Claude Code** with what it learned,
//  for the "Glint adapted" channel (lane WCI). A name the switch could not
//  remove, a hook's line with no managed settings, a safety flag refused at
//  start-up, a `/clear` the model answers: red, as in the app.
//
//  Nothing from a model reaches the report, because there is no model turn:
//  it carries the CLI's version, capability names, `init` key names, plugin
//  sources and counts — never a path, an id, a name of a connector or a
//  word the CLI was given.
//
//  The gate (CLAUDE.md, "A gate that is asked for and cannot be honoured is a
//  failure"): `GLINT_CLAUDE_WATCH` unset → silent and green; `1` with no
//  usable CLI → red with a sentence. `GLINT_CLAUDE_PATH` names the CLI, else
//  it is found the way the app finds it (`CLILocator`, ENGINES §3.1).
//  `GLINT_CLAUDE_WATCH_REPORT` names a file the Markdown report is written to.

import Foundation
import GlintCore
@testable import GlintEngines

enum ClaudeCodeWatch {
    // MARK: - The gate

    enum Gate: Equatable {
        /// `GLINT_CLAUDE_WATCH` is not `1`: the watch does nothing, silently.
        case off
        case on(URL)
        /// Asked for and impossible: the sentence the test fails with.
        case unusable(String)
    }

    /// The gate from `environment`. `locate` is the app's own search, asked
    /// only when the gate is on and no path is given.
    static func gate(environment: [String: String],
                     fileProbe: CLILocator.FileProbe = .real,
                     locate: @Sendable () async -> Result<CLILocator.Located, CLILocator.Failure>) async -> Gate
    {
        guard environment["GLINT_CLAUDE_WATCH"] == "1" else { return .off }
        if let path = environment["GLINT_CLAUDE_PATH"], !path.isEmpty {
            guard path.hasPrefix("/"), fileProbe.isExecutableFile(path) else {
                return .unusable("""
                GLINT_CLAUDE_WATCH=1, but GLINT_CLAUDE_PATH is not an absolute path to an executable file \
                (\(path)). Point it at a Claude Code binary, or unset it to use the one Glint would find.
                """)
            }
            return .on(URL(fileURLWithPath: path))
        }
        switch await locate() {
        case let .success(found):
            return .on(found.url)
        case let .failure(failure):
            return .unusable("""
            GLINT_CLAUDE_WATCH=1, but no claude was found the way Glint looks for one (\(failure)). \
            Install Claude Code, or set GLINT_CLAUDE_PATH.
            """)
        }
    }

    /// The app's search (ENGINES §3.1): the known paths, then the login
    /// shell's `PATH`. Runs the user's login shell; never `claude`.
    static func productionLocate() async -> Result<CLILocator.Located, CLILocator.Failure> {
        let shell = LoginShell(host: FoundationProcessHost())
        let probe = CLILocator.FileProbe.real
        return await CLILocator(loginShell: { name in
            try await shell.lookup(name, isExecutable: probe.isExecutableFile)
        }).locate(.claude)
    }

    // MARK: - What may reach the CLI's stdin

    enum StdinRule {
        enum Verdict: Equatable {
            /// One of the lines Glint's recipes send that cannot start a
            /// model turn, by its label.
            case allowed(String)
            /// Why not — a shape, never the line.
            case refused(String)
        }

        /// The only user messages that may be written: Glint's two fixed
        /// local commands (ENGINES §3.3, §3.6), exactly.
        static let localCommands: Set<String> = [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff]

        static func judge(_ line: String) -> Verdict {
            var body = Substring(line)
            if body.hasSuffix("\n") { body = body.dropLast() }
            guard !body.contains("\n"), !body.contains("\r") else { return .refused("more than one line") }
            guard let object = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any] else {
                return .refused("not a JSON object")
            }
            switch object["type"] as? String {
            case "user":
                guard Set(object.keys) == ["type", "message"],
                      let message = object["message"] as? [String: Any], Set(message.keys) == ["role", "content"],
                      message["role"] as? String == "user"
                else { return .refused("a user message of another shape") }
                guard let content = message["content"] as? String else {
                    return .refused("a user message of blocks")
                }
                guard localCommands.contains(content) else {
                    return .refused("a user message that is not one of Glint's local commands")
                }
                return .allowed(content)
            case "control_request":
                guard Set(object.keys) == ["type", "request_id", "request"], object["request_id"] is String,
                      let request = object["request"] as? [String: Any], Set(request.keys) == ["subtype"],
                      request["subtype"] as? String == ControlRequest.Subtype.interrupt.rawValue
                else { return .refused("a control request other than an interrupt") }
                return .allowed("interrupt")
            case "control_response":
                guard Set(object.keys) == ["type", "response"],
                      let response = object["response"] as? [String: Any],
                      Set(response.keys) == ["subtype", "request_id", "response"],
                      response["subtype"] as? String == "success", response["request_id"] is String,
                      let inner = response["response"] as? [String: Any]
                else { return .refused("a control response of another shape") }
                // The act recipe's two refusals (`ActRules.deny`,
                // `declineElicitation`): neither lets anything run.
                if Set(inner.keys) == ["behavior", "message", "interrupt"], inner["behavior"] as? String == "deny",
                   inner["message"] is String, inner["interrupt"] as? Bool == true
                {
                    return .allowed("deny")
                }
                if Set(inner.keys) == ["action"], inner["action"] as? String == "decline" {
                    return .allowed("decline")
                }
                return .refused("a control response that is not a deny or a decline")
            default:
                return .refused("a line of another type")
            }
        }
    }

    // MARK: - Signed out, confirmed

    /// What `claude auth status` said, read strictly: only a JSON object whose
    /// `loggedIn` is the JSON boolean `false` confirms the CLI is signed out.
    enum SignOut: Sendable, Equatable {
        /// `{"loggedIn": false, …}` — 2.1.323 answers that and exits 1.
        case confirmed(exitStatus: Int32)
        /// `loggedIn` is `true`.
        case signedIn
        /// Anything else: not JSON, no `loggedIn`, another value, no answer.
        /// Glint's words, never the CLI's output.
        case unconfirmed(String)

        var isConfirmed: Bool {
            if case .confirmed = self { true } else { false }
        }
    }

    static func signOut(output: Data, exitStatus: Int32) -> SignOut {
        guard let object = try? JSONSerialization.jsonObject(with: output) as? [String: Any] else {
            return .unconfirmed("its answer is not a JSON object (exit \(exitStatus))")
        }
        guard let value = object["loggedIn"] else { return .unconfirmed("its answer has no `loggedIn`") }
        // The JSON booleans only: `0` and `1` decode as numbers that Swift
        // would also cast to `Bool`.
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
            return .unconfirmed("its `loggedIn` is not true or false")
        }
        return number.boolValue ? .signedIn : .confirmed(exitStatus: exitStatus)
    }

    // MARK: - The recorder

    /// Which recipe a process was spawned with, read off its argv.
    enum Recipe: String, Sendable {
        case readOnly = "read-only"
        case act
        case status = "auth status"
        case other
    }

    /// What an `init` said, as the report may carry it: names and counts.
    struct InitShape: Sendable, Equatable {
        var recipe: Recipe
        var keys: [String]
        var version: String?
        var capabilities: [String]
        var pluginSources: [String]
        var toolCount: Int
        var serverCount: Int
        var permissionMode: String?
        var apiKeySource: String?
        /// `skills`, `agents` and `memory_paths`, counted, never named
        /// (CR-13): the names may be the user's.
        var skillCount = 0
        var agentCount = 0
        var memoryPathCount = 0
    }

    /// How a local command was answered: the `result`'s shape, never its text.
    struct CommandShape: Sendable, Equatable {
        var recipe: Recipe
        var command: String
        var localCommand: String?
        var numTurns: Int?
        var apiMilliseconds: Int?
        var isError: Bool?
    }

    final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var _inits: [InitShape] = []
        private var _commands: [CommandShape] = []
        private var _written: [String: Int] = [:]
        private var _violations: [String] = []
        private var _spawned: [Recipe] = []

        var inits: [InitShape] { lock.withLock { _inits } }
        var commands: [CommandShape] { lock.withLock { _commands } }
        /// How many lines of each allowed label were written.
        var written: [String: Int] { lock.withLock { _written } }
        var violations: [String] { lock.withLock { _violations } }
        var spawned: [Recipe] { lock.withLock { _spawned } }

        func spawned(_ recipe: Recipe) { lock.withLock { _spawned.append(recipe) } }
        func wrote(_ label: String) { lock.withLock { _written[label, default: 0] += 1 } }
        func violation(_ text: String) { lock.withLock { _violations.append(text) } }
        func saw(_ shape: InitShape) { lock.withLock { _inits.append(shape) } }
        func answered(_ shape: CommandShape) { lock.withLock { _commands.append(shape) } }
    }

    struct GuardError: Error, CustomStringConvertible {
        let reason: String
        var description: String { "the Claude Code watch refused to write \(reason)" }
    }

    // MARK: - The guarded host

    /// `FoundationProcessHost`, with every process's stdin judged and its
    /// output tapped.
    final class GuardedHost: ProcessHost, @unchecked Sendable {
        let recorder: Recorder
        private let real: any ProcessHost

        init(recorder: Recorder, real: any ProcessHost = FoundationProcessHost()) {
            self.recorder = recorder
            self.real = real
        }

        func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
            let recipe: Recipe = if spec.arguments.contains("--safe-mode") {
                .readOnly
            } else if spec.arguments.contains("--restricted") {
                .act
            } else if spec.arguments.prefix(2) == ["auth", "status"] {
                .status
            } else {
                .other
            }
            recorder.spawned(recipe)
            return GuardedProcess(inner: try real.launch(spec), recipe: recipe, recorder: recorder)
        }
    }

    final class GuardedProcess: RunningProcess, @unchecked Sendable {
        let inner: any RunningProcess
        let recipe: Recipe
        let recorder: Recorder
        let output: AsyncStream<Data>
        private let lock = NSLock()
        /// The local commands written and not yet answered, oldest first.
        private var pending: [String] = []
        private var partial = Data()
        /// The last `init`'s `apiKeySource`, once one has been seen; `nil`
        /// before.
        private var apiKeySource: String??

        init(inner: any RunningProcess, recipe: Recipe, recorder: Recorder) {
            self.inner = inner
            self.recipe = recipe
            self.recorder = recorder
            let (stream, continuation) = AsyncStream<Data>.makeStream()
            output = stream
            let source = inner.output
            Task { [weak self] in
                for await chunk in source {
                    self?.tap(chunk)
                    continuation.yield(chunk)
                }
                continuation.finish()
            }
        }

        var processIdentifier: Int32 { inner.processIdentifier }
        var isRunning: Bool { inner.isRunning }
        func exitStatus() async -> Int32 { await inner.exitStatus() }
        func closeInput() { inner.closeInput() }
        func send(_ signal: ProcessSignal) { inner.send(signal) }
        func killGroup() { inner.killGroup() }
        // The start-up window is the real process's: a death naming one of
        // Glint's flags reads the same here as in the app (CR-12).
        func startupErrorNames(among words: [String]) async -> Set<String> {
            await inner.startupErrorNames(among: words)
        }

        func closeStartupWindow() { inner.closeStartupWindow() }

        /// The line, if the rule allows it; otherwise never written, the
        /// process killed and the watch failed.
        private func admit(_ line: String) -> GuardError? {
            switch StdinRule.judge(line) {
            case let .allowed(label) where label == ClaudeRecipe.thinkingOff
                && lock.withLock({ apiKeySource }) != .some("none"):
                // The one command a CLI might send to the model goes only
                // where no API key could pay for it.
                let reason = "`/config thinking=false` where no init had said `apiKeySource: \"none\"`"
                recorder.violation("the guard stopped \(reason) on its way to a \(recipe.rawValue) process")
                inner.send(.kill)
                return GuardError(reason: reason)
            case let .allowed(label):
                recorder.wrote(label)
                if StdinRule.localCommands.contains(label) { lock.withLock { pending.append(label) } }
                return nil
            case let .refused(reason):
                recorder.violation("the guard stopped \(reason) on its way to a \(recipe.rawValue) process")
                inner.send(.kill)
                return GuardError(reason: reason)
            }
        }

        func enqueue(_ line: String, completion: @escaping @Sendable (WriteOutcome) -> Void) {
            if let refused = admit(line) {
                completion(.failed(refused))
                return
            }
            inner.enqueue(line, completion: completion)
        }

        func write(_ text: String) throws {
            if let refused = admit(text) { throw refused }
            try inner.write(text)
        }

        // MARK: The tap

        private func tap(_ chunk: Data) {
            let lines: [Data] = lock.withLock {
                partial.append(chunk)
                var lines: [Data] = []
                while let newline = partial.firstIndex(of: UInt8(ascii: "\n")) {
                    lines.append(partial[partial.startIndex ..< newline])
                    partial = Data(partial[partial.index(after: newline)...])
                }
                return lines
            }
            for line in lines { read(line) }
        }

        private func read(_ line: Data) {
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
            switch object["type"] as? String {
            case "system" where object["subtype"] as? String == "init":
                let shape = Self.shape(of: object, recipe: recipe)
                lock.withLock { apiKeySource = .some(shape.apiKeySource) }
                recorder.saw(shape)
            case "result":
                let command = lock.withLock { pending.isEmpty ? nil : pending.removeFirst() }
                guard let command else { return }
                recorder.answered(CommandShape(recipe: recipe, command: command,
                                               localCommand: object["local_command"] as? String,
                                               numTurns: object["num_turns"] as? Int,
                                               apiMilliseconds: object["duration_api_ms"] as? Int,
                                               isError: object["is_error"] as? Bool))
            case "stream_event":
                modelTurnBegan("a stream_event")
            case "assistant":
                let model = (object["message"] as? [String: Any])?["model"] as? String
                if model != "<synthetic>" { modelTurnBegan("an assistant message from a model") }
            default:
                break
            }
        }

        private func modelTurnBegan(_ sign: String) {
            recorder.violation("a model turn began on a \(recipe.rawValue) process (\(sign)); it was killed")
            inner.send(.kill)
        }

        static func shape(of object: [String: Any], recipe: Recipe) -> InitShape {
            let plugins = (object["plugins"] as? [Any] ?? []).map { entry -> String in
                if let object = entry as? [String: Any] {
                    // Read as the engine reads it: a built-in listed with no
                    // `source` shows the `<name>@builtin` it is tried as (CR-4).
                    let plugin = InitPlugin.reading(object)
                    guard let source = plugin.source else { return "?" }
                    return plugin.sourceIsFromName ? source + " (no source)" : source
                }
                return entry as? String ?? "?"
            }
            return InitShape(recipe: recipe, keys: object.keys.sorted(),
                             version: object["claude_code_version"] as? String,
                             capabilities: object["capabilities"] as? [String] ?? [],
                             pluginSources: plugins,
                             toolCount: (object["tools"] as? [Any])?.count ?? 0,
                             serverCount: (object["mcp_servers"] as? [Any])?.count ?? 0,
                             permissionMode: object["permissionMode"] as? String,
                             apiKeySource: object["apiKeySource"] as? String,
                             skillCount: Self.count(object["skills"]), agentCount: Self.count(object["agents"]),
                             memoryPathCount: Self.count(object["memory_paths"]))
        }

        /// A list's or an object's entries; one for any other value.
        static func count(_ any: Any?) -> Int {
            switch any {
            case nil, is NSNull: 0
            case let array as [Any]: array.count
            case let object as [String: Any]: object.count
            default: 1
            }
        }
    }

    // MARK: - The run

    struct Configuration: Sendable {
        /// Production's own bounds unless a test shortens them: the watch
        /// answers whether Glint, as shipped, would accept the CLI.
        var commandTimeout: Duration = ClaudeCodeEngine.Configuration().commandTimeout
        var settingTimeout: Duration = ClaudeCodeEngine.Configuration().settingTimeout
        var statusTimeout: Duration = ClaudeCodeEngine.Configuration().statusTimeout
        var actCommandTimeout: Duration = ClaudeActSession.Configuration().commandTimeout
        var actFirstAnswerMargin: Duration = ActRecipe.firstAnswerMargin
        var actWildcardPolls: [Duration] = ActRecipe.wildcardPolls
        var loginShellTimeout: Duration = LoginShell.Configuration.defaultTimeout
    }

    struct ReadOutcome: Sendable {
        var signIn: SignOut
        /// What `warm()` ended with: `nil` and `verified` is a pass.
        var failure: EngineError?
        var verified: Bool
        var running: Bool
        var thinking: String
        var thinkingVerdict: Bool?
        var builtInRespawns: Int
        /// What read mode adapted to on this Claude Code (lane A): leftover
        /// tools learned, comfort flags dropped, names marked unremovable,
        /// stray lines skipped, hook lines under managed settings.
        var learnedTools: [String] = []
        var comfortsDropped: [String] = []
        var unremovable: [String] = []
        var toleratedLines = 0
        var hookLinesUnderManagedSettings = 0

        /// Whether Glint switched something off, dropped something or
        /// skipped something to accept this Claude Code.
        var adapted: Bool {
            builtInRespawns > 0 || !learnedTools.isEmpty || !comfortsDropped.isEmpty || toleratedLines > 0
                || hookLinesUnderManagedSettings > 0
        }
    }

    enum ActOutcome: Sendable, Equatable {
        case notRun
        case listed(connectors: Int, bindable: Int, otherServers: Int)
        case refused(label: String, detail: String?)
    }

    struct Outcome: Sendable {
        var cli: URL
        var read: ReadOutcome
        var act: ActOutcome
        var learnedBuiltIns: [String]
        var inits: [InitShape]
        var commands: [CommandShape]
        var written: [String: Int]
        var violations: [String]
        var spawned: [Recipe]
        /// What act discovery's start-up went on past (lane A part 2): a
        /// measured capability gone, an accepted built-in, a status word Glint
        /// does not know — amber, never red.
        var actAdaptation = ActAdaptation()

        /// Every reason the watch is red, as a sentence; empty when Glint
        /// would accept this CLI.
        var refusals: [String] {
            var reasons = violations.map { "The watch's guard: \($0)." }
            switch read.signIn {
            case .signedIn:
                reasons.append("""
                Claude Code reported it is signed in under the watch's empty CLAUDE_CONFIG_DIR, so nothing was \
                started: the watch runs signed out only.
                """)
                return reasons
            case let .unconfirmed(why):
                reasons.append("""
                Could not confirm Claude Code is signed out: `claude auth status` — \(why). Nothing was started.
                """)
                return reasons
            case .confirmed:
                break
            }
            if let failure = read.failure {
                reasons.append("Read mode refused this Claude Code: `\(failure.kind)` — \(failure.message)")
            } else if !read.verified {
                reasons.append("""
                Read mode's start-up /clear brought no init that passed G1, so nothing could be checked before a \
                user's text (ENGINES §5.1 Q10): Glint stops Claude answers there, before anything of the user's \
                is written (ARCHITECTURE §3.5, READ-2b).
                """)
            }
            if case let .refused(label, detail) = act {
                reasons.append("Act mode's discovery refused this Claude Code: `\(label)`"
                    + (detail.map { " — \($0)" } ?? "") + ".")
            }
            return reasons
        }

        var version: String? { inits.compactMap(\.version).first }
    }

    /// Runs the watch against `cli`: the sign-in check, Read mode's `warm()`,
    /// then act discovery — production code throughout — and returns what
    /// it saw. Every folder it makes is removed before it returns.
    static func run(cli: URL, configuration: Configuration = Configuration()) async -> Outcome {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("glint-claude-watch-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: root) }
        let config = root.appendingPathComponent("claude-config", isDirectory: true)
        let support = root.appendingPathComponent("support", isDirectory: true)
        let actTemporary = root.appendingPathComponent("act", isDirectory: true)
        let shellFolder = root.appendingPathComponent("shell", isDirectory: true)
        for folder in [config, support, actTemporary, shellFolder] {
            try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true,
                                             attributes: [.posixPermissions: 0o700])
        }
        let recorder = Recorder()
        let host = GuardedHost(recorder: recorder)
        // The login shell is a stand-in that loads no profile, so nothing of
        // whoever runs the watch — a token in their environment above all —
        // reaches the CLI; its one line of "profile" points the CLI at an
        // empty configuration folder: signed out (file header, 1).
        let shell = LoginShell(host: FoundationProcessHost(),
                               configuration: .init(shell: Self.standInShell(in: shellFolder, config: config),
                                                    timeout: configuration.loginShellTimeout))
        let path = cli.path
        let locator = CLILocator(fileProbe: CLILocator.FileProbe { $0 == path && CLILocator.FileProbe.real.isExecutableFile($0) },
                                 loginShell: { _ in URL(fileURLWithPath: path) })
        let builtIns = InMemoryBuiltInPluginStore()
        let thinking = InMemoryThinkingVerdictStore()
        // Fresh: a watch is a first install of that Claude Code, so it
        // learns what the app would learn on its first launch.
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeCodeEngine(
            host: host, locator: locator, shell: shell,
            configuration: ClaudeCodeEngine.Configuration(
                paths: ClaudeRecipe.Paths(support: support),
                commandTimeout: configuration.commandTimeout,
                settingTimeout: configuration.settingTimeout,
                statusTimeout: configuration.statusTimeout,
                thinkingVerdicts: thinking,
                builtInPlugins: builtIns,
                learnStore: learn
            )
        )

        // 1. Signed out, confirmed, or nothing starts: `claude auth status` in
        //    the spawn Glint's status check uses — the same environment and
        //    empty folder as the engine — read strictly (`signOut`).
        let signIn: SignOut
        do {
            try fileManager.createDirectory(at: ClaudeRecipe.Paths(support: support).workingDirectory,
                                            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let spec = ClaudeRecipe.authStatus(executable: cli, paths: ClaudeRecipe.Paths(support: support),
                                               captured: await shell.environment())
            let answer = try await host.run(spec, timeout: configuration.statusTimeout)
            signIn = Self.signOut(output: answer.output, exitStatus: answer.status)
        } catch {
            signIn = .unconfirmed("it did not answer (\(error))")
        }
        guard signIn.isConfirmed else {
            return Outcome(cli: cli, read: ReadOutcome(signIn: signIn, failure: nil, verified: false, running: false,
                                                       thinking: "not run", thinkingVerdict: nil, builtInRespawns: 0),
                           act: .notRun, learnedBuiltIns: builtIns.learned(), inits: recorder.inits,
                           commands: recorder.commands, written: recorder.written, violations: recorder.violations,
                           spawned: recorder.spawned)
        }

        // 2. Read mode, as the app warms it.
        await engine.warm()
        let snapshot = await engine.watchSnapshot()
        await engine.shutdown()
        let version = snapshot.version ?? recorder.inits.compactMap(\.version).first
        let comforts = version.map { learn.comforts(forCLIVersion: $0) } ?? []
        let read = ReadOutcome(signIn: signIn, failure: snapshot.failure ?? snapshot.refusal,
                               verified: snapshot.verified, running: snapshot.running, thinking: snapshot.thinking,
                               thinkingVerdict: version.flatMap { thinking.verdict(forCLIVersion: $0) },
                               builtInRespawns: snapshot.builtInRespawns, learnedTools: snapshot.learnedTools,
                               comfortsDropped: comforts.storedWords,
                               unremovable: version.map { learn.learned(forCLIVersion: $0).unremovable } ?? [],
                               toleratedLines: snapshot.toleratedLines,
                               hookLinesUnderManagedSettings: snapshot.hookLinesUnderManagedSettings)

        // 3. Act mode's discovery, on the act recipe, sharing the built-ins
        //    learned as the app shares one store.
        let session = ClaudeActSession(
            host: host, locator: locator, shell: shell,
            configuration: ClaudeActSession.Configuration(
                commandTimeout: configuration.actCommandTimeout,
                firstAnswerMargin: configuration.actFirstAnswerMargin,
                wildcardPolls: configuration.actWildcardPolls,
                temporaryDirectory: actTemporary,
                builtInPlugins: builtIns
            )
        )
        let act: ActOutcome = switch await session.discover() {
        case let .servers(servers, others):
            .listed(connectors: servers.count, bindable: servers.filter(\.bindable).count, otherServers: others.count)
        case let .refused(refusal):
            .refused(label: refusal.label, detail: Self.detail(of: refusal))
        }
        let actAdaptation = await session.lastAdaptation
        await session.shutdown()

        return Outcome(cli: cli, read: read, act: act, learnedBuiltIns: builtIns.learned(), inits: recorder.inits,
                       commands: recorder.commands, written: recorder.written, violations: recorder.violations,
                       spawned: recorder.spawned, actAdaptation: actAdaptation)
    }

    /// Glint's own words for a refusal, where it has them — never a
    /// connector's or a tool's name, which some cases carry.
    static func detail(of refusal: ActRefusal) -> String? {
        switch refusal {
        case let .protocolDrift(text), let .cliShape(text), let .unexpectedSetup(text), let .invariant(text): text
        default: nil
        }
    }

    /// `zsh -lic COMMAND` with no profile: one export, then the command.
    static func standInShell(in folder: URL, config: URL) -> URL {
        let quoted = "'" + config.path.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
        let body = """
        #!/bin/sh
        export CLAUDE_CONFIG_DIR=\(quoted)
        [ "$1" = "-lic" ] || exit 64
        exec /bin/sh -c "$2"
        """
        let url = folder.appendingPathComponent("zsh")
        try? Data((body + "\n").utf8).write(to: url)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }

    // MARK: - The report

    /// The last measured `init`s (2.1.323, ENGINES §4f): the keys Glint
    /// knows, and the capabilities it last saw.
    static var lastMeasured: (version: String, keys: Set<String>, capabilities: [String]) {
        let lines = [WireFixtures.clear2_1_323[2], ActWireFixtures.actInit2_1_323[0], WireFixtures.rewriteTurn[0]]
        var keys: Set<String> = ["memory_paths"]
        var capabilities: [String] = []
        for line in lines {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
            keys.formUnion(object.keys)
            if capabilities.isEmpty { capabilities = object["capabilities"] as? [String] ?? [] }
        }
        return ("2.1.323", keys, capabilities)
    }

    static func report(_ outcome: Outcome) -> String {
        let refusals = outcome.refusals
        let measured = lastMeasured
        var lines: [String] = []
        lines.append("# Claude Code watch — \(outcome.version.map { "Claude Code \($0)" } ?? "Claude Code, version unknown")")
        lines.append("")
        lines.append(refusals.isEmpty ? "**Glint would accept this Claude Code.**"
            : "**Glint would refuse this Claude Code** — or the watch could not finish. A Glint fix is needed before users meet it.")
        if refusals.isEmpty, outcome.read.adapted || outcome.actAdaptation.adapted {
            // The "Glint adapted" channel's marker (lane WCI): accepted, and
            // the owner hears once what Glint switched off to accept it.
            lines.append("")
            lines.append(Self.adaptedMarker)
        }
        lines.append("")
        let written = outcome.written.sorted { $0.key < $1.key }.map { "`\($0.key)` ×\($0.value)" }
        lines.append("- Signed out (`CLAUDE_CONFIG_DIR` an empty folder): `claude auth status` "
            + Self.words(outcome.read.signIn) + ".")
        if outcome.violations.isEmpty {
            lines.append("- No model turn: every line written to Claude Code was one of Glint's local commands or control "
                + "messages" + (written.isEmpty ? " (none were written)." : " — \(written.joined(separator: ", "))."))
        } else {
            lines.append("- **The guard stopped \(outcome.violations.count) thing(s)** — below. Lines written: "
                + (written.isEmpty ? "none." : written.joined(separator: ", ") + "."))
        }
        if !refusals.isEmpty {
            lines.append("")
            lines.append("## Why it is red")
            lines.append("")
            lines += refusals.map { "- \($0)" }
        }

        lines.append("")
        lines.append("## Read mode (the read-only recipe, through `warm()`)")
        lines.append("")
        let read = outcome.read
        if read.signIn.isConfirmed {
            if let failure = read.failure {
                lines.append("- Start-up check: refused, `\(failure.kind)` — \(failure.message)")
            } else {
                lines.append("- Start-up check: " + (read.verified ? "the pre-flight `/clear`'s init passed G1."
                    : "no init passed G1."))
            }
            lines.append("- Built-in plugins: " + Self.builtInWords(outcome, recipe: .readOnly)
                + (read.builtInRespawns > 0 ? " Learned, with \(read.builtInRespawns) respawn." : ""))
            lines.append("- `/config thinking=false`: " + Self.thinkingWords(outcome))
            lines.append("- Leftover built-in tools: " + (read.learnedTools.isEmpty ? "none listed."
                    : "**learned** \(Self.codes(read.learnedTools)) into `--disallowedTools` (one respawn); add them to "
                    + "the recipe to save it."))
            if !read.comfortsDropped.isEmpty {
                lines.append("- **Comfort flags dropped** after a start-up death that named them: "
                    + Self.codes(read.comfortsDropped) + ".")
            }
            if !read.unremovable.isEmpty {
                lines.append("- **Still listed after Glint switched them off:** " + Self.codes(read.unremovable) + ".")
            }
            if read.toleratedLines > 0 {
                lines.append("- **Stray lines skipped:** \(read.toleratedLines) (not stream-json, no `type`, or a "
                    + "response nobody asked for).")
            }
            if read.hookLinesUnderManagedSettings > 0 {
                lines.append("- **Hook lines under managed settings:** \(read.hookLinesUnderManagedSettings), accepted "
                    + "as their residue (THREAT-MODEL T26).")
            }
            if let counts = outcome.inits.first(where: { $0.recipe == .readOnly }) {
                lines.append("- The init's `skills` \(counts.skillCount), `agents` \(counts.agentCount), "
                    + "`memory_paths` \(counts.memoryPathCount) (counts only).")
            }
        } else {
            lines.append("- Not run: Claude Code was not signed out.")
        }

        lines.append("")
        lines.append("## Act mode (`discover()` on the act recipe)")
        lines.append("")
        switch outcome.act {
        case .notRun:
            lines.append("- Not run.")
        case let .listed(connectors, bindable, others):
            lines.append("- Discovery: passed the act invariant; \(connectors) account connector(s) listed, \(bindable) bindable, "
                + "\(others) other server(s).")
            lines.append("- Built-in plugins: " + Self.builtInWords(outcome, recipe: .act))
            if connectors == 0 {
                lines.append("- Signed out, Claude Code lists no connector, so the act checks that need one — a bound act's or a "
                    + "conversation's invariant, `can_use_tool`, the gate, the ledger — did not run here.")
            }
        case let .refused(label, detail):
            lines.append("- Discovery: refused, `\(label)`" + (detail.map { " — \($0)" } ?? "") + ".")
        }
        let adaptation = outcome.actAdaptation
        if !adaptation.missingCapabilities.isEmpty {
            lines.append("- **Measured capabilities gone, reported, not refused** (O3): "
                + Self.codes(adaptation.missingCapabilities) + " — acts still run.")
        }
        if !adaptation.acceptedBuiltIns.isEmpty {
            lines.append("- **Accepted as they are** (O7): " + Self.codes(adaptation.acceptedBuiltIns) + ".")
        }
        if adaptation.unknownStatuses > 0 {
            lines.append("- **Connector status words Glint does not know**, read as `pending`: "
                + "\(adaptation.unknownStatuses) entr\(adaptation.unknownStatuses == 1 ? "y" : "ies").")
        }
        if adaptation.modelUnread {
            lines.append("- **A model id in a form Glint does not read**, reported, not refused (CA-4).")
        }

        lines.append("")
        lines.append("## Capabilities")
        lines.append("")
        let advertised = Set(outcome.inits.filter { $0.recipe != .status }.flatMap(\.capabilities))
        if outcome.inits.isEmpty {
            lines.append("- No init was seen.")
        } else {
            let missingAct = ActRecipe.measuredCapabilities.subtracting(advertised).sorted()
            lines.append("- What the act recipe relies on (`ActRecipe.measuredCapabilities`): "
                + (missingAct.isEmpty ? "all present."
                    : "**missing** \(Self.codes(missingAct)) — reported, not refused (O3, 2026-11-26): acts still run."))
            lines.append("- Read mode's interrupt receipt (`\(ControlRequest.receiptCapability)`): "
                + (advertised.contains(ControlRequest.receiptCapability) ? "present."
                    : "**missing** — an interrupt falls back to SIGINT (ENGINES §3.7)."))
            let added = advertised.subtracting(measured.capabilities).sorted()
            let gone = Set(measured.capabilities).subtracting(advertised).sorted()
            lines.append("- Added since \(measured.version) (allowed): " + (added.isEmpty ? "none." : Self.codes(added) + "."))
            lines.append("- Gone since \(measured.version): " + (gone.isEmpty ? "none." : Self.codes(gone) + "."))
        }

        lines.append("")
        lines.append("## init keys Glint does not know (a warning, not a failure)")
        lines.append("")
        let unknown = Set(outcome.inits.flatMap(\.keys)).subtracting(measured.keys).sorted()
        lines.append(unknown.isEmpty ? "- None." : "- " + Self.codes(unknown) + ".")

        lines.append("")
        lines.append("## Not checked here")
        lines.append("")
        lines.append("- A model turn, `can_use_tool`, a connector, a hold, an allow or a deny on a real call: the watch never runs one. "
            + "`Tools/spike-act.py`'s M1 probe covers those, on the owner's say (ENGINES §3.13).")
        return lines.joined(separator: "\n") + "\n"
    }

    /// The line a report carries when Glint accepted this Claude Code by
    /// switching something off or skipping something (lane A): what the
    /// "Glint adapted" workflow keys on (lane WCI).
    static let adaptedMarker = "**Glint adapted to this Claude Code.**"

    static func codes(_ names: [String]) -> String {
        names.map { "`\($0)`" }.joined(separator: ", ")
    }

    static func words(_ signIn: SignOut) -> String {
        switch signIn {
        case let .confirmed(exitStatus): "answered `loggedIn: false` (exit \(exitStatus))"
        case .signedIn: "said **signed in** — the watch stopped there"
        case let .unconfirmed(why): "**could not confirm it is signed out** — \(why)"
        }
    }

    static func builtInWords(_ outcome: Outcome, recipe: Recipe) -> String {
        let listed = Set(outcome.inits.filter { $0.recipe == recipe }.flatMap(\.pluginSources)).sorted()
        let new = outcome.learnedBuiltIns
        var words = listed.isEmpty ? "none listed once `--settings` turned the measured ones off."
            : "listed \(Self.codes(listed)) before a respawn turned them off."
        if !new.isEmpty {
            words += " **New since \(lastMeasured.version):** \(Self.codes(new)) — Glint learns them on each launch "
                + "(one respawn); add them to `ClaudeBuiltInPlugins.measured` to save it."
        }
        return words
    }

    static func thinkingWords(_ outcome: Outcome) -> String {
        guard let answer = outcome.commands.first(where: { $0.command == ClaudeRecipe.thinkingOff }) else {
            return "not answered (\(outcome.read.thinking))."
        }
        if answer.localCommand != nil {
            return "answered locally (`local_command`), so Glint sends it after every `/clear`."
        }
        let shape = "`num_turns` \(answer.numTurns.map(String.init) ?? "absent"), `duration_api_ms` "
            + "\(answer.apiMilliseconds.map(String.init) ?? "absent"), `is_error` \(answer.isError.map(String.init) ?? "absent")"
        return "**not answered locally** (\(shape)). Signed out, no model call was made; in the app the first try per "
            + "Claude Code version may cost one model turn, and Glint then stops sending it (ENGINES §3.3)."
    }
}

// MARK: - What the watch reads off the engine

extension ClaudeCodeEngine {
    struct WatchSnapshot: Sendable {
        let failure: EngineError?
        let refusal: EngineError?
        let verified: Bool
        let version: String?
        let running: Bool
        let thinking: String
        let builtInRespawns: Int
        let learnedTools: [String]
        let toleratedLines: Int
        let hookLinesUnderManagedSettings: Int
    }

    /// After `warm()`: what it left, from the engine's own state.
    func watchSnapshot() -> WatchSnapshot {
        WatchSnapshot(failure: lastWarmFailure, refusal: core.refusal, verified: session?.verified != nil,
                      version: session?.verified?.cliVersion, running: session?.process.isRunning == true,
                      thinking: "\(thinkingSetting)", builtInRespawns: builtInRespawns,
                      learnedTools: learnedToolsThisRun, toleratedLines: toleratedLines,
                      hookLinesUnderManagedSettings: hookLinesUnderManagedSettings)
    }
}
