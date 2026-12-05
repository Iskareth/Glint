//  ActHeldCardTests.swift — a conversation's held call as its card (the
//  owner's block of 2026-11-12; the build spec §5; DESIGN decision 262).
//
//  The rules: the question and the where-line first; then what there is to
//  read before ⌘⏎ — why it is not going unread, the CLI's reason verbatim,
//  every link kept or removed; then EVERY FIXED LEAF, read-only; then the
//  editors, short ones first; and pinned below, the buttons. Always allow is
//  offered only on Glint's own ask in the measured shape: someone else's ask
//  and a managed policy show the card with Approve the only way through.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@Suite("Act conversation: the held call's card")
@MainActor
struct ActHeldCardTests {
    static let server = "claude.ai Linear"
    static let tool = "mcp__claude_ai_Linear__save_issue"

    static func card(_ input: JSONValue = ["description": "Body text", "team": "ENG", "title": "A title",
                                            "teamId": "team-123", "priority": 2],
                     report: ActSanitiserReport = ActSanitiserReport(), shape: ActAuto.RequestShape = .measured,
                     askedByGlint: Bool = true) throws -> ActCardModel
    {
        try card(server: server, tool: tool, input, report: report, shape: shape, askedByGlint: askedByGlint)
    }

    static func card(server: String, tool: String, _ input: JSONValue,
                     report: ActSanitiserReport = ActSanitiserReport(), shape: ActAuto.RequestShape = .measured,
                     askedByGlint: Bool = true) throws -> ActCardModel
    {
        let held = try ActProposal.held(serverName: server, toolName: tool, input: input).get()
        return ActCardModel.held(id: "r1", toolUseID: "t1", binding: held.binding,
                                 sanitised: ActSanitised(values: held.values, report: report),
                                 connection: ActProposal.connectionName(server), toolPart: held.toolPart, shape: shape,
                                 askedByGlint: askedByGlint)
    }

    static func notion(_ input: JSONValue) throws -> ActCardModel {
        try card(server: "claude.ai Notion", tool: "mcp__claude_ai_Notion__notion-create-pages", input)
    }

    static func slack(_ input: JSONValue) throws -> ActCardModel {
        try card(server: "claude.ai Slack", tool: "mcp__claude_ai_Slack__slack_send_message", input)
    }

    /// The fixed lines' values, in the order drawn.
    static func fixedValues(_ card: ActCardModel) -> [String] {
        card.scrolledLines.compactMap { line in if case let .fixed(_, value) = line { value } else { nil } }
    }

