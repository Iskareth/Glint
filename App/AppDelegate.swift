//  AppDelegate.swift — launch, teardown, the hotkey, and the Accessibility
//  grant (ARCHITECTURE §5, §3.6).
//
//  Everything Glint can do needs the Accessibility grant, and an untrusted
//  build looks exactly like a silently broken selection reader — the most
//  likely first-day symptom of M1 and M2. So the grant is checked at launch,
//  re-checked on activation and polled while it is missing (`TrustPollPolicy`
//  [UI], D19), and while it is missing the spark stays off, the menu-bar item
//  shows the needs-attention dot, and the hotkey opens the onboarding
//  Permissions step instead of attempting a read.
//
//  Since M6a the companion window is built from five sections, one per
//  stage-2 lane (`CompanionSection`) — six since M9's seam added Memory —
//  which this file creates, launches and tells of activation, the grant and
//  the hotkey; where each way in goes is
//  `CompanionRouting` [UI], and whether the window opens by itself at launch
//  is `LaunchSurface` [UI] (D18). Frozen after the M6a scaffold.
//
//  `AXIsProcessTrustedWithOptions` with the prompt flag is called from exactly
//  one place, and it is not this file: the Permissions step's own button.

import AppKit
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let log = Logger(subsystem: "com.iskareth.glint", category: "lifecycle")

    /// Whether this run replays recordings (`-simulatedEngines YES`,
    /// `Tools/run.sh --simulated`): the argument domain, which nothing in
    /// Glint ever writes.
    let simulated = UserDefaults.standard.bool(forKey: EngineRegistry.simulatedEnginesKey)
    let access = AccessKit()
    private(set) lazy var registry = EngineRegistry.assemble(simulated: simulated)
    private(set) lazy var model = AppModel(registry: registry, preferences: preferences)
    private(set) lazy var coordinator = Coordinator(access: access, registry: registry)
    /// The M6a settings, through one key table; simulated mode writes no
    /// engine or onboarding state (D37).
    private lazy var preferences = PreferenceStore(simulated: simulated)

    /// Owns the global shortcut. A press Glint fails to consume lands in the
    /// user's document, so the registration is verified rather than assumed
    /// (Hotkey.swift).
    let hotkey = HotkeyController()

    private lazy var companion: CompanionWindowController = {
        let companion = CompanionWindowController(model: model, hotkey: hotkey, sections: sections)
        // The poll's pace follows what is on screen (D19).
        companion.onRouteChange = { [weak self] in self?.retimeTrustPoll() }
        return companion
    }()

    // MARK: The companion's sections (M6a, D2)
    //
    // Lazy, so `applicationDidFinishLaunching` names neither the login item
    // nor `register(`: the services are built the first time a section is
    // asked for — when the sections launch — and building `SystemLoginItem`
    // touches nothing (`CompanionGrepTests.loginItemIsNeverRegisteredAtLaunch`).

    private lazy var services = CompanionServices(
        access: access, registry: registry, coordinator: coordinator, model: model, hotkey: hotkey,
        preferences: preferences, loginItem: SystemLoginItem(),
        // The onboarding step's spark toggle is the same setting as the
        // menu's, so it takes the same route: through here, to the coordinator.
        setSparkPaused: { [weak self] paused in self?.setSparkPaused(paused) },
        recordOnboarding: { [weak self] record in self?.model.recordOnboarding(record) },
        show: { [weak self] route in self?.companion.show(route) },
        closeWindow: { [weak self] in self?.companion.close() },
        bringForward: { [weak self] in self?.companion.bringForwardOnce() },
        comeForward: { [weak self] in self?.companion.comeForward() },
        companionIsFront: { [weak self] in self?.companion.isFrontAndKey ?? false },
        companionFrame: { [weak self] in self?.companion.frameOnScreen() },
        releaseRecorderFocus: { [weak self] in self?.companion.releaseRecorderFocus() },
        showInspector: { [weak self] in self?.inspector.show() },
        showScreenshotSetup: { [weak self] in self?.screenshotSetupWindow.show() },
        // Carries the step on screen and, simulated, `-simulatedEngines YES`
        // (D18, `Relaunch.resumeStep`).
        relaunch: { Relaunch.now(because: .accessibility) },
        copyCommand: { [access] command in CompanionWindowController.copy(command, to: access.pasteboard) },
        openTerminal: { CompanionWindowController.openTerminal() },
        openSignInPage: { challenge in CompanionWindowController.openSignInPage(challenge) },
        openBrowserSignInPage: { page in CompanionWindowController.openBrowserSignInPage(page) },
        copySignInCode: { [access] challenge in
            CompanionWindowController.copyCode(of: challenge, to: access.pasteboard)
        },
        isSimulated: simulated
    )
    private lazy var shortcutSettings = ShortcutSettings(services: services)
    private lazy var engineSettings = EngineSettings(services: services)
    private lazy var librarySettings = LibrarySettings(services: services)
    private lazy var memorySettings = MemorySettings(services: services)
    private lazy var housekeepingSettings = HousekeepingSettings(services: services)
    private lazy var onboardingSteps = OnboardingSteps(services: services)
    private lazy var sections: [any CompanionSection] = [
        shortcutSettings, engineSettings, librarySettings, memorySettings, housekeepingSettings, onboardingSteps,
    ]
    /// The debug window of PLAN §4.8. Built lazily: it costs nothing until
    /// Settings › Advanced's `Open Inspector` is chosen, and the ring it
    /// renders is always recording.
    private lazy var inspector = InspectorWindowController(traces: access.traces,
                                                           actions: coordinator.actions.board)
    /// The Screenshots setup window (M5 lane D). It opens only from the
    /// popover's capture button, onboarding or an explicit button (DESIGN §3).
    private lazy var screenshotSetupWindow = ScreenshotSetupWindowController()
    /// Sparkle's updater and the signed announcements (M7): started at the
    /// end of the launch, only in a build that can verify what it installs
    /// (`UpdatePolicy` [Core]).
    private lazy var updates = UpdateController(state: model.updates, preferences: preferences)
    private var trustPoll: Task<Void, Never>?
    private var wakeObserver: (any NSObjectProtocol)?
    private var sleepObserver: (any NSObjectProtocol)?

    /// Opening Glint again while it runs — from Finder, the Apps library,
    /// Launchpad, Spotlight or the Dock — sends the reopen Apple event
    /// (DESIGN decision 352). Whether AppKit hands it to
    /// `applicationShouldHandleReopen` in an app whose only scene is a
    /// `MenuBarExtra` is unmeasured, so Glint answers the event itself,
    /// registered here, before AppKit dispatches the launch's own events (an
    /// Apple DTS reply, the research's Q1). The delegate method below answers
    /// the same way, should AppKit's own handler come back.
    func applicationWillFinishLaunching(_: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleReopenEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEReopenApplication)
        )
    }

    @objc private func handleReopenEvent(_: NSAppleEventDescriptor, withReplyEvent _: NSAppleEventDescriptor) {
        reopen()
    }

    /// AppKit's own route for the reopen event. False: Glint has answered,
    /// and AppKit does nothing further (`ReopenRule.appKitActsToo`).
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        reopen()
        return ReopenRule.appKitActsToo
    }

    /// The companion window where the menu's `Open Glint` goes, or — open
    /// already — forward where it is (`ReopenRule`). The user asked, from
    /// outside the spark and the popover, as with the menu item (DESIGN §3).
    private func reopen() {
        log.notice("Glint was opened again while running")
        switch ReopenRule.action(companionOpen: model.companionRoute != nil) {
        case let .open(entry): openCompanion(entry)
        case .bringForward: companion.reopenWhereItIs()
        }
    }

    func applicationDidFinishLaunching(_: Notification) {
        log.notice("Glint launched")

        model.isAccessibilityTrusted = access.isTrusted()

        // Every way into the companion window goes where `CompanionRouting`
        // says (D22): the shortcut pressed while untrusted to Permissions with
        // its reason, setup by whether onboarding is completed, the voices
        // through their section, which asks it too. The one exception is the
        // error row's `Open Settings`, which asks for Permissions by name.
        coordinator.openPermissions = { [weak self] reason in
            self?.showCompanion(.onboarding(.permissions), because: reason)
        }
        coordinator.openCompanion = { [weak self] entry in self?.openCompanion(entry) }
        coordinator.runSelfTest = { [weak self] engine in self?.engineSettings.runSelfTest(on: engine) }
        coordinator.openScreenshotSetup = { [weak self] in self?.screenshotSetupWindow.show() }
        // Settings › Appearance's text size (M10a): read as a popover opens,
        // kept when ⌘−/⌘+/⌘0 change it.
        coordinator.loadTextScale = { [weak self] in self?.preferences.snapshot.textScale ?? .standard }
        coordinator.keepTextScale = { [weak self] scale in self?.preferences.setTextScale(scale) }
        coordinator.loadGlassClearness = { [weak self] in self?.preferences.snapshot.glassClearness ?? .default }
        // The way in the Connect card names (2026-11-17): the one that opens
        // Glint now, as the cleared-shortcut sentence names it (decision 280).
        coordinator.keyboardWayIn = { [weak self] in
            guard let hotkey = self?.hotkey else { return nil }
            return KeyboardAccess.wayInNow(chord: hotkey.shortcut?.label,
                                           chordWorking: hotkey.invokeChordState == .working,
                                           doubleTap: hotkey.doubleTapModifier)
        }
        // What an act left for the user to check reaches the menu bar's dot
        // and headline (M8; DESIGN decision 197).
        coordinator.act.attentionChanged = { [weak self] attention in self?.model.actAttention = attention }
        // An engine moved to Claude, from the menu or a tile, lists its
        // connections (DESIGN decision 234); any other asks nothing of Claude. What
        // the words may name changes with it, whether or not discovery runs.
        registry.selectionChanged = { [weak self] _ in
            self?.coordinator.act.publishConnections()
            self?.coordinator.act.discoverConnections()
        }
        model.openVoices = { [weak self] start in self?.librarySettings.open(start: start) }
        // An engine the user switched away from is ended once no popover
        // session is open and nothing runs on it, never under either
        // (`EngineRegistry.select`).
        registry.whenQuiescent = { [weak self] engine, action in
            self?.coordinator.whenQuiescent(engine: engine, action)
        }
        // Work in an engine's own lane once no popover is open: the keep-warm
        // teardown and the respawn after a sign-in (D24, D26).
        registry.runExclusivelyWhenIdle = { [weak self] engine, work in
            self?.coordinator.runExclusivelyWhenIdle(on: engine, work)
        }
        // Each M5 lane's launch work — its stores, its shortcut — before the
        // warm below, so a preference it sets (a voice's system prompt) is in
        // place before the engine spawns.
        coordinator.actions.launch()
        coordinator.voices.launch()
        coordinator.conversations.launch()
        coordinator.capture.launch()
        coordinator.memory.launch()
        // What an act Glint could not end left behind — a crash, a force
        // quit — removed before any act (M8 review PROCESS-6).
        coordinator.act.launch()
        // The companion's sections apply what they keep — the spark's timing
        // and placement, the exclusions, keep-warm, offer-the-other — before
        // the observer starts, the hotkey is installed and the engine warms,
        // so nothing reads a setting before it is in place.
        sections.forEach { $0.launch() }
        // `start()` installs the window callbacks and then the event monitors,
        // in that order; setting `sparkPaused` first would start the monitors
        // before the spark knows what a click means.
        coordinator.start()
        // Remembered across launches: it is the owner's "toggle off the icon"
        // setting (2026-10-04), and a setting that resets itself is not one.
        model.mirrorSparkPaused(UserDefaults.standard.bool(forKey: Self.sparkPausedKey))
        coordinator.sparkPaused = model.sparkPaused

        hotkey.onChange = { [weak self] in
            guard let self else { return }
            model.hotkeyHealth = hotkey.health
            sections.forEach { $0.hotkeyDidChange() }
        }
        hotkey.recorderMayBeActive = { [weak self] in self?.companion.isRecorderWindowKey ?? false }
        // The default binding is ⌃Space, a Carbon chord that works before the
        // grant (DESIGN decision 251). The double tap, off by default, is
        // watched through a global event monitor, and a global keyboard monitor
        // fires only for a trusted process — so unlike the chord it cannot work
        // before the grant (PLAN §10, ModifierTap.swift). Hence the grant is an
        // input here, and `refreshTrust` carries every later change of it.
        hotkey.install(trusted: model.isAccessibilityTrusted) { [weak self] in
            self?.coordinator.invokeFromHotkey()
        }

        // The selected engine's status only: another engine's check may start
        // its process (`EngineRegistry.refreshRoutineStatuses`).
        Task { await registry.refreshRoutineStatuses() }

        // The usage meter listens to every engine from the start. Listening
        // spawns nothing: an engine reports what it already knows, and a
        // fresh figure only from a process that is already running.
        registry.listenForUsage()

        // Warm on `current` only, and only the registry does it
        // (ARCHITECTURE §3.6). `warm()` is idempotent and invisible (G4), and
        // free once this CLI version's thinking verdict is known (ENGINES
        // §3.3). The models first, so it spawns the one the user chose — the
        // selected engine's only: listing another engine's would spawn its
        // process for a menu nobody opened (`EngineChoice.loadsModels`).
        Task {
            await registry.loadModels(for: registry.selected)
            await registry.warmCurrent()
        }

        // Sleep ends every warm process and wake warms `current` again
        // (PLAN §4.3, ENGINES §3.8). Across a sleep the user's own sessions
        // may have updated the CLI; a respawn re-runs the `init` checks before
        // anything is sent, which a process kept across the sleep would not.
        // The sign-in is a different matter: a respawn uses whatever sign-in
        // the CLI now has but checks only the `init` invariants, so a sign-out
        // during the sleep would surface as an auth error on the first turn.
        // Hence the status refresh on wake — `claude auth status`, no quota —
        // so the menu-bar dot and the setup card are right before that turn.
        // The 30-minute idle teardown is the engine's own.
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // The coordinator first, as on quit: the conversation is about
                // to go, and a turn in flight must end as stopped, not as an
                // answer (`Coordinator.enginesWillStop`).
                self.coordinator.enginesWillStop()
                Task { await self.registry.shutdownAll() }
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task {
                    await self.registry.warmCurrent(because: .wake)
                    await self.registry.refreshRoutineStatuses()
                }
                // Carbon hot keys survive sleep, but a registration that was
                // lost while the machine was away is silent and destructive
                // (Hotkey.swift), so waking is one of the moments worth a check.
                self.hotkey.verify(reason: "wake", after: .milliseconds(500))
            }
        }

        startTrustPollIfNeeded()

        // Updates (M7): the menu bar and About act through the controller,
        // which starts Sparkle only where `UpdatePolicy` allows — never in a
        // Debug build — and shows nothing by itself.
        model.updateActions = updates
        coordinator.updates = model.updates
        coordinator.updateActions = updates
        updates.launch()

        // Glint's own relaunch carries the onboarding step on screen in its
        // arguments, and both of its callers read it from here (D18).
        Relaunch.resumeStep = { [weak self] in LaunchArguments.resumeStep(showing: self?.model.companionRoute) }
        // Whether the window opens by itself, and where (D18, with the lead's
        // order of 2026-10-10): Glint's own relaunch reopens its step, a first
        // run opens Welcome, an untrusted launch opens Permissions; otherwise
        // Glint stays out of the way, which is the product (PLAN §3.1).
        let resumeStep = LaunchArguments.resumeStep(in: ProcessInfo.processInfo.arguments)
        let surface = LaunchSurface.decide(record: model.onboardingRecord, trusted: model.isAccessibilityTrusted,
                                           resumeStep: resumeStep, simulated: simulated)
        if case let .open(route, reason) = surface {
            if reason == .resumedAfterRelaunch, let resumeStep {
                companion.seedVisited(OnboardingFlow.visitedBefore(resumeStep))
            }
            log.notice("the companion opens by itself: \(String(describing: route), privacy: .public)")
            showCompanion(route, because: reason)
        }
    }

    /// Cleanup that has to finish before the process goes away.
    ///
    /// `unprepareAll()` is the load-bearing call: nothing else undoes the
    /// `AXEnhancedUserInterface` flag Glint sets on Chromium browsers, and
    /// leaving it set has known side effects on window-manager tools
    /// (PLAN §2.3, §4.6 step 2).
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        trustPoll?.cancel()
        hotkey.invalidate()
        for observer in [wakeObserver, sleepObserver].compactMap({ $0 }) {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        wakeObserver = nil
        sleepObserver = nil
        Task { @MainActor in
            await coordinator.shutdown()
            // After the coordinator, which ends the session it may have open:
            // then each engine closes its CLI's stdin, waits, and escalates to
            // SIGTERM and SIGKILL (ENGINES §3.8). A quit that skips this —
            // `Tools/run.sh` sends SIGTERM — still leaves no orphan, because the
            // CLI exits on its own when its stdin closes with Glint (§4a L4).
            await registry.shutdownAll()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationDidBecomeActive(_: Notification) {
        refreshTrust()
        sections.forEach { $0.appDidBecomeActive() }
        Task { await registry.refreshRoutineStatuses() }
        // A meter whose stream ended is listened to again, and every engine
        // asked for a fresh figure — activation is when the menu or the
        // setup card is about to be looked at (no timer: PLAN M6b).
        registry.listenForUsage()
        registry.refreshAllUsage()
        hotkey.verify(reason: "app activated")
    }

    // MARK: - The Accessibility grant

    func refreshTrust() {
        let trusted = access.isTrusted()
        guard trusted != model.isAccessibilityTrusted else { return }
        model.isAccessibilityTrusted = trusted
        coordinator.accessibilityTrustChanged()
        // Starts or stops the double-tap monitor. Nothing else notices the
        // grant on its behalf, and a monitor left running untrusted is a
        // shortcut that silently answers nothing.
        hotkey.setAccessibilityTrusted(trusted)
        log.notice("Accessibility grant is now \(trusted ? "granted" : "missing", privacy: .public)")
        sections.forEach { $0.trustDidChange(trusted) }
        if trusted {
            trustPoll?.cancel()
            trustPoll = nil
            // The window was opened to ask for this. It has been given. On
            // Permissions it comes forward once, and the step advances
            // whether or not Glint becomes active (D19) — both are the
            // step's own effects (`PermissionStep`), performed by its
            // section from `trustDidChange` above, so nothing here orders
            // the window front a second time.
            model.onboardingReason = .none
        } else {
            startTrustPollIfNeeded()
        }
    }

    /// Polls only **while the grant is missing**, and stops the moment it
    /// arrives: the grant is given in System Settings, which sends this app no
    /// notification, and idle CPU is a measured acceptance criterion (PLAN M6b).
    /// The interval is asked of `TrustPollPolicy` [UI] before every wait — 1 s
    /// while Permissions is on screen, 2 s while the window is open, 10 s
    /// otherwise (D19).
    private func startTrustPollIfNeeded() {
        guard !model.isAccessibilityTrusted, trustPoll == nil else { return }
        trustPoll = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.trustPollInterval else { return }
                try? await Task.sleep(for: interval)
                guard let self, !Task.isCancelled else { return }
                refreshTrust()
                if model.isAccessibilityTrusted { return }
            }
        }
    }

    /// nil once trusted. "On screen" is the window being open on that route:
    /// System Settings, where the grant is given, usually covers it.
    private var trustPollInterval: Duration? {
        let route = model.companionRoute
        return TrustPollPolicy.interval(trusted: model.isAccessibilityTrusted,
                                        permissionsOnScreen: route == .onboarding(.permissions),
                                        windowOnScreen: route != nil)
    }

    /// The route changed, so the poll's pace may have: a wait already under
    /// way at 10 s would otherwise hold Permissions' first check for as long.
    private func retimeTrustPoll() {
        guard !model.isAccessibilityTrusted else { return }
        trustPoll?.cancel()
        trustPoll = nil
        startTrustPollIfNeeded()
    }

    // MARK: - The companion window

    /// A way into the companion window that is not a click inside it — the
    /// menu, a headline, an error row, the shortcut pressed while untrusted
    /// (D22). The voices go through their section, which asks
    /// `CompanionRouting` for the pane itself.
    func openCompanion(_ entry: CompanionEntry) {
        if entry == .openVoices {
            librarySettings.open(start: nil)
            return
        }
        let (route, reason) = CompanionRouting.route(for: entry, record: model.onboardingRecord)
        showCompanion(route, because: reason)
    }

    /// The menu's `Sign in to {Engine}…` — `Engine ▸`'s, or the headline's,
    /// whose route it names: the window shows the engine's setup, as every
    /// way in does (D22), and then, for an engine that signs in inside Glint
    /// with its card now on screen, its browser sign-in starts, whose page
    /// opens as the answer to this press (`EngineSetup.menuSignIn`,
    /// 2026-11-29). Claude's sign-in is a Terminal command: it only opens.
    func signIn(fromMenu engine: EngineID, route: CompanionRoute? = nil) {
        if let route { showCompanion(route) } else { openCompanion(.setup) }
        engineSettings.signInFromMenu(engine)
    }

    /// A route the menu bar's headline names (`MenuBarAttention.Headline`).
    func showCompanion(_ route: CompanionRoute, because reason: OnboardingReason = .none) {
        companion.show(route, reason: reason)
        startTrustPollIfNeeded()
        hotkey.verify(reason: "companion opened")
    }

    /// The menu bar's `Pause spark` (D15). The item is drawn unavailable while
    /// pausing would leave no way in, from the ways in the model mirrors; the
    /// click asks again from what is in force now, in case the menu was drawn
    /// before a change reached the model, and a refusal changes nothing. The
    /// other surfaces — Settings › General and Shortcut & spark — ask before
    /// calling the writer below themselves (`ShortcutSettings.setSparkShown`).
    func pauseSparkFromMenu(_ paused: Bool) {
        guard InvocationRules.maySetSparkPaused(paused, doubleTap: hotkey.doubleTapModifier,
                                                chord: hotkey.invokeChordState)
        else {
            log.notice("Pause spark refused: the spark is the last way in (D15)")
            return
        }
        setSparkPaused(paused)
    }

    /// The one writer of the spark setting. Every surface that offers it — the
    /// menu bar's `Pause spark` (through `pauseSparkFromMenu`), Settings ›
    /// General, Shortcut & spark and Try it's `Turn the spark on` — routes
    /// through here, because the setting that matters is
    /// `Coordinator.sparkPaused` (it starts and stops `SelectionObserver`) and
    /// `AppModel.sparkPaused` is only what the menu bar renders.
    func setSparkPaused(_ paused: Bool) {
        model.mirrorSparkPaused(paused)
        coordinator.sparkPaused = paused
        UserDefaults.standard.set(paused, forKey: Self.sparkPausedKey)
    }

    /// The one key the spark setting is stored under. A preference, not
    /// content: nothing a user selected or typed is ever written here
    /// (CLAUDE.md, PLAN §4.10).
    static let sparkPausedKey = "sparkPaused"

    /// The prototype menu's `Settings light ▸` (decision 354): switched live
    /// on the open window, in memory only; a Release build draws the default
    /// whatever is chosen (`CompanionGlint.placement`). Until it is used the
    /// window draws `CompanionGlint.standard`, its model's own default.
    func chooseSettingsLight(_ placement: CompanionGlint.Placement) {
        model.settingsLightChoice = placement
        companion.setSettingsLight(CompanionGlint.placement(choice: placement, prototype: PrototypeBuild.isDebug))
    }

    /// The menu's `Engine ▸` pick: the setting itself, remembered — and the
    /// end of any switch an error row made for the open session, so ⌘R after
    /// the pick goes where the menu now says (`Coordinator.fallback`).
    func selectEngine(_ id: EngineID) {
        coordinator.engineChosenInMenu()
        registry.select(id)
    }
}
