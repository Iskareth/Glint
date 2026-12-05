//  ShortcutSettings.swift — the General & shortcuts section: Settings ›
//  General and onboarding's step 4, Shortcut & spark (M6a, D2; D9, D10,
//  D13–D17, D38, D41).
//
//  The views are GlintUI's (`GeneralPane`, `ShortcutSparkStep`) over
//  `GeneralState`; the rules are GlintAccess's (`ShortcutRules`,
//  `DoubleTapRules`, `InvocationRules`). This file runs them: it fills the
//  state and does what only App can — the login item, the hot keys, the live
//  profiles, the spark's one writer (CLAUDE.md pattern 2).
//
//  ## At launch (`launch`, before the hotkey is installed)
//
//  0. the one-time move to ⌃Space (decision 252): a Mac with no invoke
//     chord gets ⌃Space, and a stored ⇧ — the old default — gives way, once:
//     to the double tap of ⌃ until a ⌃Space press reaches Glint (decision
//     280) (`PreferenceStore.migrateInvokeDefaultOnce`);
//  1. a stored chord the recorder would now refuse is cleared, before
//     anything registers it (`HotkeyController.clearRefusedStoredChords`);
//  2. what the clear leaves is decided — when it took the invoke chord and
//     the tap was off, ⌃Space comes back, with the double tap of ⌃ beside it
//     until a press of it arrives, or the double tap of ⌃ when ⌃Space itself
//     was cleared (`InvocationRules.restoreAfterLaunchClear`, decisions 255
//     and 280): a clear never leaves Glint with no keyboard way in;
//  3. a chord counts only once a press of it has reached Glint
//     (`KeyboardAccess` [Core]): with none received and no tap, the double tap
//     of ⌃ comes on, marked as Glint's (`StandInTap` [Core], decision 280) —
//     the owner's Mac, ⌃Space stored and the tap off, comes out with ⌃⌃ on;
//  4. the tap is stored and configured — without this the setting would
//     reset at every launch, M5's `tapEnabled` in memory;
//  5. a cleared invoke chord is said in the menu bar (the dot and headline,
//     until General or the step is shown) and in General (until the window
//     closes after General or the step has shown it), each naming the way in
//     that works now — ⌃Space only once a press of it has arrived;
//  6. the spark's placement and timing are applied before the observer
//     starts. The spark's on/off is never touched here: AppDelegate restores
//     it after `coordinator.start()`, and `setSparkPaused` stays its one
//     writer.
//
//  ## The step's practice (decision 256)
//
//  Shortcut & spark teaches the chord when one is set — ⌃Space by default —
//  and ticks when the hot key fires while the step is in front
//  (`HotkeyController.practiceTakesChordPress`, asking `GeneralState
//  .practiceTakesChordPress`); with no chord it teaches the double tap through
//  its own local monitors (`TapPractice`). What it teaches is
//  `GeneralState.lesson`: the chord — pressing it is how it is proven —
//  unless the user kept macOS's shortcut; never a tap before the grant.
//
//  ## Until ⌃Space has reached Glint (owner, 2026-11-16; decisions 280, 281)
//
//  Whether macOS lets ⌃Space through cannot be read: with "Select the
//  previous input source" on, macOS 15.7 took every press and macOS 27.2.1
//  let them through, and `isTakenBySystem` said "taken" on both. So the hot
//  key's own handler is the evidence (`chordReceived`): the first press that
//  arrives — the practice's included — is remembered per chord, and turns off
//  the double tap of ⌃ Glint kept on meanwhile, if it is still Glint's.
//  macOS's list decides only whether the step and General offer to free
//  ⌃Space (`ControlSpaceAskView` [UI]): the step after `GeneralState
//  .askDelay` with no press, General at once. While the step may make that
//  offer and is on screen, macOS's list is read about once a second
//  (`HotkeyController.recheckHeldBySystem`), and on Glint becoming active.
//  The user's own tap is stored with its mark before anything hears of it,
//  so the stand-in never fights it; their no keeps the tap for good. Glint
//  changes no system setting and writes no other app's preferences.

