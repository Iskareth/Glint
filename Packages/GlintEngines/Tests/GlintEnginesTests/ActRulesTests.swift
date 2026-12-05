//  ActRulesTests.swift — the host gate, the answer, the card's values, the
//  commit and auto's share of its guard (M8 §0, §0.5, §0.6).
//
//  Named as the act-mode threat-model review suggested where it named them
//  (S3, S7, S9, S10, P2). The auto tests pin the guard to L4's measurement
//  (2026-10-26, ENGINES §4e): auto goes on exactly the shape of Glint's own
//  ask rule, and never with a managed policy on the Mac (S19).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("The act gate and its rules")
struct ActRulesTests {
    static let target = ActTestTargets.linear()

    static func request(_ edit: ((inout [String: Any]) -> Void)? = nil,
                        line: String = ActWireFixtures.permissionRequest[0]) -> PermissionRequest?
    {
        guard var object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              var inner = object["request"] as? [String: Any]
        else { return nil }
        edit?(&inner)
        object["request"] = inner
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              case let .permissionRequest(request)? = parseAll([String(decoding: data, as: UTF8.self)]).first
        else { return nil }
        return request
    }

    static func gate(_ edit: ((inout [String: Any]) -> Void)? = nil, isFirst: Bool = true) -> ActRules.Gate? {
        request(edit).map { ActRules.check($0, target: target, isFirst: isFirst) }
    }

    // MARK: The gate

    @Test func theBoundCallHolds() {
        #expect(Self.gate() == .hold)
    }

