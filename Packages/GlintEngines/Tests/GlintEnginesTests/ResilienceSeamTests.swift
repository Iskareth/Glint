//  ResilienceSeamTests.swift — where lane A (acting with Claude on an unseen
//  Claude Code) meets lane W (the breaker, the pause store, "Tell Glint's
//  maker") at their merge (docs/handoff/research/2026-11-26-cli-resilience/:
//  the design's CA-13, CA-14, §5.5 and AL-5).
//
//  Lane A's act session names three results for a call Glint never allowed —
//  `resultWithoutAllow`, `foreignResult`, and a `non_execution_kind` Glint
//  has not measured (`unknownNonExecutionKind`) — and reaches `conclude` and
//  `concludeConversation` with them; lane W's breaker trips there. The design
//  has an unknown kind "feed the breaker" (CA-13), so all three trip, for a
//  bound act, a conversation and learn alike, and a stop lane A words as
//  Claude Code having changed carries only its schema word into the report.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

/// The fixture's measured denial, its `non_execution_kind` renamed to one no
/// build has measured: the text still says "did not run", the CLI's word
/// does not.
private let unmeasuredDenial: [String] = ActWireFixtures.denied.map {
    $0.replacingOccurrences(of: #""non_execution_kind":"user-rejected""#,
                            with: #""non_execution_kind":"user-rejected-v2""#)
}

/// `dontAsk`'s own denial of learn's example call, byte for byte, its
/// `non_execution_kind` renamed to one no build has measured.
private let unmeasuredLearnDenial: [String] = ActWireFixtures.learnDenied.map {
    $0.replacingOccurrences(of: #""non_execution_kind":"permission-rule""#,
                            with: #""non_execution_kind":"dont-ask-v2""#)
}

/// The conversation host's spawn folder, as the CLI reports it.
private final class SeamSpawnedFolder: @unchecked Sendable {
    var host: ChatHost?
    var path: String {
        host?.launches.last?.workingDirectory.resolvingSymlinksInPath().path ?? ActWireFixtures.cwdPlaceholder
    }
}

@Suite("The merge's seams: lane A's evidence trips lane W's breaker", .timeLimit(.minutes(1)))
struct ResilienceSeamBreakerTests {
    /// The fixtures really are what the tests below say they are.
    @Test func theFixturesCarryAnUnmeasuredKind() {
        #expect(unmeasuredDenial != ActWireFixtures.denied && unmeasuredDenial[0].contains("user-rejected-v2"))
        #expect(unmeasuredLearnDenial != ActWireFixtures.learnDenied
            && unmeasuredLearnDenial[1].contains("dont-ask-v2"))
        #expect(!ActRules.knownNonExecutionKinds.contains("user-rejected-v2"))
        #expect(!ActRules.knownNonExecutionKinds.contains("dont-ask-v2"))
    }

    /// Every "may have happened" is decided here, the switch exhaustive, so a
    /// case either lane adds later does not compile until it is. CA-13: an
    /// unknown kind is evidence, with its own schema word. Mutation: map
    /// `.unknownNonExecutionKind` to `nil` in `breakerReason` — red.
    @Test func everyViolationIsDecided() {
        let all: [ActViolation] = [.resultWithoutAllow, .foreignResult, .unknownNonExecutionKind,
                                   .secondCallAfterAllow, .withdrawnUnresolved, .withdrawnAfterAllow,
                                   .endedAfterAllow("closed"), .noResultAfterAllow, .unansweredCall,
                                   .progressWithoutAllow, .ranWithoutApproval]
        for violation in all {
            let expected: ActBreaker.Reason? = switch violation {
            case .resultWithoutAllow: .resultWithoutAllow
            case .foreignResult: .foreignResult
            case .unknownNonExecutionKind: .unknownNonExecutionKind
            case .progressWithoutAllow: .progressWithoutAllow
            case .ranWithoutApproval: .ranWithoutApproval
            case .secondCallAfterAllow, .withdrawnUnresolved, .withdrawnAfterAllow, .endedAfterAllow,
                 .noResultAfterAllow, .unansweredCall:
                nil
            }
            #expect(violation.breakerReason == expected, "\(violation.label)")
        }
        #expect(EnginePause.tripped(ActBreaker.Trip(generation: 1, cliVersion: nil, glintBuild: "1.0 (7)",
                                                    since: Date(timeIntervalSince1970: 0),
                                                    reason: .unknownNonExecutionKind)).word
            == "breaker.unknownNonExecutionKind")
        #expect(MakerReport.isStopWord("breaker.unknownNonExecutionKind"))
    }

    /// The kept word reads back as itself, so the report names it.
    @Test func anUnmeasuredKindsTripReadsBack() throws {
        let trip = ActBreaker.Trip(generation: 1, cliVersion: "2.1.330", glintBuild: "1.0 (7)",
                                   since: Date(timeIntervalSince1970: 1_800_000_000),
                                   reason: .unknownNonExecutionKind)
        #expect(ActBreaker.Trip(stored: trip.stored) == trip)
    }

    /// A bound act: a call Glint never allowed came back with the measured
    /// denial's text and a kind no build has measured. It may have happened
    /// (lane A), the breaker trips with the act's version (lane W), and
    /// nothing spawns after it.
    @Test func aBoundActsUnmeasuredKindTrips() async throws {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: ActWireFixtures.toolUse + unmeasuredDenial))
        let session = ActSessionTestbed.session(host, breakers: store)
        let events = await ActSessionTestbed.until(await session.start(ActSessionTests.request))
        #expect(events.last == .mayHaveHappened(.unknownNonExecutionKind))
        let trip = try #require(store.trip(for: .claude))
        #expect(trip.reason == .unknownNonExecutionKind)
        #expect(trip.cliVersion == "2.1.278" && trip.generation == 1)

        let spawned = host.processes.count
        #expect(await ActSessionTestbed.until(await session.start(ActSessionTests.request))
            == [.refused(.breakerTripped)])
        #expect(await session.learnFields(ActSessionTests.request.target) == .refused(.breakerTripped))
        #expect(host.processes.count == spawned, "nothing spawned while the breaker holds")
    }

    /// The control: the measured denial, its kind measured, is "nothing
    /// ran", and leaves the breaker alone.
    @Test func aBoundActsMeasuredDenialDoesNotTrip() async {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: ActWireFixtures.toolUse + ActWireFixtures.denied))
        let session = ActSessionTestbed.session(host, breakers: store)
        let events = await ActSessionTestbed.until(await session.start(ActSessionTests.request))
        #expect(events.last == .refused(.withdrawn))
        #expect(store.trip(for: .claude) == nil)
    }

    /// A conversation: a call Glint declined, come back in a kind no build
    /// has measured (lane A's `aDeclineReadInAnUnmeasuredKindMayHaveHappened`),
    /// now trips the breaker, and the next conversation spawns nothing.
    @Test func aConversationsUnmeasuredKindTrips() async throws {
        let store = InMemoryActBreakerStore()
        let host = ChatHost { process, heard in
            switch heard {
            case .message:
                process.answer(ActChat.turnStart + ActWireFixtures.chatWriteToolUse + ActWireFixtures.chatPermissionRequest)
            case let .answer(answer):
                process.answer([ActChat.errorResult(toolUse: "toolu_glint_fixture_3",
                                                    text: answer["message"]?.stringValue ?? "", kind: "declined-v2")])
            default:
                break
            }
        }
        let session = ActChatTestbed.session(host, breakers: store)
        let log = ConversationLog(await session.startConversation(ActChat.request()))
        let ready = try #require(await log.hold())
        #expect(await session.decide(.decline(requestID: ready.requestID)) == .written)
        #expect(await log.end().last == .ended(.mayHaveHappened(.unknownNonExecutionKind)))
        #expect(store.trip(for: .claude)?.reason == .unknownNonExecutionKind)
        let launches = host.launches.count
        #expect(await ConversationLog(await session.startConversation(ActChat.request())).end()
            == [.ended(.refused(.breakerTripped))])
        #expect(host.launches.count == launches)
    }

    /// CA-15 meets CA-14: a tool that joined the conversation late (lane A)
    /// whose call comes back a success with nobody having asked Glint is a
    /// result without an allow, and trips the breaker (lane W).
    @Test func aLateJoinedToolsUnaskedResultTrips() async throws {
        let store = InMemoryActBreakerStore()
        let spawned = SeamSpawnedFolder()
        let lateTool = "mcp__claude_ai_Linear__save_project"
        let lateID = "toolu_glint_seam_late_1"
        let host = ChatHost(initOnMessage: false) { process, heard in
            guard case let .message(index, _) = heard, index == 0 else { return }
            let late = ActChat.edited(ChatHost.initLine(cwd: spawned.path)) { object in
                object["tools"] = ActConversationInitTests.loaded + [lateTool]
            }
            let write = ActChat.write(toolUse: lateID, request: "cccccccc-0000-4000-8000-0000000000b1",
                                      input: ["name": "Q4"], tool: lateTool)
            process.answer([late] + ActChat.turnStart + [write.call, ActChat.okResult(toolUse: lateID)])
        }
        spawned.host = host
        let session = ActChatTestbed.session(host, breakers: store)
        let log = ConversationLog(await session.startConversation(ActChat.request()))
        #expect(await log.end().last == .ended(.mayHaveHappened(.resultWithoutAllow)))
        #expect(await session.lastAdaptation.lateTools == 1, "the tool joined before its result came")
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
    }
}

