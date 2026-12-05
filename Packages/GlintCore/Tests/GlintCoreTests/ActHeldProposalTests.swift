//  ActHeldProposalTests.swift — a conversation's held call read as a binding
//  (the owner's block of 2026-11-12; the build spec §1.3). Claude chose the
//  tool, the place and the values: what the rules decide is what the card lets
//  the user edit — strings off the identity list — and what it holds fixed.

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

@Suite("A conversation's held call as a binding")
struct ActHeldProposalTests {
    /// What M2 expects of `save_issue`: the team fixed, the words editable.
    @Test func stringsAreEditableAndThePlaceIsFixed() throws {
        let found = try proposal(["title": "Login fails", "description": "Steps: …", "team": "ENG"])
        #expect(found.toolPart == "save_issue")
        #expect(found.binding.label == "Linear")
        #expect(found.binding.mode == .manual)
        #expect(found.binding.fields == [
            ActField(path: ActFieldPath(key: "description"), fieldClass: .modelFilled, kind: .string),
            ActField(path: ActFieldPath(key: "team"), fieldClass: .frozen("ENG"), kind: .string),
            ActField(path: ActFieldPath(key: "title"), fieldClass: .modelFilled, kind: .string),
        ])
        #expect(found.contentPaths == [ActFieldPath(key: "description"), ActFieldPath(key: "title")])
        #expect(found.values == ActValues([ActFieldPath(key: "description"): "Steps: …",
                                           ActFieldPath(key: "title"): "Login fails"]))
        // The constant holds each editable leaf's placeholder, every fixed leaf
        // as Claude wrote it: what `fit` holds the commit to.
        #expect(found.binding.constantInput == ["description": "description", "team": "ENG", "title": "title"])
        // And the card's values put back give exactly the call.
        #expect(found.binding.input(with: found.values)
            == ["description": "Steps: …", "team": "ENG", "title": "Login fails"])
    }

    /// Every identity-looking string is fixed: the user changes a place, a
    /// person or an address by typing a change, never in an editor.
    @Test(arguments: ["team", "teamId", "channel_id", "assignee", "assigneeId", "to", "cc", "url", "parent", "project",
                      "projectId", "labelIds", "state", "status", "email", "calendar", "database", "id"])
    func anIdentityStringIsFixed(key: String) throws {
        let found = try proposal(.object(["title": "T", key: "value"]))
        let field = try #require(found.binding.fields.first { $0.path == ActFieldPath(key: key) })
        #expect(field.fieldClass == .frozen("value"), "\(key)")
        #expect(!found.contentPaths.contains(ActFieldPath(key: key)))
        #expect(found.values[ActFieldPath(key: key)] == nil)
    }

    /// A string under an identity key is fixed too: `parent.title` is the
    /// parent's, not this page's.
    @Test func aStringUnderAnIdentityKeyIsFixed() throws {
        let found = try proposal(["parent": ["title": "Roadmap"], "title": "New page"])
        let parentTitle = ActFieldPath([.key("parent"), .key("title")])
        #expect(found.binding.fields.first { $0.path == parentTitle }?.fieldClass == .frozen("Roadmap"))
        #expect(found.contentPaths == [ActFieldPath(key: "title")])
    }

    /// Numbers, booleans, nulls, strings at an index and empty containers are
    /// fixed; a nested string with a plain last key is editable.
    @Test func everyOtherLeafIsFixed() throws {
        let found = try proposal([
            "priority": 2, "estimate": 1.5, "draft": true, "cycle": .null, "tags": ["bug", "ui"], "meta": [:],
            "pages": [["properties": ["body": "text"]]], "summary": "S",
        ])
        let byPath = Dictionary(uniqueKeysWithValues: found.binding.fields.map { ($0.path, $0.fieldClass) })
        #expect(byPath[ActFieldPath(key: "priority")] == .frozen(2))
        #expect(byPath[ActFieldPath(key: "estimate")] == .frozen(1.5))
        #expect(byPath[ActFieldPath(key: "draft")] == .frozen(true))
        #expect(byPath[ActFieldPath(key: "cycle")] == .frozen(.null))
        #expect(byPath[ActFieldPath([.key("tags"), .index(0)])] == .frozen("bug"))
        #expect(byPath[ActFieldPath([.key("tags"), .index(1)])] == .frozen("ui"))
        #expect(byPath[ActFieldPath(key: "meta")] == .frozen([:]))
        let body = ActFieldPath([.key("pages"), .index(0), .key("properties"), .key("body")])
        #expect(byPath[body] == .modelFilled)
        #expect(found.contentPaths == [body, ActFieldPath(key: "summary")])
        #expect(found.values[body] == "text")
    }

    /// Two editable leaves may share a last name: the values are by path.
    @Test func twoEditableLeavesMayShareAName() throws {
        let found = try proposal(["a": ["text": "one"], "b": ["text": "two"]])
        #expect(found.contentPaths.count == 2)
        #expect(found.binding.input(with: found.values) == ["a": ["text": "one"], "b": ["text": "two"]])
    }

    /// A hidden character in a fixed leaf, or in any key, refuses the call:
    /// the vendor would get bytes the card cannot show. In an editable leaf the
    /// sanitiser strips it, so the call is held.
    @Test func hiddenCharacters() throws {
        #expect(held(["title": "T", "team": "EN\u{200B}G"]) == .failure(.hiddenCharacters))
        #expect(held(["title": "T", "tags": ["a\u{202E}b"]]) == .failure(.hiddenCharacters))
        #expect(held(["title": "T", "ti\u{200B}tle2": "x"]) == .failure(.hiddenCharacters), "in a key")
        #expect(held(["title": "T", "nested": ["ke\u{2060}y": 1]]) == .failure(.hiddenCharacters), "in a nested key")
        let found = try proposal(["title": "Hi\u{200B}dden", "team": "ENG"])
        #expect(found.values[ActFieldPath(key: "title")] == "Hi\u{200B}dden")
        let cleaned = ActSanitiser.sanitise(found.values, binding: found.binding, sentSelection: "", typedPrompt: "")
        #expect(cleaned.values[ActFieldPath(key: "title")] == "Hidden")
        #expect(cleaned.report.strippedCount == 1)
    }

    /// An empty object is a call with nothing to show but its tool.
    @Test func anEmptyObjectIsHeld() throws {
        let found = try proposal([:])
        #expect(found.binding.fields.isEmpty)
        #expect(found.contentPaths.isEmpty)
        #expect(found.binding.constantInput == [:])
    }

    @Test func whatIsRefused() {
        #expect(held("text") == .failure(.notAnObject))
        #expect(held(["a", "b"]) == .failure(.notAnObject))
        #expect(held(["title": "T"], tool: "mcp__claude_ai_Slack__slack_send_message") == .failure(.cannotBind),
                "another server's tool")
        #expect(held(["title": "T"], server: "claude.ai Linear (2)", tool: "mcp__claude_ai_Linear__2___save_issue")
            == .failure(.cannotBind), "an ambiguous server")
        #expect(held(["title": "T"], server: "claude.ai \u{200B}", tool: tool) == .failure(.connectionNameUnusable))
    }

    /// The fixed leaves' URLs and addresses, which keep a write on the card.
    @Test func frozenAddresses() throws {
        let found = try proposal([
            "title": "See https://example.com/a and bob@example.com", "to": "ann@example.org",
            "url": "https://hooks.example.net/x", "team": "ENG", "tags": ["notes.txt"],
        ])
        #expect(found.frozenAddresses == ["notes.txt", "ann@example.org", "https://hooks.example.net/x"],
                "fixed leaves only, in leaf order: tags, then to, then url")
        #expect(try proposal(["title": "https://example.com", "team": "ENG"]).frozenAddresses.isEmpty,
                "an editable leaf's links are the sanitiser's")
    }

    /// **A fixed value is read, never rewritten** (the act review's
    /// AC-FROZEN-SANITISE): Claude wrote it as it wrote the editable ones, so
    /// the sanitiser's passes and the plain-text rule run over it and count
    /// what they find — the report is then not clean, and Always allow shows
    /// the card — and each of its links is listed in full. The fixed value
    /// itself goes exactly as written, and the editable ones are sanitised as
    /// before.
    @Test func aFixedValueIsReadNeverRewritten() throws {
        func report(_ input: JSONValue, server: String = server, tool: String = tool) throws -> ActSanitiserReport {
            ActSanitiser.sanitise(try proposal(input, server: server, tool: tool), sentSelection: "",
                                  typedPrompt: "").report
        }
        // Markup in a fixed leaf: the review's probe, `labels` at an index.
        let comment = try proposal(["title": "Login fails", "team": "ENG", "labels": ["<!-- hidden note -->"]])
        let read = ActSanitiser.sanitise(comment, sentSelection: "", typedPrompt: "")
        #expect(read.report.fixedFindings == 1)
        #expect(!read.report.isClean)
        #expect(read.values == ActSanitiser.sanitise(comment.values, binding: comment.binding, sentSelection: "",
                                                     typedPrompt: "").values, "the editable values as before")
        #expect(comment.binding.constantInput?["labels"] == ["<!-- hidden note -->"], "the fixed value as written")
        // What each pass finds in a fixed value counts.
        for value: JSONValue in ["a <b>bold</b> one", "ping @here", "see ENG-12", "![x](y)", "a &#96; tick",
                                 "two // slashes", "[text](https://evil.example)"]
        {
            let found = try report(["title": "T", "team": "ENG", "labels": [value]])
            #expect(found.fixedFindings == 1, "\(value)")
            #expect(!found.isClean, "\(value)")
        }
        // A link in a fixed value is listed in full, as written; an address
        // is found too.
        let linked = try report(["title": "T", "team": "ENG", "url": "https://hooks.example.net/x?d=1",
                                 "to": "ann@example.org"])
        #expect(linked.fixedLinks.contains("https://hooks.example.net/x?d=1"), "\(linked.fixedLinks)")
        #expect(linked.fixedFindings == 2)
        #expect(!linked.isClean)
        // Slack's fixed values are read with Slack's rules.
        let slack = try report(["channel_id": "C0123 <!channel>", "message": "Hi"],
                               server: "claude.ai Slack", tool: "mcp__claude_ai_Slack__slack_send_message")
        #expect(slack.fixedFindings == 1)
        // Plain fixed values, numbers and booleans find nothing.
        let plain = try report(["title": "Login fails", "team": "ENG", "priority": 2, "draft": true,
                                "labels": ["bug", "safari"], "teamId": "00000000-0000-4000-8000-00000000ea01"])
        #expect(plain.fixedFindings == 0 && plain.fixedLinks.isEmpty)
        #expect(plain.isClean)
        // A bound action's fixed values are its user's own: the binding's
        // sanitising never reads them.
        #expect(ActSanitiser.sanitise(comment.values, binding: comment.binding, sentSelection: "", typedPrompt: "")
            .report.isClean)
    }

    /// Anything a fixed value holds keeps a report from being clean.
    @Test func aFixedFindingIsNeverClean() {
        #expect(ActSanitiserReport().isClean)
        #expect(!ActSanitiserReport(fixedFindings: 1).isClean)
        #expect(!ActSanitiserReport(fixedLinks: ["https://a.example"]).isClean)
    }

    @Test func addressesInText() {
        #expect(ActProposal.addresses(in: "mail bob@example.com or see https://x.example/p?q=1, then www.a.io")
            == ["bob@example.com", "https://x.example/p?q=1", "www.a.io"])
        #expect(ActProposal.addresses(in: "plain words, ENG-12 and @here").isEmpty)
        #expect(ActProposal.addresses(in: "https://a.example/b@c.example").count == 1, "an address inside a URL is the URL's")
        #expect(ActProposal.addresses(in: "x.io x.io") == ["x.io"], "each once")
    }
}
