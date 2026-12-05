//  PublicDocsTests.swift — the public docs hold only what the repository can
//  back (M7, lane D).
//
//  README, SECURITY, CONTRIBUTING, CHANGELOG and the threat model are what a
//  stranger reads first — RELEASING and BETA are where they send the owner
//  and the testers — and each of them makes claims a later change can
//  quietly falsify. These tests hold the ones a file can check:
//
//    · every relative link in them resolves to a file in the repository;
//    · RELEASING's announcements step gives the format the app reads;
//    · CHANGELOG follows Keep a Changelog, and its 1.0.0 section is plain
//      text — the release script takes it as the release notes (M7 R2), so a
//      Markdown link or a code span there would reach a user as raw syntax;
//    · no threat in the threat model is still marked "planned": each says it
//      is built, or why it is still open (M7 D5);
//    · every test the threat model names as a Tested-by is one the
//      repository declares, so a renamed or imagined test fails here instead
//      of reading as evidence;
//    · every OWNER-CHECKS item the docs send the owner to exists;
//    · the README's numbers are the code's: the selection and surroundings
//      caps the envelope enforces, the recent answers kept in memory, and the
//      deployment target;
//    · SECURITY names its private channel, the versions it covers and the
//      threat model, and the threat model links back.
//
//  Read from the files through this one's own path. Fenced code, code spans
//  and HTML comments are dropped before links are looked for, so a command
//  that happens to contain `](` is not a link.

import Foundation
import Testing
@testable import GlintCore

/// The repository root: `Packages/GlintCore/Tests/GlintCoreTests/<this>`.
private let docsRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintCoreTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintCore
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

/// The public docs, repository-relative — with the two a stranger is sent to
/// from them where the checkout has them: the release checklist and the
/// testers' page, private working files until 1.0 (`ReleaseKit.has`).
private let publicDocs = ["README.md", "SECURITY.md", "CONTRIBUTING.md", "CHANGELOG.md", "docs/THREAT-MODEL.md"]
    + ["docs/RELEASING.md", "docs/BETA.md"].filter(ReleaseKit.has)

private func read(_ path: String) throws -> String {
    try String(contentsOf: docsRoot.appendingPathComponent(path), encoding: .utf8)
}

// MARK: - The files and their links

@Test func thePublicDocsExist() {
    for path in publicDocs + ["LICENSE"] {
        #expect(FileManager.default.fileExists(atPath: docsRoot.appendingPathComponent(path).path), "\(path) is missing")
    }
}

@Test func everyRelativeLinkInThePublicDocsResolves() throws {
    var checked = 0
    for path in publicDocs {
        let text = try read(path)
        let folder = docsRoot.appendingPathComponent(path).deletingLastPathComponent()
        for target in PublicDocs.linkTargets(in: text) where PublicDocs.isRelative(target) {
            let file = String(target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0])
            guard !file.isEmpty else { continue } // an anchor in the same file
            checked += 1
            let url = folder.appendingPathComponent(file).standardizedFileURL
            #expect(FileManager.default.fileExists(atPath: url.path), "\(path) links \(target), which is not in the repository")
        }
    }
    #expect(checked > 10, "only \(checked) relative links found — the scan is not seeing them")
}

/// The link scan itself, on samples: a link it misses cannot fail above.
@Test func theLinkScanFindsLinksAndOnlyLinks() {
    let sample = """
    See [the plan](docs/PLAN.md) and ![a picture](docs/media/a.gif), and [the web](https://example.com).
    Not `[a](code.md)`, not <!-- [a](comment.md) -->, and not:

    ```
    [a](fenced.md)
    ```
    [nested `code` text](docs/ARCHITECTURE.md#section) [anchor](#here)
    """
    #expect(PublicDocs.linkTargets(in: sample)
        == ["docs/PLAN.md", "docs/media/a.gif", "https://example.com", "docs/ARCHITECTURE.md#section", "#here"])
    #expect(PublicDocs.isRelative("docs/PLAN.md"))
    #expect(!PublicDocs.isRelative("https://example.com"))
    #expect(!PublicDocs.isRelative("mailto:someone@example.com"))
}