import AppKit
import GlintAccess
import GlintCore
import GlintUI
import KeyboardShortcuts
import os
import SwiftUI

@MainActor
final class ShortcutSettings: CompanionSection, GeneralActions {
    let id = CompanionSectionID.general
    private let services: CompanionServices
    private let state: GeneralState
    /// Settings › Appearance (M10a lane P2): the glass's clearness and the
    /// text size, drawn in this section (`CompanionRoute.section`).
    private let appearance = AppearanceState()
    private let practice = TapPractice()
    private let log = Logger(subsystem: "com.iskareth.glint", category: "settings")
    /// The route on screen, nil while the window is closed.
    private var route: CompanionRoute?
    /// What the step's practice was started for, so a new lesson starts it
    /// afresh (`practiceFollowsTheLesson`).
    private var practisedLesson: StepLesson?
    /// Shortcut & spark's re-check while it may offer to free ⌃Space
    /// (decision 281), nil whenever the step is not in front or there is no
    /// offer to make.
    private var recheck: Task<Void, Never>?
    /// About once a second: one read of macOS's list (`CopySymbolicHotKeys`).
    private static let recheckInterval: Duration = .seconds(1)

    init(services: CompanionServices) {
        self.services = services
        // The login item's status is read when General is shown, never at
        // launch; the spark's on/off follows the model once a view is up.
        state = GeneralState(preferences: services.preferences,
                             loginRow: LaunchAtLogin.row(status: .notRegistered, location: Self.installLocation),
                             sparkShown: !services.model.sparkPaused, captureEnabled: CaptureShortcut.isEnabled)
        state.actions = self
        appearance.actions = self
        practice.onDoubleTap = { [weak self] in self?.state.practiceDone = true }
    }

    // MARK: - Launch (D41, D9, D10)

    func launch() {
        // A chord counts once a press of it has reached Glint: the store
        // remembers which, and the hot key's handler says when (decision 280).
        services.hotkey.chordSeenWorking = { [preferences = services.preferences] id in
            preferences.isChordSeenWorking(id)
        }
        services.hotkey.chordReceived = { [weak self] in self?.chordReceived() }
        let controlSpaceID = KeyboardShortcuts.Shortcut.controlSpace.seenWorkingID
        let moved = services.preferences.migrateInvokeDefaultOnce(
            invokeChordStored: KeyboardShortcuts.getShortcut(for: .invokeGlint) != nil,
            defaultChordID: controlSpaceID,
            storeDefaultChord: { [hotkey = services.hotkey] in hotkey.storeDefaultChord() }
        )
        log.notice("the move to ⌃Space: \(String(describing: moved), privacy: .public)")
        let cleared = services.hotkey.clearRefusedStoredChords()
        let stored = services.preferences.standInTapState
        let restore = InvocationRules.restoreAfterLaunchClear(
            storedTap: stored.doubleTap, clearedInvokeChord: cleared.invoke?.input,
            invokeChordRemains: KeyboardShortcuts.getShortcut(for: .invokeGlint) != nil,
            controlSpaceRefused: ShortcutRules.clearedAtLaunch(ControlSpace.chord, as: .invoke,
                                                               translate: KeyboardLayout.translate) != nil,
            controlSpaceSeenWorking: services.preferences.isChordSeenWorking(controlSpaceID)
        )
        var standIn = stored
        switch restore {
        case .controlSpace where services.hotkey.storeDefaultChord():
            break
        case .controlSpaceWithStandIn where services.hotkey.storeDefaultChord():
            // ⌃Space is back, but no press of it has reached Glint: the
            // double tap of ⌃ beside it, Glint's until one does (decision 280).
            standIn = StandInTap.State(doubleTap: InvocationRules.fallbackDoubleTap, mark: .glint)
        case .controlSpace, .controlSpaceWithStandIn:
            // ⌃Space could not be stored: the double tap, so a way in remains.
            standIn.doubleTap = InvocationRules.fallbackDoubleTap
        case let .doubleTap(modifier):
            standIn.doubleTap = modifier
        case nil:
            break
        }
        // A chord no press of which has reached Glint is no keyboard way in:
        // the double tap of ⌃ until one does, and Glint's own tap gone once
        // one has (decision 280).
        let chord = services.hotkey.invokeChordState
        standIn = StandInTap.step(chord: chord, standIn)
        if standIn != stored {
            services.preferences.storeStandInTap(standIn)
            log.notice("""
            the double tap is \(standIn.doubleTap?.symbol ?? "off", privacy: .public) \
            (\(standIn.mark?.rawValue ?? "no mark", privacy: .public)): the shortcut was cleared, or is \
            \(String(describing: chord), privacy: .public)
            """)
        }
        let tap = standIn.doubleTap
        services.hotkey.configureDoubleTap(tap)
        if let invoke = cleared.invoke {
            // The way in that works now: ⌃Space once a press of it has
            // arrived, else the tap with ⌃Space to try (decision 280).
            let wayIn = KeyboardAccess.wayInNow(chord: services.hotkey.shortcut?.label,
                                                chordWorking: chord == .working, doubleTap: tap)
            services.model.clearedShortcutWayIn = wayIn
            state.cleared.append(ClearedShortcut(role: .invoke, chord: invoke.label, reason: invoke.reason,
                                                 restored: restore == nil ? nil : wayIn))
        }
        if let capture = cleared.capture {
            state.cleared.append(ClearedShortcut(role: .capture, chord: capture.label, reason: capture.reason,
                                                 restored: nil))
        }
        services.hotkey.practiceTakesChordPress = { [weak self] in self?.chordPracticed() ?? false }
        let snapshot = services.preferences.snapshot
        services.access.liveProfiles.setSparkPlacement(snapshot.sparkPlacement)
        services.coordinator.applySparkTiming(snapshot.sparkTiming)
        refreshShortcuts()
    }

