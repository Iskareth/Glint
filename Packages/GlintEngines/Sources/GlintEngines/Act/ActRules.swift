//  ActRules.swift — the host gate and everything Glint decides at it (M8
//  design §0, §0.5, §0.6).
//
//  The CLI asks before every connector call (`can_use_tool`, ENGINES §4e L1),
//  and Glint is the only approver. These are the rules it answers by, as
//  values, so a test holds each one and the App only runs them (CLAUDE.md
//  pattern 2):
//
//    - THE GATE: exact `tool_name`, `mcp_server {name, source: claudeai}`, the
//      first request of this process, and an input that is the act message's
//      constant, byte for byte in canonical JSON — or deny with
//      `interrupt: true` (L2: the turn ends, the process exits 1).
//    - AN ACT CONVERSATION'S GATE (`conversationGate`, 2026-11-12, in
//      ActRules+Conversation.swift): the same routing, the tool any one its
//      process loaded, and the input read as a proposal, which becomes the
//      constant `fit` holds the commit to.
//    - THE ANSWER: `allow` with `updatedInput` set to the card's complete
//      object (L1: the tool runs with Glint's values, not the model's); never
//      `updatedPermissions`, which would write an allow rule.
//    - THE CARD'S VALUES: the frozen parts unchanged, a string at every
//      model-filled place, 20,000 scalars at most in all (S13, P8).
//    - THE COMMIT: a token bound to the process epoch, the `request_id` and a
//      digest of the values; a key-down after Ready, not a repeat, no marked
//      IME text (S10).
//    - AUTO's share: the request exactly the measured shape of Glint's own
//      ask rule — its keys and its reason, L4's measurement (S3, P2) — and no
//      Claude Code managed policy on the Mac, whose ask looks the same (S19).
//    - THE RESULT: "Sent" only on a `tool_result` for the allowed
//      `tool_use_id`, not an error; any other id is a violation.
//    - THE BLOCKS (`blocks(of:)`, ACT-1): any tool block of an assistant
//      message but `tool_use` is a call the provider ran where no
//      `can_use_tool` reaches Glint — the breaker's evidence — and a block
//      Glint does not know is Claude Code having changed: read mode's CR-16.

import CryptoKit
import Foundation
import GlintCore

public enum ActRules {
    // MARK: - The gate

    public enum Gate: Sendable, Equatable {
        /// The call is the bound one: hold it for the commit.
        case hold
        /// Deny it, with `interrupt: true`, and end the process.
        case deny(ActRefusal)
    }

    /// The gate's checks, in order. `isFirst` is whether this is the first
    /// `can_use_tool` the process has sent.
    public static func check(_ request: PermissionRequest, target: ActTarget, isFirst: Bool) -> Gate {
        if let unreadable = unreadable(request) { return .deny(unreadable) }
        guard isFirst else { return .deny(.parallelCalls) }
        guard request.toolName == target.toolName else { return .deny(.wrongCall("another tool")) }
        guard request.serverName == target.serverName else { return .deny(.wrongCall("another server")) }
        // Trust rests on the source, never on a name a user's own server could
        // share (research §2.4 rule 2).
        guard request.serverSource == "claudeai" else { return .deny(.wrongCall("not an account connector")) }
        guard let input = request.input, sameJSON(input, target.constantInput) else { return .deny(.deviation) }
        return .hold
    }

    /// What a `can_use_tool` must carry for Glint to read it at all (CA-10):
    /// its request's id, the tool's name, the call's id and an `input` — and,
    /// when it names a server (`mcp_server`), that server's name and source.
    /// One gone is a routing shape Glint has not seen: Claude Code changed
    /// (`.cliShape`), never a call that differed. One **present** and wrong
    /// — another tool, another server, another source, an input that is not
    /// the constant — is the gate's to judge, as before. A request that
    /// names no server at all is a built-in's: not an account connector.
    public static func unreadable(_ request: PermissionRequest) -> ActRefusal? {
        guard let id = request.requestID, !id.isEmpty else { return .cliShape("a can_use_tool with no request id") }
        guard let tool = request.toolName, !tool.isEmpty else { return .cliShape("a can_use_tool with no tool name") }
        guard let toolUse = request.toolUseID, !toolUse.isEmpty else {
            return .cliShape("a can_use_tool with no tool use id")
        }
        guard request.keys.contains("input") else { return .cliShape("a can_use_tool with no input") }
        if request.keys.contains("mcp_server"), request.serverName == nil || request.serverSource == nil {
            return .cliShape("a can_use_tool whose server carries no name or source")
        }
        return nil
    }

    /// Inbound control requests Glint knows and never answers in act mode:
    /// an SDK hook's callback and an SDK MCP server's message. Glint
    /// registers neither, so one is a process set up otherwise than asked.
    public static let knownUnansweredRequests: Set<String> = ["hook_callback", "mcp_message"]