// MARK: - CHANGELOG

@Test func theChangelogFollowsKeepAChangelog() throws {
    let text = try read("CHANGELOG.md")
    #expect(text.hasPrefix("# Changelog\n"), "the first line is not the title Keep a Changelog uses")
    #expect(text.contains("Keep a Changelog"))
    #expect(text.contains("Semantic Versioning"))

    let versions = text.components(separatedBy: .newlines).filter { $0.hasPrefix("## ") }
    #expect(!versions.isEmpty, "no version section")
    for heading in versions {
        #expect(heading.wholeMatch(of: /## \[\d+\.\d+\.\d+\] - (\d{4}-\d{2}-\d{2}|Unreleased)/) != nil,
                "\"\(heading)\" is not `## [x.y.z] - YYYY-MM-DD` (or `- Unreleased`)")
    }
    let kinds: Set = ["Added", "Changed", "Deprecated", "Removed", "Fixed", "Security"]
    for heading in text.components(separatedBy: .newlines) where heading.hasPrefix("### ") {
        #expect(kinds.contains(String(heading.dropFirst(4))), "\"\(heading)\" is not one of Keep a Changelog's kinds")
    }
}

@Test func theReleaseNotesSectionIsPlainText() throws {
    let section = try #require(PublicDocs.section("## [1.0.0]", of: try read("CHANGELOG.md")),
                               "CHANGELOG has no 1.0.0 section")
    let bullets = section.components(separatedBy: .newlines).filter { $0.hasPrefix("- ") }
    #expect(bullets.count >= 10, "the 1.0.0 section has \(bullets.count) entries")
    for problem in PublicDocs.markupIn(section) {
        #expect(Bool(false), "the 1.0.0 section is read as plain text, and it has \(problem)")
    }
}

/// The plain-text check, on samples.
@Test func theMarkupCheckNamesWhatPlainTextWouldShow() {
    #expect(PublicDocs.markupIn("- Select text and press Return.\n### Added\n").isEmpty)
    #expect(!PublicDocs.markupIn("- See [the docs](README.md).").isEmpty)
    #expect(!PublicDocs.markupIn("- Run `Tools/run.sh`.").isEmpty)
    #expect(!PublicDocs.markupIn("- **Bold** news.").isEmpty)
    #expect(!PublicDocs.markupIn("- Read https://example.com.").isEmpty)
    #expect(!PublicDocs.markupIn("- A <b>tag</b>.").isEmpty)
    #expect(!PublicDocs.markupIn("| a | table |").isEmpty)
}

// MARK: - The threat model

@Test func noThreatIsStillMarkedPlanned() throws {
    let text = try read("docs/THREAT-MODEL.md")
    let threats = PublicDocs.threatSections(of: text)
    // T1–T19, M8's act-mode threats T20–T29, M9 lane M's T30–T36 (memory),
    // the act conversation's T37–T38 (2026-11-12) and the Connect card's T39
    // (2026-11-17).
    #expect(threats.count == 39, "found \(threats.count) threat sections")
    // Every threat, T10 included: its update-channel rows were the last to
    // land (M7), and the status block cites this test for all of them —
    // T20–T29 since M8's act-mode threat-model review, T30–T36 since M9.
    for (id, body) in threats {
        let labels = body.components(separatedBy: .newlines)
            .compactMap { $0.firstMatch(of: /^\| \*\*(Mitigation[^*]*)\*\* \|/)?.1 }
        #expect(!labels.isEmpty, "\(id) has no Mitigation row")
        for label in labels {
            #expect(!label.lowercased().contains("planned"), "\(id) is still marked planned: \(label)")
        }
        #expect(body.contains("| **Tested by** |"), "\(id) has no Tested-by row")
    }
    #expect(!text.contains("Nothing described here is implemented yet"),
            "the status block still says nothing is implemented")
}

