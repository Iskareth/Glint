//  ActPerEngineSeamTests.swift — what the popover keys per engine (lane N of
//  acting with ChatGPT, 2026-12-01): the residue, the Connect card's page and
//  directory, and the card for a ChatGPT step, which can be approved or turned
//  down and never edited (the owner's DC2 of 2026-12-01). Claude's are as
//  they were, word for word.

import Foundation
import GlintCore
@testable import GlintUI
import Testing

/// The repository root: `Packages/GlintUI/Tests/GlintUITests/<this>`.
private let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

@Suite("What the popover keys per engine")
struct ActPerEngineSeamTests {
    /// Claude's residue is the one Settings shows; ChatGPT's is none until
    /// the threat model holds its sentences.
    @Test func theResidueIsEachEngines() {
        #expect(Copy.Act.Connections.residue(for: .claude) == Copy.Act.Connections.residue)
        #expect(Copy.Act.Connections.residue(for: .chatgpt) == nil)
    }

    /// Claude's Connect page is App's constant, byte for byte; ChatGPT has no
    /// page, no directory and no card in 1.0.
    @Test func theConnectCardIsClaudesAlone() throws {
        let page = try #require(ConnectorDirectory.connectorsPage(for: .claude))
        let wiring = try String(contentsOf: repositoryRoot.appending(path: "App/Wiring/ActWiring+Connections.swift"),
                                encoding: .utf8)
        #expect(wiring.contains("private static let connectorsPage = \"\(page)\""))
        #expect(ConnectorDirectory.services(for: .claude) == ConnectorDirectory.services)
        #expect(ConnectorDirectory.offersConnect(.claude))
        #expect(ConnectorDirectory.connectorsPage(for: .chatgpt) == nil)
        #expect(ConnectorDirectory.services(for: .chatgpt).isEmpty)
        #expect(!ConnectorDirectory.offersConnect(.chatgpt))
    }

    /// The route is decision 266's as before: Claude's card on a fresh
    /// listing, nothing with ChatGPT selected.
    @Test func theRouteIsUnchanged() {
        let linear = [ActConnection(name: "claude.ai Linear", status: "connected",
                                    tools: ["mcp__claude_ai_Linear__save_issue"])]
        #expect(ActRoute.routable(linear, selected: .claude, listingIsFresh: true)
            == ActRoute.Routable(connections: linear, offersConnect: true))
        #expect(ActRoute.routable(linear, selected: .claude, listingIsFresh: false)
            == ActRoute.Routable(connections: linear, offersConnect: false))
        #expect(ActRoute.routable(linear, selected: .chatgpt, listingIsFresh: true) == .nothing)
    }

    /// Every engine's request reaches the card in the same three words.
    @Test func theRequestShapeIsEveryEngines() {
        let shape: ActAuto.RequestShape = ActRequestShape.showCard(reason: "asked elsewhere")
        #expect(shape == .showCard(reason: "asked elsewhere"))
        #expect(ActAuto.RequestShape.measured == ActRequestShape.measured)
    }

    /// App decides a held call's rule in one place, from the call's own
    /// engine's rules and by the names it came with (`ActToolRuleSet
    /// .rule(engine:connection:tool:)`, Ask for names that make no ref) — and
    /// that rule is the one `ActAlways` is told. The flat Claude-only lookup is
    /// in no App file: fed a ChatGPT call whose tool is literally a Claude
    /// full name, it would answer Claude's Always allow (the lane N review's
    /// important 3).
    @Test func appDecidesAHeldCallsRuleByItsOwnEngine() throws {
        let path = "App/Wiring/ActWiring+Conversation.swift"
        let lines = codeLines(of: try String(contentsOf: repositoryRoot.appending(path: path), encoding: .utf8))
        #expect(lines.count > 100, "\(path) was not read")
        let start = try #require(lines.firstIndex { $0.contains("private func sanitisedHold(") })
        let held = Array(lines[start...])
        let engine = held.firstIndex { $0.contains("let engine = proposal.binding.engine") }
        let rules = held.firstIndex {
            $0.contains("let rules = toolRules?.rules(engine) ?? ActToolRuleSet.byDefault(engine)")
        }
        let rule = held.firstIndex {
            $0.contains("let rule = rules.rule(engine: engine, connection: proposal.binding.serverName, "
                + "tool: proposal.binding.toolName)")
        }
        let facts = held.firstIndex { $0.contains("ActAlways.Facts(") }
        let told = held.firstIndex { $0.contains("rule: rule, askedByGlint: ready.askedByGlint") }
        #expect(engine != nil && rules != nil && rule != nil && facts != nil && told != nil, "\(held.prefix(20))")
        if let engine, let rules, let rule, let facts, let told {
            #expect(engine < rules && rules < rule && rule < facts && facts <= told)
        }
        #expect(lines.filter { $0.contains("let rule =") }.count == 1,
                "the held call's rule is decided in one place")
        let app = repositoryRoot.appending(path: "App")
        let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        #expect(files.count > 20)
        for file in files {
            let code = codeLines(of: try String(contentsOf: file, encoding: .utf8))
            #expect(!code.contains { $0.contains("ActToolRules.rule(for:") }, "\(file.lastPathComponent)")
        }
    }

    /// ChatGPT's step on the card: every field fixed, none editable, its
    /// values nothing — so ⌘⏎ can only send the call's own arguments.
    @Test func aChatGPTStepHasNoEditableField() throws {
        let input: JSONValue = ["title": "Login fails", "description": "Steps", "team": "ENG"]
        let proposal = try ActProposal.held(engine: .chatgpt, serverName: "Linear", toolName: "save_issue",
                                            input: input).get()
        let sanitised = ActSanitiser.sanitise(proposal, sentSelection: "", typedPrompt: "")
        let card = ActCardModel.held(id: "approval-7", toolUseID: "item-7", binding: proposal.binding,
                                     sanitised: sanitised, connection: proposal.binding.label,
                                     toolPart: proposal.toolPart, shape: .measured, askedByGlint: true)
        #expect(card.fields.count == 3)
        #expect(card.fields.allSatisfy { $0.fieldClass != .modelFilled })
        #expect(card.values == ActValues())
        #expect(proposal.binding.input(with: card.values)?.encoded() == input.encoded())
        // Claude's same call keeps its editable strings.
        let claude = try ActProposal.held(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                                          input: input).get()
        let claudeCard = ActCardModel.held(id: "r1", toolUseID: "t1", binding: claude.binding,
                                           sanitised: ActSanitiser.sanitise(claude, sentSelection: "", typedPrompt: ""),
                                           connection: claude.binding.label, toolPart: claude.toolPart,
                                           shape: .measured, askedByGlint: true)
        #expect(claudeCard.fields.filter { $0.fieldClass == .modelFilled }.map(\.name).count == 2)
    }
}
