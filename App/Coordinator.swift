//  Coordinator.swift — the session state machine, and the only place the four
//  modules meet (ARCHITECTURE §2.1 rule 5, §4, §5).
//
//  Two rules shape everything below and neither is negotiable:
//
//    · **`Coordinator` is the only consumer of an engine stream.** `GlintUI`
//      never sees an `AsyncThrowingStream<EngineEvent, Error>`; it renders a
//      `SessionModel` that this type pushes deltas into, and reports intent
//      back through `PopoverCallbacks` (ARCHITECTURE §2.1 rule 4). That is what
//      lets the M1 prototype run on a recorded capture.
//    · **Nothing is applied without an explicit key press**, and the key press
//      is *reported* by the view, never executed by it (PLAN §4.10, §5).
//
//  Two `EngineError.Kind`s are synthesised on this side and never by an
//  engine: `.timedOut` (the 20 s no-delta deadline) and `.emptyResult` (a
//  turn that ended with no non-whitespace text). ARCHITECTURE §3.2 puts both
//  on this side of the boundary because the UI switches on one `Kind`
//  regardless of who produced the value. Since M5 the decision is
//  `TurnRunLifecycle`'s [UI], one per run, which this type runs.

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

@MainActor
@Observable
final class Coordinator {
    // MARK: Collaborators

    let access: AccessKit
    let registry: EngineRegistry
    let log = Logger(subsystem: "com.iskareth.glint", category: "session")

    let session = SessionModel()
    let panel: PopoverPanelController
    let spark = SparkWindowController()
    private var observer: SelectionObserver?

    // MARK: Holders — one per M5 lane
    //
    // Each lane's state lives in its own holder, created here and owned by
    // that lane; the Coordinator files reach it only through the interface
    // below, so no two lanes edit one file (M5 build plan, lane S2).

    /// `actions.json`, the chips, the per-action engine (lane A1).
    let actions = ActionsWiring()
    /// The text around the selection and What's sent (lane A2).
    let context = ContextWiring()
    /// The voices (lane B).
    let voices = VoiceWiring()
    /// Recall, pinned conversations, the history (lane C).
    let conversations = ConversationBook()
    /// The screenshot (lane D).
    let capture = CaptureWiring()
    /// Memory (M9 lane M; the seam's empty holder).
    let memory = MemoryWiring()
    /// The model & effort list behind the sliders icon (M10a lane P2).
    let modelEffort = ModelEffortWiring()
    /// Act mode: the Review card, the act session, Settings › Actions'
    /// "Connect an action to a tool" (M8 lane C), with the auto opt-ins the
    /// registry was assembled with (`init`).
    let act: ActWiring

    /// Opens the companion window on the Permissions step, with the reason the
    /// step shows: the error row's `Open Settings`, which the user pressed and
    /// so passes none. Installed by `AppDelegate`, because opening a window is
    /// a scene concern. The shortcut pressed while untrusted is an entry of
    /// its own, `openCompanion(.hotkeyUntrusted)`.
    var openPermissions: (OnboardingReason) -> Void = { _ in }
    /// Opens the companion window where an entry leads (`CompanionRouting`
    /// [UI], D22): engine setup is Settings › AI once onboarding is completed
    /// and Choose your AI before; the shortcut pressed while untrusted is
    /// Permissions, saying the key press is what opened it — a window that
    /// opens on a key press has to look like the answer to that key press
    /// (ARCHITECTURE §5, DESIGN §9.1). Installed by `AppDelegate`.
    var openCompanion: (CompanionEntry) -> Void = { _ in }
    /// Runs "Run engine self-test" (`EngineSettings.runSelfTest`) on the engine
    /// the error row names — the one that ran the turn, which after a menu
    /// switch is not the selected one (`ErrorAction.runSelfTest`).
    var runSelfTest: (EngineID) -> Void = { _ in }
    /// Opens the Screenshots setup window (`ScreenshotSetupWindowController`).
    var openScreenshotSetup: () -> Void = {}
    /// Glint's text size as Settings › Appearance keeps it (M10a), read as a
    /// popover opens, and where ⌘−/⌘+/⌘0 keep a change
    /// (`PreferenceStore` [Core]). Installed by `AppDelegate`.
    var loadTextScale: () -> TextScale = { .standard }
    var keepTextScale: (TextScale) -> Void = { _ in }
    /// Settings › Appearance's glass clearness (M10a), read as a popover
    /// opens; the panel publishes it (`glintDesign`). Installed by
    /// `AppDelegate`.
    var loadGlassClearness: () -> GlassClearness = { .default }
    /// What opens Glint for this user now — the chord once a press of it has
    /// arrived, else the double tap (`KeyboardAccess.wayInNow` [Core]) — for
    /// the Connect card's line on how to carry on. Installed by `AppDelegate`,
    /// which holds the hot keys.
    var keyboardWayIn: () -> KeyboardWayIn? = { nil }

