//  ReleaseScriptTests.swift — what `Tools/release.sh` says about the beta it
//  packages (M6b, C5; the lane review of 2026-10-19), and what the script as a
//  whole never does (M7, lane R).
//
//  Two things the M6b review found the script did not say:
//
//    · **Which build a DMG holds.** Its name is `Glint-<version>-<sha>.dmg`,
//      `-dirty` added when the tree is not that commit, and BETA.md tells
//      testers the name says exactly which build they have. The check
//      ignored untracked files, but every source folder is compiled whole —
//      project.yml takes `App/` and `Practice/` entire, SwiftPM every file
//      under `Sources/` — so a new file there went into the app under a
//      clean name. Ignored files are never in the build and never count.
//    · **That the build is debuggable.** Xcode adds
//      `com.apple.security.get-task-allow` when it signs with a development
//      identity — the beta's Apple Development one included — and
//      notarization refuses a binary that carries it. The script prints each
//      code item's entitlements and warns on that one.
//
//  The script is **sourced**, which defines its functions and stops before
//  it changes directory or builds anything — checked in its text before it
//  is ever sourced — with every tool it names pointed at a stand-in
//  (`ReleaseStubs`). The entitlement tests let the stand-in `codesign` read
//  for real, never sign, on copies of `/usr/bin/true` the test signed ad hoc,
//  which needs no keychain and raises no dialog.

import Foundation
import Testing

private let script = ReleaseKit.url("Tools/release.sh")

// MARK: - The DMG's name

@Test func theNameSaysDirtyForAnyChangeTheBuildWouldSee() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let repo = stubs.folder.appendingPathComponent("repo")
    try ReleaseKit.write("build/\n*.local.*\n", to: ".gitignore", in: repo)
    try ReleaseKit.write("let a = 1\n", to: "App/A.swift", in: repo)
    try ReleaseKit.commitAll(in: repo)

    func suffix() throws -> String {
        let run = try stubs.run("tree_suffix", script: script, in: repo)
        #expect(run.status == 0, "tree_suffix failed: \(run.output)")
        return run.output
    }

    #expect(try suffix() == "", "a clean tree was named dirty")

    // Ignored: never in the build, never in the name.
    try ReleaseKit.write("x", to: "build/Glint.dmg", in: repo)
    try ReleaseKit.write("x", to: "Tools/fixtures/claude-1.local.jsonl", in: repo)
    #expect(try suffix() == "", "an ignored file made the name dirty")

    // The review's case: a new source file, untracked, is compiled in.
    try ReleaseKit.write("let b = 2\n", to: "App/NewFeature.swift", in: repo)
    #expect(try suffix() == "-dirty", "an untracked source file left the name clean")
    try FileManager.default.removeItem(at: repo.appendingPathComponent("App/NewFeature.swift"))
    #expect(try suffix() == "")

    // A tracked change, as before.
    try ReleaseKit.write("let a = 3\n", to: "App/A.swift", in: repo)
    #expect(try suffix() == "-dirty", "a changed tracked file left the name clean")
}

// MARK: - Entitlements

