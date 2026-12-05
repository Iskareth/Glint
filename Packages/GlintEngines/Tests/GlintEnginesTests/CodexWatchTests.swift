//  CodexWatchTests.swift — the Codex watch's Tier 2 (ENGINES §4.14), and the
//  proofs that it says what it should.
//
//  `CodexWatchTests` is the gated suite: with `GLINT_CODEX_WATCH=1` it runs
//  Glint's own start-up checks against the `codex` `GLINT_CODEX_PATH` names —
//  `Tools/codex-watch.sh` and the scheduled `codex-watch.yml` run it, on a
//  GitHub-hosted Mac against OpenAI's signed release — and goes red, naming
//  the refusal, when Glint would refuse that Codex. Unset, it is silent and
//  green.
//
//  `CodexWatchFakeProofs`, `CodexWatchGuardTests` and `CodexWatchScriptTests`
//  always run, against `Tools/fake-codex.sh --protocol` only: green on its
//  normal mode, amber on 0.172.0's shape, red on its failure modes, and the
//  guard that keeps every turn away from Codex. The real `codex` is never
//  located or run here.

import Darwin
import Foundation
import GlintCore
import Testing
@testable import GlintEngines

// MARK: - The gated suite

@Suite("The Codex watch, against the codex GLINT_CODEX_PATH names (GLINT_CODEX_WATCH=1)", .serialized)
struct CodexWatchTests {
    @Test(.timeLimit(.minutes(10)))
    func theInstalledCodexIsOneGlintAccepts() async throws {
        let environment = ProcessInfo.processInfo.environment
        let codex: URL
        switch CodexWatch.gate(environment: environment) {
        case .off:
            return
        case let .unusable(sentence):
            Issue.record(Comment(rawValue: sentence))
            return
        case let .on(url):
            codex = url
        }
        let outcome = await CodexWatch.run(codex: codex)
        for (key, text) in [("GLINT_CODEX_WATCH_REPORT", CodexWatch.report(outcome)),
                            ("GLINT_CODEX_WATCH_VERDICT", CodexWatch.verdictJSON(outcome))]
        {
            guard let path = environment[key], !path.isEmpty else { continue }
            do {
                try Data(text.utf8).write(to: URL(fileURLWithPath: path), options: [.atomic])
            } catch {
                Issue.record("could not write \(key) (\(path)): \(error)")
            }
        }
        for reason in outcome.refusals {
            Issue.record(Comment(rawValue: reason))
        }
    }
}

// MARK: - The fakes it is proved on

/// `Tools/fake-codex.sh --protocol MODE` as `codex`, signed out unless asked
/// otherwise (`GLINT_FAKE_SIGNED_OUT`), noting what it reads per pid.
struct CodexWatchFake {
    let cli: FakeCodexCLI
    let binary: URL

    init(_ mode: String, signedOut: Bool = true) throws {
        cli = try FakeCodexCLI()
        let received = RealProcess.quoted(cli.folder.path + "/received-") + #""$$.jsonl""#
        binary = try RealProcess.script("""
        \(signedOut ? "GLINT_FAKE_SIGNED_OUT=1 " : "")exec \(RealProcess.quoted(FakeCodexCLI.script.path)) \
        --protocol \(mode) --quiet --received \(received) "$@"
        """, named: "codex", in: cli.folder)
    }

    /// Every line any process of this fake read.
    var rawReceived: String {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: cli.folder.path)) ?? []
        return names.filter { $0.hasPrefix("received-") }.sorted().map { name in
            (try? String(contentsOf: cli.folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
        }.joined()
    }

    var methods: [String] {
        rawReceived.split(separator: "\n").compactMap { line in
            JSONValue(parsing: String(line)).flatMap { $0["id"] != nil ? $0["method"]?.stringValue : nil }
        }
    }

    static let quick = CodexWatch.Configuration(requestTimeout: .seconds(10), statusTimeout: .seconds(10),
                                                loginShellTimeout: RealProcess.firstAnswerBound)
}

