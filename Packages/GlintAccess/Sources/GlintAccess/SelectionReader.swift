//  SelectionReader.swift — the strategy chain of PLAN §4.6, and the 80 ms race.
//
//  An actor, because every `AXUIElement` it touches must be owned by exactly
//  one isolation domain and must never escape it (ARCHITECTURE §2.2). Its
//  executor is a dedicated serial `DispatchQueue` rather than the cooperative
//  pool: accessibility calls are synchronous and bounded only by the
//  per-element messaging timeout, and a first touch of a cold app was measured
//  at 183 ms and 304 ms (APP-COMPAT §8) — blocking a cooperative thread for
//  that long would stall unrelated work in the app.
//
//  The three outcomes of PLAN §4.6 step 4 are returned, not acted on. Whether a
//  spark appears is `Coordinator`'s decision: this module reports what it
//  learned and how long it took to learn it.

import CoreGraphics
import Dispatch
import Foundation
import GlintCore

/// The result of a passive read run under a budget (PLAN §4.6 step 4).
///
/// Every case carries a `Selection`, so the caller always has the detect-time
/// facts — pid, bundle id, and an anchor from the mouse-up point — even when
/// nothing was read. That is what lets the spark be placed over a selection
/// whose text is not known yet.
public enum PassiveReadOutcome: Sendable, Equatable {
    /// Answered inside the budget, with at least one non-whitespace character.
    case text(Selection)
    /// Answered inside the budget with nothing. "The case that keeps the spark
    /// honest, and the common case in a warm app" (PLAN §4.6 step 4).
    case empty(Selection)
    /// The budget expired first. The read is still running behind this answer;
    /// its result is discarded, and the explicit chain runs on click.
    case budgetExceeded(Selection)
    /// A blocking guard refused **before any read happened** (ARCHITECTURE §6,
    /// step 5a).
    case blocked(ReadRefusal, Selection)

    public var selection: Selection {
        switch self {
        case let .text(selection), let .empty(selection),
             let .budgetExceeded(selection), let .blocked(_, selection):
            selection
        }
    }

    /// True only for `.text`. Deliberately not called `showSpark`: the spark
    /// also depends on the profile's spark policy and on the trigger, and that
    /// decision is not this module's (PLAN §4.6 step 4).
    public var hasReadableText: Bool {
        if case .text = self { return true }
        return false
    }
}

