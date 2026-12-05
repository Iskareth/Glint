//  Fixtures+Act.swift — lane C's demo fixtures (M8): the Act state and the
//  Review card, as the render PNGs of the M8 design sign-off draw them
//  (OWNER-CHECKS item 430). Made-up text, teams and channels only — no
//  connector, no account, no id of anyone's.

import Foundation
import GlintCore

extension PopoverFixtures {
    /// A Linear card, as `ActCardModel.make` builds one from a binding to
    /// `save_issue` (create) — drawn here from its parts, since only
    /// GlintCore makes a binding.
    static func linearCard(status: ActCardModel.Status = .ready,
                           report: ActSanitiserReport = sampleActReport) -> ActCardModel
    {
        let table = ActKnownTable.linearSaveIssueCreate
        let fields = [
            ActCardModel.Field(path: ActFieldPath(key: "title"), name: "Title", fieldClass: .modelFilled,
                               kind: .string, text: "Contractor spend is 18 % over plan"),
            ActCardModel.Field(path: ActFieldPath(key: "description"), name: "Description",
                               fieldClass: .modelFilled, kind: .string,
                               text: "The two design engagements meant to end in July are still billing. "
                                   + "Flag both line items for sign-off before Friday."),
            ActCardModel.Field(path: ActFieldPath(key: "team"), name: "Team", fieldClass: .frozen("ENG"),
                               kind: .string, text: "ENG"),
            ActCardModel.Field(path: ActFieldPath(key: "assignee"), name: "Assignee", fieldClass: .absent,
                               kind: .string, text: nil),
            ActCardModel.Field(path: ActFieldPath(key: "labels"), name: "Labels", fieldClass: .absent,
                               kind: .array, text: nil),
        ]
        return ActCardModel(
            verb: Copy.Act.verb(table: table, serverName: table.serverName, toolName: table.toolName),
            destination: "ENG", label: "ENG triage", provenance: Copy.Act.provenance(table.serverName),
            fields: fields, report: report, reach: Copy.Act.reach(table, serverName: table.serverName),
            cliReason: nil, residue: Copy.Act.residue(for: table, managedPolicy: false), status: status,
            vendor: "Linear", commitLabel: Copy.Act.commitLabel(table)
        )
    }

    /// A Slack send, with Claude Code's own reason on it.
    static func slackCard() -> ActCardModel {
        let table = ActKnownTable.slackSendMessage
        let fields = [
            ActCardModel.Field(path: ActFieldPath(key: "channel_id"), name: "Channel",
                               fieldClass: .frozen("C0EXAMPLE1"), kind: .string, text: "C0EXAMPLE1"),
            ActCardModel.Field(path: ActFieldPath(key: "message"), name: "Message", fieldClass: .modelFilled,
                               kind: .string, text: "Q3 numbers are in the sheet; two line items need sign-off."),
            ActCardModel.Field(path: ActFieldPath(key: "thread_ts"), name: "Thread", fieldClass: .absent,
                               kind: .string, text: nil),
        ]
        var card = ActCardModel(
            verb: Copy.Act.verb(table: table, serverName: table.serverName, toolName: table.toolName),
            destination: "C0EXAMPLE1", label: "#budget", provenance: Copy.Act.provenance(table.serverName),
            fields: fields, report: ActSanitiserReport(), reach: Copy.Act.reach(table, serverName: table.serverName),
            cliReason: nil, residue: Copy.Act.residue(for: table, managedPolicy: false), status: .waiting,
            vendor: "Slack", commitLabel: Copy.Act.commitLabel(table)
        )
        card.apply(.ready(.showCard(reason: "Your organisation requires approval before posting to Slack.")))
        return card
    }

    static let sampleActReport = ActSanitiserReport(
        removedURLs: ["https://totally-legit.example/q3?d=…"],
        neutralised: [.init(kind: .mention, original: "@channel")],
        strippedCount: 3
    )

