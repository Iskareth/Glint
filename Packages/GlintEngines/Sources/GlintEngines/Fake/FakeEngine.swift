//  FakeEngine.swift — a real `Engine` that spends nothing.
//
//  This is what makes the M1 sign-off gate possible: the prototype is driven
//  by a recorded capture and triggered by the real selection reader, so the
//  user judges the feel on real triggers without a single token of their
//  subscription being spent (PLAN §7 M1, §4.11).
//
//  It is not a mock in the usual sense. It holds the same contract a real
//  engine holds — G5 (streams always terminate), G6 (cancellation reaches
//  `interrupt()`), G8 (a user message never starts with `/`), G12 (one turn at
//  a time) — because every one of those has a visible consequence in the UI,
//  and a prototype that fakes them would sign off a feel the real engine
//  cannot deliver.
//
//  It spawns nothing, reads no credential, writes nothing to disk and never
//  touches the network. There is no flag here that adds a live path.
//
//  Since M9 it answers ⌘S's draft — a follow-up ending with
//  `MemoryDraft.instruction` — with a reply in that contract
//  (`FakeCapture.memoryDraft`), outside its script, so the simulated card
//  shows a draft whatever the script plays next. Since M8 it answers an
//  act's values turn the same way — a first turn whose message opens with
//  the values request's two lines (`PromptBuilder.actValuesKeys`) — with
//  one JSON object of exactly the keys asked (`FakeCapture.actValues`), so
//  the simulated popover shows the Review card beside `FakeActSession`.
//
//  Since M4 it can also stand in for the two things a ChatGPT engine adds
//  outside a turn, so `Tools/run.sh --simulated` shows the whole M4 UI at no
//  cost: a device-code sign-in (`FakeSignIn` — a placeholder page and an
//  obviously fake code, then a completion as if the user had finished in the
//  browser) and a usage meter (`FakeUsage`). Both are off unless asked for,
//  so every existing use of the fake is unchanged.

import Foundation
import GlintCore

// MARK: - The script

/// What the next turn should do.
///
/// The failure cases are not decoration: DESIGN §4.2 and §9.4 give the popover
/// one sentence and one action **per `EngineError.Kind`**, and M1 is where
/// those are looked at. A prototype that can only succeed cannot show them.
public enum FakeTurn: Sendable, Equatable {
    /// Stream the capture, then `.done(usage)`.
    case stream(FakeCapture)

    /// Stream `afterDeltas` deltas, then behave exactly as an interrupted turn
    /// does: stop, and end with `.done(nil)` — partial text kept, no usage.
    /// That is the measured shape (`result` with `is_error: true` and **no
    /// `result` field**, ENGINES §4a L6), mapped as G5 requires.
    case interruptedAfter(FakeCapture, deltas: Int)

    /// Stream `afterDeltas` deltas and then go quiet for `silence`. The engine
    /// cannot call this a failure — a stalled stream is `Coordinator`'s to
    /// detect on its 20 s no-delta deadline (DESIGN §4.2, ARCHITECTURE §3.2).
    /// The stream still terminates afterwards; G5 has no exceptions.
    case stalls(FakeCapture, afterDeltas: Int, silence: Duration)

    /// `.done` with nothing but whitespace. `Coordinator` synthesises
    /// `.emptyResult` from this; an engine never emits that kind.
    case empty

    /// One `.error(_)` and nothing else — the shape every engine error takes
    /// (ARCHITECTURE §3.5 step 4: no user-visible text ever comes out of a
    /// turn that failed its invariants).
    case failure(EngineError)
}

/// The turns a `FakeEngine` plays, in order.
public struct FakeScript: Sendable, Equatable {
    public var turns: [FakeTurn]
    /// When the script runs out: repeat the last turn (the prototype default,
    /// so the popover keeps working), or repeat the whole script.
    public var loops: Bool

    public init(turns: [FakeTurn], loops: Bool = false) {
        self.turns = turns
        self.loops = loops
    }

    /// What the design prototype runs on: three real-shaped answers, then the
    /// summary again for as long as the user keeps trying it.
    public static let designPrototype = FakeScript(
        turns: [.stream(.rewrite), .stream(.reply), .stream(.summary)]
    )

    public static func always(_ turn: FakeTurn) -> FakeScript {
        FakeScript(turns: [turn])
    }

