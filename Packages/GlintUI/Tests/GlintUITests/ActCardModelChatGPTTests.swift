//  ActCardModelChatGPTTests.swift — a ChatGPT step's card (acting with ChatGPT,
//  §6 lane U; M4's card half): approved or turned down as it is, never edited;
//  withheld from either source with **no approve path at all**; Always allow
//  never on a finding or a workspace plan; and the keys and buttons that follow.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@MainActor
@Suite("Acting with ChatGPT: the card")
struct ActCardModelChatGPTTests {
    static func card(report: ActSanitiserReport = ActSanitiserReport(), shape: ActAuto.RequestShape = .measured,
                     askedByGlint: Bool = true, approvalWithheld: Bool = false,
                     input: JSONValue = ["team": "ENG", "title": "Export reports as CSV"]) throws -> ActCardModel
    {
        let held = try ActProposal.held(engine: .chatgpt, serverName: "Linear", toolName: "save_issue",
                                        input: input).get()
        return ActCardModel.held(id: "c1", toolUseID: "c1", binding: held.binding,
                                 sanitised: ActSanitised(values: held.values, report: report), connection: "Linear",
                                 approvalWithheld: approvalWithheld, toolPart: held.toolPart, shape: shape,
                                 askedByGlint: askedByGlint)
    }

    static func withheld(_ reason: ActSanitiserReport.Withheld) -> ActSanitiserReport {
        ActSanitiserReport(withheld: [reason])
    }

    static func has(_ lines: [ActCardLine], _ test: (ActCardLine) -> Bool) -> Bool { lines.contains(where: test) }
    static func isButtons(_ line: ActCardLine) -> Bool { if case .buttons = line { true } else { false } }
    static func isWithheld(_ line: ActCardLine) -> Bool { if case .withheld = line { true } else { false } }
    static func isField(_ line: ActCardLine) -> Bool { if case .field = line { true } else { false } }

    /// No editing: every value is read-only, so there is no editor to reach.
    @Test func nothingIsEdited() throws {
        let card = try Self.card()
        #expect(card.engine == .chatgpt)
        #expect(card.editableFieldIndices.isEmpty)
        #expect(!Self.has(card.lines, Self.isField))
        #expect(card.withheld == nil && card.commitProblem == nil)
        #expect(Self.has(card.pinnedLines, Self.isButtons))
    }

    /// Withheld from the sanitiser's report, each reason, or from the act
    /// session alone: the reason's line in place of Approve, the commit
    /// problem first, no Always allow (M4: the card ignores `approvalWithheld`).
    @Test func withheldFromEitherSourceHasNoApprovePath() throws {
        var cards: [(ActCardModel, ActSanitiserReport.Withheld)] = []
        for reason in ActSanitiserReport.Withheld.allCases {
            cards.append((try Self.card(report: Self.withheld(reason)), reason))
        }
        cards.append((try Self.card(approvalWithheld: true), .didNotSettle))
        for (card, reason) in cards {
            #expect(card.withheld == reason)
            #expect(card.commitProblem == .withheld(reason))
            #expect(!card.alwaysAllowOffered)
            #expect(!Self.has(card.pinnedLines, Self.isButtons), "\(reason)")
            #expect(card.pinnedLines.contains(.withheld(Copy.Act.withheld(reason))))
            #expect(!card.statusSentence.contains("⌘⏎"))
            #expect(card.autoNote == nil)
        }
        #expect(Copy.Act.withheld(.linkNotFromYou)
            == "ChatGPT's step has a link that isn't in your text. Turn it down or type what you want instead.")
        #expect(Copy.Act.withheld(.slack)
            == "This Slack message has names or links to check, so it can't be approved. Turn it down or type what you want instead.")
    }

    /// The report's reason comes before the session's fallback.
    @Test func theReportsReasonIsSaid() throws {
        let card = try Self.card(report: ActSanitiserReport(withheld: [.slack, .markupStripped]), approvalWithheld: true)
        #expect(card.withheld == .markupStripped)
    }

    /// Any finding turns Always allow off on ChatGPT, with the note to read
    /// the marks; a clean measured step keeps it.
    @Test func alwaysAllowIsOffOnAnyFinding() throws {
        #expect(try Self.card().alwaysAllowOffered)
        let found = try Self.card(report: ActSanitiserReport(fixedFindings: 1),
                                  input: ["team": "ENG", "title": "Ask @ana about ENG-142"])
        #expect(!found.alwaysAllowOffered)
        #expect(found.withheld == nil)
        #expect(found.autoNote == Copy.Act.checkFindings)
        #expect(Self.has(found.pinnedLines, Self.isButtons))
        let checked = found.scrolledLines.compactMap { line -> String? in
            if case let .checked(_, value, _) = line { return value }
            return nil
        }
        #expect(checked.contains("Ask @ana about ENG-142"))
        #expect(ActMarks.words(in: "Ask @ana about ENG-142, ana@example.com", links: [])
            == ["@ana", "ENG-142", "ana@example.com"])
    }

    /// A workspace plan is never offered Always allow, and says why; the one
    /// shape every ChatGPT step has says nothing of a CLI.
    @Test func theWorkspaceShapeIsNeverOfferedAlwaysAllow() throws {
        let workspace = try Self.card(shape: .managedPolicy(reason: nil))
        #expect(!workspace.alwaysAllowOffered)
        #expect(workspace.autoNote == "Always allow is off on a ChatGPT workspace plan, so every step asks.")
        let asks = try Self.card(shape: .showCard(reason: ""))
        #expect(!asks.alwaysAllowOffered)
        #expect(asks.autoNote == nil && asks.cliReason == nil)
    }

    /// A Claude card is as it was: no engine said, never withheld.
    @Test func aClaudeCardIsAsItWas() throws {
        let held = try ActProposal.held(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                                        input: ["team": "ENG", "title": "A title"]).get()
        let card = ActCardModel.held(id: "q1", toolUseID: "q1", binding: held.binding,
                                     sanitised: ActSanitised(values: held.values, report: ActSanitiserReport()),
                                     connection: "Linear", toolPart: held.toolPart, shape: .measured,
                                     askedByGlint: true)
        #expect(card.engine == .claude && card.withheld == nil && card.alwaysAllowOffered)
        #expect(!card.editableFieldIndices.isEmpty)
    }

    /// The session's buttons and keys on a withheld head card: Cancel alone,
    /// ⌘⏎ inert, nothing approves (M4: buttons keep Approve; KeyMap ignores
    /// `actCardWithheld`).
    @Test func theButtonsAndKeysFollow() throws {
        let session = SessionModel()
        session.beginActConversation(sentPrompt: "add this to linear", connections: ["Linear"], engine: .chatgpt)
        session.enqueueActCard(try Self.card(report: Self.withheld(.linkNotFromYou)))
        #expect(session.actCardButtons == [.cancel])
        let context = session.keyContext
        #expect(context.actCardWithheld)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn, command: true), in: context) == .inert)
        #expect(session.footerText?.contains("⌘⏎") == false)
        // An approvable ChatGPT step is as Claude's.
        let open = SessionModel()
        open.beginActConversation(sentPrompt: "add this to linear", connections: ["Linear"], engine: .chatgpt)
        open.enqueueActCard(try Self.card())
        #expect(open.actCardButtons == [.cancel, .alwaysAllow, .approve])
        #expect(!open.keyContext.actCardWithheld)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn, command: true), in: open.keyContext) == .commitAct)
        // What's sent and the live line name ChatGPT.
        #expect(open.actConversation?.engine == .chatgpt)
        #expect(open.actDisclosure?.engine == .chatgpt)
    }
}