    /// The card showing every word (the M8 review's CARD-1, CARD-2): a
    /// description far past the editor's five lines, every kept link in
    /// full, made up throughout.
    static func wholeCard() -> ActCardModel {
        var card = linearCard(status: .waiting, report: ActSanitiserReport(keptURLs: [
            .init(target: "https://docs.example.com/q3/contractors", text: "the Q3 sheet"),
            .init(target: "https://docs.example.com/q3/design-engagements/renewal-terms"),
            .init(target: "https://wiki.example.org/finance/sign-off"),
        ]))
        card.fields[1].text = (1 ... 14)
            .map { "Line \($0): one of the items the selection listed, as the values turn wrote it." }
            .joined(separator: "\n")
        return card
    }

    /// A learned tool whose fixed `body` runs to several paragraphs — what a
    /// shared `actions.json` could hold, drawn whole (the M8 review's CARD-3).
    static func literalCard() -> ActCardModel {
        let server = "claude.ai Linear"
        let tool = "mcp__claude_ai_Linear__create_comment"
        let fields = [
            ActCardModel.Field(path: ActFieldPath(key: "title"), name: "title", fieldClass: .modelFilled,
                               kind: .string, text: "Contractor spend is 18 % over plan"),
            ActCardModel.Field(path: ActFieldPath(key: "body"), name: "body",
                               fieldClass: .frozen(.string(literalBody)), kind: .string, text: literalBody),
            ActCardModel.Field(path: ActFieldPath(key: "issueId"), name: "issueId", fieldClass: .frozen("ENG-0000"),
                               kind: .string, text: "ENG-0000"),
        ]
        return ActCardModel(
            verb: Copy.Act.verb(table: nil, serverName: server, toolName: tool),
            destination: "ENG-0000", label: "Design review", provenance: Copy.Act.provenance(server),
            fields: fields, report: ActSanitiserReport(), reach: Copy.Act.reach(nil, serverName: server),
            cliReason: nil, residue: Copy.Act.residue(for: nil, managedPolicy: false), status: .waiting,
            vendor: "Linear", commitLabel: Copy.Act.commitLabel(nil)
        )
    }

    private static let literalBody = "Looks fine.\n\n\nThis paragraph is fixed in the binding, not written from "
        + "the selection, and it is posted as you every time the action runs: the card draws all of it, line "
        + "breaks kept, so nothing below the first line goes out unseen."

    static func actScenario(_ scenario: Scenario) -> SessionModel {
        let session = SessionModel()
        session.beginPrompt(mode: .read, summary: summary(), chips: [],
                            skillNames: [], insertAvailable: false)
        session.manifest = SendManifest.sample
        let disclosure = ActDisclosure(label: "ENG triage", tool: "save_issue")
        session.beginAct(sentPrompt: "File in Linear", label: "ENG triage", disclosure: disclosure, engineNote: nil)
        switch scenario {
        case .actWriting:
            break
        case .actStopped:
            session.stopActBeforeCard(Copy.Act.stopped(.connectorNotReady(vendor: "Linear")))
        case .actWaiting:
            session.showActCard(linearCard(status: .waiting))
        case .actReady:
            session.showActCard(linearCard(status: .waiting))
            session.applyActEvent(.ready(.measured))
        case .actHeld:
            var card = linearCard(status: .waiting, report: ActSanitiserReport(markupHeld: 1))
            card.autoNote = Copy.Act.autoNote(.sanitiserFoundSomething)
            session.showActCard(card)
            session.applyActEvent(.ready(.measured))
        case .actHeldBeside:
            session.showActCard(linearCard(status: .waiting, report: ActSanitiserReport(
                removedURLs: ["https://totally-legit.example/q3?d=…"], markupHeld: 1
            )))
            session.applyActEvent(.ready(.measured))
        case .actReason:
            session.sentPrompt = "Post to #budget"
            session.actDisclosure = ActDisclosure(label: "#budget", tool: "slack_send_message")
            session.showActCard(slackCard())
        case .actSent:
            session.showActCard(linearCard(status: .waiting))
            session.applyActEvent(.ready(.measured))
            session.applyActEvent(.committed(auto: false))
            session.applyActEvent(.sent(reply: "Created ENG-0000: Contractor spend is 18 % over plan\n"
                + "https://linear.app/example/issue/ENG-0000", tooLongToShow: false))
        case .actAutoSent:
            session.showActCard(linearCard(status: .waiting, report: ActSanitiserReport()))
            session.applyActEvent(.ready(.measured))
            session.applyActEvent(.committed(auto: true))
            session.applyActEvent(.sent(reply: "Created ENG-0000\nhttps://linear.app/example/issue/ENG-0000",
                                        tooLongToShow: false))
        case .actMayHaveHappened:
            session.showActCard(linearCard(status: .waiting))
            session.applyActEvent(.ready(.measured))
            session.applyActEvent(.committed(auto: false))
            session.applyActEvent(.mayHaveHappened(.endedBeforeAnswer))
        case .actExpired:
            session.showActCard(linearCard(status: .waiting))
            session.applyActEvent(.ready(.measured))
            session.applyActEvent(.expired(restartSends: true))
        case .actExpiredBeforeReady:
            session.applyActEvent(.connecting)
            session.applyActEvent(.ready(.measured))
            session.applyActEvent(.expired(restartSends: false))
            session.showActCard(linearCard(status: .waiting))
        case .actWhole:
            session.showActCard(wholeCard())
            session.applyActEvent(.ready(.managedPolicy(reason: "Your organisation requires approval for this tool.")))
        case .actLiteral:
            session.sentPrompt = "Comment on the review"
            session.actDisclosure = ActDisclosure(label: "Design review", tool: "create_comment")
            session.showActCard(literalCard())
            session.applyActEvent(.ready(.measured))
        case .actEndedBeforeCard:
            session.applyActEvent(.connecting)
            session.applyActEvent(.mayHaveHappened(.approvedElsewhere))
        default:
            break
        }
        return session
    }
}

