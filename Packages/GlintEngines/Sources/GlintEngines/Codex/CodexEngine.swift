//  CodexEngine.swift — the official `codex app-server`, behind `Engine`.
//
//  PLAN §4.4 and ENGINES §4 are the recipe, ARCHITECTURE §3.4 the guarantees
//  (G1–G12), THREAT-MODEL T19 the reason for most of what is here; this file
//  implements them. The shared half — the chain, the stop epoch, the turn
//  ledger, the interrupt ladder, the quit ladder — is `ChainedProcessEngine`
//  (Core/), as for Claude; this file supplies Codex's hooks and everything
//  the JSON-RPC protocol says (`JSONRPCConnection`, JSONRPC/).
//
//  **Nothing of the user's is sent until the live server has passed the
//  pre-flight** (`CodexPreflight`, the G1 analogue): on every spawn and for
//  every thread, a chain op checks `codexHome`, the managed policy, the
//  effective config and its layers, the skills, hooks, plugins, apps, MCP
//  servers and every enabled feature — and refuses, sending nothing, if any
//  fails. A refusal lasts until a respawned process passes (ARCHITECTURE
//  §3.5, as Claude's).
//
//  **A tool is a tripwire, not something to answer.** Every approval the
//  server asks for is refused at once with its typed denial
//  (`CodexProtocol.answer`); a tool item, an approval, a hook or MCP activity
//  mid-turn ends the turn as `.invariantFailed` with no more text, sets the
//  refusal and ends the process (THREAT-MODEL T19 layer 4).
//
//  **One thread per conversation.** A first turn starts a thread — or uses
//  the warm one, when it was started for the same system prompt and model —
//  and a follow-up is a `turn/start` on it. `endSession()` drops the thread
//  (`thread/unsubscribe`); the next conversation is a new thread, a context
//  nobody has to take on trust. Every notification is filtered by thread and
//  turn, so a dropped thread's late events never reach a new turn.
//
//  The process the shared core reads is a view of the real one
//  (`CodexProcess`): the JSON-RPC connection is what reads the real stdout,
//  and the view's output ends only once every event the connection read has
//  been handled — so the core learns of the process's end after its last
//  `turn/completed`, never before it.

import Foundation
import GlintCore
import os

