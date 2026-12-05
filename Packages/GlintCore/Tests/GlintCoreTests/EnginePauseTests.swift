//  EnginePauseTests.swift — the four keys' states, the breaker's lift by
//  generation alone, and the stored records read as strictly as they are
//  written (the resilience design's §5.4, §5.5, §5.8; lane W).

import Foundation
import Testing
@testable import GlintCore

private let since = Date(timeIntervalSince1970: 1_800_000_000)

private func trip(_ generation: Int = 1, version: String? = "2.1.330", build: String = "1.0 (7)",
                  reason: ActBreaker.Reason? = .resultWithoutAllow) -> ActBreaker.Trip
{
    ActBreaker.Trip(generation: generation, cliVersion: version, glintBuild: build, since: since, reason: reason)
}

private func sticky(_ reason: String = "toolInAnswer", version: String = "0.172.0",
                    build: String = "1.0 (7)") -> EngineStickyPause
{
    EngineStickyPause(reason: reason, cliVersion: version, glintBuild: build, since: since)!
}

private final class FixedStore: EnginePauseStore, @unchecked Sendable {
    var pauses: [EngineID: EngineStickyPause] = [:]
    var trips: [EngineID: ActBreaker.Trip] = [:]
    func stickyPause(for engine: EngineID) -> EngineStickyPause? { pauses[engine] }
    func trip(for engine: EngineID) -> ActBreaker.Trip? { trips[engine] }
}

@Suite("EnginePause: the four keys")
struct EnginePauseStateTests {
    @Test("nothing kept, nothing noted: all four run")
    func allRunning() {
        let pauses = EnginePauses(build: "1.0 (7)")
        for engine in EngineID.allCases {
            for mode in EngineMode.allCases {
                #expect(pauses.state(EnginePauseKey(engine, mode)) == .running)
                #expect(pauses.state(EnginePauseKey(engine, mode)).mayStartTurn)
            }
        }
    }

    /// §5.5's tests: tripped on version A still blocks on version B (the
    /// version is never read), a new build at the same generation still
    /// blocks, a raised generation lifts it, and plain answers are untouched.
    @Test("a trip holds across CLI versions and builds, lifts only by a raised generation, and leaves answers alone")
    func breakerLift() {
        let tripped = trip(1, version: "2.1.330", build: "1.0 (7)")
        var pauses = EnginePauses(trips: [.claude: tripped], build: "1.0 (7)", generations: [.claude: 1, .chatgpt: 1])
        let act = EnginePauseKey(.claude, .acts)
        #expect(pauses.state(act) == .tripped(tripped))
        #expect(!pauses.state(act).mayStartTurn)
        // Answers are untouched; the other engine's acts too.
        #expect(pauses.state(EnginePauseKey(.claude, .answers)) == .running)
        #expect(pauses.state(EnginePauseKey(.chatgpt, .acts)) == .running)
        // Noting that an act ran does not lift a trip.
        pauses.ran(act)
        #expect(pauses.state(act) == .tripped(tripped))

        // A new build at the same generation: still blocked.
        let sameGeneration = EnginePauses(trips: [.claude: tripped], build: "1.1 (9)",
                                          generations: [.claude: 1, .chatgpt: 1])
        #expect(!sameGeneration.state(act).mayStartTurn)
        // A raised generation for the other engine lifts nothing.
        let otherRaised = EnginePauses(trips: [.claude: tripped], build: "1.1 (9)",
                                       generations: [.claude: 1, .chatgpt: 2])
        #expect(!otherRaised.state(act).mayStartTurn)
        // A raised generation for Claude lifts it, on the same build string too.
        let raised = EnginePauses(trips: [.claude: tripped], build: "1.0 (7)", generations: [.claude: 2, .chatgpt: 1])
        #expect(raised.state(act) == .running)
        // A trip recorded by a later build at a higher generation still holds
        // on an earlier one: closed.
        let downgraded = EnginePauses(trips: [.claude: trip(3)], build: "1.0 (7)",
                                      generations: [.claude: 2, .chatgpt: 1])
        #expect(!downgraded.state(act).mayStartTurn)
    }

    @Test("the rule: a trip holds unless the build's generation is higher, never by version")
    func holdsRule() {
        #expect(ActBreaker.holds(trip(1), generation: 1))
        #expect(!ActBreaker.holds(trip(1), generation: 2))
        #expect(ActBreaker.holds(trip(2), generation: 1))
        #expect(ActBreaker.holds(trip(1, version: nil), generation: 1))
        #expect(ActBreaker.generations == [.claude: 1, .chatgpt: 1], "both engines start at generation 1")
    }

