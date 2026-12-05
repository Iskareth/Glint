//  ClaudeCodeEngine.swift — the official `claude` CLI, behind `Engine`.
//
//  ENGINES §3 is the recipe and ARCHITECTURE §3.4 the guarantees (G1–G12);
//  this file implements them and repeats neither. What it adds is one
//  measured improvement to the order of things, and one rule of its own:
//
//  **The invariants are checked before any user text is sent — where the CLI
//  allows it.** ARCHITECTURE §3.5 says the first message of a process is
//  unavoidably sent before `system/init` can be checked, because the CLI boots
//  silently until it gets one. But a *local* command also makes it boot: the
//  M0 captures show `/clear` and `/model` answered with an `init` and a
//  `result` carrying `local_command`, `num_turns: 0` and `duration_api_ms: 0`
//  — no model turn, no quota (ENGINES §4a L7, §5.1 Q11). So every spawn first
//  sends `/clear` — on a fresh process a reset of nothing — checks the `init`
//  it provokes, and only then sends anything of the user's. That `/clear`
//  produces an `init` was measured mid-session on 2.1.278 and, as the *first*
//  message on a fresh process, on 2.1.323 — signed out with an empty
//  `CLAUDE_CONFIG_DIR` too (ENGINES §4f, §3.13; 2026-11-17). If no `init`
//  comes, Claude answers stop before anything of the user's is written (the
//  2026-11-29 fix round's READ-2b, replacing §3.5's fallback); the buffering
//  of §3.5 stays as the backstop: nothing reaches the consumer from a turn
//  whose `init` has not passed.
//
//  `/config thinking=false` (§3.3) is the other fixed command, and its answer
//  has **never been measured** (§4a L3). So it is not the pre-flight: it is
//  dropped the moment it is refused, reaches the model or goes unanswered.
//  Every verdict but a plain timeout is kept per CLI version by
//  `ThinkingVerdictStore`, so a model turn is spent finding out once per
//  version — where the pre-flight names the version before the try (Q10).
//
//  **Everything that changes the process or its conversation runs on one
//  chain, one at a time, in the order asked** (ARCHITECTURE §3.4 G7), and
//  `shutdown()` bumps a **stop epoch** instead of queueing. Both, with the turn
//  bookkeeping, the interrupt ladder and the process's lifecycle, are shared
//  with every CLI-backed engine and live in `ChainedProcessEngine` (Core/);
//  this file supplies Claude's hooks — the spawn and its pre-flight, the write
//  of a stream-json message, `/clear`, the control-request interrupt and
//  SIGINT — and everything stream-json says. So a turn can never be written
//  into an unanswered `/clear` or `/config`, and two spawns can never overlap.

import Foundation
import GlintCore
import os

/// Where the verdict on `/config thinking=false` outlives the app run, keyed
/// by CLI version. Until ENGINES §4a L3 is measured, the first try may cost a
/// model turn; kept here, that is one try per CLI version rather than one per
/// launch — where the pre-flight's `init` names the version before the try
/// (ENGINES §5.1 Q10). A verdict is a preference about a CLI, never a prompt
/// or a result (PLAN §4.10), so the App may keep it in `UserDefaults`.
public protocol ThinkingVerdictStore: Sendable {
    /// `true`: answered locally, so it is sent after every `/clear`. `false`:
    /// refused, or answered by the model — never sent. `nil`: never decided on
    /// this version; a try that went unanswered decides nothing.
    func verdict(forCLIVersion version: String) -> Bool?
    func record(applies: Bool, forCLIVersion version: String)
}

/// The default store: it forgets with the process, so an engine built without
/// the App's store tries once per app run.
public final class InMemoryThinkingVerdictStore: ThinkingVerdictStore, @unchecked Sendable {
    private let lock = NSLock()
    private var verdicts: [String: Bool] = [:]

    public init() {}

    public func verdict(forCLIVersion version: String) -> Bool? {
        lock.withLock { verdicts[version] }
    }

    public func record(applies: Bool, forCLIVersion version: String) {
        lock.withLock { verdicts[version] = applies }
    }
}