@Test func everyTestTheThreatModelNamesExists() throws {
    let text = try read("docs/THREAT-MODEL.md")
    let swift = try PublicDocs.swiftDeclarations(under: docsRoot)
    var checked = 0
    for line in text.components(separatedBy: .newlines) where line.hasPrefix("| **Tested by** |") {
        for name in PublicDocs.codeSpans(in: line) {
            guard let verdict = PublicDocs.citation(name, in: swift) else { continue }
            checked += 1
            #expect(verdict, "the threat model names `\(name)` as a test, and nothing declares it")
        }
    }
    #expect(checked > 100, "only \(checked) cited names checked — the scan is not seeing them")
}

/// The citation check, on a small declared set.
@Test func theCitationCheckKnowsTestsFromOtherWords() {
    let declared = PublicDocs.Declarations(
        testFunctions: ["aRealTest"], testTypes: ["RealTests"],
        testFunctionsByFile: ["RealTests": ["aRealTest"]], identifiers: ["loggableHost"]
    )
    #expect(PublicDocs.citation("aRealTest", in: declared) == true)
    #expect(PublicDocs.citation("anImaginedTest", in: declared) == false)
    #expect(PublicDocs.citation("RealTests", in: declared) == true)
    #expect(PublicDocs.citation("ImaginedTests", in: declared) == false)
    #expect(PublicDocs.citation("RealTests.aRealTest", in: declared) == true)
    #expect(PublicDocs.citation("RealTests.anImaginedTest", in: declared) == false)
    #expect(PublicDocs.citation("loggableHost", in: declared) == true, "a product identifier is not a phantom")
    // Not test-shaped: no verdict.
    #expect(PublicDocs.citation("init", in: declared) == nil)
    #expect(PublicDocs.citation("GLINT_AX_TESTS=1", in: declared) == nil)
    #expect(PublicDocs.citation("Tools/capture-tests.sh", in: declared) == nil)
}

// MARK: - OWNER-CHECKS items the docs send the owner to

@Test(.enabled(if: ReleaseKit.has("docs/OWNER-CHECKS.md"), ReleaseKit.privateFile))
func everyOwnerCheckThePublicDocsNameExists() throws {
    let checks = try read("docs/OWNER-CHECKS.md")
    var named = 0
    for path in publicDocs {
        for number in PublicDocs.ownerCheckReferences(in: try read(path)) {
            named += 1
            #expect(checks.contains("\n\(number). "), "\(path) sends the owner to OWNER-CHECKS item \(number), which does not exist")
        }
    }
    #expect(named > 20, "only \(named) OWNER-CHECKS references found — the scan is not seeing them")
}

/// The reference scan, on samples.
@Test func theOwnerCheckScanReadsListsAndRanges() {
    #expect(PublicDocs.ownerCheckReferences(in: "see OWNER-CHECKS item 340.") == [340])
    #expect(PublicDocs.ownerCheckReferences(in: "(OWNER-CHECKS items 94 and 98)") == [94, 98])
    #expect(PublicDocs.ownerCheckReferences(in: "OWNER-CHECKS items 75–78, then M5's") == [75, 76, 77, 78])
    #expect(PublicDocs.ownerCheckReferences(in: "OWNER-CHECKS items 35 (Codex, M4), 345 (Claude) and 182. In M5")
        == [35, 345, 182])
    #expect(PublicDocs.ownerCheckReferences(in: "OWNER-CHECKS item 1 — then §8 item 6 and M2") == [1])
    #expect(PublicDocs.ownerCheckReferences(in: "OWNER-CHECKS items 35 (run it 2 times) and 182") == [35, 182],
            "a number inside a parenthesis is not an item")
}

// MARK: - The README's numbers

