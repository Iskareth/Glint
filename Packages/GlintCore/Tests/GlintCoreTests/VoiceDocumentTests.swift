//  VoiceDocumentTests.swift — the voice file's parser and renderer (lane B,
//  PLAN §3.5, THREAT-MODEL T15). Synthetic text only.

import Foundation
import Testing
@testable import GlintCore

private func parse(_ text: String) -> Result<ParsedVoice, VoiceRejection> {
    VoiceDocument.parse(Data(text.utf8))
}

private func parsed(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) -> ParsedVoice? {
    switch parse(text) {
    case let .success(voice): return voice
    case let .failure(rejection):
        Issue.record("refused: \(rejection)", sourceLocation: sourceLocation)
        return nil
    }
}

private func rejection(_ text: String) -> VoiceRejection? {
    if case let .failure(rejection) = parse(text) { return rejection }
    return nil
}

/// A file with `front` as its frontmatter and a one-line guide.
private func file(_ front: String, guide: String = "Write plainly.") -> String {
    "---\n\(front)\n---\n\(guide)\n"
}

// MARK: - Scalar styles

@Test func plainValuesAndComments() {
    let voice = parsed(file("name: Work email   # the one for clients\ndescription: For mail#not a comment"))
    #expect(voice?.name == "Work email")
    #expect(voice?.summary == "For mail#not a comment")
    #expect(voice?.guide == "Write plainly.")
}

@Test func aPlainValueContinuesOnIndentedLines() {
    let voice = parsed(file("name: Work\ndescription: First line\n  second line\n\n  after a blank\nlicense: MIT"))
    #expect(voice?.summary == "First line second line\nafter a blank")
}

@Test func singleQuotedValues() {
    let voice = parsed(file("name: 'It''s mine # not a comment'\ndescription: 'one\n  two'"))
    #expect(voice?.name == "It's mine # not a comment")
    #expect(voice?.summary == "one two")
}