@Suite("The Codex watch, proved on Tools/fake-codex.sh", .serialized)
struct CodexWatchFakeProofs {
    /// The 0.155.1 the fixture answers as, signed out: every check passes,
    /// nothing to adapt, nothing but start-up checks written. Mutation: make
    /// `refusals` ignore `adaptation == nil` — red in
    /// `aCodexThatDiesAtStartUpIsRed`; make `adapted` always true — red here.
    @Test(.timeLimit(.minutes(3)))
    func greenOnTheFakesNormalMode() async throws {
        let fake = try CodexWatchFake("normal")
        let outcome = await CodexWatch.run(codex: fake.binary, configuration: CodexWatchFake.quick)
        #expect(outcome.refusals.isEmpty, "\(outcome.refusals)")
        #expect(outcome.verdict == "green")
        #expect(outcome.version == "0.155.1")
        #expect(outcome.accountsSignedOut == [true])
        #expect(outcome.spawned == 1)
        #expect(!fake.methods.contains("turn/start"))
        #expect(Set(fake.methods).isSubset(of: CodexWatch.StdinRule.requests.union(["thread/start"])))
        let report = CodexWatch.report(outcome)
        #expect(report.hasPrefix("Codex 0.155.1, started signed out: Glint's start-up checks pass with nothing to adapt."))
        #expect(report.contains("**Glint would accept this Codex.**"))
    }

    /// 0.172.0's shape: the learn, one restart, and a pass — amber, naming
    /// what was switched off, left at default and allowed by stage.
    /// Mutation: drop `restarted` from `adapted` and empty the adaptation's
    /// lists — the verdict goes green, red here.
    @Test(.timeLimit(.minutes(3)))
    func amberOnCodex0172() async throws {
        let fake = try CodexWatchFake("codex-0.172.0")
        let outcome = await CodexWatch.run(codex: fake.binary, configuration: CodexWatchFake.quick)
        #expect(outcome.refusals.isEmpty, "\(outcome.refusals)")
        #expect(outcome.verdict == "amber")
        #expect(outcome.version == "0.172.0")
        #expect(outcome.spawned == 2, "one restart after the learn")
        #expect(outcome.restartedForLearn)
        let adaptation = try #require(outcome.adaptation)
        #expect(adaptation.learnedOff.features.count == 21)
        #expect(adaptation.learnedOff.skills == ["create-statusline"])
        #expect(adaptation.keptAtDefault.count == 6)
        #expect(adaptation.removedByStage == ["realtime_conversation", "worktrees"])
        #expect(!fake.methods.contains("turn/start"))
        let headline = CodexWatch.headline(outcome)
        #expect(headline.hasPrefix("Codex 0.172.0, started signed out: Glint adapted — switched off 21 flags ("))
        #expect(headline.contains("switched off the bundled skills create-statusline"))
        let verdict = try #require(JSONValue(parsing: CodexWatch.verdictJSON(outcome)))
        #expect(verdict["verdict"] == "amber")
        #expect(verdict["adapted"]?["learnedOff"]?.arrayValue?.count == 21)
    }

    /// Red on each refusal the fake can play, naming it. Mutation: make
    /// `refusals` drop `refusal` — every row goes green.
    @Test(.timeLimit(.minutes(3)), arguments: [
        ("codex-0.172.0-stuck-flag", "cliChanged"), ("codex-0.172.0-user-skill", "cliChanged"),
        ("feature-enabled", "cliChanged"),
    ])
    func redOnARefusal(mode: String, kind: String) async throws {
        let fake = try CodexWatchFake(mode)
        let outcome = await CodexWatch.run(codex: fake.binary, configuration: CodexWatchFake.quick)
        #expect(outcome.verdict == "red")
        #expect(outcome.refusal.map { "\($0.kind)" } == kind, "\(String(describing: outcome.refusal))")
        #expect(outcome.refusals.first?.hasPrefix("ChatGPT answers would stop on this Codex: `\(kind)`") == true)
        #expect(!fake.methods.contains("turn/start"))
        #expect(CodexWatch.headline(outcome).contains("ChatGPT answers would stop"))
    }

    /// A Codex that dies before it answers anything: no thread passed and
    /// nothing was refused — still red.
    @Test(.timeLimit(.minutes(3)))
    func aCodexThatDiesAtStartUpIsRed() async throws {
        let fake = try CodexWatchFake("dies-at-startup")
        let outcome = await CodexWatch.run(codex: fake.binary, configuration: CodexWatchFake.quick)
        #expect(outcome.verdict == "red")
        #expect(outcome.adaptation == nil)
        #expect(outcome.refusals.contains { $0.contains("Codex stopped during its start-up") || $0.contains("ChatGPT answers would stop") })
    }