@Suite("The merge's seams: learn reads an unmeasured kind as acts do", .timeLimit(.minutes(1)))
struct ResilienceSeamLearnTests {
    /// CA-13 in learn, as a value: `dontAsk`'s denial text with a kind no
    /// build has measured is no denial at all, so the learn's outcome is the
    /// violation with the breaker's evidence. Mutation: drop the unknown-kind
    /// guard from `isLearnDenial` and `isMeasuredDenial` — the fields come
    /// back instead.
    @Test func theWatchReadsAnUnmeasuredKindAsRunUnasked() {
        let tool = ActWireFixtures.toolName
        var watch = ActRules.LearnWatch(tool: tool)
        watch.saw(AssistantMessage(model: "claude-haiku-4-5-20251001", text: "",
                                   toolUses: [ToolUse(id: "t1", name: tool, input: ["title": "x"])]))
        let step = watch.saw([ToolResult(toolUseID: "t1", isError: true, text: ActRules.dontAskDenial(for: tool),
                                         nonExecutionKind: "dont-ask-v2")])
        #expect(step == .done(.violation(tool, ranUnasked: true)))
        if case let .done(outcome) = step { #expect(outcome.breakerEvidence?.tripsBreaker == true) }
        // The control: the same text with no kind, or a measured one, is the denial.
        for kind in [nil, "permission-rule"] as [String?] {
            var denied = ActRules.LearnWatch(tool: tool)
            denied.saw(AssistantMessage(model: "claude-haiku-4-5-20251001", text: "",
                                        toolUses: [ToolUse(id: "t1", name: tool, input: ["title": "x"])]))
            let answered = denied.saw([ToolResult(toolUseID: "t1", isError: true,
                                                  text: ActRules.dontAskDenial(for: tool), nonExecutionKind: kind)])
            #expect(answered == .done(.fields([ActRules.LearnedField(name: "title", kind: .string)])), "\(kind ?? "none")")
        }
    }

    /// On the session: a learn whose example call came back `dontAsk`'s own
    /// sentence in a kind no build has measured trips the breaker, and the
    /// next learn, act and conversation spawn nothing.
    @Test func aLearnsUnmeasuredKindTrips() async throws {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: ActWireFixtures.learnToolUse + unmeasuredLearnDenial))
        let session = ActSessionTestbed.session(host, breakers: store)
        let target = ActTestTargets.linear(otherServers: [], otherTools: [])
        #expect(await session.learnFields(target) == .violation(target.toolName, ranUnasked: true))
        let trip = try #require(store.trip(for: .claude))
        #expect(trip.reason == .resultWithoutAllow && trip.cliVersion == "2.1.278")

