//  CodexEngineTests.swift — ARCHITECTURE §3.4's guarantees and THREAT-MODEL
//  T19's layers, one by one, against a scripted `codex app-server`
//  (`CodexFakes`) that answers with the probe's own answers and the pinned
//  schema's shapes.
//
//  Every test that drives the engine ends by holding every line it wrote to
//  the pinned schema, closed and allow-listed (`conforms`): a misspelled
//  safety param would pass the schema read open and be dropped on the wire.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

/// Every line the engine wrote conforms (`FakeCodexHost.nonConformingLines`).
func conforms(_ host: FakeCodexHost, sourceLocation: SourceLocation = #_sourceLocation) async {
    let problems = await host.nonConformingLines()
    #expect(problems == [], sourceLocation: sourceLocation)
}

private func collect(_ stream: AsyncThrowingStream<EngineEvent, Error>) async -> [EngineEvent] {
    await ClaudeTestbed.collect(stream)
}

private func text(_ events: [EngineEvent]) -> String { ClaudeTestbed.text(events) }

private extension EngineEvent {
    var error: EngineError? { if case let .error(error) = self { error } else { nil } }
    var usage: Usage? { if case let .done(usage) = self { usage } else { nil } }
}

/// Whether any line written to `process` carries `text`.
private func sent(_ text: String, to process: FakeCodexProcess?) -> Bool {
    process?.written.contains { $0.contains(text) } ?? false
}

private let userText = "Rewrite the text inside <selection>.\n\n<selection>hi</selection>"

// MARK: - The spawn

@Suite("codex engine: the spawn", .timeLimit(.minutes(5)))
struct CodexSpawnTests {
    @Test("warming spawns the recipe, writes Glint's config, runs the pre-flight and starts a thread — nothing else")
    func warming() async throws {
        let host = FakeCodexHost()
        let paths = CodexTestbed.paths()
        let engine = CodexTestbed.engine(host, paths: paths)
        await engine.warm()

        let spec = try #require(host.launches.first)
        #expect(spec.executable.path.hasSuffix("/.local/bin/codex"))
        #expect(spec.arguments == ["app-server", "--strict-config"])
        #expect(spec.workingDirectory == paths.workingDirectory)
        #expect(spec.environment == [
            "PATH": "/usr/bin:/bin", "HOME": paths.home.path, "CODEX_HOME": paths.codexHome.path,
            "HTTPS_PROXY": "http://proxy.example:8080",
        ], "the shell's API keys, access token and own CODEX_HOME never reach Codex")
        #expect(try String(contentsOf: paths.configFile, encoding: .utf8) == CodexRecipe.configTOML)

        let process = try #require(host.last)
        #expect(process.methods == CodexTestbed.serverChecks + CodexTestbed.threadChecks)
        // The handshake's notification, right after `initialize` (G4: nothing
        // of the user's).
        let notifications = process.values.filter { $0["id"] == nil }.compactMap { $0["method"]?.stringValue }
        #expect(notifications == ["initialized"])
        let thread = try #require(process.request("thread/start")?["params"])
        #expect(thread == CodexProtocol.threadStart(cwd: paths.workingDirectory,
                                                    developerInstructions: PromptBuilder.systemPrompt(), model: nil))
        #expect(process.isRunning)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a model chosen with preferModel is the warm thread's")
    func preferModel() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        await engine.preferModel("gpt-5.5")
        await engine.warm()
        #expect(host.last?.request("thread/start")?["params"]?["model"] == "gpt-5.5")
        await engine.shutdown()
        await conforms(host)
    }

    /// A later Codex differs in what it turns on, not only in the number it
    /// reports: this runs the 0.172.0 shape (`CodexVersionShape`), not
    /// 0.155.1's answers under another number, which passed for the wrong
    /// reason. The learn itself is `CodexLearnEngineTests`.
    @Test("a Codex other than the tested version runs under the same checks, and is marked untested")
    func untestedVersion() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.version = .codex0172
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(text(events) == CodexWireFixtures.answer, "a version number is never a refusal")
        #expect(await engine.threadRunsTestedVersion == false)
        #expect(host.launches.count == 2, "what it turned on was switched off first, with one restart")
        await engine.shutdown()

        let tested = FakeCodexHost()
        let other = CodexTestbed.engine(tested)
        await other.warm()
        #expect(await other.threadRunsTestedVersion == true)
        await other.shutdown()
        await conforms(host)
        await conforms(tested)
    }

    @Test("no binary: nothing is spawned, and the turn says not installed")
    func notInstalled() async {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host, locates: false)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.errorKind == .notInstalled)
        #expect(await engine.status() == .notInstalled)
        #expect(host.launches.isEmpty)
        await conforms(host)
    }

    @Test("a working folder that is not empty refuses before anything is spawned")
    func dirtyFolder() async throws {
        let host = FakeCodexHost()
        let paths = CodexTestbed.paths()
        try FileManager.default.createDirectory(at: paths.workingDirectory, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: paths.workingDirectory.appendingPathComponent("AGENTS.md"))
        let engine = CodexTestbed.engine(host, paths: paths)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.errorKind == .invariantFailed)
        #expect(host.launches.isEmpty)
        await conforms(host)
    }
}

// MARK: - G1: the pre-flight refuses before any turn/start

/// Each way the live server can report something Glint did not set up.
enum PreflightBreak: String, CaseIterable, CustomStringConvertible, Sendable {
    case codexHome, requirements, webSearch, projectLayer, mdmLayer, systemSettings, foreignOrigin, skill, hook,
         plugin, sandbox, network, ephemeral, path, instructions, reviewer, policy, threadCWD, toolFeature,
         newFeature, emptyFeatureList, unreportedFeature, mcpServer, app, refusedCheck

    var description: String { rawValue }

    func apply(to behaviour: inout CodexBehaviour) {
        switch self {
        case .codexHome: behaviour.reportedCodexHome = "/Users/tester/.codex"
        case .requirements: behaviour.requirements = ["allowedWebSearchModes": ["live"]]
        case .webSearch: behaviour.webSearch = "live"
        case .projectLayer:
            behaviour.extraLayers = [["name": ["type": "project", "dotCodexFolder": "/Users/tester/r/.codex"],
                                      "version": "v", "config": [:]]]
        case .mdmLayer:
            behaviour.extraLayers = [["name": ["type": "mdm", "domain": "d", "key": "k"], "version": "v",
                                      "config": [:]]]
        case .systemSettings:
            behaviour.extraLayers = [["name": ["type": "system", "file": "/etc/codex/managed_config.toml"],
                                      "version": "v", "config": ["web_search": "live"]]]
        case .foreignOrigin: behaviour.foreignOrigin = true
        case .skill: behaviour.enabledSkill = true
        case .hook: behaviour.hook = true
        case .plugin: behaviour.plugin = true
        case .sandbox: behaviour.threadEdit = { $0.with("sandbox", ["type": "dangerFullAccess"]) }
        case .network: behaviour.threadEdit = { $0.with("sandbox", ["type": "readOnly", "networkAccess": true]) }
        case .ephemeral: behaviour.threadEdit = { $0.editing(["thread"]) { $0.with("ephemeral", false) } }
        case .path: behaviour.threadEdit = { $0.editing(["thread"]) { $0.with("path", "/tmp/rollout.jsonl") } }
        case .instructions: behaviour.threadEdit = { $0.with("instructionSources", ["/Users/tester/AGENTS.md"]) }
        case .reviewer: behaviour.threadEdit = { $0.with("approvalsReviewer", "guardian_subagent") }
        case .policy: behaviour.threadEdit = { $0.with("approvalPolicy", "never") }
        case .threadCWD: behaviour.threadEdit = { $0.with("cwd", "/Users/tester") }
        case .toolFeature: behaviour.enabledFeatures = ["shell_tool"]
        // A default-on flag a later Codex adds, which Glint's `false` does not
        // switch off: learned once, restarted once, and refused there.
        case .newFeature: behaviour.enabledFeatures = ["brand_new_tool"]
        case .emptyFeatureList: behaviour.featureEdit = { _ in [] }
        case .unreportedFeature:
            behaviour.featureEdit = { $0.filter { $0["name"]?.stringValue != "view_image" } }
        case .mcpServer: behaviour.mcpServer = true
        case .app: behaviour.app = true
        case .refusedCheck: behaviour.refused = ["hooks/list": -32601]
        }
    }

    /// The words each shows on the tested Codex (the resilience design's
    /// §5.7): a shape Glint cannot read, a flag still on, a skill that is
    /// not Codex's own or a check Codex will not answer is Codex changed; an
    /// organisation's policy or layer is the managed words; anything else
    /// Read mode must never run with is a safety refusal.
    var kind: EngineError.Kind {
        switch self {
        case .requirements, .mdmLayer: .managed
        case .skill, .toolFeature, .newFeature, .emptyFeatureList, .unreportedFeature, .refusedCheck: .cliChanged
        default: .invariantFailed
        }
    }
}

