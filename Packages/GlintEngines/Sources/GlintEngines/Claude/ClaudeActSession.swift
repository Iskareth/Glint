//  ClaudeActSession.swift — act mode on the official `claude` CLI (M8).
//
//  One process per act, spawned at invocation and never kept warm (T25), run
//  in the order of M8's design §0 step 3: spawn → `/clear` → `init` → the act
//  invariant → the act message → `can_use_tool` → the gate → Ready → the
//  commit → `allow` with the card's object → the vendor's `tool_result` → the
//  process ends. Discovery (free, `/clear` only) and learn-the-fields (one
//  small turn under `dontAsk`) are the same machinery with another purpose.
//
//  EVERY DECISION IS MADE IN ONE PLACE, IN ORDER. The process's lines, the
//  commit, a cancel and the timers all arrive as inputs in one inbox, and one
//  flow consumes them one at a time (`nextInput`). A commit is therefore
//  judged against the state the flow is in when it reads the commit, never a
//  state read before an `await` and stale after it (CLAUDE.md pattern 5): a
//  commit is never written into a request the flow has seen withdrawn, and
//  two requests arriving together are both seen before either is allowed.
//  What the flow cannot see is a line still on the pipe: a withdrawal the CLI
//  sent before the commit was read is read after the allow, and then nothing
//  that follows is "Sent" — the act may have happened
//  (`ActViolation.withdrawnAfterAllow`).
//
//  The rules themselves are values (`ActRecipe`, `ActInvariant`, `ActRules`,
//  `ActMessage`); this file only runs them.
//
//  FITTED TO THE LEAD'S F7 AND L4 (2026-10-26, ENGINES §4e): the vendor
//  patterns and the slower wildcard (its longer polls), `can_use_tool`'s
//  measured shape under Glint's ask rule (auto's verdict, with the managed
//  policy asked at every Ready), `updatedInput` replacing the input, one model
//  turn (`--max-turns 1`), the act's own project folder removed after every
//  run, and `dontAsk`'s own denial as learn's only "did not run".
//
//  AN ACT CONVERSATION (the owner's block of 2026-11-12) is a flow of its own
//  on the same machinery (`runConversation`, ClaudeActSession+Conversation
//  .swift): one process that lives through follow-ups, many calls, reads that
//  run unasked, holds that are changed or declined and the conversation goes
//  on. Every flow here answers every input it reads — a commit, a follow-up or
//  a decision it has no use for is answered at once (`answerStale`), never
//  left waiting.

import Foundation
import GlintCore
import os

