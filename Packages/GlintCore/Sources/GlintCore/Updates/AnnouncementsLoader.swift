//  AnnouncementsLoader.swift — fetch, verify, then read (M7; THREAT-MODEL
//  T10).
//
//  The order is the guarantee: both files are fetched, the signature is
//  checked over the document's bytes exactly as they arrived, and only a
//  document the owner signed is ever handed to the parser
//  (`AnnouncementFeed`). Then its `sequence` is compared with the highest
//  this Mac has accepted: a lower one is a document the owner signed in the
//  past, served again — by anyone who can write the Pages branch — and is
//  refused, so it can neither bring back what he took down nor undo the
//  user's `Dismiss`. A missing file, a status other than 200, a redirect, a
//  file over its cap, a signature that does not verify, a document the parser
//  refuses or an older document all end the same way: no new announcements,
//  and a reason for the log.

import Foundation

public struct AnnouncementsLoader: Sendable {
    public enum Outcome: Equatable, Sendable {
        case loaded(AnnouncementDocument)
        case refused(Refusal)
    }

    public enum Refusal: Equatable, Sendable {
        case fetchFailed(AnnouncementsResource, AnnouncementsFetchFailure)
        case badSignature
        case unreadable(AnnouncementFeed.Refusal)
        /// Signed, but older than one this Mac has accepted.
        case older(sequence: Int, seen: Int)
    }

    private let fetcher: any AnnouncementsFetching
    private let publicKey: Data

    /// `publicKey` is the update key, `UpdatePolicy`'s `.start` value.
    public init(fetcher: any AnnouncementsFetching, publicKey: Data) {
        self.fetcher = fetcher
        self.publicKey = publicKey
    }

    /// `seen` is the highest `sequence` this Mac has accepted
    /// (`PreferenceStore.announcementsSequence`), nil before the first: a
    /// document below it is refused, one at it or above is loaded.
    public func load(seen: Int?) async -> Outcome {
        let document: Data
        let signature: Data
        do {
            document = try await fetcher.fetch(.document)
        } catch {
            return .refused(.fetchFailed(.document, error))
        }
        do {
            signature = try await fetcher.fetch(.signature)
        } catch {
            return .refused(.fetchFailed(.signature, error))
        }
        guard AnnouncementSignature.isValid(document: document, signatureFile: signature, publicKey: publicKey) else {
            return .refused(.badSignature)
        }
        let parsed: AnnouncementDocument
        do {
            parsed = try AnnouncementFeed.parse(document)
        } catch {
            return .refused(.unreadable(error))
        }
        if let seen, parsed.sequence < seen {
            return .refused(.older(sequence: parsed.sequence, seen: seen))
        }
        return .loaded(parsed)
    }
}

/// Which announcements are shown, and what `Dismiss` keeps (M7).
public enum AnnouncementBoard {
    /// At most this many dismissed ids are read or written
    /// (`PreferenceStore.dismissedAnnouncements`): a hand-edited list cannot
    /// grow without bound, and a document lists at most
    /// `AnnouncementFeed.maxAnnouncements`.
    public static let maxDismissed = 64

    /// The announcements for this Glint the user has not dismissed, in the
    /// document's order. The menu bar shows the first; About lists them all.
    public static func visible(_ announcements: [Announcement], appVersion: String,
                               dismissed: Set<String>) -> [Announcement]
    {
        announcements.filter { $0.applies(toAppVersion: appVersion) && !dismissed.contains($0.id) }
    }

    /// The dismissed ids worth keeping once a signed document has loaded:
    /// those it still lists. An announcement the owner took down needs no
    /// memory; one he leaves up stays dismissed.
    public static func dismissedKept(_ dismissed: Set<String>, after announcements: [Announcement]) -> Set<String> {
        dismissed.intersection(announcements.map(\.id))
    }
}
