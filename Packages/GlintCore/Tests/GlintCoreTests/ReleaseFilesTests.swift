//  ReleaseFilesTests.swift — the release pipeline's committed files say what
//  the release needs (M7, lane R): one version for every target, the export's
//  options, the ignore patterns that keep release secrets out of git, the CI
//  that checks the pins and never signs, and RELEASING's steps.

import Foundation
import GlintCore
import Testing

// MARK: - One version (R1)

/// The lines of `project.yml` that set `name:` — a key at the start of a line
/// after its indentation, never a comment.
private func definitions(of name: String, in yml: String) -> [(line: Int, text: String)] {
    yml.components(separatedBy: "\n").enumerated().compactMap { index, line in
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("\(name):") ? (index, line) : nil
    }
}

/// Sparkle decides what is newer from `CFBundleVersion`, so Glint, the
/// practice helper inside it and the test bed take one `MARKETING_VERSION`
/// and one `CURRENT_PROJECT_VERSION` from the top-level `settings.base`; a
/// target that set its own would ship a helper with another version, which
/// is how it was until M7 (`0.1.0` and `1`, three times).
@Test func everyTargetTakesTheOneVersionFromSettingsBase() throws {
    let yml = try ReleaseKit.text("project.yml")
    let lines = yml.components(separatedBy: "\n")
    let settings = try #require(lines.firstIndex(of: "settings:"), "project.yml has no top-level settings:")
    let base = try #require(lines[settings...].firstIndex(of: "  base:"), "settings: has no base:")
    let end = try #require(lines[(base + 1)...].firstIndex { !$0.hasPrefix("    ") && !$0.isEmpty },
                           "settings.base does not end")
    for name in ["MARKETING_VERSION", "CURRENT_PROJECT_VERSION"] {
        let found = definitions(of: name, in: yml)
        #expect(found.count == 1, "project.yml sets \(name) \(found.count) times: \(found.map(\.text))")
        if let only = found.first {
            #expect(only.line > base && only.line < end, "\(name) is set outside the top-level settings.base")
            #expect(only.text.hasPrefix("    \(name): "), "\(name) is not a key of settings.base: \(only.text)")
        }
    }
    let shortVersions = definitions(of: "CFBundleShortVersionString", in: yml).map(\.text)
    let versions = definitions(of: "CFBundleVersion", in: yml).map(\.text)
    #expect(shortVersions.count == 3, "not one CFBundleShortVersionString per target: \(shortVersions)")
    #expect(versions.count == 3, "not one CFBundleVersion per target: \(versions)")
    for line in shortVersions {
        #expect(line.hasSuffix("CFBundleShortVersionString: $(MARKETING_VERSION)"), "a literal version: \(line)")
    }
    for line in versions {
        #expect(line.hasSuffix("CFBundleVersion: $(CURRENT_PROJECT_VERSION)"), "a literal build number: \(line)")
    }
}

/// The build number Sparkle compares is a whole number; the version is
/// x.y.z, the shape `release.sh --public` refuses anything else in.
@Test func theVersionsHaveTheirShapes() throws {
    let yml = try ReleaseKit.text("project.yml")
    func value(_ name: String) -> String? {
        guard let line = definitions(of: name, in: yml).first?.text,
              let colon = line.firstIndex(of: ":") else { return nil }
        return line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }
    let marketing = try #require(value("MARKETING_VERSION"))
    let build = try #require(value("CURRENT_PROJECT_VERSION"))
    #expect(marketing.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil, "MARKETING_VERSION is \(marketing)")
    #expect(build.wholeMatch(of: /[1-9][0-9]*/) != nil, "CURRENT_PROJECT_VERSION is \(build)")
}

// MARK: - The Sparkle keys release.sh checks are project.yml's

/// The lines of `targets:` › `name:` in `project.yml`, up to the next target
/// (as `UpdateInfoKeysTests` [UI] reads them).
private func targetBlock(_ name: String, in yml: String) -> [String] {
    let lines = yml.components(separatedBy: "\n")
    guard let targets = lines.firstIndex(of: "targets:"),
          let start = lines[targets...].firstIndex(of: "  \(name):") else { return [] }
    var block: [String] = []
    for line in lines[(start + 1)...] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty, !trimmed.hasPrefix("#"), line.prefix(while: { $0 == " " }).count <= 2 { break }
        block.append(line)
    }
    return block
}

/// The `key: value` pairs one level under the line `opening` (matched
/// trimmed) in `block`, comments skipped.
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
        pairs.append((String(trimmed[..<colon]),
                      trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)))
    }
    return pairs
}