public actor ClaudeActSession: ActSession {
    public nonisolated let isSimulated = false

    public struct Configuration: Sendable {
        /// The act model (§6 defaults: haiku-class, low effort).
        public var model: String
        /// How long a later `/clear` may take to answer — 27 ms on every
        /// warm probe. The first, on a fresh process, waits for the CLI's
        /// start-up and its blocking MCP connect (up to 7.45 s in F7x), so it
        /// has `ActRecipe.firstAnswerBudget` instead (the review's
        /// PROCESS-3), never less than this.
        public var commandTimeout: Duration
        /// What the first answer's budget allows for start-up beside the
        /// CLI's own connect deadline (`ActRecipe.firstAnswerMargin`).
        public var firstAnswerMargin: Duration
        /// When, from the spawn, `/clear` is sent again for a connector still
        /// absent or connecting (P4), on a known vendor's pattern…
        public var connectorPolls: [Duration]
        /// …and on the wildcard: discovery, and any other connector's act or
        /// learn (`ActRecipe.wildcardPolls`, F7x).
        public var wildcardPolls: [Duration]
        public var beforeCommit: Duration
        public var afterAllow: Duration
        public var afterWithdrawal: Duration
        /// How long learn-the-fields waits for the example call.
        public var learnTimeout: Duration
        /// A conversation's turn that has written nothing for this long, with
        /// nothing of Glint's pending, has stalled (`ActRules.turnSilence`).
        public var turnSilence: Duration
        /// An idle conversation closes after this long
        /// (`ActRules.conversationIdle`, T25).
        public var conversationIdle: Duration
        /// SIGTERM, then this long, then SIGKILL.
        public var quitGrace: Duration
        /// Where the per-process folders go: `NSTemporaryDirectory()` unless
        /// a test says otherwise.
        public var temporaryDirectory: URL
        /// The built-in plugins learned per CLI version, which every spawn's
        /// `enabledPlugins` turns off beside the measured three (ENGINES §4f).
        /// The App shares one with the read-only engine.
        public var builtInPlugins: any BuiltInPluginStore
        /// What act mode learned per Claude Code version (CA-8, CA-2) and the
        /// version an act last completed on (R8): act mode's own, never read
        /// mode's (`ClaudeActLearnStore`).
        public var actLearned: any ClaudeActLearnStore
        /// Where acting with Claude's breaker is kept (`ActBreaker` [Core],
        /// the resilience design's §5.5): the App passes
        /// `UserDefaultsActBreakerStore`, which its `EnginePauses` reads too;
        /// the default forgets with the process.
        public var actBreakers: any ActBreakerStore
        /// This build's breaker generation for Claude
        /// (`ActBreaker.generation(.claude)`); a test raises it.
        public var breakerGeneration: Int
        /// This Glint's build, kept in a trip for the owner.
        public var glintBuild: String
        /// The wall clock a trip is dated by; a test sets it. Built here,
        /// never a default argument.
        var date: @Sendable () -> Date
        /// How the timers wait. Built here, never a default argument
        /// (`TaskSleep.swift`).
        var sleep: @Sendable (Duration) async -> Void
        /// Whether Claude Code's managed policy is on this Mac, by `stat`
        /// alone (S19) — asked at every Ready, for its auto verdict. Built
        /// here, never a default argument; a test says what it is.
        var managedPolicyPresent: @Sendable () -> Bool

        public init(
            model: String = ActRecipe.model,
            commandTimeout: Duration = .seconds(10),
            firstAnswerMargin: Duration = ActRecipe.firstAnswerMargin,
            connectorPolls: [Duration] = ActRecipe.vendorPolls,
            wildcardPolls: [Duration] = ActRecipe.wildcardPolls,
            beforeCommit: Duration = ActRules.beforeCommit,
            afterAllow: Duration = ActRules.afterAllow,
            afterWithdrawal: Duration = ActRules.afterWithdrawal,
            learnTimeout: Duration = .seconds(120),
            turnSilence: Duration = ActRules.turnSilence,
            conversationIdle: Duration = ActRules.conversationIdle,
            quitGrace: Duration = .seconds(1),
            temporaryDirectory: URL? = nil,
            builtInPlugins: any BuiltInPluginStore = InMemoryBuiltInPluginStore(),
            actLearned: any ClaudeActLearnStore = InMemoryClaudeActLearnStore(),
            actBreakers: any ActBreakerStore = InMemoryActBreakerStore()
        ) {
            self.model = model
            self.commandTimeout = commandTimeout
            self.firstAnswerMargin = firstAnswerMargin
            self.connectorPolls = connectorPolls
            self.wildcardPolls = wildcardPolls
            self.beforeCommit = beforeCommit
            self.afterAllow = afterAllow
            self.afterWithdrawal = afterWithdrawal
            self.learnTimeout = learnTimeout
            self.turnSilence = turnSilence
            self.conversationIdle = conversationIdle
            self.quitGrace = quitGrace
            self.temporaryDirectory = temporaryDirectory ?? FileManager.default.temporaryDirectory
            self.builtInPlugins = builtInPlugins
            self.actLearned = actLearned
            self.actBreakers = actBreakers
            breakerGeneration = ActBreaker.generation(.claude)
            glintBuild = GlintBuild.current
            date = { Date() }
            sleep = { await TaskSleep.sleep(for: $0) }
            managedPolicyPresent = { ActRules.managedPolicyOnThisMac() }
        }
    }

    private let host: any ProcessHost
    private let locator: CLILocator
    private let shell: LoginShell
    let configuration: Configuration

    /// The production session: Foundation's `Process`, the user's login
    /// shell, and the ordered binary search of ENGINES §3.1.
    public init(configuration: Configuration = Configuration()) {
        let host = FoundationProcessHost()
        let shell = LoginShell(host: host)
        let probe = CLILocator.FileProbe.real
        self.init(host: host,
                  locator: CLILocator(loginShell: { name in
                      try await shell.lookup(name, isExecutable: probe.isExecutableFile)
                  }),
                  shell: shell, configuration: configuration)
    }

    public init(host: any ProcessHost, locator: CLILocator, shell: LoginShell, configuration: Configuration) {
        self.host = host
        self.locator = locator
        self.shell = shell
        self.configuration = configuration
    }

    // MARK: - State

    /// The operation in progress — one at a time: an act, a conversation, a
    /// discovery or a learn.
    var current: Task<Void, Never>?
    private var operationCounter = 0
    /// Bumped by `shutdown()`: a spawn asked for before it never launches.
    var stopEpoch = 0
    /// Every process's own number — the commit token's epoch.
    private var processCounter = 0
    private var live: ActProcess?
    private var timerCounter = 0

    /// What the flow reads, in order.
    enum Input {
        case line(StreamJSONMessage, generation: Int)
        case exited(generation: Int)
        case commit(ActRules.CommitToken, JSONValue, CheckedContinuation<ActCommitAnswer, Never>)
        /// A conversation's follow-up.
        case send(FollowUp, CheckedContinuation<ActSendAnswer, Never>)
        /// A conversation's decision on a held call.
        case decide(ActDecision, CheckedContinuation<ActDecisionAnswer, Never>)
        case cancel
        case timer(Int)
    }

    private var inbox: [Input] = []
    private var waiter: CheckedContinuation<Input, Never>?

    /// The version the last act process's `init` named: what a trip is kept
    /// with, and what "Tell Glint's maker" names (`lastCLIVersion`).
    private(set) var lastInitVersion: String?

    /// Acting with Claude's breaker (`ActBreakerGuard`).
    var breaker: ActBreakerGuard {
        ActBreakerGuard(engine: .claude, store: configuration.actBreakers, generation: configuration.breakerGeneration,
                        glintBuild: configuration.glintBuild, date: configuration.date)
    }

    /// What the tests read rather than the log.
    private(set) var launchedCount = 0
    private(set) var lastSpec: SpawnSpec?

    /// The Claude Code version the operation's first `init` named: what its
    /// stops are worded by (`ActStopWords`, R8) and what it records under.
    private(set) var operationVersion: String?
    /// What the last operation's start-up met and went on with (CA-1, CA-4,
    /// CA-6, CA-8, CA-9, CA-15) — for the log and the Claude Code watch's
    /// amber, never a reason to refuse.
    public internal(set) var lastAdaptation = ActAdaptation()

    /// A new operation's own: no version yet, nothing adapted to.
    private func beginOperation() {
        operationVersion = nil
        lastAdaptation = ActAdaptation()
    }

    /// `refusal`, in the words its version calls for (R8, `ActStopWords`).
    func worded(_ refusal: ActRefusal) -> ActRefusal {
        ActStopWords.worded(refusal, version: operationVersion,
                            lastCompleted: configuration.actLearned.lastCompleted())
    }

    /// An act completed on this operation's version: its stops keep their
    /// own words (R8).
    func completed() {
        if let operationVersion { configuration.actLearned.recordCompleted(cliVersion: operationVersion) }
    }

    // MARK: - ActSession

    public func discover() async -> ActDiscoveryOutcome {
        guard current == nil else { return .refused(.busy) }
        beginOperation()
        let epoch = stopEpoch
        let flow = Task { await self.runDiscovery(epoch: epoch) }
        current = Task { _ = await flow.value }
        let outcome = await flow.value
        return outcome
    }

    public func learnFields(_ target: ActTarget) async -> ActLearnOutcome {
        guard current == nil else { return .refused(.busy) }
        beginOperation()
        // Learn runs one model turn with the connector's tools: acting.
        if let refusal = breaker.refusal() { return .refused(refusal) }
        let epoch = stopEpoch
        let flow = Task { await self.runLearn(target, epoch: epoch) }
        current = Task { _ = await flow.value }
        return await flow.value
    }

    public func start(_ request: ActRequest) -> AsyncStream<ActEvent> {
        let (stream, events) = AsyncStream<ActEvent>.makeStream()
        guard current == nil else {
            events.yield(.refused(.busy))
            events.finish()
            return stream
        }
        beginOperation()
        // Acting with Claude is off while its breaker holds: nothing spawns.
        if let refusal = breaker.refusal() {
            conclude(events, .refused(refusal), spilled: false)
            return stream
        }
        let epoch = stopEpoch
        // Marked live synchronously, before returning, so a second `start`
        // made without awaiting is refused `.busy`.
        current = Task { await self.runAct(request, events: events, epoch: epoch) }
        return stream
    }

    // MARK: - The act conversation (the owner's block of 2026-11-12)

    /// Spawns the conversation's process at once and runs it to its end
    /// (`runConversation`). Marked live synchronously, before returning, so a
    /// second call made without awaiting is refused `.busy`.
    public func startConversation(_ request: ActConversationRequest) -> AsyncStream<ActConversationEvent> {
        let (stream, events) = AsyncStream<ActConversationEvent>.makeStream()
        guard current == nil else {
            events.yield(.ended(.refused(.busy)))
            events.finish()
            return stream
        }
        beginOperation()
        if let refusal = breaker.refusal() {
            concludeConversation(events, .refused(refusal), spilled: false)
            return stream
        }
        let epoch = stopEpoch
        current = Task { await self.runConversation(request, events: events, epoch: epoch) }
        return stream
    }

    /// A follow-up: written only while the conversation is idle. With no
    /// operation, or another kind, it finds the conversation ended.
    public func send(_ followUp: FollowUp) async -> ActSendAnswer {
        guard current != nil else { return .ended }
        return await withCheckedContinuation { continuation in
            post(.send(followUp, continuation))
        }
    }

    /// The user's answer to a held call, judged by the flow when it reads it.
    public func decide(_ decision: ActDecision) async -> ActDecisionAnswer {
        guard current != nil else { return .notReady }
        return await withCheckedContinuation { continuation in
            post(.decide(decision, continuation))
        }
    }

    public func commit(_ token: ActRules.CommitToken, values: JSONValue) async -> ActCommitAnswer {
        guard current != nil else { return .notReady }
        return await withCheckedContinuation { continuation in
            post(.commit(token, values, continuation))
        }
    }

    public func cancel() async {
        guard current != nil else { return }
        post(.cancel)
    }

    public func shutdown() async {
        stopEpoch += 1
        guard let current else { return }
        post(.cancel)
        await current.value
    }

    /// At launch (M8 review PROCESS-6, CROSSCUT-6): a run Glint could not
    /// end — a crash, a force quit, a power cut — leaves its slot's folders,
    /// and with them perhaps a spilled reply in its project folder and its
    /// log folder in the CLI's cache. Nothing left, by `lstat` alone, asks
    /// nothing more — no login shell; otherwise, under the one-operation
    /// lock, `ActRecipe.sweep` removes what is in every slot no one holds.
    /// The version "Tell Glint's maker" names for a stop that is not a trip:
    /// this operation's own `init`'s, which a stop at `/clear` (CA-2) names
    /// before any `init` passed, else the last process's that did.
    public func lastCLIVersion() async -> String? { operationVersion ?? lastInitVersion }

    public func sweepLeftovers() async -> ActLeftovers {
        guard current == nil, ActRecipe.hasLeftovers(temporary: configuration.temporaryDirectory) else { return .none }
        let flow = Task { await self.runSweep() }
        current = Task { _ = await flow.value }
        return await flow.value
    }

    private func runSweep() async -> ActLeftovers {
        defer { finishOperation() }
        let captured = await shell.environment()
        let found = ActRecipe.sweep(temporary: configuration.temporaryDirectory,
                                    configDirectory: ActRecipe.configDirectory(captured: captured),
                                    cacheDirectory: ActRecipe.cacheDirectory(captured: captured))
        switch found {
        case .none: break
        case .removed: EngineLog.act.notice("removed what an earlier act left; nothing was opened")
        case .kept: EngineLog.act.error("an earlier act left something Glint would not remove")
        }
        return found
    }

    /// Whether an operation is running; the tests read it.
    public var isBusy: Bool { current != nil }

    // MARK: - The inbox

    func post(_ input: Input) {
        if let waiter {
            self.waiter = nil
            waiter.resume(returning: input)
        } else {
            inbox.append(input)
        }
    }

    func nextInput() async -> Input {
        if !inbox.isEmpty { return inbox.removeFirst() }
        return await withCheckedContinuation { waiter = $0 }
    }

    /// Answers an input that waits for an answer and that the flow reading it
    /// has no use for, so **no caller is ever left waiting**: a commit is not
    /// ready, a decision finds nothing held, a follow-up finds the
    /// conversation ended — or, while a conversation is still connecting,
    /// busy. Anything else needs no answer.
    func answerStale(_ input: Input, sendAnswer: ActSendAnswer = .ended) {
        switch input {
        case let .commit(_, _, continuation): continuation.resume(returning: .notReady)
        case let .send(_, continuation): continuation.resume(returning: sendAnswer)
        case let .decide(_, continuation): continuation.resume(returning: .notReady)
        case .line, .exited, .cancel, .timer: break
        }
    }

    /// The end of an operation: what is left unread is dropped — every input
    /// waiting for an answer is answered (`answerStale`), never left waiting —
    /// and the next operation may start.
    func finishOperation() {
        let unread = inbox
        inbox = []
        for input in unread { answerStale(input) }
        current = nil
    }

    /// A timer whose firing arrives as an input with its own id, so a stale
    /// one is told apart.
    func arm(_ duration: Duration) -> Int {
        timerCounter += 1
        let id = timerCounter
        let sleep = configuration.sleep
        Task { [weak self] in
            await sleep(duration)
            await self?.post(.timer(id))
        }
        return id
    }

    // MARK: - The process

    /// One act-recipe process and what reads it.
    final class ActProcess {
        let generation: Int
        let running: any RunningProcess
        /// Its slot of the pool, held until its folders are gone
        /// (`afterRun`).
        let lease: ActRecipe.SlotLease
        var paths: ActRecipe.Paths { lease.paths }
        /// The CLI's configuration folder — the user's own (`nil`: one Glint
        /// cannot be sure of).
        let configDirectory: URL?
        /// The CLI's cache folder, where it keeps the act's log folder.
        let cacheDirectory: URL
        /// How long its first `/clear` may take (`ActRecipe
        /// .firstAnswerBudget`); every later one has the command timeout.
        let firstAnswerBudget: Duration
        var answeredOnce = false
        let spawnedAt: ContinuousClock.Instant
        var parser = StreamJSONParser()
        var reader: Task<Void, Never>?
        var ended = false
        /// What it wrote after the flow had decided — the lines still in the
        /// inbox, and every one read while it was being ended — kept for its
        /// last word, never dropped (COMMIT-2).
        var late: [StreamJSONMessage] = []
        /// What its pre-flight read that carries a call or a result — an
        /// assistant message, a `can_use_tool`, a `user` line — judged with
        /// `late` when the pre-flight fails (ACT-3,
        /// `ActRules.preflightEvidence`): no message of Glint's was out, so
        /// anything that ran there ran unasked.
        var preflightLines: [StreamJSONMessage] = []
        /// Its output has closed: everything it wrote has been read.
        var outputClosed = false
        var outputWaiter: CheckedContinuation<Void, Never>?
        /// Whether it is ended at once, with no grace: after an allow, and
        /// after learn's example call came back — the model would otherwise
        /// read the result and answer it, another model call (S16).
        var endsWithoutGrace = false
        let writes = WriteTracker()

        init(generation: Int, running: any RunningProcess, lease: ActRecipe.SlotLease, configDirectory: URL?,
             cacheDirectory: URL, firstAnswerBudget: Duration)
        {
            self.generation = generation
            self.running = running
            self.lease = lease
            self.configDirectory = configDirectory
            self.cacheDirectory = cacheDirectory
            self.firstAnswerBudget = firstAnswerBudget
            spawnedAt = .now
        }
    }

    /// What a spawn's `enabledPlugins` turns off when nothing was learned in
    /// this operation yet: the measured built-ins and every one learned since.
    func disabledPlugins() -> [String] {
        ClaudeBuiltInPlugins.disabled(learned: configuration.builtInPlugins.learned())
    }

    func launch(_ purpose: ActRecipe.Purpose, epoch: Int,
                disabledPlugins disabled: [String]) async -> Result<ActProcess, ActRefusal>
    {
        guard epoch == stopEpoch else { return .failure(.cancelled) }
        let located: CLILocator.Located
        switch await locator.locate(.claude) {
        case let .success(found): located = found
        case let .failure(failure): return .failure(.couldNotStart(String(describing: failure)))
        }
        let captured = await shell.environment()
        guard epoch == stopEpoch else { return .failure(.cancelled) }
        // One of the pool's fixed folders, held for the process's life, so
        // the CLI's per-folder records stay as few as the folders (PROCESS-2).
        guard let lease = ActRecipe.leaseSlot(temporary: configuration.temporaryDirectory) else {
            return .failure(.couldNotStart("every act folder is in use"))
        }
        let paths = lease.paths
        do {
            if try ActRecipe.prepare(paths, purpose: purpose, systemPrompt: ActMessage.systemPrompt(for: purpose),
                                     disabledPlugins: disabled)
            {
                EngineLog.act.notice("removed what an earlier act left in its folders; nothing was opened")
            }
        } catch {
            ActRecipe.cleanUp(paths)
            lease.release()
            return .failure(.couldNotStart("the act's folders could not be prepared"))
        }
        let spec = ActRecipe.spawn(purpose, executable: located.url, paths: paths, captured: captured,
                                   model: ActRecipe.model(for: purpose, configured: configuration.model))
        let running: any RunningProcess
        do {
            running = try host.launch(spec)
        } catch {
            ActRecipe.cleanUp(paths)
            lease.release()
            return .failure(.couldNotStart("claude could not be started"))
        }
        processCounter += 1
        launchedCount += 1
        lastSpec = spec
        let process = ActProcess(generation: processCounter, running: running, lease: lease,
                                 configDirectory: ActRecipe.configDirectory(captured: captured),
                                 cacheDirectory: ActRecipe.cacheDirectory(captured: captured),
                                 firstAnswerBudget: ActRecipe.firstAnswerBudget(
                                     captured: captured, margin: configuration.firstAnswerMargin,
                                     floor: configuration.commandTimeout
                                 ))
        live = process
        let generation = process.generation
        process.reader = Task {
            for await chunk in running.output {
                self.receive(chunk, generation: generation)
            }
            self.exited(generation: generation)
        }
        let names = ActRecipe.namesToLog(in: captured)
        EngineLog.act.notice("""
        spawned an act-recipe claude (\(String(describing: purpose.kind), privacy: .public)) pid \
        \(running.processIdentifier, privacy: .public), \(disabled.count, privacy: .public) built-in plugin(s) \
        turned off; inherited MCP-related variables: \
        \(names.isEmpty ? "none" : names.joined(separator: ","), privacy: .public)
        """)
        return .success(process)
    }

    /// A chunk of the live process's output: its lines to the flow — or,
    /// once it is being ended, kept for its last word (COMMIT-2).
    private func receive(_ chunk: Data, generation: Int) {
        guard let process = live, process.generation == generation else { return }
        let messages = process.parser.feed(chunk)
        if process.ended {
            process.late += messages
        } else {
            for message in messages { post(.line(message, generation: generation)) }
        }
    }

    private func exited(generation: Int) {
        if let process = live, process.generation == generation {
            let messages = process.parser.finish()
            if process.ended {
                process.late += messages
            } else {
                for message in messages { post(.line(message, generation: generation)) }
            }
            process.outputClosed = true
            stopWaitingForOutput(of: process)
        }
        post(.exited(generation: generation))
    }

    private func stopWaitingForOutput(of process: ActProcess) {
        let waiter = process.outputWaiter
        process.outputWaiter = nil
        waiter?.resume()
    }

    /// Waits, at most `limit`, for the live process's output to close.
    private func outputCloses(_ process: ActProcess, within limit: Duration) async {
        guard !process.outputClosed else { return }
        let generation = process.generation
        let sleep = configuration.sleep
        await withCheckedContinuation { continuation in
            process.outputWaiter = continuation
            Task { [weak self] in
                await sleep(limit)
                await self?.giveUpWaitingForOutput(generation: generation)
            }
        }
    }

    private func giveUpWaitingForOutput(generation: Int) {
        guard let process = live, process.generation == generation else { return }
        stopWaitingForOutput(of: process)
    }

    /// The lines of `process` still in the inbox, in order: written before
    /// the flow decided, read by no one. Every other input stays.
    private func takeLines(of process: ActProcess) -> [StreamJSONMessage] {
        var lines: [StreamJSONMessage] = []
        inbox.removeAll { input in
            guard case let .line(message, generation) = input, generation == process.generation else { return false }
            lines.append(message)
            return true
        }
        return lines
    }

    /// Hands `line` to the process's writer. Closing stdin drops a line not
    /// yet begun (`SerialLineWriter`), so `end` first waits for every line
    /// handed over to be written — a deny is never lost to the close behind
    /// it.
    func write(_ line: String?, to process: ActProcess) {
        guard let line, !process.ended else { return }
        let writes = process.writes
        writes.begin()
        process.running.enqueue(line) { _ in writes.end() }
    }

    /// Ends `process`. Before any allow, stdin closes behind the deny just
    /// written, so the CLI reads it — FIFO, `SerialLineWriter` — and the
    /// process has the grace to go by itself (L2: a deny with interrupt ends
    /// it, exit 1); then SIGTERM, then SIGKILL. After an allow there is no
    /// grace: the act model would read the vendor's result and answer it, so
    /// the process goes at once (S16).
    ///
    /// NOTHING IT WRITES IS DROPPED (the review's COMMIT-2): from the moment
    /// it is being ended, its lines — those still in the inbox, and every one
    /// it writes in its grace, until its output closes (at most
    /// `quitGrace` more) — go to `process.late`, for its last word to be
    /// judged on (`ActRules.lastWord(after:calls:late:)`): a call of the
    /// model's that ran while Glint was ending the act is never "nothing was
    /// sent".
    func end(_ process: ActProcess) async {
        guard !process.ended else { return }
        process.ended = true
        process.late = takeLines(of: process)
        await process.writes.drained(within: configuration.quitGrace)
        process.running.closeInput()
        let wentByItself = process.endsWithoutGrace ? false
            : await process.running.exits(within: configuration.quitGrace)
        if !wentByItself {
            process.running.send(.terminate)
            if !(await process.running.exits(within: .seconds(1))) {
                process.running.send(.kill)
                _ = await process.running.exits(within: .seconds(2))
            }
        }
        await outputCloses(process, within: configuration.quitGrace)
        if live === process { live = nil }
    }

    /// After the process has gone: the act's own project folder under the
    /// CLI's configuration folder — where 2.1.278 saves a result over 50,000
    /// characters (L4a) — is removed, never through a link and with nothing
    /// in it opened (`ActRecipe.removeProjectFolder`); so is its log folder
    /// in the CLI's cache, under the same rules (`removeCacheFolder`,
    /// CROSSCUT-1); the working folder must still be empty; then both of the
    /// act's folders go and its slot is let go. True when something was left
    /// on disk or written where it should not have been: `.spilled`. What
    /// stays is the CLI's own entry for the slot's folder in
    /// `~/.claude.json`, which Glint never reads or edits — one per slot,
    /// overwritten by each run (THREAT-MODEL T26).
    func afterRun(_ process: ActProcess) -> Bool {
        // Before `cleanUp`: the working folder's `realpath` names the folders.
        let removal = ActRecipe.removeProjectFolder(configDirectory: process.configDirectory,
                                                    workingDirectory: process.paths.workingDirectory)
        let logs = ActRecipe.removeCacheFolder(cacheDirectory: process.cacheDirectory,
                                               workingDirectory: process.paths.workingDirectory)
        let wroteCwd = !ActRecipe.workingDirectoryIsEmpty(process.paths)
        ActRecipe.cleanUp(process.paths)
        process.lease.release()
        switch removal {
        case .absent:
            break
        case .removed:
            EngineLog.act.notice("removed the act's own project folder, which the CLI wrote into; nothing was opened")
        case let .kept(reason):
            EngineLog.act.error("the act's project folder was left in place: \(reason, privacy: .public)")
        }
        switch logs {
        case .absent, .removed:
            break
        case let .kept(reason):
            EngineLog.act.error("the act's log folder in the CLI's cache was left in place: \(reason, privacy: .public)")
        }
        if wroteCwd { EngineLog.act.error("the act's working folder was not empty after the run") }
        return removal.wasKept || logs.wasKept || wroteCwd
    }

    /// While a conversation's process waits on Glint — at a turn's end, or at
    /// a card with no call of the turn still running, so the CLI is writing
    /// nothing — the act's own project folder, where 2.1.278 saves a result
    /// over 50,000 characters (L4a), is removed by `afterRun`'s rules, its
    /// slot's lease held: a lookup's reply saved there stays no longer than
    /// the rest of its turn, never the conversation's life (T26). Claude
    /// cannot open it anyway (`--tools ""`), and the CLI makes the folder
    /// again before the next result it saves (2.1.278, read from its binary).
    /// True when Glint had to leave it: `.spilled`.
    func removeSavedResults(of process: ActProcess) -> Bool {
        switch ActRecipe.removeProjectFolder(configDirectory: process.configDirectory,
                                             workingDirectory: process.paths.workingDirectory)
        {
        case .absent:
            return false
        case .removed:
            EngineLog.act.notice("removed what the CLI saved in the act's own project folder; nothing was opened")
            return false
        case let .kept(reason):
            EngineLog.act.error("the act's project folder was left in place mid-conversation: \(reason, privacy: .public)")
            return true
        }
    }

    // MARK: - The pre-flight

    private enum PreflightOutcome {
        case pass
        /// `builtIns`: the built-in plugins the `init` listed, and the CLI
        /// version they are remembered for, which the respawn turns off.
        /// `event`: the `init` that asked for it, for what the respawn
        /// removes and what it could not (CA-8).
        case respawn(otherServers: [String], otherTools: [String], reason: String, builtIns: LearnedBuiltIns?,
                     event: InitEvent)
        case refuse(ActRefusal)
    }

    /// Built-in plugins an `init` listed, for the version that listed them.
    struct LearnedBuiltIns: Equatable {
        let version: String
        let sources: [String]
        /// How many were listed with no `source` and are tried as
        /// `<name>@builtin` (CR-4): a schema change, said in the log.
        var fromName = 0

        /// The built-ins `event` listed, when it listed plugins, every one is
        /// a built-in and the `init` names its CLI's version; `nil` otherwise
        /// — none listed, or one a respawn must not turn off. The act
        /// invariant has already refused a plugin that is not a built-in.
        static func from(_ event: InitEvent) -> LearnedBuiltIns? {
            guard let version = event.cliVersion, let sources = ClaudeBuiltInPlugins.learnable(event.plugins) else {
                return nil
            }
            return LearnedBuiltIns(version: version, sources: sources,
                                   fromName: event.plugins.filter(\.sourceIsFromName).count)
        }
    }

    /// Remembers what a respawn is about to turn off, and returns the set it
    /// turns off: what this process did, and what its `init` listed.
    func learn(_ builtIns: LearnedBuiltIns, disabled: [String]) -> [String] {
        let next = Array(Set(disabled + builtIns.sources)).sorted()
        configuration.builtInPlugins.record(Array(Set(next).subtracting(ClaudeBuiltInPlugins.measured)).sorted(),
                                            forCLIVersion: builtIns.version)
        EngineLog.act.notice("""
        claude \(builtIns.version, privacy: .public) listed \(builtIns.sources.count, privacy: .public) built-in \
        plugin(s) \(builtIns.sources.joined(separator: ","), privacy: .public); the respawn turns them off
        """)
        if builtIns.fromName > 0 {
            // A schema change (CR-4): a count and a fixed sentence only.
            EngineLog.act.notice("""
            claude \(builtIns.version, privacy: .public) listed \(builtIns.fromName, privacy: .public) built-in \
            plugin(s) with no source; each is tried as <name>@builtin
            """)
        }
        return next
    }

    private enum ClearAnswer {
        case answered(InitEvent?)
        case failed(ActRefusal)
    }

    func expectation(_ purpose: ActRecipe.Purpose, _ process: ActProcess) -> ActInvariant.Expectation {
        ActInvariant.Expectation(purpose: purpose,
                                 workingDirectory: ActRecipe.realPath(process.paths.workingDirectory),
                                 model: ActRecipe.model(for: purpose, configured: configuration.model))
    }

    /// `/clear`, and the `init` it brings: free, local, no model turn (L7).
    /// The first on a fresh process waits for the CLI's start-up and its
    /// blocking MCP connect, so it has the first answer's budget; past it,
    /// the bound connector did not connect in time — or, for discovery,
    /// Claude Code never became ready — never a setup that differed
    /// (PROCESS-3).
    private func clear(_ process: ActProcess, purpose: ActRecipe.Purpose) async -> ClearAnswer {
        write(StreamJSONOutbound.userMessage(ClaudeRecipe.clear), to: process)
        let first = !process.answeredOnce
        let timer = arm(first ? process.firstAnswerBudget : configuration.commandTimeout)
        var lastInit: InitEvent?
        /// The model began answering `/clear` (CA-2): Claude Code no longer
        /// answers it itself. Kept for the version, so a later act on it is
        /// ended at its `init`, before the model answers again; ended now,
        /// before the model says more — nothing of the user's is written yet
        /// — and at once, SIGTERM with no grace, as read mode ends it (A-3):
        /// in a grace the model's turn would go on, a call of it among them.
        func notLocal() -> ClearAnswer {
            if let version = lastInit?.cliVersion {
                configuration.actLearned.record(ClaudeActLearned(marks: .clearNotLocal), forCLIVersion: version)
            }
            process.endsWithoutGrace = true
            return .failed(.cliShape(Self.clearNotLocal))
        }
        while true {
            let input = await nextInput()
            switch input {
            case let .line(message, generation) where generation == process.generation:
                keepIfACall(message, of: process)
                switch message {
                case let .initialized(event):
                    lastInit = event
                    if operationVersion == nil { operationVersion = event.cliVersion }
                    // What a trip in this pre-flight is kept with (ACT-3).
                    if let version = event.cliVersion { lastInitVersion = version }
                    // A version whose `/clear` reached the model before: ended
                    // here, at its `init`, before the model can answer — at
                    // once, as above.
                    if let version = event.cliVersion,
                       configuration.actLearned.learned(forCLIVersion: version).marks.contains(.clearNotLocal)
                    {
                        process.endsWithoutGrace = true
                        return .failed(.cliShape(Self.clearNotLocal))
                    }
                case let .result(result):
                    // Read mode's rule (CA-2): answered by the CLI itself, with
                    // `local_command` or with no model turn — `local_command`
                    // is no longer required; refused, or a model turn, is
                    // Claude Code having changed.
                    switch ClaudeRecipe.CommandAnswer(result) {
                    case .local:
                        process.answeredOnce = true
                        return .answered(lastInit)
                    case .modelTurn:
                        return notLocal()
                    default:
                        return .failed(.cliShape("/clear was refused by the CLI"))
                    }
                case .messageStart:
                    // Partial messages on (a conversation): the model's first
                    // event. The measured local answer has none (ENGINES §4a L7).
                    return notLocal()
                case let .assistantMessage(assistant) where !assistant.isSynthetic:
                    return notLocal()
                default:
                    if let refusal = idleRefusal(message, process: process, purpose: purpose) { return .failed(refusal) }
                }
            case let .exited(generation) where generation == process.generation:
                return .failed(.processDied)
            case .cancel:
                return .failed(.cancelled)
            case let .timer(id) where id == timer:
                guard first else { return .failed(.cliShape("/clear went unanswered")) }
                guard let server = purpose.serverName else {
                    return .failed(.couldNotStart("the first /clear went unanswered"))
                }
                return .failed(.connectorNotReady(server: server))
            default:
                answerStale(input, sendAnswer: Self.sendAnswerWhileStarting(purpose))
            }
        }
    }

    /// What a `/clear` that reached the model, or that a version did before,
    /// refuses with (CA-2).
    static let clearNotLocal = "/clear was not answered by the CLI itself"

    /// What a follow-up is told while `purpose`'s process is still starting:
    /// a conversation's is busy — the words stay in the field — and anything
    /// else has no conversation to follow up.
    static func sendAnswerWhileStarting(_ purpose: ActRecipe.Purpose) -> ActSendAnswer {
        purpose.conversationScope == nil ? .ended : .busy
    }

    /// Keeps a pre-flight line that carries a call or a result, for the
    /// pre-flight's evidence should it fail (ACT-3).
    private func keepIfACall(_ message: StreamJSONMessage, of process: ActProcess) {
        switch message {
        case .assistantMessage, .permissionRequest, .user: process.preflightLines.append(message)
        default: break
        }
    }

    /// What a line means while no message of Glint's is out: a request the
    /// CLI makes refuses (an elicitation is declined first), a status naming
    /// another mode refuses, a drifted `init` refuses; anything else waits.
    /// A tool's result refuses too, and the process goes at once: a call ran
    /// before Glint wrote anything, and the pre-flight's evidence judges it
    /// (ACT-3, `spawnPassing`).
    private func idleRefusal(_ message: StreamJSONMessage, process: ActProcess,
                             purpose: ActRecipe.Purpose) -> ActRefusal?
    {
        switch message {
        case let .permissionRequest(request):
            if let id = request.requestID { write(ActRules.deny(requestID: id), to: process) }
            return .unexpectedRequest("a permission request before any message")
        case let .elicitation(elicitation):
            if let id = elicitation.requestID { write(ActRules.declineElicitation(requestID: id), to: process) }
            return nil
        case let .status(status):
            if case let .refuse(refusal) = ActInvariant.check(status, expectation(purpose, process)) { return refusal }
            return nil
        case let .user(line) where !line.toolResults.isEmpty:
            process.endsWithoutGrace = true
            return .unexpectedRequest("a tool result before any message")
        case .drift(.undecodableInit):
            return .cliShape("an init that could not be read")
        case let .drift(.unknownControlSubtype(direction: .request, subtype)):
            return ActRules.inboundRefusal(subtype: subtype)
        default:
            return nil
        }
    }

    /// Waits until `instant`, answering what arrives meanwhile; `nil` when
    /// the wait ran out, a refusal when something ended it.
    private func wait(until instant: ContinuousClock.Instant, _ process: ActProcess,
                      purpose: ActRecipe.Purpose) async -> ActRefusal?
    {
        let remaining = ContinuousClock.now.duration(to: instant)
        guard remaining > .zero else { return nil }
        let timer = arm(remaining)
        while true {
            let input = await nextInput()
            switch input {
            case let .timer(id) where id == timer:
                return nil
            case .cancel:
                return .cancelled
            case let .exited(generation) where generation == process.generation:
                return .processDied
            case let .line(message, generation) where generation == process.generation:
                keepIfACall(message, of: process)
                if let refusal = idleRefusal(message, process: process, purpose: purpose) { return refusal }
            default:
                answerStale(input, sendAnswer: Self.sendAnswerWhileStarting(purpose))
            }
        }
    }

    /// `/clear` until the `init` passes the act invariant, waits out a
    /// connector still connecting (P4), or says why not.
    private func preflight(_ process: ActProcess, purpose: ActRecipe.Purpose) async -> PreflightOutcome {
        var polls = ActRecipe.allowsAnyRemoteServer(purpose) ? configuration.wildcardPolls
            : configuration.connectorPolls
        while true {
            switch await clear(process, purpose: purpose) {
            case let .failed(refusal):
                return .refuse(refusal)
            case let .answered(event):
                guard let event else {
                    // ENGINES §5.1 Q10 for the act recipe: no `init`, so no
                    // message is ever written.
                    return .refuse(.cliShape("the /clear brought no init"))
                }
                if let version = event.cliVersion { lastInitVersion = version }
                EngineLog.act.notice("""
                act init: claude \(event.cliVersion ?? "?", privacy: .public), \(event.servers.count, privacy: .public) \
                server(s), \(event.tools.count, privacy: .public) tool(s), \
                \(EngineLog.milliseconds(since: process.spawnedAt), privacy: .public) ms after the spawn
                """)
                let expected = expectation(purpose, process)
                note(ActInvariant.warnings(event, expected), version: event.cliVersion)
                switch ActInvariant.check(event, expected) {
                case .pass:
                    return .pass
                case let .refuse(refusal):
                    return .refuse(refusal)
                case let .respawn(servers, tools, reason):
                    // Plugins the respawn turns off: built-ins, of a CLI that
                    // names its version — anything else refuses.
                    var builtIns: LearnedBuiltIns?
                    if !event.plugins.isEmpty {
                        guard let learned = LearnedBuiltIns.from(event) else {
                            return .refuse(.unexpectedSetup("plugins"))
                        }
                        builtIns = learned
                    }
                    return .respawn(otherServers: servers, otherTools: tools, reason: reason, builtIns: builtIns,
                                    event: event)
                case .waitForConnector:
                    guard !polls.isEmpty else {
                        // Still not `connected` in a status word Glint does
                        // not know (CA-6): Claude Code changed, not "didn't
                        // connect in time".
                        if ActInvariant.hasUnknownStatus(event, servers: purpose.serverNames) {
                            return .refuse(.cliShape("a connector status Glint does not know"))
                        }
                        let server = purpose.conversationScope.map { ActInvariant.firstNotConnected(event, scope: $0) }
                        return .refuse(.connectorNotReady(server: server ?? purpose.serverName ?? ""))
                    }
                    let next = polls.removeFirst()
                    if let refusal = await wait(until: process.spawnedAt + next, process, purpose: purpose) {
                        return .refuse(refusal)
                    }
                }
            }
        }
    }

    /// What one `init` carried that Glint goes on past (CA-1, CA-4, CA-6,
    /// CA-9): logged in schema words and counts, and kept for the watch.
    func note(_ warnings: ActInvariant.Warnings, version: String?) {
        if lastAdaptation.cliVersion == nil { lastAdaptation.cliVersion = version }
        guard !warnings.isEmpty else { return }
        lastAdaptation.missingCapabilities = Array(Set(lastAdaptation.missingCapabilities
                + warnings.missingCapabilities)).sorted()
        lastAdaptation.modelUnread = lastAdaptation.modelUnread || warnings.modelUnread
        lastAdaptation.acceptedBuiltIns = Array(Set(lastAdaptation.acceptedBuiltIns + warnings.acceptedBuiltIns))
            .sorted()
        lastAdaptation.unknownStatuses = max(lastAdaptation.unknownStatuses, warnings.unknownStatuses)
        // Glint's own words: the measured capabilities gone and the accepted
        // built-ins are its constants; the model id is never logged.
        let shownVersion = version ?? "?"
        let missingCapabilities = warnings.missingCapabilities.isEmpty ? "none"
            : warnings.missingCapabilities.joined(separator: ",")
        let acceptedBuiltIns = warnings.acceptedBuiltIns.isEmpty ? "none" : warnings.acceptedBuiltIns.joined(separator: ",")
        EngineLog.act.notice("""
        act init on claude \(shownVersion, privacy: .public) went on past: missing capabilities \
        \(missingCapabilities, privacy: .public); a model id in a form Glint does not read \
        \(warnings.modelUnread, privacy: .public); accepted \(acceptedBuiltIns, privacy: .public); \
        \(warnings.unknownStatuses, privacy: .public) connector status(es) read as pending
        """)
    }

    /// Spawns for `purpose` and runs the pre-flight, with P5's one free
    /// respawn on lists refreshed from the failed `init` — and with any
    /// built-in plugins it listed turned off (ENGINES §4f). The process that
    /// passed, or why none did.
    ///
    /// WHAT A VERSION TAUGHT (CA-8, §5.1 d). Every spawn starts with the
    /// built-in tools an earlier respawn removed turned off, on any version,
    /// so the next act on it spends no respawn. A name this spawn already
    /// turned off that its `init` still lists — or one marked unremovable on
    /// its version — refuses at once, never a second respawn: a built-in in
    /// the changed words (CA-9), anything else as a setup that differed. Once
    /// the respawn passes, the built-ins it removed are kept for the version.
    ///
    /// A CALL THAT RAN IN THE PRE-FLIGHT (ACT-3). A process that fails its
    /// pre-flight was sent `/clear` alone, so nothing of the user's reached
    /// it — but a Claude Code whose `/clear` reaches the model can have it
    /// call a tool, which something other than Glint may approve (P9). What
    /// the pre-flight read and what the process wrote while being ended are
    /// judged by the flow's own rule (`ActRules.preflightEvidence`): a call
    /// that ran unasked ends the operation "may have happened", the breaker's
    /// evidence, never a refusal that says nothing was sent.
    func spawnPassing(_ purpose: ActRecipe.Purpose, epoch: Int,
                      connecting: (() -> Void)? = nil) async -> Result<(ActProcess, ActRecipe.Purpose), PreflightFailure>
    {
        let remembered = configuration.actLearned.allLearnedTools()
        var purpose = Self.remembering(remembered, in: purpose)
        lastAdaptation.rememberedTools = remembered.filter { purpose.switchedOffTools.contains($0) }.sorted()
        var respawned = false
        var disabled = disabledPlugins()
        /// The built-ins the respawn removes, and the version they are kept
        /// for once it passes.
        var removing: (version: String, tools: [String])?
        while true {
            let process: ActProcess
            switch await launch(purpose, epoch: epoch, disabledPlugins: disabled) {
            case let .failure(refusal): return .failure(.refused(refusal))
            case let .success(launched): process = launched
            }
            if !respawned { connecting?() }
            // A process that fails its pre-flight was sent `/clear` alone: no
            // message of the user's, so nothing of the user's can have been
            // saved, and a folder Glint has to leave (a configuration folder
            // it cannot be sure of) would only be a false alarm. Its verdict
            // is logged, never raised (the review's PROCESS-5) — unless a call
            // ran there (ACT-3), whose reply may be what the CLI saved.
            switch await preflight(process, purpose: purpose) {
            case .pass:
                if let removing {
                    configuration.actLearned.record(ClaudeActLearned(tools: removing.tools),
                                                    forCLIVersion: removing.version)
                    lastAdaptation.rememberedTools = Array(Set(lastAdaptation.rememberedTools + removing.tools)).sorted()
                    let removedNames = removing.tools.joined(separator: ",")
                    EngineLog.act.notice("""
                    claude \(removing.version, privacy: .public): the respawn removed built-in tool(s) \
                    \(removedNames, privacy: .public); kept off on that version
                    """)
                }
                return .success((process, purpose))
            case let .refuse(refusal):
                await end(process)
                let spilled = afterRun(process)
                if let violation = ranUnasked(in: process, purpose: purpose) {
                    return .failure(.ranUnasked(violation, spilled: spilled))
                }
                return .failure(.refused(refusal))
            case let .respawn(servers, tools, reason, builtIns, event):
                await end(process)
                let spilled = afterRun(process)
                if let violation = ranUnasked(in: process, purpose: purpose) {
                    return .failure(.ranUnasked(violation, spilled: spilled))
                }
                // What this init listed that the respawn would remove: tools
                // and servers apart, so a server's name — the user's — is
                // never taken for a built-in tool's.
                let listedTools = Set(tools).intersection(event.tools)
                let listedServers = Set(servers).intersection(event.servers.map(\.name))
                if let refusal = unremovable(tools: listedTools, servers: listedServers, purpose: purpose,
                                             version: event.cliVersion)
                {
                    return .failure(.refused(refusal))
                }
                guard !respawned, let refreshed = purpose.refreshed(otherServers: servers, otherTools: tools)
                else { return .failure(.refused(.unexpectedSetup(reason))) }
                EngineLog.act.notice("respawning once with refreshed lists: \(reason, privacy: .public)")
                if let builtIns { disabled = learn(builtIns, disabled: disabled) }
                if let version = event.cliVersion {
                    let builtInTools = listedTools.filter(ClaudeActLearn.isRememberedTool).sorted()
                    if !builtInTools.isEmpty { removing = (version, builtInTools) }
                }
                respawned = true
                purpose = refreshed
            }
        }
    }

    /// Why no process for an operation passed its pre-flight.
    enum PreflightFailure: Error {
        case refused(ActRefusal)
        /// A call ran in the pre-flight that Glint never allowed (ACT-3): the
        /// breaker's evidence, and whether the process then left something
        /// on disk Glint would not remove.
        case ranUnasked(ActViolation, spilled: Bool)
    }

    /// The breaker's evidence in what `process`, ended in its pre-flight,
    /// read and wrote (ACT-3); `nil` when nothing that ran tripped it.
    func ranUnasked(in process: ActProcess, purpose: ActRecipe.Purpose) -> ActViolation? {
        guard let violation = ActRules.preflightEvidence(purpose, lines: process.preflightLines + process.late)
        else { return nil }
        EngineLog.act.error("a call ran in the act pre-flight that Glint never allowed: \(violation.label, privacy: .public)")
        return violation
    }

    /// The names a failed `init` listed that a respawn would remove — its
    /// `tools` and its `servers` — that cannot be removed on `version`: ones
    /// this spawn already turned off (marked unremovable now), or ones marked
    /// so before. Their refusal, or `nil` when every one may still go (§5.1 d,
    /// CA-8, CA-9).
    func unremovable(tools: Set<String>, servers: Set<String>, purpose: ActRecipe.Purpose,
                     version: String?) -> ActRefusal?
    {
        let stuckTools = tools.intersection(purpose.switchedOffTools)
        let stuck = stuckTools.union(servers.intersection(purpose.switchedOffServers))
        let known = version.map { Set(configuration.actLearned.learned(forCLIVersion: $0).unremovable) } ?? []
        let knownTools = tools.intersection(known)
        let refused = stuck.union(knownTools).union(servers.intersection(known))
        guard !refused.isEmpty else { return nil }
        if let version, !stuck.isEmpty {
            configuration.actLearned.record(ClaudeActLearned(unremovable: Array(stuck)), forCLIVersion: version)
        }
        // Counts and built-ins' names only: a server's and its tools' names
        // are the user's. A built-in is a tool, never a server, by read
        // mode's strict rule.
        let builtIns = stuckTools.union(knownTools).filter(ClaudeActLearn.isRememberedTool).sorted()
        let shownVersion = version ?? "?"
        let builtInNames = builtIns.isEmpty ? "none" : builtIns.joined(separator: ",")
        EngineLog.act.error("""
        claude \(shownVersion, privacy: .public) still lists \(refused.count, privacy: .public) name(s) Glint turned \
        off (built-ins: \(builtInNames, privacy: .public)); refused without another respawn
        """)
        return builtIns.isEmpty ? .unexpectedSetup("what Glint turned off is still listed")
            : .cliShape("a built-in tool Glint cannot turn off")
    }

    /// `purpose` with `tools` — built-ins an earlier respawn removed —
    /// turned off from the first spawn; `purpose` itself when a name will
    /// not do there (`refreshed` checks each again).
    static func remembering(_ tools: [String], in purpose: ActRecipe.Purpose) -> ActRecipe.Purpose {
        let remembered = tools.filter(ClaudeActLearn.isRememberedTool)
        guard !remembered.isEmpty else { return purpose }
        func adding(to list: [String]) -> [String] {
            list + remembered.filter { !list.contains($0) }
        }
        let widened: ActRecipe.Purpose? = switch purpose {
        case .discovery:
            nil
        case let .learn(target):
            target.refreshed(otherServers: target.otherServers, otherTools: adding(to: target.otherTools)).map { .learn($0) }
        case let .act(target):
            target.refreshed(otherServers: target.otherServers, otherTools: adding(to: target.otherTools)).map { .act($0) }
        case let .conversation(scope):
            scope.refreshed(otherServers: scope.otherServers, otherTools: adding(to: scope.otherTools))
                .map { .conversation($0) }
        }
        return widened ?? purpose
    }

    // MARK: - An act

    private enum Phase {
        /// The act message is out; no call yet.
        case waitingForCall
        /// The call holds at the card, and the target its commit answers to.
        case ready(PermissionRequest, ActReady, ActTarget)
        /// Allowed; waiting for its result.
        case allowed(ActRules.AllowedCall)
        /// The CLI withdrew the request; watching for what happens.
        case withdrawn(toolUseID: String?)
    }

    /// What a process's gate says of a call.
    private enum GateAnswer {
        /// Hold it for the commit, which answers to this target.
        case hold(ActTarget, ActProposal?)
        /// Deny it, with `interrupt: true`, and end the process.
        case deny(ActRefusal)
    }

    private func runAct(_ request: ActRequest, events: AsyncStream<ActEvent>.Continuation, epoch: Int) async {
        defer { finishOperation() }
        let started = await spawnPassing(.act(request.target), epoch: epoch) { events.yield(.connecting) }
        let process: ActProcess
        let purpose: ActRecipe.Purpose
        switch started {
        case let .failure(.refused(refusal)):
            conclude(events, .refused(refusal), spilled: false)
            return
        case let .failure(.ranUnasked(violation, spilled)):
            conclude(events, .mayHaveHappened(violation), spilled: spilled)
            return
        case let .success((passed, passedPurpose)):
            process = passed
            purpose = passedPurpose
        }
        guard let target = purpose.target, let message = ActMessage.act(target),
              !UserMessageGuard.isInterceptedAsCommand(message)
        else {
            await end(process)
            conclude(events, .refused(.invariant("the act message could not be built")),
                     spilled: afterRun(process))
            return
        }
        await runHeld(process, purpose: purpose, message: message, events: events) { call, isFirst in
            switch ActRules.check(call, target: target, isFirst: isFirst) {
            case .hold: .hold(target, nil)
            case let .deny(refusal): .deny(refusal)
            }
        }
    }

    /// A bound act from its message on, from a process that has passed its
    /// pre-flight to the act's last word.
    private func runHeld(_ process: ActProcess, purpose: ActRecipe.Purpose, message: String,
                         events: AsyncStream<ActEvent>.Continuation,
                         gate: (PermissionRequest, Bool) -> GateAnswer) async
    {
        write(StreamJSONOutbound.userMessage(message), to: process)
        EngineLog.act.notice("wrote the act message to pid \(process.running.processIdentifier, privacy: .public)")
        let expected = expectation(purpose, process)
        let beforeCommit = arm(configuration.beforeCommit)
        var afterTimer: Int?
        var phase = Phase.waitingForCall
        var requests = 0
        // The model's calls, and which Glint was asked about or saw answered
        // (COMMIT-2).
        var calls = ActRules.CallWatch()

        // Every way out: deny what is held, end the process — reading what it
        // writes meanwhile — check what it left, say the last word: a word
        // that said nothing was sent becomes "may have happened" if a call
        // was out unasked, and any word becomes it when a result for a call
        // other than the allowed one came while it was being ended (ACT-2).
        func finish(_ event: ActEvent) async {
            if case let .ready(held, _, _) = phase, let id = held.requestID {
                write(ActRules.deny(requestID: id), to: process)
            }
            var allowed: String?
            if case let .allowed(call) = phase { allowed = call.toolUseID }
            await end(process)
            conclude(events, ActRules.lastWord(after: event, calls: calls, allowed: allowed, late: process.late),
                     spilled: afterRun(process))
        }

        /// The act's last word when Glint ends it for `reason`: refused
        /// before an allow, "may have happened" after one.
        func failed(_ refusal: ActRefusal, _ reason: String) -> ActEvent {
            switch phase {
            case .waitingForCall, .ready: .refused(refusal)
            case .allowed: .mayHaveHappened(.endedAfterAllow(reason))
            case .withdrawn: .mayHaveHappened(.withdrawnUnresolved)
            }
        }

        while true {
            let input = await nextInput()
            switch input {
            case let .commit(token, values, reply):
                guard case let .ready(held, ready, target) = phase, let id = held.requestID else {
                    reply.resume(returning: .notReady)
                    continue
                }
                guard ActRules.mayCommit(token, values: values, epoch: process.generation, waiting: id) else {
                    reply.resume(returning: .stale)
                    continue
                }
                if let refusal = ActRules.fit(values, target: target) {
                    reply.resume(returning: .rejected(refusal))
                    continue
                }
                write(ActRules.allow(requestID: id, updatedInput: values), to: process)
                process.endsWithoutGrace = true
                phase = .allowed(ActRules.AllowedCall(requestID: id, toolUseID: ready.toolUseID, sent: values))
                afterTimer = arm(configuration.afterAllow)
                EngineLog.act.notice("allowed the held call on pid \(process.running.processIdentifier, privacy: .public)")
                reply.resume(returning: .allowed)

            case .cancel:
                await finish(failed(.cancelled, "closed"))
                return

            case let .timer(id) where id == beforeCommit:
                switch phase {
                case .waitingForCall, .ready:
                    await finish(.expired)
                    return
                case .allowed, .withdrawn:
                    continue
                }

            case let .timer(id) where id == afterTimer:
                switch phase {
                case .allowed:
                    await finish(.mayHaveHappened(.endedAfterAllow("timed out")))
                    return
                case .withdrawn:
                    await finish(.mayHaveHappened(.withdrawnUnresolved))
                    return
                case .waitingForCall, .ready:
                    continue
                }

            case let .exited(generation) where generation == process.generation:
                switch phase {
                case .waitingForCall, .ready:
                    await finish(.refused(.processDied))
                case .allowed:
                    await finish(.mayHaveHappened(.endedAfterAllow("the process ended")))
                case .withdrawn:
                    // Every line it wrote was read before its end: no result
                    // came, so nothing ran.
                    await finish(.refused(.withdrawn))
                }
                return

            case let .line(message, generation) where generation == process.generation:
                switch message {
                case let .initialized(event):
                    // Every init, mid-turn too, passes in full or ends it.
                    let verdict = ActInvariant.check(event, expected)
                    guard case .pass = verdict else {
                        await finish(failed(Self.afterMessage(verdict), "an init that failed"))
                        return
                    }

                case let .status(status):
                    if case .refuse = ActInvariant.check(status, expected) {
                        await finish(failed(.modeChanged, "the permission mode changed"))
                        return
                    }

                case let .permissionRequest(incoming):
                    requests += 1
                    calls.asked(incoming.toolUseID)
                    switch phase {
                    case .waitingForCall:
                        switch gate(incoming, requests == 1) {
                        case let .hold(target, proposal):
                            guard let id = incoming.requestID, let toolUse = incoming.toolUseID else { continue }
                            let ready = ActReady(epoch: process.generation, requestID: id, toolUseID: toolUse,
                                                 requestKeys: incoming.keys, reasonFields: incoming.reasonFields,
                                                 autoVerdict: ActRules.autoVerdict(
                                                     incoming,
                                                     managedPolicyPresent: configuration.managedPolicyPresent()
                                                 ),
                                                 readyAt: .now, proposal: proposal)
                            phase = .ready(incoming, ready, target)
                            EngineLog.act.notice("the bound call passed the gate; the card is ready")
                            events.yield(.ready(ready))
                        case let .deny(refusal):
                            if let id = incoming.requestID { write(ActRules.deny(requestID: id), to: process) }
                            EngineLog.act.error("denied the call: \(refusal.label, privacy: .public)")
                            await finish(.refused(refusal))
                            return
                        }
                    case .ready:
                        // Two at once: both denied, the card a refusal (S10).
                        if let id = incoming.requestID { write(ActRules.deny(requestID: id), to: process) }
                        await finish(.refused(.parallelCalls))
                        return
                    case .allowed:
                        if let id = incoming.requestID { write(ActRules.deny(requestID: id), to: process) }
                        await finish(.mayHaveHappened(.secondCallAfterAllow))
                        return
                    case .withdrawn:
                        if let id = incoming.requestID { write(ActRules.deny(requestID: id), to: process) }
                        await finish(.mayHaveHappened(.withdrawnUnresolved))
                        return
                    }

                case let .elicitation(elicitation):
                    // Declined in 1.0 (D5); its message is never shown.
                    if let id = elicitation.requestID {
                        write(ActRules.declineElicitation(requestID: id), to: process)
                    }

                case let .controlCancel(requestID):
                    switch phase {
                    case let .ready(held, ready, _) where held.requestID == requestID:
                        // Not answered: the card closes, and what follows decides.
                        phase = .withdrawn(toolUseID: ready.toolUseID)
                        afterTimer = arm(configuration.afterWithdrawal)
                        EngineLog.act.notice("the CLI withdrew its permission request")
                        events.yield(.withdrawing)
                    case var .allowed(call) where call.requestID == requestID:
                        // The commit and the withdrawal crossed: the allow was
                        // written into a request the CLI had already taken
                        // back. Whatever runs now ran on another answer.
                        call.withdrawn = true
                        phase = .allowed(call)
                        EngineLog.act.error("the CLI withdrew the request Glint had just allowed")
                    default:
                        continue
                    }

                case let .user(line):
                    // Before an allow of Glint's, only the CLI's own measured
                    // denial says nothing ran; a success, or any other error
                    // — a vendor's, after someone else's approval — may have
                    // happened (N7). An accepted built-in's result (O7) says
                    // nothing either way.
                    var allowed: ActRules.AllowedCall?
                    if case let .allowed(call) = phase { allowed = call }
                    let results = calls.judged(line.toolResults)
                    calls.answered(results)
                    guard let word = ActRules.lastWord(on: results, allowed: allowed) else { continue }
                    await finish(word)
                    return

                case .result:
                    switch phase {
                    case .waitingForCall:
                        await finish(.refused(.noCall))
                    case .ready:
                        await finish(.refused(.protocolDrift("the turn ended while its call waited")))
                    case .allowed:
                        await finish(.mayHaveHappened(.noResultAfterAllow))
                    case .withdrawn:
                        await finish(.refused(.withdrawn))
                    }
                    return

                case .drift(.undecodableInit):
                    await finish(failed(.cliShape("an init that could not be read"), "an unreadable init"))
                    return

                case let .drift(.unknownControlSubtype(direction: .request, subtype)):
                    await finish(failed(ActRules.inboundRefusal(subtype: subtype), "an unexpected request"))
                    return

                case let .assistantMessage(assistant):
                    // The act model's words are never shown (T27); its call
                    // is judged at `can_use_tool`, never at its `tool_use` —
                    // which is only noted, so an end before Glint was asked
                    // about it is never "nothing was sent" (COMMIT-2).
                    calls.saw(assistant)
                    // Its other blocks, by read mode's rule (ACT-1): a call
                    // the provider ran on its side reaches Glint as no
                    // `can_use_tool` — ended at once, the breaker's evidence;
                    // a block Glint does not know is Claude Code changed.
                    switch ActRules.blocks(of: assistant) {
                    case .ranUngated?:
                        process.endsWithoutGrace = true
                        await finish(.mayHaveHappened(.resultWithoutAllow))
                        return
                    case .unknown?:
                        await finish(failed(.cliShape(ActRules.unknownBlock), ActRules.unknownBlock))
                        return
                    case nil:
                        break
                    }

                case .textDelta, .thinkingDelta, .messageStart, .messageStop, .streamEventIgnored, .contentBlockStart,
                     .systemOther, .apiRetry, .rateLimit, .conversationReset, .controlResponse, .ignored, .drift:
                    continue
                }

            default:
                answerStale(input)
            }
        }
    }

    /// What an `init` after the message that did not pass ends an act with:
    /// Claude Code having changed when it says so (CA-5's source word or
    /// prefix, a shape Glint cannot read), else a setup that differed.
    static func afterMessage(_ verdict: ActInvariant.Verdict) -> ActRefusal {
        if case let .refuse(refusal) = verdict, refusal.isCLIChange { return refusal }
        return .unexpectedSetup("an init after the message")
    }

    /// The act's last word, then — when the CLI wrote what it should not
    /// have — `.spilled`, then the stream's end.
    private func conclude(_ events: AsyncStream<ActEvent>.Continuation, _ event: ActEvent, spilled: Bool) {
        var event = event
        switch event {
        case let .refused(refusal):
            // Worded by the version it happened on (R8, `ActStopWords`).
            event = .refused(worded(refusal))
            EngineLog.act.notice("act refused: \(refusal.label, privacy: .public)")
        case let .mayHaveHappened(violation):
            EngineLog.act.error("act may have happened: \(violation.label, privacy: .public)")
            breaker.observe(violation, cliVersion: lastInitVersion)
        case .sent:
            completed()
            EngineLog.act.notice("act sent")
        case .vendorError:
            completed()
            EngineLog.act.notice("act ended: vendorError")
        default:
            EngineLog.act.notice("act ended: \(String(describing: event.kind), privacy: .public)")
        }
        events.yield(event)
        if spilled { events.yield(.spilled) }
        events.finish()
    }

    // MARK: - Discovery

    private func runDiscovery(epoch: Int) async -> ActDiscoveryOutcome {
        defer { finishOperation() }
        var disabled = disabledPlugins()
        var respawned = false
        while true {
            let process: ActProcess
            switch await launch(.discovery, epoch: epoch, disabledPlugins: disabled) {
            case let .failure(refusal): return .refused(refusal)
            case let .success(launched): process = launched
            }
            var latest: InitEvent?
            var outcome: ActDiscoveryOutcome?
            var builtIns: LearnedBuiltIns?
            for offset in [Duration.zero] + configuration.wildcardPolls {
                if offset > .zero, let refusal = await wait(until: process.spawnedAt + offset, process,
                                                             purpose: .discovery)
                {
                    outcome = .refused(refusal)
                    break
                }
                switch await clear(process, purpose: .discovery) {
                case let .failed(refusal):
                    outcome = .refused(refusal)
                case let .answered(event):
                    guard let event else {
                        outcome = .refused(.cliShape("the /clear brought no init"))
                        break
                    }
                    note(ActInvariant.warnings(event, expectation(.discovery, process)), version: event.cliVersion)
                    switch ActInvariant.check(event, expectation(.discovery, process)) {
                    case let .refuse(refusal):
                        outcome = .refused(refusal)
                    case let .respawn(_, _, reason):
                        // Only built-in plugins respawn a discovery (ENGINES
                        // §4f): once, with them turned off. A second listing,
                        // or one Glint cannot remember for a version, refuses.
                        if !respawned, let learned = LearnedBuiltIns.from(event) {
                            builtIns = learned
                        } else {
                            outcome = .refused(.unexpectedSetup(reason))
                        }
                    case .pass, .waitForConnector:
                        break
                    }
                    latest = event
                }
                if outcome != nil || builtIns != nil { break }
                if let latest, Self.settled(latest) { break }
            }
            // `/clear` alone: nothing of the user's can have been saved, so a
            // folder Glint has to leave is logged, never raised (PROCESS-5).
            await end(process)
            _ = afterRun(process)
            // A call that ran while it listed (ACT-3): the breaker's evidence,
            // and the listing is refused by the breaker it tripped.
            if let violation = ranUnasked(in: process, purpose: .discovery) {
                breaker.observe(violation, cliVersion: lastInitVersion)
                return .refused(.breakerTripped)
            }
            if let builtIns {
                EngineLog.act.notice("discovery respawning once with its built-in plugins turned off")
                disabled = learn(builtIns, disabled: disabled)
                respawned = true
                continue
            }
            if case let .refused(refusal)? = outcome { return .refused(worded(refusal)) }
            if let outcome { return outcome }
            guard let latest else { return .refused(.cliShape("no init")) }
            return Self.discovered(latest)
        }
    }

    /// Whether every account connector has a status that waiting will not
    /// change: one Glint knows that is not `pending`. A word it does not
    /// know, or none, is read as `pending` (CA-6), and waited for to the
    /// last poll.
    static func settled(_ event: InitEvent) -> Bool {
        event.servers.filter { $0.source == "claudeai" }.allSatisfy { entry in
            guard let status = entry.status else { return false }
            return status != "pending" && ActInvariant.knownStatuses.contains(status)
        }
    }

    /// The account connectors an `init` lists, each with its tools and
    /// whether one may be bound (S18, P6), and the other servers' names —
    /// never offered, kept only for a binding to deny (PROCESS-1).
    static func discovered(_ event: InitEvent) -> ActDiscoveryOutcome {
        let names = event.servers.map(\.name)
        var servers: [DiscoveredServer] = []
        let others = event.servers.filter { $0.source != "claudeai" }.map(\.name)
        for entry in event.servers where entry.source == "claudeai" {
            let tools = ActNames.tools(of: entry.name, in: event.tools, servers: names)
            let collides = names.contains { ActNames.collides($0, with: entry.name) }
                || names.filter { $0 == entry.name }.count > 1
            let bindable = entry.status == "connected" && !ActNames.isAmbiguous(entry.name) && !collides
                && !(tools ?? []).isEmpty && (tools ?? []).allSatisfy(ActNames.isToolName)
            servers.append(DiscoveredServer(name: entry.name, status: entry.status, tools: tools ?? [],
                                            bindable: bindable))
        }
        return .servers(servers, otherServers: others)
    }

    // MARK: - Learn the fields

    private func runLearn(_ target: ActTarget, epoch: Int) async -> ActLearnOutcome {
        defer { finishOperation() }
        guard let message = ActMessage.learn(toolName: target.toolName) else {
            return .refused(.wrongCall("a tool name Glint will not send"))
        }
        let process: ActProcess
        let purpose: ActRecipe.Purpose
        switch await spawnPassing(.learn(target), epoch: epoch) {
        case let .failure(.refused(refusal)):
            return .refused(worded(refusal))
        case let .failure(.ranUnasked(violation, spilled)):
            // A call ran before the example turn began (ACT-3): the
            // violation, with the breaker's evidence.
            breaker.observe(violation, cliVersion: lastInitVersion)
            return .violation(target.toolName, spilled: spilled, ranUnasked: true)
        case let .success((passed, passedPurpose)):
            process = passed
            purpose = passedPurpose
        }
        write(StreamJSONOutbound.userMessage(message), to: process)
        let expected = expectation(purpose, process)
        let timer = arm(configuration.learnTimeout)
        var watch = ActRules.LearnWatch(tool: target.toolName)

        // Every way out: end the process — reading what it writes meanwhile,
        // so a call it shows only then is still judged (COMMIT-2) — then
        // check what it left. A learn whose example call may have run carries
        // that verdict out: its reply may be what the CLI saved (PROCESS-5).
        // One whose call came back other than the CLI's own denial — the one
        // sign something else approved it (P9) — trips acting's breaker, as
        // an act's result without an allow does (CA-14).
        func finish(_ outcome: ActLearnOutcome) async -> ActLearnOutcome {
            await end(process)
            let judged = watch.afterEnd(outcome, late: process.late)
            let spilled = afterRun(process)
            switch judged {
            case let .violation(tool, _, ranUnasked):
                if ranUnasked {
                    EngineLog.act.error("learn: the example call may have run (a result that is not the CLI's denial)")
                } else {
                    EngineLog.act.error("learn: the example call may have run (no result, or the CLI asked)")
                }
                if let evidence = judged.breakerEvidence { breaker.observe(evidence, cliVersion: lastInitVersion) }
                return .violation(tool, spilled: spilled, ranUnasked: ranUnasked)
            case let .refused(refusal):
                return .refused(worded(refusal))
            case .fields:
                completed()
                return judged
            }
        }

        while true {
            let input = await nextInput()
            switch input {
            case .cancel:
                return await finish(watch.ended(.cancelled))
            case let .timer(id) where id == timer:
                return await finish(watch.ended(.noCall))
            case let .exited(generation) where generation == process.generation:
                return await finish(watch.ended(.processDied))
            case let .line(line, generation) where generation == process.generation:
                switch line {
                case let .assistantMessage(assistant):
                    // The fields are read here, and given only once the call
                    // has come back the CLI's denial: under `dontAsk` its
                    // result is the one sign that something else approved
                    // it (P9).
                    watch.saw(assistant)
                    // A call the provider ran on its side (ACT-1): it ran
                    // unasked — ended at once, the breaker's evidence.
                    switch ActRules.blocks(of: assistant) {
                    case .ranUngated?:
                        process.endsWithoutGrace = true
                        return await finish(.violation(target.toolName, ranUnasked: true))
                    case .unknown?:
                        return await finish(watch.ended(.cliShape(ActRules.unknownBlock)))
                    case nil:
                        break
                    }
                case let .user(user):
                    guard case let .done(outcome) = watch.saw(user.toolResults) else { continue }
                    // At the result: before the model reads it and answers,
                    // another model call.
                    process.endsWithoutGrace = true
                    return await finish(outcome)
                case let .permissionRequest(request):
                    // `dontAsk` should have denied it in the CLI (P9).
                    if let id = request.requestID { write(ActRules.deny(requestID: id), to: process) }
                    return await finish(.violation(target.toolName))
                case .result:
                    return await finish(watch.ended(.noCall))
                case let .initialized(event):
                    let verdict = ActInvariant.check(event, expected)
                    guard case .pass = verdict else {
                        return await finish(watch.ended(Self.afterMessage(verdict)))
                    }
                case let .status(status):
                    if case .refuse = ActInvariant.check(status, expected) {
                        return await finish(watch.ended(.modeChanged))
                    }
                case let .elicitation(elicitation):
                    if let id = elicitation.requestID {
                        write(ActRules.declineElicitation(requestID: id), to: process)
                    }
                case let .drift(.unknownControlSubtype(direction: .request, subtype)):
                    return await finish(watch.ended(ActRules.inboundRefusal(subtype: subtype)))
                case .drift(.undecodableInit):
                    return await finish(watch.ended(.cliShape("an init that could not be read")))
                default:
                    continue
                }
            default:
                answerStale(input)
            }
        }
    }
}