    /// One turn per `EngineError.Kind` the **engine layer** may emit, for
    /// walking the error states during the sign-off. `.emptyResult` and
    /// `.timedOut` are deliberately absent: `Coordinator` owns those
    /// (ARCHITECTURE §3.2), and `.empty` / `.stalls` are how a fake produces
    /// the conditions that make it synthesise them.
    public static let everyErrorKind = FakeScript(
        turns: [
            .notInstalled, .notSignedIn, .noPlanAccess, .shellUnavailable, .rateLimit, .overloaded,
            .billing, .authFailed, .invariantFailed, .processDied, .protocolDrift, .cliChanged, .busy,
            .imagesUnsupported,
        ].map { kind in FakeTurn.failure(FakeEngine.sampleError(kind)) }
    )
}

/// What a `FakeEngine` keeps of the screenshots one turn carried: their
/// count and their encoded size in all. Counts only — the bytes stay with
/// the caller's attachment and go nowhere else.
public struct FakeImageRecord: Sendable, Equatable {
    public let count: Int
    public let bytes: Int

    public init(count: Int, bytes: Int) {
        self.count = count
        self.bytes = bytes
    }

    init(_ images: [ImageAttachment]) {
        self.init(count: images.count, bytes: images.reduce(0) { $0 + $1.data.count })
    }
}

// MARK: - Sign-in and usage, simulated

/// What a fake's in-app sign-in does (`Engine.beginSignIn`), by either
/// method. Without one the fake signs in elsewhere, as Claude does, and its
/// report ends at once.
public struct FakeSignIn: Sendable, Equatable {
    /// How long `Getting a code…` — or, for the browser sign-in, `Opening the
    /// sign-in page…` — lasts before the code or the page arrives.
    public var codeAfter: Duration
    /// How long after the code or the page the provider reports the sign-in
    /// finished, as if the user had finished in the browser. `nil` never: the
    /// attempt waits until it is cancelled, which is how a test holds the
    /// code, or the wait for the browser, on screen.
    public var completesAfter: Duration?
    /// The provider's sentence the attempt fails with instead of completing;
    /// `nil` completes.
    public var failure: String?
    /// What `status()` reports once the sign-in completes.
    public var account: Account

    public init(codeAfter: Duration, completesAfter: Duration?, failure: String? = nil, account: Account) {
        self.codeAfter = codeAfter
        self.completesAfter = completesAfter
        self.failure = failure
        self.account = account
    }

    /// Simulated mode's ChatGPT: the page or the code after a moment, and
    /// the sign-in done ten seconds later — long enough to see the wait for
    /// the browser, or the code, and press Cancel, Open the page again, Sign
    /// in with a code instead or Open sign-in page.
    public static let simulated = FakeSignIn(
        codeAfter: .milliseconds(700),
        completesAfter: .seconds(10),
        account: Account(email: nil, plan: "plus")
    )
}

/// The usage a fake reports (`Engine.usageUpdates`): two windows — five hours
/// and a week, the lengths the real meters report — each this far used, and
/// usage allowed. Reported only while the fake is signed in, like a real
/// engine, so a fake that starts signed out reads "No usage reported yet"
/// until its sign-in completes.
public struct FakeUsage: Sendable, Equatable {
    public var primaryUsed: Double
    public var secondaryUsed: Double

    public init(primaryUsed: Double, secondaryUsed: Double) {
        self.primaryUsed = primaryUsed
        self.secondaryUsed = secondaryUsed
    }

    /// A snapshot as of `observedAt`. The resets count from `startedAt` —
    /// when the fake was made — so a refresh moves the snapshot's age, not
    /// its reset times.
    public func snapshot(startedAt: Date, observedAt: Date) -> UsageSnapshot {
        UsageSnapshot(
            primary: .init(usedFraction: primaryUsed, windowMinutes: 300,
                           resetsAt: startedAt.addingTimeInterval(2 * 3600 + 14 * 60)),
            secondary: .init(usedFraction: secondaryUsed, windowMinutes: 7 * 24 * 60,
                             resetsAt: startedAt.addingTimeInterval(4 * 24 * 3600)),
            usageAllowed: true,
            limitReached: false,
            observedAt: observedAt
        )
    }
}

// MARK: - The engine