    // MARK: Seams the companion's sections set (M6a)

    /// Try it's checklist (D30): what happened, and in which app — a bundle
    /// id and nothing else (`TryItEvent` [UI]; `CompanionGrepTests
    /// .tryItEventsCarryNoContent`). Emitted for every app; the onboarding
    /// section installs it and keeps the practice helper's.
    var onTryItEvent: ((TryItEvent) -> Void)?

    /// Settings › AI's `offer the other AI` (D25, LD7). Off, an error row
    /// never offers the other engine, and the other engine's status is not
    /// waited for before the row (`SessionRules.errorSituation`).
    var offersOtherEngine = true

    /// The updater, as M7 left it (`UpdateController`): whether this build
    /// runs one, and what the user asked it to do. A Claude Code that
    /// changed in a way this Glint does not know offers `Check for updates`
    /// only where `updates.availability` is `.ready` (`Copy.error`,
    /// `.cliChanged`); `AppDelegate` sets both.
    var updates: UpdatesState?
    weak var updateActions: (any UpdatesActions)?

    /// The spark's delay and stay (D9), as Settings › General last applied
    /// them (`applySparkTiming`).
    private(set) var sparkTiming = SparkTiming.default

    // MARK: Session state

    /// The session states that have no panel of their own (ARCHITECTURE §4).
    /// The panel's own states live in `SessionModel.state`.
    enum Phase: Equatable {
        case idle
        case spark
        /// An invocation has been accepted and its read is in flight. It exists
        /// because `open()` awaits three times before it can set `.panel`, and
        /// the read is not fast enough for that gap to be theoretical — a first
        /// touch of Notes measured 183.1 ms and 304.5 ms (APP-COMPAT §8), and
        /// the explicit path is the one allowed to post ⌘C into the user's
        /// document (PLAN §4.6 step 3). Without a phase that changes
        /// *synchronously* with the invocation, a second hotkey press or a
        /// second click on the spark starts a second concurrent session —
        /// two reads, two `beginPrompt`s, two clipboard snapshot/restore cycles
        /// — which breaks ARCHITECTURE §4's "exactly one session exists at a
        /// time". A user who sees nothing happen presses again, so this is the
        /// most likely double-press in the product.
        case opening
        case panel
        /// A notice surface is up: a panel, but never key and never a session
        /// the user is working in. Its own phase because everything that
        /// treated it as `.panel` got it wrong — the hotkey only closed it and
        /// a new selection got no spark, for as long as it stayed.
        case notice
        case applying
        /// A screenshot is being drawn from the popover: the panel is ordered
        /// out (`PopoverPanelController.hideForCapture`) and the session
        /// survives it. A dismissal is ignored; the invocation shortcut
        /// cancels the capture (lane D).
        case capturing
    }

    var phase: Phase = .idle {
        didSet {
            // A popover session begins: `presentPrompt` sets `.panel`, then
            // `beginPrompt` clears the result store. A run still attached to
            // an earlier session leaves the screen first (`RunBook`'s
            // `opening`), so none of its deltas can land in this session's
            // answer.
            if RunBook.opensSession(from: Self.surface(oldValue), to: Self.surface(phase)) { sessionOpening() }
            runIdleWaiters()
            scheduleQuiescentFlush()
        }
    }

