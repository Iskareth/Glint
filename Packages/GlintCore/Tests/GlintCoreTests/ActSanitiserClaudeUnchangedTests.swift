//  ActSanitiserClaudeUnchangedTests.swift — Claude's sanitiser reports,
//  exactly as they were before acting with ChatGPT drew its withheld line
//  (lane C of acting with ChatGPT; the build plan's D2: "a Claude sanitiser
//  report is identical before and after").
//
//  Every fixture the sanitiser's own suites hold — the review's adversarial
//  corpus, the whole-pass corpus, the plain-text rows — and the inputs the
//  withheld rule's counting reaches (a nest that never settles, link syntax
//  S3 cannot read, a sequence no fence can hold, an image, a tag) run through
//  Claude's two paths: a bound act's values (`sanitise(_:binding:…)`), and a
//  Claude held call (`sanitise(_ proposal:…)`) with the text in an editable
//  leaf, in a fixed one, and, where a row has a selection, typed by the user
//  instead. Each report is held, field by field, to the one captured from the
//  seam's code (012d3466) before lane C changed anything:
//  `ActSanitiserClaudeGolden.swift`, generated once. It is regenerated only on
//  purpose, never to make this suite pass.

import Foundation
import Testing
@testable import GlintCore

/// One Claude case's report, as the golden holds it: what came out and what
/// the card is told, each field empty, zero or `false` left out.
struct ClaudeGoldenReport: Codable, Equatable {
    /// `ActProposal.Problem`, when the held call was refused before any
    /// sanitising.
    var failure: String?
    /// The values that come back, by path.
    var values: [String: String]?
    var removedURLs: [String]?
    /// Each kept link: its target, and its text when it has one.
    var keptURLs: [[String]]?
    /// Each neutralised item: its kind and the original.
    var neutralised: [[String]]?
    var strippedCount: Int?
    var removedMarkupCount: Int?
    var readBackCount: Int?
    var markupHeld: Int?
    var capsHit: [String]?
    var fixedLinks: [String]?
    var fixedFindings: Int?
    /// Always absent on Claude: its report withholds nothing.
    var withheld: [String]?
    var isClean: Bool?
    var isRefused: Bool?

    init() {}

    init(_ problem: ActProposal.Problem) {
        failure = "\(problem)"
    }

    init(_ sanitised: ActSanitised) {
        let report = sanitised.report
        func some<T: Collection>(_ items: T) -> T? { items.isEmpty ? nil : items }
        func some(_ count: Int) -> Int? { count == 0 ? nil : count }
        values = some(Dictionary(uniqueKeysWithValues: sanitised.values.strings.map { ($0.key.description, $0.value) }))
        removedURLs = some(report.removedURLs)
        keptURLs = some(report.keptURLs.map { [$0.target] + ($0.text.map { [$0] } ?? []) })
        neutralised = some(report.neutralised.map { [$0.kind.rawValue, $0.original] })
        strippedCount = some(report.strippedCount)
        removedMarkupCount = some(report.removedMarkupCount)
        readBackCount = some(report.readBackCount)
        markupHeld = some(report.markupHeld)
        capsHit = some(report.capsHit.map { cap in
            switch cap {
            case let .field(path, cap): "field \(path) \(cap)"
            case let .total(cap): "total \(cap)"
            }
        })
        fixedLinks = some(report.fixedLinks)
        fixedFindings = some(report.fixedFindings)
        withheld = some(report.withheld.map(\.rawValue).sorted())
        isClean = report.isClean ? true : nil
        isRefused = report.isRefused ? true : nil
    }
}

/// Claude's cases, computed from the code as it is now.
enum ClaudeSanitiserGolden {
    struct Case {
        let id: String
        let report: ClaudeGoldenReport
    }

    /// A Claude held call's names on each corpus destination, its editable
    /// leaf and a fixed (identity) one.
    private static let held: [(destination: CorpusDestination, server: String, tool: String, content: String,
                               identity: String)] = [
        (.linear, "claude.ai Linear", "mcp__claude_ai_Linear__save_issue", "description", "team"),
        (.notion, "claude.ai Notion", "mcp__claude_ai_Notion__notion-create-pages", "content", "parent"),
        (.slackDraft, "claude.ai Slack", "mcp__claude_ai_Slack__slack_send_message_draft", "message", "channel_id"),
        (.slackSend, "claude.ai Slack", "mcp__claude_ai_Slack__slack_send_message", "message", "channel_id"),
        (.learned, "claude.ai ClickUp", "mcp__claude_ai_ClickUp__create_task", "name", "list_id"),
    ]

    private static func names(_ destination: CorpusDestination)
        -> (server: String, tool: String, content: String, identity: String)
    {
        let found = held.first { $0.destination == destination } ?? held[0]
        return (found.server, found.tool, found.content, found.identity)
    }

