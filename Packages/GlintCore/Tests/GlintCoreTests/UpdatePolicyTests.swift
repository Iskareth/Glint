//  UpdatePolicyTests.swift — the updater starts only when it can verify (M7).

import Foundation
import Testing
@testable import GlintCore

/// 32 bytes, base64: what `generate_keys` prints for `SUPublicEDKey`.
private let validKey = Data((0 ..< 32).map { UInt8($0) }).base64EncodedString()

@Test func theEndpointsAreTheProjectsPages() {
    #expect(UpdateEndpoints.appcastString == "https://iskareth.github.io/glint/appcast.xml")
    #expect(UpdateEndpoints.announcementsString == "https://iskareth.github.io/glint/notices.json")
    #expect(UpdateEndpoints.announcementsSignatureString == "https://iskareth.github.io/glint/notices.json.sig")
    #expect(UpdateEndpoints.appcast?.absoluteString == UpdateEndpoints.appcastString)
    #expect(UpdateEndpoints.announcements?.absoluteString == UpdateEndpoints.announcementsString)
    #expect(UpdateEndpoints.announcementsSignature?.absoluteString == UpdateEndpoints.announcementsSignatureString)
    // HTTPS, on GitHub's own host — Pages has no custom domain.
    for url in [UpdateEndpoints.appcast, UpdateEndpoints.announcements, UpdateEndpoints.announcementsSignature] {
        #expect(url?.scheme == "https")
        #expect(url?.host == "iskareth.github.io")
    }
}

/// Exact equality, never a prefix, a host or a case-folded match.
@Test func theAppcastIsComparedExactly() {
    #expect(UpdateEndpoints.isAppcast("https://iskareth.github.io/glint/appcast.xml"))
    for near in ["https://iskareth.github.io/glint/appcast.xml.evil", "https://iskareth.github.io/glint/appcast.xml?x=1",
                 "https://iskareth.github.io/glint/appcast.xm", "http://iskareth.github.io/glint/appcast.xml",
                 "https://ISKARETH.github.io/glint/appcast.xml", "https://iskareth.github.io/glint/../glint/appcast.xml",
                 " https://iskareth.github.io/glint/appcast.xml", "https://iskareth.github.io/glint/appcast.xml ",
                 "https://evil.example/https://iskareth.github.io/glint/appcast.xml", ""]
    {
        #expect(!UpdateEndpoints.isAppcast(near), "accepted \(near)")
    }
    #expect(!UpdateEndpoints.isAppcast(nil))
}

@Test func aReleaseBuildWithTheKeyAndTheFeedStarts() throws {
    let verdict = UpdatePolicy.decide(isDebugBuild: false, publicEDKey: validKey, feedURL: UpdateEndpoints.appcastString)
    guard case let .start(key) = verdict else {
        Issue.record("refused: \(verdict)")
        return
    }
    #expect(key == Data((0 ..< 32).map { UInt8($0) }))
}

/// A Debug build never starts it, whatever it carries.
@Test func aDebugBuildNeverStarts() {
    #expect(UpdatePolicy.decide(isDebugBuild: true, publicEDKey: validKey, feedURL: UpdateEndpoints.appcastString)
        == .refuse(.debugBuild))
}

/// The beta, and every Release build until the owner pastes his key: the
/// build setting is empty, or — undefined outside Release — expands to
/// nothing.
@Test func noKeyNeverStarts() {
    for key in [nil, ""] as [String?] {
        #expect(UpdatePolicy.decide(isDebugBuild: false, publicEDKey: key, feedURL: UpdateEndpoints.appcastString)
            == .refuse(.noPublicKey))
    }
}

/// Exactly 32 bytes of base64, nothing cleaned.
@Test func aKeyThatIsNotThirtyTwoBytesNeverStarts() {
    let wrong = [
        "$(GLINT_SPARKLE_PUBLIC_KEY)",
        Data(count: 31).base64EncodedString(),
        Data(count: 33).base64EncodedString(),
        Data(count: 64).base64EncodedString(),
        String(validKey.dropLast()), // the padding gone
        " " + validKey,
        validKey + "\n",
        validKey.replacingOccurrences(of: "A", with: "*"),
        "not base64 at all",
    ]
    for key in wrong {
        #expect(UpdatePolicy.decide(isDebugBuild: false, publicEDKey: key, feedURL: UpdateEndpoints.appcastString)
            == .refuse(.publicKeyInvalid), "accepted \(key)")
    }
    #expect(UpdatePolicy.publicKey(fromBase64: validKey)?.count == 32)
}

@Test func anotherFeedNeverStarts() {
    for feed in [nil, "", "https://iskareth.github.io/glint/appcast.xml.evil", "https://example.com/appcast.xml",
                 "$(SUFeedURL)"] as [String?]
    {
        #expect(UpdatePolicy.decide(isDebugBuild: false, publicEDKey: validKey, feedURL: feed)
            == .refuse(.feedNotTheConstant), "accepted \(feed ?? "nil")")
    }
}