@Suite("codex engine: the pre-flight (G1 analogue)", .timeLimit(.minutes(5)))
struct CodexPreflightRefusalTests {
    @Test("each failed check refuses before any turn/start, and the user's text is never written",
          .timeLimit(.minutes(5)), arguments: PreflightBreak.allCases)
    func refusesBeforeAnyTurnStart(broken: PreflightBreak) async throws {
        var behaviour = CodexBehaviour.standard
        broken.apply(to: &behaviour)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText, system: "System A")))

        let error = try #require(events.last?.error)
        #expect(error.kind == broken.kind, "\(broken)")
        #expect(error.message.hasPrefix(broken.kind == .cliChanged ? "Codex changed: " : "ChatGPT engine needs attention: "))
        #expect(events.count == 1, "nothing but the refusal")
        let process = try #require(host.last)
        #expect(!host.processes.contains { $0.methods.contains("turn/start") })
        // The selection, not the tag: a checking thread's prompt — Glint's
        // own — names the tag (XR-22).
        #expect(!host.processes.contains { sent("<selection>hi</selection>", to: $0) },
                "the user's text never reaches a process that failed")
        #expect(!host.processes.contains { sent("System A", to: $0) },
                "nor the user's prompt: every thread check came first")
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning }, "the process goes with the refusal")
        await conforms(host)
    }

    @Test("a refusal lasts until a respawn passes", .timeLimit(.minutes(5)))
    func refusalLastsUntilARespawnPasses() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.hook = true
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.errorKind == .invariantFailed)
        // Still broken: refused again, on a fresh process that failed again.
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.errorKind == .invariantFailed)
        #expect(host.launches.count == 2)

        host.behaviour = .standard
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true)
        #expect(host.launches.count == 3)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("every page of the feature list is read: a disallowed feature on the last page refuses")
    func everyFeaturePage() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.featurePages = 3
        // Appended: the last page. Not a name a learn may write, so it is
        // refused as it is.
        behaviour.enabledFeatures = ["Brand_New_Tool"]
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.error?.message.contains("Brand_New_Tool") == true)
        #expect(host.launches.count == 1, "nothing to learn: no restart")
        #expect(host.last?.methods.filter { $0 == "experimentalFeature/list" }.count == 3)

        behaviour.enabledFeatures = []
        host.behaviour = behaviour
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("not signed in: the turn routes to sign-in, and only Glint's own prompt reached a thread")
    func notSignedIn() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.account = .signedOut
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request(system: "System A")))
        #expect(events.last?.errorKind == .notSignedIn)
        // The thread's checks ran on Glint's own prompt, then the account
        // (XR-22): nothing of the user's went to the signed-out process.
        #expect(host.last?.request("thread/start")?["params"]?["developerInstructions"]
            == .string(PromptBuilder.systemPrompt()))
        #expect(!sent("<selection>hi", to: host.last))
        #expect(!sent("System A", to: host.last))
        #expect(await engine.status() == .notSignedIn)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("an API-key account is refused: Glint never bills per token")
    func apiKeyAccount() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.account = .apiKey
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let error = try #require(await collect(await engine.start(CodexTestbed.request(system: "System A"))).last?.error)
        #expect(error.kind == .invariantFailed)
        #expect(error.message.contains("API key"))
        // The account gates only turn/start (XR-22): the checking thread ran
        // on Glint's own prompt, and nothing of the user's went with it.
        #expect(host.last?.methods.contains("turn/start") == false)
        #expect(!sent("System A", to: host.last))
        guard case let .error(message) = await engine.status() else {
            Issue.record("an API-key account read as something other than a problem")
            return
        }
        #expect(message.contains("API key"))
        await engine.shutdown()
        await conforms(host)
    }
}

// MARK: - Turns

@Suite("codex engine: turns", .timeLimit(.minutes(5)))
struct CodexTurnTests {
    @Test("a turn streams the answer and ends done, with its usage")
    func aTurn() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText)))
        #expect(text(events) == CodexWireFixtures.answer)
        #expect(events.last?.usage == Usage(inputTokens: 812, outputTokens: 47, cacheReadTokens: 0))
        let process = try #require(host.last)
        let turn = try #require(process.request("turn/start")?["params"])
        #expect(turn["input"] == [["type": "text", "text": .string(userText)]])
        #expect(turn["threadId"] == "thread-1")
        #expect(turn["effort"] == "low")
        await engine.shutdown()
        await conforms(host)
    }

    @Test("effort is mapped onto the model's own levels: max on a model that stops at xhigh is xhigh")
    func effortMapping() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        _ = await collect(await engine.start(CodexTestbed.request(model: "gpt-5.5", effort: .max)))
        #expect(host.last?.request("thread/start")?["params"]?["model"] == "gpt-5.5")
        #expect(host.last?.request("turn/start")?["params"]?["effort"] == "xhigh")
        // A follow-up keeps the thread's effort by sending none (it is sticky).
        _ = await collect(await engine.followUp(PromptBuilder.followUp(prompt: "shorter")))
        #expect(host.last?.request("turn/start", 1)?["params"]?["effort"] == nil)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("G12: a second turn while one is in flight is busy", .timeLimit(.minutes(5)))
    func busy() async {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .hold(lines: 5)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let first = await engine.start(CodexTestbed.request())
        let second = await collect(await engine.start(CodexTestbed.request()))
        #expect(second.count == 1 && second.first?.errorKind == .busy)
        await engine.shutdown()
        _ = await collect(first)
        await conforms(host)
    }

    @Test("G8: a message beginning with a slash is refused and never written", arguments: ["/clear", "  /model opus"])
    func slash(user: String) async {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request(user: user)))
        #expect(events.last?.errorKind == .invariantFailed)
        #expect(host.launches.isEmpty, "refused before anything was spawned")
        await conforms(host)
    }

    @Test("deltas and turn/started before turn/start's answer are this turn's (case a)")
    func deltasBeforeTheAnswer() async {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .deltasBeforeResponse
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a dropped thread's late events, and a finished turn's, never reach the live turn (case d)",
          .timeLimit(.minutes(5)))
    func lateEvents() async {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .lateEventsFirst
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(text(events) == CodexWireFixtures.answer, "no stale delta, and no turn taken over by one")
        #expect(events.last?.isDone == true)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("another thread's delta mid-turn is not this turn's, even under the same turn id")
    func otherThreadMidTurn() async {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .otherThreadMidTurn
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(text(events) == CodexWireFixtures.answer)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a turn the server reports interrupted, unasked, ends done with what it said (G5)")
    func interruptedByTheServer() async {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .notification(
            #"{"method":"turn/completed","params":{"threadId":"@THREAD_ID@","turn":{"id":"@TURN_ID@","items":[],"status":"interrupted"}}}"#
        )
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.isDone == true)
        #expect(text(events).isEmpty, "it ended before any delta")
        #expect(host.last?.isRunning == true)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("reasoning and other notifications are never the answer")
    func reasoningIsNotTheAnswer() async {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .notification(
            #"{"method":"item/reasoning/textDelta","params":{"delta":"secret thoughts","itemId":"r","threadId":"@THREAD_ID@","turnId":"@TURN_ID@","contentIndex":0}}"#
        )
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a rate-limited turn carries the reset time of the spent window, and the meter hears the limit")
    func rateLimited() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .rateLimited
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let meter = engine.usageUpdates
        let events = await collect(await engine.start(CodexTestbed.request()))
        let error = try #require(events.last?.error)
        #expect(error.kind == .rateLimit)
        #expect(error.resetAt == Date(timeIntervalSince1970: 1_791_248_400))
        var heard: UsageSnapshot?
        for await snapshot in meter {
            heard = snapshot
            break
        }
        #expect(heard?.isAtLimit == true)
        #expect(heard?.primary?.usedFraction == 1)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a follow-up continues the same thread, on the same process")
    func followUp() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        _ = await collect(await engine.start(CodexTestbed.request()))
        let more = await collect(await engine.followUp(PromptBuilder.followUp(prompt: "shorter")))
        #expect(text(more) == CodexWireFixtures.answer)
        let process = try #require(host.last)
        #expect(process.methods.filter { $0 == "thread/start" }.count == 1)
        #expect(process.request("turn/start", 1)?["params"]?["threadId"] == "thread-1")
        #expect(host.launches.count == 1)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a follow-up with no conversation says so and sends nothing")
    func followUpWithNothingToFollow() async {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.followUp(PromptBuilder.followUp(prompt: "shorter")))
        #expect(events.last?.errorKind == .processDied)
        #expect(host.launches.isEmpty)
        await conforms(host)
    }
}

// MARK: - G7: one thread per conversation

@Suite("codex engine: conversations (G7)", .timeLimit(.minutes(5)))
struct CodexConversationTests {
    @Test("endSession drops the thread after the turn, and the next conversation is a new thread with no memory")
    func endSession() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        _ = await collect(await engine.start(CodexTestbed.request()))
        await engine.endSession()
        let process = try #require(host.last)
        #expect(process.request("thread/unsubscribe")?["params"] == ["threadId": "thread-1"])

        // A follow-up after the reset has nothing to follow.
        let refused = await collect(await engine.followUp(PromptBuilder.followUp(prompt: "shorter")))
        #expect(refused.last?.errorKind == .processDied)

        _ = await collect(await engine.start(CodexTestbed.request()))
        #expect(process.request("thread/start", 1) != nil, "a new thread, not the old one")
        #expect(process.request("turn/start", 1)?["params"]?["threadId"] == "thread-2")
        #expect(host.launches.count == 1, "on the same process")
        await engine.shutdown()
        await conforms(host)
    }

    @Test("endSession during a live turn waits for its end — the unsubscribe never lands inside it",
          .timeLimit(.minutes(5)))
    func resetAfterTheTurn() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .hold(lines: 5)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let stream = await engine.start(CodexTestbed.request())
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("turn/start") })
        await engine.endSession()
        let events = await consumer.value
        #expect(events.last?.isDone == true)
        let methods = process.methods
        let interrupt = try #require(methods.firstIndex(of: "turn/interrupt"))
        let unsubscribe = try #require(methods.firstIndex(of: "thread/unsubscribe"))
        #expect(interrupt < unsubscribe, "the turn ends first (G7)")
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a new system prompt or model is a new thread on the same process")
    func sessionLevelFields() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        _ = await collect(await engine.start(CodexTestbed.request(system: "System A")))
        _ = await collect(await engine.start(CodexTestbed.request(system: "System A")))
        let process = try #require(host.last)
        // The checking thread on Glint's own prompt, then System A's (XR-22).
        #expect(process.methods.filter { $0 == "thread/start" }.count == 2, "the same request reuses the thread")
        #expect(process.request("thread/start", 1)?["params"]?["developerInstructions"] == "System A")
        _ = await collect(await engine.start(CodexTestbed.request(system: "System B")))
        #expect(process.request("thread/start", 2)?["params"]?["developerInstructions"] == "System B")
        _ = await collect(await engine.start(CodexTestbed.request(system: "System B", model: "gpt-5.5")))
        #expect(process.request("thread/start", 3)?["params"]?["model"] == "gpt-5.5")
        // Each new thread drops the one before it, the checking one too.
        #expect(process.methods.filter { $0 == "thread/unsubscribe" }.count == 3)
        #expect(host.launches.count == 1)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a thread on a process spawned for a status runs the server checks again, however recent")
    func controlProcessChecksAgain() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        _ = await engine.status()
        let process = try #require(host.last)
        // A control spawn checks only its home and the policy (XR-17).
        #expect(process.methods == ["initialize", "configRequirements/read", "account/read"])
        // The review: the onboarding's polls kept this process alive, and
        // the first turn on it skipped the server checks it ran at spawn.
        _ = await collect(await engine.start(CodexTestbed.request()))
        #expect(host.launches.count == 1, "the control process became the warm one")
        #expect(process.methods.filter { $0 == "config/read" }.count == 1, "run by the thread, never by the spawn")
        #expect(process.methods.filter { $0 == "configRequirements/read" }.count == 2)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a later thread runs the server checks again: config edited since the spawn is caught")
    func laterThreadsAreChecked() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        _ = await collect(await engine.start(CodexTestbed.request()))
        await engine.endSession()
        guard let server = host.lastServer, let process = host.last else {
            Issue.record("nothing spawned")
            return
        }
        _ = server
        let before = process.methods.filter { $0 == "config/read" }.count
        _ = await collect(await engine.start(CodexTestbed.request()))
        #expect(process.methods.filter { $0 == "config/read" }.count == before + 1)
        await engine.shutdown()
        await conforms(host)
    }
}