/// A bundle around a copy of `/usr/bin/true`, signed ad hoc with
/// `entitlements` (none when nil).
private func standIn(_ name: String, entitlements: String?, in directory: URL) throws -> URL {
    let bundle = directory.appendingPathComponent("\(name).app")
    try ReleaseKit.writePlist(["CFBundleExecutable": name, "CFBundleIdentifier": "invalid.glint.tests.\(name)"],
                              to: bundle.appendingPathComponent("Contents/Info.plist"))
    let macOS = bundle.appendingPathComponent("Contents/MacOS")
    try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"),
                                     to: macOS.appendingPathComponent(name))
    var sign = #"/usr/bin/codesign --force --sign - "$1""#
    if let entitlements {
        try ReleaseKit.write("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>\(entitlements)</dict></plist>
        """, to: "\(name).entitlements", in: directory)
        sign = #"/usr/bin/codesign --force --sign - --entitlements "$2" "$1""#
    }
    let run = try ReleaseKit.bash(sign, in: directory,
                                  arguments: [bundle.path, directory.appendingPathComponent("\(name).entitlements").path])
    try #require(run.status == 0, "the stand-in was not signed: \(run.output)")
    return bundle
}

@Test func aDebuggableBundleIsPrintedAndWarnedAbout() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.respond("codesign-reads-for-real", with: "")
    let debuggable = try standIn("Debuggable", entitlements: """
    <key>com.apple.security.get-task-allow</key><true/>
    """, in: stubs.folder)
    let run = try stubs.run(#"entitlements "$PWD/Debuggable.app""#, script: script, in: stubs.folder)
    #expect(run.status == 0, "entitlements failed: \(run.output)")
    // `plutil -p` prints a true boolean as `1` up to macOS 15 and as `true`
    // on macOS 27 (measured 2026-11-16); either is the entitlement printed.
    // The warning below rests on `debuggable`, which reads plutil's JSON and
    // is the same on both.
    #expect(run.output.contains(#""com.apple.security.get-task-allow" => 1"#)
                || run.output.contains(#""com.apple.security.get-task-allow" => true"#),
            "the entitlements were not printed: \(run.output)")
    #expect(run.output.contains("warning: \(debuggable.lastPathComponent) is debuggable"),
            "no warning for get-task-allow: \(run.output)")
}

@Test func aBundleThatIsNotDebuggableGetsNoWarning() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.respond("codesign-reads-for-real", with: "")
    // None at all — `codesign` prints nothing — and the key present but
    // false: neither is debuggable, and an empty answer must not end the
    // script under `set -euo pipefail`.
    _ = try standIn("Plain", entitlements: nil, in: stubs.folder)
    _ = try standIn("Refused", entitlements: """
    <key>com.apple.security.get-task-allow</key><false/>
    """, in: stubs.folder)
    for name in ["Plain", "Refused"] {
        let run = try stubs.run(#"entitlements "$PWD/\#(name).app"; echo "after \#(name)""#,
                                script: script, in: stubs.folder)
        #expect(run.status == 0, "entitlements failed on \(name): \(run.output)")
        #expect(run.output.contains("after \(name)"), "the script stopped after \(name): \(run.output)")
        #expect(!run.output.contains("warning"), "\(name) was warned about: \(run.output)")
        #expect(run.output.contains("\(name).app"), "\(name)'s entitlements were not reported: \(run.output)")
    }
}

// MARK: - The beta, end to end

/// The beta on the stand-ins: built, verified, every code item's signing and
/// entitlements reported before anything is packaged — Sparkle's too, so the
/// first beta with Sparkle in it shows the list the public release checks
/// against a real bundle — packaged under the name `tree_suffix` gives, the
/// app inside the image verified, the build deleted.
@Test func theBetaReportsEveryCodeItemBeforePackaging() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.makeApp(version: "0.1.0", build: "1")
    let repo = try stubs.makeRepository()
    let sha = try ReleaseKit.bash("git rev-parse --short HEAD", in: repo).output
        .trimmingCharacters(in: .whitespacesAndNewlines)
    let run = try stubs.run("main", script: repo.appendingPathComponent("Tools/release.sh"), in: repo)
    #expect(run.status == 0, "the beta failed: \(run.output)")
    #expect(!stubs.calls.contains { $0.hasPrefix("TRIPWIRE") }, "a tool was called by name: \(stubs.calls)")
    #expect(run.output.contains("packaged: build/Glint-0.1.0-\(sha).dmg"), "\(run.output)")
    #expect(run.output.contains("not notarized"))

    let read = stubs.calls(to: "codesign").filter { $0.contains(" --entitlements ") }
        .map { $0.components(separatedBy: " --xml ").last ?? "" }
    let app = repo.appendingPathComponent("build/DerivedData/Build/Products/Release/Glint.app").path
    #expect(read == [app, "\(app)/Contents/Helpers/Glint Practice.app",
                     "\(app)/Contents/Frameworks/Sparkle.framework",
                     "\(app)/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate",
                     "\(app)/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app",
                     "\(app)/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Installer.xpc",
                     "\(app)/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc"],
            "the entitlements read: \(read)")
    #expect(run.output.contains("  Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc:"),
            "the nested code was not reported: \(run.output)")
    #expect(run.output.contains("  no other code"))
    let lastRead = try #require(stubs.calls.lastIndex { $0.contains(" --entitlements ") })
    let packaged = try #require(stubs.firstCall("hdiutil create"))
    #expect(lastRead < packaged, "the entitlements are reported after packaging")
    #expect(stubs.firstCall("xcodebuild build -scheme Glint -configuration Release -destination generic/platform=macOS") != nil)
    #expect(stubs.firstCall("xcrun") == nil && stubs.firstCall("spctl") == nil, "the beta notarized: \(stubs.calls)")
    #expect(!FileManager.default.fileExists(atPath: repo.appendingPathComponent("build/DerivedData").path))
}

/// A beta never updates, before and after the owner commits his key
/// (RELEASING step 5): the beta builds with `GLINT_SPARKLE_PUBLIC_KEY=` on
/// xcodebuild's command line, which overrides the Glint target's Release
/// value, so `SUPublicEDKey` is empty and `UpdatePolicy` refuses — and it
/// reads the built Info.plist to say so, packaging nothing that carries a
/// key. Only `--public` builds carry it. The scratch repository's
/// project.yml and the stand-in's bundle are keyed, as after step 5: a beta
/// built from that before this fix started Sparkle (the M7 review [1]).
@Test func theBetaCarriesNoUpdateKeyWhateverProjectYmlHolds() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.makeApp(version: "0.1.0", build: "1")
    let repo = try stubs.makeRepository()
    let yml = try String(contentsOf: repo.appendingPathComponent("project.yml"), encoding: .utf8)
    #expect(yml.contains("GLINT_SPARKLE_PUBLIC_KEY: \"\(ReleaseStubs.publicKey)\""), "the project is not keyed: \(yml)")
    let script = repo.appendingPathComponent("Tools/release.sh")
    let run = try stubs.run("main", script: script, in: repo)
    #expect(run.status == 0, "the beta failed: \(run.output)")
    let derived = repo.appendingPathComponent("build/DerivedData").path
    #expect(stubs.calls(to: "xcodebuild") == [
        "xcodebuild build -scheme Glint -configuration Release -destination generic/platform=macOS -derivedDataPath \(derived) -quiet GLINT_SPARKLE_PUBLIC_KEY=",
    ], "the beta's build: \(stubs.calls(to: "xcodebuild"))")
    // The line OWNER-CHECKS 360 tells the owner to look for.
    let said = "SUPublicEDKey: empty — the updater never starts in this build"
    #expect(run.output.contains("\n  \(said)\n"), "the beta does not say it has no key: \(run.output)")
    if ReleaseKit.has("docs/OWNER-CHECKS.md") { // a private working file until 1.0
        #expect(try ReleaseKit.text("docs/OWNER-CHECKS.md").contains("`\(said)`"), "OWNER-CHECKS no longer reads \(said)")
    }
    // What the image holds, as packaged.
    let packaged = stubs.folder.appendingPathComponent("image-contents/Glint.app/Contents/Info.plist")
    let info = try #require(NSDictionary(contentsOf: packaged) as? [String: Any], "nothing was packaged")
    #expect(info["SUPublicEDKey"] as? String == "", "the beta carries \(info["SUPublicEDKey"] ?? "nothing")")

    // A build that kept the project's key is never packaged.
    try ReleaseKit.write("", to: "calls.log", in: stubs.folder)
    try stubs.respond("xcodebuild-ignores-overrides", with: "")
    let keyed = try stubs.run("main", script: script, in: repo)
    #expect(keyed.status == 1, "a beta with the key passed: \(keyed.output)")
    #expect(keyed.output.contains("release: the beta's Info.plist carries the update key \(ReleaseStubs.publicKey)"),
            "\(keyed.output)")
    #expect(stubs.firstCall("hdiutil") == nil, "a keyed beta was packaged: \(stubs.calls)")
}

/// Before Sparkle is in (M6b's bundle), its items are "not in this build",
/// and the beta still packages.
@Test func theBetaWithoutSparkleSaysSo() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.makeApp(sparkle: false)
    let repo = try stubs.makeRepository()
    let run = try stubs.run("main", script: repo.appendingPathComponent("Tools/release.sh"), in: repo)
    #expect(run.status == 0, "\(run.output)")
    #expect(run.output.contains("  Contents/Frameworks/Sparkle.framework: not in this build"), "\(run.output)")
    #expect(stubs.calls(to: "codesign").filter { $0.contains(" --entitlements ") }.count == 2)
}

// MARK: - What the script never does

/// Read whole, comments included: none of these is ever in the script.
@Test func theScriptNeverHandlesACredentialOrPublishes() throws {
    let text = try String(contentsOf: script, encoding: .utf8)
    let forbidden: [(String, Regex<Substring>)] = [
        ("store-credentials", /store-credentials/),
        ("security add-", /security add-/),
        ("find-generic-password", /find-generic-password/),
        ("find-internet-password", /find-internet-password/),
        ("a -w read", /(?:^|\s)-w(?:\s|$)/),
        ("spctl --add", /spctl --add/),
        ("--master", /--master/),
        ("git push", /git push/),
        ("git tag", /git tag/),
        ("gh", /(?:^|[^A-Za-z0-9_-])gh\s/),
        ("generate_keys", /generate_keys/),
        ("sign_update", /sign_update/),
    ]
    for (name, pattern) in forbidden {
        let lines = text.components(separatedBy: "\n").enumerated().filter { $0.element.contains(pattern) }
        #expect(lines.isEmpty, "release.sh contains \(name): \(lines.map { "\($0.offset + 1): \($0.element)" })")
    }
    // Named in its comments as what it never does, so held in its code only.
    let code = text.withoutShellComments
    for (name, pattern) in [("osascript", /osascript/), ("open", /(?:^|[;&|(])\s*open\s/),
                            ("create-dmg", /create-dmg/), ("allowProvisioningUpdates", /allowProvisioningUpdates/)]
    {
        let lines = code.components(separatedBy: "\n").filter { $0.contains(pattern) }
        #expect(lines.isEmpty, "release.sh runs \(name): \(lines)")
    }
}

/// Each dangerous tool only ever does the one thing the release asks of it.
@Test func eachToolIsAskedForOneThingOnly() throws {
    let code = try String(contentsOf: script, encoding: .utf8).withoutShellComments
    func uses(_ variable: String) -> [String] {
        code.components(separatedBy: "\"$\(variable)\"").dropFirst().map { String($0.prefix(60)) }
    }
    #expect(!uses("SECURITY").isEmpty)
    for use in uses("SECURITY") {
        #expect(use.hasPrefix(" find-identity -v -p codesigning"), "security is asked for: \(use)")
    }
    #expect(uses("SPCTL").count == 2)
    for use in uses("SPCTL") {
        #expect(use.hasPrefix(" --assess --type "), "spctl is asked for: \(use)")
    }
    for use in uses("XCRUN") {
        #expect(use.hasPrefix(" notarytool submit ") || use.hasPrefix(" stapler staple ")
            || use.hasPrefix(" stapler validate "), "xcrun is asked for: \(use)")
    }
    for line in code.components(separatedBy: "\n") where line.contains("\"$CODESIGN\"") {
        let signs = line.contains(" -s ") || line.contains(" --sign ") || line.contains(" -f ")
        if signs {
            #expect(!line.contains("--deep"), "signing with --deep: \(line)")
            #expect(line.contains("--timestamp"), "a signature with no secure timestamp: \(line)")
        }
    }
    // No tool by its bare name where a variable stands for it.
    for name in ["codesign", "xcrun", "security", "spctl", "hdiutil", "xcodebuild", "xcodegen", "notarytool",
                 "stapler", "lipo", "ditto", "plutil", "shasum", "PlistBuddy"]
    {
        let bare = code.components(separatedBy: "\n").filter { line in
            line.trimmingCharacters(in: .whitespaces).hasPrefix("\(name) ")
                || line.contains("| \(name) ") || line.contains("$(\(name) ") || line.contains("|| \(name) ")
                || line.contains("&& \(name) ") || line.contains("; \(name) ")
        }
        #expect(bare.isEmpty, "\(name) is called by name: \(bare)")
    }
}

/// The releases `--public` refuses name a RELEASING step that exists.
@Test(.enabled(if: ReleaseKit.has("docs/RELEASING.md"), ReleaseKit.privateFile))
func everyStepARefusalNamesIsInReleasing() throws {
    let text = try String(contentsOf: script, encoding: .utf8)
    let releasing = try ReleaseKit.text("docs/RELEASING.md")
    let headings = Set(releasing.components(separatedBy: "\n").compactMap { line -> Int? in
        guard line.hasPrefix("### ") else { return nil }
        let number = line.dropFirst(4).prefix { $0.isNumber }
        return line.dropFirst(4 + number.count).hasPrefix(". ") ? Int(number) : nil
    })
    var named = Set<Int>()
    for match in text.matches(of: /RELEASING(?:\.md)? steps? ([0-9]+)(?: and ([0-9]+))?/) {
        if let step = Int(match.1) { named.insert(step) }
        if let other = match.2, let step = Int(other) { named.insert(step) }
    }
    #expect(named.count >= 6, "release.sh names \(named.sorted())")
    #expect(named.isSubset(of: headings), "release.sh names steps RELEASING lacks: \(named.subtracting(headings).sorted())")
}
