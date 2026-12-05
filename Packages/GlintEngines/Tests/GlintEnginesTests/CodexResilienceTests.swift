//  CodexResilienceTests.swift — lane C's second half on the engine (the
//  owner's rule of 2026-11-26; the resilience design's XR-7, XR-10, XR-14,
//  XR-15, XR-17, XR-20 to XR-23, MD-2 and §5.7): Glint keeps answering on a
//  Codex it has not seen where nothing of the user's is put at risk, stops
//  only ChatGPT answers where something is, and says which in the words the
//  design gives.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private let userText = "Rewrite the text inside <selection>.\n\n<selection>a secret</selection>"

private func collect(_ stream: AsyncThrowingStream<EngineEvent, Error>) async -> [EngineEvent] {
    await ClaudeTestbed.collect(stream)
}

private func sent(_ text: String, to process: FakeCodexProcess?) -> Bool {
    process?.written.contains { $0.contains(text) } ?? false
}

private extension EngineEvent {
    var error: EngineError? { if case let .error(error) = self { error } else { nil } }
}

private func behaviour(_ edit: (inout CodexBehaviour) -> Void) -> CodexBehaviour {
    var behaviour = CodexBehaviour.standard
    edit(&behaviour)
    return behaviour
}

/// A thread-safe counter a fake's edit can read across calls.
private final class CallCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func next() -> Int { lock.withLock { count += 1; return count } }
}

// MARK: - XR-14: a tool, or an item Glint does not know, pauses answers

@Suite("codex: a tool in a plain answer pauses ChatGPT answers for that Codex", .timeLimit(.minutes(5)))
struct CodexPauseTests {
    /// §5.4's test: after a tool item trips, a restart that passes every
    /// check still refuses — the pause holds for that Codex version on that
    /// Glint build, and nothing of the user's reaches the new process. The
    /// old refusal lifted on the first passing respawn. Mutation: record no
    /// pause in `trip` — the second turn passes; ignore the build in
    /// `CodexPause.holds` — the build row stays paused.
    @Test("a tool item pauses: a passing restart still refuses; another Codex or another Glint lifts it")
    func toolPauses() async throws {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(behaviour { $0.turn = .toolItem("webSearch") })
        let engine = CodexTestbed.engine(host, learnStore: store)
        let first = await collect(await engine.start(CodexTestbed.request(user: userText)))
        #expect(first.last?.error?.kind == .toolInAnswer)
        #expect(store.pause() == CodexPause(reason: .toolInAnswer, cliVersion: "0.155.1", glintBuild: "0.4.0 (1)",
                                            since: try #require(store.pause()?.since)))

        // The Codex is the same, and now answers as a clean one would.
        host.behaviour = .standard
        let again = await collect(await engine.start(CodexTestbed.request(user: "Rewrite this other secret")))
        #expect(again.last?.error?.kind == .toolInAnswer)
        #expect(host.launches.count == 2)
        let second = try #require(host.last)
        #expect(!second.methods.contains("thread/start"), "refused before any thread")
        #expect(!sent("other secret", to: second))

        // Another Glint build lifts it.
        let rebuilt = CodexTestbed.engine(host, learnStore: store, glintBuild: "0.4.1 (2)")
        #expect(await collect(await rebuilt.start(CodexTestbed.request())).last?.isDone == true)
        #expect(store.pause() == nil)
        await rebuilt.shutdown()
        await engine.shutdown()
        await conforms(host)
    }

