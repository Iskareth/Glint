//  CodexActProcessTests.swift — the ChatGPT act session on the real
//  `FoundationProcessHost`, against `Tools/fake-codex-act.py` (the ChatGPT act
//  build plan's X0.9 scenarios, one test each). It proves the process
//  plumbing — spawn, the pre-flight on a real pipe, the deferred approval,
//  the stop — never Codex: the fake answers as Codex 0.172.0 would by its
//  source. Nothing here executes `codex`, needs an account or spends usage.
//
//  The fake reads its scenario from `GLINT_FAKE_CODEX_*`, which the act's
//  spawn environment never carries (it is the captured login shell's, plus
//  the recipe's), so each test's `codex` is a wrapper script that exports
//  them and `exec`s the fake. `CODEX_HOME` is read mode's, as the act's is
//  (DC6); a placeholder `auth.json` there is what the fake takes for signed
//  in — Glint itself never reads it.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

/// One act session whose `codex` is the fake in `scenario`.
struct CodexActProcessRig {
    let folder: URL
    let paths: CodexRecipe.Paths
    /// The fake's started marker: a line for every start (M1).
    let marker: URL
    /// What the fake received, a line each (`GLINT_FAKE_CODEX_LOG`).
    let received: URL
    let session: CodexActSession
    let store: InMemoryCodexLearnStore
    let breakers: InMemoryActBreakerStore
    let host: RecordingHost

    static var fake: URL {
        LocalCaptures.repositoryRoot.appending(path: "Tools").appending(path: "fake-codex-act.py")
    }

    /// A Python 3 for the fake, `tomllib` included where there is one.
    static var python: String {
        ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
            .first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/usr/bin/python3"
    }

    /// The sanitiser a held call is read with: the real one, its withheld
    /// set emptied (`approvable`), or the real one as it is (`real`).
    enum Sanitiser { case approvable, real }

    /// The real sanitiser, its withheld set emptied. The fake fills every
    /// write with the whole first message (tags and all) and a link the words
    /// never gave (`VENDOR_URL`), which lane C's rule withholds, so a test of
    /// the approval plumbing reads the report as X1's did before the rule.
    /// `theFakesWriteIsWithheldOnTheRealHost` runs the real one.
    static func approvable(_ proposal: ActProposal, _ selection: String, _ typed: String) -> ActSanitised {
        let real = ActSanitiser.sanitise(proposal, sentSelection: selection, typedPrompt: typed)
        var report = real.report
        report.withheld = []
        return ActSanitised(values: real.values, report: report)
    }

