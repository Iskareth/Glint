//  CodexActExperimentalTests.swift — the Experimental switch (the ChatGPT act
//  build plan's M1): off, no ChatGPT act process ever starts — from either
//  entry point, and when the switch is turned off while a start waits on an
//  await before its spawn. The real host's half, whose fake must never write
//  its started marker, is in CodexActProcessTests. Also here: the chip path
//  is Claude's, so its three requirements refuse at once and start nothing,
//  and the act's developer instructions are the probe's, byte for byte.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

/// Something a test opens once; everything waiting on it resumes then.
final class TestGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var arrived = 0

    /// How many waits have begun.
    var arrivals: Int { lock.withLock { arrived } }

    func wait() async {
        await withCheckedContinuation { continuation in
            let now = lock.withLock { () -> Bool in
                arrived += 1
                if isOpen { return true }
                waiting.append(continuation)
                return false
            }
            if now { continuation.resume() }
        }
    }

    func open() {
        let resuming = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            isOpen = true
            defer { waiting = [] }
            return waiting
        }
        for continuation in resuming { continuation.resume() }
    }
}

@Suite("codex act session: the Experimental switch")
struct CodexActExperimentalTests {
    typealias Lines = CodexActLines
    typealias Testbed = CodexActTestbed

    @Test("off: discover and startConversation refuse actingOff, and nothing — not even the shell — starts")
    func offStartsNothing() async {
        let host = FakeCodexActHost()
        let shell = GatedShellHost()
        shell.open()
        let session = Testbed.session(host, paths: host.paths, experimental: TestSwitch(false), shell: shell)
        #expect(await session.discover() == .refused(.actingOff))
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await log.end() == [.ended(.refused(.actingOff))])
        #expect(host.launches.isEmpty)
        #expect(shell.launches == 0)
        #expect(await session.launchedCount == 0)
        #expect(await !session.isBusy)
    }

    @Test("turned off while the login shell is asked: the conversation spawns nothing")
    func offDuringTheShellsAwait() async {
        let host = FakeCodexActHost()
        let shell = GatedShellHost()
        let on = TestSwitch(true)
        let session = Testbed.session(host, paths: host.paths, experimental: on, shell: shell)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await ClaudeTestbed.until(.seconds(10)) { shell.launches == 1 })
        on.value = false
        shell.open()
        #expect(await log.end().last == .ended(.refused(.actingOff)))
        #expect(host.launches.isEmpty)
        #expect(await session.launchedCount == 0)
    }

    @Test("turned off while codex is looked for: discovery spawns nothing")
    func offDuringTheLocatorsAwait() async {
        let host = FakeCodexActHost()
        let gate = TestGate()
        let on = TestSwitch(true)
        let locator = CLILocator(fileProbe: CLILocator.FileProbe { $0 == "/gated/bin/codex" }, loginShell: { _ in
            await gate.wait()
            return URL(fileURLWithPath: "/gated/bin/codex")
        })
        let session = Testbed.session(host, paths: host.paths, experimental: on, locator: locator)
        let discovery = Task { await session.discover() }
        #expect(await ClaudeTestbed.until(.seconds(10)) { gate.arrivals == 1 })
        on.value = false
        gate.open()
        #expect(await discovery.value == .refused(.actingOff))
        #expect(host.launches.isEmpty)
    }

    @Test("turned off during a pre-flight that would learn: the respawn never happens")
    func offBeforeTheLearnRespawn() async {
        let on = TestSwitch(true)
        let host = FakeCodexActHost()
        host.edits["experimentalFeature/list"] = { entries in
            // Read during the first pre-flight's await: the switch goes off
            // before the learn's respawn.
            on.value = false
            return .array((entries.arrayValue ?? []) + [CodexActPreflightFixture.feature("cli_daybreak", enabled: true)])
        }
        let store = InMemoryCodexLearnStore()
        let session = Testbed.session(host, experimental: on, learnStore: store)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.actingOff)))
        #expect(host.processes.count == 1)
        #expect(host.processes.allSatisfy { $0.request("turn/start") == nil && !$0.isRunning })
    }

    @Test("turned on again, the next act starts as usual")
    func onAgainStarts() async {
        let on = TestSwitch(false)
        let host = FakeCodexActHost()
        let session = Testbed.session(host, experimental: on)
        #expect(await session.discover() == .refused(.actingOff))
        on.value = true
        guard case .servers = await session.discover() else {
            Issue.record("discovery did not run with the switch on")
            return
        }
        #expect(host.launches.count == 1)
    }

    // MARK: - Chips are Claude's

    @Test("learnFields, start and commit refuse at once, spawn nothing and record nothing")
    func chipsRefuse() async throws {
        let host = FakeCodexActHost()
        let shell = GatedShellHost()
        let store = InMemoryCodexLearnStore()
        let breakers = InMemoryActBreakerStore()
        let session = Testbed.session(host, paths: host.paths, learnStore: store, breakers: breakers, shell: shell)
        let refusal = ActRefusal.invariant("acting with ChatGPT is a conversation, never a chip")
        #expect(await session.learnFields(ActProcessTestbed.request.target) == .refused(refusal))
        var events: [ActEvent] = []
        for await event in await session.start(ActProcessTestbed.request) { events.append(event) }
        #expect(events == [.refused(refusal)])
        let ready = CodexActEqualityTests.ready()
        let token = try #require(ActRules.token(for: ready, values: CodexActEqualityTests.values))
        #expect(await session.commit(token, values: CodexActEqualityTests.values) == .rejected(refusal))
        #expect(host.launches.isEmpty)
        #expect(shell.launches == 0)
        #expect(await session.launchedCount == 0)
        #expect(await !session.isBusy)
        #expect(await session.lastCLIVersion() == nil)
        #expect(store.actPause() == nil && store.pause() == nil)
        #expect(breakers.trip(for: .chatgpt) == nil && breakers.trip(for: .claude) == nil)
        #expect(await session.allowsWritten.isEmpty)
        // And a conversation still starts afterwards.
        shell.open()
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await log.wait { $0.contains(.connected) }.contains(.connected))
        await session.cancel()
        _ = await log.end()
    }

    // MARK: - The developer instructions

    @Test("the act's developer instructions are the probe's, byte for byte, and go in thread/start")
    func developerInstructionsAreTheProbes() async throws {
        let probe = try String(contentsOf: LocalCaptures.repositoryRoot.appending(path: "Tools/spike-codex-act.py"),
                               encoding: .utf8)
        let words = PythonSource.strings("ACT_DEVELOPER_INSTRUCTIONS", in: probe).joined()
        #expect(!words.isEmpty)
        #expect(CodexActSession.developerInstructions == words)

        let host = FakeCodexActHost()
        _ = await Testbed.session(host).discover()
        let start = try #require(host.last?.request("thread/start"))
        #expect(start["params"]?.text("developerInstructions") == words)
        // `thread/start` never carries a config of its own (T41).
        #expect(start["params"]?["config"] == nil)
    }
}