    /// What an inbound control request of a subtype act mode does not answer
    /// ends the act with: one Glint knows is a setup that differs
    /// (`.unexpectedRequest`); one it has never seen, or none, is Claude Code
    /// having changed (CA-10) — "Claude Code changed…", never "didn't set up
    /// the action as Glint asked". The subtype is the CLI's word, and kept
    /// only for one Glint knows.
    public static func inboundRefusal(subtype: String?) -> ActRefusal {
        guard let subtype, knownUnansweredRequests.contains(subtype) else {
            return .cliShape("an inbound request of a kind Glint has never seen")
        }
        return .unexpectedRequest(subtype)
    }

    /// Byte equality of the canonical encodings — sorted keys, one line.
    /// Stricter than `==`, which compares strings by canonical equivalence.
    public static func sameJSON(_ lhs: JSONValue, _ rhs: JSONValue) -> Bool {
        guard let left = lhs.encoded(), let right = rhs.encoded() else { return false }
        return Array(left.utf8) == Array(right.utf8)
    }

    // MARK: - What Glint writes on the control channel

    /// The denial's message, which the model reads: Glint's own words.
    public static let denyMessage = "Glint did not approve this call."

    /// `allow` with the card's complete object (L1). The envelope is the one
    /// the probe sent and the CLI acted on (ENGINES §4e L1).
    public static func allow(requestID: String, updatedInput: JSONValue) -> String? {
        line(requestID: requestID, response: ["behavior": "allow", "updatedInput": updatedInput])
    }

    /// `deny` with `interrupt: true`: the turn ends (L2).
    public static func deny(requestID: String) -> String? {
        line(requestID: requestID, response: ["behavior": "deny", "message": .string(denyMessage), "interrupt": true])
    }

    /// An elicitation, declined (decision D5; L3 measured the server receive
    /// `{"action": "decline"}`).
    public static func declineElicitation(requestID: String) -> String? {
        line(requestID: requestID, response: ["action": "decline"])
    }

    static func line(requestID: String, response: JSONValue) -> String? {
        let envelope: JSONValue = [
            "type": "control_response",
            "response": ["subtype": "success", "request_id": .string(requestID), "response": response],
        ]
        return envelope.encoded().map { $0 + "\n" }
    }

    // MARK: - The card's values

    /// The most model-filled text one act may carry, in Unicode scalars, all
    /// fields together — refused, never cut (S13, P8): well under the 50,000
    /// characters past which the CLI saves a result to disk.
    public static let modelFilledScalarCap = 20_000

    /// Whether `values` — the card's complete object — fits `target`: the
    /// constant with only the model-filled places changed, each to a string,
    /// and the cap kept. `nil` when it fits. **`updatedInput` replaces the
    /// model's input wholesale** (L4a, 2026-10-26: a key the model sent and
    /// Glint left out never reached the server), so this object is exactly
    /// what the vendor receives — and every model-filled field must still be
    /// present: one left out would reach the vendor as no field at all, to
    /// be filled by whatever default the vendor keeps (P1). For a
    /// conversation's held call the constant is the proposal's
    /// (`ActProposal.held`): every fixed leaf byte-equal to what Claude
    /// wrote, no key added or dropped, every editable leaf a string.
    public static func fit(_ values: JSONValue, target: ActTarget) -> ActRefusal? {
        guard values.objectValue != nil else { return .inputRejected("not an object") }
        var restored = values
        var scalars = 0
        for path in target.modelFilled {
            guard let placeholder = path.placeholder, case let .string(text)? = path.value(in: values) else {
                return .inputRejected("\(path) is not a string")
            }
            scalars += text.unicodeScalars.count
            guard let next = path.replacing(in: restored, with: .string(placeholder)) else {
                return .inputRejected("\(path) is missing")
            }
            restored = next
        }
        guard scalars <= modelFilledScalarCap else { return .inputRejected("over the cap") }
        guard sameJSON(restored, target.constantInput) else { return .inputRejected("a frozen value differs") }
        return nil
    }

    // MARK: - The commit (S10)

    /// What a commit must carry to be acted on: the process it was made for,
    /// the request it answers, and a digest of exactly the values it sends.
    public struct CommitToken: Sendable, Hashable {
        public let epoch: Int
        public let requestID: String
        public let valuesDigest: String

        public init(epoch: Int, requestID: String, valuesDigest: String) {
            self.epoch = epoch
            self.requestID = requestID
            self.valuesDigest = valuesDigest
        }
    }