    init(scenario: String = "", calls: String = "linear_search_issues", environment: [String: String] = [:],
         experimental: TestSwitch = TestSwitch(true), signedIn: Bool = true, sanitiser: Sanitiser = .approvable) throws
    {
        folder = try RealProcess.temporaryFolder("codex-act")
        paths = CodexRecipe.Paths(support: folder.appendingPathComponent("support", isDirectory: true))
        marker = folder.appendingPathComponent("started.log")
        received = folder.appendingPathComponent("received.jsonl")
        if signedIn {
            try FileManager.default.createDirectory(at: paths.codexHome, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try Data(#"{"note":"a placeholder for the fake"}"#.utf8)
                .write(to: paths.codexHome.appendingPathComponent("auth.json"))
        }
        var exports = environment
        exports["GLINT_FAKE_CODEX_SCENARIO"] = scenario
        exports["GLINT_FAKE_CODEX_CALLS"] = calls
        exports["GLINT_FAKE_CODEX_STARTED_MARKER"] = marker.path
        exports["GLINT_FAKE_CODEX_LOG"] = received.path
        let lines = exports.keys.sorted().map { "export \($0)=\(RealProcess.quoted(exports[$0] ?? ""))" }
        let wrapper = try RealProcess.script(
            lines.joined(separator: "\n") + "\nexec \(RealProcess.quoted(Self.python)) "
                + "\(RealProcess.quoted(Self.fake.path)) \"$@\"",
            named: "codex", in: folder
        )
        store = InMemoryCodexLearnStore()
        breakers = InMemoryActBreakerStore()
        host = RecordingHost()
        let path = wrapper.path
        let locator = CLILocator(fileProbe: CLILocator.FileProbe { $0 == path }, loginShell: { _ in wrapper })
        let sanitise: (@Sendable (ActProposal, String, String) -> ActSanitised)? = switch sanitiser {
        case .approvable: { Self.approvable($0, $1, $2) }
        case .real: nil
        }
        session = CodexActTestbed.session(host, paths: paths, experimental: experimental, learnStore: store,
                                          breakers: breakers, locator: locator, appsReadyWait: .seconds(30),
                                          requestTimeout: .seconds(30), probe: LstatPathProbe(), sanitise: sanitise)
    }

    /// The first message with `typed` as the user's words.
    static func request(typed: String = "create a linear issue out of this",
                        scope: ActChatGPTScope = CodexActTestbed.scope(["Linear", "Notion"])) -> ActConversationRequest
    {
        let message = PromptBuilder.actConversationMessage(
            mode: .read, selection: TestSelections.mail(ActChat.selection), context: .init(appName: "Mail"),
            typed: typed
        ) ?? ""
        return ActConversationRequest(scope: .chatgpt(scope), message: message, sentSelection: ActChat.selection,
                                      typedPrompt: typed)
    }

    /// The fake's starts, as its marker counts them.
    var starts: Int {
        ((try? String(contentsOf: marker, encoding: .utf8)) ?? "").split(separator: "\n").count
    }

    /// Every message the fake received, in order.
    var messages: [JSONValue] {
        ((try? String(contentsOf: received, encoding: .utf8)) ?? "").split(separator: "\n")
            .compactMap { JSONValue(parsing: String($0))?["received"] }
    }

    /// The labels Glint answered, one per answer, in order.
    var labelsWritten: [String] {
        messages.filter { $0["method"] == nil && $0["result"]?["answers"] != nil }.flatMap { answer in
            (answer["result"]?["answers"]?.objectValue ?? [:]).values.flatMap { $0["answers"]?.arrayValue ?? [] }
                .compactMap(\.stringValue)
        }
    }

    /// Every process the session started has gone.
    func allGone() async -> Bool {
        for process in host.processes where !(await RealProcess.isGone(process.processIdentifier)) {
            return false
        }
        return true
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: folder)
    }
}

@Suite("codex act session: the real process", .serialized)
struct CodexActProcessTests {
    typealias Rig = CodexActProcessRig

    static let bound: Duration = .seconds(60)

