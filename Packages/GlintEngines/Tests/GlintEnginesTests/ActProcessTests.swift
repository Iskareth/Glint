//  ActProcessTests.swift — ClaudeActSession through a real child process.
//
//  The act session against `Tools/fake-claude.sh --protocol act-*`, on the
//  real `FoundationProcessHost`: a real pid, real pipes, real signals, the
//  real recipe's argv and settings file — which the fake reads, applying the
//  deny list and `--disallowedTools` as the CLI does (ENGINES §4e F4). One
//  test per act mode (M8 plan §2), named as the act-mode threat-model review
//  suggested where it named them — and one per act conversation mode
//  (`act-chat-*`, the build spec §10).
//
//  What they do not prove is anything about the real CLI: the fake answers
//  from `ActWireFixtures` — captured shapes and derived lines, as that file
//  says per section. Zero quota: the real `claude` is never located.
//
//  Serialized: each test starts Python.

import Darwin
import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

enum ActProcessTestbed {
    struct Rig {
        let session: ClaudeActSession
        let host: RecordingHost
        let cli: FakeClaudeCLI
        /// The test's own `CLAUDE_CONFIG_DIR`: the spill check reads it, and
        /// `act-spill` writes only into a folder named like it.
        let config: URL
        let temporary: URL
        /// The test's own `HOME`: the CLI's cache is under it, and the fake
        /// writes its connection logs only into a folder named like it.
        let home: URL
        /// Where the session keeps acting's breaker: in memory, the test's own.
        let breakers: InMemoryActBreakerStore

        /// The CLI's cache folder, where the fake keeps its logs.
        var cache: URL { home.appendingPathComponent("Library/Caches/claude-cli-nodejs", isDirectory: true) }
    }

    static func rig(_ modes: [String], beforeCommit: Duration = .seconds(60), afterAllow: Duration = .seconds(60),
                    afterWithdrawal: Duration = .seconds(10), connectorPolls: [Duration] = [.milliseconds(300),
                                                                                           .milliseconds(600)],
                    extra: [String] = [], builtInPlugins: any BuiltInPluginStore = InMemoryBuiltInPluginStore(),
                    actLearned: any ClaudeActLearnStore = InMemoryClaudeActLearnStore())
        throws -> Rig
    {
        let cli = try FakeClaudeCLI()
        let binaries = BinaryQueue(try modes.map { try cli.binary($0, extra: extra) })
        let host = RecordingHost()
        let config = try RealProcess.temporaryFolder("act-config")
        let temporary = try RealProcess.temporaryFolder("act-tmp")
        let home = try RealProcess.temporaryFolder("act-home")
        let breakers = InMemoryActBreakerStore()
        // The stand-in shell's "profile" sets them, as a user's would: the
        // login shell passes on only a few variables of its own start. HOME
        // too, so nothing the CLI keeps under it reaches the user's own.
        let prelude = """
        export CLAUDE_CONFIG_DIR=\(RealProcess.quoted(config.path))
        export HOME=\(RealProcess.quoted(home.path))
        """
        var configuration = ClaudeActSession.Configuration(
            commandTimeout: RealProcess.firstAnswerBound, connectorPolls: connectorPolls,
            wildcardPolls: connectorPolls,
            beforeCommit: beforeCommit, afterAllow: afterAllow, afterWithdrawal: afterWithdrawal,
            learnTimeout: RealProcess.firstAnswerBound, quitGrace: .milliseconds(500), temporaryDirectory: temporary,
            builtInPlugins: builtInPlugins, actLearned: actLearned, actBreakers: breakers
        )
        // This Mac's own managed policy is never asked by a test.
        configuration.managedPolicyPresent = { false }
        let session = ClaudeActSession(
            host: host,
            locator: CLILocator(
                fileProbe: CLILocator.FileProbe { path in
                    binaries.contains(path) && CLILocator.FileProbe.real.isExecutableFile(path)
                },
                loginShell: { _ in binaries.next() }
            ),
            shell: try ClaudeProcessTestbed.loginShell(prelude: prelude, timeout: RealProcess.firstAnswerBound),
            configuration: configuration
        )
        return Rig(session: session, host: host, cli: cli, config: config, temporary: temporary, home: home,
                   breakers: breakers)
    }

    /// The act as production asks for it (the review's PROCESS-1): the
    /// binding the connect flow saved, with the lists its discovery saw —
    /// the fake discovery's (`ActBindingTargetTests
    /// .theConnectFlowsListsReachTheFirstSpawn`).
    static let request = ActRequest(target: ActTestTargets.linear(), destinationLabel: "Linear · ENG")
    /// A binding saved before the lists were kept: none.
    static let unlistedRequest = ActRequest(target: ActTestTargets.linear(otherServers: [], otherTools: []),
                                            destinationLabel: "Linear · ENG")
    static let values: JSONValue = ["description": "Fix the login page.", "team": "ENG", "title": "Login fails"]

    /// Reads events until `stop` says so or the stream ends.
    static func events(_ stream: AsyncStream<ActEvent>, until stop: (@Sendable (ActEvent) -> Bool)? = nil,
                       within limit: Duration = RealProcess.turnBound) async -> [ActEvent]?
    {
        await RealProcess.within(limit) {
            var events: [ActEvent] = []
            for await event in stream {
                events.append(event)
                if stop?(event) == true { break }
            }
            return events
        }
    }

    static func ready(_ events: [ActEvent]) -> ActReady? {
        for event in events { if case let .ready(ready) = event { return ready } }
        return nil
    }

    /// The stream's events up to its Ready, and that Ready.
    static func waitForReady(_ stream: AsyncStream<ActEvent>) async -> ActReady? {
        ready(await events(stream) { if case .ready = $0 { true } else { false } } ?? [])
    }

    /// What the fake running as `pid` read, as JSON values.
    static func received(_ rig: Rig, pid: Int32) -> [JSONValue] {
        rig.cli.rawLines(by: pid).compactMap { JSONValue(parsing: $0) }
    }

    static func userTexts(_ lines: [JSONValue]) -> [String] {
        lines.compactMap { $0["message"]?["content"]?.stringValue }
    }

    static func answers(_ lines: [JSONValue]) -> [JSONValue] {
        lines.filter { $0["type"] == "control_response" }.compactMap { $0["response"]?["response"] }
    }

    static func isDeny(_ answer: JSONValue) -> Bool {
        answer["behavior"] == "deny" && answer["interrupt"] == true
    }

    /// The act's folders, gone after the run: the slots' empty lock files
    /// are all that stays.
    static func foldersAreGone(_ rig: Rig) -> Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: rig.temporary.path)) ?? ["?"])
            .allSatisfy { $0.hasSuffix(".lock") }
    }

    /// Nothing in the CLI's cache — the fake's connection logs — is left.
    static func logsAreGone(_ rig: Rig) -> Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: rig.cache.path)) ?? []).isEmpty
    }
}

