//  AnnouncementSignature.swift — whether `notices.json` is the owner's (M7;
//  THREAT-MODEL T10).
//
//  The announcements are a static file on GitHub Pages, fetched by an app
//  that holds the Accessibility grant. A file anyone who can write the Pages
//  branch can change is not trusted for being there: it is accepted only with
//  a valid **Ed25519** signature in `notices.json.sig`, made with the same
//  key that signs the updates — the owner's EdDSA key, whose public half is
//  `SUPublicEDKey` (`UpdatePolicy`). No new dependency: CryptoKit's
//  `Curve25519.Signing` verifies standard Ed25519 signatures, which Sparkle's
//  `sign_update` makes (orlp/ed25519).
//
//  The signature file is what `sign_update -p notices.json` prints: the
//  64-byte signature in base64, then a newline. Nothing else is accepted —
//  not `sign_update`'s `sparkle:edSignature="…"` form, not white space
//  around it — and nothing in it is read but the signature.

import CryptoKit
import Foundation

public enum AnnouncementSignature {
    /// A 64-byte signature is 88 characters of base64; the cap leaves room
    /// for the newline and nothing that is not a signature.
    public static let maxSignatureFileBytes = 128

    /// Whether `signatureFile` holds a valid Ed25519 signature of `document`,
    /// whole, by the holder of `publicKey` (32 bytes).
    public static func isValid(document: Data, signatureFile: Data, publicKey: Data) -> Bool {
        // CryptoKit refuses a raw key of any length but 32 bytes.
        guard !document.isEmpty, let signature = signature(in: signatureFile),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
        else { return false }
        return key.isValidSignature(signature, for: document)
    }

    /// The signature in a `.sig` file: base64 of 64 bytes, and at most one
    /// line feed after it.
    static func signature(in file: Data) -> Data? {
        guard file.count <= maxSignatureFileBytes, var text = String(data: file, encoding: .utf8) else { return nil }
        if text.hasSuffix("\n") { text.removeLast() }
        guard let signature = Data(base64Encoded: text), signature.count == 64 else { return nil }
        return signature
    }
}