    /// The pause is checked again once the thread names the version: a
    /// Codex whose user agent names none is not let through by it.
    /// Mutation: drop the check after `thread/start` — the turn runs.
    @Test("a Codex whose user agent names no version is held by its thread's")
    func pausedByTheThread() async throws {
        let store = InMemoryCodexLearnStore()
        store.setPause(CodexPause(reason: .toolInAnswer, cliVersion: "0.155.1", glintBuild: "0.4.0 (1)",
                                  since: Date()))
        let host = FakeCodexHost(behaviour { $0.userAgent = "glint (Mac OS 15.7.7; x86_64)" })
        let engine = CodexTestbed.engine(host, learnStore: store)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText)))
        #expect(events.last?.error?.kind == .toolInAnswer)
        let process = try #require(host.last)
        #expect(process.methods.contains("thread/start"), "the version came from the thread")
        #expect(!process.methods.contains("turn/start"))
        #expect(!sent("a secret", to: process))
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a pause lifts on another Codex version")
    func anotherVersionLifts() async throws {
        let store = InMemoryCodexLearnStore()
        store.setPause(CodexPause(reason: .toolInAnswer, cliVersion: "0.155.1", glintBuild: "0.4.0 (1)",
                                  since: Date()))
        let host = FakeCodexHost(behaviour { $0.reportsVersion = "0.155.2" })
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        #expect(store.pause() == nil)
        await engine.shutdown()
        await conforms(host)
    }

    /// An item of a type the pinned schema does not name is the changed
    /// words, and pauses too; a plan, a sleep or a review's marker refuses
    /// its own turn and pauses nothing. Mutation: return `.safety` for an
    /// unknown type in `CodexStop.item` — the first row reads
    /// `.invariantFailed` and records no pause.
    @Test("an unknown item pauses in the changed words; a plan refuses its turn alone",
          arguments: [("brandNewItem", EngineError.Kind.cliChanged, true), ("plan", .invariantFailed, false),
                      ("commandExecution", .toolInAnswer, true)])
    func items(type: String, kind: EngineError.Kind, pauses: Bool) async throws {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(behaviour { $0.turn = .toolItem(type) })
        let engine = CodexTestbed.engine(host, learnStore: store)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.error?.kind == kind)
        #expect((store.pause() != nil) == pauses)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { host.last?.isRunning == false })
        await engine.shutdown()
        await conforms(host)
    }

    @Test("the item rule, as a table: four are text, eleven a tool, four a turn's refusal, the rest unknown")
    func itemRule() {
        for type in CodexProtocol.allowedItemTypes { #expect(CodexStop.item(type) == nil, "\(type)") }
        for type in CodexStop.toolItemTypes {
            guard case .toolInAnswer = CodexStop.item(type) else {
                Issue.record("\(type) is not a tool")
                continue
            }
        }
        for type in CodexStop.perTurnItemTypes {
            guard case .safety = CodexStop.item(type) else {
                Issue.record("\(type) is not a turn's refusal")
                continue
            }
        }
        guard case .unknownItem = CodexStop.item(nil), case .unknownItem = CodexStop.item("somethingElse") else {
            Issue.record("an unknown item is not one")
            return
        }
        // The pinned schema's 19 variants, unchanged from 0.155.1 to 0.172.0.
        #expect(CodexProtocol.allowedItemTypes.count + CodexStop.toolItemTypes.count
            + CodexStop.perTurnItemTypes.count == 19)
        #expect(CodexProtocol.allowedItemTypes.isDisjoint(with: CodexStop.toolItemTypes))
        #expect(CodexStop.toolItemTypes.isDisjoint(with: CodexStop.perTurnItemTypes))
    }

    @Test("a pause holds for its version and its build, and for a Codex that names none on the same build")
    func holds() {
        let pause = CodexPause(reason: .unknownItem, cliVersion: "0.172.0", glintBuild: "1.0 (7)", since: Date())
        #expect(pause.holds(cliVersion: "0.172.0", glintBuild: "1.0 (7)"))
        #expect(pause.holds(cliVersion: nil, glintBuild: "1.0 (7)"))
        #expect(!pause.holds(cliVersion: "0.173.0", glintBuild: "1.0 (7)"))
        #expect(!pause.holds(cliVersion: "0.172.0", glintBuild: "1.0 (8)"))
        #expect(pause.stop.engineError(versionChanged: false).kind == .cliChanged)
        let tool = CodexPause(reason: .toolInAnswer, cliVersion: "0.172.0", glintBuild: "1.0 (7)", since: Date())
        #expect(tool.stop.engineError(versionChanged: false).kind == .toolInAnswer)
    }

    /// The pause is kept as Glint's own defaults hold it, nothing of the
    /// user's, and read back as strictly as it is written: a forged reason,
    /// version or build is no pause at all.
    @Test("the stored pause, comforts and versions round-trip, and a forged one reads as none")
    func stored() throws {
        try withScratchDefaults("codexPauseStore") { defaults in
            let store = UserDefaultsCodexLearnStore(defaults: defaults)
            let since = Date(timeIntervalSince1970: 1_800_000_000)
            let pause = CodexPause(reason: .toolInAnswer, cliVersion: "0.172.0", glintBuild: "1.0 (7)", since: since)
            store.setPause(pause)
            #expect(UserDefaultsCodexLearnStore(defaults: defaults).pause() == pause)
            store.setPause(nil)
            #expect(store.pause() == nil)
            for forged: [String: Any] in [
                ["reason": "somethingElse", "cliVersion": "0.172.0", "glintBuild": "1.0", "since": 1.0],
                ["reason": "toolInAnswer", "cliVersion": "../../x", "glintBuild": "1.0", "since": 1.0],
                ["reason": "toolInAnswer", "cliVersion": "0.172.0", "glintBuild": "1.0\n<x>", "since": 1.0],
                ["reason": "toolInAnswer", "cliVersion": "0.172.0", "glintBuild": "1.0"],
            ] {
                defaults.set(forged, forKey: GlintPreferenceKey.codexPause.rawValue)
                #expect(store.pause() == nil, "\(forged)")
            }

            store.record(.noEffort, forCLIVersion: "0.172.0")
            store.record(.noStrictConfig, forCLIVersion: "0.172.0")
            store.record(.noEffort, forCLIVersion: "not a version")
            #expect(UserDefaultsCodexLearnStore(defaults: defaults).comforts(forCLIVersion: "0.172.0")
                == [.noEffort, .noStrictConfig])
            #expect(store.comforts(forCLIVersion: "not a version") == [])
            store.recordSeen(cliVersion: "0.172.0")
            store.recordPassing(cliVersion: "0.171.0")
            store.recordSeen(cliVersion: "nope nope")
            #expect(UserDefaultsCodexLearnStore(defaults: defaults).versions()
                == CodexVersionsSeen(lastSeen: "0.172.0", lastPassing: "0.171.0"))
        }
    }
}

// MARK: - §5.7: the words

@Suite("codex: which words a stop shows", .timeLimit(.minutes(5)))
struct CodexStopWordsTests {
    /// A safety refusal on a Codex this build knows keeps "needs attention";
    /// on another — no history, and not a version this build was verified on
    /// — it is most likely Codex that changed. Once a version has passed, a
    /// safety refusal on it is the user's Mac, not Codex. Mutation: return
    /// `false` from `CodexStop.versionChanged` — the unseen row reads
    /// `.invariantFailed`.
    @Test("a hook on the tested Codex needs attention; on an unseen one, Codex changed; once it passed, attention again")
    func safetyWords() async throws {
        let store = InMemoryCodexLearnStore()
        let known = FakeCodexHost(behaviour { $0.hook = true })
        let engine = CodexTestbed.engine(known, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.error?.kind == .invariantFailed)
        await engine.shutdown()

        let unseen = FakeCodexHost(behaviour {
            $0.hook = true
            $0.reportsVersion = "0.180.0"
        })
        let changed = CodexTestbed.engine(unseen, learnStore: store)
        #expect(await collect(await changed.start(CodexTestbed.request())).last?.error?.kind == .cliChanged)
        await changed.shutdown()

        // 0.180.0 passes once, then the hook appears.
        let clean = FakeCodexHost(behaviour { $0.reportsVersion = "0.180.0" })
        let passing = CodexTestbed.engine(clean, learnStore: store)
        #expect(await collect(await passing.start(CodexTestbed.request())).last?.isDone == true)
        #expect(store.versions().lastPassing == "0.180.0")
        await passing.shutdown()
        let again = CodexTestbed.engine(unseen, learnStore: store)
        #expect(await collect(await again.start(CodexTestbed.request())).last?.error?.kind == .invariantFailed)
        await again.shutdown()
        await conforms(known)
        await conforms(unseen)
        await conforms(clean)
    }