public actor FakeEngine: Engine {
    public nonisolated let id: EngineID

    /// Always true, and the only honest answer: `id` says `.claude` because the
    /// prototype stands in for that engine, so nothing else distinguishes a
    /// replayed turn from a real one (ARCHITECTURE §3.1, as amended in
    /// `Engine.swift`).
    public nonisolated let isSimulated = true

    private let script: FakeScript
    private var cursor = 0
    private var override: FakeTurn?
    private var configuredStatus: EngineStatus
    private let models: [ModelInfo]
    private let sleeper: Sleeper
    private let signInPlan: FakeSignIn?
    private nonisolated let usagePlan: FakeUsage?
    /// When the fake was made: what its usage windows reset from.
    private let startedAt: Date
    /// The meter, each consumer with a stream of its own (`UsageBroadcaster`).
    private nonisolated let usage = UsageBroadcaster()

    /// A fake with no `FakeUsage` has no meter, and its stream ends at once,
    /// as `Engine`'s default does.
    public nonisolated var usageUpdates: AsyncStream<UsageSnapshot> {
        guard usagePlan != nil else { return AsyncStream { $0.finish() } }
        return usage.stream()
    }

    /// The sleep boundary. The default is real time — that is the point of the
    /// prototype — and tests inject an instant one so the suite stays fast
    /// without inventing a second timing model. `init` takes it as an
    /// optional and builds the real one in its body: as the parameter's
    /// default closure it aborted a debug process on the first interrupt
    /// (`DefaultSleeperTests`, `TaskSleep.swift`).
    public typealias Sleeper = @Sendable (Duration) async throws -> Void

    // Observable by tests: the session bookkeeping a real engine also does.
    public private(set) var warmCount = 0
    /// The effort a warm would spawn with (M10a): the last `preferEffort`,
    /// Low before any — and the efforts the first turns carried, in order,
    /// so a test can see the warm's and the turn's agree (no cold respawn).
    public private(set) var preferredEffort: Effort = .low
    public private(set) var effortAtWarm: [Effort] = []
    public private(set) var firstTurnEfforts: [Effort] = []
    public private(set) var endSessionCount = 0
    public private(set) var interruptCount = 0
    public private(set) var turnsStarted = 0

    /// Where the turn now playing came from, in one line — the capture's own
    /// `provenance`, or a description of the simulated failure when no capture
    /// is involved. `Coordinator` carries it into the `InspectorSnapshot` it
    /// assembles (ARCHITECTURE §2 rule 4, §4), which is what stops a replayed
    /// turn from being read as a measurement during the M1 sign-off.
    public private(set) var currentProvenance: String?

    /// Sign-ins begun, cancels asked for and usage figures reported, for
    /// the tests.
    public private(set) var signInsStarted = 0
    public private(set) var signInCancels = 0
    public private(set) var usageReports = 0

    /// The screenshots each played turn carried, in order: how many, and
    /// their encoded bytes in all — never the bytes themselves, which the
    /// fake neither keeps nor writes anywhere. A turn refused before it
    /// played (G8, G12, `refusesImages`) is not recorded.
    public private(set) var receivedImages: [FakeImageRecord] = []

    /// When true, a turn carrying a screenshot is refused with
    /// `.imagesUnsupported` before anything plays, as a real engine refuses
    /// one for a model that cannot read images. Off by default: the fake
    /// takes a screenshot as a real engine does, and plays its script.
    public private(set) var refusesImages: Bool

    private var turn: TurnState?
    private var signIn: SignInAttempt?

    private struct TurnState {
        let token: Int
        var task: Task<Void, Never>?
        var interrupted = false
    }

    private struct SignInAttempt {
        let token: Int
        let report: AsyncStream<SignInEvent>.Continuation
        var task: Task<Void, Never>?
    }

    public init(
        id: EngineID = .claude,
        script: FakeScript = .designPrototype,
        status: EngineStatus = .ready(Account(email: nil, plan: "max")),
        models: [ModelInfo] = FakeEngine.defaultModels,
        signIn: FakeSignIn? = nil,
        usage: FakeUsage? = nil,
        refusesImages: Bool = false,
        sleeper: Sleeper? = nil
    ) {
        self.id = id
        self.script = script
        configuredStatus = status
        self.models = models
        signInPlan = signIn
        usagePlan = usage
        self.refusesImages = refusesImages
        let now = Date()
        startedAt = now
        // Real time when nil — built here, never as the parameter's default.
        self.sleeper = sleeper ?? { try await TaskSleep.sleepThrowing(for: $0) }
        // The first report, for a fake that starts signed in; one that starts
        // signed out reports once its sign-in completes.
        if case .ready = status, let usage {
            self.usage.publish(usage.snapshot(startedAt: now, observedAt: now))
            usageReports = 1
        }
    }

    /// G5 for the meter and the sign-in too: a consumer is never left
    /// waiting on a fake that has gone.
    deinit {
        signIn?.task?.cancel()
        signIn?.report.finish()
        usage.finish()
    }

    public static let defaultModels = [
        ModelInfo(id: "sonnet", displayName: "Sonnet", isDefault: true),
        ModelInfo(id: "opus", displayName: "Opus", isDefault: false),
    ]

    /// Simulated mode's ChatGPT models: the catalog `model/list` returned in
    /// the 2026-10-05 no-sign-in probe of codex 0.155.1 (ENGINES §4.8), so the
    /// `Model ▸` menu is the shape the real one will be. Ids only a replayed
    /// engine ever receives: simulated mode writes no model choice
    /// (`EnginePreferences.writes` [UI]).
    public static let sampleChatGPTModels = [
        ModelInfo(id: "gpt-6-astra", displayName: "GPT-6-Astra", isDefault: true),
        ModelInfo(id: "gpt-5.6-sol", displayName: "GPT-5.6-Sol", isDefault: false),
        ModelInfo(id: "gpt-5.6-terra", displayName: "GPT-5.6-Terra", isDefault: false),
        ModelInfo(id: "gpt-5.6-luna", displayName: "GPT-5.6-Luna", isDefault: false),
        ModelInfo(id: "gpt-5.5", displayName: "GPT-5.5", isDefault: false),
    ]

    /// The simulated sign-in's page and code. The page is a placeholder on
    /// OpenAI's sign-in host — the one `DeviceCodeChallenge`'s allow-list
    /// admits, so the card shows it exactly as it would a real one. The fake
    /// fetches nothing from it; it opens only if the user clicks `Open
    /// sign-in page`, and the code entered there is visibly not a code.
    public static let placeholderVerificationURL = "https://auth.openai.com/codex/device"
    public static let placeholderUserCode = "FAKE-1234"
    /// The simulated browser sign-in's page: OpenAI's own sign-in host, in
    /// the shape Codex's builds (INFERRED from 0.172.0's strings), with a
    /// loopback `redirect_uri` and nothing of a real flow — no client, no
    /// state — so opening it in simulated mode signs nothing in.
    public static let placeholderAuthURL = "https://auth.openai.com/oauth/authorize?"
        + "redirect_uri=http%3A%2F%2Flocalhost%3A1455%2Fauth%2Fcallback"

    // MARK: Engine

    public func status() async -> EngineStatus { configuredStatus }

    /// A replayed engine is installed unless its script says it is not, so
    /// simulated mode's tiles agree with its cards; nothing is looked for.
    public func installation() async -> EngineInstallation {
        configuredStatus == .notInstalled ? .notFound : .found
    }

    public func warm() async {
        // G4: idempotent, invisible, spends nothing. A real engine spawns a
        // process here and asserts nothing — the invariants can only run on
        // the `system/init` the first message triggers (ARCHITECTURE §3.5).
        warmCount += 1
        effortAtWarm.append(preferredEffort)
        // A real engine logs its CLI version on every spawn (G11, ENGINES §3.1);
        // this is the fake's counterpart, so a fake session is never silence in
        // the unified log. These strings are provenance, never user text, so
        // `.public` is right here and nowhere near a selection or a result.
        EngineLog.fake.notice("FakeEngine warmed — no process spawned, no quota spent")
    }

    /// The effort a warm spawns with (M10a); nothing is live to change.
    public func preferEffort(_ effort: Effort) async {
        preferredEffort = effort
    }

    public func start(_ req: Request) -> AsyncThrowingStream<EngineEvent, Error> {
        firstTurnEfforts.append(req.effort)
        // As every Read-mode engine refuses it (`ReadModeProfileGuard`).
        guard !ReadModeProfileGuard.refuses(req.profile) else {
            EngineLog.fake.error("refusing a request for the act profile: only the act session runs it")
            return Self.single(.error(ReadModeProfileGuard.refusal))
        }
        return begin(userText: req.user, images: FakeImageRecord(req.images))
    }

    public func followUp(_ req: FollowUp) -> AsyncThrowingStream<EngineEvent, Error> {
        begin(userText: req.user, images: FakeImageRecord(req.images))
    }

    public func interrupt() async {
        interruptCount += 1
        guard var state = turn else { return }
        state.interrupted = true
        turn = state
        state.task?.cancel()
    }

    /// The interrupt a *stream termination* routes through, scoped to its turn.
    ///
    /// Only a `.cancelled` termination reaches this — a stream that ends
    /// normally nils its own handler first — so the consumer really did
    /// abandon this turn and the count is owed whenever it is called, even if
    /// the playback task happened to release the turn first.
    ///
    /// The **state** is a different matter and is scoped to the token: a
    /// termination arriving late, from a stream whose turn has already ended,
    /// must never mark or cancel whatever turn is running now.
    private func interrupt(token: Int) {
        interruptCount += 1
        guard var state = turn, state.token == token else { return }
        state.interrupted = true
        turn = state
        state.task?.cancel()
    }

    public func endSession() async {
        // G7: a real engine writes `/clear` here, and only once the current
        // turn has terminated. The fake records the call so the Coordinator
        // tests can assert the ordering.
        endSessionCount += 1
        cursor = 0
    }

    public func listModels() async -> [ModelInfo] { models }

    // MARK: Sign-in and usage (M4)

    /// The simulated sign-in, when the fake has one: for `codeAfter`, the
    /// start; then the placeholder page to open (`.browser`) or the
    /// placeholder page and code (`.deviceCode`); then — as if the user had
    /// finished in the browser — the completion, after which `status()`
    /// reports the plan's account and the meter its first figure. One attempt
    /// at a time, whichever the method, as a real engine holds one login: a
    /// second begin cancels the first, whose report ends `.cancelled`. A
    /// consumer that stops listening abandons its attempt.
    public func beginSignIn(_ method: SignInMethod) async -> AsyncStream<SignInEvent> {
        guard let plan = signInPlan else { return AsyncStream { $0.finish() } }
        endSignIn(with: .cancelled)
        signInsStarted += 1
        let token = signInsStarted
        let (report, continuation) = AsyncStream.makeStream(of: SignInEvent.self)
        signIn = SignInAttempt(token: token, report: continuation)
        continuation.onTermination = { [weak self] termination in
            guard case .cancelled = termination else { return }
            Task { await self?.abandonSignIn(token) }
        }
        signIn?.task = Task { [weak self] in await self?.playSignIn(plan, method: method, token: token) }
        return report
    }

    /// Ends the attempt under way, if any, with `.cancelled`. Harmless when
    /// there is none.
    public func cancelSignIn() async {
        signInCancels += 1
        endSignIn(with: .cancelled)
    }

    /// Re-reports the usage as of now, while signed in: the fake's
    /// counterpart of a real engine asking its server for a fresh figure.
    public func refreshUsage() async {
        publishUsageIfSignedIn()
    }

    private func playSignIn(_ plan: FakeSignIn, method: SignInMethod, token: Int) async {
        guard await signInSleep(plan.codeAfter), isLiveSignIn(token) else { return }
        switch method {
        case .browser:
            // Checked as a real engine's is (`BrowserSignInPage.validated`),
            // so the fake can never hand over a page the card would refuse.
            switch BrowserSignInPage.validated(authURL: Self.placeholderAuthURL) {
            case let .success(page):
                signIn?.report.yield(.browserPage(page))
            case .failure:
                endSignIn(with: .rejectedPage(host: BrowserSignInPage.refusedHost(
                    authURL: Self.placeholderAuthURL, loginID: nil
                )))
                return
            }
        case .deviceCode:
            // Checked as a real engine's is (`DeviceCodeChallenge.validated`),
            // so the fake can never show a page the card would refuse.
            switch DeviceCodeChallenge.validated(verificationURL: Self.placeholderVerificationURL,
                                                 userCode: Self.placeholderUserCode) {
            case let .success(challenge):
                signIn?.report.yield(.challenge(challenge))
            case .failure:
                // Typed, as a real engine's is, so the card says its own words.
                endSignIn(with: .rejectedPage(host: DeviceCodeChallenge.refusedHost(
                    verificationURL: Self.placeholderVerificationURL, userCode: Self.placeholderUserCode
                )))
                return
            }
        }
        guard let completesAfter = plan.completesAfter else { return }
        guard await signInSleep(completesAfter), isLiveSignIn(token) else { return }
        if let failure = plan.failure {
            endSignIn(with: .failed(failure))
            return
        }
        configuredStatus = .ready(plan.account)
        publishUsageIfSignedIn()
        endSignIn(with: .completed)
    }

    /// The consumer went away: the attempt ends, and there is no one left to
    /// tell how.
    private func abandonSignIn(_ token: Int) {
        guard isLiveSignIn(token) else { return }
        endSignIn(with: nil)
    }

    private func isLiveSignIn(_ token: Int) -> Bool {
        signIn?.token == token
    }

    private func endSignIn(with ending: SignInEvent?) {
        guard let attempt = signIn else { return }
        signIn = nil
        attempt.task?.cancel()
        if let ending { attempt.report.yield(ending) }
        attempt.report.finish()
    }

    private func signInSleep(_ duration: Duration) async -> Bool {
        guard duration > .zero else { return !Task.isCancelled }
        do {
            try await sleeper(duration)
        } catch {
            return false
        }
        return !Task.isCancelled
    }

    private func publishUsageIfSignedIn() {
        guard case .ready = configuredStatus, let usagePlan else { return }
        usage.publish(usagePlan.snapshot(startedAt: startedAt, observedAt: Date()))
        usageReports += 1
    }

    /// Whether a turn is still live. The Coordinator tests assert against it;
    /// a real engine has the same state, keyed on its process instead.
    public var hasTurnInFlight: Bool { turn != nil }

    // MARK: Driving the prototype

    /// Force what the next turn does, whatever the script says. This is what a
    /// debug menu drives during the sign-off ("show me the rate-limit card").
    public func setNextTurn(_ turn: FakeTurn?) {
        override = turn
    }

    /// Whether a turn carrying a screenshot is refused (`refusesImages`).
    public func setRefusesImages(_ refuses: Bool) {
        refusesImages = refuses
    }

    // MARK: Turn machinery

    private func begin(userText: String, images: FakeImageRecord) -> AsyncThrowingStream<EngineEvent, Error> {
        // G12: one turn at a time. Actor isolation serialises the calls; it
        // does not prevent a second turn, so this check is the enforcement.
        guard turn == nil else {
            EngineLog.fake.error("a second turn was started while one was in flight; refusing with .busy")
            return Self.single(
                .error(EngineError(kind: .busy, message: "A turn is already in flight (ARCHITECTURE §3.4 G12)."))
            )
        }

        // G8. The fake refuses exactly as a real engine must, so the golden
        // path through PromptBuilder is exercised in M1 rather than in M3.
        guard !UserMessageGuard.isInterceptedAsCommand(userText) else {
            EngineLog.fake.error("refusing a turn whose message begins with a slash (G8)")
            return Self.single(.error(UserMessageGuard.refusal))
        }

        // More screenshots than one, refused as every engine refuses them
        // (`ImageInputGuard`), before the turn counts.
        guard !ImageInputGuard.carriesTooMany(images.count) else {
            EngineLog.fake.error("refusing a turn with \(images.count, privacy: .public) screenshots")
            return Self.single(.error(ImageInputGuard.tooMany(images.count)))
        }

        // A screenshot, refused when the fake is scripted to stand in for a
        // model that cannot read one — as a real engine refuses it
        // (`ImageInputGuard`): before the turn counts, so nothing of it is
        // played or recorded.
        guard images.count == 0 || !refusesImages else {
            EngineLog.fake.error("refusing a turn with \(images.count, privacy: .public) image(s), as scripted")
            return Self.single(.error(ImageInputGuard.refusal(model: nil)))
        }

        turnsStarted += 1
        receivedImages.append(images)
        // ⌘S's draft is answered in its contract, and takes no step of the
        // script (M9 lane M); so is an act's values turn (M8, DESIGN decision
        // 199), with exactly the keys its message asks for.
        let step: FakeTurn
        if userText.hasSuffix(MemoryDraft.instruction) {
            step = .stream(.memoryDraft)
        } else if let keys = PromptBuilder.actValuesKeys(inRequest: userText) {
            step = .stream(.actValues(keys: keys))
        } else {
            step = nextTurn()
        }
        let token = turnsStarted
        // Marked live **here**, synchronously, not inside the playback task: a
        // second `start` issued before the first has had a chance to run must
        // still get `.busy` (G12's fixture test calls `start` twice without
        // awaiting anything in between).
        turn = TurnState(token: token)

        return AsyncThrowingStream<EngineEvent, Error> { continuation in
            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                await play(step, into: continuation, token: token)
            }
            Task { [weak self] in await self?.attach(task: task, to: token) }

            continuation.onTermination = { [weak self] termination in
                // G6: the consumer dropping the stream, or having its Task
                // cancelled, must reach `interrupt()` — not merely stop the
                // playback. `Coordinator`'s single-flight (G12) is written
                // against exactly this path: it cancels and awaits the previous
                // stream instead of calling `interrupt()` itself, so if the
                // interrupt did not happen here it would never happen at all,
                // and in M3 the real engine's `control_request` would silently
                // not be sent.
                //
                // The reason must be read: `.finished` is the ordinary end of a
                // turn and is not an interrupt. It is the only thing that
                // separates the two here, which is why `interrupt(token:)` can
                // then count unconditionally rather than inferring an interrupt
                // from whether the turn happens to still be live.
                task.cancel()
                var consumerCancelled = false
                if case .cancelled = termination { consumerCancelled = true }
                Task { [engine = self] in
                    if consumerCancelled { await engine?.interrupt(token: token) }
                    await engine?.finishTurn(token)
                }
            }
        }
    }

    private func attach(task: Task<Void, Never>, to token: Int) {
        guard var state = turn, state.token == token else {
            // The turn already ended (an instant sleeper can finish a whole
            // stream before this hop runs). Nothing to attach to.
            task.cancel()
            return
        }
        state.task = task
        turn = state
    }

    private func wasInterrupted(_ token: Int) -> Bool {
        guard let state = turn, state.token == token else { return false }
        return state.interrupted
    }

    private func finishTurn(_ token: Int) {
        guard let state = turn, state.token == token else { return }
        turn = nil
    }

    private func nextTurn() -> FakeTurn {
        if let override {
            self.override = nil
            return override
        }
        guard !script.turns.isEmpty else { return .stream(.rewrite) }
        if cursor >= script.turns.count {
            cursor = script.loops ? 0 : script.turns.count - 1
        }
        let step = script.turns[cursor]
        cursor += 1
        return step
    }

    private func play(
        _ step: FakeTurn,
        into continuation: AsyncThrowingStream<EngineEvent, Error>.Continuation,
        token: Int
    ) async {
        let provenance = Self.provenance(of: step)
        currentProvenance = provenance
        EngineLog.fake.notice("FakeEngine replaying \(provenance, privacy: .public)")

        switch step {
        case let .stream(capture):
            // The settle window — the gap between the last delta and `result`,
            // 147–188 ms on the three measured turns — is inside the turn, not
            // after it: the footer still reads `esc Stop` and Esc pressed there
            // must produce an interrupted turn, which carries an all-zero usage
            // and no `result` field (ENGINES §4a L6). So the usage is reported
            // only if the settle completed as well as the deltas.
            var settled = false
            if await stream(capture, limit: nil, into: continuation, token: token) {
                settled = await settle(
                    until: capture.completion,
                    from: capture.deltas.last?.offset,
                    token: token
                )
            }
            // G5: the stream terminates either way, and an interrupted turn maps
            // to `.done` with the partial text kept and no usage
            // (ARCHITECTURE §3.4 G5, §4 transition (c)).
            continuation.yield(.done(settled ? capture.usage : nil))

        case let .interruptedAfter(capture, deltas):
            _ = await stream(capture, limit: deltas, into: continuation, token: token)
            // The measured interrupt result carries an all-zero `usage` and no
            // `result` field, so there is nothing honest to report:
            // `.done(nil)` is "the provider did not say" (ARCHITECTURE §3.2).
            continuation.yield(.done(nil))

        case let .stalls(capture, deltas, silence):
            let streamed = await stream(capture, limit: deltas, into: continuation, token: token)
            let quiet = streamed ? await sleep(silence, token: token) : false
            continuation.yield(.done(quiet ? capture.usage : nil))

        case .empty:
            // Same settle rule as `.stream`: the usage survives only a turn
            // that reached its own `result`.
            var settled = false
            if await stream(.empty, limit: nil, into: continuation, token: token) {
                settled = await settle(
                    until: FakeCapture.empty.completion,
                    from: FakeCapture.empty.deltas.last?.offset,
                    token: token
                )
            }
            continuation.yield(.done(settled ? FakeCapture.empty.usage : nil))

        case let .failure(error):
            // An error turn emits one event and no text, whatever had already
            // been buffered (ARCHITECTURE §3.5 step 5).
            _ = await sleep(.milliseconds(120), token: token)
            continuation.yield(.error(error))
        }

        continuation.finish()
        finishTurn(token)
    }

    /// Yield deltas on the capture's own timeline. Returns false when the turn
    /// was interrupted or the consumer went away part-way through.
    @discardableResult
    private func stream(
        _ capture: FakeCapture,
        limit: Int?,
        into continuation: AsyncThrowingStream<EngineEvent, Error>.Continuation,
        token: Int
    ) async -> Bool {
        var elapsed = Duration.zero
        let deltas = limit.map { Array(capture.deltas.prefix(max(0, $0))) } ?? capture.deltas

        for delta in deltas {
            let wait = delta.offset - elapsed
            guard await sleep(wait > .zero ? wait : .zero, token: token) else { return false }
            elapsed = delta.offset
            continuation.yield(.textDelta(delta.text))
        }
        return true
    }

    /// Wait out the gap between the last delta and the capture's `result`.
    /// Returns false when the turn was interrupted inside that window — which
    /// is a real thing a person does, because the text has stopped growing
    /// while the footer still reads `esc Stop` (DESIGN §9.3).
    @discardableResult
    private func settle(until completion: Duration, from lastDelta: Duration?, token: Int) async -> Bool {
        let remaining = completion - (lastDelta ?? .zero)
        return await sleep(remaining > .zero ? remaining : .zero, token: token)
    }

    /// One line saying where the turn about to play came from.
    private static func provenance(of step: FakeTurn) -> String {
        switch step {
        case let .stream(capture):
            capture.provenance
        case let .interruptedAfter(capture, deltas):
            "\(capture.provenance); interrupted after \(deltas) deltas"
        case let .stalls(capture, deltas, silence):
            "\(capture.provenance); stalls after \(deltas) deltas for \(silence)"
        case .empty:
            FakeCapture.empty.provenance
        case let .failure(error):
            "simulated \(error.kind) — no capture"
        }
    }

    /// Sleep, unless the turn has been interrupted or the consumer has gone.
    /// Returns false when the turn should stop emitting.
    private func sleep(_ duration: Duration, token: Int) async -> Bool {
        if wasInterrupted(token) { return false }
        if Task.isCancelled { return false }
        guard duration > .zero else { return true }
        do {
            try await sleeper(duration)
        } catch {
            return false
        }
        return !wasInterrupted(token) && !Task.isCancelled
    }

    private static func single(_ event: EngineEvent) -> AsyncThrowingStream<EngineEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(event)
            continuation.finish()
        }
    }

    // MARK: Sample errors

    /// A representative `EngineError` per kind, with the message shaped the
    /// way the real one is: the provider's own text where a provider would
    /// have supplied one, a Glint-side description where none exists.
    ///
    /// `message` is **diagnostic** for almost every kind: the popover's
    /// sentence comes from DESIGN §9.4 keyed on `kind`, never from this string
    /// (ARCHITECTURE §3.2).
    ///
    /// **`.rateLimit`, `.overloaded` and `.billing` are the one exception.**
    /// DESIGN §9.4's usage-limit row renders the provider's own message,
    /// trimmed to its first sentence and at most 140 characters, and maps the
    /// other two onto the same card. So those three samples are written as a
    /// provider writes: prose, no error codes, no wire-format names, no
    /// underscored enum values — the things that row opens by forbidding. The
    /// engineering detail that used to sit in them belongs in the log and the
    /// Inspector, not in a string that reaches the popover.
    ///
    /// `.rateLimit`'s message is deliberately **two sentences and 238
    /// characters**, so the default `.everyErrorKind` walkthrough exercises
    /// both cuts — first sentence, then the 140-character cap — and the
    /// two-line tail truncation of DESIGN §6.5 that check 58 asks the M1
    /// sign-off to judge. A sample that fits would make that branch
    /// unreachable in the milestone that exists to look at it.
    public static func sampleError(_ kind: EngineError.Kind, resetAt: Date? = nil) -> EngineError {
        switch kind {
        case .notInstalled:
            EngineError(kind: kind, message: "No `claude` binary on the known paths or in the login shell.")
        case .notSignedIn:
            EngineError(kind: kind, message: "`claude auth status` reports loggedIn=false.")
        case .noPlanAccess:
            EngineError(kind: kind, message: "This plan does not include Claude Code.")
        case .rateLimit:
            EngineError(
                kind: kind,
                // Rendered. Two sentences, 238 characters, first sentence 150 —
                // long enough that both cuts bite. `resetsAt` 1789862400 is the
                // epoch second the `rate_limit_event` of the live run carried
                // (ENGINES §4a L9).
                message: "You've reached your usage limit for this five-hour window, so new requests on this "
                    + "plan won't be answered until the limit resets a little later today. Usage from the "
                    + "weekly window on this account is counted separately and is not affected.",
                resetAt: resetAt ?? Date(timeIntervalSince1970: 1_789_862_400)
            )
        case .overloaded:
            // Rendered, on the same card as `.rateLimit`.
            EngineError(kind: kind, message: "The service is temporarily overloaded and couldn't take this request.")
        case .billing:
            // Rendered, on the same card as `.rateLimit`.
            EngineError(kind: kind, message: "There's a problem with the billing details on this account.")
        case .authFailed:
            EngineError(kind: kind, message: "authentication_failed reported by system/api_retry.")
        case .invariantFailed:
            EngineError(kind: kind, message: "system/init reported 3 tools; the profile declares 0.")
        case .processDied:
            EngineError(kind: kind, message: "The engine process exited mid-stream (signal 15).")
        case .protocolDrift:
            EngineError(kind: kind, message: "A control_response arrived with an unknown subtype.")
        case .cliChanged:
            EngineError(kind: kind, message: "Claude Code changed: its init could not be read.")
        case .shellUnavailable:
            EngineError(kind: kind, message: "Your login shell didn't answer within 10 s, so Glint couldn't look "
                + "for claude on its PATH.")
        case .busy:
            EngineError(kind: kind, message: "A turn is already in flight (ARCHITECTURE §3.4 G12).")
        case .imagesUnsupported:
            EngineError(kind: kind, message: "The turn carries a screenshot and the model cannot read images.")
        case .toolInAnswer:
            EngineError(kind: kind, message: "ChatGPT engine needs attention: a commandExecution item began in a turn")
        case .managed:
            EngineError(kind: kind, message: "ChatGPT engine needs attention: a managed Codex policy is in force")
        case .emptyResult, .timedOut:
            // Declared here for completeness only. Coordinator synthesises
            // both; an engine never emits them (ARCHITECTURE §3.2).
            EngineError(kind: kind, message: "Synthesised by Coordinator, never by an engine.")
        }
    }
}