@Test func theReadmesNumbersAreTheCodes() throws {
    let readme = try read("README.md")
    let selection = PublicDocs.grouped(PromptBuilder.selectionCharacterCap)
    #expect(readme.contains("\(selection) characters"), "README does not say the selection cap, \(selection)")
    // D1 (M10a): no document text beyond the selection, said in so many
    // words — and M5's 2,000 characters either side no longer claimed.
    #expect(readme.contains("never sends more of\n  your document than you select"),
            "README does not say that nothing beyond the selection is sent")
    #expect(!readme.contains("either side of the selection"), "README still claims the surroundings")
    #expect(readme.contains("last \(RecallList.defaultCapacity) conversations"),
            "README does not say how many conversations recall keeps")

    let project = try read("project.yml")
    let target = try #require(project.firstMatch(of: /deploymentTarget:\n\s+macOS: "(\d+)\.0"/)?.1)
    #expect(readme.contains("macOS \(target) or later"), "README does not say macOS \(target)")
}

/// The README's privacy section names every host Glint itself contacts: the
/// one the feed and the announcements are on (`UpdateEndpoints`), and the
/// one an update the user agrees to is downloaded from — the release
/// script's download prefix, which every appcast item it makes names. The M7
/// review found the section naming the first alone.
@Test func theReadmeNamesEveryHostGlintItselfContacts() throws {
    let privacy = try #require(PublicDocs.section("## Privacy", of: try read("README.md")), "README has no privacy section")
    let script = try read("Tools/release.sh")
    let releases = try #require(script.firstMatch(of: /\nRELEASES_URL="([^"]+)"/)?.1, "release.sh names no download prefix")
    let addresses = [UpdateEndpoints.appcastString, UpdateEndpoints.announcementsString,
                     UpdateEndpoints.announcementsSignatureString, String(releases)]
    let hosts = Set(try addresses.map { try #require(URL(string: $0)?.host, "\($0) has no host") })
    #expect(hosts.count == 2, "the hosts are not the two this test was written for: \(hosts.sorted())")
    for host in hosts.sorted() {
        #expect(privacy.contains("`\(host)`"), "README's privacy section does not name \(host)")
    }
}

/// The public docs describe 1.0's skills and memories, not M5's one voice
/// (the M9 review, finding M9R-4): no `Settings › Voice`; the README and
/// the release notes name Skills and Memory, what is sent names both, and
/// every sentence about what reaches the disk names the memory exception
/// beside the pinned one — a memory note is written into the user's own
/// folder, which may sync.
@Test func thePublicDocsDescribeSkillsAndMemories() throws {
    for path in ["README.md", "SECURITY.md", "CHANGELOG.md"] {
        let text = try read(path)
        #expect(!text.contains("Settings › Voice"), "\(path) still names Settings › Voice")
        #expect(!text.contains("Your voice"), "\(path) still names onboarding's Your voice")
    }
    let readme = try read("README.md")
    #expect(readme.contains("Settings › Skills") && readme.contains("Settings › Memory"))
    #expect(readme.contains("5. **Your skills**"), "README's step 5 is not Your skills")
    let privacy = try #require(PublicDocs.section("## Privacy", of: readme))
    #expect(privacy.contains("- the skills you turned on"), "README's what-is-sent list names no skills")
    #expect(privacy.contains("- memories you saved, only ones whose people or projects are named in"),
            "README's what-is-sent names no memories, or not the rule that picks them")
    #expect(privacy.contains("with two exceptions") && privacy.contains("The second is a memory you save"),
            "README's what-is-kept names no memory exception")

    let notes = try #require(PublicDocs.section("## [1.0.0]", of: try read("CHANGELOG.md")))
    #expect(notes.contains("- Skills:") && notes.contains("- Memories:"), "the release notes add no skills or memories")
    #expect(notes.contains("except a conversation you pin") && notes.contains("and a memory you save with ⌘S and ⏎"),
            "the release notes' disk line names no memory exception")

    let security = try read("SECURITY.md")
    #expect(security.contains("a conversation you explicitly pin and a memory you explicitly save"))
    #expect(security.contains("- **Memories**:"), "SECURITY's scope has no memory bullet")
}

