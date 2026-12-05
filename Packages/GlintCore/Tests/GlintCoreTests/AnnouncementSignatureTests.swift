//  AnnouncementSignatureTests.swift — `notices.json.sig`, checked with the
//  update key (M7; THREAT-MODEL T10).
//
//  The owner signs `notices.json` with Sparkle's `sign_update -p`, which
//  prints the 64-byte Ed25519 signature in base64 and a newline
//  (`sign_update/main.swift` at 2.10.0: `print(sig)` under `-p`, the data
//  signed whole for a file that is not an appcast or release notes). These
//  tests sign with a key CryptoKit makes; that Sparkle's signature verifies
//  here is an owner check (OWNER-CHECKS 304).

import CryptoKit
import Foundation
import Testing
@testable import GlintCore

private let document = Data(#"{"announcements": [{"id": "a", "title": "T", "body": "B"}]}"#.utf8)

/// A key pair and what `sign_update -p` would print for `data`.
private func signed(_ data: Data) throws -> (publicKey: Data, signatureFile: Data) {
    let key = Curve25519.Signing.PrivateKey()
    let signature = try key.signature(for: data)
    return (key.publicKey.rawRepresentation, Data((signature.base64EncodedString() + "\n").utf8))
}

@Test func aSignatureTheKeyMadeVerifies() throws {
    let (publicKey, file) = try signed(document)
    #expect(publicKey.count == 32)
    #expect(AnnouncementSignature.isValid(document: document, signatureFile: file, publicKey: publicKey))
}

/// With or without `sign_update`'s newline; nothing else around it.
@Test func theSignatureFileIsBase64AndALineBreakAtMost() throws {
    let (publicKey, file) = try signed(document)
    let bare = Data(try #require(String(data: file, encoding: .utf8)).dropLast().utf8)
    #expect(AnnouncementSignature.isValid(document: document, signatureFile: bare, publicKey: publicKey))
    let text = try #require(String(data: bare, encoding: .utf8))
    for wrapped in [" " + text, text + "\n\n", text + " x", "sparkle:edSignature=\"\(text)\"", text + "\r\n"] {
        #expect(!AnnouncementSignature.isValid(document: document, signatureFile: Data(wrapped.utf8),
                                               publicKey: publicKey), "accepted \(wrapped)")
    }
}

@Test func aChangedDocumentFails() throws {
    let (publicKey, file) = try signed(document)
    var changed = document
    changed[changed.count - 3] ^= 0x01
    #expect(!AnnouncementSignature.isValid(document: changed, signatureFile: file, publicKey: publicKey))
    #expect(!AnnouncementSignature.isValid(document: document + Data(" ".utf8), signatureFile: file,
                                           publicKey: publicKey))
}

@Test func anotherKeyFails() throws {
    let (_, file) = try signed(document)
    let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
    #expect(!AnnouncementSignature.isValid(document: document, signatureFile: file, publicKey: other))
}

@Test func aMalformedSignatureOrKeyFails() throws {
    let (publicKey, file) = try signed(document)
    let text = try #require(String(data: file, encoding: .utf8))
    let signature = try #require(Data(base64Encoded: text.trimmingCharacters(in: .newlines)))
    #expect(signature.count == 64)
    for bad in [Data(), Data("not base64".utf8), Data(signature.prefix(63).base64EncodedString().utf8),
                Data((signature + Data([0])).base64EncodedString().utf8),
                Data(String(repeating: "A", count: AnnouncementSignature.maxSignatureFileBytes + 1).utf8)]
    {
        #expect(!AnnouncementSignature.isValid(document: document, signatureFile: bad, publicKey: publicKey))
    }
    for badKey in [Data(), Data(count: 31), Data(count: 33), publicKey + Data([0])] {
        #expect(!AnnouncementSignature.isValid(document: document, signatureFile: file, publicKey: badKey))
    }
}

/// An empty document has nothing to say, signed or not.
@Test func anEmptyDocumentFails() throws {
    let (publicKey, file) = try signed(Data())
    #expect(!AnnouncementSignature.isValid(document: Data(), signatureFile: file, publicKey: publicKey))
}
