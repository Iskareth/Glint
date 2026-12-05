//  SBOMScriptTests.swift — `Tools/sbom.sh` (M7, lane R): the SPDX 2.3 SBOM a
//  release ships, and the pin check every build gets.
//
//  The app's Package.resolved lives in the generated, git-ignored project, so
//  a clean checkout resolves afresh; the pin check is what says it got the
//  revision ARCHITECTURE records. These tests give the script a resolved
//  build of their own — a Package.resolved, checkouts that are real git
//  repositories at known commits, a project.yml and an ARCHITECTURE.md — and
//  compare what it writes byte for byte, with `created` and the namespace
//  fixed. The script downloads, builds and signs nothing.

import Foundation
import Testing

private let script = ReleaseKit.url("Tools/sbom.sh")

/// Sparkle 2.10.0's binary target as its Package.swift declares it at the
/// tag (read 2026-10-20): the constants, the `\(tag)` in the URL.
private let sparkleChecksum = "17e28312b8e18ab7cdbbe09a6fb28cc55a5479ec6c371dbc07cdecd2a14fd959"
private let sparkleManifest = #"""
// swift-tools-version:5.5
import PackageDescription

let version = "2.10.0"
let tag = "2.10.0"
let checksum = "17e28312b8e18ab7cdbbe09a6fb28cc55a5479ec6c371dbc07cdecd2a14fd959"
let url = "https://github.com/sparkle-project/Sparkle/releases/download/\(tag)/Sparkle-for-Swift-Package-Manager.zip"

let package = Package(
    name: "Sparkle",
    platforms: [.macOS(.v12)],
    products: [.library(name: "Sparkle", targets: ["Sparkle"])],
    targets: [.binaryTarget(name: "Sparkle", url: url, checksum: checksum)]
)