/// Lines handed to a process's writer and not yet written, and a wait for
/// none — bounded, so a reader that has stopped reading cannot hold an act's
/// end.
final class WriteTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var outstanding = 0
    private var waiters: [Int: CheckedContinuation<Void, Never>] = [:]
    private var counter = 0

    func begin() {
        lock.withLock { outstanding += 1 }
    }

    func end() {
        let released = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            outstanding -= 1
            guard outstanding <= 0 else { return [] }
            defer { waiters = [:] }
            return Array(waiters.values)
        }
        for waiter in released { waiter.resume() }
    }

    func drained(within limit: Duration) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let id = lock.withLock { () -> Int? in
                guard outstanding > 0 else { return nil }
                counter += 1
                waiters[counter] = continuation
                return counter
            }
            guard let id else {
                continuation.resume()
                return
            }
            Task {
                await TaskSleep.sleep(for: limit)
                let waiter = self.lock.withLock { self.waiters.removeValue(forKey: id) }
                waiter?.resume()
            }
        }
    }
}

extension ActRecipe.Purpose {
    /// The same purpose with the recipe's lists refreshed from a later `init`
    /// (P5's one free respawn); `nil` when a name in them will not do, or for
    /// discovery, which has no lists.
    func refreshed(otherServers: [String], otherTools: [String]) -> ActRecipe.Purpose? {
        switch self {
        case .discovery: nil
        case let .learn(target): target.refreshed(otherServers: otherServers, otherTools: otherTools).map { .learn($0) }
        case let .act(target): target.refreshed(otherServers: otherServers, otherTools: otherTools).map { .act($0) }
        case let .conversation(scope):
            scope.refreshed(otherServers: otherServers, otherTools: otherTools).map { .conversation($0) }
        }
    }