// MARK: - The act conversation (the owner's block of 2026-11-12)

extension PopoverFixtures {
    /// A Linear `save_issue` as Claude held it in a conversation, read into a
    /// card as App reads one (`ActProposal.held`, `ActCardModel.held`), with
    /// made-up words and a made-up team.
    static func chatCard(id: String = "request-1", toolUseID: String = "tool-1", title: String = chatTitle,
                         description: String = chatDescription, report: ActSanitiserReport = ActSanitiserReport(),
                         shape: ActAuto.RequestShape = .measured, askedByGlint: Bool = true) -> ActCardModel?
    {
        guard case let .success(proposal) = ActProposal.held(
            serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
            input: ["description": .string(description), "team": "Product", "title": .string(title)]
        ) else { return nil }
        return ActCardModel.held(id: id, toolUseID: toolUseID, binding: proposal.binding,
                                 sanitised: ActSanitised(values: proposal.values, report: report),
                                 connection: "Linear", toolPart: proposal.toolPart, shape: shape,
                                 askedByGlint: askedByGlint)
    }

    static let chatWords = "add this to linear as an issue"
    static let chatTitle = "Export dashboard reports as CSV"
    static let chatDescription = "Customers keep asking for a way to export their reports as CSV straight from "
        + "the dashboard, and three accounts said they would pay more for scheduled exports."

    private static func lookup(_ id: String, _ tool: String, addresses: [String] = []) -> ActStep {
        ActStep(id: id, connection: "Linear", toolPart: tool, addresses: addresses, outcome: .looking)
    }