/// A value as the built Info.plist holds it, with its type.
private enum PlistValue: Equatable, CustomStringConvertible {
    case bool(Bool), integer(Int), string(String)

    /// A YAML scalar as xcodegen writes it into the Info.plist — `true` and
    /// `false` a boolean, bare digits an integer — or a SPARKLE_KEYS value,
    /// which `check_info_plist` reads the same way; anything else a string.
    init(scalar: String) {
        switch scalar {
        case "true": self = .bool(true)
        case "false": self = .bool(false)
        default:
            if let number = Int(scalar), scalar.allSatisfy({ $0.isASCII && $0.isNumber }) {
                self = .integer(number)
            } else if scalar.count >= 2, scalar.hasPrefix("\""), scalar.hasSuffix("\"") {
                self = .string(String(scalar.dropFirst().dropLast()))
            } else {
                self = .string(scalar)
            }
        }
    }

    /// A value of the stand-in bundle's Info.plist.
    init?(_ value: Any) {
        switch value {
        case let flag as Bool: self = .bool(flag)
        case let number as Int: self = .integer(number)
        case let text as String: self = .string(text)
        default: return nil
        }
    }

    var description: String {
        switch self {
        case let .bool(flag): "\(flag) (a boolean)"
        case let .integer(number): "\(number) (an integer)"
        case let .string(text): "\"\(text)\" (a string)"
        }
    }
}

/// `project.yml`'s Sparkle keys for Glint, typed.
private func projectSparkleKeys() throws -> [String: PlistValue] {
    let info = mapping(under: "properties:", in: targetBlock("Glint", in: try ReleaseKit.text("project.yml")))
    #expect(info.contains { $0.key == "LSUIElement" }, "the Glint target's info block was not read: \(info.map(\.key))")
    let sparkle = info.filter { $0.key.hasPrefix("SU") }
    #expect(Set(sparkle.map(\.key)).count == sparkle.count, "project.yml sets a Sparkle key twice")
    return Dictionary(sparkle.map { ($0.key, PlistValue(scalar: $0.value)) }, uniquingKeysWith: { first, _ in first })
}

/// What release.sh says, sourced: its `SPARKLE_KEYS`, one `KEY=value` a line,
/// then `APPCAST_URL=…`.
private func releaseShSparkleKeys() throws -> (checked: [String: PlistValue], absent: Set<String>, feed: String) {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let run = try stubs.run(#"for pair in $SPARKLE_KEYS; do printf '%s\n' "$pair"; done; printf 'APPCAST_URL=%s\n' "$APPCAST_URL""#,
                            script: ReleaseKit.url("Tools/release.sh"), in: stubs.folder)
    #expect(run.status == 0, "release.sh could not be sourced: \(run.output)")
    var checked: [String: PlistValue] = [:]
    var absent = Set<String>()
    var feed = ""
    for line in run.output.split(separator: "\n").map(String.init) {
        let key = String(line.prefix { $0 != "=" })
        let value = String(line.dropFirst(key.count + 1))
        if key == "APPCAST_URL" {
            feed = value
        } else if value == "absent" {
            #expect(absent.insert(key).inserted, "SPARKLE_KEYS names \(key) twice")
        } else {
            #expect(checked.updateValue(PlistValue(scalar: value), forKey: key) == nil, "SPARKLE_KEYS names \(key) twice")
        }
    }
    return (checked, absent, feed)
}

