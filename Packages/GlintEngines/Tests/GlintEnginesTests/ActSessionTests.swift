//  ActSessionTests.swift — the act session's ordering, against a scripted
//  `claude` in memory.
//
//  `ActProcessTests` runs every act mode through a real child process. These
//  pin what a real process makes hard to see: a line written after the fake
//  has exited, a commit that races a cancel, an answer held back so a commit
//  arrives before Ready (S10, CLAUDE.md pattern 5).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

/// A scripted act-recipe `claude`, in memory: the act fixture's lines, the
/// cwd written in.
final class ScriptedActHost: ProcessHost, @unchecked Sendable {
    struct Script: Sendable {
        /// Requests the act message is answered with (the second's id and
        /// tool use are the fixture's second).
        var parallel = false
        /// Exits 1 on a deny, as the CLI does (L2).
        var exitsOnDeny = true
        /// Holds its answer to the act message until `release()`.
        var holdsTheCall = false
        /// What follows the turn's init instead of the call and its request.
        var answer: [String]?
        /// What answers an allow instead of the result and the max-turns end.
        var afterAllow: [String]?
        /// The bound connector never connects: every init lists it `pending`.
        var pendingForever = false
        /// Linear's names in every init replaced by these, for a connector of
        /// a vendor Glint does not know.
        var renamed: (server: String, tool: String)?
    }

    private let lock = NSLock()
    private var made: [FakeClaudeProcess] = []
    private var specs: [SpawnSpec] = []
    let script: Script

    init(_ script: Script = Script()) { self.script = script }