public actor SelectionReader {
    public struct Configuration: Sendable {
        /// PLAN §4.6 step 4. "A starting value to be tuned in M2 against the
        /// matrix, not a measured optimum."
        public var passiveBudget: Duration = .milliseconds(80)
        /// Per element, never system-wide (PLAN §4.6 step 3).
        public var messagingTimeout: Double = 0.3
        public var selectionCap: Int = TextCleaning.selectionCap
        /// The downward web-area search is what finds a Chromium page when
        /// focus is not inside it. It is capped harder on the passive path,
        /// where the budget is 80 ms, than on the explicit one, where the user
        /// is waiting for a popover and correctness matters more than latency.
        public var passiveDescentCap: Int = 48
        public var explicitDescentCap: Int = 200
        /// Guards a cyclic or pathological `AXParent` chain, nothing else.
        public var ancestorWalkCap: Int = 64
        /// How long to wait for an app to service a menu-Copy or ⌘C. It is a
        /// **cap on a poll**, not a sleep: the cycle stops as soon as the
        /// pasteboard's change count moves. 120 ms is a guess, not a
        /// measurement — `Tools/spike-ax.swift` has no induced-⌘C command, so
        /// this strategy pair has no live-tested reference at all.
        public var copySettle: Duration = .milliseconds(120)
        /// How often the change count is read while waiting for that copy.
        public var copyPoll: Duration = .milliseconds(10)
        /// Menu items examined while looking for Edit ▸ Copy. Explicit path
        /// only, and a bound rather than a budget: a menu bar with more items
        /// than this is pathological, not slow.
        public var menuScanCap: Int = 400

        public init() {}
    }

    // Internal rather than private so the reader's extensions make their
    // calls through the same client, guards, clock and timeouts as the
    // chain. (M5's surrounding-text read was one; it went with D1 in M10a —
    // no text beyond the selection is read.)
    let ax: any AXClient
    /// The profile table as Settings leaves it (`LiveAppProfiles`). A read
    /// takes one snapshot at its start (`read`), a preparation one with its
    /// generation (`prepareIfNeeded`); neither asks again after an `await`.
    nonisolated let liveProfiles: LiveAppProfiles
    /// One snapshot of the table, for a caller that resolves one app now.
    nonisolated var profiles: AppProfiles { liveProfiles.current }
    nonisolated let guardRail: GuardRail
    nonisolated let clock: any Clock
    nonisolated let configuration: Configuration
    private let pasteboard: any Pasteboard
    private nonisolated let clipboard: ClipboardLock
    private let poster: any EventPoster
    private let screens: any ScreenGeometry
    /// Where a `ReadTrace` goes. `NoInspection` by default, so nothing in the
    /// tests or the live app pays for it unless the Inspector is wired.
    private nonisolated let inspection: any InspectionSink

    /// Apps whose AX tree has been prepared this session, **with what**, and
    /// **for which bundle id** (PLAN §4.6 step 2). The preparation is recorded
    /// because one of the two has to be undone and this is the only place
    /// that knows which was used; the bundle id, because a later table may
    /// resolve the same app differently — excluded since, or the preparation
    /// switched off — and the reconcile has to ask (M6a, D11).
    ///
    /// `.none` is recorded too, so an app that needs nothing is not looked up
    /// on every gesture; the reconcile drops those records whenever the table
    /// moves, so a switch turned back on or an exclusion removed is seen at
    /// the next selection.
    private var preparedApps: [pid_t: PreparedApp] = [:]

    struct PreparedApp: Equatable {
        let bundleID: String
        let preparation: AXPreparation
    }

    /// The `LiveAppProfiles` generation `preparedApps` was last reconciled
    /// against; nil before the first preparation.
    private var reconciledGeneration: UInt64?

    /// The change count seen when an induced copy was **given up on** — the
    /// poll expired without the pasteboard moving.
    ///
    /// The chain runs 3c and then 3d, so a copy that lands late is still on the
    /// clipboard when the next cycle snapshots. That snapshot would be the
    /// user's own *selection*, and at the end of 3d Glint would write it back
    /// as "the user's clipboard" — making the loss permanent. When this value
    /// is set and the change count has moved since, the next cycle refuses
    /// rather than compounding, and says so at `.error`.
    private var abandonedCopyChangeCount: Int?

    private nonisolated let executorQueue = DispatchSerialQueue(
        label: "com.iskareth.glint.selection-reader", qos: .userInitiated
    )

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        executorQueue.asUnownedSerialExecutor()
    }

    public init(
        ax: any AXClient,
        liveProfiles: LiveAppProfiles,
        guardRail: GuardRail,
        pasteboard: any Pasteboard,
        clipboard: ClipboardLock,
        poster: any EventPoster,
        clock: any Clock,
        screens: any ScreenGeometry,
        configuration: Configuration = Configuration(),
        inspection: any InspectionSink = NoInspection()
    ) {
        self.ax = ax
        self.inspection = inspection
        self.liveProfiles = liveProfiles
        self.guardRail = guardRail
        self.pasteboard = pasteboard
        self.clipboard = clipboard
        self.poster = poster
        self.clock = clock
        self.screens = screens
        self.configuration = configuration
    }

    /// A reader over a fixed table, which no setting changes — the test
    /// harnesses' shape before M6a, kept so they build unchanged.
    public init(
        ax: any AXClient,
        profiles: AppProfiles,
        guardRail: GuardRail,
        pasteboard: any Pasteboard,
        clipboard: ClipboardLock,
        poster: any EventPoster,
        clock: any Clock,
        screens: any ScreenGeometry,
        configuration: Configuration = Configuration(),
        inspection: any InspectionSink = NoInspection()
    ) {
        self.init(ax: ax, liveProfiles: LiveAppProfiles(base: profiles), guardRail: guardRail,
                  pasteboard: pasteboard, clipboard: clipboard, poster: poster, clock: clock,
                  screens: screens, configuration: configuration, inspection: inspection)
    }

    // MARK: - PLAN §4.6 step 4: race the read

    /// Runs the passive chain under `configuration.passiveBudget` and reports
    /// which of the three outcomes happened.
    ///
    /// Nonisolated on purpose: the budget must be able to expire while the read
    /// is still inside the actor. A task group cannot express that — it awaits
    /// its children at scope exit, which would hand the budget straight back to
    /// the read — so the two racers settle a latch and the loser is told to
    /// stop.
    ///
    /// **The loser is cancelled, not abandoned.** The read holds this actor's
    /// serial executor for its whole duration, and the call that lost the race
    /// is by definition the one against a cold or wedged app. Left running it
    /// would queue the spark click's own `explicitRead` — which PLAN §4.6 step
    /// 4 *requires* on exactly this path — behind up to tens of seconds of
    /// bounded-but-slow accessibility calls. So the read is given the same
    /// deadline the budget task sleeps for, checks it and `Task.isCancelled` at
    /// every loop boundary, and is cancelled the moment the latch settles.
    /// Cancellation cannot interrupt an accessibility call already in flight —
    /// nothing can; that one is bounded by the per-element messaging timeout —
    /// but it stops the next one from being made.
    public nonisolated func passiveRead(_ target: SelectionTarget) async -> PassiveReadOutcome {
        let latch = RaceLatch<PassiveReadOutcome>()
        let fallback = target.emptySelection()
        let started = clock.now()
        let deadline = started.advanced(by: configuration.passiveBudget)

        let reading = Task {
            let outcome = await self.read(target, allowExplicit: false, deadline: deadline)
            latch.settle(outcome)
        }
        let budget = Task { [clock, configuration] in
            try? await clock.sleep(for: configuration.passiveBudget)
            latch.settle(.budgetExceeded(fallback))
        }

        // A cancelled caller settles the latch itself: `withCheckedContinuation`
        // is not cancellable and both racers are unstructured, so without this
        // the caller would wait for a race it no longer cares about.
        let outcome = await withTaskCancellationHandler {
            await latch.wait()
        } onCancel: {
            latch.settle(.budgetExceeded(fallback))
        }
        reading.cancel()
        budget.cancel()

        let elapsed = clock.now() - started
        switch outcome {
        case .budgetExceeded:
            AccessLog.read.info("""
            passive read exceeded its budget in \(target.bundleID, privacy: .public) after \
            \(elapsed.milliseconds, privacy: .public) ms — the spark is shown with no text and the \
            explicit chain runs on click
            """)
        case let .text(selection):
            AccessLog.read.debug("""
            passive read of \(target.bundleID, privacy: .public) answered \
            \(selection.text.count, privacy: .public) chars in \(elapsed.milliseconds, privacy: .public) ms
            """)
        case .empty:
            AccessLog.read.debug("""
            passive read of \(target.bundleID, privacy: .public) answered nothing in \
            \(elapsed.milliseconds, privacy: .public) ms — no spark
            """)
        case .blocked:
            break
        }
        return outcome
    }

    /// The explicit chain (spark click or hotkey): everything the passive path
    /// does, plus menu-Copy and ⌘C where the profile allows them, and no
    /// budget — the user is waiting for a popover, not for a spark.
    public func explicitRead(_ target: SelectionTarget) async -> PassiveReadOutcome {
        await read(target, allowExplicit: true, deadline: nil)
    }

    /// The AX-only re-read the insertion pipeline takes before writing
    /// (ARCHITECTURE §7 step 1). **Strategies 3a and 3b only, never 3c or 3d**:
    /// each clipboard strategy carries its own snapshot/restore, and running
    /// one 200 ms before the inserter's snapshot nests two restore cycles — the
    /// inserter would snapshot Glint's own copied text and "restore" that as
    /// the user's clipboard.
    public func axOnlyRead(_ target: SelectionTarget) async -> PassiveReadOutcome {
        await read(target, allowExplicit: false, deadline: nil)
    }

    /// ARCHITECTURE §5 step 4: Read mode offers `⌘⏎ Insert` only while the
    /// source app reports an editable focused element. Asked twice per session
    /// — when the popover opens and when a result completes — and never polled.
    /// **The same test `isEditable` applies to the selection**, and it has to
    /// be: ARCHITECTURE §5 step 4 defines this as "§6 step 6's test applied to
    /// the *focused* element rather than to the selection", and §6 step 6 is
    /// settable, **or** an editable role, **or** an `AXEditableAncestor` hint.
    ///
    /// The third clause is the one that matters here. A web composer — Gmail's
    /// compose box, the Slack message box when it reports as a contenteditable
    /// group — answers neither a settable `AXSelectedText` nor an editable
    /// role; `AXEditableAncestor` is the only signal that says it is editable.
    /// Omitting it here made the same element editable in the `Selection` and
    /// not editable for the footer, and `⌘⏎ Insert` disappeared in exactly the
    /// app class Glint exists for. One helper, so the two cannot drift again.
    public func editableFocusAvailable(pid: pid_t) -> Bool {
        let app = ax.application(pid: pid)
        ax.setMessagingTimeout(configuration.messagingTimeout, on: app)
        guard let focused = ax.element(AXAttribute.focusedUIElement, of: app) else { return false }
        ax.setMessagingTimeout(configuration.messagingTimeout, on: focused)
        let role = ax.string(AXAttribute.role, of: focused) ?? ""
        let subrole = ax.string(AXAttribute.subrole, of: focused) ?? ""
        if guardRail.afterFocus(role: role, subrole: subrole) != nil { return false }
        let editable = editability(of: focused, role: role, subrole: subrole)
        AccessLog.read.debug("""
        editable focus in pid \(pid, privacy: .public): \(editable, privacy: .public) \
        role=\(role.isEmpty ? "(none)" : role, privacy: .public) \
        subrole=\(subrole.isEmpty ? "(none)" : subrole, privacy: .public)
        """)
        return editable
    }

    /// PLAN §4.6 step 2, once per running app, from its profile. Idempotent and
    /// cheap; the Chromium tree is usable roughly 2 s later, which is the
    /// caller's problem, not this method's.
    ///
    /// A preparation that **threw** is not recorded, so the next invocation
    /// tries again. Recording it regardless meant that one failed write — an
    /// app still launching, a tree not yet built — disabled the preparation for
    /// that process for the rest of the session, silently and permanently.
    ///
    /// **The table is checked before the record** (M6a, D11). The profiles can
    /// change while Glint runs — an app excluded, the preparation switched off
    /// or on — and a record decided against an older table would otherwise
    /// stand until the app quit: a `.none` surviving the switch coming back
    /// on, a prepared Chrome staying prepared after it was excluded. So the
    /// table and its generation are taken once, the records reconciled
    /// against it when the generation moved, and only then is this app
    /// decided — all inside the actor, with no `await` in between, so no
    /// preparation runs on a record the table has already overtaken.
    public func prepareIfNeeded(_ target: SelectionTarget) {
        let (profiles, generation) = liveProfiles.snapshot
        reconcile(against: profiles, generation: generation)
        guard preparedApps[target.pid] == nil else { return }
        let preparation = Self.preparation(of: target.bundleID, in: profiles)
        let attribute: String
        switch preparation {
        case .none:
            // Spelled out: a bare `.none` here is `Optional.none`, which
            // would read as "nothing to record".
            preparedApps[target.pid] = PreparedApp(bundleID: target.bundleID, preparation: AXPreparation.none)
            return
        case .axManualAccessibility: attribute = AXAttribute.manualAccessibility
        case .axEnhancedUserInterface: attribute = AXAttribute.enhancedUserInterface
        }
        let app = ax.application(pid: target.pid)
        ax.setMessagingTimeout(configuration.messagingTimeout, on: app)
        do {
            try ax.setAttribute(attribute, of: app, to: .bool(true))
            preparedApps[target.pid] = PreparedApp(bundleID: target.bundleID, preparation: preparation)
            AccessLog.profile.info("""
            prepared \(target.bundleID, privacy: .public) (pid \(target.pid, privacy: .public)) \
            with \(attribute, privacy: .public)
            """)
        } catch {
            // Expected on plenty of apps, and unverifiable by read-back in both
            // app classes that need it (APP-COMPAT Q12). Not an error path —
            // but it is not recorded either, so a later invocation retries.
            AccessLog.profile.debug("""
            preparation of \(target.bundleID, privacy: .public) with \(attribute, privacy: .public) \
            did not take: \(String(describing: error), privacy: .public) — it will be retried
            """)
        }
    }

    /// The inverse of `prepareIfNeeded`, for the one preparation that has one.
    ///
    /// PLAN §4.6 step 2 and ARCHITECTURE §6 step 2 both say
    /// `AXEnhancedUserInterface` is unset "when Glint quits or the profile
    /// toggle is off": the flag has known side effects on window managers —
    /// Rectangle turns it off before resizing — which is also why it is a
    /// user-visible Settings toggle. Without this, one run of Glint leaves
    /// every Chromium browser the user touched in enhanced-accessibility mode
    /// until that browser is relaunched.
    ///
    /// `.axManualAccessibility` is deliberately **not** undone. It is
    /// write-only on Electron and has no documented unset; the asymmetry is the
    /// platform's, not an omission here.
    public func unprepare(pid: pid_t) {
        guard let record = preparedApps.removeValue(forKey: pid),
              record.preparation == .axEnhancedUserInterface
        else { return }
        let app = ax.application(pid: pid)
        ax.setMessagingTimeout(configuration.messagingTimeout, on: app)
        do {
            try ax.setAttribute(AXAttribute.enhancedUserInterface, of: app, to: .bool(false))
            AccessLog.profile.info("unset AXEnhancedUserInterface on pid \(pid, privacy: .public)")
        } catch {
            // The app may already be gone, which is the same as nothing to undo.
            AccessLog.profile.debug(
                "AXEnhancedUserInterface could not be unset on pid \(pid, privacy: .public)")
        }
    }

    /// Every app prepared this session, on terminate (PLAN §4.6 step 2).
    /// Since M6a the Settings switch does not come through here: turning it
    /// off is a table change, and `profilesChanged()` unsets what the new
    /// table no longer prepares — with the switch off, every Chromium app.
    public func unprepareAll() {
        for pid in Array(preparedApps.keys) { unprepare(pid: pid) }
    }

    /// Settings changed the table: reconcile now, so a newly excluded app or
    /// a switch turned off is unprepared at once rather than at the next
    /// gesture (M6a, D11). It is the same reconcile `prepareIfNeeded` runs
    /// first, so calling this late — or not at all — never lets a preparation
    /// be decided against a stale record; it only delays the unsetting.
    public func profilesChanged() {
        let (profiles, generation) = liveProfiles.snapshot
        reconcile(against: profiles, generation: generation)
    }

    /// Brings `preparedApps` in line with one table, when its generation is
    /// not the one the records were last reconciled against:
    ///
    ///  - every `.none` record is dropped, so the next selection decides that
    ///    app again — a switch turned back on, an exclusion removed;
    ///  - every prepared app whose bundle id now resolves to no preparation
    ///    (newly excluded, or the switch off) is `unprepare`d, which unsets
    ///    `AXEnhancedUserInterface`, leaves `AXManualAccessibility` (it has no
    ///    unset) and drops the record either way;
    ///  - every other record is left exactly as it is.
    private func reconcile(against profiles: AppProfiles, generation: UInt64) {
        guard reconciledGeneration != generation else { return }
        reconciledGeneration = generation
        for (pid, record) in preparedApps {
            if record.preparation == .none {
                preparedApps[pid] = nil
            } else if Self.preparation(of: record.bundleID, in: profiles) == .none {
                AccessLog.profile.info("""
                \(record.bundleID, privacy: .public) (pid \(pid, privacy: .public)) is no longer prepared: \
                the profiles changed
                """)
                unprepare(pid: pid)
            }
        }
    }

    /// What `bundleID` is prepared with under `profiles`: nothing for an
    /// excluded app, whatever its row says.
    private static func preparation(of bundleID: String, in profiles: AppProfiles) -> AXPreparation {
        let profile = profiles.profile(forBundleID: bundleID)
        return profile.excluded ? .none : profile.prepare
    }

    /// An app quit, so a relaunched one is prepared again. The Chromium flag is
    /// unset on the way out; against a process that is already gone the write
    /// simply fails, which is the same outcome as having nothing to undo.
    public func forget(pid: pid_t) { unprepare(pid: pid) }

    // MARK: - The chain (PLAN §4.6 step 3)

    /// `deadline` is set on the passive path only and is the same instant the
    /// budget racer sleeps to. It is checked at every loop boundary, alongside
    /// `Task.isCancelled`, so that a read which has already lost the race stops
    /// making accessibility calls instead of holding this actor's executor.
    ///
    /// Internal rather than private so the deadline can be pinned on its own,
    /// driven entirely by the injected clock. The *race* still needs real time
    /// — it exists to outrun a synchronous call that nothing can interrupt, so
    /// a virtual clock cannot stand in for it — but the cooperative half is
    /// deterministic and is tested that way.
    func read(_ target: SelectionTarget, allowExplicit: Bool,
              deadline: ContinuousClock.Instant?) async -> PassiveReadOutcome
    {
        // One snapshot of the table for the whole read, shadowing `profiles`:
        // the guard, the chain and the trusted caret below are all decided
        // against the same answer (CLAUDE.md pattern 5).
        let profiles = liveProfiles.current
        let profile = profiles.profile(forBundleID: target.bundleID)

        // One trace per read, emitted on every exit through the `defer` below —
        // including the refusals, which are the exits an Inspector most needs
        // to show, because they are the ones that are silent on screen
        // (PLAN §4.6 step 5). `ReadTrace` holds structure only and cannot carry
        // a selection, so this costs nothing in privacy terms (Inspection.swift).
        let began = clock.now()
        var trace = ReadTrace(target: target, allowExplicit: allowExplicit,
                              budgeted: deadline != nil, profile: profile)
        defer {
            trace.durationMilliseconds = Int((clock.now() - began).milliseconds)
            inspection.record(trace)
        }
        // Only meaningful within one read: 3c and 3d run back to back and a
        // late 3c copy is 3d's problem. Nothing carries across invocations.
        abandonedCopyChangeCount = nil
        AccessLog.read.debug("""
        read begins in \(target.bundleID, privacy: .public) pid=\(target.pid, privacy: .public) \
        trigger=\(target.trigger.rawValue, privacy: .public) \
        explicit=\(allowExplicit, privacy: .public) budgeted=\(deadline != nil, privacy: .public) \
        family=\(profile.family.rawValue, privacy: .public) \
        descends=\(profile.allowsWebAreaDescent, privacy: .public)
        """)

        // 5a: the blocking guards, before a single accessibility call touches
        // the target. A failure aborts; it never falls through.
        if let refusal = guardRail.beforeAnyRead(target: target, profile: profile,
                                                 isTrusted: ax.isTrusted())
        {
            AccessLog.read.info("""
            read refused in \(target.bundleID, privacy: .public) by guard 5a: \
            \(String(describing: refusal), privacy: .public)
            """)
            trace.refusal = String(describing: refusal)
            return .blocked(refusal, target.emptySelection())
        }

        let app = ax.application(pid: target.pid)
        ax.setMessagingTimeout(configuration.messagingTimeout, on: app)

        let focused = ax.element(AXAttribute.focusedUIElement, of: app)
        if let focused { ax.setMessagingTimeout(configuration.messagingTimeout, on: focused) }
        let role = focused.flatMap { ax.string(AXAttribute.role, of: $0) } ?? ""
        let subrole = focused.flatMap { ax.string(AXAttribute.subrole, of: $0) } ?? ""
        trace.focusedElementFound = focused != nil
        trace.role = role
        trace.subrole = subrole
        AccessLog.read.debug("""
        focus in \(target.bundleID, privacy: .public): element=\(focused != nil, privacy: .public) \
        role=\(role.isEmpty ? "(none)" : role, privacy: .public) \
        subrole=\(subrole.isEmpty ? "(none)" : subrole, privacy: .public)
        """)

        // Still 5a: the secure-field test needs the role, which is structure.
        // No text has been read at this point, and none will be if this fires.
        if let refusal = guardRail.afterFocus(role: role, subrole: subrole) {
            AccessLog.read.info("read refused in \(target.bundleID, privacy: .public): secure field")
            trace.refusal = String(describing: refusal)
            return .blocked(refusal, target.emptySelection())
        }

        // An input method is composing here (PLAN §7, M2: IME composition).
        // Everything the element reports as selected is then **uncommitted**
        // text — "日本" half-way through typing 日本語 — and reading it would
        // put a spark over the user's typing and send their half-typed word to
        // a model as if they had chosen it (measured in NSTextView,
        // 2026-09-24: `AXSelectedText` returns the marked substring). So there
        // is no selection, and the explicit chain does not run either: menu
        // Copy is disabled while text is marked, and a synthetic ⌘C would go to
        // the input method first. Silent, like every passive "nothing here".
        if let focused,
           let marked = ax.value(AXAttribute.textInputMarkedRange, of: focused)?.rangeValue,
           marked.length > 0
        {
            AccessLog.read.info("""
            read in \(target.bundleID, privacy: .public): an input method is composing, so there is \
            no selection to read
            """)
            trace.inputMethodComposing = true
            return .empty(target.emptySelection())
        }

        // The web area is resolved **lazily**, and never before strategy 3a.
        //
        // Running it up front cost an ancestor walk plus a breadth-first
        // descent of the focused window — up to `passiveDescentCap` nodes at
        // two accessibility calls each — before the 0.1–0.8 ms
        // `AXSelectedText` read that answers in almost every app. At the
        // measured warm cost that is 10–78 ms of the 80 ms budget spent before
        // the strategy chain starts, and at the measured cold cost (APP-COMPAT
        // §8) it exceeds the budget outright, which would make
        // `.budgetExceeded` the normal outcome and turn every app into the
        // gesture-only path the race exists to avoid. `Tools/spike-ax.swift`
        // gates the same search behind its `descend:` parameter for exactly
        // this reason.
        let descentCap = allowExplicit ? configuration.explicitDescentCap : configuration.passiveDescentCap
        let webArea = LazyWebArea()

        /// Every element the marker attributes may be asked of, in order.
        ///
        /// **Two, not one.** `Tools/spike-ax.swift` asks `focus.webArea ??
        /// focus.element` and says why in as many words: "WebKit and Chromium
        /// answer AXSelectedTextMarkerRange on elements inside the page, so
        /// asking the focused element directly is the second chance that keeps
        /// a focus which is not in the page from being recorded as 'this app
        /// has no marker chain'." Asking only the web area — which is what this
        /// did — made that second chance unreachable the moment a web area was
        /// found at all, which is exactly the Slack shape: an `AXGroup` or
        /// `AXRow` under a page that answers the marker chain itself.
        func markerTargets() -> [(handle: AXHandle, label: String)] {
            if !webArea.resolved {
                webArea.resolved = true
                let found = findWebArea(app: app, focused: focused, role: role,
                                        profile: profile, cap: descentCap, deadline: deadline)
                webArea.handle = found.handle
                webArea.search = found.search
                AccessLog.read.debug("""
                web area in \(target.bundleID, privacy: .public): \
                \(found.search.rawValue, privacy: .public) visited=\(found.visited, privacy: .public)
                """)
            }
            var targets: [(handle: AXHandle, label: String)] = []
            if let page = webArea.handle { targets.append((page, webArea.search.rawValue)) }
            if let focused, webArea.handle !== focused { targets.append((focused, "focused element")) }
            return targets
        }

        /// One strategy's candidate, cleaned and judged by **the same test the
        /// outcome is judged by**.
        ///
        /// These were two different tests. A strategy was accepted on
        /// `!value.isEmpty` and the outcome was decided on
        /// `TextCleaning.hasContent` of the cleaned text — so a candidate made
        /// of whitespace, or made entirely of the `U+FFFC` placeholders Slack
        /// substitutes for emoji and mention chips (measured, APP-COMPAT §8),
        /// **committed the chain** and then evaluated to nothing. The remaining
        /// strategies — the marker chain, and on an explicit invocation
        /// menu-Copy and ⌘C — were never reached, and the popover opened saying
        /// "no text selected" with a perfectly readable selection on screen.
        ///
        /// It also records whether the cap cut the candidate it accepted —
        /// the one the chain then stops on — for `Selection.wasTruncated`.
        var acceptedWasTruncated = false
        func accept(_ value: String?) -> String? {
            guard let value else { return nil }
            let prepared = TextCleaning.preparedReportingTruncation(value, limit: configuration.selectionCap)
            guard TextCleaning.hasContent(prepared.text) else { return nil }
            acceptedWasTruncated = prepared.wasTruncated
            return prepared.text
        }

        var text: String?
        var strategy: ReadStrategy = .none
        var range: NSRange? = focused.flatMap { ax.value(AXAttribute.selectedTextRange, of: $0)?.rangeValue }
        /// What strategy 3a's `AXSelectedText` answered, before cleaning:
        /// `""` is an answer ("nothing is selected"), `nil` is none.
        var rawSelectedText: String?

        /// **The trusted caret** (DESIGN decision L9, F3 of the M5 plan).
        /// The explicit chain posts ⌘C into the document and presses Edit ▸
        /// Copy when the AX strategies find nothing — which with only a caret
        /// is every hotkey press in Compose: a keystroke into the user's
        /// document, a clipboard snapshot and restore, and up to two 120 ms
        /// polls, to learn what the app had already said. Where the profile
        /// trusts it (`AppProfiles.trustsCollapsedRange`, TextEdit and Notes),
        /// an editable focused element whose `AXSelectedText` answered `""`
        /// over a zero-length `AXSelectedTextRange` has **nothing selected**,
        /// and 3c and 3d are skipped. This only ever narrows the chain: an
        /// app off the allow-list — Mail, every browser and Electron app —
        /// runs both, as before. Decided once per read, and only if a
        /// clipboard strategy is about to run.
        var trustedEmptyCaret: Bool?
        func nothingIsSelectedAtATrustedCaret() -> Bool {
            if let trustedEmptyCaret { return trustedEmptyCaret }
            let trusted: Bool = {
                guard let focused, rawSelectedText == "", let range, range.length == 0,
                      profiles.trustsCollapsedRange(forBundleID: target.bundleID)
                else { return false }
                return editability(of: focused, role: role, subrole: subrole)
            }()
            trustedEmptyCaret = trusted
            trace.trustedCaret = trusted
            if trusted {
                AccessLog.read.info("""
                read in \(target.bundleID, privacy: .public): a trusted caret with nothing selected — \
                menu-Copy and ⌘C are skipped
                """)
            }
            return trusted
        }
        // The page and handle the bounds chain should prefer: the one the text
        // came from, or failing that the first page that answered at all.
        var markerRange: AXHandle?
        var markerPage: AXHandle?

        // **The chain is chosen by the path, not filtered inside it.**
        // `passiveChain` drops the two clipboard strategies, so a passive read
        // cannot reach them even if the per-case guards below were removed —
        // which is what its own doc comment has always claimed and what nothing
        // did. The guards stay, because `allowExplicit` and `target.trigger`
        // are two separate facts: an explicit read of a target that was never
        // promoted is still refused (PLAN §4.6 step 3, CLAUDE.md).
        let chain = allowExplicit ? profile.readerChain : profile.passiveChain
        for step in chain where text == nil {
            if expired(deadline) {
                trace.budgetExceeded = true
                return .budgetExceeded(target.emptySelection())
            }
            // The trusted caret: not attempted, so not recorded as tried.
            if step == .menuCopy || step == .commandC, allowExplicit, target.trigger == .explicit,
               nothingIsSelectedAtATrustedCaret()
            {
                continue
            }
            // Recorded before the attempt, so a strategy that answers nothing
            // still shows up — which is the whole use of the field. The owner's
            // first matrix export (2026-09-23) had it empty on every row: it was
            // declared on `ReadTrace` and never written, so it read as
            // information while recording none.
            trace.strategiesTried.append(String(describing: step))
            switch step {
            case .axSelectedText:
                guard let focused else { continue }
                let raw = ax.string(AXAttribute.selectedText, of: focused)
                rawSelectedText = raw
                text = accept(raw)
                if text != nil { strategy = .axSelectedText }
                AccessLog.read.debug("""
                3a AXSelectedText in \(target.bundleID, privacy: .public): \
                answered=\(raw != nil, privacy: .public) raw=\(raw?.count ?? 0, privacy: .public) \
                accepted=\(text != nil, privacy: .public)
                """)
            case .textMarkerRange:
                for (page, label) in markerTargets() {
                    if expired(deadline) { break }
                    guard let handle = ax.value(AXAttribute.selectedTextMarkerRange,
                                                of: page)?.opaqueValue
                    else {
                        AccessLog.read.debug("""
                        3b AXSelectedTextMarkerRange in \(target.bundleID, privacy: .public) \
                        on \(label, privacy: .public): no range
                        """)
                        continue
                    }
                    if markerRange == nil {
                        markerRange = handle
                        markerPage = page
                    }
                    let raw = ax.parameterizedValue(AXAttribute.stringForTextMarkerRange,
                                                    of: page, with: .opaque(handle))?.stringValue
                    let accepted = accept(raw)
                    AccessLog.read.debug("""
                    3b AXStringForTextMarkerRange in \(target.bundleID, privacy: .public) \
                    on \(label, privacy: .public): raw=\(raw?.count ?? 0, privacy: .public) \
                    accepted=\(accepted != nil, privacy: .public)
                    """)
                    guard let accepted else { continue }
                    text = accepted
                    strategy = .textMarkerRange
                    markerRange = handle
                    markerPage = page
                    // The marker chain describes a different selection from the
                    // one `AXSelectedTextRange` reports, which in a web area is
                    // stale or collapsed. Dropping it keeps a caret range from
                    // being recorded as this selection's range.
                    range = nil
                    break
                }
            case .menuCopy:
                guard allowExplicit, target.trigger == .explicit else { continue }
                let raw = await copyViaMenu(app: app)
                text = accept(raw)
                if text != nil {
                    strategy = .menuCopy
                    range = nil
                }
                AccessLog.read.debug("""
                3c menu-Copy in \(target.bundleID, privacy: .public): \
                raw=\(raw?.count ?? 0, privacy: .public) accepted=\(text != nil, privacy: .public)
                """)
            case .commandC:
                guard allowExplicit, target.trigger == .explicit else { continue }
                let raw = await copyViaKeystroke(target: target)
                text = accept(raw)
                if text != nil {
                    strategy = .commandC
                    range = nil
                }
                AccessLog.read.debug("""
                3d ⌘C in \(target.bundleID, privacy: .public): \
                raw=\(raw?.count ?? 0, privacy: .public) accepted=\(text != nil, privacy: .public)
                """)
            case .none:
                continue
            }
        }

        if expired(deadline) {
            trace.budgetExceeded = true
            return .budgetExceeded(target.emptySelection())
        }

        // `accept` already cleaned and capped whatever it returned.
        let cleaned = text ?? ""
        let editable = isEditable(focused: focused, role: role, subrole: subrole)
        let title = focusedWindowTitle(app: app)
        // Whether the selection's **last character** is a line break — the one
        // fact that decides both whether the pointer may certify the
        // rectangle's trailing edge and which single sub-range the glyph probe
        // has to measure. `nil` means "not known", which is a third answer and
        // not a `false`: the probe then falls back to measuring both ends.
        //
        // Trusted only when the text we hold is provably the whole of the
        // range. `TextCleaning.prepared` may have dropped `U+FFFC` placeholders
        // or capped a long selection, and either makes `cleaned` a different
        // string from the range `AXBoundsForRange` would measure — at which
        // point its last character speaks for itself and not for the
        // selection. The comparison is in UTF-16 units because that is what an
        // `NSRange` counts.
        let endsWithLineBreak: Bool? = {
            guard let range, cleaned.utf16.count == range.length else { return nil }
            return cleaned.last?.isNewline == true
        }()
        // How many UTF-16 units the selection's **last grapheme** occupies, so
        // the trailing-glyph probe never slices a surrogate pair. Trusted only
        // when `cleaned` is provably the whole range, exactly as
        // `endsWithLineBreak` is: `TextCleaning.prepared` may have dropped
        // `U+FFFC` placeholders or capped a long selection, and then the string
        // we hold is not the string the range measures.
        let trailingGraphemeUnits: Int = {
            guard let range, cleaned.utf16.count == range.length,
                  let last = cleaned.last else { return 1 }
            return last.utf16.count
        }()

        let placement = await resolveAnchor(app: app, focused: focused, markerTargets: markerTargets,
                                            markerPage: markerPage, markerRange: markerRange,
                                            range: range,
                                            textCameFromMarkers: strategy == .textMarkerRange,
                                            hasText: !cleaned.isEmpty,
                                            endsWithLineBreak: endsWithLineBreak,
                                            trailingGraphemeUnits: trailingGraphemeUnits,
                                            mouseUpPoint: target.mouseUpPoint,
                                            pointerEvidence: target.pointerEvidence,
                                            deadline: deadline)

        let selection = Selection(
            text: cleaned,
            range: range,
            bounds: placement.rect,
            isEditable: editable,
            pid: target.pid,
            bundleID: target.bundleID,
            windowTitle: title,
            boundsSource: placement.source,
            strategyUsed: strategy,
            wasTruncated: text != nil && acceptedWasTruncated
        )
        AccessLog.read.debug("""
        read \(target.bundleID, privacy: .public) via \(String(describing: strategy), privacy: .public) \
        chars=\(cleaned.count, privacy: .public) editable=\(editable, privacy: .public) \
        bounds=\(String(describing: placement.source), privacy: .public) \
        rect=\(Self.describe(placement.rect), privacy: .public)
        """)
        trace.isEditable = editable
        trace.strategyUsed = String(describing: strategy)
        trace.selectedLength = cleaned.utf16.count
        trace.boundsSource = String(describing: placement.source)
        trace.anchorRule = placement.rule
        trace.anchor = placement.rect
        return TextCleaning.hasContent(cleaned) ? .text(selection) : .empty(selection)
    }

    /// A rectangle as four integers. Geometry is structure, never content.
    static func describe(_ rect: CGRect?) -> String {
        guard let rect else { return "none" }
        return "\(Int(rect.origin.x)),\(Int(rect.origin.y)) \(Int(rect.size.width))×\(Int(rect.size.height))"
    }

    // MARK: - Web areas

    /// Focused element → ancestor walk → descent from the focused window.
    ///
    /// The upward walk only sees the page when focus is already inside it,
    /// which is not the normal state of a browser: Chrome and Safari return a
    /// browser-chrome element or the window itself whenever no page node holds
    /// keyboard focus — a mouse-selected paragraph in the Gmail reading pane,
    /// for instance. Without the descent, "no web area" would be a false
    /// negative in exactly the app class the primary target lives in.
    private func findWebArea(app: AXHandle, focused: AXHandle?, role: String,
                             profile: AppProfile, cap: Int,
                             deadline: ContinuousClock.Instant?)
        -> (handle: AXHandle?, search: WebAreaSearch, visited: Int)
    {
        if role == AXRole.webArea, let focused { return (focused, .focusedElement, 0) }

        // The upward walk is cheap — it stops at the window or the application
        // element, which in practice is a handful of hops — so it runs for
        // every app.
        if let focused {
            var current = focused
            for _ in 0 ..< configuration.ancestorWalkCap {
                if expired(deadline) { return (nil, .notFound, 0) }
                guard let parent = ax.element(AXAttribute.parent, of: current) else { break }
                ax.setMessagingTimeout(configuration.messagingTimeout, on: parent)
                let parentRole = ax.string(AXAttribute.role, of: parent) ?? ""
                if parentRole == AXRole.webArea { return (parent, .ancestors, 0) }
                if parentRole == AXRole.window || parentRole == AXRole.application { break }
                current = parent
            }
        }

        // The downward search is the expensive half, and whether it can find
        // anything is a property of the app family, which the profile already
        // knows (ARCHITECTURE §6.1: a profile is data, not a pipeline branch).
        // In a native app there is no `AXWebArea` to find, so the descent
        // always runs to the cap and answers `nil` — ~97 accessibility round
        // trips on the passive path, ~400 on the explicit one, for a
        // guaranteed miss.
        guard profile.allowsWebAreaDescent else { return (nil, .notAttempted, 0) }
        guard cap > 0, let window = ax.element(AXAttribute.focusedWindow, of: app) else {
            return (nil, .notFound, 0)
        }
        ax.setMessagingTimeout(configuration.messagingTimeout, on: window)
        var queue: [AXHandle] = [window]
        var visited = 0
        while !queue.isEmpty, visited < cap {
            if expired(deadline) { return (nil, .notFound, visited) }
            let node = queue.removeFirst()
            visited += 1
            ax.setMessagingTimeout(configuration.messagingTimeout, on: node)
            if (ax.string(AXAttribute.role, of: node) ?? "") == AXRole.webArea {
                return (node, .windowDescent, visited)
            }
            queue.append(contentsOf: ax.children(of: node))
        }
        return (nil, .notFound, visited)
    }

    /// The race's cooperative stop condition: the budget has run out, or the
    /// caller has gone away. Both are checked in the same place so a loop can
    /// ask one question.
    private nonisolated func expired(_ deadline: ContinuousClock.Instant?) -> Bool {
        if Task.isCancelled { return true }
        guard let deadline else { return false }
        return clock.now() >= deadline
    }

    // MARK: - Editability (PLAN §4.6 step 6)

    private func isEditable(focused: AXHandle?, role: String, subrole: String) -> Bool {
        guard let focused else { return false }
        return editability(of: focused, role: role, subrole: subrole)
    }

    /// PLAN §4.6 step 6 / ARCHITECTURE §6 step 6, in one place: settable
    /// `AXSelectedText`, **or** an editable role or subrole, **or** an
    /// `AXEditableAncestor` — the web-hint clause, which is what a
    /// contenteditable composer answers when the first two say nothing.
    ///
    /// It mirrors `readEditability` in `Tools/spike-ax.swift`, which is the
    /// live-tested implementation of the same three tests in the same order.
    private func editability(of focused: AXHandle, role: String, subrole: String) -> Bool {
        if ax.isSettable(AXAttribute.selectedText, of: focused) { return true }
        if AXRole.editable.contains(role) || AXRole.editable.contains(subrole) { return true }
        return ax.value(AXAttribute.editableAncestor, of: focused) != nil
    }

    private func focusedWindowTitle(app: AXHandle) -> String? {
        guard let window = ax.element(AXAttribute.focusedWindow, of: app) else { return nil }
        ax.setMessagingTimeout(configuration.messagingTimeout, on: window)
        guard let title = ax.string(AXAttribute.title, of: window), !title.isEmpty else { return nil }
        return title
    }

    // MARK: - Anchor (PLAN §4.6 step 7)

    /// What a trailing-glyph measurement established about a single-line
    /// selection rectangle. Three outcomes, not two: "the glyphs stop here",
    /// "they run to the trailing edge, and the app proved it was measuring",
    /// and "nothing usable came back" — which includes an app that answers
    /// every sub-range with the same line rectangle, because that answer is
    /// indistinguishable from a full line and must not be trusted as one.
    private enum GlyphProbe: Equatable {
        case narrowed(CGFloat)
        case fillsTheRectangle
        case unanswered
    }

    /// The degradation order, spelled out because getting it wrong is what put
    /// the spark at the right-hand edge of the Slack window (owner report, M1):
    ///
    ///  1. the selection's own rectangle — `AXBoundsForTextMarkerRange` or
    ///     `AXBoundsForRange`, in the order the read strategy implies — but
    ///     only while it is **one line of text** *and* its trailing edge is
    ///     where the text actually stops. A selection spanning several lines
    ///     answers a union rectangle whose trailing edge is the text column's,
    ///     not the selection's, and `Placement.spark` anchors at `maxX`. One
    ///     line is not enough on its own: a double or triple click selects the
    ///     line *and its line break*, and Notes answers that with the whole
    ///     text column — one line tall and empty past the last word (owner
    ///     report, M1 round 2). `singleLineAnchor` below decides that case, in
    ///     this order: a **drag** whose selection does not end in a line break
    ///     ended at the trailing edge → the rectangle; a trailing-glyph
    ///     measurement **narrowed** it → the rectangle trimmed to that;
    ///     a pointer on this line that cannot account for the trailing edge →
    ///     the mouse-up point; nothing at all → the rectangle;
    ///  2. **the mouse-up point**, which is by definition at the end of the
    ///     drag, i.e. at the end of the selection;
    ///  3. the focused element's frame — but only as a *rectangle* when it
    ///     passes the same test; a container-sized frame degrades to its own
    ///     centre point;
    ///  4. the centre of the front window.
    ///
    /// A multi-line selection rectangle that reaches link 2 with no mouse-up
    /// point (a ⇧+arrow selection, or the hotkey) degrades to its own
    /// bottom-leading corner rather than being discarded: it is still the
    /// selection, and the corner is inside it.
    ///
    /// Every accessibility rectangle is flipped into AppKit screen points on
    /// the way out (DESIGN §8.1), and the winner is logged with its size.
    ///
    /// `markerTargets` is a **thunk**: asking for it is what resolves the web
    /// area, and the anchor chain only asks when the range rectangle did not
    /// answer (the Gmail case — text from `AXSelectedText`, bounds only from
    /// `AXBoundsForTextMarkerRange`, measured 2026-09-19). Resolving it can
    /// cost a whole breadth-first descent, so `deadline` is checked before the
    /// thunk is called and not only before this method is entered: a descent
    /// paid for after the race has settled buys a rectangle nobody will read.
    private func resolveAnchor(
        app: AXHandle,
        focused: AXHandle?,
        markerTargets: () -> [(handle: AXHandle, label: String)],
        markerPage: AXHandle?,
        markerRange: AXHandle?,
        range: NSRange?,
        textCameFromMarkers: Bool,
        hasText: Bool,
        endsWithLineBreak: Bool?,
        trailingGraphemeUnits: Int,
        mouseUpPoint: CGPoint?,
        pointerEvidence: Geometry.PointerEvidence,
        deadline: ContinuousClock.Instant?
    ) async -> (rect: CGRect?, source: BoundsSource, rule: String) {
        // On the main actor, because `NSScreen.screens` is AppKit state and
        // this actor's executor is not the main one. Read per invocation, never
        // cached (PLAN §4.8).
        let maxY = await screens.primaryFrameMaxY()

        func flipped(_ rect: CGRect?) -> CGRect? {
            guard let rect, Geometry.looksUsable(rect) else { return nil }
            return Geometry.flipToAppKit(rect, primaryFrameMaxY: maxY)
        }

        // Gmail reads its text through `AXSelectedText` and still answers its
        // bounds only through the marker chain (measured 2026-09-19), so the
        // marker range is fetched for the anchor even when it did not carry the
        // text. Slack answers `AXBoundsForTextMarkerRange` every time it is
        // asked (measured 2026-09-20), which is why every marker target is
        // tried here and not only the first.
        func markerRect() -> CGRect? {
            if let markerPage, let markerRange,
               let rect = ax.parameterizedValue(AXAttribute.boundsForTextMarkerRange,
                                                of: markerPage, with: .opaque(markerRange))?.rectValue
            {
                return rect
            }
            // Past this line the thunk may resolve the web area for the first
            // time — an ancestor walk plus a breadth-first descent of up to
            // `passiveDescentCap` nodes at two accessibility calls each. At
            // Slack's measured 0.1–0.5 ms warm that is 10–48 ms of an 80 ms
            // budget, and at its measured 6.8–18 ms first touch it exceeds the
            // budget outright (APP-COMPAT §8). Spending it after the race has
            // already settled buys a rectangle that is discarded with the read.
            if expired(deadline) {
                AccessLog.read.debug("""
                anchor: the budget expired before the web area was resolved; falling back to the \
                mouse-up point rather than paying for a descent
                """)
                return nil
            }
            for (page, label) in markerTargets() {
                guard let handle = ax.value(AXAttribute.selectedTextMarkerRange,
                                            of: page)?.opaqueValue else { continue }
                if let rect = ax.parameterizedValue(AXAttribute.boundsForTextMarkerRange,
                                                    of: page, with: .opaque(handle))?.rectValue
                {
                    AccessLog.read.debug("bounds from the marker chain on \(label, privacy: .public)")
                    return rect
                }
            }
            return nil
        }

        func rangeRect() -> CGRect? {
            guard let focused, let range else { return nil }
            // A zero-length range is a caret. That is the right anchor in
            // Compose mode and a stale answer when there is text, so it is only
            // used in the first case.
            guard range.length > 0 || !hasText else { return nil }
            return ax.parameterizedValue(AXAttribute.boundsForRange,
                                         of: focused, with: .range(range))?.rectValue
        }

        /// Set by link 1 below when the selection rectangle came from
        /// `AXBoundsForRange`. Declared here because `glyphEndX` reads it: the
        /// probe is only worth paying for where that attribute already answers.
        var rectCameFromRange = false

        /// Where the selection's glyphs actually stop, in AppKit points.
        ///
        /// There are two sub-ranges worth measuring, and each is **exact in its
        /// own case**:
        ///
        /// - the **last character** of the range, when that character is a
        ///   glyph: its own trailing edge is where the text stops;
        /// - the range **minus its last character**, when that character is the
        ///   line break a full-line selection ends with: the break is what the
        ///   app fills out to the column's edge, and dropping it leaves the
        ///   glyph run.
        ///
        /// `endsWithLineBreak` says which case this is, so the sub-range that
        /// is exact for *this* selection is the one measured, and when it
        /// narrows the rectangle it is the only call made. That matters twice
        /// over: the earlier two-probe `min` was one character short whenever
        /// the selection ended in a glyph — the commonest gesture in the app, a
        /// double-clicked word, drawing the spark over its last character
        /// instead of beside it — and the usual cost halves on the 80 ms budget
        /// APP-COMPAT §8 flags as the live risk.
        ///
        /// When the fact is not known (a marker-chain selection, a capped or
        /// `U+FFFC`-cleaned one) both are measured and the **smaller** wins:
        /// the two fail in opposite directions and neither fails low, so the
        /// answer is at worst one character short — an error toward the text,
        /// which is the safe direction.
        ///
        /// A measurement that lands **on** the rectangle's own trailing edge is
        /// two different facts wearing the same number: the text really does
        /// fill the line, or the app answers every sub-range with the line's
        /// rectangle (a common shortcut — return the line's `firstRect` rather
        /// than a per-character one). Those must not be confused, because the
        /// second would certify the empty column the owner reported. So the
        /// ambiguous case, and only that case, pays for a **second** sub-range:
        /// an app that answers it differently has proved it measures
        /// sub-ranges, and its "the glyphs reach the edge" is then an answer.
        /// An app that repeats itself has proved nothing and the caller falls
        /// back to the pointer.
        ///
        /// The deadline is checked before the first call and again before any
        /// second one, because each is bounded only by the 0.3 s per-element
        /// messaging timeout and Notes has been measured at 183.1 ms and
        /// 304.5 ms on a first touch (APP-COMPAT §8): two unchecked calls could
        /// spend 0.6 s past a deadline that was alive when the probe started.
        func glyphProbe(of rect: CGRect) -> GlyphProbe {
            guard rectCameFromRange, let focused, let range, range.length >= 1 else { return .unanswered }
            if expired(deadline) {
                AccessLog.read.debug("anchor: budget expired before the trailing-glyph probe")
                return .unanswered
            }
            func probe(_ sub: NSRange) -> CGFloat? {
                guard let raw = ax.parameterizedValue(AXAttribute.boundsForRange,
                                                      of: focused, with: .range(sub))?.rectValue,
                      let measured = flipped(raw),
                      Geometry.isOnSameLine(measured, as: rect) else { return nil }
                return measured.maxX
            }
            // **A grapheme, not a UTF-16 unit.** `AXBoundsForRange` counts
            // UTF-16, so the last unit of a selection ending in an emoji is a
            // lone low surrogate — half a character. What an app answers for
            // that is unspecified: TextKit tends to return the enclosing
            // grapheme's rectangle, which is harmless, but an app that answers
            // a zero-width rect at the grapheme's leading edge would narrow the
            // anchor to *before* the emoji, and the spark would land on top of
            // it. Asking about half a character is the bug whatever the answer,
            // so this never does.
            //
            // `trailingGraphemeUnits` is 1 whenever the text could not be
            // proven to be the whole range, which is the same condition
            // `endsWithLineBreak` uses — an unproven length must not silently
            // widen the probe.
            let trailingUnits = max(1, min(trailingGraphemeUnits, range.length))
            let lastCharacter = NSRange(location: range.location + range.length - trailingUnits,
                                        length: trailingUnits)
            // A one-character selection has no "minus its last character": the
            // remainder is a caret at the character's leading edge, which would
            // trim the rectangle to nothing.
            let withoutLastCharacter = range.length > trailingUnits
                ? NSRange(location: range.location, length: range.length - trailingUnits)
                : nil

            guard let endsWithLineBreak else {
                let last = probe(lastCharacter)
                if expired(deadline) {
                    AccessLog.read.debug("""
                    anchor: budget expired between the two trailing-glyph probes; keeping the \
                    last-character measurement
                    """)
                    return last.map { $0 < rect.maxX ? .narrowed($0) : .unanswered } ?? .unanswered
                }
                let withoutLast = withoutLastCharacter.flatMap(probe)
                guard let end = [last, withoutLast].compactMap({ $0 }).min() else { return .unanswered }
                // With no way to tell the two cases apart, a measurement at the
                // edge stays unanswered rather than certifying it.
                return end < rect.maxX ? .narrowed(end) : .unanswered
            }

            let exact = endsWithLineBreak ? withoutLastCharacter : lastCharacter
            guard let exact, let end = probe(exact) else { return .unanswered }
            if end < rect.maxX { return .narrowed(end) }
            guard let confirmation = endsWithLineBreak ? lastCharacter : withoutLastCharacter,
                  !expired(deadline), let other = probe(confirmation), other != end
            else { return .unanswered }
            return .fillsTheRectangle
        }

        /// A rectangle that covers one line is not automatically a rectangle
        /// that *ends* where the text does (DESIGN §8.2 anchors the spark at
        /// `maxX`). Notes answers a double- or triple-click selection with the
        /// full text column, one line tall and empty past the last word.
        ///
        /// Evidence, cheapest first: the pointer that made the selection, then
        /// a measurement of the glyphs, then the pointer as a place to stand.
        /// Every branch logs `rule=`, so the owner's next capture says which
        /// one fired without anyone having to guess.
        func singleLineAnchor(_ rect: CGRect) -> (rect: CGRect?, source: BoundsSource, rule: String) {
            // What the pointer can actually prove here. The gesture is half of
            // it — a click point is not an endpoint — and the text is the other
            // half: a selection ending in a line break has an empty trailing
            // region by construction, so not even a drag's endpoint can speak
            // for it. Either one downgrades the claim; neither can raise it.
            let evidence: Geometry.PointerEvidence =
                pointerEvidence == .selectionEndpoint && endsWithLineBreak != true
                    ? .selectionEndpoint : .insideTheSelection
            let edge = Geometry.trailingEdge(of: rect, pointer: mouseUpPoint, evidence: evidence)
            if edge == .corroborated {
                AccessLog.read.debug("""
                anchor rule=trailingEdgeCorroborated rect=\(Self.describe(rect), privacy: .public): \
                the drag ended at the rectangle's trailing edge, so the text reaches it
                """)
                return (rect, .selectionBounds, "trailingEdgeCorroborated")
            }
            // A measured answer, and only a measured one. An app that reports
            // the line's rectangle for every sub-range says nothing when it
            // says "the glyphs reach the trailing edge", and `glyphProbe` is
            // what refuses to confuse that with the same sentence from an app
            // that measured (APP-COMPAT §8 has measured no sub-range call in
            // any app, so this is exactly where the fix rests on unverified
            // behaviour). An unanswered probe falls through to the pointer,
            // which for a pointer that cannot corroborate means a click point:
            // below-the-pointer, the placement the owner asked for by name.
            switch glyphProbe(of: rect) {
            case let .narrowed(end):
                if let measured = Geometry.trimmedToGlyphEnd(rect, glyphEndX: end) {
                    AccessLog.read.debug("""
                    anchor rule=trailingGlyphProbe rect=\(Self.describe(rect), privacy: .public) \
                    trimmed=\(Self.describe(measured), privacy: .public): the selection's glyphs stop here
                    """)
                    return (measured, .selectionBounds, "trailingGlyphProbe")
                }
            case .fillsTheRectangle:
                AccessLog.read.debug("""
                anchor rule=trailingGlyphProbeFillsTheRect rect=\(Self.describe(rect), privacy: .public): \
                the app measured its sub-ranges and the glyphs run to the trailing edge
                """)
                return (rect, .selectionBounds, "trailingGlyphProbeFillsTheRect")
            case .unanswered:
                break
            }
            // The gesture is on this line but cannot certify the rectangle's
            // trailing edge — it ended well short of it, or it was a click
            // rather than an endpoint — and nothing could measure where the
            // glyphs stop. The pointer is where the user's attention is and is
            // on the line by construction; the rectangle's trailing edge is a
            // claim nothing supports. This is the Slack behaviour the owner
            // asked for.
            if edge == .short, let mouseUpPoint {
                AccessLog.read.debug("""
                anchor rule=mouseUpPointInsideAWideRect rect=\(Self.describe(rect), privacy: .public) \
                evidence=\(evidence.rawValue, privacy: .public): the pointer does not account for the \
                trailing edge and the glyph probe did not narrow the rectangle
                """)
                return (Geometry.point(mouseUpPoint), .mouseUpPoint, "mouseUpPointInsideAWideRect")
            }
            // No pointer on this rectangle at all — a keyboard selection, or the
            // hotkey. The rectangle is the only description of the selection
            // there is, and a pointer somewhere else on screen would be worse.
            AccessLog.read.debug("""
            anchor rule=uncorroboratedRect rect=\(Self.describe(rect), privacy: .public): \
            no gesture on this rectangle and no glyph measurement
            """)
            return (rect, .selectionBounds, "uncorroboratedRect")
        }

        // 1. `measuredRange` records that this link answered, because the
        //    trailing-glyph probe is only worth paying for where
        //    `AXBoundsForRange` already works. A rectangle that came from the
        //    marker chain came from a web area, where the range attribute is
        //    unsupported (Gmail and Slack, APP-COMPAT §8) — two calls that can
        //    only fail, on the budget that same section flags as the live risk.
        func measuredRange() -> CGRect? {
            guard let rect = flipped(rangeRect()) else { return nil }
            rectCameFromRange = true
            return rect
        }
        let selectionRect = textCameFromMarkers
            ? (flipped(markerRect()) ?? measuredRange())
            : (measuredRange() ?? flipped(markerRect()))
        if let selectionRect {
            if Geometry.isSingleLine(selectionRect) { return singleLineAnchor(selectionRect) }
            // A union rectangle over several lines. It is a true description of
            // the selection and a useless anchor: `Placement.spark` anchors at
            // `maxX`, which here is the text column's right-hand edge — the far
            // right of the Slack window, exactly as reported at M1. Slack
            // answers `AXBoundsForTextMarkerRange` every time it is asked
            // (APP-COMPAT §8, 2026-09-20), so this link wins in Slack and this
            // is where the degradation has to happen.
            AccessLog.read.debug("""
            anchor: selection rect \(Self.describe(selectionRect), privacy: .public) spans more than one \
            line, so its trailing edge is the column's and not the selection's
            """)
            if let mouseUpPoint {
                AccessLog.read.debug("anchor rule=mouseUpPointForAMultiLineRect")
                return (Geometry.point(mouseUpPoint), .mouseUpPoint, "mouseUpPointForAMultiLineRect")
            }
            AccessLog.read.debug("anchor rule=bottomLeadingCornerOfAMultiLineRect")
            return (Geometry.bottomLeadingPoint(of: selectionRect), .selectionBounds, "bottomLeadingCornerOfAMultiLineRect")
        }

        // 2. Never below the element frame: a point beside the text beats an
        //    exact rectangle around the wrong thing.
        if let mouseUpPoint { return (Geometry.point(mouseUpPoint), .mouseUpPoint, "noSelectionRectUsesPointer") }

        // 3 and 4 both need the front window, so it is resolved once: link 4
        //    *is* its frame, and link 3 needs it to tell a run of text from a
        //    container.
        let windowRect: CGRect? = {
            guard let window = ax.element(AXAttribute.focusedWindow, of: app) else { return nil }
            ax.setMessagingTimeout(configuration.messagingTimeout, on: window)
            guard let origin = ax.value(AXAttribute.position, of: window)?.pointValue,
                  let size = ax.value(AXAttribute.size, of: window)?.sizeValue else { return nil }
            return flipped(CGRect(origin: origin, size: size))
        }()

        // 3.
        if let focused,
           let origin = ax.value(AXAttribute.position, of: focused)?.pointValue,
           let size = ax.value(AXAttribute.size, of: focused)?.sizeValue,
           let rect = flipped(CGRect(origin: origin, size: size))
        {
            guard Geometry.looksLikeTextRun(rect, inWindow: windowRect) else {
                AccessLog.read.debug("""
                element frame \(Self.describe(rect), privacy: .public) is container-sized in a window of \
                \(Self.describe(windowRect), privacy: .public); anchoring at its centre rather than its \
                trailing edge
                """)
                return (Geometry.centrePoint(of: rect), .elementFrame, "elementFrameCentre")
            }
            return (rect, .elementFrame, "elementFrame")
        }

        // 4.
        if let windowRect { return (Geometry.centrePoint(of: windowRect), .windowCentre, "windowCentre") }

        return (nil, .windowCentre, "nothingAnswered")
    }

    // MARK: - The explicit clipboard strategies (PLAN §4.6 steps 3c and 3d)

    /// Both of these run **only** on an explicit invocation — spark click or
    /// hotkey — and both are aimed at the recorded pid, never at the system: a
    /// global ⌘C at spark-click time has the same failure mode the paste rule
    /// of ARCHITECTURE §7 step 5 exists to prevent, because the panel is about
    /// to take key. Both run under snapshot/restore, and neither is ever
    /// reached from the passive path or from the pre-insertion re-read.
    private func copyViaMenu(app: AXHandle) async -> String? {
        guard let item = ax.menuItem(commandKey: "c", in: app, cap: configuration.menuScanCap) else {
            // Visible in the Inspector rather than indistinguishable from "the
            // app had nothing selected".
            AccessLog.read.info("no ⌘C menu item found; read strategy 3c skipped")
            return nil
        }
        return await underSnapshot(strategy: "3c menu-Copy") { (try? self.ax.press(item)) != nil }
    }

    private func copyViaKeystroke(target: SelectionTarget) async -> String? {
        await underSnapshot(strategy: "3d ⌘C") { self.poster.post(.commandC, toPID: target.pid) }
    }

    /// Snapshot, induce the copy, **observe that it happened**, read, restore —
    /// under exclusive ownership of the clipboard, and refusing outright when
    /// the clipboard holds promised types that cannot be read back, because
    /// inducing a copy would destroy them.
    ///
    /// `induce` presses the menu item or posts the keystroke and says whether
    /// it managed to. It does **not** read the pasteboard, and the ordering is
    /// the reason: THREAT-MODEL T3 states the rule in as many words — "a
    /// copy-based read is accepted only when `changeCount` has incremented
    /// since the value recorded immediately before the Copy was issued. A
    /// non-empty pasteboard whose `changeCount` did not move is a **failed
    /// read, never a selection**." Reading the string first and testing the
    /// count afterwards inverts that: a copy serviced in between hands back the
    /// **user's own clipboard** with a change count that says a copy happened,
    /// and that string would go into `<selection>` to an engine, which PLAN §5
    /// forbids outright.
    ///
    /// So: induce → poll the change count until it moves or `copySettle`
    /// expires → only then read → restore against the count observed when the
    /// copy landed. That last value is what `Pasteboard.restore` asks for in
    /// its own contract: a count read at the moment of the call compares a
    /// value with itself, so `.skippedForeignOwner` can never fire and a third
    /// party's copy is silently overwritten.
    ///
    /// When the count never moves, nothing is read and nothing is restored —
    /// the clipboard was never touched, and rewriting the user's own items over
    /// themselves would bump the change count and add a clipboard-manager entry
    /// for nothing. `Tools/spike-ax.swift` implements the same rule with its
    /// `wrotePasteboard` flag.
    private func underSnapshot(strategy: String, _ induce: () async -> Bool) async -> String? {
        guard clipboard.acquire() else {
            AccessLog.read.info("explicit copy skipped: another clipboard cycle is in flight")
            return nil
        }
        defer { clipboard.release() }

        let snapshot = pasteboard.capture()
        if let abandoned = abandonedCopyChangeCount, snapshot.changeCount != abandoned {
            // An earlier induced copy in this same read was given up on, and
            // the clipboard has moved since. What is on it now is the user's
            // own selection, put there by us; snapshotting it as "the user's
            // clipboard" and restoring it later would make that loss permanent.
            AccessLog.read.error("""
            \(strategy, privacy: .public) refused: an earlier induced copy landed after Glint gave up on \
            it (change count \(abandoned, privacy: .public) → \(snapshot.changeCount, privacy: .public)). \
            The clipboard now holds the selection and Glint cannot put the user's own back
            """)
            return nil
        }
        guard snapshot.isRestorable else {
            AccessLog.read.info("explicit copy refused: the clipboard holds types that cannot be restored")
            return nil
        }
        guard !snapshot.isGlintTransient else {
            AccessLog.read.info("explicit copy refused: Glint's own answer is still on the clipboard")
            return nil
        }

        guard await induce() else {
            AccessLog.read.info("""
            \(strategy, privacy: .public): the copy could not be issued; the clipboard was never touched
            """)
            return nil
        }

        guard let owned = await awaitCopy(past: snapshot.changeCount) else {
            // Nothing was copied — the press did nothing, the keystroke went
            // nowhere, the app had nothing selected. Nothing is read (the
            // pasteboard still holds the user's own clipboard) and nothing is
            // restored (it was never overwritten).
            abandonedCopyChangeCount = snapshot.changeCount
            AccessLog.read.info("""
            \(strategy, privacy: .public): the change count never moved from \
            \(snapshot.changeCount, privacy: .public); explicit copy produced nothing and the clipboard \
            was never read
            """)
            return nil
        }
        abandonedCopyChangeCount = nil

        let text = pasteboard.readString()
        let restore = pasteboard.restore(snapshot, ownedChangeCount: owned)
        if !restore.succeeded {
            AccessLog.read.error("""
            clipboard not restored after \(strategy, privacy: .public): \
            \(String(describing: restore), privacy: .public)
            """)
        }
        AccessLog.read.debug("""
        \(strategy, privacy: .public): change count \(snapshot.changeCount, privacy: .public) → \
        \(owned, privacy: .public), \(text?.count ?? 0, privacy: .public) chars read, restore \
        \(String(describing: restore), privacy: .public)
        """)
        return text
    }

    /// Polls the pasteboard's change count until it differs from `snapshotCount`
    /// or `copySettle` expires. Returns the count Glint then owns.
    ///
    /// A poll rather than a fixed sleep because the sleep was the whole hazard:
    /// 120 ms is a guess with no measurement behind it (no spike command
    /// induces a ⌘C), and an app that services the keystroke just after it
    /// would either hand back the user's clipboard or have its copy land
    /// unnoticed.
    private func awaitCopy(past snapshotCount: Int) async -> Int? {
        let deadline = clock.now().advanced(by: configuration.copySettle)
        while true {
            let current = pasteboard.changeCount()
            if current != snapshotCount { return current }
            if clock.now() >= deadline { return nil }
            try? await clock.sleep(for: configuration.copyPoll)
        }
    }
}