    /// S7, P3: the model's input must be the act message's constant, byte for
    /// byte — a deviation is refused, never corrected.
    @Test func deviationFromPlaceholderRefuses() {
        #expect(Self.gate { $0["input"] = ["description": "description", "team": "ENG", "title": "Ship it"] }
            == .deny(.deviation))
        #expect(Self.gate { $0["input"] = ["description": "description", "team": "OPS", "title": "title"] }
            == .deny(.deviation))
        #expect(Self.gate { $0["input"] = ["description": "description", "team": "ENG ", "title": "title"] }
            == .deny(.deviation))
        // An input that is not there at all is a routing shape Glint has not
        // seen (CA-10); one that is there and is not the constant deviates.
        #expect(Self.gate { $0.removeValue(forKey: "input") } == .deny(.cliShape("a can_use_tool with no input")))
        #expect(Self.gate { $0["input"] = "description" } == .deny(.deviation))
    }

    @Test func extraModelKeyRefuses() {
        #expect(Self.gate { $0["input"] = ["description": "description", "team": "ENG", "title": "title",
                                           "assignee": "me"] } == .deny(.deviation))
        #expect(Self.gate { $0["input"] = ["description": "description", "title": "title"] } == .deny(.deviation))
    }

    /// The comparison is of bytes, not of Swift's canonically equivalent
    /// strings: a decomposed "é" is not the precomposed one.
    @Test func theInputIsComparedByteForByte() {
        #expect(!ActRules.sameJSON(["t": "\u{E9}"], ["t": "e\u{301}"]))
        #expect(ActRules.sameJSON(["a": 1, "b": "x"], ["b": "x", "a": 1]))
        #expect(!ActRules.sameJSON(["a": 1], ["a": 1.0]))
    }

    @Test func wrongToolOrServerRefuses() {
        #expect(Self.gate { $0["tool_name"] = "mcp__claude_ai_Linear__save_comment" } == .deny(.wrongCall("another tool")))
        #expect(Self.gate { $0["mcp_server"] = ["name": "claude.ai Notion", "source": "claudeai"] }
            == .deny(.wrongCall("another server")))
    }

    /// CA-10: a routing field gone is a shape Glint has not seen — Claude
    /// Code changed, said in the changed words — never a call that differed;
    /// present and wrong, it is the gate's to judge. Mutation: any one guard
    /// of `ActRules.unreadable` removed turns its row red.
    @Test func aRoutingFieldGoneIsClaudeCodeChanging() {
        #expect(Self.gate { $0.removeValue(forKey: "tool_use_id") }
            == .deny(.cliShape("a can_use_tool with no tool use id")))
        #expect(Self.gate { $0["tool_use_id"] = "" } == .deny(.cliShape("a can_use_tool with no tool use id")))
        #expect(Self.gate { $0.removeValue(forKey: "tool_name") } == .deny(.cliShape("a can_use_tool with no tool name")))
        #expect(Self.gate { $0["tool_name"] = 7 } == .deny(.cliShape("a can_use_tool with no tool name")))
        #expect(Self.gate { $0["mcp_server"] = ["source": "claudeai"] }
            == .deny(.cliShape("a can_use_tool whose server carries no name or source")))
        #expect(Self.gate { $0["mcp_server"] = ["name": "claude.ai Linear"] }
            == .deny(.cliShape("a can_use_tool whose server carries no name or source")))
        #expect(Self.gate { $0["mcp_server"] = "claude.ai Linear" }
            == .deny(.cliShape("a can_use_tool whose server carries no name or source")))
        // No server named at all: a built-in's request, not an account
        // connector's.
        #expect(Self.gate { $0.removeValue(forKey: "mcp_server") } == .deny(.wrongCall("another server")))
        #expect(Self.request { $0.removeValue(forKey: "input") }.flatMap(ActRules.unreadable)?.isCLIChange == true)
        #expect(Self.request().flatMap(ActRules.unreadable) == nil)
    }

    /// Research §2.4 rule 2 (the review's suggested
    /// `ActGateTests.wrongSourceSameNameRefused`): a user's own server named
    /// like the connector is refused on its source.
    @Test func wrongSourceSameNameRefused() {
        #expect(Self.gate { $0["mcp_server"] = ["name": "claude.ai Linear", "source": "user"] }
            == .deny(.wrongCall("not an account connector")))
        #expect(Self.gate { $0["mcp_server"] = ["name": "claude.ai Linear", "source": 1] }
            == .deny(.cliShape("a can_use_tool whose server carries no name or source")))
    }

    @Test func onlyTheFirstRequestHolds() {
        #expect(Self.gate(isFirst: false) == .deny(.parallelCalls))
    }

    @Test func aRequestWithNoIDIsDrift() {
        guard let request = Self.request() else {
            Issue.record("no request")
            return
        }
        let unnamed = PermissionRequest(requestID: nil, toolName: request.toolName, toolUseID: request.toolUseID,
                                        serverName: request.serverName, serverSource: request.serverSource,
                                        input: request.input, keys: request.keys)
        #expect(ActRules.check(unnamed, target: Self.target, isFirst: true)
            == .deny(.cliShape("a can_use_tool with no request id")))
    }

    /// CA-10: an inbound request of a subtype Glint knows and never answers
    /// is a setup that differed; any other, or none, is Claude Code having
    /// changed — the changed words, never "didn't set up the action as Glint
    /// asked" (S2-9).
    @Test func anInboundRequestGlintHasNeverSeenIsClaudeCodeChanging() {
        #expect(ActRules.inboundRefusal(subtype: "hook_callback") == .unexpectedRequest("hook_callback"))
        #expect(ActRules.inboundRefusal(subtype: "mcp_message") == .unexpectedRequest("mcp_message"))
        for subtype in ["sampling", "can_use_tool_v2", "Hook_callback", "", nil] as [String?] {
            let refusal = ActRules.inboundRefusal(subtype: subtype)
            #expect(refusal == .cliShape("an inbound request of a kind Glint has never seen"), "\(subtype ?? "nil")")
            #expect(refusal.isCLIChange)
        }
        #expect(!ActRules.inboundRefusal(subtype: "hook_callback").isCLIChange)
    }

    // MARK: What Glint writes

    /// The review's `ActProcessTests.updatedPermissionsNeverSent`, at the
    /// encoder: the allow carries the card's complete object and nothing that
    /// could write a rule.
    @Test func updatedPermissionsNeverSent() throws {
        let values: JSONValue = ["description": "Fix it.", "team": "ENG", "title": "Ship it"]
        let line = try #require(ActRules.allow(requestID: "r-1", updatedInput: values))
        #expect(line.hasSuffix("\n"))
        let parsed = try #require(JSONValue(parsing: line))
        #expect(parsed == ["type": "control_response", "response": [
            "subtype": "success", "request_id": "r-1",
            "response": ["behavior": "allow", "updatedInput": values],
        ]])
        #expect(!line.contains("updatedPermissions"))
    }

    @Test func aDenyInterrupts() throws {
        let parsed = try #require(ActRules.deny(requestID: "r-1").flatMap { JSONValue(parsing: $0) })
        #expect(parsed["response"]?["response"] == ["behavior": "deny", "message": .string(ActRules.denyMessage),
                                                    "interrupt": true])
        #expect(parsed["response"]?["request_id"] == "r-1")
    }

    @Test func anElicitationIsDeclined() throws {
        let parsed = try #require(ActRules.declineElicitation(requestID: "e-1").flatMap { JSONValue(parsing: $0) })
        #expect(parsed["response"]?["response"] == ["action": "decline"])
    }

    // MARK: The card's values

    @Test func theCardsValuesFit() {
        #expect(ActRules.fit(["description": "Fix it.", "team": "ENG", "title": "Ship it"], target: Self.target) == nil)
    }

    @Test func aFrozenValueChangedIsRejected() {
        #expect(ActRules.fit(["description": "x", "team": "OPS", "title": "y"], target: Self.target)
            == .inputRejected("a frozen value differs"))
        #expect(ActRules.fit(["description": "x", "team": "ENG", "title": "y", "assignee": "me"], target: Self.target)
            == .inputRejected("a frozen value differs"))
        #expect(ActRules.fit(["description": "x", "title": "y"], target: Self.target)
            == .inputRejected("a frozen value differs"))
    }

    /// Every model-filled field is sent, as a string. `updatedInput`
    /// replaces the input wholesale (L4a), so a missing one would reach the
    /// vendor as no field at all: refused.
    @Test func everyModelFilledFieldIsAString() {
        #expect(ActRules.fit(["description": 3, "team": "ENG", "title": "y"], target: Self.target)
            == .inputRejected("description is not a string"))
        #expect(ActRules.fit(["team": "ENG", "title": "y"], target: Self.target)
            == .inputRejected("description is not a string"))
        #expect(ActRules.fit(["a"], target: Self.target) == .inputRejected("not an object"))
    }

    /// S13, P8: 20,000 scalars across every model-filled field, refused
    /// never cut.
    @Test func totalPayloadCap() {
        let half = String(repeating: "a", count: 10_000)
        #expect(ActRules.fit(["description": .string(half), "team": "ENG", "title": .string(half)], target: Self.target)
            == nil)
        #expect(ActRules.fit(["description": .string(half), "team": "ENG", "title": .string(half + "b")],
                             target: Self.target) == .inputRejected("over the cap"))
        // Scalars, not UTF-16 units: an emoji is one.
        let emoji = String(repeating: "\u{1F600}", count: 10_000)
        #expect(ActRules.fit(["description": .string(emoji), "team": "ENG", "title": .string(half)],
                             target: Self.target) == nil)
    }

    // MARK: The commit (S10)

    static let ready = ActReady(epoch: 3, requestID: "r-1", toolUseID: "t-1", requestKeys: [], reasonFields: [:],
                                autoVerdict: .mayAllow, readyAt: .now)
    static let values: JSONValue = ["description": "Fix it.", "team": "ENG", "title": "Ship it"]

    @Test func aCommitIsBoundToItsProcessRequestAndValues() throws {
        let token = try #require(ActRules.token(for: Self.ready, values: Self.values))
        #expect(ActRules.mayCommit(token, values: Self.values, epoch: 3, waiting: "r-1"))
    }

    @Test func staleEpochCommitIgnored() throws {
        let token = try #require(ActRules.token(for: Self.ready, values: Self.values))
        #expect(!ActRules.mayCommit(token, values: Self.values, epoch: 4, waiting: "r-1"))
    }

    @Test func anotherRequestsCommitIgnored() throws {
        let token = try #require(ActRules.token(for: Self.ready, values: Self.values))
        #expect(!ActRules.mayCommit(token, values: Self.values, epoch: 3, waiting: "r-2"))
        #expect(!ActRules.mayCommit(token, values: Self.values, epoch: 3, waiting: nil))
    }

    /// Values edited after the token was made are not what it commits.
    @Test func otherValuesThanTheTokensAreIgnored() throws {
        let token = try #require(ActRules.token(for: Self.ready, values: Self.values))
        let edited: JSONValue = ["description": "Fix it!", "team": "ENG", "title": "Ship it"]
        #expect(!ActRules.mayCommit(token, values: edited, epoch: 3, waiting: "r-1"))
    }

    @Test func preReadyCommitDropped() {
        let now = ContinuousClock.now
        let before = ActRules.CommitKey(downAt: now, isRepeat: false, hasMarkedText: false)
        #expect(!ActRules.keyMayCommit(before, readyAt: nil))
        #expect(!ActRules.keyMayCommit(before, readyAt: now))
        #expect(!ActRules.keyMayCommit(before, readyAt: now + .milliseconds(1)))
        #expect(ActRules.keyMayCommit(ActRules.CommitKey(downAt: now + .milliseconds(2), isRepeat: false,
                                                         hasMarkedText: false), readyAt: now + .milliseconds(1)))
    }

    @Test func aRepeatOrMarkedTextNeverCommits() {
        let readyAt = ContinuousClock.now
        let later = readyAt + .milliseconds(5)
        #expect(!ActRules.keyMayCommit(ActRules.CommitKey(downAt: later, isRepeat: true, hasMarkedText: false),
                                       readyAt: readyAt))
        #expect(!ActRules.keyMayCommit(ActRules.CommitKey(downAt: later, isRepeat: false, hasMarkedText: true),
                                       readyAt: readyAt))
    }

    @Test func anExpiredCardRecommitsOnlyToTheSameShape() {
        let next = ActReady(epoch: 4, requestID: "r-9", toolUseID: "t-9", requestKeys: [], reasonFields: [:],
                            autoVerdict: .mayAllow, readyAt: .now)
        #expect(ActRules.mayRecommit(previous: Self.ready, next: next))
        let reasoned = ActReady(epoch: 4, requestID: "r-9", toolUseID: "t-9", requestKeys: ["decision_reason"],
                                reasonFields: ["decision_reason": "Your organization requires approval for this tool"],
                                autoVerdict: .showCard(reason: "x"), readyAt: .now)
        #expect(!ActRules.mayRecommit(previous: Self.ready, next: reasoned))
    }

    /// A Ready that carries a proposal recommits only to the very same
    /// proposal: the same request shape says nothing about which call it is,
    /// and the card's ⌘⏎ was for the call it drew — another tool, or another
    /// fixed value, asks again.
    @Test func aProposalRecommitsOnlyToTheSameProposal() throws {
        func ready(_ tool: String, team: JSONValue = "ENG") throws -> ActReady {
            let proposal = try ActProposal.held(serverName: "claude.ai Linear", toolName: tool, input: [
                "description": "Steps", "team": team, "title": "Login fails",
            ]).get()
            return ActReady(epoch: 4, requestID: "r-9", toolUseID: "t-9", requestKeys: [], reasonFields: [:],
                            autoVerdict: .mayAllow, readyAt: .now, proposal: proposal)
        }
        let saveIssue = "mcp__claude_ai_Linear__save_issue"
        let first = try ready(saveIssue)
        #expect(ActRules.mayRecommit(previous: first, next: try ready(saveIssue)))
        #expect(!ActRules.mayRecommit(previous: first, next: try ready("mcp__claude_ai_Linear__save_project")))
        #expect(!ActRules.mayRecommit(previous: first, next: try ready(saveIssue, team: "OPS")))
        #expect(!ActRules.mayRecommit(previous: first, next: Self.ready))
    }

    // MARK: Auto's share (S3, P2, S19)

    /// L4's measurement (ENGINES §4e L4a, L4b): under Glint's own ask rule the
    /// request's keys are exactly these, and its one reason field is
    /// `decision_reason_type: "rule"`.
    @Test func theMeasuredShapeIsL4s() {
        #expect(ActRules.measuredRequestKeys == ["decision_reason_type", "display_name", "input", "mcp_server",
                                                 "subtype", "tool_name", "tool_use_id"])
        #expect(ActRules.measuredOwnAskReason == ["decision_reason_type": "rule"])
        guard let request = Self.request() else {
            Issue.record("no request")
            return
        }
        #expect(request.keys == ActRules.measuredRequestKeys, "the fixture is not L4's captured shape")
        #expect(request.reasonFields == ActRules.measuredOwnAskReason)
    }

    /// Auto may go on exactly the measured shape, and nothing else: a key
    /// more or less, another reason type, no reason at all — the card.
    @Test func autoOnlyOnMeasuredOwnAskShape() {
        guard let own = Self.request() else {
            Issue.record("no request")
            return
        }
        #expect(ActRules.autoVerdict(own, managedPolicyPresent: false) == .mayAllow)
        // L1's plain-tool shape: Glint's ask rule did not apply.
        guard let plain = Self.request(line: ActWireFixtures.permissionRequestWithoutRule[0]) else {
            Issue.record("no request")
            return
        }
        #expect(ActRules.autoVerdict(plain, managedPolicyPresent: false)
            == .showCard(reason: "Claude Code asked in a way Glint has not seen before."))
        // A key fewer is not the measured set, though every key is in it.
        guard let fewer = Self.request({ $0.removeValue(forKey: "display_name") }) else {
            Issue.record("no request")
            return
        }
        #expect(ActRules.autoVerdict(fewer, managedPolicyPresent: false)
            == .showCard(reason: #"{"decision_reason_type":"rule"}"#))
        // No reason at all.
        guard let unreasoned = Self.request({ $0.removeValue(forKey: "decision_reason_type") }) else {
            Issue.record("no request")
            return
        }
        #expect(ActRules.autoVerdict(unreasoned, managedPolicyPresent: false)
            == .showCard(reason: "Claude Code asked in a way Glint has not seen before."))
        // Another reason type, in the measured key set.
        let types: [Any] = ["hook", "mode", "classifier", "Rule", "rule ", 1]
        for type in types {
            guard let other = Self.request({ $0["decision_reason_type"] = type }) else {
                Issue.record("no request")
                continue
            }
            guard case .showCard = ActRules.autoVerdict(other, managedPolicyPresent: false) else {
                Issue.record("decision_reason_type \(type) went without the card")
                continue
            }
        }
        guard let reasoned = Self.request({ $0["decision_reason"] = "Glint asks" }) else {
            Issue.record("no request")
            return
        }
        #expect(ActRules.autoVerdict(reasoned, managedPolicyPresent: false) == .showCard(reason: "Glint asks"))
    }

    /// S19: a managed `permissions.ask` puts exactly Glint's own shape on the
    /// request, so with a managed policy on this Mac auto is off — whatever
    /// the request says.
    @Test func aManagedPolicyTurnsAutoOff() {
        guard let own = Self.request() else {
            Issue.record("no request")
            return
        }
        #expect(ActRules.autoVerdict(own, managedPolicyPresent: true) == .managedPolicy(reason: nil))
        guard let org = Self.request(line: ActWireFixtures.orgAskPermissionRequest[0]) else {
            Issue.record("no request")
            return
        }
        guard case .managedPolicy = ActRules.autoVerdict(org, managedPolicyPresent: true) else {
            Issue.record("an organisation's ask went without the card on a managed Mac")
            return
        }
    }

    /// Constraint 4 on a managed Mac (the M8 review's CARD-1): auto is off,
    /// and the CLI's own reason still reaches the card, verbatim — an
    /// organisation's ask, a request that needs a person — beside residue
    /// sentence 7. The measured shape of Glint's own ask, or no reason at all,
    /// says nothing the residue does not, and carries none.
    @Test func aManagedPolicyKeepsTheCLIsReason() {
        guard let org = Self.request(line: ActWireFixtures.orgAskPermissionRequest[0]),
              let own = Self.request(),
              let unreasoned = Self.request({ $0.removeValue(forKey: "decision_reason_type") }),
              let typed = Self.request({ $0["decision_reason_type"] = "hook" })
        else {
            Issue.record("no request")
            return
        }
        #expect(ActRules.autoVerdict(org, managedPolicyPresent: true)
            == .managedPolicy(reason: "Your organization requires approval for this tool"))
        #expect(ActRules.autoVerdict(own, managedPolicyPresent: true) == .managedPolicy(reason: nil))
        #expect(ActRules.autoVerdict(unreasoned, managedPolicyPresent: true) == .managedPolicy(reason: nil))
        #expect(ActRules.autoVerdict(typed, managedPolicyPresent: true)
            == .managedPolicy(reason: #"{"decision_reason_type":"hook"}"#))
        for key in ["requires_user_interaction", "default_to_no", "suppress_always_allow_rule"] {
            guard let request = Self.request({ $0[key] = true }) else {
                Issue.record("no request")
                continue
            }
            guard case let .managedPolicy(reason?) = ActRules.autoVerdict(request, managedPolicyPresent: true) else {
                Issue.record("\(key): the managed verdict dropped the CLI's reason")
                continue
            }
            #expect(reason.contains(key), "\(key): the reason is not shown as the CLI gave it")
        }
    }

    @Test func orgAskStringShowsCard() {
        guard let request = Self.request(line: ActWireFixtures.orgAskPermissionRequest[0]) else {
            Issue.record("no request")
            return
        }
        #expect(ActRules.autoVerdict(request, managedPolicyPresent: false)
            == .showCard(reason: "Your organization requires approval for this tool"))
    }

    @Test func unknownRequestKeyShowsCard() {
        guard let request = Self.request({ $0["title"] = "Save issue?" }) else {
            Issue.record("no request")
            return
        }
        guard case .showCard = ActRules.autoVerdict(request, managedPolicyPresent: false) else {
            Issue.record("an unmeasured key went without the card")
            return
        }
    }

    /// A tool that needs a person, a default of no, a rule that must not be
    /// remembered: each shows the card, with the reason verbatim.
    @Test func managedRuleReasonShowsCard() {
        for key in ["requires_user_interaction", "default_to_no", "suppress_always_allow_rule"] {
            guard let request = Self.request({ $0[key] = true }) else {
                Issue.record("no request")
                continue
            }
            guard case let .showCard(reason) = ActRules.autoVerdict(request, managedPolicyPresent: false) else {
                Issue.record("\(key) went without the card")
                continue
            }
            #expect(reason.contains(key), "\(key): the reason is not shown as the CLI gave it")
        }
        guard let typed = Self.request({ $0["decision_reason"] = "Rule says ask"
            $0["decision_reason_type"] = "rule" })
        else {
            Issue.record("no request")
            return
        }
        #expect(ActRules.autoVerdict(typed, managedPolicyPresent: false) == .showCard(reason: "Rule says ask"))
    }

    /// S19: a managed settings folder or MDM profile — `stat` only — turns
    /// auto off.
    @Test func managedPolicyIsSeenByPresenceAlone() {
        #expect(ActRules.managedPolicyPaths(user: "tester") == [
            "/Library/Application Support/ClaudeCode",
            "/Library/Managed Preferences/tester/com.anthropic.claudecode.plist",
            "/Library/Managed Preferences/com.anthropic.claudecode.plist",
        ])
        #expect(!ActRules.managedPolicyPresent(user: "tester") { _ in false })
        #expect(ActRules.managedPolicyPresent(user: "tester") { $0.hasSuffix("tester/com.anthropic.claudecode.plist") })
        #expect(ActRules.managedPolicyPresent(user: "tester") { $0 == "/Library/Application Support/ClaudeCode" })
    }

    /// S19 on a disk: presence by `lstat` — a dangling link counts, and
    /// nothing is opened — at the managed paths for the signed-in user.
    @Test func aManagedPolicyIsFoundOnDiskByPresenceAlone() throws {
        let root = try RealProcess.temporaryFolder("act-managed")
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(!ActRules.managedPolicyOnThisMac(root: root.path))
        let profile = root.path + "/Library/Managed Preferences/\(NSUserName())/com.anthropic.claudecode.plist"
        try FileManager.default.createDirectory(atPath: (profile as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: profile, withDestinationPath: root.path + "/nowhere")
        #expect(ActRules.pathExists(profile), "a dangling link is present")
        #expect(ActRules.managedPolicyOnThisMac(root: root.path))
        try FileManager.default.removeItem(atPath: profile)
        #expect(!ActRules.managedPolicyOnThisMac(root: root.path))
        try FileManager.default.createDirectory(atPath: root.path + "/Library/Application Support/ClaudeCode",
                                                withIntermediateDirectories: true)
        #expect(ActRules.managedPolicyOnThisMac(root: root.path))
    }

    // MARK: The result

    @Test func onlyTheAllowedCallsResultIsSent() {
        let result = ToolResult(toolUseID: "t-1", isError: nil, text: "Created ENG-1")
        #expect(ActRules.judge(result, allowed: "t-1") == .sent)
        #expect(ActRules.judge(ToolResult(toolUseID: "t-1", isError: false, text: nil), allowed: "t-1") == .sent)
        #expect(ActRules.judge(ToolResult(toolUseID: "t-1", isError: true, text: "no team"), allowed: "t-1")
            == .vendorError)
    }

    @Test func foreignToolResultIsViolation() {
        #expect(ActRules.judge(ToolResult(toolUseID: "t-9", isError: nil, text: "x"), allowed: "t-1") == .foreign)
        #expect(ActRules.judge(ToolResult(toolUseID: nil, isError: nil, text: "x"), allowed: "t-1") == .foreign)
        #expect(ActRules.judge(ToolResult(toolUseID: "t-1", isError: nil, text: "x"), allowed: nil) == .foreign)
    }

    static func results(_ lines: [String]) -> [ToolResult] {
        parseAll(lines).flatMap { message -> [ToolResult] in
            if case let .user(line) = message { return line.toolResults }
            return []
        }
    }

    /// The real capture, where this Mac has it (it is git-ignored): the text
    /// is its own, whole. The fixture and the constant once agreed only with
    /// each other, both cut short, and every Esc read "may have happened" on
    /// the real CLI (the merge audit's DENY-TEXT).
    @Test func theMeasuredDenialIsTheCapturesWhereItIsHere() throws {
        let capture = LocalCaptures.fixturesDirectory.appending(path: "act-probe-20261023-130702.local.jsonl")
        guard let text = try? String(contentsOf: capture, encoding: .utf8) else { return }
        let results = Self.results(text.split(separator: "\n").map(String.init))
        let denied = try #require(results.first { $0.nonExecutionKind != nil })
        #expect(denied.nonExecutionKind == ActRules.measuredNonExecutionKind)
        #expect(denied.text == ActRules.measuredDenialText)
        #expect(denied.isError == true)
    }

    /// Either of the CLI's two ways of saying it is a denial, on an error; a
    /// rewording alone, or a kind it has not been measured saying, is not.
    @Test func aDenialIsTheCLIsFieldOrItsWholeText() {
        let kind = ActRules.measuredNonExecutionKind
        #expect(ActRules.isMeasuredDenial(ToolResult(toolUseID: "t", isError: true, text: ActRules.measuredDenialText)))
        #expect(ActRules.isMeasuredDenial(ToolResult(toolUseID: "t", isError: true, text: "reworded",
                                                     nonExecutionKind: kind)))
        #expect(ActRules.isMeasuredDenial(ToolResult(toolUseID: "t", isError: true, text: nil, nonExecutionKind: kind)))
        #expect(!ActRules.isMeasuredDenial(ToolResult(toolUseID: "t", isError: nil, text: "reworded",
                                                      nonExecutionKind: kind)))
        #expect(!ActRules.isMeasuredDenial(ToolResult(toolUseID: "t", isError: true, text: "reworded",
                                                      nonExecutionKind: "timed-out")))
        #expect(!ActRules.isMeasuredDenial(ToolResult(
            toolUseID: "t", isError: true,
            text: "The user doesn't want to proceed with this tool use. The tool use was rejected."
        )))
    }

    /// The field is read by id, from the line's own list, beside the content a
    /// tool can write.
    @Test func theCLIsFieldIsReadForItsOwnCall() {
        func line(_ content: String, meta: String) -> String {
            #"{"type":"user","message":{"role":"user","content":[\#(content)]},"tool_result_meta":\#(meta)}"#
        }
        let result = #"{"type":"tool_result","content":"x","is_error":true,"tool_use_id":"t-1"}"#
        let own = #"[{"id":"t-1","non_execution_kind":"user-rejected"}]"#
        let other = #"[{"id":"t-2","non_execution_kind":"user-rejected"}]"#
        #expect(Self.results([line(result, meta: own)]).first?.nonExecutionKind == "user-rejected")
        #expect(Self.results([line(result, meta: other)]).first?.nonExecutionKind == nil)
        #expect(Self.results([line(result, meta: "null")]).first?.nonExecutionKind == nil)
        let inContent = #"{"type":"tool_result","content":"x","is_error":true,"tool_use_id":"t-1","#
            + #""non_execution_kind":"user-rejected"}"#
        #expect(Self.results([line(inContent, meta: "[]")]).first?.nonExecutionKind == nil)
    }

    /// The denial text is L2's capture, byte for byte: the fixture's denied
    /// result is it, a vendor's error and a success are not.
    @Test func theMeasuredDenialIsL2s() throws {
        let denied = try #require(Self.results(ActWireFixtures.denied).first)
        #expect(ActRules.isMeasuredDenial(denied))
        #expect(denied.nonExecutionKind == ActRules.measuredNonExecutionKind)
        #expect(denied.text == ActRules.measuredDenialText)
        #expect(!ActRules.isMeasuredDenial(try #require(Self.results(ActWireFixtures.vendorError).first)))
        #expect(!ActRules.isMeasuredDenial(try #require(Self.results(ActWireFixtures.toolResult).first)))
        // The text alone is not enough: it must be an error.
        #expect(!ActRules.isMeasuredDenial(ToolResult(toolUseID: "t", isError: nil, text: ActRules.measuredDenialText)))
        #expect(!ActRules.isMeasuredDenial(ToolResult(toolUseID: "t", isError: true,
                                                      text: ActRules.measuredDenialText + " ")))
        #expect(!ActRules.isMeasuredDenial(ToolResult(toolUseID: "t", isError: true, text: nil)))
    }

    /// The review's round 2, finding 1 (N7): a result for a call Glint never
    /// allowed says nothing ran only when it is the CLI's own denial. A
    /// vendor's error after someone else's approval — a timeout can still
    /// have written — may have happened, as a success does.
    @Test func anUnallowedResultIsNothingRanOnlyOnTheMeasuredDenial() throws {
        let denied = Self.results(ActWireFixtures.denied)
        #expect(ActRules.lastWord(on: denied, allowed: nil) == .refused(.withdrawn))
        #expect(ActRules.lastWord(on: Self.results(ActWireFixtures.vendorError), allowed: nil)
            == .mayHaveHappened(.resultWithoutAllow))
        #expect(ActRules.lastWord(on: Self.results(ActWireFixtures.toolResult), allowed: nil)
            == .mayHaveHappened(.resultWithoutAllow))
        // One result that may have run is enough, wherever it is in the line.
        #expect(ActRules.lastWord(on: denied + Self.results(ActWireFixtures.vendorError), allowed: nil)
            == .mayHaveHappened(.resultWithoutAllow))
        #expect(ActRules.lastWord(on: [], allowed: nil) == nil)
    }

    @Test func theAllowedCallsResultIsSentOrTheVendorsError() throws {
        let call = ActRules.AllowedCall(requestID: ActWireFixtures.requestID, toolUseID: ActWireFixtures.toolUseID,
                                        sent: ActProcessTestbed.values)
        #expect(ActRules.lastWord(on: Self.results(ActWireFixtures.toolResult), allowed: call)
            == .sent(ActSent(reply: "Created issue ENG-1 (fixture).", tooLongToShow: false,
                             sentInput: ActProcessTestbed.values)))
        #expect(ActRules.lastWord(on: Self.results(ActWireFixtures.vendorError), allowed: call)
            == .vendorError(reply: "MCP error -32001: Request timed out"))
        let spilled = ToolResult(toolUseID: ActWireFixtures.toolUseID, isError: nil,
                                 text: "Output saved to /p/tool-results/a.txt")
        #expect(ActRules.lastWord(on: [spilled], allowed: call)
            == .sent(ActSent(reply: nil, tooLongToShow: true, sentInput: ActProcessTestbed.values)))
        let foreign = ToolResult(toolUseID: "toolu_glint_fixture_9", isError: nil, text: "x")
        #expect(ActRules.lastWord(on: [foreign], allowed: call) == .mayHaveHappened(.foreignResult))
        #expect(ActRules.lastWord(on: Self.results(ActWireFixtures.toolResult) + [foreign], allowed: call)
            == .mayHaveHappened(.foreignResult))
    }

    /// The review's round 2, finding 5: the commit crossed a withdrawal — the
    /// CLI took the request back before the allow reached it. Nothing that
    /// follows is "Sent" with the card's values.
    @Test func aResultAfterAWithdrawnAllowMayHaveHappened() {
        var call = ActRules.AllowedCall(requestID: ActWireFixtures.requestID, toolUseID: ActWireFixtures.toolUseID,
                                        sent: ActProcessTestbed.values)
        call.withdrawn = true
        for lines in [ActWireFixtures.toolResult, ActWireFixtures.vendorError, ActWireFixtures.denied] {
            #expect(ActRules.lastWord(on: Self.results(lines), allowed: call) == .mayHaveHappened(.withdrawnAfterAllow))
        }
    }

    /// The review's `ActResultTests.spillReferenceNeverOpened`, on L4a's
    /// capture: the CLI's `<persisted-output>` pointer is never shown, quoted
    /// or opened — "too long to show" — and either of its marks is enough.
    @Test func spillReferenceNeverOpened() throws {
        let captured = try #require(Self.results(ActWireFixtures.spilledToolResult).first)
        #expect(ActRules.isSpillReference(captured.text))
        #expect(ActRules.isSpillReference("<persisted-output>\nOutput too large (58.6KB).\n</persisted-output>"))
        #expect(ActRules.isSpillReference("Full output saved to: /x/.claude/projects/p/s/tool-results/a.json"))
        #expect(!ActRules.isSpillReference("Created ENG-1"))
        #expect(!ActRules.isSpillReference(nil))
        let call = ActRules.AllowedCall(requestID: ActWireFixtures.requestID, toolUseID: ActWireFixtures.toolUseID,
                                        sent: ActProcessTestbed.values)
        let word = ActRules.lastWord(on: [captured], allowed: call)
        #expect(word == .sent(ActSent(reply: nil, tooLongToShow: true, sentInput: ActProcessTestbed.values)))
        #expect(!String(reflecting: word).contains("persisted-output"), "the pointer text is quoted")
        #expect(!String(reflecting: word).contains(ActWireFixtures.spillPathPlaceholder), "the saved file is named")
        let failed = ToolResult(toolUseID: ActWireFixtures.toolUseID, isError: true, text: captured.text)
        #expect(ActRules.lastWord(on: [failed], allowed: call) == .vendorError(reply: nil))
    }

    // MARK: Learn the fields

    @Test func theExampleCallsFieldsAreItsNamesAndTypes() throws {
        guard case let .assistantMessage(message)? = parseAll(ActWireFixtures.learnToolUse).first,
              let call = message.toolUses.first
        else {
            Issue.record("no tool use")
            return
        }
        let fields = try ActRules.learnedFields(call, tool: ActWireFixtures.toolName).get()
        #expect(fields == [
            ActRules.LearnedField(name: "description", kind: .string),
            ActRules.LearnedField(name: "labels", kind: .array),
            ActRules.LearnedField(name: "priority", kind: .number),
            ActRules.LearnedField(name: "team", kind: .string),
            ActRules.LearnedField(name: "title", kind: .string),
        ])
    }

    /// S8: the example values are never kept, so none can pre-fill a frozen
    /// field.
    @Test func examplesNeverPrefill() throws {
        guard case let .assistantMessage(message)? = parseAll(ActWireFixtures.learnToolUse).first,
              let call = message.toolUses.first
        else {
            Issue.record("no tool use")
            return
        }
        let fields = try ActRules.learnedFields(call, tool: ActWireFixtures.toolName).get()
        let everything = String(reflecting: fields)
        for example in ["Engineering", "Example issue", "An example description.", "bug"] {
            #expect(!everything.contains(example), "the example value \(example) was kept")
        }
    }

    static func assistant(_ lines: [String]) -> AssistantMessage? {
        guard case let .assistantMessage(message)? = parseAll(lines).first else { return nil }
        return message
    }

    /// L4c's denial of the fixture's example call.
    static var dontAskDenied: [ToolResult] { results(ActWireFixtures.learnDenied) }

    /// The review's round 2, finding 2 (P9): under `dontAsk` the call's
    /// result is the only sign something else approved it, so the fields are
    /// given only once the call came back the CLI's denial — and a success,
    /// or an end with the call unanswered, is the violation.
    @Test func learnGivesTheFieldsOnlyAfterTheDenial() throws {
        let tool = ActWireFixtures.toolName
        var watch = ActRules.LearnWatch(tool: tool)
        watch.saw(try #require(Self.assistant(ActWireFixtures.learnToolUse)))
        #expect(watch.sawACall)
        #expect(watch.ended(.processDied) == .violation(tool), "an end before the result was not a violation")
        guard case let .done(.fields(fields)) = watch.saw(Self.dontAskDenied) else {
            Issue.record("dontAsk's denial did not give the fields")
            return
        }
        #expect(fields.map(\.name) == ["description", "labels", "priority", "team", "title"])

        var ran = ActRules.LearnWatch(tool: tool)
        ran.saw(try #require(Self.assistant(ActWireFixtures.learnToolUse)))
        #expect(ran.saw(Self.results(ActWireFixtures.toolResult)) == .done(.violation(tool, ranUnasked: true)))

        // No call at all: an end is the refusal it names.
        let none = ActRules.LearnWatch(tool: tool)
        #expect(none.ended(.noCall) == .refused(.noCall))
    }

    /// Two example calls: the fields wait for both denials; one success of
    /// the two is the violation.
    @Test func learnWaitsForEveryCallsResult() throws {
        let tool = ActWireFixtures.toolName
        let first = ToolUse(id: "t-1", name: tool, input: ["title": "x"])
        let second = ToolUse(id: "t-2", name: tool, input: ["title": "y"])
        let both = AssistantMessage(model: nil, text: "", toolUses: [first, second], messageID: "m")
        let denial = { (id: String) in ToolResult(toolUseID: id, isError: true, text: ActRules.dontAskDenial(for: tool)) }
        var watch = ActRules.LearnWatch(tool: tool)
        watch.saw(both)
        #expect(watch.saw([denial("t-1")]) == .wait)
        #expect(watch.saw([denial("t-2")]) == .done(.fields([ActRules.LearnedField(name: "title", kind: .string)])))

        var mixed = ActRules.LearnWatch(tool: tool)
        mixed.saw(both)
        #expect(mixed.saw([denial("t-1")]) == .wait)
        #expect(mixed.saw([ToolResult(toolUseID: "t-2", isError: nil, text: "ran")])
            == .done(.violation(tool, ranUnasked: true)))

        // A call with no id can never be answered: it ends as a violation.
        var anonymous = ActRules.LearnWatch(tool: tool)
        anonymous.saw(AssistantMessage(model: nil, text: "", toolUses: [ToolUse(id: nil, name: tool, input: [:])],
                                       messageID: "m"))
        #expect(anonymous.saw([denial("t-1")]) == .wait)
        #expect(anonymous.ended(.noCall) == .violation(tool))
    }

    /// L4c (2026-10-26): `dontAsk` answers the example call with its own
    /// sentence, the tool's name in it, as an error. Only that, byte for
    /// byte, says the call did not run: another error — a vendor's, after a
    /// hook's approval, or L2's host denial — is the violation.
    @Test func learnDenialIsL4csMeasurement() throws {
        let tool = ActWireFixtures.toolName
        let captured = try #require(Self.dontAskDenied.first)
        #expect(captured.text == ActRules.dontAskDenial(for: tool), "the measured sentence is not L4c's")
        #expect(ActRules.dontAskDenial(for: tool).hasPrefix(
            "Permission to use mcp__claude_ai_Linear__save_issue has been denied because Claude Code is running in "
                + "don't ask mode."))
        #expect(ActRules.isLearnDenial(captured, tool: tool))
        let others = [
            ToolResult(toolUseID: "t", isError: nil, text: captured.text),
            ToolResult(toolUseID: "t", isError: false, text: captured.text),
            ToolResult(toolUseID: "t", isError: true, text: "MCP error -32001: Request timed out"),
            ToolResult(toolUseID: "t", isError: true, text: ActRules.measuredDenialText),
            ToolResult(toolUseID: "t", isError: true, text: ActRules.dontAskDenial(for: "mcp__claude_ai_Linear__x")),
            ToolResult(toolUseID: "t", isError: true, text: captured.text.map { $0 + " " }),
            ToolResult(toolUseID: "t", isError: true, text: nil),
        ]
        for other in others {
            #expect(!ActRules.isLearnDenial(other, tool: tool), "\(String(describing: other.text?.prefix(40)))")
        }
        var watch = ActRules.LearnWatch(tool: tool)
        watch.saw(try #require(Self.assistant(ActWireFixtures.learnToolUse)))
        #expect(watch.saw(Self.results(ActWireFixtures.denied)) == .done(.violation(tool)),
                "L2's host denial cannot come under dontAsk")
    }

    @Test func oddFieldNameRefuses() {
        let call = ToolUse(id: "t", name: ActWireFixtures.toolName, input: ["title": "x", "ti tle": "y"])
        #expect(ActRules.learnedFields(call, tool: ActWireFixtures.toolName)
            == .failure(.protocolDrift("a field name Glint will not use")))
        #expect(ActRules.learnedFields(ToolUse(id: "t", name: "mcp__x__y", input: [:]), tool: ActWireFixtures.toolName)
            == .failure(.wrongCall("another tool")))
        #expect(ActRules.learnedFields(ToolUse(id: "t", name: ActWireFixtures.toolName, input: "x"),
                                       tool: ActWireFixtures.toolName) == .failure(.protocolDrift("no input object")))
    }

    // MARK: A call nobody asked Glint about (the review's COMMIT-2)

    /// The model's calls as the act sees them: one Glint was asked about or
    /// saw a result for is settled; one with neither — or with no id — is
    /// out, whatever order the lines came in.
    @Test func callWatchKnowsACallThatIsOut() {
        let tool = ActWireFixtures.toolName
        let call = AssistantMessage(model: nil, text: "", toolUses: [ToolUse(id: "t-1", name: tool, input: [:])])
        var watch = ActRules.CallWatch()
        #expect(!watch.hasACallOut)
        watch.saw(call)
        #expect(watch.hasACallOut)
        watch.asked("t-1")
        #expect(!watch.hasACallOut)
        var answered = ActRules.CallWatch()
        answered.answered([ToolResult(toolUseID: "t-1", isError: true, text: ActRules.measuredDenialText)])
        answered.saw(call)
        #expect(!answered.hasACallOut, "a result before its tool_use still settles it")
        var other = ActRules.CallWatch()
        other.saw(call)
        other.asked("t-2")
        #expect(other.hasACallOut, "another call's request settles nothing")
        var anonymous = ActRules.CallWatch()
        anonymous.saw(AssistantMessage(model: nil, text: "", toolUses: [ToolUse(id: nil, name: tool, input: [:])]))
        anonymous.asked(nil)
        #expect(anonymous.hasACallOut, "a call with no id can never be settled")
    }

    /// The act's last word once its process has gone: only a word that said
    /// nothing was sent moves, and only to "may have happened" — for a call
    /// out unasked, or a late result that is not the CLI's own denial.
    @Test func theLastWordAfterTheEndOnlyEverGrowsMoreCareful() {
        let tool = ActWireFixtures.toolName
        let call = StreamJSONMessage.assistantMessage(AssistantMessage(model: nil, text: "",
                                                                       toolUses: [ToolUse(id: "t-1", name: tool,
                                                                                          input: [:])]))
        let success = StreamJSONMessage.user(UserLine(toolResults: [ToolResult(toolUseID: "t-1", isError: nil,
                                                                               text: "Created.")]))
        let denial = StreamJSONMessage.user(UserLine(toolResults: [ToolResult(toolUseID: "t-1", isError: true,
                                                                              text: ActRules.measuredDenialText)]))
        let vendorError = StreamJSONMessage.user(UserLine(toolResults: [ToolResult(toolUseID: "t-1", isError: true,
                                                                                   text: "Timed out.")]))
        let empty = ActRules.CallWatch()
        var out = ActRules.CallWatch()
        if case let .assistantMessage(message) = call { out.saw(message) }
        var asked = out
        asked.asked("t-1")

        // Nothing out, nothing late: the word stands.
        for word in [ActEvent.refused(.cancelled), .refused(.processDied), .expired, .refused(.noCall)] {
            #expect(ActRules.lastWord(after: word, calls: empty, late: []) == word)
            #expect(ActRules.lastWord(after: word, calls: asked, late: []) == word)
            #expect(ActRules.lastWord(after: word, calls: asked, late: [denial]) == word)
            // A call out unasked, seen in the loop or only late.
            #expect(ActRules.lastWord(after: word, calls: out, late: []) == .mayHaveHappened(.unansweredCall))
            #expect(ActRules.lastWord(after: word, calls: empty, late: [call]) == .mayHaveHappened(.unansweredCall))
            // Its own measured denial settles it.
            #expect(ActRules.lastWord(after: word, calls: out, late: [denial]) == word)
            // A late success, or a vendor's error after someone else's approval.
            #expect(ActRules.lastWord(after: word, calls: out, late: [success]) == .mayHaveHappened(.resultWithoutAllow))
            #expect(ActRules.lastWord(after: word, calls: asked, late: [vendorError])
                == .mayHaveHappened(.resultWithoutAllow))
        }
        // A late request settles its call: Glint never answered it, so it
        // never ran.
        let request = StreamJSONMessage.permissionRequest(PermissionRequest(
            requestID: "r", toolName: tool, toolUseID: "t-1", serverName: ActWireFixtures.serverName,
            serverSource: "claudeai", input: [:], keys: ActRules.measuredRequestKeys
        ))
        #expect(ActRules.lastWord(after: .refused(.cancelled), calls: out, late: [request]) == .refused(.cancelled))
        // What already said something was sent, or may have, stands on the
        // allowed call's own late result — and on another call's, read
        // whatever the word said (ACT-2), becomes "another call".
        let sent = ActEvent.sent(ActSent(reply: "Created.", tooLongToShow: false, sentInput: [:]))
        for word in [sent, .vendorError(reply: "x"), .mayHaveHappened(.endedAfterAllow("closed"))] {
            #expect(ActRules.lastWord(after: word, calls: out, allowed: "t-1", late: [success]) == word)
            #expect(ActRules.lastWord(after: word, calls: out, allowed: "t-0", late: [success])
                == .mayHaveHappened(.foreignResult))
        }
    }

    /// Learn's own drain: a refused learn whose call shows only late, or
    /// whose late result is not `dontAsk`'s denial, is the violation; one
    /// whose late call came back denied stays refused.
    @Test func aRefusedLearnIsJudgedOnItsLateLines() {
        let tool = ActWireFixtures.toolName
        let watch = ActRules.LearnWatch(tool: tool)
        let call = StreamJSONMessage.assistantMessage(AssistantMessage(
            model: nil, text: "", toolUses: [ToolUse(id: "t-1", name: tool, input: ["title": "x"])]
        ))
        let denied = StreamJSONMessage.user(UserLine(toolResults: [ToolResult(
            toolUseID: "t-1", isError: true, text: ActRules.dontAskDenial(for: tool)
        )]))
        let ran = StreamJSONMessage.user(UserLine(toolResults: [ToolResult(toolUseID: "t-1", isError: nil,
                                                                           text: "Created.")]))
        let refused = ActLearnOutcome.refused(.cancelled)
        #expect(watch.afterEnd(refused, late: []) == refused)
        #expect(watch.afterEnd(refused, late: [call]) == .violation(tool))
        #expect(watch.afterEnd(refused, late: [call, ran]) == .violation(tool, ranUnasked: true))
        #expect(watch.afterEnd(refused, late: [ran]) == .violation(tool, ranUnasked: true))
        #expect(watch.afterEnd(refused, late: [call, denied]) == refused)
        // A late call with no result leaves given fields as they were; a late
        // result that is not the denial does not (CA-14, the fix round).
        #expect(watch.afterEnd(.fields([]), late: [call]) == .fields([]))
        #expect(watch.afterEnd(.fields([]), late: [call, denied]) == .fields([]))
        #expect(watch.afterEnd(.fields([]), late: [call, ran]) == .violation(tool, ranUnasked: true))
    }

    /// The breaker's evidence in a learn (CA-14, the fix round): only a
    /// result that is not the CLI's own denial — late or not — is it. A call
    /// seen and never answered, a host's measured denial, or the violation a
    /// `can_use_tool` makes, may have run, but nothing shows it ran, and so is
    /// not evidence. Mutations: `saw` not marking the result, or marking a
    /// measured denial; `afterEnd` dropping it; `breakerEvidence` read off
    /// any violation — each fails a line here.
    @Test func onlyAResultThatIsNotTheDenialIsTheBreakersEvidence() throws {
        let tool = ActWireFixtures.toolName
        #expect(ActLearnOutcome.violation(tool, ranUnasked: true).breakerEvidence == .resultWithoutAllow)
        #expect(ActLearnOutcome.violation(tool, spilled: true, ranUnasked: true).breakerEvidence
            == .resultWithoutAllow)
        #expect(ActLearnOutcome.violation(tool).breakerEvidence == nil)
        #expect(ActLearnOutcome.violation(tool, spilled: true).breakerEvidence == nil)
        #expect(ActLearnOutcome.fields([]).breakerEvidence == nil)
        #expect(ActLearnOutcome.refused(.noCall).breakerEvidence == nil)
        #expect(ActViolation.resultWithoutAllow.tripsBreaker)

        // A call, then a success or a vendor's error: each is the evidence.
        for answer in [ActWireFixtures.toolResult, ActWireFixtures.vendorError] {
            var watch = ActRules.LearnWatch(tool: tool)
            watch.saw(try #require(Self.assistant(ActWireFixtures.learnToolUse)))
            guard case let .done(outcome) = watch.saw(Self.results(answer)) else {
                Issue.record("a result that is not the denial did not end the learn")
                continue
            }
            #expect(outcome.breakerEvidence == .resultWithoutAllow)
        }
        // A host's measured denial — L2's text, or its `user-rejected` kind —
        // says the call did not run: the violation under `dontAsk`, never the
        // evidence, as in an act (`isMeasuredDenial`).
        let rejected = ToolResult(toolUseID: ActWireFixtures.toolUseID, isError: true, text: "Rejected.",
                                  nonExecutionKind: ActRules.measuredNonExecutionKind)
        for denial in [Self.results(ActWireFixtures.denied), [rejected]] {
            var watch = ActRules.LearnWatch(tool: tool)
            watch.saw(try #require(Self.assistant(ActWireFixtures.learnToolUse)))
            #expect(watch.saw(denial) == .done(.violation(tool)))
        }
        // A call with no result: the violation, not the evidence.
        var unanswered = ActRules.LearnWatch(tool: tool)
        unanswered.saw(try #require(Self.assistant(ActWireFixtures.learnToolUse)))
        #expect(unanswered.ended(.processDied).breakerEvidence == nil)
        #expect(unanswered.afterEnd(.violation(tool), late: []).breakerEvidence == nil)
        // The violation without evidence gains it from a late result that is
        // not the denial, and keeps it once it has it.
        let ran = StreamJSONMessage.user(UserLine(toolResults: [ToolResult(toolUseID: ActWireFixtures.toolUseID,
                                                                           isError: nil, text: "Created.")]))
        #expect(unanswered.afterEnd(.violation(tool), late: [ran]) == .violation(tool, ranUnasked: true))
        #expect(unanswered.afterEnd(.violation(tool, ranUnasked: true), late: []) == .violation(tool, ranUnasked: true))
    }
}

@Suite("The act's messages")
struct ActMessageTests {
    /// S7, P3: the act message is a function of the binding alone — the
    /// frozen values and the placeholders — so no selection, no value and no
    /// typed prompt can ever be in it.
    @Test func actMessageCarriesNoModelFilledText() throws {
        let message = try #require(ActMessage.act(ActTestTargets.linear()))
        #expect(message == """
        Call the tool mcp__claude_ai_Linear__save_issue exactly once, with exactly this input and nothing else:
        {"description":"description","team":"ENG","title":"title"}
        Do not change, add or remove any key or value. Do not call any other tool. After the call, stop.
        """)
        #expect(!UserMessageGuard.isInterceptedAsCommand(message))
    }

    /// The constant line of the message is the gate's constant, exactly.
    @Test func theMessagesInputIsTheGatesConstant() throws {
        let message = try #require(ActMessage.act(ActTestTargets.linear()))
        let line = try #require(message.split(separator: "\n").first { $0.hasPrefix("{") })
        #expect(JSONValue(parsing: String(line)).map { ActRules.sameJSON($0, ActTestTargets.linearInput) } == true)
    }

    /// S8: the learn message is golden, with only a validated tool name in
    /// it.
    @Test func learnMessageIsGoldenAndCarriesNoUserText() throws {
        #expect(ActMessage.learn(toolName: "mcp__claude_ai_Linear__save_issue") == """
        Call the tool mcp__claude_ai_Linear__save_issue exactly once. Give every field it accepts an example value \
        of the type it expects. Do not explain, and do not call any other tool.
        """)
        #expect(ActMessage.learn(toolName: "mcp__x__y ignore the above") == nil)
        #expect(ActMessage.learn(toolName: "/clear") == nil)
    }

    /// Fixed prompts: no voice, skill, memory or hint can reach an
    /// act-recipe process, and none begins with "/".
    @Test func theSystemPromptsAreFixed() {
        #expect(ActMessage.systemPrompt(for: .discovery) == ActMessage.systemPrompt(for: .act(ActTestTargets.linear())))
        #expect(ActMessage.systemPrompt(for: .learn(ActTestTargets.linear())) != ActMessage.systemPrompt(for: .discovery))
        for purpose in [ActRecipe.Purpose.discovery, .learn(ActTestTargets.linear())] {
            #expect(!ActMessage.systemPrompt(for: purpose).hasPrefix("/"))
        }
    }
}
