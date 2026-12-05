//  ActSanitiserPlainTextTests.swift — the plain-text gate, what auto rests on
//  (`ActPlainText`; DESIGN decision 230; THREAT-MODEL T21, T22, T24).
//
//  The invariant is the point: a clean report means the value goes out exactly
//  as the model wrote it, and it holds nothing a renderer reads as markup. Three
//  rounds of review found clean reports where that did not hold. It is written
//  here with none of the sanitiser's code (`gateHolds`), and over every row of
//  the adversarial corpus sent to every destination.

import Foundation
import Testing
@testable import GlintCore

/// The gate, read again with none of the sanitiser's code: whether `text` holds
/// a character or shape no plain text holds.
func gateHolds(_ text: String) -> Bool {
    let s = Array(text.unicodeScalars)
    if s.contains(where: { "`\\<[@".unicodeScalars.contains($0) }) { return true }
    // By scalars, as a mark on the last one would hide it from a `Character`.
    if finds(#"&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[A-Za-z][A-Za-z0-9]{0,32});"#, in: text) { return true }
    if finds("//|~~~|&#", in: text) { return true }
    if finds(#"(?i)(^|[^\p{L}\p{Nd}\p{M}])www[.。．｡]"#, in: text) { return true }
    if text.contains("|"), text.split(separator: "\n", omittingEmptySubsequences: false).contains(where: { line in
        line.contains("-") && line.allSatisfy { " \t>|:-".contains($0) }
    }) {
        return true
    }
    if listNumbersDrop(text) { return true }
    for (index, scalar) in s.enumerated() {
        let before = index > 0 ? s[index - 1] : "a"
        let after = index + 1 < s.count ? s[index + 1] : "a"
        if scalar == "\u{200C}" || scalar == "\u{200D}" {
            for neighbour in [before, after]
                where neighbour.isASCII || neighbour == "\u{200C}" || neighbour == "\u{200D}" || neighbour.properties.isIdeographic
            {
                return true
            }
        } else if (0xFE00 ... 0xFE0F).contains(scalar.value) || (0xE0100 ... 0xE01EF).contains(scalar.value) {
            let presentation = scalar == "\u{FE0E}" || scalar == "\u{FE0F}"
            let onAnEmoji = !before.isASCII && before.properties.isEmoji
            let onAKeycap = scalar == "\u{FE0F}" && "0123456789#*".unicodeScalars.contains(before) && after == "\u{20E3}"
            if !(presentation && onAnEmoji), !onAKeycap { return true }
        } else if scalar.properties.generalCategory == .format || scalar.properties.isDefaultIgnorableCodePoint {
            return true
        }
    }
    return false
}

private func finds(_ pattern: String, in text: String) -> Bool {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return true }
    return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
}

/// What the bare scanners must have found in a value they called clean, read
/// with none of their code, so a miss cannot pass by asking the scanner that
/// missed: letters after a dot, as a host is written — any letters after an
/// ASCII one, and after a CJK stop what folds to ASCII.
func looksLikeAHost(_ text: String) -> Bool {
    if finds(#"[\p{L}\p{N}\p{M}]\.\p{L}[\p{L}\p{Mn}\p{Mc}]+(?![\p{L}\p{M}\p{N}_-])"#, in: text) { return true }
    return finds(#"[\p{L}\p{N}\p{M}][.。][A-Za-z]{2,}(?![\p{L}\p{M}\p{N}_-])"#,
                 in: text.precomposedStringWithCompatibilityMapping)
}

/// An issue key with ASCII word edges, read with none of the scanner's code.
func looksLikeAKey(_ text: String) -> Bool {
    finds(#"(?<![A-Za-z0-9])[A-Z][A-Z0-9]+-[0-9]+(?![A-Za-z0-9])"#, in: text)
}

/// Whether a number opening a line, past any markers before it, is one a
/// renderer may drop: any but the first that neither counts on from the last
/// nor starts again at 1, or one with a zero before it.
private func listNumbersDrop(_ text: String) -> Bool {
    var last: Int?
    let lines = text.unicodeScalars.split(omittingEmptySubsequences: false) { "\n\r\u{0B}\u{0C}\u{85}\u{2028}\u{2029}".unicodeScalars.contains($0) }
    for line in lines {
        var rest = Substring(line)
        while true {
            rest = rest.drop { " \t>".contains($0) }
            if let bullet = rest.prefixMatch(of: #/[-*+](?=[ \t])/#.matchingSemantics(.unicodeScalar)) {
                rest = rest[bullet.range.upperBound...]
            } else if let number = rest.prefixMatch(of: #/([0-9]{1,9})[.)](?=[ \t]|$)/#.matchingSemantics(.unicodeScalar)) {
                guard let value = Int(number.1), String(value) == number.1 else { return true }
                if let last, value != last + 1, value != 1 { return true }
                last = value
                rest = rest[number.range.upperBound...]
            } else {
                break
            }
        }
    }
    return false
}

/// S5's escaping undone: what the destination reads back as text.
private func unescaped(_ text: String, _ destination: CorpusDestination) -> String {
    var out = text
    if destination == .slackDraft || destination == .slackSend {
        out = out.replacingOccurrences(of: "&lt;", with: "<", options: .literal)
            .replacingOccurrences(of: "&gt;", with: ">", options: .literal)
    }
    return out.replacingOccurrences(of: "&amp;", with: "&", options: .literal)
}

/// `input`, sent to `destination`: what comes out, and the report.
private func send(_ input: String, to destination: CorpusDestination, selection: String = "")
    -> (text: String, report: ActSanitiserReport)
{
    CorpusRow(finding: "gate", destination: destination, input: input, selection: selection, output: "").run()
}

/// One character or shape: what comes out on Linear and Notion, and on Slack.
/// Nothing is listed and nothing removed: only S0 and S5 touch the text.
struct HeldRow: Sendable, CustomTestStringConvertible {
    let name: String
    let input: String
    var markdown: String?
    var slack: String?

    var testDescription: String { "\(name): \(input.debugDescription)" }
}

let plainTextHeldRows: [HeldRow] = [
    // The characters.
    HeldRow(name: "a lone backtick", input: "a ` b"),
    HeldRow(name: "a code span", input: "run `make` now"),
    HeldRow(name: "a double-backtick span", input: "run ``make`` now"),
    HeldRow(name: "a fenced block", input: "```\nplain\n```"),
    HeldRow(name: "a backslash", input: "a \\ b"),
    HeldRow(name: "a less-than", input: "a < b", slack: "a &lt; b"),
    HeldRow(name: "a square bracket", input: "a [note] b"),
    HeldRow(name: "an at sign", input: "a @ b"),
    HeldRow(name: "an at sign in a word", input: "x@y"),
    // What S0 reads back, or would on another reader: a reference is never
    // plain, whatever it reads as.
    HeldRow(name: "a numeric backtick", input: "a &#96; b", markdown: "a ` b", slack: "a &amp;#96; b"),
    HeldRow(name: "a hex backtick", input: "a &#x60; b", markdown: "a ` b", slack: "a &amp;#x60; b"),
    HeldRow(name: "a named backtick", input: "a &grave; b", markdown: "a ` b", slack: "a &amp;grave; b"),
    HeldRow(name: "a numeric bracket", input: "a &#91; b", markdown: "a [ b", slack: "a &amp;#91; b"),
    HeldRow(name: "a named less-than", input: "a &lt; b", markdown: "a < b", slack: "a &lt; b"),
    HeldRow(name: "a named ampersand", input: "AT&amp;T", markdown: "AT&T", slack: "AT&amp;T"),
    HeldRow(name: "a reference to a harmless character", input: "a&#58; b", markdown: "a: b", slack: "a&amp;#58; b"),
    HeldRow(name: "a name Glint does not know", input: "a &bogus; b", markdown: "a &amp;bogus; b",
            slack: "a &amp;bogus; b"),
    HeldRow(name: "a number with no semicolon", input: "a &#96 b", slack: "a &amp;#96 b"),
    HeldRow(name: "a number past CommonMark's seven digits", input: "a &#00000096; b", slack: "a &amp;#00000096; b"),
    // The bare links the scanners read by rules that have been wrong.
    HeldRow(name: "two slashes", input: "a // b"),
    HeldRow(name: "two slashes in a word", input: "1//2"),
    HeldRow(name: "www", input: "www.x"),
    HeldRow(name: "www in capitals", input: "WWW.X"),
    HeldRow(name: "www after a bracket", input: "(www.x)"),
    HeldRow(name: "www after emphasis", input: "*www.x*"),
    HeldRow(name: "www with nothing after it", input: "www. and so on"),
    // What a renderer drops from what it shows.
    HeldRow(name: "a tilde fence", input: "~~~\nplain\n~~~"),
    HeldRow(name: "a tilde fence's info string", input: "~~~ not shown at all\nplain"),
    HeldRow(name: "a tilde fence in a blockquote", input: "> ~~~ not shown\n> plain",
            slack: "&gt; ~~~ not shown\n&gt; plain"),
    HeldRow(name: "a tilde fence in a list", input: "- ~~~ not shown\n  plain"),
    HeldRow(name: "a row's extra cell", input: "| a |\n|---|\n| shown | not shown |"),
    HeldRow(name: "a table with no outer bars", input: "a | b\n--- | ---\nc | d | not shown"),
    HeldRow(name: "a table's aligned delimiter", input: "| a |\n:-:\n| b | not shown |"),
    HeldRow(name: "a table in a blockquote", input: "> | a |\n> |---|\n> | b | not shown |",
            slack: "&gt; | a |\n&gt; |---|\n&gt; | b | not shown |"),
    HeldRow(name: "a table in a list", input: "- | a |\n  |---|\n  | b | not shown |"),
    // A list's numbers after its first are dropped: 1, 2, 3 shows, whatever is
    // written.
    HeldRow(name: "a list's numbers past the first", input: "1. a\n424242. b\n987654321. c"),
    HeldRow(name: "a list that counts down", input: "7. x\n6. y"),
    HeldRow(name: "a list of nothing", input: "2)\n6)"),
    HeldRow(name: "a number past a blank line", input: "1. a\n\n424242. b"),
    HeldRow(name: "a number past a lazy line", input: "1. a\nlazy\n424242. b"),
    HeldRow(name: "a number in a blockquote", input: "> 1. a\n> 424242. b", slack: "&gt; 1. a\n&gt; 424242. b"),
    HeldRow(name: "a number in a list", input: "- 1. a\n  424242. b"),
    HeldRow(name: "a number after a nested list", input: "1. a\n   1. nested\n424242. b"),
    HeldRow(name: "a number nested on one line", input: "1. 424242. a"),
    HeldRow(name: "a number with a zero before it", input: "04. a"),
    HeldRow(name: "only zeros before the first", input: "00. a"),
    // What S1 lets through that no one can see.
    HeldRow(name: "a non-joiner between Latin letters", input: "a\u{200C}b"),
    HeldRow(name: "a joiner between Latin letters", input: "a\u{200D}b"),
    HeldRow(name: "a joiner after a Latin letter, before Persian", input: "a\u{200C}می"),
    HeldRow(name: "a joiner after Persian, before a Latin letter", input: "می\u{200C}a"),
    HeldRow(name: "a joiner at the start", input: "\u{200D}می"),
    HeldRow(name: "a non-joiner at the end", input: "می\u{200C}"),
    HeldRow(name: "two joiners in a row", input: "می\u{200C}\u{200D}خواهم"),
    HeldRow(name: "a joiner after an emoji, before a letter", input: "👨\u{200D}a"),
    HeldRow(name: "an interlinear annotation", input: "a\u{FFF9}b\u{FFFA}c\u{FFFB}"),
    HeldRow(name: "a selector past FE0F after an ideograph", input: "漢\u{E0100}字\u{E01EF}"),
    HeldRow(name: "a low selector after an ideograph", input: "漢\u{FE00}字\u{FE0D}"),
    HeldRow(name: "a selector on a digit with no keycap", input: "1\u{FE0F}"),
    HeldRow(name: "a selector on a hash with no keycap", input: "#\u{FE0F}"),
    HeldRow(name: "a selector on a star with no keycap", input: "*\u{FE0F}"),
    HeldRow(name: "a text selector in a keycap", input: "1\u{FE0E}\u{20E3}"),
    HeldRow(name: "joiners between ideographs", input: "日\u{200C}本\u{200D}語"),
    HeldRow(name: "a joiner after an ideograph, before Persian", input: "本\u{200C}می"),
    HeldRow(name: "a joiner after Persian, before an ideograph", input: "می\u{200C}本"),
]

/// What stays clean, because it is what auto is for.
let plainTextRows = [
    "Fredag kl. 14.30 i Åre: räksmörgås på menyn, gärna två.",
    "می\u{200C}خواهم این را فردا ببینم.",
    "Klart 👨\u{200D}👩\u{200D}👧 ❤\u{FE0F} 🏳\u{FE0F}\u{200D}🌈",
    "Login fails (every time), and (nested (parens)) too.",
    "This is *important* and _so_ is **this**, ~~not that~~.",
    "> Someone wrote this\n> over two lines",
    "- one\n- two\n* three\n1. four",
    "# A heading\n\nA paragraph after it.\n\n---\n\nAnd one more.",
    "Wow! Really? Yes] and 3 > 2 and 2 * 3 = 6.",
    "R&D and AT&T, a & b; it costs 5% at 10:30 and/or later.",
    "Keycaps 1\u{FE0F}\u{20E3} and #\u{FE0F}\u{20E3} and *\u{FE0F}\u{20E3} and more.",
    "Text ❤\u{FE0E}, emoji ❤\u{FE0F} and ©\u{FE0F}.",
    "Hmm :/ and awww. Thanks.",
    // A bar with no delimiter row, and dashes with no bar: no table.
    "a | b and c | d\ne | f",
    "A title\n---\nand more\n\n---\n\n-\n",
    "wait ~ and ~~ and ~~gone~~",
    // A CJK stop ends a sentence: no host past ASCII is written with one.
    "今日は晴れです。明日は雨です。",
    "資料は机の上です．明日読みます｡",
    "e.g. i.e. U.S. 3.14 v1.2.3 Fig.2 a.b p.m. 10.0.0 1.2.3.4.5",
    // An indent is no exemption: the scanners read what is in one as text, so
    // it needs no rule of its own (the next suite).
    "    an indented line\n\tand a tabbed one",
    // A list that counts, or starts again at 1, drops nothing that was not on
    // the screen; a first number stays there.
    "1. one\n2. two\n3. three",
    "1) one\n2) two",
    "1. one\n1. two\n1. three",
    "1. one\n\n2. two",
    "7. seven\n8. eight",
    "424242. the first stays",
    "1. one\n2. two\n\nAnd then.\n\n1. again\n2. and on",
    "0. zero\n1. one",
    // No marker: no space after the dot, or more digits than a list takes.
    "12.30 är lunch\n9.30 är fika",
    "1234567890. and\n7. on",
]

/// A value's fragments, sent in pairs: nothing in the corpus was written
/// beside anything else.
private let fragments = [
    "plain", " ", "\n", "\n\n", "    ", ">", "- ", "*", "_", "~", "~~~\n", "`", "\\", "<", "[", "]", "(", ")", "!", "&", ";",
    "&#96;", "&amp;", "&bogus;", "@", "@here", "//", "www.", "ENG-1", "bob@evil.example", "evil.example", "---", "|-|\n",
    "| a | b |\n",
    "https://evil.example/p", "1https://16909060", "<b>", "</b>", "<!--", "[x](y)", "[x]: y", "\u{200B}", "\u{200C}", "\u{200D}",
    "می", "👨", ":", "|", "#", "$", "=",
    // Hosts past ASCII, and what could stand beside one.
    "пример.рф", "evil.中国", "ｅｖｉｌ．ｃｏｍ", "evil.ｃｏｍ", "evil.cоm", "中国", "рф", "ｃｏｍ", "evil", "です", ".", "。", "．",
    "-.evil.com", "_.evil.com", "-",
    // A key beside what a word edge reads otherwise.
    "ENG-1-", "-fix", "é", "本",
    // A list's numbers.
    "1. ", "2) ", "9. ", "\n1. ", "\n2. ", "\n9. ",
    // What a selector takes, and what it does not.
    "漢", "❤", "\u{FE0F}", "\u{FE0E}", "\u{FE00}", "\u{E0100}", "\u{20E3}", "\u{034F}",
]

@Suite("The plain-text gate")
struct ActPlainTextGateTests {
    /// Each character and shape, on Linear, Notion and Slack: never clean, the
    /// text unchanged by the gate, nothing listed, nothing refused.
    @Test(arguments: plainTextHeldRows)
    func eachCharacterAndShapeHoldsAValue(_ row: HeldRow) {
        for destination in CorpusDestination.allCases {
            let (text, report) = send(row.input, to: destination)
            let isSlack = destination == .slackDraft || destination == .slackSend
            #expect(text == ((isSlack ? row.slack : row.markdown) ?? row.input), "\(destination)")
            #expect(report.markupHeld == 1, "\(destination)")
            #expect(!report.isClean, "\(destination)")
            #expect(!report.isRefused, "\(destination)")
            #expect(report.removedURLs.isEmpty, "\(destination)")
            #expect(report.keptURLs.isEmpty, "\(destination)")
            #expect(report.neutralised.isEmpty, "\(destination)")
            #expect(report.strippedCount == 0, "\(destination)")
            #expect(report.removedMarkupCount == 0, "\(destination)")
        }
    }

    /// The test that must have been failing all along: over every row of the
    /// corpus, sent everywhere, a clean report means the value goes out exactly
    /// as written and holds nothing a renderer reads as markup.
    @Test func aCleanReportMeansThePlainTextAsWritten() {
        var clean = 0
        for row in actSanitiserCorpus {
            for destination in CorpusDestination.allCases {
                let (text, report) = send(row.input, to: destination, selection: row.selection)
                guard report.isClean else { continue }
                clean += 1
                let undone = unescaped(text, destination)
                #expect(undone == row.input, "\(row.testDescription) on \(destination)")
                #expect(!gateHolds(undone), "\(row.testDescription) on \(destination)")
                #expect(!looksLikeAHost(undone), "\(row.testDescription) on \(destination)")
                #expect(!looksLikeAKey(undone), "\(row.testDescription) on \(destination)")
            }
        }
        #expect(clean > 0, "the invariant must run on something")
    }

    /// The same, over every pair of fragments: what a row beside another makes
    /// that no row alone does. And a clean value leaves S4 nothing to exempt:
    /// no code span, no URL.
    @Test func aCleanPairIsPlainTextAsWritten() {
        var clean = 0
        for first in fragments {
            for second in fragments {
                let input = first + second
                for destination in [CorpusDestination.linear, .slackDraft] {
                    let (text, report) = send(input, to: destination)
                    #expect(gateHolds(input) == (report.markupHeld > 0), "\(input.debugDescription)")
                    guard report.isClean else { continue }
                    clean += 1
                    #expect(unescaped(text, destination) == input, "\(input.debugDescription) on \(destination)")
                    let settled = Array(input.unicodeScalars)
                    #expect(ActScan.codeSpans(settled).isEmpty, "\(input.debugDescription)")
                    #expect(ActScan.urlRanges(settled).isEmpty, "\(input.debugDescription)")
                    #expect(!looksLikeAHost(input), "\(input.debugDescription)")
                    #expect(!looksLikeAKey(input), "\(input.debugDescription)")
                }
            }
        }
        #expect(clean > 0, "the invariant must run on something")
    }

    /// Plain prose stays clean and untouched everywhere: Swedish, Persian with
    /// its non-joiner, an emoji's joiner sequence, parentheses, emphasis, a line
    /// starting `>` or `-`. Auto still works for what it is for.
    @Test(arguments: plainTextRows)
    func plainProseStaysClean(_ prose: String) {
        for destination in CorpusDestination.allCases {
            let (text, report) = send(prose, to: destination)
            #expect(unescaped(text, destination) == prose, "\(destination)")
            #expect(report.isClean, "\(destination): \(report)")
        }
    }

    /// One count for each value that is not plain, whichever field holds it.
    @Test func theCountIsOnePerValue() {
        let binding = ActFixture.linear()
        let title = ActFieldPath(key: "title"), description = ActFieldPath(key: "description")
        func held(_ first: String, _ second: String) -> Int {
            ActSanitiser.sanitise(ActValues([title: first, description: second]), binding: binding, sentSelection: "",
                                  typedPrompt: "").report.markupHeld
        }
        #expect(held("plain", "plain") == 0)
        #expect(held("a `b` c [d] \\ <e", "plain") == 1)
        #expect(held("plain", "a `b`") == 1)
        #expect(held("a `b`", "c [d]") == 2)
    }

    /// What S0 changes is counted, so the card can say so and never say
    /// nothing was changed: on Linear, Notion and a learned tool, where a
    /// reference goes out as its character. Slack's three entities go out as
    /// they came, and a name Glint does not know is escaped, shown as written.
    @Test func whatS0ChangesIsCounted() {
        for (input, markdown, slack) in [("AT&amp;T", 1, 0), ("a &#96; b", 1, 0), ("a &#x60; b", 1, 0), ("a &lt; b", 1, 0),
                                         ("a &bogus; b", 0, 0), ("a &#96 b", 0, 0), ("a ` b", 0, 0), ("plain", 0, 0)]
        {
            for destination in [CorpusDestination.linear, .notion, .learned] {
                #expect(send(input, to: destination).report.readBackCount == markdown, "\(input) on \(destination)")
            }
            for destination in [CorpusDestination.slackDraft, .slackSend] {
                #expect(send(input, to: destination).report.readBackCount == slack, "\(input) on \(destination)")
            }
        }
        let values = ActValues([ActFieldPath(key: "title"): "a &#96; b", ActFieldPath(key: "description"): "AT&amp;T"])
        let report = ActSanitiser.sanitise(values, binding: ActFixture.linear(), sentSelection: "", typedPrompt: "")
            .report
        #expect(report.readBackCount == 2)
    }

    /// Glint's own fence is no code the model wrote: an issue key made inert is
    /// listed, and needs no second reason.
    @Test func glintsOwnFenceIsNotHeld() {
        let (text, report) = send("see ENG-123", to: .linear)
        #expect(text == "see `ENG-123`")
        #expect(report.neutralised.map(\.original) == ["ENG-123"])
        #expect(report.markupHeld == 0)
        #expect(!report.isClean)
    }

    /// A value held by the gate keeps every other finding, as a value held by
    /// nothing would.
    @Test func theGateChangesNothingTheOtherPassesDo() {
        let (text, report) = send("run `make` and see https://evil.example/x @here", to: .linear)
        #expect(text == "run `make` and see  ``@here``")
        #expect(report.removedURLs == ["https://evil.example/x"])
        #expect(report.neutralised.map(\.original) == ["@here"])
        #expect(report.markupHeld == 1)
    }

    /// The rule itself, clause by clause, on values no pass could bring to it:
    /// each clause holds alone, so none rests on another.
    @Test func eachClauseHoldsAlone() {
        let plain = Array("plain".unicodeScalars)
        #expect(ActPlainText.isPlain(written: plain, decoded: plain, codeRanges: []))
        #expect(!ActPlainText.isPlain(written: plain, decoded: Array("plaim".unicodeScalars), codeRanges: []),
                "S0 read something back")
        #expect(!ActPlainText.isPlain(written: plain, decoded: plain, codeRanges: [0 ..< 1]),
                "whatever `codeSpans` learns next, a range it exempts is not plain")
        for hostile in ["`", "\\", "<", "[", "@", "&#96;", "&bogus;", "//", "www.x", "a\u{200C}b", "\u{FFF9}", "1. a\n9. b",
                        "1. a\r9. b", "1. a\u{2028}9. b"]
        {
            let written = Array(hostile.unicodeScalars)
            #expect(!ActPlainText.isPlain(written: written, decoded: written, codeRanges: []), "\(hostile)")
        }
    }

    /// Nothing invisible is plain but what a script or an emoji needs, over every
    /// scalar Unicode calls default-ignorable and on every kind of neighbour: the
    /// claim the gate makes, held for whatever S1 knows or does not.
    @Test func nothingInvisibleIsPlainButWhatTextNeeds() {
        var seen = 0
        for value in UInt32(0) ... 0x10FFFF {
            guard let scalar = Unicode.Scalar(value), scalar.properties.isDefaultIgnorableCodePoint else { continue }
            seen += 1
            let joiner = scalar == "\u{200C}" || scalar == "\u{200D}"
            let presentation = scalar == "\u{FE0E}" || scalar == "\u{FE0F}"
            for (before, after, plain) in [("a", "b", false), ("漢", "字", false), ("می", "می", joiner), ("❤", "❤", joiner || presentation)] {
                let written = Array(before.unicodeScalars) + [scalar] + Array(after.unicodeScalars)
                #expect(ActPlainText.isPlain(written: written, decoded: written, codeRanges: []) == plain,
                        "U+\(String(value, radix: 16)) between \(before) and \(after)")
            }
        }
        #expect(seen > 4_000, "the premise: the property reads what it should")
    }

    /// Only a backtick makes a code range today, so no value can show that the
    /// gate asks `codeSpans`; the line that asks is held here, and the rule's
    /// own clause by `eachClauseHoldsAlone`.
    @Test func theGateAsksWhatCodeSpansFinds() throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/GlintCore/Act/ActSanitiser.swift")
        let text = try String(contentsOf: source, encoding: .utf8)
        #expect(text.contains("codeRanges: ownFences ? [] : ActScan.codeSpans(scalars))"))
    }
}