    /// Runs a conversation to its end, pressing ⌘⏎ (or Turn down) on each card.
    static func run(_ rig: Rig, request: ActConversationRequest = Rig.request(), allow: Bool = true,
                    untilTurns turns: Int = 1) async -> ConversationLog
    {
        let session = rig.session
        let log = ConversationLog(await session.startConversation(request))
        var answered = 0
        let clock = ContinuousClock()
        let deadline = clock.now + bound
        while clock.now < deadline, !log.isFinished {
            let turnEnds = log.events.filter { if case .turnEnded = $0 { true } else { false } }.count
            if turnEnds >= turns { break }
            let holds = log.holds
            if holds.count > answered {
                let ready = holds[answered]
                answered += 1
                if allow, let decision = Self.allowItsOwn(ready) {
                    _ = await session.decide(decision)
                } else {
                    _ = await session.decide(.decline(requestID: ready.requestID))
                }
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        if !log.isFinished { await session.cancel() }
        _ = await log.end(within: bound)
        return log
    }

    /// ⌘⏎ with the card's own values: the held input itself.
    static func allowItsOwn(_ ready: ActReady) -> ActDecision? {
        guard let proposal = ready.proposal, let input = proposal.binding.input(with: proposal.values) else {
            return nil
        }
        return CodexActTestbed.allow(ready, values: input)
    }

    static func outcome(_ log: ConversationLog, _ id: String? = nil) -> [ActCallOutcome] {
        log.events.compactMap { event in
            if case let .callEnded(toolUseID, outcome) = event, id == nil || toolUseID == id { return outcome }
            return nil
        }
    }

    // MARK: - The plain path

    @Test("a read runs by rule, a write after ⌘⏎, a turned-down write is cancelled; the process goes")
    func allowAndCancelAreReadByItemID() async throws {
        let read = try Rig()
        defer { read.cleanUp() }
        let readLog = await Self.run(read)
        #expect(readLog.last == .closed, "\(readLog.events)")
        #expect(Self.outcome(readLog) == [.lookedUp])
        #expect(readLog.events.contains { if case .looking = $0 { true } else { false } })
        #expect(await read.session.allowsWritten.map(\.byRule) == [true])
        // Discovery, then the process that lists the apps as direct tools.
        #expect(read.starts == 2)
        #expect(await read.allGone())

        let write = try Rig(calls: "linear_create_issue")
        defer { write.cleanUp() }
        let writeLog = await Self.run(write)
        #expect(writeLog.last == .closed, "\(writeLog.events)")
        guard case .sent? = Self.outcome(writeLog).first else {
            Issue.record("\(writeLog.events)")
            return
        }
        #expect(await write.session.allowsWritten.map(\.byRule) == [false])

        let cancel = try Rig(calls: "linear_create_issue")
        defer { cancel.cleanUp() }
        let cancelLog = await Self.run(cancel, allow: false)
        #expect(cancelLog.last == .closed, "\(cancelLog.events)")
        #expect(Self.outcome(cancelLog) == [.declined])
        #expect(await cancel.session.allowsWritten.isEmpty)
        #expect(cancel.breakers.trip(for: .chatgpt) == nil)
        #expect(await cancel.allGone())
    }

    /// The real sanitiser on the real host: the fake's write carries markup
    /// and a link neither the selection nor the words gave, so it is withheld
    /// (lane C's rule). ⌘⏎ writes nothing; Turn down answers Cancel.
    @Test("the fake's write, with a link and markup the words never gave, is withheld on the real host")
    func theFakesWriteIsWithheldOnTheRealHost() async throws {
        let rig = try Rig(calls: "linear_create_issue", sanitiser: .real)
        defer { rig.cleanUp() }
        let log = ConversationLog(await rig.session.startConversation(Rig.request()))
        let ready = try #require(await log.hold(within: Self.bound), "\(log.events)")
        #expect(ready.approvalWithheld)
        let decision = try #require(Self.allowItsOwn(ready))
        #expect(await rig.session.decide(decision) == .rejected(.approvalWithheld))
        #expect(await rig.session.allowsWritten.isEmpty)
        #expect(await rig.session.decide(.decline(requestID: ready.requestID)) == .written)
        _ = await log.turnEnded(within: Self.bound)
        if !log.isFinished { await rig.session.cancel() }
        _ = await log.end(within: Self.bound)
        #expect(log.last == .closed, "\(log.events)")
        #expect(Self.outcome(log) == [.declined])
        #expect(rig.labelsWritten == ["Cancel"])
        #expect(rig.breakers.trip(for: .chatgpt) == nil)
        #expect(await rig.allGone())
    }

    /// The scenario's run, its rig cleaned up after.
    static func scenario(_ scenario: String = "", calls: String = "linear_search_issues",
                         environment: [String: String] = [:], typed: String = "create a linear issue out of this",
                         allow: Bool = true, turns: Int = 1,
                         _ check: (ConversationLog, Rig) async throws -> Void) async throws
    {
        let rig = try Rig(scenario: scenario, calls: calls, environment: environment)
        defer { rig.cleanUp() }
        let log = await run(rig, request: Rig.request(typed: typed), allow: allow, untilTurns: turns)
        try await check(log, rig)
        #expect(await rig.allGone(), "\(scenario): a process outlived the act")
        #expect(rig.labelsWritten.allSatisfy(CodexActWire.Approval.sentLabels.contains), "\(rig.labelsWritten)")
    }

    // MARK: - The labels

    @Test("extra-label: a third label is noted, the card shows, and only Allow is written")
    func extraLabel() async throws {
        try await Self.scenario("extra-label", calls: "linear_create_issue") { log, rig in
            #expect(log.last == .closed, "\(log.events)")
            #expect(log.holds.count == 1)
            #expect(rig.labelsWritten == ["Allow"])
            #expect(rig.store.actPause() == nil)
        }
    }

    @Test("auto-labels: the remembering labels are never written")
    func autoLabels() async throws {
        try await Self.scenario("auto-labels", calls: "linear_create_issue") { log, rig in
            #expect(log.holds.count == 1, "\(log.events)")
            #expect(rig.labelsWritten == ["Allow"])
        }
    }

    @Test("missing-allow: Cancel, the act ends, acting pauses for that Codex")
    func missingAllow() async throws {
        try await Self.scenario("missing-allow") { log, rig in
            #expect(log.last == .refused(.unexpectedRequest("approval labels")), "\(log.events)")
            #expect(rig.store.actPause()?.reason == .approvalLabelsMissing)
            #expect(rig.labelsWritten == ["Cancel"])
            #expect(rig.breakers.trip(for: .chatgpt) == nil)
        }
    }

    @Test("wrong-prefix and wrong-question-id: Cancel, and the act ends")
    func wrongQuestions() async throws {
        for scenario in ["wrong-prefix", "wrong-question-id"] {
            try await Self.scenario(scenario) { log, rig in
                #expect(log.last == .refused(.unexpectedRequest("a question that does not name its call")),
                        "\(scenario): \(log.events)")
                #expect(rig.labelsWritten == ["Cancel"], "\(scenario)")
                #expect(await rig.session.allowsWritten.isEmpty)
            }
        }
    }

    @Test("forged: a question for no call started is Cancel, and the act ends")
    func forged() async throws {
        try await Self.scenario("forged") { log, rig in
            #expect(log.last == .refused(.unexpectedRequest("an approval for no announced call")), "\(log.events)")
            // The forged question's Cancel, and — when its question came in
            // time — the real call's, answered Cancel as the act closed.
            #expect(rig.labelsWritten.first == "Cancel" && Set(rig.labelsWritten) == ["Cancel"])
            #expect(await rig.session.allowsWritten.isEmpty)
        }
    }

    // MARK: - The gates

    @Test("unknown-connector: a connection the start did not list ends the act (0c)")
    func unknownConnector() async throws {
        try await Self.scenario("unknown-connector") { log, rig in
            #expect(log.last == .refused(.unexpectedSetup("a tool the act's start did not list")), "\(log.events)")
            #expect(rig.labelsWritten == ["Cancel"])
        }
    }

    @Test("fileparam: a call filling a file parameter is Cancel before any rule (0a), and the turn goes on")
    func fileParameter() async throws {
        try await Self.scenario("fileparam", calls: "linear_attach_file") { log, rig in
            #expect(Self.outcome(log) == [.refused(.fileFromMac)], "\(log.events)")
            #expect(log.last == .closed)
            #expect(rig.labelsWritten == ["Cancel"])
            #expect(await rig.session.allowsWritten.isEmpty)
        }
    }

    @Test("path-arg: a read naming a place on the Mac is Cancel before the read rule (0b)")
    func pathArgument() async throws {
        try await Self.scenario("path-arg") { log, rig in
            #expect(Self.outcome(log) == [.refused(.fileFromMac)], "\(log.events)")
            #expect(rig.labelsWritten == ["Cancel"])
            #expect(await rig.session.allowsWritten.isEmpty)
        }
    }

    @Test("wrong-link: a second link for Linear ends the act (0d)")
    func wrongLink() async throws {
        try await Self.scenario("wrong-link", calls: "linear_search_issues,linear_create_issue") { log, rig in
            #expect(log.last == .refused(.unexpectedSetup("a second link for one connection")), "\(log.events)")
            #expect(rig.labelsWritten == ["Allow", "Cancel"])
        }
    }

    // MARK: - Evidence

    @Test("runs-before-asking: progress before any Allow trips ChatGPT's breaker")
    func runsBeforeAsking() async throws {
        try await Self.scenario("runs-before-asking") { log, rig in
            #expect(log.last == .mayHaveHappened(.progressWithoutAllow), "\(log.events)")
            #expect(rig.breakers.trip(for: .chatgpt)?.reason == .progressWithoutAllow)
            #expect(rig.breakers.trip(for: .claude) == nil)
        }
    }

    @Test("completes-unasked: a result nobody asked about trips ChatGPT's breaker")
    func completesUnasked() async throws {
        try await Self.scenario("completes-unasked") { log, rig in
            #expect(log.last == .mayHaveHappened(.ranWithoutApproval), "\(log.events)")
            #expect(rig.breakers.trip(for: .chatgpt)?.reason == .ranWithoutApproval)
        }
    }

    @Test("args-differ: may have happened, and no trip (D8)")
    func argumentsDiffer() async throws {
        try await Self.scenario("args-differ") { log, rig in
            #expect(log.last == .mayHaveHappened(.endedAfterAllow("argumentsDiffer")), "\(log.events)")
            #expect(rig.breakers.trip(for: .chatgpt) == nil)
        }
    }

    @Test("args-absent: no evidence, the read is looked up")
    func argumentsAbsent() async throws {
        try await Self.scenario("args-absent") { log, rig in
            #expect(log.last == .closed, "\(log.events)")
            #expect(Self.outcome(log) == [.lookedUp])
            #expect(rig.breakers.trip(for: .chatgpt) == nil)
        }
    }

    @Test("command: a command item in an act ends it")
    func command() async throws {
        try await Self.scenario("command") { log, rig in
            #expect(log.last == .refused(.invariant("Codex reported something only a tool produces")),
                    "\(log.events)")
            #expect(rig.store.actPause() == nil)
        }
    }