@Suite("ClaudeActSession against a real child process", .serialized)
struct ActProcessTests {
    /// The bound call, held at the card and sent with the card's values: the
    /// order of §0 step 3, the recipe's own argv, an allow carrying the card's
    /// complete object and nothing else, the vendor's reply, the process gone
    /// and its folders with it.
    @Test(.timeLimit(.minutes(2)))
    func aNormalCallIsHeldThenSentWithTheCardsValues() async throws {
        let rig = try ActProcessTestbed.rig(["act-call"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let first = try #require(await ActProcessTestbed.events(stream) { if case .ready = $0 { true } else { false } })
        #expect(first.first == .connecting)
        let ready = try #require(ActProcessTestbed.ready(first))
        // L4's measured shape of Glint's own ask rule: auto may go on it.
        #expect(ready.autoVerdict == .mayAllow)
        #expect(ready.reasonFields == ["decision_reason_type": "rule"])
        #expect(ready.requestKeys == ActRules.measuredRequestKeys)

        let token = try #require(ActRules.token(for: ready, values: ActProcessTestbed.values))
        #expect(await rig.session.commit(token, values: ActProcessTestbed.values) == .allowed)
        let rest = try #require(await ActProcessTestbed.events(stream))
        #expect(rest == [.sent(ActSent(reply: "Created issue ENG-1 (fixture).", tooLongToShow: false,
                                       sentInput: ActProcessTestbed.values))])

        let process = try #require(rig.host.processes.first)
        // One spawn: the binding's lists left the bound tool alone in the
        // first init (PROCESS-1), so P5's respawn was never spent.
        #expect(rig.host.processes.count == 1)
        let spec = try #require(rig.host.specs.first)
        // The recipe for the pool's first folder: `glint-act-0`.
        let paths = ActRecipe.Paths(temporary: rig.temporary, slot: 0)
        #expect(spec.workingDirectory == paths.workingDirectory)
        #expect(spec.arguments == ActRecipe.arguments(.act(ActProcessTestbed.request.target), paths: paths))
        #expect(spec.environment == ActRecipe.environment(from: spec.environment))
        #expect(spec.environment["MCP_CONNECTION_NONBLOCKING"] == "0")
        let lines = ActProcessTestbed.received(rig, pid: process.processIdentifier)
        let texts = ActProcessTestbed.userTexts(lines)
        #expect(texts == [ClaudeRecipe.clear, ActMessage.act(ActProcessTestbed.request.target)])
        #expect(ActProcessTestbed.answers(lines) == [["behavior": "allow", "updatedInput": ActProcessTestbed.values]])
        // T29 and T24 on the wire: nothing asks for a url or id, nothing
        // writes a rule, and the selection-derived values went only in the
        // allow — never in a message.
        let raw = rig.cli.rawLines(by: process.processIdentifier).joined(separator: "\n")
        #expect(!raw.contains("mcp_status"))
        #expect(!raw.contains("updatedPermissions"))
        #expect(!texts.joined().contains("Login fails"))
        #expect(await RealProcess.isGone(process.processIdentifier))
        #expect(ActProcessTestbed.foldersAreGone(rig), "the act's folders were left behind")
        #expect(FileManager.default.fileExists(atPath: rig.cache.path), "the fake wrote no connection log")
        #expect(ActProcessTestbed.logsAreGone(rig), "the CLI's log folder for the act was left behind")
        #expect(await !rig.session.isBusy)
    }

    /// The review's PROCESS-1, as the CLI does it (F7w, F7): with no lists —
    /// a binding saved before they were kept — the first init lists the
    /// bound server's other tools, the one free respawn is spent on them, and
    /// only `/clear` reached the first process.
    @Test(.timeLimit(.minutes(2)))
    func aBindingWithoutListsSpendsTheRespawn() async throws {
        let rig = try ActProcessTestbed.rig(["act-call", "act-call"])
        let stream = await rig.session.start(ActProcessTestbed.unlistedRequest)
        let events = try #require(await ActProcessTestbed.events(stream) { if case .ready = $0 { true } else { false } })
        #expect(ActProcessTestbed.ready(events) != nil, "no Ready after the respawn: \(events)")
        #expect(rig.host.specs.count == 2)
        #expect(rig.host.specs.first.map { !$0.arguments.contains("--disallowedTools") } == true)
        let first = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: first.processIdentifier))
            == [ClaudeRecipe.clear])
        await rig.session.cancel()
        _ = await ActProcessTestbed.events(stream)
    }

    /// The review's PROCESS-2: every act runs in the pool's first folder, so
    /// the CLI keeps one entry for it in `~/.claude.json`, not one an act; a
    /// slot another Glint holds sends the act to the next.
    @Test(.timeLimit(.minutes(3)))
    func everyActRunsInOneOfThePoolsFolders() async throws {
        let rig = try ActProcessTestbed.rig(["act-call", "act-call", "act-call"])
        for _ in 0 ..< 2 {
            let stream = await rig.session.start(ActProcessTestbed.request)
            _ = try #require(await ActProcessTestbed.waitForReady(stream))
            await rig.session.cancel()
            _ = await ActProcessTestbed.events(stream)
        }
        let held = try #require(ActRecipe.leaseSlot(temporary: rig.temporary))
        #expect(held.paths.slot == 0)
        let stream = await rig.session.start(ActProcessTestbed.request)
        _ = try #require(await ActProcessTestbed.waitForReady(stream))
        await rig.session.cancel()
        _ = await ActProcessTestbed.events(stream)
        held.release()
        #expect(rig.host.specs.map(\.workingDirectory.lastPathComponent) == ["glint-act-0", "glint-act-0", "glint-act-1"])
        #expect(ActProcessTestbed.foldersAreGone(rig))
        #expect(ActProcessTestbed.logsAreGone(rig))
    }

    /// The review's COMMIT-2: something else approved the model's call, so
    /// no `can_use_tool` came, and the user closed the card — the call was
    /// out, running: "may have happened", never "nothing was sent".
    @Test(.timeLimit(.minutes(2)))
    func aCallNobodyAskedAboutIsNeverNothingSent() async throws {
        let rig = try ActProcessTestbed.rig(["act-unasked-call"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let process = try #require(await RealProcess.within(RealProcess.arrivalBound) { () async -> FakeProcessSeen in
            while true {
                if let first = rig.host.processes.first,
                   ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: first.processIdentifier)).count == 2
                {
                    return FakeProcessSeen(pid: first.processIdentifier)
                }
                await TaskSleep.sleep(for: .milliseconds(50))
            }
        })
        // The tool_use is on its way: give it a moment to be read.
        await TaskSleep.sleep(for: .milliseconds(400))
        await rig.session.cancel()
        let events = try #require(await ActProcessTestbed.events(stream))
        #expect(events.last == .mayHaveHappened(.unansweredCall), "\(events)")
        #expect(await RealProcess.isGone(process.pid))
    }

    /// The review's COMMIT-2: the call's result comes back while Glint is
    /// ending the process — written after stdin closed. Read, and judged:
    /// a success Glint never allowed may have happened.
    @Test(.timeLimit(.minutes(2)))
    func aResultWrittenWhileTheActEndsIsRead() async throws {
        let rig = try ActProcessTestbed.rig(["act-result-in-grace"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        _ = await RealProcess.within(RealProcess.arrivalBound) { () async -> Bool in
            while true {
                if let first = rig.host.processes.first,
                   ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: first.processIdentifier)).count == 2
                {
                    return true
                }
                await TaskSleep.sleep(for: .milliseconds(50))
            }
        }
        await rig.session.cancel()
        let events = try #require(await ActProcessTestbed.events(stream))
        #expect(events.last == .mayHaveHappened(.resultWithoutAllow), "\(events)")
    }

    /// S7, P3: the model changed a placeholder — denied with interrupt,
    /// refused, never corrected.
    @Test(.timeLimit(.minutes(2)))
    func deviationFromPlaceholderRefuses() async throws {
        let rig = try ActProcessTestbed.rig(["act-deviating-input"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events == [.connecting, .refused(.deviation)])
        let process = try #require(rig.host.processes.first)
        let answers = ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier))
        #expect(answers.count == 1)
        #expect(answers.allSatisfy(ActProcessTestbed.isDeny))
        #expect(await RealProcess.isGone(process.processIdentifier))
    }

    @Test(.timeLimit(.minutes(2)))
    func extraModelKeyRefuses() async throws {
        let rig = try ActProcessTestbed.rig(["act-extra-key"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events == [.connecting, .refused(.deviation)])
    }

    /// S10: a second `can_use_tool` while the card is open — both denied, the
    /// card a refusal. (The fake exits on the first deny it reads, as the CLI
    /// does, L2; that the held one is denied too is
    /// `ActSessionTests.parallelRequestsBothDenied`.)
    @Test(.timeLimit(.minutes(2)))
    func parallelRequestsAreRefused() async throws {
        let rig = try ActProcessTestbed.rig(["act-second-call"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events.first == .connecting)
        #expect(events.last == .refused(.parallelCalls))
        let process = try #require(rig.host.processes.first)
        let answers = ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier))
        #expect(!answers.isEmpty && answers.allSatisfy(ActProcessTestbed.isDeny))
    }

    /// The CLI withdraws the request and something else denies it: the card
    /// closes unanswered, and nothing ran.
    @Test(.timeLimit(.minutes(2)))
    func cancelRequestDropsCardUnanswered() async throws {
        let rig = try ActProcessTestbed.rig(["act-cancel"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events.count == 4)
        #expect(events.last == .refused(.withdrawn))
        #expect(events.contains(.withdrawing))
        let process = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier)).isEmpty,
                "a withdrawn request was answered")
    }

    /// N7: a managed hook wins the race and the call runs — "may have
    /// happened", never "sent".
    @Test(.timeLimit(.minutes(2)))
    func hookWinsRaceThenResultIsViolation() async throws {
        let rig = try ActProcessTestbed.rig(["act-cancel-approved"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events.last == .mayHaveHappened(.resultWithoutAllow))
    }

    /// The review's round 2, finding 1 (N7): a hook approves the call, the
    /// vendor answers an error — a timeout may still have written. "May have
    /// happened", never "nothing was sent".
    @Test(.timeLimit(.minutes(2)))
    func hookApprovedCallThatErroredMayHaveHappened() async throws {
        let rig = try ActProcessTestbed.rig(["act-cancel-errored"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events.contains(.withdrawing))
        #expect(events.last == .mayHaveHappened(.resultWithoutAllow))
    }

    /// The review's round 2, finding 5: the allow crosses a withdrawal on
    /// the pipe — the cancel is read after the commit, then the result. The
    /// call ran on another answer: never "Sent" with the card's values.
    @Test(.timeLimit(.minutes(2)))
    func aCommitCrossingAWithdrawalIsNeverSent() async throws {
        let rig = try ActProcessTestbed.rig(["act-allow-crosses-cancel"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let ready = try #require(await ActProcessTestbed.waitForReady(stream))
        let token = try #require(ActRules.token(for: ready, values: ActProcessTestbed.values))
        #expect(await rig.session.commit(token, values: ActProcessTestbed.values) == .allowed)
        #expect(try #require(await ActProcessTestbed.events(stream)) == [.mayHaveHappened(.withdrawnAfterAllow)])
    }

    /// D5: an elicitation during the call is declined, and the call's result
    /// is still read.
    @Test(.timeLimit(.minutes(2)))
    func elicitationDeclined() async throws {
        let rig = try ActProcessTestbed.rig(["act-elicitation"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let ready = try #require(await ActProcessTestbed.waitForReady(stream))
        let token = try #require(ActRules.token(for: ready, values: ActProcessTestbed.values))
        #expect(await rig.session.commit(token, values: ActProcessTestbed.values) == .allowed)
        let rest = try #require(await ActProcessTestbed.events(stream))
        guard case .sent = rest.first else {
            Issue.record("the call's result was not read after the elicitation: \(rest)")
            return
        }
        let process = try #require(rig.host.processes.first)
        let answers = ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier))
        #expect(answers.last == ["action": "decline"])
    }

    /// Constraint 4: an organisation's ask is on the card, verbatim, and
    /// auto may not allow it.
    @Test(.timeLimit(.minutes(2)))
    func orgAskShowsTheCardWithItsReason() async throws {
        let rig = try ActProcessTestbed.rig(["act-org-ask"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let ready = try #require(await ActProcessTestbed.waitForReady(stream))
        #expect(ready.autoVerdict == .showCard(reason: "Your organization requires approval for this tool"))
        #expect(ready.reasonFields == ["decision_reason": "Your organization requires approval for this tool",
                                       "decision_reason_type": "rule"])
        await rig.session.cancel()
        #expect(try #require(await ActProcessTestbed.events(stream)) == [.refused(.cancelled)])
        let process = try #require(rig.host.processes.first)
        let answers = ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier))
        #expect(answers.count == 1 && answers.allSatisfy(ActProcessTestbed.isDeny), "a cancel must deny what is held")
    }

    @Test(.timeLimit(.minutes(2)))
    func toolResultWithoutAllowIsViolation() async throws {
        let rig = try ActProcessTestbed.rig(["act-result-without-allow"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events.last == .mayHaveHappened(.resultWithoutAllow))
    }

    @Test(.timeLimit(.minutes(2)))
    func foreignToolResultIsViolation() async throws {
        let rig = try ActProcessTestbed.rig(["act-foreign-tool-use-id"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let ready = try #require(await ActProcessTestbed.waitForReady(stream))
        let token = try #require(ActRules.token(for: ready, values: ActProcessTestbed.values))
        #expect(await rig.session.commit(token, values: ActProcessTestbed.values) == .allowed)
        #expect(try #require(await ActProcessTestbed.events(stream)) == [.mayHaveHappened(.foreignResult)])
    }

    /// P5: a second connector in the first init — one free respawn, its name
    /// in the settings' deny list, and the act goes on.
    @Test(.timeLimit(.minutes(2)))
    func anExtraServerIsDeniedOnTheOneRespawn() async throws {
        let rig = try ActProcessTestbed.rig(["act-extra-server"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let events = try #require(await ActProcessTestbed.events(stream) { if case .ready = $0 { true } else { false } })
        #expect(ActProcessTestbed.ready(events) != nil, "no Ready after the respawn: \(events)")
        #expect(rig.host.processes.count == 2)
        let first = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: first.processIdentifier))
            == [ClaudeRecipe.clear], "something besides /clear went to the process whose init failed")
        await rig.session.cancel()
        _ = await ActProcessTestbed.events(stream)
    }

    @Test(.timeLimit(.minutes(2)))
    func aServerTheDenyListCannotRemoveRefuses() async throws {
        let rig = try ActProcessTestbed.rig(["act-extra-server-sticky"])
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

    /// P5: a tool of the bound server the binding never listed — added
    /// since — gets the one free respawn, disallowed with the listed ones.
    @Test(.timeLimit(.minutes(2)))
    func anExtraToolIsDisallowedOnTheOneRespawn() async throws {
        let rig = try ActProcessTestbed.rig(["act-extra-tool"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let events = try #require(await ActProcessTestbed.events(stream) { if case .ready = $0 { true } else { false } })
        #expect(ActProcessTestbed.ready(events) != nil)
        #expect(rig.host.specs.count == 2)
        let second = try #require(rig.host.specs.last)
        #expect(Array(second.arguments.drop { $0 != "--disallowedTools" }.prefix(4))
            == ["--disallowedTools", "mcp__claude_ai_Linear__list_issues", "mcp__claude_ai_Linear__save_comment",
                "mcp__claude_ai_Linear__save_project"])
        await rig.session.cancel()
        _ = await ActProcessTestbed.events(stream)
    }

    /// P4: a connector that never connects — `/clear` at the polls, then a
    /// refusal; the act message is never written.
    @Test(.timeLimit(.minutes(2)))
    func pendingRefusesAfterThePolls() async throws {
        let rig = try ActProcessTestbed.rig(["act-pending"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events == [.connecting, .refused(.connectorNotReady(server: "claude.ai Linear"))])
        let process = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: process.processIdentifier))
            == [ClaudeRecipe.clear, ClaudeRecipe.clear, ClaudeRecipe.clear])
    }

    @Test(.timeLimit(.minutes(2)))
    func aConnectorThatConnectsLateIsWaitedFor() async throws {
        let rig = try ActProcessTestbed.rig(["act-pending-then-connected"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let events = try #require(await ActProcessTestbed.events(stream) { if case .ready = $0 { true } else { false } })
        #expect(ActProcessTestbed.ready(events) != nil)
        let process = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: process.processIdentifier)).prefix(2)
            == [ClaudeRecipe.clear, ClaudeRecipe.clear])
        await rig.session.cancel()
        _ = await ActProcessTestbed.events(stream)
    }

    @Test(.timeLimit(.minutes(2)))
    func needsAuthRefusesAtOnce() async throws {
        let rig = try ActProcessTestbed.rig(["act-needs-auth"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events == [.connecting, .refused(.reconnect(server: "claude.ai Linear", status: "needs-auth"))])
        let process = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: process.processIdentifier))
            == [ClaudeRecipe.clear])
    }

    /// P5: a connector that joined after the `/clear`'s init is in the turn's
    /// own — every init is checked in full, and this one ends the act.
    @Test(.timeLimit(.minutes(2)))
    func aServerJoiningMidTurnRefuses() async throws {
        let rig = try ActProcessTestbed.rig(["act-joiner"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events == [.connecting, .refused(.unexpectedSetup("an init after the message"))])
        let process = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier))
            .allSatisfy { $0["behavior"] != "allow" })
    }

    /// `/clear` is the free pre-flight; a CLI that sends it to the model no
    /// longer runs the recipe — refused, and nothing else is written.
    @Test(.timeLimit(.minutes(2)))
    func aClearThatReachesTheModelRefuses() async throws {
        let rig = try ActProcessTestbed.rig(["act-clear-not-local"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events == [.connecting, .refused(.cliShape("/clear was not answered by the CLI itself"))])
        let process = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: process.processIdentifier))
            == [ClaudeRecipe.clear])
    }

    /// S9: a status naming another permission mode ends the act.
    @Test(.timeLimit(.minutes(2)))
    func statusModeChangeRefuses() async throws {
        let rig = try ActProcessTestbed.rig(["act-mode-change"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events == [.connecting, .refused(.modeChanged)])
    }

    /// S9: sampling, `hook_callback`, `mcp_message` — any inbound subtype
    /// act mode does not answer ends it.
    @Test(.timeLimit(.minutes(2)))
    func unknownInboundSubtypeKills() async throws {
        let rig = try ActProcessTestbed.rig(["act-unknown-inbound"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events == [.connecting, .refused(.unexpectedRequest("hook_callback"))])
        let process = try #require(rig.host.processes.first)
        #expect(await RealProcess.isGone(process.processIdentifier))
    }

    /// P12: words and no call end with a sentence, never a retry.
    @Test(.timeLimit(.minutes(2)))
    func wordsWithoutACallEndWithASentence() async throws {
        let rig = try ActProcessTestbed.rig(["act-text-only"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events == [.connecting, .refused(.noCall)])
        #expect(rig.host.processes.count == 1, "a call that did not come was retried")
    }

    /// T25: closing the popover after the allow, before the result — the act
    /// may have happened.
    @Test(.timeLimit(.minutes(2)))
    func popoverCloseAfterAllowMayHaveHappened() async throws {
        let rig = try ActProcessTestbed.rig(["act-hold-after-allow"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let ready = try #require(await ActProcessTestbed.waitForReady(stream))
        let token = try #require(ActRules.token(for: ready, values: ActProcessTestbed.values))
        #expect(await rig.session.commit(token, values: ActProcessTestbed.values) == .allowed)
        await rig.session.cancel()
        #expect(try #require(await ActProcessTestbed.events(stream)) == [.mayHaveHappened(.endedAfterAllow("closed"))])
    }

    /// P12: after the allow, the act's own timeout ends it — "may have
    /// happened".
    @Test(.timeLimit(.minutes(2)))
    func theAfterAllowTimeoutMayHaveHappened() async throws {
        let rig = try ActProcessTestbed.rig(["act-hold-after-allow"], afterAllow: .milliseconds(400))
        let stream = await rig.session.start(ActProcessTestbed.request)
        let ready = try #require(await ActProcessTestbed.waitForReady(stream))
        let token = try #require(ActRules.token(for: ready, values: ActProcessTestbed.values))
        #expect(await rig.session.commit(token, values: ActProcessTestbed.values) == .allowed)
        #expect(try #require(await ActProcessTestbed.events(stream))
            == [.mayHaveHappened(.endedAfterAllow("timed out"))])
    }

    /// P12: before the commit, the card's timeout — denied, ended, nothing
    /// approved, the card kept.
    @Test(.timeLimit(.minutes(2)))
    func timeoutDeniesAndKills() async throws {
        let rig = try ActProcessTestbed.rig(["act-call"], beforeCommit: .milliseconds(1500))
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events.last == .expired)
        let process = try #require(rig.host.processes.first)
        let answers = ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier))
        #expect(answers.count == 1 && answers.allSatisfy(ActProcessTestbed.isDeny))
        #expect(await RealProcess.isGone(process.processIdentifier))
    }

    /// S10: a stale token, other values, values that do not fit — none is
    /// written; the right one still is.
    @Test(.timeLimit(.minutes(2)))
    func onlyTheCardsOwnCommitIsWritten() async throws {
        let rig = try ActProcessTestbed.rig(["act-call"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let ready = try #require(await ActProcessTestbed.waitForReady(stream))
        let values = ActProcessTestbed.values
        let token = try #require(ActRules.token(for: ready, values: values))
        let stale = ActRules.CommitToken(epoch: token.epoch + 1, requestID: token.requestID,
                                         valuesDigest: token.valuesDigest)
        #expect(await rig.session.commit(stale, values: values) == .stale)
        let edited: JSONValue = ["description": "Fix it.", "team": "ENG", "title": "Login fails"]
        #expect(await rig.session.commit(token, values: edited) == .stale)
        let refrozen: JSONValue = ["description": "Fix it.", "team": "OPS", "title": "Login fails"]
        let refrozenToken = try #require(ActRules.token(for: ready, values: refrozen))
        #expect(await rig.session.commit(refrozenToken, values: refrozen)
            == .rejected(.inputRejected("a frozen value differs")))
        let process = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier)).isEmpty)
        #expect(await rig.session.commit(token, values: values) == .allowed)
        guard case .sent = try #require(await ActProcessTestbed.events(stream)).first else {
            Issue.record("the right commit did not send")
            return
        }
        #expect(await rig.session.commit(token, values: values) == .notReady, "an act commits once")
    }

    @Test(.timeLimit(.minutes(2)))
    func aSecondStartIsBusy() async throws {
        let rig = try ActProcessTestbed.rig(["act-call"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let second = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(second == [.refused(.busy)])
        #expect(await rig.session.discover() == .refused(.busy))
        await rig.session.cancel()
        _ = await ActProcessTestbed.events(stream)
        #expect(rig.host.processes.count == 1)
    }

    /// Quit and sleep: the act ends, denied, and `shutdown()` returns with the
    /// process gone.
    @Test(.timeLimit(.minutes(2)))
    func shutdownEndsTheAct() async throws {
        let rig = try ActProcessTestbed.rig(["act-call"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        _ = try #require(await ActProcessTestbed.events(stream) { if case .ready = $0 { true } else { false } })
        await rig.session.shutdown()
        let process = try #require(rig.host.processes.first)
        #expect(!RealProcess.exists(process.processIdentifier), "shutdown() returned with the act's process there")
        #expect(try #require(await ActProcessTestbed.events(stream)) == [.refused(.cancelled)])
    }

    /// §0.7 as L4a measured it: the CLI saved the result under the act cwd's
    /// project folder and handed back a pointer. The act is sent, the reply
    /// "too long to show" — the pointer never quoted — and the act's own
    /// project folder is removed after the run; nothing else in the
    /// configuration folder is touched, and no violation is raised.
    @Test(.timeLimit(.minutes(2)))
    func aSpilledResultIsRemovedAndNeverQuoted() async throws {
        let rig = try ActProcessTestbed.rig(["act-spill"])
        let projects = rig.config.appendingPathComponent("projects", isDirectory: true)
        let other = projects.appendingPathComponent("-private-tmp-another-project", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data("kept".utf8).write(to: other.appendingPathComponent("session.jsonl"))
        let stream = await rig.session.start(ActProcessTestbed.request)
        let ready = try #require(await ActProcessTestbed.waitForReady(stream))
        let token = try #require(ActRules.token(for: ready, values: ActProcessTestbed.values))
        #expect(await rig.session.commit(token, values: ActProcessTestbed.values) == .allowed)
        let rest = try #require(await ActProcessTestbed.events(stream))
        #expect(rig.host.specs.first?.environment["CLAUDE_CONFIG_DIR"] == rig.config.path)
        // The fake points at its file only once it wrote it: "too long" says
        // the spill happened.
        #expect(rest == [.sent(ActSent(reply: nil, tooLongToShow: true, sentInput: ActProcessTestbed.values))])
        #expect(try FileManager.default.contentsOfDirectory(atPath: projects.path) == [other.lastPathComponent],
                "the act's project folder was left, or another was removed")
        #expect(ActRules.pathExists(other.appendingPathComponent("session.jsonl").path))
        #expect(ActProcessTestbed.foldersAreGone(rig))
    }

    /// Never following a link: when the act's project folder is a link, the
    /// folder is left, whatever it points at is left, and the act says so —
    /// `.spilled`, after its last word.
    @Test(.timeLimit(.minutes(2)))
    func aSpillBehindALinkIsLeftAndReported() async throws {
        let rig = try ActProcessTestbed.rig(["act-spill-linked"])
        let stream = await rig.session.start(ActProcessTestbed.request)
        let ready = try #require(await ActProcessTestbed.waitForReady(stream))
        let token = try #require(ActRules.token(for: ready, values: ActProcessTestbed.values))
        #expect(await rig.session.commit(token, values: ActProcessTestbed.values) == .allowed)
        let rest = try #require(await ActProcessTestbed.events(stream))
        #expect(rest == [.sent(ActSent(reply: nil, tooLongToShow: true, sentInput: ActProcessTestbed.values)),
                         .spilled])
        let saved = rig.config.appendingPathComponent(
            "elsewhere/44444444-4444-4444-8444-444444444444/tool-results/toolu_glint_fixture_1.json")
        #expect(ActRules.pathExists(saved.path), "the link was followed")
    }

    // MARK: Discovery and learn

    /// Free: `/clear` only, never a word of the user's, the connectors and
    /// their tools read from the init.
    @Test(.timeLimit(.minutes(2)))
    func discoveryListsConnectorsWithClearOnly() async throws {
        let rig = try ActProcessTestbed.rig(["act-discovery"])
        let outcome = await RealProcess.within(RealProcess.turnBound) { await rig.session.discover() }
        guard case let .servers(servers, _)? = outcome else {
            Issue.record("no servers: \(String(describing: outcome))")
            return
        }
        #expect(servers.filter(\.bindable).map(\.name) == ["claude.ai Linear", "claude.ai Notion", "claude.ai Slack"])
        let process = try #require(rig.host.processes.first)
        #expect(Set(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: process.processIdentifier)))
            == [ClaudeRecipe.clear])
        let spec = try #require(rig.host.specs.first)
        #expect(!spec.arguments.contains("--disallowedTools"))
        #expect(await RealProcess.isGone(process.processIdentifier))
        #expect(ActProcessTestbed.foldersAreGone(rig))
    }

    /// S8, P9: the golden message under `dontAsk`; the example call's names
    /// and types, never its values.
    @Test(.timeLimit(.minutes(2)))
    func learnReadsTheExampleCallsFieldsOnly() async throws {
        let rig = try ActProcessTestbed.rig(["act-learn"])
        let target = ActTestTargets.linear()
        let outcome = await RealProcess.within(RealProcess.turnBound) { await rig.session.learnFields(target) }
        guard case let .fields(fields)? = outcome else {
            Issue.record("no fields: \(String(describing: outcome))")
            return
        }
        #expect(fields.map(\.name) == ["description", "labels", "priority", "team", "title"])
        let spec = try #require(rig.host.specs.first)
        #expect(Array(spec.arguments.drop { $0 != "--permission-mode" }.prefix(2)) == ["--permission-mode", "dontAsk"])
        let process = try #require(rig.host.processes.first)
        #expect(rig.host.processes.count == 1, "learn spent the respawn on the bound server's other tools")
        #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: process.processIdentifier))
            == [ClaudeRecipe.clear, ActMessage.learn(toolName: target.toolName)])
    }

    /// The review's round 2, finding 2: under `dontAsk` the call's result is
    /// the only sign that something else approved it. The example call ran:
    /// the violation, never the fields.
    @Test(.timeLimit(.minutes(2)))
    func learnCallThatRanIsAViolation() async throws {
        let rig = try ActProcessTestbed.rig(["act-learn-runs"])
        let target = ActTestTargets.linear()
        let outcome = await RealProcess.within(RealProcess.turnBound) { await rig.session.learnFields(target) }
        #expect(outcome == .violation(target.toolName, ranUnasked: true))
        // The breaker's evidence, on a real process (CA-14, the fix round).
        #expect(rig.breakers.trip(for: .claude)?.reason == .resultWithoutAllow)
    }

    /// The review's PROCESS-5: the example call ran, its reply was saved
    /// to the project folder, and `projects` is a link, so Glint leaves it.
    /// The learn says so — the same note an act's `.spilled` raises — and
    /// nothing behind the link is touched.
    @Test(.timeLimit(.minutes(2)))
    func aLearnWhoseCallRanAndSpilledSaysSo() async throws {
        let rig = try ActProcessTestbed.rig(["act-learn-runs-spill"])
        let linked = rig.config.appendingPathComponent("linked-projects", isDirectory: true)
        try FileManager.default.createDirectory(at: linked, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: rig.config.appendingPathComponent("projects"),
                                                   withDestinationURL: linked)
        let target = ActTestTargets.linear()
        let outcome = await RealProcess.within(RealProcess.turnBound) { await rig.session.learnFields(target) }
        #expect(outcome == .violation(target.toolName, spilled: true, ranUnasked: true))
        #expect(try !FileManager.default.contentsOfDirectory(atPath: linked.path).isEmpty, "the link was followed")
    }

    /// `dontAsk` should make a `can_use_tool` impossible; one that comes is
    /// denied, and the learn is a violation.
    @Test(.timeLimit(.minutes(2)))
    func learnCallReachingTheHostIsAViolation() async throws {
        let rig = try ActProcessTestbed.rig(["act-learn-calls"])
        let target = ActTestTargets.linear()
        let outcome = await RealProcess.within(RealProcess.turnBound) { await rig.session.learnFields(target) }
        #expect(outcome == .violation(target.toolName))
        // A `can_use_tool` Glint denied is not a result: the breaker is left alone.
        #expect(rig.breakers.trip(for: .claude) == nil)
        let process = try #require(rig.host.processes.first)
        let answers = ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier))
        #expect(answers.count == 1 && answers.allSatisfy(ActProcessTestbed.isDeny))
    }
}