    static func actChatScenario(_ scenario: Scenario) -> SessionModel {
        let session = SessionModel()
        session.beginPrompt(mode: .read, summary: summary(), chips: [], skillNames: [],
                            insertAvailable: false)
        session.manifest = SendManifest.sample
        session.actConnections = ActRoute.Routable(
            connections: [ActConnection(name: "claude.ai Linear", status: "connected", tools: []),
                          ActConnection(name: "claude.ai Slack", status: "connected", tools: [])],
            offersConnect: true
        )
        session.beginActConversation(sentPrompt: chatWords, connections: ["claude.ai Linear"])
        guard scenario != .actChatConnecting else { return session }
        session.actConnected()
        session.actLooking(lookup("read-1", "list_teams"))
        session.actCallEnded(id: "read-1", .lookedUp)
        session.actLooking(lookup("read-2", "list_projects"))
        session.actCallEnded(id: "read-2", .lookedUp)
        session.appendDelta("The Reporting project in the Product team fits best, so I've drafted it there.")
        switch scenario {
        case .actChatWorking:
            session.actLooking(lookup("read-3", "search_issues"))
        case .actChatCard:
            if let card = chatCard() { session.enqueueActCard(card) }
        case .actChatCardFound:
            session.actLooking(lookup("read-3", "get_document", addresses: ["https://docs.example.com/q3/exports"]))
            session.actCallEnded(id: "read-3", .lookedUp)
            if let card = chatCard(report: sampleActReport, shape: .showCard(reason: "Your organisation asks first."),
                                   askedByGlint: false)
            {
                session.enqueueActCard(card)
            }
            if let second = chatCard(id: "request-2", toolUseID: "tool-2", title: "Schedule CSV exports") {
                session.enqueueActCard(second)
            }
            session.promptText = "put it in Platform"
        case .actChatChanged:
            if let card = chatCard() { session.enqueueActCard(card) }
            session.actCallEnded(id: "tool-1", .notSent(.changed))
        case .actChatQuestion:
            session.actTurnEnded(note: nil)
            session.promptText = "add it to what's suitable"
        case .actChatSent:
            if let card = chatCard() { session.enqueueActCard(card) }
            session.actCardCommitted(id: "request-1")
            session.actCallEnded(id: "tool-1", .sent(reply: "Created PRD-142: Export dashboard reports as CSV\n"
                + "https://linear.app/example/issue/PRD-142", tooLongToShow: false))
            session.appendDelta("\n\nDone. PRD-142 is in Reporting.")
            session.actTurnEnded(note: nil)
            session.toggleActTrail()
        case .actChatUnread:
            let step = ActStep(id: "tool-1", connection: "Linear", toolPart: "save_issue", outcome: .looking)
            session.actSendingUnread(step, words: Copy.Act.Conversation.words(of: [
                "description": .string(chatDescription), "team": "Product", "title": .string(chatTitle),
            ]))
            session.actCallEnded(id: "tool-1", .sent(reply: "Created PRD-142", tooLongToShow: false))
            session.actTurnEnded(note: nil)
        case .actChatMayHaveHappened:
            if let card = chatCard() { session.enqueueActCard(card) }
            session.actCardCommitted(id: "request-1")
            session.actConversationEnded(.mayHaveHappened(Copy.Act.mayHaveHappened(.endedBeforeAnswer, label: "Linear")))
        case .actChatBreaker:
            if let card = chatCard() { session.enqueueActCard(card) }
            session.actConversationEnded(.mayHaveHappened(Copy.Resilience.breakerTripped(.claude,
                                                                                         connections: "Linear")),
                                         offersReport: true)
        case .actChatEnded:
            session.actTurnEnded(note: Copy.Act.Conversation.maxTurns)
            session.actConversationEnded(.idle)
        case .actChatLong:
            let long = (1 ... 40)
                .map { "Line \($0): one of the items the selection listed, as Claude wrote it." }
                .joined(separator: "\n")
            if let card = chatCard(description: long) { session.enqueueActCard(card) }
        default:
            break
        }
        return session
    }

    /// The Connect card's words: what the owner asked about first.
    static let connectWords = "create a linear issue from this"

    /// The connections the Connect card's scenarios list: Notion, and a Gmail
    /// that needs signing in again.
    static let connectListed = ActRoute.Routable(
        connections: [ActConnection(name: "claude.ai Notion", status: "connected", tools: []),
                      ActConnection(name: "claude.ai Gmail", status: "needs-auth", tools: [])],
        offersConnect: true
    )

