//  ActProposalTests.swift — what every held call's binding keeps, whatever
//  made it editable (the owner's block of 2026-11-12; the build spec §1.3):
//  the leaves in canonical order, a nested shape, an empty container, the
//  constant `fit` compares with, the connection's name as the label, a tool
//  with no table, and Slack's rules for any Slack tool. What the rules make
//  editable or fixed is `ActHeldProposalTests`'.

import Foundation
import Testing
@testable import GlintCore

private let server = "claude.ai Linear"
private let tool = "mcp__claude_ai_Linear__save_issue"

private func held(_ input: JSONValue, server: String = server, tool: String = tool)
    -> Result<ActProposal, ActProposal.Problem>
{
    ActProposal.held(serverName: server, toolName: tool, input: input)
}

private func proposal(_ input: JSONValue, server: String = server, tool: String = tool) throws -> ActProposal {
    try held(input, server: server, tool: tool).get()
}

@Suite("A held call as a binding")
struct ActProposalTests {
    /// Notion's shape: a nested path is one field, and its label is its own.
    @Test func aNestedPathIsOneField() throws {
        let input: JSONValue = ["pages": .array([["content": "Body", "properties": ["title": "Head"]]]),
                                "parent": ["page_id": "abc"]]
        let found = try proposal(input, server: "claude.ai Notion", tool: "mcp__claude_ai_Notion__notion-create-pages")
        #expect(found.contentPaths == [
            ActFieldPath([.key("pages"), .index(0), .key("content")]),
            ActFieldPath([.key("pages"), .index(0), .key("properties"), .key("title")]),
        ])
        #expect(found.binding.knownTable == .notionCreatePagesDraft)
        #expect(found.binding.label == "Notion")
        #expect(found.binding.fields.map(\.path.description) == [
            "pages.[0].content", "pages.[0].properties.title", "parent.page_id",
        ])
        #expect(found.binding.fields[2].fieldClass == .frozen("abc"))
    }

    /// An empty object or array below the top is a leaf: drawn, and sent.
    @Test func anEmptyContainerIsALeaf() throws {
        let found = try proposal(["labels": .array([]), "meta": .object([:]), "title": "Head"])
        #expect(found.binding.fields.map(\.path.description) == ["labels", "meta", "title"])
        #expect(found.binding.fields[0].fieldClass == .frozen(.array([])))
        #expect(found.binding.fields[0].kind == .array)
        #expect(found.binding.fields[1].kind == .object)
    }

    /// The constant `fit` will compare with is the input, every editable leaf
    /// its placeholder; and the card's values put back are the object `allow`
    /// sends.
    @Test func theConstantIsTheInputWithPlaceholdersAndTheValuesGoBackInIt() throws {
        let input: JSONValue = [
            "count": .int(2), "done": false, "none": .null, "ratio": .double(0.5),
            "pages": .array([["content": "Draft", "tags": .array(["a", "b"])]]), "title": "Old", "team": "ENG",
        ]
        let found = try proposal(input)
        let expected: JSONValue = [
            "count": .int(2), "done": false, "none": .null, "ratio": .double(0.5),
            "pages": .array([["content": "content", "tags": .array(["a", "b"])]]), "title": "title", "team": "ENG",
        ]
        #expect(found.binding.constantInput == expected)
        let content = ActFieldPath([.key("pages"), .index(0), .key("content")])
        let values = ActValues([content: "Body", ActFieldPath(key: "title"): "Head"])
        let sent = try #require(found.binding.input(with: values))
        #expect(sent == [
            "count": .int(2), "done": false, "none": .null, "ratio": .double(0.5),
            "pages": .array([["content": "Body", "tags": .array(["a", "b"])]]), "title": "Head", "team": "ENG",
        ])
    }

    /// Every leaf comes back, in canonical order, however it nests.
    @Test func theLeavesAreInCanonicalOrder() {
        let input: JSONValue = ["b": .array(["x", ["k": .int(1)]]), "a": ["z": true, "y": .null], "c": .array([])]
        let found = ActProposal.leaves(of: input)
        #expect(found.map(\.path.description) == ["a.y", "a.z", "b.[0]", "b.[1].k", "c"])
        #expect(found.map(\.value) == [.null, true, "x", .int(1), .array([])])
        #expect(ActProposal.leaves(of: .object([:])).isEmpty)
        #expect(ActProposal.leaves(of: "top").isEmpty, "a bare value has no path")
    }

    @Test func aToolOutsideItsServerCannotBind() {
        #expect(held(["title": "T"], tool: "mcp__claude_ai_Slack__slack_send_message") == .failure(.cannotBind))
        #expect(held(["title": "T"], tool: "save_issue") == .failure(.cannotBind))
    }

    /// The connection's name is what the card says: one visible line, or none.
    @Test func aConnectionNameThatIsNoLabelRefuses() {
        let long = "claude.ai " + String(repeating: "x", count: ActFields.maxLabelCharacters + 1)
        #expect(held(["title": "T"], server: long, tool: "\(ActFields.toolPrefix(of: long))t")
            == .failure(.connectionNameUnusable))
        let hidden = "claude.ai Line\u{200E}ar"
        #expect(held(["title": "T"], server: hidden, tool: "mcp__claude_ai_Line_ar__t")
            == .failure(.connectionNameUnusable))
        #expect(ActProposal.connectionName("claude.ai Linear") == "Linear")
        #expect(ActProposal.connectionName("claude.ai Google Calendar") == "Google Calendar")
        #expect(ActProposal.connectionName("claude.ai ") == "claude.ai ")
        #expect(ActProposal.connectionName("My server") == "My server")
    }

    /// A tool with no table is bound all the same: agnostic by construction.
    @Test func aToolWithNoTableIsBound() throws {
        let found = try proposal(["queue": "OPS", "details": "It broke"], server: "claude.ai Helpdesk",
                                 tool: "mcp__claude_ai_Helpdesk__open_ticket")
        #expect(found.binding.knownTable == nil)
        #expect(found.contentPaths == [ActFieldPath(key: "details")])
        #expect(found.toolPart == "open_ticket")
    }

    /// Slack's rules hold for any Slack tool, table or none.
    @Test func aSlackConnectionIsSlackWithoutATable() throws {
        let send = try proposal(["channel_id": "C1", "message": "Hi"], server: "claude.ai Slack",
                                tool: "mcp__claude_ai_Slack__slack_send_message")
        #expect(send.binding.isSlack)
        let canvas = try proposal(["message": "Hi"], server: "claude.ai Slack",
                                  tool: "mcp__claude_ai_Slack__slack_create_canvas")
        #expect(canvas.binding.knownTable == nil)
        #expect(canvas.binding.isSlack)
        #expect(ActFields.scalarCap(for: ActFieldPath(key: "message"), in: canvas.binding) == ActFields.slackMessageScalarCap)
        let linear = try proposal(["message": "Hi"])
        #expect(!linear.binding.isSlack)
        #expect(ActFields.scalarCap(for: ActFieldPath(key: "message"), in: linear.binding) == ActFields.totalScalarCap)
    }

    /// And the sanitiser reads the same answer: a Slack tool with no table gets
    /// Slack's escaping, as a known one does.
    @Test func theSanitiserTreatsAnySlackToolAsSlack() throws {
        let path = ActFieldPath(key: "message")
        func cleaned(_ tool: String) throws -> String {
            let found = try proposal(["message": "Hi"], server: "claude.ai Slack", tool: tool)
            return ActSanitiser.sanitise(ActValues([path: "<!channel> hi"]), binding: found.binding, sentSelection: "",
                                         typedPrompt: "").values[path] ?? ""
        }
        let known = try cleaned("mcp__claude_ai_Slack__slack_send_message")
        #expect(try cleaned("mcp__claude_ai_Slack__slack_create_canvas") == known)
        let linear = try proposal(["message": "Hi"])
        let notSlack = ActSanitiser.sanitise(ActValues([path: "<!channel> hi"]), binding: linear.binding,
                                             sentSelection: "", typedPrompt: "").values[path]
        #expect(notSlack != known, "the premise: Slack's escaping is its own")
    }
}
