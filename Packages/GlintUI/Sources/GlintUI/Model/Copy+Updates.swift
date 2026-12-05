//  Copy+Updates.swift — what the menu bar and Settings › About say about
//  updates and announcements (M7; DESIGN §9.5).
//
//  Sentence case, second person (DESIGN §9.1). A menu item that opens a
//  window ends in an ellipsis (`Check for updates…` opens Sparkle's; the
//  offer opens About), one that acts in place does not (`Dismiss`). An
//  announcement's own words are never here: they are the owner's, shown
//  verbatim and inert (`AnnouncementText`).

import Foundation

public extension Copy {
    enum Updates {
        // MARK: The menu bar

        /// Opens Sparkle's window: the user asked.
        public static let checkForUpdates = "Check for updates…"
        /// A found update, which the menu bar holds until the user opens it
        /// (`UpdateFacts.foundVersion`, already cleaned).
        public static func updateAvailable(_ version: String?) -> String {
            guard let version else { return "Update available…" }
            return "Update available — Glint \(version)…"
        }

        /// The one-time row after onboarding: opens About, where the switch is.
        public static let offerAutomaticChecks = "Check for updates automatically…"
        /// A Debug build, the beta, or a Release build without the owner's
        /// key (`UpdatePolicy` [Core]).
        public static let notSetUp = "Updates aren't set up in this build."
        /// `SPUUpdater.start()` threw: Glint's sentence, never Sparkle's alert.
        public static let couldNotStart = "Glint couldn't start checking for updates."
        /// An announcement's submenu.
        public static let showAnnouncement = "Show…"
        public static let dismissAnnouncement = "Dismiss"

        // MARK: Settings › About

        public static let automaticChecks = "Check for updates automatically"
        /// What the switch does, on and off; nothing installs by itself either way.
        public static let automaticChecksOn = "Once a day Glint asks GitHub whether there's a new version. "
            + "Nothing installs until you agree."
        public static let automaticChecksOff = "Glint checks only when you ask. Nothing installs until you agree."
        /// The Updates row's line once Sparkle found one.
        public static func available(_ version: String?) -> String {
            guard let version else { return "A new version of Glint is available." }
            return "Glint \(version) is available."
        }

        public static let announcementsTitle = "Announcements"
        /// VoiceOver's name for an announcement's `Dismiss`.
        public static func dismissLabel(_ title: String) -> String { "Dismiss \(title)" }
    }
}