    /// A sticky pause is the answers' while the build that recorded it runs;
    /// a different build lifts it; it never touches acts.
    @Test("a sticky pause holds for its build's answers only")
    func stickyPause() {
        let pause = sticky()
        let pauses = EnginePauses(sticky: [.chatgpt: pause], build: "1.0 (7)")
        #expect(pauses.state(EnginePauseKey(.chatgpt, .answers))
            == .paused(kind: .safety, cliVersion: "0.172.0", sticky: true))
        #expect(pauses.state(EnginePauseKey(.chatgpt, .answers)).mayStartTurn,
                "the engine holds a pause: only it knows the CLI version before the user's text")
        #expect(pauses.state(EnginePauseKey(.chatgpt, .acts)) == .running)
        #expect(pauses.state(EnginePauseKey(.claude, .answers)) == .running)
        let laterBuild = EnginePauses(sticky: [.chatgpt: pause], build: "1.1 (9)")
        #expect(laterBuild.state(EnginePauseKey(.chatgpt, .answers)) == .running)
        // An unknown item is the CLI having changed.
        let unknown = EnginePauses(sticky: [.claude: sticky("unknownItem")], build: "1.0 (7)")
        #expect(unknown.state(EnginePauseKey(.claude, .answers))
            == .paused(kind: .cliChanged, cliVersion: "0.172.0", sticky: true))
    }

    @Test("a noted pause lives in memory and goes when the key runs")
    func noted() {
        var pauses = EnginePauses(build: "1.0 (7)")
        let act = EnginePauseKey(.claude, .acts)
        pauses.note(.cliChanged, cliVersion: "2.1.330", for: act)
        #expect(pauses.state(act) == .paused(kind: .cliChanged, cliVersion: "2.1.330", sticky: false))
        #expect(pauses.state(act).mayStartTurn, "re-derived by the next spawn's checks")
        #expect(pauses.state(EnginePauseKey(.claude, .answers)) == .running)
        // A version that is not one is dropped, never kept as a word.
        pauses.note(.cliChanged, cliVersion: "2.1.330&body=x", for: act)
        #expect(pauses.state(act) == .paused(kind: .cliChanged, cliVersion: nil, sticky: false))
        pauses.ran(act)
        #expect(pauses.state(act) == .running)
    }

    @Test("a report is offered on a breaker and on an act whose CLI changed, never elsewhere")
    func offersReport() {
        #expect(EnginePause.tripped(trip()).offersReport(in: .acts))
        #expect(EnginePause.paused(kind: .cliChanged, cliVersion: nil, sticky: false).offersReport(in: .acts))
        #expect(!EnginePause.paused(kind: .cliChanged, cliVersion: nil, sticky: false).offersReport(in: .answers))
        #expect(!EnginePause.paused(kind: .safety, cliVersion: nil, sticky: false).offersReport(in: .acts))
        #expect(!EnginePause.paused(kind: .managed, cliVersion: nil, sticky: false).offersReport(in: .acts))
        #expect(!EnginePause.running.offersReport(in: .acts))
        #expect(EnginePause.tripped(trip()).word == "breaker.resultWithoutAllow")
        #expect(EnginePause.tripped(trip(reason: nil)).word == "breaker")
        #expect(EnginePause.paused(kind: .safety, cliVersion: nil, sticky: true).word == "safety.sticky")
    }

    @Test("the board reads both engines' pauses and trips from its store, and keeps what was noted")
    func reload() {
        let store = FixedStore()
        store.pauses[.chatgpt] = sticky()
        store.trips[.claude] = trip()
        var pauses = EnginePauses.read(from: store, build: "1.0 (7)")
        #expect(pauses.sticky[.chatgpt] == sticky())
        #expect(pauses.trips[.claude] == trip())
        pauses.note(.managed, cliVersion: nil, for: EnginePauseKey(.chatgpt, .acts))
        store.trips[.claude] = nil
        pauses.reload(from: store)
        #expect(pauses.trips[.claude] == nil)
        #expect(pauses.state(EnginePauseKey(.chatgpt, .acts)) == .paused(kind: .managed, cliVersion: nil, sticky: false))
    }
}

