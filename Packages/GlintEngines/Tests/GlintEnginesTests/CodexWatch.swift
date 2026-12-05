//  CodexWatch.swift — Glint's own start-up checks against a real Codex, signed
//  out, with no model turn (the Codex watch's Tier 2: PLAN §3.9 part 5, the
//  owner's O9 of 2026-11-26; ENGINES §4.14).
//
//  Codex ships about two stable versions a week, and 0.172.0 stopped every
//  ChatGPT answer until lane C's learn (OWNER-CHECKS 702). This runs
//  **production code** against whatever `codex` it is given — `CodexEngine`
//  on the real `FoundationProcessHost` with its real recipe (`app-server
//  --strict-config`, an empty app-owned `CODEX_HOME`, `HOME` and working
//  folder, the environment stripped), through `warm()`: `initialize`, the
//  server checks, `model/list`, `thread/start` with Glint's own prompt, the
//  feature, MCP and app checks, a learn and its one restart if the version
//  turns something new on, then `account/read`, which — the account check
//  comes after the thread checks since XR-22 — is where a signed-out Codex
//  stops. It says whether Glint would accept that Codex, what it adapted,
//  and, when it would not, which refusal.
//
//  IT CANNOT SPEND USAGE, three ways over:
//
//    1. **Signed out.** `CODEX_HOME` is an empty folder of the watch's own,
//       so there is no sign-in to use, and `account/read` must answer
//       `account: null`: an answer that names an account turns the watch red
//       and kills the process.
//    2. **The stdin guard.** Every JSON-RPC line written to Codex passes
//       `StdinRule`: the pre-flight's requests, `thread/start` carrying
//       exactly Glint's own prompt, `thread/unsubscribe`, the `initialized`
//       notification, and error answers to the server's requests — Glint
//       refuses every one. Anything else — `turn/start` above all, a sign-in,
//       a `thread/start` with any other prompt, a `result` answer that could
//       approve something — is never written: the process is killed and the
//       watch is red.
//    3. **The output tap.** A turn beginning — `turn/started`, an item, a
//       delta — kills the process and turns the watch red.
//
//  Nothing from a model reaches the report, because there is no model turn:
//  it carries the version, schema words (`CodexProtocol.word`) and counts —
//  never a path, an id or anything the CLI was given.
//
//  The gate (CLAUDE.md, "A gate that is asked for and cannot be honoured is a
//  failure"): `GLINT_CODEX_WATCH` unset → silent and green; `1` with no
//  usable binary → red with a sentence. `GLINT_CODEX_PATH` names the binary
//  (an absolute path: the watch never searches, so it can never pick up a
//  `codex` it was not given). `GLINT_CODEX_WATCH_REPORT` names a file the
//  Markdown report is written to, `GLINT_CODEX_WATCH_VERDICT` one for the
//  verdict as JSON (`Tools/cli-watch.py` reads it).

import Foundation
import GlintCore
@testable import GlintEngines

enum CodexWatch {
    // MARK: - The gate

    enum Gate: Equatable {
        case off
        case on(URL)
        case unusable(String)
    }

    static func gate(environment: [String: String], fileProbe: CLILocator.FileProbe = .real) -> Gate {
        guard environment["GLINT_CODEX_WATCH"] == "1" else { return .off }
        let path = environment["GLINT_CODEX_PATH"] ?? ""
        guard path.hasPrefix("/"), fileProbe.isExecutableFile(path) else {
            return .unusable("""
            GLINT_CODEX_WATCH=1, but GLINT_CODEX_PATH is not an absolute path to an executable file (\(path)). \
            The Codex watch runs only the binary it is given: Tools/codex-watch.sh --codex PATH.
            """)
        }
        return .on(URL(fileURLWithPath: path))
    }

    // MARK: - What may reach Codex's stdin

    enum StdinRule {
        enum Verdict: Equatable {
            /// A line Glint's start-up sends that cannot start a turn, by label.
            case allowed(String)
            /// Why not — a shape, never the line.
            case refused(String)
        }

        /// The requests Glint's start-up and its control spawns send: the
        /// handshake, the server checks, the models, the thread's checks, the
        /// account and the meter. Never `turn/start`, `turn/interrupt` or a
        /// sign-in.
        static let requests: Set<String> = [
            CodexProtocol.Method.initialize, CodexProtocol.Method.configRequirementsRead,
            CodexProtocol.Method.configRead, CodexProtocol.Method.skillsList, CodexProtocol.Method.hooksList,
            CodexProtocol.Method.pluginInstalled, CodexProtocol.Method.modelList,
            CodexProtocol.Method.experimentalFeatureList, CodexProtocol.Method.mcpServerStatusList,
            CodexProtocol.Method.appInstalled, CodexProtocol.Method.threadUnsubscribe,
            CodexProtocol.Method.accountRead, CodexProtocol.Method.rateLimitsRead,
        ]

