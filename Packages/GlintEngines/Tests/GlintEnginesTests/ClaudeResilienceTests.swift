//  ClaudeResilienceTests.swift — `ClaudeCodeEngine` on a Claude Code it has
//  not seen, against the in-memory `claude` (lane A, 2026-11-27; the
//  resilience design's CR-1 to CR-17, §5.1, §5.4, §5.7).
//
//  The rules are `ClaudeLearnTests`'s; these run them on the engine and hold
//  the order that matters (CLAUDE.md pattern 5): nothing of the user's is
//  written to a process before its pre-flight `init` has passed, a learn
//  costs exactly one respawn, and a pause holds whatever a respawn reports.
//  `ClaudeProcessTests` runs the same shapes through real child processes.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("Claude read mode on a Claude Code Glint has not seen", .timeLimit(.minutes(1)))
struct ClaudeResilienceTests {
    /// The `--disallowedTools` a spawn passed.
    static func denied(_ spec: SpawnSpec?) -> [String] {
        guard let spec else { return [] }
        return Array(ClaudeBehaviour.disallowedTools(spec)).sorted()
    }

    // MARK: - CR-1: a leftover built-in tool

    /// A tool `--tools ""` left behind is learned off the pre-flight `init`,
    /// for that version: the process got `/clear` alone, one respawn denies
    /// the tool by its exact name after `mcp__*`, its `init` lists
    /// `tools: []`, and the turn answers there. `EndConversation` is learned
    /// like any other (the design's CR-1).
    @Test func aLeftoverToolIsLearnedAndDeniedByOneRespawn() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.leftoverTools = ["EndConversation"]
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let request = ClaudeTestbed.request()
        let events = await ClaudeTestbed.collect(await engine.start(request))

        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(events.last?.isDone == true)
        #expect(host.launches.count == 2, "one respawn, and only one")
        #expect(host.processes.first?.userTexts == [ClaudeRecipe.clear])
        #expect(host.last?.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user])
        #expect(Self.denied(host.launches.first) == ["mcp__*"])
        #expect(Self.denied(host.launches.last) == ["EndConversation", "mcp__*"])
        #expect(learn.learned(forCLIVersion: "2.1.278").tools == ["EndConversation"])
        #expect(await engine.builtInRespawns == 1)
        #expect(await engine.learnedToolsThisRun == ["EndConversation"])
    }

    /// The next launch over the same store denies it from its first spawn.
    @Test func aLearnedToolIsDeniedFromTheFirstSpawnNextTime() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.leftoverTools = ["EndConversation"]
        let learn = InMemoryClaudeLearnStore()
        await ClaudeTestbed.engine(FakeClaudeHost(behaviour), learnStore: learn).warm()

        let later = FakeClaudeHost(behaviour)
        let next = ClaudeTestbed.engine(later, learnStore: learn)
        let events = await ClaudeTestbed.collect(await next.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(later.launches.count == 1)
        #expect(Self.denied(later.launches.first) == ["EndConversation", "mcp__*"])
        #expect(await next.builtInRespawns == 0)
    }

    /// §5.1's mutation list: a third spawn on the same version does not
    /// respawn. A tool the deny rule does not remove is learned, the respawn
    /// still lists it — refused and marked unremovable — and the next turn on
    /// that version is refused by its one spawn, at once. Mutation: drop the
    /// stuck check in `ClaudeLearn.judge` — the second turn spawns twice.
    @Test func aToolTheDenyCannotRemoveIsMarkedAndNeverRespawnedFor() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.leftoverTools = ["EndConversation"]
        behaviour.stickyTools = true
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let first = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(first.count == 1 && first.first?.errorKind == .invariantFailed, "\(first)")
        #expect(host.launches.count == 2)
        #expect(learn.learned(forCLIVersion: "2.1.278").unremovable == ["EndConversation"])

        let second = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(second.count == 1 && second.first?.errorKind == .invariantFailed, "\(second)")
        #expect(host.launches.count == 3, "a third spawn on the same version respawned")
        #expect(host.processes.allSatisfy { $0.userTexts == [ClaudeRecipe.clear] && !$0.isRunning })
    }

    /// §5.1's mutation list: a second learn on the respawn. The respawn's
    /// `init` lists a new tool the first did not: refused, never learned —
    /// the respawn may not learn again. Mutation: pass `mayLearn: true` on
    /// the respawn — a third spawn — red.
    @Test func theRespawnMayNotLearnAgain() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.leftoverTools = ["EndConversation"]
        let host = FakeClaudeHost(behaviour)
        host.holdsAnswers = true
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let warm = Task { await engine.warm() }
        #expect(await ClaudeTestbed.until { host.processes.first?.userTexts == [ClaudeRecipe.clear] })
        // Every spawn after the first lists WebSearch too.
        host.holdsAnswers = false
        host.behaviour.leftoverTools = ["EndConversation", "WebSearch"]
        host.processes.first?.release()
        await warm.value
        #expect(host.launches.count == 2, "the respawn learned again")
        #expect(learn.learned(forCLIVersion: "2.1.278").tools == ["EndConversation"])
        #expect(await engine.lastWarmFailure?.kind == .invariantFailed)
    }

    /// §5.1's mutation list: a learn from a turn's own init. The pre-flight
    /// passes with no tool (since the fix round's READ-2b one with no `init`
    /// stops the spawn, so it can no longer be the way in); the turn's own
    /// `init` listing a leftover tool is refused, never learned, and nothing
    /// of it is shown.
    @Test func aTurnsOwnInitIsNeverLearnedFrom() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.leftoverTools = ["EndConversation"]
        behaviour.clearAnswer = [WireFixtures.clearResponse[0], WireFixtures.rewriteTurn[0], WireFixtures.clearResponse[1]]
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(events).isEmpty)
        #expect(events.last?.errorKind == .invariantFailed)
        #expect(host.launches.count == 1)
        #expect(learn.allLearnedTools().isEmpty)
        #expect(await engine.builtInListings == 0)
    }

    // MARK: - CR-4 with §5.1 a: a plugin and its own server

    /// A built-in plugin that brings its own server and tool: one report,
    /// one respawn with the plugin off — the server and tool go with it —
    /// and the same check passes.
    @Test func aPluginsOwnServerGoesWithItInOneRespawn() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.builtIns = ClaudeBuiltInPlugins.measured + ["cc-plugin-new@builtin"]
        behaviour.pluginsBringServers = true
        let host = FakeClaudeHost(behaviour)
        let plugins = InMemoryBuiltInPluginStore()
        let engine = ClaudeTestbed.engine(host, builtInPlugins: plugins)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(host.launches.count == 2)
        #expect(plugins.sources(forCLIVersion: "2.1.323") == ["cc-plugin-new@builtin"])
        #expect(host.processes.first?.userTexts == [ClaudeRecipe.clear])
    }

    /// §5.1's mutation list: an init with a plugin and a server learning,
    /// then refusing when the server is still listed. Mutation: pass G1 on
    /// the respawn when only servers remain — red.
    @Test func aServerThatOutlivesThePluginIsRefusedAfterTheRespawn() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.builtIns = ClaudeBuiltInPlugins.measured + ["cc-plugin-new@builtin"]
        behaviour.serverThatStays = true
        let host = FakeClaudeHost(behaviour)
        let plugins = InMemoryBuiltInPluginStore()
        let engine = ClaudeTestbed.engine(host, builtInPlugins: plugins)
        await engine.warm()
        #expect(host.launches.count == 2, "the plugin was not learned beside the server")
        #expect(plugins.sources(forCLIVersion: "2.1.323") == ["cc-plugin-new@builtin"])
        #expect(await engine.lastWarmFailure?.kind == .invariantFailed)
        #expect(host.processes.allSatisfy { $0.userTexts == [ClaudeRecipe.clear] })
    }

    // MARK: - CR-16: content blocks, and the pause (§5.4)

    /// A tool's block in a plain answer: refused in its own words, nothing
    /// of the turn shown, the process ended — and Claude answers paused for
    /// that version on this build. The next turn's pre-flight `init` passes
    /// every check and is still refused, before the user's text; a respawn
    /// does not lift it. Mutation: drop the pause check in `handleInit` —
    /// the second turn answers — red.
    @Test(arguments: ["tool_use", "server_tool_use", "mcp_tool_use", "web_search_tool_result"])
    func aToolBlockPausesClaudeAnswersForThatVersion(block: String) async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.turn = ClaudeBehaviour.turnWithBlock(block)
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(events).isEmpty, "a tool turn's text was shown")
        #expect(events.last?.errorKind == .toolInAnswer, "\(events)")
        #expect(learn.pause()?.cliVersion == "2.1.278")
        #expect(learn.pause()?.glintBuild == ClaudeTestbed.glintBuild)
        #expect(await ClaudeTestbed.until { host.processes.first?.isRunning == false })
        // Ended at once — SIGTERM, not the quit grace — so the less of what a
        // tool read reaches the model. Mutation: send it to the detached
        // session (nil by then) — red.
        #expect(host.processes.first?.signals.contains(.terminate) == true)

        host.behaviour = .standard
        let request = ClaudeTestbed.request(user: "Again.\n\n<selection>x</selection>")
        let again = await ClaudeTestbed.collect(await engine.start(request))
        #expect(again.count == 1 && again.first?.errorKind == .toolInAnswer, "\(again)")
        #expect(host.last?.userTexts == [ClaudeRecipe.clear], "the user's text reached a paused Claude Code")
        #expect(learn.pause() != nil, "a passing respawn lifted the pause")
    }

    /// Only in the whole message — no `content_block_start` — it trips all
    /// the same. Mutation: check only `content_block_start` — red.
    @Test func aToolBlockInTheWholeMessageAloneTrips() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.turn = ClaudeBehaviour.turnWithBlock("server_tool_use")
            .filter { !$0.contains(#""type":"content_block_start""#) }
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.last?.errorKind == .toolInAnswer, "\(events)")
        #expect(learn.pause() != nil)
    }

    /// A tool's result in the conversation's echo — a tool ran — pauses too.
    /// Mutation: `refuse` instead of `trip` for it — no pause — red.
    @Test func aToolsResultPausesToo() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.turn = [WireFixtures.rewriteTurn[0], ActWireFixtures.toolResult[0]]
            + Array(WireFixtures.rewriteTurn.suffix(1))
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(FakeClaudeHost(behaviour), learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.last?.errorKind == .toolInAnswer, "\(events)")
        #expect(learn.pause()?.cliVersion == "2.1.278")
    }

    /// The pause holds only for its version and build; the check that reads
    /// it never lifts it (lane C's R3 — not repeated here). A pause for
    /// another Claude Code version lets this one answer and stays in the
    /// store; another Glint build too. Mutation: clear the pause when it does
    /// not hold, as `CodexEngine.pausedStop` does — the store's pause is
    /// gone — red.
    @Test func aPauseIsNeverLiftedByTheCheckThatReadsIt() async {
        let learn = InMemoryClaudeLearnStore()
        let other = ClaudePause(reason: .toolInAnswer, cliVersion: "2.1.999", glintBuild: ClaudeTestbed.glintBuild,
                                since: Date())
        learn.setPause(other)
        let host = FakeClaudeHost()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(learn.pause() == other, "the check lifted a pause")

        let build = ClaudePause(reason: .toolInAnswer, cliVersion: "2.1.278", glintBuild: "0.9 (7)", since: Date())
        learn.setPause(build)
        let next = ClaudeTestbed.engine(FakeClaudeHost(), learnStore: learn)
        let more = await ClaudeTestbed.collect(await next.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(more) == WireFixtures.rewriteAnswer)
        #expect(learn.pause() == build)
    }

    /// A Claude Code that names no version, or one Glint cannot read, and
    /// uses a tool in a plain answer (the fix round's READ-4): the pause is
    /// kept under `ClaudePause.unnamedVersion`, so the next turn's pre-flight
    /// is refused before the user's text — once per such Claude Code and
    /// build, never once per turn. One that names a version is another
    /// Claude Code, and answers. Mutation: keep no pause without a readable
    /// version, as before — both rows red; check the pause against the raw
    /// `claude_code_version` — the second row red.
    @Test(arguments: [nil, "2.1.400 (beta)"] as [String?])
    func aToolInAnAnswerPausesAClaudeCodeThatNamedNoVersion(version: String?) async {
        let base = WireFixtures.rewriteTurn[0]
        let initLine = base.replacingOccurrences(
            of: #""claude_code_version":"2.1.278","#,
            with: version.map { #""claude_code_version":"\#($0)","# } ?? "")
        #expect(initLine != base)
        var behaviour = ClaudeBehaviour.standard
        behaviour.initLine = initLine
        behaviour.turn = [initLine] + Array(ClaudeBehaviour.turnWithBlock("server_tool_use").dropFirst())
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let request = ClaudeTestbed.request()
        let first = await ClaudeTestbed.collect(await engine.start(request))
        #expect(first.last?.errorKind == .toolInAnswer, "\(first)")
        #expect(learn.pause()?.cliVersion == ClaudePause.unnamedVersion)
        #expect(learn.pause()?.glintBuild == ClaudeTestbed.glintBuild)

        let second = await ClaudeTestbed.collect(await engine.start(request))
        #expect(second.count == 1 && second.first?.errorKind == .toolInAnswer, "\(second)")
        #expect(host.last?.userTexts == [ClaudeRecipe.clear], "the user's text reached a paused Claude Code")
        #expect(host.processes.filter { $0.userTexts.contains(request.user) }.count == 1)

        host.behaviour = .standard
        let named = await ClaudeTestbed.collect(await engine.start(request))
        #expect(ClaudeTestbed.text(named) == WireFixtures.rewriteAnswer, "\(named)")
        #expect(learn.pause()?.cliVersion == ClaudePause.unnamedVersion, "the check lifted the pause")
    }

    /// A pause holds even where the pre-flight brings no `init` to name the
    /// version: a Claude Code that names none proves no change.
    @Test func aPauseHoldsWhenThePreFlightNamesNoVersion() async {
        let learn = InMemoryClaudeLearnStore()
        learn.setPause(ClaudePause(reason: .toolInAnswer, cliVersion: "2.1.278", glintBuild: ClaudeTestbed.glintBuild,
                                   since: Date()))
        var behaviour = ClaudeBehaviour.standard
        behaviour.clearAnswer = [WireFixtures.clearResponse[0], WireFixtures.clearResponse[1]]
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.count == 1 && events.first?.errorKind == .toolInAnswer, "\(events)")
        #expect(host.last?.userTexts == [ClaudeRecipe.clear])
    }

    /// A block of a type Glint does not know refuses that turn in the changed
    /// words, and pauses nothing: the next turn answers. Mutation: treat it
    /// as a tool — the pause is recorded — red; as text — the turn is done.
    @Test func anUnknownBlockRefusesOneTurnAndPausesNothing() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.turn = ClaudeBehaviour.turnWithBlock("glint_fixture_block")
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(events).isEmpty)
        #expect(events.last?.errorKind == .cliChanged, "\(events)")
        #expect(learn.pause() == nil)

        host.behaviour = .standard
        let again = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(again) == WireFixtures.rewriteAnswer)
    }

    // MARK: - CR-17: hooks

    /// A hook's line on the pre-flight with no managed settings: refused
    /// before the user's text. With them, logged and accepted (T26).
    /// Mutation: ignore `hook_` lines — the first row answers — red; refuse
    /// them under managed settings too — the second row goes red.
    @Test(arguments: [false, true])
    func aHookLineRefusesUnlessManagedSettingsArePresent(managed: Bool) async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.clearAnswer = [WireFixtures.clearResponse[0], ClaudeBehaviour.hookLine, WireFixtures.rewriteTurn[0],
                                 WireFixtures.clearResponse[1]]
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host, managedPolicyPresent: managed)
        let request = ClaudeTestbed.request()
        let events = await ClaudeTestbed.collect(await engine.start(request))
        if managed {
            #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
            #expect(await engine.hookLinesUnderManagedSettings == 1)
        } else {
            #expect(events.count == 1 && events.first?.errorKind == .invariantFailed, "\(events)")
            #expect(host.last?.userTexts == [ClaudeRecipe.clear])
        }
    }

    // MARK: - CR-6: `/clear` answered by the model

    /// The model answers the pre-flight's `/clear`: Claude answers stop in
    /// the changed words, the process is ended as the model starts, nothing
    /// of its answer reaches the turn waiting on the chain, and the version
    /// is marked — the next spawn on it is ended at its `init`, before the
    /// model can answer the `/clear` again. Mutation: drop the
    /// `clearNotLocal` check in `handleInit` — the second spawn's `/clear` is
    /// answered by the model again (its deltas counted) — red.
    @Test func aClearTheModelAnswersStopsThatVersion() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.clearAnswer = WireFixtures.rewriteTurn
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.count == 1 && events.first?.errorKind == .cliChanged, "\(events)")
        #expect(learn.learned(forCLIVersion: "2.1.278").marks.contains(.clearNotLocal))

        // The next spawn: its init alone, then the model's turn is held back
        // — an engine that waited for it would see it.
        var held = ClaudeBehaviour.standard
        held.clearAnswer = [WireFixtures.rewriteTurn[0]]
        host.behaviour = held
        let again = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(again.count == 1 && again.first?.errorKind == .cliChanged, "\(again)")
        #expect(host.processes.allSatisfy { $0.userTexts == [ClaudeRecipe.clear] })
        #expect(await ClaudeTestbed.until { host.processes.allSatisfy { !$0.isRunning } })
    }

    // MARK: - CR-7: a reset with no `init`

    /// A reset's `/clear` answered locally with no `init` after it: the
    /// process is ended rather than kept unchecked, the version is marked,
    /// and from then on each conversation on it gets its own process — its
    /// pre-flight `init` checked before anything of the user's. Mutation:
    /// drop `resetBroughtNoInit` — the second turn runs on the unchecked
    /// conversation — red.
    @Test func aResetWithNoInitGivesEachConversationItsOwnProcess() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.laterClearAnswer = [WireFixtures.clearResponse[0], WireFixtures.clearResponse[1]]
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        await engine.endSession()
        #expect(learn.learned(forCLIVersion: "2.1.278").marks.contains(.freshProcessPerConversation))
        #expect(await ClaudeTestbed.until { host.processes.first?.isRunning == false })

        let second = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(second) == WireFixtures.rewriteAnswer)
        #expect(host.launches.count == 2)
        // The mark: the next reset ends the process without a `/clear`.
        await engine.endSession()
        #expect(host.last?.userTexts.filter { $0 == ClaudeRecipe.clear }.count == 1)
        #expect(await ClaudeTestbed.until { host.last?.isRunning == false })
    }

    /// The third reset path (the fix round's READ-6): `/config
    /// thinking=false` reaches the model, and the `/clear` that takes its
    /// answer out of the conversation comes back local with no `init`. The
    /// process is ended as the other two resets end it, the version is
    /// marked, and the turn is written only to its replacement — whose
    /// pre-flight `init` passed, and which is sent no `/config`. Mutation:
    /// return `.kept` there, as before — the turn goes into the unchecked
    /// conversation — red.
    @Test func aResetAfterTheThinkingSettingWithNoInitEndsTheProcess() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.configAnswer = WireFixtures.rewriteTurn
        behaviour.laterClearAnswer = [WireFixtures.clearResponse[0], WireFixtures.clearResponse[1]]
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let request = ClaudeTestbed.request()
        let events = await ClaudeTestbed.collect(await engine.start(request))
        #expect(host.launches.count == 2)
        #expect(host.processes.first?.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, ClaudeRecipe.clear],
                "\(host.processes.first?.userTexts ?? [])")
        #expect(host.last?.userTexts == [ClaudeRecipe.clear, request.user], "\(host.last?.userTexts ?? [])")
        #expect(learn.learned(forCLIVersion: "2.1.278").marks.contains(.freshProcessPerConversation))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer, "\(events)")
    }

    // MARK: - CR-8: stray lines

    /// A line that is not JSON, one with no `type` and a response nobody
    /// asked for, mid-turn: skipped and counted; the turn answers whole.
    /// Mutation: end the turn on them, as before lane A — red.
    @Test func strayLinesAreSkipped() async {
        var behaviour = ClaudeBehaviour.standard
        var turn = WireFixtures.rewriteTurn
        turn.insert(contentsOf: ["A newer Claude Code is available", #"{"note":"no type"}"#,
                                 #"{"type":"control_response","response":{"subtype":"later","request_id":"x"}}"#],
                    at: 5)
        behaviour.turn = turn
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(events.last?.isDone == true)
        #expect(await engine.toleratedLines == 3)
    }

    // MARK: - CR-8 in the pre-flight (the fix round's READ-1 and READ-2)

    /// The 2.1.278 `init`, listing `Bash`: what each shape below hides.
    static let toolInit = WireFixtures.rewriteTurn[0].replacingOccurrences(of: #""tools":[]"#, with: #""tools":["Bash"]"#)

    /// That `init` in shapes the parser cannot type as one: no `type`
    /// (CR-8's typeless line), a lone surrogate JSONSerialization refuses
    /// (not JSON), a renamed subtype (`.systemOther`), a new top-level type
    /// (`.ignored`).
    static let untypableInits = [
        toolInit.replacingOccurrences(of: #""type":"system","#, with: ""),
        toolInit.replacingOccurrences(of: #""output_style":"default""#, with: #""output_style":"\ud800""#),
        toolInit.replacingOccurrences(of: #""subtype":"init""#, with: #""subtype":"session_init""#),
        toolInit.replacingOccurrences(of: #""type":"system","#, with: #""type":"session","#),
    ]

    /// The pre-flight `/clear` answered locally with no `init` Glint could
    /// judge, beside a line that may have been it: Claude answers stop in
    /// the changed words, and nothing of the user's reaches any process —
    /// before the fix the selection was written to a process whose own
    /// `init` listed `Bash`. Mutation: drop the `preflightUnjudgedLines`
    /// refusal in `spawn` — every row is red; drop one of the counts (CR-8's
    /// skip, `.systemOther`, `.ignored`) — its rows are red.
    @Test(arguments: 0 ..< 4)
    func anInitThePreflightCannotJudgeStopsBeforeTheUsersText(variant: Int) async {
        let line = Self.untypableInits[variant]
        #expect(line != Self.toolInit)
        switch StreamJSONParser.message(from: Data(line.utf8)) {
        case .drift, .systemOther, .ignored: break
        case let other: Issue.record("variant \(variant) parsed as \(other)")
        }
        var behaviour = ClaudeBehaviour.standard
        behaviour.clearAnswer = [WireFixtures.clearResponse[0], line, WireFixtures.clearResponse[1]]
        behaviour.turn = [line] + Array(WireFixtures.rewriteTurn.dropFirst())
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let request = ClaudeTestbed.request()
        let events = await ClaudeTestbed.collect(await engine.start(request))
        #expect(events.count == 1 && events.first?.errorKind == .cliChanged, "\(events)")
        #expect(!host.processes.contains { $0.userTexts.contains(request.user) }, "\(host.processes.map(\.userTexts))")
        #expect(host.processes.allSatisfy { $0.userTexts == [ClaudeRecipe.clear] })
        #expect(await ClaudeTestbed.until { host.processes.allSatisfy { !$0.isRunning } })
    }

    /// The same on the warm path, where no turn waits on the chain: the warm
    /// leaves no process and says why, and the turn after it — a spawn of
    /// its own, with the same pre-flight — writes nothing of the user's
    /// either. Mutation as above.
    @Test(arguments: 0 ..< 4)
    func aWarmWhosePreflightCannotJudgeItsInitLeavesNothingToWriteTo(variant: Int) async {
        let line = Self.untypableInits[variant]
        var behaviour = ClaudeBehaviour.standard
        behaviour.clearAnswer = [WireFixtures.clearResponse[0], line, WireFixtures.clearResponse[1]]
        behaviour.turn = [line] + Array(WireFixtures.rewriteTurn.dropFirst())
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        await engine.preferModel("sonnet")
        await engine.preferEffort(.low)
        await engine.preferSystemPrompt("System A")
        await engine.warm()
        #expect(await engine.lastWarmFailure?.kind == .cliChanged)
        #expect(await engine.residentProcessIdentifiers().isEmpty)
        let request = ClaudeTestbed.request()
        let events = await ClaudeTestbed.collect(await engine.start(request))
        #expect(events.count == 1 && events.first?.errorKind == .cliChanged, "\(events)")
        #expect(host.launches.count == 2)
        #expect(!host.processes.contains { $0.userTexts.contains(request.user) }, "\(host.processes.map(\.userTexts))")
    }

    /// What the refusal must not catch: a line that is not JSON, a typeless
    /// one, a `system` line of a subtype Glint does not know and a type it
    /// does not know, all in the pre-flight beside an `init` that passes —
    /// strays, skipped; the turn answers. Mutation: refuse on the count
    /// whatever the `init` did — red.
    @Test func strayLinesBesideAPassingPreflightInitAreSkipped() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.clearAnswer = ["A newer Claude Code is available", WireFixtures.clearResponse[0],
                                 #"{"note":"no type"}"#, #"{"type":"system","subtype":"glint_fixture"}"#,
                                 #"{"type":"glint_fixture"}"#, WireFixtures.rewriteTurn[0], WireFixtures.clearResponse[1]]
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer, "\(events)")
        #expect(await engine.preflightUnjudgedLines == 4)
        #expect(host.launches.count == 1)
    }

    // MARK: - No `init` in the pre-flight at all (the fix round's READ-2b)

    /// The pre-flight `/clear` answered locally with no `init` at all, and a
    /// turn's own `init` — after the user's text, were it written — that
    /// lists a server's tool. Claude answers stop in the changed words
    /// (`.noInit`), the stop is the stream's only event, and nothing of the
    /// user's reaches any process: ARCHITECTURE §3.5's fallback, which wrote
    /// the selection and checked the turn's own `init` after it, is gone.
    /// Mutation: carry on past that pre-flight, as the fallback did — red.
    @Test func aPreflightWithNoInitStopsBeforeTheUsersText() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.clearAnswer = [WireFixtures.clearResponse[0], WireFixtures.clearResponse[1]]
        behaviour.turn = [ClaudeBehaviour.initWithAServerTool] + Array(WireFixtures.rewriteTurn.dropFirst())
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let request = ClaudeTestbed.request()
        let events = await ClaudeTestbed.collect(await engine.start(request))
        #expect(events.count == 1 && events.first?.errorKind == .cliChanged, "\(events)")
        if case let .error(error)? = events.first {
            #expect(error.message == ReadModeStop.noInit.engineError.message, "\(error)")
        }
        #expect(host.launches.count == 1)
        #expect(host.processes.allSatisfy { $0.userTexts == [ClaudeRecipe.clear] }, "\(host.processes.map(\.userTexts))")
        #expect(await ClaudeTestbed.until { host.processes.allSatisfy { !$0.isRunning } })

        // Refused until a respawn's `init` passes, then it answers again.
        host.behaviour = .standard
        let again = await ClaudeTestbed.collect(await engine.start(request))
        #expect(ClaudeTestbed.text(again) == WireFixtures.rewriteAnswer, "\(again)")
    }

    /// The same on the warm path, and on a version CR-7 has already given a
    /// process per conversation — whose fresh pre-flight brings no `init`
    /// either: the warm leaves no process, and the turn after it writes
    /// nothing of the user's. Mutation as above.
    @Test func aWarmWhosePreflightHasNoInitLeavesNothingToWriteTo() async {
        let learn = InMemoryClaudeLearnStore()
        learn.record(ClaudeLearned(marks: .freshProcessPerConversation), forCLIVersion: "2.1.278")
        var behaviour = ClaudeBehaviour.standard
        behaviour.clearAnswer = [WireFixtures.clearResponse[0], WireFixtures.clearResponse[1]]
        behaviour.turn = [Self.toolInit] + Array(WireFixtures.rewriteTurn.dropFirst())
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        await engine.preferModel("sonnet")
        await engine.preferEffort(.low)
        await engine.preferSystemPrompt("System A")
        await engine.warm()
        #expect(await engine.lastWarmFailure?.kind == .cliChanged)
        #expect(await engine.residentProcessIdentifiers().isEmpty)
        let request = ClaudeTestbed.request()
        let events = await ClaudeTestbed.collect(await engine.start(request))
        #expect(events.count == 1 && events.first?.errorKind == .cliChanged, "\(events)")
        #expect(host.launches.count == 2)
        #expect(!host.processes.contains { $0.userTexts.contains(request.user) }, "\(host.processes.map(\.userTexts))")
    }

    // MARK: - CR-12: a flag the CLI no longer takes

    /// A comfort flag refused at start-up: one respawn without it, the same
    /// pre-flight passes, and that version keeps it off — the next launch
    /// leaves it out from its first spawn.
    @Test func aRefusedComfortFlagIsDroppedForThatVersion() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.rejectsFlag = "--effort"
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(host.launches.count == 2)
        #expect(host.launches.first?.arguments.contains("--effort") == true)
        #expect(host.launches.last?.arguments.contains("--effort") == false)
        #expect(learn.comforts(forCLIVersion: "2.1.278") == .noEffort)
        #expect(await engine.comfortsDroppedThisRun == .noEffort)

        let later = FakeClaudeHost(behaviour)
        let next = ClaudeTestbed.engine(later, learnStore: learn)
        _ = await ClaudeTestbed.collect(await next.start(ClaudeTestbed.request()))
        #expect(later.launches.count == 1)
        #expect(later.launches.first?.arguments.contains("--effort") == false)
    }

    /// One respawn without comforts, never two: a CLI that refuses a second
    /// comfort flag on the respawn stops in the changed words. Mutation:
    /// let the respawn drop again — a third spawn — red.
    @Test func onlyOneRespawnDropsComforts() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.rejectsFlags = ["--effort", "--fallback-model"]
        let host = FakeClaudeHost(behaviour)
        host.versionOutput = "2.1.400 (Claude Code)"
        let engine = ClaudeTestbed.engine(host)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.count == 1 && events.first?.errorKind == .cliChanged, "\(events)")
        #expect(host.launches.filter { $0.arguments.contains("--safe-mode") }.count == 2)
    }

    /// A safety flag refused at start-up is never dropped: Claude answers
    /// stop in the changed words — "How to update" on a Claude Code older
    /// than this build knows — with one spawn and the version read by
    /// `claude --version`. Mutation: treat `--safe-mode` as a comfort — a
    /// second spawn without it — red.
    @Test(arguments: [("2.1.400 (Claude Code)", EngineError.Kind.cliChanged),
                      ("2.0.10 (Claude Code)", .protocolDrift)])
    func aRefusedSafetyFlagStops(version: String, kind: EngineError.Kind) async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.rejectsFlag = "--safe-mode"
        let host = FakeClaudeHost(behaviour)
        host.versionOutput = version
        let engine = ClaudeTestbed.engine(host)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.count == 1 && events.first?.errorKind == kind, "\(events)")
        #expect(host.launches.filter { $0.arguments.contains("--safe-mode") }.count == 1)
        #expect(host.launches.contains { $0.arguments == ["--version"] })
    }

    /// A start-up death that names nothing of Glint's is the stop it always
    /// was: no second spawn, nothing recorded.
    @Test func aDeathNamingNothingIsAPlainStop() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.clearsAnswered = 0
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, commandTimeout: .milliseconds(300), learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.count == 1 && events.first?.errorKind == .processDied, "\(events)")
        #expect(host.launches.count == 1)
        #expect(learn.comforts(forCLIVersion: "2.1.278").isEmpty)
    }

    /// The start-up window closes before any line of the user's: what
    /// stderr says from then on is never kept (CR-12a). Mutation: drop the
    /// close in `writeTurn` and `handleInit` — red.
    @Test func theStartUpWindowClosesBeforeTheUsersText() async {
        let host = FakeClaudeHost()
        let engine = ClaudeTestbed.engine(host)
        _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(host.last?.isStartupWindowOpen == false)
        #expect((host.last?.startupWindowCloses ?? 0) >= 1)
        #expect(host.last?.windowOpenAtFirstUserLine == false)

        // Where the pre-flight brings no `init` (Q10), no line of the user's
        // is written at all since the fix round's READ-2b; `writeTurn`'s own
        // close stays as the backstop.
        var behaviour = ClaudeBehaviour.standard
        behaviour.clearAnswer = [WireFixtures.clearResponse[0], WireFixtures.clearResponse[1]]
        let fallback = FakeClaudeHost(behaviour)
        _ = await ClaudeTestbed.collect(await ClaudeTestbed.engine(fallback).start(ClaudeTestbed.request()))
        #expect(fallback.last?.windowOpenAtFirstUserLine == nil, "a line of the user's was written")
        #expect(fallback.last?.userTexts == [ClaudeRecipe.clear])
    }

    // MARK: - The words (R8, EP-2)

    /// "Needs attention" only on the version that last completed a turn: a
    /// server in `init` on 2.1.278 after a turn completed on 2.1.278 is a
    /// safety refusal; after one completed on another version, the changed
    /// words. Mutation: pick by the last version seen — red.
    @Test func aSafetyRefusalIsWordedByTheLastVersionThatCompletedATurn() async {
        let learn = InMemoryClaudeLearnStore()
        let host = FakeClaudeHost()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(learn.versions().lastCompleted == "2.1.278")
        await engine.shutdown()

        var failing = ClaudeBehaviour.standard
        failing.initLine = WireFixtures.rewriteTurn[0].replacingOccurrences(
            of: #""mcp_servers":[]"#, with: #""mcp_servers":[{"name":"x","status":"connected"}]"#)
        host.behaviour = failing
        let same = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(same.first?.errorKind == .invariantFailed, "\(same)")

        learn.recordCompleted(cliVersion: "2.1.277")
        let other = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(other.first?.errorKind == .cliChanged, "\(other)")
    }

    /// A safety refusal mid-turn on a Claude Code older than every version
    /// this build was verified on (the fix round's WORDS-OLDER): text has
    /// streamed after a passing `init`, then the CLI asks `can_use_tool`. The
    /// words are "How to update" (`.protocolDrift`), as the owner's rule
    /// has them, and the error is a refusal — which is what has the popover
    /// and the run throw that text away and keep nothing of it
    /// (`SessionRules.discardsStreamedText(_:)`, `TurnRunLifecycleTests`).
    /// Mutation: drop `isRefusal` from `ReadModeStop.engineError` — red.
    @Test func aSafetyRefusalOnAnOlderClaudeCodeIsARefusalWhateverItsWords() async {
        let old = "2.1.200"
        #expect(ReadModeStop.isOlder(old))
        var behaviour = ClaudeBehaviour.standard
        let initLine = WireFixtures.rewriteTurn[0]
            .replacingOccurrences(of: #""claude_code_version":"2.1.278""#, with: #""claude_code_version":"\#(old)""#)
        behaviour.initLine = initLine
        let request = #"{"type":"control_request","request_id":"r-1","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"ls"}}}"#
        behaviour.turn = [initLine] + Array(WireFixtures.rewriteTurn[1 ... 6]) + [request]
            + Array(WireFixtures.rewriteTurn[7...])
        let engine = ClaudeTestbed.engine(FakeClaudeHost(behaviour))
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(!ClaudeTestbed.text(events).isEmpty, "no text streamed before the stop: \(events)")
        guard case let .error(error)? = events.last else {
            Issue.record("the turn did not end in an error: \(events)")
            return
        }
        #expect(error.kind == .protocolDrift, "\(error)")
        #expect(error.isRefusal, "\(error)")
        await engine.shutdown()
    }

    /// CR-3: a reshaped `tools` entry is decoded and counted, so G1 refuses
    /// it as a tool — never "Claude Code changed".
    @Test func aReshapedToolEntryIsAToolRefusal() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.initLine = WireFixtures.rewriteTurn[0].replacingOccurrences(
            of: #""tools":[]"#, with: #""tools":[{"kind":"mcp","id":7}]"#)
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.count == 1 && events.first?.errorKind == .invariantFailed, "\(events)")
        #expect(host.launches.count == 1)
    }
}
