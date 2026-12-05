//  ThirdPartyNoticesTests.swift — About's notices name what Glint is built
//  with (M6a lane H).
//
//  The list is read from `project.yml`, the file that pins the packages: every
//  remote package there (`url:`) must have a notice, at its `exactVersion`,
//  and About lists nothing else. So a new dependency — Sparkle, in M7 — or a
//  bump of a pin without a new look at its licence goes red here. The local
//  packages' manifests are read too, so a remote package added there instead
//  cannot ship without its notice either. Sparkle's notice is held to its
//  `LICENSE` at the pinned revision word for word (M7).

import CryptoKit
import Foundation
import Testing
@testable import GlintUI

/// `Packages/GlintUI/Tests/GlintUITests/ThirdPartyNoticesTests.swift` → the
/// repository root.
private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

/// The `exactVersion:` under `packages:` › `name:` in `project.yml`.
private func pinnedVersion(of name: String) throws -> String? {
    let yml = try String(contentsOf: repository.appendingPathComponent("project.yml"), encoding: .utf8)
    let lines = yml.components(separatedBy: .newlines)
    guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "\(name):" }) else {
        return nil
    }
    let indent = lines[start].prefix { $0 == " " }.count
    for line in lines[(start + 1)...] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
        // The block ends at the next key no deeper than its own.
        if line.prefix(while: { $0 == " " }).count <= indent { break }
        if trimmed.hasPrefix("exactVersion:") {
            return trimmed.dropFirst("exactVersion:".count).trimmingCharacters(in: .whitespaces)
        }
    }
    return nil
}

/// A remote package `project.yml` links: its key under `packages:`, and the
/// `exactVersion:` it is pinned at (nil when it is not pinned exactly).
private struct LinkedPackage: Equatable {
    let name: String
    let version: String?
}

/// Every entry under `project.yml`'s top-level `packages:` that has a `url:`
/// — the remote packages; a `path:` entry is Glint's own.
private func remotePackages(inProjectYml yml: String) -> [LinkedPackage] {
    var found: [LinkedPackage] = []
    var inPackages = false
    var entry: (name: String, indent: Int, url: Bool, version: String?)?
    func close() {
        if let current = entry, current.url { found.append(LinkedPackage(name: current.name, version: current.version)) }
        entry = nil
    }
    for line in yml.components(separatedBy: .newlines) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
        let indent = line.prefix { $0 == " " }.count
        if indent == 0 {
            close()
            inPackages = trimmed == "packages:"
            continue
        }
        guard inPackages else { continue }
        if let current = entry, indent > current.indent {
            if trimmed.hasPrefix("url:") { entry?.url = true }
            if trimmed.hasPrefix("exactVersion:") {
                entry?.version = trimmed.dropFirst("exactVersion:".count).trimmingCharacters(in: .whitespaces)
            }
            continue
        }
        close()
        if trimmed.hasSuffix(":") { entry = (String(trimmed.dropLast()), indent, false, nil) }
    }
    close()
    return found
}

/// The remote packages a local package's manifest names, by the last part of
/// their URL: `.package(url: "https://github.com/o/Name.git", …)` → `Name`.
/// Comment lines are skipped — but not with `codeLines`, which cuts a line at
/// its first `//`, the URL's own.
private func remotePackages(inManifest manifest: String) -> [String] {
    manifest.components(separatedBy: .newlines).filter {
        !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
    }.flatMap { line -> [String] in
        line.components(separatedBy: ".package(url:").dropFirst().compactMap { rest in
            let quoted = rest.split(separator: "\"", omittingEmptySubsequences: false)
            guard quoted.count > 1, let last = quoted[1].split(separator: "/").last else { return nil }
            return last.hasSuffix(".git") ? String(last.dropLast(4)) : String(last)
        }
    }
}

@Test func keyboardShortcutsIsNamedWithItsPinnedVersion() throws {
    let pinned = try #require(try pinnedVersion(of: "KeyboardShortcuts"), "project.yml pins no KeyboardShortcuts")
    let notice = ThirdPartyNotices.keyboardShortcuts
    #expect(notice.name == "KeyboardShortcuts")
    #expect(notice.version == pinned, "About says \(notice.version); project.yml pins \(pinned)")
}