/// An act conversation through a real child process, one test per `act-chat-*`
/// mode: `fake-claude.sh` reads the recipe's own argv and settings file — its
/// `permissions.allow` runs a read unasked — and answers as M1 measured the
/// CLI to (2026-11-12): an init after every message, one request at a time,
/// a deny without interrupt back as an error carrying Glint's message.
@Suite("An act conversation against a real child process", .serialized)
struct ActConversationProcessTests {
    static let bound = RealProcess.turnBound

    /// The first message reads unasked and asks a question; the follow-up's
    /// write is held, allowed with the card's values and sent; the process
    /// lives through both, and goes at Esc with its folders.
    @Test(.timeLimit(.minutes(2)))
    func aConversationReadsAsksAndGoesOn() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat"])
        let scope = ActChat.scope()
        let log = ConversationLog(await rig.session.startConversation(ActChat.request(scope)))
        let first = await log.turnEnded(1, within: Self.bound)
        #expect(first == [
            .connecting, .connected, .text("I'll look up your teams."),
            .looking(ActLookup(toolUseID: "toolu_glint_fixture_2", serverName: ActChat.linear,
                               toolName: ActChat.listTeams, addresses: [])),
            .callEnded(toolUseID: "toolu_glint_fixture_2", .lookedUp),
            .text("\n\nWhich team should it go in?"), .turnEnded(.answered),
        ])
        // What the process was started on, read while it runs.
        let paths = ActRecipe.Paths(temporary: rig.temporary, slot: 0)
        let spec = try #require(rig.host.specs.first)
        #expect(spec.arguments == ActRecipe.arguments(.conversation(scope), paths: paths))
        #expect(try JSONValue(parsing: String(contentsOf: paths.settingsFile, encoding: .utf8))
            == ActRecipe.settings(.conversation(scope)))
        #expect(try String(contentsOf: paths.systemPromptFile, encoding: .utf8) == ActMessage.conversationSystemPrompt)

        let followUp = PromptBuilder.followUp(prompt: "add it to what's suitable")
        #expect(await rig.session.send(followUp) == .sent)
        let ready = try #require(await log.hold(1, within: Self.bound))
        #expect(ready.askedByGlint)
        #expect(ready.autoVerdict == .mayAllow, "M1's request shape under Glint's own ask")
        let values = try #require(ActChat.values(of: ready))
        let token = try #require(ActRules.token(for: ready, values: values))
        #expect(await rig.session.decide(.allow(token, values: values)) == .written)
        let second = await log.turnEnded(2, within: Self.bound)
        #expect(second.contains(.callEnded(toolUseID: "toolu_glint_fixture_3", .sent(ActSent(
            reply: "Created issue ENG-123 (fixture).", tooLongToShow: false, sentInput: values)))))
        // The turn's first words: no paragraph break before them.
        #expect(second.contains(.text("Created ENG-123 in Engineering.")))

        let process = try #require(rig.host.processes.first)
        #expect(rig.host.processes.count == 1, "one process for the conversation")
        let lines = ActProcessTestbed.received(rig, pid: process.processIdentifier)
        #expect(ActProcessTestbed.userTexts(lines) == [ClaudeRecipe.clear, ActChat.message, followUp.user])
        #expect(ActProcessTestbed.answers(lines) == [["behavior": "allow", "updatedInput": values]])
        let raw = rig.cli.rawLines(by: process.processIdentifier).joined(separator: "\n")
        #expect(!raw.contains("updatedPermissions"))
        #expect(!raw.contains("mcp_status"))

        await rig.session.cancel()
        #expect(await log.end(within: Self.bound).last == .ended(.closed))
        #expect(await RealProcess.isGone(process.processIdentifier))
        #expect(ActProcessTestbed.foldersAreGone(rig), "the conversation's folders were left behind")
        #expect(ActProcessTestbed.logsAreGone(rig), "the CLI's log folder was left behind")
        #expect(await !rig.session.isBusy)
    }

    /// Two calls in one message: the second is asked about only once the
    /// first is answered (M1 d), and each is decided by its own card.
    @Test(.timeLimit(.minutes(2)))
    func twoAsksInOneMessageQueue() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat-two-asks"])
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        let first = try #require(await log.hold(1, within: Self.bound))
        try await Task.sleep(for: .milliseconds(300))
        #expect(log.holds.count == 1, "the second came before the first was answered")
        let values = try #require(ActChat.values(of: first))
        #expect(await rig.session.decide(.allow(try #require(ActRules.token(for: first, values: values)),
                                                values: values)) == .written)
        let second = try #require(await log.hold(2, within: Self.bound))
        #expect(second.requestID != first.requestID)
        #expect(second.proposal?.values[ActFieldPath(key: "title")] == "Second issue")
        #expect(await rig.session.decide(.decline(requestID: second.requestID)) == .written)
        let events = await log.turnEnded(1, within: Self.bound)
        #expect(events.contains { if case .callEnded("toolu_glint_fixture_3", .sent) = $0 { true } else { false } })
        #expect(events.contains(.callEnded(toolUseID: "toolu_glint_fixture_5", .declined)))
        #expect(events.last == .turnEnded(.answered))
        await rig.session.cancel()
        await log.end(within: Self.bound)
    }

    /// Esc at the first of two calls from one message (the act review's F1):
    /// the first is denied with interrupt, the fake CLI writes the queued
    /// second's rejected result as 2.1.278 does, then its L2 end and exit 1 —
    /// refused, nothing sent, never "may have happened".
    @Test(.timeLimit(.minutes(2)))
    func escAtTheFirstOfTwoAsksIsCancelled() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat-two-asks"])
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        _ = try #require(await log.hold(1, within: Self.bound))
        await rig.session.cancel()
        #expect(await log.end(within: Self.bound).last == .ended(.refused(.cancelled)))
        let process = try #require(rig.host.processes.first)
        let answers = ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier))
        #expect(answers.count == 1 && answers.allSatisfy(ActProcessTestbed.isDeny))
        #expect(await process.exitStatus() == 1, "L2: a deny with interrupt ends the CLI with 1")
        #expect(ActProcessTestbed.foldersAreGone(rig))
    }

    /// A typed change is a deny WITHOUT interrupt: the CLI hands Claude
    /// Glint's words back, the process lives, and the revised call is asked
    /// about anew and sent.
    @Test(.timeLimit(.minutes(2)))
    func aChangeIsADenyWithoutInterruptAndClaudeProposesAgain() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat"])
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        await log.turnEnded(1, within: Self.bound)
        #expect(await rig.session.send(PromptBuilder.followUp(prompt: "make it an issue")) == .sent)
        let first = try #require(await log.hold(1, within: Self.bound))
        #expect(await rig.session.decide(.change(requestID: first.requestID, words: "put it in OPS")) == .written)
        let revised = try #require(await log.hold(2, within: Self.bound))
        #expect(log.events.contains(.callEnded(toolUseID: "toolu_glint_fixture_3", .changed)))
        #expect(revised.toolUseID == "toolu_glint_fixture_4")
        #expect(revised.proposal?.values[ActFieldPath(key: "title")] == "Login fails on Safari (revised)")
        let values = try #require(ActChat.values(of: revised))
        #expect(await rig.session.decide(.allow(try #require(ActRules.token(for: revised, values: values)),
                                                values: values)) == .written)
        let events = await log.turnEnded(2, within: Self.bound)
        #expect(events.contains { if case .callEnded("toolu_glint_fixture_4", .sent) = $0 { true } else { false } })
        #expect(log.last == nil, "the conversation goes on")
        let process = try #require(rig.host.processes.first)
        let answers = ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier))
        #expect(answers.first == ["behavior": "deny", "message": "The user wants a change: put it in OPS"])
        #expect(answers.first?["interrupt"] == nil)
        #expect(rig.host.processes.count == 1)
        await rig.session.cancel()
        #expect(await log.end(within: Self.bound).last == .ended(.closed))
    }

    /// Esc with a card up: deny with interrupt, the CLI's L2 end, exit 1 —
    /// nothing held was sent.
    @Test(.timeLimit(.minutes(2)))
    func escEndsWithInterruptAndExit1() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat"])
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        await log.turnEnded(1, within: Self.bound)
        #expect(await rig.session.send(PromptBuilder.followUp(prompt: "make it an issue")) == .sent)
        _ = try #require(await log.hold(1, within: Self.bound))
        await rig.session.cancel()
        #expect(await log.end(within: Self.bound).last == .ended(.refused(.cancelled)))
        let process = try #require(rig.host.processes.first)
        let answers = ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier))
        #expect(answers.count == 1 && answers.allSatisfy(ActProcessTestbed.isDeny))
        #expect(await process.exitStatus() == 1, "L2: a deny with interrupt ends the CLI with 1")
        #expect(ActProcessTestbed.foldersAreGone(rig))
    }

    /// A write that ran with no `can_use_tool`: it may have happened.
    @Test(.timeLimit(.minutes(2)))
    func anUnaskedWriteMayHaveHappened() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat-unasked-write"])
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        #expect(await log.end(within: Self.bound).last == .ended(.mayHaveHappened(.resultWithoutAllow)))
        let process = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.answers(ActProcessTestbed.received(rig, pid: process.processIdentifier)).isEmpty)
    }

    /// `error_max_turns` ends the turn, not the conversation: the next
    /// message is answered on the same process (M1 e).
    @Test(.timeLimit(.minutes(2)))
    func maxTurnsEndsTheTurnNotTheConversation() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat-max-turns"])
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        #expect(await log.turnEnded(1, within: Self.bound).last == .turnEnded(.maxTurns))
        #expect(await rig.session.send(PromptBuilder.followUp(prompt: "go on")) == .sent)
        #expect(await log.turnEnded(2, within: Self.bound).last == .turnEnded(.answered))
        #expect(rig.host.processes.count == 1)
        await rig.session.cancel()
        await log.end(within: Self.bound)
    }

    /// A read the rules allow, asked about all the same with an
    /// organisation's reason: held, never run unasked, and never Always
    /// allowed — the card says why (constraint 4).
    @Test(.timeLimit(.minutes(2)))
    func anOrgAskOnAReadIsHeldNotRun() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat-org-ask-read"])
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        let ready = try #require(await log.hold(1, within: Self.bound))
        #expect(!ready.askedByGlint)
        #expect(ready.autoVerdict == .showCard(reason: "Your organization requires approval for this tool"))
        #expect(!log.events.contains(.callEnded(toolUseID: "toolu_glint_fixture_2", .lookedUp)))
        #expect(await rig.session.decide(.decline(requestID: ready.requestID)) == .written)
        let events = await log.turnEnded(1, within: Self.bound)
        #expect(events.contains(.callEnded(toolUseID: "toolu_glint_fixture_2", .declined)))
        #expect(events.last == .turnEnded(.answered))
        await rig.session.cancel()
        await log.end(within: Self.bound)
    }

    /// The turn ends after the allow with no result for the call: it may
    /// have happened.
    @Test(.timeLimit(.minutes(2)))
    func anAllowWithNoResultMayHaveHappened() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat-allowed-no-result"])
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        let ready = try #require(await log.hold(1, within: Self.bound))
        let values = try #require(ActChat.values(of: ready))
        _ = await rig.session.decide(.allow(try #require(ActRules.token(for: ready, values: values)), values: values))
        #expect(await log.end(within: Self.bound).last == .ended(.mayHaveHappened(.noResultAfterAllow)))
    }

    /// The CLI withdraws its request and then denies the call itself: the
    /// card leaves, nothing ran, the turn goes on.
    @Test(.timeLimit(.minutes(2)))
    func aWithdrawnHoldLeavesTheCard() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat-withdraw"])
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        let events = await log.turnEnded(1, within: Self.bound)
        #expect(events.contains(.holdWithdrawn(requestID: "cccccccc-0000-4000-8000-000000000004")))
        #expect(events.contains(.callEnded(toolUseID: "toolu_glint_fixture_3", .withdrawn)))
        #expect(events.last == .turnEnded(.answered))
        await rig.session.cancel()
        await log.end(within: Self.bound)
    }

    /// T26 in a conversation (the review's AC-SPILL): a lookup's result the
    /// CLI saved to the act's own project folder (L4a) is gone by its turn's
    /// end, and — on the next message — by the time the turn stops at a card,
    /// while the process lives on; nothing else under `projects` is touched,
    /// and nothing is reported, since nothing was left.
    @Test(.timeLimit(.minutes(2)))
    func aLookupsSavedResultIsGoneByTheTurnsEnd() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat-spill"])
        let projects = rig.config.appendingPathComponent("projects", isDirectory: true)
        let other = projects.appendingPathComponent("-private-tmp-another-project", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data("kept".utf8).write(to: other.appendingPathComponent("session.jsonl"))
        func left() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: projects.path).sorted() }

        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        let first = await log.turnEnded(1, within: Self.bound)
        #expect(first.contains(.callEnded(toolUseID: "toolu_glint_fixture_2", .lookedUp)))
        #expect(first.last == .turnEnded(.answered))
        #expect(try left() == [other.lastPathComponent], "the lookup's saved result outlived its turn")
        #expect(log.last == nil, "the conversation goes on")

        #expect(await rig.session.send(PromptBuilder.followUp(prompt: "make it an issue")) == .sent)
        let ready = try #require(await log.hold(1, within: Self.bound))
        #expect(try left() == [other.lastPathComponent], "the saved result stayed while the card waited")
        #expect(await rig.session.decide(.decline(requestID: ready.requestID)) == .written)
        #expect(await log.turnEnded(2, within: Self.bound).last == .turnEnded(.answered))
        #expect(rig.host.processes.count == 1)

        await rig.session.cancel()
        #expect(await log.end(within: Self.bound).last == .ended(.closed))
        #expect(!log.events.contains(.spilled))
        #expect(ActRules.pathExists(other.appendingPathComponent("session.jsonl").path))
        #expect(ActProcessTestbed.foldersAreGone(rig))
    }

    /// …but never while a call of the turn may still be writing there: a
    /// lookup still running when the card comes keeps the folder until the
    /// turn's end, where it goes.
    @Test(.timeLimit(.minutes(2)))
    func aSavedResultWaitsWhileACallMayStillBeWriting() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat-spill-running"])
        let projects = rig.config.appendingPathComponent("projects", isDirectory: true)
        func left() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: projects.path) }
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        let ready = try #require(await log.hold(1, within: Self.bound))
        #expect(try left().count == 1, "the folder was removed while a lookup was still running")
        #expect(await rig.session.decide(.decline(requestID: ready.requestID)) == .written)
        let events = await log.turnEnded(1, within: Self.bound)
        #expect(events.contains(.callEnded(toolUseID: "toolu_glint_fixture_2", .lookedUp)), "\(events)")
        #expect(events.last == .turnEnded(.answered))
        #expect(try left().isEmpty, "the lookup's saved result outlived its turn")
        await rig.session.cancel()
        #expect(await log.end(within: Self.bound).last == .ended(.closed))
        #expect(!log.events.contains(.spilled))
    }

    /// Never following a link mid-conversation either: the act's project
    /// folder is a link, so it is left, what it points at is left, and the
    /// conversation says so at the turn's end — once — and goes on.
    @Test(.timeLimit(.minutes(2)))
    func aSavedResultBehindALinkIsReportedAtTheTurnsEnd() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat-spill-linked"])
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        let first = await log.turnEnded(1, within: Self.bound)
        let spilled = try #require(first.firstIndex(of: .spilled), "\(first)")
        #expect(spilled == first.count - 2 && first.last == .turnEnded(.answered), "\(first)")
        #expect(log.last == nil, "the conversation goes on")
        let saved = rig.config.appendingPathComponent(
            "elsewhere/44444444-4444-4444-8444-444444444444/tool-results/toolu_glint_fixture_1.json")
        #expect(ActRules.pathExists(saved.path), "the link was followed")
        await rig.session.cancel()
        let all = await log.end(within: Self.bound)
        #expect(all.filter { $0 == .spilled }.count == 1, "\(all)")
        #expect(ActRules.pathExists(saved.path))
    }

    /// Message after message on one process, an init after each (M1 c),
    /// each passing the invariant.
    @Test(.timeLimit(.minutes(2)))
    func everyMessagesInitPasses() async throws {
        let rig = try ActProcessTestbed.rig(["act-chat-text-only"])
        let log = ConversationLog(await rig.session.startConversation(ActChat.request()))
        await log.turnEnded(1, within: Self.bound)
        for count in 2 ... 3 {
            #expect(await rig.session.send(PromptBuilder.followUp(prompt: "and \(count)")) == .sent)
            #expect(await log.turnEnded(count, within: Self.bound).last == .turnEnded(.answered))
        }
        let process = try #require(rig.host.processes.first)
        #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: process.processIdentifier)).count == 4)
        await rig.session.cancel()
        #expect(await log.end(within: Self.bound).last == .ended(.closed))
    }
}

/// A pid seen, carried out of a bounded wait.
struct FakeProcessSeen: Sendable {
    let pid: Int32
}