    /// What a spawn for this purpose turns off by exact name: its
    /// `--disallowedTools` (CA-8).
    var switchedOffTools: Set<String> {
        switch self {
        case .discovery: []
        case let .learn(target), let .act(target): Set(target.otherTools)
        case let .conversation(scope): Set(scope.never + scope.otherTools)
        }
    }

    /// What a spawn for this purpose denies by name: its `deniedMcpServers`,
    /// the browser server's among them (`ActRecipe.settings`).
    var switchedOffServers: Set<String> {
        let named: [String] = switch self {
        case .discovery: []
        case let .learn(target), let .act(target): target.otherServers
        case let .conversation(scope): scope.otherServers
        }
        return Set(named + [ActRecipe.chromeServer])
    }

    /// The purpose's name alone, for the log.
    var kind: String {
        switch self {
        case .discovery: "discovery"
        case .learn: "learn"
        case .act: "act"
        case .conversation: "conversation"
        }
    }
}

extension ActEvent {
    /// The event's name alone, for the log.
    var kind: String {
        switch self {
        case .connecting: "connecting"
        case .ready: "ready"
        case .withdrawing: "withdrawing"
        case .sent: "sent"
        case .vendorError: "vendorError"
        case .refused: "refused"
        case .mayHaveHappened: "mayHaveHappened"
        case .expired: "expired"
        case .spilled: "spilled"
        }
    }
}