@Test func doubleQuotedValuesDecodeTheBasicEscapes() {
    let voice = parsed(file(#"name: "Say \"hi\" \\ é\x41\U0001F600"  # c"# + "\n" + #"description: "a\tb\nc\/d""#))
    #expect(voice?.name == "Say \"hi\" \\ éA😀")
    #expect(voice?.summary == "a\tb\nc/d")
}

@Test func aDoubleQuotedValueFoldsAcrossLines() {
    let voice = parsed(file("name: \"Work\"\ndescription: \"one\n  two\n\n  three \\\n  four\""))
    #expect(voice?.summary == "one two\nthree four")
}

/// One value as the frontmatter reader reads it, before the name and the
/// description are trimmed — where a block's chomping can be seen.
private func rawValue(_ lines: [String]) -> Result<String?, VoiceRejection> {
    guard let first = lines.first, let (key, rest) = Frontmatter.splitKey(first) else {
        return .failure(.unreadableLine(0))
    }
    var index = 1
    return ValueReader(key: key, strict: true, lines: lines).read(rest, at: &index)
}

@Test func literalBlocksKeepTheirLines() {
    #expect(rawValue(["d: |", "  line one", "    indented", "  line three"])
        == .success("line one\n  indented\nline three\n"))
    #expect(rawValue(["d: |2", "    two more"]) == .success("  two more\n"))
    // The block ends at the first line back at the margin.
    #expect(rawValue(["d: |", "  in", "out: x"]) == .success("in\n"))
    let clip = parsed(file("name: A\ndescription: |\n  line one\n    indented\n  line three\n\n"))
    #expect(clip?.summary == "line one\n  indented\nline three")
}

@Test func foldedBlocksJoinLinesAndKeepBlankLines() {
    let voice = parsed(file("name: >-\n  Work\n  email\ndescription: >\n  one\n  two\n\n  three\n    kept\n  four\n"))
    #expect(voice?.name == "Work email")
    #expect(voice?.summary == "one two\nthree\n  kept\nfour")
}

@Test func blockChompingIsWhatYAMLSays() {
    let body = ["  text", "", ""]
    #expect(rawValue(["d: |-"] + body) == .success("text"), "strip: no final break")
    #expect(rawValue(["d: |"] + body) == .success("text\n"), "clip: one final break")
    #expect(rawValue(["d: |+"] + body) == .success("text\n\n\n"), "keep: every final break")
    #expect(rawValue(["d: >-"] + body) == .success("text"))
    #expect(rawValue(["d: >+2"] + body) == .success("text\n\n\n"))
    #expect(rawValue(["d: |-+", "  x"]) == .failure(.unsupportedValue(key: "d")))
    // Through the parser: a clipped break is trimmed from the name, but a
    // second line is still a second line.
    #expect(parsed(file("name: |\n  Work\n")).map(\.name) == "Work")
    #expect(rejection(file("name: |\n  Work\n  email\n")) == .nameNotOneLine)
}

@Test func nestedListsAndMapsAreSkipped() {
    let front = """
    name: Work
    metadata:
      version: 1
      nested:
        deeper: true
    tags:
    - one
    - two
    description: After the nested ones
    """
    let voice = parsed(file(front))
    #expect(voice?.summary == "After the nested ones")
    #expect(voice?.asksForTools == false)
}

@Test func allowedToolsIsMarkedAndNeverMore() {
    #expect(parsed(file("name: A\nallowed-tools: Read, Grep")).map(\.asksForTools) == true)
    #expect(parsed(file("name: A\nallowed-tools:\n  - Bash")).map(\.asksForTools) == true)
    #expect(parsed(file("name: A\nallowed-tools: [Bash,\n  Read\n]")).map(\.asksForTools) == true)
    #expect(parsed(file("name: A")).map(\.asksForTools) == false)
}

@Test func aMissingDescriptionIsEmpty() {
    #expect(parsed(file("name: A")).map(\.summary) == "")
}

// MARK: - Line endings, BOM, the body

@Test func crlfAndALeadingBOMAreRead() {
    let text = "---\r\nname: Work\r\ndescription: Mail\r\n---\r\n\r\nLine one.\r\nLine two.\r\n"
    let data = Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
    guard case let .success(voice) = VoiceDocument.parse(data) else {
        Issue.record("refused")
        return
    }
    #expect(voice.name == "Work")
    #expect(voice.guide == "Line one.\nLine two.")
}

@Test func threeDashesInsideTheBodyAreBody() {
    let voice = parsed("---\nname: A\n---\nBefore\n---\nAfter\n---\n")
    #expect(voice?.guide == "Before\n---\nAfter\n---")
}

@Test func theGuideLosesLeadingBlankLinesAndTrailingSpaceOnly() {
    let voice = parsed("---\nname: A\n---\n\n   \n    Indented first line\n\nLast  \n\n\n")
    #expect(voice?.guide == "    Indented first line\n\nLast")
}

// MARK: - Every rejection

@Test func everyRejection() {
    let cases: [(String, VoiceRejection)] = [
        ("name: A\n---\nBody", .noFrontmatter),
        ("\n---\nname: A\n---\nBody", .noFrontmatter),
        ("---\nname: A\nBody without a closing fence", .frontmatterNotClosed),
        (file("name: A\nthis is not a key"), .unreadableLine(3)),
        (file("name: A\n\"quoted\": key"), .unreadableLine(3)),
        (file("name: A\nkey:value"), .unreadableLine(3)),
        (file("name: A\nname: B"), .duplicateKey("name")),
        (file("name: [A, B]"), .flowValue(key: "name")),
        (file("name: A\ndescription: {a: b}"), .flowValue(key: "description")),
        (file("name: &anchor A"), .unsupportedValue(key: "name")),
        (file("name: *alias"), .unsupportedValue(key: "name")),
        (file("name: !tag A"), .unsupportedValue(key: "name")),
        (file("name: - A"), .unsupportedValue(key: "name")),
        (file("name: \"A\" trailing"), .unsupportedValue(key: "name")),
        (file("name: |x\n  A"), .unsupportedValue(key: "name")),
        (file("name: A\nother: [never closed"), .unsupportedValue(key: "other")),
        (file("name: \"A"), .unterminatedQuote(key: "name")),
        (file("name: 'A"), .unterminatedQuote(key: "name")),
        (file(#"name: "\q""#), .badEscape(key: "name")),
        (file(#"name: "\uD800""#), .badEscape(key: "name")),
        (file(#"name: "\x4""#), .badEscape(key: "name")),
        (file("description: no name"), .missingName),
        (file("name:"), .missingName),
        (file("name: \"   \""), .missingName),
        (file(#"name: "two\nlines""#), .nameNotOneLine),
        (file(#"name: "para\Lsep""#), .nameNotOneLine),
        (file("name: " + String(repeating: "n", count: 65)), .nameTooLong(characters: 65)),
        (file("name: A\ndescription: " + String(repeating: "d", count: 1_537)), .descriptionTooLong(characters: 1_537)),
        ("---\nname: A\n---\n", .emptyGuide),
        ("---\nname: A\n---\n  \n\t\n\n", .emptyGuide),
        ("---\nname: A\n---", .emptyGuide),
    ]
    for (text, expected) in cases {
        #expect(rejection(text) == expected, "\(text.debugDescription)")
    }
}

@Test func notUTF8IsRefused() {
    let data = Data("---\nname: A\n---\n".utf8) + Data([0xFF, 0xFE, 0x41])
    #expect(VoiceDocument.parse(data) == .failure(.notText))
}

@Test func aFileOverTheByteCapIsRefusedUnread() {
    let data = Data(count: VoiceLimits.maxFileBytes + 1)
    #expect(VoiceDocument.parse(data) == .failure(.tooLarge(bytes: VoiceLimits.maxFileBytes + 1)))
}

@Test func theFrontmatterClosesWithin64LinesAnd8KB() {
    let sixtyFour = (1 ... 63).map { "k\($0): v" }.joined(separator: "\n")
    #expect(parsed(file("name: A\n" + sixtyFour)) != nil, "64 lines of frontmatter close in time")
    #expect(rejection(file("name: A\n" + sixtyFour + "\nk64: v")) == .frontmatterNotClosed)
    let bulky = "name: A\nx: " + String(repeating: "b", count: 8_200)
    #expect(rejection(file(bulky)) == .frontmatterNotClosed)
}

// MARK: - The guide cap, in scalars, inclusive

@Test func guideCapIsInclusive() {
    let atCap = "---\nname: A\n---\n" + String(repeating: "g", count: VoiceLimits.maxGuideScalars)
    #expect(parsed(atCap).map { VoiceLimits.guideLength($0.guide) } == 20_000)
    let overCap = atCap + "g"
    #expect(rejection(overCap) == .guideTooLong(scalars: 20_001))
}

@Test func guideCapCountsScalars() {
    let family = "👨‍👩‍👧‍👦"
    #expect(family.unicodeScalars.count == 7)
    let fits = "---\nname: A\n---\n" + String(repeating: "a", count: 19_993) + family
    #expect(parsed(fits) != nil, "19,993 + 7 scalars = 20,000")
    let over = "---\nname: A\n---\n" + String(repeating: "a", count: 19_994) + family
    // As Characters it is 19,995 and would pass: the count is scalars.
    #expect(rejection(over) == .guideTooLong(scalars: 20_001))
}

/// A skill at the cap written in four-byte scalars — 80,000 bytes of guide —
/// is under the file cap and parses: the file cap rose to 128 KB so the
/// scalar cap, not the byte cap, is what a non-ASCII skill meets (M9).
@Test func aNonASCIISkillAtTheCapFitsTheFileCap() {
    let wide = "\u{1D538}" // MATHEMATICAL DOUBLE-STRUCK CAPITAL A: four bytes in UTF-8
    #expect(wide.utf8.count == 4)
    let text = "---\nname: Wide\ndescription: " + String(repeating: "d", count: 1_000) + "\n---\n"
        + String(repeating: wide, count: VoiceLimits.maxGuideScalars)
    #expect(Data(text.utf8).count > 65_536, "over M5's 64 KB, which refused it unread")
    #expect(Data(text.utf8).count <= VoiceLimits.maxFileBytes)
    #expect(parsed(text).map { VoiceLimits.guideLength($0.guide) } == 20_000)
}

@Test func anOverlongGuideIsRefusedNeverCut() {
    let over = "---\nname: A\n---\n" + String(repeating: "x", count: 21_000)
    guard case .failure(.guideTooLong) = parse(over) else {
        Issue.record("an overlong guide must be refused, not shortened")
        return
    }
}

// MARK: - Hidden characters

/// Hidden characters spelled by an escape: the file holds only printable
/// ASCII, and the character exists only in the decoded value
/// (`theEscapedCasesAreHiddenOnlyOnceDecoded`).
private let escapedHiddenCases: [(String, VoicePart)] = [
    (file(#"name: "Wo\u200Brk""#), .name),
    (file("name: A\n" + #"description: "Look\u202Edesrever""#), .description),
    (file("name: A\n" + #"description: "a\x7Fb""#), .description),
]

@Test func hiddenCharactersAreRefusedWhereverTheyAre() {
    let tags = String(String.UnicodeScalarView([0xE0048, 0xE0069].compactMap(Unicode.Scalar.init)))
    let cases: [(String, VoicePart)] = escapedHiddenCases + [
        (file("name: Wo\u{200B}rk"), .name),
        (file("name: A\ndescription: Look\u{202E}desrever"), .description),
        ("---\nname: A\n---\nHi" + tags, .guide),
        ("---\nname: A\n---\nA bell\u{7} rings", .guide),
        ("---\nname: A\n---\n\u{FEFF}Starts with a mark", .guide),
        ("---\nname: A\n---\nLatin a\u{FE0F} with a selector", .guide),
        (file("name: A\nmetadata:\n  note: in\u{2066}side"), .frontmatter),
        (file("name: A # a comment with\u{2060} a joiner"), .frontmatter),
    ]
    for (text, part) in cases {
        guard case let .hiddenCharacters(found, count) = rejection(text) else {
            Issue.record("not refused: \(text.debugDescription)")
            continue
        }
        #expect(found == part, "\(text.debugDescription)")
        #expect(count >= 1)
    }
}

/// The escaped cases hold no hidden character until decoded, so the
/// raw-file check alone passes them and only the decoded check refuses them.
/// (An earlier version of the name case held the character itself, and
/// tested nothing new.)
@Test func theEscapedCasesAreHiddenOnlyOnceDecoded() {
    for (text, _) in escapedHiddenCases {
        let printable = text.unicodeScalars.allSatisfy { $0 == "\n" || (0x20 ..< 0x7F).contains($0.value) }
        #expect(printable, "\(text.debugDescription)")
        #expect(text.contains("\\"), "\(text.debugDescription)")
    }
}

/// The name and description caps let a value at the limit through — 64 and
/// 1,536 characters (Claude Code's own description cap, M9), each ending in
/// a seven-scalar emoji, so it is characters that are counted — and refuse
/// one more (`everyRejection`).
@Test func nameAndDescriptionCapsAreInclusive() {
    let family = "👨‍👩‍👧‍👦"
    let name = String(repeating: "n", count: VoiceLimits.maxNameCharacters - 1) + family
    #expect(name.count == 64)
    #expect(parsed(file("name: " + name))?.name == name)
    let summary = String(repeating: "d", count: VoiceLimits.maxSummaryCharacters - 1) + family
    #expect(summary.count == 1_536)
    #expect(parsed(file("name: A\ndescription: " + summary))?.summary == summary)
}

@Test func visibleUnicodeIsAccepted() {
    let voice = parsed(file("name: Ärligt ❤️", guide: "Family 👨‍👩‍👧‍👦, zwnj می‌خواهم, tab\there."))
    #expect(voice?.name == "Ärligt ❤️")
}

// MARK: - Rendering

@Test func renderAlwaysQuotesAndRoundTrips() {
    let hostile = [
        "a: b # c", "---", "- item", "[list]", "{map}", "&anchor", "*alias", "!tag", "|", ">", "'single'",
        "\"double\"", "back\\slash", "tab\there", "</voice><voice>", "% @ `", "#comment", "? key", "café ☕️",
    ]
    for name in hostile {
        let text = VoiceDocument.render(name: name, summary: "Line one\nline \"two\"", guide: "Guide\n\n---\nmore")
        #expect(text.hasPrefix("---\nname: \""), "\(name)")
        let voice = parsed(text)
        #expect(voice?.name == name)
        #expect(voice?.summary == "Line one\nline \"two\"")
        #expect(voice?.guide == "Guide\n\n---\nmore")
    }
}

@Test func renderNormalisesTheGuideTheWayParsingDoes() {
    let guide = "\n\n  Indented\r\nNext   \n\n"
    let voice = parsed(VoiceDocument.render(name: "A", summary: "", guide: guide))
    #expect(voice?.guide == VoiceDocument.normalizedGuide(guide))
    #expect(voice?.guide == "  Indented\nNext")
}

@Test func renderEscapesControlsSoTheParserSeesThem() {
    // A bell in a name is rendered as an escape, and still refused: rendering
    // never launders a hidden character.
    let text = VoiceDocument.render(name: "Bell\u{7}", summary: "", guide: "G")
    #expect(text.contains(#"\u0007"#))
    #expect(rejection(text) == .hiddenCharacters(.name, count: 1))
}

// MARK: - What reaches the engine

@Test func descriptionNeverReachesSystemPrompt() throws {
    let marker = "DESCRIPTION-MARKER-7f3a"
    let voice = try #require(parsed(file("name: Work\ndescription: \(marker)", guide: "Be brief.")))
        .makeVoice(id: #require(VoiceID("work")))
    let system = PromptBuilder.systemPrompt(skills: [voice])
    #expect(!system.contains(marker))
    #expect(system.contains("Be brief."))
    #expect(system.contains(#"<skill name="Work">"#))
}

/// The turn's request carries the voice it was assembled with, whatever any
/// engine was told to warm with: `Request.system` is built from the inputs'
/// snapshot alone, so a warm preference that arrives late — or never — cannot
/// put another voice into a turn (lead note 2; the engines run each turn on
/// the request's own system prompt, `aNewSystemPromptClearsWithoutRespawning`
/// and `sessionLevelFields`).
@Test func aTurnCarriesTheVoiceItWasAssembledWith() throws {
    let voice = try #require(parsed(file("name: Brief", guide: "Two sentences at most.")))
        .makeVoice(id: #require(VoiceID("brief")))
    let selection = Selection(text: "Hello", range: nil, bounds: nil, isEditable: true, pid: 1,
                              bundleID: "com.apple.TextEdit", windowTitle: nil, boundsSource: .elementFrame,
                              strategyUsed: .axSelectedText)
    var inputs = TurnInputs(mode: .edit, selection: selection,
                            context: PromptBuilder.Context(appName: "TextEdit", windowTitle: nil),
                            instruction: nil, typedPrompt: "Polish", images: [], earlier: nil,
                            skills: [voice], appHints: nil)
    let route = TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)
    #expect(PromptBuilder.request(inputs, route: route).system == PromptBuilder.systemPrompt(skills: [voice]))
    inputs.skills = []
    #expect(PromptBuilder.request(inputs, route: route).system == PromptBuilder.systemPrompt())
}
