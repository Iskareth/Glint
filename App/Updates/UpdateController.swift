//  UpdateController.swift — Sparkle's updater and the signed announcements,
//  run the way Glint runs everything: asked for, never appearing unasked
//  (M7; PLAN §4.10, §4.11; THREAT-MODEL A7, T10; DESIGN §3).
//
//  **Whether it runs at all** is `UpdatePolicy` [Core]: never in a Debug
//  build (`#if DEBUG`, read here, because the packages are compiled Debug in
//  every `swift test`), and only with `SUPublicEDKey` 32 bytes of base64 and
//  `SUFeedURL` the constant. Otherwise there is no updater, and the menu and
//  About say `Updates aren't set up in this build.`
//
//  **How it starts.** This file makes the `SPUUpdater` itself and calls
//  `try start()` — never `SPUStandardUpdaterController`, whose start shows
//  Sparkle's own modal alert when it fails — and a throw is Glint's sentence
//  in the menu and About. Before it starts: any feed URL an old
//  `setFeedURL` left in the defaults is cleared, the system profile is off,
//  and the requests carry a fixed `Accept-Language` instead of the user's
//  languages. The delegate names the feed (`feedURLString(for:)`, the
//  constant), never adds a query parameter (no `feedParametersForUpdater`)
//  and never lets Sparkle fetch a release-notes link: the notes are embedded
//  in the signed appcast.
//
//  **Nothing appears unasked** (DESIGN §3). Sparkle's standard driver
//  activates a background app for its permission prompt and for a scheduled
//  update near launch (`SPUStandardUserDriver.m`). So: Sparkle never asks for
//  permission (`SUEnableAutomaticChecks` is set, and the delegate says no);
//  automatic checks are off until the user turns them on in About; and a
//  scheduled check that finds an update shows nothing — it becomes the menu
//  bar's `Update available — Glint {version}…` row (gentle reminders), whose
//  item calls `checkForUpdates()`, so Sparkle's window opens only at the
//  user's request. When a session ends, a turn later, Glint gives focus back
//  if it is active with no window of its own left (`WindowCloseRule`), and
//  the Dock icon follows the windows left (`DockIcon`, DESIGN decision 351).
//  Never an activation policy of its own, a Dock badge or a user
//  notification.
//
//  **Announcements** ride Sparkle's checks: after Sparkle loads the appcast
//  — the daily check the user turned on, or one they asked for — the signed
//  `notices.json` is fetched once (`AnnouncementsLoader` [Core]). Glint has
//  no timer of its own for either.

import AppKit
import GlintCore
import GlintUI
import os
import Sparkle

@MainActor
final class UpdateController: NSObject, UpdatesActions {
    private let log = Logger(subsystem: "com.iskareth.glint", category: "updates")
    private let state: UpdatesState
    private let preferences: PreferenceStore
    /// `CFBundleShortVersionString`: which announcements are for this Glint,
    /// and the announcements request's `User-Agent`.
    private let appVersion: String

    private var updater: SPUUpdater?
    /// Kept for the updater's lifetime; Sparkle holds it weakly.
    private var userDriver: SPUStandardUserDriver?
    private var announcementsLoader: AnnouncementsLoader?
    private var announcementsLoad: Task<Void, Never>?
    /// The last signed document this run read, before the board's filter.
    private var announcementsLoaded: [Announcement] = []
    private var canCheckObservation: NSKeyValueObservation?

    init(state: UpdatesState, preferences: PreferenceStore) {
        self.state = state
        self.preferences = preferences
        appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        super.init()
    }