    /// Signed in — which an empty `CODEX_HOME` never is — the guard kills the
    /// process at the answer, before Glint could start a turn, and the watch
    /// is red. Mutation: make the tap ignore the account — green here.
    @Test(.timeLimit(.minutes(3)))
    func aCodexThatSaysItIsSignedInIsRed() async throws {
        let fake = try CodexWatchFake("normal", signedOut: false)
        let outcome = await CodexWatch.run(codex: fake.binary, configuration: CodexWatchFake.quick)
        #expect(outcome.verdict == "red")
        #expect(outcome.accountsSignedOut == [false])
        #expect(outcome.violations.contains { $0.contains("the watch runs signed out only") })
        #expect(!fake.methods.contains("turn/start"))
    }

    /// The report names what was adapted by schema words, and carries
    /// nothing of the fake's own: no path, no account.
    @Test(.timeLimit(.minutes(3)))
    func theReportCarriesSchemaWordsOnly() async throws {
        let fake = try CodexWatchFake("codex-0.172.0")
        let outcome = await CodexWatch.run(codex: fake.binary, configuration: CodexWatchFake.quick)
        let report = CodexWatch.report(outcome)
        #expect(report.contains("## What Glint adapted (`CodexAdaptation`)"))
        #expect(report.contains("`write_stdin_approval`"))
        #expect(report.contains("- `--strict-config`: kept."))
        // Nothing but schema words: no path the fake planted, no account.
        #expect(!report.contains(fake.cli.folder.path))
        #expect(!report.contains("owner@example.com"))
    }
}

// MARK: - The guard

@Suite("The Codex watch's stdin guard", .serialized)
struct CodexWatchGuardTests {
    static func line(_ value: JSONValue) -> String { (value.encoded() ?? "") + "\n" }

    /// The rule, line by line. Mutation: allow every request — the
    /// `turn/start` row goes green.
    @Test func theRuleAllowsOnlyStartUpLines() {
        let own = PromptBuilder.systemPrompt()
        let allowed: [JSONValue] = [
            ["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "glint"]]],
            ["method": "initialized"],
            ["id": 2, "method": "experimentalFeature/list", "params": ["threadId": "t"]],
            ["id": 3, "method": "thread/start", "params": ["developerInstructions": .string(own)]],
            ["id": 4, "method": "account/read", "params": [:]],
            ["id": "srv-1", "error": ["code": -32601, "message": "refused"]],
        ]
        for message in allowed {
            guard case .allowed = CodexWatch.StdinRule.judge(Self.line(message), ownPrompt: own) else {
                Issue.record("refused: \(message)")
                continue
            }
        }
        let refused: [JSONValue] = [
            ["id": 5, "method": "turn/start", "params": ["threadId": "t", "input": [["type": "text", "text": "hi"]]]],
            ["id": 6, "method": "turn/interrupt", "params": [:]],
            ["id": 7, "method": "account/login/start", "params": ["type": "chatgpt"]],
            ["id": 8, "method": "thread/start", "params": ["developerInstructions": "A skill of the user's."]],
            ["id": 9, "method": "thread/start", "params": [:]],
            ["id": "srv-2", "result": ["decision": "accept"]],
            ["method": "turn/steer"],
            ["jsonrpc": "2.0"],
        ]
        for message in refused {
            guard case .refused = CodexWatch.StdinRule.judge(Self.line(message), ownPrompt: own) else {
                Issue.record("allowed: \(message)")
                continue
            }
        }
        #expect(CodexWatch.StdinRule.judge("not json\n") == .refused("not a JSON object"))
        #expect(CodexWatch.StdinRule.judge("{}\n{}\n") == .refused("more than one line"))
    }

    /// On a real process: a `turn/start` handed to the guarded process never
    /// reaches the fake, the process is killed, and the watch records why.
    /// Mutation: make `admit` return nil for every line — the fake reads the
    /// turn's text and this goes red.
    @Test(.timeLimit(.minutes(2)))
    func aTurnNeverReachesCodex() async throws {
        let fake = try CodexWatchFake("normal")
        let recorder = CodexWatch.Recorder()
        let host = CodexWatch.GuardedHost(recorder: recorder)
        let folder = try RealProcess.temporaryFolder("codex-watch-guard")
        let spec = RealProcess.spec(fake.binary.path, ["app-server"],
                                    environment: ["PATH": "/usr/bin:/bin", "CODEX_HOME": folder.path], in: folder)
        let process = try host.launch(spec)
        let outcome = await withCheckedContinuation { (continuation: CheckedContinuation<WriteOutcome, Never>) in
            process.enqueue(Self.line(["id": 1, "method": "turn/start",
                                       "params": ["threadId": "t", "input": [["type": "text", "text": "a secret"]]]])) {
                continuation.resume(returning: $0)
            }
        }
        guard case .failed = outcome else {
            Issue.record("the turn was written: \(outcome)")
            return
        }
        #expect(recorder.violations.count == 1)
        #expect(await RealProcess.isGone(process.processIdentifier))
        #expect(!fake.rawReceived.contains("a secret"))
    }

    /// A process that keeps every line handed to it and outlives every
    /// signal: what reaches it is what the guard let through, whatever the
    /// kill does.
    final class KeepingProcess: RunningProcess, @unchecked Sendable {
        let processIdentifier: Int32 = 4343
        let output: AsyncStream<Data>
        private let lock = NSLock()
        private var _lines: [String] = []
        private var _signals: [ProcessSignal] = []

        init() { output = AsyncStream { _ in } }

        var lines: [String] { lock.withLock { _lines } }
        var signals: [ProcessSignal] { lock.withLock { _signals } }
        var isRunning: Bool { true }
        func exitStatus() async -> Int32 { 0 }
        func closeInput() {}
        func send(_ signal: ProcessSignal) { lock.withLock { _signals.append(signal) } }
        func killGroup() { send(.kill) }
        func write(_ text: String) throws { lock.withLock { _lines.append(text) } }
        func enqueue(_ line: String, completion: @escaping @Sendable (WriteOutcome) -> Void) {
            lock.withLock { _lines.append(line) }
            completion(.written)
        }
    }

    final class Outcomes: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [WriteOutcome] = []
        func add(_ outcome: WriteOutcome) { lock.withLock { all.append(outcome) } }
        var first: WriteOutcome? { lock.withLock { all.first } }
    }

