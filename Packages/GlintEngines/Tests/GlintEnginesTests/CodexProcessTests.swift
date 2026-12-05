//  CodexProcessTests.swift — CodexEngine through a real child process.
//
//  `CodexEngineTests` proves the engine's logic against a server that lives
//  in memory: nothing there has a pipe, a pid or a signal, and its answers
//  arrive in whatever order the test's thread gives them. These run the same
//  engine on the real `FoundationProcessHost` against
//  `Tools/fake-codex.sh --protocol` — a child process that answers JSON-RPC
//  from committed data — so what lies between the two runs for real: the
//  connection reading kernel-sized chunks, the view of the process the core
//  reads ending after the connection's last event, a write racing an exit,
//  the quit sequence's signals.
//
//  What they do not prove is anything about the real server: the fake's
//  answers are `CodexWireFixtures`, schema- and probe-derived (ENGINES §4.8).
//  Zero usage: the real `codex` is never located (`CodexProcessTestbed`).
//
//  Serialized, as `ClaudeProcessTests` are: each test starts Python.

import Darwin
import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

/// `Tools/fake-codex.sh --protocol`, as the engine's `codex`.
struct FakeCodexCLI: Sendable {
    static var script: URL {
        LocalCaptures.repositoryRoot.appending(path: "Tools").appending(path: "fake-codex.sh")
    }

    static var fixture: URL {
        LocalCaptures.fixturesDirectory.appending(path: "fake-codex-protocol.jsonl")
    }

    let folder: URL

    init() throws {
        folder = try RealProcess.temporaryFolder("fake-codex")
    }

    /// A `codex` that runs the fake in `mode` and has it note everything it
    /// reads in `received-<pid>.jsonl` here. `exec` all the way down, so the
    /// pid is the one the host reports and a signal reaches.
    func binary(_ mode: String) throws -> URL {
        let received = RealProcess.quoted(folder.path + "/received-") + #""$$.jsonl""#
        return try RealProcess.script(
            "exec \(RealProcess.quoted(Self.script.path)) --protocol \(mode) --quiet --received \(received) \"$@\"",
            named: "codex-\(mode)", in: folder
        )
    }

    enum Noted: Equatable {
        case line(JSONValue)
        case event(String)
    }

    /// Everything the fake running as `pid` read or noted, in order.
    func log(by pid: Int32) -> [Noted] {
        let url = folder.appendingPathComponent("received-\(pid).jsonl")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { line in
            guard let value = JSONValue(parsing: String(line)) else { return nil }
            if let event = value["fake_codex_event"]?.stringValue { return .event(event) }
            return .line(value)
        }
    }

    func lines(by pid: Int32) -> [JSONValue] {
        log(by: pid).compactMap { if case let .line(value) = $0 { value } else { nil } }
    }

    /// The methods of the requests the fake running as `pid` was sent.
    func methods(by pid: Int32) -> [String] {
        lines(by: pid).compactMap { $0["id"] != nil ? $0["method"]?.stringValue : nil }
    }

    func raw(by pid: Int32) -> String {
        (try? String(contentsOf: folder.appendingPathComponent("received-\(pid).jsonl"), encoding: .utf8)) ?? ""
    }
}

enum CodexProcessTestbed {
    struct Rig {
        let engine: CodexEngine
        let host: RecordingHost
        let cli: FakeCodexCLI
        let paths: CodexRecipe.Paths
    }

    /// An engine on the real host whose `codex` is the fake, one `mode` per
    /// spawn in order (the last repeats), with a stand-in login shell that
    /// loads no profile.
    static func rig(_ modes: [String], requestTimeout: Duration = RealProcess.firstAnswerBound,
                    quitGrace: Duration = .seconds(1),
                    learnStore: any CodexLearnStore = InMemoryCodexLearnStore()) throws -> Rig
    {
        let cli = try FakeCodexCLI()
        let binaries = BinaryQueue(try modes.map(cli.binary))
        let host = RecordingHost()
        let paths = CodexTestbed.paths()
        let engine = CodexEngine(
            host: host,
            // Every known path reads as absent: the search always falls
            // through to the "login shell", which is the queue — never the
            // real `codex`.
            locator: CLILocator(
                fileProbe: CLILocator.FileProbe { path in
                    binaries.contains(path) && CLILocator.FileProbe.real.isExecutableFile(path)
                },
                loginShell: { _ in binaries.next() }
            ),
            shell: try ClaudeProcessTestbed.loginShell(timeout: RealProcess.firstAnswerBound),
            configuration: CodexEngine.Configuration(
                paths: paths,
                clientVersion: "0.4.0-test",
                requestTimeout: requestTimeout,
                turnStartTimeout: RealProcess.firstAnswerBound,
                receiptTimeout: .seconds(1),
                quitGrace: quitGrace,
                statusTimeout: RealProcess.firstAnswerBound,
                learnStore: learnStore,
                respawnBackoff: [.zero]
            )
        )
        return Rig(engine: engine, host: host, cli: cli, paths: paths)
    }

