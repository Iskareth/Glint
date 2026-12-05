//  Announcement.swift — one in-app announcement (M7; PLAN §4.10's
//  `notices.json`, THREAT-MODEL T10).
//
//  Named *announcement* in code because *notice* already means two other
//  things: the popover's notice surface (DESIGN §9.4) and About's third-party
//  notices. The file the owner publishes keeps its plan name, `notices.json`.
//
//  An announcement is **plain text and nothing else**: an id, a one-line
//  title, a body, and optionally the range of Glint versions it is for. It
//  has no link, no button, no command, no markup and no field that could
//  reach an engine, an install command or an update URL — those are
//  constants, never data (`UpdateEndpoints`, `SetupGuide`). A URL may appear
//  in the body as inert text, which the user can read and copy and Glint
//  never opens (`Text(verbatim:)`, `AnnouncementsGrepTests` [UI]).

import Foundation

public struct Announcement: Sendable, Equatable, Identifiable {
    /// A short slug, what `Dismiss` remembers.
    public let id: String
    /// One line.
    public let title: String
    /// Plain text; line feeds are its only control.
    public let body: String
    /// The first Glint version it is for, inclusive.
    public let minVersion: AnnouncementVersion?
    /// The last Glint version it is for, inclusive.
    public let maxVersion: AnnouncementVersion?

    /// Made by `AnnouncementFeed.parse` and by tests; `internal` so nothing
    /// else can make one that the parser would have refused.
    init(id: String, title: String, body: String, minVersion: AnnouncementVersion?,
         maxVersion: AnnouncementVersion?)
    {
        self.id = id
        self.title = title
        self.body = body
        self.minVersion = minVersion
        self.maxVersion = maxVersion
    }

    /// Whether it is for a Glint whose `CFBundleShortVersionString` is
    /// `appVersion`. An announcement without bounds is for every version; one
    /// with a bound is for none whose version Glint cannot read.
    public func applies(toAppVersion appVersion: String) -> Bool {
        guard minVersion != nil || maxVersion != nil else { return true }
        guard let version = AnnouncementVersion(appVersion) else { return false }
        if let minVersion, version < minVersion { return false }
        if let maxVersion, version > maxVersion { return false }
        return true
    }
}

/// A signed `notices.json`, read (`AnnouncementFeed.parse`): its sequence
/// and its announcements, in the document's order.
public struct AnnouncementDocument: Sendable, Equatable {
    /// The number the owner raises each time he publishes a document
    /// (docs/RELEASING.md). A Mac that has accepted one never accepts a lower
    /// one again (`AnnouncementsLoader`), so a document he signed in the past
    /// cannot be served again — by anyone who can write the Pages branch — to
    /// bring back an announcement he took down or one the user dismissed.
    public let sequence: Int
    public let announcements: [Announcement]

    /// Made by `AnnouncementFeed.parse` and by tests, like `Announcement`.
    init(sequence: Int, announcements: [Announcement]) {
        self.sequence = sequence
        self.announcements = announcements
    }
}

/// `1`, `1.2` or `1.2.3`: up to three numbers of up to six digits each,
/// compared number by number, a missing one read as 0 (`1` is `1.0.0`).
public struct AnnouncementVersion: Sendable, Comparable, CustomStringConvertible {
    public let components: [Int]

    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1 ... 3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard (1 ... 6).contains(part.count), part.allSatisfy({ ("0" ... "9").contains($0) }),
                  let number = Int(part) else { return nil }
            numbers.append(number)
        }
        components = numbers
    }

    private var padded: [Int] { components + Array(repeating: 0, count: 3 - components.count) }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.padded == rhs.padded }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.padded.lexicographicallyPrecedes(rhs.padded) }

    public var description: String { components.map(String.init).joined(separator: ".") }
}
