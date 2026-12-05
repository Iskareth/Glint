//  UpdateInfoKeysTests.swift — Sparkle's Info.plist keys in `project.yml`,
//  exactly (M7; THREAT-MODEL T10).
//
//  Every one of these is one line away from a different product: system
//  profiling on is telemetry, automatic updates on is a silent install, a
//  feed that is not the constant is someone else's channel, a key defined
//  outside Release is an updater in a Debug build, a signed-feed failure left
//  to expire is a second way to ship an update. None of them would show in
//  a code review of Swift, so the file that sets them is read here, and
//  `release.sh --public` checks the built Info.plist again (lane R).
//
//  The keys and their meanings are Sparkle 2.10's own, from
//  sparkle-project.org/documentation/customization (read 2026-10-20 and
//  2026-10-21) and the pinned checkout's `SUConstants.m`, `SPUUpdater.m` and
//  `SUAppcastDriver.m`:
//
//  - `SUFeedURL` — the appcast; `UpdateEndpoints.appcastString`, exactly.
//  - `SUPublicEDKey` — "the base64-encoded public EdDSA key"; here
//    `$(GLINT_SPARKLE_PUBLIC_KEY)`, a build setting the Glint target's Release
//    config alone defines.
//  - `SUEnableSystemProfiling` — "Enables anonymous system profiling", NO.
//  - `SUAutomaticallyUpdate` — "automatic download and installation of
//    updates by default", NO; `SUAllowsAutomaticUpdates` NO — "disallow
//    automatic updates and require manual installation every time".
//  - `SUVerifyUpdateBeforeExtraction` YES (Sparkle 2.7.3+) — verification
//    before extraction, EdDSA required; `SURequireSignedFeed` YES (2.9+) — the
//    appcast and release notes signed, which `startUpdater:` refuses without
//    the former.
//  - `SUSignedFeedFailureExpirationInterval` 0 — "a special value of `0`
//    disables feed signing failures from expiring"; the default, 1728000
//    (20 days), would act on an unsigned feed after that long (below).
//  - `SUEnableAutomaticChecks` NO — set, so Sparkle never asks for
//    permission itself ("If `SUEnableAutomaticChecks` is set in the
//    Info.plist, this permission request is not performed"); the user turns
//    checks on in Glint's own About.
//  - `SUEnableJavaScript` absent — "allow JavaScript in your release notes"
//    defaults to NO, and release notes are plain text.

import Foundation
import GlintCore
import Testing

/// The repository root: `Packages/GlintUI/Tests/GlintUITests/<this>`.
private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

private func projectYml() throws -> String {
    try String(contentsOf: repository.appendingPathComponent("project.yml"), encoding: .utf8)
}

/// The lines of `targets:` › `name:`, up to the next target.
private func targetBlock(_ name: String, in yml: String) -> [String] {
    let lines = yml.components(separatedBy: "\n")
    guard let targets = lines.firstIndex(of: "targets:"),
          let start = lines[targets...].firstIndex(of: "  \(name):") else { return [] }
    var block: [String] = []
    for line in lines[(start + 1)...] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let indent = line.prefix { $0 == " " }.count
        // The next target, or the next top-level key, ends the block.
        if !trimmed.isEmpty, !trimmed.hasPrefix("#"), indent <= 2 { break }
        block.append(line)
    }
    return block
}

/// The `key: value` pairs nested under the line `opening` (matched trimmed)
/// inside `block`, one level deeper than it — comments skipped.
private func mapping(under opening: String, in block: [String]) -> [(key: String, value: String)] {
    guard let start = block.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == opening }) else { return [] }
    let indent = block[start].prefix { $0 == " " }.count
    var pairs: [(key: String, value: String)] = []
    var childIndent: Int?
    for line in block[(start + 1)...] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
        let depth = line.prefix { $0 == " " }.count
        if depth <= indent { break }
        if childIndent == nil { childIndent = depth }
        guard depth == childIndent, let colon = trimmed.firstIndex(of: ":") else { continue }
        let value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        pairs.append((String(trimmed[..<colon]), value))
    }
    return pairs
}

/// The Glint target's Info.plist properties.
private func glintInfo() throws -> [(key: String, value: String)] {
    mapping(under: "properties:", in: targetBlock("Glint", in: try projectYml()))
}

/// Sparkle's keys, exactly these and with these values — no other `SU` key.
@Test func sparklesInfoKeysAreExactlyGlints() throws {
    let info = try glintInfo()
    #expect(info.contains { $0.key == "LSUIElement" }, "the Glint target's info block was not read: \(info.map(\.key))")
    let sparkle = Dictionary(info.filter { $0.key.hasPrefix("SU") }.map { ($0.key, $0.value) },
                             uniquingKeysWith: { first, _ in first })
    #expect(info.filter { $0.key.hasPrefix("SU") }.count == sparkle.count, "a Sparkle key is set twice")
    let expected = [
        "SUFeedURL": UpdateEndpoints.appcastString,
        "SUPublicEDKey": "$(GLINT_SPARKLE_PUBLIC_KEY)",
        "SUEnableSystemProfiling": "false",
        "SUAutomaticallyUpdate": "false",
        "SUAllowsAutomaticUpdates": "false",
        "SUVerifyUpdateBeforeExtraction": "true",
        "SURequireSignedFeed": "true",
        "SUSignedFeedFailureExpirationInterval": "0",
        "SUEnableAutomaticChecks": "false",
    ]
    #expect(sparkle == expected)
    #expect(sparkle["SUEnableJavaScript"] == nil, "release notes may not run JavaScript")
}

