//  ClaudeCodeEngineTests.swift — ARCHITECTURE §3.4's guarantees, one by one,
//  against a scripted `claude` speaking the wire's real shape.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

// MARK: - The spawn

/// ENGINES §3.3, flag for flag, against the argv the live M0 run actually used
/// (its `spawn` record, 2026-09-19) — the recipe is the measured one, not a
/// transcription of it — with the one flag Claude Code 2.1.323 made necessary,
/// `--settings` turning its three built-in plugins off, where the lead's free
/// probe of 2026-11-16 put it (ENGINES §4f).
@Test func theSpawnIsTheRecipeTheLiveRunUsed() async {
    let host = FakeClaudeHost()
    let paths = ClaudeTestbed.paths()
    await ClaudeTestbed.engine(host, paths: paths).warm()

    guard let spec = host.launches.first else {
        Issue.record("warm spawned nothing")
        return
    }
    #expect(spec.executable.path.hasSuffix("/.local/bin/claude"))
    #expect(spec.arguments == [
        "-p", "--safe-mode", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
        "--include-partial-messages", "--model", "sonnet", "--effort", "low", "--tools", "",
        "--disallowedTools", "mcp__*", "--permission-prompts", "none", "--setting-sources", "",
        "--strict-mcp-config", "--no-session-persistence",
        // Hooks' second switch beside `--safe-mode` since lane A (CR-17).
        "--settings", #"{"disableAllHooks":true,"enabledPlugins":{"cc-plugin-agents-md@builtin":false,"#
            + #""cc-plugin-plugin-authoring@builtin":false,"cc-plugin-privacy@builtin":false}}"#,
        "--fallback-model", "haiku",
        "--system-prompt-file", paths.systemPrompt.path,
    ])
    // The empty, app-owned folder — never a project's (CLAUDE.md).
    #expect(spec.workingDirectory == paths.workingDirectory)
    // Its start-up stderr is read for Glint's own flags (CR-12a).
    #expect(spec.keepsStartupError)
    #expect(((try? FileManager.default.contentsOfDirectory(atPath: paths.workingDirectory.path)) ?? ["?"]).isEmpty)
}

/// ENGINES §3.2: the login shell's environment, minus the API-key variables,
/// plus the variable that removes the ~10 s post-turn delay. A user's own
/// `CLAUDE_CONFIG_DIR` is kept — that is why the shell is asked at all.
@Test func theEnvironmentIsTheShellsWithoutAPIKeys() async {
    let host = FakeClaudeHost()
    await ClaudeTestbed.engine(host).warm()

    let environment = host.launches.first?.environment ?? [:]
    #expect(environment["ANTHROPIC_API_KEY"] == nil)
    #expect(environment["ANTHROPIC_AUTH_TOKEN"] == nil)
    #expect(environment["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] == "1")
    #expect(environment["CLAUDE_CONFIG_DIR"] == "/Users/tester/.claude-work")
    #expect(environment["PATH"] == "/usr/bin:/bin")
}

/// The pre-flight: warming writes the two fixed commands and nothing else —
/// `/clear`, whose `init` is checked before anything of the user's is sent,
/// then the thinking setting.
@Test func warmingSendsOnlyTheFixedCommands() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    await engine.warm()

    #expect(host.last?.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])
    #expect(await engine.thinkingSetting == .applies)
}

/// `/config thinking=false` has never been measured (ENGINES §4a L3). If it
/// reaches the model it cost a turn — once, and never again this app run;
/// and the turn it spent is not the user's. Nor is it in the user's
/// conversation: a `/clear` follows it, before the user's text (G7).
@Test func aThinkingSettingThatReachesTheModelIsNotSentAgain() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.configAnswer = WireFixtures.rewriteTurn   // a whole model turn
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let request = ClaudeTestbed.request()
    let events = await ClaudeTestbed.collect(await engine.start(request))
    await engine.endSession()

    #expect(await engine.thinkingSetting == .unavailable)
    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(host.last?.userTexts.filter { $0 == ClaudeRecipe.thinkingOff }.count == 1)
    #expect(Array(host.last?.userTexts.prefix(4) ?? [])
        == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, ClaudeRecipe.clear, request.user])
    #expect(host.last?.userTexts.last == ClaudeRecipe.clear)
    #expect(host.launches.count == 1)
}

/// …and if that `/clear` is not confirmed, the model's `/config` exchange may
/// still be in the conversation — and, unanswered, its late `result` would be
/// taken for the user's turn. So the process goes, and the turn is written
/// only into its replacement (G7).
@Test(.timeLimit(.minutes(1)), arguments: ["unanswered", "refused"])
func aModelAnsweredSettingWhoseClearIsNotConfirmedCostsTheProcess(clear: String) async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.configAnswer = WireFixtures.rewriteTurn   // a whole model turn
    behaviour.laterClearAnswer = clear == "refused" ? [ClaudeBehaviour.refusedResult] : []
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let request = ClaudeTestbed.request()
    let events = await ClaudeTestbed.collect(await engine.start(request))

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(events.last?.isDone == true)
    #expect(host.launches.count == 2)
    #expect(host.processes.first?.isRunning == false)
    #expect(host.processes.first?.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, ClaudeRecipe.clear])
    #expect(host.last?.userTexts == [ClaudeRecipe.clear, request.user])
    #expect(await engine.thinkingSetting == .unavailable)
}

/// Refused by the CLI itself: harmless, and not sent again.
@Test func aRefusedThinkingSettingIsNotSentAgain() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.configAnswer = [WireFixtures.clearResponse[1].replacingOccurrences(of: #""is_error":false"#,
                                                                                    with: #""is_error":true"#)]
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    await engine.endSession()

    #expect(await engine.thinkingSetting == .unavailable)
    #expect(host.launches.count == 1)
    #expect(host.last?.userTexts.filter { $0 == ClaudeRecipe.thinkingOff }.count == 1)
}

/// Unanswered: the process goes — a late answer would be taken for the
/// user's turn — and its replacement starts without the setting. The turn
/// still answers.
@Test func anUnansweredThinkingSettingCostsTheProcessOnce() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.configAnswer = []
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(host.launches.count == 2)
    #expect(host.processes.first?.isRunning == false)
    #expect(host.last?.userTexts.contains(ClaudeRecipe.thinkingOff) == false)
    #expect(await engine.thinkingSetting == .unavailable)
}

/// A `claude` that dies on its own while `/config` waits left it unanswered —
/// not abandoned, which is Glint's own ending of a process (ENGINES §3.3). So
/// the setting is dropped and the process replaced once, and the turn is
/// answered; read as abandoned, the turn ended "stopped during start-up" and
/// the setting stayed untried, to be sent again on every spawn.
@Test(.timeLimit(.minutes(1))) func aProcessThatDiesDuringTheSettingIsReplacedWithoutIt() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.diesOnConfig = true
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let request = ClaudeTestbed.request()
    let events = await ClaudeTestbed.collect(await engine.start(request))

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer, "\(events)")
    #expect(events.last?.isDone == true)
    #expect(host.launches.count == 2)
    #expect(host.processes.first?.isRunning == false)
    #expect(host.last?.userTexts == [ClaudeRecipe.clear, request.user])
    #expect(await engine.thinkingSetting == .unavailable)
}

/// The first try decides, and the verdict is kept for that CLI version
/// (ENGINES §3.3) — so the next launch does not try again.
@Test func theThinkingVerdictIsRecordedForTheCLIVersion() async {
    let store = InMemoryThinkingVerdictStore()
    await ClaudeTestbed.engine(FakeClaudeHost(), thinkingVerdicts: store).warm()
    #expect(store.verdict(forCLIVersion: "2.1.278") == true)

    var behaviour = ClaudeBehaviour.standard
    behaviour.configAnswer = WireFixtures.rewriteTurn   // a whole model turn
    let modelStore = InMemoryThinkingVerdictStore()
    await ClaudeTestbed.engine(FakeClaudeHost(behaviour), thinkingVerdicts: modelStore).warm()
    #expect(modelStore.verdict(forCLIVersion: "2.1.278") == false)
}

/// A verdict already kept for this CLI version is adopted: one that says the
/// setting is not worth sending means it is not sent — no second model turn
/// on the next launch. Another version has not been tried, and is.
@Test func aKeptVerdictIsNotTriedAgain() async {
    let store = InMemoryThinkingVerdictStore()
    store.record(applies: false, forCLIVersion: "2.1.278")
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host, thinkingVerdicts: store)
    await engine.warm()

    #expect(host.last?.userTexts == [ClaudeRecipe.clear])
    #expect(await engine.thinkingSetting == .unavailable)

    let other = InMemoryThinkingVerdictStore()
    other.record(applies: false, forCLIVersion: "2.1.279")
    let fresh = FakeClaudeHost()
    await ClaudeTestbed.engine(fresh, thinkingVerdicts: other).warm()
    #expect(fresh.last?.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])
}

