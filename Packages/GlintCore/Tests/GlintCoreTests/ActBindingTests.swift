//  ActBindingTests.swift — the act message's constant and the card's object
//  (M8 design §0 step 3; the review's S7, P3; ENGINES §4e L1, L4a).
//
//  The act model never sees the selection or a value: its message carries
//  the frozen literals and, at each model-filled field, a placeholder — the
//  field's own name. The card's values reach the vendor only through
//  `updatedInput`, which replaces the model's input wholesale (L4a), so the
//  object built here is exactly what the vendor receives.

import Foundation
import Testing
@testable import GlintCore

enum ActFixture {
    static let notionTitle = ActFieldPath([.key("pages"), .index(0), .key("properties"), .key("title")])
    static let notionContent = ActFieldPath([.key("pages"), .index(0), .key("content")])

    static func bound(_ verdict: ActFieldsVerdict) -> ActBinding {
        guard case let .bindable(binding) = verdict else {
            Issue.record("refused: \(verdict)")
            return ActBinding(engine: .claude, serverName: "", toolName: "", knownTable: nil, fields: [], label: "",
                              mode: .manual)
        }
        return binding
    }

    static func linear(team: JSONValue = "ENG", labels: JSONValue? = nil, mode: ActMode = .manual,
                       label: String = "ENG triage") -> ActBinding
    {
        let table = ActKnownTable.linearSaveIssueCreate
        var fields = [
            ActField(path: ActFieldPath(key: "title"), fieldClass: .modelFilled, kind: .string),
            ActField(path: ActFieldPath(key: "description"), fieldClass: .modelFilled, kind: .string),
            ActField(path: ActFieldPath(key: "team"), fieldClass: .frozen(team), kind: .string),
        ]
        if let labels {
            fields.append(ActField(path: ActFieldPath(key: "labels"), fieldClass: .frozen(labels), kind: .array))
        }
        return bound(ActFields.bind(engine: .claude, serverName: table.serverName, toolName: table.toolName,
                                    knownTable: table, fields: fields, label: label, mode: mode))
    }

    static func notion(label: String = "My drafts") -> ActBinding {
        let table = ActKnownTable.notionCreatePagesDraft
        return bound(ActFields.bind(engine: .claude, serverName: table.serverName, toolName: table.toolName,
                                    knownTable: table,
                                    fields: [ActField(path: notionTitle, fieldClass: .modelFilled, kind: .string),
                                             ActField(path: notionContent, fieldClass: .modelFilled, kind: .string)],
                                    label: label, mode: .manual))
    }

    static func slack(_ table: ActKnownTable = .slackSendMessageDraft, channel: String = "C0123ABCD",
                      mode: ActMode = .manual, label: String = "#design") -> ActBinding
    {
        bound(ActFields.bind(engine: .claude, serverName: table.serverName, toolName: table.toolName,
                             knownTable: table,
                             fields: [ActField(path: ActFieldPath(key: "channel_id"), fieldClass: .frozen(.string(channel)),
                                               kind: .string),
                                      ActField(path: ActFieldPath(key: "message"), fieldClass: .modelFilled,
                                               kind: .string)],
                             label: label, mode: mode))
    }

    static func learned(_ fields: [ActField]? = nil, tool: String = "create_task") -> ActBinding {
        let fields = fields ?? [
            ActField(path: ActFieldPath(key: "name"), fieldClass: .modelFilled, kind: .string),
            ActField(path: ActFieldPath(key: "list_id"), fieldClass: .frozen("901"), kind: .string),
            ActField(path: ActFieldPath(key: "assignees"), fieldClass: .absent, kind: .array),
        ]
        return bound(ActFields.bind(engine: .claude, serverName: "claude.ai ClickUp",
                                    toolName: "mcp__claude_ai_ClickUp__\(tool)", knownTable: nil, fields: fields,
                                    label: "Inbox", mode: .manual))
    }
}