    /// The phase as `RunBook.opensSession` [UI] reads it — which decides,
    /// tested, what opens a session. Exhaustive: a new phase does not compile
    /// until it is placed there.
    private static func surface(_ phase: Phase) -> RunBook.Surface {
        switch phase {
        case .idle: .idle
        case .spark: .spark
        case .opening: .opening
        case .panel: .panel
        case .notice: .notice
        case .applying: .applying
        case .capturing: .capturing
        }
    }
    var selection: Selection?
    var target: SelectionTarget?
    var mode: Mode = .ask
    var appName: String = ""
    /// The last turn sent, and whether it continued the conversation — what
    /// ⌘R and Try again repeat, as the same kind of turn. `nil` once its
    /// conversation is forgotten (DESIGN decision 99).
    var lastTurn: LastTurn?
    /// The engine holding this popover session's conversation: the one its
    /// first turn was handed to. Follow-ups go here, not to whichever engine
    /// is selected now. `nil` until a first turn is handed over — a first
    /// turn's request lets go of the old one (`SessionRules
    /// .conversationHolder`) — and again once the conversation is known to
    /// be gone.
    ///
    /// What ⌘S does follows it (M9): it drafts only while an engine holds
    /// the conversation (`MemoryWiring.conversationHoldChanged`).
    var conversationEngine: (any Engine)? {
        didSet { memory.conversationHoldChanged() }
    }
    /// The engine the user switched this session to from an error row —
    /// `Use ChatGPT instead` — where its first turns go while the menu still
    /// names the selected one (`SessionRules.fallback`). For this session
    /// only: dropped when it ends, and when the user picks an engine in the
    /// menu, which is changing the setting (ARCHITECTURE §3.6).
    var fallback: EngineID?

    /// The notice surface's 2.5 s. `noticeLife` decides when it runs.
    var noticeDismissal: Task<Void, Never>?
    /// When the notice goes (DESIGN §3, §9.4), as a tested value [UI]; this
    /// file only runs the timer it asks for.
    var noticeLife = NoticeLifecycle()

    // MARK: Turn state
    //
    // Every turn Glint is running — on screen, finishing in the background
    // after its popover closed, or waiting for its engine — and the order
    // each engine takes them in. Read and written only in this file and in
    // Coordinator+Turns.swift — never in +Request (`AppSplitGrepTests`).
    // Every rule is `RunBook`'s [UI]; this side applies its effects, in
    // order (M5 lane C).

    /// Who runs when on each engine (`RunBook`).
    @ObservationIgnored var runBook = RunBook()
    /// The runs the book knows, and any whose end is still being applied.
    @ObservationIgnored var runs: [RunID: TurnRun] = [:]
    /// The run on screen: the open session's latest. `nil` once it has left
    /// the screen — detached, or its session ended.
    @ObservationIgnored var attachedRun: RunID?
    @ObservationIgnored var lastRunNumber = 0
    /// Book events that arrived while the effects of another were being
    /// applied: handled after it, in order, so no two effect lists
    /// interleave.
    @ObservationIgnored var pendingBookEvents: [RunBook.Event] = []
    @ObservationIgnored var applyingBook = false
    /// What waits for an engine to be quiet and no session to be open:
    /// retiring an engine the user switched away from.
    @ObservationIgnored var quiescentWaiters: [EngineID: [@MainActor () -> Void]] = [:]
    /// Exclusive work — the self-test — accepted while no session was open,
    /// waiting for its engine to be quiet and no session to be open.
    @ObservationIgnored var exclusiveWaiters: [EngineID: [@MainActor () async -> Void]] = [:]
    /// Exclusive work handed to the book, in the order its lane will begin
    /// it.
    @ObservationIgnored var exclusiveQueued: [EngineID: [@MainActor () async -> Void]] = [:]
    @ObservationIgnored var quiescentFlushScheduled = false
    /// The run whose first words Try it has heard of (`TryItEvent
    /// .answerArrived`), so the rest of its deltas say nothing.
    @ObservationIgnored var answerAnnouncedRun: RunID?
    /// ⌘S's draft on screen (M9): a run of its own kind, never the attached
    /// run, never recorded (`RunBook.requestedDraft`). `nil` with none.
    @ObservationIgnored var draftRun: RunID?
    /// An act's values turn on screen (M8): a run of the draft kind — never
    /// recorded, never detached, a first turn in a fresh conversation
    /// (`RunBook.requestedDraft`). `nil` with none.
    @ObservationIgnored var actValuesRun: RunID?

    // MARK: Applying