/// About lists every remote package Glint links, each at the version it is
/// pinned at, and nothing else (review of 2026-10-15, finding 3).
@Test func everyLinkedPackageHasItsNoticeAtItsPin() throws {
    let yml = try String(contentsOf: repository.appendingPathComponent("project.yml"), encoding: .utf8)
    let linked = remotePackages(inProjectYml: yml)
    #expect(linked.contains { $0.name == "KeyboardShortcuts" }, "project.yml was not read: \(linked)")
    let notices = ThirdPartyNotices.all
    #expect(notices.map(\.name).sorted() == linked.map(\.name).sorted(),
            "About lists \(notices.map(\.name)); project.yml links \(linked.map(\.name))")
    for package in linked {
        #expect(package.version != nil, "project.yml links \(package.name) without an exactVersion")
        let notice = notices.first { $0.name == package.name }
        #expect(notice?.version == package.version,
                "About says \(package.name) \(notice?.version ?? "nothing"); project.yml pins \(package.version ?? "nothing")")
    }
    // Glint's own packages link nothing remote that About does not name.
    let packages = repository.appendingPathComponent("Packages")
    let folders = try FileManager.default.contentsOfDirectory(atPath: packages.path).filter { $0.hasPrefix("Glint") }
    #expect(folders.count >= 4, "the packages were not found: \(folders)")
    for folder in folders {
        let manifest = packages.appendingPathComponent(folder).appendingPathComponent("Package.swift")
        guard let text = try? String(contentsOf: manifest, encoding: .utf8) else { continue }
        for name in remotePackages(inManifest: text) {
            #expect(notices.contains { $0.name == name }, "Packages/\(folder) links \(name), and About has no notice for it")
        }
    }
}

/// The MIT licence asks that its notice go with every copy: the licence's
/// title, the copyright line and both of its paragraphs, whole.
@Test func theMITNoticeIsWholeWithItsCopyrightLine() {
    let text = ThirdPartyNotices.keyboardShortcuts.text
    #expect(ThirdPartyNotices.keyboardShortcuts.licence == "MIT License")
    #expect(text.hasPrefix("MIT License\n\nCopyright (c) Sindre Sorhus <sindresorhus@gmail.com> (https://sindresorhus.com)\n\n"))
    #expect(text.contains("Permission is hereby granted, free of charge, to any person obtaining a copy of this "
            + "software and associated documentation files (the \"Software\"), to deal in the Software without "
            + "restriction,"))
    #expect(text.contains("The above copyright notice and this permission notice shall be included in all copies "
            + "or substantial portions of the Software."))
    #expect(text.hasSuffix("OR OTHER DEALINGS IN THE SOFTWARE."))
    // One line per paragraph, as the licence file has it: no line breaks
    // inside a sentence.
    #expect(text.components(separatedBy: "\n").filter { !$0.isEmpty }.count == 5)
}

/// The reader that checks the pin reads the file it names.
@Test func thePinReaderReadsProjectYml() throws {
    #expect(try pinnedVersion(of: "KeyboardShortcuts")?.split(separator: ".").count == 3)
    #expect(try pinnedVersion(of: "NoSuchPackage") == nil)
}

/// The two package readers see the remote packages and only those.
@Test func thePackageReadersFindTheRemoteOnes() {
    let yml = """
    name: Glint
    packages:
      GlintCore:
        path: Packages/GlintCore
      KeyboardShortcuts:
        # A comment.
        url: https://github.com/sindresorhus/KeyboardShortcuts
        exactVersion: 3.1.0
      Floating:
        url: https://example.com/Floating
        from: 1.0.0
    settings:
      url: not-a-package
    """
    #expect(remotePackages(inProjectYml: yml) == [
        LinkedPackage(name: "KeyboardShortcuts", version: "3.1.0"),
        LinkedPackage(name: "Floating", version: nil),
    ])
    let manifest = """
    // .package(url: "https://example.com/Commented", exact: "1.0.0"),
    dependencies: [.package(path: "../GlintCore"), .package(url: "https://github.com/o/Name.git", exact: "1.0.0")],
    """
    #expect(remotePackages(inManifest: manifest) == ["Name"])
}