    /// A Claude held call of `input` on `destination`, through the sanitiser.
    private static func held(_ input: JSONValue, on destination: CorpusDestination, selection: String,
                             typed: String) -> ClaudeGoldenReport
    {
        let names = names(destination)
        switch ActProposal.held(serverName: names.server, toolName: names.tool, input: input) {
        case let .failure(problem):
            return ClaudeGoldenReport(problem)
        case let .success(proposal):
            return ClaudeGoldenReport(ActSanitiser.sanitise(proposal, sentSelection: selection, typedPrompt: typed))
        }
    }

    /// A bound act's values: `text` in `binding`'s field, "x" in its others.
    private static func bound(_ text: String, _ binding: ActBinding, field: ActFieldPath,
                              selection: String) -> ClaudeGoldenReport
    {
        var values = ActValues()
        for path in binding.modelFilledPaths {
            values[path] = path == field ? text : "x"
        }
        return ClaudeGoldenReport(ActSanitiser.sanitise(values, binding: binding, sentSelection: selection,
                                                        typedPrompt: ""))
    }

    /// Inputs the withheld rule's counting reaches, each named.
    static let extras: [(name: String, input: String)] = {
        func nest(_ open: String, _ close: String) -> String {
            "x " + String(repeating: open, count: ActSanitiser.maxRounds + 1)
                + String(repeating: close, count: ActSanitiser.maxRounds + 1)
        }
        return [
            ("nest-tag", nest("<a ", ">")), ("nest-attribute", nest("<a b=", ">")), ("nest-scheme", nest("<ab:", ">")),
            ("nest-address", nest("<a@b.cc", ">")),
            ("nest-both", String(repeating: "<a ", count: 20) + String(repeating: "<ab:", count: 20)
                + String(repeating: ">", count: 40)),
            ("nest-shallow", "x " + String(repeating: "<a ", count: 6) + String(repeating: ">", count: 6)),
            ("image", "see ![chart](https://evil.example/i.png) now"), ("image-bare", "a ![](y) b"),
            ("comment", "a <!-- hidden --> b"), ("tag", "a <b>bold</b> c"), ("declaration", "a <!DOCTYPE x> b"),
            ("empty-link", "[x]() and [y](<>)"), ("unread-paren", "a ](b) c"), ("unread-parens", "a ]((b) c"),
            ("definition-next-line", "[a]:\nhttps://evil.example"), ("empty-definition", "[a]: <>"),
            ("definition", "[1]: https://evil.example\n[x][1]"),
            ("slack-sequence-backtick", "<!subteam^S1`x> hi"), ("table-mention", "| @here | x |\n|---|---|\n| a | b |"),
            ("kept-link", "see https://ok.example/d now"), ("kept-markdown", "[docs](https://ok.example/d)"),
            ("foreign-link", "see https://evil.example/x now"), ("autolink", "<https://evil.example/a>"),
            ("other-scheme", "<javascript:alert(1)>"), ("mention", "ping @channel and bob@evil.example ENG-1"),
            ("slack-control", "<!here> and <@U123> and <#C123>"), ("entities", "a &#96; b &amp; c &lt;b&gt;"),
            ("invisible", "a\u{200B}b"), ("plain", "Ship it on Friday."),
        ]
    }()

    static func cases() -> [Case] {
        var out: [Case] = []
        func add(_ id: String, _ report: ClaudeGoldenReport) {
            out.append(Case(id: id, report: report))
        }
        // The review's corpus: as a bound act, then as a Claude held call.
        for (index, row) in actSanitiserCorpus.enumerated() {
            let n = String(format: "%03d", index)
            let names = names(row.destination)
            add("corpus.\(n).bound", bound(row.input, row.destination.binding, field: row.destination.field,
                                           selection: row.selection))
            add("corpus.\(n).held-content", held([names.content: .string(row.input), names.identity: "X1"],
                                                 on: row.destination, selection: row.selection, typed: ""))
            add("corpus.\(n).held-fixed", held([names.content: "Body", names.identity: .string(row.input)],
                                               on: row.destination, selection: row.selection, typed: ""))
            if !row.selection.isEmpty {
                add("corpus.\(n).held-typed", held([names.content: .string(row.input),
                                                    names.identity: .string(row.input)],
                                                   on: row.destination, selection: "", typed: row.selection))
            }
        }
        // The whole-pass corpus, everywhere, with a link the selection had.
        let ok = "https://ok.example/d"
        for (index, text) in ActSanitiserWholeTests.corpus.enumerated() {
            let n = String(format: "%02d", index)
            for destination in CorpusDestination.allCases {
                add("whole.\(n).\(destination.rawValue).bound",
                    bound(text, destination.binding, field: destination.field, selection: ok))
                let names = names(destination)
                add("whole.\(n).\(destination.rawValue).held",
                    held([names.content: .string(text), names.identity: .string(text)], on: destination,
                         selection: ok, typed: ""))
            }
        }
        // The plain-text rows, held, on a Markdown destination and on Slack.
        let plain = plainTextHeldRows.map(\.input) + plainTextRows
        for (index, text) in plain.enumerated() {
            let n = String(format: "%03d", index)
            for destination in [CorpusDestination.linear, .slackSend] {
                let names = names(destination)
                add("plain.\(n).\(destination.rawValue).held",
                    held([names.content: .string(text), names.identity: .string(text)], on: destination,
                         selection: "", typed: ""))
            }
        }
        // What the withheld rule counts, on every path.
        for (name, text) in extras {
            for destination in [CorpusDestination.linear, .slackSend] {
                let names = names(destination)
                let at = "extra.\(name).\(destination.rawValue)"
                add("\(at).bound", bound(text, destination.binding, field: destination.field, selection: ok))
                add("\(at).held-content", held([names.content: .string(text), names.identity: "X1"],
                                               on: destination, selection: ok, typed: ""))
                add("\(at).held-fixed", held([names.content: "Body", names.identity: .string(text)],
                                             on: destination, selection: ok, typed: ""))
            }
        }
        return out
    }