    // MARK: - Views

    func content(for route: CompanionRoute) -> AnyView {
        let refresh: () -> Void = { [weak self] in self?.refreshShortcuts() }
        switch route {
        case .settings(.general):
            let pane = GeneralPane(state: state) { invokeRecorder } captureRecorder: { captureRecorder }
            return AnyView(ModelFollower(model: services.model, refresh: refresh, content: pane))
        case .onboarding(.hotkey):
            let step = ShortcutSparkStep(state: state) { invokeRecorder }
            return AnyView(ModelFollower(model: services.model, refresh: refresh, content: step))
        case .settings(.appearance):
            // As kept now: a popover's ⌘+ may have changed the size since.
            let snapshot = services.preferences.snapshot
            appearance.load(clearness: snapshot.glassClearness, textScale: snapshot.textScale)
            return AnyView(AppearancePane(state: appearance))
        default:
            return AnyView(EmptyView())
        }
    }

    private var invokeRecorder: ShortcutRecorder {
        ShortcutRecorder(
            name: .invokeGlint, role: .invoke, otherName: .captureScreenshot, acceptsDoubleTap: true,
            accessibilityTitle: Copy.General.keyboardShortcut,
            installedApps: { [weak self] in self?.installedApps() ?? [] },
            mayClear: { [weak self] in self?.mayClearInvokeChord() ?? false },
            onOutcome: { [weak self] outcome in self?.invokeRecorded(outcome) }
        )
    }

    private var captureRecorder: ShortcutRecorder {
        ShortcutRecorder(
            name: .captureScreenshot, role: .capture, otherName: .invokeGlint, acceptsDoubleTap: false,
            accessibilityTitle: Copy.General.screenshotShortcut,
            installedApps: { [weak self] in self?.installedApps() ?? [] },
            mayClear: { true },
            onOutcome: { [weak self] outcome in self?.captureRecorded(outcome) }
        )
    }

    // MARK: - The window's events

    func routeDidChange(to route: CompanionRoute?, windowOnScreen _: Bool) {
        self.route = route
        if route == .settings(.general) || route == .onboarding(.hotkey) {
            // D41: the menu's headline and dot have done their job.
            services.model.clearedShortcutWayIn = nil
            state.shortcutViewShown()
            refreshLoginRow()
            refreshShortcuts()
        }
        restartPractice()
        if route == nil {
            // What the window said goes with it; a cleared chord only once
            // General or the step has named it.
            state.windowClosed()
        }
        updateRecheck()
    }