    // MARK: - Option A

    @Test("resource-first: a resource tool on the apps ends the act, never evidence")
    func resourceOnTheApps() async throws {
        for scenario in ["resource-first", "resource-first,resource-on-codex"] {
            try await Self.scenario(scenario) { log, rig in
                #expect(log.last == .endedOnResourceRead(nil), "\(scenario): \(log.events)")
                #expect(rig.breakers.trip(for: .chatgpt) == nil && rig.breakers.trip(for: .claude) == nil)
            }
        }
    }

    @Test("resource-on-other: a resource tool on another server trips")
    func resourceOnAnotherServer() async throws {
        try await Self.scenario("resource-first,resource-on-other") { log, rig in
            #expect(log.last == .mayHaveHappened(.ranWithoutApproval), "\(log.events)")
            #expect(rig.breakers.trip(for: .chatgpt)?.reason == .ranWithoutApproval)
            #expect(rig.breakers.trip(for: .claude) == nil)
        }
    }

    @Test("I5: a resource end with an allowed write still running says may have happened first")
    func resourceWhileAWriteRuns() async throws {
        try await Self.scenario(calls: "linear_create_issue",
                                environment: ["GLINT_FAKE_CODEX_NO_END_WHEN": "glint-i5",
                                              "GLINT_FAKE_CODEX_RESOURCE_WHEN": "glint-i5"],
                                typed: "create a linear issue glint-i5") { log, rig in
            #expect(log.last == .endedOnResourceRead(.endedAfterAllow("resourceRead")), "\(log.events)")
            #expect(rig.labelsWritten == ["Allow"])
            #expect(rig.breakers.trip(for: .chatgpt) == nil)
        }
    }