/// Which of the three searches produced the page element the marker attributes
/// are asked of. Logged, because "no web area" from the upward walk alone is a
/// false negative in exactly the app class Glint's primary targets live in —
/// the same vocabulary `Tools/spike-ax.swift` prints.
enum WebAreaSearch: String, Sendable {
    case focusedElement = "the focused element is the web area"
    case ancestors = "the ancestor chain of the focused element"
    case windowDescent = "a descent from the focused window"
    case notFound = "not found"
    /// The profile forbids the descent (a native app has no page to find).
    case notAttempted = "not attempted"
}

/// A one-slot cache for the focused window's web area, so a read resolves it at
/// most once and only when something asks. A reference type on purpose: it is
/// captured by the thunk that the strategy chain and the anchor chain share,
/// and a captured `var` would be an exclusivity violation across the anchor
/// chain's `await`. Never leaves the reader's actor, hence not `Sendable`.
final class LazyWebArea {
    var resolved = false
    var handle: AXHandle?
    var search: WebAreaSearch = .notFound
}

/// First settler wins; the loser's value is dropped. Used only by the read
/// race, where one racer is a wall-clock budget and the other is an
/// accessibility call that cannot be interrupted.
final class RaceLatch<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var settled: Value?
    private var continuation: CheckedContinuation<Value, Never>?

    func wait() async -> Value {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let settled {
                lock.unlock()
                continuation.resume(returning: settled)
                return
            }
            self.continuation = continuation
            lock.unlock()
        }
    }

    func settle(_ value: Value) {
        lock.lock()
        guard settled == nil else { lock.unlock(); return }
        settled = value
        let waiter = continuation
        continuation = nil
        lock.unlock()
        waiter?.resume(returning: value)
    }
}