/// Only the first try is kept. A later `/config` that goes unanswered — a
/// loaded machine, after the setting was answered locally — drops it for this
/// run, but does not overwrite the kept verdict for every launch to come.
@Test func aLaterTryDoesNotOverwriteTheKeptVerdict() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.laterConfigAnswer = []
    let store = InMemoryThinkingVerdictStore()
    let engine = ClaudeTestbed.engine(FakeClaudeHost(behaviour), thinkingVerdicts: store)
    await engine.warm()
    await engine.endSession()

    #expect(await engine.thinkingSetting == .unavailable)
    #expect(store.verdict(forCLIVersion: "2.1.278") == true)
}

/// Nor is a first try kept when it says nothing certain about the CLI: a
/// timeout with nothing from the model — on a loaded machine a local answer
/// can be late — or a process that died while it waited. Either drops the
/// setting for this run; kept, it would be dropped for every launch on this
/// version, with no way back.
@Test(.timeLimit(.minutes(1)), arguments: ["timeout", "death"])
func anUnansweredFirstTryIsNotKeptForTheVersion(cause: String) async {
    var behaviour = ClaudeBehaviour.standard
    if cause == "death" { behaviour.diesOnConfig = true } else { behaviour.configAnswer = [] }
    let store = InMemoryThinkingVerdictStore()
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host, thinkingVerdicts: store)
    await engine.warm()

    #expect(await engine.thinkingSetting == .unavailable)
    #expect(host.launches.count == 2)
    #expect(store.verdict(forCLIVersion: "2.1.278") == nil)
}

/// …but a try the model had begun answering when the timeout came is a model
/// turn that outlasted it — a fact about the CLI, kept like any model-answered
/// try, or every launch would spend a turn finding it out again. The model's
/// first sign is a `message_start`; with partial messages off it would be the
/// whole assistant message.
@Test(.timeLimit(.minutes(1)), arguments: ["message_start", "assistant"])
func aFirstTryTheModelBeganAnsweringIsKept(sign: String) async {
    var behaviour = ClaudeBehaviour.standard
    // An `init` and the model's first sign — and no `result` in time.
    behaviour.configAnswer = sign == "assistant"
        ? [WireFixtures.rewriteTurn[0], ClaudeBehaviour.wholeAnswer]
        : Array(WireFixtures.rewriteTurn.prefix(3))
    let store = InMemoryThinkingVerdictStore()
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host, thinkingVerdicts: store)
    await engine.warm()

    #expect(await engine.thinkingSetting == .unavailable)
    #expect(host.launches.count == 2)
    #expect(host.processes.first?.isRunning == false)
    #expect(store.verdict(forCLIVersion: "2.1.278") == false)
}

/// Whether the model answered is read per command: a sign left by an earlier
/// one — here a pre-flight `/clear` the model answered, on a process since
/// replaced — does not make a later plain timeout a kept verdict.
@Test(.timeLimit(.minutes(1))) func aSignFromAnEarlierCommandIsNotTheSettings() async {
    var drifting = ClaudeBehaviour.standard
    // The model answers `/clear`: drift — on another version, since one whose
    // `/clear` the model answered is stopped from then on (CR-6).
    drifting.clearAnswer = WireFixtures.rewriteTurn.map { $0.replacingOccurrences(of: "2.1.278", with: "2.1.999") }
    let host = FakeClaudeHost(drifting)
    let store = InMemoryThinkingVerdictStore()
    let engine = ClaudeTestbed.engine(host, thinkingVerdicts: store)
    let drifted = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(drifted.last?.errorKind == .cliChanged)

    var silent = ClaudeBehaviour.standard
    silent.configAnswer = []
    host.behaviour = silent
    await engine.warm()

    #expect(await engine.thinkingSetting == .unavailable)
    #expect(store.verdict(forCLIVersion: "2.1.278") == nil)
}

/// Where the pre-flight's `/clear` brings no `init` (ENGINES §5.1 Q10), the
/// setting is not sent at all (CR-5, since lane A): a command is one more
/// line to a CLI whose report Glint has not checked. Before, the setting's
/// own answer named the version and was kept. Since the fix round's READ-2b
/// the spawn stops at that pre-flight, before the setting, so CR-5's guard
/// in `applyThinkingSetting` is a backstop this path no longer reaches;
/// what is held here is that nothing follows the `/clear`. Mutation: carry
/// on past the no-`init` pre-flight — `/config` is written — red.
@Test func noSettingIsSentBeforeAPassingInit() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearAnswer = [WireFixtures.clearResponse[0], WireFixtures.clearResponse[1]]   // no `init`
    let store = InMemoryThinkingVerdictStore()
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host, thinkingVerdicts: store)
    await engine.warm()

    #expect(await engine.lastWarmFailure?.kind == .cliChanged)
    #expect(host.last?.userTexts == [ClaudeRecipe.clear], "the thinking setting went to an unchecked CLI")
    #expect(await engine.thinkingSetting == .untried)
    #expect(store.verdict(forCLIVersion: "2.1.278") == nil)
}

/// `/clear` answered by the model means the CLI no longer runs the recipe —
/// Claude Code changed (`ReadModeStop`):
/// the reset every session relies on is gone. Refused before the user's text.
@Test func aClearThatReachesTheModelIsProtocolDrift() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearAnswer = WireFixtures.rewriteTurn
    let host = FakeClaudeHost(behaviour)
    let events = await ClaudeTestbed.collect(await ClaudeTestbed.engine(host).start(ClaudeTestbed.request()))

    #expect(events.count == 1 && events.first?.errorKind == .cliChanged)
    #expect(host.last?.userTexts == [ClaudeRecipe.clear])
}

/// How a command's `result` is read, on the measured lines.
@Test func commandAnswersAreReadOffTheResult() throws {
    func answer(_ line: String) throws -> ClaudeRecipe.CommandAnswer? {
        var parser = StreamJSONParser()
        for message in parser.feed(Data((line + "\n").utf8)) {
            if case let .result(result) = message { return ClaudeRecipe.CommandAnswer(result) }
        }
        return nil
    }
    #expect(try answer(WireFixtures.clearResponse[1]) == .local)
    #expect(try answer(WireFixtures.slashModelProbe[1]) == .local)
    #expect(try answer(WireFixtures.rewriteTurn[WireFixtures.rewriteTurn.count - 1]) == .modelTurn)
    let refused = WireFixtures.clearResponse[1].replacingOccurrences(of: #""is_error":false"#,
                                                                     with: #""is_error":true"#)
    #expect(try answer(refused) == .refused)
}

/// The user's model choice is what `warm()` spawns, so a choice other than
/// the default does not cost a cold start on every wake — and a request for
/// that model then finds the process ready.
@Test func warmingSpawnsThePreferredModel() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    await engine.preferModel("opus")
    await engine.warm()
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request(model: "opus")))

    #expect(host.launches.count == 1)
    #expect(host.launches.first.map { spec in
        spec.arguments.firstIndex(of: "--model").map { spec.arguments[$0 + 1] }
    } == "opus")
}

/// A refusal during the thinking setting cuts the setting short: the answer
/// is *abandoned*, which concludes nothing and respawns nothing. Read as
/// "unanswered" it respawned — each respawn's pre-flight `init` passed and
/// cleared the refusal, its `/config` answer failed G1 again, and a passing
/// `init` kept the backoff at zero: measured at 182 launches in 300 ms.
@Test(.timeLimit(.minutes(1))) func aRefusalDuringTheThinkingSettingRespawnsNothing() async {
    var behaviour = ClaudeBehaviour.standard
    // The pre-flight's `init` passes; the one `/config` provokes reports a tool.
    behaviour.configAnswer = [ClaudeBehaviour.initWithATool] + WireFixtures.slashModelProbe
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    // The refusal ends the turn at once; the spawn it interrupted settles on
    // the chain afterwards — and, respawning, never would. So wait for the
    // chain to empty, under a deadline that turns a loop into a red test
    // rather than a hang, then count.
    let deadline = ContinuousClock.now.advanced(by: .seconds(10))
    while await engine.chainDepth > 0, ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(5))
    }
    let settled = await engine.chainDepth == 0
    // The stop epoch ends a respawn loop, so a failing run cleans up too.
    await engine.shutdown()

    #expect(settled, "the chain never emptied: the engine kept respawning")
    #expect(events.count == 1 && events.first?.errorKind == .invariantFailed)
    #expect(host.launches.count == 1)
    #expect(await engine.thinkingSetting == .untried)
}

