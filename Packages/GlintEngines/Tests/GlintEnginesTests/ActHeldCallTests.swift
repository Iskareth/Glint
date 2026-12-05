//  ActHeldCallTests.swift — a held call in no engine's words (lane N of acting
//  with ChatGPT, 2026-12-01; the act design's §3): Claude's mapping into it is
//  byte for byte what the session and App already make of a `can_use_tool`,
//  and the input half of the gate reads each engine's call as its own card —
//  ChatGPT's with every leaf fixed.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private let linear = "claude.ai Linear"
private let saveIssue = "mcp__claude_ai_Linear__save_issue"
private let issue: JSONValue = ["title": "Login fails", "description": "Steps", "team": "ENG"]

/// A `can_use_tool` in the measured shape of Glint's own ask — or not.
private func request(keys: Set<String> = ActRules.measuredRequestKeys,
                     reason: [String: JSONValue] = ActRules.measuredOwnAskReason, requestID: String? = "r1",
                     toolUseID: String? = "t1", input: JSONValue? = issue) -> PermissionRequest
{
    PermissionRequest(requestID: requestID, toolName: saveIssue, toolUseID: toolUseID, serverName: linear,
                      serverSource: "claudeai", input: input, keys: keys, reasonFields: reason)
}

private func chatGPTCall(input: JSONValue = issue, shape: ActRequestShape = .measured, asked: Bool = true)
    -> ActHeldCall
{
    ActHeldCall(engine: .chatgpt, requestID: "approval-7", itemID: "item-7", connection: "Linear", tool: "save_issue",
                input: input, askedByGlint: asked, requestShape: shape)
}

private let verdicts: [ActRules.AutoVerdict] = [
    .mayAllow, .showCard(reason: "an organisation asked"), .managedPolicy(reason: nil),
    .managedPolicy(reason: "managed"),
]

@Suite("A held call in no engine's words")
struct ActHeldCallTests {
    /// Claude's verdicts map to the neutral shapes one for one — only
    /// `.mayAllow` to `.measured` — and back.
    @Test func claudesShapesAreItsVerdictsOneForOne() {
        #expect(ActRules.requestShape(.mayAllow) == .measured)
        #expect(ActRules.requestShape(.showCard(reason: "r")) == .showCard(reason: "r"))
        #expect(ActRules.requestShape(.managedPolicy(reason: nil)) == .managedPolicy(reason: nil))
        #expect(ActRules.requestShape(.managedPolicy(reason: "r")) == .managedPolicy(reason: "r"))
        for verdict in verdicts {
            #expect(ActRules.autoVerdict(of: ActRules.requestShape(verdict)) == verdict, "\(verdict)")
            #expect((ActRules.requestShape(verdict) == .measured) == (verdict == .mayAllow), "\(verdict)")
        }
    }

    /// App's own mapping (`ActWiring.shape`, which the card and Always allow
    /// read today) says the same, case for case: the neutral shape is not a
    /// second opinion.
    @Test func appsMappingIsTheSame() throws {
        let root = LocalCaptures.repositoryRoot
        let wiring = try String(contentsOf: root.appending(path: "App/Wiring/ActWiring.swift"), encoding: .utf8)
        let ours = try String(contentsOf: root.appending(path: "Packages/GlintEngines/Sources/GlintEngines/Act/ActHeldCall.swift"),
                              encoding: .utf8)
        func cases(after head: String, in text: String) -> [String] {
            let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            guard let start = lines.firstIndex(where: { $0.hasPrefix(head) }) else { return [] }
            return Array(lines[(start + 1)...].prefix { $0 != "}" }.filter { $0.hasPrefix("case ") })
        }
        let app = cases(after: "static func shape(_ verdict: ActRules.AutoVerdict) -> ActAuto.RequestShape {", in: wiring)
        let neutral = cases(after: "public static func requestShape(_ verdict: AutoVerdict) -> ActRequestShape {", in: ours)
        #expect(app.count == 3, "\(app)")
        #expect(app == neutral)
    }