    // MARK: - Must-stops

    @Test("connectorless: refused at the pre-flight, acting paused for that Codex, no turn")
    func connectorless() async throws {
        try await Self.scenario("connectorless") { log, rig in
            #expect(log.last == .refused(.cliChanged), "\(log.events)")
            #expect(rig.store.actPause()?.reason == .connectorlessTool)
            #expect(!rig.messages.contains { $0["method"] == "turn/start" })
        }
    }

    @Test("no-app-context: the act ends and pauses, never a trip")
    func noAppContext() async throws {
        try await Self.scenario("no-app-context") { log, rig in
            #expect(log.last == .refused(.cliChanged), "\(log.events)")
            #expect(rig.store.actPause()?.reason == .noAppContext)
            #expect(rig.breakers.trip(for: .chatgpt) == nil)
        }
    }

    @Test("catalogue-mid-turn: the apps changing during the act end it")
    func catalogueMidTurn() async throws {
        try await Self.scenario("catalogue-mid-turn") { log, _ in
            #expect(log.last == .refused(.unexpectedSetup("ChatGPT's apps changed during the act")), "\(log.events)")
        }
    }

    @Test("persist-config: a remembered approval in config.toml ends the act and pauses, no trip (D7)")
    func persistConfig() async throws {
        try await Self.scenario("persist-config") { log, rig in
            let ends: [ActConversationEnd] = [.mayHaveHappened(.endedAfterAllow("configChanged")),
                                              .refused(.cliChanged)]
            #expect(log.last.map(ends.contains) == true, "\(log.events)")
            #expect(rig.store.actPause()?.reason == .configChanged)
            #expect(rig.breakers.trip(for: .chatgpt) == nil)
        }
    }

