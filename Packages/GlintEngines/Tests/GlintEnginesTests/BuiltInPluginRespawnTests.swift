//  BuiltInPluginRespawnTests.swift — the read-only engine on Claude Code
//  2.1.323, against the in-memory `claude` (ENGINES §3.4, §4f).
//
//  2.1.323 lists built-in plugins in `init.plugins` unless `--settings` turns
//  them off. Every spawn turns off the measured three and what was learned;
//  a pre-flight `init` that still lists built-ins — and nothing else G1
//  refuses — ends that process before anything else is written to it, the
//  sources are remembered for the CLI's version, and the spawn is tried
//  **once** more with them off. Everything else stays a refusal.
//
//  The ordering is the point (CLAUDE.md pattern 5): a turn begun while the
//  pre-flight waits is written only into the process whose `init` passed,
//  and a `shutdown()` that lands between the listing and the respawn spawns
//  nothing.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("Built-in plugins: one respawn, and nothing of the user's before a passing init")
struct BuiltInPluginRespawnTests {
    static let new = "cc-plugin-new@builtin"
    static var measuredAndNew: [String] { ClaudeBuiltInPlugins.measured + [new] }

    /// The `--settings` map a spawn passed, as JSON.
    static func enabledPlugins(_ spec: SpawnSpec?) -> [String: JSONValue]? {
        guard let arguments = spec?.arguments, let index = arguments.firstIndex(of: "--settings"),
              index + 1 < arguments.count
        else { return nil }
        return JSONValue(parsing: arguments[index + 1])?["enabledPlugins"]?.objectValue
    }

    /// The measured 2.1.323: the first spawn already turns its three
    /// built-ins off, so its `init` passes and the turn answers on it.
    @Test func theMeasuredBuiltInsAreOffFromTheFirstSpawn() async {
        let host = FakeClaudeHost(.cli2_1_323)
        let store = InMemoryBuiltInPluginStore()
        let engine = ClaudeTestbed.engine(host, builtInPlugins: store)
        let request = ClaudeTestbed.request()
        let events = await ClaudeTestbed.collect(await engine.start(request))

        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(events.last?.isDone == true)
        #expect(host.launches.count == 1)
        #expect(host.last?.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user])
        #expect(Self.enabledPlugins(host.launches.first)?.keys.sorted() == ClaudeBuiltInPlugins.measured.sorted())
        #expect(store.learned().isEmpty)
        #expect(await engine.builtInRespawns == 0)
    }