    /// Claude's adapter reads a `can_use_tool` as the session's Ready does:
    /// its ids, server, tool and input as written, and its shape from the
    /// same verdict.
    @Test(arguments: [false, true])
    func claudesAdapterIsTheSessionsReading(managed: Bool) throws {
        let shapes: [(PermissionRequest, String)] = [
            (request(), "measured"),
            (request(keys: ActRules.measuredRequestKeys.union(["permission_suggestions"])), "a key more"),
            (request(reason: ["decision_reason": "Your organisation asks", "decision_reason_type": "rule"]), "a reason"),
        ]
        for (incoming, name) in shapes {
            let call = try #require(ActHeldCall.claude(incoming, askedByGlint: true, managedPolicyPresent: managed))
            #expect(call == ActHeldCall(engine: .claude, requestID: "r1", itemID: "t1", connection: linear, tool: saveIssue,
                                        input: issue, askedByGlint: true,
                                        requestShape: ActRules.requestShape(ActRules.autoVerdict(
                                            incoming, managedPolicyPresent: managed
                                        ))), "\(name)")
            let ready = ActReady(epoch: 1, requestID: "r1", toolUseID: "t1", requestKeys: incoming.keys,
                                 reasonFields: incoming.reasonFields,
                                 autoVerdict: ActRules.autoVerdict(incoming, managedPolicyPresent: managed),
                                 readyAt: .now)
            #expect(ready.requestShape == call.requestShape, "\(name)")
        }
        #expect(try #require(ActHeldCall.claude(request(), askedByGlint: true, managedPolicyPresent: false)).requestShape
            == .measured)
        #expect(try #require(ActHeldCall.claude(request(), askedByGlint: false, managedPolicyPresent: true)).requestShape
            == .managedPolicy(reason: nil))
        #expect(try #require(ActHeldCall.claude(request(), askedByGlint: false, managedPolicyPresent: false)).askedByGlint
            == false)
    }

    /// A request Glint cannot read makes no held call.
    @Test func anUnreadableRequestIsNone() {
        #expect(ActHeldCall.claude(request(requestID: nil), askedByGlint: true, managedPolicyPresent: false) == nil)
        #expect(ActHeldCall.claude(request(requestID: ""), askedByGlint: true, managedPolicyPresent: false) == nil)
        #expect(ActHeldCall.claude(request(toolUseID: nil), askedByGlint: true, managedPolicyPresent: false) == nil)
        #expect(ActHeldCall.claude(request(input: nil), askedByGlint: true, managedPolicyPresent: false) == nil)
    }

    /// Another engine's held call makes a Ready by its own ids, with its own
    /// shape — `autoVerdict` and `requestShape` agreeing — and no Claude
    /// request keys or reasons.
    @Test(arguments: [ActRequestShape.measured, .showCard(reason: "asked elsewhere"), .managedPolicy(reason: nil)])
    func aReadyFromAHeldCall(shape: ActRequestShape) throws {
        let call = chatGPTCall(shape: shape, asked: false)
        guard case let .proposal(proposal) = ActRules.heldInput(call) else {
            Issue.record("not held")
            return
        }
        let ready = ActReady(epoch: 4, held: call, readyAt: .now, proposal: proposal)
        #expect(ready.epoch == 4)
        #expect(ready.requestID == "approval-7")
        #expect(ready.toolUseID == "item-7")
        #expect(ready.requestShape == shape)
        #expect(ActRules.requestShape(ready.autoVerdict) == shape)
        #expect(!ready.askedByGlint)
        #expect(ready.requestKeys.isEmpty)
        #expect(ready.reasonFields.isEmpty)
        #expect(ready.proposal == proposal)
    }

    /// ChatGPT's call is held with every leaf fixed: the card's object is the
    /// item's arguments, and nothing on it is editable.
    @Test func chatGPTsInputIsHeldEveryLeafFixed() throws {
        guard case let .proposal(proposal) = ActRules.heldInput(chatGPTCall()) else {
            Issue.record("not held")
            return
        }
        #expect(proposal.binding.engine == .chatgpt)
        #expect(proposal.editing == .none)
        #expect(proposal.contentPaths.isEmpty)
        #expect(proposal.binding.modelFilledPaths.isEmpty)
        #expect(proposal.binding.constantInput?.encoded() == issue.encoded())
        #expect(proposal.toolPart == "save_issue")
        #expect(proposal.binding.label == "Linear")
        #expect(chatGPTCall().ref == ActToolRef(engine: .chatgpt, connection: "Linear", tool: "save_issue"))
    }

    /// The input half refuses what every engine's card cannot show, with the
    /// words Claude's gate has always sent; a hidden character anywhere on
    /// ChatGPT, since nothing there is stripped.
    @Test func theInputHalfRefusesAsClaudesGateDoes() {
        #expect(ActRules.heldInput(chatGPTCall(input: ["title": "Login\u{200B} fails"]))
            == .refuse(.inputRejected("hidden"), message: ActRules.hiddenMessage))
        #expect(ActRules.heldInput(chatGPTCall(input: ["te\u{200B}am": "ENG"]))
            == .refuse(.inputRejected("hidden"), message: ActRules.hiddenMessage))
        #expect(ActRules.heldInput(chatGPTCall(input: .array(["x"])))
            == .refuse(.deviation, message: ActRules.deviationMessage))
        #expect(ActRules.heldInput(chatGPTCall(input: "text"))
            == .refuse(.deviation, message: ActRules.deviationMessage))
        let unnamed = ActHeldCall(engine: .chatgpt, requestID: "a", itemID: "i", connection: "Linear", tool: "save issue",
                                  input: issue, askedByGlint: true, requestShape: .measured)
        #expect(unnamed.ref == nil)
        #expect(ActRules.heldInput(unnamed) == .refuse(.deviation, message: ActRules.deviationMessage))
    }

    /// Claude's call reads as it always has: the conversation gate holds the
    /// proposal the input half makes — editable strings, the team fixed.
    @Test func claudesGateHoldsWhatTheInputHalfMakes() throws {
        let scope = try ActConversationScope(servers: [linear], allowed: [], asked: [saveIssue], never: [],
                                             otherServers: [])
        let call = try #require(ActHeldCall.claude(request(), askedByGlint: true, managedPolicyPresent: false))
        guard case let .hold(_, held, askedByGlint) = ActRules.conversationGate(request(), scope: scope),
              case let .proposal(read) = ActRules.heldInput(call)
        else {
            Issue.record("not held")
            return
        }
        #expect(held == read)
        #expect(askedByGlint)
        #expect(read == (try ActProposal.held(serverName: linear, toolName: saveIssue, input: issue).get()))
        #expect(read.editing == .content)
        #expect(read.contentPaths == [ActFieldPath(key: "description"), ActFieldPath(key: "title")])
        // A hidden character in an editable leaf is the sanitiser's on Claude.
        let hidden = request(input: ["title": "Login\u{200B} fails", "team": "ENG"])
        guard case .hold = ActRules.conversationGate(hidden, scope: scope) else {
            Issue.record("Claude's editable leaf refused a hidden character")
            return
        }
    }
}