/// `prepare(for:)` does a request's local work ahead of it: after a turn in an
/// app with hints and its reset, readying for the default system prompt
/// writes the change back then, so the turn that follows writes its own text
/// and nothing else — the self-test's timed turn (review finding 6).
@Test func preparingForARequestLeavesItsTurnNothingButItsText() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request(system: "Slack hints")))
    await engine.endSession()

    let request = ClaudeTestbed.request(system: "Default system prompt")
    await engine.prepare(for: request)
    let before = host.last?.userTexts.count ?? 0
    let events = await ClaudeTestbed.collect(await engine.start(request))

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(Array(host.last?.userTexts.dropFirst(before) ?? []) == [request.user])
    #expect(host.launches.count == 1)
}

/// …and never while a turn is live: readying for another request would reset
/// the conversation under it.
@Test(.timeLimit(.minutes(1))) func preparingDuringALiveTurnDoesNothing() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.emitFirst = 6   // streaming, never finishing
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let live = await engine.start(ClaudeTestbed.request(system: "Slack hints"))
    while host.last?.userTexts.contains(where: { $0.hasPrefix("Rewrite") }) != true {
        try? await Task.sleep(for: .milliseconds(5))
    }
    let before = host.last?.userTexts.count ?? 0
    await engine.prepare(for: ClaudeTestbed.request(system: "Default system prompt"))

    #expect(host.last?.userTexts.count == before)
    await engine.shutdown()
    _ = await ClaudeTestbed.collect(live)
}

/// A login shell that did not answer is not a CLI that is not installed:
/// the CLI may be on a PATH only that shell knows. A turn then says so
/// (`.shellUnavailable`, which routes to setup), rather than offering to
/// install something that is there (review verification, 2026-10-05).
@Test(arguments: [
    LoginShell.Unavailable.timedOut(after: .seconds(10)),
    LoginShell.Unavailable.failed(reason: "Your login shell couldn't be started."),
])
func aLoginShellThatDidNotAnswerIsNotNotInstalled(unavailable: LoginShell.Unavailable) async {
    let host = FakeClaudeHost()
    let engine = ClaudeCodeEngine(
        host: host,
        locator: CLILocator(
            fileProbe: CLILocator.FileProbe { _ in false },
            loginShell: { _ in throw unavailable },
            sleeper: { _ in }
        ),
        shell: LoginShell(host: FakeShellHost()),
        configuration: ClaudeCodeEngine.Configuration(paths: ClaudeTestbed.paths(), respawnBackoff: [.zero])
    )
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

    #expect(events.count == 1 && events.first?.errorKind == .shellUnavailable)
    #expect(host.launches.isEmpty)
}

@Test func theFallbackModelIsTheNextCheaperOneAndNeverItself() {
    #expect(ClaudeRecipe.fallback(for: "opus") == "sonnet")
    #expect(ClaudeRecipe.fallback(for: "sonnet") == "haiku")
    #expect(ClaudeRecipe.fallback(for: "haiku") == nil)
    let paths = ClaudeTestbed.paths()
    #expect(!ClaudeRecipe.arguments(.init(model: "haiku"), paths: paths).contains("--fallback-model"))
}

/// A working folder with anything in it is a refusal: Glint put nothing there,
/// so something else did.
@Test func aWorkingFolderThatIsNotEmptyIsARefusal() throws {
    let paths = ClaudeTestbed.paths()
    try FileManager.default.createDirectory(at: paths.workingDirectory, withIntermediateDirectories: true)
    try Data("# planted".utf8).write(to: paths.workingDirectory.appendingPathComponent("CLAUDE.md"))
    #expect(throws: EngineError.self) { try ClaudeRecipe.prepare(paths, systemPrompt: "S") }
}

// MARK: - A turn

@Test func aTurnStreamsTheAnswerAndEndsDone() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(events.last?.isDone == true)
    // Spawned on demand, checked, then sent: the user's message comes after
    // the two fixed commands.
    #expect(Array(host.last?.userTexts.prefix(2) ?? []) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])
    #expect(host.last?.userTexts.count == 3)
}

/// ARCHITECTURE §3.5 step 3: deltas that arrive before the conversation's
/// `init` has passed are held, then released in order once it does. Since
/// the fix round's READ-2b a pre-flight with no `init` stops the spawn, so a
/// written turn meets the hold only after a reset of its own: the pre-flight
/// passes, then the turn opens with `conversation_reset`, and its deltas
/// come before the next `init`.
@Test func deltasBeforeAPassingInitAreHeldThenReleased() async {
    var behaviour = ClaudeBehaviour.standard
    let lines = WireFixtures.rewriteTurn
    behaviour.turn = [WireFixtures.clearResponse[0], lines[4], lines[5], lines[0]] + Array(lines[6...])
    let host = FakeClaudeHost(behaviour)
    let events = await ClaudeTestbed.collect(await ClaudeTestbed.engine(host).start(ClaudeTestbed.request()))

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(events.last?.isDone == true)
}

/// …and a turn whose `init` never passes delivers nothing at all (§3.5 step 5).
@Test func aTurnWhoseInitNeverArrivesDeliversNothing() async {
    var behaviour = ClaudeBehaviour.standard
    // A reset, then no init for the rest of the turn.
    behaviour.turn = [WireFixtures.clearResponse[0]] + Array(WireFixtures.rewriteTurn.dropFirst())
    let host = FakeClaudeHost(behaviour)
    let events = await ClaudeTestbed.collect(await ClaudeTestbed.engine(host).start(ClaudeTestbed.request()))

    #expect(ClaudeTestbed.text(events).isEmpty, "text from an unverified turn reached the consumer")
    // A CLI that sends no `init` at all has changed (`ReadModeStop.noInit`).
    #expect(events.last?.errorKind == .cliChanged)
}

// MARK: - G1

/// An `init` that reports a tool: the turn is refused and **nothing of the
/// user's was ever written** — the pre-flight caught it on `/clear`.
@Test func anInitWithAToolIsRefusedBeforeTheUsersTextIsSent() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.initLine = ClaudeBehaviour.initWithATool
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

    #expect(events.count == 1)
    #expect(events.last?.errorKind == .invariantFailed)
    #expect(host.processes.allSatisfy { $0.userTexts.allSatisfy { $0 == ClaudeRecipe.clear } },
            "something besides the pre-flight was written to a process whose init failed")
}

/// Refused until a respawn passes — and then it works again.
@Test func aRefusalLastsUntilARespawnPasses() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.initLine = ClaudeBehaviour.initWithATool
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request())).last?.errorKind
        == .invariantFailed)

    host.behaviour = .standard
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
}

/// §3.5 step 4 on a turn already written: the pre-flight's `init` passed, the
/// turn's own reports a tool. The turn is refused at once — the refusal its
/// only event, none of its text — without waiting for an interrupt or a
/// watchdog; the process goes, and the next turn is refused too.
@Test(.timeLimit(.minutes(1))) func aWrittenTurnWhoseInitFailsIsRefused() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.turn = [ClaudeBehaviour.initWithATool] + WireFixtures.rewriteTurn.dropFirst()
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let request = ClaudeTestbed.request()
    let events = await ClaudeTestbed.collect(await engine.start(request))

    #expect(events.count == 1 && events.first?.errorKind == .invariantFailed, "\(events)")
    #expect(await engine.hasTurnInFlight == false)
    #expect(host.processes.first?.userTexts.last == request.user, "the pre-flight was meant to pass")
    #expect(await ClaudeTestbed.until { host.processes.first?.isRunning == false })
    let next = await ClaudeTestbed.collect(await engine.start(request))
    #expect(next.last?.errorKind == .invariantFailed)
}

/// G1's gate on the other way text arrives — one whole `assistant` line,
/// with no deltas before it (§3.5 step 5). With no `init` after the turn's
/// own reset (READ-2b: a pre-flight with none stops the spawn), nothing of
/// it is shown…
@Test func aWholeMessageWithNoInitDeliversNothing() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.turn = [WireFixtures.clearResponse[0], ClaudeBehaviour.wholeAnswer,
                      WireFixtures.rewriteTurn[WireFixtures.rewriteTurn.count - 1]]
    let host = FakeClaudeHost(behaviour)
    let events = await ClaudeTestbed.collect(await ClaudeTestbed.engine(host).start(ClaudeTestbed.request()))

    #expect(ClaudeTestbed.text(events).isEmpty, "a whole message reached the consumer before any init passed")
    #expect(events.last?.errorKind == .cliChanged)
}

/// …nor when the `init` comes after it and fails.
@Test func aWholeMessageBeforeAFailingInitDeliversNothing() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.turn = [WireFixtures.clearResponse[0], ClaudeBehaviour.wholeAnswer, ClaudeBehaviour.initWithATool,
                      WireFixtures.rewriteTurn[WireFixtures.rewriteTurn.count - 1]]
    let host = FakeClaudeHost(behaviour)
    let events = await ClaudeTestbed.collect(await ClaudeTestbed.engine(host).start(ClaudeTestbed.request()))

    #expect(ClaudeTestbed.text(events).isEmpty, "a whole message reached the consumer ahead of a failing init")
    #expect(events.last?.errorKind == .invariantFailed)
}