    /// Recorded when `Applying` begins, so a failed verification can re-show the
    /// panel where it was (DESIGN §4.2).
    var recordedRect: CGRect?
    /// Recorded with it: a session flipped `.above` must come back `.above`, or
    /// the taller Error state grows off the bottom of the screen the placement
    /// had flipped away from (PopoverPanel.reshow).
    var recordedEdge: PopoverEdge?

    /// The write that was actually attempted, so the manual `Paste` recovery
    /// repeats **that** one rather than re-deriving a write from `mode`.
    /// Re-deriving turned a failed Insert into a Replace: the user asked to
    /// insert beside their selection, was told Glint could not confirm it,
    /// pressed the one button offered, and lost the text they had deliberately
    /// chosen not to replace (PLAN §4.7 — the manual path is a repeat, never a
    /// different write, and never an auto-retry).
    var pendingApply: (action: PrimaryAction, insertBelow: Bool)?

    /// The spark is suppressed for 800 ms after an apply, so an insertion cannot
    /// immediately re-trigger the flow (DESIGN §3, decision 13).
    var sparkSuppressedUntil: ContinuousClock.Instant?

    /// Menu-bar `Pause spark` (PLAN §3.7), and the Settings switch the owner
    /// asked for on 2026-10-04. The hotkey keeps working.
    ///
    /// It no longer stops `SelectionObserver`. The observer also reports
    /// activity elsewhere, which is what ends a notice the pointer is resting
    /// on; with the spark paused that went silent, and a hovered notice could
    /// stay up indefinitely again. Pausing now dismisses the spark and lets
    /// `gestureDetected` drop every gesture, which it already did.
    ///
    /// M6b: and the observer stops reporting gestures at all
    /// (`SparkGate.reportsGestures`), so a paused spark no longer debounces,
    /// dwells on and resolves every selection only to drop it. Applied
    /// before the guard, so un-pausing turns it back on, and again to every
    /// observer `startObserving` builds.
    var sparkPaused = false {
        didSet {
            observer?.setReportsGestures(SparkGate.reportsGestures(paused: sparkPaused))
            guard sparkPaused else { return }
            spark.dismiss()
            if phase == .spark { phase = .idle }
        }
    }

    /// `Coordinator` owns the result text, not the panel: ordering the panel out
    /// in `Applying` cannot lose it (ARCHITECTURE §4).
    var resultText: String { session.result.text }

    /// How long a row that can offer the switch waits for the other engine's
    /// status (`SessionRules.checksOtherEngineFirst`). A bound, not a
    /// measurement: Codex's check starts `codex app-server` when none is
    /// running, and how long that takes on this Mac is unmeasured. Past it
    /// the row shows with what was known.
    static let otherEngineCheckBudget: Duration = .seconds(2)

    init(access: AccessKit, registry: EngineRegistry) {
        self.access = access
        self.registry = registry
        // Lane B's opt-in store, as the registry was assembled — kept in
        // `UserDefaults`, or in memory only when simulated (D37).
        act = ActWiring(optIns: registry.actOptIns)
        panel = PopoverPanelController(model: session)
        installCallbacks()
        // Last, once the coordinator is whole.
        actions.host = self
        context.host = self
        voices.host = self
        conversations.host = self
        capture.host = self
        memory.host = self
        modelEffort.host = self
        act.host = self
    }

    /// No session is open: exclusive work — the self-test, the keep-warm
    /// teardown, the respawn after a sign-in — may reset an engine's
    /// conversation without resetting the user's.
    var isIdle: Bool { phase == .idle || phase == .spark }

    /// What waits for no session to be open: `runExclusivelyWhenIdle`'s work
    /// — the keep-warm teardown and the respawn after a sign-in (D24, D26) —
    /// which then queues in the engine's own lane. The self-test no longer
    /// waits here: since M6a it runs inline in Settings › AI, with no alert,
    /// and asks `runExclusively` itself (D23).
    private var idleWaiters: [@MainActor () -> Void] = []

    /// Never inline, even when already idle: the caller may be in the middle
    /// of a turn's own bookkeeping or of the transition to idle, and a waiter
    /// runs once that has settled (`flushIdleWaiters` re-checks).
    func whenIdle(_ action: @escaping @MainActor () -> Void) {
        idleWaiters.append(action)
        runIdleWaiters()
    }

