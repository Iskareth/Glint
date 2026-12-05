//  UpdatePolicy.swift — whether this build may start Sparkle's updater at all
//  (M7; THREAT-MODEL A7, T10).
//
//  An updater that runs is a channel that can replace Glint — an app holding
//  the Accessibility grant — on every user's Mac. So it starts only when it
//  can verify what it would install, and otherwise does not start at all:
//
//  - **Never in a Debug build.** `Tools/run.sh` builds Debug; the beta's
//    Release build carries no key (below) — `Tools/release.sh` builds it with
//    `GLINT_SPARKLE_PUBLIC_KEY=` on the command line, whatever `project.yml`
//    holds, and packages nothing whose Info.plist has one (`ReleaseScriptTests`
//    [Core]); only `--public` builds carry it. App passes `#if DEBUG`'s answer in
//    (`UpdateController` [App], held by `UpdatesGrepTests` [UI]): this package
//    is compiled as Debug in every `swift test`, so the condition cannot be
//    read here.
//  - **Only with the owner's EdDSA public key**: `SUPublicEDKey` must be
//    base64 that decodes to exactly 32 bytes — an Ed25519 public key. The
//    key comes from `GLINT_SPARKLE_PUBLIC_KEY`, defined in the Glint target's
//    Release config and nowhere else (`project.yml`); an empty value, an
//    unexpanded `$(GLINT_SPARKLE_PUBLIC_KEY)`, padding gone wrong or a key of
//    any other length refuses. No white space is trimmed: the value is a
//    build setting, and one that needs cleaning is one nobody checked.
//  - **Only with the feed Glint was built for**: `SUFeedURL` must be
//    `UpdateEndpoints.appcastString` exactly.
//
//  Otherwise App creates no updater, and the menu and About say
//  `Updates aren't set up in this build.` (`Copy.Updates` [UI]).

import Foundation

public enum UpdatePolicy {
    /// Why the updater does not start.
    public enum Refusal: Equatable, Sendable {
        /// A Debug build: never.
        case debugBuild
        /// `SUPublicEDKey` is absent or empty — the beta, and every Release
        /// build until the owner pastes his key.
        case noPublicKey
        /// `SUPublicEDKey` is not base64 of exactly 32 bytes.
        case publicKeyInvalid
        /// `SUFeedURL` is not the appcast Glint was built for.
        case feedNotTheConstant
    }

    public enum Verdict: Equatable, Sendable {
        /// Start it: the key, decoded, is the one announcements are verified
        /// with too (`AnnouncementSignature`).
        case start(publicKey: Data)
        case refuse(Refusal)
    }

    /// The length of an Ed25519 public key.
    public static let publicKeyLength = 32

    /// The verdict for a build, from what its Info.plist says.
    public static func decide(isDebugBuild: Bool, publicEDKey: String?, feedURL: String?) -> Verdict {
        if isDebugBuild { return .refuse(.debugBuild) }
        guard let publicEDKey, !publicEDKey.isEmpty else { return .refuse(.noPublicKey) }
        guard let key = publicKey(fromBase64: publicEDKey) else { return .refuse(.publicKeyInvalid) }
        guard UpdateEndpoints.isAppcast(feedURL) else { return .refuse(.feedNotTheConstant) }
        return .start(publicKey: key)
    }

    /// `base64` decoded, if it is exactly an Ed25519 public key's 32 bytes.
    public static func publicKey(fromBase64 base64: String) -> Data? {
        guard let data = Data(base64Encoded: base64), data.count == publicKeyLength else { return nil }
        return data
    }
}