    func appDidBecomeActive() {
        guard route == .settings(.general) || route == .onboarding(.hotkey) else { return }
        refreshLoginRow()
        // Back from System Settings › Keyboard, perhaps with macOS's ⌃Space
        // turned off: the check asks again whether macOS lists the chord
        // (`chordHeldBySystem`), and its change refreshes the offer and the
        // rows (decision 280).
        services.hotkey.verify(reason: "General shown again")
        refreshShortcuts()
    }

    func trustDidChange(_: Bool) {
        refreshShortcuts()
    }

    /// The hot key's check saw something change — Carbon's hold, macOS's
    /// list, the chord, the tap: the stand-in follows the chord first
    /// (decision 280), then the rows.
    func hotkeyDidChange() {
        repairStandInTap()
        refreshShortcuts()
    }

    /// `StandInTap` [Core] over what is stored, with the chord as it is now:
    /// the double tap of ⌃ while no press of the chord has reached Glint and
    /// nothing else opens it, and Glint's own tap gone once one has. The live
    /// tap is configured after the store, so the check it raises reads the
    /// new state and changes nothing more.
    private func repairStandInTap() {
        let chord = services.hotkey.invokeChordState
        guard let repaired = services.preferences.applyStandInTap(chord: chord) else { return }
        log.notice("""
        the shortcut is \(String(describing: chord), privacy: .public): the double tap is \
        \(repaired.doubleTap?.symbol ?? "off", privacy: .public) (\(repaired.mark?.rawValue ?? "no mark", privacy: .public))
        """)
        services.hotkey.configureDoubleTap(repaired.doubleTap)
    }

    /// A press of the chord reached Glint — asked first by the hot key's own
    /// handler, the step's practice included (decision 280). The first for
    /// this chord is remembered: from now on it counts as a way in, and the
    /// double tap Glint kept on meanwhile goes, if it is still Glint's.
    private func chordReceived() {
        guard let shortcut = services.hotkey.shortcut else { return }
        let id = shortcut.seenWorkingID
        guard !services.preferences.isChordSeenWorking(id) else { return }
        services.preferences.recordChordSeenWorking(id)
        log.notice("\(shortcut.label.text, privacy: .public) reached Glint: it counts as a way in from now on")
        repairStandInTap()
        refreshShortcuts()
    }

    // MARK: - GeneralActions

    /// Settings › General's `Open Glint when you log in`, and the one place
    /// besides `OnboardingSteps.finishOnboarding` that registers or
    /// unregisters the login item (D17). Only from `/Applications`: the row's
    /// switch is unavailable elsewhere, and this asks again.
    func setOpenAtLogin(_ on: Bool) {
        guard LaunchAtLogin.row(status: services.loginItem.status, location: Self.installLocation).isAvailable
        else { return }
        do {
            if on {
                try services.loginItem.register()
            } else {
                try services.loginItem.unregister()
            }
            log.notice("open at login \(on ? "on" : "off", privacy: .public)")
        } catch {
            log.error("""
            open at login could not be turned \(on ? "on" : "off", privacy: .public): \
            \(error.localizedDescription, privacy: .public)
            """)
        }
        refreshLoginRow()
    }

    func openLoginItems() {
        services.loginItem.openSystemSettings()
    }

    /// The double tap's picker, or a double tap recorded in the recorder
    /// (D16), checked against the ways in first (D15).
    func chooseDoubleTap(_ modifier: DoubleTapModifier?) {
        let chord = services.hotkey.invokeChordState
        let verdict = InvocationRules.mayChange(to: waysIn(doubleTap: modifier, chord: chord,
                                                           sparkOn: !services.model.sparkPaused))
        guard verdict.keeps else {
            state.waysIn = verdict
            return
        }
        // The user's own tap, stored with its mark before the live tap
        // raises a check: while the chord is unproven it is theirs, and the
        // stand-in never takes it back (decision 280).
        services.preferences.chooseDoubleTap(modifier, chord: chord)
        services.hotkey.configureDoubleTap(modifier)
        state.waysIn = nil
        // A new key is practised afresh — the ✓ was for the old one — when
        // the tap is what the step teaches (`practiceFollowsTheLesson`).
        refreshShortcuts()
    }