// MARK: - G5, G6: interrupt and death

@Suite("codex engine: interrupt and death (G5, G6)", .timeLimit(.minutes(5)))
struct CodexInterruptTests {
    @Test("an interrupt is turn/interrupt with the thread and the turn; the turn ends done and the process stays")
    func interrupt() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .hold(lines: 6)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let stream = await engine.start(CodexTestbed.request())
        var events: [EngineEvent] = []
        for try await event in stream {
            events.append(event)
            if case .textDelta = event, events.count == 1 { await engine.interrupt() }
        }
        #expect(events.last?.isDone == true)
        let process = try #require(host.last)
        #expect(process.request("turn/interrupt")?["params"] == ["threadId": "thread-1", "turnId": "turn-1"])
        #expect(process.isRunning, "an interrupt the server answers keeps the warm process")
        await engine.shutdown()
        await conforms(host)
    }

    @Test("an interrupt the server never completes ends the turn done and the process with it",
          .timeLimit(.minutes(5)))
    func interruptWithNoCompletion() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .hold(lines: 6)
        behaviour.interruptCompletes = false
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let stream = await engine.start(CodexTestbed.request())
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.written.contains { $0.contains("\"turn/start\"") } })
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.liveTurnID != nil && process.isRunning })
        await engine.interrupt()
        let events = await consumer.value
        #expect(events.last?.isDone == true)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning })
        // The next turn respawns.
        host.behaviour = .standard
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        #expect(host.launches.count == 2)
        await conforms(host)
    }

    @Test("an interrupt before the turn is named waits for its id; none coming, the process ends",
          .timeLimit(.minutes(5)))
    func interruptBeforeTheTurnIsNamed() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.unanswered = ["turn/start"]
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host, turnStartTimeout: .seconds(600))
        let stream = await engine.start(CodexTestbed.request())
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("turn/start") })
        await engine.interrupt()
        let events = await consumer.value
        #expect(events.last?.isDone == true)
        #expect(!process.methods.contains("turn/interrupt"), "there was no turn id to name")
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning })
        await conforms(host)
    }

    @Test("a consumer that walks away reaches the interrupt (G6)", .timeLimit(.minutes(5)))
    func abandoning() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .hold(lines: 6)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let stream = await engine.start(CodexTestbed.request())
        let firstDelta = AsyncStream<Void>.makeStream()
        let consumer = Task {
            for try await event in stream { if case .textDelta = event { firstDelta.continuation.yield() } }
        }
        for await _ in firstDelta.stream { break }
        consumer.cancel()
        _ = await consumer.result
        let process = try #require(host.last)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("turn/interrupt") })
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a process that dies mid-turn ends the stream, and the next turn starts a fresh one",
          .timeLimit(.minutes(5)))
    func death() async {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .dieMidTurn(lines: 6)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.errorKind == .processDied)
        host.behaviour = .standard
        let next = await collect(await engine.start(CodexTestbed.request()))
        #expect(text(next) == CodexWireFixtures.answer)
        #expect(host.launches.count == 2)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a turn the server never accepts is an error, not a hang, and the process goes", .timeLimit(.minutes(5)))
    func unacceptedTurn() async {
        var behaviour = CodexBehaviour.standard
        behaviour.unanswered = ["turn/start"]
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host, turnStartTimeout: .milliseconds(200))
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.errorKind == .processDied)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { host.last?.isRunning == false })
        await conforms(host)
    }

    @Test("a turn/start the server refuses is Codex changed, and the process is kept")
    func refusedTurn() async {
        var behaviour = CodexBehaviour.standard
        behaviour.refused = ["turn/start": -32602]
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.errorKind == .cliChanged)
        #expect(host.last?.isRunning == true)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a pre-flight the server never answers is an error, not a hang", .timeLimit(.minutes(5)))
    func silentPreflight() async {
        var behaviour = CodexBehaviour.standard
        behaviour.unanswered = ["config/read"]
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host, requestTimeout: .milliseconds(200))
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.errorKind == .processDied)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { host.last?.isRunning == false })
        #expect(host.last?.methods.contains("turn/start") == false)
        await conforms(host)
    }

    @Test("shutting down during the pre-flight spawns nothing after, and the turn ends", .timeLimit(.minutes(5)))
    func shutdownDuringPreflight() async throws {
        let host = FakeCodexHost()
        host.holdsAnswers = true
        let engine = CodexTestbed.engine(host)
        let stream = await engine.start(CodexTestbed.request())
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("initialize") })
        await engine.shutdown()
        let events = await consumer.value
        // Never written, so it just ends (the core's `interrupt`); G5 is
        // that it ends at all.
        #expect(events.last?.isDone == true)
        #expect(!process.methods.contains("turn/start"))
        process.release()
        try await Task.sleep(for: .milliseconds(100))
        #expect(host.launches.count == 1, "nothing spawned after shutdown")
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning })
        await conforms(host)
    }
}

// MARK: - T19 layer 4: tripwires

@Suite("codex engine: tripwires (THREAT-MODEL T19)", .timeLimit(.minutes(5)))
struct CodexTripwireTests {
    static let toolItems = ["commandExecution", "fileChange", "mcpToolCall", "dynamicToolCall",
                            "collabAgentToolCall", "subAgentActivity", "webSearch", "imageView", "sleep",
                            "imageGeneration", "plan", "hookPrompt", "functionCallOutput", "enteredReviewMode",
                            "exitedReviewMode"]

