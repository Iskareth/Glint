//  OnboardingSteps.swift — onboarding's own section: Welcome, Permissions, Try
//  it and Done (M6a lane O; D2, D18, D19, D29–D31, D44, LD4).
//
//  The four screens are GlintUI's (`WelcomeStepView`, `PermissionsStepView`,
//  `TryItStepView`, `DoneStepView`), drawn from one `OnboardingState` this
//  section keeps and fills from the app's live state while the window is open;
//  this section is their actions. Every rule they follow is a tested value —
//  `PermissionStep`, `TryItProgress`, `TryItReadiness`, `TryItLayout`,
//  `PracticeSession`, `LaunchAtLogin`, `DoneSummary` — and this file only
//  applies what each decides:
//
//    · **Permissions** asks `PermissionStep` what to do: one per window
//      opening, built when the window first shows — armed with Glint's own
//      relaunch only when that relaunch reopened Permissions
//      (`OnboardingState.relaunchArmsPermissions`) — and fed every appearance
//      of the step before anything else, so the relaunch is consumed by the
//      first appearance and a later Back onto a granted step waits for
//      Continue (D19). A grant, or its loss, reaches the rule through
//      `OnboardingState.permissionEvent`, and what it decides is drawn
//      through `OnboardingState.draw`. Its `Allow Accessibility…` is **the
//      one place in the whole product that calls
//      `AXIsProcessTrustedWithOptions` with the prompt flag**
//      (ARCHITECTURE §5; `CompanionGrepTests
//      .onlyThePermissionsStepPrompts`), and `Restart Glint` relaunches into
//      this step, simulated if this run is (D18).
//    · **Try it** runs in the practice helper (`PracticeLauncher`), ticks its
//      checklist from the Coordinator's bundle-id-only events, warms the
//      engine when it appears, ends the helper when the step is left or the
//      window closes, and brings the window back when the user ends the email
//      themselves (`PracticeSession`, DESIGN decision 245).
//    · **Done** applies the login item only here, only if its box is still
//      checked and Glint runs from `/Applications` (LD4), completes the
//      onboarding record (`OnboardingState.completed`) through its one
//      writer, and closes the window.
//
//  The record's `opened` and last step are the window's to keep
//  (`CompanionWindowController.go`); this section writes only the completion.
//  Timing lines for the < 3 min acceptance carry step ids and seconds only:
//  `onboarding: {step} entered at +{s}s`, `tryit: {item} at +{s}s`.

import AppKit
import ApplicationServices
import GlintCore
import GlintEngines
import GlintUI
import Observation
import os
import SwiftUI

@MainActor
final class OnboardingSteps: CompanionSection, OnboardingActions {
    let id = CompanionSectionID.onboarding
    private let services: CompanionServices
    private let state = OnboardingState()
    private let practice = PracticeLauncher()
    private let log = Logger(subsystem: "com.iskareth.glint", category: "onboarding")
    /// The timing lines' origin: this Glint's launch, near enough (the
    /// sections are built as the launch begins).
    private let started = ContinuousClock.now

    /// The Permissions step's rule (D19): one per window opening.
    private var permissionStep: PermissionStep?
    /// Whether the window was on screen at the last route change.
    private var windowOnScreen = false
    /// The route on screen, as this section last heard it.
    private var route: CompanionRoute?
    /// Permissions' 1 s advance after a grant, cancelled if the step is left.
    private var advance: Task<Void, Never>?
    /// `PermissionStep`'s clock, once a second while it may still show the
    /// stale-grant hint.
    private var clock: Task<Void, Never>?
    /// Whether a live refresh is armed (`track`).
    private var tracking = false

    init(services: CompanionServices) {
        self.services = services
    }

    func launch() {
        // Try it's checklist hears every app's events and keeps the
        // helper's (D30); the events carry bundle ids and nothing else.
        services.coordinator.onTryItEvent = { [weak self] event in self?.heard(event) }
        practice.companionOnTryIt = { [weak self] in
            guard let self else { return false }
            return self.windowOnScreen && self.route == .onboarding(.tryIt)
        }
        practice.companionIsFront = { [weak self] in self?.services.companionIsFront() ?? false }
        practice.bringCompanionForward = { [weak self] in self?.services.comeForward() }
        state.installLocation = InstallLocation.assess(bundlePath: Bundle.main.bundlePath)
        state.simulated = services.isSimulated
    }

    func content(for route: CompanionRoute) -> AnyView {
        switch route {
        case .onboarding(.welcome): AnyView(WelcomeStepView(state: state, actions: self))
        case .onboarding(.permissions): AnyView(PermissionsStepView(state: state, actions: self))
        case .onboarding(.tryIt): AnyView(TryItStepView(state: state, actions: self))
        case .onboardingDone: AnyView(DoneStepView(state: state, actions: self))
        default: AnyView(EmptyView())
        }
    }

