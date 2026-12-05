//  UpdatesState.swift — what the menu bar and Settings › About show about
//  updates and announcements, and the rules they are drawn by (M7).
//
//  Data and rules only: `UpdateController` [App] runs Sparkle and the
//  announcements fetch and writes what it learns here; `GlintApp`'s menu and
//  `AboutPane` draw it and report what the user did through
//  `UpdatesActions`. Nothing here talks to Sparkle or the network.
//
//  **Neither row wears the dot** (DESIGN §1, §9.5). The menu bar's dot is
//  `MenuBarAttention`'s and shows whenever one of its reasons holds — a look
//  the owner signed off. A found update and an announcement are rows of
//  `MenuBarMenu`, not attention reasons, so they add nothing to the icon;
//  whether they should is OWNER-CHECKS 305.

import Foundation
import GlintCore
import Observation

/// Whether this build runs the updater.
public enum UpdateAvailability: Equatable, Sendable {
    /// `UpdatePolicy` [Core] refused: a Debug build, no key, another feed.
    case notSetUp
    /// The policy allowed it, and `SPUUpdater.start()` threw.
    case couldNotStart
    case ready
}

/// What the user did; `UpdateController` [App] does it.
@MainActor
public protocol UpdatesActions: AnyObject {
    /// `Check for updates…`, or a found update's row: Sparkle's window, at
    /// the user's request.
    func checkForUpdates()
    /// About's switch. The answer is Sparkle's to keep
    /// (`automaticallyChecksForUpdates`).
    func setAutomaticChecks(_ on: Bool)
    /// `Dismiss`: its id is remembered (`GlintPreferenceKey.announcementsDismissed`).
    func dismissAnnouncement(_ id: String)
    /// The one-time `Check for updates automatically…` row was opened: it
    /// does not come back (`GlintPreferenceKey.updatesOfferTaken`).
    func takeOffer()
}

/// An update Sparkle found and the user has not opened yet.
public struct FoundUpdate: Equatable, Sendable {
    /// Its display version, if it reads as one (`cleanVersion`).
    public let version: String?

    /// `raw` is the appcast item's `displayVersionString`.
    public init(rawVersion: String?) {
        version = rawVersion.flatMap(Self.cleanVersion)
    }

    /// The longest version a menu item shows.
    public static let maxVersionLength = 20

    /// A version as the menu may show it: ASCII letters, digits, `.`, `-`,
    /// `+`, spaces and parentheses, at most `maxVersionLength`. The appcast is
    /// signed (`SURequireSignedFeed`), but a row that cannot wrap shows a
    /// version, not whatever text a field held.
    public static func cleanVersion(_ raw: String) -> String? {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-+ ()")
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.count <= maxVersionLength, trimmed.allSatisfy(allowed.contains) else {
            return nil
        }
        return trimmed
    }
}

/// What the menu bar's update rows are decided from.
public struct UpdateFacts: Equatable, Sendable {
    public var availability: UpdateAvailability
    /// Sparkle's `canCheckForUpdates`.
    public var canCheck: Bool
    /// Sparkle's `automaticallyChecksForUpdates`.
    public var automaticChecks: Bool
    public var found: FoundUpdate?
    /// The one-time row was opened, or About's switch used.
    public var offerTaken: Bool
    /// The first announcement the board shows (`AnnouncementBoard` [Core]).
    public var announcement: Announcement?

    public init(availability: UpdateAvailability, canCheck: Bool = false, automaticChecks: Bool = false,
                found: FoundUpdate? = nil, offerTaken: Bool = false, announcement: Announcement? = nil)
    {
        self.availability = availability
        self.canCheck = canCheck
        self.automaticChecks = automaticChecks
        self.found = found
        self.offerTaken = offerTaken
        self.announcement = announcement
    }

    /// No updater: a Debug build, the beta.
    public static let notSetUp = UpdateFacts(availability: .notSetUp)
}

/// When the menu bar offers automatic checks (DESIGN §9.5): once onboarding
/// is completed, while the updater runs, until the user has answered — and
/// never once checks are on. It opens About, where the switch is; nothing
/// turns checks on but that switch.
public enum UpdateOffer {
    public static func shows(_ facts: UpdateFacts, onboardingCompleted: Bool) -> Bool {
        onboardingCompleted && facts.availability == .ready && !facts.automaticChecks && !facts.offerTaken
    }
}

/// A title an `NSMenuItem` can show: it never wraps, so a long one is cut
/// at a word before `limit` characters and ends in an ellipsis.
public enum MenuTitle {
    public static let limit = 48

    public static func capped(_ text: String, limit: Int = MenuTitle.limit) -> String {
        guard text.count > limit else { return text }
        let head = String(text.prefix(limit - 1))
        let cut = head.lastIndex(of: " ").map { String(head[..<$0]) } ?? head
        return cut.trimmingCharacters(in: .whitespaces) + "…"
    }
}

@MainActor
@Observable
public final class UpdatesState {
    public var availability: UpdateAvailability = .notSetUp
    public var canCheck = false
    public var automaticChecks = false
    public var found: FoundUpdate?
    public var offerTaken = false
    /// The announcements the board shows, in the document's order.
    public var announcements: [Announcement] = []

    public init() {}

    public var facts: UpdateFacts {
        UpdateFacts(availability: availability, canCheck: canCheck, automaticChecks: automaticChecks,
                    found: found, offerTaken: offerTaken, announcement: announcements.first)
    }

    /// About's `Updates` line.
    public var aboutDetail: String {
        switch availability {
        case .notSetUp: Copy.Updates.notSetUp
        case .couldNotStart: Copy.Updates.couldNotStart
        case .ready:
            if let found { Copy.Updates.available(found.version) } else if automaticChecks {
                Copy.Updates.automaticChecksOn
            } else {
                Copy.Updates.automaticChecksOff
            }
        }
    }

    /// Whether About's `Check for updates…` can be pressed.
    public var mayCheck: Bool { availability == .ready && canCheck }

    /// Whether About draws the automatic-checks switch: only while the
    /// updater runs — a build without one has nothing to turn on.
    public var offersSwitch: Bool { availability == .ready }
}