    /// A tool is a tool in a plain answer, which pauses ChatGPT answers
    /// (`CodexPauseTests`); a plan, a sleep or a review's marker refuses the
    /// turn alone, as every item did before (XR-14).
    @Test("a tool item mid-turn ends the turn, refuses, and ends the process",
          .timeLimit(.minutes(5)), arguments: toolItems)
    func toolItem(type: String) async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .toolItem(type)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        try await tripped(events, host: host, kind: CodexStop.toolItemTypes.contains(type) ? .toolInAnswer : .invariantFailed)
        await conforms(host)
    }

    static let notifications = [
        #"{"method":"hook/started","params":{"threadId":"@THREAD_ID@","turnId":"@TURN_ID@","run":{}}}"#,
        #"{"method":"item/commandExecution/outputDelta","params":{"threadId":"@THREAD_ID@","turnId":"@TURN_ID@","itemId":"i","delta":"x"}}"#,
        #"{"method":"item/fileChange/outputDelta","params":{"threadId":"@THREAD_ID@","turnId":"@TURN_ID@","itemId":"i","delta":"x"}}"#,
        #"{"method":"item/mcpToolCall/progress","params":{"threadId":"@THREAD_ID@","turnId":"@TURN_ID@","itemId":"i","message":"x"}}"#,
        #"{"method":"turn/plan/updated","params":{"threadId":"@THREAD_ID@","turnId":"@TURN_ID@","plan":[]}}"#,
        #"{"method":"turn/diff/updated","params":{"threadId":"@THREAD_ID@","turnId":"@TURN_ID@","diff":""}}"#,
        #"{"method":"mcpServer/startupStatus/updated","params":{"name":"files","status":"starting"}}"#,
        #"{"method":"thread/status/changed","params":{"threadId":"@THREAD_ID@","status":{"type":"active","activeFlags":["waitingOnApproval"]}}}"#,
        #"{"method":"thread/status/changed","params":{"threadId":"@THREAD_ID@","status":{"type":"active","activeFlags":["waitingOnUserInput"]}}}"#,
        #"{"method":"remoteControl/status/changed","params":{"status":"connected","serverName":"s","installationId":"i"}}"#,
        #"{"method":"item/completed","params":{"threadId":"@THREAD_ID@","turnId":"@TURN_ID@","completedAtMs":1,"item":{"type":"webSearch","id":"w","query":"q"}}}"#,
    ] + settingsAndEnvironment

    /// m4-protocol §7.1 and §7.4: a thread's settings leaving what
    /// `thread/start` set, and a thread connected somewhere other than this
    /// Mac. Each was ignored before (the 2026-10-06 review).
    static let settingsAndEnvironment = [
        settings(sandbox: #"{"type":"dangerFullAccess"}"#),
        settings(sandbox: #"{"type":"readOnly","networkAccess":true}"#),
        settings(policy: "never"),
        settings(reviewer: "auto_review"),
        settings(cwd: "/Users/tester"),
        #"{"method":"thread/environment/connected","params":{"threadId":"@THREAD_ID@","environmentId":"remote-1"}}"#,
    ]

    /// What leaves a turn alone: settings as Glint set them (an effort moved
    /// with its own `turn/start`), the local environment, a disconnection.
    static let harmless = [
        settings(extra: #","effort":"low""#),
        #"{"method":"thread/environment/connected","params":{"threadId":"@THREAD_ID@","environmentId":"local"}}"#,
        #"{"method":"thread/environment/disconnected","params":{"threadId":"@THREAD_ID@","environmentId":"remote-1"}}"#,
    ]

    static func settings(sandbox: String = #"{"type":"readOnly","networkAccess":false}"#,
                         policy: String = "untrusted", reviewer: String = "user", cwd: String = "@CWD@",
                         extra: String = "") -> String
    {
        #"{"method":"thread/settings/updated","params":{"threadId":"@THREAD_ID@","threadSettings":{"#
            + #""approvalPolicy":"\#(policy)","approvalsReviewer":"\#(reviewer)","#
            + #""collaborationMode":{"mode":"default","settings":{"model":"@MODEL@"}},"cwd":"\#(cwd)","#
            + #""model":"@MODEL@","modelProvider":"openai","sandboxPolicy":\#(sandbox)\#(extra)}}}"#
    }

    @Test("the notifications these tests send conform to the pinned schema, so a trip is the check's, not drift's")
    func linesConform() async {
        let values = ["THREAD_ID": "thread-1", "TURN_ID": "turn-1", "CWD": "/tmp/glint-cwd", "MODEL": "gpt-6-astra"]
        for line in Self.settingsAndEnvironment + Self.harmless + [Self.appListUpdated, Self.skillsChanged] {
            let filled = CodexWireFixtures.filled(line, values)
            #expect(await CodexConformance.inboundNotification(filled) == [], "\(filled.prefix(90))")
        }
    }

    @Test("settings as Glint set them, the local environment and a disconnection leave the turn alone",
          .timeLimit(.minutes(5)), arguments: harmless)
    func harmlessNotification(line: String) async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .notification(line)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true)
        #expect(host.last?.isRunning == true)
        await engine.shutdown()
        await conforms(host)
    }

    static let appListUpdated =
        #"{"method":"app/list/updated","params":{"data":[{"id":"connector","name":"Connector","isEnabled":true}]}}"#
    static let skillsChanged = #"{"method":"skills/changed","params":{}}"#

    /// `app/list/updated` and `skills/changed` mid-turn run their check again
    /// on the live server (m4-protocol §7.3): an app or a skill enabled since
    /// the pre-flight trips; none leaves the turn alone.
    @Test("an app list or skills change mid-turn is checked again; something enabled since trips",
          .timeLimit(.minutes(5)), arguments: [true, false])
    func recheckedMidTurn(enabledSince: Bool) async throws {
        for (line, method) in [(Self.appListUpdated, "app/installed"), (Self.skillsChanged, "skills/list")] {
            var behaviour = CodexBehaviour.standard
            behaviour.turn = .hold(lines: 1)
            if enabledSince {
                if method == "app/installed" { behaviour.appFromCall = 2 } else { behaviour.skillFromCall = 2 }
            }
            let host = FakeCodexHost(behaviour)
            let engine = CodexTestbed.engine(host)
            let stream = await engine.start(CodexTestbed.request())
            let consumer = Task { await collect(stream) }
            let process = try #require(await host.first())
            #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.liveTurnID != nil && process.methods.contains("turn/start") })
            process.emit(line)
            #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.rechecksRun == 1 }, "\(method) was not run again")
            #expect(process.methods.filter { $0 == method }.count == 2, "\(method)")
            if enabledSince {
                // Waited on, not awaited: the turn is held, so an engine that
                // did not trip would hold `consumer.value` past the time
                // limit, which does not cancel an unstructured task (found
                // by the mutation that ignored `app/list/updated`).
                let ended = await ClaudeTestbed.until(CodexTestbed.wait) { await engine.hasTurnInFlight == false }
                #expect(ended, "\(method): something enabled since did not end the turn")
                if !ended { await engine.shutdown() }
                // An app is a safety refusal; a skill that is not Codex's own,
                // Codex changed (§5.7).
                try await tripped(await consumer.value, host: host,
                                  kind: method == "skills/list" ? .cliChanged : .invariantFailed)
            } else {
                #expect(await engine.hasTurnInFlight, "\(method): nothing enabled, the turn goes on")
                #expect(process.isRunning)
                await engine.interrupt()
                #expect(await consumer.value.last?.isDone == true)
                await engine.shutdown()
            }
            await conforms(host)
        }
    }

    /// `configWarning` is checked again, not refused, since 2026-11-26
    /// (XR-15, `CodexConfigWarningTests`).
    @Test("a hook, tool, approval or MCP notification mid-turn trips the same way",
          .timeLimit(.minutes(5)), arguments: notifications)
    func notification(line: String) async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .notification(line)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        try await tripped(events, host: host, kind: line.contains(#""type":"webSearch""#) ? .toolInAnswer : .invariantFailed)
        await conforms(host)
    }

    @Test("each server request is answered exactly once with its denial — never an approval — and trips",
          .timeLimit(.minutes(5)), arguments: CodexConformance.answerSchemas.keys.sorted())
    func serverRequest(method: String) async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .serverRequest(method)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        try await tripped(events, host: host)
        let process = try #require(host.last)
        let answers = process.answers(to: "srv-1")
        #expect(answers.count == 1, "exactly once")
        let expected = CodexProtocol.answer(JSONRPCRequest(id: .string("srv-1"), method: method))
        switch expected {
        case let .result(result): #expect(answers.first?["result"] == result)
        case let .error(error): #expect(answers.first?["error"]?["code"]?.intValue == error.code)
        }
        for word in ["accept", "approved", "acceptForSession"] {
            #expect(!(process.written.contains { $0.contains("\"\(word)") }), "never \(word)")
        }
        await conforms(host)
    }

    @Test("a request the connection could not read is a tripwire too", .timeLimit(.minutes(5)))
    func unreadableRequest() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .notification(#"{"id":null,"method":"item/commandExecution/requestApproval","params":{}}"#)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        try await tripped(events, host: host)
        await conforms(host)
    }

    @Test("a line that is not JSON ends the turn as Codex changed, and the process", .timeLimit(.minutes(5)))
    func drift() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .notification("{not json")
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        // Never "needs an update · How to update": the update is Glint's.
        #expect(events.last?.errorKind == .cliChanged)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { host.last?.isRunning == false })
        await conforms(host)
    }

    @Test("a turn failed by a sandbox error is a tripwire: something tried to run", .timeLimit(.minutes(5)))
    func sandboxError() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .notification(
            #"{"method":"turn/completed","params":{"threadId":"@THREAD_ID@","turn":{"id":"@TURN_ID@","items":[],"status":"failed","error":{"message":"denied","codexErrorInfo":"sandboxError"}}}}"#
        )
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        try await tripped(events, host: host)
        await conforms(host)
    }

    /// A turn Glint asked to stop ends `.done` whatever it says — except
    /// tool evidence. The Coordinator's 20 s watchdog interrupts a stalled
    /// turn, and a stall is what something trying to run looks like, so the
    /// sandbox error that ends it is the case the tripwire is for (the M4
    /// review: it ended `.done`, kept the process and sent the next turn to
    /// the same server).
    @Test("a sandbox error ending a turn Glint interrupted still trips", .timeLimit(.minutes(5)))
    func sandboxErrorAfterGlintsInterrupt() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .hold(lines: 1)
        behaviour.interruptCompletes = false
        let host = FakeCodexHost(behaviour)
        // The receipt waits never time out on their own: the completion
        // below, not a timer, is what ends the turn.
        let timers = ManualTimers()
        let engine = CodexTestbed.engine(host, turnWaitTimers: timers, clock: TestClock())
        let stream = await engine.start(CodexTestbed.request())
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("turn/start") })
        let interrupting = Task { await engine.interrupt() }
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("turn/interrupt") })
        process.emit(#"{"method":"turn/completed","params":{"threadId":"thread-1","turn":{"id":"turn-1","items":[],"status":"failed","error":{"message":"denied","codexErrorInfo":"sandboxError"}}}}"#)
        await interrupting.value
        try await tripped(await consumer.value, host: host)
        // The refusal is set: the status answers with it, spawning nothing.
        #expect(await engine.status()
            == .error("ChatGPT engine needs attention: a turn failed with a sandbox error: something tried to run"))
        #expect(host.launches.count == 1)
        // The next turn goes to a fresh process, which passes.
        host.behaviour = .standard
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        #expect(host.launches.count == 2)
        timers.fireAll()
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a tripwire between turns refuses the next one until a respawn passes", .timeLimit(.minutes(5)))
    func betweenTurns() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        _ = await collect(await engine.start(CodexTestbed.request()))
        let process = try #require(host.last)
        process.emit(#"{"method":"mcpServer/startupStatus/updated","params":{"name":"files","status":"starting"}}"#)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning })
        // The status says so without a process to ask (`refusalHold`).
        #expect(await engine.status()
            == .error("ChatGPT engine needs attention: Codex reported mcpServer/startupStatus/updated"))
        #expect(host.launches.count == 1)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.isDone == true, "the respawn passed, and lifted the refusal")
        #expect(host.launches.count == 2)
        await engine.shutdown()
        await conforms(host)
    }

    /// The turn ended as an invariant failure with no text after the trip,
    /// and the process is gone — SIGTERM at once, without the quit grace.
    private func tripped(_ events: [EngineEvent], host: FakeCodexHost, kind: EngineError.Kind = .invariantFailed,
                         sourceLocation: SourceLocation = #_sourceLocation) async throws
    {
        let error = try #require(events.last?.error, sourceLocation: sourceLocation)
        #expect(error.kind == kind, sourceLocation: sourceLocation)
        #expect(error.message.hasPrefix(kind == .cliChanged ? "Codex changed: " : "ChatGPT engine needs attention: "),
                sourceLocation: sourceLocation)
        #expect(text(events).isEmpty, "the fakes trip before any delta", sourceLocation: sourceLocation)
        let process = try #require(host.last, sourceLocation: sourceLocation)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning }, sourceLocation: sourceLocation)
        // The fake exits when its input closes, so the quit ladder never
        // gets to a signal: this SIGTERM is the tripwire's own.
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.signals == [.terminate] }, "\(process.signals)",
                sourceLocation: sourceLocation)
    }
}

