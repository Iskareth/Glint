//  CodexActMapTests.swift — every row of CodexActSession+Map.swift: X0's
//  Codex-shaped values in the seam's words, in one place. Two rules hold
//  across them: only XA-6's evidence maps to a violation that trips the
//  breaker, and no must-stop does.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex act session: the map")
struct CodexActMapTests {
    typealias Session = CodexActSession

    @Test("XA-6's two verdicts are the two violations that trip; every may-have-happened does not")
    func evidence() {
        #expect(Session.violation(for: CodexActEvidence.breaker(.progressWithoutAllow)) == .progressWithoutAllow)
        #expect(Session.violation(for: CodexActEvidence.breaker(.ranWithoutApproval)) == .ranWithoutApproval)
        #expect(Session.violation(for: .breaker(.progressWithoutAllow)).tripsBreaker)
        #expect(Session.violation(for: .breaker(.ranWithoutApproval)).tripsBreaker)
        let expected: [CodexActEvidence.MayHaveHappened: ActViolation] = [
            .argumentsDiffer: .endedAfterAllow("argumentsDiffer"),
            .cancelledUnclean: .endedAfterAllow("cancelledUnclean"),
            .allowedWithoutEnd: .endedAfterAllow("allowedWithoutEnd"),
            .endedUnclearly: .unansweredCall,
        ]
        for reason in CodexActEvidence.MayHaveHappened.allCases {
            for connection in [nil, "Linear"] {
                let violation = Session.violation(for: .mayHaveHappened(reason, connection: connection))
                #expect(violation == expected[reason], "\(reason)")
                #expect(!violation.tripsBreaker, "D8: \(reason) never trips")
                // Not one ChatGPT's breaker guard would trip on either.
                #expect(violation.breakerReason == nil, "\(reason)")
            }
        }
        #expect(Session.ending(for: .breaker(.ranWithoutApproval)) == .mayHaveHappened(.ranWithoutApproval))
    }

    @Test("read mode's stops refuse in Glint's words")
    func stops() {
        #expect(Session.refusal(for: CodexStop.cliChanged("x")) == .cliChanged)
        #expect(Session.refusal(for: CodexStop.toolInAnswer("x")) == .cliChanged)
        #expect(Session.refusal(for: CodexStop.unknownItem("x")) == .cliChanged)
        #expect(Session.refusal(for: CodexStop.safety("not signed in")) == .unexpectedSetup("not signed in"))
        #expect(Session.refusal(for: CodexStop.managed("policy")) == .unexpectedSetup("policy"))
    }

    @Test("every must-stop refuses, none as breaker evidence")
    func mustStops() {
        let expected: [CodexActMustStop: ActRefusal] = [
            .connectorlessTool: .cliChanged, .noAppContext: .cliChanged, .configChanged: .cliChanged,
            .approvalLabelsMissing: .unexpectedRequest("approval labels"), .unknownItem: .protocolDrift("unknownItem"),
        ]
        for reason in CodexActMustStop.allCases {
            #expect(Session.refusal(for: reason) == expected[reason], "\(reason)")
            #expect(Session.refusal(for: reason) != .breakerTripped)
        }
    }