@MainActor
@Suite("EnginePause: what the stores keep")
struct EnginePauseStoreTests {
    /// The Codex pause's stored shape, byte for byte as `UserDefaultsCodexLearnStore`
    /// writes it, and Claude's in the same shape under lane A's key.
    @Test("both engines' sticky pauses read in CodexPause's shape; a forged one reads as none")
    func stickyShape() throws {
        let suite = try Suite()
        defer { suite.remove() }
        let defaults = suite.defaults
        let shape: [String: Any] = ["reason": "toolInAnswer", "cliVersion": "0.172.0", "glintBuild": "1.0 (7)",
                                    "since": 1_800_000_000.0]
        defaults.set(shape, forKey: "engines.chatgpt.pause")
        defaults.set(shape, forKey: "engines.claude.pause")
        let store = UserDefaultsEnginePauseStore(defaults: defaults)
        #expect(store.stickyPause(for: .chatgpt) == sticky())
        #expect(store.stickyPause(for: .claude) == sticky())
        #expect(UserDefaultsEnginePauseStore.pauseKey(.chatgpt) == GlintPreferenceKey.codexPause.rawValue)
        #expect(UserDefaultsEnginePauseStore.pauseKey(.claude) == "engines.claude.pause")
        #expect(UserDefaultsEnginePauseStore.pauseKey(.claude) == GlintPreferenceKey.claudePause.rawValue)
        for forged: [String: Any] in [
            ["reason": "tool In", "cliVersion": "0.172.0", "glintBuild": "1.0", "since": 1.0],
            ["reason": "toolInAnswer", "cliVersion": "../../x", "glintBuild": "1.0", "since": 1.0],
            ["reason": "toolInAnswer", "cliVersion": "0.172.0", "glintBuild": "1.0\n<x>", "since": 1.0],
            ["reason": "toolInAnswer", "cliVersion": "0.172.0", "glintBuild": "1.0"],
            ["reason": 3, "cliVersion": "0.172.0", "glintBuild": "1.0", "since": 1.0],
        ] {
            defaults.set(forged, forKey: "engines.claude.pause")
            #expect(store.stickyPause(for: .claude) == nil, "\(forged)")
        }
        #expect(store.stickyPause(for: .chatgpt) == sticky(), "one engine's damage is not the other's")
    }

    @Test("a trip round-trips through the defaults, per engine, nothing of the user's")
    func tripRoundTrip() throws {
        let suite = try Suite()
        defer { suite.remove() }
        let store = UserDefaultsActBreakerStore(defaults: suite.defaults)
        #expect(store.trip(for: .claude) == nil)
        store.record(trip(), for: .claude)
        #expect(UserDefaultsActBreakerStore(defaults: suite.defaults).trip(for: .claude) == trip())
        #expect(store.trip(for: .chatgpt) == nil)
        let raw = try #require(suite.defaults.dictionary(forKey: "engines.claude.actBreaker"))
        #expect(Set(raw.keys) == ["generation", "cliVersion", "glintBuild", "since", "reason"],
                "the record is these fields and nothing else")
        #expect(UserDefaultsActBreakerStore.key(.claude) == "engines.claude.actBreaker")
        #expect(UserDefaultsActBreakerStore.key(.chatgpt) == "engines.chatgpt.actBreaker")
        // Without a version or a word, those keys are left out.
        store.record(trip(version: nil, reason: nil), for: .chatgpt)
        let bare = try #require(suite.defaults.dictionary(forKey: "engines.chatgpt.actBreaker"))
        #expect(Set(bare.keys) == ["generation", "glintBuild", "since"])
        #expect(store.trip(for: .chatgpt) == trip(version: nil, reason: nil))
        // The pause store reads the same record.
        #expect(UserDefaultsEnginePauseStore(defaults: suite.defaults).trip(for: .claude) == trip())
        store.remove(for: .claude)
        #expect(store.trip(for: .claude) == nil)
    }

    /// A record that does not read back keeps acting off: it is rewritten as
    /// a trip at this build's generation, which a raised one lifts.
    @Test("a forged or damaged trip is closed, rewritten at this build's generation")
    func forgedTrip() throws {
        let suite = try Suite()
        defer { suite.remove() }
        let store = UserDefaultsActBreakerStore(defaults: suite.defaults)
        for forged: Any in [
            "tripped",
            ["generation": 0, "glintBuild": "1.0", "since": 1.0],
            ["generation": 1_000_001, "glintBuild": "1.0", "since": 1.0],
            ["generation": 1, "glintBuild": "1.0\n", "since": 1.0],
            ["generation": 1, "glintBuild": "1.0"],
            ["generation": 1, "glintBuild": "1.0", "since": 1.0, "cliVersion": "x y"],
            ["generation": "1", "glintBuild": "1.0", "since": 1.0],
        ] as [Any] {
            suite.defaults.set(forged, forKey: "engines.claude.actBreaker")
            let read = try #require(store.trip(for: .claude), "\(forged) read as no trip")
            #expect(read.generation == ActBreaker.generation(.claude))
            #expect(read.cliVersion == nil && read.reason == nil)
            #expect(ActBreaker.holds(read, generation: ActBreaker.generation(.claude)))
            #expect(!ActBreaker.holds(read, generation: ActBreaker.generation(.claude) + 1))
            // Rewritten, so it reads back the same.
            #expect(store.trip(for: .claude) == read)
        }
        // An unknown reason word keeps the trip and drops the word.
        suite.defaults.set(["generation": 1, "glintBuild": "1.0", "since": 1.0, "reason": "somethingElse"],
                           forKey: "engines.claude.actBreaker")
        #expect(store.trip(for: .claude)?.reason == nil)
        #expect(store.trip(for: .claude)?.generation == 1)
    }

    @Test("simulated mode's store reads the breakers alone, and no pause")
    func breakersOnly() {
        let breakers = InMemoryActBreakerStore()
        breakers.record(trip(), for: .claude)
        let store = BreakerPauseStore(breakers: breakers)
        #expect(store.trip(for: .claude) == trip())
        #expect(store.stickyPause(for: .claude) == nil && store.stickyPause(for: .chatgpt) == nil)
        #expect(!EnginePauses.read(from: store, build: "1.0 (7)").state(EnginePauseKey(.claude, .acts)).mayStartTurn)
    }

    @Test("the in-memory store keeps a trip per engine until removed")
    func inMemory() {
        let store = InMemoryActBreakerStore()
        store.record(trip(), for: .chatgpt)
        #expect(store.trip(for: .chatgpt) == trip())
        #expect(store.trip(for: .claude) == nil)
        store.remove(for: .chatgpt)
        #expect(store.trip(for: .chatgpt) == nil)
    }
}