"""#

/// A resolved build: the files the script reads, in a scratch folder.
private struct Build {
    let folder: URL
    var keyboardShortcuts = ""
    var sparkle = ""

    init() throws {
        folder = try ReleaseKit.scratch("sbom")
        try ReleaseKit.write("""
        // swift-tools-version:5.9
        import PackageDescription
        let package = Package(name: "KeyboardShortcuts", targets: [.target(name: "KeyboardShortcuts")])

        """, to: "checkouts/KeyboardShortcuts/Package.swift", in: folder)
        keyboardShortcuts = try ReleaseKit.commitAll(in: folder.appendingPathComponent("checkouts/KeyboardShortcuts"))
        try ReleaseKit.write(sparkleManifest, to: "checkouts/Sparkle/Package.swift", in: folder)
        sparkle = try ReleaseKit.commitAll(in: folder.appendingPathComponent("checkouts/Sparkle"))
        try writeResolved()
        try ReleaseKit.write("""
        packages:
          GlintCore:
            path: Packages/GlintCore
          KeyboardShortcuts:
            # MIT.
            url: https://github.com/sindresorhus/KeyboardShortcuts
            exactVersion: 3.1.0
          Sparkle:
            url: https://github.com/sparkle-project/Sparkle
            exactVersion: 2.10.0

        settings:
          base:
            MARKETING_VERSION: "1.0.0"

        """, to: "project.yml", in: folder)
        try writeArchitecture()
    }

    func writeResolved(extra: String = "", sparkleVersion: String = "2.10.0") throws {
        try ReleaseKit.write("""
        {
          "originHash" : "67c07ac2ccce72a4f97a53bac9aa4ae999f7d867f89c07f99235cc7ee752230d",
          "pins" : [
            {
              "identity" : "keyboardshortcuts",
              "kind" : "remoteSourceControl",
              "location" : "https://github.com/sindresorhus/KeyboardShortcuts",
              "state" : {
                "revision" : "\(keyboardShortcuts)",
                "version" : "3.1.0"
              }
            },
            {
              "identity" : "sparkle",
              "kind" : "remoteSourceControl",
              "location" : "https://github.com/sparkle-project/Sparkle",
              "state" : {
                "revision" : "\(sparkle)",
                "version" : "\(sparkleVersion)"
              }
            }\(extra)
          ],
          "version" : 3
        }

        """, to: "Package.resolved", in: folder)
    }

    func writeArchitecture(keyboardShortcuts recordedKS: String? = nil, sparkle recordedSparkle: String? = nil,
                           extraLine: String = "") throws
    {
        try ReleaseKit.write("""
        # Architecture

        | Package | Version | Resolved revision | Licence |
        |---|---|---|---|
        | `sindresorhus/KeyboardShortcuts` | 3.1.0 | `\(recordedKS ?? keyboardShortcuts)` | MIT |
        | `sparkle-project/Sparkle` | 2.10.0, a prebuilt binary (checksum `\(sparkleChecksum)`) | `\(recordedSparkle ?? sparkle)` | MIT and others |
        \(extraLine)

        """, to: "ARCHITECTURE.md", in: folder)
    }

    var out: URL { folder.appendingPathComponent("out/Glint.spdx.json") }

    func run(_ extra: [String] = []) throws -> ReleaseKit.Run {
        try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
        let arguments = ["--resolved", "Package.resolved", "--checkouts", "checkouts", "--project", "project.yml",
                         "--architecture", "ARCHITECTURE.md", "--revision", String(repeating: "a1", count: 20),
                         "--out", out.path] + extra
        return try ReleaseKit.bash(#"/bin/bash "$1" "${@:2}""#,
                                   in: folder, arguments: [script.path] + arguments,
                                   environment: ["SBOM_CREATED": "2026-11-02T12:00:00Z",
                                                 "SBOM_NAMESPACE": "https://github.com/Iskareth/glint/spdx/Glint-1.0.0-test"])
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }
}

@Test func theSBOMNamesGlintAndEveryResolvedPackage() throws {
    let build = try Build()
    defer { build.remove() }
    let run = try build.run()
    #expect(run.status == 0, "\(run.output)")
    let written = try String(contentsOf: build.out, encoding: .utf8)
    let glint = String(repeating: "a1", count: 20)
    #expect(written == """
    {
      "spdxVersion": "SPDX-2.3",
      "dataLicense": "CC0-1.0",
      "SPDXID": "SPDXRef-DOCUMENT",
      "name": "Glint-1.0.0",
      "documentNamespace": "https://github.com/Iskareth/glint/spdx/Glint-1.0.0-test",
      "creationInfo": {
        "created": "2026-11-02T12:00:00Z",
        "creators": [ "Tool: Glint Tools/sbom.sh" ]
      },
      "documentDescribes": [ "SPDXRef-Package-Glint" ],
      "packages": [
        {
          "SPDXID": "SPDXRef-Package-Glint",
          "name": "Glint",
          "versionInfo": "1.0.0",
          "primaryPackagePurpose": "APPLICATION",
          "downloadLocation": "git+https://github.com/Iskareth/glint@\(glint)",
          "filesAnalyzed": false,
          "licenseConcluded": "MIT",
          "licenseDeclared": "MIT",
          "copyrightText": "NOASSERTION",
          "externalRefs": [
            { "referenceCategory": "PACKAGE-MANAGER", "referenceType": "purl", "referenceLocator": "pkg:github/Iskareth/glint@v1.0.0" }
          ]
        },
        {
          "SPDXID": "SPDXRef-Package-KeyboardShortcuts",
          "name": "KeyboardShortcuts",
          "versionInfo": "3.1.0",
          "primaryPackagePurpose": "LIBRARY",
          "downloadLocation": "git+https://github.com/sindresorhus/KeyboardShortcuts@\(build.keyboardShortcuts)",
          "sourceInfo": "Built from source, from the resolved revision",
          "filesAnalyzed": false,
          "licenseConcluded": "MIT",
          "licenseDeclared": "MIT",
          "copyrightText": "NOASSERTION",
          "externalRefs": [
            { "referenceCategory": "PACKAGE-MANAGER", "referenceType": "purl", "referenceLocator": "pkg:swift/github.com/sindresorhus/KeyboardShortcuts@3.1.0" }
          ]
        },
        {
          "SPDXID": "SPDXRef-Package-Sparkle",
          "name": "Sparkle",
          "versionInfo": "2.10.0",
          "primaryPackagePurpose": "FRAMEWORK",
          "downloadLocation": "https://github.com/sparkle-project/Sparkle/releases/download/2.10.0/Sparkle-for-Swift-Package-Manager.zip",
          "checksums": [
            { "algorithm": "SHA256", "checksumValue": "\(sparkleChecksum)" }
          ],
          "sourceInfo": "A prebuilt binary: the SwiftPM binary target of git+https://github.com/sparkle-project/Sparkle@\(build.sparkle), whose manifest gives this URL and checksum",
          "filesAnalyzed": false,
          "licenseConcluded": "MIT AND BSD-2-Clause AND Zlib",
          "licenseDeclared": "MIT AND BSD-2-Clause AND Zlib",
          "copyrightText": "NOASSERTION",
          "externalRefs": [
            { "referenceCategory": "PACKAGE-MANAGER", "referenceType": "purl", "referenceLocator": "pkg:swift/github.com/sparkle-project/Sparkle@2.10.0" }
          ]
        }
      ],
      "relationships": [
        { "spdxElementId": "SPDXRef-DOCUMENT", "relationshipType": "DESCRIBES", "relatedSpdxElement": "SPDXRef-Package-Glint" },
        { "spdxElementId": "SPDXRef-Package-Glint", "relationshipType": "STATIC_LINK", "relatedSpdxElement": "SPDXRef-Package-KeyboardShortcuts" },
        { "spdxElementId": "SPDXRef-Package-Glint", "relationshipType": "DYNAMIC_LINK", "relatedSpdxElement": "SPDXRef-Package-Sparkle" }
      ]
    }

    """, "\(written)")
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: build.out)) as? [String: Any]
    #expect((json?["packages"] as? [Any])?.count == 3)
    // Byte for byte again: nothing in it but its inputs.
    let again = try build.run()
    #expect(again.status == 0)
    #expect(try String(contentsOf: build.out, encoding: .utf8) == written)
}

/// Each way a resolved build can differ from what was recorded fails the
/// check, says which package and how, and writes nothing.
@Test(arguments: ["architecture", "unrecorded", "twoRecorded", "projectPin", "checkout", "unknown", "branch",
                  "manifest"])
func aBuildThatIsNotTheRecordedPinsFails(_ scenario: String) throws {
    let build = try Build()
    defer { build.remove() }
    let other = String(repeating: "b2", count: 20)
    var expected = ""
    switch scenario {
    case "architecture":
        try build.writeArchitecture(sparkle: other)
        expected = "sparkle-project/Sparkle resolved to \(build.sparkle), and docs/ARCHITECTURE.md records \(other)"
    case "unrecorded":
        try ReleaseKit.write("# Architecture\n\nNothing recorded.\n", to: "ARCHITECTURE.md", in: build.folder)
        expected = "docs/ARCHITECTURE.md records no revision for sindresorhus/KeyboardShortcuts"
    case "twoRecorded":
        try build.writeArchitecture(extraLine: "Once `sindresorhus/KeyboardShortcuts` was at `\(other)`.")
        expected = "docs/ARCHITECTURE.md records more than one revision for sindresorhus/KeyboardShortcuts"
    case "projectPin":
        try build.writeResolved(sparkleVersion: "2.10.1")
        expected = "sparkle-project/Sparkle resolved to 2.10.1, and project.yml pins 2.10.0"
    case "checkout":
        try ReleaseKit.write("// later\n", to: "checkouts/Sparkle/Later.swift", in: build.folder)
        let later = try ReleaseKit.commitAll(in: build.folder.appendingPathComponent("checkouts/Sparkle"), message: "later")
        expected = "the checkout of Sparkle is at \(later), not the resolved \(build.sparkle)"
    case "unknown":
        try build.writeResolved(extra: """
        ,
            {
              "identity" : "swift-collections",
              "kind" : "remoteSourceControl",
              "location" : "https://github.com/apple/swift-collections",
              "state" : { "revision" : "\(other)", "version" : "1.1.0" }
            }
        """)
        expected = "docs/ARCHITECTURE.md records no revision for apple/swift-collections"
    case "branch":
        try build.writeResolved(extra: """
        ,
            {
              "identity" : "keyboardshortcuts2",
              "kind" : "remoteSourceControl",
              "location" : "https://github.com/sindresorhus/KeyboardShortcuts2",
              "state" : { "branch" : "main", "revision" : "\(other)" }
            }
        """)
        expected = "keyboardshortcuts2 is not pinned to an exact version and revision"
    case "manifest":
        try ReleaseKit.write(sparkleManifest.replacingOccurrences(of: "let checksum = \"\(sparkleChecksum)\"\n", with: ""),
                             to: "checkouts/Sparkle/Package.swift", in: build.folder)
        let changed = try ReleaseKit.commitAll(in: build.folder.appendingPathComponent("checkouts/Sparkle"))
        var moved = build
        moved.sparkle = changed
        try moved.writeResolved()
        try moved.writeArchitecture()
        expected = "Sparkle is a binary target whose URL and checksum its manifest does not say plainly"
    default: break
    }
    let run = try build.run()
    #expect(run.status == 1, "\(scenario): passed: \(run.output)")
    #expect(run.output.contains("sbom: \(expected)"), "\(scenario): “\(expected)” not said: \(run.output)")
    #expect(run.output.contains("no SBOM was written"), "\(scenario): \(run.output)")
    #expect(!FileManager.default.fileExists(atPath: build.out.path), "\(scenario): an SBOM was written")
}

/// A package the SBOM has no licence for is refused even when its pin is
/// recorded: the licence comes with its ARCHITECTURE row.
@Test func aPackageWithNoKnownLicenceIsRefused() throws {
    let build = try Build()
    defer { build.remove() }
    try ReleaseKit.write("// swift-tools-version:5.9\n", to: "checkouts/swift-collections/Package.swift", in: build.folder)
    let revision = try ReleaseKit.commitAll(in: build.folder.appendingPathComponent("checkouts/swift-collections"))
    try build.writeResolved(extra: """
    ,
        {
          "identity" : "swift-collections",
          "kind" : "remoteSourceControl",
          "location" : "https://github.com/apple/swift-collections",
          "state" : { "revision" : "\(revision)", "version" : "1.1.0" }
        }
    """)
    try build.writeArchitecture(extraLine: "| `apple/swift-collections` | 1.1.0 | `\(revision)` | Apache-2.0 |")
    var yml = try String(contentsOf: build.folder.appendingPathComponent("project.yml"), encoding: .utf8)
    yml = yml.replacingOccurrences(of: "\nsettings:", with: """
      Collections:
        url: https://github.com/apple/swift-collections
        exactVersion: 1.1.0

    settings:
    """)
    try ReleaseKit.write(yml, to: "project.yml", in: build.folder)
    let run = try build.run()
    #expect(run.status == 1, "\(run.output)")
    #expect(run.output.contains("sbom: no licence is known for swift-collections"), "\(run.output)")
    #expect(!run.output.contains("records no revision") && !run.output.contains("project.yml pins"), "\(run.output)")
}

@Test func theVersionIsProjectYMLsUnlessGiven() throws {
    let build = try Build()
    defer { build.remove() }
    let given = try build.run(["--version", "1.0.1"])
    #expect(given.status == 0, "\(given.output)")
    #expect(try String(contentsOf: build.out, encoding: .utf8).contains(#""name": "Glint-1.0.1""#))
    let usage = try ReleaseKit.bash(#"/bin/bash "$1" --out x"#, in: build.folder, arguments: [script.path])
    #expect(usage.status == 64, "\(usage.output)")
    let short = try build.run(["--revision", "abc123"])
    #expect(short.status == 1 && short.output.contains("not a full commit hash"), "\(short.output)")
}

// MARK: - The repository's own pins

/// Every remote package project.yml pins has its revision recorded in
/// ARCHITECTURE — the line that names its `owner/repo` — and a licence the
/// SBOM knows; otherwise the release's pin check, and CI's, fail.
@Test func everyPinnedPackageIsRecordedForThePinCheck() throws {
    let yml = try ReleaseKit.text("project.yml")
    let architecture = try ReleaseKit.text("docs/ARCHITECTURE.md")
    let sbom = try ReleaseKit.text("Tools/sbom.sh")
    let urls = yml.components(separatedBy: "\n").compactMap { line -> String? in
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("url: https://github.com/") else { return nil }
        return String(trimmed.dropFirst("url: ".count))
    }
    #expect(urls.contains("https://github.com/sindresorhus/KeyboardShortcuts"), "\(urls)")
    for url in urls {
        let path = String(url.dropFirst("https://github.com/".count))
        let lines = architecture.components(separatedBy: "\n").filter { $0.contains(path) }
        let revisions = Set(lines.flatMap { $0.matches(of: /(?:^|[^0-9a-f])([0-9a-f]{40})(?:[^0-9a-f]|$)/).map { String($0.1) } })
        #expect(revisions.count == 1, "ARCHITECTURE records \(revisions.count) revisions for \(path): \(revisions)")
        let identity = (path.components(separatedBy: "/").last ?? path).lowercased()
        #expect(sbom.contains("        \(identity)) printf '"), "sbom.sh knows no licence for \(identity)")
    }
}