    @Test("the rule, as a value", arguments: [
        ("0.155.1", nil, false), ("0.172.0", nil, true), ("0.172.0", "0.172.0", false), ("0.155.1", "0.172.0", true),
    ] as [(String, String?, Bool)])
    func versionChanged(version: String, lastCompleted: String?, changed: Bool) {
        #expect(CodexStop.versionChanged(version, lastCompleted: lastCompleted) == changed)
        #expect(!CodexStop.versionChanged(nil, lastCompleted: lastCompleted), "an unknown version says nothing")
        #expect(CodexStop.safety("x").engineError(versionChanged: changed).kind == (changed ? .cliChanged : .invariantFailed))
        #expect(CodexStop.cliChanged("x").engineError(versionChanged: false).kind == .cliChanged)
        #expect(CodexStop.managed("x").engineError(versionChanged: true).kind == .managed)
    }

    @Test("a managed policy is the managed words; a flag still on is Codex changed — never needs attention")
    func ownWords() async {
        let managed = FakeCodexHost(behaviour { $0.requirements = ["allowedWebSearchModes": ["live"]] })
        let engine = CodexTestbed.engine(managed)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.error?.kind == .managed)
        #expect(await engine.status() == .error(
            "ChatGPT engine needs attention: a managed Codex policy is in force on this Mac, and it can override Glint's settings"))
        await engine.shutdown()

        let stuck = FakeCodexHost(behaviour { $0.enabledFeatures = ["view_image"] })
        let other = CodexTestbed.engine(stuck)
        #expect(await collect(await other.start(CodexTestbed.request())).last?.error?.kind == .cliChanged)
        await other.shutdown()
        await conforms(managed)
        await conforms(stuck)
    }
}

// MARK: - XR-17 and XR-22: control processes, and the account last

@Suite("codex: a control process, and the account after the thread", .timeLimit(.minutes(5)))
struct CodexStartupOrderTests {
    /// XR-17: a status or a sign-in needs only `codexHome` and the managed
    /// policy, so a Codex whose features Glint would refuse can still sign
    /// in (OWNER-CHECKS 703). Mutation: run every server check on a control
    /// spawn — its methods gain the config, skills, hooks and plugins.
    @Test("a status asks a control process only initialize, the policy and the account")
    func controlSpawn() async throws {
        let host = FakeCodexHost(behaviour { $0.enabledFeatures = ["brand_new_tool"]; $0.hook = true })
        let engine = CodexTestbed.engine(host)
        #expect(await engine.status() == .ready(Account(email: "owner@example.com", plan: "plus")))
        #expect(host.last?.methods == ["initialize", "configRequirements/read", "account/read"])
        let signIn = await engine.beginSignIn(.deviceCode)
        var iterator = signIn.makeAsyncIterator()
        guard case .challenge = await iterator.next() else {
            Issue.record("the sign-in did not start")
            return
        }
        await engine.cancelSignIn()
        // A turn on it runs every check first, and refuses.
        #expect(await collect(await engine.start(CodexTestbed.request(user: userText))).last?.error?.kind
            == .invariantFailed)
        #expect(!host.processes.contains { sent("a secret", to: $0) })
        await engine.shutdown()
        await conforms(host)
    }

    /// The design's test for XR-17: a control-spawned process's thread runs
    /// the server checks, so a skill enabled there refuses.
    @Test("a skill on a control-spawned process refuses its thread")
    func controlSpawnThreadChecks() async throws {
        let host = FakeCodexHost(behaviour { $0.enabledSkill = true })
        let engine = CodexTestbed.engine(host)
        #expect(await engine.status() == .ready(Account(email: "owner@example.com", plan: "plus")))
        let events = await collect(await engine.start(CodexTestbed.request(user: userText)))
        #expect(events.last?.error?.message.hasSuffix("a Codex skill is enabled") == true)
        #expect(host.launches.count == 1)
        #expect(host.last?.methods.contains("thread/start") == false)
        await engine.shutdown()
        await conforms(host)
    }

    /// XR-22: signed out, the thread's checks still run — the features, the
    /// MCP servers, the apps and `thread/start`'s echo — on a thread that
    /// carries only Glint's own prompt; the account then says signed out.
    /// Mutation: ask the account before the thread — no `thread/start`.
    @Test("signed out, every thread check runs on Glint's own prompt, then the account says signed out")
    func signedOut() async throws {
        let host = FakeCodexHost(behaviour { $0.account = .signedOut })
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText, system: "My skills")))
        #expect(events.last?.error?.kind == .notSignedIn)
        let process = try #require(host.last)
        #expect(process.methods == CodexTestbed.serverChecks
            + ["model/list", "thread/start", "experimentalFeature/list", "mcpServerStatus/list", "app/installed",
               "account/read", "thread/unsubscribe"])
        #expect(process.request("thread/start")?["params"]?["developerInstructions"] == .string(PromptBuilder.systemPrompt()))
        #expect(!sent("My skills", to: process), "nothing of the user's reaches a signed-out process")
        #expect(!sent("a secret", to: process))
        await engine.shutdown()
        await conforms(host)
    }

    /// Signed in, with a prompt of the user's: the checking thread carries
    /// Glint's own, is dropped once the account passes, and the
    /// conversation's thread carries the user's and is checked again.
    /// Mutation: start the first thread with the request's prompt — the
    /// first `thread/start` carries "My skills".
    @Test("a prompt of the user's goes only to a thread on a process whose account has passed")
    func userPromptAfterTheAccount() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request(system: "My skills")))
        #expect(events.last?.isDone == true)
        let process = try #require(host.last)
        #expect(process.request("thread/start", 0)?["params"]?["developerInstructions"]
            == .string(PromptBuilder.systemPrompt()))
        #expect(process.request("thread/start", 1)?["params"]?["developerInstructions"] == "My skills")
        let methods = process.methods
        let account = try #require(methods.firstIndex(of: "account/read"))
        let threads = methods.indices.filter { methods[$0] == "thread/start" }
        #expect(threads.count == 2 && threads[0] < account && account < threads[1])
        #expect(process.request("turn/start")?["params"]?["threadId"] == "thread-2")
        // The next conversation on the same process needs no checking thread.
        _ = await collect(await engine.start(CodexTestbed.request(system: "Other skills")))
        #expect(process.request("thread/start", 2)?["params"]?["developerInstructions"] == "Other skills")
        await engine.shutdown()
        await conforms(host)
    }
}