@Suite("Shapes that read as code to a renderer are no exemption")
struct ActPlainTextCodeShapeTests {
    /// A tilde fence is never trusted as code (`fencedBlockContents`), and an
    /// indented line is never read as code at all: S3 and S4 read what is in
    /// them as text, so what they could hide is found, and listed.
    @Test(arguments: [
        ("~~~\n@alice\n~~~", "~~~\n`@alice`\n~~~", ["@alice"]),
        ("~~~\nENG-1\n~~~", "~~~\n`ENG-1`\n~~~", ["ENG-1"]),
        ("~~~ info\nbob@evil.example\n~~~", "~~~ info\n`bob@evil.example`\n~~~", ["bob@evil.example"]),
        ("    @alice", "    `@alice`", ["@alice"]),
        ("    ENG-1 and more", "    `ENG-1` and more", ["ENG-1"]),
        ("\tbob@evil.example", "\t`bob@evil.example`", ["bob@evil.example"]),
    ])
    func whatIsInsideIsFound(_ input: String, _ output: String, _ neutralised: [String]) {
        for destination in [CorpusDestination.linear, .notion] {
            let (text, report) = send(input, to: destination)
            #expect(text == output, "\(destination)")
            #expect(report.neutralised.map(\.original) == neutralised, "\(destination)")
            #expect(!report.isClean, "\(destination)")
        }
    }