/// release.sh checks the built Info.plist against `SPARKLE_KEYS`, and the
/// stand-in build makes `ReleaseStubs.sparkleInfo`: both are exactly
/// `project.yml`'s Glint Sparkle keys — the same keys, values and types
/// (`SUSignedFeedFailureExpirationInterval` an integer, the rest booleans) —
/// with `SUFeedURL` the feed release.sh checks and `SUPublicEDKey` the build
/// setting. Each list was hand-written, and nothing held them together: the
/// interval was missing from release.sh, and a key reversed in project.yml
/// alone passed every test and failed `--public` after a full archive and
/// export (the M7 review). So a change to one is a change to all three, and
/// to `UpdateInfoKeysTests` [UI], which holds project.yml's values.
@Test func releaseShChecksExactlyTheSparkleKeysProjectYmlSets() throws {
    let project = try projectSparkleKeys()
    let release = try releaseShSparkleKeys()
    var checkedInProject = project
    let feed = checkedInProject.removeValue(forKey: "SUFeedURL")
    let key = checkedInProject.removeValue(forKey: "SUPublicEDKey")
    #expect(release.checked == checkedInProject, """
    release.sh's SPARKLE_KEYS is not project.yml's Sparkle keys — change both, with UpdateInfoKeysTests [UI]:
      release.sh:   \(release.checked.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })
      project.yml:  \(checkedInProject.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })
    """)
    #expect(!release.absent.isEmpty, "SPARKLE_KEYS requires no key to be absent")
    #expect(release.absent.isDisjoint(with: project.keys), "project.yml sets what release.sh requires absent: \(release.absent)")
    #expect(feed == .string(release.feed), "SUFeedURL is \(feed.map(\.description) ?? "absent"), and release.sh checks \(release.feed)")
    #expect(key == .string("$(GLINT_SPARKLE_PUBLIC_KEY)"), "SUPublicEDKey is \(key.map(\.description) ?? "absent")")

    // The stand-in build's bundle is what project.yml builds, keyed.
    var stub: [String: PlistValue] = [:]
    for (name, value) in ReleaseStubs.sparkleInfo {
        stub[name] = try #require(PlistValue(value), "\(name) in the stand-in bundle is of no plist type")
    }
    var keyed = project
    keyed["SUPublicEDKey"] = .string(ReleaseStubs.publicKey)
    #expect(stub == keyed, """
    the stand-in bundle's Sparkle keys are not project.yml's:
      ReleaseStubs: \(stub.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })
      project.yml:  \(keyed.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })
    """)
}

/// The appcast has one address: the constant Glint's delegate returns and
/// `UpdatePolicy` checks (`UpdateEndpoints.appcastString`), the `SUFeedURL`
/// release.sh requires in the built Info.plist, and the feed the cask's
/// `livecheck` reads (the M7 review's known item 2).
@Test func theReleaseAndTheCaskReadGlintsOwnFeed() throws {
    let release = try releaseShSparkleKeys()
    #expect(release.feed == UpdateEndpoints.appcastString, "release.sh's APPCAST_URL is \(release.feed)")
    let cask = try ReleaseKit.text("Tools/homebrew/glint.rb")
    let livecheck = try #require(cask.range(of: "  livecheck do\n"), "the cask has no livecheck block")
    let block = cask[livecheck.upperBound...].components(separatedBy: "\n")
        .prefix { $0.trimmingCharacters(in: .whitespaces) != "end" }
    let urls = block.compactMap { $0.firstMatch(of: /^    url "([^"]+)"$/).map { String($0.1) } }
    #expect(urls == [UpdateEndpoints.appcastString], "the cask's livecheck reads \(urls)")
}

// MARK: - Release secrets stay out of the repository

/// The names a release secret would have if it were exported into the
/// working tree by mistake are ignored — a backstop; RELEASING keeps them on
/// the owner's encrypted storage — and no tracked file is ignored by them.
@Test(.enabled(if: ReleaseKit.isGitCheckout, ReleaseKit.gitCheckout))
func releaseSecretsAreIgnored() throws {
    for name in ["sparkle-private-key", "sparkle-private-key.txt", "Tools/sparkle-private-key-backup",
                 "backup.sparkle-key", "AuthKey_ABCDE12345.p8", "Tools/AuthKey.p8", "release.keychain-db",
                 "glint.keychain"]
    {
        let run = try ReleaseKit.bash(#"git check-ignore --no-index -q -- "$1""#, in: ReleaseKit.root,
                                      arguments: [name])
        #expect(run.status == 0, "\(name) is not ignored: \(run.output)")
    }
    // Ignored on purpose before M7: the scrubbed fixtures, added with -f.
    let tracked = try ReleaseKit.bash("git ls-files -ci --exclude-standard", in: ReleaseKit.root)
    #expect(tracked.status == 0 && !tracked.output.isEmpty, "git listed nothing: \(tracked.output)")
    for file in tracked.output.split(separator: "\n") {
        let rule = try ReleaseKit.bash(#"git check-ignore --no-index -v -- "$1""#, in: ReleaseKit.root,
                                       arguments: [String(file)])
        #expect(rule.output.contains(":Tools/fixtures/"), "a tracked file is ignored by \(rule.output)")
    }
}

// MARK: - The scripts run as they are named

/// `release.sh --public` runs `Tools/sbom.sh` itself, and CI runs both by
/// path, so both carry the executable bit (git keeps it).
@Test(.enabled(if: ReleaseKit.isGitCheckout, ReleaseKit.gitCheckout))
func theReleaseScriptsAreExecutable() throws {
    for script in ["Tools/release.sh", "Tools/sbom.sh"] {
        #expect(FileManager.default.isExecutableFile(atPath: ReleaseKit.url(script).path), "\(script) is not executable")
        let mode = try ReleaseKit.bash(#"git ls-files -s -- "$1""#, in: ReleaseKit.root, arguments: [script])
        if !mode.output.isEmpty {
            #expect(mode.output.hasPrefix("100755 "), "git records \(script) as \(mode.output)")
        }
    }
}

// MARK: - CI

/// CI resolves the packages from a clean checkout and checks them against
/// the recorded pins, builds and tests — and never signs, notarizes or
/// names a secret.
@Test(.enabled(if: ReleaseKit.has(".github/workflows/ci.yml"), ReleaseKit.privateFile))
func ciChecksThePinsAndNeverSigns() throws {
    let steps = try ReleaseKit.text(".github/workflows/ci.yml").withoutShellComments
    #expect(!steps.contains("secrets."), "CI names a secret")
    for never in ["notarytool", "stapler", "--public", "codesign", "security ", "sign_update", "generate_keys",
                  "generate_appcast", "DEVELOPMENT_TEAM"]
    {
        #expect(!steps.contains(never), "CI runs \(never)")
    }
    let build = try #require(steps.range(of: "xcodebuild build"), "CI builds no app")
    let buildStep = String(steps[build.lowerBound...].prefix(400))
    for needed in ["-derivedDataPath build/DerivedData", "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO"] {
        #expect(buildStep.contains(needed), "the app build does not say \(needed)")
    }
    let pins = try #require(steps.range(of: "Tools/sbom.sh"), "CI does not check the pins")
    #expect(build.lowerBound < pins.lowerBound, "the pins are checked before anything is resolved")
    let pinStep = String(steps[pins.lowerBound...].prefix(300))
    #expect(pinStep.contains("--checkouts build/DerivedData/SourcePackages/checkouts"), "\(pinStep)")
    #expect(pinStep.contains(#"--revision "$GITHUB_SHA""#), "\(pinStep)")
    #expect(steps.contains("swift test < /dev/null"), "CI's swift test inherits stdin")
}

// MARK: - The cask

/// The cask template: the notarized image from the GitHub release, Sonoma
/// and later — the deployment target — Sparkle's own updates and feed, and a
/// zap that removes what ARCHITECTURE §9 says Glint writes, deleting outright
/// what holds the user's text or a sign-in.
@Test func theCaskIsTheReleasesAndZapsWhatGlintWrites() throws {
    let cask = try ReleaseKit.text("Tools/homebrew/glint.rb")
    let release = try ReleaseKit.text("Tools/release.sh")
    let yml = try ReleaseKit.text("project.yml")
    #expect(cask.components(separatedBy: "@VERSION@").count == 2, "not one version placeholder")
    #expect(cask.components(separatedBy: "@SHA256@").count == 2, "not one digest placeholder")
    #expect(cask.contains(#"version "@VERSION@""#) && cask.contains(#"sha256 "@SHA256@""#))
    #expect(cask.contains(##"url "https://github.com/Iskareth/glint/releases/download/v#{version}/Glint-#{version}.dmg""##))
    #expect(release.contains(#"RELEASES_URL="https://github.com/Iskareth/glint/releases/download""#))
    #expect(release.contains(#"DMG="$BUILD/Glint-$RELEASE_VERSION.dmg""#), "the cask names an image the release does not make")
    let feed = try #require(release.firstMatch(of: /APPCAST_URL="([^"]+)"/)?.1)
    // The item's short version, the cask's own `version`. A bare `strategy
    // :sparkle` gives Homebrew's `nice_version` (`bundle_version.rb`), which
    // joins a numeric short version and a whole-number build — `1.0.0,2` —
    // so `brew audit` would find the cask's `1.0.0` differs, and livecheck
    // would always see a newer version (the lane review, round 2).
    #expect(cask.contains("    url \"\(feed)\"\n    strategy :sparkle, &:short_version\n"),
            "livecheck does not read the short version of Glint's feed")
    #expect(!cask.contains("strategy :sparkle\n"))
    #expect(yml.contains("MACOSX_DEPLOYMENT_TARGET: \"14.0\""))
    #expect(cask.contains(#"depends_on macos: ">= :sonoma""#), "the cask's macOS is not the deployment target, 14")
    #expect(cask.contains("auto_updates true") && cask.contains(#"app "Glint.app""#))

    // The cask's code, its comments left out, is these stanzas and no
    // others — no `preflight`, `postflight` or `caveats` to remove or run
    // anything — and `uninstall` only quits Glint and its helper. No string
    // in it is quoted any other way than "…", so every one is read below.
    let code = cask.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
    let stanzas = code.filter { $0.hasPrefix("  ") && !$0.hasPrefix("   ") }
        .map { String($0.dropFirst(2).prefix { !$0.isWhitespace }) }
    #expect(stanzas == ["version", "sha256", "url", "name", "desc", "homepage", "livecheck", "end", "auto_updates",
                        "depends_on", "app", "uninstall", "]", "zap"], "the cask's stanzas: \(stanzas)")
    #expect(cask.contains("""
      uninstall quit: [
        "com.iskareth.glint",
        "com.iskareth.glint.practice",
      ]

    """), "uninstall does more than quit Glint and its helper")
    for line in code {
        #expect(!["'", "%", "<<", "`"].contains { line.contains($0) }, "a string not in double quotes: \(line)")
    }
    let strings = code.flatMap { $0.matches(of: /"([^"]*)"/).map { String($0.1) } }

    let zapAt = try #require(code.firstIndex { $0.hasPrefix("  zap ") }, "no zap")
    let zapCode = Array(code[zapAt...].prefix { $0 != "end" })
    let zapped = zapCode.flatMap { $0.matches(of: /"([^"]*)"/).map { String($0.1) } }
    let keys = zapCode.joined(separator: "\n").replacing(/"[^"]*"/, with: "").matches(of: /([a-z_]+):/)
        .map { String($0.1) }
    #expect(keys == ["delete", "trash"], "the zap does more than delete and trash: \(keys)")
    #expect(Set(zapped).count == zapped.count, "a place is zapped twice: \(zapped)")
    #expect(zapped.allSatisfy { $0.hasPrefix("~/") }, "a zap entry outside the user's home: \(zapped)")
    // A path anywhere else in the code is one no zap holds.
    #expect(strings.filter { $0.hasPrefix("~") || $0.hasPrefix("/") } == zapped, "a path outside the zap: \(strings)")
    let deleteList = try #require(zapCode.joined(separator: "\n").firstMatch(of: /delete:\s*\[([^\]]*)\]/)?.1)
    let trashList = try #require(zapCode.joined(separator: "\n").firstMatch(of: /trash:\s*\[([^\]]*)\]/)?.1)
    let support = "~/Library/Application Support/Glint"
    for content in ["pinned", "prompts", "codex-home"] {
        #expect(deleteList.contains("\"\(support)/\(content)\""), "\(content) would go to the Trash")
    }
    #expect(trashList.contains("\"\(support)\""))
    #expect(trashList.contains("\"~/Library/Preferences/com.iskareth.glint.plist\""))
    #expect(yml.contains("PRODUCT_BUNDLE_IDENTIFIER: com.iskareth.glint\n"))
    // Every place ARCHITECTURE §9 lists is one the zap names: a path relative
    // to Application Support/Glint, the preferences, or a `~/Library/…` path
    // (Sparkle's, M7) that a zap entry is or contains — every path a row's
    // first cell names, not only its first: the HTTPStorages row names the
    // cookie file beside the folder, which the zap left behind while this
    // read one path a row (the M7 review [28]). A later bare name is beside
    // the row's first path.
    func isZapped(_ path: String) -> Bool {
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        return zapped.contains { trimmed == $0 || trimmed.hasPrefix($0 + "/") }
    }
    let architecture = try ReleaseKit.text("docs/ARCHITECTURE.md")
    let section = try #require(architecture.range(of: "## 9. Data and privacy invariants"))
    let prose = architecture[section.upperBound...].components(separatedBy: "\n").prefix { !$0.hasPrefix("Invariants:") }
    let under = prose.first { $0.hasPrefix("On disk, under `") }?.firstMatch(of: /`([^`]+)`/)?.1
    #expect(under.map(String.init) == "\(support)/", "§9's places are not under \(support): \(String(describing: under))")
    let rows = prose.filter { $0.hasPrefix("| `") }
    #expect(rows.count >= 8, "§9's table was not read: \(rows)")
    // And the other way: every place the zap names is one §9 lists — the
    // folder its table is under, a row's place or the top folder one is in,
    // a measured place below, or the preferences file of the UserDefaults
    // rows' domain — so no entry is a parent of Glint's places, as
    // `~/Library` or `~/Library/Caches` would be, while the first direction
    // still passes (the M7 review, round 2).
    var listed: Set<String> = [support]
    var named = 0
    for row in rows {
        let cell = String(row.dropFirst(2).prefix { $0 != "|" })
        let spans = cell.matches(of: /`([^`]+)`/).map { String($0.1) }
        guard let first = spans.first else { continue }
        if first.hasPrefix("UserDefaults") {
            listed.insert("~/Library/Preferences/com.iskareth.glint.plist")
            continue
        }
        let firstFull = first.hasPrefix("~") ? first : "\(support)/\(first)"
        if !first.hasPrefix("~") { listed.insert("\(support)/\(first.prefix { $0 != "/" })") }
        let parent = ((firstFull.hasSuffix("/") ? String(firstFull.dropLast()) : firstFull) as NSString)
            .deletingLastPathComponent
        for (index, place) in spans.enumerated() {
            let full = index == 0 ? firstFull : place.hasPrefix("~") ? place : "\(parent)/\(place)"
            named += 1
            listed.insert(full.hasSuffix("/") ? String(full.dropLast()) : full)
            #expect(isZapped(full), "§9 lists \(place) (\(full)), which the zap does not name: \(zapped)")
        }
    }
    #expect(named > rows.count - 2, "§9's places were not read: \(named)")
    // And every place §9's measurement found Foundation writing for Sparkle's
    // requests, `<process>` being Glint's bundle identifier: `Cache.db`,
    // `httpstorages.sqlite` and the `.binarycookies` file (the lead's L3).
    let measured = prose.filter { $0.hasPrefix("**The updater's places, measured") }
        .flatMap { $0.matches(of: /`([^`]*<process>[^`]*)`/).map { String($0.1) } }
        .filter { $0.contains("/") } // a path, not the name `<process>` itself
    #expect(measured.count >= 5, "§9's measured places were not read: \(measured)")
    for place in measured {
        let named = place.replacingOccurrences(of: "<process>", with: "com.iskareth.glint")
        let full = named.hasPrefix("~") ? named : "~/Library/\(named)"
        listed.insert(full)
        #expect(isZapped(full), "§9 measured \(place) (\(full)), which the zap does not name: \(zapped)")
    }
    for place in zapped {
        #expect(listed.contains(place), "the zap names \(place), which §9 does not list: \(listed.sorted())")
    }
}

@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/ruby")))
func theFilledCaskIsRuby() throws {
    let folder = try ReleaseKit.scratch("cask")
    defer { try? FileManager.default.removeItem(at: folder) }
    let filled = try ReleaseKit.text("Tools/homebrew/glint.rb")
        .replacingOccurrences(of: "@VERSION@", with: "1.0.0")
        .replacingOccurrences(of: "@SHA256@", with: String(repeating: "ab", count: 32))
    try ReleaseKit.write(filled, to: "glint.rb", in: folder)
    // `ruby -c` parses and executes nothing.
    let run = try ReleaseKit.bash("/usr/bin/ruby -c glint.rb", in: folder)
    #expect(run.status == 0 && run.output.contains("Syntax OK"), "\(run.output)")
}

// MARK: - RELEASING

/// RELEASING's steps are numbered 1 to 13 in order, each says who does it,
/// and the steps the plan asks for are there.
@Test(.enabled(if: ReleaseKit.has("docs/RELEASING.md"), ReleaseKit.privateFile))
func releasingSaysWhoDoesEachStep() throws {
    let text = try ReleaseKit.text("docs/RELEASING.md")
    let headings = text.components(separatedBy: "\n").filter { $0.hasPrefix("### ") }
    #expect(headings.count == 13, "\(headings)")
    for (index, heading) in headings.enumerated() {
        #expect(heading.hasPrefix("### \(index + 1). "), "out of order: \(heading)")
        #expect(heading.contains(" — you") || heading.contains(" — the script"), "says nobody: \(heading)")
    }
    for needed in ["generate_keys -x", "Back up the private key now", "No custom domain", "Private vulnerability reporting",
                   "store-credentials", "sign_update -p notices.json", "--fallback-signing", "never with `--deep`",
                   "designated requirements", "Beta builds never update", "Test the update path before 1.0 is public",
                   "notability", "1.0.0 is build 2", "If it fails at the appcast", "strategy :sparkle, &:short_version"]
    {
        #expect(text.contains(needed), "RELEASING does not say \(needed)")
    }
}