    var processes: [FakeClaudeProcess] { lock.withLock { made } }
    var launches: [SpawnSpec] { lock.withLock { specs } }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        let process = FakeClaudeProcess()
        lock.withLock {
            made.append(process)
            specs.append(spec)
        }
        let cwd = spec.workingDirectory.resolvingSymlinksInPath().path
        // The mode it was asked for, as the CLI reports it (`dontAsk` for
        // learn).
        let mode = spec.arguments.drop { $0 != "--permission-mode" }.dropFirst().first ?? "default"
        let script = script
        process.onWrite = { process, written in
            ScriptedActHost.respond(process, written, cwd: cwd, mode: mode, script: script)
        }
        return process
    }

    private static func respond(_ process: FakeClaudeProcess, _ written: FakeClaudeProcess.Written, cwd: String,
                                mode: String, script: Script)
    {
        var initLine = ActWireFixtures.actInit[0].replacingOccurrences(of: ActWireFixtures.cwdPlaceholder, with: cwd)
            .replacingOccurrences(of: #""permissionMode":"default""#, with: #""permissionMode":"\#(mode)""#)
        if script.pendingForever {
            initLine = initLine.replacingOccurrences(of: #""status":"connected""#, with: #""status":"pending""#)
                .replacingOccurrences(of: #""tools":["\#(ActWireFixtures.toolName)"]"#, with: #""tools":[]"#)
        }
        if let renamed = script.renamed {
            initLine = initLine.replacingOccurrences(of: ActWireFixtures.toolName, with: renamed.tool)
                .replacingOccurrences(of: ActWireFixtures.serverName, with: renamed.server)
        }
        switch written {
        case let .user(text) where text == ClaudeRecipe.clear:
            process.answer([ActWireFixtures.clearAnswer[0], initLine, ActWireFixtures.clearAnswer[1]])
        case .user:
            if script.holdsTheCall { process.hold() }
            var lines = [initLine] + (script.answer ?? ActWireFixtures.toolUse + ActWireFixtures.permissionRequest)
            if script.parallel { lines += ActWireFixtures.secondPermissionRequest }
            process.answer(lines)
        case let .other(line):
            guard let answer = JSONValue(parsing: line)?["response"]?["response"] else { return }
            if answer["behavior"] == "allow" {
                // Under `--max-turns 1` the turn ends after the result (L4b).
                process.answer(script.afterAllow ?? ActWireFixtures.toolResult + ActWireFixtures.maxTurnsResult)
            } else if answer["behavior"] == "deny" {
                process.answer(ActWireFixtures.denied)
                if script.exitsOnDeny { process.exit(1) }
            }
        default:
            break
        }
    }
}

enum ActSessionTestbed {
    /// A session on `host`. This Mac's own managed policy is never asked: the
    /// test says whether there is one. Its act folders are in a folder of
    /// its own, never the user's temporary folder, where a running Glint's
    /// pool is.
    static func session(_ host: any ProcessHost, beforeCommit: Duration = .seconds(60),
                        managedPolicy: Bool = false, commandTimeout: Duration = .seconds(5),
                        firstAnswerMargin: Duration = ActRecipe.firstAnswerMargin,
                        quitGrace: Duration = .milliseconds(100), shell: any ProcessHost = FakeShellHost(),
                        temporary: URL? = nil, breakers: any ActBreakerStore = InMemoryActBreakerStore(),
                        breakerGeneration: Int = 1) -> ClaudeActSession
    {
        var configuration = ClaudeActSession.Configuration(commandTimeout: commandTimeout,
                                                           firstAnswerMargin: firstAnswerMargin,
                                                           connectorPolls: [.milliseconds(50)],
                                                           wildcardPolls: [.milliseconds(50), .milliseconds(100),
                                                                           .milliseconds(150), .milliseconds(200)],
                                                           beforeCommit: beforeCommit, quitGrace: quitGrace,
                                                           temporaryDirectory: temporary ?? Self.temporary(),
                                                           actBreakers: breakers)
        configuration.breakerGeneration = breakerGeneration
        configuration.glintBuild = "1.0 (7)"
        configuration.managedPolicyPresent = { managedPolicy }
        return ClaudeActSession(
            host: host,
            locator: CLILocator(fileProbe: CLILocator.FileProbe { $0.hasSuffix("/.local/bin/claude") }),
            shell: LoginShell(host: shell),
            configuration: configuration
        )
    }

    /// A fresh folder for one session's pool.
    static func temporary() -> URL {
        (try? RealProcess.temporaryFolder("act-session")) ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-act-session-\(UUID().uuidString)", isDirectory: true)
    }

    static func until(_ stream: AsyncStream<ActEvent>, _ stop: (@Sendable (ActEvent) -> Bool)? = nil)
        async -> [ActEvent]
    {
        await ActProcessTestbed.events(stream, until: stop, within: .seconds(20)) ?? []
    }

    static func isReady(_ event: ActEvent) -> Bool {
        if case .ready = event { true } else { false }
    }

    /// The control answers a process was written, as JSON.
    static func answers(_ process: FakeClaudeProcess?) -> [JSONValue] {
        (process?.rawLines ?? []).compactMap { JSONValue(parsing: $0) }
            .filter { $0["type"] == "control_response" }
            .compactMap { $0["response"] }
    }
}

/// A `claude` whose act message is answered with the model's `tool_use` and
/// no `can_use_tool`: something else approved it (T24). It can exit after,
/// emit a result after a delay, and keep running once its input closes —
/// so a result can come while Glint is ending it (the review's COMMIT-2
/// probes, kept as tests).
final class InFlightHost: ProcessHost, @unchecked Sendable {
    struct Script: Sendable {
        var exitAfterToolUse = false
        var resultAfter: Duration?
        var keepsRunningAfterInputCloses = false
        /// What the act message is answered with.
        var answer = ActWireFixtures.toolUse
        /// What comes `resultAfter` it.
        var result = ActWireFixtures.toolResult
    }

    private let lock = NSLock()
    private var made: [FakeClaudeProcess] = []
    let script: Script
    init(_ script: Script = Script()) { self.script = script }
    var processes: [FakeClaudeProcess] { lock.withLock { made } }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        let process = FakeClaudeProcess()
        if script.keepsRunningAfterInputCloses { process.exitsWhenInputCloses = false }
        lock.withLock { made.append(process) }
        let cwd = spec.workingDirectory.resolvingSymlinksInPath().path
        let mode = spec.arguments.drop { $0 != "--permission-mode" }.dropFirst().first ?? "default"
        let script = script
        process.onWrite = { process, written in
            let initLine = ActWireFixtures.actInit[0].replacingOccurrences(of: ActWireFixtures.cwdPlaceholder, with: cwd)
                .replacingOccurrences(of: #""permissionMode":"default""#, with: #""permissionMode":"\#(mode)""#)
            switch written {
            case let .user(text) where text == ClaudeRecipe.clear:
                process.answer([ActWireFixtures.clearAnswer[0], initLine, ActWireFixtures.clearAnswer[1]])
            case .user:
                process.answer([initLine] + script.answer)
                if script.exitAfterToolUse {
                    Task {
                        await TaskSleep.sleep(for: .milliseconds(100))
                        process.exit(1)
                    }
                }
                if let delay = script.resultAfter {
                    Task {
                        await TaskSleep.sleep(for: delay)
                        process.emit(script.result)
                    }
                }
            default:
                break
            }
        }
        return process
    }
}

/// A `claude` like `ScriptedActHost`'s whose first `/clear` — the one a
/// fresh process answers only after its start-up and blocking MCP connect —
/// is answered `delay` late (the review's PROCESS-3).
final class SlowFirstClearHost: ProcessHost, @unchecked Sendable {
    private let inner = ScriptedActHost()
    private let delay: Duration

    init(delay: Duration) { self.delay = delay }

    var processes: [FakeClaudeProcess] { inner.processes }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        guard let process = try inner.launch(spec) as? FakeClaudeProcess else { throw POSIXError(.EINVAL) }
        process.hold()
        let delay = delay
        Task {
            await TaskSleep.sleep(for: delay)
            process.release()
        }
        return process
    }
}

/// A login shell that answers with `entries` — for a test that needs the
/// environment to say something `FakeShellHost`'s does not.
final class EnvironmentShellHost: ProcessHost, @unchecked Sendable {
    private let entries: [String]
    private let lock = NSLock()
    private var launched = 0

    init(_ entries: [String]) { self.entries = entries }

    var launches: Int { lock.withLock { launched } }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        lock.withLock { launched += 1 }
        let process = FakeClaudeProcess()
        process.exitsWhenInputCloses = false
        let body = "greeting from a profile\u{0}\(LoginShell.marker)\u{0}" + entries.joined(separator: "\u{0}") + "\u{0}"
        process.emit([body])
        process.exit(0)
        return process
    }
}