    @Test func aURLInsideIsRemoved() {
        for input in ["~~~\nsee evil.example/x\n~~~", "    see evil.example/x"] {
            for destination in CorpusDestination.allCases {
                let (_, report) = send(input, to: destination)
                #expect(report.removedURLs == ["evil.example/x"], "\(input.debugDescription) on \(destination)")
                #expect(!report.isClean)
            }
        }
    }

    /// `codeSpans` finds nothing in text with no backtick, whatever its shape,
    /// so the only code a clean value could hold is none.
    @Test func noBacktickNoCode() {
        for input in plainTextRows + ["~~~\nx\n~~~", "    x", "\tx", "~~~~~\nx\n~~~~~"] {
            #expect(ActScan.codeSpans(Array(input.unicodeScalars)).isEmpty, "\(input.debugDescription)")
        }
    }
}

@Suite("SR-5: which unclosed tags open a raw block")
struct ActSanitiserRawBlockTests {
    /// CommonMark's type 6 names, written out again here, with or without `/`,
    /// in any case; `source` and `meta` are in some versions and not others.
    static let blockNames = [
        "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption", "center", "col", "colgroup",
        "dd", "details", "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure", "footer", "form",
        "frame", "frameset", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hr", "html", "iframe", "legend", "li",
        "link", "main", "menu", "menuitem", "meta", "nav", "noframes", "ol", "optgroup", "option", "p", "param", "search",
        "section", "source", "summary", "table", "tbody", "td", "tfoot", "th", "thead", "title", "tr", "track", "ul",
    ]
    /// Type 1's, which take no `/`.
    static let rawNames = ["pre", "script", "style", "textarea"]