/// A synthetic `assistant` message is the CLI's own words — the measured
/// one answers a local command (ENGINES §5.1 Q11) — never the model's: it
/// does not stand in for an answer.
@Test func aSyntheticMessageIsNeverTheAnswer() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.turn = [WireFixtures.rewriteTurn[0], WireFixtures.slashModelProbe[0],
                      WireFixtures.rewriteTurn[WireFixtures.rewriteTurn.count - 1]]
    let host = FakeClaudeHost(behaviour)
    let events = await ClaudeTestbed.collect(await ClaudeTestbed.engine(host).start(ClaudeTestbed.request()))

    #expect(ClaudeTestbed.text(events).isEmpty)
    #expect(events.last?.isDone == true)
}

// MARK: - G8, G12

@Test(arguments: ["/clear", "  /model opus"])
func aMessageBeginningWithASlashIsRefusedAndNotSent(user: String) async {
    let host = FakeClaudeHost()
    let events = await ClaudeTestbed.collect(await ClaudeTestbed.engine(host).start(ClaudeTestbed.request(user: user)))
    #expect(events.last?.errorKind == .invariantFailed)
    #expect(host.launches.isEmpty)
}

/// Without the guard the first turn is orphaned and never ends, so a
/// regression shows as a hang: the limit turns it into a failure.
@Test(.timeLimit(.minutes(1))) func aSecondTurnWhileOneIsInFlightIsBusy() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.emitFirst = 6   // streaming, never finishing
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let first = await engine.start(ClaudeTestbed.request())
    let second = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

    #expect(second.count == 1 && second.first?.errorKind == .busy)
    await engine.shutdown()
    _ = await ClaudeTestbed.collect(first)
}

// MARK: - G5, G6: interrupt and death

/// The measured interrupt: a control request, its receipt, an error result
/// with no text — the turn ends `.done`, and the process is kept.
@Test func anInterruptUsesTheControlRequestAndKeepsTheProcess() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.turn = WireFixtures.interruptTurn
    behaviour.emitFirst = 5
    behaviour.interruptAnswer = Array(WireFixtures.interruptTurn.dropFirst(5))
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let stream = await engine.start(ClaudeTestbed.request())

    var events: [EngineEvent] = []
    for try await event in stream {
        events.append(event)
        if case .textDelta = event { await engine.interrupt() }
    }

    #expect(events.last?.isDone == true)
    #expect(host.last?.written.contains(.control(subtype: "interrupt")) == true)
    #expect(host.last?.isRunning == true, "an interrupt with a receipt must not cost the warm process")
    #expect(host.launches.count == 1)
}

/// A consumer that walks away mid-stream reaches `interrupt()` (G6).
@Test func abandoningTheStreamInterruptsTheTurn() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.turn = WireFixtures.interruptTurn
    behaviour.emitFirst = 5
    behaviour.interruptAnswer = Array(WireFixtures.interruptTurn.dropFirst(5))
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let stream = await engine.start(ClaudeTestbed.request())
    let firstDelta = AsyncStream<Void>.makeStream()
    // Abandoned the way Coordinator abandons a turn: its consuming task is
    // cancelled (ARCHITECTURE §3.4 G12's single-flight).
    let consumer = Task {
        for try await event in stream { if case .textDelta = event { firstDelta.continuation.yield() } }
    }
    for await _ in firstDelta.stream { break }
    consumer.cancel()
    _ = await consumer.result

    for _ in 0 ..< 50 where !(host.last?.written.contains(.control(subtype: "interrupt")) ?? false) {
        try? await Task.sleep(for: .milliseconds(20))
    }
    #expect(host.last?.written.contains(.control(subtype: "interrupt")) == true)
}

/// The process dies mid-turn: the stream ends `.processDied`, never hangs, and
/// the next turn starts a fresh process. The turn ends with the process it was
/// written to — a regression hangs it, hence the limit.
@Test(.timeLimit(.minutes(1))) func aProcessThatDiesMidTurnEndsTheStreamAndIsReplaced() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.emitFirst = 8
    behaviour.dieMidTurn = true
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(events.last?.errorKind == .processDied)

    host.behaviour = .standard
    let next = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(ClaudeTestbed.text(next) == WireFixtures.rewriteAnswer)
    #expect(host.launches.count == 2)
}

/// A start-up check that is never answered ends that process rather than
/// letting a late answer land in the user's turn.
@Test func anUnansweredStartUpCheckIsAnErrorNotAHang() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearsAnswered = 0
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host, commandTimeout: .milliseconds(200))
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

    #expect(events.last?.errorKind == .processDied)
    #expect(host.last?.userTexts == [ClaudeRecipe.clear])
    #expect(host.last?.isRunning == false)
}

// MARK: - G7 and the session-level fields

@Test func endingASessionClearsAndResendsTheThinkingSetting() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    await engine.endSession()

    let texts = host.last?.userTexts ?? []
    #expect(texts.suffix(2) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])
}

/// A reset whose `/clear` the model answered did not reset anything: the
/// conversation is still there, so the process goes and the next turn starts
/// clean in a new one.
@Test func aResetTheModelAnsweredCostsTheProcess() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.laterClearAnswer = WireFixtures.rewriteTurn
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    await engine.endSession()

    #expect(host.processes.first?.isRunning == false)
    host.behaviour = .standard
    let next = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(ClaudeTestbed.text(next) == WireFixtures.rewriteAnswer)
    #expect(host.launches.count == 2)
}

/// G7: `/clear` is written after the turn, never into it. A regression hangs
/// the turn rather than failing it, hence the limit.
@Test(.timeLimit(.minutes(1))) func clearIsNeverWrittenIntoALiveTurn() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.turn = WireFixtures.interruptTurn
    behaviour.emitFirst = 5
    behaviour.interruptAnswer = Array(WireFixtures.interruptTurn.dropFirst(5))
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let stream = await engine.start(ClaudeTestbed.request())
    let consumer = Task { await ClaudeTestbed.collect(stream) }
    // Until the message is written the turn is not live in the CLI, and
    // ending it then is a different path (`aTurnNotYetWrittenEndsWithItsSession`).
    while host.last?.userTexts.contains(where: { $0.hasPrefix("Rewrite") }) != true {
        try? await Task.sleep(for: .milliseconds(5))
    }
    await engine.endSession()
    _ = await consumer.value

    let written = host.last?.written ?? []
    guard let interrupt = written.firstIndex(of: .control(subtype: "interrupt")),
          // The last `/clear`: the first is the spawn's pre-flight.
          let clear = written.lastIndex(of: .user(ClaudeRecipe.clear))
    else {
        Issue.record("expected an interrupt and a /clear, got \(written)")
        return
    }
    #expect(interrupt < clear)
}

/// A `/clear` that is never confirmed costs the process, and the respawn
/// that replaces it is the request's — its model, not the default. The
/// session is gone by the time the respawn is built, so the settings have to
/// come from the request rather than from it.
@Test func aRespawnAfterAnUnconfirmedClearKeepsTheRequestsModel() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearsAnswered = 1
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host, commandTimeout: .milliseconds(300))
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request(system: "System A", model: "opus")))
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request(system: "System B",
                                                                                      model: "opus")))

    #expect(events.last?.isDone == true)
    #expect(host.launches.count == 2)
    let models = host.launches.compactMap { spec in
        spec.arguments.firstIndex(of: "--model").map { spec.arguments[$0 + 1] }
    }
    #expect(models == ["opus", "opus"])
}

/// …and the same when the `/clear` is confirmed but the `/config` after it
/// goes unanswered: the process goes, and the change respawns there and then
/// with the request's settings — the turn is answered, not ended because the
/// process it was waiting for had gone.
@Test(.timeLimit(.minutes(1))) func aSystemPromptChangeWhoseSettingGoesUnansweredRespawns() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.laterConfigAnswer = []
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request(system: "System A", model: "opus")))
    let second = ClaudeTestbed.request(system: "System B", model: "opus")
    let events = await ClaudeTestbed.collect(await engine.start(second))

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer, "\(events)")
    #expect(events.last?.isDone == true)
    #expect(host.launches.count == 2)
    #expect(host.processes.first?.isRunning == false)
    #expect(host.last?.userTexts == [ClaudeRecipe.clear, second.user])
    let models = host.launches.compactMap { spec in
        spec.arguments.firstIndex(of: "--model").map { spec.arguments[$0 + 1] }
    }
    #expect(models == ["opus", "opus"])
    #expect(await engine.thinkingSetting == .unavailable)
}