@Suite("The act message's constant and the card's object")
struct ActBindingTests {
    /// S7, P3: frozen literals and placeholders, nothing else — byte for
    /// byte, per table.
    @Test func theConstantIsLiteralsAndPlaceholders() throws {
        #expect(try #require(ActFixture.linear(labels: ["bug"]).constantInput).encoded()
            == #"{"description":"description","labels":["bug"],"team":"ENG","title":"title"}"#)
        #expect(try #require(ActFixture.notion().constantInput).encoded()
            == #"{"creation_mode":"draft","pages":[{"content":"content","properties":{"title":"title"}}]}"#)
        #expect(try #require(ActFixture.slack().constantInput).encoded()
            == #"{"channel_id":"C0123ABCD","message":"message"}"#)
        #expect(try #require(ActFixture.slack(.slackSendMessage).constantInput).encoded()
            == #"{"channel_id":"C0123ABCD","message":"message"}"#)
        #expect(try #require(ActFixture.learned().constantInput).encoded() == #"{"list_id":"901","name":"name"}"#)
    }

    /// Every model-filled path holds its own placeholder in the constant —
    /// what GlintEngines' `ActTarget` requires of it.
    @Test func eachPlaceholderIsItsFieldsName() throws {
        for binding in [ActFixture.linear(), ActFixture.notion(), ActFixture.slack(), ActFixture.learned()] {
            let constant = try #require(binding.constantInput)
            for path in binding.modelFilledPaths {
                #expect(path.value(in: constant) == .string(try #require(path.placeholder)), "\(path)")
            }
            for path in binding.absentPaths {
                #expect(path.value(in: constant) == nil, "\(path) is absent but sent")
            }
        }
    }

    /// The card's object: the constant with each placeholder replaced by the
    /// card's value, and nothing else changed.
    @Test func theCardsObjectPutsEachValueAtItsPlace() throws {
        let notion = ActFixture.notion()
        let values = ActValues([ActFixture.notionTitle: "Q3 plan", ActFixture.notionContent: "# Plan\nShip it."])
        #expect(try #require(notion.input(with: values)).encoded()
            == ##"{"creation_mode":"draft","pages":[{"content":"# Plan\nShip it.","properties":{"title":"Q3 plan"}}]}"##)

        let linear = ActFixture.linear()
        let card = ActValues([ActFieldPath(key: "title"): "title", ActFieldPath(key: "description"): "description"])
        // A value equal to its placeholder is still a value: the object is
        // the constant again, which is exactly what the card held.
        #expect(linear.input(with: card) == linear.constantInput)
    }

    /// Every model-filled field must have a value, and only those: a field
    /// left out would reach the vendor as no field at all (P1).
    @Test func theCardsObjectNeedsExactlyTheModelFilledFields() {
        let slack = ActFixture.slack()
        #expect(slack.input(with: ActValues()) == nil)
        #expect(slack.input(with: ActValues([ActFieldPath(key: "message"): "Hi"])) != nil)
        #expect(slack.input(with: ActValues([ActFieldPath(key: "message"): "Hi",
                                             ActFieldPath(key: "channel_id"): "C999"])) == nil)
        #expect(slack.input(with: ActValues([ActFieldPath(key: "thread_ts"): "1"])) == nil)

        // With two model-filled fields, one missing is nil, as is one more
        // than the two — a frozen field's name or a nested path's last key.
        let linear = ActFixture.linear()
        let title = ActFieldPath(key: "title"), description = ActFieldPath(key: "description")
        #expect(linear.input(with: ActValues([title: "Crash", description: "On save."])) != nil)
        #expect(linear.input(with: ActValues([title: "Crash"])) == nil)
        #expect(linear.input(with: ActValues([description: "On save."])) == nil)
        #expect(linear.input(with: ActValues([title: "Crash", description: "On save.",
                                              ActFieldPath(key: "team"): "OPS"])) == nil)
        let notion = ActFixture.notion()
        #expect(notion.input(with: ActValues([ActFixture.notionTitle: "Plan"])) == nil)
        #expect(notion.input(with: ActValues([ActFixture.notionTitle: "Plan", ActFieldPath(key: "content"): "x"]))
            == nil, "a nested field named by its last key alone")
    }

    /// No value of the card's is in the constant, whatever the values.
    @Test func theConstantCarriesNoValue() throws {
        let slack = ActFixture.slack()
        let constant = try #require(slack.constantInput).encoded()
        let input = try #require(slack.input(with: ActValues([ActFieldPath(key: "message"): "ship it now"])))
        #expect(try #require(constant).contains("ship it now") == false)
        #expect(input.encoded()?.contains("ship it now") == true)
    }
}
