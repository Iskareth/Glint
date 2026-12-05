//  CodexLearnEngineTests.swift — the learn on the engine: a Codex shaped like
//  0.172.0 (`CodexVersionShape`) reaches a passing check after one restart,
//  and every case the owner's rule stops still refuses before anything of
//  the user's is written (the owner's rule of 2026-11-26; design XR-2 to
//  XR-6, §5.1).
//
//  This replaces the old "untested version" test, which reported 0.156.0 on
//  0.155.1's own answers and so passed for the wrong reason: a later Codex
//  differs in what it turns on, not in the number it reports.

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

private func later(_ edit: (inout CodexVersionShape) -> Void = { _ in }) -> CodexBehaviour {
    var shape = CodexVersionShape.codex0172
    edit(&shape)
    var behaviour = CodexBehaviour.standard
    behaviour.version = shape
    return behaviour
}

/// The table's names for one verdict in read mode.
private func names(_ verdict: String) throws -> [String] {
    let table = try CodexVersionShape.table("0.172.0")
    return (table["flags"]?.arrayValue ?? []).filter { $0.text("read") == verdict }.compactMap { $0.text("name") }
        .sorted()
}

@Suite("codex engine: an unseen Codex (the learn)", .timeLimit(.minutes(5)))
struct CodexLearnEngineTests {
    @Test("0.172.0: one restart with what it turned on switched off, the same checks pass, and the turn runs there")
    func codex0172() async throws {
        let host = FakeCodexHost(later())
        let store = InMemoryCodexLearnStore()
        let paths = CodexTestbed.paths()
        let engine = CodexTestbed.engine(host, paths: paths, learnStore: store)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText, system: "System A")))
        #expect(ClaudeTestbed.text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true)

        #expect(host.launches.count == 2, "one restart, no more")
        let first = try #require(host.processes.first)
        let second = try #require(host.last)
        #expect(!first.methods.contains("turn/start"))
        #expect(!sent("a secret", to: first), "nothing of the user's reached the process that taught Glint")
        #expect(!first.isRunning)
        // The process with a skill to learn got Glint's own prompt, never the
        // request's (S2-16).
        #expect(first.request("thread/start")?["params"]?["developerInstructions"]
            == .string(PromptBuilder.systemPrompt()))
        // Every check ran again on the new process — a checking thread on
        // Glint's own prompt, the account, then the conversation's thread
        // with the request's prompt (XR-22) — then the turn.
        #expect(second.methods == CodexTestbed.serverChecks + CodexTestbed.userPromptThreadChecks + ["turn/start"])
        #expect(second.request("thread/start", 0)?["params"]?["developerInstructions"]
            == .string(PromptBuilder.systemPrompt()))
        #expect(second.request("thread/start", 1)?["params"]?["developerInstructions"] == "System A")
        #expect(!sent("System A", to: first), "nor the request's prompt")

        let switchOff = try names("switchOff")
        #expect(store.learned(forCLIVersion: "0.172.0") == CodexLearned(features: switchOff, skills: ["create-statusline"]))
        #expect(store.everSwitchedOff() == Set(switchOff))
        let config = try String(contentsOf: paths.configFile, encoding: .utf8)
        #expect(config == CodexRecipe.configTOML(learned: CodexLearned(features: switchOff, skills: ["create-statusline"])))
        for name in try names("keepAtDefault") {
            #expect(!config.contains("\(name) = "), "\(name) is never switched off")
        }

        let adaptation = try #require(await engine.lastAdaptation)
        #expect(adaptation.cliVersion == "0.172.0")
        #expect(adaptation.restarted)
        #expect(adaptation.learnedOff.features == switchOff)
        #expect(adaptation.keptAtDefault == (try names("keepAtDefault")))
        #expect(adaptation.removedByStage == ["realtime_conversation", "worktrees"])
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a version already learned needs no restart: the next launch writes what it taught")
    func nextLaunch() async throws {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(later())
        let engine = CodexTestbed.engine(host, learnStore: store)
        await engine.warm()
        #expect(host.launches.count == 2)
        await engine.shutdown()

        let relaunched = FakeCodexHost(later())
        let again = CodexTestbed.engine(relaunched, learnStore: store)
        let events = await collect(await again.start(CodexTestbed.request()))
        #expect(events.last?.isDone == true)
        #expect(relaunched.launches.count == 1)
        #expect(await again.lastAdaptation?.restarted == false)
        await again.shutdown()
        await conforms(host)
        await conforms(relaunched)
    }

    @Test("a flag Glint switched off that is still on refuses after the one restart, and at once after that")
    func stuckOn() async throws {
        let host = FakeCodexHost(later { $0.stuckOn = ["cli_daybreak"] })
        let engine = CodexTestbed.engine(host)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText)))
        let error = try #require(events.last?.errorKind)
        #expect(error == .cliChanged)
        #expect(host.launches.count == 2)
        #expect(!host.processes.contains { $0.methods.contains("turn/start") })
        #expect(!host.processes.contains { sent("a secret", to: $0) })
        guard case let .error(refusal) = try #require(events.last) else { return }
        #expect(refusal.message.hasSuffix("a Codex feature Glint does not allow is enabled (cli_daybreak)"))

        // The next try: refused on its first process, without a restart.
        #expect(await collect(await engine.start(CodexTestbed.request(user: userText))).last?.errorKind
            == .cliChanged)
        #expect(host.launches.count == 3)
        #expect(!host.processes.contains { sent("a secret", to: $0) })
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a restart that finds something new to learn refuses, and that version never restarts again")
    func noSecondLearn() async throws {
        // A flag reported only once a learned one is switched off: the
        // restart is the first to see it.
        var behaviour = later()
        behaviour.featureEdit = { data in
            let learnedOff = data.contains { $0["name"]?.stringValue == "cli_daybreak" && $0["enabled"]?.boolValue == false }
            guard learnedOff else { return data }
            return data + [["name": "brand_new_after_restart", "stage": "stable", "enabled": true, "defaultEnabled": true]]
        }
        let host = FakeCodexHost(behaviour)
        let store = InMemoryCodexLearnStore()
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request(user: userText))).last?.errorKind
            == .cliChanged)
        #expect(host.launches.count == 2)
        #expect(!store.learned(forCLIVersion: "0.172.0").features.contains("brand_new_after_restart"),
                "the restart may not learn")
        #expect(await collect(await engine.start(CodexTestbed.request(user: userText))).last?.errorKind
            == .cliChanged)
        #expect(host.launches.count == 3, "a third spawn on the same version does not restart")
        #expect(!host.processes.contains { sent("a secret", to: $0) })
        await engine.shutdown()
        await conforms(host)
    }

    /// The learn's restart dies under `--strict-config` on a key it learned
    /// (XR-7): the spawn without the flag is still the restart, and may not
    /// learn either (§5.1 a). Mutation: let the strict-less respawn learn
    /// (`mayLearn: true`) — what it reported is recorded.
    @Test("a learn's restart that dies under --strict-config on a learned key is respawned, and still may not learn")
    func restartDiesUnderStrictConfig() async throws {
        var behaviour = later()
        behaviour.featureEdit = { data in
            let learnedOff = data.contains { $0["name"]?.stringValue == "cli_daybreak" && $0["enabled"]?.boolValue == false }
            guard learnedOff else { return data }
            return data + [["name": "brand_new_after_restart", "stage": "stable", "enabled": true, "defaultEnabled": true]]
        }
        behaviour.strictConfigDeath = { written in
            written.features["cli_daybreak"] == false
                ? "Error: unknown configuration field `features.cli_daybreak` in config.toml" : nil
        }
        let host = FakeCodexHost(behaviour)
        let store = InMemoryCodexLearnStore()
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request(user: userText))).last?.errorKind
            == .cliChanged)
        #expect(host.launches.map { $0.arguments.contains(CodexRecipe.strictConfigFlag) } == [true, true, false])
        #expect(store.learned(forCLIVersion: "0.172.0").features.contains("cli_daybreak"))
        #expect(!store.learned(forCLIVersion: "0.172.0").features.contains("brand_new_after_restart"),
                "the restart may not learn, with the flag or without it")
        #expect(!host.processes.contains { sent("a secret", to: $0) })
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a thread that names no version learns nothing: refused as before", arguments: [nil, "not a version"])
    func noVersion(version: String?) async throws {
        var behaviour = later()
        behaviour.threadEdit = { $0.editing(["thread"]) { $0.with("cliVersion", version.map { .string($0) } ?? .null) } }
        let host = FakeCodexHost(behaviour)
        let store = InMemoryCodexLearnStore()
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request(user: userText))).last?.errorKind
            == .cliChanged)
        #expect(host.launches.count == 1)
        #expect(store.allLearned() == .none)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a flag Glint once switched off, now permanent, stops answers at once")
    func graduated() async throws {
        let store = InMemoryCodexLearnStore()
        store.record(CodexLearned(features: ["cli_daybreak"]), forCLIVersion: "0.170.0")
        let host = FakeCodexHost(later { $0.graduated = ["cli_daybreak"] })
        let engine = CodexTestbed.engine(host, learnStore: store)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText)))
        guard case let .error(error) = try #require(events.last) else {
            Issue.record("not refused")
            return
        }
        #expect(error.kind == .cliChanged)
        #expect(error.message.hasSuffix("a feature Glint switches off has become permanent in this Codex (cli_daybreak)"))
        #expect(host.launches.count == 1)
        #expect(!host.processes.contains { sent("a secret", to: $0) })
        await engine.shutdown()
        await conforms(host)
    }

    /// XR-4 through the App's own store: a flag held only in
    /// `engines.chatgpt.everSwitchedOff` — the per-version map pruned, or an
    /// old name no longer validated — is never written off, so only the
    /// engine's reading of that set refuses it (R4, the safety-core review
    /// of 2026-11-29). The test above masks the loss: a name in a version's
    /// map is written off too. Mutation: pass `everSwitchedOff: []` in
    /// `openThread` — the flag is allowed by its stage, and the turn runs.
    @Test("a flag only ever switched off, now permanent, stops answers though no version's map holds it")
    func graduatedOnlyInEver() async throws {
        try await withAsyncScratchDefaults("codexLearnEverOnly") { defaults in
            defaults.set(["cli_daybreak"], forKey: UserDefaultsCodexLearnStore.everKey)
            let store = UserDefaultsCodexLearnStore(defaults: defaults)
            #expect(store.allLearned() == .none)
            #expect(store.everSwitchedOff() == ["cli_daybreak"])
            var behaviour = CodexBehaviour.standard
            behaviour.featureEdit = { $0 + [["name": "cli_daybreak", "stage": "removed", "displayName": nil,
                                             "description": nil, "announcement": nil, "enabled": true,
                                             "defaultEnabled": true]] }
            let host = FakeCodexHost(behaviour)
            let engine = CodexTestbed.engine(host, learnStore: store)
            let events = await collect(await engine.start(CodexTestbed.request(user: userText)))
            guard case let .error(error) = try #require(events.last) else {
                Issue.record("not refused: the turn ran")
                await engine.shutdown()
                return
            }
            #expect(error.kind == .cliChanged)
            #expect(error.message.hasSuffix(
                "a feature Glint switches off has become permanent in this Codex (cli_daybreak)"), "\(error.message)")
            #expect(!host.processes.contains { sent("a secret", to: $0) })
            await engine.shutdown()
            await conforms(host)
        }
    }

    @Test("something no learn may fix beside what one may — an app, an MCP server — refuses at once, nothing learned",
          arguments: ["app", "mcpServer"])
    func notOnlyLearnable(what: String) async throws {
        var behaviour = later()
        if what == "app" { behaviour.app = true } else { behaviour.mcpServer = true }
        let host = FakeCodexHost(behaviour)
        let store = InMemoryCodexLearnStore()
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request(user: userText))).last?.errorKind
            == .cliChanged)
        #expect(host.launches.count == 1, "no restart")
        #expect(store.allLearned() == .none)
        #expect(!host.processes.contains { sent("a secret", to: $0) })
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a skill of the user's is never learned: refused at once")
    func userSkill() async throws {
        let host = FakeCodexHost(later { $0.userSkill = true })
        let store = InMemoryCodexLearnStore()
        let engine = CodexTestbed.engine(host, learnStore: store)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText)))
        guard case let .error(error) = try #require(events.last) else {
            Issue.record("not refused")
            return
        }
        #expect(error.message.hasSuffix("a Codex skill is enabled"))
        #expect(host.launches.count == 1)
        #expect(host.last?.methods.contains("thread/start") == false, "refused at the server checks")
        #expect(store.allLearned() == .none)
        await engine.shutdown()
        await conforms(host)
    }

    /// XR-17 and XR-22: a status needs only a control process, and a turn
    /// signed out still reaches every check — so it learns, restarts once and
    /// passes before the account says signed out, every thread on Glint's
    /// own prompt. The next launch signed in needs no restart.
    @Test("signed out on 0.172.0: the status reads not signed in, and a turn learns before the account says so")
    func signedOut() async throws {
        var behaviour = later()
        behaviour.account = .signedOut
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await engine.status() == .notSignedIn, "a control process asks no feature at all")
        let signIn = await engine.beginSignIn(.deviceCode)
        var iterator = signIn.makeAsyncIterator()
        guard case .challenge = await iterator.next() else {
            Issue.record("the sign-in did not start (OWNER-CHECKS 703)")
            return
        }
        await engine.cancelSignIn()
        #expect(await collect(await engine.start(CodexTestbed.request(user: userText, system: "My skills"))).last?
            .errorKind == .notSignedIn)
        #expect(host.launches.count == 2, "the control process learned, and one restart")
        #expect(!store.learned(forCLIVersion: "0.172.0").isEmpty)
        for process in host.processes {
            for index in 0 ..< 4 {
                guard let thread = process.request("thread/start", index) else { break }
                #expect(thread["params"]?["developerInstructions"] == .string(PromptBuilder.systemPrompt()))
            }
            #expect(!sent("My skills", to: process))
            #expect(!sent("a secret", to: process))
        }
        await engine.shutdown()
        await conforms(host)
    }

    @Test("the status first, then a turn: the control process is checked again, learns, and the turn runs after one restart")
    func statusThenTurn() async throws {
        let host = FakeCodexHost(later())
        let engine = CodexTestbed.engine(host)
        #expect(await engine.status() == .ready(Account(email: "owner@example.com", plan: "plus")))
        #expect(host.launches.count == 1)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText)))
        #expect(events.last?.isDone == true)
        #expect(host.launches.count == 2)
        #expect(!sent("a secret", to: host.processes.first))
        await engine.shutdown()
        await conforms(host)
    }

    @Test("skills/changed on a control process with a skill still to learn does not trip it; the turn learns as before")
    func skillsChangedBeforeTheLearn() async throws {
        let host = FakeCodexHost(later())
        let engine = CodexTestbed.engine(host)
        #expect(await engine.status() == .ready(Account(email: "owner@example.com", plan: "plus")))
        let control = try #require(host.last)
        control.emit(#"{"method":"skills/changed","params":{}}"#)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.rechecksRun == 1 })
        #expect(control.isRunning, "the skill it reported at spawn is not news")
        #expect(await engine.status() == .ready(Account(email: "owner@example.com", plan: "plus")))
        #expect(host.launches.count == 1)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText)))
        #expect(events.last?.isDone == true)
        #expect(host.launches.count == 2)
        #expect(!sent("a secret", to: control))
        await engine.shutdown()
        await conforms(host)
    }

    @Test("skills/changed mid-turn naming a bundled skill new since the pre-flight trips, learnable or not")
    func skillsChangedMidTurn() async throws {
        let store = InMemoryCodexLearnStore()
        let warmHost = FakeCodexHost(later())
        let warmer = CodexTestbed.engine(warmHost, learnStore: store)
        await warmer.warm()
        await warmer.shutdown()

        var behaviour = later { $0.lateSkills = ["make-pdf"] }
        behaviour.turn = .hold(lines: 1)
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host, learnStore: store)
        let stream = await engine.start(CodexTestbed.request(user: userText))
        let consumer = Task { await collect(stream) }
        let process = try #require(await host.first())
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) {
            await engine.liveTurnID != nil && process.methods.contains("turn/start")
        })
        process.emit(#"{"method":"skills/changed","params":{}}"#)
        let ended = await ClaudeTestbed.until(CodexTestbed.wait) { await engine.hasTurnInFlight == false }
        #expect(ended, "a skill enabled on a live server after its checks passed did not end the turn")
        if !ended { await engine.shutdown() }
        #expect(await consumer.value.last?.errorKind == .cliChanged)
        #expect(host.launches.count == 1)
        await engine.shutdown()
        await conforms(host)
        await conforms(warmHost)
    }

    /// A bundled skill that appears on a process whose account has already
    /// passed — the second conversation's server checks find it — is
    /// learned on a thread with Glint's own prompt, never the request's
    /// (S2-16). Mutation: start that thread with the request's prompt when
    /// only a skill is to learn — "System B" reaches the process that taught.
    @Test("a skill that appears on a signed-in process is learned on Glint's own prompt, never the request's")
    func lateSkillLearnsOnGlintsPrompt() async throws {
        let store = InMemoryCodexLearnStore()
        let warmHost = FakeCodexHost(later())
        let warmer = CodexTestbed.engine(warmHost, learnStore: store)
        await warmer.warm()
        await warmer.shutdown()

        let host = FakeCodexHost(later { $0.lateSkills = ["make-pdf"] })
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request(system: "System A"))).last?.isDone == true)
        await engine.endSession()
        let events = await collect(await engine.start(CodexTestbed.request(user: userText, system: "System B")))
        #expect(events.last?.isDone == true)
        #expect(host.launches.count == 2, "the second conversation's checks learned, and one restart")
        let first = try #require(host.processes.first)
        #expect(!sent("System B", to: first), "the request's prompt never reached the process that taught")
        #expect(!sent("a secret", to: first))
        #expect(store.learned(forCLIVersion: "0.172.0").skills.contains("make-pdf"))
        await engine.shutdown()
        await conforms(host)
        await conforms(warmHost)
    }

    @Test("a refusal's re-check learns too, and lifts the refusal after one restart")
    func recheckLearns() async throws {
        var broken = CodexBehaviour.standard
        broken.hook = true
        let host = FakeCodexHost(broken)
        let clock = TestClock()
        let engine = CodexTestbed.engine(host, clock: clock)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.errorKind == .invariantFailed)
        // The user updated Codex: the hook is gone, 0.172.0 is in.
        host.behaviour = later()
        clock.advance(.seconds(31))
        #expect(await engine.status() == .ready(Account(email: "owner@example.com", plan: "plus")))
        #expect(host.launches.count == 3, "the re-check's spawn and its one restart")
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        await engine.shutdown()
        await conforms(host)
    }
}