    static func collect(_ stream: AsyncThrowingStream<EngineEvent, Error>,
                        within limit: Duration = RealProcess.turnBound) async -> [EngineEvent]?
    {
        await ClaudeProcessTestbed.collect(stream, within: limit)
    }
}

@Suite("CodexEngine against a real child process", .serialized, .timeLimit(.minutes(3)))
struct CodexProcessTests {
    @Test("warm, a streamed turn, a follow-up on the same thread, then a quit that waits for the child",
          .timeLimit(.minutes(3)))
    func aWarmProcessStreamsATurnAndQuitsCleanly() async throws {
        let rig = try CodexProcessTestbed.rig(["normal"])
        await rig.engine.warm()
        let process = try #require(rig.host.processes.first, "warm() spawned nothing")
        let pid = process.processIdentifier
        #expect(rig.cli.methods(by: pid) == CodexTestbed.serverChecks + CodexTestbed.threadChecks)

        // The warm thread's system prompt, so the turn runs on it.
        let request = CodexTestbed.request(system: PromptBuilder.systemPrompt())
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(request)),
                                  "the turn did not end")
        #expect(ClaudeTestbed.text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true)
        let followUp = PromptBuilder.followUp(prompt: "shorter")
        let more = try #require(await CodexProcessTestbed.collect(await rig.engine.followUp(followUp)))
        #expect(ClaudeTestbed.text(more) == CodexWireFixtures.answer)
        #expect(rig.host.processes.count == 1)
        let turns = rig.cli.lines(by: pid).filter { $0["method"]?.stringValue == "turn/start" }
        #expect(turns.map { $0["params"]?["threadId"] } == ["thread-1", "thread-1"])
        #expect(turns.first?["params"]?["input"] == [["type": "text", "text": .string(request.user)]])

        await rig.engine.shutdown()
        #expect(!RealProcess.exists(pid), "shutdown() returned with the child still there")
        #expect(rig.cli.log(by: pid).last == .event("stdin closed"))
    }

    @Test("a pre-flight that fails refuses before any turn/start: the user's text never reaches the child",
          .timeLimit(.minutes(3)))
    func aFeatureEnabledIsRefused() async throws {
        let rig = try CodexProcessTestbed.rig(["feature-enabled"])
        let request = CodexTestbed.request(user: "Rewrite this.\n\n<selection>a secret</selection>")
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(request)))
        // A flag Glint switches off reported on: Codex changed (§5.7).
        #expect(events.last?.errorKind == .cliChanged)
        let pid = try #require(rig.host.processes.first).processIdentifier
        #expect(!rig.cli.methods(by: pid).contains("turn/start"))
        #expect(!rig.cli.raw(by: pid).contains("a secret"))
        #expect(await RealProcess.isGone(pid))
    }

    @Test("Codex 0.172.0: one restart with what it turned on switched off, then the turn, on real processes",
          .timeLimit(.minutes(3)))
    func codex0172LearnsOnce() async throws {
        let store = InMemoryCodexLearnStore()
        let rig = try CodexProcessTestbed.rig(["codex-0.172.0"], learnStore: store)
        let request = CodexTestbed.request(user: "Rewrite this.\n\n<selection>a secret</selection>")
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(request)))
        #expect(ClaudeTestbed.text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true)
        #expect(rig.host.processes.count == 2, "one restart")
        let first = try #require(rig.host.processes.first).processIdentifier
        let second = try #require(rig.host.processes.last).processIdentifier
        #expect(!rig.cli.methods(by: first).contains("turn/start"))
        #expect(!rig.cli.raw(by: first).contains("a secret"), "nothing of the user's reached the first child")
        #expect(await RealProcess.isGone(first))
        #expect(rig.cli.methods(by: second).last == "turn/start")
        #expect(store.learned(forCLIVersion: "0.172.0").features.count == 21)
        #expect(store.learned(forCLIVersion: "0.172.0").skills == ["create-statusline"])
        await rig.engine.shutdown()

        // The next launch on the same version writes what it taught: no restart.
        let again = try CodexProcessTestbed.rig(["codex-0.172.0"], learnStore: store)
        let more = try #require(await CodexProcessTestbed.collect(await again.engine.start(CodexTestbed.request())))
        #expect(more.last?.isDone == true)
        #expect(again.host.processes.count == 1)
        await again.engine.shutdown()
    }

    @Test("Codex 0.172.0 with a switch that does not work: refused after the one restart, the user's text never sent",
          .timeLimit(.minutes(3)))
    func codex0172StuckFlagRefuses() async throws {
        let rig = try CodexProcessTestbed.rig(["codex-0.172.0-stuck-flag"])
        let request = CodexTestbed.request(user: "Rewrite this.\n\n<selection>a secret</selection>")
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(request)))
        #expect(events.last?.errorKind == .cliChanged)
        #expect(rig.host.processes.count == 2)
        for process in rig.host.processes {
            let pid = process.processIdentifier
            #expect(!rig.cli.methods(by: pid).contains("turn/start"))
            #expect(!rig.cli.raw(by: pid).contains("a secret"))
            #expect(await RealProcess.isGone(pid))
        }
    }

    @Test("Codex 0.172.0 with a skill of the user's: refused at once, nothing learned", .timeLimit(.minutes(3)))
    func codex0172UserSkillRefuses() async throws {
        let store = InMemoryCodexLearnStore()
        let rig = try CodexProcessTestbed.rig(["codex-0.172.0-user-skill"], learnStore: store)
        let request = CodexTestbed.request(user: "Rewrite this.\n\n<selection>a secret</selection>")
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(request)))
        #expect(events.last?.errorKind == .cliChanged)
        #expect(rig.host.processes.count == 1)
        let pid = try #require(rig.host.processes.first).processIdentifier
        #expect(!rig.cli.methods(by: pid).contains("thread/start"))
        #expect(!rig.cli.raw(by: pid).contains("a secret"))
        #expect(store.allLearned() == .none)
        #expect(await RealProcess.isGone(pid))
    }

    @Test("a tool item mid-turn trips and pauses: a tool in a plain answer, and the child is gone",
          .timeLimit(.minutes(3)))
    func aToolItemTrips() async throws {
        let store = InMemoryCodexLearnStore()
        let rig = try CodexProcessTestbed.rig(["tool-item", "normal"], learnStore: store)
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(CodexTestbed.request())))
        #expect(events.last?.errorKind == .toolInAnswer)
        #expect(ClaudeTestbed.text(events).isEmpty)
        let pid = try #require(rig.host.processes.first).processIdentifier
        #expect(await RealProcess.isGone(pid))
        #expect(store.pause()?.cliVersion == "0.155.1")
        // A clean child on the same version is still refused, before any
        // thread (XR-14).
        let next = try #require(await CodexProcessTestbed.collect(await rig.engine.start(CodexTestbed.request())))
        #expect(next.last?.errorKind == .toolInAnswer)
        let second = try #require(rig.host.processes.last).processIdentifier
        #expect(!rig.cli.methods(by: second).contains("thread/start"))
        await rig.engine.shutdown()
    }

    /// XR-7 on a real child: one that exits at start-up under
    /// `--strict-config`, before reading a line, is spawned once without it;
    /// every check passes, the turn runs, and the version keeps the flag off.
    @Test("a child that refuses --strict-config at start-up is spawned once without it, and the turn runs",
          .timeLimit(.minutes(3)))
    func strictConfigRefused() async throws {
        let store = InMemoryCodexLearnStore()
        let rig = try CodexProcessTestbed.rig(["strict-config-refused"], learnStore: store)
        let request = CodexTestbed.request(user: "Rewrite this.\n\n<selection>a secret</selection>")
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(request)))
        #expect(ClaudeTestbed.text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true)
        #expect(rig.host.specs.map { $0.arguments.contains(CodexRecipe.strictConfigFlag) } == [true, false])
        let first = try #require(rig.host.processes.first).processIdentifier
        #expect(rig.cli.methods(by: first).isEmpty, "the first child read nothing")
        #expect(store.comforts(forCLIVersion: "0.155.1") == .noStrictConfig)
        await rig.engine.shutdown()
    }

    /// R1 on a real child: a start-up death whose stderr names nothing of
    /// Glint's is the stop it always was — one spawn, "Codex stopped during
    /// its start-up check", nothing kept for the version. The pair with
    /// `strictConfigRefused` shows the real stderr pipe read both ways.
    @Test("a child that dies at start-up naming nothing of Glint's is spawned once, and stops",
          .timeLimit(.minutes(3)))
    func diesAtStartup() async throws {
        let store = InMemoryCodexLearnStore()
        let rig = try CodexProcessTestbed.rig(["dies-at-startup"], learnStore: store)
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(CodexTestbed.request())))
        #expect(events.last?.errorKind == .processDied)
        #expect(rig.host.specs.count == 1)
        #expect(store.comforts(forCLIVersion: "0.155.1") == [])
        await rig.engine.shutdown()
    }

    /// The request trips: the turn ends as an invariant failure and the
    /// child is ended at once — its stdin closed and SIGTERM sent, without
    /// the quit grace (THREAT-MODEL T19 layer 4). The connection hands the
    /// typed denial to the stdin writer before the engine hears of the
    /// request, but since M5 the writer writes off the actor, and the trip's
    /// close drops a line not yet begun (ENGINES §3.7): so the child gets the
    /// denial at most once, or not at all — and never an approval. That the
    /// denial is always produced, exactly once, is the connection's own test
    /// (`answerAfterInputClosed` and its neighbours) and `CodexEngineTests`'.
    @Test("an approval request trips, and the child is never sent an approval", .timeLimit(.minutes(3)))
    func anApprovalIsRefused() async throws {
        let rig = try CodexProcessTestbed.rig(["approval-request"])
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(CodexTestbed.request())))
        #expect(events.last?.errorKind == .invariantFailed)
        let pid = try #require(rig.host.processes.first).processIdentifier
        #expect(await RealProcess.isGone(pid))
        let answers = rig.cli.lines(by: pid).filter { $0["method"] == nil && $0["id"] == "srv-1" }
        #expect(answers.count <= 1)
        #expect(answers.allSatisfy { $0 == ["id": "srv-1", "result": ["decision": "cancel"]] })
        #expect(!rig.cli.raw(by: pid).contains(#""decision":"accept"#), "an approval was written")
    }

    @Test("not signed in: the turn routes to sign-in and status says so", .timeLimit(.minutes(3)))
    func notSignedIn() async throws {
        let rig = try CodexProcessTestbed.rig(["not-signed-in"])
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(CodexTestbed.request())))
        #expect(events.last?.errorKind == .notSignedIn)
        #expect(await rig.engine.status() == .notSignedIn)
        await rig.engine.shutdown()
    }

    /// The browser sign-in Glint starts first since 2026-11-29, through a
    /// real child: the type alone written, the fixture's page checked and
    /// handed over, the completion read off the pipe, nothing cancelled.
    @Test("the browser sign-in: the page checked and handed over, then the completion", .timeLimit(.minutes(3)))
    func browserSignIn() async throws {
        let rig = try CodexProcessTestbed.rig(["normal"])
        var events: [SignInEvent] = []
        for await event in await rig.engine.beginSignIn(.browser) { events.append(event) }
        let url = try #require(URL(string: CodexWireFixtures.authURL))
        #expect(events == [.browserPage(BrowserSignInPage(url: url)), .completed])
        let pid = try #require(rig.host.processes.first).processIdentifier
        let start = rig.cli.lines(by: pid).first { $0["method"] == "account/login/start" }
        #expect(start?["params"] == ["type": "chatgpt"])
        #expect(!rig.cli.methods(by: pid).contains("account/login/cancel"))
        await rig.engine.shutdown()
    }

    /// The fake's page moved off OpenAI's host: never handed over to be
    /// opened, the host named, and the login cancelled on the child.
    @Test("a browser page off OpenAI's host is refused, never handed over, and cancelled", .timeLimit(.minutes(3)))
    func browserPageElsewhere() async throws {
        let rig = try CodexProcessTestbed.rig(["browser-page-elsewhere"])
        var events: [SignInEvent] = []
        for await event in await rig.engine.beginSignIn(.browser) { events.append(event) }
        #expect(events == [.rejectedPage(host: "login.evil.example")])
        let pid = try #require(rig.host.processes.first).processIdentifier
        let cancel = rig.cli.lines(by: pid).first { $0["method"] == "account/login/cancel" }
        #expect(cancel?["params"] == ["loginId": .string(CodexWireFixtures.loginID)])
        await rig.engine.shutdown()
    }

    @Test("a rate-limited turn carries the spent window's reset", .timeLimit(.minutes(3)))
    func rateLimited() async throws {
        let rig = try CodexProcessTestbed.rig(["rate-limited"])
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(CodexTestbed.request())))
        let last = try #require(events.last)
        guard case let .error(error) = last else {
            Issue.record("ended \(last)")
            return
        }
        #expect(error.kind == .rateLimit)
        #expect(error.resetAt == Date(timeIntervalSince1970: 1_791_248_400))
        await rig.engine.shutdown()
    }

    @Test("a child that dies mid-turn ends the stream, and the next turn spawns afresh", .timeLimit(.minutes(3)))
    func death() async throws {
        let rig = try CodexProcessTestbed.rig(["die-mid-turn", "normal"])
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(CodexTestbed.request())))
        #expect(events.last?.errorKind == .processDied)
        let next = try #require(await CodexProcessTestbed.collect(await rig.engine.start(CodexTestbed.request())))
        #expect(ClaudeTestbed.text(next) == CodexWireFixtures.answer)
        #expect(rig.host.processes.count == 2)
        await rig.engine.shutdown()
    }

    @Test("a child that answers nothing is an error within the request timeout, not a hang",
          .timeLimit(.minutes(3)))
    func silent() async throws {
        let rig = try CodexProcessTestbed.rig(["silent"], requestTimeout: .seconds(2))
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(CodexTestbed.request())))
        #expect(events.last?.errorKind == .processDied)
        let pid = try #require(rig.host.processes.first).processIdentifier
        #expect(await RealProcess.isGone(pid))
    }

    @Test("a wedged child is ended rung by rung: stdin closed, SIGTERM, then SIGKILL", .timeLimit(.minutes(3)))
    func wedged() async throws {
        let rig = try CodexProcessTestbed.rig(["wedged"], quitGrace: .milliseconds(500))
        await rig.engine.warm()
        let pid = try #require(rig.host.processes.first).processIdentifier
        await rig.engine.shutdown()
        #expect(await RealProcess.isGoneElseKill(pid))
        let events = rig.cli.log(by: pid).compactMap { if case let .event(name) = $0 { name } else { nil } }
        #expect(events == ["stdin closed", "SIGTERM"])
    }
}