@Test func groupingIsTheReadmesStyle() {
    #expect(PublicDocs.grouped(20_000) == "20,000")
    #expect(PublicDocs.grouped(2_000) == "2,000")
    #expect(PublicDocs.grouped(999) == "999")
    #expect(PublicDocs.grouped(1_234_567) == "1,234,567")
}

// MARK: - RELEASING's announcements step

/// RELEASING step 11 is the checklist the owner follows each time he
/// publishes `notices.json`, so it gives the format the app reads: its
/// example parses as a signed document is parsed (`AnnouncementFeed`), and
/// the limits it states are the parser's. A document written from a step that
/// left out `sequence` is refused whole on every Mac, with only a private log
/// line to say so (the M7 review).
@Test(.enabled(if: ReleaseKit.has("docs/RELEASING.md"), ReleaseKit.privateFile))
func releasingGivesTheAnnouncementsFormatTheAppReads() throws {
    let releasing = try read("docs/RELEASING.md")
    let step = try #require(PublicDocs.section("### 11.", of: releasing), "RELEASING has no step 11")
    let example = try #require(step.firstMatch(of: /```json\n([\s\S]*?)```/)?.1,
                               "step 11 gives no notices.json example")
    let document = try AnnouncementFeed.parse(Data(String(example).utf8))
    #expect(!document.announcements.isEmpty, "step 11's example announces nothing")
    let limits = [
        "1 to \(PublicDocs.grouped(AnnouncementFeed.maxSequence))",
        "up to \(AnnouncementFeed.maxIDLength)",
        "up to \(AnnouncementFeed.maxTitleLength)",
        "up to \(AnnouncementFeed.maxBodyLength)",
        "at most \(AnnouncementFeed.maxAnnouncements)",
        "\(AnnouncementFeed.maxDocumentBytes / 1024) KiB",
    ]
    // Read as one line: a phrase may wrap anywhere.
    let flat = step.replacing(/\s+/, with: " ")
    for limit in limits {
        #expect(flat.contains(limit), "step 11 does not say \(limit), the parser's limit")
    }
    #expect(step.contains("](ARCHITECTURE.md#"), "step 11 does not link the format in ARCHITECTURE")
}

// MARK: - RELEASING's key backup

/// The file RELEASING step 4 has the owner export his EdDSA private key to is
/// one `.gitignore` refuses — the backstop its comment promises — and it is
/// imported back by the same name. The M7 review: the comment spoke of "the
/// names RELEASING gives", and RELEASING gave none.
@Test(.enabled(if: ReleaseKit.has("docs/RELEASING.md"), ReleaseKit.privateFile))
func theKeyBackupRELEASINGNamesIsIgnored() throws {
    let releasing = try read("docs/RELEASING.md").replacing(/\s+/, with: " ")
    let export = try #require(releasing.firstMatch(of: /generate_keys -x "[^"]*\/([^"\/]+)"/)?.1,
                              "step 4 names no file for the key's export")
    #expect(releasing.contains("generate_keys -f \(export)"), "the key is imported by another name than \(export)")
    let run = try ReleaseKit.bash(#"git check-ignore --no-index -q -- "$1""#, in: ReleaseKit.root,
                                  arguments: [String(export)])
    #expect(run.status == 0, "\(export), the key's export, is not ignored: \(run.output)")
}

// MARK: - SECURITY

@Test func theSecurityPolicyNamesItsChannelItsVersionsAndTheModel() throws {
    let policy = try read("SECURITY.md")
    #expect(policy.contains("https://github.com/Iskareth/glint/security/advisories/new"))
    #expect(policy.contains("](docs/THREAT-MODEL.md"), "SECURITY.md does not link the threat model")
    #expect(policy.contains("| 1.0.x |"), "SECURITY.md's supported versions do not name 1.0.x")
    #expect(try read("docs/THREAT-MODEL.md").contains("](../SECURITY.md)"), "the threat model does not link back")
}