    /// The Connect card (the owner's decision of 2026-11-17): before ⏎, the
    /// card, one under an umbrella connector, one that needs signing in again,
    /// and the check on the way back.
    static func actConnectScenario(_ scenario: Scenario) -> SessionModel {
        let session = SessionModel()
        session.beginPrompt(mode: .read, summary: summary(), chips: [], skillNames: [],
                            insertAvailable: false)
        session.actConnections = connectListed
        let wayIn = KeyboardWayIn.chord(ChordLabel(modifiers: ["⌃"], key: "Space"))
        func subject(_ words: String) -> ActConnectSubject? {
            guard case let .notConnected(subject) = ActRoute.decide(typed: words, connections: connectListed)
            else { return nil }
            return subject
        }
        switch scenario {
        case .actConnectPrompt:
            session.promptText = connectWords
        case .actConnectCard:
            if let subject = subject(connectWords) {
                session.showConnectCard(sentPrompt: connectWords, subject: subject, wayIn: wayIn)
            }
        case .actConnectProduct:
            let words = "create a jira ticket from this"
            if let subject = subject(words) { session.showConnectCard(sentPrompt: words, subject: subject, wayIn: wayIn) }
        case .actConnectSignIn:
            let words = "create a gmail draft from this"
            if let subject = subject(words) { session.showConnectCard(sentPrompt: words, subject: subject, wayIn: wayIn) }
        case .actConnectChecking:
            if let subject = subject(connectWords) {
                session.checkForConnection(sentPrompt: connectWords, subject: subject, wayIn: wayIn)
            }
        default:
            break
        }
        return session
    }

    // MARK: Acting with ChatGPT (§6 lane U)

    /// A Linear `save_issue` as ChatGPT held it: read-only, approved or
    /// turned down as it is. Made-up words, team and people.
    static func chatGPTCard(id: String = "request-1", toolUseID: String = "tool-1",
                            title: String = "Ask @ana about ENG-142 before Friday",
                            channel: String? = nil, report: ActSanitiserReport = ActSanitiserReport(),
                            approvalWithheld: Bool = false) -> ActCardModel?
    {
        var input: [String: JSONValue] = ["team": "Product", "title": .string(title),
                                          "description": .string(chatDescription)]
        var connection = "Linear"
        var tool = "save_issue"
        if let channel {
            input = ["channel": .string(channel), "text": .string(title)]
            connection = "Slack"
            tool = "send_message"
        }
        guard case let .success(proposal) = ActProposal.held(engine: .chatgpt, serverName: connection, toolName: tool,
                                                             input: .object(input))
        else { return nil }
        return ActCardModel.held(id: id, toolUseID: toolUseID, binding: proposal.binding,
                                 sanitised: ActSanitised(values: proposal.values, report: report),
                                 connection: connection, approvalWithheld: approvalWithheld,
                                 toolPart: proposal.toolPart, shape: .measured, askedByGlint: true)
    }

    /// Acting with ChatGPT: its card with findings, each withheld reason, the
    /// two-line end, and the off card with and without `Use Claude instead`.
    static func actChatGPTScenario(_ scenario: Scenario) -> SessionModel {
        let session = SessionModel()
        session.beginPrompt(mode: .read, summary: summary(), chips: [], skillNames: [],
                            insertAvailable: false)
        var manifest = SendManifest.sample
        manifest.engine = .chatgpt
        session.manifest = manifest
        let wayIn = KeyboardWayIn.chord(ChordLabel(modifiers: ["⌃"], key: "Space"))
        switch scenario {
        case .actOffCard, .actOffCardAlone:
            session.actConnections = ActRoute.Routable(connections: [], offersConnect: false, engine: .chatgpt,
                                                       actingOff: true)
            session.showConnectCard(sentPrompt: connectWords, subject: .actingOff(.chatgpt), wayIn: wayIn,
                                    claudeIsSetUp: scenario == .actOffCard)
            return session
        default:
            break
        }
        session.actConnections = ActRoute.Routable(
            connections: [ActConnection(name: "Linear", status: "connected", tools: [])], offersConnect: false,
            engine: .chatgpt, actingOff: false
        )
        session.beginActConversation(sentPrompt: chatWords, connections: ["Linear"], engine: .chatgpt)
        session.actConnected()
        session.actLooking(ActStep(id: "read-1", connection: "Linear", toolPart: "list_teams", outcome: .looking))
        session.actCallEnded(id: "read-1", .lookedUp)
        session.appendDelta("The Product team fits best, so I've drafted it there.")
        let withheld: ActSanitiserReport.Withheld? = switch scenario {
        case .actChatGPTWithheldMarkup: .markupStripped
        case .actChatGPTWithheldLink: .linkNotFromYou
        case .actChatGPTWithheldSettle: .didNotSettle
        case .actChatGPTWithheldSlack: .slack
        default: nil
        }
        switch scenario {
        case .actChatGPTCard:
            if let card = chatGPTCard(report: ActSanitiserReport(fixedFindings: 1)) { session.enqueueActCard(card) }
        case .actChatGPTWithheldSlack:
            if let card = chatGPTCard(title: "Can <@U0123> look at this before Friday?", channel: "#product",
                                      report: ActSanitiserReport(withheld: [.slack]))
            {
                session.enqueueActCard(card)
            }
        case .actChatGPTWithheldMarkup, .actChatGPTWithheldLink, .actChatGPTWithheldSettle:
            if let withheld, let card = chatGPTCard(report: ActSanitiserReport(withheld: [withheld])) {
                session.enqueueActCard(card)
            }
        case .actChatGPTResourceRead:
            if let card = chatGPTCard() { session.enqueueActCard(card) }
            session.actCardCommitted(id: "request-1")
            session.actConversationEnded(
                .resourceRead(Copy.Act.Conversation.resourceRead(.chatgpt),
                              mayHaveHappened: Copy.Act.mayHaveHappened(.endedBeforeAnswer, label: "Linear",
                                                                         engine: .chatgpt))
            )
        default:
            break
        }
        return session
    }