    /// The golden's cases, in order.
    static func captured() throws -> [Case] {
        let decoder = JSONDecoder()
        return try actSanitiserClaudeGoldenLines.split(separator: "\n").map { line in
            let parts = line.split(separator: " ", maxSplits: 1)
            guard parts.count == 2 else { throw CocoaError(.coderReadCorrupt) }
            let report = try decoder.decode(ClaudeGoldenReport.self, from: Data(parts[1].utf8))
            return Case(id: String(parts[0]), report: report)
        }
    }
}

@Suite("Claude's sanitiser reports are as they were")
struct ActSanitiserClaudeUnchangedTests {
    /// Every case, field by field, against the golden captured before lane C
    /// changed anything. Mutation: count an unsettled value apart from markup
    /// on Claude, or let Claude's fixed values through the real allowed set —
    /// `removedMarkupCount` or `fixedLinks` differ, red.
    @Test func everyClaudeReportIsAsCaptured() throws {
        let golden = try ClaudeSanitiserGolden.captured()
        let now = ClaudeSanitiserGolden.cases()
        #expect(now.map(\.id) == golden.map(\.id), "the same cases, in the same order")
        #expect(golden.count > 1_000, "the golden holds every case")
        for (found, captured) in zip(now, golden) {
            let id = found.id
            let new = found.report
            let old = captured.report
            #expect(new.failure == old.failure, "\(id) failure")
            #expect(new.values == old.values, "\(id) values")
            #expect(new.removedURLs == old.removedURLs, "\(id) removedURLs")
            #expect(new.keptURLs == old.keptURLs, "\(id) keptURLs")
            #expect(new.neutralised == old.neutralised, "\(id) neutralised")
            #expect(new.strippedCount == old.strippedCount, "\(id) strippedCount")
            #expect(new.removedMarkupCount == old.removedMarkupCount, "\(id) removedMarkupCount")
            #expect(new.readBackCount == old.readBackCount, "\(id) readBackCount")
            #expect(new.markupHeld == old.markupHeld, "\(id) markupHeld")
            #expect(new.capsHit == old.capsHit, "\(id) capsHit")
            #expect(new.fixedLinks == old.fixedLinks, "\(id) fixedLinks")
            #expect(new.fixedFindings == old.fixedFindings, "\(id) fixedFindings")
            #expect(new.withheld == old.withheld, "\(id) withheld")
            #expect(new.isClean == old.isClean, "\(id) isClean")
            #expect(new.isRefused == old.isRefused, "\(id) isRefused")
        }
    }

    /// Claude's report never withholds: no case of it, and none in the golden.
    @Test func claudeNeverWithholds() throws {
        #expect(ClaudeSanitiserGolden.cases().allSatisfy { $0.report.withheld == nil })
        #expect(try ClaudeSanitiserGolden.captured().allSatisfy { $0.report.withheld == nil })
    }

    /// The golden is not empty-handed: it reaches every path the withheld
    /// rule counts on — a value that never settled, markup S2 stripped, a
    /// link S3 removed, and on Slack something S4 found — so a change there
    /// that moved a Claude count would show.
    @Test func theGoldenReachesWhatTheRuleCounts() throws {
        let golden = try ClaudeSanitiserGolden.captured()
        func report(_ id: String) -> ClaudeGoldenReport? {
            golden.first { $0.id == id }?.report
        }
        #expect(report("extra.nest-tag.linear.bound")?.values?["description"] == "")
        #expect((report("extra.nest-tag.linear.held-fixed")?.fixedFindings ?? 0) >= 1)
        #expect((report("extra.image.linear.bound")?.removedMarkupCount ?? 0) >= 1)
        #expect(report("extra.foreign-link.slackSend.held-fixed")?.fixedLinks == ["https://evil.example/x"])
        #expect(report("extra.kept-link.linear.bound")?.keptURLs == [["https://ok.example/d"]])
        #expect(report("extra.mention.slackSend.bound")?.neutralised?.isEmpty == false)
    }
}