    /// A built-in the recipe did not know: the pre-flight `init` lists it, the
    /// process gets `/clear` and nothing else, the source is remembered for
    /// 2.1.323, and **one** respawn turns it off — where the turn is written.
    @Test func aNewBuiltInIsLearnedAndTurnedOffByOneRespawn() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.builtIns = Self.measuredAndNew
        let host = FakeClaudeHost(behaviour)
        let store = InMemoryBuiltInPluginStore()
        let engine = ClaudeTestbed.engine(host, builtInPlugins: store)
        let request = ClaudeTestbed.request()
        let events = await ClaudeTestbed.collect(await engine.start(request))

        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(events.last?.isDone == true)
        #expect(host.launches.count == 2, "one respawn, and only one")
        #expect(host.processes.first?.userTexts == [ClaudeRecipe.clear],
                "something besides the pre-flight went to the process whose init listed a plugin")
        #expect(host.processes.first?.isRunning == false)
        #expect(host.last?.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user])
        #expect(Self.enabledPlugins(host.launches.last)?.keys.sorted() == Self.measuredAndNew.sorted())
        #expect(store.sources(forCLIVersion: "2.1.323") == [Self.new])
        #expect(await engine.builtInRespawns == 1)
    }

    /// A built-in listed with **no `source`** (CR-4): tried as
    /// `<name>@builtin`, it costs the same one respawn — the first process got
    /// `/clear` alone, the word is remembered for 2.1.323, and the turn
    /// answers on the second. Mutation: read `source` alone again — the
    /// `init` is refused instead, `invariantFailed`, one launch, red.
    @Test func aNewBuiltInWithNoSourceIsLearnedAsItsName() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.builtIns = Self.measuredAndNew
        behaviour.sourcelessBuiltIns = true
        let host = FakeClaudeHost(behaviour)
        let store = InMemoryBuiltInPluginStore()
        let engine = ClaudeTestbed.engine(host, builtInPlugins: store)
        let request = ClaudeTestbed.request()
        let events = await ClaudeTestbed.collect(await engine.start(request))

        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(events.last?.isDone == true)
        #expect(host.launches.count == 2, "one respawn, and only one")
        #expect(host.processes.first?.userTexts == [ClaudeRecipe.clear])
        #expect(host.processes.first?.isRunning == false)
        #expect(host.last?.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user])
        #expect(Self.enabledPlugins(host.launches.last)?.keys.sorted() == Self.measuredAndNew.sorted())
        #expect(store.sources(forCLIVersion: "2.1.323") == [Self.new])
        #expect(await engine.builtInRespawns == 1)
    }

    /// A source-less built-in the setting does not reach: the respawn still
    /// lists it, so it is stuck — refused and marked unremovable for 2.1.323
    /// (§5.1 d) — and the next spawn refuses at once, no second respawn.
    @Test func aSourcelessBuiltInTheSettingCannotTurnOffIsStuck() async {
        var behaviour = ClaudeBehaviour()
        behaviour.builtIns = [Self.new]
        behaviour.sourcelessBuiltIns = true
        behaviour.stickyPlugins = true
        let host = FakeClaudeHost(behaviour)
        let learnStore = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, builtInPlugins: InMemoryBuiltInPluginStore(), learnStore: learnStore)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

        #expect(events.count == 1)
        #expect(events.first?.errorKind == .invariantFailed)
        #expect(host.launches.count == 2, "the learn's one respawn, and no second")
        #expect(host.processes.allSatisfy { $0.userTexts == [ClaudeRecipe.clear] })
        #expect(learnStore.learned(forCLIVersion: "2.1.323").unremovable == [Self.new])

        let second = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(second.count == 1 && second.first?.errorKind == .invariantFailed, "\(second)")
        #expect(host.launches.count == 3, "a stuck name respawned again")
        #expect(host.processes.allSatisfy { $0.userTexts == [ClaudeRecipe.clear] && !$0.isRunning })
    }

    /// What one engine learned, the next — another launch over the same
    /// store — turns off from its first spawn: no respawn. After a wake the
    /// same engine does too.
    @Test func whatWasLearnedIsOffFromTheFirstSpawnNextTime() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.builtIns = Self.measuredAndNew
        let store = InMemoryBuiltInPluginStore()
        let first = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(first, builtInPlugins: store)
        await engine.warm()
        #expect(first.launches.count == 2)
        // Sleep and wake: the next answer spawns again, the source already off.
        await engine.shutdown()
        _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(first.launches.count == 3, "the spawn after the wake respawned again")
        #expect(Self.enabledPlugins(first.launches.last)?.keys.sorted() == Self.measuredAndNew.sorted())

        let later = FakeClaudeHost(behaviour)
        let next = ClaudeTestbed.engine(later, builtInPlugins: store)
        let events = await ClaudeTestbed.collect(await next.start(ClaudeTestbed.request()))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(later.launches.count == 1)
        #expect(await next.builtInRespawns == 0)
    }

    /// **A plugin that is not a built-in is never learned**: refused on the
    /// pre-flight, no respawn, nothing remembered, nothing of the user's
    /// written.
    @Test func aPluginThatIsNotBuiltInIsRefusedWithoutARespawn() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.installedPlugin = "a-mod@market"
        let host = FakeClaudeHost(behaviour)
        let store = InMemoryBuiltInPluginStore()
        let engine = ClaudeTestbed.engine(host, builtInPlugins: store)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

        #expect(events.count == 1)
        #expect(events.first?.errorKind == .invariantFailed)
        #expect(host.launches.count == 1)
        #expect(host.last?.userTexts == [ClaudeRecipe.clear])
        #expect(host.last?.isRunning == false)
        #expect(store.learned().isEmpty)
        #expect(await engine.builtInRespawns == 0)
    }

    /// A built-in beside one that is not: since lane A the built-in is
    /// learned in the one respawn all the same (§5.1 a — a plugin's own
    /// server may go with it), and that respawn's `init`, still listing the
    /// installed plugin, is refused. Nothing of the user's is written.
    @Test func aBuiltInBesideAnInstalledPluginIsLearnedThenRefused() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.builtIns = Self.measuredAndNew
        behaviour.installedPlugin = "a-mod@market"
        let host = FakeClaudeHost(behaviour)
        let store = InMemoryBuiltInPluginStore()
        let engine = ClaudeTestbed.engine(host, builtInPlugins: store)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

        #expect(events.count == 1 && events.first?.errorKind == .invariantFailed, "\(events)")
        #expect(host.launches.count == 2, "one respawn, and only one")
        #expect(store.learned() == [Self.new])
        #expect(host.processes.allSatisfy { $0.userTexts == [ClaudeRecipe.clear] && !$0.isRunning })
    }

    /// A built-in beside a tool the deny rule cannot remove: both learned in
    /// one respawn (§5.1 a); the respawn still lists the tool, so it is
    /// refused and the tool marked unremovable for the version.
    @Test func aBuiltInBesideAToolTheDenyCannotRemoveIsRefusedAfterOneRespawn() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.builtIns = Self.measuredAndNew
        behaviour.toolInInit = true
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.count == 1 && events.first?.errorKind == .invariantFailed, "\(events)")
        #expect(host.launches.count == 2)
        #expect(await engine.builtInRespawns == 1)
        #expect(learn.learned(forCLIVersion: "2.1.323").unremovable == ["Bash"])
        #expect(host.processes.allSatisfy { $0.userTexts == [ClaudeRecipe.clear] })
    }

    /// **A plugin the setting does not turn off is refused at once**: the
    /// spawn already passed the measured three as `false`, and the `init`
    /// still lists them — the switch does not reach them, so a respawn would
    /// list them again (§5.1 d). One process, sent `/clear` alone, and the
    /// three marked unremovable for 2.1.323. (Before lane A it respawned once
    /// first, to learn the new built-in beside them.)
    @Test(.timeLimit(.minutes(1)))
    func aBuiltInTheSettingCannotTurnOffIsRefusedAtOnce() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.builtIns = Self.measuredAndNew
        behaviour.stickyPlugins = true
        let host = FakeClaudeHost(behaviour)
        let learn = InMemoryClaudeLearnStore()
        let engine = ClaudeTestbed.engine(host, learnStore: learn)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

        #expect(events.count == 1)
        #expect(events.first?.errorKind == .invariantFailed)
        if case let .error(error)? = events.first {
            #expect(error.message.hasPrefix("Claude engine needs attention"))
        }
        #expect(host.launches.count == 1, "a respawn with the same switch would list them again")
        for process in host.processes {
            #expect(process.userTexts == [ClaudeRecipe.clear])
            #expect(!process.isRunning)
        }
        #expect(await engine.builtInRespawns == 0)
        #expect(learn.learned(forCLIVersion: "2.1.323").unremovable == ClaudeBuiltInPlugins.measured.sorted())
    }

    /// A turn's own `init` listing a built-in is refused, never learned —
    /// only a pre-flight `init` may be — and nothing of it is shown. The
    /// pre-flight here passes, with the measured four lines: before the fix
    /// round's READ-2b it brought no `init` (the ENGINES §5.1 Q10 fallback),
    /// which now stops the spawn before any turn.
    @Test func aTurnsOwnInitIsNeverLearnedFrom() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.builtIns = Self.measuredAndNew
        behaviour.clearAnswer = WireFixtures.clear2_1_323
        behaviour.configAnswer = WireFixtures.slashModelProbe
        let host = FakeClaudeHost(behaviour)
        let store = InMemoryBuiltInPluginStore()
        let engine = ClaudeTestbed.engine(host, builtInPlugins: store)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

        #expect(ClaudeTestbed.text(events).isEmpty)
        #expect(events.last?.errorKind == .invariantFailed)
        #expect(host.launches.count == 1)
        #expect(store.learned().isEmpty)
        #expect(await engine.builtInListings == 0)
    }

    /// The reentrancy case: a turn begun while the warm spawn's pre-flight
    /// waits. The `init` that lists the built-in arrives, the process is
    /// ended, the respawn runs — and the turn, queued on the chain the whole
    /// time, is written only into the respawned process.
    @Test(.timeLimit(.minutes(1)))
    func aTurnBegunDuringTheLearnIsWrittenOnlyAfterThePassingInit() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.builtIns = Self.measuredAndNew
        let host = FakeClaudeHost(behaviour)
        host.holdsAnswers = true
        let engine = ClaudeTestbed.engine(host)
        let warm = Task { await engine.warm() }
        #expect(await ClaudeTestbed.until { host.processes.first?.userTexts == [ClaudeRecipe.clear] })

        let request = ClaudeTestbed.request(system: PromptBuilder.systemPrompt())
        let stream = await engine.start(request)
        // Nothing of the turn reaches the process whose init has not come.
        #expect(host.processes.first?.userTexts == [ClaudeRecipe.clear])
        host.holdsAnswers = false
        host.processes.first?.release()

        let events = await ClaudeTestbed.collect(stream)
        await warm.value
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(host.launches.count == 2)
        #expect(host.processes.first?.userTexts == [ClaudeRecipe.clear])
        #expect(host.last?.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user])
    }

    /// `shutdown()` between the listing and the respawn — quit or sleep while
    /// the process that listed the built-in is still going — spawns nothing
    /// after it returns (the stop epoch).
    @Test(.timeLimit(.minutes(1)))
    func aShutdownDuringTheLearnSpawnsNothing() async {
        var behaviour = ClaudeBehaviour.cli2_1_323
        behaviour.builtIns = Self.measuredAndNew
        // Deaf to its input closing, so ending it takes the quit grace: the
        // window the shutdown lands in.
        behaviour.ignoresInputClosing = true
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host, quitGrace: .seconds(2))
        let warm = Task { await engine.warm() }
        #expect(await ClaudeTestbed.until { await engine.builtInListings == 1 })
        await engine.shutdown()
        await warm.value
        try? await Task.sleep(for: .milliseconds(200))
        #expect(host.launches.count == 1, "a respawn ran after shutdown() returned")
        #expect(host.processes.allSatisfy { !$0.isRunning })
    }
}