    /// `#if DEBUG`'s answer for this build: `UpdatePolicy` refuses a Debug
    /// build whatever it carries.
    static var isDebugBuild: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }

    /// At launch, once: the policy's verdict, then the updater or the reason
    /// there is none.
    func launch() {
        state.offerTaken = preferences.updatesOfferTaken
        let verdict = UpdatePolicy.decide(
            isDebugBuild: Self.isDebugBuild,
            publicEDKey: Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
            feedURL: Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
        )
        guard case let .start(publicKey) = verdict else {
            state.availability = .notSetUp
            log.notice("no updater in this build: \(String(describing: verdict), privacy: .public)")
            return
        }
        startUpdater(publicKey: publicKey)
    }

    private func startUpdater(publicKey: Data) {
        let driver = SPUStandardUserDriver(hostBundle: Bundle.main, delegate: self)
        let updater = SPUUpdater(hostBundle: Bundle.main, applicationBundle: Bundle.main, userDriver: driver,
                                 delegate: self)
        // Before it starts: a feed URL an old `setFeedURL` stored would win
        // over the Info.plist's; the profile stays off whatever the defaults
        // say; the requests say `en`, not the user's languages; and no cookie
        // is kept. Sparkle's requests go through Foundation's default
        // session, whose shared cookie storage stores what a server sets
        // and sends it back — an identifier that would follow one update
        // check to the next. Measured (ARCHITECTURE §9): the default policy
        // stored a local server's cookie, `.never` stored none. Glint has no
        // other use for cookies; the policy persists in its HTTP store.
        updater.clearFeedURLFromUserDefaults()
        updater.sendsSystemProfile = false
        updater.httpHeaders = ["Accept-Language": "en"]
        HTTPCookieStorage.shared.cookieAcceptPolicy = .never
        do {
            try updater.start()
        } catch {
            state.availability = .couldNotStart
            log.error("the updater did not start: \(error.localizedDescription, privacy: .public)")
            return
        }
        self.updater = updater
        userDriver = driver
        announcementsLoader = AnnouncementsLoader(fetcher: URLSessionAnnouncementsFetcher(appVersion: appVersion),
                                                  publicKey: publicKey)
        state.availability = .ready
        state.automaticChecks = updater.automaticallyChecksForUpdates
        state.canCheck = updater.canCheckForUpdates
        // Sparkle's own property, for the menu and About: it is false while
        // a session it cannot interrupt is under way.
        canCheckObservation = updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refreshCanCheck() }
        }
        log.notice("""
        updater started: automatic checks \(updater.automaticallyChecksForUpdates ? "on" : "off", privacy: .public)
        """)
    }

    private func refreshCanCheck() {
        state.canCheck = updater?.canCheckForUpdates ?? false
    }

    // MARK: - UpdatesActions

    /// The user asked: Sparkle's window, or the found update brought back in
    /// focus.
    func checkForUpdates() {
        guard let updater, updater.canCheckForUpdates else { return }
        updater.checkForUpdates()
    }

    /// About's switch. Sparkle keeps the answer (`SUEnableAutomaticChecks`
    /// in the defaults); the one-time menu row is answered with it.
    func setAutomaticChecks(_ on: Bool) {
        guard let updater else { return }
        updater.automaticallyChecksForUpdates = on
        state.automaticChecks = updater.automaticallyChecksForUpdates
        takeOffer()
        log.notice("automatic update checks turned \(on ? "on" : "off", privacy: .public)")
    }

    /// The one-time row, opened — or answered in About.
    func takeOffer() {
        guard !state.offerTaken else { return }
        preferences.setUpdatesOfferTaken()
        state.offerTaken = true
    }

    func dismissAnnouncement(_ id: String) {
        var dismissed = preferences.dismissedAnnouncements
        dismissed.insert(id)
        preferences.setDismissedAnnouncements(dismissed)
        showAnnouncements()
    }

    // MARK: - Announcements

    /// Once per appcast Sparkle loaded, and never two at a time. The loader
    /// is told the highest sequence this Mac has accepted, so a document the
    /// owner signed earlier, served again, is refused.
    private func loadAnnouncements() {
        guard announcementsLoad == nil, let loader = announcementsLoader else { return }
        let seen = preferences.announcementsSequence
        announcementsLoad = Task { [weak self] in
            let outcome = await loader.load(seen: seen)
            self?.announcementsDidLoad(outcome)
        }
    }

    private func announcementsDidLoad(_ outcome: AnnouncementsLoader.Outcome) {
        announcementsLoad = nil
        switch outcome {
        case let .loaded(document):
            announcementsLoaded = document.announcements
            // Its sequence remembered, so nothing older loads again, and only
            // what it still lists stays dismissed.
            preferences.acceptAnnouncements(document)
            log.notice("""
            announcements loaded: \(document.announcements.count, privacy: .public), \
            sequence \(document.sequence, privacy: .public)
            """)
        case let .refused(refusal):
            // The last signed document this run read stays shown.
            log.notice("no announcements: \(String(describing: refusal), privacy: .private)")
        }
        showAnnouncements()
    }

    private func showAnnouncements() {
        state.announcements = AnnouncementBoard.visible(announcementsLoaded, appVersion: appVersion,
                                                        dismissed: preferences.dismissedAnnouncements)
    }

    // MARK: - After a session

    /// Sparkle's window has gone: a turn later, when it has closed, Glint
    /// gives focus back if it is active with no window of its own left —
    /// the rule its own windows use (DESIGN §3). Only while active: an
    /// inactive Glint has nothing to give back, and hiding would take the
    /// spark or a popover with it.
    private func sessionDidEnd() {
        state.found = nil
        refreshCanCheck()
        DispatchQueue.main.async {
            if NSApp.isActive, WindowCloseRule.hidesApp(closing: nil, among: NSApp.windows) { NSApp.hide(nil) }
            // Sparkle's window kept the Dock icon if a window of Glint's own
            // closed under it: it follows the windows left (decision 351).
            DockIcon.windowDidClose()
        }
    }
}