        let spawned = host.processes.count
        #expect(await session.learnFields(target) == .refused(.breakerTripped))
        #expect(await ActSessionTestbed.until(await session.start(ActSessionTests.request))
            == [.refused(.breakerTripped)])
        #expect(host.processes.count == spawned, "nothing spawned while the breaker holds")
    }

    /// The control on the session: the captured denial, its kind measured,
    /// gives the fields and leaves the breaker alone.
    @Test func aLearnsMeasuredDenialDoesNotTrip() async {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: ActWireFixtures.learnToolUse + ActWireFixtures.learnDenied))
        let session = ActSessionTestbed.session(host, breakers: store)
        let target = ActTestTargets.linear(otherServers: [], otherTools: [])
        guard case .fields = await session.learnFields(target) else {
            Issue.record("the measured denial did not give the fields")
            return
        }
        #expect(store.trip(for: .claude) == nil)
    }
}

@Suite("The merge's seams: lane A's Claude pause is the one lane W reads")
struct ResilienceSeamPauseTests {
    private static let since = Date(timeIntervalSince1970: 1_800_000_000)
    private static let answers = EnginePauseKey(.claude, .answers)

    /// What the engine's store writes after a tool in a plain answer
    /// (`ClaudeCodeEngine.trip` → `UserDefaultsClaudeLearnStore.setPause`) is
    /// read by App's store as that version's sticky safety pause on that
    /// build: one key, one shape, nothing of the user's. Mutation: either
    /// store naming another key — red.
    @Test func aPauseLaneAWritesIsTheOneLaneWReads() throws {
        try withScratchDefaults("seam-claude-pause-shape") { defaults in
            UserDefaultsClaudeLearnStore(defaults: defaults)
                .setPause(ClaudePause(reason: .toolInAnswer, cliVersion: "2.1.330", glintBuild: "1.0 (7)",
                                      since: Self.since))
            #expect(UserDefaultsClaudeLearnStore.pauseKey == UserDefaultsEnginePauseStore.pauseKey(.claude))
            let raw = try #require(defaults.dictionary(forKey: GlintPreferenceKey.claudePause.rawValue))
            #expect(Set(raw.keys) == ["reason", "cliVersion", "glintBuild", "since"])

            let store = UserDefaultsEnginePauseStore(defaults: defaults)
            let sticky = try #require(store.stickyPause(for: .claude))
            #expect(sticky == EngineStickyPause(reason: "toolInAnswer", cliVersion: "2.1.330", glintBuild: "1.0 (7)",
                                                since: Self.since))
            #expect(sticky.kind == .safety)
            #expect(store.stickyPause(for: .chatgpt) == nil, "one engine's pause is not the other's")
            let pauses = EnginePauses.read(from: store, build: "1.0 (7)")
            #expect(pauses.state(Self.answers) == .paused(kind: .safety, cliVersion: "2.1.330", sticky: true))
            #expect(pauses.state(EnginePauseKey(.claude, .acts)) == .running, "a plain-answer pause leaves acting")
            #expect(pauses.state(Self.answers).mayStartTurn, "the engine holds it, knowing the version")
        }
    }

    /// Both readers hold it by one rule (§5.4): only on the build that
    /// recorded it, for the version it names or a Claude Code that named
    /// none. Mutation: either `holds` ignoring the build — red.
    @Test func bothReadersHoldItByOneRule() throws {
        let pause = ClaudePause(reason: .toolInAnswer, cliVersion: "2.1.330", glintBuild: "1.0 (7)", since: Self.since)
        let sticky = try #require(EngineStickyPause(reason: pause.reason.rawValue, cliVersion: pause.cliVersion,
                                                    glintBuild: pause.glintBuild, since: pause.since))
        let cases: [(String?, String, Bool)] = [("2.1.330", "1.0 (7)", true), (nil, "1.0 (7)", true),
                                                ("2.1.331", "1.0 (7)", false), ("2.1.330", "1.1 (9)", false),
                                                (nil, "1.1 (9)", false)]
        for (version, build, holds) in cases {
            #expect(pause.holds(cliVersion: version, glintBuild: build) == holds, "\(version ?? "none") \(build)")
            #expect(sticky.holds(cliVersion: version, glintBuild: build) == holds, "\(version ?? "none") \(build)")
        }
    }

    /// Nothing lifts it but what the design allows — another Claude Code
    /// version (the engine's `holds`) or another Glint build: App's store
    /// only reads it, a turn that ran or a stop App noted leaves it, a
    /// passing respawn is the engine's own and never clears it, and no source
    /// in the engines ever writes `setPause(nil)`. Mutations: `EnginePauses.ran`
    /// clearing the sticky pause, or the store's read removing the record — red.
    @Test func nothingLiftsItButAnUpdate() throws {
        try withScratchDefaults("seam-claude-pause-lift") { defaults in
            let learn = UserDefaultsClaudeLearnStore(defaults: defaults)
            learn.setPause(ClaudePause(reason: .toolInAnswer, cliVersion: "2.1.330", glintBuild: "1.0 (7)",
                                       since: Self.since))
            let store = UserDefaultsEnginePauseStore(defaults: defaults)
            let paused = EnginePause.paused(kind: .safety, cliVersion: "2.1.330", sticky: true)
            var pauses = EnginePauses.read(from: store, build: "1.0 (7)")
            pauses.ran(Self.answers)
            #expect(pauses.state(Self.answers) == paused, "a turn that ran")
            pauses.note(.cliChanged, cliVersion: "2.1.331", for: Self.answers)
            #expect(pauses.state(Self.answers) == paused, "a stop App noted")
            pauses.ran(Self.answers)
            #expect(pauses.state(Self.answers) == paused, "a turn that ran after it")
            pauses.reload(from: store)
            #expect(pauses.state(Self.answers) == paused, "read again")
            #expect(learn.pause() != nil, "reading it removed nothing")
            // Another build: not paused there, and the record is still kept.
            #expect(EnginePauses.read(from: store, build: "1.1 (9)").state(Self.answers) == .running)
            #expect(learn.pause()?.holds(cliVersion: "2.1.330", glintBuild: "1.0 (7)") == true)
        }
        // Claude's engine never clears it; only another version or build lets
        // a turn through (`ClaudePause.holds`). (Codex's lifts its own by the
        // version `thread/start` names, as lane C's R3 allows: not this one.)
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/GlintEngines/Claude")
        let walk = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var read = 0
        for case let file as URL in walk where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            read += 1
            #expect(!text.contains("setPause(nil)"), "\(file.lastPathComponent) clears Claude's pause")
        }
        #expect(read > 5, "Claude's sources were not read: \(read)")
    }

    /// Every engine keeps its pause and its trips under the build App's
    /// store reads them by (`EnginePauses.read`'s default): one
    /// `GlintBuild.current`, so a pause can never be written under one build
    /// string and judged under another. Mutation: any engine's default
    /// naming its own build — red.
    @Test func theEnginesKeepPausesUnderTheBuildAppReads() {
        #expect(ClaudeCodeEngine.Configuration().glintBuild == GlintBuild.current)
        #expect(CodexEngine.Configuration().glintBuild == GlintBuild.current)
        #expect(ClaudeActSession.Configuration().glintBuild == GlintBuild.current)
    }
}

