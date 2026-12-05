//  UpdateEndpoints.swift — the update feed's and the announcements'
//  addresses, compile-time constants (M7, PLAN §4.10, §4.11; THREAT-MODEL
//  T10).
//
//  Glint makes no provider network call: the CLIs do that. What Glint fetches
//  itself is the Sparkle appcast and the signed announcements
//  (`notices.json` and `notices.json.sig`), all three at these constants on
//  the project's GitHub Pages — and, only once the user agrees to an update,
//  its DMG, which Sparkle downloads from the address the signed appcast names
//  (GitHub Releases, following any redirect; THREAT-MODEL Z1). That address
//  is not a constant here: the appcast's EdDSA signature is what vouches for
//  it, and the DMG's own signature for what it holds. These addresses are
//  **compile-time constants** — never a setting, never a field of anything
//  fetched — so an announcement, an appcast or a hand-edited defaults domain
//  cannot move any of them (T10: "those are compile-time constants, not
//  fields"). Pages has no custom domain (docs/RELEASING.md), so the host is
//  GitHub's own.
//
//  A URL is compared by **exact equality** of its string, never by a prefix
//  or a host: `https://iskareth.github.io/glint/appcast.xml.evil` and
//  `https://iskareth.github.io/glint/../x` both start the right way.
//  `UpdatePolicy` refuses to start the updater unless the built Info.plist's
//  `SUFeedURL` is `appcast` exactly, and `UpdateInfoKeysTests` [UI] holds
//  `project.yml`'s key to the same string. The announcements fetcher asks
//  only for `AnnouncementsResource`'s two constants and refuses a response
//  from any other address (`URLSessionAnnouncementsFetcher`).

import Foundation

public enum UpdateEndpoints {
    /// The Sparkle appcast (`SUFeedURL`), as Sparkle's delegate returns it
    /// (`feedURLString(for:)`).
    public static let appcastString = "https://iskareth.github.io/glint/appcast.xml"
    /// The announcements document (PLAN §4.10's `notices.json`).
    public static let announcementsString = "https://iskareth.github.io/glint/notices.json"
    /// Its detached Ed25519 signature, as `sign_update -p notices.json`
    /// prints it: the 64-byte signature in base64 (`AnnouncementSignature`).
    public static let announcementsSignatureString = "https://iskareth.github.io/glint/notices.json.sig"

    public static let appcast = URL(string: appcastString)
    public static let announcements = URL(string: announcementsString)
    public static let announcementsSignature = URL(string: announcementsSignatureString)

    /// Whether `string` is the appcast's address, exactly.
    public static func isAppcast(_ string: String?) -> Bool {
        string == appcastString
    }
}