/// G7, from the other side: a turn begun while a reset is still running waits
/// for it. The popover's dismissal ends its session in the background, so the
/// next popover's first turn can arrive while `/clear` is unanswered — and
/// written then, its `result` would be taken for the `/config` that follows
/// the `/clear`, and its text dropped as a local command's.
@Test(.timeLimit(.minutes(1))) func aTurnBegunDuringAResetWaitsForIt() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearsAnswered = 1
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    guard let process = host.last else {
        Issue.record("nothing spawned")
        return
    }

    let reset = Task { await engine.endSession() }
    // The second `/clear`: the first was the spawn's pre-flight.
    while process.userTexts.filter({ $0 == ClaudeRecipe.clear }).count < 2 {
        try await Task.sleep(for: .milliseconds(5))
    }
    let next = await engine.start(ClaudeTestbed.request())
    let consumer = Task { await ClaudeTestbed.collect(next) }
    try await Task.sleep(for: .milliseconds(100))
    // The CLI answers the `/clear` only now.
    process.emit([WireFixtures.clearResponse[0], WireFixtures.rewriteTurn[0], WireFixtures.clearResponse[1]])
    await reset.value
    let events = await consumer.value

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(events.last?.isDone == true)
    let texts = process.userTexts
    #expect(Array(texts.suffix(3).prefix(2)) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])
    #expect(texts.last?.hasPrefix("Rewrite") == true)
}

/// A turn abandoned before its message was written just ends: nothing is
/// written for it later, and no signal is sent to a process that knows
/// nothing of it.
@Test(.timeLimit(.minutes(1))) func aTurnAbandonedBeforeItWasWrittenSendsNothing() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearsAnswered = 1
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    guard let process = host.last else {
        Issue.record("nothing spawned")
        return
    }
    let reset = Task { await engine.endSession() }
    // The second `/clear`: the first was the spawn's pre-flight.
    while process.userTexts.filter({ $0 == ClaudeRecipe.clear }).count < 2 {
        try await Task.sleep(for: .milliseconds(5))
    }
    let abandoned = await engine.start(ClaudeTestbed.request(user: "Second turn.\n\n<selection>x</selection>"))
    let consumer = Task { await ClaudeTestbed.collect(abandoned) }
    try await Task.sleep(for: .milliseconds(50))
    consumer.cancel()
    _ = await consumer.value
    process.emit([WireFixtures.clearResponse[0], WireFixtures.rewriteTurn[0], WireFixtures.clearResponse[1]])
    await reset.value
    try await Task.sleep(for: .milliseconds(50))

    #expect(!process.userTexts.contains { $0.hasPrefix("Second turn.") })
    #expect(process.signals.isEmpty)
    #expect(!process.written.contains(.control(subtype: "interrupt")))
    #expect(await engine.hasTurnInFlight == false)
}

/// The turn live when the reset is asked for ends with it, even before its
/// message has been written — it belongs to the session being ended, and
/// written after the `/clear` it would run in the next one. It ends at once:
/// the reset itself waits behind the turn's spawn on the chain, and that
/// pre-flight is never answered here.
@Test(.timeLimit(.minutes(1))) func aTurnNotYetWrittenEndsWithItsSession() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearsAnswered = 0   // the pre-flight never answers, so the turn is never written
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host, commandTimeout: .seconds(30))
    let stream = await engine.start(ClaudeTestbed.request())
    let consumer = Task { await ClaudeTestbed.collect(stream) }
    #expect(await ClaudeTestbed.until { host.last?.userTexts.contains(ClaudeRecipe.clear) == true })
    let reset = Task { await engine.endSession() }
    let events = await consumer.value

    #expect(events.last?.isDone == true)
    #expect(ClaudeTestbed.text(events).isEmpty)
    #expect(await engine.hasTurnInFlight == false)
    // Abandons the pre-flight, so the chain — the turn's spawn, then the
    // reset — runs out, and what was written can be read whole.
    await engine.shutdown()
    await reset.value
    #expect(host.last?.userTexts.contains { $0.hasPrefix("Rewrite") } != true)
    #expect(host.launches.count == 1)
}

/// A follow-up belongs to the conversation it was asked in. One still waiting
/// when a reset ends that conversation is refused, never sent into the next
/// one with nothing to follow.
@Test(.timeLimit(.minutes(1))) func aFollowUpOutlivedByItsConversationIsRefused() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearsAnswered = 1
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    guard let process = host.last else {
        Issue.record("nothing spawned")
        return
    }
    let reset = Task { await engine.endSession() }
    // The second `/clear`: the first was the spawn's pre-flight.
    while process.userTexts.filter({ $0 == ClaudeRecipe.clear }).count < 2 {
        try await Task.sleep(for: .milliseconds(5))
    }
    let followUp = await engine.followUp(PromptBuilder.followUp(prompt: "Shorter."))
    let consumer = Task { await ClaudeTestbed.collect(followUp) }
    try await Task.sleep(for: .milliseconds(50))
    process.emit([WireFixtures.clearResponse[0], WireFixtures.rewriteTurn[0], WireFixtures.clearResponse[1]])
    await reset.value
    let events = await consumer.value

    #expect(events.count == 1 && events.first?.errorKind == .processDied)
    #expect(!process.userTexts.contains { $0.hasPrefix(PromptBuilder.followUpLine) })
}

/// Two dismissals in a row are one reset, not two interleaved `/clear`s.
@Test(.timeLimit(.minutes(1))) func aSecondResetJoinsTheFirst() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearsAnswered = 1
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    guard let process = host.last else {
        Issue.record("nothing spawned")
        return
    }
    let first = Task { await engine.endSession() }
    // The second `/clear`: the first was the spawn's pre-flight.
    while process.userTexts.filter({ $0 == ClaudeRecipe.clear }).count < 2 {
        try await Task.sleep(for: .milliseconds(5))
    }
    let second = Task { await engine.endSession() }
    while await engine.joinedResets == 0 {
        try await Task.sleep(for: .milliseconds(5))
    }
    process.emit([WireFixtures.clearResponse[0], WireFixtures.rewriteTurn[0], WireFixtures.clearResponse[1]])
    await first.value
    await second.value

    // The pre-flight's and one reset's — not a third.
    #expect(process.userTexts.filter { $0 == ClaudeRecipe.clear }.count == 2)
    #expect(process.isRunning)
}

/// G7 on a reset that cannot be confirmed: the `/clear` goes unanswered, so
/// the process goes — kept, the next popover's turn would run in the old
/// conversation — nothing more is written to it, and the next turn starts a
/// fresh one.
@Test(.timeLimit(.minutes(1))) func anUnconfirmedResetEndsTheProcess() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearsAnswered = 1
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host, commandTimeout: .milliseconds(300))
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    await engine.endSession()

    #expect(host.processes.first?.isRunning == false)
    #expect(host.processes.first?.userTexts.last == ClaudeRecipe.clear, "something followed the unconfirmed /clear")
    host.behaviour = .standard
    let next = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(ClaudeTestbed.text(next) == WireFixtures.rewriteAnswer)
    #expect(host.launches.count == 2)
}

/// …and so does a reset whose `/clear` the CLI refuses.
@Test func aRefusedResetEndsTheProcess() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.laterClearAnswer = [ClaudeBehaviour.refusedResult]
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    await engine.endSession()

    #expect(host.processes.first?.isRunning == false)
    #expect(host.processes.first?.userTexts.last == ClaudeRecipe.clear)
}

/// The pre-flight's `/clear` refused by the CLI itself: the reset every
/// session relies on is gone — protocol drift, and nothing of the user's is
/// sent.
@Test func aRefusedPreFlightIsProtocolDrift() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearAnswer = [WireFixtures.rewriteTurn[0], ClaudeBehaviour.refusedResult]
    let host = FakeClaudeHost(behaviour)
    let events = await ClaudeTestbed.collect(await ClaudeTestbed.engine(host).start(ClaudeTestbed.request()))

    #expect(events.count == 1 && events.first?.errorKind == .cliChanged, "\(events)")
    #expect(host.last?.userTexts == [ClaudeRecipe.clear])
}

/// Another app's hints mean another system prompt: the file is rewritten and
/// the conversation cleared — the warm process is kept.
@Test func aNewSystemPromptClearsWithoutRespawning() async throws {
    let host = FakeClaudeHost()
    let paths = ClaudeTestbed.paths()
    let engine = ClaudeTestbed.engine(host, paths: paths)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request(system: "System A")))
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request(system: "System B")))

    #expect(host.launches.count == 1)
    #expect(host.last?.userTexts.contains(ClaudeRecipe.clear) == true)
    #expect(try String(contentsOf: paths.systemPrompt, encoding: .utf8) == "System B")
}

/// Model and effort are spawn arguments: a change is a respawn, the answer
/// that cannot be wrong while `/clear`'s effect on them is unmeasured.
@Test func aNewModelRespawns() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request(model: "sonnet")))
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request(model: "opus")))

    #expect(host.launches.count == 2)
    let arguments = host.launches.last?.arguments ?? []
    if let index = arguments.firstIndex(of: "--model") { #expect(arguments[index + 1] == "opus") }
    #expect(host.processes.first?.isRunning == false)
}

