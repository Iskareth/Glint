//  ReleasePublicTests.swift — `Tools/release.sh --public` (M7, lane R), step
//  by step and end to end, on the stand-ins of `ReleaseStubs.swift`.
//
//  `--public` is never run for real by an agent or a test: it signs with the
//  owner's Developer ID, uploads to Apple's notary service and reads his
//  EdDSA key. Each function is called with the script sourced and every tool
//  it names pointed at a stand-in, after a guard that refuses to call
//  anything otherwise.

import Foundation
import Testing

private let script = ReleaseKit.url("Tools/release.sh")

/// `call` with release.sh sourced and its paths set to `directory`.
private func sourced(_ call: String, _ stubs: ReleaseStubs, in directory: URL? = nil,
                     environment: [String: String] = ReleaseStubs.releaseEnvironment) throws -> ReleaseKit.Run
{
    let folder = directory ?? stubs.folder
    return try stubs.run(#"set_paths "$PWD"; "# + call, script: script, in: folder, environment: environment)
}

// MARK: - The guard

/// The guard is what keeps a test from reaching a real tool: pointed at one,
/// it stops before the call.
@Test func theGuardRefusesARealTool() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let text = try String(contentsOf: script, encoding: .utf8)
    let variables = ReleaseStubs.toolVariables(in: text)
    #expect(Set(ReleaseStubs.mustBeVariables).isSubset(of: variables), "\(variables)")
    let run = try stubs.run("echo called", script: script, in: stubs.folder)
    #expect(run.status == 0 && run.output == "called\n", "the guard refused the stand-ins: \(run.output)")
    // The script defaults each variable to the real tool: one the test
    // does not point at a stand-in must stop everything.
    for (variable, real) in [("CODESIGN", "codesign"), ("XCRUN", "/usr/bin/xcrun"), ("SECURITY", "security")] {
        let escaped = try ReleaseKit.bash(#"""
        source "$2" >/dev/null
        STUB_VARIABLES="$3" STUB_BIN="$1"
        """# + "\n\(variable)=\(real)\n" + ReleaseStubs.guardSnippet + "\necho REACHED\n",
                                          in: stubs.folder, arguments: [stubs.bin.path, script.path, variable])
        #expect(escaped.status == 99, "the guard let a real \(variable) through: \(escaped.output)")
        #expect(!escaped.output.contains("REACHED"))
    }
    // A link in the stand-ins' folder that leads to a real tool.
    try FileManager.default.createSymbolicLink(at: stubs.bin.appendingPathComponent("linked"),
                                               withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
    let linked = try ReleaseKit.bash(#"""
    source "$2" >/dev/null
    STUB_VARIABLES=SPCTL STUB_BIN="$1" SPCTL="$1/linked"
    """# + "\n" + ReleaseStubs.guardSnippet + "\necho REACHED\n",
                                     in: stubs.folder, arguments: [stubs.bin.path, script.path])
    #expect(linked.status == 99 && !linked.output.contains("REACHED"), "\(linked.output)")
}

// MARK: - Refusals before building

@Test func aReleaseTheOwnerPreparedPassesThePreflight() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let repo = try stubs.makeRepository()
    let run = try sourced(#"public_preflight; echo "passed $RELEASE_VERSION $RELEASE_BUILD $IDENTITY""#, stubs, in: repo)
    #expect(run.status == 0, "a prepared release was refused: \(run.output)")
    #expect(run.output.contains("passed 1.0.0 2 89ABCDEF0123456789ABCDEF0123456789ABCDEF"), "\(run.output)")
    #expect(run.output.contains("signing as Developer ID Application: Glint Tests (\(ReleaseStubs.team))"))
    #expect(stubs.calls.allSatisfy { $0.hasPrefix("security find-identity") }, "the preflight ran \(stubs.calls)")
}

/// One refusal per thing missing, each a sentence naming its RELEASING
/// step, exit 2, and nothing built or sent.
@Test(arguments: [
    ("dirty", "the tree is not clean", "step 7"),
    ("version", #"MARKETING_VERSION is "1.0""#, "step 7"),
    ("build", #"CURRENT_PROJECT_VERSION is "2a""#, "step 7"),
    ("notAbove", "CURRENT_PROJECT_VERSION 2 is not above 2", "step 7"),
    ("noAppcast", "there is no build/appcast/appcast.xml", "step 8"),
    ("badAppcast", #"not a whole number ("1.0")"#, "step 8"),
    ("noNotes", "has no section \"## [1.0.0]\"", "step 7"),
    ("link", "has a link or a URL", "step 7"),
    // CHANGELOG's own heading today: a release built from it would be
    // tagged at a commit still saying Unreleased (the M7 review [7]).
    ("unreleased", ###"heading for 1.0.0 is "## [1.0.0] - Unreleased", not "## [1.0.0] - YYYY-MM-DD""###, "step 7"),
    // An earlier release's image left in build/appcast/: generate_appcast would
    // give its item this release's download address (the M7 review [8]).
    ("olderImage", "build/appcast/ holds Glint-1.0.0.dmg besides the published appcast.xml", "step 8"),
    ("team", "GLINT_RELEASE_TEAM is not set", "step 2"),
    ("identity", "no Developer ID Application identity of team ABCDE12345", "step 2"),
    ("twoIdentities", "2 Developer ID Application identities of team ABCDE12345", "step 2"),
    ("profile", "GLINT_NOTARY_PROFILE does not name", "step 3"),
    ("noKey", "must set GLINT_SPARKLE_PUBLIC_KEY exactly once", "step 5"),
    ("emptyKey", "GLINT_SPARKLE_PUBLIC_KEY is empty", "steps 4 and 5"),
    ("shortKey", "does not decode to the 32 bytes", "steps 4 and 5"),
])
func aReleaseMissingSomethingIsRefusedBeforeBuilding(_ arguments: (String, String, String)) throws {
    let (scenario, sentence, releasingStep) = arguments
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let version = scenario == "noAppcast" || scenario == "olderImage" ? "1.0.1" : scenario == "version" ? "1.0" : "1.0.0"
    let build = scenario == "build" ? "2a" : scenario == "olderImage" ? "3" : "2"
    var changelog = ReleaseStubs.changelog(version: version)
    if scenario == "noNotes" { changelog = ReleaseStubs.changelog(version: "0.9.9") }
    if scenario == "link" { changelog = changelog.replacingOccurrences(of: "Press `Return`",
                                                                     with: "See [the docs](https://x.invalid)") }
    if scenario == "unreleased" { changelog = changelog.replacingOccurrences(of: "## [1.0.0] - 2026-10-02",
                                                                           with: "## [1.0.0] - Unreleased") }
    let repo = try stubs.makeRepository(version: version, build: build, changelog: changelog)
    if scenario == "dirty" { try ReleaseKit.write("let x = 1\n", to: "App/New.swift", in: repo) }
    var yml = ReleaseStubs.projectYML(version: version, build: build)
    switch scenario {
    case "noKey": yml = yml.replacingOccurrences(of: "GLINT_SPARKLE_PUBLIC_KEY", with: "OTHER_SETTING")
    case "emptyKey": yml = ReleaseStubs.projectYML(version: version, build: build, key: "")
    case "shortKey": yml = ReleaseStubs.projectYML(version: version, build: build,
                                                   key: Data(repeating: 7, count: 31).base64EncodedString())
    default: break
    }
    try ReleaseKit.write(yml, to: "project.yml", in: repo)
    if scenario != "dirty" { try ReleaseKit.commitAll(in: repo, message: "the release") }
    var environment = ReleaseStubs.releaseEnvironment
    if scenario == "team" { environment["GLINT_RELEASE_TEAM"] = "abc" }
    if scenario == "profile" { environment["GLINT_NOTARY_PROFILE"] = "" }
    if scenario == "identity" {
        try stubs.respond("identities", with: """
          1) 0123456789ABCDEF0123456789ABCDEF01234567 "Apple Development: tests@glint.invalid (ZZZZZZZZZZ)"
          2) 89ABCDEF0123456789ABCDEF0123456789ABCDEF "Developer ID Application: Someone Else (ZZZZZZZZZZ)"
             2 valid identities found

        """)
    }
    if scenario == "twoIdentities" {
        try stubs.respond("identities", with: """
          1) 0123456789ABCDEF0123456789ABCDEF01234567 "Developer ID Application: Glint Tests (ABCDE12345)"
          2) 89ABCDEF0123456789ABCDEF0123456789ABCDEF "Developer ID Application: Glint Tests (ABCDE12345)"
             2 valid identities found

        """)
    }
    if scenario == "notAbove" || scenario == "badAppcast" {
        let listed = scenario == "notAbove" ? "2" : "1.0"
        try ReleaseKit.write("""
        <rss><channel><item><sparkle:version>1</sparkle:version></item>
        <item><enclosure sparkle:version="\(listed)" url="x"/></item></channel></rss>
        """, to: "build/appcast/appcast.xml", in: repo)
    }
    if scenario == "olderImage" {
        // 1.0.0 published, and its image and notes still beside the feed.
        try ReleaseKit.write("<rss><channel><item><sparkle:version>2</sparkle:version></item></channel></rss>\n",
                             to: "build/appcast/appcast.xml", in: repo)
        try ReleaseKit.write("an image", to: "build/appcast/Glint-1.0.0.dmg", in: repo)
        try ReleaseKit.write("Added", to: "build/appcast/Glint-1.0.0.txt", in: repo)
    }
    let run = try sourced("public_preflight; echo passed", stubs, in: repo, environment: environment)
    #expect(run.status == 2, "\(scenario): not refused: \(run.output)")
    #expect(!run.output.contains("passed"))
    let refusal = run.output.components(separatedBy: "\n").first { $0.contains(sentence) }
    #expect(refusal != nil, "\(scenario): no refusal saying “\(sentence)”: \(run.output)")
    if let refusal {
        #expect(refusal.hasPrefix("release: refused: "), "\(refusal)")
        #expect(refusal.contains("(docs/RELEASING.md \(releasingStep)"), "\(scenario): names no step: \(refusal)")
    }
    #expect(run.output.contains("nothing was built"))
    #expect(stubs.calls.allSatisfy { $0.hasPrefix("security find-identity") }, "\(scenario): \(stubs.calls)")
}

/// Everything wrong is said at once, not one refusal per run.
@Test func everyRefusalIsSaidAtOnce() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let repo = try stubs.makeRepository()
    try ReleaseKit.write("x", to: "App/New.swift", in: repo)
    let run = try sourced("public_preflight", stubs, in: repo, environment: [:])
    #expect(run.status == 2)
    let refusals = run.output.components(separatedBy: "\n").filter { $0.hasPrefix("release: refused: ") }
    #expect(refusals.count == 3, "the tree, the team and the profile: \(refusals)")
    #expect(run.output.contains("3 refusal(s)"))
}

// MARK: - The pieces the refusals use

@Test func theHighestBuildAnAppcastListsIsFound() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try ReleaseKit.write("""
    <rss><channel>
    <item><sparkle:version>7</sparkle:version><sparkle:shortVersionString>1.0.5</sparkle:shortVersionString></item>
    <item><sparkle:version> 12 </sparkle:version></item>
    <item><enclosure url="x" sparkle:version="9" /></item>
    </channel></rss>
    """, to: "appcast.xml", in: stubs.folder)
    try ReleaseKit.write("<rss><channel></channel></rss>", to: "empty.xml", in: stubs.folder)
    try ReleaseKit.write("<item><sparkle:version>1.0.1</sparkle:version></item>", to: "dotted.xml", in: stubs.folder)
    let run = try sourced(#"""
    highest_appcast_version appcast.xml; highest_appcast_version empty.xml
    highest_appcast_version dotted.xml || echo "refused $?"
    """#, stubs)
    #expect(run.output == "12\n0\n1.0.1\nrefused 1\n", "\(run.output)")
}

/// build/appcast/ holds the published feed and nothing generate_appcast
/// reads as an update. Sparkle 2.10.0's generate_appcast gives every archive
/// in the folder the one `--download-url-prefix` (`Appcast.swift`) and
/// rewrites the published item of each it finds (`FeedXML.swift`), so an
/// earlier release's image left there turns its item's address into this
/// release's, where that image is not (the M7 review [8]). What it reads as
/// an update is `Unarchive.swift`'s list: a file not starting with `.` whose
/// extension is one of these; notes, hidden files and folders it reads as
/// none.
@Test func onlyThePublishedFeedMayWaitInTheAppcastFolder() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let folder = stubs.folder.appendingPathComponent("build/appcast")
    func refusals() throws -> String {
        try sourced(#"REFUSALS=0; check_appcast_folder; echo "refusals $REFUSALS""#, stubs).output
    }
    #expect(try refusals() == "refusals 0\n", "no folder at all")
    try ReleaseKit.write("<rss/>", to: "build/appcast/appcast.xml", in: stubs.folder)
    try ReleaseKit.write("notes", to: "build/appcast/Glint-1.0.0.txt", in: stubs.folder)
    try ReleaseKit.write("", to: "build/appcast/.DS_Store", in: stubs.folder)
    // AppleDouble, as a copy from another volume leaves it: hidden, skipped.
    try ReleaseKit.write("", to: "build/appcast/._Glint-1.0.0.dmg", in: stubs.folder)
    try ReleaseKit.write("", to: "build/appcast/old_updates/Glint-0.9.0.dmg", in: stubs.folder)
    try ReleaseKit.write("", to: "build/appcast/Glint3-2.delta", in: stubs.folder)
    #expect(try refusals() == "refusals 0\n", "the feed, notes, a hidden file, a folder and a delta are not updates")
    for archive in ["Glint-1.0.0.dmg", "Glint-1.0.0.zip", "Glint.tar.gz", "Glint.tbz", "Glint.aar", "Glint.yaa", "Glint.lzma"] {
        try ReleaseKit.write("x", to: "build/appcast/\(archive)", in: stubs.folder)
        let output = try refusals()
        #expect(output.hasSuffix("refusals 1\n"), "\(archive) was let through: \(output)")
        #expect(output.contains("release: refused: build/appcast/ holds \(archive) besides the published appcast.xml"),
                "\(archive): \(output)")
        #expect(output.contains("(docs/RELEASING.md step 8)"), "\(output)")
        try FileManager.default.removeItem(at: folder.appendingPathComponent(archive))
    }
    // Two at once are named in the one refusal.
    try ReleaseKit.write("x", to: "build/appcast/Glint-0.9.0.dmg", in: stubs.folder)
    try ReleaseKit.write("x", to: "build/appcast/Glint-1.0.0.dmg", in: stubs.folder)
    let two = try refusals()
    #expect(two.contains("holds Glint-0.9.0.dmg and Glint-1.0.0.dmg besides") && two.hasSuffix("refusals 1\n"), "\(two)")
}

@Test func theReleaseNotesAreChangelogsSectionAsPlainText() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try ReleaseKit.write(ReleaseStubs.changelog(version: "1.0.0") + """
    ## [1.0.0-beta] - 2026-10-01

    - Not this one.

    """, to: "CHANGELOG.md", in: stubs.folder)
    let run = try sourced(#"""
    release_notes 1.0.0 CHANGELOG.md; echo "--"; release_notes 1.0 CHANGELOG.md || echo "none $?"
    release_notes 2.0.0 CHANGELOG.md || echo "none $?"
    """#, stubs)
    // One line per list item: CHANGELOG wraps at about 100 columns, and
    // Sparkle's plain-text view keeps every newline and wraps again at its
    // own width, so a kept wrap breaks the item mid-sentence (the M7
    // review [33]).
    #expect(run.output == """
    Added

    - Select text in any app and a spark appears beside it. Click it, and a prompt opens next to the text.
    - Press Return to put the answer back.
    --
    none 1
    none 1

    """, "\(run.output)")

    // And one line per paragraph, a wrapped line's trailing spaces not
    // doubled; a heading stays on its own line, even with no blank line
    // around it.
    try ReleaseKit.write("""
    # Changelog

    ## [2.0.0] - 2026-12-01

    The second\u{20}\u{20}
    release, in **two** lines.
    ### Fixed
    - One
      fix,
         indented twice.

    - Two.

    ## [1.0.0] - 2026-11-02

    - Not this one.

    """, to: "CHANGELOG.md", in: stubs.folder)
    let joined = try sourced("release_notes 2.0.0 CHANGELOG.md", stubs)
    #expect(joined.output == """
    The second release, in two lines.
    Fixed
    - One fix, indented twice.

    - Two.

    """, "\(joined.output)")
}

/// The real CHANGELOG's newest section, as the update window would show it:
/// one line per paragraph and per item, no line starting with white space,
/// and not a word lost or added by the joining.
@Test func theRealChangelogsNotesAreOneLinePerParagraphAndItem() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let changelog = try ReleaseKit.text("CHANGELOG.md")
    let lines = changelog.components(separatedBy: "\n")
    let heading = try #require(lines.firstIndex { $0.wholeMatch(of: /## \[[0-9]+\.[0-9]+\.[0-9]+\].*/) != nil },
                               "CHANGELOG has no version section")
    let version = String(lines[heading].dropFirst(4).prefix { $0 != "]" })
    let section = lines[(heading + 1)...].prefix { !$0.hasPrefix("## ") }
    #expect(section.contains { $0.hasPrefix("  ") }, "the section has no wrapped line, so this test holds nothing")
    // And no line in it is one the notes cannot keep (the M7 review, round 2).
    let run = try sourced(#"""
    ROOT="\#(ReleaseKit.root.path)"; release_notes "\#(version)" "$ROOT/CHANGELOG.md"
    echo "== $?"; unkept_lines "\#(version)" "$ROOT/CHANGELOG.md"
    """#, stubs)
    let parts = run.output.components(separatedBy: "== ")
    #expect(parts.count == 2 && parts.last == "0\n", "no notes, or a line they cannot keep: \(run.output)")
    let notes = parts[0].components(separatedBy: "\n").dropLast()
    #expect(notes.count > 10, "the notes were not read: \(run.output)")
    for (index, line) in notes.enumerated() where !line.isEmpty {
        #expect(line.first?.isWhitespace == false, "a line starts with white space: “\(line)”")
        // A line that is not an item starts a paragraph or is a heading:
        // after a blank line, or first.
        if !line.hasPrefix("- ") {
            #expect(index == 0 || notes[index - 1].isEmpty, "a paragraph continues on a line of its own: “\(line)”")
        }
    }
    func words(_ text: some Sequence<String>) -> [String] {
        text.joined(separator: " ").replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            .split(whereSeparator: \.isWhitespace).map(String.init).filter { $0.first != "#" }
    }
    #expect(words(notes) == words(section), "the joining changed the words")
}

/// A release is built and tagged from a commit whose CHANGELOG heading names
/// its date, `## [x.y.z] - YYYY-MM-DD` (RELEASING step 7): the heading line is
/// skipped from the notes, so nothing else would notice one still saying
/// `Unreleased`, and dating it after the build moves the tag off the commit
/// the SBOM records (the M7 review [7]). And the date is a day the calendar
/// has, not one after today: the shape alone took 2026-02-31, 0000-01-01
/// and 9999-12-31 (the M7 review, round 2).
@Test func onlyADatedHeadingIsARelease() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let shape = "heading for 1.0.0 is \"", dated = "heading for 1.0.0 is dated "
    let calendar = "a day the calendar does not have"
    // Each heading, and nil if it dates a release, else what its refusal says.
    let headings: [(String, String?)] = [
        ("## [1.0.0] - 2026-10-02", nil),
        ("## [1.0.0] - 2026-01-31", nil),
        ("## [1.0.0] - 2024-02-29", nil),
        ("## [1.0.0] - Unreleased", shape),
        ("## [1.0.0]", shape),
        ("## [1.0.0]-2026-10-02", shape),
        ("## [1.0.0] - 2026-10-02 (the first)", shape),
        ("## [1.0.0] - 26-10-02", shape),
        ("## [1.0.0] - 2026-13-02", shape),
        ("## [1.0.0] - 2026-10-32", shape),
        ("## [1.0.0] - 2026-10-00", shape),
        // BSD date reads 2026-02-31 as 3 March, and no year 0 at all.
        ("## [1.0.0] - 2026-02-31", "\(dated)2026-02-31, \(calendar)"),
        ("## [1.0.0] - 2025-02-29", "\(dated)2025-02-29, \(calendar)"),
        ("## [1.0.0] - 2026-04-31", "\(dated)2026-04-31, \(calendar)"),
        ("## [1.0.0] - 0000-01-01", "\(dated)0000-01-01, \(calendar)"),
        ("## [1.0.0] - 9999-12-31", "\(dated)9999-12-31, after today ("),
    ]
    for (index, (heading, _)) in headings.enumerated() {
        try ReleaseKit.write("# Changelog\n\n\(heading)\n\n- Something.\n", to: "case-\(index)/CHANGELOG.md",
                             in: stubs.folder)
    }
    // Today and a week from now, as the script's own clock reads them; one
    // run for every case.
    let run = try sourced(#"""
    mkdir -p case-today case-later
    printf '# Changelog\n\n## [1.0.0] - %s\n\n- Something.\n' "$(date +%Y-%m-%d)" >case-today/CHANGELOG.md
    printf '# Changelog\n\n## [1.0.0] - %s\n\n- Something.\n' "$(date -v+7d +%Y-%m-%d)" >case-later/CHANGELOG.md
    RELEASE_VERSION=1.0.0
    for name in $(seq 0 \#(headings.count - 1)) today later; do
        echo "== $name"; ROOT="$PWD/case-$name"; REFUSALS=0; check_release_notes; echo "refusals $REFUSALS"
    done
    """#, stubs)
    var said: [String: String] = [:]
    for block in run.output.components(separatedBy: "== ").dropFirst() {
        let name = String(block.prefix { $0 != "\n" })
        said[name] = String(block.dropFirst(name.count + 1))
    }
    #expect(said.count == headings.count + 2, "\(run.output)")
    let cases: [(String, String, String?)] = headings.enumerated().map { ("\($0.offset)", $0.element.0, $0.element.1) }
        + [("today", "today", nil), ("later", "a week from now", dated)]
    for (name, heading, refusal) in cases {
        let output = said[name] ?? ""
        if let refusal {
            #expect(output.hasSuffix("refusals 1\n"), "\(heading) was taken: \(output)")
            #expect(output.hasPrefix("release: refused: CHANGELOG.md's \(refusal)"), "\(heading): \(output)")
            #expect(output.contains("(docs/RELEASING.md step 7)"), "\(heading): \(output)")
            if refusal == shape {
                #expect(output.contains("\(shape)\(heading)\", not \"## [1.0.0] - YYYY-MM-DD\""), "\(output)")
            }
        } else {
            #expect(output == "refusals 0\n", "\(heading) was refused: \(output)")
        }
    }
    #expect(said["later"]?.contains(", after today (") == true, "\(said["later"] ?? "")")
}

/// The notes keep paragraphs, headings and top-level `- ` items, each with
/// its wrapped lines; anything else release_notes would run into the line
/// before it, without a word — a `*`, `+` or numbered item, a nested one, a
/// code fence, a quote, a table, a rule or an HTML tag — so `--public`
/// refuses the section, naming the line (the M7 review, round 2).
@Test func whatThePlainTextNotesCannotKeepIsRefused() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let kept = [
        "- An item\n  wrapped once,\n     and twice.",
        "A paragraph\nwrapped.\n\nAnd a second.",
        "### Fixed\n\n- One.\n- Two.",
        "*Note*: a paragraph opening in emphasis.",
        "**Bold** at the start, and `code`.",
        "2 fixes, and a number opening a paragraph.",
        "- An item about the flag\n  -based, wrapped at a dash.",
        "- An item\n\n  and its second paragraph.",
    ]
    // Each section, and the line its refusal names.
    let refused = [
        ("* A star item.", "* A star item."),
        ("+ A plus item.", "+ A plus item."),
        ("1. A numbered item.", "1. A numbered item."),
        ("Intro.\n\n12) Another.", "12) Another."),
        ("- An item\n  - nested.", "  - nested."),
        ("- An item\n\t- nested by a tab.", "\t- nested by a tab."),
        ("- An item\n    * nested, a star.", "    * nested, a star."),
        ("- An item\n  2. nested, numbered.", "  2. nested, numbered."),
        ("Code:\n\n```\nlet x = 1\n```", "```"),
        ("~~~\nlet x = 1\n~~~", "~~~"),
        ("> A quote.", "> A quote."),
        ("| Key | What |\n|---|---|", "| Key | What |"),
        ("A paragraph\n---", "---"),
        ("A heading\n=", "="),
        ("Before.\n\n* * *\n\nAfter.", "* * *"),
        ("- An item\n-", "-"),
        ("<details>", "<details>"),
        ("- An item\n  <!-- a note -->", "  <!-- a note -->"),
    ]
    let sections = kept.map { ($0, String?.none) } + refused.map { ($0.0, Optional($0.1)) }
    // An earlier section is not this release's: its star item is not read.
    let older = "## [0.9.0] - 2026-10-01\n\n* An older section's star item.\n"
    for (index, (body, _)) in sections.enumerated() {
        try ReleaseKit.write("# Changelog\n\n## [1.0.0] - 2026-10-02\n\n\(body)\n\n\(older)",
                             to: "case-\(index)/CHANGELOG.md", in: stubs.folder)
    }
    let run = try sourced(#"""
    RELEASE_VERSION=1.0.0
    for name in $(seq 0 \#(sections.count - 1)); do
        echo "== $name"; ROOT="$PWD/case-$name"; REFUSALS=0; check_release_notes; echo "refusals $REFUSALS"
    done
    """#, stubs)
    var said: [String: String] = [:]
    for block in run.output.components(separatedBy: "== ").dropFirst() {
        let name = String(block.prefix { $0 != "\n" })
        said[name] = String(block.dropFirst(name.count + 1))
    }
    #expect(said.count == sections.count, "\(run.output)")
    for (index, (body, line)) in sections.enumerated() {
        let output = said["\(index)"] ?? ""
        if let line {
            #expect(output.hasSuffix("refusals 1\n"), "“\(body)” was taken: \(output)")
            #expect(output.hasPrefix("release: refused: CHANGELOG.md's section for 1.0.0 has \"\(line)\", "),
                    "“\(body)”: \(output)")
            #expect(output.contains("(docs/RELEASING.md step 7)"), "“\(body)”: \(output)")
        } else {
            #expect(output == "refusals 0\n", "“\(body)” was refused: \(output)")
        }
    }
}

@Test func onlyThirtyTwoBytesOfBase64AreAPublicKey() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let keys = [
        (ReleaseStubs.publicKey, true),
        (Data(repeating: 1, count: 31).base64EncodedString(), false),
        (Data(repeating: 1, count: 33).base64EncodedString(), false),
        (String(ReleaseStubs.publicKey.dropLast()), false),
        ("!" + ReleaseStubs.publicKey.dropFirst(), false),
        ("", false),
    ]
    for (key, valid) in keys {
        let run = try sourced(#"decodes_to_32_bytes "$KEY" && echo yes || echo no"#, stubs,
                              environment: ["KEY": key])
        #expect(run.output == (valid ? "yes\n" : "no\n"), "\(key): \(run.output)")
    }
}

@Test func aProjectSettingIsReadFromItsOneLine() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try ReleaseKit.write("""
    settings:
      base:
        # MARKETING_VERSION: "9.9.9" is a comment
        MARKETING_VERSION: "1.2.3"  # the one
        CURRENT_PROJECT_VERSION: 14
        TWICE: a
        TWICE: b
        EMPTY: ""
    """, to: "project.yml", in: stubs.folder)
    let run = try sourced(#"""
    for name in MARKETING_VERSION CURRENT_PROJECT_VERSION EMPTY TWICE MISSING; do
        if value="$(project_setting "$name")"; then echo "$name=[$value]"; else echo "$name refused"; fi
    done
    """#, stubs)
    #expect(run.output == """
    MARKETING_VERSION=[1.2.3]
    CURRENT_PROJECT_VERSION=[14]
    EMPTY=[]
    TWICE refused
    MISSING refused

    """, "\(run.output)")
}

// MARK: - Every code item

@Test func everyCodeItemIsVerified() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let app = try stubs.makeApp()
    let run = try sourced(#"verify_public "\#(app.path)"; echo verified"#, stubs)
    #expect(run.status == 0, "a Developer ID build was refused: \(run.output)")
    #expect(run.output.contains("verified"))
    let displayed = stubs.calls(to: "codesign").filter { $0.contains(" -dvvv ") }.map { $0.components(separatedBy: " -dvvv ")[1] }
    let expected = ["Glint.app", "Glint.app/Contents/Helpers/Glint Practice.app",
                    "Glint.app/Contents/Frameworks/Sparkle.framework",
                    "Glint.app/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate",
                    "Glint.app/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app",
                    "Glint.app/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Installer.xpc",
                    "Glint.app/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc"]
    #expect(displayed == expected.map { stubs.fixture.appendingPathComponent($0).path }, "\(displayed)")
    let architectures = stubs.calls(to: "lipo").map { $0.components(separatedBy: " ").last ?? "" }
    #expect(architectures.count == 7, "lipo read \(architectures)")
    #expect(stubs.calls(to: "lipo").contains { $0.hasSuffix("Installer.xpc/Contents/MacOS/Installer") })
    #expect(stubs.calls(to: "lipo").contains { $0.hasSuffix("Sparkle.framework/Versions/B/Sparkle") })
    #expect(stubs.calls.contains("codesign --verify --deep --strict --verbose=2 \(app.path)"))
}

/// Each way an item can be unready for notarization is named, on the item.
@Test(arguments: [
    ("authority", "Downloader.xpc", "not signed with Developer ID Application"),
    ("team", "Updater.app", "not of team ABCDE12345"),
    ("runtime", "Autoupdate", "no hardened runtime"),
    ("timestamp", "Installer.xpc", "no secure timestamp"),
    ("signedTime", "Glint Practice.app", "a bare signing time"),
    ("debuggable", "Glint.app", "debuggable (com.apple.security.get-task-allow)"),
    ("arm64", "Sparkle", "no arm64 slice"),
    ("x86_64", "Glint Practice", "no x86_64 slice"),
    ("verify", "Sparkle.framework", "its signature does not verify"),
    ("missing", "Downloader.xpc", "is missing"),
])
func anUnreadyItemIsNamed(_ arguments: (String, String, String)) throws {
    let (scenario, item, problem) = arguments
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let app = try stubs.makeApp()
    let good = """
    CodeDirectory v=20500 size=881 flags=0x10000(runtime) hashes=16+7 location=embedded
    Authority=Developer ID Application: Glint Tests (ABCDE12345)
    Timestamp=20 Oct 2026 at 12:00:00
    TeamIdentifier=ABCDE12345

    """
    switch scenario {
    case "authority": try stubs.respond("display.\(item)", with: good.replacingOccurrences(
            of: "Developer ID Application", with: "Apple Development"))
    case "team": try stubs.respond("display.\(item)", with: good.replacingOccurrences(
            of: "TeamIdentifier=ABCDE12345", with: "TeamIdentifier=ZZZZZZZZZZ"))
    case "runtime": try stubs.respond("display.\(item)", with: good.replacingOccurrences(
            of: "flags=0x10000(runtime)", with: "flags=0x0(none)"))
    case "timestamp": try stubs.respond("display.\(item)", with: good.replacingOccurrences(
            of: "Timestamp=20 Oct 2026 at 12:00:00\n", with: ""))
    case "signedTime": try stubs.respond("display.\(item)", with: good.replacingOccurrences(
            of: "Timestamp=", with: "Timestamp=x\nSigned Time="))
    case "debuggable": try stubs.respond("entitlements.\(item)", with: """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>com.apple.security.get-task-allow</key><true/></dict></plist>
        """)
    case "arm64": try stubs.respond("archs.\(item)", with: "x86_64\n")
    case "x86_64": try stubs.respond("archs.\(item)", with: "arm64\n")
    case "verify": try stubs.respond("verify-fails.\(item)", with: "")
    case "missing": try FileManager.default.removeItem(at: app.appendingPathComponent(
            "Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc"))
    default: break
    }
    let run = try sourced(#"verify_public "\#(app.path)"; echo verified"#, stubs)
    #expect(run.status == 1, "\(scenario): passed: \(run.output)")
    #expect(!run.output.contains("verified"))
    let line = run.output.components(separatedBy: "\n").first { $0.hasPrefix("release: ") && $0.contains(problem) }
    #expect(line != nil, "\(scenario): “\(problem)” not said: \(run.output)")
    if let line, scenario != "arm64", scenario != "x86_64" {
        #expect(line.contains(item), "\(scenario): the problem is not on \(item): \(line)")
    }
    #expect(run.output.contains("1 problem(s) above"), "\(scenario): \(run.output)")
}

/// A Mach-O file inside the app that no item names is refused; files that
/// are not code are not.
@Test func codeNoItemNamesIsRefused() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let app = try stubs.makeApp()
    let clean = try sourced(#"unexpected_code "\#(app.path)" && echo none"#, stubs)
    #expect(clean.output == "none\n", "the stand-in app has unexpected code: \(clean.output)")
    let stray = app.appendingPathComponent("Contents/Frameworks/Sparkle.framework/Versions/B/Resources/helper")
    try FileManager.default.createDirectory(at: stray.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: stray)
    let found = try sourced(#"unexpected_code "\#(app.path)" || echo "refused $?""#, stubs)
    #expect(found.output == "\(stray.path)\nrefused 1\n", "\(found.output)")
    let refused = try sourced(#"verify_public "\#(app.path)""#, stubs)
    #expect(refused.status == 1)
    #expect(refused.output.contains("code no item names"))
}

// MARK: - The built Info.plist

@Test func lanesUSparkleKeysAreCheckedExactly() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let cases: [(String, [String: Any?], String?)] = [
        ("as built", [:], nil),
        ("profiling", ["SUEnableSystemProfiling": true], "SUEnableSystemProfiling is true, not false"),
        ("silent", ["SUAutomaticallyUpdate": true], "SUAutomaticallyUpdate is true, not false"),
        ("allowed", ["SUAllowsAutomaticUpdates": nil], "SUAllowsAutomaticUpdates is not a boolean, not false"),
        ("checks", ["SUEnableAutomaticChecks": "NO"], "SUEnableAutomaticChecks is not a boolean, not false"),
        ("unverified", ["SUVerifyUpdateBeforeExtraction": false], "SUVerifyUpdateBeforeExtraction is false, not true"),
        ("unsigned", ["SURequireSignedFeed": "YES"], "SURequireSignedFeed is not a boolean, not true"),
        ("javascript", ["SUEnableJavaScript": false], "SUEnableJavaScript is set, and must be absent"),
        // An appcast the key did not sign is never acted on: 0, an integer,
        // which xcodegen writes for project.yml's bare `0` (the M7 review's
        // known item 1). Sparkle's default is 20 days.
        ("no interval", ["SUSignedFeedFailureExpirationInterval": nil],
         "SUSignedFeedFailureExpirationInterval is not an integer, not 0"),
        ("twenty days", ["SUSignedFeedFailureExpirationInterval": 1_728_000],
         "SUSignedFeedFailureExpirationInterval is 1728000, not 0"),
        ("interval as text", ["SUSignedFeedFailureExpirationInterval": "0"],
         "SUSignedFeedFailureExpirationInterval is not an integer, not 0"),
        ("interval as a boolean", ["SUSignedFeedFailureExpirationInterval": false],
         "SUSignedFeedFailureExpirationInterval is not an integer, not 0"),
        ("interval as a real", ["SUSignedFeedFailureExpirationInterval": 0.0],
         "SUSignedFeedFailureExpirationInterval is not an integer, not 0"),
        ("feed", ["SUFeedURL": "https://iskareth.github.io/glint/appcast.xml.evil"], "SUFeedURL is https://iskareth.github.io/glint/appcast.xml.evil"),
        ("key", ["SUPublicEDKey": ""], "SUPublicEDKey does not decode to 32 bytes"),
    ]
    for (name, info, problem) in cases {
        let app = try stubs.makeApp(info: info)
        let run = try sourced(#"check_info_plist "\#(app.path)/Contents/Info.plist" && echo checked"#, stubs)
        if let problem {
            #expect(run.status != 0 && !run.output.contains("checked"), "\(name): passed: \(run.output)")
            #expect(run.output.contains(problem), "\(name): “\(problem)” not said: \(run.output)")
        } else {
            #expect(run.output.contains("checked"), "\(name): refused: \(run.output)")
        }
    }
}

@Test func theBuiltVersionsAreTheOnesTheReleaseNames() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let app = try stubs.makeApp(version: "1.0.0", build: "2")
    let same = try sourced(#"RELEASE_VERSION=1.0.0 RELEASE_BUILD=2; check_built_versions "\#(app.path)""#, stubs)
    #expect(same.status == 0, "\(same.output)")
    let other = try sourced(#"RELEASE_VERSION=1.0.0 RELEASE_BUILD=3; check_built_versions "\#(app.path)""#, stubs)
    #expect(other.status == 1 && other.output.contains("says 1.0.0 (2), not 1.0.0 (3)"), "\(other.output)")
}

// MARK: - Notarization and Gatekeeper

@Test func onlyAnAcceptedSubmissionPasses() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try ReleaseKit.write("zip", to: "build/Glint.zip", in: stubs.folder)
    let accepted = try sourced(#"notarize "$PWD/build/Glint.zip"; echo accepted"#, stubs)
    #expect(accepted.output.contains("accepted\n"), "\(accepted.output)")
    #expect(stubs.calls.contains("xcrun notarytool submit \(stubs.folder.path)/build/Glint.zip --keychain-profile glint-tests --wait"),
            "\(stubs.calls)")
    try stubs.respond("notary-status.Glint.zip", with: "Invalid")
    let invalid = try sourced(#"notarize "$PWD/build/Glint.zip"; echo accepted"#, stubs)
    #expect(invalid.status == 1 && !invalid.output.contains("accepted\n"), "\(invalid.output)")
    #expect(invalid.output.contains(#"its log: xcrun notarytool log 2efe2717-52ef-43a5-96dc-0797e4ca1041 --keychain-profile "$GLINT_NOTARY_PROFILE""#),
            "\(invalid.output)")
    try stubs.respond("notary-status.Glint.zip", with: "Accepted")
    // A notarytool that ran and failed — even with the status a shell gives
    // a command it cannot find — is the notary's answer, not a tool that
    // never started.
    for exit in ["1", "127"] {
        try stubs.respond("notary-exit.Glint.zip", with: exit)
        let failed = try sourced(#"notarize "$PWD/build/Glint.zip"; echo accepted"#, stubs)
        #expect(failed.status == 1, "a failed notarytool passed: \(failed.output)")
        #expect(failed.output.contains("the notary service did not accept Glint.zip"), "exit \(exit): \(failed.output)")
        #expect(!failed.output.contains("could not be run"), "exit \(exit): \(failed.output)")
    }
}

@Test func gatekeeperMustSayNotarizedDeveloperID() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let notarized = try sourced(#"assess_image /x/Glint.dmg && assess_app /x/Glint.app && echo assessed"#, stubs)
    #expect(notarized.output.contains("assessed"), "\(notarized.output)")
    #expect(stubs.calls == ["spctl --assess --type open --context context:primary-signature -v /x/Glint.dmg",
                            "spctl --assess --type execute -vv /x/Glint.app"], "\(stubs.calls)")
    try stubs.respond("spctl-source.Glint.app", with: "Developer ID")
    let unnotarized = try sourced(#"assess_app /x/Glint.app && echo assessed"#, stubs)
    #expect(unnotarized.status == 1 && unnotarized.output.contains("not take Glint.app as notarized Developer ID"),
            "\(unnotarized.output)")
    try stubs.respond("spctl-refuses.Glint.dmg", with: "")
    let refused = try sourced(#"assess_image /x/Glint.dmg && echo assessed"#, stubs)
    #expect(refused.status == 1 && refused.output.contains("Gatekeeper refuses Glint.dmg"), "\(refused.output)")
}

// MARK: - The appcast

/// The feed's own signature is found the way Sparkle finds it
/// (`SPUExtractSignedFeed.m`): the last `<!-- sparkle-signatures:` line,
/// searched from the end, its `length:` the bytes before it. generate_appcast
/// appends that block straight after `</rss>`, on the same line — the
/// pretty-printed document ends without a newline (measured with Foundation's
/// `XMLDocument` on this Mac) and `signAppcast` adds none, as Sparkle's own
/// signed sample shows (`sparkletestcast-signed.xml`). The first version of
/// this test wrote the block on a line of its own and passed a check that
/// refused every feed Sparkle really signs (the lane review, round 2).
@Test func theAppcastIsCheckedForTheItemItsSignaturesAndTheNotes() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let url = "https://github.com/Iskareth/glint/releases/download/v1.0.0/Glint-1.0.0.dmg"
    // As generate_appcast writes it: the declaration, the warning comment
    // and the root on one line, the notes as plain text — an em dash, so the
    // length is counted in bytes, as Sparkle counts it.
    let document = """
    <?xml version="1.0" standalone="yes"?><!-- sparkle-sign-warning: … --><rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
        <channel>
            <item>
                <sparkle:version>1</sparkle:version>
                <sparkle:shortVersionString>0.9.0</sparkle:shortVersionString>
                <enclosure url="https://github.com/Iskareth/glint/releases/download/v0.9.0/Glint-0.9.0.dmg" sparkle:edSignature="b2xk"/>
            </item>
            <item>
                <sparkle:version>2</sparkle:version>
                <sparkle:shortVersionString>1.0.0</sparkle:shortVersionString>
                <description sparkle:format="plain-text"><![CDATA[Added — a spark]]></description>
                <enclosure url="\(url)" length="20" type="application/octet-stream" sparkle:edSignature="c2ln"/>
            </item>
        </channel>
    </rss>
    """
    /// DOCUMENT signed the way `signAppcast` signs: the block appended to
    /// the bytes as they are (`between` stands for a newline the file
    /// already ended with), its length theirs unless given.
    func signed(_ document: String, between: String = "", signature: String = ReleaseStubs.feedSignature,
                length: Int? = nil, after: String = "") -> String
    {
        let content = document + between
        return content + "<!-- sparkle-signatures:\nedSignature: \(signature)\nlength: \(length ?? content.utf8.count)\n-->\n"
            + after
    }
    let good = signed(document)
    #expect(good.contains("</rss><!-- sparkle-signatures:\nedSignature: "))
    let notesWithTheMarker = document.replacingOccurrences(
        of: "Added — a spark", with: "Added — a spark\n<!-- sparkle-signatures:\n is only text here")
    let cases: [(String, String, String?)] = [
        ("good", good, nil),
        ("own line", signed(document, between: "\n"), nil),
        ("marker in the notes", signed(notesWithTheMarker), nil),
        ("no item", signed(document.replacingOccurrences(of: "<sparkle:version>2<", with: "<sparkle:version>3<")),
         "no item for build 2"),
        ("version", signed(document.replacingOccurrences(of: ">1.0.0<", with: ">1.0.1<")), "the item is not version 1.0.0"),
        ("url", signed(document.replacingOccurrences(of: "v1.0.0/Glint", with: "v1.0.0/glint")),
         "its enclosure is not \(url)"),
        ("signature", signed(document.replacingOccurrences(of: #" sparkle:edSignature="c2ln""#, with: "")),
         "no EdDSA signature"),
        ("notes", signed(document.replacingOccurrences(of: #" sparkle:format="plain-text""#, with: "")),
         "not embedded as plain text"),
        ("feed", good.replacingOccurrences(of: "<!-- sparkle-signatures:", with: "<!-- signatures:"),
         "the feed itself is not signed"),
        ("unsigned", document + "\n", "the feed itself is not signed"),
        ("edited", good.replacingOccurrences(of: "a spark", with: "a sparks"),
         "the feed changed after it was signed"),
        ("length", signed(document, length: document.count), "the feed changed after it was signed"),
        ("short signature", signed(document, signature: "ZmVlZA=="), "the signature block of the feed is not"),
        ("no length", good.replacingOccurrences(of: "\nlength: ", with: "\nsize: "), "the signature block of the feed is not"),
        ("after the block", signed(document, after: "<!-- more -->\n"), "the signature block of the feed is not"),
        // An earlier release, its item rewritten to this release's download
        // prefix by an image left in build/appcast/ (the M7 review [8]).
        ("earlier item moved", signed(document.replacingOccurrences(of: "v0.9.0/Glint-0.9.0", with: "v1.0.0/Glint-0.9.0")),
         "the item for 0.9.0 downloads from https://github.com/Iskareth/glint/releases/download/v1.0.0/Glint-0.9.0.dmg, not https://github.com/Iskareth/glint/releases/download/v0.9.0/Glint-0.9.0.dmg"),
        ("earlier item unnamed", signed(document.replacingOccurrences(
            of: "<sparkle:shortVersionString>0.9.0</sparkle:shortVersionString>\n", with: "")),
         "an item names no sparkle:shortVersionString"),
        ("earlier item without enclosure", signed(document.replacingOccurrences(
            of: #"<enclosure url="https://github.com/Iskareth/glint/releases/download/v0.9.0/Glint-0.9.0.dmg" sparkle:edSignature="b2xk"/>"#,
            with: "")), "the item for 0.9.0 has no enclosure"),
    ]
    for (name, text, problem) in cases {
        try ReleaseKit.write(text, to: "appcast.xml", in: stubs.folder)
        let run = try sourced(#"check_appcast appcast.xml 1.0.0 2 "\#(url)" && echo checked"#, stubs)
        if let problem {
            #expect(run.status != 0 && run.output.contains(problem), "\(name): \(run.output)")
        } else {
            #expect(run.output == "checked\n", "\(name): \(run.output)")
        }
    }
    // PERL_UNICODE in the owner's shell makes perl read characters, which
    // would put every length the notes' non-ASCII bytes off.
    try ReleaseKit.write(good, to: "appcast.xml", in: stubs.folder)
    var unicode = ReleaseStubs.releaseEnvironment
    unicode["PERL_UNICODE"] = "SD"
    let wide = try sourced(#"check_appcast appcast.xml 1.0.0 2 "\#(url)" && echo checked"#, stubs, environment: unicode)
    #expect(wide.output == "checked\n", "PERL_UNICODE: \(wide.output)")
    // A feed that cannot be read says so, rather than that it is unsigned.
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: stubs.folder.appendingPathComponent("appcast.xml").path)
    let unreadable = try sourced(#"check_appcast appcast.xml 1.0.0 2 "\#(url)" && echo checked"#, stubs)
    #expect(unreadable.status != 0 && unreadable.output.contains("the feed cannot be read"), "\(unreadable.output)")
}

// MARK: - The export and the fallback

@Test func theExportOptionsAreDeveloperIDManualWithTheTeamAdded() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let committed = try #require(NSDictionary(contentsOf: ReleaseKit.url("Tools/ExportOptions-developer-id.plist"))
        as? [String: Any])
    #expect(committed["method"] as? String == "developer-id")
    #expect(committed["signingStyle"] as? String == "manual")
    #expect(committed["signingCertificate"] as? String == "Developer ID Application")
    #expect(committed["destination"] as? String == "export")
    #expect(committed["teamID"] == nil, "a team in the committed options: the owner's comes from GLINT_RELEASE_TEAM")
    #expect(Set(committed.keys) == ["method", "signingStyle", "signingCertificate", "destination"],
            "options nobody decided on: \(committed.keys.sorted())")
    let run = try sourced(#"ROOT=\#(ReleaseKit.root.path); export_options ABCDE12345 "$PWD/options.plist""#, stubs)
    #expect(run.status == 0, "\(run.output)")
    let written = try #require(NSDictionary(contentsOf: stubs.folder.appendingPathComponent("options.plist"))
        as? [String: Any])
    #expect(written["teamID"] as? String == "ABCDE12345")
    #expect(written.count == committed.count + 1)
}

/// Sparkle's documented order, inside out, the app last, each signature
/// with a secure timestamp and the hardened runtime — and never --deep.
@Test func theFallbackSignsInsideOutWithoutDeep() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let run = try sourced(#"sign_inside_out /x/Glint.app 89ABCDEF"#, stubs)
    #expect(run.status == 0, "\(run.output)")
    let sparkle = "/x/Glint.app/Contents/Frameworks/Sparkle.framework"
    #expect(stubs.calls == [
        "codesign -f -s 89ABCDEF -o runtime --timestamp \(sparkle)/Versions/B/XPCServices/Installer.xpc",
        "codesign -f -s 89ABCDEF -o runtime --timestamp --preserve-metadata=entitlements \(sparkle)/Versions/B/XPCServices/Downloader.xpc",
        "codesign -f -s 89ABCDEF -o runtime --timestamp \(sparkle)/Versions/B/Autoupdate",
        "codesign -f -s 89ABCDEF -o runtime --timestamp \(sparkle)/Versions/B/Updater.app",
        "codesign -f -s 89ABCDEF -o runtime --timestamp \(sparkle)",
        "codesign -f -s 89ABCDEF -o runtime --timestamp --preserve-metadata=entitlements /x/Glint.app",
    ], "\(stubs.calls)")
}

@Test func theCaskIsFilledWithTheVersionAndTheDigest() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let digest = String(repeating: "ab", count: 32)
    let run = try sourced(#"ROOT=\#(ReleaseKit.root.path); fill_cask 1.0.0 \#(digest)"#, stubs)
    #expect(run.status == 0, "\(run.output)")
    #expect(run.output.contains(#"version "1.0.0""#) && run.output.contains(#"sha256 "\#(digest)""#), "\(run.output)")
    #expect(!run.output.contains("@VERSION@") && !run.output.contains("@SHA256@"))
    for bad in [#"fill_cask "1.0.0/x" \#(digest)"#, "fill_cask 1.0.0 ABC", "fill_cask 1.0.0 \(digest)0"] {
        let refused = try sourced(#"ROOT=\#(ReleaseKit.root.path); \#(bad) || echo "refused $?""#, stubs)
        #expect(refused.output.hasSuffix("refused 1\n"), "\(bad): \(refused.output)")
    }
}

// MARK: - End to end

/// The whole release on the stand-ins: every step, in order — nothing is
/// signed with Developer ID or sent before the SBOM's pin check, the app is
/// notarized before it is packaged, the image is signed before it is
/// notarized, the appcast is made before the cleanup — and it ends with the
/// image's digest and the cask.
@Test func aPublicReleaseRunsEveryStepInOrder() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.makeApp()
    let repo = try stubs.makeRepository()
    let copy = repo.appendingPathComponent("Tools/release.sh")
    let run = try stubs.run("main --public", script: copy, in: repo, environment: ReleaseStubs.releaseEnvironment)
    #expect(run.status == 0, "the release failed: \(run.output)")
    #expect(!stubs.calls.contains { $0.hasPrefix("TRIPWIRE") }, "a tool was called by name: \(stubs.calls)")

    let order = [
        "security find-identity", "xcodegen generate", "xcodebuild archive", "sbom.sh --resolved",
        "xcodebuild -exportArchive", "codesign -dvvv", "codesign --verify --deep",
        "ditto -c -k --keepParent", "xcrun notarytool submit \(repo.path)/build/Glint-notarize.zip",
        "xcrun stapler staple \(repo.path)/build/export/Glint.app", "hdiutil create",
        "codesign --sign 89ABCDEF0123456789ABCDEF0123456789ABCDEF --timestamp \(repo.path)/build/Glint-1.0.0.dmg",
        "xcrun notarytool submit \(repo.path)/build/Glint-1.0.0.dmg", "xcrun stapler staple \(repo.path)/build/Glint-1.0.0.dmg",
        "spctl --assess --type open", "hdiutil attach", "spctl --assess --type execute", "hdiutil detach",
        "generate_appcast --download-url-prefix https://github.com/Iskareth/glint/releases/download/v1.0.0/ --embed-release-notes \(repo.path)/build/appcast",
        "shasum -a 256",
    ]
    let positions = order.map { stubs.firstCall($0) }
    for (step, position) in zip(order, positions) where position == nil {
        Issue.record("never called: \(step)")
    }
    let found = positions.compactMap { $0 }
    #expect(found == found.sorted(), "out of order: \(zip(order, positions).map { "\($0.0) @\($0.1 ?? -1)" })")

    let archive = try #require(stubs.calls(to: "xcodebuild").first { $0.contains(" archive ") })
    #expect(archive.contains("-configuration Release -destination generic/platform=macOS"), "\(archive)")
    #expect(!archive.contains("CODE_SIGN"), "the archive overrode the project's signing: \(archive)")
    // Only a public build carries the update key: the project's own.
    #expect(!archive.contains("GLINT_SPARKLE_PUBLIC_KEY"), "the archive overrode the update key: \(archive)")
    #expect(!stubs.calls.contains { $0.contains("allowProvisioningUpdates") })
    let options = try #require(NSDictionary(contentsOf: stubs.folder.appendingPathComponent("export-options.plist"))
        as? [String: Any])
    #expect(options["teamID"] as? String == ReleaseStubs.team && options["method"] as? String == "developer-id")

    // The notes generate_appcast embedded, beside the image it signed.
    let notes = try String(contentsOf: repo.appendingPathComponent("build/appcast/Glint-1.0.0.txt"), encoding: .utf8)
    #expect(notes.hasPrefix("Added\n\n- Select text in any app"), "\(notes)")
    #expect(FileManager.default.fileExists(atPath: repo.appendingPathComponent("build/appcast/Glint-1.0.0.dmg").path))
    #expect(FileManager.default.fileExists(atPath: repo.appendingPathComponent("build/Glint-1.0.0.spdx.json").path))
    // Cleaned up after the appcast; the archive and the image stay.
    for gone in ["build/DerivedData", "build/export", "build/dmg-staging", "build/Glint-notarize.zip"] {
        #expect(!FileManager.default.fileExists(atPath: repo.appendingPathComponent(gone).path), "\(gone) is left")
    }
    #expect(FileManager.default.fileExists(atPath: repo.appendingPathComponent("build/Glint-1.0.0.xcarchive").path))

    let digest = try ReleaseKit.bash(#"shasum -a 256 build/Glint-1.0.0.dmg | cut -d ' ' -f 1"#, in: repo)
        .output.trimmingCharacters(in: .whitespacesAndNewlines)
    #expect(run.output.contains("  sha256:   \(digest)"), "\(run.output)")
    #expect(run.output.contains(#"sha256 "\#(digest)""#), "the cask is not filled in: \(run.output)")
    #expect(run.output.contains("nothing is published"))
}

/// A refusal ends the release before anything is generated or built.
@Test func aRefusedReleaseBuildsNothing() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.makeApp()
    let repo = try stubs.makeRepository()
    let copy = repo.appendingPathComponent("Tools/release.sh")
    let run = try stubs.run("main --public", script: copy, in: repo, environment: ["GLINT_RELEASE_TEAM": ReleaseStubs.team])
    #expect(run.status == 2, "\(run.output)")
    #expect(stubs.calls.allSatisfy { $0.hasPrefix("security find-identity") }, "\(stubs.calls)")
}

/// A rejected app is never packaged, and a pin that differs stops the
/// release before anything is signed with Developer ID or sent.
@Test func aRejectedAppOrADriftedPinStopsTheRelease() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.makeApp()
    let repo = try stubs.makeRepository()
    let copy = repo.appendingPathComponent("Tools/release.sh")
    try stubs.respond("notary-status.Glint-notarize.zip", with: "Invalid")
    let rejected = try stubs.run("main --public", script: copy, in: repo, environment: ReleaseStubs.releaseEnvironment)
    #expect(rejected.status == 1, "\(rejected.output)")
    #expect(stubs.firstCall("hdiutil create") == nil && stubs.firstCall("xcrun stapler") == nil, "\(stubs.calls)")

    try FileManager.default.removeItem(at: stubs.log)
    try ReleaseKit.write("", to: "calls.log", in: stubs.folder)
    try stubs.respond("sbom-fails", with: "")
    let drifted = try stubs.run("main --public", script: copy, in: repo, environment: ReleaseStubs.releaseEnvironment)
    #expect(drifted.status == 1 && drifted.output.contains("the SBOM's pin check failed"), "\(drifted.output)")
    #expect(stubs.firstCall("xcodebuild -exportArchive") == nil && stubs.firstCall("xcrun") == nil, "\(stubs.calls)")
}

/// The checks between the export and the notary service are called by the
/// release itself: a build with a debuggable item, the wrong Sparkle key or
/// another build number is never sent.
@Test(arguments: ["debuggable", "sparkleKey", "buildNumber", "strayCode"])
func anUnreadyBuildIsNeverSent(_ scenario: String) throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    let app: URL
    switch scenario {
    case "sparkleKey": app = try stubs.makeApp(info: ["SUAllowsAutomaticUpdates": true])
    case "buildNumber": app = try stubs.makeApp(build: "3")
    default: app = try stubs.makeApp()
    }
    if scenario == "debuggable" {
        try stubs.respond("entitlements.Installer.xpc", with: """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>com.apple.security.get-task-allow</key><true/></dict></plist>
        """)
    }
    if scenario == "strayCode" {
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"),
                                         to: app.appendingPathComponent("Contents/Resources-helper"))
    }
    let repo = try stubs.makeRepository()
    let run = try stubs.run("main --public", script: repo.appendingPathComponent("Tools/release.sh"), in: repo,
                            environment: ReleaseStubs.releaseEnvironment)
    #expect(run.status == 1, "\(scenario): \(run.output)")
    #expect(stubs.firstCall("xcodebuild -exportArchive") != nil, "\(scenario) stopped before the export")
    #expect(stubs.firstCall("xcrun") == nil && stubs.firstCall("ditto -c") == nil,
            "\(scenario) was sent to the notary service: \(stubs.calls)")
}

/// Sparkle's tools live in the archive's derived data, which the release
/// deletes: the appcast is made first.
@Test func theAppcastIsMadeBeforeTheCleanup() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.makeApp()
    let repo = try stubs.makeRepository()
    let run = try stubs.run("main --public", script: repo.appendingPathComponent("Tools/release.sh"), in: repo,
                            environment: ReleaseStubs.releaseEnvironment)
    #expect(run.status == 0, "\(run.output)")
    #expect(!run.output.contains("the derived data was deleted"))
    let derived = try String(contentsOf: stubs.folder.appendingPathComponent("derived-data"), encoding: .utf8)
    #expect(derived == repo.appendingPathComponent("build/DerivedData").path)
    #expect(!FileManager.default.fileExists(atPath: derived), "the derived data is left")
}

/// An appcast that fails its check fails the release at its last step, after
/// both notarizations — and generate_appcast has already added the build to
/// build/appcast/appcast.xml, so the next run is refused as "not above". The
/// failure says how to run again, and doing what it says lets the release
/// through its refusals.
@Test func anUnreadyAppcastSaysHowToRunAgain() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.makeApp()
    let repo = try stubs.makeRepository()
    let copy = repo.appendingPathComponent("Tools/release.sh")
    try stubs.respond("appcast.xml", with: """
    <rss><channel><item><sparkle:version>2</sparkle:version></item></channel></rss>

    """)
    let run = try stubs.run("main --public", script: copy, in: repo, environment: ReleaseStubs.releaseEnvironment)
    #expect(run.status == 1, "\(run.output)")
    #expect(run.output.contains("the appcast is not ready to publish"), "\(run.output)")
    #expect(run.output.contains("build/appcast/appcast.xml now lists build 2: before running --public again, put the published appcast back there, or for 1.0.0 remove it, and remove build/appcast/Glint-1.0.0.dmg (docs/RELEASING.md step 8)"),
            "\(run.output)")

    let again = try stubs.run("main --public", script: copy, in: repo, environment: ReleaseStubs.releaseEnvironment)
    #expect(again.status == 2 && again.output.contains("CURRENT_PROJECT_VERSION 2 is not above 2"), "\(again.output)")
    // The image left beside the feed is refused too (the M7 review [8]).
    #expect(again.output.contains("build/appcast/ holds Glint-1.0.0.dmg besides the published appcast.xml"), "\(again.output)")
    try FileManager.default.removeItem(at: repo.appendingPathComponent("build/appcast/appcast.xml"))
    try FileManager.default.removeItem(at: repo.appendingPathComponent("build/appcast/Glint-1.0.0.dmg"))
    let preflight = try stubs.run(#"set_paths "$PWD"; public_preflight; echo passed"#, script: copy, in: repo,
                                  environment: ReleaseStubs.releaseEnvironment)
    #expect(preflight.output.hasSuffix("passed\n"), "\(preflight.output)")

    // The image generate_appcast signed is not the one to upload: the same.
    try FileManager.default.removeItem(at: stubs.responses.appendingPathComponent("appcast.xml"))
    try stubs.respond("generate-appcast-alters-image", with: "")
    let altered = try stubs.run("main --public", script: copy, in: repo, environment: ReleaseStubs.releaseEnvironment)
    #expect(altered.status == 1, "\(altered.output)")
    #expect(altered.output.contains("the image generate_appcast signed is not Glint-1.0.0.dmg; build/appcast/appcast.xml now lists build 2: before running --public again"),
            "\(altered.output)")
}

/// A tool that cannot be started fails its step, and says so. perl's `exec`
/// returns when it fails, and a watchdog that then ended with perl's 0
/// reported a successful archive that never ran (the lane review, round 2).
@Test func aToolThatCannotStartFailsItsStep() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.makeApp()
    let repo = try stubs.makeRepository()
    // An executable whose interpreter does not exist: `command -v` finds it,
    // so the guard passes it, and `exec` fails.
    let broken = "#!/nonexistent/interpreter\n"
    try ReleaseKit.write(broken, to: "stubs/xcodebuild", in: stubs.folder, executable: true)
    let xcodebuild = stubs.bin.appendingPathComponent("xcodebuild").path

    let timed = try sourced(#"watchdog 5 "$XCODEBUILD" archive || echo "status $?""#, stubs)
    #expect(timed.output == "release: cannot run \(xcodebuild): No such file or directory\nstatus 127\n",
            "\(timed.output)")
    let alarm = try sourced(#"watchdog 1 /bin/sleep 5 || echo "status $?""#, stubs)
    #expect(alarm.status == 3 && alarm.output.contains("sleep did not finish within 1 s; not retried"), "\(alarm.output)")
    let own = try sourced(#"watchdog 5 /bin/sh -c "exit 7" || echo "status $?""#, stubs)
    #expect(own.output == "status 7\n", "\(own.output)")

    let release = try stubs.run("main --public", script: repo.appendingPathComponent("Tools/release.sh"), in: repo,
                                environment: ReleaseStubs.releaseEnvironment)
    #expect(release.status == 1, "\(release.output)")
    #expect(release.output.contains("release: cannot run \(xcodebuild)"), "\(release.output)")
    #expect(release.output.contains("xcodebuild archive failed (exit 127)"), "\(release.output)")
    #expect(stubs.firstCall("sbom.sh") == nil, "the release went on past an archive that never ran: \(stubs.calls)")

    try ReleaseKit.write(broken, to: "stubs/xcrun", in: stubs.folder, executable: true)
    try ReleaseKit.write("zip", to: "build/Glint.zip", in: stubs.folder)
    let notarized = try sourced(#"notarize "$PWD/build/Glint.zip"; echo accepted"#, stubs)
    #expect(notarized.status == 1 && !notarized.output.contains("accepted\n"), "\(notarized.output)")
    #expect(notarized.output.contains("release: cannot run \(stubs.bin.path)/xcrun"), "\(notarized.output)")
    #expect(notarized.output.contains("notarytool could not be run (above): nothing was sent to Apple"),
            "\(notarized.output)")
    #expect(!notarized.output.contains("did not accept"), "\(notarized.output)")
}

/// --fallback-signing builds with Developer ID from the command line, signs
/// inside out, and never exports.
@Test func theFallbackReplacesOnlyTheExport() throws {
    let stubs = try ReleaseStubs()
    defer { stubs.remove() }
    try stubs.makeApp()
    let repo = try stubs.makeRepository()
    let copy = repo.appendingPathComponent("Tools/release.sh")
    let run = try stubs.run("main --public --fallback-signing", script: copy, in: repo,
                            environment: ReleaseStubs.releaseEnvironment)
    #expect(run.status == 0, "\(run.output)")
    let archive = try #require(stubs.calls(to: "xcodebuild").first { $0.contains(" archive ") })
    #expect(archive.hasSuffix("-quiet CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=ABCDE12345 CODE_SIGN_IDENTITY=Developer ID Application OTHER_CODE_SIGN_FLAGS=--timestamp CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO"),
            "\(archive)")
    #expect(stubs.firstCall("xcodebuild -exportArchive") == nil)
    let signing = try #require(stubs.firstCall("codesign -f -s"))
    let verifying = try #require(stubs.firstCall("codesign -dvvv"))
    #expect(signing < verifying)
    let usage = try stubs.run("main --fallback-signing", script: copy, in: repo)
    #expect(usage.status == 64)
}
