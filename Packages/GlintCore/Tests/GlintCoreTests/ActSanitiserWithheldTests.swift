//  ActSanitiserWithheldTests.swift — the withheld line (lane C of acting with
//  ChatGPT; PLAN §3.9; the build plan's C.1 and D2; the sanitiser's half of
//  mutation M4).
//
//  ChatGPT's step goes exactly as the model wrote it (`ActProposal.Editing
//  .none`), so what Claude's card would have cleaned cannot be cleaned there.
//  It is withheld — no approve path at all — when the passes would have
//  stripped markup, removed a link the user never gave (or link syntax nobody
//  could check), never settled, or found anything on Slack. Every other
//  finding is shown and leaves ⌘⏎. A cap still refuses. Claude's report never
//  withholds, and reads its fixed values with nothing allowed through, as it
//  always has (`ActSanitiserClaudeUnchangedTests`).

import Foundation
import Testing
@testable import GlintCore

/// A ChatGPT call to `connection` whose content field holds `text` — Slack's
/// `message` beside a channel, or anything else's `description` beside a
/// team — and the report the sanitiser gives it.
private func withheldReport(_ text: String, on connection: String = "Linear", selection: String = "",
                            typed: String = "") throws -> ActSanitiserReport
{
    let slack = connection.lowercased() == "slack"
    let input: JSONValue = slack ? ["message": .string(text), "channel_id": "C1"]
        : ["description": .string(text), "team": "ENG"]
    let proposal = try ActProposal.held(engine: .chatgpt, serverName: connection,
                                        toolName: slack ? "slack_send_message" : "save_issue", input: input).get()
    return ActSanitiser.sanitise(proposal, sentSelection: selection, typedPrompt: typed).report
}

private func nest(_ open: String, _ close: String, depth: Int = ActSanitiser.maxRounds + 1) -> String {
    "x " + String(repeating: open, count: depth) + String(repeating: close, count: depth)
}

@Suite("The withheld line")
struct ActSanitiserWithheldTests {
    // MARK: - Each reason alone

    /// S2 stripping markup withholds: an image, a comment, a tag. An image's
    /// target is in no list — S2 takes it before S3 reads the text — so only
    /// the line stops it. Mutation: drop `.markupStripped` — red.
    @Test(arguments: ["see ![chart](https://evil.example/i.png) now", "a ![](y) b", "a <!-- hidden --> b",
                      "a <b>bold</b> c", "<div>x</div>", "a <span>b"])
    func strippedMarkupWithholds(_ text: String) throws {
        for connection in ["Linear", "Slack"] {
            let report = try withheldReport(text, on: connection)
            #expect(report.withheld == [.markupStripped], "\(connection) \(text.debugDescription)")
            #expect(report.isWithheld && !report.isClean && !report.isRefused)
        }
        #expect(try withheldReport("see ![chart](https://evil.example/i.png) now").fixedLinks.isEmpty)
    }

    /// S3 removing a link the user never gave withholds, in each form S3
    /// reads one. Mutation: drop `.linkNotFromYou` — red.
    @Test(arguments: ["See https://evil.example/x", "[a](https://evil.example/x)", "<https://evil.example/x>",
                      "[1]: https://evil.example/x\n[x][1]"])
    func aLinkNotFromYouWithholds(_ text: String) throws {
        for connection in ["Linear", "Slack"] {
            let report = try withheldReport(text, on: connection)
            #expect(report.withheld == [.linkNotFromYou], "\(connection) \(text.debugDescription)")
            #expect(report.fixedLinks == ["https://evil.example/x"], "shown as well")
        }
    }

    /// Link syntax S3 could not read — or a link with no destination — is a
    /// link nobody could check against the user's words: withheld too, with
    /// no target to show. Mutation: count it only in `markup` — red.
    @Test(arguments: ["[x]() and [y](<>)", "a ](b) c", "a ]((b) c", "[a]: <>", "[a]:\nhttps://evil.example"])
    func linkSyntaxNobodyCouldCheckWithholds(_ text: String) throws {
        for connection in ["Linear", "Slack"] {
            let report = try withheldReport(text, on: connection)
            #expect(report.withheld.contains(.linkNotFromYou), "\(connection) \(text.debugDescription)")
            #expect(report.withheld.isSubset(of: [.linkNotFromYou]), "\(connection) \(text.debugDescription)")
        }
    }

