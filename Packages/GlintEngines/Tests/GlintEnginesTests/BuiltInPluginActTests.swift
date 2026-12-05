//  BuiltInPluginActTests.swift — the act recipe's built-in plugins, through a
//  real child process (ENGINES §3.12, §4f).
//
//  `fake-claude.sh --protocol act-* --builtin-plugins …` lists each named
//  built-in in every `init` unless the settings file's `enabledPlugins` sets
//  it false, as Claude Code 2.1.323 does. The act fixture's other lines stay
//  2.1.278's, so these hold the plugin rule alone: every act-recipe process —
//  an act, a learn, a conversation, a discovery — turns off what it knows,
//  spends its one respawn on built-ins it did not know, writes nothing but
//  `/clear` to the process that listed them, and refuses a plugin that is not
//  a built-in at once.
//
//  Zero quota: the real `claude` is never located. Serialized: each test
//  starts Python.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("The act recipe's built-in plugins, against a real child process", .serialized)
struct BuiltInPluginActTests {
    static let new = "cc-plugin-new@builtin"
    static let listsNew = ["--builtin-plugins", ClaudeBuiltInPlugins.measured.joined(separator: ",") + "," + new]

    /// Every process was sent `/clear` and nothing else, except the last.
    static func onlyTheLastGotMoreThanClear(_ rig: ActProcessTestbed.Rig) -> Bool {
        rig.host.processes.dropLast().allSatisfy { process in
            ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: process.processIdentifier))
                == [ClaudeRecipe.clear]
        }
    }

    /// An act: the new built-in costs the one respawn, the second process
    /// reaches Ready, and the first was sent `/clear` alone.
    @Test(.timeLimit(.minutes(2)))
    func anActSpendsItsOneRespawnOnANewBuiltIn() async throws {
        let store = InMemoryBuiltInPluginStore()
        let rig = try ActProcessTestbed.rig(["act-call"], extra: Self.listsNew, builtInPlugins: store)
        let stream = await rig.session.start(ActProcessTestbed.request)
        let events = try #require(await ActProcessTestbed.events(stream) { if case .ready = $0 { true } else { false } })
        #expect(ActProcessTestbed.ready(events) != nil, "no Ready after the respawn: \(events)")
        #expect(rig.host.processes.count == 2)
        #expect(Self.onlyTheLastGotMoreThanClear(rig))
        #expect(store.sources(forCLIVersion: "2.1.278") == [Self.new])
        await rig.session.cancel()
        _ = await ActProcessTestbed.events(stream)
    }

    /// Built-ins listed with no `source` (CR-4, lane A's fix round): the new
    /// one, tried as `<name>@builtin`, costs the act its one respawn as a
    /// listed source would, and the word is remembered for the version.
    /// Mutation: read `source` alone again — refused `unexpectedSetup`, one
    /// process, red.
    @Test(.timeLimit(.minutes(2)))
    func anActSpendsItsOneRespawnOnABuiltInWithNoSource() async throws {
        let store = InMemoryBuiltInPluginStore()
        let rig = try ActProcessTestbed.rig(["act-call"], extra: Self.listsNew + ["--sourceless-builtins"],
                                            builtInPlugins: store)
        let stream = await rig.session.start(ActProcessTestbed.request)
        let events = try #require(await ActProcessTestbed.events(stream) { if case .ready = $0 { true } else { false } })
        #expect(ActProcessTestbed.ready(events) != nil, "no Ready after the respawn: \(events)")
        #expect(rig.host.processes.count == 2)
        #expect(Self.onlyTheLastGotMoreThanClear(rig))
        #expect(store.sources(forCLIVersion: "2.1.278") == [Self.new])
        await rig.session.cancel()
        _ = await ActProcessTestbed.events(stream)
    }

    /// Learned once, off from the first spawn of the next act.
    @Test(.timeLimit(.minutes(2)))
    func aLearnedBuiltInIsOffFromTheNextActsFirstSpawn() async throws {
        let store = InMemoryBuiltInPluginStore()
        store.record([Self.new], forCLIVersion: "2.1.278")
        let rig = try ActProcessTestbed.rig(["act-call"], extra: Self.listsNew, builtInPlugins: store)
        let stream = await rig.session.start(ActProcessTestbed.request)
        let events = try #require(await ActProcessTestbed.events(stream) { if case .ready = $0 { true } else { false } })
        #expect(ActProcessTestbed.ready(events) != nil)
        #expect(rig.host.processes.count == 1)
        await rig.session.cancel()
        _ = await ActProcessTestbed.events(stream)
    }

    /// A plugin that is not a built-in refuses at once: one process, `/clear`
    /// alone, nothing learned.
    @Test(.timeLimit(.minutes(2)))
    func anInstalledPluginRefusesAnActAtOnce() async throws {
        let store = InMemoryBuiltInPluginStore()
        let rig = try ActProcessTestbed.rig(["act-call"], extra: ["--installed-plugin", "a-mod@market"],
                                            builtInPlugins: store)
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events.last == .refused(.unexpectedSetup("plugins")), "\(events)")
        #expect(rig.host.processes.count == 1, "a plugin that is not a built-in spent a respawn")
        #expect(Self.onlyTheLastGotMoreThanClear(rig))
        let only = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: only.processIdentifier))
            == [ClaudeRecipe.clear])
        #expect(store.learned().isEmpty)
    }

    /// A built-in the settings do not reach: refused after the one respawn.
    @Test(.timeLimit(.minutes(2)))
    func aBuiltInTheSettingsCannotTurnOffRefusesAfterOneRespawn() async throws {
        let rig = try ActProcessTestbed.rig(["act-call"], extra: Self.listsNew + ["--sticky-plugins"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        guard case .refused(.unexpectedSetup) = events.last else {
            Issue.record("not refused: \(events)")
            return
        }
        #expect(rig.host.processes.count == 2, "one free respawn, and only one")
        for process in rig.host.processes {
            #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: process.processIdentifier))
                == [ClaudeRecipe.clear])
        }
    }

    /// Discovery has no lists, but the built-ins are its one respawn too.
    @Test(.timeLimit(.minutes(2)))
    func discoverySpendsItsOneRespawnOnANewBuiltIn() async throws {
        let store = InMemoryBuiltInPluginStore()
        let rig = try ActProcessTestbed.rig(["act-discovery"], extra: Self.listsNew, builtInPlugins: store)
        let outcome = await RealProcess.within(RealProcess.turnBound) { await rig.session.discover() }
        guard case let .servers(servers, _)? = outcome else {
            Issue.record("no servers: \(String(describing: outcome))")
            return
        }
        #expect(servers.filter(\.bindable).map(\.name) == ["claude.ai Linear", "claude.ai Notion", "claude.ai Slack"])
        #expect(rig.host.processes.count == 2)
        for process in rig.host.processes {
            #expect(Set(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: process.processIdentifier)))
                == [ClaudeRecipe.clear])
        }
        #expect(store.sources(forCLIVersion: "2.1.278") == [Self.new])
    }

    /// A discovery whose respawn still lists the built-in refuses: never a
    /// second respawn.
    @Test(.timeLimit(.minutes(2)))
    func aDiscoveryThatStillListsTheBuiltInRefuses() async throws {
        let rig = try ActProcessTestbed.rig(["act-discovery"], extra: Self.listsNew + ["--sticky-plugins"])
        let outcome = await RealProcess.within(RealProcess.turnBound) { await rig.session.discover() }
        guard case .refused(.unexpectedSetup)? = outcome else {
            Issue.record("not refused: \(String(describing: outcome))")
            return
        }
        #expect(rig.host.processes.count == 2)
    }

    /// Learn: the respawn, then the golden message — to the second process
    /// only.
    @Test(.timeLimit(.minutes(2)))
    func learnSpendsItsOneRespawnOnANewBuiltIn() async throws {
        let rig = try ActProcessTestbed.rig(["act-learn"], extra: Self.listsNew)
        let target = ActTestTargets.linear()
        let outcome = await RealProcess.within(RealProcess.turnBound) { await rig.session.learnFields(target) }
        guard case .fields? = outcome else {
            Issue.record("no fields: \(String(describing: outcome))")
            return
        }
        #expect(rig.host.processes.count == 2)
        #expect(Self.onlyTheLastGotMoreThanClear(rig))
        let last = try #require(rig.host.processes.last)
        #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: last.processIdentifier))
            == [ClaudeRecipe.clear, ActMessage.learn(toolName: target.toolName)])
    }

    /// A conversation: connected only once the respawn's `init` passes, its
    /// message written to that process alone.
    @Test(.timeLimit(.minutes(2)))
    func aConversationSpendsItsOneRespawnOnANewBuiltIn() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat"], extra: Self.listsNew)
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        let first = await log.turnEnded(1, within: RealProcess.turnBound)
        #expect(first.first == .connecting)
        #expect(first.contains(.connected))
        #expect(first.last == .turnEnded(.answered), "\(first)")
        #expect(rig.host.processes.count == 2)
        #expect(Self.onlyTheLastGotMoreThanClear(rig))
        let last = try #require(rig.host.processes.last)
        #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: last.processIdentifier))
            == [ClaudeRecipe.clear, ActChat.message])
        await rig.session.cancel()
        _ = await log.end(within: RealProcess.turnBound)
    }
}