@Test func aFollowUpWithNoConversationSaysSo() async {
    let host = FakeClaudeHost()
    let events = await ClaudeTestbed.collect(
        await ClaudeTestbed.engine(host).followUp(PromptBuilder.followUp(prompt: "shorter"))
    )
    #expect(events.last?.errorKind == .processDied)
    #expect(host.launches.isEmpty)
}

@Test func aFollowUpContinuesTheSameConversation() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    let events = await ClaudeTestbed.collect(await engine.followUp(PromptBuilder.followUp(prompt: "shorter")))

    #expect(events.last?.isDone == true)
    #expect(host.launches.count == 1)
    #expect(host.last?.userTexts.last?.hasPrefix(PromptBuilder.followUpLine) == true)
    // The spawn's pre-flight is the only `/clear`: nothing reset the
    // conversation between the turn and its follow-up.
    #expect(host.last?.userTexts.filter { $0 == ClaudeRecipe.clear }.count == 1)
}

// MARK: - The log of a turn's end

/// Each written turn's end is logged once, with its time from the write and
/// `first delta after N ms` — the first word's time OWNER-CHECKS item 89 reads
/// on Claude as it does on ChatGPT (`CodexEngine.logEnd`; lane B's seam
/// request). Counts only. The pre-flight's commands are not turns, and a
/// turn that streamed nothing has no first-delta time. Mutations: no
/// first-delta time; no end line.
@Test func aWrittenTurnsEndIsLoggedWithItsFirstDeltaTime() async throws {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(events.last?.isDone == true)
    #expect(await engine.loggedTurnEnds == 1, "one end line for the one turn")
    let logged = try #require(await engine.lastLoggedTurnEnd, "no end line was written")
    #expect(logged.ending == "done")
    #expect(logged.pid == "\(try #require(host.last).processIdentifier)")
    #expect(logged.timings.first?.hasSuffix("ms after it was written") == true)
    #expect(logged.timings.contains { $0.hasPrefix("first delta after ") && $0.hasSuffix(" ms") }, "\(logged)")
    await engine.shutdown()

    var silent = ClaudeBehaviour.standard
    silent.turn = WireFixtures.rewriteTurn.filter {
        !$0.contains("\"text_delta\"") && !$0.hasPrefix(#"{"type":"assistant""#)
    }
    let quiet = ClaudeTestbed.engine(FakeClaudeHost(silent))
    _ = await ClaudeTestbed.collect(await quiet.start(ClaudeTestbed.request()))
    let nothing = try #require(await quiet.lastLoggedTurnEnd, "no end line was written")
    #expect(!nothing.timings.contains { $0.hasPrefix("first delta") }, "\(nothing)")
    await quiet.shutdown()
}

/// A confirmed reset — `endSession()`'s `/clear`, answered by the CLI itself —
/// is logged once, naming its process and the time the answer took: the line
/// OWNER-CHECKS items 94, 95 and 98 read on Claude, where nothing named the
/// reset before (M5 review, finding 11). The spawn's pre-flight `/clear`
/// resets nothing the user said and is not one; an unconfirmed `/clear`
/// costs the process and logs its own error line instead. Counts only.
/// Mutations: no reset line; the line written whatever the answer.
@Test(.timeLimit(.minutes(1))) func aConfirmedResetIsLoggedNamingItsProcess() async throws {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(await engine.loggedResets == 0, "the pre-flight /clear is not a reset")
    await engine.endSession()
    #expect(await engine.loggedResets == 1, "one line for the one reset")
    let logged = try #require(await engine.lastLoggedReset, "no reset line was written")
    #expect(logged.pid == "\(try #require(host.last).processIdentifier)")
    #expect(logged.milliseconds >= 0)
    #expect(host.last?.isRunning == true, "a confirmed reset keeps the process")
    await engine.shutdown()

    var unconfirmed = ClaudeBehaviour.standard
    unconfirmed.clearsAnswered = 1
    let silentHost = FakeClaudeHost(unconfirmed)
    let silent = ClaudeTestbed.engine(silentHost, commandTimeout: .milliseconds(300))
    _ = await ClaudeTestbed.collect(await silent.start(ClaudeTestbed.request()))
    await silent.endSession()
    #expect(await silent.loggedResets == 0, "an unconfirmed /clear is not logged as a reset")
    #expect(silentHost.last?.isRunning == false, "an unconfirmed /clear costs the process")
    await silent.shutdown()
}

// MARK: - One at a time: the chain, the stop epoch, the process a turn is in

/// G7 against warm()'s own pre-flight: a turn begun while warm's `/clear` is
/// still unanswered waits behind the whole spawn. Written into it, the turn's
/// `result` was taken for the `/config` that followed, its text was dropped,
/// and thinking was recorded as costing a model turn. The fake answers in the
/// order it is written to, as the CLI does, and holds every answer until
/// released.
@Test(.timeLimit(.minutes(1))) func aTurnBegunDuringWarmsPreFlightWaitsForIt() async throws {
    let host = FakeClaudeHost()
    host.holdsAnswers = true
    let engine = ClaudeTestbed.engine(host)
    let warming = Task { await engine.warm() }
    #expect(await ClaudeTestbed.until { host.last?.userTexts == [ClaudeRecipe.clear] })
    let process = try #require(host.last)

    // The system prompt warm() spawns with, so nothing but the chain stands
    // between the turn and the pending `/clear`.
    let request = ClaudeTestbed.request(system: PromptBuilder.systemPrompt())
    let stream = await engine.start(request)
    let consumer = Task { await ClaudeTestbed.collect(stream) }
    #expect(await ClaudeTestbed.until { await engine.chainDepth == 2 })
    // Room for a regression to write the turn into the pending `/clear`;
    // nothing below depends on how long it is.
    await ClaudeTestbed.until(.milliseconds(200)) { process.userTexts.count > 1 }
    process.release()
    await warming.value
    let events = await consumer.value

    #expect(process.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user])
    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(events.last?.isDone == true)
    #expect(await engine.thinkingSetting == .applies)
    #expect(host.launches.count == 1)
}

/// Two spawns can never overlap: warm() and a turn asked for together, while
/// the first login-shell capture is still running, start one `claude`. Both
/// used to spawn; the second overwrote the first, which was orphaned — its
/// reader kept it, and the engine, alive past `shutdown()`.
@Test(.timeLimit(.minutes(1))) func aWarmAndATurnTogetherSpawnOnce() async throws {
    let shell = GatedShellHost()
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host, shell: shell)
    let warming = Task { await engine.warm() }
    #expect(await ClaudeTestbed.until { shell.launches == 1 })
    let stream = await engine.start(ClaudeTestbed.request(system: PromptBuilder.systemPrompt()))
    let consumer = Task { await ClaudeTestbed.collect(stream) }
    #expect(await ClaudeTestbed.until { await engine.chainDepth == 2 })
    // Room for a regression to ask the shell a second time.
    await ClaudeTestbed.until(.milliseconds(200)) { shell.launches > 1 }
    shell.open()
    await warming.value
    let events = await consumer.value

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(host.launches.count == 1)
    await engine.shutdown()
    #expect(host.processes.allSatisfy { !$0.isRunning }, "a claude outlived shutdown()")
}

/// `shutdown()` — sleep, quit, idle — while the pre-flight waits for the
/// thinking setting, which would have been answered locally, late. The wait
/// is abandoned, not read as an unanswered setting: thinking is left untried,
/// nothing is respawned after `shutdown()` has returned (on the sleep path
/// that process outlived the sleep and wake skipped its pre-flight), and the
/// next warm() spawns fresh.
@Test(.timeLimit(.minutes(1))) func shuttingDownDuringThePreFlightSpawnsNothingAfter() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.holdsFromConfig = true
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host, settingTimeout: .seconds(30))
    let warming = Task { await engine.warm() }
    #expect(await ClaudeTestbed.until { host.last?.userTexts.contains(ClaudeRecipe.thinkingOff) == true })

    await engine.shutdown()
    #expect(host.processes.allSatisfy { !$0.isRunning }, "a claude was running when shutdown() returned")
    await warming.value
    #expect(host.launches.count == 1, "a claude was spawned after shutdown() returned")
    #expect(host.processes.allSatisfy { !$0.isRunning })
    #expect(await engine.thinkingSetting == .untried)

    host.behaviour = .standard
    await engine.warm()
    #expect(host.launches.count == 2)
    #expect(host.last?.isRunning == true)
    #expect(await engine.thinkingSetting == .applies)
    await engine.shutdown()
}