/// The fake's data is the tests' data: a fixture the fake answers from and
/// fixtures the engine's tests check against must not drift apart.
@Test func theProtocolFixtureIsCodexWireFixtures() throws {
    let text = try String(contentsOf: FakeCodexCLI.fixture, encoding: .utf8)
    var sections: [String: [String]] = [:]
    var current: String?
    for line in text.split(separator: "\n") where !line.isEmpty {
        let object = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
        if object?["fake_codex_protocol"] != nil { continue }
        if let name = object?["fake_codex_section"] as? String {
            current = name
            sections[name] = []
            continue
        }
        let name = try #require(current, "a fixture line comes before any section header")
        sections[name, default: []].append(String(line))
    }
    #expect(sections["results"] == CodexWireFixtures.results)
    #expect(sections["after_initialized"] == CodexWireFixtures.afterInitialized)
    #expect(sections["after_thread_start"] == CodexWireFixtures.afterThreadStart)
    #expect(sections["turn"] == CodexWireFixtures.turn)
    #expect(sections["interrupted"] == CodexWireFixtures.interrupted)
    #expect(sections["rate_limited_turn"] == CodexWireFixtures.rateLimitedTurn)
    #expect(sections["tool_item"] == CodexWireFixtures.toolItem)
    #expect(sections["approval_request"] == CodexWireFixtures.approvalRequest)
    #expect(sections["login_completed"] == CodexWireFixtures.loginCompleted)
    #expect(sections["browser_login"] == CodexWireFixtures.browserLogin)
    #expect(sections["after_unsubscribe"] == CodexWireFixtures.afterUnsubscribe)
    #expect(sections.count == 11)
}