    private var idleFlushScheduled = false

    /// Schedules the waiters on the main run loop, never as a main-actor job,
    /// so they run after the call that released them has returned. The run
    /// loop was chosen for the self-test's modal alert — a modal loop entered
    /// from a main-actor job held back every other main-actor job, a session
    /// ending's interrupt and `/clear` among them (measured by the 2026-10-05
    /// review) — which M6a retired (D23); no waiter is modal now.
    private func runIdleWaiters() {
        guard isIdle, !idleWaiters.isEmpty, !idleFlushScheduled else { return }
        idleFlushScheduled = true
        RunLoop.main.perform(inModes: [.default]) { [self] in
            MainActor.assumeIsolated { flushIdleWaiters() }
        }
    }

    /// Re-checked when it runs, not only when it was scheduled: several paths
    /// pass through idle and leave it in the same call — a hotkey that ends a
    /// notice and opens a popover — and the waiters wait for the next idle.
    private func flushIdleWaiters() {
        idleFlushScheduled = false
        guard isIdle else { return }
        let waiting = idleWaiters
        idleWaiters = []
        for action in waiting { action() }
    }

    // MARK: - Lifecycle

    func start() {
        panel.onDismiss = { [weak self] reason in self?.dismiss(reason) }
        spark.onActivate = { [weak self] in self?.sparkClicked() }
        spark.onAutoDismiss = { [weak self] in self?.sparkFaded() }
        startObserving()
    }

    /// `AppDelegate` calls this on terminate. Nothing else undoes
    /// `AXEnhancedUserInterface` on the apps Glint prepared (PLAN §4.6 step 2).
    func shutdown() async {
        stopObserving()
        // Every run, on screen or in the background, ends with the engines,
        // through the book as sleep ends it: recorded as cut off, and in a
        // pinned conversation written so. Cancelling the streams alone let
        // each end as a whole answer, which a pinned conversation kept on
        // disk for ⏎ to write after the next launch (the 2026-10-08 review).
        enginesWillStopForQuit()
        panel.invalidate()
        spark.dismiss()
        // First, because it is the only one that is the user's property. A
        // paste waits up to eight seconds for its read receipt, and for that
        // whole window the user's clipboard is gone and Glint's answer is in
        // its place, with the panel hidden and nothing on screen to say so.
        // Quitting there used to end the process still holding it
        // (TextInserter.restorePendingNow). This runs inside
        // `applicationShouldTerminate`'s `.terminateLater` window, so there is
        // time — but only because someone asks.
        await access.inserter.restorePendingNow()
        await access.reader.unprepareAll()
        // A pinned conversation's last turn, and a Forget made just before
        // the quit, reach the disk before the process ends.
        await conversations.finishWriting()
        // A memory ⏎ was pressed for, within its bound (M9).
        await memory.finishWriting()
        // An act ends with the app, and nothing spawns after (M8): before
        // its allow nothing was approved; after it, it may have happened.
        await act.shutdown()
    }

    /// The passive spark needs the Accessibility grant and the global event
    /// monitors; the hotkey needs neither (Carbon hot keys). While untrusted
    /// this stays off and the menu-bar dot is what says so (ARCHITECTURE §5).
    private func startObserving() {
        guard observer == nil, access.isTrusted() else { return }
        // The delay Settings › General chose, for an observer started after
        // it was chosen — the grant arriving, say.
        var configuration = SelectionObserver.Configuration()
        configuration.dwell = sparkTiming.delay
        let observer = access.makeObserver(configuration: configuration, onActivity: { [weak self] in
            self?.activityElsewhere()
        }) { [weak self] target in
            self?.gestureDetected(target)
        }
        // The grant can arrive while the spark is paused: the new observer
        // starts out told so (M6b).
        observer.setReportsGestures(SparkGate.reportsGestures(paused: sparkPaused))
        observer.start()
        self.observer = observer
    }

    /// Settings › General's spark timing (D9): the delay reaches the live
    /// observer's next gesture and any observer started later; the stay
    /// reaches the next spark. A spark or a gesture already under way keeps
    /// its own.
    func applySparkTiming(_ timing: SparkTiming) {
        sparkTiming = timing
        observer?.setDwell(timing.delay)
        spark.autoDismissAfter = timing.stay
    }