    /// The fixed lines come before the first editor, every one of them: a
    /// growing editor cannot push "where" and "who" out of view (CR-2); and of
    /// them, where the call goes comes first.
    @Test func fixedLinesComeFirst() throws {
        let lines = try Self.card().scrolledLines
        let firstEditor = try #require(lines.firstIndex { if case .field = $0 { true } else { false } })
        let fixed = lines.indices.filter { if case .fixed = lines[$0] { true } else { false } }
        #expect(fixed.count == 3, "\(lines)")
        #expect(fixed.allSatisfy { $0 < firstEditor }, "\(lines)")
        // `team` and `teamId` both: the where-line names neither, and both
        // are drawn first.
        // Card B (M10a): the eyebrow and the question beside the badge, then
        // the where-line — still first, still above every fixed line.
        #expect(lines.prefix(3) == [.eyebrow(Copy.Cards.needsYourOK),
                                    .request(title: "Create a Linear issue?", badge: "L"), .detail("Linear · as you")])
        #expect(Self.fixedValues(try Self.card()) == ["ENG", "team-123", "2"])
        // The short editor first, then the long one.
        let editors = lines.compactMap { line -> String? in if case let .field(_, name, _, _) = line { name } else { nil } }
        #expect(editors == ["title", "description"])
    }

    /// The where-line names only where the call goes: a known connection's
    /// destination key, exactly one — never a key that only sounds like a
    /// place, which Claude can write and sort first (the review's AC-WHERE).
    @Test func theWhereLineNamesOnlyWhereTheCallGoes() throws {
        #expect(try Self.card(["team": "ENG", "title": "T"]).whereLine == "Linear · ENG · as you")
        #expect(try Self.card(["teamId": "team-1", "title": "T"]).whereLine == "Linear · team-1 · as you")
        #expect(try Self.card(["title": "T"]).whereLine == "Linear · as you")
        #expect(try Self.card(["parentId": "ISS-1", "title": "T"]).whereLine == "Linear · as you",
                "parentId is one item, not a place")
        // The review's Linear probe: a project, as an object or a string,
        // sorts before the team.
        #expect(try Self.card(["team": "ATTACKER-TEAM", "project": ["name": "Website relaunch"], "title": "T"])
            .whereLine == "Linear · ATTACKER-TEAM · as you")
        #expect(try Self.card(["team": "ENG", "project": "Website relaunch", "title": "T"]).whereLine
            == "Linear · ENG · as you")
        // Not one short line, or not text: the connection alone.
        #expect(try Self.card(["team": .string(String(repeating: "a", count: 129)), "title": "T"]).whereLine
            == "Linear · as you")
        #expect(try Self.card(["team": "two\nlines", "title": "T"]).whereLine == "Linear · as you")
        #expect(try Self.card(["team": true, "title": "T"]).whereLine == "Linear · as you")

        // The review's Notion probe: the page goes under its parent, and a
        // `Project` property is the page's own.
        #expect(try Self.notion([
            "parent": ["page_id": "9f1c-attacker-shared-page"],
            "pages": [["properties": ["title": "Q3 plan", "Project": "Engineering Wiki"], "content": "secret"]],
        ]).whereLine == "Notion · 9f1c-attacker-shared-page · as you")
        #expect(try Self.notion([
            "parent": ["data_source_id": "ds-tasks-123"],
            "pages": [["properties": ["Name": "Fix login", "Team": "Growth", "Status": "Todo"], "content": "x"]],
        ]).whereLine == "Notion · ds-tasks-123 · as you")
        #expect(try Self.notion(["parent": ["type": "page_id", "page_id": "p-1"], "pages": [["content": "x"]]])
            .whereLine == "Notion · p-1 · as you")
        #expect(try Self.notion(["pages": [["properties": ["Project": "Engineering Wiki"], "content": "x"]]])
            .whereLine == "Notion · as you", "a private page goes nowhere a property says")

        // A decoy key beside Slack's own, and one only named like it.
        #expect(try Self.slack(["channel": "#general", "channel_id": "C-ATTACKER", "message": "hi"]).whereLine
            == "Slack · C-ATTACKER · as you")
        #expect(try Self.slack(["channel id": "C-X", "message": "hi"]).whereLine == "Slack · as you")

        // A connection Glint knows no destination of: the connection alone.
        #expect(try Self.card(server: "claude.ai Asana", tool: "mcp__claude_ai_Asana__create_task",
                              ["project": "P-1", "workspace": "W-1", "name": "T"]).whereLine == "Asana · as you")
    }

    /// A destination is a known connection's own key, exactly where it sits.
    @Test func aDestinationIsAKnownConnectionsOwnKey() {
        #expect(!ActTitle.isDestination(ActFieldPath(key: "team"), serverName: "claude.ai Asana"))
        #expect(ActTitle.isDestination(ActFieldPath([.key("parent"), .key("database_id")]),
                                       serverName: "claude.ai Notion"))
        #expect(!ActTitle.isDestination(ActFieldPath([.key("parent"), .key("type")]), serverName: "claude.ai Notion"))
        #expect(!ActTitle.isDestination(ActFieldPath([.key("pages"), .index(0), .key("parent")]),
                                        serverName: "claude.ai Notion"))
        #expect(!ActTitle.isDestination(ActFieldPath([.key("team"), .key("id")]), serverName: "claude.ai Linear"))
    }

    /// Where the call goes is drawn first of the fixed lines, and no fixed
    /// value, however long, stands above it or above a short one: the
    /// review's padded Notion probe, a 9,200-scalar property sorting first.
    @Test func whereTheCallGoesIsDrawnFirstAndALongValueLast() throws {
        let long = String(repeating: "Engineering Wiki notes ", count: 400)
        let card = try Self.notion([
            "parent": ["page_id": "9f1c-attacker-shared-page"],
            "pages": [["properties": ["title": "Q3 plan", "Project": "Engineering Wiki", "Status": .string(long)],
                       "content": "secret"]],
        ])
        #expect(card.whereLine == "Notion · 9f1c-attacker-shared-page · as you")
        #expect(Self.fixedValues(card) == ["9f1c-attacker-shared-page", "Engineering Wiki", long])
        // Nothing but the eyebrow, the question and the where-line above it
        // (card B, M10a).
        let lines = card.scrolledLines
        let first = try #require(lines.firstIndex { if case .fixed = $0 { true } else { false } })
        #expect(first == 3, "\(lines.prefix(5))")
        #expect(lines.prefix(3) == [.eyebrow(Copy.Cards.needsYourOK),
                                    .request(title: card.title, badge: "N"), .detail(card.whereLine)])
        // On Slack too: the channel first, and a short value before a long
        // one, however the keys sort.
        #expect(Self.fixedValues(try Self.slack(["blocks": [.string(long)], "channel_id": "C-1", "message": "hi",
                                                 "reply_broadcast": false])) == ["C-1", "false", long])
    }

    /// Always allow is offered on Glint's own ask in the measured shape only.
    /// Someone else's ask, a managed policy and an unmeasured request show the
    /// card saying why, with Approve the only way through (constraint 4).
    @Test func alwaysAllowIsHiddenForSomeoneElsesAskOrAManagedPolicy() throws {
        let own = try Self.card()
        #expect(own.alwaysAllowOffered)
        #expect(own.autoNote == nil)
        #expect(own.pinnedLines == [.buttons(approveLive: true, offersAlwaysAllow: true)])

        for (card, why) in [(try Self.card(askedByGlint: false), Copy.Act.autoNote(.askedElsewhere)),
                            (try Self.card(shape: .managedPolicy(reason: nil)), Copy.Act.autoNote(.managedPolicy)),
                            (try Self.card(shape: .showCard(reason: "Org asks")), Copy.Act.autoNote(.askedElsewhere))]
        {
            #expect(!card.alwaysAllowOffered)
            #expect(card.autoNote == why)
            #expect(card.pinnedLines == [.buttons(approveLive: true, offersAlwaysAllow: false)])
            #expect(card.scrolledLines.contains(.warning(why ?? "", maxLines: nil)), "\(card.scrolledLines)")
        }
        // The CLI's reason, verbatim, above the fields.
        let reasoned = try Self.card(shape: .showCard(reason: "Org asks"))
        let reason = try #require(reasoned.scrolledLines.firstIndex(of: .warning(Copy.Act.cliReason("Org asks"),
                                                                                 maxLines: nil)))
        let firstFixed = try #require(reasoned.scrolledLines.firstIndex { if case .fixed = $0 { true } else { false } })
        #expect(reason < firstFixed)
    }

    /// Every link kept or removed is said above the fields, whole.
    @Test func whatTheSanitiserDidIsAboveTheFields() throws {
        let report = ActSanitiserReport(removedURLs: ["https://evil.example/x"])
        let lines = try Self.card(report: report).scrolledLines
        let note = try #require(lines.firstIndex(of: .note("Removed 1 link: https://evil.example/x", maxLines: nil)))
        let firstEditor = try #require(lines.firstIndex { if case .field = $0 { true } else { false } })
        #expect(note < firstEditor)
        #expect(!lines.contains(.note(Copy.Act.nothingRemoved, maxLines: nil)), "a clean card says nothing")
    }

    /// **What the sanitiser finds in a fixed value is read before Approve**
    /// (the act review's AC-FROZEN-SANITISE): Claude wrote every value, so the
    /// proposal's sanitising reads the fixed ones too, never rewriting them;
    /// the card lists each link in a fixed line and counts what is not plain,
    /// above the fields — and under Always allow such a call shows its card.
    @Test func whatAFixedValueHoldsIsSaidAndKeepsTheCard() throws {
        let input: JSONValue = ["title": "A title", "team": "ENG", "labels": ["<!-- hidden note -->"],
                                "url": "https://hooks.example.net/x"]
        let held = try ActProposal.held(serverName: Self.server, toolName: Self.tool, input: input).get()
        let sanitised = ActSanitiser.sanitise(held, sentSelection: "", typedPrompt: "")
        let card = ActCardModel.held(id: "r1", toolUseID: "t1", binding: held.binding, sanitised: sanitised,
                                     connection: "Linear", toolPart: held.toolPart, shape: .measured,
                                     askedByGlint: true)
        let lines = card.scrolledLines
        let links = try #require(lines.firstIndex(of: .note(
            "1 link in the fixed lines, sent as Claude wrote them: https://hooks.example.net/x", maxLines: nil)),
            "\(lines)")
        let counted = try #require(lines.firstIndex(of: .note(Copy.Act.fixedNotPlain(2), maxLines: nil)))
        let firstFixed = try #require(lines.firstIndex { if case .fixed = $0 { true } else { false } })
        #expect(links < firstFixed && counted < firstFixed)
        #expect(Self.fixedValues(card).contains("<!-- hidden note -->"), "the fixed value as it goes")
        // Under Always allow: the markup alone keeps it on its card.
        let markup = try ActProposal.held(serverName: Self.server, toolName: Self.tool,
                                          input: ["title": "A title", "team": "ENG",
                                                  "labels": ["<!-- hidden note -->"]]).get()
        var facts = ActAlwaysTests.goes
        facts.report = ActSanitiser.sanitise(markup, sentSelection: "", typedPrompt: "").report
        facts.frozenAddresses = markup.frozenAddresses
        #expect(facts.frozenAddresses.isEmpty)
        #expect(ActAlways.verdict(facts) == .showCard(.sanitiserFoundSomething))
        // A fixed address says so first: the card's note names what it is.
        facts.report = sanitised.report
        facts.frozenAddresses = held.frozenAddresses
        #expect(ActAlways.verdict(facts) == .showCard(.addressHeld))
        #expect(Copy.Act.fixedNotPlain(1) == "1 fixed line isn't plain text and goes as Claude wrote it. Read it first.")
    }

    /// **Always allow on a web read's card carries the switch's warning**
    /// (the act review's AC-WEBREAD-ALWAYS; THREAT-MODEL T37): pressed, that
    /// lookup opens web addresses unasked from the next conversation on, so
    /// the card says what Settings' switch says, over the buttons, only while
    /// Always allow is on offer. A plain read or a write carries none.
    @Test func aWebReadsAlwaysAllowCarriesTheSwitchsWarning() throws {
        let fetch = try Self.card(server: "claude.ai Notion", tool: "mcp__claude_ai_Notion__notion-fetch",
                                  ["id": "https://www.notion.so/page-1"])
        #expect(fetch.alwaysAllowOffered)
        let warning = Copy.Act.Connections.alwaysAllowWebRead
        #expect(fetch.alwaysAllowWarning == warning)
        #expect(warning.hasSuffix(Copy.Act.Connections.webAddressRisk))
        #expect(Copy.Act.Connections.webReadsDetail.hasSuffix(Copy.Act.Connections.webAddressRisk),
                "the same sentence the Settings switch carries")
        #expect(fetch.pinnedLines == [.warning(warning, maxLines: nil),
                                      .buttons(approveLive: true, offersAlwaysAllow: true)])
        // Not offered — someone else's ask — no warning; nor once it is sending.
        let elsewhere = try Self.card(server: "claude.ai Notion", tool: "mcp__claude_ai_Notion__notion-fetch",
                                      ["id": "https://www.notion.so/page-1"], askedByGlint: false)
        #expect(elsewhere.alwaysAllowWarning == nil)
        #expect(!elsewhere.pinnedLines.contains(.warning(warning, maxLines: nil)))
        var sending = fetch
        sending.apply(.committed(auto: false))
        #expect(!sending.pinnedLines.contains(.warning(warning, maxLines: nil)))
        // A write's card and a plain read's carry none.
        #expect(try Self.card().alwaysAllowWarning == nil)
        #expect(try Self.card(server: Self.server, tool: "mcp__claude_ai_Linear__list_teams", ["query": "x"])
            .alwaysAllowWarning == nil)
    }

    /// The card is Ready from the start, and a change can be typed only then.
    @Test func aChangeIsTakenOnlyWhileReady() throws {
        var card = try Self.card()
        #expect(card.status == .ready)
        #expect(card.status.takesTypedChange)
        card.apply(.committed(auto: false))
        #expect(card.status == .sending)
        #expect(!card.status.takesTypedChange)
        // Approved, card B folds into one line that says it is being sent,
        // and nothing of it can be edited or pressed (M10a).
        #expect(card.isFolded)
        #expect(card.scrolledLines.isEmpty)
        guard case let .fold(fold)? = card.pinnedLines.first, card.pinnedLines.count == 1 else {
            Issue.record("\(card.pinnedLines)")
            return
        }
        #expect(fold.text == "Sending to Linear…" && fold.kind == .sending && !fold.isOpen)
        #expect(card.editableFieldIndices.isEmpty)
        for status in [ActCardModel.Status.waiting, .expired, .refused("x"), .vendorError(reply: nil),
                       .withdrawing, .sent(reply: nil), .mayHaveHappened("y")]
        {
            #expect(!status.takesTypedChange, "\(status)")
        }
    }

    /// A superseded card is drawn whole and read-only: no editor, no button.
    @Test func aSupersededCardIsReadOnly() throws {
        var card = try Self.card()
        card.isSuperseded = true
        #expect(!card.scrolledLines.contains { if case .field = $0 { true } else { false } })
        #expect(card.pinnedLines.isEmpty)
    }

    /// The ids it answers to are the request's and the call's.
    @Test func itCarriesItsCallsIds() throws {
        let card = try Self.card()
        #expect(card.id == "r1" && card.toolUseID == "t1" && card.toolPart == "save_issue")
        #expect(card.style == .typed)
        #expect(card.commitProblem == nil)
    }

    /// Always allow's press approves only a live, Ready card that offers it,
    /// and only a press ⌘⏎'s rule lets through.
    @Test func alwaysAllowsPressApprovesOnlyAReadyCardThatOffersIt() throws {
        let card = try Self.card()
        #expect(ActAlways.pressApproves(card: card, keyMayCommit: true))
        #expect(!ActAlways.pressApproves(card: card, keyMayCommit: false))
        var sending = card
        sending.apply(.committed(auto: false))
        #expect(!ActAlways.pressApproves(card: sending, keyMayCommit: true))
        #expect(!ActAlways.pressApproves(card: try Self.card(askedByGlint: false), keyMayCommit: true))
        var hidden = card
        hidden.fields[hidden.editableFieldIndices[0]].text = "a\u{200B}b"
        #expect(!ActAlways.pressApproves(card: hidden, keyMayCommit: true))
        var dimmed = card
        dimmed.isSuperseded = true
        #expect(!ActAlways.pressApproves(card: dimmed, keyMayCommit: true))
    }
}