    /// Whatever happens to the process, a refused line is never handed on —
    /// by `enqueue` or by `write` — and an allowed one is. Mutation: hand a
    /// refused line on after the kill — the turn's text reaches the process.
    @Test func aRefusedLineIsNeverHandedOn() throws {
        let inner = KeepingProcess()
        let recorder = CodexWatch.Recorder()
        let process = CodexWatch.GuardedProcess(inner: inner, recorder: recorder, ownPrompt: PromptBuilder.systemPrompt())
        let turn = Self.line(["id": 1, "method": "turn/start",
                              "params": ["threadId": "t", "input": [["type": "text", "text": "a secret"]]]])
        let outcome = Outcomes()
        process.enqueue(turn) { outcome.add($0) }
        guard case .failed = outcome.first else {
            Issue.record("the turn was handed on")
            return
        }
        #expect(throws: CodexWatch.GuardError.self) { try process.write(turn) }
        #expect(!inner.lines.contains { $0.contains("a secret") })
        #expect(inner.signals.contains(.kill))
        process.enqueue(Self.line(["id": 2, "method": "account/read", "params": [:]])) { _ in }
        #expect(inner.lines.count == 1 && inner.lines[0].contains("account/read"))
        #expect(recorder.written["account/read"] == 1)
    }

    /// On a real process: a turn beginning on Codex's stdout — which no
    /// start-up asks for — kills it and turns the watch red. Mutation: make
    /// the tap ignore `turn/*` and `item/*` — the process lives and no
    /// violation is recorded.
    @Test(.timeLimit(.minutes(2)))
    func aTurnBeginningKillsCodex() async throws {
        let folder = try RealProcess.temporaryFolder("codex-watch-tap")
        let codex = try RealProcess.script("""
        printf '%s\\n' '{"method":"turn/started","params":{"threadId":"t","turn":{"id":"u"}}}'
        exec sleep 30
        """, named: "codex", in: folder)
        let recorder = CodexWatch.Recorder()
        let process = try CodexWatch.GuardedHost(recorder: recorder)
            .launch(RealProcess.spec(codex.path, ["app-server"], environment: ["PATH": "/usr/bin:/bin"], in: folder))
        var lines = 0
        for await _ in process.output { lines += 1 }
        #expect(lines >= 1)
        #expect(await RealProcess.isGone(process.processIdentifier))
        #expect(recorder.violations.contains { $0.contains("a turn began on codex (`turn/started`)") })
    }