@Suite("EnginePause: the shapes a store may hold")
struct EnginePauseWordTests {
    @Test("versions, builds and words")
    func shapes() {
        for good in ["0.172.0", "2.1.330", "1.0.0-beta.1", "2.1.330+build7"] {
            #expect(EnginePause.isCLIVersion(good), "\(good)")
        }
        for bad in ["", "v1.0", "1.0 ", "1.0\n", "../1", "1.0&x=y", String(repeating: "1", count: 41)] {
            #expect(!EnginePause.isCLIVersion(bad), "\(bad)")
        }
        #expect(EnginePause.isBuild("1.0 (42)"))
        for bad in ["", "1.0\n", "1.0<x>", "1.0&title=x", String(repeating: "1", count: 65)] {
            #expect(!EnginePause.isBuild(bad), "\(bad)")
        }
        #expect(EnginePause.isWord("toolInAnswer"))
        for bad in ["", "9lives", "tool In", "a.b", "x&y", String(repeating: "a", count: 41)] {
            #expect(!EnginePause.isWord(bad), "\(bad)")
        }
    }

    /// The versions both engines key their learned values by, now that this
    /// is the one rule (it was also `CodexLearn.isCLIVersion`): the inputs
    /// that copy's own test held, kept here.
    @Test("the versions the engines learn under: Codex's pre-releases yes, a word, a build or a path no")
    func engineVersions() {
        for good in ["0.172.0", "0.173.0-alpha.2"] {
            #expect(EnginePause.isCLIVersion(good), "\(good)")
        }
        for bad in ["", "v0.172.0", "0.172.0 (x)", "0.172/0", String(repeating: "1", count: 41)] {
            #expect(!EnginePause.isCLIVersion(bad), "\(bad)")
        }
    }

    @Test("a sticky pause holds as CodexPause's does")
    func holds() {
        let pause = sticky()
        #expect(pause.holds(cliVersion: "0.172.0", glintBuild: "1.0 (7)"))
        #expect(pause.holds(cliVersion: nil, glintBuild: "1.0 (7)"), "a CLI that names no version proves no change")
        #expect(!pause.holds(cliVersion: "0.173.0", glintBuild: "1.0 (7)"))
        #expect(!pause.holds(cliVersion: "0.172.0", glintBuild: "1.1 (8)"))
        #expect(!pause.holds(cliVersion: nil, glintBuild: "1.1 (8)"))
        #expect(EngineStickyPause(reason: "x y", cliVersion: "0.1", glintBuild: "1", since: since) == nil)
    }

    @Test("GlintBuild is the version and the build number")
    func build() {
        #expect(EnginePause.isBuild(GlintBuild.current))
        #expect(GlintBuild.current.hasSuffix(")"))
    }
}