public actor ClaudeCodeEngine: Engine, ChainedProcessEngine {
    public nonisolated let id: EngineID = .claude

    public struct Configuration: Sendable {
        public var paths: ClaudeRecipe.Paths
        /// What `warm()` spawns with, before any request has said otherwise.
        public var defaultSettings: ClaudeRecipe.Settings
        /// How long `/clear` may take to answer — measured at 13 ms (§4a L7).
        public var commandTimeout: Duration
        /// How long `/config thinking=false` may take. Short: its answer is
        /// unmeasured, and a command that does not answer locally in this
        /// long is not one worth waiting for on every spawn.
        public var settingTimeout: Duration
        public var statusTimeout: Duration
        /// The thinking setting's verdict per CLI version (ENGINES §3.3).
        public var thinkingVerdicts: any ThinkingVerdictStore
        /// The built-in plugins learned per CLI version, which every spawn
        /// turns off beside the measured three (ENGINES §3.4, §4f).
        public var builtInPlugins: any BuiltInPluginStore
        /// Everything else read mode learned about each Claude Code version
        /// (`ClaudeLearnStore`, ENGINES §4.12): the leftover tools
        /// `--disallowedTools` turns off, the names a respawn could not
        /// remove, the comfort flags a version refused, the versions seen,
        /// and the pause after a tool in a plain answer.
        public var learnStore: any ClaudeLearnStore
        /// This Glint's build: a pause after a tool in a plain answer holds
        /// until another build, or another Claude Code (CR-16, §5.4).
        public var glintBuild: String
        /// The versions this build was verified on, for a stop's words only
        /// (`ClaudeRecipe.verifiedVersions`, EP-2).
        public var verifiedVersions: [String]
        /// Whether Claude Code's managed settings are on this Mac (CR-17): a
        /// hook's line is then their accepted residue (THREAT-MODEL T26),
        /// logged and not refused. By presence, `lstat` only
        /// (`ActRules.managedPolicyOnThisMac`).
        public var managedPolicyPresent: @Sendable () -> Bool
        /// The wall clock a pause is dated by; the tests set it.
        var date: @Sendable () -> Date = { Date() }
        /// The bounds the shared core runs on (`EngineTimings`).
        var timings: EngineTimings

        /// G7's bound: how long an interrupt or a turn's end is waited for
        /// before escalating (ENGINES §3.7 — the receipt measured at 1–13 ms).
        public var receiptTimeout: Duration {
            get { timings.receiptTimeout }
            set { timings.receiptTimeout = newValue }
        }

        /// Quit: close stdin, wait this long, SIGTERM, wait, SIGKILL (§3.8).
        public var quitGrace: Duration {
            get { timings.quitGrace }
            set { timings.quitGrace = newValue }
        }

        /// Warm processes are torn down after this long without a turn (§3.8).
        public var idleTeardown: Duration {
            get { timings.idleTeardown }
            set { timings.idleTeardown = newValue }
        }

        /// Waits before a respawn, by how many times in a row the process has
        /// died (§3.3: "re-spawn on exit with exponential backoff").
        public var respawnBackoff: [Duration] {
            get { timings.respawnBackoff }
            set { timings.respawnBackoff = newValue }
        }

        /// How a wait on a turn's end times out (`EngineTimings.turnWaitTimer`).
        var turnWaitTimer: @Sendable (Duration) async -> Void {
            get { timings.turnWaitTimer }
            set { timings.turnWaitTimer = newValue }
        }

        public init(
            paths: ClaudeRecipe.Paths = .applicationSupport,
            defaultSettings: ClaudeRecipe.Settings = .init(),
            commandTimeout: Duration = .seconds(10),
            settingTimeout: Duration = .seconds(3),
            receiptTimeout: Duration = .seconds(1),
            quitGrace: Duration = .seconds(2),
            statusTimeout: Duration = .seconds(10),
            idleTeardown: Duration = .seconds(30 * 60),
            respawnBackoff: [Duration] = [.zero, .milliseconds(500), .seconds(1), .seconds(2), .seconds(4), .seconds(8)],
            thinkingVerdicts: any ThinkingVerdictStore = InMemoryThinkingVerdictStore(),
            builtInPlugins: any BuiltInPluginStore = InMemoryBuiltInPluginStore(),
            learnStore: any ClaudeLearnStore = InMemoryClaudeLearnStore()
        ) {
            self.paths = paths
            self.defaultSettings = defaultSettings
            self.commandTimeout = commandTimeout
            self.settingTimeout = settingTimeout
            self.statusTimeout = statusTimeout
            self.thinkingVerdicts = thinkingVerdicts
            self.builtInPlugins = builtInPlugins
            self.learnStore = learnStore
            glintBuild = GlintBuild.current
            verifiedVersions = ClaudeRecipe.verifiedVersions
            managedPolicyPresent = { ActRules.managedPolicyOnThisMac() }
            timings = EngineTimings(receiptTimeout: receiptTimeout, quitGrace: quitGrace,
                                    idleTeardown: idleTeardown, respawnBackoff: respawnBackoff)
        }
    }

    private let host: any ProcessHost
    private let locator: CLILocator
    private let shell: LoginShell
    private let configuration: Configuration

    /// The chain, the stop epoch, the live turn, the conversation and the
    /// process's lifecycle (`ChainedProcessEngine`). Its `refusal` is set
    /// when an `init` fails G1: every later turn is refused with it until a
    /// respawned process produces an `init` that passes (ARCHITECTURE §3.5).
    var core = EngineCore<TurnState>()
    var session: Session?
    /// What `warm()` spawns with: the configured default, until the user's
    /// model choice arrives through `preferModel`.
    private var warmSettings: ClaudeRecipe.Settings
    /// The system prompt `warm()` writes to `system.md` before it spawns:
    /// Glint's default, until the active voice's arrives through
    /// `preferSystemPrompt`.
    private(set) var warmSystem = PromptBuilder.systemPrompt()
    /// The last `rate_limit_event`: where a reset time comes from (§3.11).
    private var lastRateLimit: RateLimitEvent?
    /// How many turns' ends `logEnd` has written, and what the last one
    /// said; the tests read them rather than the log.
    private(set) var loggedTurnEnds = 0
    private(set) var lastLoggedTurnEnd: (turn: Int, pid: String, ending: String, timings: [String])?
    /// How many confirmed resets `logReset` has written, and what the last
    /// one said; the tests read them rather than the log.
    private(set) var loggedResets = 0
    private(set) var lastLoggedReset: (pid: String, milliseconds: Int64)?
    /// The meter (`Engine.usageUpdates`): one snapshot per `rate_limit_event`,
    /// each consumer with a stream of its own that starts at the newest.
    private nonisolated let usage = UsageBroadcaster()
    public nonisolated var usageUpdates: AsyncStream<UsageSnapshot> { usage.stream() }
    /// The one command in flight, and the process it was written to.
    private var pendingCommand: (id: Int, generation: Int,
                                 continuation: CheckedContinuation<ClaudeRecipe.CommandAnswer, Never>)?
    private var commandCounter = 0
    /// Whether the model began answering the command in flight before its
    /// `result`. A timeout then is a model turn that outlasted it, not a
    /// local answer that came late.
    private var commandReachedModel = false

    /// Whether `/config thinking=false` is worth sending on this CLI. Its
    /// answer is unmeasured (ENGINES §4a L3), so the first try decides for
    /// the rest of the app run: answered locally, it is re-sent after every
    /// `/clear`; refused, sent to the model, or unanswered, it never is again
    /// — a setting is not worth a model turn on every spawn, nor a stall. The
    /// first three are facts about the CLI, kept for its version through
    /// `ThinkingVerdictStore`; an unanswered try is not (`applyThinkingSetting`).
    enum ThinkingSetting { case untried, applies, unavailable }
    private(set) var thinkingSetting = ThinkingSetting.untried

    /// The process whose pre-flight `/clear` is being answered while its
    /// spawn may still respawn once to switch off what its `init` taught
    /// (ENGINES §3.4, §4.12; the resilience design's §5.1). Only that `init`
    /// may be learned from; any other is judged as G1 always judged it.
    private var learningGeneration: Int?
    /// The process whose pre-flight `/clear` is being answered, learning or
    /// not: its `init` is the one a version marked `clearNotLocal` is ended
    /// at (CR-6), and a model answering its `/clear` ends it at once.
    private var preflightGeneration: Int?
    /// What that pre-flight's `init` taught — built-in plugins and leftover
    /// built-in tools, all of one report: the process is ended, the spawn
    /// reads this and respawns once with them off. Never a reason to send.
    private var pendingLearn: (generation: Int, version: String, tools: [String], plugins: [String])?
    /// How many pre-flight `init`s taught something, and how many times a
    /// spawn respawned to switch it off; the tests and the Claude Code watch
    /// read them rather than the log. (Named for the built-in plugins they
    /// first counted; since lane A they count leftover tools too.)
    private(set) var builtInListings = 0
    private(set) var builtInRespawns = 0
    /// The leftover tools learned, and the comfort flags dropped, in this
    /// engine's life — what the Claude Code watch reports as "Glint adapted".
    private(set) var learnedToolsThisRun: [String] = []
    private(set) var comfortsDroppedThisRun = ClaudeComforts()
    /// Lines skipped as harmless (CR-8): not JSON, no `type`, a response Glint
    /// did not ask for. Counted, logged by length only.
    private(set) var toleratedLines = 0
    /// Lines of the running pre-flight that could have been its `init` and
    /// were not judged as one: a line CR-8 skips, one the framer or the
    /// decoder could not read, a `system` line of a subtype Glint does not
    /// know, a top-level type it does not know (the fix round's READ-1 and
    /// READ-2). Beside a passing `init` they are strays; with none, one of
    /// them may have been it, so the spawn stops before anything of the
    /// user's is written (`spawn`). Reset by each pre-flight.
    private(set) var preflightUnjudgedLines = 0
    /// Hook lines seen with Claude Code's managed settings on this Mac
    /// (CR-17): their residue, logged and turned amber, never refused.
    private(set) var hookLinesUnderManagedSettings = 0
    /// Why the last `warm()` left no process, or `nil` when it left one: what
    /// a warm otherwise swallows (a turn meets the same failure and reports
    /// it). Kept for the Claude Code watch, which runs `warm()` against each
    /// new Claude Code release and names the refusal (ENGINES §3.13); the
    /// app never reads it.
    private(set) var lastWarmFailure: EngineError?

    var timings: EngineTimings { configuration.timings }
    nonisolated var log: Logger { EngineLog.claude }
    nonisolated var providerName: String { "Claude" }
    nonisolated var processName: String { "claude" }

    /// The production engine: Foundation's `Process`, the user's login shell,
    /// and the ordered binary search of ENGINES §3.1.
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
        warmSettings = configuration.defaultSettings
    }

    /// G5's backstop: a stream must end even if its engine does — the meter's
    /// too, so its consumer is not left waiting on an engine that has gone.
    deinit {
        core.turn?.continuation.yield(.error(EngineError(kind: .processDied, message: "The Claude engine went away.")))
        core.turn?.continuation.finish()
        usage.finish()
    }

    // MARK: - Engine

    public func status() async -> EngineStatus {
        let located: CLILocator.Located
        switch await locator.locate(.claude) {
        case let .success(found): located = found
        case let .failure(failure): return failure.engineStatus
        }
        let captured = await shell.environment()
        do {
            try FileManager.default.createDirectory(at: configuration.paths.workingDirectory,
                                                    withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let result = try await host.run(
                ClaudeRecipe.authStatus(executable: located.url, paths: configuration.paths, captured: captured),
                timeout: configuration.statusTimeout
            )
            return ClaudeAuthStatus.status(from: result.output, exitStatus: result.status)
        } catch {
            EngineLog.claude.error("claude auth status did not answer: \(String(describing: error), privacy: .public)")
            return .error("claude auth status did not answer.")
        }
    }

    /// Spawns the warm process and runs the pre-flight: `/clear`, then the
    /// thinking setting. Sends nothing of the user's (G4). Not always free:
    /// until ENGINES §4a L3 is measured, the first try of `/config
    /// thinking=false` may cost one model turn — once per app run, never per
    /// wake; with a `ThinkingVerdictStore` that outlives the run, once per CLI
    /// version, where the pre-flight's `init` names the version (Q10).
    /// Queued behind whatever is already on the chain, and returns once its
    /// own spawn is done.
    public func warm() async {
        let stopEpoch = core.epoch
        await chain { await self.prepareWarm(epoch: stopEpoch) }.value
    }

    public func prepare(for request: Request) async {
        // Readying for the act profile would tear the warm process down and
        // spawn the Read recipe for it: refused like `start` (P10).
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
    // (`ChainedProcessEngine`): the ladder with Claude's two rungs, a reset
    // that is `resetConversation`'s `/clear`, and the quit ladder — a
    // pre-flight it interrupts is abandoned rather than read as an
    // unanswered setting.

    public func listModels() async -> [ModelInfo] {
        // PLAN §3.6: Sonnet 5 is the measured default and both the fastest and
        // the best on this recipe; Haiku is never offered as "fast". Every
        // current Claude model reads images (DOC, ENGINES §4b I9), so all
        // three aliases take a screenshot; whether the CLI passes one through
        // on Glint's recipe is the owner's live check (I2).
        [
            ModelInfo(id: "sonnet", displayName: "Sonnet", isDefault: true, acceptsImages: true),
            ModelInfo(id: "opus", displayName: "Opus", isDefault: false, acceptsImages: true),
            ModelInfo(id: "haiku", displayName: "Haiku", isDefault: false, acceptsImages: true),
        ]
    }

    /// The model `warm()` spawns with. Naming the engine's own choice puts
    /// back the configured default: stored as it is, the empty model would
    /// reach `--model` on the next warm spawn.
    public func preferModel(_ model: String) async {
        warmSettings.model = model == Request.engineDefaultModel ? configuration.defaultSettings.model : model
    }

    /// The effort `warm()` spawns with (M10a). A live process on another
    /// effort is left alone: the next first turn carries its own, and a
    /// different one respawns there, before the turn and between
    /// conversations (`prepareSession`) — never under a follow-up.
    public func preferEffort(_ effort: Effort) async {
        warmSettings.effort = effort
    }

    /// The system prompt `warm()` spawns with — the active voice's — so the
    /// first turn with it needs no `/clear`. A live process is left alone:
    /// the next request carries its own system prompt and changes it there.
    public func preferSystemPrompt(_ system: String) async {
        warmSystem = system
    }

    /// Whether a turn is live; the tests and the self-test read it.
    public var hasTurnInFlight: Bool { core.turn != nil }

    // MARK: - Settings (M6a)

    /// The locator's search alone: known paths, then the captured `PATH`.
    /// Never `claude auth status`, never a spawn (`Engine.installation`).
    public func installation() async -> EngineInstallation {
        EngineInstallation(await locator.locate(.claude))
    }

    /// A fresh login-shell capture, which the next status check and spawn use.
    public func refreshEnvironment() async {
        await shell.recapture()
    }

    /// The warm session's pid while it runs.
    public func residentProcessIdentifiers() async -> [Int32] {
        guard let session, session.process.isRunning else { return [] }
        return [session.process.processIdentifier]
    }

    // MARK: - The chain's ops

    private func prepareWarm(epoch stopEpoch: Int) async {
        // A live process is warm whatever its settings: a request for others
        // respawns it then (`preferModel`'s contract).
        if let session, session.process.isRunning { return }
        do {
            try await spawn(warmSettings, system: warmSystem, epoch: stopEpoch)
            lastWarmFailure = nil
        } catch {
            // Reported when a turn is attempted; a warm that fails is silent.
            EngineLog.claude.error("warm failed: \(String(describing: error), privacy: .public)")
            lastWarmFailure = error as? EngineError
                ?? EngineError(kind: .processDied, message: "Claude could not be started: \(error)")
        }
    }

    /// `prepare(for:)`'s op. Not while a turn is live: readying for another
    /// request could reset the conversation under it.
    private func prepareUntimed(for request: Request, epoch stopEpoch: Int) async {
        guard core.turn == nil else { return }
        do {
            try await prepareSession(for: request, epoch: stopEpoch)
        } catch {
            // The turn that follows meets the same failure and reports it.
            EngineLog.claude.error("prepare failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// `endSession()`'s reset, once the turn it ends has ended: `/clear`.
    /// Every way out of here moves `conversation` on — a confirmed `/clear`
    /// or the process's end — so a follow-up asked after it is refused.
    func resetConversation() async {
        guard let session, session.process.isRunning else { return }
        if freshProcessPerConversation(session) {
            // CR-7: this version's reset brings no `init`, so each
            // conversation has its own process, whose pre-flight `init` is
            // checked before anything of the user's.
            await shutdownSession()
            return
        }
        let pid = session.process.processIdentifier
        let asked = ContinuousClock.now
        switch await clearConversation() {
        case .local:
            if resetBroughtNoInit(session) {
                await shutdownSession()
                return
            }
            logReset(pid: pid, since: asked)
        case .abandoned:
            return
        case .refused, .modelTurn, .unanswered:
            EngineLog.claude.error("/clear was not confirmed; ending the process so the reset is certain")
            await shutdownSession()
            return
        }
        // Whatever the setting does, the conversation is reset; a process it
        // costs is respawned by the next turn.
        _ = await applyThinkingSetting()
    }

    /// Whether `session`'s version gets a process per conversation (CR-7).
    private func freshProcessPerConversation(_ session: Session) -> Bool {
        guard let version = session.cliVersion else { return false }
        return configuration.learnStore.learned(forCLIVersion: version).marks.contains(.freshProcessPerConversation)
    }

    /// A reset's `/clear` answered locally with no `init` after it (CR-7):
    /// the next turn's report could only be checked after the user's text
    /// was written. The version is marked, so from now on each conversation
    /// gets its own process; this one is ended by the caller. Whether it was.
    private func resetBroughtNoInit(_ session: Session) -> Bool {
        guard self.session === session, session.verified == nil else { return false }
        if let version = session.cliVersion {
            configuration.learnStore.record(ClaudeLearned(marks: .freshProcessPerConversation), forCLIVersion: version)
        }
        EngineLog.claude.error("""
        claude \(session.cliVersion ?? "?", privacy: .public)'s /clear brought no init; from now on each \
        conversation on it gets its own process
        """)
        return true
    }

    /// A confirmed reset, for the owner's log read (OWNER-CHECKS items 94, 95
    /// and 98): `endSession()`'s `/clear` — the reset that ends a popover
    /// session's conversation (G7) — answered by the CLI itself, and how long
    /// the answer took. The spawn's pre-flight `/clear` and a system-prompt
    /// change's are not logged here; neither is what those items read.
    /// Counts only.
    private func logReset(pid: Int32, since asked: ContinuousClock.Instant) {
        let elapsed = EngineLog.milliseconds(since: asked)
        loggedResets += 1
        lastLoggedReset = ("\(pid)", elapsed)
        EngineLog.claude.notice("""
        conversation reset on pid \(pid, privacy: .public): /clear answered locally after \
        \(elapsed, privacy: .public) ms
        """)
    }

    // MARK: - Turns

    /// What a Claude turn keeps beyond the shared bookkeeping (`LiveTurn`).
    struct TurnState: ProviderTurnState {
        /// Deltas held until this conversation's `init` has passed G1.
        var buffered: [String] = []
        var forwardedText = false
        var lastRetry: APIRetryEvent?

        // What the log keeps of the turn when it ends (`logEnd`), for the
        // owner's log read (OWNER-CHECKS item 89): timings, never the text.

        /// When its message was handed to the process's stdin writer.
        var writtenAt: ContinuousClock.Instant?
        /// The process it was written to.
        var pid: Int32?
        /// When its first text arrived — held for the `init` check or not.
        var firstDeltaAt: ContinuousClock.Instant?
    }

    var conversationCanContinue: Bool { session?.process.isRunning == true }

    /// The turn's message, as one stream-json user message: the text alone,
    /// or the screenshots in front of it (`StreamJSONOutbound`). Every Claude
    /// model Glint offers reads images (`listModels`), so none is refused
    /// here.
    ///
    /// Handed to the process's stdin writer, never written on the actor
    /// (`RunningProcess.enqueue`): with a screenshot it is a line of
    /// megabytes, and an interrupt or a shutdown must not wait for a reader
    /// to take all of it.
    func writeTurn(_ kind: TurnKind, turnID: Int) throws {
        guard let session, session.process.isRunning else {
            throw EngineError(kind: .processDied, message: "Claude stopped before the message could be sent.")
        }
        let user = kind.user
        let images = kind.images
        guard let line = StreamJSONOutbound.userMessage(user, images: images) else {
            // Glint's own envelope, not the CLI's protocol: a Glint-side bug,
            // which `.invariantFailed` is for (EngineError.Kind).
            throw EngineError(kind: .invariantFailed, message: "The message could not be encoded.")
        }
        let generation = session.generation
        let pid = session.process.processIdentifier
        let bytes = line.utf8.count
        let handedOver = ContinuousClock.now
        // The start-up window closes before any line of the user's (CR-12a):
        // what stderr says from here is never kept.
        session.process.closeStartupWindow()
        markWritten(kind, generation: generation)
        core.turn?.writtenAt = handedOver
        core.turn?.pid = pid
        let atOnce = session.process.handOver(line) { [weak self] outcome in
            if outcome.isWritten {
                // The stdin write time of a screenshot's line, for the
                // owner's log read (OWNER-CHECKS, lane E). Counts only.
                EngineLog.claude.notice("""
                turn \(turnID, privacy: .public)'s message (\(bytes, privacy: .public) bytes) was in pid \
                \(pid, privacy: .public)'s stdin \(EngineLog.milliseconds(since: handedOver), privacy: .public) ms \
                after it was handed over
                """)
            } else {
                Task { await self?.turnMessageLost(turnID, generation: generation) }
            }
        }
        if let atOnce, !atOnce.isWritten {
            throw EngineError(kind: .processDied, message: "Claude stopped before the message could be sent.")
        }
        // Counts only, never the text (CLAUDE.md). With the spawn and
        // `init` lines it is what settles ENGINES §5.1 Q10 from the log:
        // an `init` logged before the first of these means the pre-flight
        // checked it before anything of the user's was sent.
        let imageBytes = images.reduce(0) { $0 + $1.data.count }
        EngineLog.claude.notice("""
        wrote turn \(turnID, privacy: .public) (\(kind.label, privacy: .public), \
        \(user.utf16.count, privacy: .public) UTF-16 units, \(images.count, privacy: .public) image(s) of \
        \(imageBytes, privacy: .public) bytes) to pid \(pid, privacy: .public)
        """)
    }

    /// The core's hook for every turn's end — the `result`'s, a refusal's,
    /// the interrupt ladder's last rung and a process's death.
    func turnEnding(_ turn: LiveTurn<TurnState>, with event: EngineEvent) {
        logEnd(of: turn, with: event)
    }

    /// A written turn's end, for the owner's log read: how it ended, its time
    /// from the write and, when text came, `first delta after N ms` — the
    /// first word's time OWNER-CHECKS item 89 compares with a voice and without,
    /// as Codex's `logEnd` gives it on ChatGPT. Counts and words of Glint's
    /// own, never the text. A turn never written has nothing to time.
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
        let pid = turn.pid.map(String.init) ?? "?"
        loggedTurnEnds += 1
        lastLoggedTurnEnd = (turn.id, pid, ending, timings)
        EngineLog.claude.notice("""
        turn \(turn.id, privacy: .public) on pid \(pid, privacy: .public) ended \(ending, privacy: .public): \
        \(timings.joined(separator: "; "), privacy: .public)
        """)
    }

    /// Rung 1: the measured path — a control request, answered in 1–13 ms and
    /// followed by a `result` with no `result` field (ENGINES §3.7, L6) —
    /// where the `init` advertises the receipt. Handed to the stdin writer
    /// behind the turn's own message, never ahead of it: the CLI reads the
    /// turn, then its interrupt (`SerialLineWriter`). A message still going
    /// in holds it too, and the ladder escalates on its own timers.
    func requestInterrupt(_: Int) -> Bool {
        guard let session, session.verified?.advertises(ControlRequest.receiptCapability) == true,
              let line = StreamJSONOutbound.controlRequest(ControlRequest(subtype: .interrupt))
        else { return false }
        session.process.enqueue(line) { _ in }
        return true
    }

    /// Rung 2: SIGINT ends a Claude turn and leaves the process (§3.7).
    func signalInterrupt() -> Bool {
        session?.process.send(.interrupt)
        return true
    }

    // MARK: - The process

    final class Session: ProcessSession {
        let settings: ClaudeRecipe.Settings
        var system: String
        var parser = StreamJSONParser()
        /// The `init` of the current conversation, once it has passed G1.
        var verified: InitEvent?
        /// The version the last `init` on this process named, passing or not:
        /// what a stop on it is worded by and a pause is keyed to.
        var cliVersion: String?
        /// What this spawn switched off (`--disallowedTools`,
        /// `enabledPlugins`): a name the `init` still lists among them is
        /// one the switch does not remove (§5.1 d).
        let switchedOffTools: Set<String>
        let switchedOffPlugins: Set<String>

        init(generation: Int, process: any RunningProcess, settings: ClaudeRecipe.Settings, system: String,
             switchedOffTools: Set<String> = [], switchedOffPlugins: Set<String> = [])
        {
            self.settings = settings
            self.system = system
            self.switchedOffTools = switchedOffTools
            self.switchedOffPlugins = switchedOffPlugins
            super.init(generation: generation, process: process)
        }
    }

    func prepareSession(for request: Request, epoch stopEpoch: Int) async throws {
        // The engine's own choice is the model `warm()` spawns with — a
        // request that names none runs on it, in the warm process when that
        // is what is running.
        let model = request.model == Request.engineDefaultModel ? warmSettings.model : request.model
        let settings = ClaudeRecipe.Settings(profile: request.profile, model: model, effort: request.effort)
        if let session, session.process.isRunning, session.settings != settings {
            // Profile, model and effort are spawn arguments. A profile change is
            // always a respawn; whether a model or effort change could be a
            // `/clear` is unmeasured (ARCHITECTURE §3.3), and a respawn is the
            // answer that cannot be wrong.
            await shutdownSession()
        }
        if let session, session.process.isRunning {
            if session.system != request.system {
                try await changeSystemPrompt(to: request.system, settings: settings, epoch: stopEpoch)
            }
        } else {
            try await spawn(settings, system: request.system, epoch: stopEpoch)
        }
    }

    /// Spawns, runs the pre-flight and the thinking setting. `mayLearn`: the
    /// pre-flight's `init` may still turn this into **one** respawn with what
    /// it taught switched off — built-in plugins and leftover built-in tools,
    /// all of one report (ENGINES §3.4, §4.12; the design's §5.1) — false on
    /// that respawn and everything it spawns, so a spawn respawns for it at
    /// most once. `dropped`: comfort flags left out beside those the last
    /// version seen refused (CR-12b); `mayDrop`: a start-up death that names
    /// only comfort flags may still turn this into one respawn without them.
    private func spawn(_ settings: ClaudeRecipe.Settings, system: String, epoch stopEpoch: Int,
                       mayLearn: Bool = true, dropped extra: ClaudeComforts = [], mayDrop: Bool = true) async throws
    {
        try await waitBeforeSpawning(epoch: stopEpoch)
        let located: CLILocator.Located
        switch await locator.locate(.claude) {
        case let .success(found): located = found
        case let .failure(failure):
            switch failure {
            case .loginShellTimedOut, .loginShellFailed:
                // The CLI may be on a PATH only the login shell knows; the
                // shell did not answer, which is not "not installed" (ENGINES
                // §3.2). The status's own sentence is the message.
                let message = if case let .error(text) = failure.engineStatus { text } else { "\(failure)" }
                throw EngineError(kind: .shellUnavailable, message: message)
            case .notFound, .loginShellNotWired:
                throw EngineError(kind: .notInstalled, message: String(describing: failure))
            }
        }
        try stillWanted(stopEpoch)
        let captured = await shell.environment()
        try stillWanted(stopEpoch)
        try ClaudeRecipe.prepare(configuration.paths, systemPrompt: system)
        let store = configuration.learnStore
        // The measured built-ins and every one learned since (ENGINES §4f),
        // every leftover tool learned on any version — a spawn does not know
        // its version until its `init` names it — and the comfort flags the
        // last version seen refused (CR-12b).
        let disabled = ClaudeBuiltInPlugins.disabled(learned: configuration.builtInPlugins.learned())
        let tools = store.allLearnedTools()
        let comforts = (store.versions().lastSeen.map { store.comforts(forCLIVersion: $0) } ?? []).union(extra)
        let spec = ClaudeRecipe.spawn(settings, executable: located.url, paths: configuration.paths,
                                      captured: captured, disabledPlugins: disabled, disallowedTools: tools,
                                      comforts: comforts)
        let process: any RunningProcess
        do {
            process = try host.launch(spec)
        } catch {
            throw EngineError(kind: .notInstalled, message: "claude could not be started: \(error)")
        }
        let session = installSession {
            Session(generation: $0, process: process, settings: settings, system: system,
                    switchedOffTools: Set(tools), switchedOffPlugins: Set(disabled))
        }
        EngineLog.claude.notice("""
        spawned claude (\(located.source.rawValue, privacy: .public)) pid \(process.processIdentifier, privacy: .public) \
        model \(settings.model, privacy: .public) effort \(settings.effort.rawValue, privacy: .public), \
        \(disabled.count, privacy: .public) built-in plugin(s) and \(tools.count, privacy: .public) built-in tool(s) \
        turned off\(comforts.isEmpty ? "" : ", without " + comforts.storedWords.joined(separator: ","), privacy: .public)
        """)
        // The pre-flight: `/clear`, measured to be answered by the CLI itself,
        // so its `init` is checked before anything of the user's is written,
        // at no cost — where the CLI sends one (file header). Its `init` alone
        // may be learned from (`handleInit`), and only while this spawn may
        // still respawn for it.
        learningGeneration = mayLearn ? session.generation : nil
        preflightGeneration = session.generation
        pendingLearn = nil
        preflightUnjudgedLines = 0
        let preflight = await clearConversation()
        learningGeneration = nil
        preflightGeneration = nil
        let learned = pendingLearn.flatMap { $0.generation == session.generation ? $0 : nil }
        pendingLearn = nil
        if let learned {
            // The `init` listed what one respawn may switch off; `handleInit`
            // ended the process before anything else was written to it.
            // Remembered for the CLI's version, then one respawn with all of
            // it off — whose own `init` must pass G1 unchanged and may not
            // learn again (`mayLearn: false`).
            await shutdownSession(session)
            if !learned.plugins.isEmpty {
                let remembered = Array(Set(learned.plugins + disabled).subtracting(ClaudeBuiltInPlugins.measured)).sorted()
                configuration.builtInPlugins.record(remembered, forCLIVersion: learned.version)
            }
            if !learned.tools.isEmpty {
                store.record(ClaudeLearned(tools: learned.tools), forCLIVersion: learned.version)
                learnedToolsThisRun = Array(Set(learnedToolsThisRun + learned.tools)).sorted()
            }
            builtInRespawns += 1
            // Names of Claude Code's own built-ins — never the user's — that
            // passed the strict name checks: schema words (ENGINES §4.12).
            EngineLog.claude.notice("""
            claude \(learned.version, privacy: .public) listed \(learned.plugins.count, privacy: .public) built-in \
            plugin(s) \(learned.plugins.joined(separator: ","), privacy: .public) and \(learned.tools.count, privacy: .public) \
            built-in tool(s) \(learned.tools.joined(separator: ","), privacy: .public); respawning once with them turned off
            """)
            try await spawn(settings, system: system, epoch: stopEpoch, mayLearn: false, dropped: extra,
                            mayDrop: mayDrop)
            return
        }
        switch preflight {
        case .local:
            if session.verified == nil {
                // A pause holds for a Claude Code that named no version on
                // this build (`ClaudePause.holds`): refused before anything
                // of the user's is written.
                if let pause = store.pause(), pause.holds(cliVersion: nil, glintBuild: configuration.glintBuild) {
                    await shutdownSession()
                    throw stopError(pause.stop, version: nil)
                }
                // No `init` passed (READ-2b, replacing ARCHITECTURE §3.5's
                // fallback): nothing has been checked, and a turn's own
                // `init` comes only after the user's text — which a built-in
                // plugin's hook could read first (O6). Claude answers stop in
                // the changed words before anything of the user's is written,
                // and every later turn is refused until a respawn's `init`
                // passes. A line that could have been the `init` and was not
                // judged (READ-1, READ-2) — a stray only beside a passing one,
                // PLAN §3.9 (2) — words it as an `init` Glint could not read.
                let stop: ReadModeStop = preflightUnjudgedLines > 0 ? .unreadableInit : .noInit
                // The opening words are the ones OWNER-CHECKS item 124 reads
                // the log for.
                EngineLog.claude.error("""
                the pre-flight /clear produced no passing init, beside \
                \(self.preflightUnjudgedLines, privacy: .public) line(s) Glint could not judge; Claude answers \
                stop and nothing of the user's is written
                """)
                await shutdownSession()
                let error = stopError(stop, version: session.cliVersion)
                core.refusal = error
                throw error
            } else if !extra.isEmpty, let version = session.verified?.cliVersion {
                // A spawn without the comfort flags a start-up death named
                // has passed its pre-flight: that version keeps them off.
                store.record(extra, forCLIVersion: version)
                comfortsDroppedThisRun.formUnion(extra)
                EngineLog.claude.notice("""
                claude \(version, privacy: .public) passes its pre-flight without \
                \(extra.storedWords.joined(separator: ","), privacy: .public): they stay off on that version
                """)
            }
        case .abandoned:
            // The `/clear` was never written whole. A process that ended on
            // its own meanwhile, before any `init`, died at start-up: judged
            // by its stderr (`startupFailed`). Otherwise Glint ended it —
            // `shutdown()`, or a failed `init`, whose refusal is the answer —
            // and there is nothing more to end.
            if !session.expectingExit, session.cliVersion == nil,
               await session.process.exits(within: .milliseconds(500))
            {
                try await startupFailed(session, settings: settings, system: system,
                                        located: located, captured: captured, spec: spec, epoch: stopEpoch,
                                        mayLearn: mayLearn, dropped: extra, mayDrop: mayDrop)
                return
            }
            if let refusal = core.refusal { throw refusal }
            throw stoppedDuringStartUp
        case .unanswered:
            try await startupFailed(session, settings: settings, system: system,
                                    located: located, captured: captured, spec: spec, epoch: stopEpoch,
                                    mayLearn: mayLearn, dropped: extra, mayDrop: mayDrop)
            return
        case .refused, .modelTurn:
            // `/clear` is the reset every popover session relies on (G7). A
            // CLI that no longer answers it as its own command no longer runs
            // the recipe this engine was written against: Claude Code changed
            // (CR-6, O6 a). Kept for the version, so a later spawn on it is
            // ended at its `init`, before the model can answer the `/clear`.
            let version = session.cliVersion
            if let version {
                store.record(ClaudeLearned(marks: .clearNotLocal), forCLIVersion: version)
            }
            let stopping = detach(session) ?? core.stopping[session.generation]
            session.process.send(.terminate)
            await stopping?.value
            throw stopError(.clearNotAnsweredLocally, version: version)
        }
        switch await applyThinkingSetting() {
        case .kept:
            scheduleIdleTeardown()
        case .processEnded:
            // The setting cost the process, and is never sent again, so this
            // respawn is the last. A spawn that has already respawned for its
            // built-ins does not again (`mayLearn`).
            try await spawn(settings, system: system, epoch: stopEpoch, mayLearn: mayLearn, dropped: extra,
                            mayDrop: mayDrop)
        case .abandoned:
            if let refusal = core.refusal { throw refusal }
            throw stoppedDuringStartUp
        }
    }

    /// The pre-flight got no answer: a timeout, or a process that ended on
    /// its own — at start-up when no `init` came. A death is judged by which
    /// of Glint's own flags its stderr named (`ClaudeStartupDeath`), never by
    /// the death alone (CR-12a, CR-12b): only comfort flags, and it is
    /// spawned once without them; a safety flag, and Claude answers stop in
    /// the changed words — "How to update" on a CLI older than this build
    /// knows; nothing of Glint's, and it is the stop it always was.
    private func startupFailed(_ session: Session, settings: ClaudeRecipe.Settings, system: String,
                               located: CLILocator.Located,
                               captured: [String: String], spec: SpawnSpec, epoch stopEpoch: Int,
                               mayLearn: Bool, dropped extra: ClaudeComforts, mayDrop: Bool) async throws
    {
        // A death reports itself at once; a process still running after a
        // moment has timed out, and is not a start-up death.
        var died = false
        if session.cliVersion == nil { died = await session.process.exits(within: .milliseconds(500)) }
        var verdict = ClaudeStartupDeath.Verdict.stopped
        if died {
            let words = ClaudeRecipe.startupErrorWords(spec.arguments)
            let named = await session.process.startupErrorNames(among: words.map(\.word))
            let flags = Set(words.filter { named.contains($0.word) }.map(\.flag))
            verdict = ClaudeStartupDeath.verdict(named: flags, mayDrop: mayDrop)
        }
        await shutdownSession(session)
        try stillWanted(stopEpoch)
        switch verdict {
        case let .withoutComforts(comforts):
            // Glint's own constants, never the CLI's text.
            EngineLog.claude.error("""
            claude ended at start-up naming \(comforts.storedWords.joined(separator: ","), privacy: .public)'s flag; \
            spawning it once without, and the same pre-flight decides
            """)
            try await spawn(settings, system: system, epoch: stopEpoch, mayLearn: mayLearn,
                            dropped: extra.union(comforts), mayDrop: false)
        case let .refusedFlags(flags):
            let version = await installedVersion(located, captured: captured)
            EngineLog.claude.error("""
            claude \(version ?? "?", privacy: .public) ended at start-up naming \
            \(flags.joined(separator: ","), privacy: .public), which Glint does not drop
            """)
            let error = stopError(.startupFlagRefused(flags), version: version)
            core.refusal = error
            throw error
        case .stopped:
            // Not left running (the shutdown above): a late answer to this
            // command arriving during the user's first turn would be taken
            // for that turn's result.
            throw EngineError(kind: .processDied, message: "Claude did not answer its start-up check.")
        }
    }

    /// `claude --version`, for a start-up death's words only (CR-12a). Local,
    /// bounded by the status timeout; `nil` when it cannot be read.
    private func installedVersion(_ located: CLILocator.Located, captured: [String: String]) async -> String? {
        let spec = ClaudeRecipe.versionCommand(executable: located.url, paths: configuration.paths, captured: captured)
        guard let answer = try? await host.run(spec, timeout: configuration.statusTimeout) else { return nil }
        return ClaudeRecipe.version(fromVersionOutput: answer.output)
    }

    /// The error a stop on a Claude Code reporting `version` ends with: a
    /// safety refusal on a version other than the last that completed a turn
    /// is worded as Claude Code having changed, and a stop on one older than
    /// this build knows as "How to update" (`ReadModeStop`; words only, G11).
    func stopError(_ stop: ReadModeStop, version: String?) -> EngineError {
        let verified = configuration.verifiedVersions
        let lastCompleted = configuration.learnStore.versions().lastCompleted
        return stop.engineError(
            versionChanged: ReadModeStop.versionChanged(version, lastCompleted: lastCompleted, verified: verified),
            older: ReadModeStop.isOlder(version, than: verified)
        )
    }

    /// What became of the process when the thinking setting was sent.
    private enum SettingOutcome {
        /// Still running, and in a conversation with nothing of the setting's
        /// in it.
        case kept
        /// Ended for the setting's sake; whoever needs one respawns.
        case processEnded
        /// Ended by Glint while the setting waited (`shutdown()`, a refusal):
        /// nothing was learnt, and nothing more is to be done.
        case abandoned
    }

    /// `/config thinking=false`, while it is worth sending (`ThinkingSetting`).
    /// An unanswered one costs the process: a late answer would otherwise be
    /// taken for whatever is asked next.
    private func applyThinkingSetting() async -> SettingOutcome {
        guard let session else { return .abandoned }
        // CR-5: never sent to a process whose conversation has no passing
        // `init` — a command it would answer is one more line to a CLI whose
        // report Glint has not checked.
        guard session.verified != nil else {
            EngineLog.claude.notice("/config thinking=false not sent: no init has passed on this conversation")
            return .kept
        }
        // A kept verdict can be adopted only where the pre-flight's `init`
        // has named the version — on a fresh process, unverified (ENGINES
        // §5.1 Q10). Without it, the setting is tried, as on a first launch.
        if thinkingSetting == .untried, let version = session.verified?.cliVersion,
           let applies = configuration.thinkingVerdicts.verdict(forCLIVersion: version)
        {
            thinkingSetting = applies ? .applies : .unavailable
            EngineLog.claude.notice("""
            /config thinking=false was \(applies ? "answered locally" : "not worth sending", privacy: .public) \
            on claude \(version, privacy: .public) before; not tried again
            """)
        }
        guard thinkingSetting != .unavailable else { return .kept }
        let first = thinkingSetting == .untried
        let answer = await runCommand(ClaudeRecipe.thinkingOff, within: configuration.settingTimeout)
        // Read after the answer: where the pre-flight brought no `init`, the
        // answer's own is the first to name the version.
        let version = session.verified?.cliVersion
        switch answer {
        case .abandoned:
            return .abandoned
        case .local:
            if first {
                // Said once: it is the measurement ENGINES §4a L3 is waiting for.
                EngineLog.claude.notice("/config thinking=false answered locally; it is sent after every /clear")
                remember(applies: true, version: version)
            }
            thinkingSetting = .applies
            return .kept
        case .refused:
            EngineLog.claude.error("claude refused /config thinking=false; not sending it again")
            settle(first: first, version: version)
            return .kept
        case .modelTurn:
            EngineLog.claude.error("""
            /config thinking=false reached the model and cost a turn; not sending it again (ENGINES §4a L3)
            """)
            settle(first: first, version: version)
            // The model's answer to it is in the conversation now; the user's
            // turn must not run with it there (G7).
            switch await clearConversation() {
            case .local:
                // CR-7, as `resetConversation` and `changeSystemPrompt` ask
                // it (the fix round's READ-6): a reset with no `init` after
                // it leaves a conversation nothing checked, so the process
                // goes, and the one that replaces it — without the setting —
                // has its pre-flight `init` checked first.
                if resetBroughtNoInit(session) {
                    await shutdownSession()
                    return .processEnded
                }
                return .kept
            case .abandoned:
                return .abandoned
            case .refused, .modelTurn, .unanswered:
                await shutdownSession()
                return .processEnded
            }
        case .unanswered:
            if commandReachedModel {
                // A model turn that outlasted the timeout: as much a fact
                // about this CLI as one that finished.
                EngineLog.claude.error("""
                /config thinking=false reached the model and did not finish in time; not sending it again \
                (ENGINES §4a L3)
                """)
                settle(first: first, version: version)
            } else {
                // A late answer, or a process that died: nothing certain about
                // the CLI — on a loaded machine a local answer can be late —
                // so the setting is dropped for this run only, never kept.
                EngineLog.claude.error("/config thinking=false went unanswered; replacing the process without it")
                thinkingSetting = .unavailable
            }
            await shutdownSession()
            return .processEnded
        }
    }

    /// The setting is not worth sending: for this run, and — if this was the
    /// first try — for this CLI version.
    private func settle(first: Bool, version: String?) {
        thinkingSetting = .unavailable
        if first { remember(applies: false, version: version) }
    }

    private func remember(applies: Bool, version: String?) {
        guard let version else { return }
        configuration.thinkingVerdicts.record(applies: applies, forCLIVersion: version)
    }

    /// A different system prompt — another app's hints, another voice. The
    /// file is rewritten and the conversation cleared: the CLI snapshots the
    /// system prompt per conversation (ENGINES §3.6), so the warm process is
    /// kept. If the `/clear` is not confirmed, the process goes instead —
    /// and its replacement takes `settings` from the request, because by then
    /// `shutdownSession()` has already cleared the session they could have
    /// been read from.
    private func changeSystemPrompt(to system: String, settings: ClaudeRecipe.Settings,
                                    epoch stopEpoch: Int) async throws
    {
        try ClaudeRecipe.writeSystemPrompt(system, to: configuration.paths)
        if let session, freshProcessPerConversation(session) {
            await shutdownSession()
            try await spawn(settings, system: system, epoch: stopEpoch)
            return
        }
        let resetting = session
        switch await clearConversation() {
        case .local:
            if let resetting, resetBroughtNoInit(resetting) {
                await shutdownSession()
                try await spawn(settings, system: system, epoch: stopEpoch)
                return
            }
        case .abandoned:
            if let refusal = core.refusal { throw refusal }
            throw stoppedDuringStartUp
        case .refused, .modelTurn, .unanswered:
            await shutdownSession()
            try await spawn(settings, system: system, epoch: stopEpoch)
            return
        }
        session?.system = system
        switch await applyThinkingSetting() {
        case .kept:
            break
        case .processEnded:
            try await spawn(settings, system: system, epoch: stopEpoch)
        case .abandoned:
            if let refusal = core.refusal { throw refusal }
            throw stoppedDuringStartUp
        }
    }

    /// `/clear` — and, once confirmed, a new conversation.
    private func clearConversation() async -> ClaudeRecipe.CommandAnswer {
        let answer = await runCommand(ClaudeRecipe.clear, within: configuration.commandTimeout)
        if answer == .local { core.conversation += 1 }
        return answer
    }

    /// Writes one of the two fixed slash commands and waits for its `result`.
    /// A command the stdin writer could not write — it failed, or the input
    /// was closed before its turn came (`.dropped`) — is `.abandoned`:
    /// nothing was asked, so nothing can be concluded from it.
    private func runCommand(_ command: String, within timeout: Duration) async -> ClaudeRecipe.CommandAnswer {
        guard let session, pendingCommand == nil,
              let line = StreamJSONOutbound.userMessage(command)
        else { return .abandoned }
        commandCounter += 1
        let id = commandCounter
        commandReachedModel = false
        let generation = session.generation
        Task { [weak self] in
            try? await Task.sleep(for: timeout)
            await self?.resolveCommand(.unanswered, id: id)
        }
        return await withCheckedContinuation { continuation in
            // Pending before it is handed over, in one synchronous step: the
            // writer's word on it, which may come before `enqueue` returns,
            // reaches the actor only after this.
            pendingCommand = (id, generation, continuation)
            session.process.enqueue(line) { [weak self] outcome in
                guard !outcome.isWritten else { return }
                Task { await self?.resolveCommand(.abandoned, id: id) }
            }
        }
    }

    private func resolveCommand(_ answer: ClaudeRecipe.CommandAnswer, id: Int? = nil, generation: Int? = nil) {
        guard let pending = pendingCommand,
              id == nil || pending.id == id,
              generation == nil || pending.generation == generation
        else { return }
        pendingCommand = nil
        pending.continuation.resume(returning: answer)
    }

    /// The process has gone: its command is answered — `.abandoned` if Glint
    /// ended it, `.unanswered` if it ended on its own.
    func failPendingRequests(of generation: Int, endedByGlint: Bool) {
        resolveCommand(endedByGlint ? .abandoned : .unanswered, generation: generation)
    }

    // MARK: - What the process says

    func receive(_ chunk: Data, generation: Int) {
        guard let session, session.generation == generation else { return }
        for message in session.parser.feed(chunk) {
            // A line that ended the process — an `init` refused, or one that
            // lists built-in plugins a respawn turns off — leaves the rest of
            // its chunk unread: that process is no longer the engine's, and
            // its `/clear` result must not be taken for a turn's end.
            guard self.session === session else { return }
            handle(message)
        }
    }

    /// A last line with no newline is still a message.
    func drainOutput(of session: Session) {
        for message in session.parser.finish() {
            handle(message)
        }
    }

    private func handle(_ message: StreamJSONMessage) {
        switch message {
        case let .initialized(event):
            handleInit(event)
        case let .textDelta(text):
            // A pending command owns whatever the process says until it is
            // answered — if a CLI ever answered `/config` with a model turn,
            // that text must never become the user's answer.
            guard pendingCommand == nil, var current = core.turn else { return }
            if current.firstDeltaAt == nil { current.firstDeltaAt = .now }
            if session?.verified != nil {
                current.forwardedText = true
                core.turn = current
                current.continuation.yield(.textDelta(text))
            } else {
                current.buffered.append(text)
                core.turn = current
            }
        case let .assistantMessage(assistant):
            // CR-16: only text and thinking blocks pass, before anything of
            // the message is read.
            guard blocksPass(assistant.blockTypes) else { return }
            // A command's own local answer is synthetic; a real message while
            // one waits is the model answering it — the sign, should partial
            // messages ever be off and no `message_start` come first.
            if pendingCommand != nil, !assistant.isSynthetic { modelAnswersCommand() }
            // Partial messages are on, so text arrives as deltas. Only if none
            // came does the whole message stand in for them.
            guard pendingCommand == nil, !assistant.isSynthetic, var current = core.turn,
                  !current.forwardedText, current.buffered.isEmpty, session?.verified != nil,
                  !assistant.text.isEmpty
            else { return }
            if current.firstDeltaAt == nil { current.firstDeltaAt = .now }
            current.forwardedText = true
            core.turn = current
            current.continuation.yield(.textDelta(assistant.text))
        case let .contentBlockStart(blockType):
            _ = blocksPass([blockType])
        case let .result(result):
            handleResult(result)
        case let .rateLimit(event):
            lastRateLimit = event
            // The meter's source: it arrives with each run, unasked and at no
            // cost (ENGINES §3.5, §4a L9).
            usage.publish(Self.usage(from: event, observedAt: Date()))
        case let .apiRetry(event):
            if var current = core.turn {
                current.lastRetry = event
                core.turn = current
            }
        case .conversationReset:
            // A fresh `init` follows and is checked like the first (§3.6).
            session?.verified = nil
        case .controlResponse:
            // The receipt; the turn itself ends on the `result` that follows.
            break
        case let .drift(drift):
            handleDrift(drift)
        case .messageStart:
            // The first event of every model message, partial messages on;
            // the measured local answers have none (ENGINES §4a L7, §5.1 Q11).
            if pendingCommand != nil { modelAnswersCommand() }
        case .permissionRequest, .elicitation, .controlCancel:
            // Act mode's lines (M8). Read mode's recipe has no tool, no server
            // and no permission host, so a CLI that asks the host anything has
            // left it: G1 has failed, whatever the `init` said. Never
            // answered — the process goes.
            refuse(.permissionRequest)
        case let .user(line):
            // The CLI's echo of the conversation: a note of its own is
            // harmless, a tool's result means a tool ran — a tool in a plain
            // answer, which pauses Claude answers (CR-16, §5.4).
            if !line.toolResults.isEmpty {
                trip(.toolResult)
            }
        case let .systemOther(subtype):
            if let subtype, subtype.hasPrefix("hook_") {
                hookLine(subtype)
            } else {
                // An `init` whose subtype was renamed would land here.
                notePreflightUnjudged()
            }
        case .ignored:
            // So would one under a new top-level type.
            notePreflightUnjudged()
        case .thinkingDelta, .messageStop, .streamEventIgnored, .status:
            break
        }
    }

    /// A line the running pre-flight could not judge, and so may have been
    /// its `init` (`preflightUnjudgedLines`). Outside a pre-flight, nothing.
    private func notePreflightUnjudged() {
        guard let session, preflightGeneration == session.generation else { return }
        preflightUnjudgedLines += 1
    }

    /// The model began answering the command in flight. On a spawn's
    /// pre-flight `/clear` that is Claude Code no longer answering it itself
    /// (CR-6): answered at once as a model turn, so the spawn ends the
    /// process before the model says more — the least usage it can cost.
    private func modelAnswersCommand() {
        commandReachedModel = true
        guard let session, preflightGeneration == session.generation else { return }
        resolveCommand(.modelTurn)
        // Out of use at once: the rest of the model's answer to `/clear` is
        // never read, so none of it can reach a turn waiting on the chain.
        session.verified = nil
        detach(session)
    }

    /// CR-16: whether every block of `types` is text or thinking. A tool's
    /// block trips the pause; any other block refuses this turn in the
    /// changed words, and pauses nothing.
    private func blocksPass(_ types: [String?]) -> Bool {
        guard let failure = ClaudeContentBlocks.firstFailure(types) else { return true }
        let word = ClaudeContentBlocks.loggable(failure.type)
        switch failure.verdict {
        case .tool:
            trip(.toolInAnswer("a \(word) block"))
        case .unknown:
            refuse(.unknownBlock(word))
        case .passes:
            return true
        }
        return false
    }

    /// CR-17: a hook ran. With Claude Code's managed settings on this Mac it
    /// is their residue (THREAT-MODEL T26) — logged and turned amber, never
    /// refused; with none, read mode's two switches did not hold, and it is
    /// refused.
    private func hookLine(_ subtype: String) {
        let word = ClaudeContentBlocks.loggable(subtype)
        if configuration.managedPolicyPresent() {
            hookLinesUnderManagedSettings += 1
            EngineLog.claude.notice("""
            a \(word, privacy: .public) line under Claude Code's managed settings: accepted, as their residue (T26)
            """)
            return
        }
        EngineLog.claude.error("a \(word, privacy: .public) line with no managed settings on this Mac")
        refuse(.hookLine)
    }

    private func handleInit(_ event: InitEvent) {
        guard let session else { return }
        // The CLI is up and answering: what stderr says from here is never
        // kept (CR-12a).
        session.process.closeStartupWindow()
        let store = configuration.learnStore
        let version = event.cliVersion.flatMap { EnginePause.isCLIVersion($0) ? $0 : nil }
        if let version {
            session.cliVersion = version
            store.recordSeen(cliVersion: version)
        }
        // Counts, never names (CR-13): `skills` and `agents` may be the user's.
        EngineLog.claude.notice("""
        claude \(CodexProtocol.loggable(event.cliVersion), privacy: .public) init: \
        capabilities \(event.capabilities.joined(separator: ","), privacy: .public); \
        \(event.skillCount, privacy: .public) skill(s), \(event.agentCount, privacy: .public) agent(s), \
        \(event.memoryPathCount, privacy: .public) memory path(s)
        """)
        // §5.4: a pause holds before anything else is judged, whatever this
        // `init` says — a passing respawn never lifts it, and nothing here
        // ever clears it. Read through the version as it is kept: one Glint
        // cannot read names none (READ-4).
        if let pause = store.pause(), pause.holds(cliVersion: version, glintBuild: configuration.glintBuild) {
            refuse(pause.stop)
            return
        }
        // CR-6: a version whose `/clear` was not answered locally is ended at
        // its pre-flight `init`, before the model can answer the `/clear`.
        if preflightGeneration == session.generation, let version,
           store.learned(forCLIVersion: version).marks.contains(.clearNotLocal)
        {
            refuse(.clearNotAnsweredLocally)
            session.process.send(.terminate)
            return
        }
        let unremovable = Set(version.map { store.learned(forCLIVersion: $0).unremovable } ?? [])
        let verdict = ClaudeLearn.judge(event, profile: session.settings.profile,
                                        switchedOffTools: session.switchedOffTools,
                                        switchedOffPlugins: session.switchedOffPlugins, unremovable: unremovable,
                                        mayLearn: learningGeneration == session.generation && version != nil)
        switch verdict {
        case .passes:
            break
        case let .learn(tools, plugins):
            // The pre-flight's `init` of a spawn that may still respawn: refused
            // all the same — the process goes now, before anything else is
            // written to it — but the turn waiting on the chain is kept for the
            // respawn, which switches all of it off (`spawn`; §5.1 a).
            guard let version else { return }
            EngineLog.claude.error("""
            G1 failed on what one respawn may switch off: \(event.invariantFailure(for: session.settings.profile) ?? "", privacy: .public)
            """)
            let fromName = event.plugins.filter(\.sourceIsFromName).count
            if fromName > 0 {
                // A schema change (CR-4): a count and a fixed sentence only.
                EngineLog.claude.notice("""
                claude \(version, privacy: .public) listed \(fromName, privacy: .public) built-in plugin(s) with no \
                source; each is tried as <name>@builtin
                """)
            }
            pendingLearn = (session.generation, version, tools, plugins)
            builtInListings += 1
            session.verified = nil
            detach(session)
            return
        case let .refuse(stuck):
            let failure = event.invariantFailure(for: session.settings.profile) ?? "the init failed G1"
            if !stuck.isEmpty {
                if let version { store.record(ClaudeLearned(unremovable: stuck), forCLIVersion: version) }
                // Claude Code's own built-ins, by the strict name checks.
                EngineLog.claude.error("""
                claude \(version ?? "?", privacy: .public) still lists \(stuck.joined(separator: ","), privacy: .public) \
                after Glint switched it off: marked unremovable on that version
                """)
                refuse(.unremovable(failure))
            } else {
                refuse(.initFailed(failure))
            }
            return
        }
        session.verified = event
        core.refusal = nil
        core.consecutiveDeaths = 0
        // Release what was held for this check (ARCHITECTURE §3.5 step 3).
        if var current = core.turn, !current.buffered.isEmpty {
            for text in current.buffered {
                current.continuation.yield(.textDelta(text))
            }
            current.forwardedText = true
            current.buffered = []
            core.turn = current
        }
    }

    /// A tool in a plain answer (CR-16, §5.4): refused as `refuse` refuses,
    /// and Claude answers paused for this Claude Code version on this Glint
    /// build — every later `init` on them is refused before anything of the
    /// user's is written, however its checks come out, until Claude Code or
    /// Glint updates. A Claude Code that named no version Glint can read is
    /// paused under `ClaudePause.unnamedVersion`, which holds for every such
    /// `init` on this build (READ-4) — never the refusal alone, which would
    /// let every later turn write the user's text again.
    private func trip(_ stop: ReadModeStop) {
        let named = (session?.verified?.cliVersion ?? session?.cliVersion).flatMap {
            EnginePause.isCLIVersion($0) ? $0 : nil
        }
        let version = named ?? ClaudePause.unnamedVersion
        configuration.learnStore.setPause(ClaudePause(reason: .toolInAnswer, cliVersion: version,
                                                      glintBuild: configuration.glintBuild,
                                                      since: configuration.date()))
        EngineLog.claude.error("""
        paused Claude answers on claude \(named ?? "that named no version", privacy: .public) until Claude Code or \
        Glint updates (toolInAnswer)
        """)
        // At once, not after the quit grace: the sooner it stops, the less of
        // whatever a tool read can reach the model (as Codex's tripwire).
        let tripped = session
        refuse(stop)
        tripped?.process.send(.terminate)
    }

    /// G1 failed: nothing of this turn reaches the consumer, the process goes,
    /// and every later turn is refused until a respawn passes (§3.5 step 4).
    /// The words are the stop's, against the version the process named.
    private func refuse(_ stop: ReadModeStop) {
        let error = stopError(stop, version: session?.cliVersion)
        let said = "\(error.message) (\(error.kind))"
        EngineLog.claude.error("G1 failed: \(said, privacy: .public)")
        core.refusal = error
        guard let session else { return }
        session.verified = nil
        if let current = core.turn {
            // Behind whatever is still going in; the close that follows drops
            // it if it has not begun by then, and the process goes either way.
            if let line = StreamJSONOutbound.controlRequest(ControlRequest(subtype: .interrupt)) {
                session.process.enqueue(line) { _ in }
            }
            finishTurn(current.id, with: .error(error))
        }
        // Out of use at once, so no later op can find it running and reuse
        // it; a pending command is abandoned — the refusal is its answer.
        detach(session)
    }

    private func handleResult(_ result: ResultEvent) {
        // A result while a command is pending is that command's answer.
        if pendingCommand != nil {
            resolveCommand(ClaudeRecipe.CommandAnswer(result))
            return
        }
        guard let current = core.turn else { return }
        if current.interruptRequested {
            // The measured interrupt ends with an error result and no text
            // (L6); that is the turn ending as asked, not a failure.
            finishTurn(current.id, with: .done(result.usage))
        } else if result.isError {
            finishTurn(current.id, with: .error(Self.error(for: result, retry: current.lastRetry,
                                                            rateLimit: lastRateLimit)))
        } else if session?.verified == nil {
            // A turn that completed with no `init` ever passing must not
            // deliver anything — it was held, and it stays held.
            finishTurn(current.id, with: .error(stopError(.noInit, version: session?.cliVersion)))
        } else {
            // The version a stop's words are picked by (the owner's R8).
            if let version = session?.verified?.cliVersion { configuration.learnStore.recordCompleted(cliVersion: version) }
            finishTurn(current.id, with: .done(result.usage))
        }
    }

    private func handleDrift(_ drift: ProtocolDrift) {
        switch drift {
        case let .invalidJSON(bytes), let .notAnObject(bytes), let .missingType(bytes):
            // CR-8: a line that is not one of the protocol's — a notice the
            // CLI printed on stdout, say — carries nothing Glint would show
            // or run. Counted, logged by its length, skipped — and, in a
            // pre-flight, held against it until an `init` passes (READ-1).
            toleratedLines += 1
            notePreflightUnjudged()
            EngineLog.claude.notice("skipped a \(bytes, privacy: .public)-byte line that is not a stream-json message")
            return
        case .unknownControlSubtype(direction: .response, _):
            // CR-8: a response Glint did not ask for. Glint asks for one
            // thing, an interrupt, and its turn ends on the `result`.
            toleratedLines += 1
            EngineLog.claude.notice("skipped a control response Glint did not ask for")
            return
        default:
            break
        }
        EngineLog.claude.error("protocol drift: \(drift.diagnostic, privacy: .public)")
        // An `init` that cannot be read is refused like one that fails G1 —
        // the process goes, every later turn is refused until a respawn's
        // passes — but in the words of a Claude Code that changed, not of a
        // safety failure (`ReadModeStop`, ENGINES §4f).
        // One that lists a tool or a server stays a safety refusal, whatever
        // else failed: a shape Glint cannot read must not hide a tool.
        if case let .undecodableInit(_, listsToolOrServer) = drift {
            refuse(listsToolOrServer ? .unreadableInitListingToolOrServer : .unreadableInit)
            return
        }
        // Any request the CLI makes of the host — `hook_callback`,
        // `mcp_message`, sampling — means Read mode's recipe no longer holds,
        // as a typed one does (`handle`). Before M8 this ended the turn and
        // kept the process.
        if case .unknownControlSubtype(direction: .request, _) = drift {
            refuse(.unansweredRequest)
            return
        }
        // A line too long to read, or a result that did not decode, in a
        // pre-flight: it may have been the `init` (READ-1).
        notePreflightUnjudged()
        if let id = core.turn?.id {
            finishTurn(id, with: .error(stopError(.lineDrift(drift), version: session?.cliVersion)))
        }
    }

    /// What a `rate_limit_event` says, as the meter's value. Only what it says:
    /// a window with no utilisation is no window, and of the status words only
    /// "allowed" has been seen on the wire (§4a L9). "rejected" is read as its
    /// opposite — the word the same payload uses for a refused overage — and
    /// any other word as unknown, never a guess either way: a meter that
    /// claimed a limit the account has not reached would send the user to the
    /// other engine for nothing.
    static func usage(from event: RateLimitEvent, observedAt: Date) -> UsageSnapshot {
        func window(_ window: RateLimitEvent.Window?, minutes: Int) -> UsageSnapshot.Window? {
            guard let window, let used = window.utilization else { return nil }
            return UsageSnapshot.Window(usedFraction: used, windowMinutes: minutes, resetsAt: window.resetsAt)
        }
        let allowed: Bool? = switch event.status {
        case "allowed": true
        case "rejected": false
        default: nil
        }
        return UsageSnapshot(
            primary: window(event.fiveHour, minutes: 5 * 60),
            secondary: window(event.sevenDay, minutes: 7 * 24 * 60),
            usageAllowed: allowed,
            limitReached: allowed == false,
            observedAt: observedAt
        )
    }

    /// The error the UI sees for a failed turn (§3.11). The kind comes from
    /// the last `api_retry` where there is one, and the reset time only ever
    /// from a `rate_limit_event` — never from `api_retry`, which has none.
    static func error(for result: ResultEvent, retry: APIRetryEvent?, rateLimit: RateLimitEvent?) -> EngineError {
        let text = result.text ?? result.subtype ?? "The engine reported an error."
        let kind: EngineError.Kind = if let retry {
            retry.error.engineErrorKind
        } else if Self.mentions(text, ["usage limit", "rate limit", "limit reached"]) {
            .rateLimit
        } else if Self.mentions(text, ["overloaded"]) {
            .overloaded
        } else if Self.mentions(text, ["credit balance", "billing"]) {
            .billing
        } else if Self.mentions(text, ["/login", "not logged in", "authentication", "invalid api key"]) {
            .authFailed
        } else {
            .processDied
        }
        let resetAt = kind == .rateLimit ? (rateLimit?.resetsAt ?? rateLimit?.fiveHour?.resetsAt) : nil
        return EngineError(kind: kind, message: text, resetAt: resetAt)
    }

    private static func mentions(_ text: String, _ needles: [String]) -> Bool {
        let lowered = text.lowercased()
        return needles.contains { lowered.contains($0) }
    }
}