public actor CodexEngine: Engine, ChainedProcessEngine {
    public nonisolated let id: EngineID = .chatgpt

    public struct Configuration: Sendable {
        public var paths: CodexRecipe.Paths
        /// What `initialize` names Glint's version as (`clientInfo.version`).
        public var clientVersion: String
        /// How long a pre-flight, reset or control call may go unanswered.
        /// Every one is answered by the server itself — the probe's came
        /// back at once (ENGINES §4.8) — so a call that takes this long is a
        /// server that is not answering. **INFERRED** bound.
        public var requestTimeout: Duration
        /// How long `turn/start` may take to be accepted. The answer to it
        /// is the accepted turn, not the model's reply (**INFERRED** from the
        /// schema's `TurnStartResponse {turn}`; ENGINES §5.2 Q4).
        public var turnStartTimeout: Duration
        public var statusTimeout: Duration
        /// A process spawned only to answer a status, the models, the meter
        /// or a sign-in is torn down after this long unused: it is not
        /// "warm", and an engine the user is not using must not keep one
        /// (m4-architecture §3.3). Unmeasured; a tunable.
        public var controlIdleTeardown: Duration
        /// While a refusal is this recent, `status()`, the models and a
        /// sign-in answer with it instead of spawning a process to hear it
        /// again: Choose your AI polls the status every 2 s
        /// (`EngineSetup.pollInterval`, GlintUI), and a server that refuses
        /// — a managed policy, a stray layer — refuses the same way each
        /// time, so every poll was a spawn and a whole pre-flight (the
        /// 2026-10-06 review: five polls, five processes). A turn is never
        /// held: the user asked for that one. Unmeasured; a tunable.
        public var refusalHold: Duration
        /// How long a browser sign-in waits for the browser before Glint
        /// cancels it (`account/login/cancel`) and the card offers it again.
        /// While it waits it pins the control process (`controlIdleExpired`)
        /// and Codex keeps a loopback listener for the browser's result, and
        /// nothing else ends it while the browser covers the window
        /// (`EngineSetup.cancelsSignIn`, GlintUI): without this, a sign-in
        /// the user walked away from kept both for the rest of the session.
        /// Fifteen minutes is long enough for a password, a second factor
        /// and a reset email, and outlasts Codex's own `Login timed out`
        /// (0.172.0's strings hold the sentence, not its length), so Codex's
        /// ending is the one usually heard. **INFERRED** bound; the owner's
        /// sign-in times a real one (ENGINES §4.9 item 6).
        public var browserSignInTimeout: Duration
        /// What unseen Codex versions taught (`CodexLearn`): the flags and
        /// bundled skills each spawn's `config.toml` switches off, kept per
        /// version so a launch on a version already learned needs no
        /// restart. The App passes `UserDefaultsCodexLearnStore`; the
        /// default forgets with the process.
        public var learnStore: any CodexLearnStore
        /// The bounds the shared core runs on (`EngineTimings`).
        var timings: EngineTimings
        /// The connection's per-call timer (`JSONRPCConnection.Timer`): its
        /// own sleep (`JSONRPCConnection.sleep(for:)`, and why not
        /// `Task.sleep(for:)`), which the tests replace.
        var callTimer: JSONRPCConnection.Timer = { await JSONRPCConnection.sleep(for: $0) }
        /// The clock `refusalHold` is read on; the tests move it.
        var now: @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }
        /// The wall clock a pause is dated by and a model's retirement read
        /// against; the tests set it.
        var date: @Sendable () -> Date = { Date() }
        /// This Glint's build: a pause after a tool in a plain answer holds
        /// until another build, or another Codex (XR-14).
        public var glintBuild: String

        /// G7's bound: how long an interrupt or a turn's end is waited for
        /// before escalating. Unmeasured for Codex (ENGINES §5.2 Q5).
        public var receiptTimeout: Duration {
            get { timings.receiptTimeout }
            set { timings.receiptTimeout = newValue }
        }

        /// Quit: close stdin, wait this long, SIGTERM, wait, SIGKILL (§3.8).
        public var quitGrace: Duration {
            get { timings.quitGrace }
            set { timings.quitGrace = newValue }
        }

        /// A warm process is torn down after this long without a turn (§3.8).
        public var idleTeardown: Duration {
            get { timings.idleTeardown }
            set { timings.idleTeardown = newValue }
        }

        /// Waits before a respawn, by how many times in a row the process has
        /// died (§3.3).
        public var respawnBackoff: [Duration] {
            get { timings.respawnBackoff }
            set { timings.respawnBackoff = newValue }
        }

        var turnWaitTimer: @Sendable (Duration) async -> Void {
            get { timings.turnWaitTimer }
            set { timings.turnWaitTimer = newValue }
        }

        public init(
            paths: CodexRecipe.Paths = .applicationSupport,
            clientVersion: String = Configuration.bundleVersion,
            requestTimeout: Duration = .seconds(10),
            turnStartTimeout: Duration = .seconds(30),
            receiptTimeout: Duration = .seconds(2),
            quitGrace: Duration = .seconds(2),
            statusTimeout: Duration = .seconds(10),
            idleTeardown: Duration = .seconds(30 * 60),
            controlIdleTeardown: Duration = .seconds(60),
            refusalHold: Duration = .seconds(30),
            browserSignInTimeout: Duration = .seconds(15 * 60),
            learnStore: any CodexLearnStore = InMemoryCodexLearnStore(),
            respawnBackoff: [Duration] = [.zero, .milliseconds(500), .seconds(1), .seconds(2), .seconds(4), .seconds(8)]
        ) {
            self.paths = paths
            self.clientVersion = clientVersion
            self.requestTimeout = requestTimeout
            self.turnStartTimeout = turnStartTimeout
            self.statusTimeout = statusTimeout
            self.controlIdleTeardown = controlIdleTeardown
            self.refusalHold = refusalHold
            self.browserSignInTimeout = browserSignInTimeout
            self.learnStore = learnStore
            glintBuild = GlintBuild.current
            timings = EngineTimings(receiptTimeout: receiptTimeout, quitGrace: quitGrace,
                                    idleTeardown: idleTeardown, respawnBackoff: respawnBackoff)
        }

        /// The app's own short version, where there is one.
        public static var bundleVersion: String {
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        }
    }

    let host: any ProcessHost
    let locator: CLILocator
    let shell: LoginShell
    let configuration: Configuration

    /// The chain, the stop epoch, the live turn, the conversation and the
    /// process's lifecycle (`ChainedProcessEngine`). Its `refusal` is set
    /// when the pre-flight or a tripwire fails, and every later turn is
    /// refused with it until a respawned process passes (ARCHITECTURE §3.5).
    var core = EngineCore<TurnState>()
    var session: Session?
    /// The model `warm()` starts its thread on: the server's default until
    /// `preferModel` names one.
    var warmModel = Request.engineDefaultModel
    /// The system prompt `warm()` starts its thread with: Glint's default
    /// until `preferSystemPrompt` names the active voice's.
    var warmSystem = PromptBuilder.systemPrompt()
    /// The meter (`Engine.usageUpdates`).
    nonisolated let usage = UsageBroadcaster()
    public nonisolated var usageUpdates: AsyncStream<UsageSnapshot> { usage.stream() }
    /// What the rate-limit reads and pushes have said; where a rate-limit
    /// error's reset time comes from.
    var rateLimits = CodexUsage()
    /// `model/list`, once read; dropped when the account changes.
    var models: [CodexModel]?
    /// Each live process's connection, by generation, so whatever still
    /// waits on one is failed the moment its process ends.
    var connections: [Int: JSONRPCConnection] = [:]
    /// Waits for a turn's server id — rung 1 of the interrupt cannot name
    /// the turn without it — by turn, then by waiter.
    var serverTurnWaiters: [Int: [Int: CheckedContinuation<Void, Never>]] = [:]
    var serverTurnWaiterCounter = 0
    /// The in-app sign-in under way, browser or device code, if any
    /// (`beginSignIn`).
    var signIn: SignInAttempt?
    var signInCounter = 0
    /// Sign-ins Glint cancelled: their late `account/login/completed` must
    /// not end a newer one.
    var cancelledLogins: Set<String> = []
    /// How many checks a server notification has had run again
    /// (`recheck`), passed or not; the tests wait on it rather than on a
    /// sleep.
    var rechecksRun = 0
    /// How many turns ended with a status Glint does not know after their
    /// text, delivered as done (XR-20); the tests read it.
    var unknownTurnEndings = 0
    /// Codex versions whose restart after a learn still found something to
    /// learn: no spawn on them learns again while this engine lives, so a
    /// version that keeps reporting new flags is refused at once rather than
    /// restarted over and over (§5.1 d).
    var exhaustedLearnVersions: Set<String> = []
    /// What Glint did about the Codex of the last thread that passed: what it
    /// switched off, what it left at Codex's default, what it allowed by
    /// stage. Logged; the tests and the coming Codex watch read it.
    var lastAdaptation: CodexAdaptation?
    /// When the refusal in `core.refusal` was set, for `refusalHold`.
    var refusedAt: ContinuousClock.Instant?
    /// How many turns' ends `logEnd` has written, and what the last one
    /// said; the tests read them rather than the log.
    var loggedTurnEnds = 0
    var lastLoggedTurnEnd: (turn: Int, pid: String, ending: String, timings: [String])?

    var timings: EngineTimings { configuration.timings }
    nonisolated var log: Logger { EngineLog.codex }
    nonisolated var providerName: String { "ChatGPT" }
    nonisolated var processName: String { "codex" }

    /// The production engine: Foundation's `Process`, the user's login shell,
    /// and the ordered binary search of ENGINES §4.1.
    public init(configuration: Configuration = Configuration()) {
        let host = FoundationProcessHost()
        let shell = LoginShell(host: host)
        let probe = CLILocator.FileProbe.real
        self.init(
            host: host,
            locator: CLILocator(loginShell: { name in
                try await shell.lookup(name, isExecutable: probe.isExecutableFile)
            }),
            shell: shell,
            configuration: configuration
        )
    }

    public init(host: any ProcessHost, locator: CLILocator, shell: LoginShell, configuration: Configuration) {
        self.host = host
        self.locator = locator
        self.shell = shell
        self.configuration = configuration
    }

    /// G5's backstop: every stream ends even if its engine does.
    deinit {
        core.turn?.continuation.yield(.error(EngineError(kind: .processDied, message: "The ChatGPT engine went away.")))
        core.turn?.continuation.finish()
        signIn?.continuation.finish()
        usage.finish()
    }

    // MARK: - Engine

    /// Spawns the warm process, runs the pre-flight and starts a thread for
    /// the default system prompt and the preferred model. Sends nothing of
    /// the user's (G4); `thread/start` is answered by the server itself
    /// (**INFERRED** free, ENGINES §5.2 Q4). Silent when it fails: the turn
    /// that follows meets the same failure and reports it.
    public func warm() async {
        let stopEpoch = core.epoch
        await chain { await self.prepareWarm(epoch: stopEpoch) }.value
    }

    public func prepare(for request: Request) async {
        // The act profile is the act session's alone: refused like `start`.
        guard !ReadModeProfileGuard.refuses(request.profile) else { return }
        let stopEpoch = core.epoch
        await chain { await self.prepareUntimed(for: request, epoch: stopEpoch) }.value
    }

    public func start(_ req: Request) -> AsyncThrowingStream<EngineEvent, Error> {
        begin(.first(req))
    }

    public func followUp(_ req: FollowUp) -> AsyncThrowingStream<EngineEvent, Error> {
        begin(.followUp(req))
    }

    // `interrupt()`, `endSession()` and `shutdown()` are the core's
    // (`ChainedProcessEngine`): the ladder with Codex's one protocol rung, a
    // reset that is `resetConversation`'s new thread, and the quit ladder.

    /// The model `warm()` starts its thread on. A live thread on another
    /// model is left alone: the next request names its model and gets a new
    /// thread.
    public func preferModel(_ model: String) async {
        warmModel = model
    }

    /// The system prompt `warm()` starts its thread with, as
    /// `developerInstructions` — the active voice's — so the first turn with
    /// it reuses the warm thread. A live thread is left alone: the next
    /// request names its own system prompt and gets a new thread if it
    /// differs. The refusal re-check keeps Glint's default
    /// (`recheckRefusal`), so no voice reaches a checking thread.
    public func preferSystemPrompt(_ system: String) async {
        warmSystem = system
    }

    /// Whether a turn is live; the tests and the self-test read it.
    public var hasTurnInFlight: Bool { core.turn != nil }

    // MARK: - Settings (M6a)

    /// The locator's search alone: known paths, then the captured `PATH`.
    /// Never `account/read` and never `codex app-server`, which `status()`
    /// would start (`Engine.installation`; D26, D45).
    public func installation() async -> EngineInstallation {
        EngineInstallation(await locator.locate(.codex))
    }

    /// A fresh login-shell capture, which the next status check and spawn use.
    public func refreshEnvironment() async {
        await shell.recapture()
    }

    /// The one `app-server` this engine keeps, while it runs — the warm
    /// conversation's or a control process's: they are the same process,
    /// by purpose (`Session.purpose`), never two at once.
    public func residentProcessIdentifiers() async -> [Int32] {
        guard let session, session.process.isRunning else { return [] }
        return [session.process.processIdentifier]
    }

    /// Whether the live process is the warm one rather than a control
    /// process; `nil` with none. The tests read it rather than wait for a
    /// teardown that must not come.
    var liveProcessIsWarm: Bool? { session.map { $0.purpose == .conversation } }

    /// Whether the conversation's thread runs on `CodexRecipe.testedVersion`;
    /// `nil` with no thread. Logged, never refused (`CodexRecipe.isTested`).
    var threadRunsTestedVersion: Bool? {
        session?.thread.map { CodexRecipe.isTested(cliVersion: $0.cliVersion) }
    }

    // MARK: - The chain's ops

    private func prepareWarm(epoch stopEpoch: Int) async {
        if let session, session.process.isRunning, session.verified, session.thread != nil { return }
        let request = Request(profile: .readOnly, system: warmSystem, user: "",
                              model: Request.engineDefaultModel, effort: .low)
        do {
            try await prepareSession(for: request, epoch: stopEpoch)
        } catch let error as EngineError {
            EngineLog.codex.error("warm failed: \(error.message, privacy: .private)")
            // Not signed in, most often: the process stays only as long as a
            // control process would.
            if let session, session.thread == nil {
                session.purpose = .control
                scheduleControlTeardown(session)
            }
        } catch {
            EngineLog.codex.error("warm failed: \(String(describing: error), privacy: .private)")
        }
    }

    /// `prepare(for:)`'s op. Not while a turn is live: a new thread would end
    /// the conversation under it.
    private func prepareUntimed(for request: Request, epoch stopEpoch: Int) async {
        guard core.turn == nil else { return }
        do {
            try await prepareSession(for: request, epoch: stopEpoch)
        } catch {
            EngineLog.codex.error("prepare failed: \(String(describing: error), privacy: .private)")
        }
    }

    /// `endSession()`'s reset, once the turn it ends has ended: the thread is
    /// dropped, and the next conversation starts a new one. Every way out of
    /// here moves `conversation` on, so a follow-up asked after it is
    /// refused.
    func resetConversation() async {
        core.conversation += 1
        guard let session, session.process.isRunning else { return }
        await dropThread(of: session)
    }

    // MARK: - Turns

    /// What a Codex turn keeps beyond the shared bookkeeping (`LiveTurn`).
    struct TurnState: ProviderTurnState {
        /// The thread it was written to: every event it hears names it.
        var threadID: String?
        /// The server's id for it, from `turn/start`'s answer or the first
        /// event that names it — whichever comes first (m4-architecture
        /// §3.5 case a). `turn/interrupt` needs it.
        var serverTurnID: String?
        /// The last `error` notification the server will not retry: what a
        /// `failed` completion that carries no error of its own failed with.
        var lastError: JSONValue?
        /// The last `thread/tokenUsage/updated` for the turn.
        var usage: Usage?

        // What the log keeps of the turn when it ends (`logEnd`), for the
        // owner's log read (OWNER-CHECKS item 37): timings and schema words,
        // never the text.

        /// When its `turn/start` was handed to the connection.
        var writtenAt: ContinuousClock.Instant?
        /// The process it was written to: kept with the turn, since a turn
        /// its process's death ends outlives that process's connection.
        var pid: Int32?
        var firstDeltaAt: ContinuousClock.Instant?
        /// When `turn/interrupt` was sent for it, if it was.
        var interruptSentAt: ContinuousClock.Instant?
        /// What its process said while it was live, by
        /// `CodexProtocol.censusKey`.
        var heard: [String: Int] = [:]
    }

    var conversationCanContinue: Bool {
        guard let session else { return false }
        return session.process.isRunning && session.verified && session.thread != nil
    }

    /// A follow-up after `account/updated`: the account is asked again, and
    /// the models read again, before it is written (XR-22,
    /// `recheckAfterAccountUpdated`). The conversation is not ended for it:
    /// 0.172.0 sends the notification for the same signed-in account too.
    func prepareFollowUp(epoch stopEpoch: Int) async throws {
        guard let session else { return }
        try await recheckAfterAccountUpdated(on: session, epoch: stopEpoch)
    }

    /// The turn's message, as one `turn/start` on the conversation's thread.
    ///
    /// The core's contract is that this is synchronous, and it is: it marks
    /// the turn written and hands the request to the connection in the same
    /// step, with no suspension since the core found the turn live. The
    /// connection is an actor, so the line itself is written a moment later,
    /// on it — but carrying this turn's id and nothing else's, and nothing
    /// that could follow it onto this process can be written first: a
    /// follow-up, a reset and a respawn all wait for this turn to end, and
    /// it cannot end on this process without the server having read its
    /// `turn/start` — or without the process ending, which closes the
    /// connection under the write (`sendTurnStart`).
    func writeTurn(_ kind: TurnKind, turnID: Int) throws {
        guard let session, session.process.isRunning, session.verified, let thread = session.thread else {
            throw EngineError(kind: .processDied, message: "Codex stopped before the message could be sent.")
        }
        let user = kind.user
        let images = kind.images
        // A screenshot for a model that says it cannot read one: refused
        // here, before anything of the turn is written (`imagesRefusal`).
        if !images.isEmpty, let refusal = imagesRefusal(on: thread) {
            EngineLog.codex.notice("""
            refused turn \(turnID, privacy: .public): \(images.count, privacy: .public) image(s) for a model \
            whose inputModalities lack image
            """)
            throw refusal
        }
        // A first turn carries its effort; `turn/start`'s effort is sticky
        // ("this turn and subsequent turns", the schema), so a follow-up
        // keeps it by sending none.
        var effort: String?
        if case let .first(request) = kind { effort = self.effort(request.effort, on: thread) }
        let params = CodexProtocol.turnStart(threadID: thread.id, text: user, images: images, effort: effort)
        markWritten(kind, generation: session.generation)
        core.turn?.threadID = thread.id
        core.turn?.writtenAt = .now
        core.turn?.pid = session.process.processIdentifier
        let generation = session.generation
        let connection = session.connection
        let version = thread.cliVersion
        Task {
            await self.sendTurnStart(params, on: connection, turnID: turnID, generation: generation, cliVersion: version)
        }
        // Counts only, never the text (CLAUDE.md).
        let imageBytes = images.reduce(0) { $0 + $1.data.count }
        EngineLog.codex.notice("""
        wrote turn \(turnID, privacy: .public) (\(kind.label, privacy: .public), \
        \(user.utf16.count, privacy: .public) UTF-16 units, \(images.count, privacy: .public) image(s) of \
        \(imageBytes, privacy: .public) bytes, effort \(effort ?? "default", privacy: .public)) \
        to thread \(CodexProtocol.loggable(thread.id), privacy: .public) on pid \(session.process.processIdentifier, privacy: .public)
        """)
    }

    /// The refusal for a screenshot on `thread`'s model, or `nil` to send it.
    /// Refused only when `model/list` describes that model and its
    /// `inputModalities` lack `image` (`CodexModel.acceptsImages`). A model
    /// the list does not name — the list unread, or a model it left out — is
    /// not refused: a screenshot Codex cannot use is an error it reports,
    /// while a refusal here would hold back one it could.
    func imagesRefusal(on thread: CodexThread) -> EngineError? {
        let name = thread.serverModel ?? thread.model
        guard let model = models?.first(where: { $0.isNamed(name) }), !model.acceptsImages else { return nil }
        return ImageInputGuard.refusal(model: CodexProtocol.loggable(model.id))
    }

    /// `turn/start`, and what its answer means for the turn.
    ///
    /// XR-21: a `turn/start` refused for its params (`CodexErrors
    /// .isInvalidParams`) that carried the optional `effort` is sent once
    /// more without it — the same turn, on the same thread of the same
    /// process, which the refusal left unstarted — and when Codex accepts
    /// that one, the version is never sent an effort again. A retry refused
    /// too says the effort was not what Codex refused, so nothing is
    /// remembered (R2). Only `turn/start`, only once (`retried`), never a
    /// paste and never anything else. Any other refusal, or a second one,
    /// ends the turn in the changed words.
    private func sendTurnStart(_ params: JSONValue, on connection: JSONRPCConnection, turnID: Int,
                               generation: Int, cliVersion: String?, retried: Bool = false) async
    {
        // Ended, or its process gone, before this ran: nothing of it is sent.
        guard isLive(turnID, generation: generation) else { return }
        let asked = ContinuousClock.now
        let outcome = await connection.call(CodexProtocol.Method.turnStart, params: params,
                                            timeout: configuration.turnStartTimeout)
        // Against `turnStartTimeout` (ENGINES §4.9 item 6).
        EngineLog.codex.notice("""
        turn/start for turn \(turnID, privacy: .public) on pid \(connection.processIdentifier, privacy: .public): \
        \(CodexProtocol.shape(of: outcome), privacy: .public) after \
        \(EngineLog.milliseconds(since: asked), privacy: .public) ms
        """)
        guard isLive(turnID, generation: generation) else {
            if case .success = outcome {
                EngineLog.codex.notice("turn/start for turn \(turnID, privacy: .public) was answered after it ended")
            }
            return
        }
        switch outcome {
        case let .success(result):
            guard let serverTurnID = result["turn"]?.text("id") else {
                // A turn running on the server that Glint cannot name, and so
                // cannot interrupt: the process goes with it.
                end(turnID, with: .error(stopError(.cliChanged("turn/start answered without a turn id"),
                                                   version: cliVersion)))
                await shutdownSession()
                return
            }
            // Accepted without the effort the first was refused with: the
            // effort is what this version refuses (XR-21).
            if retried, let cliVersion { configuration.learnStore.record(.noEffort, forCLIVersion: cliVersion) }
            adopt(serverTurnID, for: turnID)
        case let .failure(.server(error)):
            // Refused: no turn was started, and the process is fine.
            if !retried, CodexErrors.isInvalidParams(error), case var .object(members) = params,
               members.removeValue(forKey: "effort") != nil
            {
                let refusal = error.code
                EngineLog.codex.error("""
                turn/start for turn \(turnID, privacy: .public) was refused for its params (error \(refusal, privacy: .public)); \
                sending it once more without effort, and none again to codex \(CodexProtocol.loggable(cliVersion), privacy: .public) \
                if that one is accepted
                """)
                await sendTurnStart(.object(members), on: connection, turnID: turnID, generation: generation,
                                    cliVersion: cliVersion, retried: true)
                return
            }
            end(turnID, with: .error(CodexErrors.callError(error, method: CodexProtocol.Method.turnStart)))
        case .failure(.timedOut):
            // Not left running: a late acceptance would start a turn nobody
            // is following (m4-architecture §2.4).
            end(turnID, with: .error(EngineError(kind: .processDied,
                                                        message: "Codex did not accept the turn in time.")))
            await shutdownSession()
        case .failure(.writeFailed):
            end(turnID, with: .error(EngineError(kind: .processDied,
                                                        message: "Codex stopped before the message could be sent.")))
            await shutdownSession()
        case let .failure(.malformedResponse(problem)):
            end(turnID, with: .error(stopError(
                .cliChanged("turn/start was answered in a shape Glint cannot read (\(problem.rawValue))"),
                version: cliVersion
            )))
            await shutdownSession()
        case .failure(.notEncodable):
            end(turnID, with: .error(EngineError(kind: .protocolDrift,
                                                        message: "The message could not be encoded.")))
        case .failure(.processEnded), .failure(.cancelled):
            // The process's end ends the turn (`processEnded`).
            break
        }
    }

    /// Whether turn `turnID` is still the live one, written to the live
    /// process of `generation`.
    func isLive(_ turnID: Int, generation: Int) -> Bool {
        guard let current = core.turn, current.id == turnID, current.generation == generation,
              let session, session.generation == generation
        else { return false }
        return true
    }

    /// The server's id for turn `turnID`, adopted once; a second, different
    /// one is drift, and logged.
    func adopt(_ serverTurnID: String, for turnID: Int) {
        guard let current = core.turn, current.id == turnID else { return }
        if let known = current.serverTurnID {
            if known != serverTurnID {
                EngineLog.codex.error("turn \(turnID, privacy: .public) was named by two server ids; keeping the first")
            }
            return
        }
        core.turn?.serverTurnID = serverTurnID
        releaseServerTurnWaiters(of: turnID)
    }

    /// Glint's effort on the thread's model's own scale (`CodexModel.effort`);
    /// nothing — the model's default — when the model is not known, or the
    /// Codex version once refused a `turn/start` for it (XR-21).
    func effort(_ effort: Effort, on thread: CodexThread) -> String? {
        if let version = thread.cliVersion,
           configuration.learnStore.comforts(forCLIVersion: version).contains(.noEffort)
        {
            return nil
        }
        let name = thread.serverModel ?? thread.model
        guard let model = models?.first(where: { $0.isNamed(name) }) else { return nil }
        return CodexModel.effort(effort, supported: model.supportedEfforts)
    }

    // MARK: - The interrupt ladder (ENGINES §3.7)

    /// Rung 1: `turn/interrupt {threadId, turnId}`. The turn's server id may
    /// not be known yet — the answer to `turn/start` can still be on its way
    /// — so it is waited for, within the receipt timeout; without it there
    /// is nothing to name, and the ladder goes on to the process's end.
    func requestInterrupt(_ turnID: Int) async -> Bool {
        guard let current = core.turn, current.id == turnID, let threadID = current.threadID,
              let generation = current.generation
        else { return false }
        let asked = ContinuousClock.now
        let named = current.serverTurnID != nil
        let serverTurnID = await waitForServerTurnID(turnID, within: timings.receiptTimeout)
        if !named {
            // The first of the ladder's two waits on `receiptTimeout`
            // (ENGINES §4.9 item 6).
            EngineLog.codex.notice("""
            interrupting turn \(turnID, privacy: .public): \
            \(serverTurnID == nil ? "no server id came" : "its server id came", privacy: .public) after \
            \(EngineLog.milliseconds(since: asked), privacy: .public) ms
            """)
        }
        guard let serverTurnID, isLive(turnID, generation: generation), let session else { return false }
        let connection = session.connection
        let params = CodexProtocol.turnInterrupt(threadID: threadID, turnID: serverTurnID)
        let timeout = configuration.requestTimeout
        let sent = ContinuousClock.now
        core.turn?.interruptSentAt = sent
        // Not awaited: the ladder waits for the turn's end, not for this
        // answer. Its failure is logged; the ladder escalates regardless.
        Task {
            let outcome = await connection.call(CodexProtocol.Method.turnInterrupt, params: params, timeout: timeout)
            EngineLog.codex.notice("""
            turn/interrupt for turn \(turnID, privacy: .public) on pid \(connection.processIdentifier, privacy: .public): \
            \(CodexProtocol.shape(of: outcome), privacy: .public) after \
            \(EngineLog.milliseconds(since: sent), privacy: .public) ms
            """)
        }
        return true
    }

    /// Rung 2 is SIGINT, which ends a Claude turn; for `app-server` it would
    /// end the whole server (**INFERRED**), which is rung 3 anyway.
    func signalInterrupt() -> Bool { false }

    /// The live turn's server id once known, or `nil` when the wait times
    /// out, the turn ends or its process does — never another turn's.
    func waitForServerTurnID(_ turnID: Int, within timeout: Duration) async -> String? {
        guard let current = core.turn, current.id == turnID else { return nil }
        if let known = current.serverTurnID { return known }
        serverTurnWaiterCounter += 1
        let waiter = serverTurnWaiterCounter
        let timer = timings.turnWaitTimer
        Task { [weak self] in
            await timer(timeout)
            await self?.releaseServerTurnWaiter(waiter, of: turnID)
        }
        await withCheckedContinuation { continuation in
            serverTurnWaiters[turnID, default: [:]][waiter] = continuation
        }
        guard let current = core.turn, current.id == turnID else { return nil }
        return current.serverTurnID
    }

    /// How many waits for a turn's server id are running; the tests wait on
    /// it rather than on a sleep.
    var serverTurnWaiterCount: Int { serverTurnWaiters.values.reduce(0) { $0 + $1.count } }

    private func releaseServerTurnWaiter(_ waiter: Int, of turnID: Int) {
        guard let continuation = serverTurnWaiters[turnID]?.removeValue(forKey: waiter) else { return }
        if serverTurnWaiters[turnID]?.isEmpty == true { serverTurnWaiters[turnID] = nil }
        continuation.resume()
    }

    func releaseServerTurnWaiters(of turnID: Int) {
        for waiter in (serverTurnWaiters.removeValue(forKey: turnID) ?? [:]).values {
            waiter.resume()
        }
    }

    func releaseAllServerTurnWaiters() {
        let all = serverTurnWaiters
        serverTurnWaiters = [:]
        for waiters in all.values {
            for waiter in waiters.values { waiter.resume() }
        }
    }

    /// Ends turn `turnID` — Codex's own `finishTurn`, which also lets go of
    /// whatever waits for its server id.
    func end(_ turnID: Int, with event: EngineEvent) {
        finishTurn(turnID, with: event)
        releaseServerTurnWaiters(of: turnID)
    }

    /// The core's hook for every turn's end — Codex's own, and the ones the
    /// core ends: the interrupt ladder's last rung and a process's death.
    func turnEnding(_ turn: LiveTurn<TurnState>, with event: EngineEvent) {
        logEnd(of: turn, with: event)
    }

    /// A written turn's end, for the owner's log read (OWNER-CHECKS item
    /// 37): how it ended, its timings from the write — against
    /// `turnStartTimeout`, and `receiptTimeout` after an interrupt — and the
    /// census of what its process said meanwhile. Counts and schema words.
    /// A turn never written has nothing to time and is not logged.
    private func logEnd(of turn: LiveTurn<TurnState>, with event: EngineEvent) {
        guard let writtenAt = turn.writtenAt else { return }
        let ending = switch event {
        case .done: "done"
        case let .error(error): "an error (\(error.kind))"
        case .textDelta: "a delta"
        }
        var timings = ["\(EngineLog.milliseconds(since: writtenAt)) ms after it was written"]
        if let firstDelta = turn.firstDeltaAt {
            timings.append("first delta after \(EngineLog.milliseconds(writtenAt.duration(to: firstDelta))) ms")
        }
        if let sent = turn.interruptSentAt {
            timings.append("\(EngineLog.milliseconds(since: sent)) ms after turn/interrupt was sent")
        }
        let pid = turn.pid.map(String.init) ?? "?"
        let heard = turn.heard.sorted { $0.key < $1.key }.map { "\($0.key) ×\($0.value)" }.joined(separator: ", ")
        loggedTurnEnds += 1
        lastLoggedTurnEnd = (turn.id, pid, ending, timings)
        EngineLog.codex.notice("""
        turn \(turn.id, privacy: .public) on pid \(pid, privacy: .public) ended \(ending, privacy: .public): \
        \(timings.joined(separator: "; "), privacy: .public); heard \(heard.isEmpty ? "nothing" : heard, privacy: .public)
        """)
    }
}