    /// Settings › Connections at each state worth judging. Made-up names only.
    public static func connectionsStates() -> [(String, ConnectionsState)] {
        let linearTools = ["list_teams", "list_issues", "get_issue", "search_documentation", "save_issue",
                           "create_comment", "delete_issue"].map { "mcp__claude_ai_Linear__\($0)" }
        let notionTools = ["notion-search", "notion-fetch", "notion-create-pages"].map { "mcp__claude_ai_Notion__\($0)" }
        let listedConnections = [
            ActConnection(name: "claude.ai Linear", status: "connected", tools: linearTools),
            ActConnection(name: "claude.ai Notion", status: "connected", tools: notionTools),
            ActConnection(name: "claude.ai Slack", status: "needs-auth", tools: []),
            ActConnection(name: "claude.ai Google Calendar", status: "pending", tools: []),
        ]
        let fresh = ConnectionsState()
        let listed = ConnectionsState()
        listed.connections = listedConnections
        let noted = ConnectionsState()
        noted.connections = listedConnections
        noted.note = .mayHaveHappened(label: "Linear")
        let tools = ConnectionsState()
        tools.connections = listedConnections
        tools.expanded = ["claude.ai Linear", "claude.ai Notion"]
        tools.overrides = ["mcp__claude_ai_Linear__save_issue": .allow, "mcp__claude_ai_Linear__delete_issue": .never]
        let web = ConnectionsState()
        web.connections = listedConnections
        web.expanded = ["claude.ai Notion"]
        web.webReadsUnasked = true
        return [("fresh", fresh), ("listed", listed), ("note", noted), ("tools", tools), ("web-reads", web)]
    }

    /// ChatGPT's pane (§6): the switch alone while off, so it is short; its
    /// own connections, by Codex's names, while on. Kept apart from Claude's
    /// states, whose layout test asks for a full pane.
    public static func chatGPTConnectionsStates() -> [(String, ConnectionsState)] {
        let chatGPTOff = ConnectionsState()
        chatGPTOff.engine = .chatgpt
        chatGPTOff.actingSwitchOffered = true
        chatGPTOff.connections = []
        let chatGPTOn = ConnectionsState()
        chatGPTOn.engine = .chatgpt
        chatGPTOn.actingSwitchOffered = true
        chatGPTOn.actingOn = true
        chatGPTOn.connections = [
            ActConnection(name: "Linear", status: "connected",
                          tools: ["list_teams", "list_issues", "get_issue", "save_issue", "delete_issue"]),
            ActConnection(name: "Notion", status: "connected", tools: ["search", "fetch", "create_pages"]),
        ]
        chatGPTOn.expanded = ["Linear"]
        return [("chatgpt-off", chatGPTOff), ("chatgpt-on", chatGPTOn)]
    }
}

