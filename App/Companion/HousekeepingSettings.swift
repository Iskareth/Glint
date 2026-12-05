//  HousekeepingSettings.swift — the Housekeeping section: Settings › Apps,
//  Privacy, About and Advanced (M6a lane H, D2).
//
//  The panes are GlintUI's (`AppsPane`, `PrivacyPane`, `AboutPane`,
//  `AdvancedPane`), drawn from `HousekeepingState`; this section reads the
//  world into that state and does what the user asked through
//  `HousekeepingActions`. The rules are values it only applies
//  (`ExcludedAppsList`, `StoredLocation`, `CompanionRouting`).
//
//  **Two settings reach the profile table** (THREAT-MODEL T14, D11, D12): the
//  user's exclusions (`apps.excluded`) and the browser and Electron
//  preparation (`apps.prepareForReading`). Each is applied to
//  `access.liveProfiles` — narrow-only, `AppOverrides` [Access] — in `launch()`,
//  synchronously and before the observer starts (it runs before
//  `coordinator.start()`, when the reader has prepared nothing, so it needs no
//  reconcile), and again on every change, **each change followed by the
//  reader's reconcile** (`SelectionReader.profilesChanged()`): a newly
//  excluded app, or every Chromium app once the switch is off, has
//  `AXEnhancedUserInterface` unset at once rather than at the next selection;
//  Electron's `AXManualAccessibility` has no unset and stays until that app
//  quits. `CaptureExclusions` follows through `access.profiles`
//  (`CaptureWiring`). `ExclusionAppliedGrepTests` [UI] holds both halves.
//  `unprepareAll()` stays the quit path only.
//
//  **Nothing here prompts.** Accessibility's `Open System Settings` opens the
//  pane; Screen Recording's status is `CaptureWiring.hasPermission`, a
//  preflight, and `Set up…` opens the Screenshots window, whose `Allow…` is
//  the only screen-recording prompt (PLAN §3.11 c7). `Reveal in Finder`
//  selects a file or folder and opens nothing.

import AppKit
import GlintAccess
import GlintCore
import GlintUI
import os
import SwiftUI

@MainActor
final class HousekeepingSettings: CompanionSection, HousekeepingActions {
    let id = CompanionSectionID.housekeeping
    private let services: CompanionServices
    private let log = Logger(subsystem: "com.iskareth.glint", category: "settings")
    /// About's updates are the menu bar's: one `UpdatesState`, `AppModel`'s.
    private let state: HousekeepingState
    private var exclusions = ExcludedAppsList(userIDs: [], builtIns: HousekeepingSettings.builtIns)
    /// The pane on screen, if one of this section's is.
    private var shownPane: SettingsPane?

    /// `GuardRail`'s groups, which no setting can shorten (T14).
    static let builtIns: [ExcludedAppsGroup] = [
        ExcludedAppsGroup(.passwordManagers, ids: GuardRail.passwordManagers),
        ExcludedAppsGroup(.terminals, ids: GuardRail.terminals),
        ExcludedAppsGroup(.system, ids: GuardRail.system),
        ExcludedAppsGroup(.glint, ids: GuardRail.glint),
    ]

    /// System Settings › Privacy & Security › Accessibility.
    private static let accessibilitySettings =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

    init(services: CompanionServices) {
        self.services = services
        state = HousekeepingState(updates: services.model.updates)
    }

    // MARK: - CompanionSection

    /// The stored exclusions and the preparation switch reach the live table
    /// before anything reads it (`CompanionSection.launch`). The table is
    /// given the list the pane draws — the stored ids as `ExcludedAppsList`
    /// keeps them, trimmed and lowercased — so the two cannot disagree: given
    /// the ids as read, a hand-edited `" com.apple.TextEdit"` was listed as
    /// excluded while the guard read TextEdit (review finding 16).
    func launch() {
        let stored = services.preferences.snapshot
        exclusions = ExcludedAppsList(userIDs: stored.excludedApps, builtIns: Self.builtIns)
        services.access.liveProfiles.setUserExclusions(exclusions.userIDs)
        services.access.liveProfiles.setPrepareApps(stored.prepareApps)
        state.prepareApps = stored.prepareApps
        log.notice("""
        settings applied: \(self.exclusions.userIDs.count, privacy: .public) excluded apps, \
        preparation \(stored.prepareApps ? "on" : "off", privacy: .public)
        """)
    }

    func content(for route: CompanionRoute) -> AnyView {
        guard case let .settings(pane) = route else { return AnyView(EmptyView()) }
        switch pane {
        case .apps: return AnyView(AppsPane(state: state, actions: self))
        case .privacy: return AnyView(PrivacyPane(state: state, actions: self))
        case .about: return AnyView(AboutPane(state: state, actions: self))
        case .advanced: return AnyView(AdvancedPane(state: state, actions: self))
        default: return AnyView(EmptyView())
        }
    }

    func routeDidChange(to route: CompanionRoute?, windowOnScreen _: Bool) {
        let pane: SettingsPane? = if case let .settings(pane)? = route, route?.section == id { pane } else { nil }
        if pane != shownPane {
            // A pane left behind starts fresh next time: no add flow, no
            // sentence about something done before.
            state.isAddingApp = false
            state.appsMessage = nil
            state.recentAnswersForgotten = false
        }
        shownPane = pane
        if let pane { refresh(pane) }
    }