    /// Glint's own start-up, through the guard, writes only what the rule
    /// allows: the guard never stops production's start-up (it would turn
    /// every watch red for the wrong reason).
    @Test(.timeLimit(.minutes(3)))
    func productionsStartUpPassesTheGuard() async throws {
        let fake = try CodexWatchFake("codex-0.172.0")
        let outcome = await CodexWatch.run(codex: fake.binary, configuration: CodexWatchFake.quick)
        #expect(outcome.violations.isEmpty, "\(outcome.violations)")
        #expect(outcome.written["thread/start", default: 0] == 2)
        #expect(outcome.written["initialize", default: 0] == 2)
    }
}

// MARK: - The script

@Suite("Tools/codex-watch.sh exits 0 only on an accepting report", .serialized)
struct CodexWatchScriptTests {
    static var script: URL {
        LocalCaptures.repositoryRoot.appending(path: "Tools").appending(path: "codex-watch.sh")
    }

    /// A stand-in `swift`: checks it was asked for the gated test with the
    /// binary given, writes `report` and `verdict` (none when `nil`), exits
    /// `status`.
    static func run(report: String?, verdict: String? = nil, status: Int32,
                    arguments: [String]? = nil) async throws -> (status: Int32, folder: URL)
    {
        let folder = try RealProcess.temporaryFolder("codex-watch-script")
        let codex = try RealProcess.script("exit 0", named: "codex", in: folder)
        let writeReport = report.map { "printf '%s\\n' \(RealProcess.quoted($0)) > \"$GLINT_CODEX_WATCH_REPORT\"" } ?? ":"
        let writeVerdict = verdict.map { "printf '%s\\n' \(RealProcess.quoted($0)) > \"$GLINT_CODEX_WATCH_VERDICT\"" } ?? ":"
        let swift = try RealProcess.script("""
        [ "$1" = "test" ] && [ "$3" = "CodexWatchTests/theInstalledCodexIsOneGlintAccepts" ] || exit 70
        [ "$GLINT_CODEX_WATCH" = "1" ] || exit 71
        [ "$GLINT_CODEX_PATH" = \(RealProcess.quoted(codex.path)) ] || exit 72
        \(writeReport)
        \(writeVerdict)
        exit \(status)
        """, named: "swift", in: folder)
        let spec = RealProcess.spec("/bin/sh", [Self.script.path] + (arguments ?? [
            "--codex", codex.path, "--verdict", folder.appendingPathComponent("verdict.json").path,
        ]), environment: ["PATH": "/usr/bin:/bin", "SWIFT": swift.path,
                          "TMPDIR": FileManager.default.temporaryDirectory.path], in: folder)
        let result = try await FoundationProcessHost().run(spec, timeout: .seconds(60))
        return (result.status, folder)
    }

    static let accepting = "Codex 9.9.9, started signed out: …\n\n# Codex watch, Tier 2\n\n**Glint would accept this Codex.**"
    static let adapting = "Codex 9.9.9 …\n\n**Glint would accept this Codex, and adapts to it.**"
    static let refusing = "Codex 9.9.9 …\n\n**Glint would refuse this Codex** — …"

    /// No report, even with a green suite, is red. Mutation: drop the
    /// missing-report exit — this goes red.
    @Test(.timeLimit(.minutes(1))) func noReportIsRedEvenWhenSwiftTestPasses() async throws {
        #expect(try await Self.run(report: nil, status: 0).status == 1)
    }

    /// Only an accepting report with a green suite passes; amber is
    /// accepting. The verdict file is kept where `--verdict` said.
    /// Mutation: drop the final `grep` — the refusing row goes red.
    @Test(.timeLimit(.minutes(1))) func onlyAnAcceptingReportAndAGreenSuitePass() async throws {
        let green = try await Self.run(report: Self.accepting, verdict: #"{"verdict":"green"}"#, status: 0)
        #expect(green.status == 0)
        #expect(FileManager.default.fileExists(atPath: green.folder.appendingPathComponent("verdict.json").path))
        #expect(try await Self.run(report: Self.adapting, status: 0).status == 0)
        #expect(try await Self.run(report: Self.refusing, status: 0).status == 1)
        #expect(try await Self.run(report: Self.refusing, status: 1).status == 1)
        #expect(try await Self.run(report: Self.accepting, status: 1).status == 1)
    }

    /// The watch runs only the binary it is given, by an absolute path.
    @Test(.timeLimit(.minutes(1))) func aCodexMustBeNamed() async throws {
        #expect(try await Self.run(report: Self.accepting, status: 0, arguments: []).status == 2)
        #expect(try await Self.run(report: Self.accepting, status: 0, arguments: ["--codex", "codex"]).status == 2)
    }
}
