//  CodexLaneWTests.swift — lane W's three Codex items (the owner's decisions
//  of 2026-11-27 on lane C's questions): R3, the pause check before
//  `thread/start` only ever holds; R5, a flag learned off on an earlier Codex
//  that a later one deletes outright is reported, never a stop; R8, a stop's
//  words are picked by the last Codex that completed a turn — and the first
//  install on a version this build was not verified on gets the changed
//  words, never "Run self-test" (draft OWNER-CHECKS 750).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private let userText = "Rewrite the text inside <selection>.\n\n<selection>a secret</selection>"

private func collect(_ stream: AsyncThrowingStream<EngineEvent, Error>) async -> [EngineEvent] {
    await ClaudeTestbed.collect(stream)
}

private func behaviour(_ edit: (inout CodexBehaviour) -> Void) -> CodexBehaviour {
    var behaviour = CodexBehaviour.standard
    edit(&behaviour)
    return behaviour
}

private extension EngineEvent {
    var failure: EngineError? { if case let .error(error) = self { error } else { nil } }
}

private func fixtureFeatures() throws -> [JSONValue] {
    let result = try #require(CodexWireFixtures.result(for: "experimentalFeature/list", [:]))
    return result["data"]?.arrayValue ?? []
}

// MARK: - R3

@Suite("codex lane W: the pause check before thread/start only holds (R3)", .timeLimit(.minutes(5)))
struct CodexPauseHoldsOnlyTests {
    /// The user agent names another version than the paused one; the thread
    /// names the paused one. Before R3 the first check lifted the pause on
    /// the user agent's word and the turn ran. Mutation: `mayLift: true`
    /// before `thread/start` — the turn runs and the store loses its pause.
    @Test("a user agent naming another version does not lift a pause the thread then holds")
    func userAgentNeverLifts() async throws {
        let store = InMemoryCodexLearnStore()
        let pause = CodexPause(reason: .toolInAnswer, cliVersion: "0.155.1", glintBuild: "0.4.0 (1)", since: Date())
        store.setPause(pause)
        let host = FakeCodexHost(behaviour { $0.userAgent = "glint/0.155.2 (Mac OS 15.7.7; x86_64) dumb (glint; 0.4.0)" })
        let engine = CodexTestbed.engine(host, learnStore: store)
        let events = await collect(await engine.start(CodexTestbed.request(user: userText)))
        #expect(events.last?.failure?.kind == .toolInAnswer)
        #expect(store.pause() == pause, "the pause is still kept")
        let process = try #require(host.last)
        #expect(process.methods.contains("thread/start"))
        #expect(!process.methods.contains("turn/start"))
        #expect(!(process.written.contains { $0.contains("a secret") }))
        await engine.shutdown()
        await conforms(host)
    }
}

// MARK: - R5

@Suite("codex lane W: a learned flag a later Codex deletes is reported (R5)", .timeLimit(.minutes(5)))
struct CodexLearnedFlagGoneTests {
    @Test("the check: gone since learned is reported and passes; Glint's own gone still refuses")
    func check() throws {
        let base = try fixtureFeatures()
        let written = CodexLearned(features: ["cli_daybreak"])
        let rules = CodexPreflight.FeatureRules.read(written: written, everSwitchedOff: ["cli_daybreak", "old_helper"])
        let gone = CodexPreflight.featureCheck(base, rules: rules)
        #expect(gone.outcome == .passed)
        #expect(gone.goneSinceLearned == ["cli_daybreak", "old_helper"])
        // Reported, on or off, it is not gone.
        let off = base + [["name": "cli_daybreak", "enabled": false, "stage": "stable", "defaultEnabled": true]]
        #expect(CodexPreflight.featureCheck(off, rules: rules).goneSinceLearned == ["old_helper"])
        // Learned for this very version: it must be reported off, and refuses.
        let thisVersion = CodexPreflight.FeatureRules.read(forVersion: written, written: written)
        #expect(CodexPreflight.featureCheck(base, rules: thisVersion).outcome == .refused(
            "experimentalFeature/list did not report every feature Glint switches off as off (cli_daybreak)"))
        // One of Glint's own, deleted outright: refused, never reported as gone.
        let own = "view_image"
        #expect(CodexRecipe.disabledFeatures.contains(own))
        let ownGone = CodexPreflight.featureCheck(base.filter { $0["name"]?.stringValue != own }, rules: rules)
        #expect(ownGone.refusal?.contains("did not report every feature Glint switches off") == true, "\(ownGone)")
        #expect(!ownGone.goneSinceLearned.contains(own))
        // Nothing ever learned: nothing to say.
        #expect(CodexPreflight.featureCheck(base).goneSinceLearned.isEmpty)
        // Rules that do not ask Glint's own to be reported (an act's may be
        // built otherwise): one of Glint's own is still never "gone".
        let loose = CodexPreflight.FeatureRules(profile: .act, allowed: CodexRecipe.allowedEnabledFeatures,
                                                reportedOff: [], writtenOff: Set(CodexRecipe.disabledFeatures),
                                                everSwitchedOff: ["cli_daybreak"])
        let withoutOwn = base.filter { $0["name"]?.stringValue != own }
        #expect(CodexPreflight.featureCheck(withoutOwn, rules: loose).goneSinceLearned == ["cli_daybreak"])
    }

    /// On the engine: learned on 0.171.0, absent from 0.172.0's list — the
    /// answer goes, and the adaptation says so for the watch. Mutation:
    /// drop the line that fills `goneSinceLearned` — the adaptation is
    /// quiet.
    @Test("on the engine: the answer goes and the adaptation names it")
    func engine() async throws {
        let store = InMemoryCodexLearnStore()
        store.record(CodexLearned(features: ["cli_daybreak"]), forCLIVersion: "0.171.0")
        let host = FakeCodexHost(behaviour { $0.reportsVersion = "0.172.0" })
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.isDone == true)
        let adaptation = try #require(await engine.lastAdaptation)
        #expect(adaptation.goneSinceLearned == ["cli_daybreak"])
        #expect(!adaptation.isQuiet)
        #expect(host.launches.count == 1, "no restart: nothing new to learn")
        await engine.shutdown()

        // Glint's own flag deleted outright: Codex changed, nothing sent.
        let own = "view_image"
        #expect(CodexRecipe.disabledFeatures.contains(own))
        let stripped = FakeCodexHost(behaviour {
            $0.reportsVersion = "0.172.0"
            $0.featureEdit = { $0.filter { $0["name"]?.stringValue != own } }
        })
        let refusing = CodexTestbed.engine(stripped, learnStore: store)
        let events = await collect(await refusing.start(CodexTestbed.request(user: userText)))
        #expect(events.last?.failure?.kind == .cliChanged)
        #expect(!(stripped.last?.written.contains { $0.contains("a secret") } ?? true))
        await refusing.shutdown()
        await conforms(host)
        await conforms(stripped)
    }
}