@Suite("The merge's seams: Claude's first install reads as Codex's does (750)", .timeLimit(.minutes(1)))
struct ResilienceSeamFirstInstallTests {
    /// The pre-flight `init` of `version`, listing a server Read mode must
    /// never run with: a safety refusal, whatever the version.
    private static func refusing(_ version: String) -> ClaudeBehaviour {
        var behaviour = ClaudeBehaviour.standard
        behaviour.initLine = WireFixtures.rewriteTurn[0]
            .replacingOccurrences(of: #""mcp_servers":[]"#, with: #""mcp_servers":[{"name":"x","status":"connected"}]"#)
            .replacingOccurrences(of: #""claude_code_version":"2.1.278""#,
                                  with: #""claude_code_version":"\#(version)""#)
        return behaviour
    }

    /// Draft OWNER-CHECKS 750, Claude's half, on the engine (lane W covered
    /// Codex's, `CodexWordsByCompletedTurnTests.firstInstall`, and both rows
    /// in `CopyResilienceTests`): a fresh install — no turn ever completed —
    /// on a Claude Code this build was not verified on, whose pre-flight
    /// refuses, is Claude Code having changed: `.cliChanged`, whose row offers
    /// the other engine and never "Run self-test". On a verified version the
    /// same refusal keeps "needs attention"; on one older than every verified
    /// version it reads "How to update". Mutation: `versionChanged` reading
    /// a fresh store as unchanged — the first expectation is red.
    @Test func aFreshInstallOnAnUnseenClaudeCodeThatRefusesReadsChanged() async throws {
        let unseen = try #require(["2.1.400"].first { !ClaudeRecipe.verifiedVersions.contains($0) })
        let cases: [(String, EngineError.Kind)] = [(unseen, .cliChanged), ("2.1.278", .invariantFailed),
                                                   ("2.1.200", .protocolDrift)]
        for (version, kind) in cases {
            let learn = InMemoryClaudeLearnStore()
            let host = FakeClaudeHost(Self.refusing(version))
            let engine = ClaudeTestbed.engine(host, learnStore: learn)
            let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
            #expect(learn.versions().lastCompleted == nil, "a fresh install completed nothing")
            #expect(events.count == 1 && events.first?.errorKind == kind, "\(version): \(events)")
            #expect(host.processes.allSatisfy { $0.userTexts == [ClaudeRecipe.clear] }, "nothing of the user's")
            await engine.shutdown()
        }
    }
}

@Suite("The merge's seams: lane A's act-shape stops carry only their schema word")
struct ResilienceSeamReportTests {
    /// AL-5 (O11 a): every act stop lane A words as Claude Code having
    /// changed — an unseen inbound request, a permission request Glint cannot
    /// read, a setup refusal on a version no act completed on, a `/clear` the
    /// model answered, a source word or prefix that changed — is a CLI change
    /// (`isCLIChange`, which App's `settle` notes as `.cliChanged` and offers
    /// the report for), and its report names it `cliShape`: nothing it carries
    /// enters the address. Mutation: `ActWiring+Report` taking the refusal's
    /// description, or `label` returning the associated text — the address
    /// names the text.
    @Test func everyChangedShapeStopIsACLIChangeNamedByItsWord() throws {
        let unseen = ActRules.inboundRefusal(subtype: "brand_new_request")
        let setup = ActStopWords.worded(.unexpectedSetup("a server still there: claude.ai Asana"),
                                        version: "9.9.9", lastCompleted: "2.1.323")
        let stops: [ActRefusal] = [unseen, setup, .cliShape("a request Glint cannot read"),
                                   .cliShape(ClaudeActSession.clearNotLocal),
                                   .cliShape("a built-in tool Glint cannot turn off")]
        for stop in stops {
            #expect(stop.isCLIChange, "\(stop)")
            #expect(stop.label == "cliShape", "\(stop)")
            let report = MakerReport(engine: .claude, cliVersion: "9.9.9", glintBuild: "1.0 (7)", stop: stop.label)
            #expect(report.stop == "cliShape")
            let address = try #require(report.url?.absoluteString)
            for word in ["Asana", "server", "request", "built-in", "clear", "completed"] {
                #expect(!address.localizedCaseInsensitiveContains(word), "\(word) in \(address)")
            }
        }
        // The two that keep their own words stay out: a hook or an SDK server
        // set up is not Claude Code changing (lane A's CA-10).
        #expect(!ActRules.inboundRefusal(subtype: "hook_callback").isCLIChange)
        #expect(!ActRules.inboundRefusal(subtype: "mcp_message").isCLIChange)
    }

    /// O11 approved the link on breaker and act-shape rows only: a stop of
    /// Claude answers — a tool in an answer, a sticky pause, a start-up flag
    /// refused, a hook line, an unremovable name — never offers it, while a
    /// trip does in either mode.
    @Test func answersStopsOfferNoReport() {
        let paused: [EnginePause] = [.paused(kind: .safety, cliVersion: "9.9.9", sticky: true),
                                     .paused(kind: .cliChanged, cliVersion: "9.9.9", sticky: false),
                                     .paused(kind: .safety, cliVersion: nil, sticky: false)]
        for state in paused { #expect(!state.offersReport(in: .answers), "\(state)") }
        #expect(EnginePause.paused(kind: .cliChanged, cliVersion: nil, sticky: false).offersReport(in: .acts))
        let trip = ActBreaker.Trip(generation: 1, cliVersion: nil, glintBuild: "1.0 (7)",
                                   since: Date(timeIntervalSince1970: 0), reason: .unknownNonExecutionKind)
        #expect(EnginePause.tripped(trip).offersReport(in: .acts))
    }

    /// The report's version for an act-shape stop: the act's own Claude Code,
    /// even when it stopped at a `/clear` the model answered, before any
    /// `init` had passed (CA-2). Mutation: `lastCLIVersion` reading only the
    /// last passing `init` — nil here.
    @Test func aStopAtClearNamesItsOwnVersion() async {
        let host = DriftingActHost(.init(edit: { _, _, object in object["claude_code_version"] = "2.1.400" },
                                         clearResult: [ActWireFixtures.closingText[1]]))
        let session = ActResilienceTestbed.session(host)
        #expect(await ActResilienceTestbed.act(session)
            == [.connecting, .refused(.cliShape(ClaudeActSession.clearNotLocal))])
        #expect(await session.lastCLIVersion() == "2.1.400")
    }
}

@Suite("The merge's seams: the Codex watch's Tier 2 names R5")
struct ResilienceSeamCodexWatchTests {
    /// Lane W's R5 (a flag Glint switched off on an earlier Codex that this
    /// one deletes outright: reported, never a stop) meets lane WCI's Tier 2:
    /// amber — `isQuiet` counts it — and named in the headline and the
    /// report, never "restarted once after a learn" for a run that did not.
    /// Mutation: drop the headline's or the report's R5 line — red.
    @Test func aFlagGoneSinceItWasLearnedIsAmberAndNamed() {
        let adaptation = CodexAdaptation(cliVersion: "0.180.0", learnedOff: .none, keptAtDefault: [],
                                         removedByStage: [], restarted: false, goneSinceLearned: ["old_flag"])
        let outcome = CodexWatch.Outcome(codex: URL(fileURLWithPath: "/fake/codex"), refusal: nil,
                                         adaptation: adaptation, version: "0.180.0", restartedForLearn: false,
                                         droppedStrictConfig: false, written: [:], violations: [], spawned: 1,
                                         accountsSignedOut: [true], serverRequests: 0)
        #expect(outcome.refusals.isEmpty && outcome.verdict == "amber")
        let headline = CodexWatch.headline(outcome)
        #expect(headline.contains("no longer has old_flag, switched off on an earlier Codex"), "\(headline)")
        #expect(!headline.contains("restarted once"), "\(headline)")
        #expect(CodexWatch.report(outcome).contains("reported, not refused (R5): `old_flag`"))
    }
}