// MARK: - Reading Markdown and Swift, just enough

enum PublicDocs {
    /// The text with fenced code blocks, code spans and HTML comments
    /// removed, each replaced by a space.
    static func prose(_ text: String) -> String {
        var out = text.replacing(/```[\s\S]*?```/, with: " ")
        out = out.replacing(/<!--[\s\S]*?-->/, with: " ")
        out = out.replacing(/`[^`\n]*`/, with: " ")
        return out
    }

    /// Every inline link and image target, in order.
    static func linkTargets(in text: String) -> [String] {
        prose(text).matches(of: /\]\(([^)\s]+)\)/).map { String($0.1) }
    }

    static func isRelative(_ target: String) -> Bool {
        target.firstMatch(of: /^[A-Za-z][A-Za-z0-9+.-]*:/) == nil
    }

    /// The body under `heading` (a line that starts with it), up to the next
    /// heading of the same level.
    static func section(_ heading: String, of text: String) -> String? {
        let lines = text.components(separatedBy: .newlines)
        guard let start = lines.firstIndex(where: { $0.hasPrefix(heading) }) else { return nil }
        let level = heading.prefix { $0 == "#" } + " "
        let rest = lines[(start + 1)...]
        let end = rest.firstIndex { $0.hasPrefix(level) } ?? lines.endIndex
        return lines[(start + 1) ..< end].joined(separator: "\n")
    }

    /// What plain text would show as raw syntax: `#` headings and `- `
    /// bullets read well as plain text and are allowed; links, code, emphasis,
    /// URLs, tags and tables are not.
    static func markupIn(_ text: String) -> [String] {
        var found: [String] = []
        let checks: [(String, String)] = [
            ("[", "a bracket (a Markdown link?)"), ("]", "a bracket (a Markdown link?)"),
            ("`", "a code span"), ("*", "an asterisk (emphasis?)"), ("_", "an underscore (emphasis?)"),
            ("://", "a URL"), ("<", "an angle bracket (HTML?)"), (">", "an angle bracket (HTML?)"),
            ("|", "a pipe (a table?)"), ("\\", "a backslash escape"),
        ]
        for (needle, name) in checks where text.contains(needle) && !found.contains(name) {
            found.append(name)
        }
        return found
    }

    /// `### T<n> — …` sections of §5, by id.
    static func threatSections(of text: String) -> [(String, String)] {
        let parts = text.components(separatedBy: "\n### ")
        return parts.dropFirst().compactMap { part in
            guard let id = part.firstMatch(of: /^(T\d+)\s/)?.1 else { return nil }
            let body = part.components(separatedBy: "\n---").first ?? part
            return (String(id), body)
        }
    }

    static func codeSpans(in line: String) -> [String] {
        line.matches(of: /`([^`]+)`/).map { String($0.1) }
    }

    struct Declarations {
        var testFunctions: Set<String>
        var testTypes: Set<String>
        var testFunctionsByFile: [String: Set<String>]
        var identifiers: Set<String>
    }

    /// Whether `name`, when it is shaped like a test citation, names
    /// something declared: a test suite (`FooTests`), a test in it
    /// (`FooTests.bar`), or a lowerCamelCase test — or, for that last shape, a
    /// product identifier the row cites beside its tests. `nil` for anything
    /// else (a flag, a path, a key, a keyword).
    static func citation(_ name: String, in declared: Declarations) -> Bool? {
        if name.wholeMatch(of: /[A-Z][A-Za-z0-9]*Tests/) != nil {
            return declared.testTypes.contains(name)
        }
        if let match = name.wholeMatch(of: /([A-Z][A-Za-z0-9]*Tests)\.([a-z][A-Za-z0-9]*)/) {
            let suite = String(match.1), test = String(match.2)
            guard declared.testTypes.contains(suite) else { return false }
            if let inFile = declared.testFunctionsByFile[suite] { return inFile.contains(test) }
            return declared.testFunctions.contains(test)
        }
        if name.wholeMatch(of: /[a-z][a-z0-9]*[A-Z][A-Za-z0-9]*/) != nil {
            return declared.testFunctions.contains(name) || declared.identifiers.contains(name)
        }
        return nil
    }

    /// What the repository's Swift declares: test functions and test types
    /// (from every package's `Tests`), and every identifier declared anywhere.
    static func swiftDeclarations(under root: URL) throws -> Declarations {
        var declared = Declarations(testFunctions: [], testTypes: [], testFunctionsByFile: [:], identifiers: [])
        // NSRegularExpression rather than Swift's Regex: the same scan over
        // every Swift file took six seconds with the latter.
        let function = try NSRegularExpression(pattern: #"\bfunc\s+([A-Za-z_][A-Za-z0-9_]*)"#)
        let type = try NSRegularExpression(pattern: #"\b(?:struct|class|enum|actor|extension)\s+([A-Z][A-Za-z0-9_]*)"#)
        let name = try NSRegularExpression(pattern: #"\b(?:var|let|case)\s+([A-Za-z_][A-Za-z0-9_]*)"#)
        for folder in ["Packages", "App", "TestBed", "Practice"] {
            let url = root.appendingPathComponent(folder)
            guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in walk {
                if file.lastPathComponent == ".build" { walk.skipDescendants(); continue }
                guard file.pathExtension == "swift" else { continue }
                let text = try String(contentsOf: file, encoding: .utf8)
                let functions = captures(function, in: text)
                let types = captures(type, in: text)
                let names = captures(name, in: text)
                declared.identifiers.formUnion(functions.union(types).union(names))
                if file.pathComponents.contains("Tests") {
                    let stem = file.deletingPathExtension().lastPathComponent
                    declared.testFunctions.formUnion(functions)
                    declared.testTypes.formUnion(types)
                    declared.testTypes.insert(stem)
                    declared.testFunctionsByFile[stem, default: []].formUnion(functions)
                }
            }
        }
        return declared
    }

    /// The OWNER-CHECKS item numbers `text` names: after each
    /// "OWNER-CHECKS item" or "items", to the end of its clause, with
    /// parentheses dropped and ranges such as 75–78 expanded.
    static func ownerCheckReferences(in text: String) -> [Int] {
        // NSRegularExpression: Swift's Regex has no lookbehind.
        guard let item = try? NSRegularExpression(pattern: #"(?<![A-Za-z0-9§.])(\d+)(?:–(\d+))?(?![0-9])"#)
        else { return [] }
        var numbers: [Int] = []
        for match in text.matches(of: /OWNER-CHECKS items?\s/) {
            var clause = String(text[match.range.upperBound...].prefix(200))
            for end in [". ", ".\n", ";", "|", " — ", "\n\n", ")."] {
                if let range = clause.range(of: end) { clause = String(clause[..<range.lowerBound]) }
            }
            clause = clause.replacing(/\([^)]*\)/, with: " ")
            let source = clause as NSString
            for found in item.matches(in: clause, range: NSRange(location: 0, length: source.length)) {
                guard let first = Int(source.substring(with: found.range(at: 1))) else { continue }
                let second = found.range(at: 2)
                let last = second.location == NSNotFound ? first : Int(source.substring(with: second)) ?? first
                numbers += Array(first ... max(first, last))
            }
        }
        return numbers
    }

    /// Every first capture group of `regex` in `text`.
    static func captures(_ regex: NSRegularExpression, in text: String) -> Set<String> {
        let source = text as NSString
        return Set(regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map {
            source.substring(with: $0.range(at: 1))
        })
    }

    /// `n` with a comma between each group of three digits, as the README
    /// writes numbers.
    static func grouped(_ n: Int) -> String {
        var digits = String(n)
        var groups: [String] = []
        while digits.count > 3 {
            groups.insert(String(digits.suffix(3)), at: 0)
            digits.removeLast(3)
        }
        groups.insert(digits, at: 0)
        return groups.joined(separator: ",")
    }
}
