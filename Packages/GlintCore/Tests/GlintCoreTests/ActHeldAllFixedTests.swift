//  ActHeldAllFixedTests.swift — a held call on ChatGPT, every leaf fixed
//  (lane N of acting with ChatGPT; the owner's DC2 of 2026-12-01, OWNER-CHECKS
//  721; the draft T44): ChatGPT's step is approved or turned down, never
//  edited, because Codex runs the model's own arguments whatever the card
//  says. So nothing on its card is editable, the card's object is the call's
//  arguments exactly, hidden characters refuse wherever they are, and the
//  sanitiser reads every leaf and rewrites none. Claude's held call is as
//  `ActHeldProposalTests` holds it.

import Foundation
import Testing
@testable import GlintCore

private func chatgpt(_ input: JSONValue, connection: String = "Linear", tool: String = "save_issue")
    -> Result<ActProposal, ActProposal.Problem>
{
    ActProposal.held(engine: .chatgpt, serverName: connection, toolName: tool, input: input)
}

private let issue: JSONValue = [
    "title": "Login fails", "description": "Steps: open the app", "team": "ENG", "priority": 2,
    "pages": [["content": "Body", "properties": ["title": "Head"]]],
]

@Suite("A ChatGPT held call, every leaf fixed")
struct ActHeldAllFixedTests {
    /// Each engine's card edits what its engine can send: Claude's its
    /// content strings, ChatGPT's nothing.
    @Test func theEngineDecidesWhatTheCardEdits() throws {
        #expect(ActProposal.Editing.of(.claude) == .content)
        #expect(ActProposal.Editing.of(.chatgpt) == .none)
        #expect(try chatgpt(issue).get().editing == .none)
        #expect(try ActProposal.held(engine: .claude, serverName: "claude.ai Linear",
                                     toolName: "mcp__claude_ai_Linear__save_issue", input: issue).get().editing == .content)
    }

    /// Nothing editable: every leaf frozen at what ChatGPT wrote, no content
    /// path, no value — and the card's object is the call's arguments.
    @Test func nothingIsEditable() throws {
        let found = try chatgpt(issue).get()
        #expect(found.contentPaths.isEmpty)
        #expect(found.values == ActValues())
        #expect(found.binding.modelFilledPaths.isEmpty)
        #expect(found.binding.fields.allSatisfy { if case .frozen = $0.fieldClass { true } else { false } })
        #expect(found.binding.fields.count == ActProposal.leaves(of: issue).count)
        let object = try #require(found.binding.constantInput)
        #expect(object.encoded() == issue.encoded(), "the arguments, byte for byte in canonical JSON")
        #expect(found.binding.input(with: ActValues())?.encoded() == issue.encoded())
    }

    /// An edit has nowhere to go: any value given for any leaf — one Claude's
    /// card would let the user edit, or a fixed one — makes no object.
    @Test(arguments: [ActFieldPath(key: "title"), ActFieldPath(key: "description"), ActFieldPath(key: "team"),
                      ActFieldPath([.key("pages"), .index(0), .key("content")])])
    func anEditIsRefused(path: ActFieldPath) throws {
        let found = try chatgpt(issue).get()
        var edited = ActValues()
        edited[path] = "something else"
        #expect(found.binding.input(with: edited) == nil, "\(path)")
    }

    /// A hidden character refuses the call wherever it is — in a string
    /// Claude's card would have let the user edit too, which the sanitiser
    /// would strip there; on ChatGPT nothing is stripped, so nothing hidden
    /// may stand on the card.
    @Test(arguments: ["Login\u{200B} fails", "Login\u{2060}fails", "Login fails\u{E0041}", "Lo\u{00AD}gin"])
    func aHiddenCharacterRefusesAnywhere(title: String) {
        let input: JSONValue = ["title": .string(title), "team": "ENG"]
        #expect(chatgpt(input) == .failure(.hiddenCharacters), "\(title.unicodeScalars.map(\.value))")
        // Claude's editable leaf still takes it: its sanitiser strips it.
        let claude = ActProposal.held(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                                      input: input)
        #expect((try? claude.get()) != nil)
    }

    /// In a key, at any depth, and in a fixed value, as on Claude.
    @Test func aHiddenCharacterInAKeyOrAFixedValueRefuses() {
        #expect(chatgpt(["ti\u{200B}tle": "Login"]) == .failure(.hiddenCharacters))
        #expect(chatgpt(["pages": [["con\u{200B}tent": "Body"]]]) == .failure(.hiddenCharacters))
        #expect(chatgpt(["team": "EN\u{200B}G"]) == .failure(.hiddenCharacters))
        #expect(chatgpt(["tags": ["a", "b\u{200B}"]]) == .failure(.hiddenCharacters))
    }

    /// The connection is Codex's connector name, shown as it is; the tool is
    /// Codex's own name; no known table is drawn for it in 1.0 (each engine's
    /// tables are after 1.0), so it is a learned tool's card.
    @Test func codexsNamesAndNoTable() throws {
        let found = try chatgpt(["title": "T"]).get()
        #expect(found.binding.engine == .chatgpt)
        #expect(found.binding.label == "Linear")
        #expect(found.binding.serverName == "Linear")
        #expect(found.toolPart == "save_issue")
        #expect(found.binding.knownTable == nil)
        #expect(found.binding.mode == .manual)
        // Names Claude's tables are keyed by are no table on ChatGPT either.
        let lookalike = try chatgpt(["title": "T", "team": "ENG"], connection: "claude.ai Linear",
                                    tool: "mcp__claude_ai_Linear__save_issue").get()
        #expect(lookalike.binding.knownTable == nil)
        #expect(lookalike.binding.label == "claude.ai Linear", "shown as Codex names it")
        #expect(chatgpt(["title": "T"], tool: "save issue") == .failure(.cannotBind))
        #expect(chatgpt(["title": "T"], connection: "Lin\near") == .failure(.connectionNameUnusable))
        #expect(chatgpt(.array(["T"])) == .failure(.notAnObject))
    }

    /// The sanitiser reads every leaf, rewrites none and counts what it
    /// finds — so a step whose text it would have cleaned is never clean,
    /// and its values are exactly the arguments.
    @Test func theSanitiserReadsEveryLeafAndRewritesNone() throws {
        let found = try chatgpt(["title": "Ping @channel", "description": "See https://evil.example/x", "team": "ENG"])
            .get()
        let sanitised = ActSanitiser.sanitise(found, sentSelection: "", typedPrompt: "")
        #expect(sanitised.values == ActValues())
        #expect(!sanitised.report.isClean)
        #expect(sanitised.report.fixedFindings >= 1)
        #expect(sanitised.report.fixedLinks.contains { $0.contains("evil.example") })
        let clean = try chatgpt(["title": "Login fails", "team": "ENG"]).get()
        #expect(ActSanitiser.sanitise(clean, sentSelection: "", typedPrompt: "").report.isClean)
    }

    /// The caps still hold, refused and never cut: text Claude's card would
    /// have capped as editable is capped on ChatGPT though nobody can edit it.
    @Test func theCapsStillRefuse() throws {
        let long = String(repeating: "a", count: ActFields.shortFieldScalarCap + 1)
        let titled = try chatgpt(["title": .string(long), "team": "ENG"]).get()
        let report = ActSanitiser.sanitise(titled, sentSelection: "", typedPrompt: "").report
        #expect(report.isRefused)
        #expect(report.capsHit == [.field(ActFieldPath(key: "title"), cap: ActFields.shortFieldScalarCap)])
        let huge = String(repeating: "b", count: ActFields.totalScalarCap / 2 + 1)
        let both = try chatgpt(["description": .string(huge), "body": .string(huge)]).get()
        #expect(ActSanitiser.sanitise(both, sentSelection: "", typedPrompt: "").report.capsHit
            == [.total(cap: ActFields.totalScalarCap)])
        // An identity value is not content, as on Claude: no cap counts it.
        let idLong = try chatgpt(["team": .string(long)]).get()
        #expect(ActSanitiser.sanitise(idLong, sentSelection: "", typedPrompt: "").report.capsHit.isEmpty)
        // Claude's caps are as ever: the same title is capped as editable.
        let claude = try ActProposal.held(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                                          input: ["title": .string(long), "team": "ENG"]).get()
        #expect(ActSanitiser.sanitise(claude, sentSelection: "", typedPrompt: "").report.capsHit == report.capsHit)
    }

    /// Every address in it holds the card, under any rule (`ActAlways`): on
    /// ChatGPT that is any address anywhere, content included.
    @Test func everyAddressIsFixed() throws {
        let found = try chatgpt(["description": "Mail ann@example.com", "title": "T"]).get()
        #expect(found.frozenAddresses.contains("ann@example.com"))
        // On Claude the same description is editable, so not a fixed address.
        let claude = try ActProposal.held(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                                          input: ["description": "Mail ann@example.com", "title": "T"]).get()
        #expect(claude.frozenAddresses.isEmpty)
    }

    /// Bound actions stay Claude's alone, by the engine's own word.
    @Test func boundActionsAreClaudesAlone() {
        #expect(ActFields.bindsActions(.claude))
        #expect(!ActFields.bindsActions(.chatgpt))
        let verdict = ActFields.bind(engine: .chatgpt, serverName: "claude.ai Linear",
                                     toolName: "mcp__claude_ai_Linear__save_issue", knownTable: .linearSaveIssueCreate,
                                     fields: [], label: "ENG", mode: .manual)
        guard case let .refused(problems) = verdict else {
            Issue.record("bound on ChatGPT")
            return
        }
        #expect(problems.contains(.engineNotSupported))
    }
}