// MARK: - R8 and the first install

@Suite("codex lane W: the words follow the last Codex that completed a turn (R8)", .timeLimit(.minutes(5)))
struct CodexWordsByCompletedTurnTests {
    /// A fresh install on a Codex this build was not verified on, whose
    /// pre-flight refuses: the changed words (750).
    @Test("a fresh install on an unseen Codex that refuses reads Codex changed")
    func firstInstall() async {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexHost(behaviour {
            $0.hook = true
            $0.reportsVersion = "0.190.0"
        })
        let engine = CodexTestbed.engine(host, learnStore: store)
        #expect(await collect(await engine.start(CodexTestbed.request())).last?.failure?.kind == .cliChanged)
        await engine.shutdown()
        await conforms(host)
    }

    /// The first turn after an update passes every check and then trips: its
    /// version was recorded as passing before the turn, so before R8 the row
    /// read "needs attention · Run self-test". Once a turn on it has
    /// completed, a stop there is the user's Mac again. Mutation: pick by
    /// `lastPassing` in `stopError` — the first row reads `.invariantFailed`.
    @Test("a trip on the first turn after an update is Codex changed; after a completed turn, attention")
    func firstTurnAfterUpdate() async throws {
        let store = InMemoryCodexLearnStore()
        store.recordCompleted(cliVersion: "0.155.1")
        let tripping = FakeCodexHost(behaviour {
            $0.turn = .toolItem("plan")
            $0.reportsVersion = "0.180.0"
        })
        let first = CodexTestbed.engine(tripping, learnStore: store)
        #expect(await collect(await first.start(CodexTestbed.request())).last?.failure?.kind == .cliChanged)
        #expect(store.versions().lastPassing == "0.180.0", "its pre-flight passed")
        #expect(store.versions().lastCompleted == "0.155.1", "no turn on it completed")
        await first.shutdown()

        let clean = FakeCodexHost(behaviour { $0.reportsVersion = "0.180.0" })
        let completing = CodexTestbed.engine(clean, learnStore: store)
        #expect(await collect(await completing.start(CodexTestbed.request())).last?.isDone == true)
        #expect(store.versions().lastCompleted == "0.180.0")
        await completing.shutdown()

        let again = CodexTestbed.engine(tripping, learnStore: store)
        #expect(await collect(await again.start(CodexTestbed.request())).last?.failure?.kind == .invariantFailed)
        await again.shutdown()
        await conforms(tripping)
        await conforms(clean)
    }

    @Test("the rule, as a value: by the last completed turn, else the verified list")
    func rule() {
        #expect(CodexStop.versionChanged("0.180.0", lastCompleted: nil))
        #expect(!CodexStop.versionChanged(CodexRecipe.testedVersion, lastCompleted: nil))
        #expect(!CodexStop.versionChanged("0.180.0", lastCompleted: "0.180.0"))
        #expect(CodexStop.versionChanged(CodexRecipe.testedVersion, lastCompleted: "0.180.0"))
    }

    /// The stored `engines.chatgpt.versionsSeen` keeps its key and gains a
    /// field; the other two are untouched, and nothing else is kept.
    @Test("lastCompleted is kept beside lastSeen and lastPassing, under the same key")
    func stored() throws {
        try withScratchDefaults("codexVersionsSeenLaneW") { defaults in
            let store = UserDefaultsCodexLearnStore(defaults: defaults)
            // Completed first: the two later writes must keep it.
            store.recordCompleted(cliVersion: "0.171.0")
            store.recordSeen(cliVersion: "0.172.0")
            store.recordPassing(cliVersion: "0.172.0")
            store.recordCompleted(cliVersion: "not a version")
            #expect(UserDefaultsCodexLearnStore(defaults: defaults).versions()
                == CodexVersionsSeen(lastSeen: "0.172.0", lastPassing: "0.172.0", lastCompleted: "0.171.0"))
            let raw = try #require(defaults.dictionary(forKey: "engines.chatgpt.versionsSeen"))
            #expect(Set(raw.keys) == ["lastSeen", "lastPassing", "lastCompleted"])
            // A stray key is dropped on the next write, never kept.
            var forged = raw
            forged["prompt"] = "a secret"
            defaults.set(forged, forKey: "engines.chatgpt.versionsSeen")
            store.recordCompleted(cliVersion: "0.172.0")
            #expect(Set(try #require(defaults.dictionary(forKey: "engines.chatgpt.versionsSeen")).keys)
                == ["lastSeen", "lastPassing", "lastCompleted"])
        }
    }
}