/// A feed the update key did not sign is never acted on, however long it
/// keeps failing. Sparkle's default (`SUAppcastDriver.m`,
/// `DEFAULT_APPCAST_FAILURE_EXPIRATION_INTERVAL 1728000 // 20 days`) is to
/// act on an unverifiable appcast once it has failed for 20 days, reading
/// the DMG's address and EdDSA signature from it — and, with
/// `SUVerifyUpdateBeforeExtraction` on, to accept a DMG that fails the key if
/// it is Developer ID signed by the same team (`SUUpdateValidator.m`, "As
/// fallback for key rotation"). That would make the Developer ID certificate
/// and 20 days a second way to ship an update, past the EdDSA key. `0` is
/// Sparkle's "special value" that "disables feed signing failures from
/// expiring" (the customization page); it is read from the Info.plist only
/// (`doubleNumberForInfoDictionaryKey:`), so no defaults entry can change it.
/// Written as the bare integer: `xcodegen` makes it an `<integer>`, the type
/// `release.sh --public` reads back.
@Test func aFeedTheKeyDidNotSignIsNeverActedOn() throws {
    let interval = try glintInfo().filter { $0.key == "SUSignedFeedFailureExpirationInterval" }.map(\.value)
    #expect(interval == ["0"], "SUSignedFeedFailureExpirationInterval is \(interval)")
}

/// The feed key is the constant the delegate returns and the policy checks.
@Test func theFeedKeyIsTheConstant() throws {
    let feed = try glintInfo().first { $0.key == "SUFeedURL" }?.value
    #expect(UpdateEndpoints.isAppcast(feed), "SUFeedURL is \(feed ?? "absent")")
}

/// `GLINT_SPARKLE_PUBLIC_KEY` is defined in one place: the Glint target's
/// Release config. A Debug build — `Tools/run.sh` — has no key, so its
/// `SUPublicEDKey` is empty and `UpdatePolicy` refuses; and no other target,
/// nor the shared settings, can lend one.
@Test func thePublicKeyIsDefinedForGlintsReleaseOnly() throws {
    let yml = try projectYml()
    let definitions = yml.components(separatedBy: "\n").filter {
        let trimmed = $0.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("GLINT_SPARKLE_PUBLIC_KEY:")
    }
    #expect(definitions.count == 1, "GLINT_SPARKLE_PUBLIC_KEY is defined \(definitions.count) times")
    let glint = targetBlock("Glint", in: yml)
    let settings = mapping(under: "settings:", in: glint)
    #expect(settings.map(\.key).contains("configs"), "the Glint target has no configs block: \(settings.map(\.key))")
    let configs = mapping(under: "configs:", in: glint)
    #expect(configs.map(\.key) == ["Release"], "the Glint target configures \(configs.map(\.key))")
    let release = mapping(under: "Release:", in: glint)
    #expect(release.map(\.key) == ["GLINT_SPARKLE_PUBLIC_KEY"], "Release sets \(release.map(\.key))")
    // Not in Glint's base settings, nor anywhere else in the file.
    #expect(!mapping(under: "base:", in: glint).contains { $0.key == "GLINT_SPARKLE_PUBLIC_KEY" })
    for other in ["GlintTestBed", "GlintPractice"] {
        #expect(!targetBlock(other, in: yml).joined().contains("GLINT_SPARKLE_PUBLIC_KEY"))
        #expect(!targetBlock(other, in: yml).contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("SU") },
                "\(other) carries a Sparkle key")
    }
    #expect(targetBlock("GlintTestBed", in: yml).count > 5 && targetBlock("GlintPractice", in: yml).count > 5,
            "the other targets were not read")
}

/// The readers find what they look for, and only that.
@Test func theReadersReadNestedMappings() {
    let yml = """
    name: X
    targets:
      Glint:
        info:
          properties:
            # A comment.
            SUFeedURL: https://example.com/a.xml
            Nested:
              Inner: 1
            LSUIElement: true
        settings:
          configs:
            Release:
              KEY: ""
      Other:
        info:
          properties:
            SUFeedURL: other
    """
    let glint = targetBlock("Glint", in: yml)
    let properties = mapping(under: "properties:", in: glint)
    #expect(properties.map(\.key) == ["SUFeedURL", "Nested", "LSUIElement"])
    #expect(properties.first?.value == "https://example.com/a.xml")
    #expect(mapping(under: "Release:", in: glint).map(\.key) == ["KEY"])
    #expect(mapping(under: "properties:", in: targetBlock("Other", in: yml)).map(\.value) == ["other"])
}
