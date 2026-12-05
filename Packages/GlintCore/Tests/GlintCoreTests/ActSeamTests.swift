//  ActSeamTests.swift — M8's seam for lanes B and C: the shared act types.
//
//  The known tables' names, a field's class, the values' count and the
//  report's cleanliness hold for good. The seam's stub test went as lane B
//  wrote each body; each body's own tests are ActFieldsTests,
//  ActBindingTests, ActValuesParserTests, ActValuesRequestTests,
//  ActSanitiserTests, ActBindingFileTests and ActAutoOptInTests.

import Foundation
import Testing
@testable import GlintCore

@Suite("M8's seam: the shared act types")
struct ActSeamTests {
    /// The ids `actions.json` stores are the seam's, byte for byte: a rename
    /// would orphan every saved binding.
    @Test func knownTableIDsAreStable() {
        #expect(ActKnownTable.allCases.map(\.rawValue) == [
            "linear.save_issue.create",
            "notion.notion-create-pages.draft",
            "slack.slack_send_message_draft",
            "slack.slack_send_message",
        ])
    }

    /// A table is found by both names exactly — never by the tool's own name
    /// alone, which another server could share.
    @Test func aKnownTableIsFoundByServerAndToolTogether() {
        for table in ActKnownTable.allCases {
            #expect(ActKnownTable(serverName: table.serverName, toolName: table.toolName) == table)
            #expect(table.toolName.hasSuffix("__" + table.toolPart))
        }
        #expect(ActKnownTable(serverName: "claude.ai Linear",
                              toolName: "mcp__claude_ai_Slack__slack_send_message") == nil)
        #expect(ActKnownTable(serverName: "Linear", toolName: "mcp__claude_ai_Linear__save_issue") == nil)
        #expect(ActKnownTable(serverName: "claude.ai Linear", toolName: "save_issue") == nil)
    }

    /// Only Slack's send reaches people the moment it runs.
    @Test func onlySlackSendSendsAtOnce() {
        #expect(ActKnownTable.allCases.filter(\.sendsAtOnce) == [.slackSendMessage])
    }

    /// A field's class and the conveniences over it.
    @Test func aFieldSaysHowItIsFilled() {
        let title = ActField(path: ActFieldPath(key: "title"), fieldClass: .modelFilled, kind: .string)
        let team = ActField(path: ActFieldPath(key: "team"), fieldClass: .frozen("ENG"), kind: .string)
        let id = ActField(path: ActFieldPath(key: "id"), fieldClass: .absent, kind: .string)
        #expect(title.isModelFilled && !team.isModelFilled && !id.isModelFilled)
        #expect(team.frozenValue == .string("ENG") && title.frozenValue == nil)
        let binding = ActBinding(engine: .claude, serverName: "claude.ai Linear",
                                 toolName: "mcp__claude_ai_Linear__save_issue", knownTable: .linearSaveIssueCreate,
                                 fields: [title, team, id], label: "ENG", mode: .manual)
        #expect(binding.modelFilledPaths == [ActFieldPath(key: "title")])
        #expect(binding.absentPaths == [ActFieldPath(key: "id")])
    }

    /// The card edits through the subscript; the cap counts scalars, all
    /// fields together.
    @Test func valuesCountScalarsAcrossFields() {
        var values = ActValues()
        values[ActFieldPath(key: "title")] = "e\u{301}"
        values[ActFieldPath(key: "description")] = "ab"
        #expect(values.scalarCount == 4)
        values[ActFieldPath(key: "title")] = nil
        #expect(values.strings.keys.map(\.description) == ["description"])
    }

    /// Anything the sanitiser found keeps auto off; a cap refuses the act.
    @Test func aReportIsCleanOnlyWhenNothingWasFound() {
        #expect(ActSanitiserReport().isClean)
        let found: [ActSanitiserReport] = [
            ActSanitiserReport(removedURLs: ["https://x.example"]),
            ActSanitiserReport(keptURLs: [.init(target: "https://linear.app")]),
            ActSanitiserReport(neutralised: [.init(kind: .mention, original: "@here")]),
            ActSanitiserReport(strippedCount: 1),
            ActSanitiserReport(removedMarkupCount: 1),
            ActSanitiserReport(readBackCount: 1),
            ActSanitiserReport(markupHeld: 1),
            ActSanitiserReport(capsHit: [.total(cap: 20_000)]),
        ]
        for report in found {
            #expect(!report.isClean)
        }
        #expect(found.filter(\.isRefused) == [ActSanitiserReport(capsHit: [.total(cap: 20_000)])])
    }

    /// The seam's binding-shaped action, now that lane B reads one: its
    /// `tool` and `fields` are a binding, refused for the fields the table
    /// needs, and `extractionPrompt` beside it is still a reserved key —
    /// `ActBindingFileTests` holds the rest.
    @Test func aBindingShapedActionIsReadAsABinding() {
        let action: [String: Any] = [
            "id": "file-it", "title": "File it", "modes": ["read"], "prompt": "File {selection}.", "effect": "text",
            "tool": ["engine": "claude", "server": "claude.ai Linear", "name": "mcp__claude_ai_Linear__save_issue",
                     "table": "linear.save_issue.create", "label": "ENG", "mode": "manual"],
            "fields": [["path": ["title"], "class": "modelFilled", "kind": "string"]],
            "extractionPrompt": "A title and a description.",
        ]
        let result = ActionsFile.parse(ActionsJSON.file([action]))
        #expect(result.actions.isEmpty)
        #expect(result.errors == [
            ActionsIssue(severity: .error, path: "$.actions[0].extractionPrompt", problem: .reservedKey("extractionPrompt")),
            ActionsIssue(severity: .error, path: "$.actions[0].fields",
                         problem: .actBinding(.missingField(ActFieldPath(key: "description")))),
            ActionsIssue(severity: .error, path: "$.actions[0].fields",
                         problem: .actBinding(.missingField(ActFieldPath(key: "team")))),
        ])
        #expect(ActionDefaults.actions.allSatisfy { $0.actBinding == nil })
    }
}