    /// Back from System Settings or Finder: a grant may have changed, an app
    /// may have been installed or opened.
    func appDidBecomeActive() {
        if let shownPane { refresh(shownPane) }
    }

    func trustDidChange(_ trusted: Bool) {
        state.accessibilityAllowed = trusted
    }

    /// Reads what `pane` shows. Nothing here prompts.
    private func refresh(_ pane: SettingsPane) {
        switch pane {
        case .apps: refreshApps()
        case .privacy:
            state.accessibilityAllowed = services.model.isAccessibilityTrusted
            state.screenRecordingAllowed = services.coordinator.capture.hasPermission
            state.locations = storedLocations()
        case .about:
            state.version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
            state.build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        case .advanced, .general, .appearance, .ai, .skills, .memory, .actions, .connections:
            break
        }
    }

    private func refreshApps() {
        state.showApps(exclusions, names: AppPicker.installedNames(of: exclusions.allIDs),
                       running: AppPicker.runningApps())
    }

    // MARK: - Apps

    func beginAddingApp() {
        state.appsMessage = nil
        refreshApps()
        state.isAddingApp = true
    }

    func cancelAddingApp() {
        state.isAddingApp = false
    }

    func chooseApp() {
        AppPicker.choose { [weak self] bundleID in self?.add(bundleID) }
    }

    func addRunningApp(_ bundleID: String) {
        add(bundleID)
    }

    func removeExcludedApp(_ bundleID: String) {
        guard exclusions.remove(bundleID) else { return }
        state.appsMessage = nil
        applyExclusions()
    }

    /// An `Add` from either source: excluded at once, or the sentence that
    /// says why not (`ExcludedAppsList.add`).
    private func add(_ bundleID: String?) {
        let result = exclusions.add(bundleID)
        state.appsMessage = Copy.Housekeeping.addMessage(result)
        guard case .added = result else {
            log.notice("an app was not excluded: \(String(describing: result), privacy: .public)")
            return
        }
        state.isAddingApp = false
        applyExclusions()
    }

    /// Stores the user's exclusions — the whole list, as the change left it —
    /// narrows the live table with them, and has the reader reconcile at
    /// once: a newly excluded app is unprepared now, and a removed one is
    /// prepared at its next selection (D11). Every change to `exclusions`
    /// calls this on its success path (`ExclusionAppliedGrepTests` [UI]).
    private func applyExclusions() {
        services.preferences.setExcludedApps(exclusions.userIDs)
        services.access.liveProfiles.setUserExclusions(exclusions.userIDs)
        let reader = services.access.reader
        Task { await reader.profilesChanged() }
        log.notice("excluded apps changed: \(self.exclusions.userIDs.count, privacy: .public) of the user's")
        refreshApps()
    }

    // MARK: - Privacy

    func reveal(_ location: StoredLocation) {
        let urls = location.revealed(exists: Self.exists, memoryFolder: memoryFolder)
        guard !urls.isEmpty else {
            // Gone since the pane was drawn: say so rather than show nothing.
            state.locations = storedLocations()
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    /// The folder chosen for memories (M9): where `Memories` is — named
    /// with memory off too, from the path stored when it was chosen
    /// (`MemoryWiring.privacyFolder`).
    private var memoryFolder: URL? { services.coordinator.memory.privacyFolder }

    /// Each of Glint's places on disk, and whether anything is at it yet.
    private func storedLocations() -> [StoredLocationRow] {
        StoredLocation.allCases.map { $0.row(exists: Self.exists, memoryFolder: memoryFolder) }
    }

    /// The file system's answer; nothing is read or opened.
    private static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    func forgetRecentAnswers() {
        services.coordinator.conversations.forgetRecentAnswers()
        state.recentAnswersForgotten = true
    }

    func openAccessibilitySettings() {
        guard let url = Self.accessibilitySettings else { return }
        NSWorkspace.shared.open(url)
    }

    func setUpScreenshots() {
        services.showScreenshotSetup()
    }

    // MARK: - About

    func openRepository() {
        guard let url = HousekeepingState.repository else { return }
        NSWorkspace.shared.open(url)
    }

    /// Welcome, where `CompanionRouting` sends `.showSetupAgain` (D22).
    func showSetupAgain() {
        services.show(CompanionRouting.route(for: .showSetupAgain, record: services.model.onboardingRecord).0)
    }

    /// M7: what About's update rows do is `UpdateController`'s, as the menu
    /// bar's is; with no updater in this build they are drawn unavailable
    /// and do nothing.
    func checkForUpdates() {
        services.model.updateActions?.checkForUpdates()
    }

    func setAutomaticUpdateChecks(_ on: Bool) {
        services.model.updateActions?.setAutomaticChecks(on)
    }

    func dismissAnnouncement(_ id: String) {
        services.model.updateActions?.dismissAnnouncement(id)
    }

    // MARK: - Advanced

    func openInspector() {
        services.showInspector()
    }

    /// D11's switch: stored, applied to the live table, and the reader
    /// reconciled at once — off unsets `AXEnhancedUserInterface` on every
    /// Chromium app Glint prepared; on lets the next selection prepare again.
    func togglePreparation(_ on: Bool) {
        services.preferences.setPrepareApps(on)
        services.access.liveProfiles.setPrepareApps(on)
        let reader = services.access.reader
        Task { await reader.profilesChanged() }
        state.prepareApps = on
        log.notice("browser preparation turned \(on ? "on" : "off", privacy: .public)")
    }
}