// MARK: - XR-22 after account/updated

/// `account/updated` on a running process: the account, and so its models,
/// may have changed. The account is asked again before anything of the
/// user's is written to the process — a new conversation's thread, the
/// conversation's own thread, and a follow-up — and the models are read
/// again for the next first turn (F2b, the safety-core review of
/// 2026-11-29). No test sent the notification before.
@Suite("codex: after account/updated, the account and the models are read again", .timeLimit(.minutes(5)))
struct CodexAccountUpdatedTests {
    private static let signedOut = #"{"method":"account/updated","params":{"authMode":null,"planType":null}}"#
    private static let signedIn = #"""
    {"method":"account/updated","params":{"authMode":"chatgpt","planType":"plus","reason":"workspaceRoutingReady"}}
    """#

    /// A first conversation, then the notification. Its first thread passed
    /// with the account's first read.
    private func afterAccountUpdated(_ notification: String, signedOutFromCall: Int? = nil,
                                     effort: Effort = .low) async throws -> (FakeCodexHost, CodexEngine,
                                                                             FakeCodexProcess)
    {
        let host = FakeCodexHost(behaviour { $0.accountSignedOutFromCall = signedOutFromCall })
        let engine = CodexTestbed.engine(host)
        let first = await collect(await engine.start(CodexTestbed.request(system: "A", effort: effort)))
        #expect(first.last?.isDone == true)
        let process = try #require(host.last)
        #expect(process.methods.filter { $0 == "account/read" }.count == 1)
        process.emit(notification)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.models == nil })
        return (host, engine, process)
    }

    /// Mutation: keep `accountVerified` in the handler — the user's prompt
    /// reaches `thread/start` on a process that is signed out.
    @Test("a new conversation's thread carries only Glint's prompt until the account passes again")
    func newThread() async throws {
        let (host, engine, process) = try await afterAccountUpdated(Self.signedOut, signedOutFromCall: 2)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText, system: "My skills")))
        #expect(events.last?.error?.kind == .notSignedIn)
        let prompts = process.values.filter { $0["method"]?.stringValue == "thread/start" }
            .compactMap { $0["params"]?["developerInstructions"]?.stringValue }
        #expect(!prompts.contains("My skills"), "the user's prompt reached a signed-out process")
        #expect(!sent("My skills", to: process))
        #expect(!sent("a secret", to: process))
        await engine.shutdown()
        await conforms(host)
    }

    /// Mutation: return early in `prepareSession` without asking the account
    /// — the selection is written to the signed-out process.
    @Test("the same conversation's next turn is not written before the account passes again")
    func sameThread() async throws {
        let (host, engine, process) = try await afterAccountUpdated(Self.signedOut, signedOutFromCall: 2)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText, system: "A")))
        #expect(events.last?.error?.kind == .notSignedIn, "\(String(describing: events.last))")
        #expect(process.methods.filter { $0 == "account/read" }.count == 2)
        #expect(process.methods.filter { $0 == "turn/start" }.count == 1)
        #expect(!sent("a secret", to: process), "the selection reached a process whose account changed, unchecked")
        await engine.shutdown()
        await conforms(host)
    }

    /// Mutation: drop the follow-up's account check — the follow-up is
    /// written to the signed-out process.
    @Test("a follow-up is not written before the account passes again")
    func followUpSignedOut() async throws {
        let (host, engine, process) = try await afterAccountUpdated(Self.signedOut, signedOutFromCall: 2)
        let more = await collect(await engine.followUp(PromptBuilder.followUp(prompt: "Shorter, a secret")))
        #expect(more.last?.error?.kind == .notSignedIn, "\(String(describing: more.last))")
        #expect(process.methods.filter { $0 == "turn/start" }.count == 1)
        #expect(!sent("a secret", to: process), "the follow-up reached a process whose account changed, unchecked")
        await engine.shutdown()
        await conforms(host)
    }

    /// The same account, still signed in (0.172.0 sends the notification
    /// when a workspace's routing is ready, "for the same authenticated
    /// owner"): the follow-up continues the conversation after one more
    /// account read. Ending the conversation instead would break every
    /// follow-up on that process. Mutation: refuse a follow-up whenever the
    /// account is not verified — "There is no conversation to follow up".
    @Test("a follow-up on a process still signed in continues, after one more account read")
    func followUpSignedIn() async throws {
        let (host, engine, process) = try await afterAccountUpdated(Self.signedIn)
        let more = await collect(await engine.followUp(PromptBuilder.followUp(prompt: "shorter")))
        #expect(more.last?.isDone == true, "\(String(describing: more.last))")
        let methods = process.methods
        let reads = methods.indices.filter { methods[$0] == "account/read" }
        let turns = methods.indices.filter { methods[$0] == "turn/start" }
        #expect(reads.count == 2 && turns.count == 2 && reads[1] < turns[1], "\(methods)")
        await engine.shutdown()
        await conforms(host)
    }

    /// The models went with the account, and are read again before the next
    /// first turn: its effort is still the user's, on a new thread and on
    /// the conversation's own. Mutation: leave `modelsRead` set in the
    /// handler — no second `model/list`, and no effort.
    @Test("the next first turn reads the models again and sends the user's effort, on a new thread or the same",
          arguments: ["B", "A"])
    func effortAfterward(system: String) async throws {
        let (host, engine, process) = try await afterAccountUpdated(Self.signedIn, effort: .high)
        #expect(process.request("turn/start", 0)?["params"]?["effort"] == "high")
        let second = await collect(await engine.start(CodexTestbed.request(system: system, effort: .high)))
        #expect(second.last?.isDone == true, "\(String(describing: second.last))")
        #expect(process.methods.filter { $0 == "model/list" }.count == 2)
        #expect(process.request("turn/start", 1)?["params"]?["effort"] == "high")
        #expect(await engine.models != nil)
        await engine.shutdown()
        await conforms(host)
    }
}

// MARK: - XR-7: --strict-config is a comfort flag

@Suite("codex: --strict-config is a comfort flag", .timeLimit(.minutes(5)))
struct CodexStrictConfigTests {
    /// A Codex that dies at start-up under the flag, naming it, is spawned
    /// once without it, every live check decides, and the version keeps it
    /// off — the next launch spawns without it at once. Mutation: record the
    /// drop before the server checks pass — `serverChecksDecide` records it.
    @Test("a start-up death under --strict-config: once without it, the checks decide, the version keeps it off")
    func dropped() async throws {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(behaviour { $0.rejectsStrictConfig = true })
        let engine = CodexTestbed.engine(host, learnStore: store)
        let events = await collect(await engine.start(CodexTestbed.request()))
        #expect(events.last?.isDone == true)
        #expect(host.launches.map { $0.arguments.contains(CodexRecipe.strictConfigFlag) } == [true, false])
        #expect(store.comforts(forCLIVersion: "0.155.1") == .noStrictConfig)
        // What stderr said went once `initialize` was answered, before a line
        // of the user's. Mutation: never close the window — this goes red.
        #expect(host.last?.startupWindowIsClosed == true)
        await engine.shutdown()

        let relaunched = FakeCodexHost(behaviour { $0.rejectsStrictConfig = true })
        let again = CodexTestbed.engine(relaunched, learnStore: store)
        #expect(await collect(await again.start(CodexTestbed.request())).last?.isDone == true)
        #expect(relaunched.launches.map { $0.arguments.contains(CodexRecipe.strictConfigFlag) } == [false])
        await again.shutdown()
        await conforms(host)
        await conforms(relaunched)
    }

    /// Each of Glint's words as `--strict-config` names a key it refuses
    /// (config/src/strict_config.rs at rust-v0.172.0, read as text).
    @Test("a start-up death naming a key Glint wrote is attributed to the flag", arguments: [
        "Error: unknown configuration field `features.shell_tool` in /tmp/codex-home/config.toml",
        "Error: unknown configuration field `features.skip_host_skill_discovery`",
        "Error: unknown configuration field `skills.bundled`",
        "Error: unknown configuration field `skills.config.6.name`",
        "Error: unknown configuration field `web_search`",
    ])
    func namedKey(line: String) async throws {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(behaviour {
            $0.rejectsStrictConfig = true
            $0.strictConfigError = line
        })
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        #expect(host.launches.map { $0.arguments.contains(CodexRecipe.strictConfigFlag) } == [true, false])
        #expect(store.comforts(forCLIVersion: "0.155.1") == .noStrictConfig)
        await engine.shutdown()
    }

    @Test("without the flag the server checks still decide: a hook refuses, and the flag is not dropped")
    func serverChecksDecide() async throws {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(behaviour {
            $0.rejectsStrictConfig = true
            $0.hook = true
        })
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.error?.kind == .invariantFailed)
        #expect(host.launches.count == 2)
        #expect(store.comforts(forCLIVersion: "0.155.1") == [])
        await engine.shutdown()
        await conforms(host)
    }

    /// R1: a death that names nothing of Glint's — a binary killed at exec,
    /// one built for a newer macOS, a broken shim — is the stop it always
    /// was, with the flag or without it: no second spawn (a second system
    /// dialog for a quarantined binary), not the changed words (no Glint
    /// update helps), no standing refusal, nothing recorded. Mutation:
    /// attribute every death to the flag — two launches, the flag dropped.
    @Test("a start-up death naming nothing of Glint's is a stop like any other: one spawn, no refusal, nothing kept",
          arguments: [true, false])
    func namesNothing(strict: Bool) async throws {
        let store = InMemoryCodexLearnStore()
        if !strict {
            store.recordSeen(cliVersion: "0.155.1")
            store.record(.noStrictConfig, forCLIVersion: "0.155.1")
        }
        let host = FakeCodexHost(behaviour { $0.diesAtStartup = true })
        let engine = CodexTestbed.engine(host, learnStore: store)
        let error = await collect(await engine.start(CodexTestbed.request())).last?.error
        #expect(error?.kind == .processDied)
        #expect(error?.message == "Codex stopped during its start-up check.")
        #expect(host.launches.map { $0.arguments.contains(CodexRecipe.strictConfigFlag) } == [strict])
        #expect(store.comforts(forCLIVersion: "0.155.1") == (strict ? [] : .noStrictConfig))
        // No refusal stands: a status spawns again rather than answering with one.
        if case let .error(message) = await engine.status() {
            #expect(!message.hasPrefix("Codex changed"))
        }
        #expect(host.launches.count == 2)
        await engine.shutdown()
    }

    /// A death under the flag that named it, then one without it that names
    /// nothing: the second is the stop it always was, and the flag is not
    /// dropped for the version. Mutation: record the drop at the first
    /// death — the comforts read `noStrictConfig`.
    @Test("a death that names the flag, then one that names nothing: a stop, after two spawns, nothing kept")
    func flagThenNothing() async throws {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(behaviour {
            $0.rejectsStrictConfig = true
            $0.diesAtStartup = true
        })
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.error?.kind == .processDied)
        #expect(host.launches.map { $0.arguments.contains(CodexRecipe.strictConfigFlag) } == [true, false])
        #expect(store.comforts(forCLIVersion: "0.155.1") == [])
        await engine.shutdown()
    }

    /// A spawn left without the flag that dies at start-up naming a key Glint
    /// wrote is the changed words at once — never another spawn, never a
    /// loop. Mutation: read it as a stop — `.processDied`; spawn once more —
    /// two launches.
    @Test("a spawn without the flag that dies naming Glint's words is Codex changed, with no other spawn")
    func diesWithoutTheFlag() async throws {
        let store = InMemoryCodexLearnStore()
        store.recordSeen(cliVersion: "0.155.1")
        store.record(.noStrictConfig, forCLIVersion: "0.155.1")
        let host = FakeCodexHost(behaviour {
            $0.diesAtStartup = true
            $0.startupError = "Error: invalid type for `features.shell_tool`: expected a boolean"
        })
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.error?.kind == .cliChanged)
        #expect(host.launches.map { $0.arguments.contains(CodexRecipe.strictConfigFlag) } == [false])
        await engine.shutdown()
    }

    @Test("the rule, as a value: only Glint's own words change how Codex is spawned")
    func verdict() {
        #expect(CodexStartupDeath.verdict(strictConfig: true, named: ["--strict-config"]) == .withoutStrictConfig)
        #expect(CodexStartupDeath.verdict(strictConfig: true, named: ["features.x"]) == .withoutStrictConfig)
        #expect(CodexStartupDeath.verdict(strictConfig: false, named: ["web_search"]) == .codexChanged)
        #expect(CodexStartupDeath.verdict(strictConfig: true, named: []) == .stopped)
        #expect(CodexStartupDeath.verdict(strictConfig: false, named: []) == .stopped)
    }

    /// Every key the config holds is one of the words a death is read for,
    /// so a refused key is never taken for a death that named nothing; a
    /// forged learned name is in neither.
    @Test("the words a start-up death is read for cover every key Glint writes, and nothing forged")
    func everyKeyIsAWord() {
        let learned = CodexLearned(features: ["daemon_auto_start", "Bad Name"], skills: ["create-statusline"])
        let words = Set(CodexRecipe.startupErrorWords(learned: learned))
        #expect(words.contains(CodexRecipe.strictConfigFlag))
        var table = ""
        for raw in CodexRecipe.configTOML(learned: learned).split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                table = line.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                if table != "features" { #expect(words.contains(table), "\(table)") }
                continue
            }
            guard let key = line.split(separator: "=").first?.trimmingCharacters(in: .whitespaces), !key.isEmpty
            else { continue }
            switch table {
            case "": #expect(words.contains(key), "\(key)")
            case "features": #expect(words.contains("features.\(key)"), "\(key)")
            default: break
            }
        }
        #expect(words.contains("features.daemon_auto_start"))
        #expect(!words.contains { $0.contains("Bad Name") })
    }

    @Test("the version a user agent names", arguments: [
        ("glint/0.155.1 (Mac OS 15.7.7; x86_64) unknown (glint; 0)", "0.155.1"),
        ("glint/0.172.0-alpha.1 (Mac OS)", "0.172.0-alpha.1"), ("glint (Mac OS)", nil), ("glint/x.y", nil),
        ("", nil),
    ] as [(String, String?)])
    func userAgent(agent: String, version: String?) {
        #expect(CodexProtocol.version(fromUserAgent: agent) == version)
    }
}

// MARK: - XR-10, XR-15: config layers and warnings

@Suite("codex: config warnings are checked again, not refused", .timeLimit(.minutes(5)))
struct CodexConfigWarningTests {
    @Test("an unknown layer that holds nothing passes on the engine")
    func unknownEmptyLayer() async {
        let host = FakeCodexHost(behaviour { $0.extraLayers = [["name": ["type": "remoteDefaults"], "version": "v",
                                                                "config": [:]]] })
        let engine = CodexTestbed.engine(host)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        await engine.shutdown()
        await conforms(host)
    }

    /// XR-15: a `configWarning` mid-turn no longer ends it; the config and
    /// the features are read again, and pass. Mutation: keep `configWarning`
    /// a tripwire — the turn ends refused.
    @Test("a configWarning mid-turn re-reads the config and the features, and the turn goes on")
    func warningRechecks() async throws {
        let host = FakeCodexHost(behaviour {
            $0.turn = .notification(#"{"method":"configWarning","params":{"summary":"unknown key","path":"@CONFIG_FILE@"}}"#)
        })
        let engine = CodexTestbed.engine(host)
        // Glint's own prompt: one thread, so one feature read before the turn.
        let events = await collect(await engine.start(CodexTestbed.request(system: PromptBuilder.systemPrompt())))
        #expect(events.last?.isDone == true)
        #expect(ClaudeTestbed.text(events) == CodexWireFixtures.answer)
        let process = try #require(host.last)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.rechecksRun == 2 })
        #expect(process.methods.filter { $0 == "config/read" }.count == 2)
        #expect(process.methods.filter { $0 == "experimentalFeature/list" }.count == 2)
        #expect(process.isRunning)
        await engine.shutdown()
        await conforms(host)
    }

    /// The re-check is the same check: a flag reported on since trips.
    /// Mutation: skip the feature re-check — the process lives.
    @Test("a configWarning whose re-check finds a flag on trips")
    func warningFindsAFlag() async throws {
        let calls = CallCount()
        let host = FakeCodexHost(behaviour {
            $0.turn = .hold(lines: 1)
            $0.featureEdit = { data in
                guard calls.next() >= 2 else { return data }
                return data.map { $0["name"]?.stringValue == "view_image" ? $0.with("enabled", true) : $0 }
            }
        })
        let engine = CodexTestbed.engine(host)
        let stream = await engine.start(CodexTestbed.request(system: PromptBuilder.systemPrompt()))
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("turn/start") })
        process.emit(#"{"method":"configWarning","params":{"summary":"x"}}"#)
        let tripped = await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning }
        #expect(tripped)
        // The turn is held: an engine that did not trip would hold the
        // consumer past the time limit.
        if !tripped { await engine.shutdown() }
        #expect(await consumer.value.last?.error?.kind == .cliChanged)
        await engine.shutdown()
        await conforms(host)
    }

    /// The same for a flag a learn could switch off: a new default-on flag
    /// on a live process is never learned there, and the turn does not run
    /// on with it (F1, the safety-core review of 2026-11-29). The test
    /// above reaches only a flag Glint wrote off. Mutation: trip only on
    /// `.refused` in `recheckFeatures` — the process lives.
    @Test("a configWarning whose re-check finds a new default-on flag trips, and learns nothing")
    func warningFindsALearnableFlag() async throws {
        let calls = CallCount()
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(behaviour {
            $0.turn = .hold(lines: 1)
            $0.featureEdit = { data in
                guard calls.next() >= 2 else { return data }
                return data + [["name": "brand_new_helper", "stage": "stable", "displayName": nil, "description": nil,
                                "announcement": nil, "enabled": true, "defaultEnabled": true]]
            }
        })
        let engine = CodexTestbed.engine(host, learnStore: store)
        let stream = await engine.start(CodexTestbed.request(system: PromptBuilder.systemPrompt()))
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("turn/start") })
        process.emit(#"{"method":"configWarning","params":{"summary":"x"}}"#)
        let tripped = await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning }
        #expect(tripped, "the re-check let a new default-on flag run")
        if !tripped { await engine.shutdown() }
        #expect(await consumer.value.last?.error?.kind == .cliChanged)
        #expect(store.allLearned() == .none, "no learn on a live process")
        await engine.shutdown()
        await conforms(host)
    }

    /// The engine's half of F5 (the safety-core review of 2026-11-29): an
    /// MDM layer found by a configWarning's re-read mid-turn ends the turn
    /// `.managed` after its text has streamed — the one way that kind comes
    /// with text, which `SessionRules.discardsStreamedText` [UI] and
    /// `ConversationLedger.records` [Core] then throw away.
    @Test("a configWarning whose config re-read finds a managed layer ends the turn .managed, after text")
    func warningFindsAManagedLayer() async throws {
        let host = FakeCodexHost(behaviour {
            $0.turn = .hold(lines: 6)
            $0.layersFromCall = (2, [["name": ["type": "mdm"], "version": "v", "config": ["x": 1]]])
        })
        let engine = CodexTestbed.engine(host)
        let stream = await engine.start(CodexTestbed.request(system: PromptBuilder.systemPrompt()))
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.core.turn?.firstDeltaAt != nil })
        process.emit(#"{"method":"configWarning","params":{"summary":"x"}}"#)
        let tripped = await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning }
        #expect(tripped)
        if !tripped { await engine.shutdown() }
        let events = await consumer.value
        #expect(!ClaudeTestbed.text(events).isEmpty, "text streamed before the stop")
        #expect(events.last?.error?.kind == .managed, "\(String(describing: events.last))")
        await engine.shutdown()
        await conforms(host)
    }
}

// MARK: - XR-20, XR-21: how a turn ends, and an effort refused

@Suite("codex: a turn's unknown end and a refused effort", .timeLimit(.minutes(5)))
struct CodexTurnResilienceTests {
    /// Mutation: end every unknown status as Codex changed — the first row
    /// loses its answer.
    @Test("an unknown end after the text is done; with no text, Codex changed",
          arguments: [(true, true), (false, false)])
    func unknownStatus(text: Bool, done: Bool) async throws {
        let host = FakeCodexHost(behaviour { $0.turn = .endsWith(status: "settled", text: text) })
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request()))
        if done {
            #expect(events.last?.isDone == true)
            #expect(ClaudeTestbed.text(events) == CodexWireFixtures.answer)
            #expect(await engine.unknownTurnEndings == 1)
        } else {
            #expect(events.last?.error?.kind == .cliChanged)
            #expect(await engine.unknownTurnEndings == 0)
        }
        await engine.shutdown()
        await conforms(host)
    }

    /// XR-21: a `turn/start` refused for its params, with an effort, is sent
    /// once more without it, and that version is never sent one again.
    /// Mutation: keep the effort on the retry — it is refused again.
    @Test("a turn/start refused for its effort is sent once more without it, and never with one again")
    func effortRefused() async throws {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(behaviour { $0.refusesEffort = true })
        let engine = CodexTestbed.engine(host, learnStore: store)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText, effort: .high)))
        #expect(events.last?.isDone == true)
        let process = try #require(host.last)
        #expect(process.request("turn/start", 0)?["params"]?["effort"] == "high")
        #expect(process.request("turn/start", 1)?["params"]?["effort"] == nil)
        #expect(process.methods.filter { $0 == "turn/start" }.count == 2)
        #expect(store.comforts(forCLIVersion: "0.155.1") == .noEffort)
        await engine.endSession()
        #expect(await collect(await engine.start(CodexTestbed.request(effort: .high))).last?.isDone == true)
        #expect(process.request("turn/start", 2)?["params"]?["effort"] == nil)
        await engine.shutdown()
        await conforms(host)
    }

    /// Only once, and only for an effort: a second refusal, or one with no
    /// effort to drop, ends the turn in the changed words and keeps the
    /// process. A retry refused too says the effort was not what Codex
    /// refused, so the version is not remembered as refusing one (R2, the
    /// safety-core review of 2026-11-29): the next turn carries the user's
    /// effort again. Mutation: record `.noEffort` before the retry is
    /// answered — the comforts hold it and the next turn sends no effort;
    /// retry a refusal that carried no effort — six `turn/start`s.
    @Test("a turn/start refused again, or refused with no effort, is Codex changed after at most two")
    func refusedAgain() async throws {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(behaviour { $0.refused = ["turn/start": -32602] })
        let engine = CodexTestbed.engine(host, learnStore: store)
        let events = await collect(await engine.start(CodexTestbed.request(effort: .high)))
        #expect(events.last?.error?.kind == .cliChanged)
        let process = try #require(host.last)
        #expect(process.methods.filter { $0 == "turn/start" }.count == 2)
        #expect(process.isRunning)
        #expect(store.comforts(forCLIVersion: "0.155.1") == [], "effort dropped though dropping it did not help")
        // The next turn sends the effort again, and is retried once.
        _ = await collect(await engine.start(CodexTestbed.request(system: "B", effort: .high)))
        #expect(process.methods.filter { $0 == "turn/start" }.count == 4)
        #expect(process.request("turn/start", 2)?["params"]?["effort"] == "high")
        // A model the list does not name gets no effort: nothing to drop, so
        // no retry.
        let unlisted = await collect(await engine.start(CodexTestbed.request(system: "C", model: "gpt-unlisted",
                                                                             effort: .high)))
        #expect(unlisted.last?.error?.kind == .cliChanged)
        #expect(process.request("turn/start", 4)?["params"]?["effort"] == nil)
        #expect(process.methods.filter { $0 == "turn/start" }.count == 5)
        await engine.shutdown()
        await conforms(host)
    }
}

// MARK: - XR-23, MD-2: the models

@Suite("codex: the model list on every spawn, and the model echoed back", .timeLimit(.minutes(5)))
struct CodexModelResilienceTests {
    @Test("model/list is read on every spawn")
    func everySpawn() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        _ = await collect(await engine.start(CodexTestbed.request()))
        await engine.shutdown()
        _ = await collect(await engine.start(CodexTestbed.request()))
        #expect(host.processes.map { $0.methods.filter { $0 == "model/list" }.count } == [1, 1])
        await engine.shutdown()
        await conforms(host)
    }

    @Test("an empty list asks for no model; the server's default answers")
    func emptyList() async throws {
        let host = FakeCodexHost(behaviour { $0.emptyModels = true })
        let engine = CodexTestbed.engine(host)
        #expect(await collect(await engine.start(CodexTestbed.request(model: "gpt-5.5"))).last?.isDone == true)
        #expect(host.last?.request("thread/start")?["params"]?["model"] == nil)
        await engine.shutdown()
        await conforms(host)
    }

    /// R7 (the safety-core review, 2026-11-29): a later Codex that renames a
    /// field the schema requires lists models Glint can read none of. That
    /// is a shape Glint does not know, not an empty list: the models stay
    /// unknown and the user's model is asked for as chosen, where an empty
    /// list would give Codex's default in its place. Mutation: drop the
    /// guard in `loadModels` — `thread/start` carries no model.
    @Test("a list whose every entry is unreadable keeps the models unknown, and the model the user chose")
    func unreadableList() async throws {
        let host = FakeCodexHost(behaviour {
            $0.modelEdit = { data in
                data.map { entry in
                    guard case var .object(members) = entry else { return entry }
                    members["reasoningEfforts"] = members.removeValue(forKey: "supportedReasoningEfforts")
                    return .object(members)
                }
            }
        })
        let engine = CodexTestbed.engine(host)
        #expect(await collect(await engine.start(CodexTestbed.request(model: "gpt-5.5"))).last?.isDone == true)
        #expect(host.last?.request("thread/start")?["params"]?["model"] == "gpt-5.5",
                "the user's model was replaced by Codex's default")
        #expect(await engine.models == nil)
        await engine.shutdown()
        await conforms(host)
    }

    /// XR-23: a thread on another name than the one asked for answers — it
    /// was refused on every turn before. Mutation: refuse `.other` in
    /// `threadStart` — the turn is refused.
    @Test("a thread reported on another model still answers")
    func echoedModel() async throws {
        let host = FakeCodexHost(behaviour { $0.reportsModel = "gpt-5.5-2026-11" })
        let engine = CodexTestbed.engine(host)
        #expect(await collect(await engine.start(CodexTestbed.request(model: "gpt-5.5"))).last?.isDone == true)
        await engine.shutdown()
        await conforms(host)
    }
}
