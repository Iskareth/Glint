//  AnnouncementsLoaderTests.swift — fetch, verify, then read; and which
//  announcements are shown (M7; THREAT-MODEL T10).

import CryptoKit
import Foundation
import Testing
@testable import GlintCore

/// Answers each resource from a table, and records what it was asked for.
private final class TableFetcher: AnnouncementsFetching, @unchecked Sendable {
    private let lock = NSLock()
    private let answers: [AnnouncementsResource: Result<Data, AnnouncementsFetchFailure>]
    private var asked: [AnnouncementsResource] = []

    init(_ answers: [AnnouncementsResource: Result<Data, AnnouncementsFetchFailure>]) {
        self.answers = answers
    }

    var requests: [AnnouncementsResource] { lock.withLock { asked } }

    func fetch(_ resource: AnnouncementsResource) async throws(AnnouncementsFetchFailure) -> Data {
        lock.withLock { asked.append(resource) }
        guard let answer = answers[resource] else { throw .status(404) }
        return try answer.get()
    }
}

private let key = Curve25519.Signing.PrivateKey()

private func signatureFile(for data: Data, by signer: Curve25519.Signing.PrivateKey = key) throws -> Data {
    Data((try signer.signature(for: data).base64EncodedString() + "\n").utf8)
}

private let document = Data(#"{"sequence": 2, "announcements": [{"id": "a", "title": "T", "body": "B"}]}"#.utf8)

private func loader(_ fetcher: TableFetcher) -> AnnouncementsLoader {
    AnnouncementsLoader(fetcher: fetcher, publicKey: key.publicKey.rawRepresentation)
}

@Test func aSignedDocumentLoads() async throws {
    let fetcher = TableFetcher([.document: .success(document), .signature: .success(try signatureFile(for: document))])
    let outcome = await loader(fetcher).load(seen: nil)
    guard case let .loaded(loaded) = outcome else {
        Issue.record("refused: \(outcome)")
        return
    }
    #expect(loaded.sequence == 2)
    #expect(loaded.announcements.map(\.id) == ["a"])
    #expect(fetcher.requests == [.document, .signature])
}

@Test func anUnsignedOrMissignedDocumentIsRefused() async throws {
    let other = Curve25519.Signing.PrivateKey()
    for signature in [Data(), Data("x".utf8), try signatureFile(for: document, by: other),
                      try signatureFile(for: document + Data(" ".utf8))]
    {
        let fetcher = TableFetcher([.document: .success(document), .signature: .success(signature)])
        #expect(await loader(fetcher).load(seen: nil) == .refused(.badSignature))
    }
}

/// The parser never sees bytes the signature did not cover: a document it
/// would refuse, signed by someone else, is refused for its signature —
/// and a signed one the parser refuses is refused by the parser.
@Test func onlyASignedDocumentIsRead() async throws {
    let hostile = Data(#"{"sequence": 9, "announcements": [{"id": "a", "title": "T", "body": "B", "link": "https://x"}]}"#
        .utf8)
    let other = Curve25519.Signing.PrivateKey()
    let unsigned = TableFetcher([.document: .success(hostile),
                                 .signature: .success(try signatureFile(for: hostile, by: other))])
    #expect(await loader(unsigned).load(seen: nil) == .refused(.badSignature))
    let signed = TableFetcher([.document: .success(hostile), .signature: .success(try signatureFile(for: hostile))])
    #expect(await loader(signed).load(seen: nil) == .refused(.unreadable(.unknownKey("link"))))
}

@Test func aFailedFetchIsNoAnnouncements() async throws {
    let missing = TableFetcher([:])
    #expect(await loader(missing).load(seen: nil) == .refused(.fetchFailed(.document, .status(404))))
    #expect(missing.requests == [.document], "the signature was asked for with no document")
    let noSignature = TableFetcher([.document: .success(document), .signature: .failure(.status(301))])
    #expect(await loader(noSignature).load(seen: nil) == .refused(.fetchFailed(.signature, .status(301))))
}

// MARK: - Never an older document

/// A document the owner signed in the past, served again, is refused once
/// this Mac has accepted a newer one: the same sequence is today's document
/// fetched again and loads; a lower one does not (THREAT-MODEL T10).
@Test func aSignedDocumentOlderThanOneAcceptedIsRefused() async throws {
    let signed = TableFetcher([.document: .success(document), .signature: .success(try signatureFile(for: document))])
    #expect(await loader(signed).load(seen: 3) == .refused(.older(sequence: 2, seen: 3)))
    #expect(await loader(signed).load(seen: 1_000) == .refused(.older(sequence: 2, seen: 1_000)))
    for loads in [nil, 1, 2] as [Int?] {
        guard case let .loaded(loaded) = await loader(signed).load(seen: loads) else {
            Issue.record("sequence 2 was refused with \(loads.map(String.init) ?? "nothing") seen")
            continue
        }
        #expect(loaded.sequence == 2)
    }
}

/// The sequence is read only from a document whose signature verified:
/// an unsigned one with a high sequence is refused for its signature, and
/// tells the caller no number.
@Test func onlyASignedDocumentsSequenceCounts() async throws {
    let forged = Data(#"{"sequence": 999999999, "announcements": []}"#.utf8)
    let other = Curve25519.Signing.PrivateKey()
    let fetcher = TableFetcher([.document: .success(forged),
                                .signature: .success(try signatureFile(for: forged, by: other))])
    #expect(await loader(fetcher).load(seen: 5) == .refused(.badSignature))
}

// MARK: - The board

private func announcement(_ id: String, min: String? = nil, max: String? = nil) -> Announcement {
    Announcement(id: id, title: "T", body: "B", minVersion: min.flatMap(AnnouncementVersion.init),
                 maxVersion: max.flatMap(AnnouncementVersion.init))
}

@Test func theBoardShowsWhatIsForThisVersionAndNotDismissed() {
    let all = [announcement("a"), announcement("b", min: "1.1"), announcement("c", max: "0.9"), announcement("d")]
    #expect(AnnouncementBoard.visible(all, appVersion: "1.0.0", dismissed: []).map(\.id) == ["a", "d"])
    #expect(AnnouncementBoard.visible(all, appVersion: "1.1", dismissed: ["a"]).map(\.id) == ["b", "d"])
    #expect(AnnouncementBoard.visible(all, appVersion: "1.0", dismissed: ["a", "d"]).isEmpty)
}

@Test func dismissalsAreKeptOnlyForWhatIsStillListed() {
    #expect(AnnouncementBoard.dismissedKept(["a", "gone"], after: [announcement("a"), announcement("b")]) == ["a"])
    #expect(AnnouncementBoard.dismissedKept(["a"], after: []).isEmpty)
}