    @Test("gates: a file and a path turn the call down; a tool not listed and a second link end the act")
    func gates() {
        #expect(Session.refusal(for: CodexActGateRefusal.fileFromMac) == .fileFromMac)
        for form in CodexActPathForm.allCases {
            #expect(Session.refusal(for: CodexActGateRefusal.pathValue(form)) == .fileFromMac)
            #expect(!Session.endsTheAct(.pathValue(form)))
        }
        #expect(!Session.endsTheAct(.fileFromMac))
        #expect(Session.refusal(for: CodexActGateRefusal.notInCatalogue)
            == .unexpectedSetup("a tool the act's start did not list"))
        #expect(Session.refusal(for: CodexActGateRefusal.secondLink)
            == .unexpectedSetup("a second link for one connection"))
        #expect(Session.endsTheAct(.notInCatalogue) && Session.endsTheAct(.secondLink))
    }

    @Test("the card's shape: managed on a workspace, measured only for 708's exact keys, else the card")
    func requestShape() {
        let keys = CodexActWire.Approval.requestKeys
        #expect(Session.requestShape(plan: .workspace, requestKeys: keys, measured: keys)
            == .managedPolicy(reason: nil))
        #expect(Session.requestShape(plan: .personal, requestKeys: keys, measured: keys) == .measured)
        #expect(Session.requestShape(plan: .personal, requestKeys: keys.union(["more"]), measured: keys)
            == .showCard(reason: ""))
        #expect(Session.requestShape(plan: .personal, requestKeys: keys, measured: nil) == .showCard(reason: ""))
        // D5, the fit: 708 recorded exactly the schema's six keys, so on a
        // personal plan they are measured — and only exactly they are.
        #expect(CodexActWire.Measured.requestKeys == keys)
        #expect(Session.requestShape(plan: .personal, requestKeys: keys) == .measured)
        #expect(Session.requestShape(plan: .workspace, requestKeys: keys) == .managedPolicy(reason: nil))
        #expect(Session.requestShape(plan: .personal, requestKeys: keys.union(["more"])) == .showCard(reason: ""))
        #expect(Session.requestShape(plan: .personal, requestKeys: keys.subtracting(["autoResolutionMs"]))
            == .showCard(reason: ""))
        #expect(Session.requestShape(plan: .personal, requestKeys: []) == .showCard(reason: ""))
        // I3: a workspace's shape answers no stored rule.
        #expect(ActRules.autoVerdict(of: Session.requestShape(plan: .workspace, requestKeys: keys, measured: keys))
            == .managedPolicy(reason: nil))
    }

    @Test("discovery lists connections by name, tools sorted, none bindable")
    func discovered() {
        func tool(_ name: String, _ connection: String) -> CodexActCatalogue.Tool {
            CodexActCatalogue.Tool(name: name, connection: connection, readOnlyHint: nil, destructiveHint: nil,
                                   inputKeys: [], fileParams: [])
        }
        let catalogue = CodexActCatalogue(
            tools: ["b": tool("b", "Linear"), "a": tool("a", "Linear"), "s": tool("s", "Slack")],
            resources: 0, resourceTemplates: 0, toolListMetaDigest: nil
        )
        #expect(Session.discovered(catalogue) == [
            DiscoveredServer(name: "Linear", status: "connected", tools: ["a", "b"], bindable: false),
            DiscoveredServer(name: "Slack", status: "connected", tools: ["s"], bindable: false),
        ])
    }

    @Test("a turn's end: completed and interrupted answer, failed is an error without Codex's words")
    func turnEnd() {
        #expect(Session.turnEnd(status: "completed", stoppedAtBound: false) == .answered)
        #expect(Session.turnEnd(status: "interrupted", stoppedAtBound: false) == .answered)
        #expect(Session.turnEnd(status: "failed", stoppedAtBound: false) == .error(nil))
        #expect(Session.turnEnd(status: nil, stoppedAtBound: false) == .error(nil))
        #expect(Session.turnEnd(status: "interrupted", stoppedAtBound: true) == .maxTurns)
    }

    @Test("a reply is its text contents, inert, never quoted past 50,000 characters")
    func reply() {
        let two: JSONValue = ["content": [["type": "text", "text": "a"], ["type": "image", "data": "x"],
                                          ["type": "text", "text": "b"]]]
        #expect(Session.reply(of: two) == ("a\nb", false))
        #expect(Session.reply(of: nil) == (nil, false))
        #expect(Session.reply(of: ["content": []]) == (nil, false))
        let long: JSONValue = ["content": [["type": "text", "text": .string(String(repeating: "x", count: 50001))]]]
        #expect(Session.reply(of: long) == (nil, true))
        let edge: JSONValue = ["content": [["type": "text", "text": .string(String(repeating: "x", count: 50000))]]]
        #expect(Session.reply(of: edge).tooLong == false)
    }
}