    /// `Show the spark when you select text`, through the spark's one writer
    /// (`AppDelegate.setSparkPaused`) once the ways in allow it (D15).
    func setSparkShown(_ shown: Bool) {
        let verdict = InvocationRules.mayChange(to: waysIn(doubleTap: services.hotkey.doubleTapModifier,
                                                           chord: services.hotkey.invokeChordState, sparkOn: shown))
        guard verdict.keeps else {
            state.waysIn = verdict
            return
        }
        services.setSparkPaused(!shown)
        state.waysIn = nil
        refreshShortcuts()
    }

    func applySparkPlacement(_ placement: SparkPlacement) {
        // Placement never changes a profile's preparation, so the reader
        // has nothing to reconcile (D11 is Advanced's).
        services.access.liveProfiles.setSparkPlacement(placement)
    }

    func applySparkTiming(_ timing: SparkTiming) {
        services.coordinator.applySparkTiming(timing)
    }

    func setCaptureShortcutEnabled(_ on: Bool) {
        CaptureShortcut.setEnabled(on)
        if !on { state.captureAssessment = nil }
        refreshShortcuts()
    }

    /// `Try again`, through `GeneralState.retryRegistration`, which has
    /// marked the retry so the fault it may report reads as the retry's.
    func retryShortcutRegistration() {
        // Ends any recording first: a repair run while the hot keys are off
        // would fight the recorder (`HotkeyController.retryRegistration`).
        services.releaseRecorderFocus()
        services.hotkey.retryRegistration()
        refreshShortcuts()
    }

    func showPermissions() {
        services.show(.onboarding(.permissions))
    }

    /// The input-source note's `Open Keyboard Settings` (decision 254):
    /// System Settings › Keyboard, where the user turns macOS's ⌃Space off.
    /// Glint opens the pane and changes nothing.
    func openKeyboardSettings() {
        guard let url = URL(string: ControlSpace.keyboardSettingsURL) else { return }
        NSWorkspace.shared.open(url)
    }

    /// The ask's `Keep macOS's shortcut` (decision 280): the double tap stays
    /// on for good — ⌃ if none was — and the ask goes. macOS keeps ⌃Space;
    /// Glint changes nothing of macOS's.
    func keepMacOSShortcut() {
        let kept = services.preferences.keepMacOSShortcut()
        let symbol = kept.doubleTap?.symbol ?? "nothing"
        log.notice("macOS keeps the shortcut at the user's word: the double tap of \(symbol, privacy: .public) stays")
        services.hotkey.configureDoubleTap(kept.doubleTap)
        refreshShortcuts()
    }

    // MARK: - The step's practice (decision 256)

    /// What the step practises follows what it teaches (`GeneralState
    /// .lesson`): the chord — a press of it ticks through `chordPracticed`,
    /// and proves it — else the double tap with the grant, through its local
    /// monitors; neither away from the step.
    private func restartPractice() {
        practisedLesson = nil
        guard route == .onboarding(.hotkey) else {
            practice.stop()
            return
        }
        state.practiceDone = false
        let lesson = state.lesson
        practisedLesson = lesson
        if case let .doubleTap(tap) = lesson {
            practice.start(tap)
        } else {
            practice.stop()
        }
    }

    /// A new lesson — the user kept macOS's shortcut, the grant came, the
    /// tap or the chord changed — is practised afresh.
    private func practiceFollowsTheLesson() {
        guard route == .onboarding(.hotkey), state.lesson != practisedLesson else { return }
        restartPractice()
    }

