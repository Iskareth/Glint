//  ActConnectFlowTests.swift — Settings › Actions' "Connect an action to a
//  tool" (M8 lane C; `ActConnectFlow`; the design's §0.3).
//
//  Which tools are offered and which fields may come from the selection are
//  lane B's rules (`ActFields`); these tests hold the flow to whatever they
//  answer, so they stand before and after lane B writes them.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

@Suite("Act mode: connecting an action to a tool")
struct ActConnectFlowTests {
    static let linear = ActConnectFlow.Connector(
        name: "claude.ai Linear", status: "connected",
        tools: ["mcp__claude_ai_Linear__save_comment", "mcp__claude_ai_Linear__save_issue",
                "mcp__claude_ai_Linear__delete_issue", "mcp__claude_ai_Linear__create_project"],
        bindable: true
    )

    @Test func aConnectorThatIsNotBindableOffersNothing() {
        var flow = ActConnectFlow()
        let gmail = ActConnectFlow.Connector(name: "claude.ai Gmail", status: "needs-auth", tools: [], bindable: false)
        flow.choose(gmail)
        #expect(flow.step == .failed(Copy.ActConnect.connectorNotBindable(gmail)))
        #expect(Copy.ActConnect.connectorNotBindable(gmail)
            == "Reconnect Gmail at claude.ai › Settings › Connectors, then look again.")
    }

    /// A tool is offered exactly when it has a table or `ActFields` says it
    /// may be bound; known tables come first; the rest are counted.
    @Test func onlyBindableToolsAreOffered() {
        var flow = ActConnectFlow()
        flow.choose(Self.linear)
        guard case let .tools(_, tools, notBindable) = flow.step else {
            Issue.record("no tools step: \(flow.step)")
            return
        }
        for name in Self.linear.tools {
            let known = ActKnownTable(serverName: Self.linear.name, toolName: name) != nil
            let offered = known || ActFields.toolMayBeBound(serverName: Self.linear.name, toolName: name)
            #expect(tools.contains { $0.toolName == name } == offered, "\(name)")
        }
        #expect(tools.count + notBindable == Self.linear.tools.count)
        #expect(tools.first?.knownTable == .linearSaveIssueCreate)
        #expect(tools.first?.shortName == "save_issue")
        // Never a delete, whatever the rules answer.
        #expect(!tools.contains { $0.toolName.hasSuffix("delete_issue") }
            || ActFields.toolMayBeBound(serverName: Self.linear.name, toolName: "mcp__claude_ai_Linear__delete_issue"))
    }

    /// A known table needs no learn; a learned tool says what learning costs
    /// before anything is spent.
    @Test func aLearnedToolSaysItsCostFirst() {
        var flow = ActConnectFlow()
        let known = ActConnectFlow.Tool(toolName: "mcp__claude_ai_Linear__save_issue", shortName: "save_issue",
                                        knownTable: .linearSaveIssueCreate)
        flow.choose(known, of: Self.linear)
        guard case let .draft(draft) = flow.step else {
            Issue.record("a known table did not go to its draft: \(flow.step)")
            return
        }
        #expect(draft.knownTable == .linearSaveIssueCreate)
        let learned = ActConnectFlow.Tool(toolName: "mcp__claude_ai_Linear__save_comment", shortName: "save_comment",
                                          knownTable: nil)
        flow.choose(learned, of: Self.linear)
        #expect(flow.step == .learnOffer(Self.linear, learned))
        flow.learned([ActToolField(name: "body", kind: .string)])
        #expect(flow.step == .learnOffer(Self.linear, learned), "fields arrive only while learning")
        flow.learning()
        #expect(flow.step == .learning(Self.linear, learned))
        flow.learnEnded(Copy.ActConnect.learnViolation(tool: "save_comment", vendor: "Linear"), violation: true)
        #expect(flow.step == .learnViolation(Copy.ActConnect.learnViolation(tool: "save_comment", vendor: "Linear")))
    }

    /// A learned field may come from the selection only where `ActFields`
    /// allows it, and starts there only then; every other starts not sent —
    /// an example never pre-fills a value (S8).
    @Test func aLearnedFieldComesFromTheSelectionOnlyWhereTheRulesAllow() {
        let fields = [ActToolField(name: "title", kind: .string), ActToolField(name: "list_id", kind: .string),
                      ActToolField(name: "priority", kind: .number)]
        let draft = ActConnectFlow.draft(serverName: "claude.ai ClickUp",
                                         toolName: "mcp__claude_ai_ClickUp__clickup_create_task", learned: fields)
        for row in draft.rows {
            let allowed = ActFields.mayBeModelFilled(row.path, kind: row.kind, knownTable: nil)
            #expect(row.choices.contains(.fromSelection) == allowed, "\(row.path)")
            #expect(row.choice == (allowed ? .fromSelection : .notSent), "\(row.path)")
            #expect(row.value.isEmpty)
            #expect(row.choices.contains(.value) && row.choices.contains(.notSent))
        }
        #expect(!draft.offersAuto, "a learned tool is manual only")
    }

    /// A known table's rules decide its rows: model-filled from the
    /// selection, a user literal (required or not), a fixed literal, absent.
    @Test func aKnownTablesRulesDecideItsRows() {
        let table = ActKnownTable.linearSaveIssueCreate
        let draft = ActConnectFlow.draft(table: table)
        #expect(draft.rows.count == table.rows.count)
        for (row, rule) in zip(draft.rows, table.rows.map(\.rule)) {
            switch rule {
            case .modelFilled: #expect(row.choices == [.fromSelection])
            case let .userFrozen(required):
                #expect(row.choices == (required ? [.value] : [.value, .notSent]))
                #expect(row.required == required)
            case let .fixed(literal): #expect(row.fixed == literal && row.choices.isEmpty)
            case .absent: #expect(row.choices == [.notSent])
            }
        }
        #expect(draft.offersAuto)
    }

    /// Auto is never kept for a learned tool, and the send confirmation
    /// never outlives the auto it was for.
    @Test func autoIsOnlyForKnownTablesAndItsConfirmationGoesWithIt() {
        var flow = ActConnectFlow(step: .draft(ActConnectFlow.draft(serverName: "claude.ai ClickUp",
                                                                     toolName: "mcp__claude_ai_ClickUp__x",
                                                                     learned: [])))
        flow.editDraft { $0.mode = .auto }
        guard case let .draft(learned) = flow.step else { return }
        #expect(learned.mode == .manual)
        var slack = ActConnectFlow(step: .draft(ActConnectFlow.draft(table: .slackSendMessage)))
        slack.editDraft {
            $0.mode = .auto
            $0.sendConfirmed = true
        }
        slack.editDraft { $0.mode = .manual }
        guard case let .draft(manual) = slack.step else { return }
        #expect(!manual.sendConfirmed)
    }

    /// Slack's send in auto needs the second confirmation before it binds.
    @Test func aSendInAutoNeedsItsConfirmation() {
        var draft = ActConnectFlow.draft(table: .slackSendMessage)
        draft.label = "#eng"
        draft.mode = .auto
        draft.sendConfirmed = false
        guard case let .failure(problems) = draft.bindingFields() else {
            Issue.record("bound without the confirmation")
            return
        }
        #expect(problems.sentences.contains(Copy.ActConnect.sendNotConfirmed("#eng")))
        draft.sendConfirmed = true
        if case let .failure(problems) = draft.bindingFields() {
            #expect(!problems.sentences.contains(Copy.ActConnect.sendNotConfirmed("#eng")))
        }
        var draftOnly = ActConnectFlow.draft(table: .slackSendMessageDraft)
        draftOnly.mode = .auto
        if case let .failure(problems) = draftOnly.bindingFields() {
            #expect(!problems.sentences.contains { $0.contains("Sends without review") })
        }
    }

    /// The fields a draft binds: each choice as its class, a typed literal
    /// parsed to the field's kind, a choice the row does not offer refused.
    @Test func aDraftsFieldsAreTheChoicesMade() {
        var draft = ActConnectFlow.Draft(
            serverName: "claude.ai ClickUp", toolName: "mcp__claude_ai_ClickUp__x", knownTable: nil,
            rows: [
                .init(path: ActFieldPath(key: "name"), kind: .string, choices: [.fromSelection, .value, .notSent],
                      choice: .fromSelection, value: "", fixed: nil, required: false),
                .init(path: ActFieldPath(key: "list_id"), kind: .string, choices: [.value, .notSent], choice: .value,
                      value: "L9", fixed: nil, required: false),
                .init(path: ActFieldPath(key: "priority"), kind: .number, choices: [.value, .notSent], choice: .value,
                      value: " 3 ", fixed: nil, required: false),
                .init(path: ActFieldPath(key: "tags"), kind: .array, choices: [.value, .notSent], choice: .notSent,
                      value: "", fixed: nil, required: false),
                .init(path: ActFieldPath(key: "kind"), kind: .string, choices: [], choice: .value, value: "",
                      fixed: "draft", required: true),
            ],
            label: "Inbox", title: "Task", mode: .manual, sendConfirmed: false, problems: []
        )
        #expect(draft.bindingFields() == .success([
            ActField(path: ActFieldPath(key: "name"), fieldClass: .modelFilled, kind: .string),
            ActField(path: ActFieldPath(key: "list_id"), fieldClass: .frozen("L9"), kind: .string),
            ActField(path: ActFieldPath(key: "priority"), fieldClass: .frozen(.int(3)), kind: .number),
            ActField(path: ActFieldPath(key: "tags"), fieldClass: .absent, kind: .array),
            ActField(path: ActFieldPath(key: "kind"), fieldClass: .frozen("draft"), kind: .string),
        ]))
        // A choice the row does not offer is never taken.
        draft.rows[1].choice = .fromSelection
        #expect(draft.bindingFields()
            == .failure(ActDraftProblems(sentences: [Copy.ActConnect.choiceNotOffered(ActFieldPath(key: "list_id"))])))
    }

    /// A typed literal is held to S1's rule (SR-4): a default-ignorable scalar
    /// is refused, which `InvisibleCharacters` alone would let through, while
    /// what scripts and emoji need is kept.
    @Test func aTypedLiteralAsksTheSanitisersRuleForHiddenCharacters() {
        for hidden in ["\u{200E}", "\u{00AD}", "\u{3164}", "\u{2061}", "\u{FE0F}"] {
            #expect(ActConnectFlow.literal("ENG\(hidden)", kind: .string) == nil, "\(hidden.debugDescription)")
        }
        for kept in ["👨\u{200D}👩\u{200D}👧", "می\u{200C}خواهم", "❤\u{FE0F}"] {
            #expect(ActConnectFlow.literal(kept, kind: .string) == .string(kept), "\(kept.debugDescription)")
        }
    }

    @Test func aTypedLiteralIsTheFieldsKindOrNothing() {
        #expect(ActConnectFlow.literal("ENG", kind: .string) == "ENG")
        #expect(ActConnectFlow.literal("", kind: .string) == nil)
        #expect(ActConnectFlow.literal("E\u{200B}NG", kind: .string) == nil, "nothing hidden in a frozen value")
        #expect(ActConnectFlow.literal("42", kind: .number) == .int(42))
        #expect(ActConnectFlow.literal("2.5", kind: .number) == .double(2.5))
        #expect(ActConnectFlow.literal("inf", kind: .number) == nil)
        #expect(ActConnectFlow.literal("two", kind: .number) == nil)
        #expect(ActConnectFlow.literal("true", kind: .boolean) == .bool(true))
        #expect(ActConnectFlow.literal("yes", kind: .boolean) == nil)
        #expect(ActConnectFlow.literal("[\"a\", 1]", kind: .array) == .array(["a", 1]))
        #expect(ActConnectFlow.literal("{\"a\": 1}", kind: .array) == nil)
        #expect(ActConnectFlow.literal("{\"a\": 1}", kind: .object) == .object(["a": 1]))
        #expect(ActConnectFlow.literal("null", kind: .null) == .null)
    }

    /// The flow says what each step costs before it costs it.
    @Test func theConnectFlowSaysWhatItCosts() {
        #expect(Copy.ActConnect.discovering.contains("free"))
        #expect(Copy.ActConnect.learnCost(tool: "create_task").contains("one small Claude turn on your plan"))
        #expect(Copy.ActConnect.learnCost(tool: "create_task").contains("nothing is created"))
        #expect(Copy.ActConnect.learnViolation(tool: "create_task", vendor: "ClickUp")
            == "Claude may have just run create_task with example values — check ClickUp.")
        #expect(Copy.ActConnect.sendConfirmation("#eng") == "Sends without review to #eng as you")
    }

    /// Lane B's two problems read on the binding screen as actions.json's
    /// report words them — and an empty path, which `ActFields.bind` gives
    /// for a binding with no act constant, is "A field", never a blank.
    @Test func laneBsProblemsAreWordedOnTheScreen() {
        let team = ActFieldPath(key: "team")
        #expect(Copy.ActConnect.problem(.fieldNotAllowed(team))
            == "team can't be sent this way: the table doesn't allow it.")
        #expect(Copy.ActConnect.problem(.fieldNotAllowed(ActFieldPath([])))
            == "A field can't be sent this way: the table doesn't allow it.")
        #expect(Copy.ActConnect.problem(.hiddenCharacters(team)) == "team holds characters that can't be seen.")
    }
}
