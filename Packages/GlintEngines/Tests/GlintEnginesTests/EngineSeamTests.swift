//  EngineSeamTests.swift — the M5 seam every engine meets for voices: the
//  warm system prompt a voice prefers.
//
//  Lane S1 also pinned here that a screenshot was refused, closed, until the
//  engines could send one. Lane E sends it: a screenshot turn on both engines
//  and the fake, and the one refusal left — a model that cannot read images
//  — are pinned in `ImageInputTests`.

import Foundation
@testable import GlintCore
@testable import GlintEngines
import Testing

// MARK: - The warm system prompt

@Suite("the warm system prompt a voice prefers", .timeLimit(.minutes(1)))
struct WarmSystemPromptTests {
    /// The voice's system prompt is the warm process's, so its first turn
    /// pays no system-prompt change: the pre-flight's `/clear` is the only one.
    @Test func claudeWarmsWithThePreferredSystemPrompt() async throws {
        let host = FakeClaudeHost()
        let paths = ClaudeTestbed.paths()
        let engine = ClaudeTestbed.engine(host, paths: paths)
        await engine.preferSystemPrompt("V")
        await engine.warm()
        #expect(try String(contentsOf: paths.systemPrompt, encoding: .utf8) == "V")

        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request(system: "V")))
        #expect(events.last?.isDone == true)
        let process = try #require(host.last)
        #expect(process.userTexts.filter { $0 == ClaudeRecipe.clear }.count == 1, "only the pre-flight's /clear")
        #expect(host.launches.count == 1)
        await engine.shutdown()
    }

    /// The same on Codex, as the warm thread's `developerInstructions`: the
    /// first turn with the voice reuses that thread. A fresh process checks
    /// on a thread of Glint's own first, and starts the voice's once the
    /// account has passed (XR-22).
    @Test func codexStartsItsWarmThreadWithThePreferredSystemPrompt() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        await engine.preferSystemPrompt("V")
        await engine.warm()
        let process = try #require(host.last)
        #expect(process.request("thread/start", 0)?["params"]?["developerInstructions"]
            == .string(PromptBuilder.systemPrompt()))
        #expect(process.request("thread/start", 1)?["params"]?["developerInstructions"] == "V")

        let events = await ClaudeTestbed.collect(await engine.start(CodexTestbed.request(system: "V")))
        #expect(events.last?.isDone == true)
        #expect(process.methods.filter { $0 == "thread/start" }.count == 2, "the warm thread is the turn's")
        #expect(host.launches.count == 1)
        await engine.shutdown()
        await conforms(host)
    }

    /// The refusal re-check starts a thread of Glint's own, never with the
    /// user's voice in it: a voice cannot bend a check.
    @Test func codexRefusalRecheckKeepsTheDefaultSystemPrompt() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.enabledFeatures = ["view_image"]  // switched off, reported on
        let host = FakeCodexHost(behaviour)
        let clock = TestClock()
        let engine = CodexTestbed.engine(host, clock: clock)
        await engine.preferSystemPrompt("V")

        let refused = await ClaudeTestbed.collect(await engine.start(CodexTestbed.request()))
        #expect(refused.last?.errorKind == .cliChanged, "a flag still on: Codex changed")
        clock.advance(.seconds(31))
        _ = await engine.status()
        #expect(host.launches.count == 2, "the hold over, a control process checks again")
        let recheck = try #require(host.last?.request("thread/start")?["params"]?["developerInstructions"])
        #expect(recheck == .string(PromptBuilder.systemPrompt()))
        await engine.shutdown()
        await conforms(host)
    }

    /// `warm(model:system:)` — what `EngineRegistry.warmCurrent` [App] calls
    /// with the preference it stored when asked — hands both over on the
    /// engine's actor right before the warm they are for, so the warm process
    /// starts with them whatever else ran first (lane B's seam request, lead
    /// note 2). Without a system prompt the engine keeps its own. Mutations:
    /// warm before the preference; drop the system prompt.
    @Test func aWarmAskedWithAPreferenceSpawnsWithIt() async throws {
        let claudeHost = FakeClaudeHost()
        let paths = ClaudeTestbed.paths()
        let claude = ClaudeTestbed.engine(claudeHost, paths: paths)
        await claude.warm(model: "opus", system: "V")
        #expect(try String(contentsOf: paths.systemPrompt, encoding: .utf8) == "V")
        let arguments = try #require(claudeHost.launches.first?.arguments)
        let model = try #require(arguments.firstIndex(of: "--model"))
        #expect(arguments[model + 1] == "opus")
        #expect(claudeHost.launches.count == 1)
        await claude.shutdown()

        let unchangedPaths = ClaudeTestbed.paths()
        let unchanged = ClaudeTestbed.engine(FakeClaudeHost(), paths: unchangedPaths)
        await unchanged.warm(model: "sonnet", system: nil)
        #expect(try String(contentsOf: unchangedPaths.systemPrompt, encoding: .utf8) == PromptBuilder.systemPrompt())
        await unchanged.shutdown()

        let codexHost = FakeCodexHost()
        let codex = CodexTestbed.engine(codexHost)
        await codex.warm(model: Request.engineDefaultModel, system: "V")
        // After the checking thread on Glint's own prompt (XR-22).
        #expect(codexHost.last?.request("thread/start", 1)?["params"]?["developerInstructions"] == "V")
        await codex.shutdown()
        await conforms(codexHost)
    }

    /// A preference that lands **after** the warm — a voice picked while a
    /// process is warm, or a launch where the warm won the race (lane B's
    /// seam request) — still runs the turn on its own system prompt: the
    /// request carries it. Claude rewrites `system.md` and clears before the
    /// turn is written; Codex starts the turn's thread with it as
    /// `developerInstructions`. It costs the first turn one reset, never the
    /// voice. Mutations: a live Claude process keeps its system prompt; a
    /// Codex thread is reused whatever its instructions.
    @Test func aLatePreferenceStillRunsTheTurnOnItsOwnSystemPrompt() async throws {
        // Claude.
        let claudeHost = FakeClaudeHost()
        let paths = ClaudeTestbed.paths()
        let claude = ClaudeTestbed.engine(claudeHost, paths: paths)
        await claude.warm()
        #expect(try String(contentsOf: paths.systemPrompt, encoding: .utf8) == PromptBuilder.systemPrompt())
        await claude.preferSystemPrompt("V")
        let warm = try #require(claudeHost.last)
        let atTheTurn = SystemPromptsSeen()
        let behaviour = claudeHost.behaviour
        warm.onWrite = { process, written in
            // A user message that is not a local command is the turn.
            if case let .user(text) = written, !text.hasPrefix("/") {
                atTheTurn.append((try? String(contentsOf: paths.systemPrompt, encoding: .utf8)) ?? "unreadable")
            }
            behaviour.respond(process, written)
        }
        let claudeEvents = await ClaudeTestbed.collect(await claude.start(ClaudeTestbed.request(system: "V")))
        #expect(claudeEvents.last?.isDone == true)
        #expect(atTheTurn.values == ["V"], "system.md when the turn was written")
        #expect(warm.userTexts.filter { $0 == ClaudeRecipe.clear }.count == 2, "the pre-flight's and the change's")
        #expect(claudeHost.launches.count == 1, "the warm process is kept")
        await claude.shutdown()

        // Codex.
        let codexHost = FakeCodexHost()
        let codex = CodexTestbed.engine(codexHost)
        await codex.warm()
        let process = try #require(codexHost.last)
        #expect(process.request("thread/start")?["params"]?["developerInstructions"]
            == .string(PromptBuilder.systemPrompt()))
        await codex.preferSystemPrompt("V")
        let codexEvents = await ClaudeTestbed.collect(await codex.start(CodexTestbed.request(system: "V")))
        #expect(codexEvents.last?.isDone == true)
        #expect(process.request("thread/start", 1)?["params"]?["developerInstructions"] == "V")
        let methods = process.methods
        let secondThread = try #require(methods.indices.filter { methods[$0] == "thread/start" }.dropFirst().first)
        let turn = try #require(methods.firstIndex(of: "turn/start"))
        #expect(secondThread < turn, "the turn's thread was started before the turn: \(methods)")
        await codex.shutdown()
        await conforms(codexHost)
    }

    /// The self-test readies the engine for its own request, which carries
    /// Glint's default system prompt whatever the warm one is.
    @Test func theSelfTestRunsOnTheDefaultSystemPrompt() async throws {
        #expect(EngineSelfTest.request(model: "sonnet").system == PromptBuilder.systemPrompt())
        let host = FakeClaudeHost()
        let paths = ClaudeTestbed.paths()
        let engine = ClaudeTestbed.engine(host, paths: paths)
        await engine.preferSystemPrompt("V")
        _ = await EngineSelfTest.run(on: engine)
        #expect(try String(contentsOf: paths.systemPrompt, encoding: .utf8) == PromptBuilder.systemPrompt())
        await engine.shutdown()
    }
}

/// What `system.md` held each time a turn was written, from the fake's write
/// hook, which runs off the test's task.
private final class SystemPromptsSeen: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [String] = []

    func append(_ value: String) { lock.withLock { seen.append(value) } }
    var values: [String] { lock.withLock { seen } }
}