/// …and an op asked for before `shutdown()`, still queued when it returns,
/// launches nothing when its turn comes.
@Test(.timeLimit(.minutes(1))) func aSpawnQueuedBeforeAShutdownLaunchesNothing() async throws {
    let host = FakeClaudeHost()
    host.holdsAnswers = true
    let engine = ClaudeTestbed.engine(host)
    let first = Task { await engine.warm() }
    #expect(await ClaudeTestbed.until { host.last?.userTexts == [ClaudeRecipe.clear] })
    // A second warm, with nothing running by the time it runs: it would spawn.
    let second = Task { await engine.warm() }
    #expect(await ClaudeTestbed.until { await engine.chainDepth == 2 })

    await engine.shutdown()
    await first.value
    await second.value

    #expect(host.launches.count == 1, "an op queued before shutdown() spawned after it")
    #expect(host.processes.allSatisfy { !$0.isRunning })
}

/// …nor does a spawn that `shutdown()` caught while it waited for the login
/// shell: it checks again before launching.
@Test(.timeLimit(.minutes(1))) func aSpawnWaitingForTheShellLaunchesNothingAfterAShutdown() async {
    let shell = GatedShellHost()
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host, shell: shell)
    let warming = Task { await engine.warm() }
    #expect(await ClaudeTestbed.until { shell.launches == 1 })

    await engine.shutdown()
    shell.open()
    await warming.value

    #expect(host.launches.isEmpty, "a claude was spawned after shutdown() returned")
}

/// `endSession()` while warm's thinking setting waits: the reset waits behind
/// the spawn rather than writing its `/clear` into the pending `/config` — or,
/// finding the command slot taken, ending a healthy process that was still
/// starting, and turning thinking off for the app run.
@Test(.timeLimit(.minutes(1))) func endingASessionDuringThePreFlightWaitsForIt() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.holdsFromConfig = true
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host, settingTimeout: .seconds(30))
    let warming = Task { await engine.warm() }
    #expect(await ClaudeTestbed.until { host.last?.userTexts.contains(ClaudeRecipe.thinkingOff) == true })
    let process = try #require(host.last)

    let reset = Task { await engine.endSession() }
    #expect(await ClaudeTestbed.until { await engine.chainDepth == 2 })
    // Room for a regression to run the reset now.
    await ClaudeTestbed.until(.milliseconds(200)) { !process.isRunning || process.userTexts.count > 2 }
    process.release()   // the setting is answered, locally, late
    await warming.value
    await reset.value

    #expect(host.launches.count == 1)
    #expect(process.isRunning)
    #expect(await engine.thinkingSetting == .applies)
    #expect(process.userTexts
        == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])

    await engine.shutdown()
    #expect(!process.isRunning)
    host.behaviour = .standard
    await engine.warm()
    #expect(host.launches.count == 2)
    await engine.shutdown()
}

/// A turn abandoned during its own spawn — Esc while a cold start's `/clear`
/// is unanswered — is never written: it would spend a turn nobody waits for,
/// and its answer could stream into the next one. No signal reaches a process
/// that knows nothing of it.
@Test(.timeLimit(.minutes(1))) func aTurnAbandonedDuringItsSpawnWritesNothing() async throws {
    let host = FakeClaudeHost()
    host.holdsAnswers = true
    let engine = ClaudeTestbed.engine(host)
    let abandoned = await engine.start(ClaudeTestbed.request(user: "First request.\n\n<selection>x</selection>"))
    let consumer = Task { await ClaudeTestbed.collect(abandoned) }
    #expect(await ClaudeTestbed.until { host.last?.userTexts == [ClaudeRecipe.clear] })
    let process = try #require(host.last)
    consumer.cancel()
    let events = await consumer.value
    #expect(await ClaudeTestbed.until { await engine.hasTurnInFlight == false })
    process.release()

    // Queued behind the abandoned turn's op, so by its end that op is done.
    let second = ClaudeTestbed.request(user: "Second request.\n\n<selection>y</selection>")
    let next = await ClaudeTestbed.collect(await engine.start(second))

    #expect(ClaudeTestbed.text(events).isEmpty)
    #expect(ClaudeTestbed.text(next) == WireFixtures.rewriteAnswer)
    #expect(process.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, second.user])
    #expect(process.signals.isEmpty)
    #expect(!process.written.contains(.control(subtype: "interrupt")))
}

/// G7 on the Esc path: the consumer walks away mid-stream, the interrupt gets
/// no receipt, and `endSession()` follows. The reset's own wait for the turn
/// times out while the interrupt is between SIGINT and the end it brings; the
/// reset joins that interrupt rather than writing `/clear` beside it — so
/// `/clear` follows the turn's end, and the process is kept. The test fires
/// each wait's timer itself: on real timers it passed only while it noticed
/// the interrupt within one timeout, and the order of the two timeouts was
/// the scheduler's. (That a timeout releases only its own wait is
/// `aWaitThatTimesOutReleasesOnlyItself`'s.)
@Test(.timeLimit(.minutes(1))) func aResetOnTheEscPathFollowsTheWholeInterrupt() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.turn = WireFixtures.interruptTurn
    behaviour.emitFirst = 5
    // No receipt; SIGINT brings the turn's end — the receipt left out.
    behaviour.sigintAnswer = Array(WireFixtures.interruptTurn.dropFirst(6))
    behaviour.holdsSigintAnswer = true
    let host = FakeClaudeHost(behaviour)
    let timers = ManualTimers()
    let engine = ClaudeTestbed.engine(host, turnWaitTimers: timers)
    let stream = await engine.start(ClaudeTestbed.request())
    let firstDelta = AsyncStream<Void>.makeStream()
    let consumer = Task {
        for try await event in stream { if case .textDelta = event { firstDelta.continuation.yield() } }
    }
    for await _ in firstDelta.stream { break }
    let process = try #require(host.last)

    consumer.cancel()   // Esc: the interrupt begins
    _ = await consumer.result
    // Timer 0: the interrupt's wait for its receipt.
    #expect(await ClaudeTestbed.until { timers.started == 1 })
    #expect(process.written.contains(.control(subtype: "interrupt")))
    let reset = Task { await engine.endSession() }
    // Timer 1: the reset's wait for the turn's natural end.
    #expect(await ClaudeTestbed.until { timers.started == 2 })
    timers.fire(0)   // no receipt: SIGINT goes, and the interrupt waits again — timer 2
    #expect(await ClaudeTestbed.until { timers.started == 3 })
    #expect(process.signals == [.interrupt])
    timers.fire(1)   // the reset's own wait times out, mid-ladder; timer 2 never fires
    #expect(await ClaudeTestbed.until { await engine.joinedInterrupts == 1 })
    let beforeTheEnd = process.log.count
    process.release()   // the end SIGINT brought
    await reset.value
    timers.fireAll()

    let log = process.log
    guard let clear = log.lastIndex(of: .line(.user(ClaudeRecipe.clear))) else {
        Issue.record("expected a /clear, got \(log)")
        return
    }
    #expect(clear >= beforeTheEnd, "/clear was written before the interrupted turn had ended: \(log)")
    #expect(process.isRunning, "the interrupt cost the process")
    #expect(Array(process.userTexts.suffix(2)) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])
    #expect(await engine.hasTurnInFlight == false)
}

/// Each wait on a turn's end has its own timer, and a timeout resumes only
/// its own wait. One release for every waiter on the turn let the
/// interrupt's receipt timeout end a reset's wait early, and a reset's
/// timeout cut the interrupt's SIGINT wait short — escalating, and costing
/// the process, for a turn about to end as asked.
@Test(.timeLimit(.minutes(1))) func aWaitThatTimesOutReleasesOnlyItself() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.emitFirst = 6   // streaming, until the test ends it
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let stream = await engine.start(ClaudeTestbed.request())
    let consumer = Task { await ClaudeTestbed.collect(stream) }
    #expect(await ClaudeTestbed.until { host.last?.userTexts.count == 3 })
    let id = try #require(await engine.liveTurnID)

    let long = Task { await engine.waitForTurnToEnd(id, within: .seconds(30)) }
    #expect(await ClaudeTestbed.until { await engine.turnWaiterCount == 1 })
    await engine.waitForTurnToEnd(id, within: .milliseconds(10))
    #expect(await engine.turnWaiterCount == 1, "a wait that timed out released another")

    host.last?.emit(Array(WireFixtures.rewriteTurn.dropFirst(6)))   // the turn ends
    await long.value
    #expect(await engine.turnWaiterCount == 0)
    #expect(ClaudeTestbed.text(await consumer.value) == WireFixtures.rewriteAnswer)
}

/// A turn ends with the process it was written to. A SIGINT that ends the
/// whole process, not just the turn (unmeasured, ENGINES §3.7), still ends an
/// interrupted turn as asked — `.done`, not a failure.
@Test(.timeLimit(.minutes(1))) func anInterruptedTurnWhoseProcessDiesEndsDone() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.emitFirst = 6   // streaming; no receipt for the control request
    behaviour.exitsOnSigint = true
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let stream = await engine.start(ClaudeTestbed.request())
    let consumer = Task { await ClaudeTestbed.collect(stream) }
    #expect(await ClaudeTestbed.until { host.last?.userTexts.count == 3 })
    await engine.interrupt()
    let events = await consumer.value

    #expect(events.last?.isDone == true, "\(events)")
    #expect(host.last?.isRunning == false)
    #expect(await engine.hasTurnInFlight == false)
}