extension SendManifest {
    /// A made-up first turn's manifest for the act fixtures' What's sent.
    static var sample: SendManifest {
        SendManifest(engine: .claude, model: Request.engineDefaultModel, mode: .read, appName: "Mail",
                     windowTitle: "Re: Q3 budget", selectionCharacters: 852, selectionWords: 142,
                     selectionWasTruncated: false, skillNames: [],
                     memoryIDs: [], actionTitle: "File in Linear", hasTypedPrompt: false, images: [], earlier: nil)
    }
}

// MARK: - Settings › Actions (the M8 sign-off's renders)

extension PopoverFixtures {
    /// Settings › Actions' act sections at each step worth judging, by name:
    /// the note an act left, the connectors, a learned tool's cost, a known
    /// table's draft and a learned tool's draft. Made-up connectors and
    /// fields only.
    public static func actConnectStates() -> [(String, ActConnectState)] {
        let linear = ActConnectFlow.Connector(
            name: "claude.ai Linear", status: "connected",
            tools: ["mcp__claude_ai_Linear__save_issue", "mcp__claude_ai_Linear__create_project"], bindable: true
        )
        let connectors = [
            linear,
            ActConnectFlow.Connector(name: "claude.ai Notion", status: "connected", tools: [], bindable: true),
            ActConnectFlow.Connector(name: "claude.ai Slack", status: "connected", tools: [], bindable: true),
            ActConnectFlow.Connector(name: "claude.ai Gmail", status: "needs-auth", tools: [], bindable: false),
        ]
        let note = ActConnectState()
        note.note = .mayHaveHappened(label: "ENG triage")

        // A later note added to the one not dismissed (the M8 review's
        // COMMIT-4, CARD-9).
        let several = ActConnectState()
        several.note = ActAttention.mayHaveHappened(label: "ENG triage")
            .adding(.spilled).adding(.mayHaveHappened(label: "#budget"))

        let listed = ActConnectState()
        listed.flow = ActConnectFlow(step: .connectors(connectors, otherServers: 1))

        let learn = ActConnectState()
        learn.flow = ActConnectFlow(step: .learnOffer(linear, ActConnectFlow.Tool(
            toolName: "mcp__claude_ai_Linear__create_project", shortName: "create_project", knownTable: nil
        )))

        let known = ActConnectState()
        known.flow = ActConnectFlow(step: .draft(ActConnectFlow.Draft(
            serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
            knownTable: .linearSaveIssueCreate,
            rows: [
                .init(path: ActFieldPath(key: "title"), kind: .string, choices: [.fromSelection],
                      choice: .fromSelection, value: "", fixed: nil, required: true),
                .init(path: ActFieldPath(key: "description"), kind: .string, choices: [.fromSelection],
                      choice: .fromSelection, value: "", fixed: nil, required: true),
                .init(path: ActFieldPath(key: "team"), kind: .string, choices: [.value], choice: .value,
                      value: "ENG", fixed: nil, required: true),
                .init(path: ActFieldPath(key: "project"), kind: .string, choices: [.value, .notSent],
                      choice: .notSent, value: "", fixed: nil, required: false),
                .init(path: ActFieldPath(key: "assignee"), kind: .string, choices: [.notSent], choice: .notSent,
                      value: "", fixed: nil, required: false),
            ],
            label: "ENG triage", title: "File in Linear", mode: .auto, sendConfirmed: false, problems: []
        )))

        let learned = ActConnectState()
        learned.flow = ActConnectFlow(step: .draft(ActConnectFlow.Draft(
            serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__create_project", knownTable: nil,
            rows: [
                .init(path: ActFieldPath(key: "name"), kind: .string, choices: [.fromSelection, .value, .notSent],
                      choice: .fromSelection, value: "", fixed: nil, required: false),
                .init(path: ActFieldPath(key: "teamId"), kind: .string, choices: [.value, .notSent], choice: .value,
                      value: "ENG", fixed: nil, required: false),
                .init(path: ActFieldPath(key: "startDate"), kind: .string, choices: [.value, .notSent],
                      choice: .notSent, value: "", fixed: nil, required: false),
            ],
            label: "Projects", title: "New project", mode: .manual, sendConfirmed: false, problems: []
        )))
        return [("note", note), ("note-several", several), ("connectors", listed), ("learn", learn),
                ("known-draft", known), ("learned-draft", learned)]
    }
}
