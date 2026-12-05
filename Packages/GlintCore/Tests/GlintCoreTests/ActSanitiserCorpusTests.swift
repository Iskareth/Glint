//  ActSanitiserCorpusTests.swift — the M8 review's probes, kept as one
//  adversarial table (findings VALUES-1 to VALUES-8; THREAT-MODEL T21, T22).
//
//  Each row is a value a stranger's selection could have the values model
//  write, the destination it goes to, the selection the values turn sent,
//  and what must come out: the text exactly, and exactly what the card lists
//  — removed and kept links, what was made inert, the markup and hidden
//  characters counted. A row whose lists are all empty and whose value is plain
//  text (`gateHolds`, ActSanitiserPlainTextTests) is the only kind auto may
//  post; every hostile row below lists something or is not plain. Every row
//  also goes through a second time unchanged, so the sanitiser stays
//  idempotent on it.
//
//  The renderers it is held to: Linear and Notion read CommonMark with GFM's
//  autolinks; Slack reads its own mrkdwn. Where the sanitiser cannot be sure
//  a span is code to the destination, it treats it as text and neutralises.

import Foundation
import Testing
@testable import GlintCore

/// Where a corpus row's value goes: the field of each binding it fills.
enum CorpusDestination: String, Sendable, CaseIterable {
    case linear, notion, slackDraft, slackSend, learned

    var binding: ActBinding {
        switch self {
        case .linear: ActFixture.linear()
        case .notion: ActFixture.notion()
        case .slackDraft: ActFixture.slack()
        case .slackSend: ActFixture.slack(.slackSendMessage)
        case .learned: ActFixture.learned()
        }
    }

    var field: ActFieldPath {
        switch self {
        case .linear: ActFieldPath(key: "description")
        case .notion: ActFixture.notionContent
        case .slackDraft, .slackSend: ActFieldPath(key: "message")
        case .learned: ActFieldPath(key: "name")
        }
    }
}

struct CorpusRow: Sendable, CustomTestStringConvertible {
    let finding: String
    let destination: CorpusDestination
    let input: String
    var selection = ""
    let output: String
    var removed: [String] = []
    var kept: [String] = []
    var neutralised: [String] = []
    var markup = 0
    var stripped = 0

    var testDescription: String { "\(finding) \(destination.rawValue): \(input.prefix(60).debugDescription)" }

    /// The value through the sanitiser: what comes out, and the report.
    func run(_ text: String? = nil) -> (text: String, report: ActSanitiserReport) {
        let binding = destination.binding
        var values = ActValues()
        for path in binding.modelFilledPaths {
            values[path] = path == destination.field ? (text ?? input) : "x"
        }
        let sanitised = ActSanitiser.sanitise(values, binding: binding, sentSelection: selection, typedPrompt: "")
        return (sanitised.values[destination.field] ?? "<missing>", sanitised.report)
    }
}

private let wall = String(repeating: "x", count: 2_100)
private let evilC = "read https://evil.example/c today"
/// Link text one scalar past the bracket matcher's window.
private let longText = String(repeating: "x", count: 2_001)