@Suite("The act session's order")
struct ActSessionTests {
    static let request = ActProcessTestbed.request
    static let values = ActProcessTestbed.values

    /// S10: two requests at once — the incoming one and the held one are
    /// both denied, and the card becomes a refusal.
    @Test func parallelRequestsBothDenied() async throws {
        let host = ScriptedActHost(.init(parallel: true, exitsOnDeny: false))
        let session = ActSessionTestbed.session(host)
        let events = await ActSessionTestbed.until(await session.start(Self.request))
        #expect(events.last == .refused(.parallelCalls))
        let answers = ActSessionTestbed.answers(host.processes.first)
        #expect(Set(answers.compactMap { $0["request_id"]?.stringValue })
            == [ActWireFixtures.requestID, "cccccccc-0000-4000-8000-000000000002"])
        #expect(answers.allSatisfy { $0["response"]?["behavior"] == "deny" && $0["response"]?["interrupt"] == true })
    }

    /// S10: ⌘⏎ before Ready is dropped, never queued — the call arriving
    /// later is held for a commit of its own.
    @Test func preReadyCommitDropped() async throws {
        let host = ScriptedActHost(.init(holdsTheCall: true))
        let session = ActSessionTestbed.session(host)
        let stream = await session.start(Self.request)
        #expect(await ActSessionTestbed.until(stream) { $0 == .connecting } == [.connecting])
        // The act message is out, its answer held: no Ready yet.
        await ClaudeTestbed.until { host.processes.first?.userTexts.count == 2 }
        let early = ActRules.CommitToken(epoch: 1, requestID: ActWireFixtures.requestID,
                                         valuesDigest: ActRules.digest(Self.values) ?? "")
        #expect(await session.commit(early, values: Self.values) == .notReady)
        host.processes.first?.release()
        let events = await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)
        let ready = try #require(ActProcessTestbed.ready(events))
        #expect(ActSessionTestbed.answers(host.processes.first).isEmpty, "the early commit was queued")
        let token = try #require(ActRules.token(for: ready, values: Self.values))
        #expect(await session.commit(token, values: Self.values) == .allowed)
        guard case .sent = await ActSessionTestbed.until(stream).first else {
            Issue.record("the act did not send")
            return
        }
    }

    /// A cancel and a commit made together: whichever the flow reads first
    /// decides, and after a cancel no allow is ever written.
    @Test func cancelThenCommitSendsNothing() async throws {
        let host = ScriptedActHost()
        let session = ActSessionTestbed.session(host)
        let stream = await session.start(Self.request)
        let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        let token = try #require(ActRules.token(for: ready, values: Self.values))
        await session.cancel()
        #expect(await session.commit(token, values: Self.values) == .notReady)
        #expect(await ActSessionTestbed.until(stream) == [.refused(.cancelled)])
        let answers = ActSessionTestbed.answers(host.processes.first)
        #expect(!answers.contains { $0["response"]?["behavior"] == "allow" })
    }

    /// The review's `ActRulesTests.mayApproveOnlyFromThisCardsCommit`, at the
    /// session: a token from an earlier act's card commits nothing in this
    /// one.
    @Test func mayApproveOnlyFromThisCardsCommit() async throws {
        let host = ScriptedActHost()
        let session = ActSessionTestbed.session(host)
        let first = await session.start(Self.request)
        let old = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(first, ActSessionTestbed.isReady)))
        await session.cancel()
        _ = await ActSessionTestbed.until(first)
        let second = await session.start(Self.request)
        let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(second, ActSessionTestbed.isReady)))
        #expect(ready.epoch != old.epoch)
        let oldToken = try #require(ActRules.token(for: old, values: Self.values))
        #expect(await session.commit(oldToken, values: Self.values) == .stale)
        await session.cancel()
        _ = await ActSessionTestbed.until(second)
    }

    /// T25: never warm — each act spawns its own process, and none outlives
    /// its act.
    @Test func neverWarm() async throws {
        let host = ScriptedActHost()
        let session = ActSessionTestbed.session(host)
        for _ in 0 ..< 2 {
            let stream = await session.start(Self.request)
            let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream,
                                                                                         ActSessionTestbed.isReady)))
            let token = try #require(ActRules.token(for: ready, values: Self.values))
            #expect(await session.commit(token, values: Self.values) == .allowed)
            _ = await ActSessionTestbed.until(stream)
        }
        #expect(host.processes.count == 2)
        #expect(host.processes.allSatisfy { !$0.isRunning })
        #expect(await !session.isBusy)
        // No follow-up exists to ask for: `ActSession` has no such call, so a
        // second turn on an act process is not expressible (T25).
    }

    /// The act's whole order on the wire: `/clear`, then the act message, then
    /// the allow — nothing before the init passed, nothing after the result.
    @Test func theOrderIsClearInitMessageAllow() async throws {
        let host = ScriptedActHost()
        let session = ActSessionTestbed.session(host)
        let stream = await session.start(Self.request)
        let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        let token = try #require(ActRules.token(for: ready, values: Self.values))
        #expect(await session.commit(token, values: Self.values) == .allowed)
        _ = await ActSessionTestbed.until(stream)
        let process = try #require(host.processes.first)
        #expect(process.written.count == 3)
        #expect(process.userTexts == [ClaudeRecipe.clear, ActMessage.act(Self.request.target)])
        #expect(ActSessionTestbed.answers(process).map { $0["response"]?["behavior"] } == ["allow"])
        #expect(process.signals.contains(.terminate), "the process was not ended after the result")
    }

    /// L4b: under `--max-turns 1` the allowed call's result comes, then the
    /// turn ends `error_max_turns` — the act is sent, and that end is a
    /// normal one. The same end without the result before it is not.
    @Test func theMaxTurnsEndAfterTheResultIsANormalEnd() async throws {
        let host = ScriptedActHost(.init(afterAllow: ActWireFixtures.toolResult + ActWireFixtures.maxTurnsResult))
        let session = ActSessionTestbed.session(host)
        let stream = await session.start(Self.request)
        let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        let token = try #require(ActRules.token(for: ready, values: Self.values))
        #expect(await session.commit(token, values: Self.values) == .allowed)
        #expect(await ActSessionTestbed.until(stream)
            == [.sent(ActSent(reply: "Created issue ENG-1 (fixture).", tooLongToShow: false, sentInput: Self.values))])

        let bare = ScriptedActHost(.init(afterAllow: ActWireFixtures.maxTurnsResult))
        let other = ActSessionTestbed.session(bare)
        let next = await other.start(Self.request)
        let held = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(next, ActSessionTestbed.isReady)))
        let second = try #require(ActRules.token(for: held, values: Self.values))
        #expect(await other.commit(second, values: Self.values) == .allowed)
        #expect(await ActSessionTestbed.until(next) == [.mayHaveHappened(.noResultAfterAllow)])
    }

    /// The review's round 2, finding 1 (N7): the CLI runs the call on
    /// someone else's approval and never asks Glint; the vendor answers an
    /// error, a timeout that may still have written. Not "nothing was sent".
    @Test func anErroredResultWithoutAllowMayHaveHappened() async {
        let host = ScriptedActHost(.init(answer: ActWireFixtures.toolUse + ActWireFixtures.vendorError))
        let session = ActSessionTestbed.session(host)
        let events = await ActSessionTestbed.until(await session.start(Self.request))
        #expect(events.last == .mayHaveHappened(.resultWithoutAllow))
        #expect(ActSessionTestbed.answers(host.processes.first).allSatisfy { $0["response"]?["behavior"] != "allow" })
    }

    /// The CLI's own measured denial, for a call Glint never allowed, is the
    /// one result that says nothing ran.
    @Test func theMeasuredDenialWithoutAllowIsRefused() async {
        let host = ScriptedActHost(.init(answer: ActWireFixtures.toolUse + ActWireFixtures.denied))
        let session = ActSessionTestbed.session(host)
        let events = await ActSessionTestbed.until(await session.start(Self.request))
        #expect(events.last == .refused(.withdrawn))
    }

    /// The review's round 2, finding 5: the commit is read before a
    /// withdrawal already on the pipe. The allow is written, the CLI had
    /// taken the request back, and the call ran on another answer: "may have
    /// happened", never "Sent" with the card's values.
    @Test func aCommitCrossingAWithdrawalIsNeverSent() async throws {
        let host = ScriptedActHost(.init(afterAllow: ActWireFixtures.cancel + ActWireFixtures.toolResult))
        let session = ActSessionTestbed.session(host)
        let stream = await session.start(Self.request)
        let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        let token = try #require(ActRules.token(for: ready, values: Self.values))
        #expect(await session.commit(token, values: Self.values) == .allowed)
        #expect(await ActSessionTestbed.until(stream) == [.mayHaveHappened(.withdrawnAfterAllow)])
    }

    /// A withdrawal for another request than the allowed one changes nothing.
    @Test func aWithdrawalOfAnotherRequestAfterTheAllowIsIgnored() async throws {
        let otherCancel = ActWireFixtures.cancel[0].replacingOccurrences(of: ActWireFixtures.requestID,
                                                                         with: "cccccccc-0000-4000-8000-000000000002")
        let host = ScriptedActHost(.init(afterAllow: [otherCancel] + ActWireFixtures.toolResult))
        let session = ActSessionTestbed.session(host)
        let stream = await session.start(Self.request)
        let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        let token = try #require(ActRules.token(for: ready, values: Self.values))
        #expect(await session.commit(token, values: Self.values) == .allowed)
        guard case .sent = await ActSessionTestbed.until(stream).first else {
            Issue.record("another request's withdrawal changed the outcome")
            return
        }
    }

    /// The review's round 2, finding 2: learn under `dontAsk` — the example
    /// call, then a successful result for it, both already on the pipe. The
    /// call ran on something else's approval: the violation, never the
    /// fields.
    @Test func learnSeesASuccessfulResultAfterTheToolUse() async {
        let host = ScriptedActHost(.init(answer: ActWireFixtures.learnToolUse + ActWireFixtures.toolResult))
        let session = ActSessionTestbed.session(host)
        let target = ActTestTargets.linear(otherServers: [], otherTools: [])
        #expect(await session.learnFields(target) == .violation(target.toolName, ranUnasked: true))
        // Said at the result, and the process ended there at once — not left
        // to read it and answer, nor to run out the learn's timeout.
        #expect(host.processes.first?.signals.contains(.terminate) == true, "the learn was not ended at the result")
    }

    /// Learn gives the fields once the call came back the CLI's denial — L4c's
    /// `dontAsk` lines — and ends the process at once: no grace for another
    /// model call.
    @Test func learnGivesTheFieldsAfterTheDenialAndEndsAtOnce() async throws {
        let host = ScriptedActHost(.init(answer: ActWireFixtures.learnToolUse + ActWireFixtures.learnDenied))
        let session = ActSessionTestbed.session(host)
        let target = ActTestTargets.linear(otherServers: [], otherTools: [])
        guard case let .fields(fields) = await session.learnFields(target) else {
            Issue.record("no fields")
            return
        }
        #expect(fields.map(\.name) == ["description", "labels", "priority", "team", "title"])
        let process = try #require(host.processes.first)
        #expect(process.signals.contains(.terminate), "the learn process was left its grace")
    }

    /// S19, at the card's moment: the measured shape may go without the card
    /// — unless Claude Code's managed policy is on this Mac, whose own ask
    /// rule would look exactly the same.
    @Test func aManagedPolicyIsAskedAtReady() async throws {
        for managed in [false, true] {
            let host = ScriptedActHost()
            let session = ActSessionTestbed.session(host, managedPolicy: managed)
            let stream = await session.start(Self.request)
            let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream,
                                                                                         ActSessionTestbed.isReady)))
            #expect(ready.reasonFields == ["decision_reason_type": "rule"])
            #expect(ready.autoVerdict == (managed ? .managedPolicy(reason: nil) : .mayAllow))
            await session.cancel()
            _ = await ActSessionTestbed.until(stream)
        }
    }

    /// Under `dontAsk` only `dontAsk`'s own denial says the example call did
    /// not run: any other error result is the violation (L4c).
    @Test func learnTakesOnlyDontAsksOwnDenial() async {
        let target = ActTestTargets.linear(otherServers: [], otherTools: [])
        // A host's measured denial says the call did not run; a vendor's
        // error says it reached the vendor — the breaker's evidence (CA-14).
        for (answer, ranUnasked) in [(ActWireFixtures.denied, false), (ActWireFixtures.vendorError, true)] {
            let host = ScriptedActHost(.init(answer: ActWireFixtures.learnToolUse + answer))
            let session = ActSessionTestbed.session(host)
            #expect(await session.learnFields(target) == .violation(target.toolName, ranUnasked: ranUnasked))
        }
    }

    /// F7x: a connector on the wildcard can stay `pending` past ~10 s. An act
    /// on a vendor Glint does not know polls `/clear` at every wildcard
    /// offset before it refuses; one on a known vendor, at the short ones.
    @Test func theWildcardPathPollsLongerBeforeItRefuses() async throws {
        let unknown = ActRequest(target: ActTestTargets.asana(), destinationLabel: "Asana")
        let wildcard = ScriptedActHost(.init(pendingForever: true,
                                             renamed: ("claude.ai Asana", "mcp__claude_ai_Asana__create_task")))
        let events = await ActSessionTestbed.until(await ActSessionTestbed.session(wildcard).start(unknown))
        #expect(events.last == .refused(.connectorNotReady(server: "claude.ai Asana")))
        #expect(try #require(wildcard.processes.first).userTexts == Array(repeating: ClaudeRecipe.clear, count: 5))

        let known = ScriptedActHost(.init(pendingForever: true))
        let short = await ActSessionTestbed.until(await ActSessionTestbed.session(known).start(Self.request))
        #expect(short.last == .refused(.connectorNotReady(server: "claude.ai Linear")))
        #expect(try #require(known.processes.first).userTexts == Array(repeating: ClaudeRecipe.clear, count: 2))
    }

    /// Discovery runs on the wildcard: it polls at the wildcard's offsets
    /// while a connector is still `pending`.
    @Test func discoveryPollsAtTheWildcardsOffsets() async throws {
        let host = ScriptedActHost(.init(pendingForever: true))
        let outcome = await ActSessionTestbed.session(host).discover()
        guard case let .servers(servers, _) = outcome else {
            Issue.record("no servers: \(outcome)")
            return
        }
        #expect(servers.map(\.status) == ["pending"])
        #expect(try #require(host.processes.first).userTexts == Array(repeating: ClaudeRecipe.clear, count: 5))
    }

    // MARK: A call nobody asked Glint about (the review's COMMIT-2)

    /// Probe A: something else approved the call, so no `can_use_tool`
    /// came, and the user closed the card while it ran — "may have
    /// happened", never "Cancelled. Nothing was sent."
    @Test func aCancelWithACallOutMayHaveHappened() async throws {
        let host = InFlightHost()
        let session = ActSessionTestbed.session(host)
        let stream = await session.start(Self.request)
        await ClaudeTestbed.until { host.processes.first?.userTexts.count == 2 }
        await TaskSleep.sleep(for: .milliseconds(300))
        await session.cancel()
        #expect(await ActSessionTestbed.until(stream) == [.connecting, .mayHaveHappened(.unansweredCall)])
    }

    /// Probe B: the process ends with the call out and no result.
    @Test func anExitWithACallOutMayHaveHappened() async {
        let host = InFlightHost(.init(exitAfterToolUse: true))
        let events = await ActSessionTestbed.until(await ActSessionTestbed.session(host).start(Self.request))
        #expect(events == [.connecting, .mayHaveHappened(.unansweredCall)])
    }

    /// Probe C: the call's success comes while Glint is ending the process,
    /// inside its grace — read, never dropped, and judged.
    @Test func aResultInTheGraceIsRead() async throws {
        let host = InFlightHost(.init(resultAfter: .milliseconds(1500), keepsRunningAfterInputCloses: true))
        let session = ActSessionTestbed.session(host, quitGrace: .seconds(1))
        let stream = await session.start(Self.request)
        await ClaudeTestbed.until { host.processes.first?.userTexts.count == 2 }
        await TaskSleep.sleep(for: .milliseconds(1000))
        await session.cancel()
        #expect(await ActSessionTestbed.until(stream) == [.connecting, .mayHaveHappened(.resultWithoutAllow)])
    }

    /// Probe D: the card's timeout with the call out is no expiry — nothing
    /// to start again, since something may have run.
    @Test func anExpiryWithACallOutMayHaveHappened() async {
        let host = InFlightHost()
        let events = await ActSessionTestbed.until(await ActSessionTestbed.session(host, beforeCommit: .milliseconds(600))
            .start(Self.request))
        #expect(events == [.connecting, .mayHaveHappened(.unansweredCall)])
    }

    /// The control: the same success read before any end.
    @Test func aResultBeforeAnyEndMayHaveHappened() async {
        let host = InFlightHost(.init(resultAfter: .milliseconds(200)))
        let events = await ActSessionTestbed.until(await ActSessionTestbed.session(host).start(Self.request))
        #expect(events == [.connecting, .mayHaveHappened(.resultWithoutAllow)])
    }

    /// What stays "nothing was sent": the call reached Glint and was held —
    /// a cancel denies it, and the CLI's own measured denial, read in the
    /// grace, says it did not run — and the card's timeout on a held call
    /// is the expiry that may start again.
    @Test func aHeldCallCancelledOrExpiredStaysRefused() async throws {
        let host = ScriptedActHost()
        let session = ActSessionTestbed.session(host)
        let stream = await session.start(Self.request)
        _ = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        await session.cancel()
        #expect(await ActSessionTestbed.until(stream) == [.refused(.cancelled)])
        let expired = await ActSessionTestbed.until(await ActSessionTestbed.session(ScriptedActHost(),
                                                                                    beforeCommit: .milliseconds(400))
                .start(Self.request))
        #expect(expired.last == .expired)
    }

    /// The call reached Glint as a `can_use_tool` and was held; the process
    /// then goes without a word. Glint's own deny answered it, so it never
    /// ran: the request alone settles the call, and "nothing was sent" is
    /// true.
    @Test func aHeldCallIsSettledByItsRequestAlone() async throws {
        let host = InFlightHost(.init(answer: ActWireFixtures.toolUse + ActWireFixtures.permissionRequest))
        let session = ActSessionTestbed.session(host)
        let stream = await session.start(Self.request)
        _ = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        await session.cancel()
        #expect(await ActSessionTestbed.until(stream) == [.refused(.cancelled)])
    }

    /// The same drain for learn: the example call shows only once Glint is
    /// ending a cancelled learn, and its success comes in the grace — the
    /// violation, never "refused".
    @Test func aLearnCallSeenOnlyInTheGraceIsAViolation() async throws {
        let host = InFlightHost(.init(resultAfter: .milliseconds(300), keepsRunningAfterInputCloses: true,
                                      answer: [], result: ActWireFixtures.learnToolUse + ActWireFixtures.toolResult))
        let session = ActSessionTestbed.session(host, quitGrace: .seconds(1))
        let target = ActTestTargets.linear()
        let learning = Task { await session.learnFields(target) }
        await ClaudeTestbed.until { host.processes.first?.userTexts.count == 2 }
        await session.cancel()
        #expect(await learning.value == .violation(target.toolName, ranUnasked: true))
    }

    // MARK: The first answer's budget (the review's PROCESS-3)

    /// The first `/clear` of a fresh process is answered only after the CLI
    /// boots and its blocking MCP connect ends — up to 7.45 s in F7x — so it
    /// is not held to a warm `/clear`'s timeout (here 200 ms for 10 s).
    @Test func aSlowFirstAnswerIsWaitedFor() async throws {
        let host = SlowFirstClearHost(delay: .milliseconds(600))
        let session = ActSessionTestbed.session(host, commandTimeout: .milliseconds(200))
        let stream = await session.start(Self.request)
        let events = await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)
        #expect(ActProcessTestbed.ready(events) != nil, "\(events)")
        await session.cancel()
        _ = await ActSessionTestbed.until(stream)
    }

    /// Past the first answer's budget — the shell's `MCP_CONNECT_TIMEOUT_MS`
    /// plus the margin — the connector did not connect in time: never "set
    /// up differently", which nothing showed. Discovery says Claude Code
    /// could not start.
    @Test func aFirstAnswerPastItsBudgetIsAConnectorNotReady() async throws {
        let shell = EnvironmentShellHost(["PATH=/usr/bin:/bin", "HOME=/Users/tester", "MCP_CONNECT_TIMEOUT_MS=100"])
        let events = await ActSessionTestbed.until(await ActSessionTestbed.session(
            SlowFirstClearHost(delay: .seconds(2)), commandTimeout: .milliseconds(200),
            firstAnswerMargin: .milliseconds(300), shell: shell
        ).start(Self.request))
        #expect(events == [.connecting, .refused(.connectorNotReady(server: "claude.ai Linear"))])
        let discovery = await ActSessionTestbed.session(SlowFirstClearHost(delay: .seconds(2)),
                                                        commandTimeout: .milliseconds(200),
                                                        firstAnswerMargin: .milliseconds(300), shell: shell).discover()
        #expect(discovery == .refused(.couldNotStart("the first /clear went unanswered")))
    }

    // MARK: The pool and what a crash left (PROCESS-2, PROCESS-6)

    /// With every slot held — three Glints acting at once — an act cannot
    /// start, and says so: never a fresh folder outside the pool.
    @Test func everySlotHeldCannotStart() async throws {
        let temporary = ActSessionTestbed.temporary()
        let leases = (0 ..< ActRecipe.poolSize).compactMap { _ in ActRecipe.leaseSlot(temporary: temporary) }
        #expect(leases.count == ActRecipe.poolSize)
        let host = ScriptedActHost()
        let events = await ActSessionTestbed.until(await ActSessionTestbed.session(host, temporary: temporary)
            .start(Self.request))
        #expect(events == [.refused(.couldNotStart("every act folder is in use"))])
        #expect(host.processes.isEmpty)
        leases.forEach { $0.release() }
    }

    /// At launch: nothing left asks no login shell at all; what a crash
    /// left is removed, the lock files kept, and a second sweep finds
    /// nothing.
    @Test func theLaunchSweepRemovesWhatACrashLeft() async throws {
        let temporary = ActSessionTestbed.temporary()
        let shell = EnvironmentShellHost(["PATH=/usr/bin:/bin", "HOME=/Users/tester"])
        let session = ActSessionTestbed.session(ScriptedActHost(), shell: shell, temporary: temporary)
        #expect(await session.sweepLeftovers() == .none)
        #expect(shell.launches == 0, "a launch with nothing left asked the login shell")
        try ActRecipe.prepare(ActRecipe.Paths(temporary: temporary, slot: 0), purpose: .discovery,
                              systemPrompt: "prompt")
        #expect(await session.sweepLeftovers() == .removed)
        #expect(!ActRecipe.hasLeftovers(temporary: temporary))
        #expect(await session.sweepLeftovers() == .none)
        #expect(await !session.isBusy)
    }

    /// The fake session holds a commit to the same rules.
    @Test func theFakeSessionKeepsTheSameRules() async throws {
        let fake = FakeActSession(readyAfter: .zero)
        let stream = await fake.start(Self.request)
        let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        // Its request is the measured shape of Glint's own ask (L4).
        #expect(ready.requestKeys == ActRules.measuredRequestKeys)
        #expect(ready.autoVerdict == .mayAllow)
        let managed = FakeActSession(managedPolicyPresent: true, readyAfter: .zero)
        let managedStream = await managed.start(Self.request)
        let managedReady = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(
            managedStream, ActSessionTestbed.isReady)))
        #expect(managedReady.autoVerdict == .managedPolicy(reason: nil))
        await managed.cancel()
        let stale = ActRules.CommitToken(epoch: ready.epoch + 1, requestID: ready.requestID,
                                         valuesDigest: ActRules.digest(Self.values) ?? "")
        #expect(await fake.commit(stale, values: Self.values) == .stale)
        let refrozen: JSONValue = ["description": "x", "team": "OPS", "title": "y"]
        let token = try #require(ActRules.token(for: ready, values: refrozen))
        #expect(await fake.commit(token, values: refrozen) == .rejected(.inputRejected("a frozen value differs")))
        let good = try #require(ActRules.token(for: ready, values: Self.values))
        #expect(await fake.commit(good, values: Self.values) == .allowed)
        #expect(await ActSessionTestbed.until(stream)
            == [.sent(ActSent(reply: "Created (simulated).", tooLongToShow: false, sentInput: Self.values))])
        #expect(await fake.commits == [Self.values])
        #expect(fake.isSimulated)
    }
}