// MARK: - Status, models, the meter

@Suite("codex engine: status, models, usage", .timeLimit(.minutes(5)))
struct CodexControlTests {
    @Test("status is account/read, mapped: the email and plan of a ChatGPT account")
    func status() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        #expect(await engine.status() == .ready(Account(email: "owner@example.com", plan: "plus")))
        let process = try #require(host.last)
        // A control process checks its home and the policy, nothing more (XR-17).
        #expect(process.methods == ["initialize", "configRequirements/read", "account/read"])
        #expect(process.request("account/read")?["params"] == ["refreshToken": false])
        // A second status reuses the process.
        _ = await engine.status()
        #expect(host.launches.count == 1)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a process spawned only for control goes after its idle timeout; a turn makes it warm",
          .timeLimit(.minutes(5)))
    func controlTeardown() async throws {
        let host = FakeCodexHost()
        // Long enough that a busy Mac still reaches the turn below before the
        // second control process's timer fires: at 150 ms a full run could
        // tear it down first, and the turn then spawned a third.
        let engine = CodexTestbed.engine(host, controlIdleTeardown: .milliseconds(500))
        _ = await engine.status()
        let process = try #require(host.last)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning }, "the control process was not torn down")

        _ = await engine.status()
        let second = try #require(host.last)
        #expect(await engine.liveProcessIsWarm == false)
        _ = await collect(await engine.start(CodexTestbed.request()))
        #expect(await engine.liveProcessIsWarm == true, "a process a turn used is the warm one")
        // A status on the warm process does not put it back on the short
        // timeout.
        _ = await engine.status()
        #expect(await engine.liveProcessIsWarm == true)
        try await Task.sleep(for: .milliseconds(1_200))
        #expect(second.isRunning, "a warm process is kept for the long idle timeout")
        #expect(host.launches.count == 2)
        await engine.shutdown()
        await conforms(host)
    }

    /// A turn that finds Codex signed out leaves a process with nothing to
    /// keep warm, which `prepareSession` makes a control process and puts on
    /// the control teardown. The core's `finishTurn` then re-armed the warm
    /// one in the same slot, and the process stayed 30 minutes instead of 60
    /// seconds (the M4 review).
    @Test("a turn that finds Codex signed out leaves a control process, gone on the control timeout",
          .timeLimit(.minutes(5)))
    func signedOutTurnLeavesAControlProcess() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.account = .signedOut
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host, controlIdleTeardown: .milliseconds(150), idleTeardown: .seconds(600))
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.errorKind == .notSignedIn)
        // `nil` once it has gone already; never the warm one.
        #expect(await engine.liveProcessIsWarm != true)
        let process = try #require(host.last)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning },
                "kept on the warm process's idle timeout")
        #expect(host.launches.count == 1)
        await conforms(host)
    }

    /// The other half of the hook: a turn on the warm process re-arms the
    /// warm teardown, not the control one.
    @Test("a warm process goes on the warm idle timeout once its last turn ends", .timeLimit(.minutes(5)))
    func warmTeardownAfterATurn() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host, controlIdleTeardown: .seconds(600), idleTeardown: .seconds(1))
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        // A second turn at once, on the same process: its `begin` cancels
        // the teardown the spawn armed, so only one armed when a turn ends
        // can end the process.
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        #expect(host.launches.count == 1, "the second turn must run on the warm process")
        #expect(await engine.liveProcessIsWarm == true)
        let process = try #require(host.last)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning },
                "a warm process was never torn down after its last turn")
        await conforms(host)
    }

    @Test("models: every page, hidden ones dropped, the default marked, read once")
    func models() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.pagedModels = true
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let models = await engine.listModels()
        #expect(models.map(\.id) == ["gpt-6-astra", "gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna", "gpt-5.5"])
        #expect(models.filter(\.isDefault).map(\.id) == ["gpt-6-astra"])
        #expect(models.first?.displayName == "GPT-6-Astra")
        _ = await engine.listModels()
        #expect(host.last?.methods.filter { $0 == "model/list" }.count == 2, "two pages, once")
        await engine.shutdown()
        await conforms(host)
    }

    @Test("refreshUsage reads only on a running process — it never spawns one for the meter")
    func usage() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        await engine.refreshUsage()
        #expect(host.launches.isEmpty)

        await engine.warm()
        let meter = engine.usageUpdates
        await engine.refreshUsage()
        var heard: UsageSnapshot?
        for await snapshot in meter {
            heard = snapshot
            break
        }
        #expect(heard?.primary == UsageSnapshot.Window(usedFraction: 0.09, windowMinutes: 300,
                                                       resetsAt: Date(timeIntervalSince1970: 1_791_248_400)))
        #expect(heard?.secondary?.windowMinutes == 10080)
        #expect(heard?.usageAllowed == true)
        #expect(heard?.isAtLimit == false)
        #expect(host.last?.request("account/rateLimits/read")?["params"] == ["excludeResetCreditDetails": true])
        await engine.shutdown()
        await conforms(host)
    }
}

// MARK: - Sign-in (PLAN §4.4, THREAT-MODEL T6)