// MARK: - Sparkle (M7)

/// Sparkle's notice is its `LICENSE` at 2.10.0 (revision `eef1a539…`), word
/// for word: the SHA-256 of the file's words, each run of white space read as
/// one space, measured on the pinned checkout
/// (`SourcePackages/checkouts/Sparkle/LICENSE`, the same bytes as the binary
/// artifact's own copy; the file itself hashes to `389a4e4e…`). The notice
/// keeps one line per paragraph where the file wraps at 80 columns, so only
/// white space may differ — a dropped clause, a dropped external licence or a
/// changed copyright line goes red.
@Test func theSparkleNoticeIsItsLicenceWordForWord() {
    let words = ThirdPartyNotices.sparkle.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let digest = SHA256.hash(data: Data(words.utf8)).map { String(format: "%02x", $0) }.joined()
    #expect(digest == "1a2f7476dd0a113b62f22fec97f4133583fcc9405722fd96b82a0a8b4a49ba6c",
            "Sparkle's notice is not its LICENSE at the pinned revision")
}

/// The whole file, the external licences included: Sparkle's binary carries
/// bsdiff, sais-lite, orlp/ed25519 and SUSignatureVerifier, and each licence
/// asks for its notice in every copy.
@Test func theSparkleNoticeCarriesEveryLicenceItLists() {
    let notice = ThirdPartyNotices.sparkle
    #expect(notice.name == "Sparkle")
    #expect(notice.licence == "MIT License and others")
    #expect(notice.text.hasPrefix("Copyright (c) 2006-2013 Andy Matuschak.\nCopyright (c) 2009-2013 Elgato Systems GmbH.\n"))
    for heading in ["EXTERNAL LICENSES", "from bsdiff 4.3", "from sais-lite (2010/08/07)",
                    "Portable C implementation of Ed25519, from https://github.com/orlp/ed25519",
                    "SUSignatureVerifier.m:", "Copyright 2003-2005 Colin Percival",
                    "Copyright (c) 2008-2010 Yuta Mori", "Copyright (c) 2015 Orson Peters",
                    "Copyright (c) 2011 Mark Hamlin."]
    {
        #expect(notice.text.contains(heading), "Sparkle's notice lacks `\(heading)`")
    }
    #expect(notice.text.hasSuffix("EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE."))
    // One line per paragraph, and nothing trailing a line: a wrapped line
    // would draw ragged in the pane.
    for line in notice.text.components(separatedBy: "\n") {
        #expect(line == line.trimmingCharacters(in: .whitespaces), "a line has white space at an end: \(line)")
    }
    #expect(!notice.text.contains("\n\n\n"))
}

/// The bill of materials names each licence by its SPDX expression: Sparkle's
/// MIT terms, bsdiff's and SUSignatureVerifier's BSD-2-Clause, sais-lite's
/// MIT and orlp/ed25519's zlib.
@Test func everyNoticeNamesItsSPDXExpression() {
    #expect(ThirdPartyNotices.keyboardShortcuts.spdx == "MIT")
    #expect(ThirdPartyNotices.sparkle.spdx == "MIT AND BSD-2-Clause AND Zlib")
    #expect(ThirdPartyNotices.all.map(\.name) == ["KeyboardShortcuts", "Sparkle"])
}

/// Sparkle is named with the version `project.yml` pins.
@Test func sparkleIsNamedWithItsPinnedVersion() throws {
    let pinned = try #require(try pinnedVersion(of: "Sparkle"), "project.yml pins no Sparkle")
    #expect(ThirdPartyNotices.sparkle.version == pinned,
            "About says \(ThirdPartyNotices.sparkle.version); project.yml pins \(pinned)")
}