        static func judge(_ line: String, ownPrompt: String = PromptBuilder.systemPrompt()) -> Verdict {
            var body = Substring(line)
            if body.hasSuffix("\n") { body = body.dropLast() }
            guard !body.contains("\n"), !body.contains("\r") else { return .refused("more than one line") }
            guard let message = JSONValue(parsing: String(body)), message.objectValue != nil else {
                return .refused("not a JSON object")
            }
            let method = message["method"]?.stringValue
            let isRequest = message["id"] != nil
            switch (method, isRequest) {
            case (CodexProtocol.Method.threadStart?, true):
                // Glint's own prompt, and nothing else of anyone's: a thread
                // on a process whose account is not verified carries only it
                // (XR-22), and a skill's prompt is the user's.
                guard message["params"]?["developerInstructions"]?.stringValue == ownPrompt else {
                    return .refused("a thread/start that does not carry Glint's own prompt")
                }
                return .allowed(CodexProtocol.Method.threadStart)
            case let (method?, true):
                return requests.contains(method) ? .allowed(method) : .refused("a request Glint's start-up never sends")
            case let (method?, false):
                return method == CodexProtocol.Method.initialized ? .allowed(method)
                    : .refused("a notification other than initialized")
            case (nil, true):
                // An answer to a server request: Glint refuses every one
                // (T19). A `result` could approve something.
                guard message["error"] != nil, message["result"] == nil else {
                    return .refused("an answer to a server request that is not a refusal")
                }
                return .allowed("refusal")
            case (nil, false):
                return .refused("a line with neither a method nor an id")
            }
        }
    }

    // MARK: - The recorder

    final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var _written: [String: Int] = [:]
        private var _violations: [String] = []
        private var _spawned = 0
        private var _accounts: [Bool] = []
        private var _serverRequests = 0

        /// How many lines of each allowed label were written.
        var written: [String: Int] { lock.withLock { _written } }
        var violations: [String] { lock.withLock { _violations } }
        var spawned: Int { lock.withLock { _spawned } }
        /// Each `account/read` answer: `true` when it named no account.
        var accountsSignedOut: [Bool] { lock.withLock { _accounts } }
        /// Requests the server sent Glint (each refused by the engine).
        var serverRequests: Int { lock.withLock { _serverRequests } }

