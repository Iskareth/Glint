//  CopyActTests.swift — act mode's words (M8 lane C; `Copy.Act`,
//  `Copy.ActConnect`, `ActReasonText`): the residue as THREAT-MODEL §6
//  publishes it, the names the card uses, every stop saying nothing was
//  sent, every violation saying where to check, and the CLI's reason shown
//  verbatim with nothing hidden or escaping in it.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

@Suite("Act mode's words")
struct CopyActTests {
    /// Settings shows the residue beside the actions; THREAT-MODEL §6
    /// publishes it; GlintCore's `ActResidueDocTests` holds the same list.
    /// A sentence changed in one place and not the other fails here.
    @Test func residueSentencesWordForWord() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/THREAT-MODEL.md")
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(Copy.Act.residue.count == 11)
        for (index, sentence) in Copy.Act.residue.enumerated() {
            #expect(text.contains("\n\(index + 1). \(sentence)\n"), "residue sentence \(index + 1) differs from §6")
        }
        #expect(Copy.Act.residue[5]
            == "In auto, nobody reads it before it is sent: text hidden in what you selected can choose the words posted as you.")
    }

    /// The card's residue sentence: the managed one wherever a managed
    /// policy is on the Mac, the notifications one for a send, the first
    /// otherwise.
    @Test func eachCardCarriesItsResidueSentence() {
        #expect(Copy.Act.residue(for: .linearSaveIssueCreate, managedPolicy: false) == Copy.Act.residue[0])
        #expect(Copy.Act.residue(for: nil, managedPolicy: false) == Copy.Act.residue[0])
        #expect(Copy.Act.residue(for: .slackSendMessage, managedPolicy: false) == Copy.Act.residue[1])
        #expect(Copy.Act.residue(for: .slackSendMessageDraft, managedPolicy: false) == Copy.Act.residue[0])
        for table in [nil] + ActKnownTable.allCases.map(Optional.some) {
            #expect(Copy.Act.residue(for: table, managedPolicy: true) == Copy.Act.residue[6])
        }
    }

    @Test func theCardNamesTheVendorAndTheTool() {
        #expect(Copy.Act.vendor("claude.ai Linear") == "Linear")
        #expect(Copy.Act.vendor("claude.ai Google Drive") == "Google Drive")
        #expect(Copy.Act.vendor("my-server") == "my-server")
        #expect(Copy.Act.vendor("claude.ai ") == "claude.ai ")
        #expect(Copy.Act.provenance("claude.ai Linear") == "claude.ai connector · Linear")
        // The tool's own name, by the CLI's prefix — the same as each known
        // table's.
        for table in ActKnownTable.allCases {
            #expect(Copy.Act.toolPart(table.toolName, serverName: table.serverName) == table.toolPart)
        }
        #expect(Copy.Act.toolPart("mcp__claude_ai_ClickUp__clickup_create_task", serverName: "claude.ai ClickUp")
            == "clickup_create_task")
        // Another server's tool is not cut by this one's prefix.
        #expect(Copy.Act.toolPart("mcp__other__x", serverName: "claude.ai Linear") == "mcp__other__x")
    }

    /// Everything that writes says "as you" (research §2.5).
    @Test func everyVerbSaysAsYou() {
        for table in [nil] + ActKnownTable.allCases.map(Optional.some) {
            let verb = Copy.Act.verb(table: table, serverName: "claude.ai ClickUp",
                                     toolName: "mcp__claude_ai_ClickUp__clickup_create_task")
            #expect(verb.contains("as you"), "\(String(describing: table))")
        }
        #expect(Copy.Act.verb(table: nil, serverName: "claude.ai ClickUp",
                              toolName: "mcp__claude_ai_ClickUp__clickup_create_task")
            == "Run clickup_create_task on ClickUp as you")
        #expect(Copy.Act.verb(table: .slackSendMessage, serverName: "", toolName: "")
            == "Post to Slack as you, at once")
    }

    /// Every stop says nothing was sent — except the two that are not about
    /// an act that ran: a hidden character to remove, a binding to connect
    /// again — and none quotes a value.
    @Test func everyStopSaysNothingWasSent() {
        let stops: [Copy.Act.Stop] = [
            .busy, .couldNotStart, .connectorNotReady(vendor: "Linear"), .reconnect(vendor: "Linear"),
            .toolMissing(vendor: "Linear"), .cliChanged, .setupDiffered, .stalled, .callDiffered, .noCall, .cancelled,
            .withdrawn, .processDied, .inputRejected, .valuesRefused, .valuesFailed, .overCap, .engineNotReady,
            .connectionNotListed(vendor: "Linear"),
        ]
        for stop in stops {
            let sentence = Copy.Act.stopped(stop)
            #expect(sentence.contains("Nothing was sent") || sentence.contains("before anything was sent"),
                    "\(stop): \(sentence)")
        }
        #expect(Copy.Act.stopped(.reconnect(vendor: "Linear"))
            .hasPrefix("Reconnect Linear at claude.ai › Settings › Connectors."))
        #expect(!Copy.Act.stopped(.hiddenCharacters).contains("Nothing was sent"))
    }

    /// A Claude Code that changed in a way this Glint does not know turns
    /// actions off until Glint updates, in those words (the owner,
    /// 2026-11-17; DESIGN decision 285).
    @Test func aChangedClaudeCodeTurnsActionsOff() {
        #expect(Copy.Act.stopped(.cliChanged) == """
        Claude Code changed in a way this version of Glint doesn't know yet, so actions are off until Glint \
        updates. Nothing was sent.
        """)
        // A stall is not a change: its own words, never "update".
        #expect(Copy.Act.stopped(.stalled)
            == "Claude Code stopped answering, so Glint ended the action. Nothing was sent.")
        #expect(!Copy.Act.stopped(.stalled).contains("update"))
    }

    /// An act conversation's words, pinned: the live line, the steps, the card,
    /// the keys and What's sent (the owner's block of 2026-11-12).
    @Test func aConversationsWords() {
        let words = Copy.Act.Conversation.self
        #expect(Copy.Act.stopped(.connectionNotListed(vendor: "Linear"))
            == "Linear isn't connected. Connect it in Settings › Connections. Nothing was sent.")
        #expect(words.connecting(["Linear"]) == "Connecting to Linear…")
        #expect(words.connecting(["Linear", "Slack"]) == "Connecting to Linear and Slack…")
        #expect(words.working == "Claude is working…")
        #expect(words.looking(toolPart: "list_teams", connection: "Linear") == "Listing teams in Linear…")
        #expect(words.looking(toolPart: "notion-search", connection: "Notion") == "Searching in Notion…")
        #expect(words.looking(toolPart: "slack_read_channel", connection: "Slack") == "Reading channel in Slack…")
        #expect(words.looking(toolPart: "do_thing", connection: "Linear") == "Looking in Linear…")
        #expect(words.lookedUp(toolPart: "list_teams", connection: "Linear") == "Listed teams in Linear")
        #expect(words.lookedUp(toolPart: "do_thing", connection: "Linear") == "Looked in Linear · do_thing")
        #expect(words.trail(connection: "Linear", count: 3) == "Looked in Linear · 3 steps")
        #expect(words.trail(connection: "Linear", count: 1) == "Looked in Linear · 1 step")
        #expect(words.sent(toolPart: "create_issue", connection: "Linear") == "Created in Linear · create_issue")
        #expect(words.sent(toolPart: "frobnicate", connection: "Linear") == "Done in Linear · frobnicate")
        #expect(words.sentUnread(toolPart: "save_issue", connection: "Linear")
            == "Sent without asking (Always allow) · Linear · save_issue")
        #expect(words.notSent(.changed) == "Not sent — you asked for a change.")
        #expect(words.notSent(.declined) == "Not sent. You cancelled.")
        #expect(words.mayHaveHappened("Linear") == "May have happened — check Linear.")
        #expect(words.moreWaiting(1) == "1 more waiting")
        #expect(words.askWith(["claude.ai Linear"]) == "Ask Claude with Linear")
        #expect(words.askWith(["claude.ai Linear", "claude.ai Slack"]) == "Ask Claude with Linear and Slack")
        #expect(words.scopeOnly(["Linear"]) == "This conversation has Linear only")
        #expect(words.approve == "Approve" && words.alwaysAllow == "Always allow" && words.cancel == "Cancel")
        #expect(words.words(of: ["title": "Export", "team": "ENG"]) == ["team: ENG", "title: Export"])
        #expect(Copy.Context.canUse(connections: "Linear")
            == "Claude can use: Linear (looks things up without asking; asks before changing anything)")
        #expect(Copy.Act.autoNote(.askedElsewhere)
            == "Claude Code's settings on this Mac ask for this one, so Glint asks every time.")
        for why: ActAuto.Why in [.addressHeld, .turnedDown, .tooMany] {
            #expect(Copy.Act.autoNote(why)?.hasPrefix("Not sent automatically:") == true, "\(why)")
        }
        #expect(Copy.Act.autoNote(.noRule) == nil)
    }

    /// A field's label is its key, as the tool has it, with a nested one's whole
    /// path: a label must not hide where a value goes.
    @Test func aFieldsLabelIsItsPath() {
        #expect(Copy.Act.Conversation.fieldLabel(ActFieldPath(key: "title")) == "title")
        #expect(Copy.Act.Conversation.fieldLabel(ActFieldPath(key: "channel_id")) == "channel id")
        #expect(Copy.Act.Conversation.fieldLabel(ActFieldPath([.key("pages"), .index(0), .key("properties"),
                                                               .key("title")]))
            == "pages › 0 › properties › title")
    }

    /// Every "may have happened" says so, and where to check.
    @Test func everyViolationSaysWhereToCheck() {
        let all: [Copy.Act.MayHaveHappened] = [.approvedElsewhere, .otherCall, .secondCall, .withdrawn,
                                                .endedBeforeAnswer, .noAnswer]
        for why in all {
            let sentence = Copy.Act.mayHaveHappened(why, label: "ENG triage")
            #expect(sentence.hasPrefix("This may have happened — check ENG triage."), "\(why)")
        }
        #expect(Copy.Act.headlineMayHaveHappened(label: "ENG triage")
            == "An action may have happened — check ENG triage.")
    }

    /// An expired card says what ⌘⏎ does on it, word for word (DESIGN decision
    /// 193): one that was Ready starts again and sends; one that never was
    /// starts again and sends nothing, and has not "waited".
    @Test func anExpiredCardsWordsAreItsOwn() {
        #expect(Copy.Act.expired
            == "Nothing was sent: the card waited five minutes. ⌘⏎ starts again and sends these values.")
        #expect(Copy.Act.expiredBeforeReady == "Nothing was sent: five minutes ran out before this card was ready. "
            + "⌘⏎ starts again, and nothing is sent until you press ⌘⏎ once more.")
        #expect(Copy.Act.startAgain == "Start again")
        #expect(Copy.Act.startAgainAndSend == "Start again and send")
    }

    /// What sanitising did, line by line: every removed link listed, every
    /// kept one in full with its text beside it when they differ, every
    /// neutralised mention, the counts, the caps — and the clean report said
    /// as such.
    @Test func whatSanitisingDidIsListed() {
        #expect(Copy.Act.sanitising(ActSanitiserReport()) == ["Nothing needed removing."])
        let report = ActSanitiserReport(
            removedURLs: ["https://a.example", "b.example"],
            keptURLs: [.init(target: "https://linear.app/x", text: "the issue"),
                       .init(target: "https://c.example", text: "https://c.example")],
            neutralised: [.init(kind: .mention, original: "@here"), .init(kind: .issueKey, original: "ENG-1")],
            strippedCount: 1, removedMarkupCount: 2,
            capsHit: [.field(ActFieldPath(key: "title"), cap: 256), .total(cap: 20000)]
        )
        #expect(Copy.Act.sanitising(report) == [
            "Removed 2 links: https://a.example, b.example",
            "Kept 2 links you selected or typed: https://linear.app/x (shown as “the issue”), https://c.example",
            "Made inert: @here, ENG-1",
            "Removed 1 hidden character",
            "Removed 2 images or tags",
            "title is over its 256-character limit",
            "The fields are over 20,000 characters together",
        ])
        // A conversation's fixed values: read, never rewritten (DESIGN
        // decision 273).
        #expect(Copy.Act.sanitising(ActSanitiserReport(fixedLinks: ["https://a.example/x", "b.example"],
                                                       fixedFindings: 2)) == [
            "2 links in the fixed lines, sent as Claude wrote them: https://a.example/x, b.example",
            "2 fixed lines aren't plain text and go as Claude wrote them. Read them first.",
        ])
    }

    /// A value that is not plain text was not changed for it, and the card always
    /// says it needs a read (the review's S3R-3): what the scanners list is not
    /// all such a value may hold, and one hidden character or one issue key must
    /// not be able to turn the warning off. It never says nothing changed beside
    /// a line that says something did.
    @Test func textThatIsNotPlainAlwaysSaysSo() {
        let held = "Nothing was changed, but this isn't plain text: it may link, mention or hold hidden words. Read it first."
        let beside = "This wasn't plain text: what isn't listed here may still link, mention or hold hidden words. Read it first."
        #expect(Copy.Act.heldNotChanged == held)
        #expect(Copy.Act.heldBesideFindings == beside)
        #expect(Copy.Act.sanitising(ActSanitiserReport(markupHeld: 1)) == [held])
        #expect(Copy.Act.sanitising(ActSanitiserReport(markupHeld: 2)) == [held])
        for (report, line) in [
            (ActSanitiserReport(removedURLs: ["https://a.example"]), "Removed 1 link: https://a.example"),
            (ActSanitiserReport(keptURLs: [.init(target: "https://a.example")]),
             "Kept 1 link you selected or typed: https://a.example"),
            (ActSanitiserReport(neutralised: [.init(kind: .mention, original: "@here")]), "Made inert: @here"),
            (ActSanitiserReport(strippedCount: 1), "Removed 1 hidden character"),
            (ActSanitiserReport(removedMarkupCount: 1), "Removed 1 image or tag"),
            (ActSanitiserReport(readBackCount: 1),
             "Turned character codes like &#96; into the characters they stand for"),
        ] {
            #expect(Copy.Act.sanitising(report) == [line], "\(report)")
            var alsoHeld = report
            alsoHeld.markupHeld = 1
            #expect(Copy.Act.sanitising(alsoHeld) == [line, beside], "\(alsoHeld)")
        }
        #expect(Copy.Act.sanitising(ActSanitiserReport(markupHeld: 1, capsHit: [.total(cap: 20000)]))
            == [held, "The fields are over 20,000 characters together"])
        #expect(Copy.Act.sanitising(ActSanitiserReport(removedURLs: ["a.example"], markupHeld: 1,
                                                       capsHit: [.total(cap: 20000)]))
            == ["Removed 1 link: a.example", beside, "The fields are over 20,000 characters together"])
    }

    /// Why auto stopped, in words true whether Glint changed the text or only
    /// held it: it never claims a change that was not made.
    @Test func whyAutoStoppedIsTrueOfAValueLeftAsItIs() {
        #expect(Copy.Act.autoNote(.sanitiserFoundSomething)
            == "Not sent automatically: this isn't plain text — read it first.")
    }

    /// The CLI's reason, verbatim — with escape codes, control characters
    /// and hidden characters taken out, line breaks as spaces.
    @Test func theCLIsReasonIsShownWithNothingHiddenInIt() {
        #expect(ActReasonText.clean("Your organisation requires approval.") == "Your organisation requires approval.")
        #expect(ActReasonText.clean("\u{1B}[31mDenied\u{1B}[0m by policy") == "Denied by policy")
        #expect(ActReasonText.clean("\u{9B}1;32mOK") == "OK")
        #expect(ActReasonText.clean("a\u{1B}]8;;https://evil.example\u{07}link\u{1B}]8;;\u{07}b") == "alinkb")
        #expect(ActReasonText.clean("a\u{1B}]0;title\u{1B}\\b") == "ab")
        #expect(ActReasonText.clean("line one\nline two\r\n\tthree") == "line one line two three")
        #expect(ActReasonText.clean("in\u{200B}vis\u{E0041}ible\u{202E}") == "invisible")
        #expect(ActReasonText.clean("\u{FEFF}start") == "start")
        #expect(ActReasonText.clean("\u{00}\u{07}\u{7F}") == "")
    }

    @Test func whatsSentSaysWhereAnActWrites() {
        #expect(Copy.Context.writesTo(label: "ENG triage", tool: "save_issue") == "Writes to: ENG triage (save_issue)")
        let chip = ChipItem(id: "file", title: "File in Linear", actLabel: "ENG triage")
        #expect(Copy.chipHelp(chip, mode: .read) == "Writes to ENG triage as you")
        #expect(Copy.ChipDisclosure(chip: chip, mode: .read).isEmpty == false)
    }
}
