//  MenuBarMenu.swift — the menu-bar item's rows after M6a (D21; PLAN §3.7),
//  with M7's update and announcement rows.
//
//  PLAN §3.7's menu — Open Glint · Pause spark · Engine ▸ · Check for updates
//  · Quit — plus two things that earned a place: the headline when something
//  needs the user, and `Forget recent answers` (M5's recall, drawn by its own
//  view, once). Everything M3–M5 parked here until Settings existed — the
//  usage rows, `Run engine self-test`, `Actions ▸`, `Voices…`, `Inspector…` —
//  now lives in Settings, and is gone from the menu.
//
//  **M7.** `Check for updates…` opens Sparkle's window — the user asked; a
//  found update replaces it as `Update available — Glint 1.0.1…`, which opens
//  the same window; a build that runs no updater says so in its place. Once
//  after onboarding, until answered, `Check for updates automatically…`
//  offers the opt-in (`UpdateOffer`). An announcement is a row of its own
//  under the headline, its title capped (`MenuTitle`), with `Show…` and
//  `Dismiss`. **None of them is a `MenuBarAttention` reason**: the dot is
//  unchanged by an update or an announcement (OWNER-CHECKS 305).
//
//  `GlintApp` [App] draws these rows in this order and decides nothing.

public enum MenuBarMenu {
    public enum Row: Equatable, Sendable {
        /// Something needs the user: a disabled sentence and its action.
        case headline(MenuBarAttention.Headline)
        /// An announcement: its title, and `Show…` / `Dismiss` under it.
        case announcement(id: String, title: String)
        /// `Open Glint`, or `Finish setting up…` until onboarding is completed.
        case openGlint(title: String)
        case pauseSpark
        /// `Engine ▸`: the engines with ✓, `Model ▸`, `Sign in…`.
        case engine
        /// Drawn by `ConversationsMenuItems` [App], and nowhere else.
        case forgetRecentAnswers
        /// `Check for updates automatically…`, once: opens Settings › About.
        case offerAutomaticChecks
        /// `Check for updates…`, unavailable while Sparkle cannot check.
        case checkForUpdates(enabled: Bool)
        /// `Update available — Glint {version}…`: the found update's window.
        case updateAvailable(title: String)
        /// No updater in this build, or one that would not start: a disabled
        /// sentence in `Check for updates…`'s place.
        case updatesUnavailable(String)
        /// Simulated mode only: `Answers are replayed recordings`.
        case simulatedNote
        /// Simulated mode only: the `Next answer ▸` scenarios.
        case nextAnswer
        /// Simulated mode in a Debug build only: `Settings light ▸`, the
        /// settings light's three candidates (DESIGN decision 354).
        case settingsLight
        case quit
    }

    /// `prototype` is whether this is a Debug build: `Settings light ▸` is a
    /// prototype's switch, and a Release build has only the default light.
    public static func rows(facts: MenuBarAttention.Facts, simulated: Bool, updates: UpdateFacts,
                            prototype: Bool = false) -> [Row]
    {
        var rows: [Row] = []
        if let headline = MenuBarAttention.headline(facts) { rows.append(.headline(headline)) }
        if let announcement = updates.announcement {
            rows.append(.announcement(id: announcement.id, title: MenuTitle.capped(announcement.title)))
        }
        rows.append(.openGlint(title: facts.onboardingCompleted
                ? Copy.Companion.openGlint : Copy.Companion.finishSettingUp))
        rows += [.pauseSpark, .engine, .forgetRecentAnswers]
        if UpdateOffer.shows(updates, onboardingCompleted: facts.onboardingCompleted) {
            rows.append(.offerAutomaticChecks)
        }
        rows.append(updateRow(updates))
        if simulated { rows += [.simulatedNote, .nextAnswer] }
        if simulated, prototype { rows.append(.settingsLight) }
        rows.append(.quit)
        return rows
    }

    /// The one row about updates themselves.
    private static func updateRow(_ updates: UpdateFacts) -> Row {
        switch updates.availability {
        case .notSetUp: return .updatesUnavailable(Copy.Updates.notSetUp)
        case .couldNotStart: return .updatesUnavailable(Copy.Updates.couldNotStart)
        case .ready:
            if let found = updates.found { return .updateAvailable(title: Copy.Updates.updateAvailable(found.version)) }
            return .checkForUpdates(enabled: updates.canCheck)
        }
    }
}