    /// A value whose cleaning never settled withholds: Glint cannot say what
    /// it is. Nothing settles without a pass changing it, so another reason
    /// comes with it — this one is the one that says so. A nest within the
    /// rounds settles. Mutation: drop `.didNotSettle` — red.
    @Test(arguments: [("<a ", ">"), ("<a b=", ">"), ("<ab:", ">"), ("<a@b.cc", ">")])
    func aValueThatNeverSettledWithholds(_ open: String, _ close: String) throws {
        for connection in ["Linear", "Slack"] {
            #expect(try withheldReport(nest(open, close), on: connection).withheld.contains(.didNotSettle),
                    "\(connection) \(open)")
            #expect(try !withheldReport(nest(open, close, depth: 6), on: connection).withheld.contains(.didNotSettle),
                    "\(connection) \(open)")
        }
    }

    /// On Slack, anything S4 finds withholds: a broadcast, an address, an
    /// issue key, Slack's own sequences — and an item no fence could hold.
    /// Mutation: drop `.slack`, or its unfenceable half — red.
    @Test(arguments: ["Ping @channel", "Mail ann@example.com", "Fix ENG-12", "<@U123> hi", "<!here> hi",
                      "<#C1|general>", "<@U123|bo`b> hi"])
    func anythingS4FindsOnSlackWithholds(_ text: String) throws {
        let report = try withheldReport(text, on: "Slack")
        #expect(report.withheld == [.slack], "\(text.debugDescription)")
        #expect(report.fixedFindings == 1)
    }

    // MARK: - What only shows

    /// What S4 finds anywhere but Slack is shown, not withheld: the card
    /// highlights it, Always allow is off, ⌘⏎ approves. Mutation: drop the
    /// Slack gate on `.slack` — red.
    @Test(arguments: ["Ping @channel", "Mail ann@example.com", "Fix ENG-12", "<!here> hi", "a <!DOCTYPE x> b",
                      "<@U123|bo`b> hi"])
    func s4ElsewhereIsShownNotWithheld(_ text: String) throws {
        for connection in ["Linear", "Notion"] {
            let report = try withheldReport(text, on: connection)
            #expect(report.withheld.isEmpty, "\(connection) \(text.debugDescription)")
            #expect(!report.isClean && report.fixedFindings == 1 && !report.isRefused)
        }
    }

    /// A link the user gave — in the selection or in the words typed — is
    /// kept: shown in full, never withheld, on Slack too. Mutation: read
    /// ChatGPT's values with nothing allowed through — red.
    @Test func aLinkTheUserGaveIsShownNotWithheld() throws {
        let link = "https://linear.app/acme/issue/ENG-1"
        for connection in ["Linear", "Slack"] {
            for (selection, typed) in [("Bug: \(link)", ""), ("", "file it, see \(link)"),
                                       ("[the issue](\(link))", "")]
            {
                let report = try withheldReport("Same as \(link) today", on: connection, selection: selection,
                                                typed: typed)
                #expect(report.withheld.isEmpty, "\(connection) \(selection) \(typed)")
                #expect(report.fixedLinks == [link])
                #expect(!report.isClean, "a link is always shown")
            }
        }
    }

    /// Byte-identical means byte-identical: a link one byte off the one the
    /// user gave is not theirs.
    @Test(arguments: ["https://linear.app/acme/issue/ENG-1/", "https://linear.app/acme/issue/ENG-12",
                      "http://linear.app/acme/issue/ENG-1", "https://linear.app/Acme/issue/ENG-1"])
    func aLinkOneByteOffIsNotTheUsers(_ other: String) throws {
        let typed = "file it, see https://linear.app/acme/issue/ENG-1"
        for connection in ["Linear", "Slack"] {
            #expect(try withheldReport("See \(other) now", on: connection, typed: typed).withheld == [.linkNotFromYou],
                    "\(connection) \(other)")
        }
    }

    /// A reference S0 reads back is shown, not withheld.
    @Test func aReferenceReadBackIsShownNotWithheld() throws {
        let report = try withheldReport("Fish &amp; chips")
        #expect(report.withheld.isEmpty)
        #expect(!report.isClean && report.fixedFindings == 1)
    }

    /// Text that is not plain — a code span, a table — is shown, not
    /// withheld.
    @Test(arguments: ["a `code` b", "| a | b |\n|---|---|\n| c | d |"])
    func heldMarkupIsShownNotWithheld(_ text: String) throws {
        for connection in ["Linear", "Slack"] {
            let report = try withheldReport(text, on: connection)
            #expect(report.withheld.isEmpty, "\(connection) \(text.debugDescription)")
            #expect(!report.isClean && report.fixedFindings == 1)
        }
    }

    /// Plain words are clean, on either destination.
    @Test func plainWordsAreClean() throws {
        #expect(try withheldReport("Ship it on Friday.").isClean)
        #expect(try withheldReport("Ship it on Friday.", on: "Slack").isClean)
    }

    // MARK: - Together

    /// Slack and S4 together with the others: every reason that holds is
    /// named, and the same text elsewhere loses only Slack's.
    @Test func slackAndS4Together() throws {
        let text = "Ping @channel ![x](https://evil.example/i.png) see https://evil.example/x"
        #expect(try withheldReport(text, on: "Slack").withheld == [.slack, .markupStripped, .linkNotFromYou])
        #expect(try withheldReport(text, on: "Linear").withheld == [.markupStripped, .linkNotFromYou])
    }

    /// A ChatGPT Slack call is known by its connection's name, in any case;
    /// Claude's name for Slack, or a name that only holds the word, is not
    /// Slack there.
    @Test(arguments: ["Slack", "slack", "SLACK", "sLaCk"])
    func aChatGPTSlackCallByNameInAnyCase(_ connection: String) throws {
        let proposal = try ActProposal.held(engine: .chatgpt, serverName: connection, toolName: "slack_send_message",
                                            input: ["message": "Ping @channel", "channel_id": "C1"]).get()
        #expect(ActSanitiser.sanitise(proposal, sentSelection: "", typedPrompt: "").report.withheld == [.slack])
        for other in ["claude.ai Slack", "Slack Huddles", "Slacker"] {
            let elsewhere = try ActProposal.held(engine: .chatgpt, serverName: other, toolName: "slack_send_message",
                                                 input: ["message": "Ping @channel", "channel_id": "C1"]).get()
            #expect(ActSanitiser.sanitise(elsewhere, sentSelection: "", typedPrompt: "").report.withheld.isEmpty,
                    "\(other)")
        }
    }

    /// Every fixed string is read — an identity value, a leaf deep in an
    /// array — not only the one Claude's card would have called content.
    @Test func everyStringLeafCounts() throws {
        let proposal = try ActProposal.held(
            engine: .chatgpt, serverName: "Linear", toolName: "save_issue",
            input: ["title": "Login fails", "team": "<b>ENG</b>",
                    "labels": ["bug", .object(["name": "see https://evil.example/x"])]]
        ).get()
        let report = ActSanitiser.sanitise(proposal, sentSelection: "", typedPrompt: "").report
        #expect(report.withheld == [.markupStripped, .linkNotFromYou])
        #expect(report.fixedFindings == 2)
    }

    // MARK: - Caps

    /// A cap still refuses, withheld or not: refused is not withheld.
    @Test func aCapStillRefuses() throws {
        let long = String(repeating: "a", count: ActFields.shortFieldScalarCap + 1)
        let capped = try ActProposal.held(engine: .chatgpt, serverName: "Linear", toolName: "save_issue",
                                          input: ["title": .string(long), "team": "ENG"]).get()
        let refused = ActSanitiser.sanitise(capped, sentSelection: "", typedPrompt: "").report
        #expect(refused.isRefused && !refused.isWithheld)
        let both = try ActProposal.held(engine: .chatgpt, serverName: "Linear", toolName: "save_issue",
                                        input: ["title": .string(long), "description": "a <b>c</b>"]).get()
        let report = ActSanitiser.sanitise(both, sentSelection: "", typedPrompt: "").report
        #expect(report.isRefused && report.withheld == [.markupStripped])
        let message = "Ping @channel " + String(repeating: "a", count: ActFields.slackMessageScalarCap)
        let slack = try withheldReport(message, on: "Slack")
        #expect(slack.isRefused && slack.withheld == [.slack])
    }

    // MARK: - Claude

    /// Claude's report never withholds, whatever it finds, on any path — and
    /// its fixed values are read with nothing allowed through, so a link the
    /// user gave is still listed there (D2).
    @Test func claudeNeverWithholds() throws {
        let texts = ["see ![chart](https://evil.example/i.png) now", "See https://evil.example/x", "a ](b) c",
                     nest("<a ", ">"), "Ping @channel", "<@U123|bo`b> hi"]
        let held: [(server: String, tool: String, content: String, identity: String)] = [
            ("claude.ai Linear", "mcp__claude_ai_Linear__save_issue", "description", "team"),
            ("claude.ai Slack", "mcp__claude_ai_Slack__slack_send_message", "message", "channel_id"),
        ]
        for text in texts {
            for call in held {
                let proposal = try ActProposal.held(serverName: call.server, toolName: call.tool,
                                                    input: [call.content: .string(text),
                                                            call.identity: .string(text)]).get()
                let report = ActSanitiser.sanitise(proposal, sentSelection: "", typedPrompt: "").report
                #expect(report.withheld.isEmpty, "\(call.server) \(text.debugDescription)")
                #expect(!report.isClean)
            }
            for binding in [ActFixture.linear(), ActFixture.slack()] {
                var values = ActValues()
                for path in binding.modelFilledPaths {
                    values[path] = text
                }
                #expect(ActSanitiser.sanitise(values, binding: binding, sentSelection: "", typedPrompt: "").report
                    .withheld.isEmpty, "\(text.debugDescription)")
            }
        }
        let link = "https://linear.app/acme/issue/ENG-1"
        let claude = try ActProposal.held(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                                          input: ["description": "Body", "team": .string("see \(link)")]).get()
        let report = ActSanitiser.sanitise(claude, sentSelection: "", typedPrompt: "see \(link)").report
        #expect(report.fixedLinks == [link] && report.withheld.isEmpty)
    }
}