    private func stopObserving() {
        observer?.stop()
        observer = nil
        spark.dismiss()
        if phase == .spark { phase = .idle }
    }

    /// Called when the Accessibility grant may have changed (app activation).
    func accessibilityTrustChanged() {
        if access.isTrusted() { startObserving() } else { stopObserving() }
    }

    // MARK: - Invocation

    /// The global shortcut — the one trigger M1 wires end to end, for the
    /// chord and the double tap alike, with a selection or without one (an
    /// empty read opens Ask, or Compose at a caret). The binding itself lives
    /// in `Hotkey.swift`; PLAN §10 records the decisions that replaced the
    /// shipped ⌥⇧Space default with a double tap — of ⌥ after the M1 gate,
    /// because ⌥⇧Space's one-modifier slip types a non-breaking space over the
    /// user's selection; of ⌃ from 2026-10-04, when ⌥⌥ turned out to be the
    /// Claude app's own; of ⇧ from 2026-11-05 (DESIGN decision 246) — and then
    /// with ⌃Space on 2026-11-12, the owner's choice (decision 251).
    func invokeFromHotkey() {
        // One line per press, so a capture answers the first question a lost
        // selection raises: did Glint see the key at all? Silence in the log
        // where the user says they pressed it means the press went to their app
        // instead — the fault `HotkeyController` verifies for (Hotkey.swift).
        // Phase and trust are app state, never user content (CLAUDE.md).
        log.debug("hotkey pressed — phase \(String(describing: self.phase), privacy: .public)")

        // The hotkey is ignored during `Applying`: once ⌘V is posted there is
        // nothing to cancel, and a second session may never exist
        // (DESIGN §4.2, ARCHITECTURE §4).
        guard phase != .applying else {
            log.debug("hotkey ignored: an insertion is in flight")
            return
        }

        // The second press of a double press, while the first one's read is
        // still running. Ignored rather than toggled: there is nothing on
        // screen to close yet, and starting a second read would post a second
        // ⌘C into the user's document (ARCHITECTURE §4, PLAN §4.6 step 3).
        guard phase != .opening else {
            log.debug("hotkey ignored: a read is already in flight")
            return
        }

        // A screenshot being drawn: the press is the way out of it, like Esc,
        // and the popover comes back (lane D). Nothing new starts.
        guard phase != .capturing else {
            log.debug("hotkey during a capture: cancelling it")
            capture.cancel()
            return
        }

        // A notice is not a popover the user opened, and closing it is not what
        // the press asked for: it goes, and the press carries on.
        if phase == .notice { dismiss(.noticeEnded) }

        // A second press while a popover is open closes it, the way Esc does.
        // DESIGN does not cover this; a toggle is the least surprising reading
        // of "exactly one session exists at a time".
        if phase == .panel {
            dismiss(.hotkeyToggle)
            return
        }

        guard access.isTrusted() else {
            log.notice("hotkey pressed while Accessibility is not granted; opening onboarding")
            openCompanion(.hotkeyUntrusted)
            return
        }

        // Synchronous with the invocation, **before** any `await`: the guards
        // above are what make a second press a no-op, and they can only work if
        // the phase has already moved by the time the next press is delivered.
        phase = .opening
        Task { await beginFromHotkey() }
    }

    /// The frontmost application is resolved through the accessibility API, not
    /// `NSWorkspace.frontmostApplication`: `FrontmostResolver` tries
    /// `AXFocusedApplication`, then the focused element's owning pid, and only
    /// then `NSWorkspace` (measured — `Tools/spike-ax.swift`). It is awaited off
    /// the main actor because the call is blocking and this path must produce a
    /// popover immediately.
    private func beginFromHotkey() async {
        guard let (app, route) = await access.frontmost.resolve() else {
            log.error("hotkey: no route reported a frontmost application")
            // Every exit from this path has to leave `.opening`, or a refused
            // read strands the phase and the next press is swallowed for good.
            if phase == .opening { phase = .idle }
            return
        }
        log.debug("hotkey target via \(route.rawValue, privacy: .public)")
        let target = SelectionTarget(app: app, mouseUpPoint: nil, trigger: .explicit)
        await open(target: target, morphingFromSpark: false)
    }
}