@Suite("codex engine: device-code sign-in", .timeLimit(.minutes(5)))
struct CodexSignInTests {
    @Test("the challenge, then the completion: the page and code Codex returned, checked")
    func completes() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.account = .signedOut
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let stream = await engine.beginSignIn(.deviceCode)
        var iterator = stream.makeAsyncIterator()
        let first = await iterator.next()
        let url = try #require(URL(string: CodexWireFixtures.verificationURL))
        #expect(first == .challenge(DeviceCodeChallenge(verificationURL: url, userCode: CodexWireFixtures.userCode)))
        let process = try #require(host.last)
        #expect(process.request("account/login/start")?["params"] == ["type": "chatgptDeviceCode"])
        #expect(!process.methods.contains("account/read"))
        host.lastServer?.completeLogin(process, success: true)
        #expect(await iterator.next() == .completed)
        #expect(await iterator.next() == nil)
        // Then the account is read — what status() asks next — for the log.
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("account/read") })
        await engine.shutdown()
        await conforms(host)
    }

    /// A completed sign-in clears the models with the account, so the first
    /// turn on the process it completed on reads them again, as after
    /// `account/updated` (MD-2): its effort is the user's. Mutation: leave
    /// `modelsRead` set in `signInCompleted` — no second `model/list`, and
    /// no effort.
    @Test("after a sign-in completes, the first turn on its process reads the models again and sends the effort",
          arguments: SignInMethod.allCases)
    func modelsAfterSignIn(method: SignInMethod) async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.account = .signedOut
        behaviour.login = .completes
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        #expect(await !engine.listModels().isEmpty)
        let process = try #require(host.last)
        var events: [SignInEvent] = []
        for await event in await engine.beginSignIn(method) { events.append(event) }
        #expect(events.last == .completed, "\(events)")
        #expect(await engine.models == nil)
        let turn = await collect(await engine.start(CodexTestbed.request(effort: .high)))
        #expect(turn.last?.isDone == true, "\(String(describing: turn.last))")
        #expect(host.launches.count == 1, "the turn ran on the process the sign-in completed on")
        #expect(process.methods.filter { $0 == "model/list" }.count == 2, "\(process.methods)")
        #expect(process.request("turn/start")?["params"]?["effort"] == "high")
        #expect(await engine.models != nil)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a sign-in that fails ends failed with the provider's reason")
    func fails() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.login = .fails("Access denied.")
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        var events: [SignInEvent] = []
        for await event in await engine.beginSignIn(.deviceCode) { events.append(event) }
        #expect(events.count == 2)
        #expect(events.last == .failed("Access denied."))
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a completion read before the start's answer still comes after the challenge, and ends the attempt",
          .timeLimit(.minutes(5)), arguments: 0 ..< 20)
    func completionBeforeTheAnswer(run _: Int) async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.login = .failsBeforeAnswer("Access denied.")
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let heard = SignInEvents()
        let reader = Task {
            for await event in await engine.beginSignIn(.deviceCode) { heard.append(event, to: 0) }
            heard.end(0)
        }
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { heard.ended(0) })
        let events = heard.events(0)
        #expect(events.count == 2 && events.last == .failed("Access denied."), "\(events)")
        if case .challenge = events.first {} else { Issue.record("no challenge first: \(events)") }
        #expect(host.last?.methods.contains("account/login/cancel") == false,
                "a login that ended on its own is not cancelled")
        reader.cancel()
        await engine.shutdown()
        await conforms(host)
    }

    @Test("cancelling ends the stream cancelled and tells Codex, with the login it started")
    func cancel() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let stream = await engine.beginSignIn(.deviceCode)
        await engine.cancelSignIn()
        var events: [SignInEvent] = []
        for await event in stream { events.append(event) }
        #expect(events.count == 2 && events.last == .cancelled)
        let process = try #require(host.last)
        #expect(process.request("account/login/cancel")?["params"] == ["loginId": .string(CodexWireFixtures.loginID)])
        // Its late completion does not end a newer attempt — not even while
        // the newer one's own id is unknown. The newer start's answer is
        // held, so the stale completion is read while it waits; the meter
        // push right behind the completion says when that has been handled
        // (events are handled in order).
        process.hold()
        let meter = engine.usageUpdates
        let newer = Task { await engine.beginSignIn(.deviceCode) }
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.filter { $0 == "account/login/start" }.count == 2 })
        process.emit(#"{"method":"account/login/completed","params":{"error":"cancelled","loginId":"\#(CodexWireFixtures.loginID)","success":false}}"#)
        process.emit(#"{"method":"account/rateLimits/updated","params":{"rateLimits":{"primary":{"usedPercent":33}}}}"#)
        for await snapshot in meter where snapshot.primary?.usedFraction == 0.33 { break }
        process.release()
        var later = await newer.value.makeAsyncIterator()
        let first = await later.next()
        guard case .challenge = first else {
            Issue.record("the newer attempt ended with \(String(describing: first))")
            return
        }
        await engine.cancelSignIn()
        #expect(await later.next() == .cancelled)
        await engine.shutdown()
        await conforms(host)
    }

    /// Typed, never a sentence of the engine's: the card says DESIGN §9.5's
    /// own words for it, and names the host only when the host is why and
    /// holds nothing of the code (`DeviceCodeChallenge.refusedHost`) — the
    /// owner reads it to widen the allow-list (M4 review, finding 9).
    @Test("a page off the allow-list is never shown: the sign-in ends rejected, naming the host only when it is why, and Codex is told to cancel it",
          arguments: [
              ("http://auth.openai.com/codex/device", nil),
              ("https://evil.example/device", "evil.example"),
              ("https://Evil.Example/device?user_code=ABCD-1234", "evil.example"),
              ("https://user@auth.openai.com/device", nil),
              ("https://abcd-1234.evil.example/device", nil),
          ] as [(String, String?)])
    func badPage(page: String, named: String?) async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.verificationURL = page
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        var events: [SignInEvent] = []
        for await event in await engine.beginSignIn(.deviceCode) { events.append(event) }
        #expect(events == [.rejectedPage(host: named)])
        #expect(host.last?.request("account/login/cancel") != nil)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("dropping the stream cancels the sign-in", .timeLimit(.minutes(5)))
    func dropped() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let consumer = Task {
            for await event in await engine.beginSignIn(.deviceCode) { _ = event }
        }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("account/login/start") })
        try await Task.sleep(for: .milliseconds(50))
        consumer.cancel()
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("account/login/cancel") })
        await engine.shutdown()
        await conforms(host)
    }

    /// Without a reason it can pass on, empty: "no reason given", which the
    /// card draws as its own `Sign-in didn't finish.` — the engine has no
    /// sentence of its own for it (M4 review, finding 9).
    @Test("a sign-in's failure never repeats the code or a link, and is empty without a reason to pass on")
    func signInFailure() {
        #expect(CodexEngine.signInFailure("Access denied.", code: "ABCD-1234") == "Access denied.")
        #expect(CodexEngine.signInFailure("Enter ABCD-1234 again", code: "ABCD-1234") == "")
        #expect(CodexEngine.signInFailure("See https://auth.openai.com/x", code: nil) == "")
        #expect(CodexEngine.signInFailure("See www.example.com", code: nil) == "")
        #expect(CodexEngine.signInFailure(nil, code: nil) == "")
        #expect(CodexEngine.signInFailure("", code: nil) == "")
        #expect(CodexEngine.signInFailure(String(repeating: "a", count: 201), code: nil) == "")
    }

    @Test("a completion without a reason ends failed with none, for the card's own words")
    func failsWithoutAReason() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        var iterator = await engine.beginSignIn(.deviceCode).makeAsyncIterator()
        guard case .challenge = await iterator.next() else {
            Issue.record("no challenge first")
            return
        }
        let process = try #require(host.last)
        host.lastServer?.completeLogin(process, success: false, error: nil)
        #expect(await iterator.next() == .failed(""))
        #expect(await iterator.next() == nil)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("two sign-ins begun at once: the later call's is the attempt, and the other ends cancelled, never left open",
          .timeLimit(.minutes(5)))
    func twoAtOnce() async throws {
        let host = FakeCodexHost()
        host.holdsAnswers = true
        let engine = CodexTestbed.engine(host)
        let first = Task { await engine.beginSignIn(.deviceCode) }
        let second = Task { await engine.beginSignIn(.deviceCode) }
        // Both have begun while the pre-flight is held: both wait for the
        // same process (CLAUDE.md pattern 5 — the interleaving the review
        // reproduced with two `async let`s).
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.signInCounter == 2 })
        let process = try #require(await host.first())
        process.release()
        let heard = SignInEvents()
        let readers = [await first.value, await second.value].enumerated().map { index, stream in
            Task {
                for await event in stream { heard.append(event, to: index) }
                heard.end(index)
            }
        }
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { heard.firstEvents.count == 2 },
                "a stream heard nothing: \(heard.firstEvents)")
        let events = heard.firstEvents
        #expect(events.filter { $0 == .cancelled }.count == 1, "\(events)")
        #expect(events.filter { if case .challenge = $0 { true } else { false } }.count == 1, "\(events)")
        let cancelled = heard.index(of: .cancelled)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { cancelled.map(heard.ended) == true },
                "the superseded stream never ended")
        #expect(process.methods.filter { $0 == "account/login/start" }.count == 1,
                "the superseded call never asked Codex for a code")
        await engine.cancelSignIn()
        for reader in readers { reader.cancel() }
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a cancel while the sign-in waits for its process ends it cancelled, and no code is asked for",
          .timeLimit(.minutes(5)))
    func cancelBeforeStarted() async throws {
        let host = FakeCodexHost()
        host.holdsAnswers = true
        let engine = CodexTestbed.engine(host)
        let beginning = Task { await engine.beginSignIn(.deviceCode) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("initialize") })
        await engine.cancelSignIn()
        process.release()
        let heard = SignInEvents()
        let reader = Task {
            for await event in await beginning.value { heard.append(event, to: 0) }
            heard.end(0)
        }
        // Waited on, not iterated to its end: a stream left open would hold
        // the test to its time limit.
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { heard.ended(0) }, "\(heard.firstEvents)")
        #expect(heard.firstEvents == [.cancelled])
        #expect(!process.methods.contains("account/login/start"))
        reader.cancel()
        await engine.shutdown()
        await conforms(host)
    }

    /// Typed, so the card says DESIGN §9.5's `Sign-in stopped before it
    /// finished.` rather than a sentence of the engine's (finding 9).
    @Test("the process ending ends the sign-in stopped", .timeLimit(.minutes(5)))
    func processEnds() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let stream = await engine.beginSignIn(.deviceCode)
        await engine.shutdown()
        var events: [SignInEvent] = []
        for await event in stream { events.append(event) }
        #expect(events.last == .stopped, "ended \(String(describing: events.last))")
        await conforms(host)
    }
}