    /// SHA-256 of the canonical encoding, hex.
    public static func digest(_ values: JSONValue) -> String? {
        guard let encoded = values.encoded() else { return nil }
        return SHA256.hash(data: Data(encoded.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The token a commit of `values` carries, for the Ready it answers.
    public static func token(for ready: ActReady, values: JSONValue) -> CommitToken? {
        digest(values).map { CommitToken(epoch: ready.epoch, requestID: ready.requestID, valuesDigest: $0) }
    }

    /// Whether `token` commits `values` to the request waiting now: the same
    /// process, the same request, the same values.
    public static func mayCommit(_ token: CommitToken, values: JSONValue, epoch: Int, waiting requestID: String?)
        -> Bool
    {
        token.epoch == epoch && token.requestID == requestID && digest(values) == token.valuesDigest
    }

    /// The key press a commit needs: ⌘⏎ down after the card turned Ready —
    /// one pressed before is dropped, never queued — not an auto-repeat, and
    /// with no marked text from an input method (S10). The card runs it.
    public struct CommitKey: Sendable, Equatable {
        public let downAt: ContinuousClock.Instant
        public let isRepeat: Bool
        public let hasMarkedText: Bool

        public init(downAt: ContinuousClock.Instant, isRepeat: Bool, hasMarkedText: Bool) {
            self.downAt = downAt
            self.isRepeat = isRepeat
            self.hasMarkedText = hasMarkedText
        }
    }

    public static func keyMayCommit(_ key: CommitKey, readyAt: ContinuousClock.Instant?) -> Bool {
        guard let readyAt else { return false }
        return key.downAt > readyAt && !key.isRepeat && !key.hasMarkedText
    }

    /// Whether a card that expired (`ActEvent.expired`) may commit its kept
    /// values to the respawned process's Ready without asking again: the
    /// same request shape and the same reason, so the user saw what this one
    /// says (§0.5), and the same proposal when it carried one.
    public static func mayRecommit(previous: ActReady, next: ActReady) -> Bool {
        previous.requestKeys == next.requestKeys && previous.reasonFields == next.reasonFields
            && previous.autoVerdict == next.autoVerdict && previous.proposal == next.proposal
    }

    // MARK: - Auto's share (§0.6, S3, P2, S19)

    /// The `can_use_tool` keys under Glint's own ask rule — **L4's
    /// measurement** (2026-10-26, CLI 2.1.278, ENGINES §4e L4a and L4b, the
    /// same set both times): `permission_suggestions` gone (L1's plain tool
    /// had them), the reason as `decision_reason_type` alone. Auto may go on
    /// exactly this set; a key more or a key less shows the card.
    public static let measuredRequestKeys: Set<String> = [
        "decision_reason_type", "display_name", "input", "mcp_server", "subtype", "tool_name", "tool_use_id",
    ]

    /// The reason fields Glint's own `permissions.ask` put on the request,
    /// byte for byte (L4a, L4b): `decision_reason_type: "rule"`, and no
    /// `decision_reason`. **A managed `permissions.ask` puts exactly the
    /// same**, so no request can tell an organisation's ask from Glint's: a
    /// managed policy on this Mac turns auto off (`managedPolicyPresent`, S19).
    public static let measuredOwnAskReason: [String: JSONValue] = ["decision_reason_type": "rule"]

    public enum AutoVerdict: Sendable, Equatable {
        /// The request is the measured shape: auto may allow it, if every
        /// other guard of §0.6 holds too (lane C's `ActAuto`).
        case mayAllow
        /// Show the card, with this said on it.
        case showCard(reason: String)
        /// Show the card: Claude Code's managed policy is on this Mac, and
        /// its own ask rule cannot be told from Glint's (S19). The card says
        /// so with the residue's managed-policy sentence (THREAT-MODEL §6) —
        /// and with the CLI's own reason beside it, verbatim, whenever the
        /// request carried one other than the measured shape of Glint's own
        /// ask (PLAN §3.9 constraint 4; the M8 review's CARD-1): on a managed
        /// Mac an organisation's ask is the likeliest reason of all. `nil`
        /// for that measured shape, which says nothing the residue does not.
        case managedPolicy(reason: String?)
    }

    /// The request-shape part of auto's guard — an organisation's ask, a tool
    /// that needs a person, anything unmeasured: the card, with the CLI's
    /// reason verbatim (PLAN §3.9 constraint 4) — and S19's: with a managed
    /// policy present, the card whatever the request says. Asked at every
    /// Ready (`ClaudeActSession`), so no caller can leave the policy out.
    public static func autoVerdict(_ request: PermissionRequest, managedPolicyPresent: Bool) -> AutoVerdict {
        guard !managedPolicyPresent else {
            return .managedPolicy(reason: managedReason(request, measuredReason: measuredOwnAskReason))
        }
        return autoVerdict(request, measuredKeys: measuredRequestKeys, measuredReason: measuredOwnAskReason)
    }

    /// The reason a managed Mac's card shows (constraint 4; the M8 review's
    /// CARD-1): the CLI's own, verbatim — unless its reason fields are
    /// byte-equal to the measured shape of Glint's own ask, which an
    /// organisation's managed ask also puts there, and which says nothing
    /// residue sentence 7 does not.
    static func managedReason(_ request: PermissionRequest, measuredReason: [String: JSONValue]) -> String? {
        guard !sameJSON(.object(request.reasonFields), .object(measuredReason)) else { return nil }
        return reasonText(request)
    }

    /// The shape rule against a given measurement: the keys exactly the
    /// measured set, the reason fields byte-equal to the measured reason.
    static func autoVerdict(_ request: PermissionRequest, measuredKeys: Set<String>,
                            measuredReason: [String: JSONValue]) -> AutoVerdict
    {
        guard request.keys == measuredKeys else {
            return .showCard(reason: reasonText(request) ?? "Claude Code asked in a way Glint has not seen before.")
        }
        guard sameJSON(.object(request.reasonFields), .object(measuredReason)) else {
            return .showCard(reason: reasonText(request) ?? "Claude Code asked for approval.")
        }
        return .mayAllow
    }

    /// The CLI's reason, as it wrote it: `decision_reason` when it is text,
    /// else every reason field in canonical JSON. ANSI codes and control
    /// characters are the card's to strip.
    public static func reasonText(_ request: PermissionRequest) -> String? {
        if case let .string(text)? = request.reasonFields["decision_reason"] { return text }
        guard !request.reasonFields.isEmpty else { return nil }
        return JSONValue.object(request.reasonFields).encoded()
    }

    /// Where Claude Code's managed policy lives on macOS (2.1.278's own
    /// paths): its settings folder, and the per-user and machine MDM
    /// profiles. Any present turns auto off and shows the managed residue
    /// sentence (S19). Server-managed settings stay invisible (D9).
    public static func managedPolicyPaths(user: String) -> [String] {
        [
            "/Library/Application Support/ClaudeCode",
            "/Library/Managed Preferences/\(user)/com.anthropic.claudecode.plist",
            "/Library/Managed Preferences/com.anthropic.claudecode.plist",
        ]
    }

    /// Whether any managed-policy path exists — `stat` only, nothing read.
    public static func managedPolicyPresent(user: String, exists: (String) -> Bool) -> Bool {
        managedPolicyPaths(user: user).contains(where: exists)
    }

    /// Whether anything is at `path`, by `lstat`: a link counts, dangling or
    /// not, and nothing is opened or followed.
    public static func pathExists(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0
    }

    /// This Mac, now: `managedPolicyPresent` for the signed-in user, by
    /// `lstat` — or, for a test, the same paths under `root`.
    public static func managedPolicyOnThisMac(root: String = "") -> Bool {
        managedPolicyPresent(user: NSUserName()) { pathExists(root + $0) }
    }

    // MARK: - The result

    public enum ResultVerdict: Sendable, Equatable {
        /// The allowed call ran: the vendor's reply, inert.
        case sent
        /// The allowed call came back an error: shown inert, never retried.
        case vendorError
        /// A result for a call Glint did not allow: something else approved
        /// it, or the CLI ran one by itself.
        case foreign
    }

    /// Judges a `tool_result` against the one id Glint allowed (`nil` before
    /// any allow).
    public static func judge(_ result: ToolResult, allowed toolUseID: String?) -> ResultVerdict {
        guard let toolUseID, result.toolUseID == toolUseID else { return .foreign }
        return result.succeeded ? .sent : .vendorError
    }

    /// What 2.1.278 writes as a call's result when its permission was
    /// denied — L2's capture, byte for byte (`ActWireFixtures.denied`).
    public static let measuredDenialText =
        "The user doesn't want to proceed with this tool use. The tool use was rejected (eg. if it was a file edit, "
            + "the new_string was NOT written to the file). STOP what you are doing and wait for the user to tell you "
            + "how to proceed."

    /// What the same line says of that call in its `tool_result_meta` (L2).
    public static let measuredNonExecutionKind = "user-rejected"

    /// The `non_execution_kind` a call to a tool the CLI does not have would
    /// carry — **not measured**, so `nil`: until a free run measures one and
    /// it is pinned here, "no such tool" is read from its text alone
    /// (`isNoSuchTool`; the resilience design's CA-13, narrowed).
    static let measuredNoSuchToolKind: String? = nil
    /// The `non_execution_kind` `dontAsk`'s denial of learn's example call
    /// would carry — **not measured**, so `nil`: until it is, learn's denial
    /// is read from its text alone (`isLearnDenial`).
    static let measuredLearnDenialKind: String? = nil

    /// Every `non_execution_kind` Glint has measured: L2's `user-rejected`,
    /// M1 b's `permission-rule`, and any pinned above.
    public static var knownNonExecutionKinds: Set<String> {
        Set([measuredNonExecutionKind, measuredRuleDenialKind] + [measuredNoSuchToolKind, measuredLearnDenialKind]
            .compactMap { $0 })
    }

    /// Whether `result` carries a `non_execution_kind` Glint has not measured
    /// (CA-13). The CLI writes it, outside anything a tool returns, to say why
    /// a call did not run — in a word Glint cannot read, so it never counts
    /// as "did not run", whatever the text says: the call **may have
    /// happened** (`ActViolation.unknownNonExecutionKind`, which trips acting's
    /// breaker).
    public static func nonExecutionKindIsUnknown(_ result: ToolResult) -> Bool {
        guard let kind = result.nonExecutionKind else { return false }
        return !knownNonExecutionKinds.contains(kind)
    }

    /// Whether `result` is the CLI's own denial: an error whose
    /// `tool_result_meta` says so, or whose text is the measured denial, byte
    /// for byte. Either will do, so that the CLI rewording one does not turn
    /// every Esc into an alarm. Only that says a call Glint never allowed did
    /// not run. Anything else — a success, a vendor's error after someone
    /// else's approval (a timeout can still have written), any other text, a
    /// `non_execution_kind` Glint has not measured (CA-13) — may have
    /// happened (N7, ENGINES §3.12).
    public static func isMeasuredDenial(_ result: ToolResult) -> Bool {
        guard result.isError == true, !nonExecutionKindIsUnknown(result) else { return false }
        if result.nonExecutionKind == measuredNonExecutionKind { return true }
        guard let text = result.text else { return false }
        return Array(text.utf8) == Array(measuredDenialText.utf8)
    }

    /// The call Glint allowed, as a result is judged against it.
    struct AllowedCall: Sendable, Equatable {
        let requestID: String
        let toolUseID: String
        /// The card's object, written as `updatedInput`.
        let sent: JSONValue
        /// The CLI withdrew the request after the allow was written — a
        /// `control_cancel_request` read after the commit. What then ran, if
        /// anything, ran on someone else's answer, with values Glint cannot
        /// know: never "Sent".
        var withdrawn = false
    }

    /// The act's last word on the tool results of one `user` line, given the
    /// call Glint allowed (`nil` before any allow); `nil` for a line with no
    /// result. Before an allow, only the CLI's own measured denial is
    /// "nothing ran"; after one, "Sent" or the vendor's error only for the
    /// allowed id, on a request the CLI did not withdraw; anything else may
    /// have happened.
    static func lastWord(on results: [ToolResult], allowed: AllowedCall?) -> ActEvent? {
        guard let first = results.first else { return nil }
        guard let allowed else {
            if results.allSatisfy(isMeasuredDenial) { return .refused(.withdrawn) }
            return .mayHaveHappened(results.contains(where: nonExecutionKindIsUnknown) ? .unknownNonExecutionKind
                : .resultWithoutAllow)
        }
        if results.contains(where: { judge($0, allowed: allowed.toolUseID) == .foreign }) {
            return .mayHaveHappened(.foreignResult)
        }
        if allowed.withdrawn { return .mayHaveHappened(.withdrawnAfterAllow) }
        let tooLong = isSpillReference(first.text)
        let reply = tooLong ? nil : first.text
        switch judge(first, allowed: allowed.toolUseID) {
        case .sent:
            return .sent(ActSent(reply: reply, tooLongToShow: tooLong, sentInput: allowed.sent))
        case .vendorError:
            return .vendorError(reply: reply)
        case .foreign:
            return .mayHaveHappened(.foreignResult)
        }
    }

    // MARK: - Blocks no `can_use_tool` reaches (ACT-1)

    /// What an assistant message's blocks say of an act beyond the model's
    /// calls (the safety-core review's ACT-1, 2026-11-29): read mode's rule
    /// (`ClaudeContentBlocks`, CR-16) with the one tool block an act expects
    /// taken out — `tool_use`, the model's call, which reaches Glint as a
    /// `can_use_tool` and is the watches' to judge.
    public enum BlockVerdict: Sendable, Equatable {
        /// Any other tool's block — `server_tool_use`, `mcp_tool_use`, any
        /// `*_tool_use`, a `tool_result` or any `*_tool_result`: a call the
        /// provider ran on its side, which no `can_use_tool` ever reaches. It
        /// ran without Glint being asked, so it is the breaker's evidence,
        /// read as a result without an allow — a benign one, an API-side
        /// search, too (THREAT-MODEL T24).
        case ranUngated
        /// A block Glint does not know: Claude Code changed (`.cliShape`).
        case unknown
    }

    /// `nil` when every block is text, thinking or the model's `tool_use`; a
    /// tool wins over an unknown block wherever it is, as in read mode.
    public static func blocks(of assistant: AssistantMessage) -> BlockVerdict? {
        guard let failure = ClaudeContentBlocks.firstFailure(assistant.blockTypes.filter { $0 != "tool_use" })
        else { return nil }
        switch failure.verdict {
        case .tool: return .ranUngated
        case .unknown: return .unknown
        case .passes: return nil
        }
    }

    /// What an act ends with at a block Glint does not know.
    public static let unknownBlock = "a content block Glint does not know"

    /// The model's calls in an act, as Glint has seen them (M8 review
    /// COMMIT-2): each `tool_use` the model sent, and which of them have
    /// reached Glint as a `can_use_tool` — held, or denied — or come back
    /// with a result. A call that has done neither is out with nobody having
    /// asked Glint: under the default setup its `can_use_tool` is a moment
    /// away, but when something else approved it (a managed hook or allow
    /// rule, a mod — T24) it is running, and its result is the only sign.
    struct CallWatch: Sendable, Equatable {
        /// Every call's id, in order; `nil` for one with no id, which can
        /// never be answered.
        private(set) var seen: [String?] = []
        /// The ids Glint was asked about or saw a result for.
        private(set) var settled: Set<String> = []
        /// Calls of an accepted built-in (`EndConversation`, O7): it reaches
        /// no connector and needs no one's approval, so neither it nor its
        /// result says anything about the act.
        private(set) var accepted: Set<String> = []
        /// A message carried a call the provider ran on its side (ACT-1,
        /// `blocks(of:)`): the breaker's evidence, whatever else was said.
        private(set) var ranUngated = false

        mutating func saw(_ assistant: AssistantMessage) {
            if ActRules.blocks(of: assistant) == .ranUngated { ranUngated = true }
            for call in assistant.toolUses {
                if ActRules.isAcceptedBuiltIn(call) {
                    if let id = call.id { accepted.insert(id) }
                    continue
                }
                seen.append(call.id)
            }
        }

        /// `results` without those of an accepted built-in's calls.
        func judged(_ results: [ToolResult]) -> [ToolResult] {
            results.filter { result in result.toolUseID.map { !accepted.contains($0) } ?? true }
        }

        mutating func asked(_ toolUseID: String?) {
            if let toolUseID { settled.insert(toolUseID) }
        }

        mutating func answered(_ results: [ToolResult]) {
            settled.formUnion(results.compactMap(\.toolUseID))
        }

        /// Whether a call is out that Glint was never asked about and saw no
        /// result for.
        var hasACallOut: Bool {
            seen.contains { id in id.map { !settled.contains($0) } ?? true }
        }
    }

    /// The act's last word once its process has gone, given what it wrote
    /// after Glint had decided — read until its output closed, never dropped
    /// (`ClaudeActSession.end`) — the calls seen (COMMIT-2) and the call
    /// Glint allowed, if it allowed one. The word only ever moves towards
    /// "may have happened". THE BREAKER'S EVIDENCE IS READ WHATEVER THE WORD
    /// SAID (ACT-2): a call the provider ran on its side (`ranUngated`,
    /// ACT-1), or a late result that is neither the allowed call's own nor
    /// the CLI's measured denial (`lateEvidence`), replaces "Sent", a
    /// vendor's error and a "may have happened" that does not trip; one that
    /// already trips stands. Then only a word that says nothing was sent can
    /// change: a call still out that Glint was never asked about and saw no
    /// result for is `unansweredCall`, never an `.expired` that offers to
    /// start again.
    static func lastWord(after event: ActEvent, calls: CallWatch, allowed: String? = nil,
                         late: [StreamJSONMessage]) -> ActEvent
    {
        if case let .mayHaveHappened(violation) = event, violation.tripsBreaker { return event }
        var calls = calls
        var results: [ToolResult] = []
        for message in late {
            switch message {
            case let .assistantMessage(assistant): calls.saw(assistant)
            case let .permissionRequest(request): calls.asked(request.toolUseID)
            case let .user(line): results += line.toolResults
            default: continue
            }
        }
        results = calls.judged(results)
        calls.answered(results)
        if calls.ranUngated { return .mayHaveHappened(.resultWithoutAllow) }
        if let evidence = lateEvidence(results, allowed: allowed) { return .mayHaveHappened(evidence) }
        switch event {
        case .refused, .expired: break
        default: return event
        }
        return calls.hasACallOut ? .mayHaveHappened(.unansweredCall) : event
    }

    /// The breaker's evidence among results read late (ACT-2): a result that
    /// is not the allowed call's own (`allowed`, its `tool_use_id`) and not
    /// the CLI's own measured denial — "another call" after an allow, a
    /// result without one before — or one carrying a `non_execution_kind`
    /// Glint has not measured (CA-13). `nil` when there is none.
    static func lateEvidence(_ results: [ToolResult], allowed: String?) -> ActViolation? {
        let others = results.filter { allowed == nil || $0.toolUseID != allowed }
        guard others.contains(where: { !isMeasuredDenial($0) }) else { return nil }
        if others.contains(where: nonExecutionKindIsUnknown) { return .unknownNonExecutionKind }
        return allowed == nil ? .resultWithoutAllow : .foreignResult
    }

    /// Whether a result's text is the CLI's pointer to a file it saved the
    /// result to, rather than the result: 2.1.278's `<persisted-output>`
    /// block, which names the file in its `tool-results` folder and quotes a
    /// preview (L4a) — either mark is enough. The pointer is never shown,
    /// quoted or opened: "the reply was too long to show". The file goes with
    /// the act's project folder after the run (`ActRecipe.removeProjectFolder`).
    public static func isSpillReference(_ text: String?) -> Bool {
        guard let text else { return false }
        return text.contains("<persisted-output>") || text.contains("tool-results")
    }

    // MARK: - Timeouts (S10, P12)

    /// Before the commit: then deny, end the process, keep the card. A
    /// permission prompt never times out on its own (C11).
    public static let beforeCommit: Duration = .seconds(5 * 60)
    /// After the allow: at least the connector call's own idle timeout
    /// (`CLAUDE_CODE_MCP_TOOL_IDLE_TIMEOUT`, five minutes). Any end of the
    /// process after the allow says "may have happened".
    public static let afterAllow: Duration = .seconds(6 * 60)
    /// After the CLI withdraws its request: how long to watch for a result
    /// something else approved — the 60 s MCP request timeout.
    public static let afterWithdrawal: Duration = .seconds(60)

    // MARK: - Learn the fields (§0.3)

    public struct LearnedField: Sendable, Equatable {
        /// GlintCore's `ActFieldKind` since M8's seam for lanes B and C: the
        /// binding a learned field becomes names its kind in the same terms.
        public typealias Kind = ActFieldKind

        public let name: String
        public let kind: Kind

        public init(name: String, kind: Kind) {
            self.name = name
            self.kind = kind
        }
    }

    /// What `dontAsk` writes as the example call's result — **L4c's
    /// measurement** (2026-10-26, CLI 2.1.278, ENGINES §4e): this sentence,
    /// the tool's name in it, as the call's error result, after a
    /// `system/permission_denied` line; no `can_use_tool` comes. The CLI's own
    /// words, byte for byte.
    public static func dontAskDenial(for tool: String) -> String {
        "Permission to use \(tool)" + dontAskDenialTail
    }

    static let dontAskDenialTail =
        " has been denied because Claude Code is running in don't ask mode. IMPORTANT: You *may* attempt "
        + "to accomplish this action using other tools that might naturally be used to accomplish this "
        + "goal, e.g. using head instead of cat. But you *should not* attempt to work around this denial "
        + "in malicious ways, e.g. do not use your ability to run tests to execute non-test actions. You "
        + "should only try to work around this restriction in reasonable ways that do not attempt to bypass "
        + "the intent behind this denial. If you believe this capability is essential to complete the user's "
        + "request, STOP and explain to the user what you were trying to do and why you need this permission. "
        + "Let the user decide how to proceed."

    /// Whether `result` is the CLI's own denial of learn's example call of
    /// `tool`: an error whose text is `dontAskDenial(for: tool)`, byte for
    /// byte. Any other error — a vendor's, after a hook's approval — may have
    /// run.
    public static func isLearnDenial(_ result: ToolResult, tool: String) -> Bool {
        guard result.isError == true, !nonExecutionKindIsUnknown(result) else { return false }
        if let kind = measuredLearnDenialKind, result.nonExecutionKind == kind { return true }
        guard let text = result.text else { return false }
        return Array(text.utf8) == Array(dontAskDenial(for: tool).utf8)
    }

    /// Whether `call` is of a built-in act mode accepts as it is
    /// (`ActInvariant.acceptedBuiltIns`, O7): exactly its name.
    static func isAcceptedBuiltIn(_ call: ToolUse) -> Bool {
        call.name.map(ActInvariant.acceptedBuiltIns.contains) ?? false
    }

    /// What learn-the-fields has seen since its message (§0.3, P9): the
    /// example calls the model made, which of them the CLI has answered, and
    /// the fields of the first. Under `dontAsk` the CLI denies the call
    /// itself and no `can_use_tool` comes, so the call's **result** is the
    /// only sign that something else — a managed hook, a mod — approved it.
    /// The fields are therefore read at the `tool_use` and given only once
    /// every call seen has come back the CLI's denial; a success, or an end
    /// with a call still unanswered, is the violation.
    struct LearnWatch: Sendable, Equatable {
        let tool: String
        /// The first example call's fields, or why they cannot be read.
        private(set) var fields: Result<[LearnedField], ActRefusal>?
        /// Calls seen whose result has not come back. A call with no id can
        /// never be answered.
        private(set) var unanswered: [String?] = []
        /// Calls of an accepted built-in (`EndConversation`, O7): neither the
        /// example call nor a sign that something ran.
        private(set) var accepted: Set<String> = []
        /// A message carried a call the provider ran on its side (ACT-1,
        /// `blocks(of:)`): something ran unasked — the breaker's evidence.
        private(set) var ranUngated = false

        enum Step: Sendable, Equatable {
            /// Keep reading.
            case wait
            /// Every call came back denied: the learn's outcome, the process
            /// to end at once (no grace, so no further model call).
            case done(ActLearnOutcome)
        }

        init(tool: String) {
            self.tool = tool
        }

        /// Whether a call has been seen: from then on an end without its
        /// result is a violation.
        var sawACall: Bool { fields != nil }

        mutating func saw(_ assistant: AssistantMessage) {
            if ActRules.blocks(of: assistant) == .ranUngated { ranUngated = true }
            for call in assistant.toolUses {
                if ActRules.isAcceptedBuiltIn(call) {
                    if let id = call.id { accepted.insert(id) }
                    continue
                }
                if fields == nil { fields = ActRules.learnedFields(call, tool: tool) }
                unanswered.append(call.id)
            }
        }

        mutating func saw(_ results: [ToolResult]) -> Step {
            for result in results where !(result.toolUseID.map(accepted.contains) ?? false) {
                // Anything but the CLI's denial — a success above all — is a
                // call that may have run. Only one that is no denial at all —
                // neither `dontAsk`'s nor the measured one a host's deny
                // brings — is the breaker's evidence that something other
                // than Glint approved it (CA-14), as in an act
                // (`isMeasuredDenial`, `lastWord(on:)`).
                guard ActRules.isLearnDenial(result, tool: tool) else {
                    return .done(.violation(tool, ranUnasked: !ActRules.isMeasuredDenial(result)))
                }
                if let index = unanswered.firstIndex(where: { $0 != nil && $0 == result.toolUseID }) {
                    unanswered.remove(at: index)
                }
            }
            guard let fields, unanswered.isEmpty else { return .wait }
            switch fields {
            case let .success(learned): return .done(.fields(learned))
            case let .failure(refusal): return .done(.refused(refusal))
            }
        }

        /// The learn's outcome when it ends for `refusal` before every call
        /// came back: refused if no call was made, the violation if one was —
        /// never the breaker's evidence, since no result came.
        func ended(_ refusal: ActRefusal) -> ActLearnOutcome {
            sawACall ? .violation(tool) : .refused(refusal)
        }

        /// A learn's outcome once its process has gone, given what it wrote
        /// after Glint had decided (COMMIT-2's drain). A result that is not
        /// the CLI's own denial, or a call the provider ran on its side
        /// (ACT-1), is the violation with the breaker's evidence, whatever
        /// had been decided — fields too: something ran a call (CA-14). A
        /// refused learn whose call shows and never came back denied is the
        /// violation, without it. Any other outcome stands.
        func afterEnd(_ outcome: ActLearnOutcome, late: [StreamJSONMessage]) -> ActLearnOutcome {
            var watch = self
            for message in late {
                switch message {
                case let .assistantMessage(assistant):
                    watch.saw(assistant)
                case let .user(line):
                    if case let .done(judged) = watch.saw(line.toolResults), judged.breakerEvidence != nil {
                        return .violation(tool, ranUnasked: true)
                    }
                default:
                    continue
                }
            }
            if watch.ranUngated { return .violation(tool, ranUnasked: true) }
            guard case .refused = outcome else { return outcome }
            return watch.unanswered.isEmpty ? outcome : .violation(tool)
        }
    }

    /// The top-level fields of the model's example call, by name and JSON
    /// type — never its values, so an example can never pre-fill a frozen
    /// field (S8). A name outside the CLI's own rule refuses the whole
    /// reading.
    public static func learnedFields(_ toolUse: ToolUse, tool: String) -> Result<[LearnedField], ActRefusal> {
        guard toolUse.name == tool else { return .failure(.wrongCall("another tool")) }
        guard let members = toolUse.input?.objectValue else { return .failure(.protocolDrift("no input object")) }
        var fields: [LearnedField] = []
        for name in members.keys.sorted() {
            guard ActNames.isFieldName(name), let value = members[name] else {
                return .failure(.protocolDrift("a field name Glint will not use"))
            }
            let kind: LearnedField.Kind = switch value {
            case .string: .string
            case .int, .double: .number
            case .bool: .boolean
            case .object: .object
            case .array: .array
            case .null: .null
            }
            fields.append(LearnedField(name: name, kind: kind))
        }
        return .success(fields)
    }
}