/// `shutdown()` returns once every process is gone — including one another
/// path began to end: here a refusal's, whose process is deaf to stdin
/// closing and goes only at SIGTERM.
@Test(.timeLimit(.minutes(1))) func shutdownWaitsForAProcessARefusalIsEnding() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.turn = [ClaudeBehaviour.initWithATool] + WireFixtures.rewriteTurn.dropFirst()
    behaviour.ignoresInputClosing = true
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(events.last?.errorKind == .invariantFailed)

    await engine.shutdown()
    #expect(host.processes.allSatisfy { !$0.isRunning }, "shutdown() returned with a refused claude still running")
    #expect(host.processes.first?.signals == [.terminate])
}

/// `shutdown()` mid-turn — sleep with an answer streaming — ends the turn's
/// stream before it returns, and the process with it.
@Test(.timeLimit(.minutes(1))) func shuttingDownMidTurnEndsTheStreamWithTheProcess() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.emitFirst = 6   // streaming, and deaf to every interrupt
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let stream = await engine.start(ClaudeTestbed.request())
    let consumer = Task { await ClaudeTestbed.collect(stream) }
    #expect(await ClaudeTestbed.until { host.last?.userTexts.count == 3 })
    await engine.shutdown()

    #expect(await engine.hasTurnInFlight == false)
    #expect(host.last?.isRunning == false)
    let events = await consumer.value
    #expect(events.last?.isDone == true, "\(events)")
}

/// A follow-up belongs to the conversation its first turn was written in.
/// After sleep and wake that conversation is gone — `shutdown()`, then
/// warm()'s fresh process — so the follow-up is refused, never sent with no
/// selection in front of it.
@Test(.timeLimit(.minutes(1))) func aFollowUpAfterASleepAndWakeIsRefused() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    await engine.shutdown()   // willSleep
    await engine.warm()       // didWake
    let events = await ClaudeTestbed.collect(await engine.followUp(PromptBuilder.followUp(prompt: "Shorter.")))

    #expect(events.count == 1 && events.first?.errorKind == .processDied, "\(events)")
    #expect(host.launches.count == 2)
    #expect(host.last?.userTexts == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])
}

/// …and after a reset that has finished, on the same process.
@Test func aFollowUpAfterAResetIsRefused() async {
    let host = FakeClaudeHost()
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    await engine.endSession()
    let events = await ClaudeTestbed.collect(await engine.followUp(PromptBuilder.followUp(prompt: "Shorter.")))

    #expect(events.count == 1 && events.first?.errorKind == .processDied, "\(events)")
    #expect(host.launches.count == 1)
    #expect(host.last?.userTexts.contains { $0.hasPrefix(PromptBuilder.followUpLine) } == false)
}

// MARK: - G10: errors

/// The reset time comes from `rate_limit_event`, never from `api_retry`
/// (ENGINES §3.11), and the kind from `api_retry`.
@Test func aRateLimitedTurnCarriesTheResetTime() async {
    let resetsAt = 1_789_862_400
    var behaviour = ClaudeBehaviour.standard
    behaviour.turn = [
        WireFixtures.rewriteTurn[0],
        #"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":\#(resetsAt),"rateLimitType":"five_hour"}}"#,
        #"{"type":"system","subtype":"api_retry","attempt":1,"max_retries":1,"retry_delay_ms":0,"error_status":429,"error":"rate_limit"}"#,
        #"{"type":"result","subtype":"error_during_execution","is_error":true,"result":"Claude usage limit reached."}"#,
    ]
    let host = FakeClaudeHost(behaviour)
    let events = await ClaudeTestbed.collect(await ClaudeTestbed.engine(host).start(ClaudeTestbed.request()))

    guard case let .error(error) = events.last else {
        Issue.record("expected an error, got \(events)")
        return
    }
    #expect(error.kind == .rateLimit)
    #expect(error.resetAt == Date(timeIntervalSince1970: TimeInterval(resetsAt)))
}

@Test func errorKindsFollowTheRetryReason() {
    let failed = ResultEvent(subtype: "error_during_execution", isError: true, text: "x", usage: nil,
                             localCommand: nil, numTurns: nil, durationAPIMilliseconds: nil,
                             durationMilliseconds: nil, terminalReason: nil)
    func retry(_ reason: APIRetryEvent.Reason) -> APIRetryEvent {
        APIRetryEvent(attempt: 1, maxRetries: 1, retryDelayMilliseconds: 0, errorStatus: nil, error: reason)
    }
    #expect(ClaudeCodeEngine.error(for: failed, retry: retry(.overloaded), rateLimit: nil).kind == .overloaded)
    #expect(ClaudeCodeEngine.error(for: failed, retry: retry(.authenticationFailed), rateLimit: nil).kind
        == .authFailed)
    #expect(ClaudeCodeEngine.error(for: failed, retry: retry(.billingError), rateLimit: nil).kind == .billing)
    // No retry and no recognisable text: the engine stopped, one sentence, Try again.
    #expect(ClaudeCodeEngine.error(for: failed, retry: nil, rateLimit: nil).kind == .processDied)
}

/// A local command answered with a model turn — the unmeasured case of
/// ENGINES §4a L3 — must never put that text in front of the user.
@Test func textAnsweringALocalCommandNeverReachesTheUser() async {
    var behaviour = ClaudeBehaviour.standard
    let lines = WireFixtures.rewriteTurn
    behaviour.configAnswer = [lines[0], lines[4], lines[5], lines[lines.count - 1]]   // init, two deltas, a result
    behaviour.turn = WireFixtures.rewriteTurn
    let host = FakeClaudeHost(behaviour)
    let events = await ClaudeTestbed.collect(await ClaudeTestbed.engine(host).start(ClaudeTestbed.request()))

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
}

// MARK: - status (G3)

@Test func statusReadsOnlyTheCLIsOwnAnswer() async {
    let host = FakeClaudeHost()
    let paths = ClaudeTestbed.paths()
    #expect(await ClaudeTestbed.engine(host, paths: paths).status()
        == .ready(Account(email: "owner@example.com", plan: "max")))
    let spec = host.launches.first
    #expect(spec?.arguments == ["auth", "status"])
    // The engine's own environment and folder (ENGINES §3.2), so it reports
    // on the sign-in the engine will use: never an API key, never a project.
    let environment = spec?.environment ?? [:]
    #expect(environment["ANTHROPIC_API_KEY"] == nil)
    #expect(environment["ANTHROPIC_AUTH_TOKEN"] == nil)
    #expect(environment["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] == "1")
    #expect(environment["CLAUDE_CONFIG_DIR"] == "/Users/tester/.claude-work")
    #expect(spec?.workingDirectory == paths.workingDirectory)

    host.authStatusOutput = #"{"loggedIn":false}"#
    #expect(await ClaudeTestbed.engine(host).status() == .notSignedIn)
}

@Test func statusWithNoBinaryIsNotInstalled() async {
    let engine = ClaudeCodeEngine(
        host: FakeClaudeHost(),
        locator: CLILocator(fileProbe: CLILocator.FileProbe { _ in false },
                            loginShell: { _ in nil }),
        shell: LoginShell(host: FakeShellHost()),
        configuration: .init(paths: ClaudeTestbed.paths())
    )
    #expect(await engine.status() == .notInstalled)
}

// MARK: - The login shell

@Test func theShellsEnvironmentIsReadAfterItsMarker() {
    let output = Data("Welcome back!\nLast login: today\u{0}\(LoginShell.marker)\u{0}A=1\u{0}B=x=y\u{0}C=line1\nline2\u{0}".utf8)
    let parsed = LoginShell.parse(output)
    #expect(parsed == ["A": "1", "B": "x=y", "C": "line1\nline2"])
    #expect(LoginShell.parse(Data("no marker here".utf8)) == nil)
}

/// The shell starts from a handful of variables, not Glint's whole
/// environment: whatever launched Glint must not leak into the CLI.
@Test func theShellStartsFromAMinimalEnvironment() async {
    let shell = LoginShell(host: FakeShellHost(),
                           base: ["HOME": "/Users/tester", "SECRET_FROM_A_DEV_TERMINAL": "x", "LANG": "sv_SE.UTF-8"])
    let start = await shell.startingEnvironment
    #expect(start["SECRET_FROM_A_DEV_TERMINAL"] == nil)
    #expect(start["HOME"] == "/Users/tester")
    #expect(start["LANG"] == "sv_SE.UTF-8")
}