    // MARK: - The window's routes

    func routeDidChange(to route: CompanionRoute?, windowOnScreen: Bool) {
        let windowOpened = windowOnScreen && !self.windowOnScreen
        self.windowOnScreen = windowOnScreen
        let previous = self.route
        self.route = route
        if windowOpened {
            // Built once per window opening, before any appearance of the
            // step is fed to it, and armed with Glint's own relaunch only
            // when that relaunch reopened Permissions itself (D19).
            permissionStep = PermissionStep(resumedAfterRelaunch:
                OnboardingState.relaunchArmsPermissions(reason: services.model.onboardingReason, openedOn: route))
            state.openAtLogin = true
            startTracking()
        }
        if previous == .onboarding(.permissions), route != previous { leftPermissions() }
        // Leaving Try it, or closing the window, ends the practice helper.
        if route != .onboarding(.tryIt) { practice.end() }
        guard let route, route != previous else { return }
        logEntered(route)
        refresh()
        switch route {
        case .onboarding(.permissions): permissionsAppeared()
        case .onboarding(.tryIt): tryItAppeared()
        default: break
        }
    }

    func trustDidChange(_ trusted: Bool) {
        refresh()
        guard route == .onboarding(.permissions) else { return }
        if !trusted {
            // The grant went while the step is on screen: its granted state
            // and any advance go with it, and the rule — told below — waits
            // for the next grant.
            state.showsGranted = false
            advance?.cancel()
            advance = nil
        }
        apply(feedPermissionStep(OnboardingState.permissionEvent(trusted: trusted)))
        if !trusted { startClock() }
    }

    func hotkeyDidChange() {
        refresh()
    }

    func appDidBecomeActive() {
        refresh()
    }

    // MARK: - Welcome

    func continueFromWelcome() {
        services.show(OnboardingFlow.next(after: .onboarding(.welcome)) ?? .onboarding(.chooseAI))
    }

    // MARK: - Permissions

    /// Every appearance of the step, fed to its rule first.
    private func permissionsAppeared() {
        state.showsGranted = false
        state.showsStaleHint = false
        apply(feedPermissionStep(.appeared(trusted: services.model.isAccessibilityTrusted)))
        if !services.model.isAccessibilityTrusted { startClock() }
    }

    private func leftPermissions() {
        advance?.cancel()
        advance = nil
        stopClock()
    }

    private func feedPermissionStep(_ event: PermissionStep.Event) -> [PermissionStep.Effect] {
        guard var step = permissionStep else { return [] }
        let effects = step.handle(event, now: .now)
        permissionStep = step
        return effects
    }

    private func apply(_ effects: [PermissionStep.Effect]) {
        for effect in effects {
            // The granted state and the hint are drawn by the state; the
            // rest is this section's to perform.
            state.draw(effect)
            switch effect {
            case .showGranted, .showStaleHint:
                stopClock()
            case .bringForward:
                // Ordered front once and activation asked for once; nothing
                // waits for it (D19).
                services.bringForward()
            case let .advance(after: delay):
                scheduleAdvance(after: delay)
            }
        }
    }

