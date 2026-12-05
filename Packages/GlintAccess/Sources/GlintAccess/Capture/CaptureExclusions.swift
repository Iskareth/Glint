//  CaptureExclusions.swift — who is left out of a screenshot (PLAN §3.11 c4,
//  c6; DESIGN decision L14 of the M5 plan).
//
//  A password manager overlapping the drawn rectangle is simply absent from
//  the image, and Glint's own windows always are — what the content filter
//  does natively, and the only protection there is: apps cannot shield
//  themselves. The list is the reader's own, the union of `GuardRail`'s four
//  groups (password managers, terminals, the system's prompts, Glint), plus
//  whatever the profile table excludes. It can only grow.
//
//  **Case-folded, always.** Real bundle ids are mixed case —
//  `com.apple.Passwords`, `com.apple.Terminal`, `com.apple.SecurityAgent` —
//  and `GuardRail`'s ids are lowercase, so a case-sensitive lookup would let
//  exactly the apps this list exists for into the image.

import Foundation

public struct CaptureExclusions: Sendable {
    /// The reader's own list (`GuardRail.alwaysExcluded`), lowercase.
    public static let builtIn: Set<String> = GuardRail.alwaysExcluded

    /// Ids added to the built-in list, lowercased when they are added — the
    /// gated pixel test adds the TestBed's.
    public let extra: Set<String>

    /// The profile table, when given: an app it excludes (Settings › Apps can
    /// only add exclusions, THREAT-MODEL T14) is left out of the image too.
    private let profiles: AppProfiles?

    public init(extra: Set<String> = [], profiles: AppProfiles? = nil) {
        self.extra = Set(extra.map { $0.lowercased() })
        self.profiles = profiles
    }

    /// The same list with `ids` added. There is no way to remove one.
    public func adding(_ ids: Set<String>) -> CaptureExclusions {
        CaptureExclusions(extra: extra.union(ids.map { $0.lowercased() }), profiles: profiles)
    }

    /// Whether an app with this bundle id is left out. An app with no bundle
    /// id is matched by nothing — Glint's own process is left out by pid.
    public func excludes(bundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        let key = bundleID.lowercased()
        if Self.builtIn.contains(key) || extra.contains(key) { return true }
        return profiles?.profile(forBundleID: key).excluded == true
    }

    /// The pids to leave out of a capture, from the running apps the system
    /// lists: every excluded app's, and **always** `ownPID`, whether or not
    /// the list names Glint — its windows are never in an image (PLAN §3.11
    /// c4). The system adapter maps its applications through this and does
    /// nothing else.
    public func excludedPIDs(from apps: [(bundleID: String?, pid: pid_t)], ownPID: pid_t) -> Set<pid_t> {
        var pids: Set<pid_t> = [ownPID]
        for app in apps where excludes(bundleID: app.bundleID) {
            pids.insert(app.pid)
        }
        return pids
    }
}