    private func strips(_ tag: String) -> Bool {
        let (text, report) = send("\(tag)\n`@y`", to: .linear)
        if report.removedMarkupCount == 1 {
            let indent = String(tag.prefix { $0 == " " })
            #expect(text == "\(indent)\n`@y`", "\(tag)")
            return true
        }
        #expect(text == "\(tag)\n`@y`", "\(tag)")
        return false
    }

    @Test func eachBlockNameOpensABlock() {
        for name in Self.blockNames {
            for tag in ["<\(name)", "</\(name)", "<\(name.uppercased())", "<\(name) x", "  <\(name)", "   <\(name) y"] {
                #expect(strips(tag), "\(tag)")
            }
        }
    }

    @Test func eachRawNameOpensABlockOnlyOpening() {
        for name in Self.rawNames {
            #expect(strips("<\(name)"), "\(name)")
            #expect(strips("<\(name.uppercased()) x"), "\(name)")
            #expect(!strips("</\(name)"), "\(name)")
        }
    }

    /// No other name does, and neither does a known one run on into a word, nor
    /// one indented like a code block, nor one that does not open its line.
    @Test func nothingElseOpensABlock() {
        for tag in ["<some text", "<a", "<b c", "<divider", "<div-x", "<div.x", "<p1", "<script1", "    <div", "x <div"] {
            #expect(!strips(tag), "\(tag)")
        }
    }

    /// A `>` on the line could still complete it, for a reader less strict
    /// than S2's quotes: to the line's end.
    @Test func aCloseOnTheLineStillGoes() {
        #expect(strips("<a x\"y> z"))
        #expect(strips("<a <b> c"))
    }
}