    /// On to Shortcut & spark after `delay`, unless the step was left
    /// meanwhile — whether or not Glint came forward.
    private func scheduleAdvance(after delay: Duration) {
        advance?.cancel()
        advance = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            // The route may have changed during the wait (pattern 5).
            guard let self, !Task.isCancelled, self.route == .onboarding(.permissions) else { return }
            self.services.show(OnboardingFlow.next(after: .onboarding(.permissions)) ?? .onboarding(.hotkey))
        }
    }

    private func startClock() {
        guard clock == nil else { return }
        clock = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                self.apply(self.feedPermissionStep(.tick))
            }
        }
    }

    private func stopClock() {
        clock?.cancel()
        clock = nil
    }

    func allowAccessibility() {
        Self.promptForAccessibility()
        apply(feedPermissionStep(.askedForAccess))
        startClock()
    }

    func openAccessibilitySettings() {
        Self.openAccessibilityPane()
        apply(feedPermissionStep(.openedSettings))
        startClock()
    }

    /// `Restart Glint`: Glint quits and opens again on this step, simulated
    /// if this run is (D18, `Relaunch`).
    func restartGlint() {
        services.relaunch()
    }

    /// `Set up screenshots…`: the Screenshots window, whose own restart also
    /// reopens the step on screen (D31).
    func setUpScreenshots() {
        services.showScreenshotSetup()
    }

    private static func openAccessibilityPane() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    private static func promptForAccessibility() {
        // `kAXTrustedCheckOptionPrompt` is a mutable global `CFString`, which
        // Swift 6 will not let a concurrent context touch. Its value is the
        // stable, documented key name, so the string is written out rather than
        // wrapped in an `nonisolated(unsafe)` alias.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    // MARK: - Try it

    /// A fresh attempt each time the step appears (a finished one stays
    /// finished), and the engine warmed for it.
    private func tryItAppeared() {
        state.progress.restart()
        guard state.readiness.showsSteps else { return }
        Task { await services.registry.warmCurrent(because: .tryIt) }
    }

    func openPracticeEmail() {
        practice.open(frame: practiceFrame())
    }

    func turnSparkOn() {
        services.setSparkPaused(false)
    }

    func showPermissions() {
        services.show(.onboarding(.permissions))
    }

    func showChooseAI() {
        services.show(.onboarding(.chooseAI))
    }

    /// One Coordinator event: the checklist keeps the helper's.
    private func heard(_ event: TryItEvent) {
        for item in state.progress.handle(event) {
            log.notice("tryit: \(item.id, privacy: .public) at +\(self.elapsed, privacy: .public)s")
        }
    }

    /// Beside the companion window, on its screen (`TryItLayout`), from the
    /// window's own frame: nil, and the helper's own placement, only if the
    /// window has gone.
    private func practiceFrame() -> CGRect? {
        guard let companion = services.companionFrame() else { return nil }
        return TryItLayout.frame(screen: companion.screen, window: companion.window)
    }

    // MARK: - Done

    func finish() {
        finishOnboarding()
    }

    /// Done: the login item if its box is still checked and Glint runs from
    /// `/Applications` (LD4) — an error is logged, and Settings › General
    /// shows the truth next time — then onboarding is completed, through the
    /// record's one writer, which keeps it in memory only when simulated
    /// (D37), and the window closes.
    func finishOnboarding() {
        if LaunchAtLogin.appliesOnDone(checked: state.openAtLogin, location: state.installLocation,
                                       status: services.loginItem.status)
        {
            do {
                try services.loginItem.register()
                log.notice("registered Glint to open at login")
            } catch {
                log.error("the login item was not registered (\((error as NSError).code, privacy: .public))")
            }
        }
        services.recordOnboarding(OnboardingState.completed(services.model.onboardingRecord))
        log.notice("onboarding: completed at +\(self.elapsed, privacy: .public)s")
        services.closeWindow()
    }

    // MARK: - Live state

    /// Copies the app's live state into what the screens draw. Reads only the
    /// app's models, never `state`, so a refresh cannot re-trigger itself.
    private func refresh() {
        let model = services.model
        let registry = services.registry
        let trusted = model.isAccessibilityTrusted
        // The chord is what Try it asks for — a press of it is what proves it
        // (decision 280) — unless the user kept macOS's shortcut: then the tap.
        let keptMacOSShortcut = services.preferences.standInTapMark == .declined
        let invocation = OnboardingInvocation.from(
            doubleTap: services.preferences.snapshot.doubleTap,
            chord: keptMacOSShortcut ? nil : services.hotkey.shortcut?.label.text
        )
        state.trusted = trusted
        state.reason = model.onboardingReason
        state.engine = registry.selected
        state.invocation = invocation
        state.readiness = TryItReadiness.assess(paused: model.sparkPaused, trusted: trusted,
                                                engineRegistered: registry.current != nil,
                                                engineStatus: registry.currentStatus)
        state.summary = DoneSummary.make(engine: registry.selected, engineRegistered: registry.current != nil,
                                         engineStatus: registry.currentStatus, trusted: trusted,
                                         invocation: invocation, skills: services.coordinator.voices.activeSkillNames,
                                         dotShows: model.menuBarState == .needsAttention)
    }

    /// Keeps `state` following the app while the window is open: one armed
    /// observation at a time, re-armed after each change, and let lapse once
    /// the window has closed.
    private func startTracking() {
        guard !tracking else { return }
        tracking = true
        track()
    }

    private func track() {
        guard windowOnScreen else {
            tracking = false
            return
        }
        withObservationTracking {
            refresh()
        } onChange: { [weak self] in
            Task { @MainActor in self?.track() }
        }
    }

    // MARK: - Timing

    /// Seconds since `started`, to a tenth.
    private var elapsed: String {
        let duration = ContinuousClock.now - started
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        return String(format: "%.1f", seconds)
    }

    private func logEntered(_ route: CompanionRoute) {
        let id: String
        switch route {
        case let .onboarding(step): id = step.rawValue
        case .onboardingDone: id = "done"
        case .settings: return
        }
        log.notice("onboarding: \(id, privacy: .public) entered at +\(self.elapsed, privacy: .public)s")
    }
}