        func spawn() { lock.withLock { _spawned += 1 } }
        func wrote(_ label: String) { lock.withLock { _written[label, default: 0] += 1 } }
        func violation(_ text: String) { lock.withLock { _violations.append(text) } }
        func account(signedOut: Bool) { lock.withLock { _accounts.append(signedOut) } }
        func serverRequest() { lock.withLock { _serverRequests += 1 } }
    }

    struct GuardError: Error, CustomStringConvertible {
        let reason: String
        var description: String { "the Codex watch refused to write \(reason)" }
    }

    // MARK: - The guarded host

    final class GuardedHost: ProcessHost, @unchecked Sendable {
        let recorder: Recorder
        let ownPrompt: String
        private let real: any ProcessHost

        init(recorder: Recorder, ownPrompt: String = PromptBuilder.systemPrompt(),
             real: any ProcessHost = FoundationProcessHost())
        {
            self.recorder = recorder
            self.ownPrompt = ownPrompt
            self.real = real
        }

        func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
            recorder.spawn()
            return GuardedProcess(inner: try real.launch(spec), recorder: recorder, ownPrompt: ownPrompt)
        }
    }

    final class GuardedProcess: RunningProcess, @unchecked Sendable {
        let inner: any RunningProcess
        let recorder: Recorder
        let ownPrompt: String
        let output: AsyncStream<Data>
        private let lock = NSLock()
        /// The method of each request written, by its id, until answered.
        private var asked: [String: String] = [:]
        private var partial = Data()

        init(inner: any RunningProcess, recorder: Recorder, ownPrompt: String) {
            self.inner = inner
            self.recorder = recorder
            self.ownPrompt = ownPrompt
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
        // XR-7's seam, passed through: a `--strict-config` death is read as
        // the engine reads it.
        func startupErrorNames(among words: [String]) async -> Set<String> {
            await inner.startupErrorNames(among: words)
        }

        func closeStartupWindow() { inner.closeStartupWindow() }

        private func admit(_ line: String) -> GuardError? {
            switch StdinRule.judge(line, ownPrompt: ownPrompt) {
            case let .allowed(label):
                recorder.wrote(label)
                if let message = JSONValue(parsing: line.trimmingCharacters(in: .newlines)),
                   let id = message["id"].flatMap(Self.key), let method = message["method"]?.stringValue
                {
                    lock.withLock { asked[id] = method }
                }
                return nil
            case let .refused(reason):
                recorder.violation("the guard stopped \(reason) on its way to codex")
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

        static func key(_ id: JSONValue) -> String? {
            if let text = id.stringValue { return "s:" + text }
            if let number = id.intValue { return "i:\(number)" }
            return nil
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

        /// Notifications that mean a turn is under way.
        static let turnSigns = ["turn/started", "item/started", "item/completed", "item/agentMessage/delta",
                                "item/reasoning/textDelta", "item/reasoning/summaryTextDelta", "turn/completed"]

        private func read(_ line: Data) {
            guard let message = JSONValue(parsing: line), message.objectValue != nil else { return }
            let method = message["method"]?.stringValue
            if let method {
                if message["id"] != nil { recorder.serverRequest() }
                if Self.turnSigns.contains(method) || method.hasPrefix("item/") {
                    recorder.violation("a turn began on codex (`\(CodexProtocol.word(method))`); it was killed")
                    inner.send(.kill)
                }
                return
            }
            guard let id = message["id"].flatMap(Self.key),
                  let askedFor = lock.withLock({ asked.removeValue(forKey: id) })
            else { return }
            if askedFor == CodexProtocol.Method.accountRead, let result = message["result"] {
                let signedOut = result["account"]?.isNull == true
                recorder.account(signedOut: signedOut)
                if !signedOut {
                    recorder.violation("""
                    account/read named an account under the watch's empty CODEX_HOME; codex was killed: the \
                    watch runs signed out only
                    """)
                    inner.send(.kill)
                }
            }
        }
    }

    // MARK: - The run

    struct Configuration: Sendable {
        /// Production's own bounds unless a test shortens them.
        var requestTimeout: Duration = CodexEngine.Configuration().requestTimeout
        var statusTimeout: Duration = CodexEngine.Configuration().statusTimeout
        var loginShellTimeout: Duration = LoginShell.Configuration.defaultTimeout
    }

    struct Outcome: Sendable {
        var codex: URL
        var refusal: EngineError?
        var adaptation: CodexAdaptation?
        var version: String?
        var restartedForLearn: Bool
        var droppedStrictConfig: Bool
        var written: [String: Int]
        var violations: [String]
        var spawned: Int
        var accountsSignedOut: [Bool]
        var serverRequests: Int

        /// Every reason the watch is red; empty when Glint would accept it.
        var refusals: [String] {
            var reasons = violations.map { "The watch's guard: \($0)." }
            if let refusal {
                reasons.append("ChatGPT answers would stop on this Codex: `\(refusal.kind)` — \(refusal.message)")
            } else if adaptation == nil {
                reasons.append("""
                No thread passed Glint's start-up checks and nothing was refused: Codex stopped during its \
                start-up (see the log), so Glint would show "Codex stopped during its start-up check."
                """)
            }
            if refusal == nil, adaptation != nil, accountsSignedOut.isEmpty {
                reasons.append("The checks passed but `account/read` was never answered: the watch cannot say it ran signed out.")
            }
            return reasons
        }

        /// Glint accepts it and changed something to do so: the amber read.
        var adapted: Bool {
            guard refusals.isEmpty else { return false }
            return adaptation.map { !$0.isQuiet || $0.restarted } == true || droppedStrictConfig
        }

        var verdict: String { refusals.isEmpty ? (adapted ? "amber" : "green") : "red" }
    }

    /// Runs the watch against `codex`: `warm()` on a fresh, empty support
    /// folder — production code throughout — and returns what it saw. Every
    /// folder it makes is removed before it returns.
    static func run(codex: URL, configuration: Configuration = Configuration()) async -> Outcome {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("glint-codex-watch-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: root) }
        let support = root.appendingPathComponent("support", isDirectory: true)
        let shellFolder = root.appendingPathComponent("shell", isDirectory: true)
        for folder in [support, shellFolder] {
            try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true,
                                             attributes: [.posixPermissions: 0o700])
        }
        let recorder = Recorder()
        let host = GuardedHost(recorder: recorder)
        // A stand-in login shell that loads no profile: nothing of whoever
        // runs the watch reaches Codex beyond what CodexRecipe keeps of the
        // test's own environment (it strips every key, token and CODEX_*).
        let shell = LoginShell(host: FoundationProcessHost(),
                               configuration: .init(shell: standInShell(in: shellFolder),
                                                    timeout: configuration.loginShellTimeout))
        let path = codex.path
        let locator = CLILocator(fileProbe: CLILocator.FileProbe { $0 == path && CLILocator.FileProbe.real.isExecutableFile($0) },
                                 loginShell: { _ in URL(fileURLWithPath: path) })
        let store = InMemoryCodexLearnStore()
        let engine = CodexEngine(
            host: host, locator: locator, shell: shell,
            configuration: CodexEngine.Configuration(
                paths: CodexRecipe.Paths(support: support),
                requestTimeout: configuration.requestTimeout,
                statusTimeout: configuration.statusTimeout,
                learnStore: store
            )
        )
        await engine.warm()
        let snapshot = await engine.watchSnapshot()
        await engine.shutdown()
        return Outcome(codex: codex, refusal: snapshot.refusal, adaptation: snapshot.adaptation,
                       version: snapshot.adaptation?.cliVersion ?? snapshot.reportedVersion
                           ?? store.versions().lastSeen,
                       restartedForLearn: snapshot.adaptation?.restarted == true,
                       droppedStrictConfig: snapshot.droppedStrictConfig,
                       written: recorder.written, violations: recorder.violations, spawned: recorder.spawned,
                       accountsSignedOut: recorder.accountsSignedOut, serverRequests: recorder.serverRequests)
    }

    /// `zsh -lic COMMAND` with no profile.
    static func standInShell(in folder: URL) -> URL {
        let body = """
        #!/bin/sh
        [ "$1" = "-lic" ] || exit 64
        exec /bin/sh -c "$2"
        """
        let url = folder.appendingPathComponent("zsh")
        try? Data((body + "\n").utf8).write(to: url)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }

    // MARK: - The report

    static func codes(_ names: [String]) -> String {
        names.isEmpty ? "none" : names.map { "`\(CodexProtocol.word($0))`" }.joined(separator: ", ")
    }

    /// Schema words for a sentence, at most `limit` of them.
    static func plain(_ names: [String], limit: Int = 8) -> String {
        guard !names.isEmpty else { return "none" }
        let shown = names.prefix(limit).map(CodexProtocol.word).joined(separator: ", ")
        return names.count > limit ? shown + " and \(names.count - limit) more" : shown
    }

    /// The run summary's first line.
    static func headline(_ outcome: Outcome) -> String {
        let version = outcome.version.map { "Codex \(CodexProtocol.word($0))" } ?? "Codex (version unknown)"
        if let first = outcome.refusals.first { return "\(version), started signed out: \(first)" }
        guard outcome.adapted, let adaptation = outcome.adaptation else {
            return "\(version), started signed out: Glint's start-up checks pass with nothing to adapt."
        }
        var parts: [String] = []
        if !adaptation.learnedOff.features.isEmpty {
            parts.append("switched off \(adaptation.learnedOff.features.count) flags (\(plain(adaptation.learnedOff.features)))")
        }
        if !adaptation.learnedOff.skills.isEmpty {
            parts.append("switched off the bundled skills \(plain(adaptation.learnedOff.skills))")
        }
        if !adaptation.keptAtDefault.isEmpty { parts.append("left at Codex's default \(plain(adaptation.keptAtDefault))") }
        if !adaptation.removedByStage.isEmpty { parts.append("allowed at stage removed \(plain(adaptation.removedByStage))") }
        // R5 (lane W): learned off on an earlier Codex and gone from this one
        // — reported, never a stop. A fresh folder has learned nothing, so
        // Tier 2 meets it only once it watches with a history; Tier 1 does.
        if !adaptation.goneSinceLearned.isEmpty {
            parts.append("no longer has \(plain(adaptation.goneSinceLearned)), switched off on an earlier Codex")
        }
        if outcome.droppedStrictConfig { parts.append("dropped --strict-config for this version") }
        if parts.isEmpty { parts.append("restarted once after a learn") }
        return "\(version), started signed out: Glint adapted — \(parts.joined(separator: "; "))."
    }

    static func report(_ outcome: Outcome) -> String {
        var lines = [headline(outcome), ""]
        lines.append("# Codex watch, Tier 2 — " + (outcome.version.map { "Codex \(CodexProtocol.word($0))" } ?? "Codex, version unknown"))
        lines.append("")
        switch outcome.verdict {
        case "red": lines.append("**Glint would refuse this Codex** — or the watch could not finish. A Glint fix is needed before users meet it.")
        case "amber": lines.append("**Glint would accept this Codex, and adapts to it.**")
        default: lines.append("**Glint would accept this Codex.**")
        }
        lines.append("")
        let written = outcome.written.sorted { $0.key < $1.key }.map { "`\($0.key)` ×\($0.value)" }
        let signedOut = outcome.accountsSignedOut
        lines.append("- Signed out (an empty `CODEX_HOME`): " + (signedOut.isEmpty ? "`account/read` was never answered."
            : signedOut.allSatisfy { $0 } ? "`account/read` named no account." : "**`account/read` named an account** — stopped."))
        lines.append(outcome.violations.isEmpty
            ? "- No turn: every line written to Codex was a start-up check — " + (written.isEmpty ? "none were written." : written.joined(separator: ", ") + ".")
            : "- **The guard stopped \(outcome.violations.count) thing(s)** — below.")
        lines.append("- Processes started: \(outcome.spawned)" + (outcome.restartedForLearn ? " (one restart after a learn)." : "."))
        if outcome.serverRequests > 0 {
            lines.append("- The server sent \(outcome.serverRequests) request(s) during start-up; Glint refuses every one.")
        }
        if !outcome.refusals.isEmpty {
            lines += ["", "## Why it is red", ""] + outcome.refusals.map { "- \($0)" }
        }
        if let adaptation = outcome.adaptation {
            lines += ["", "## What Glint adapted (`CodexAdaptation`)", ""]
            lines.append("- Switched off for this version: flags \(codes(adaptation.learnedOff.features)); bundled skills \(codes(adaptation.learnedOff.skills)).")
            lines.append("- Left at Codex's default: \(codes(adaptation.keptAtDefault)).")
            lines.append("- Allowed at stage removed: \(codes(adaptation.removedByStage)).")
            if !adaptation.goneSinceLearned.isEmpty {
                lines.append("- Switched off on an earlier Codex and gone from this one, reported, not refused (R5): "
                    + "\(codes(adaptation.goneSinceLearned)).")
            }
            lines.append("- `--strict-config`: " + (outcome.droppedStrictConfig ? "**dropped** for this version (XR-7)." : "kept."))
        }
        lines += ["", "## Not checked here", "",
                  "- A turn, a tool item, an approval or a signed-in account: the watch never runs one. Tier 1 reads the source's flags with their doc lines; the owner's OWNER-CHECKS pass covers the rest."]
        return lines.joined(separator: "\n") + "\n"
    }

    /// The verdict as JSON for `Tools/cli-watch.py`: schema words only.
    static func verdictJSON(_ outcome: Outcome) -> String {
        let adaptation = outcome.adaptation
        let value: JSONValue = [
            "engine": "codex",
            "tier": 2,
            "version": outcome.version.map { .string(CodexProtocol.word($0)) } ?? .null,
            "verdict": .string(outcome.verdict),
            "headline": .string(headline(outcome)),
            "reasons": .array(outcome.refusals.map { .string($0) }),
            "adapted": [
                "learnedOff": .array((adaptation?.learnedOff.features ?? []).map { .string(CodexProtocol.word($0)) }),
                "skillsOff": .array((adaptation?.learnedOff.skills ?? []).map { .string(CodexProtocol.word($0)) }),
                "keptAtDefault": .array((adaptation?.keptAtDefault ?? []).map { .string(CodexProtocol.word($0)) }),
                "removedByStage": .array((adaptation?.removedByStage ?? []).map { .string(CodexProtocol.word($0)) }),
                "droppedStrictConfig": .bool(outcome.droppedStrictConfig),
                "restarted": .bool(outcome.restartedForLearn),
            ],
        ]
        return (value.encoded() ?? "{}") + "\n"
    }
}

// MARK: - What the watch reads off the engine

extension CodexEngine {
    struct WatchSnapshot: Sendable {
        let refusal: EngineError?
        let adaptation: CodexAdaptation?
        let reportedVersion: String?
        let droppedStrictConfig: Bool
    }

    /// After `warm()`: what it left, from the engine's own state.
    func watchSnapshot() -> WatchSnapshot {
        WatchSnapshot(refusal: core.refusal, adaptation: lastAdaptation, reportedVersion: session?.reportedVersion,
                      droppedStrictConfig: session?.droppedStrictConfig == true)
    }
}