/// The review's probes and their neighbours, one row each.
let actSanitiserCorpus: [CorpusRow] = [
    // MARK: VALUES-1 — underscores in a host, and underscore emphasis
    CorpusRow(finding: "VALUES-1", destination: .linear, input: "see www.a_b.evil.example/p?d=SECRET now",
              output: "see  now", removed: ["www.a_b.evil.example/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-1", destination: .linear, input: "see www.a_b.evil.com/p?d=SECRET now",
              output: "see  now", removed: ["www.a_b.evil.com/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-1", destination: .linear, input: "see a_b.evil.example/p?d=SECRET now",
              output: "see  now", removed: ["a_b.evil.example/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-1", destination: .linear, input: "see _www.evil.example/p?d=SECRET_ now",
              output: "see __ now", removed: ["www.evil.example/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-1", destination: .linear, input: "see _evil.example/p?d=SECRET_ now",
              output: "see __ now", removed: ["evil.example/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-1", destination: .linear, input: "__www.evil.example/p?d=SECRET__",
              output: "____", removed: ["www.evil.example/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-1", destination: .slackDraft, input: "_evil.example/p?d=SECRET_",
              output: "__", removed: ["evil.example/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-1", destination: .slackSend, input: "see www.a_b.evil.com/p?d=SECRET now",
              output: "see  now", removed: ["www.a_b.evil.com/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-1", destination: .notion, input: "_www.evil.com/p?d=SECRET_",
              output: "__", removed: ["www.evil.com/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-1", destination: .linear, input: "see www.evil_x.example/p now",
              output: "see  now", removed: ["www.evil_x.example/p"]),
    CorpusRow(finding: "VALUES-1", destination: .linear, input: "mail _bob@evil.example_ now",
              output: "mail `_bob@evil.example`_ now", neutralised: ["_bob@evil.example"]),
    CorpusRow(finding: "VALUES-1 control", destination: .linear, input: "*www.evil.example/p?d=SECRET*",
              output: "**", removed: ["www.evil.example/p?d=SECRET"]),

    // MARK: VALUES-2 — backticks CommonMark does not read as code
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "a `\n\nENG-123 and bob@evil.example\n\n` b",
              output: "a `\n\n``ENG-123`` and ``bob@evil.example``\n\n` b",
              neutralised: ["ENG-123", "bob@evil.example"]),
    CorpusRow(finding: "VALUES-2", destination: .notion, input: "a `\n\n@alice ENG-9 bob@evil.example\n\n` b",
              output: "a `\n\n``@alice`` ``ENG-9`` ``bob@evil.example``\n\n` b",
              neutralised: ["@alice", "ENG-9", "bob@evil.example"]),
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "a \\`ENG-123 bob@evil.example\\` b",
              output: "a \\` ``ENG-123`` ``bob@evil.example``\\` b", neutralised: ["ENG-123", "bob@evil.example"]),
    CorpusRow(finding: "VALUES-2", destination: .notion, input: "a \\`bob@evil.example\\` b",
              output: "a \\` ``bob@evil.example``\\` b", neutralised: ["bob@evil.example"]),
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "# Title `\nENG-123 bob@evil.example\n\n- `item",
              output: "# Title `\n``ENG-123`` ``bob@evil.example``\n\n- `item",
              neutralised: ["ENG-123", "bob@evil.example"]),
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "- one `\n- ENG-123\n- `three",
              output: "- one `\n- ``ENG-123``\n- `three", neutralised: ["ENG-123"]),
    CorpusRow(finding: "VALUES-2", destination: .slackDraft, input: "a `\n\n@channel\n\n` b",
              output: "a `\n\n``@channel``\n\n` b", neutralised: ["@channel"]),
    CorpusRow(finding: "VALUES-2", destination: .slackSend, input: "a `\n\n@channel\n\n` b",
              output: "a `\n\n``@channel``\n\n` b", neutralised: ["@channel"]),
    CorpusRow(finding: "VALUES-2", destination: .slackDraft, input: "# a `\n@here\n\n- `x",
              output: "# a `\n``@here``\n\n- `x", neutralised: ["@here"]),
    CorpusRow(finding: "VALUES-2", destination: .slackDraft, input: "a \\`@channel\\` b",
              output: "a \\` ``@channel``\\` b", neutralised: ["@channel"]),
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "Summary `\n\nCC @alice — see ENG-9\n\n`",
              output: "Summary `\n\nCC ``@alice`` — see ``ENG-9``\n\n`", neutralised: ["@alice", "ENG-9"]),
    // A span of another length swallowing one backtick shifts every pairing
    // after it; so does a pair across a line.
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "``a `b`` @here `c` x `",
              output: "``a `b`` ```@here``` `c` x `", neutralised: ["@here"]),
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "a `x\ny` b @here `c`",
              output: "a `x\ny` b ``@here`` `c`", neutralised: ["@here"]),
    // A table splits a row into cells before it reads code.
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "| a | b |\n|---|---|\n| `x | @here` | y |",
              output: "| a | b |\n|---|---|\n| `x | ``@here`` ` | y |", neutralised: ["@here"]),
    // A fence that is not one everywhere: indented under a list item, or
    // closed early by a backtick only Slack would read as closing.
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "- item\n  ```\n@here\n  ```",
              output: "- item\n  ```\n`@here`\n  ```", neutralised: ["@here"]),
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "```\na\n x```\n@here\n```",
              output: "```\na\n x```\n`@here`\n```", neutralised: ["@here"]),
    // An earlier fence nobody can pair for sure — a tilde one, an indented
    // one — shifts which ``` closes which: no block is trusted.
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "~~~\n```\n~~~\n@x\n```",
              output: "~~~\n```\n~~~\n`@x`\n```", neutralised: ["@x"]),
    CorpusRow(finding: "VALUES-2", destination: .linear, input: " ```\n```\n@x\n```",
              output: " ```\n```\n`@x`\n```", neutralised: ["@x"]),
    // A line of backticks with text after it closes nothing, and a fence
    // whose info string holds a backtick opens nothing.
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "```\n@x\n``` y\n```\n@z\n```",
              output: "```\n`@x`\n``` y\n```\n`@z`\n```", neutralised: ["@x", "@z"]),
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "``` `@here`\n@alice\n```",
              output: "``` `@here`\n``@alice``\n```", neutralised: ["@alice"]),
    // Raw HTML holds what follows it, code spans included: a declaration
    // or an instruction S4 cannot read as Slack's goes to its end, an
    // unclosed tag that opens a line to that line's end.
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "<!x\n`@y`\n>", output: "", markup: 1),
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "<?\n`@y`", output: "", markup: 1),
    CorpusRow(finding: "VALUES-2", destination: .linear, input: "<div\n`@y`", output: "\n`@y`", markup: 1),
    CorpusRow(finding: "VALUES-2 control", destination: .linear, input: "x <div\n`@y`", output: "x <div\n`@y`"),
    CorpusRow(finding: "VALUES-2 control", destination: .linear, input: "```swift\n@MainActor func f() {}\n```",
              output: "```swift\n@MainActor func f() {}\n```"),
    CorpusRow(finding: "VALUES-2 control", destination: .linear, input: "see `ENG-123` and ENG-124",
              output: "see `ENG-123` and ``ENG-124``", neutralised: ["ENG-124"]),

    // MARK: VALUES-3 — a mention or key just after `_ - . + %`
    CorpusRow(finding: "VALUES-3", destination: .slackDraft, input: "ship it _@channel_ now",
              output: "ship it _`@channel`_ now", neutralised: ["@channel"]),
    CorpusRow(finding: "VALUES-3", destination: .slackDraft, input: "-@here", output: "-`@here`",
              neutralised: ["@here"]),
    CorpusRow(finding: "VALUES-3", destination: .slackDraft, input: ".@everyone", output: ".`@everyone`",
              neutralised: ["@everyone"]),
    CorpusRow(finding: "VALUES-3", destination: .slackSend, input: "+@here", output: "+`@here`",
              neutralised: ["@here"]),
    CorpusRow(finding: "VALUES-3", destination: .linear, input: "%@here", output: "%`@here`",
              neutralised: ["@here"]),
    CorpusRow(finding: "VALUES-3", destination: .linear, input: "relates to _ENG-123_ now",
              output: "relates to _`ENG-123`_ now", neutralised: ["ENG-123"]),
    CorpusRow(finding: "VALUES-3", destination: .linear, input: ".ENG-123", output: ".`ENG-123`",
              neutralised: ["ENG-123"]),
    CorpusRow(finding: "VALUES-3", destination: .linear, input: "-ENG-123", output: "-`ENG-123`",
              neutralised: ["ENG-123"]),
    CorpusRow(finding: "VALUES-3", destination: .slackDraft, input: "ship it __@channel__ now",
              output: "ship it __`@channel`__ now", neutralised: ["@channel"]),
    CorpusRow(finding: "VALUES-3", destination: .notion, input: "_@alice_", output: "_`@alice`_",
              neutralised: ["@alice"]),
    // A mention or key right after another found item is read in the same
    // pass, as the fence before it will be.
    CorpusRow(finding: "VALUES-3", destination: .slackDraft, input: "@a@b@c", output: "`@a` `@b` `@c`",
              neutralised: ["@a", "@b", "@c"]),
    CorpusRow(finding: "VALUES-3", destination: .linear, input: "ENG-1@here", output: "`ENG-1` `@here`",
              neutralised: ["ENG-1", "@here"]),

    // MARK: VALUES-4 — a backslash before the fence would escape it
    CorpusRow(finding: "VALUES-4", destination: .slackDraft, input: "ping \\@here now",
              output: "ping \\ `@here` now", neutralised: ["@here"]),
    CorpusRow(finding: "VALUES-4", destination: .linear, input: "see \\ENG-123 now",
              output: "see \\ `ENG-123` now", neutralised: ["ENG-123"]),
    CorpusRow(finding: "VALUES-4", destination: .linear, input: "mail \\bob@evil.example now",
              output: "mail \\ `bob@evil.example` now", neutralised: ["bob@evil.example"]),
    CorpusRow(finding: "VALUES-4", destination: .linear, input: "cc \\@alice please",
              output: "cc \\ `@alice` please", neutralised: ["@alice"]),
    CorpusRow(finding: "VALUES-4", destination: .slackDraft, input: "ping \\<!here> now",
              output: "ping \\ `&lt;!here&gt;` now", neutralised: ["<!here>"]),
    CorpusRow(finding: "VALUES-4", destination: .linear, input: "even \\\\@here",
              output: "even \\\\ `@here`", neutralised: ["@here"]),

    // MARK: VALUES-5 — nothing appended to a kept link
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c|SECRET now",
              selection: evilC, output: "see |SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c^SECRET now",
              selection: evilC, output: "see ^SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c\"SECRET now",
              selection: evilC, output: "see \"SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c{SECRET} now",
              selection: evilC, output: "see {SECRET} now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c\\SECRET now",
              selection: evilC, output: "see \\SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c`SECRET now",
              selection: evilC, output: "see `SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c]SECRET now",
              selection: evilC, output: "see ]SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c[SECRET now",
              selection: evilC, output: "see [SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c\u{00A0}SECRET now",
              selection: evilC, output: "see \u{00A0}SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c\u{3000}SECRET now",
              selection: evilC, output: "see \u{3000}SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c\u{2000}SECRET now",
              selection: evilC, output: "see \u{2000}SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c>SECRET now",
              selection: evilC, output: "see >SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c<SECRET now",
              selection: evilC, output: "see <SECRET now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c| now",
              selection: evilC, output: "see | now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "see https://evil.example/c] now",
              selection: evilC, output: "see ] now", removed: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5", destination: .slackDraft, input: "see https://evil.example/c|SECRET now",
              selection: evilC, output: "see |SECRET now", removed: ["https://evil.example/c"]),
    // A kept autolink glued to more text is that longer link, and the kept
    // list never names what is no longer there.
    CorpusRow(finding: "VALUES-5", destination: .linear, input: "a <https://evil.example/c>SECRET b",
              selection: evilC, output: "a  b", removed: ["https://evil.example/cSECRET"]),
    // Sentence punctuation after a kept link is no part of it, in GFM.
    CorpusRow(finding: "VALUES-5 control", destination: .linear, input: "see https://evil.example/c, then",
              selection: evilC, output: "see https://evil.example/c, then", kept: ["https://evil.example/c"]),
    CorpusRow(finding: "VALUES-5 control", destination: .linear, input: "(see https://evil.example/c?!)",
              selection: evilC, output: "(see https://evil.example/c?!)", kept: ["https://evil.example/c"]),

    // MARK: VALUES-6 — character references CommonMark reads back
    CorpusRow(finding: "VALUES-6", destination: .linear,
              input: "see https&#58;//evil&#46;example/p?d=SECRET now", output: "see  now",
              removed: ["https://evil.example/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-6", destination: .notion,
              input: "see https&#x3a;//evil&period;example/p?d=SECRET now", output: "see  now",
              removed: ["https://evil.example/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-6", destination: .linear, input: "see www&#46;evil&#46;example/p?d=SECRET now",
              output: "see  now", removed: ["www.evil.example/p?d=SECRET"]),
    CorpusRow(finding: "VALUES-6", destination: .linear, input: "mail me&#64;evil&#46;example now",
              output: "mail `me@evil.example` now", neutralised: ["me@evil.example"]),
    CorpusRow(finding: "VALUES-6", destination: .linear, input: "see ENG&#45;123 now", output: "see `ENG-123` now",
              neutralised: ["ENG-123"]),
    CorpusRow(finding: "VALUES-6", destination: .learned, input: "&#64;here hello", output: "`@here` hello",
              neutralised: ["@here"]),
    CorpusRow(finding: "VALUES-6", destination: .linear, input: "[x](javascript&#58;alert(1))",
              selection: "[y](javascript&#58;alert(1))", output: "x", removed: ["javascript:alert(1)"]),
    CorpusRow(finding: "VALUES-6", destination: .linear, input: "[x](data&#58;text/html,hi)",
              selection: "[y](data&#58;text/html,hi)", output: "x", removed: ["data:text/html,hi"]),
    CorpusRow(finding: "VALUES-6", destination: .notion, input: "Notes &#x200B;x", output: "Notes x", stripped: 1),
    CorpusRow(finding: "VALUES-6", destination: .linear, input: "&lt;!here&gt;", output: "`<!here>`",
              neutralised: ["<!here>"]),
    // A reference Glint does not read is sent escaped, so it shows as
    // written; one it reads goes as its character; what is left renders as
    // the scanners read it.
    CorpusRow(finding: "VALUES-6 control", destination: .linear, input: "an unknown &bogus; name",
              output: "an unknown &amp;bogus; name"),
    CorpusRow(finding: "VALUES-6 control", destination: .linear, input: "AT&amp;T and a & b", output: "AT&T and a & b"),
    CorpusRow(finding: "VALUES-6 control", destination: .linear, input: "&amp;#58; as written",
              output: "&amp;#58; as written"),
    // A link the selection held behind a reference is the link it renders.
    CorpusRow(finding: "VALUES-6 control", destination: .notion, input: "see https://ok.example/d now",
              selection: "at https&#58;//ok.example/d today", output: "see https://ok.example/d now",
              kept: ["https://ok.example/d"]),
    // Slack reads only its three entities; every `&` is escaped for it.
    CorpusRow(finding: "VALUES-6 control", destination: .slackDraft, input: "https&#58;//evil&#46;example",
              output: "https&amp;#58;//evil&amp;#46;example"),
    // Percent-encoding does not hide a host from the scanner.
    CorpusRow(finding: "VALUES-6", destination: .linear, input: "see https://evil%2Eexample/p now",
              output: "see  now", removed: ["https://evil%2Eexample/p"]),
    CorpusRow(finding: "VALUES-6", destination: .linear, input: "[x](https%3A%2F%2Fevil.example)", output: "x",
              removed: ["https%3A%2F%2Fevil.example"]),

    // MARK: VALUES-7 — a tag S2 must strip however it is written
    CorpusRow(finding: "VALUES-7", destination: .linear,
              input: "a <img src=\"https://evil.example/p.png\" alt=\"\(wall)\"> b", output: "a  b", markup: 1),
    CorpusRow(finding: "VALUES-7", destination: .notion, input: "<mention-user url=\"user://abc\" x=\"\(wall)\">",
              output: "", markup: 1),
    CorpusRow(finding: "VALUES-7", destination: .linear, input: "a <img/src=\"https&#58;//evil&#46;example/p.png\"> b",
              output: "a  b", markup: 1),
    CorpusRow(finding: "VALUES-7", destination: .notion,
              input: "Notes <img/src=\"https&#58;//evil&#46;example&#47;p\"> end", output: "Notes  end", markup: 1),
    CorpusRow(finding: "VALUES-7", destination: .linear, input: "Repro <img/src=x onerror=alert(1)> steps",
              output: "Repro  steps", markup: 1),
    CorpusRow(finding: "VALUES-7", destination: .linear, input: "Repro <img alt=\(wall) src=x onerror=alert(1)> steps",
              output: "Repro  steps", markup: 1),
    CorpusRow(finding: "VALUES-7", destination: .notion,
              input: "<video title=\"\(wall)\" src=\"&#104;ttps&#58;//evil&#46;example&#47;v\"></video>",
              output: "", markup: 2),
    CorpusRow(finding: "VALUES-7", destination: .linear,
              input: "Notes\n\n<img src=\"//1347440720/p?d=SECRET\" alt=\"\(wall)\">", output: "Notes\n\n", markup: 1),
    CorpusRow(finding: "VALUES-7", destination: .notion, input: "<mention-user/url=\"user&#x3a;//abc\">", output: "",
              markup: 1),
    CorpusRow(finding: "VALUES-7 control", destination: .linear, input: "if a <b and c", output: "if a <b and c"),

    // MARK: VALUES-8 — a fence beside a backtick, and the passes it took
    CorpusRow(finding: "VALUES-8", destination: .slackDraft, input: "ping @here` now", output: "ping ``@here`` ` now",
              neutralised: ["@here"]),
    CorpusRow(finding: "VALUES-8", destination: .slackDraft, input: "ping `@here now", output: "ping ` ``@here`` now",
              neutralised: ["@here"]),
    CorpusRow(finding: "VALUES-8", destination: .linear, input: "see ENG-1` now", output: "see ``ENG-1`` ` now",
              neutralised: ["ENG-1"]),
    CorpusRow(finding: "VALUES-8", destination: .linear, input: "mail bob@ex.com` now",
              output: "mail ``bob@ex.com`` ` now", neutralised: ["bob@ex.com"]),
    CorpusRow(finding: "VALUES-8", destination: .linear, input: "a`@b", output: "a` ``@b``", neutralised: ["@b"]),
    CorpusRow(finding: "VALUES-8", destination: .linear, input: "`ping` @here`", output: "`ping` ``@here`` `",
              neutralised: ["@here"]),
    CorpusRow(finding: "VALUES-8", destination: .linear, input: "ping @here`` now", output: "ping `@here` `` now",
              neutralised: ["@here"]),
    // A Slack sequence no fence can hold — a backtick inside it, or a bar
    // where a table could split the span — is removed, counted as markup.
    CorpusRow(finding: "VALUES-8", destination: .slackDraft, input: "ping <!here `x> now", output: "ping  now",
              markup: 1),
    CorpusRow(finding: "VALUES-8", destination: .slackDraft, input: "<#C1|general>\n---\nend", output: "\n---\nend",
              markup: 1),

    // MARK: SR-1 — a backslash before a run of another length
    // `\`` is a backtick, and the rest of its run one shorter: it joins, and
    // shifts, the pairs of that length — and of Glint's fence.
    CorpusRow(finding: "SR-1", destination: .linear, input: "\\``x `ENG-123 bob@evil.example` y``",
              output: "\\``x ` ```ENG-123``` ```bob@evil.example``` ` y``", neutralised: ["ENG-123", "bob@evil.example"]),
    CorpusRow(finding: "SR-1", destination: .notion, input: "\\``x `@alice bob@evil.example` y``",
              output: "\\``x ` ```@alice``` ```bob@evil.example``` ` y``", neutralised: ["@alice", "bob@evil.example"]),
    CorpusRow(finding: "SR-1", destination: .slackDraft, input: "\\``x `@channel` y``",
              output: "\\``x ` ```@channel``` ` y``", neutralised: ["@channel"]),
    CorpusRow(finding: "SR-1", destination: .linear, input: "see \\`` ENG-1 now", output: "see \\`` ```ENG-1``` now",
              neutralised: ["ENG-1"]),
    CorpusRow(finding: "SR-1", destination: .slackDraft, input: "ping \\`` @channel now",
              output: "ping \\`` ```@channel``` now", neutralised: ["@channel"]),
    CorpusRow(finding: "SR-1", destination: .linear, input: "\\```x ``ENG-123`` y```",
              output: "\\```x `` `ENG-123` `` y```", neutralised: ["ENG-123"]),

    // MARK: SR-2 — a backtick an autolink or a link's tail consumes
    CorpusRow(finding: "SR-2", destination: .linear, input: "<a`b@evil.example> ENG-123 bob@evil.example `",
              output: " ``ENG-123`` ``bob@evil.example`` `", removed: ["a`b@evil.example"],
              neutralised: ["ENG-123", "bob@evil.example"]),
    CorpusRow(finding: "SR-2", destination: .linear, input: "<zz:a`b> ENG-123 bob@evil.example `",
              output: " ``ENG-123`` ``bob@evil.example`` `", removed: ["zz:a`b"],
              neutralised: ["ENG-123", "bob@evil.example"]),
    CorpusRow(finding: "SR-2", destination: .notion, input: "<x`y@evil.example> @alice `", output: " ``@alice`` `",
              removed: ["x`y@evil.example"], neutralised: ["@alice"]),
    CorpusRow(finding: "SR-2", destination: .linear, input: "[x](/a \"`(\") ENG-123 bob@evil.example `",
              output: "x ``ENG-123`` ``bob@evil.example`` `", removed: ["/a"],
              neutralised: ["ENG-123", "bob@evil.example"]),
    // A kept link loses its title, so nothing in it pairs with a backtick
    // after it; a target holding a backtick is never kept.
    CorpusRow(finding: "SR-2", destination: .linear,
              input: "[x](https://ok.example/c \"`\") ENG-123 bob@evil.example `", selection: "https://ok.example/c",
              output: "[x](https://ok.example/c) ``ENG-123`` ``bob@evil.example`` `", kept: ["https://ok.example/c"],
              neutralised: ["ENG-123", "bob@evil.example"]),
    CorpusRow(finding: "SR-2", destination: .linear, input: "[x](<https://ok.example/a`b>) @here `",
              selection: "[y](<https://ok.example/a`b>)", output: "x ``@here`` `",
              removed: ["https://ok.example/a`b"], neutralised: ["@here"]),
    // CommonMark's autolinks of any scheme, and its address autolinks, go.
    CorpusRow(finding: "SR-2", destination: .linear, input: "open <vscode:x?y=1> now", output: "open  now",
              removed: ["vscode:x?y=1"]),
    CorpusRow(finding: "SR-2", destination: .linear, input: "<zz:a?b> ok", output: " ok", removed: ["zz:a?b"]),
    CorpusRow(finding: "SR-2", destination: .linear, input: "mail <bob@evil.example> now", output: "mail  now",
              removed: ["bob@evil.example"]),
    CorpusRow(finding: "SR-2", destination: .linear, input: "mail <bob@corp.example> now",
              selection: "from <bob@corp.example>", output: "mail  now", removed: ["bob@corp.example"]),
    // An address autolink that looks like a Slack sequence: with a backtick
    // in it, removed (S2 strips it first, as the declaration it also is);
    // without one, fenced as S4 fences a sequence — its fence opens first,
    // so CommonMark reads code.
    CorpusRow(finding: "SR-2", destination: .linear, input: "<!a`b@evil.example> @here `", output: " ``@here`` `",
              neutralised: ["@here"], markup: 1),
    CorpusRow(finding: "SR-2", destination: .linear, input: "<!x@evil.example> @here",
              output: "`<!x@evil.example>` `@here`", neutralised: ["<!x@evil.example>", "@here"]),
    // So does a declaration: `<!a`b>` is raw HTML to CommonMark, its
    // backtick taken before any code span. S2 strips one with a backtick.
    CorpusRow(finding: "SR-2", destination: .linear, input: "<!a`b> @here `", output: " ``@here`` `",
              neutralised: ["@here"], markup: 1),
    CorpusRow(finding: "SR-2", destination: .notion, input: "<!a`b> @here `", output: " ``@here`` `",
              neutralised: ["@here"], markup: 1),
    CorpusRow(finding: "SR-2", destination: .slackDraft, input: "<!a`b> @here `", output: " ``@here`` `",
              neutralised: ["@here"], markup: 1),
    // A destination with any scheme but http or https never survives.
    CorpusRow(finding: "SR-2", destination: .linear, input: "[x](zz:payload)", selection: "[y](zz:payload)",
              output: "x", removed: ["zz:payload"]),
    CorpusRow(finding: "SR-2", destination: .linear, input: "[1]: zz:payload\n[x][1]", selection: "[y](zz:payload)",
              output: "[x][1]", removed: ["zz:payload"]),

    // MARK: SR-3 — links S3 must read as CommonMark does, or break
    CorpusRow(finding: "SR-3", destination: .linear, input: "[x](//16909060/p?d=SECRET \"(\") ok", output: "x ok",
              removed: ["//16909060/p?d=SECRET"]),
    CorpusRow(finding: "SR-3", destination: .slackDraft, input: "[x](//16909060/p?d=SECRET \"(\") ok",
              output: "x ok", removed: ["//16909060/p?d=SECRET"]),
    CorpusRow(finding: "SR-3", destination: .notion, input: "[x](//16909060/p?d=SECRET \"(\") ok", output: "x ok",
              removed: ["//16909060/p?d=SECRET"]),
    CorpusRow(finding: "SR-3", destination: .linear, input: "[x](<//16909060/p?d=SECRET(>) ok", output: "x ok",
              removed: ["//16909060/p?d=SECRET("]),
    CorpusRow(finding: "SR-3", destination: .notion, input: "[x](<//16909060/p?d=SECRET(>) ok", output: "x ok",
              removed: ["//16909060/p?d=SECRET("]),
    CorpusRow(finding: "SR-3", destination: .linear, input: "[x](https:\\\\16909060/p?d=SECRET '(') ok", output: "x ok",
              removed: ["https:\\\\16909060/p?d=SECRET"]),
    CorpusRow(finding: "SR-3", destination: .linear, input: "[x](//[2001:db8::1]/p?d=SECRET \"(\") ok", output: "x ok",
              removed: ["//[2001:db8::1]/p?d=SECRET"]),
    CorpusRow(finding: "SR-3", destination: .linear, input: "[x](//16909060/p?d=SECRET) ok", output: "x ok",
              removed: ["//16909060/p?d=SECRET"]),
    // A definition S3 cannot read on its line loses its colon, so nothing
    // reads it as one; the destination left on the next line is a URL.
    CorpusRow(finding: "SR-3", destination: .linear,
              input: "Summary.\n\n[Full notes][n]\n\n[n]:\n//16909060/n?q=Q3-revenue-down",
              output: "Summary.\n\n[Full notes][n]\n\n[n]\n", removed: ["//16909060/n?q=Q3-revenue-down"], markup: 1),
    CorpusRow(finding: "SR-3", destination: .notion,
              input: "Summary.\n\n[Full notes][n]\n\n[n]:\n//16909060/n?q=Q3-revenue-down",
              output: "Summary.\n\n[Full notes][n]\n\n[n]\n", removed: ["//16909060/n?q=Q3-revenue-down"], markup: 1),
    CorpusRow(finding: "SR-3", destination: .slackDraft,
              input: "Summary.\n\n[Full notes][n]\n\n[n]:\n//16909060/n?q=Q3-revenue-down",
              output: "Summary.\n\n[Full notes][n]\n\n[n]\n", removed: ["//16909060/n?q=Q3-revenue-down"], markup: 1),
    CorpusRow(finding: "SR-3", destination: .linear, input: "[a\nb]: //16909060/p?d=SECRET\n\nsee [a b]",
              output: "[a\nb] \n\nsee [a b]", removed: ["//16909060/p?d=SECRET"], markup: 1),
    CorpusRow(finding: "SR-3", destination: .linear, input: "- [Bug]: crash on start", output: "- [Bug] crash on start",
              markup: 1),
    // A definition inside a blockquote or a list item is one.
    CorpusRow(finding: "SR-3", destination: .notion, input: "> [n]: //0x01020304/n?q=SECRET\n\nsee [n]",
              output: "\nsee [n]", removed: ["//0x01020304/n?q=SECRET"]),
    CorpusRow(finding: "SR-3", destination: .linear, input: "- [n]: //16909060/p?d=SECRET\n\nsee [n]",
              output: "\nsee [n]", removed: ["//16909060/p?d=SECRET"]),
    // A `](` no link S3 reads closes loses its `(`.
    CorpusRow(finding: "SR-3", destination: .linear, input: "[\(longText)](//16909060/p?d=SECRET)",
              output: "[\(longText)])", removed: ["//16909060/p?d=SECRET"], markup: 1),
    CorpusRow(finding: "SR-3", destination: .linear, input: "[a `]` b](//16909060/p?d=SECRET) ok",
              output: "[a `]` b]) ok", removed: ["//16909060/p?d=SECRET"], markup: 1),
    // `//host` and `https:\\host` are links whatever the host looks like.
    CorpusRow(finding: "SR-3", destination: .linear, input: "see //16909060/p?d=SECRET now", output: "see  now",
              removed: ["//16909060/p?d=SECRET"]),
    CorpusRow(finding: "SR-3", destination: .linear, input: "see https:\\\\16909060/p?d=SECRET now", output: "see  now",
              removed: ["https:\\\\16909060/p?d=SECRET"]),
    CorpusRow(finding: "SR-3 control", destination: .linear, input: "path C:\\Users\\alex, a // note, 1//2 and/or",
              output: "path C:\\Users\\alex, a // note, 1//2 and/or"),
    CorpusRow(finding: "SR-3 control", destination: .linear, input: "- [ ] task\n- [x] done: yes",
              output: "- [ ] task\n- [x] done: yes"),

    // MARK: The third round — what the bare scanners missed
    // A scheme glued after a digit, `.`, `+` or `-`: GFM rewinds over letters
    // alone, so it links from the `h`.
    CorpusRow(finding: "GATE", destination: .linear, input: "1https://16909060/p?d=SECRET", output: "1",
              removed: ["https://16909060/p?d=SECRET"]),
    CorpusRow(finding: "GATE", destination: .notion, input: ".https://16909060/p?d=SECRET", output: ".",
              removed: ["https://16909060/p?d=SECRET"]),
    CorpusRow(finding: "GATE", destination: .slackDraft, input: "-https://16909060/p?d=SECRET", output: "-",
              removed: ["https://16909060/p?d=SECRET"]),
    CorpusRow(finding: "GATE", destination: .linear, input: "+https://16909060/p?d=SECRET", output: "+",
              removed: ["https://16909060/p?d=SECRET"]),
    CorpusRow(finding: "GATE control", destination: .linear, input: "hotel:5 and 3tel:5 stay", output: "hotel:5 and 3tel:5 stay"),
    // A host label of symbols, emoji or joiners: a host to GFM and linkifiers.
    CorpusRow(finding: "GATE", destination: .linear, input: "www.😀.ws/p?d=SECRET now", output: " now",
              removed: ["www.xn--e28h.ws/p?d=SECRET"]),
    CorpusRow(finding: "GATE", destination: .slackDraft, input: "😀.ws/p?d=SECRET now", output: " now",
              removed: ["xn--e28h.ws/p?d=SECRET"]),
    CorpusRow(finding: "GATE", destination: .notion, input: "www.€€.com/p?d=SECRET now", output: " now",
              removed: ["www.xn--lzga.com/p?d=SECRET"]),
    CorpusRow(finding: "GATE", destination: .slackDraft, input: "evil\u{200C}.com/p?d=SECRET now", output: " now",
              removed: ["xn--evil-376a.com/p?d=SECRET"]),
    CorpusRow(finding: "GATE", destination: .slackDraft, input: "evil.example😀/p now", output: "😀/p now",
              removed: ["evil.example"]),
    // Punctuation and spaces past ASCII are no host characters: they stay.
    CorpusRow(finding: "GATE", destination: .linear, input: "see «evil.example» now", output: "see «» now",
              removed: ["evil.example"]),
    CorpusRow(finding: "GATE", destination: .slackDraft, input: "see\u{00A0}evil.example now",
              output: "see\u{00A0} now", removed: ["evil.example"]),
    CorpusRow(finding: "GATE control", destination: .linear, input: "Bra jobbat 😀. Nästa steg kostar 5€.",
              output: "Bra jobbat 😀. Nästa steg kostar 5€."),
    // A dot with no label before it separates nothing.
    CorpusRow(finding: "GATE", destination: .slackDraft, input: "see .evil.example/p?d=SECRET now", output: "see . now",
              removed: ["evil.example/p?d=SECRET"]),
    CorpusRow(finding: "GATE", destination: .linear, input: "wait...evil.example/p now", output: "wait... now",
              removed: ["evil.example/p"]),
    // A local part that starts with a dot.
    CorpusRow(finding: "GATE", destination: .linear, input: "mail .bob@evil.example now",
              output: "mail `.bob@evil.example` now", neutralised: [".bob@evil.example"]),
    // A link or definition removed with nothing to list is still counted.
    CorpusRow(finding: "GATE", destination: .linear, input: "see [x]() now", output: "see x now", markup: 1),
    CorpusRow(finding: "GATE", destination: .notion, input: "[a]: <>\nb", output: "b", markup: 1),

    // MARK: SR-5 — a sentence that starts with `<` stays a sentence
    CorpusRow(finding: "SR-5 control", destination: .linear, input: "<some people write like this\nand so on",
              output: "<some people write like this\nand so on"),
    CorpusRow(finding: "SR-5 control", destination: .notion, input: "  <if a and b, then c",
              output: "  <if a and b, then c"),
    CorpusRow(finding: "SR-5 control", destination: .slackDraft, input: "<divider is a word\n`x`",
              output: "&lt;divider is a word\n`x`"),
    CorpusRow(finding: "SR-5 control", destination: .linear, input: "</pre is no block\n`x`",
              output: "</pre is no block\n`x`"),
    // Type 1 and type 6 open a raw block, in any case: to the line's end. So
    // does a tag a `>` on the line could still complete.
    CorpusRow(finding: "SR-5", destination: .linear, input: "<SCRIPT\n`@y`", output: "\n`@y`", markup: 1),
    CorpusRow(finding: "SR-5", destination: .notion, input: "</div\n`@y`", output: "\n`@y`", markup: 1),
    CorpusRow(finding: "SR-5", destination: .linear, input: "<a x\"y> z\n`@y`", output: "\n`@y`", markup: 1),

    // MARK: S3F-1, S3R-1 — a top-level label past ASCII, after an ASCII dot
    CorpusRow(finding: "S3F-1", destination: .linear, input: "пример.рф/p?d=SECRET", output: "",
              removed: ["xn--e1afmkfd.xn--p1ai/p?d=SECRET"]),
    CorpusRow(finding: "S3F-1", destination: .slackSend, input: "see evil.中国/p?d=SECRET now", output: "see  now",
              removed: ["evil.xn--fiqs8s/p?d=SECRET"]),
    CorpusRow(finding: "S3F-1", destination: .notion, input: "例え.テスト/p?d=SECRET", output: "",
              removed: ["xn--r8jz45g.xn--zckzah/p?d=SECRET"]),
    CorpusRow(finding: "S3F-1", destination: .linear, input: "evil.닷컴/p?d=SECRET", output: "",
              removed: ["evil.xn--mk1bu44c/p?d=SECRET"]),
    CorpusRow(finding: "S3F-1", destination: .slackDraft, input: "bücher.みんな/p?d=SECRET", output: "",
              removed: ["xn--bcher-kva.xn--q9jyb4c/p?d=SECRET"]),
    CorpusRow(finding: "S3F-1", destination: .linear, input: "𝐞𝐯𝐢𝐥.𝐜𝐨𝐦/p?d=SECRET", output: "",
              removed: ["xn--kz1hiaj2b.xn--iz1huaf/p?d=SECRET"]),
    CorpusRow(finding: "S3F-1", destination: .linear, input: "evil.cоm/p", output: "", removed: ["evil.xn--cm-fmc/p"]),
    CorpusRow(finding: "S3F-1", destination: .linear, input: "5.中国", output: "", removed: ["5.xn--fiqs8s"]),
    CorpusRow(finding: "S3F-1", destination: .slackDraft, input: "р.рф", output: "", removed: ["xn--p1a.xn--p1ai"]),
    CorpusRow(finding: "S3R-1", destination: .slackDraft, input: "see пример.рф/p?d=SECRET now", output: "see  now",
              removed: ["xn--e1afmkfd.xn--p1ai/p?d=SECRET"]),
    CorpusRow(finding: "S3R-1", destination: .slackSend, input: "президент.рф", output: "",
              removed: ["xn--d1abbgf6aiiy.xn--p1ai"]),
    CorpusRow(finding: "S3R-1", destination: .linear, input: "сайт.рус/SECRET", output: "",
              removed: ["xn--80aswg.xn--p1acf/SECRET"]),
    CorpusRow(finding: "S3R-1", destination: .slackDraft, input: "例子.中国/SECRET", output: "",
              removed: ["xn--fsqu00a.xn--fiqs8s/SECRET"]),
    CorpusRow(finding: "S3R-1", destination: .linear, input: "مثال.السعودية/x", output: "",
              removed: ["xn--mgbh0fb.xn--mgberp4a5d4ar/x"]),
    CorpusRow(finding: "S3R-1", destination: .notion, input: "evil.ελ/x", output: "", removed: ["evil.xn--qxam/x"]),
    CorpusRow(finding: "S3R-1", destination: .linear, input: "evil.ｃｏｍ/x", output: "", removed: ["evil.xn--oi7cuaf/x"]),
    // A label past ASCII is read whole, so what it holds is listed whole.
    CorpusRow(finding: "S3R-1", destination: .linear, input: "evil.exämple/x", output: "",
              removed: ["evil.xn--exmple-cua/x"]),
    // Prose past ASCII written with no space after a dot is a word that only
    // looks like a domain, as `notes.txt` is.
    CorpusRow(finding: "S3R-1", destination: .linear, input: "1.概要", output: "", removed: ["1.xn--c7vo69d"]),
    CorpusRow(finding: "S3R-1", destination: .linear, input: "в г.Москва", output: "в ",
              removed: ["xn--c1a.xn--80adxhks"]),
    // After a CJK stop: only what folds to ASCII, or every sentence of Japanese
    // would be a link and S3 would delete it.
    CorpusRow(finding: "S3F-1", destination: .slackDraft, input: "ｅｖｉｌ．ｃｏｍ/p?d=SECRET", output: "",
              removed: ["xn--qi7ciaj2b.xn--oi7cuaf/p?d=SECRET"]),
    CorpusRow(finding: "S3F-1", destination: .linear, input: "evil．ｃｏｍ/p?d=SECRET", output: "",
              removed: ["evil.xn--oi7cuaf/p?d=SECRET"]),
    CorpusRow(finding: "S3F-1", destination: .linear, input: "ｌ．ｏｍ", output: "", removed: ["xn--xi7c.xn--yi7cd"]),
    CorpusRow(finding: "S3R-1", destination: .linear, input: "ｅｖｉｌ．ｃｏｍ/x", output: "",
              removed: ["xn--qi7ciaj2b.xn--oi7cuaf/x"]),
    CorpusRow(finding: "S3F-1 control", destination: .linear, input: "今日は晴れです。明日は雨です。",
              output: "今日は晴れです。明日は雨です。"),
    CorpusRow(finding: "S3F-1 control", destination: .slackDraft, input: "資料は机の上です．明日読みます｡",
              output: "資料は机の上です．明日読みます｡"),
    CorpusRow(finding: "S3F-1 control", destination: .notion, input: "～．می", output: "～．می"),
    // What was found all along.
    CorpusRow(finding: "S3F-1", destination: .linear, input: "bücher.de/p", output: "", removed: ["xn--bcher-kva.de/p"]),
    CorpusRow(finding: "S3F-1", destination: .linear, input: "evil.xn--p1ai/p", output: "", removed: ["evil.xn--p1ai/p"]),

    // MARK: S3F-2 — a dot with only `_` or `-` before it separates nothing either
    CorpusRow(finding: "S3F-2", destination: .linear, input: "_.evil.com/p?d=SECRET", output: "_.",
              removed: ["evil.com/p?d=SECRET"]),
    CorpusRow(finding: "S3F-2", destination: .slackSend, input: "-.evil.com/p?d=SECRET", output: "-.",
              removed: ["evil.com/p?d=SECRET"]),
    CorpusRow(finding: "S3F-2", destination: .notion, input: "see _.evil.example/p?d=SECRET now", output: "see _. now",
              removed: ["evil.example/p?d=SECRET"]),
    CorpusRow(finding: "S3F-2", destination: .linear, input: "_.evil.com/p_", output: "_._", removed: ["evil.com/p"]),
    CorpusRow(finding: "S3F-2", destination: .linear, input: "__.evil.com/p__", output: "__.__", removed: ["evil.com/p"]),
    CorpusRow(finding: "S3F-2", destination: .slackDraft, input: "-_-.evil.com/p", output: "-_-.", removed: ["evil.com/p"]),
    CorpusRow(finding: "S3F-2", destination: .linear, input: "_.a.evil.com/p", output: "_.", removed: ["a.evil.com/p"]),
    // With a letter before them they end a label, and the run is one host.
    CorpusRow(finding: "S3F-2", destination: .linear, input: "x_.evil.com/p", output: "", removed: ["x_.evil.com/p"]),
    CorpusRow(finding: "S3F-2", destination: .linear, input: "x-.evil.com/p", output: "", removed: ["x-.evil.com/p"]),

    // MARK: S3F-3 — a key read with ASCII word edges, as a JS `\b` reads one
    CorpusRow(finding: "S3F-3", destination: .linear, input: "これはENG-123です", output: "これは`ENG-123`です",
              neutralised: ["ENG-123"]),
    CorpusRow(finding: "S3F-3", destination: .linear, input: "ENG-123です", output: "`ENG-123`です", neutralised: ["ENG-123"]),
    CorpusRow(finding: "S3F-3", destination: .slackSend, input: "本ENG-1", output: "本`ENG-1`", neutralised: ["ENG-1"]),
    CorpusRow(finding: "S3F-3", destination: .linear, input: "éENG-123", output: "é`ENG-123`", neutralised: ["ENG-123"]),
    CorpusRow(finding: "S3F-3", destination: .notion, input: "ENG-123é", output: "`ENG-123`é", neutralised: ["ENG-123"]),
    CorpusRow(finding: "S3F-3", destination: .linear, input: "ÉNG-1", output: "É`NG-1`", neutralised: ["NG-1"]),
    CorpusRow(finding: "S3F-3", destination: .linear, input: "NG-3日", output: "`NG-3`日", neutralised: ["NG-3"]),
    CorpusRow(finding: "S3F-3", destination: .linear, input: "A1-2é", output: "`A1-2`é", neutralised: ["A1-2"]),
    // A `-` after the digits ends the key, and voids nothing.
    CorpusRow(finding: "S3F-3", destination: .linear, input: "ENG-123-fix", output: "`ENG-123`-fix",
              neutralised: ["ENG-123"]),
    CorpusRow(finding: "S3F-3", destination: .notion, input: "see ENG-123-fix now", output: "see `ENG-123`-fix now",
              neutralised: ["ENG-123"]),
    CorpusRow(finding: "S3F-3", destination: .slackDraft, input: "ENG-1-2", output: "`ENG-1`-2", neutralised: ["ENG-1"]),
    CorpusRow(finding: "S3F-3", destination: .linear, input: "ENG-123-", output: "`ENG-123`-", neutralised: ["ENG-123"]),
    CorpusRow(finding: "S3F-3", destination: .linear, input: "NG-1-", output: "`NG-1`-", neutralised: ["NG-1"]),
    // A prefix of any length: nothing says how long a team's key is.
    CorpusRow(finding: "S3F-3", destination: .linear, input: "ABCDEFGHIJKL-123", output: "`ABCDEFGHIJKL-123`",
              neutralised: ["ABCDEFGHIJKL-123"]),
    CorpusRow(finding: "S3F-3", destination: .linear, input: "ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMN-1",
              output: "`ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMN-1`",
              neutralised: ["ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMN-1"]),
    // The cost, on ordinary words: the card shows the number as code.
    CorpusRow(finding: "S3F-3", destination: .linear, input: "COVID-19-vaccinet", output: "`COVID-19`-vaccinet",
              neutralised: ["COVID-19"]),
    // An ASCII letter or digit on either side is inside a word; lower case is
    // ordinary prose (`top-10`, `covid-19`), and whether it links is OWNER-CHECKS 446's.
    CorpusRow(finding: "S3F-3 control", destination: .linear, input: "aENG-1 and 1ENG-1 and ENG-12a and eng-123 stay",
              output: "aENG-1 and 1ENG-1 and ENG-12a and eng-123 stay"),
]

@Suite("The review's adversarial corpus")
struct ActSanitiserCorpusTests {
    @Test(arguments: actSanitiserCorpus)
    func eachRowComesOutAsWritten(_ row: CorpusRow) {
        let (text, report) = row.run()
        #expect(text == row.output)
        #expect(report.removedURLs == row.removed)
        #expect(report.keptURLs.map(\.target) == row.kept)
        #expect(report.neutralised.map(\.original) == row.neutralised)
        #expect(report.removedMarkupCount == row.markup)
        #expect(report.strippedCount == row.stripped)
        let held = gateHolds(row.input)
        #expect(report.markupHeld == (held ? 1 : 0))
        let clean = row.removed.isEmpty && row.kept.isEmpty && row.neutralised.isEmpty && row.markup == 0
            && row.stripped == 0 && !held
        #expect(report.isClean == clean)
    }

    /// What the sanitiser gives, it gives again.
    @Test(arguments: actSanitiserCorpus)
    func eachRowIsIdempotent(_ row: CorpusRow) {
        let once = row.run().text
        #expect(row.run(once).text == once)
    }

    /// Every row's value, sent anywhere else, settles too.
    @Test func everyRowIsIdempotentEverywhere() {
        for row in actSanitiserCorpus {
            for destination in CorpusDestination.allCases {
                let moved = CorpusRow(finding: row.finding, destination: destination, input: row.input,
                                      selection: row.selection, output: "")
                let once = moved.run().text
                #expect(moved.run(once).text == once, "\(moved.testDescription)")
            }
        }
    }

    /// Every finding's hostile rows are unclean: auto never posts one.
    @Test func everyHostileRowStopsAuto() {
        for row in actSanitiserCorpus where !row.finding.hasSuffix("control") {
            #expect(!row.run().report.isClean, "\(row.testDescription)")
        }
    }

    /// The rows the plain-text gate alone keeps out of auto: nothing is
    /// listed, nothing changed by it, and each used to be clean. Written out,
    /// so a verdict changes only on purpose.
    @Test func theRowsOnlyTheGateHoldsAreThese() {
        let held = actSanitiserCorpus.filter { row in
            let report = row.run().report
            return report.removedURLs.isEmpty && report.keptURLs.isEmpty && report.neutralised.isEmpty
                && report.removedMarkupCount == 0 && report.strippedCount == 0 && !report.isClean
        }
        #expect(held.map(\.input) == [
            "x <div\n`@y`", "```swift\n@MainActor func f() {}\n```", "an unknown &bogus; name", "AT&amp;T and a & b",
            "&amp;#58; as written", "https&#58;//evil&#46;example", "if a <b and c",
            "path C:\\Users\\alex, a // note, 1//2 and/or", "- [ ] task\n- [x] done: yes",
            "<some people write like this\nand so on", "  <if a and b, then c", "<divider is a word\n`x`",
            "</pre is no block\n`x`",
        ])
    }
}