// MARK: - SPUUpdaterDelegate

extension UpdateController: SPUUpdaterDelegate {
    /// The constant, whatever the defaults hold.
    func feedURLString(for _: SPUUpdater) -> String? {
        UpdateEndpoints.appcastString
    }

    /// Never Sparkle's prompt: it activates Glint unasked. The user turns
    /// checks on in About (`SUEnableAutomaticChecks` is set as well, so
    /// Sparkle does not ask this either).
    func updaterShouldPromptForPermissionToCheck(forUpdates _: SPUUpdater) -> Bool {
        false
    }

    /// The appcast loaded — on the daily check or one the user asked for:
    /// the announcements ride it.
    func updater(_: SPUUpdater, didFinishLoading _: SUAppcast) {
        loadAnnouncements()
    }

    func updater(_: SPUUpdater, didFinishUpdateCycleFor _: SPUUpdateCheck, error: (any Error)?) {
        refreshCanCheck()
        if let error {
            log.notice("update cycle ended: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Never a release-notes link: Sparkle would fetch one as soon as it
    /// finds an update, on a scheduled check too, before the user agreed to
    /// anything. Glint's notes are embedded in the signed appcast
    /// (`--embed-release-notes`, docs/RELEASING.md), so the appcast and, once
    /// the user agrees, the DMG are Sparkle's only requests.
    func updater(_: SPUUpdater, shouldDownloadReleaseNotesForUpdate _: SUAppcastItem) -> Bool {
        false
    }
}

// MARK: - SPUStandardUserDriverDelegate

extension UpdateController: @preconcurrency SPUStandardUserDriverDelegate {
    /// Gentle reminders: a scheduled update is Glint's to show, as a row.
    var supportsGentleScheduledUpdateReminders: Bool {
        true
    }

    /// Never: Sparkle would show the alert by itself — activating Glint near
    /// launch. The menu bar's row shows it instead.
    func standardUserDriverShouldHandleShowingScheduledUpdate(_: SUAppcastItem,
                                                              andInImmediateFocus _: Bool) -> Bool
    {
        false
    }

    /// A scheduled update Glint shows: the row, with its version.
    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state _: SPUUserUpdateState)
    {
        guard !handleShowingUpdate else { return }
        state.found = FoundUpdate(rawVersion: update.displayVersionString)
        log.notice("an update is available: \(update.displayVersionString, privacy: .public)")
    }

    /// No `Version History` button: it opens a link from the appcast in the
    /// browser, and Glint has no page to show there.
    func standardUserDriverShouldShowVersionHistory(for _: SUAppcastItem) -> Bool {
        false
    }

    func standardUserDriverWillFinishUpdateSession() {
        sessionDidEnd()
    }
}