    /// The step's re-check (decision 281): about once a second, only while
    /// Shortcut & spark is the route on screen and could offer to free
    /// ⌃Space (`GeneralState.controlSpaceAsk`), reading macOS's list alone and
    /// checking the hot key only when it changed — and, once the window has
    /// been on screen `GeneralState.askDelay` with no press, letting the step
    /// show the offer. Any other route, a closed window, a press or the offer
    /// gone ends it; Glint becoming active checks too (`appDidBecomeActive`).
    private func updateRecheck() {
        guard route == .onboarding(.hotkey), state.controlSpaceAsk != nil else {
            recheck?.cancel()
            recheck = nil
            return
        }
        guard recheck == nil else { return }
        recheck = Task { @MainActor [weak self] in
            var waited: Duration = .zero
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.recheckInterval)
                guard !Task.isCancelled, let self else { return }
                guard services.model.isCompanionWindowOnScreen else { continue }
                waited += Self.recheckInterval
                if waited >= GeneralState.askDelay, !state.stepWaitedForPress { state.stepWaitedForPress = true }
                services.hotkey.recheckHeldBySystem(reason: "Shortcut & spark's re-check")
            }
        }
    }

    /// A press of the chord, asked by the hot key before it opens Glint:
    /// the step's practice while the step is in front.
    private func chordPracticed() -> Bool {
        guard GeneralState.practiceTakesChordPress(stepOnScreen: route == .onboarding(.hotkey),
                                                   companionIsFront: services.companionIsFront())
        else { return false }
        state.practiceDone = true
        return true
    }

    // MARK: - The recorders' outcomes

    private func invokeRecorded(_ outcome: ShortcutRecorderOutcome) {
        switch outcome {
        case .began:
            state.invokeAssessment = nil
        case let .stored(assessment):
            state.invokeAssessment = assessment == .accept ? nil : assessment
            // The recording has ended and the hot keys are back, but the
            // window is still key: checked past the recorder's skip, so a
            // fault row the new chord fixed goes now (`HotkeyCheck`).
            services.hotkey.verify(reason: "shortcut recorded", recordingEnded: true)
            // A new chord is practised afresh.
            restartPractice()
        case let .refused(notice):
            state.invokeAssessment = .refuse(notice)
        case .cleared:
            state.invokeAssessment = nil
            state.waysIn = nil
            services.hotkey.verify(reason: "shortcut cleared")
            // With no chord, the step teaches the double tap, if it is on.
            restartPractice()
        case .clearRefused:
            state.waysIn = .refuse(.noWayIn)
            return
        case let .doubleTap(modifier):
            chooseDoubleTap(modifier)
            return
        case .cancelled:
            break
        }
        refreshShortcuts()
    }

    private func captureRecorded(_ outcome: ShortcutRecorderOutcome) {
        switch outcome {
        case .began, .cleared: state.captureAssessment = nil
        case let .stored(assessment): state.captureAssessment = assessment == .accept ? nil : assessment
        case let .refused(notice): state.captureAssessment = .refuse(notice)
        case .clearRefused, .doubleTap, .cancelled: break
        }
        refreshShortcuts()
    }

    /// ⌫ in the invoke recorder: allowed unless it leaves no way in (D15).
    private func mayClearInvokeChord() -> Bool {
        let verdict = InvocationRules.mayChange(to: waysIn(doubleTap: services.hotkey.doubleTapModifier,
                                                           chord: .none, sparkOn: !services.model.sparkPaused))
        return verdict.keeps
    }

    // MARK: - Filling the state

    private func waysIn(doubleTap: DoubleTapModifier?, chord: InvokeChordState,
                        sparkOn: Bool) -> InvocationRules.WaysIn
    {
        InvocationRules.WaysIn(doubleTap: doubleTap, chord: chord, sparkOn: sparkOn)
    }

    /// What the hot keys, the model and the store say now. What the fault
    /// and ways-in rows make of it is `GeneralState`'s rule.
    private func refreshShortcuts() {
        let hotkey = services.hotkey
        let model = services.model
        let invoke = KeyboardShortcuts.getShortcut(for: .invokeGlint)
        let chord = hotkey.invokeChordState
        state.trusted = model.isAccessibilityTrusted
        state.doubleTap = hotkey.doubleTapModifier
        state.doubleTapNotes = DoubleTapRules.notes(for: hotkey.doubleTapModifier, installedApps: installedApps(),
                                                    trusted: model.isAccessibilityTrusted)
        state.invokeChord = invoke?.label
        let mark = services.preferences.standInTapMark
        state.tapIsStandIn = mark == .glint
        state.keepsMacOSShortcut = mark == .declined
        state.captureChord = KeyboardShortcuts.getShortcut(for: .captureScreenshot)?.label
        state.captureEnabled = CaptureShortcut.isEnabled
        state.updateRegistration(notReceived: hotkey.health == .notRegistered)
        state.risk = hotkey.risk.notice
        state.chordNotes = ControlSpace.notes(invokeChord: invoke?.chordInput, shadowedBySystem: hotkey.isShadowedBySystem,
                                              seenWorking: chord == .working, installedApps: installedApps())
        state.sparkShown = !model.sparkPaused
        // The offer to free ⌃Space: while it is the shortcut, no press of it
        // has arrived, the user has not said no, and macOS lists it — the one
        // thing that list decides (decision 280).
        state.updateControlSpaceAsk(
            controlSpace: invoke.map { ControlSpace.isExempt($0.chordInput, as: .invoke) } ?? false,
            heldByMacOS: hotkey.chordHeldBySystem, seenWorking: chord == .working, declined: mark == .declined
        )
        state.updateWaysIn(InvocationRules.mayChange(to: waysIn(doubleTap: hotkey.doubleTapModifier,
                                                                chord: chord, sparkOn: !model.sparkPaused)))
        // The menu bar's `Pause spark` asks the same ways in (D15), and can
        // observe only the model.
        model.mirrorKeyboardWaysIn(doubleTap: hotkey.doubleTapModifier, chord: chord)
        // A cleared shortcut's headline and line name the way in that works
        // now: ⌃Space once a press of it has arrived, before that the tap
        // with ⌃Space to try (decision 280).
        let wayIn = KeyboardAccess.wayInNow(chord: invoke?.label, chordWorking: chord == .working,
                                            doubleTap: hotkey.doubleTapModifier)
        if model.clearedShortcutWayIn != nil, let wayIn, wayIn != model.clearedShortcutWayIn {
            model.clearedShortcutWayIn = wayIn
        }
        state.updateClearedWayIn(wayIn)
        practiceFollowsTheLesson()
        updateRecheck()
    }

    private func refreshLoginRow() {
        state.loginRow = LaunchAtLogin.row(status: services.loginItem.status, location: Self.installLocation)
    }

    /// Of the apps a note or a warning can name, those Launch Services finds
    /// — by bundle id only (THREAT-MODEL §7).
    private func installedApps() -> Set<String> {
        let ids = KnownShortcuts.bundleIDs.union([DoubleTapRules.claudeAppBundleID])
            .union(DoubleTapRules.jetBrainsBundleIDs).union(ControlSpace.editorBundleIDs)
        return ids.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    }

    private static var installLocation: InstallLocation {
        InstallLocation.assess(bundlePath: Bundle.main.bundlePath)
    }
}

/// Keeps General's state in step with what the menu bar can change while the
/// window is open — the spark's pause, the grant — by watching the model.
private struct ModelFollower<Content: View>: View {
    let model: AppModel
    let refresh: () -> Void
    let content: Content

    var body: some View {
        content
            .onChange(of: model.sparkPaused, initial: true) { refresh() }
            .onChange(of: model.isAccessibilityTrusted) { refresh() }
    }
}

// MARK: - Settings › Appearance (M10a lane P2)

extension ShortcutSettings: AppearanceActions {
    /// Kept at once; the next popover opens on it.
    func setGlassClearness(_ clearness: GlassClearness) {
        services.preferences.setGlassClearness(clearness)
        log.notice("glass clearness: \(clearness.rawValue, privacy: .public)")
    }

    /// Kept at once; the next popover opens at it (`Coordinator+Present`).
    func setTextScale(_ scale: TextScale) {
        services.preferences.setTextScale(scale)
        log.notice("text size: \(scale.percent, privacy: .public) %")
    }
}