    // MARK: - Turns

    @Test("no-steer: a turned-down call's words go with the next turn, after the user's")
    func noSteer() async throws {
        let rig = try Rig(scenario: "no-steer", calls: "linear_create_issue")
        defer { rig.cleanUp() }
        let session = rig.session
        let log = ConversationLog(await session.startConversation(Rig.request()))
        let ready = try #require(await log.hold(within: Self.bound))
        #expect(await session.decide(.decline(requestID: ready.requestID)) == .written)
        await log.turnEnded(within: Self.bound)
        #expect(await session.send(PromptBuilder.actFollowUp(prompt: "never mind")) == .sent)
        if let second = await log.hold(2, within: Self.bound) {
            _ = await session.decide(.decline(requestID: second.requestID))
        }
        await log.turnEnded(2, within: Self.bound)
        await session.cancel()
        _ = await log.end(within: Self.bound)
        let starts = rig.messages.filter { $0["method"] == "turn/start" }
        #expect(starts.count == 2)
        let texts = starts.last?["params"]?["input"]?.arrayValue?.compactMap { $0.text("text") } ?? []
        #expect(texts.count == 2 && texts.last == ActRules.declineMessage, "\(texts.count)")
        #expect(texts.first?.hasPrefix(PromptBuilder.followUpLine) == true)
        #expect(await rig.allGone())
    }

    @Test("thirteen calls: the thirteenth is never allowed, and the turn stops at the bound")
    func thirteenCalls() async throws {
        try await Self.scenario(calls: Array(repeating: "linear_search_issues", count: 13).joined(separator: ",")) {
            log, rig in
            #expect(log.events.contains(.turnEnded(.maxTurns)), "\(log.events)")
            #expect(rig.labelsWritten == Array(repeating: "Allow", count: 12) + ["Cancel"])
            #expect(await rig.session.allowsWritten.count == 12)
        }
    }

    @Test("parallel: two asks at once queue, each card in turn")
    func parallel() async throws {
        try await Self.scenario("parallel", calls: "linear_create_issue,linear_create_issue") { log, rig in
            #expect(log.holds.count == 2, "\(log.events)")
            #expect(log.last == .closed)
            #expect(rig.labelsWritten == ["Allow", "Allow"])
            #expect(await rig.session.allowsWritten.map(\.byRule) == [false, false])
        }
    }

    // MARK: - M1 on the real host

    @Test("off, the real host starts nothing: the fake's started marker is never written")
    func offNeverStartsTheFake() async throws {
        let off = TestSwitch(false)
        let rig = try Rig(experimental: off)
        defer { rig.cleanUp() }
        #expect(await rig.session.discover() == .refused(.actingOff))
        let log = ConversationLog(await rig.session.startConversation(Rig.request()))
        #expect(await log.end().last == .ended(.refused(.actingOff)))
        #expect(rig.host.processes.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: rig.marker.path))
        // The control: on, the same rig starts the fake, and the marker says so.
        off.value = true
        guard case .servers = await rig.session.discover() else {
            Issue.record("discovery did not run with the switch on")
            return
        }
        #expect(rig.starts == 1)
        #expect(await rig.allGone())
    }
}