// MARK: - Ordering (G7, CLAUDE.md pattern 5)

@Suite("codex engine: ordering", .timeLimit(.minutes(5)))
struct CodexOrderingTests {
    @Test("a warm and a turn together spawn once, and the turn is written after the whole pre-flight",
          .timeLimit(.minutes(5)))
    func warmAndTurnTogether() async throws {
        let host = FakeCodexHost()
        host.holdsAnswers = true
        let engine = CodexTestbed.engine(host)
        let warming = Task { await engine.warm() }
        let process = try #require(await host.first())
        let stream = await engine.start(CodexTestbed.request(system: PromptBuilder.systemPrompt()))
        let consumer = Task { await collect(stream) }
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("initialize") })
        process.release()
        await warming.value
        let events = await consumer.value
        #expect(text(events) == CodexWireFixtures.answer)
        #expect(host.launches.count == 1)
        let methods = process.methods
        #expect(methods == CodexTestbed.serverChecks + CodexTestbed.threadChecks + ["turn/start"],
                "one pre-flight, one thread — the warm one — then the turn")
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a turn abandoned while the pre-flight waits writes nothing, ever", .timeLimit(.minutes(5)))
    func abandonedBeforeWritten() async throws {
        let host = FakeCodexHost()
        host.holdsAnswers = true
        let engine = CodexTestbed.engine(host)
        let stream = await engine.start(CodexTestbed.request(user: userText))
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("initialize") })
        consumer.cancel()
        _ = await consumer.value
        // Never written, so the abandon ends it at once (the core's
        // `interrupt`): no turn/interrupt to send, no signal to a process
        // that knows nothing of it.
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.hasTurnInFlight == false })
        process.release()
        // The pre-flight goes on — it is the process's, not the turn's — and
        // nothing of the turn follows it.
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("plugin/installed") })
        try await Task.sleep(for: .milliseconds(100))
        #expect(!process.methods.contains("turn/start"))
        #expect(!process.methods.contains("turn/interrupt"))
        #expect(!sent("<selection>hi", to: process))
        #expect(process.signals.isEmpty)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a follow-up after the process died is refused: its conversation died with it", .timeLimit(.minutes(5)))
    func followUpAfterDeath() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        _ = await collect(await engine.start(CodexTestbed.request()))
        let process = try #require(host.last)
        process.exit(1)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.conversationCanContinue == false })
        let events = await collect(await engine.followUp(PromptBuilder.followUp(prompt: "shorter")))
        #expect(events.last?.errorKind == .processDied)
        #expect(host.launches.count == 1, "a follow-up never respawns")
        await conforms(host)
    }

    @Test("the server closing the thread mid-turn ends the turn, and the conversation", .timeLimit(.minutes(5)))
    func threadClosedMidTurn() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .hold(lines: 6)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let stream = await engine.start(CodexTestbed.request())
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("turn/start") })
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.liveTurnID != nil })
        process.emit(#"{"method":"thread/closed","params":{"threadId":"thread-1"}}"#)
        let events = await consumer.value
        #expect(events.last?.errorKind == .processDied)
        let refused = await collect(await engine.followUp(PromptBuilder.followUp(prompt: "shorter")))
        #expect(refused.last?.errorKind == .processDied)
        await engine.shutdown()
        await conforms(host)
    }

    /// A control spawn checks only its home and the policy (XR-17), so a
    /// server check is heard by the first thread; from then on the status
    /// re-checks the refusal and says so.
    @Test("a status after the pre-flight refuses says the engine needs attention")
    func statusOfARefusal() async {
        var behaviour = CodexBehaviour.standard
        behaviour.webSearch = "live"
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        #expect(await engine.status() == .ready(Account(email: "owner@example.com", plan: "plus")),
                "a control process asks only its home and the policy")
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.errorKind == .invariantFailed)
        #expect(await engine.status() == .error("ChatGPT engine needs attention: web search is not disabled"))
        #expect(await engine.listModels().isEmpty)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("while the pre-flight refuses, status answers from the refusal: one spawn per hold, not one per poll",
          .timeLimit(.minutes(5)))
    func refusalHoldsTheStatus() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.requirements = ["allowedWebSearchModes": ["live"]]
        let host = FakeCodexHost(behaviour)
        let clock = TestClock()
        let engine = CodexTestbed.engine(host, clock: clock)
        let refused = EngineStatus.error("ChatGPT engine needs attention: "
            + "a managed Codex policy is in force on this Mac, and it can override Glint's settings")
        // Choose your AI's poll, five times (the review: five processes).
        for _ in 0 ..< 5 { #expect(await engine.status() == refused) }
        #expect(host.launches.count == 1, "one process heard the refusal; the polls after it read it")
        // Polls queued together behind the refusing spawn do not spawn either.
        clock.advance(.seconds(31))
        async let first = engine.status()
        async let second = engine.status()
        #expect(await [first, second] == [refused, refused])
        #expect(host.launches.count == 2, "the hold over, the server is asked again — once")
        // A turn is never held: the user asked for it. An organisation's
        // policy is the managed words (§5.7).
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.errorKind == .managed)
        #expect(host.launches.count == 3)
        // Put right, the next poll after the hold finds it so, and a turn
        // that passes lifts the refusal.
        host.behaviour = .standard
        #expect(await engine.status() == refused, "still within the hold")
        clock.advance(.seconds(31))
        #expect(await engine.status() == .ready(Account(email: "owner@example.com", plan: "plus")))
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        #expect(host.launches.count == 4)
        await engine.shutdown()
        await conforms(host)
    }

    /// A refusal only a thread hears — a feature, an MCP server, an app,
    /// what `thread/start` reports — is not heard again by a control spawn,
    /// whose checks are the server's. So once the hold ran out the status
    /// read `.ready` while every turn was still refused, and an error row
    /// offered the switch to an engine that would refuse it (the M4 review).
    /// While a refusal stands, the control op runs the thread's checks too.
    @Test("a thread-level refusal outlasts its hold: the status still needs attention, one spawn per hold",
          .timeLimit(.minutes(5)))
    func threadLevelRefusalOutlastsItsHold() async throws {
        var behaviour = CodexBehaviour.standard
        // A flag Glint switches off, reported on: no learn can fix it.
        behaviour.enabledFeatures = ["view_image"]
        let host = FakeCodexHost(behaviour)
        let clock = TestClock()
        let engine = CodexTestbed.engine(host, clock: clock)
        let refused = EngineStatus.error("Codex changed: a Codex feature Glint does not allow is enabled (view_image)")
        let first = await collect(await engine.start(CodexTestbed.request(user: userText)))
        #expect(first.last?.errorKind == .cliChanged)
        #expect(await engine.status() == refused, "within the hold")
        #expect(host.launches.count == 1)
        for hold in 2 ... 3 {
            clock.advance(.seconds(31))
            #expect(await engine.status() == refused, "hold \(hold): still refused")
            #expect(await engine.status() == refused, "hold \(hold): the next poll reads the new hold")
            #expect(host.launches.count == hold, "one spawn per hold")
            // The control spawn's own checks (XR-17), then the server's and
            // the thread's, up to the one that refuses; never a turn, and
            // never the account, which comes after the thread (XR-22).
            let process = try #require(host.last)
            #expect(process.methods == ["initialize", "configRequirements/read", "configRequirements/read",
                                        "config/read", "skills/list", "hooks/list", "plugin/installed", "model/list",
                                        "thread/start", "experimentalFeature/list"], "hold \(hold)")
        }
        // The user's selection, not the tag: the checking thread's system
        // prompt names the tag.
        #expect(!host.processes.contains { sent("<selection>hi</selection>", to: $0) })

        // Put right: the first poll after the hold finds it so and lifts the
        // refusal; the thread that checked is not kept.
        host.behaviour = .standard
        clock.advance(.seconds(31))
        let ready = EngineStatus.ready(Account(email: "owner@example.com", plan: "plus"))
        #expect(await engine.status() == ready)
        #expect(await engine.status() == ready, "the live control process answers the next poll")
        #expect(host.launches.count == 4)
        let process = try #require(host.last)
        #expect(process.methods.contains("thread/unsubscribe"), "the checking thread was dropped")
        #expect(await engine.liveProcessIsWarm == false, "still a control process")
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        #expect(host.launches.count == 4)
        await engine.shutdown()
        await conforms(host)
    }

    /// Put right, but signed out meanwhile: every safety check passes, so
    /// the refusal lifts, and the account — asked last (XR-22) — reads as
    /// signed out, the card's sign-in case, not as a problem.
    @Test("a refusal checked again on a signed-out Codex reads as not signed in", .timeLimit(.minutes(5)))
    func refusalRecheckedSignedOut() async throws {
        var behaviour = CodexBehaviour.standard
        // A flag Glint switches off, reported on: no learn can fix it.
        behaviour.enabledFeatures = ["view_image"]
        let host = FakeCodexHost(behaviour)
        let clock = TestClock()
        let engine = CodexTestbed.engine(host, clock: clock)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.errorKind == .cliChanged)
        var signedOut = CodexBehaviour.standard
        signedOut.account = .signedOut
        host.behaviour = signedOut
        clock.advance(.seconds(31))
        #expect(await engine.status() == .notSignedIn)
        #expect(await engine.status() == .notSignedIn)
        #expect(host.launches.count == 2)
        await engine.shutdown()
        await conforms(host)
    }

    /// A refusal is heard again before the account is asked (XR-22), so a
    /// signed-out Codex whose flag is still on reads as refused, never as
    /// "sign in". The user can still sign in — a sign-in needs only a
    /// control process (XR-17), on which a refusal is never re-checked under
    /// it — and the status then re-checks that very process and says the
    /// refusal again: never `.ready` while every turn is refused (the third
    /// M4 review). Mutation: let the status read the account of a live
    /// process while a refusal stands — the status after the sign-in reads
    /// `.ready`.
    @Test("a refusal re-checked while signed out is heard; a sign-in still runs, and the refusal outlasts it",
          .timeLimit(.minutes(5)))
    func refusalOutlastsASignInOnTheCheckingProcess() async throws {
        var behaviour = CodexBehaviour.standard
        // A flag Glint switches off, reported on: no learn can fix it.
        behaviour.enabledFeatures = ["view_image"]
        let host = FakeCodexHost(behaviour)
        let clock = TestClock()
        let engine = CodexTestbed.engine(host, clock: clock)
        let refused = EngineStatus.error("Codex changed: a Codex feature Glint does not allow is enabled (view_image)")
        #expect(await collect(await engine.start(CodexTestbed.request(user: userText))).last?.errorKind
            == .cliChanged)
        var signedOut = behaviour
        signedOut.account = .signedOut
        host.behaviour = signedOut
        clock.advance(.seconds(31))
        #expect(await engine.status() == refused, "the thread's checks come before the account")
        #expect(host.launches.count == 2)

        // The user signs in through Glint, within the hold: a control process.
        let signIn = await engine.beginSignIn(.deviceCode)
        var events: [SignInEvent] = []
        for await event in signIn {
            events.append(event)
            if case .challenge = event, let process = host.last {
                // Choose your AI polls the status meanwhile: the refusal is
                // its answer, and no re-check ends the sign-in's process
                // under the user. Mutation: drop that guard in
                // `ensureControl` — the sign-in ends `.stopped`.
                clock.advance(.seconds(31))
                #expect(await engine.status() == refused)
                #expect(process.isRunning)
                host.lastServer?.completeLogin(process, success: true)
            }
        }
        #expect(events.last == .completed)
        #expect(host.launches.count == 3, "a control process, spawned past the hold")
        let process = try #require(host.last)
        #expect(!process.methods.contains("thread/start"), "a sign-in runs no thread")
        // Codex stored the sign-in: a process spawned later reads it too.
        host.behaviour = behaviour

        clock.advance(.seconds(31))
        #expect(await engine.status() == refused, "signed in now, and still refused")
        #expect(host.launches.count == 3, "heard on the process that signed in")
        #expect(!process.isRunning, "the refusal ends it, as every refusal does")
        #expect(await engine.status() == refused, "a new hold")
        #expect(await collect(await engine.start(CodexTestbed.request(user: userText))).last?.errorKind
            == .cliChanged)
        #expect(!host.processes.contains { sent("<selection>hi</selection>", to: $0) })
        await engine.shutdown()
        await conforms(host)
    }

    @Test("an interrupt asked before the turn is named waits for the name, then names it (case b)",
          .timeLimit(.minutes(5)))
    func interruptWaitsForTheName() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.unanswered = ["turn/start"]
        let host = FakeCodexHost(behaviour)
        let timers = ManualTimers()
        let engine = CodexTestbed.engine(host, turnStartTimeout: .seconds(600), turnWaitTimers: timers)
        let stream = await engine.start(CodexTestbed.request())
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("turn/start") })
        let interrupting = Task { await engine.interrupt() }
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.serverTurnWaiterCount == 1 })
        // The answer to turn/start arrives only now, while rung 1 waits.
        let id = try #require(process.request("turn/start")?["id"])
        process.emit(try #require(JSONValue.object([
            "id": id, "result": ["turn": ["id": "turn-late", "items": [], "status": "inProgress"]],
        ]).encoded()))
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("turn/interrupt") })
        #expect(process.request("turn/interrupt")?["params"] == ["threadId": "thread-1", "turnId": "turn-late"])
        // Its end, as the server reports it.
        process.emit(#"{"method":"turn/completed","params":{"threadId":"thread-1","turn":{"id":"turn-late","items":[],"status":"interrupted"}}}"#)
        await interrupting.value
        #expect(await consumer.value.last?.isDone == true)
        #expect(process.isRunning)
        timers.fireAll()
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a completion right before the process exits is still the turn's end — the core hears of the exit after it",
          .timeLimit(.minutes(5)))
    func completionBeforeExit() async {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .answerThenExit
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true, "not .processDied: the completion came first")
        await conforms(host)
    }

    @Test("a process reaped before its last lines are read still ends its turn with them")
    func exitBeforeTheOutputDrains() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.turn = .hold(lines: 3)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let stream = await engine.start(CodexTestbed.request())
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        let server = try #require(host.lastServer)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("turn/start") })
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.liveTurnID != nil })
        process.markExited(0)
        // Time enough for an engine that took the exit for the end to end
        // the turn on it; this one must wait for the output.
        _ = await ClaudeTestbed.until(.milliseconds(300)) { await engine.hasTurnInFlight == false }
        for line in server.filled(Array(CodexWireFixtures.turn.dropFirst(3)), thread: "thread-1", turn: "turn-1") {
            process.emit(line)
        }
        process.closeOutput()
        let events = await consumer.value
        #expect(text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true, "not .processDied: the exit was heard before the lines were read")
        await conforms(host)
    }

    @Test("a sign-in under way pins the control process past its idle timeout", .timeLimit(.minutes(5)))
    func signInPinsTheProcess() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host, controlIdleTeardown: .milliseconds(150))
        let stream = await engine.beginSignIn(.deviceCode)
        let process = try #require(host.last)
        try await Task.sleep(for: .milliseconds(500))
        #expect(process.isRunning, "torn down under a sign-in")
        await engine.cancelSignIn()
        for await _ in stream {}
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning }, "kept after the sign-in ended")
        await conforms(host)
    }
}

/// What each of several sign-in streams has said, and whether it has ended.
final class SignInEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [Int: [SignInEvent]] = [:]
    private var ended: Set<Int> = []

    func append(_ event: SignInEvent, to index: Int) { lock.withLock { events[index, default: []].append(event) } }
    func end(_ index: Int) { lock.withLock { _ = ended.insert(index) } }
    func ended(_ index: Int) -> Bool { lock.withLock { ended.contains(index) } }

    /// Everything stream `index` said, in order.
    func events(_ index: Int) -> [SignInEvent] { lock.withLock { events[index] ?? [] } }

    /// Each stream's first event, by stream, for the streams that said one.
    var firstEvents: [SignInEvent] {
        lock.withLock { events.keys.sorted().compactMap { events[$0]?.first } }
    }

    /// The stream whose first event was `event`.
    func index(of event: SignInEvent) -> Int? {
        lock.withLock { events.first { $0.value.first == event }?.key }
    }
}

extension FakeCodexHost {
    /// The first process, once there is one.
    func first(within limit: Duration = CodexTestbed.wait) async -> FakeCodexProcess? {
        await ClaudeTestbed.until(limit) { !self.processes.isEmpty }
        return processes.first
    }
}
