//  ActRules+Conversation.swift — the rules an act conversation's calls are
//  held to (the owner's block of 2026-11-12; the build spec §1.2–§1.4, as the
//  M1 measurement of the same day corrected it).
//
//  A conversation holds every call its rules ask about, many per process, and
//  Claude chose each one. So the gate does not hold a call to a constant: it
//  routes it — the account connector, a server and a tool of the scope's, ids
//  present — and reads its input as a proposal (`ActProposal.held`), which
//  becomes the constant `fit` holds the commit to.
//
//  Two ways to say no. Routing that is wrong ENDS the conversation: deny with
//  `interrupt`, the process exits, nothing held is sent — the CLI or someone
//  else's rule asked about a call no scope of Glint's could have made. Anything
//  the user decides, and an input Glint cannot show, REFUSES THE CALL: deny
//  without `interrupt`, with a message Claude reads, and the conversation goes
//  on (M1 b: the turn and the process live, and a revised call brings a new
//  `can_use_tool`).
//
//  THE LEDGER (`CallLedger`) is every call of a turn by its `tool_use_id`, and
//  what each came to: a read the rules let run, an asked call not yet asked
//  about, held, allowed, denied, withdrawn. It judges every `tool_result`
//  against that, so "Sent" is said only of a call Glint allowed, "nothing was
//  sent" only where the CLI says so, and anything else ends the conversation as
//  "may have happened". Holds are sequential on 2.1.278 (M1 d: two calls in one
//  message bring the second `can_use_tool` only once the first is answered),
//  but the ledger keeps any number.
//
//  It answers nothing and writes nothing; the session runs it.

import Foundation
import GlintCore

extension ActRules {
    /// A conversation's answer to one `can_use_tool`.
    public enum ConversationGate: Sendable, Equatable {
        /// Hold it for the user: the target `fit` answers to at the commit,
        /// the proposal the card is drawn from, and whether Glint's own rules
        /// asked (`ActReady.askedByGlint`).
        case hold(ActTarget, ActProposal, askedByGlint: Bool)
        /// Deny it without `interrupt`, with `message` for Claude: the
        /// conversation goes on.
        case refuseCall(ActRefusal, message: String)
        /// Deny it with `interrupt`, and end the conversation.
        case end(ActRefusal)
    }

    /// What Claude reads when a call's input holds what the card cannot show.
    public static let hiddenMessage = "Glint did not send this call: a value holds characters a person cannot see."

    /// What Claude reads when a call's input is not one Glint can hold.
    public static let deviationMessage =
        "Glint did not send this call: its input is not one Glint can show the user. Nothing was sent."

    /// What Claude reads when the user pressed the card's Cancel —
    /// `Tools/spike-act.py`'s `CONVERSATION_DECLINE_MESSAGE`, which M1 sent and
    /// read back byte for byte.
    public static let declineMessage =
        "The user declined this call. Nothing was sent. Do not try it again unless they ask."

    /// What Claude reads when the card waited past `beforeCommit`.
    public static let expiredMessage = "The user did not answer in time. Nothing was sent."

    /// What a typed change opens with — the spike's
    /// `CONVERSATION_CHANGE_PREFIX`, which M1 sent.
    public static let changePrefix = "The user wants a change: "

    /// The longest typed change, in Unicode scalars: refused, never cut.
    public static let changeScalarCap = 2_000

    /// What Claude reads for the user's typed change: the words, trimmed,
    /// after `changePrefix`. `nil` for no words, or more than the cap.
    public static func changeMessage(_ words: String) -> String? {
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.unicodeScalars.count <= changeScalarCap else { return nil }
        return changePrefix + trimmed
    }

    /// `deny` **without** `interrupt`, with `message` for Claude: the call does
    /// not run, the turn goes on and Claude reads why (M1 b).
    public static func denyContinuing(requestID: String, message: String) -> String? {
        line(requestID: requestID, response: ["behavior": "deny", "message": .string(message)])
    }

    /// What 2.1.278 writes in a denied call's `tool_result_meta` when the deny
    /// carried no `interrupt` (M1 b) — and when its own rule denied the call
    /// (`dontAsk`, L4c).
    public static let measuredRuleDenialKind = "permission-rule"

    /// Whether the CLI itself says a call did not run: an error whose
    /// `tool_result_meta` says so — `user-rejected` (a deny with interrupt,
    /// L2) or `permission-rule` (a deny without it, M1 b) — or whose text is
    /// L2's denial. The meta is the CLI's, outside anything a tool returns.
    static func cliDidNotRun(_ result: ToolResult) -> Bool {
        guard result.isError == true else { return false }
        return isMeasuredDenial(result) || result.nonExecutionKind == measuredRuleDenialKind
    }

    /// Whether `result`, for a call Glint denied with `message`, confirms the
    /// denial: an error, and the CLI's own word that it did not run
    /// (`cliDidNotRun`) or Glint's own message back byte for byte — which is
    /// what M1 b measured a deny without interrupt to come back as. Either
    /// will do, so the CLI rewording one never turns a change into an alarm.
    /// Anything else may have happened.
    public static func isConfirmedDenial(_ result: ToolResult, message: String) -> Bool {
        guard result.isError == true, !nonExecutionKindIsUnknown(result) else { return false }
        if cliDidNotRun(result) { return true }
        guard let text = result.text else { return false }
        return Array(text.utf8) == Array(message.utf8)
    }

    /// What 2.1.278 hands back for a call to a tool it does not have — one the
    /// process never loaded, a tool set to Never (`--disallowedTools`), a name
    /// Claude guessed — before any permission check, so no `can_use_tool`
    /// comes and nothing runs (read from its binary: `uG` and the streaming
    /// executor's `addTool`): an error with no `tool_result_meta`, this, the
    /// name, its hint (`. …`) or nothing, then `</tool_use_error>`.
    static let noSuchToolPrefix = "<tool_use_error>Error: No such tool available: "
    static let noSuchToolSuffix = "</tool_use_error>"

    /// Whether `result` is the CLI's own "no such tool" for a call to `name`,
    /// byte for byte as 2.1.278 writes it: an error, no meta, the prefix and
    /// that very name — not a longer one it begins — then the hint's `. ` or
    /// the closing tag, and the closing tag last. Anything else — a success,
    /// a vendor's error, the text with another name — is not.
    static func isNoSuchTool(_ result: ToolResult, name: String) -> Bool {
        // No meta, as 2.1.278 writes it — or one pinned once measured
        // (CA-13, `measuredNoSuchToolKind`, unmeasured today).
        let kindHolds = result.nonExecutionKind == nil
            || (measuredNoSuchToolKind != nil && result.nonExecutionKind == measuredNoSuchToolKind)
        guard result.isError == true, kindHolds, !name.isEmpty, let text = result.text else {
            return false
        }
        let bytes = Array(text.utf8)
        let head = Array((noSuchToolPrefix + name).utf8)
        let tail = Array(noSuchToolSuffix.utf8)
        guard bytes.starts(with: head), bytes.count >= head.count + tail.count,
              Array(bytes.suffix(tail.count)) == tail
        else { return false }
        let rest = bytes.dropFirst(head.count)
        return rest.starts(with: tail) || rest.starts(with: Array(". ".utf8))
    }

    /// The gate's checks, in the spec's order: the id; the account connector;
    /// a server of the scope's; a tool the process loaded, under that
    /// server's prefix; the tool use's id — each wrong one ends the
    /// conversation. Then the input: not an object, a hidden character Glint
    /// would have to send, or no binding — the call is refused and the
    /// conversation goes on. Otherwise the call is held.
    public static func conversationGate(_ request: PermissionRequest, scope: ActConversationScope)
        -> ConversationGate
    {
        // A shape Glint cannot read is Claude Code having changed (CA-10).
        if let unreadable = unreadable(request) { return .end(unreadable) }
        // Trust rests on the source, never on a name a user's own server could
        // share (research §2.4 rule 2).
        guard request.serverSource == "claudeai" else { return .end(.wrongCall("not an account connector")) }
        guard let server = request.serverName, scope.servers.contains(server) else {
            return .end(.wrongCall("another server"))
        }
        guard let tool = request.toolName, scope.loaded.contains(tool), tool.hasPrefix(ActNames.prefix(of: server))
        else { return .end(.wrongCall("not a tool of this conversation")) }
        guard let input = request.input else { return .refuseCall(.deviation, message: deviationMessage) }
        // The input half is every engine's (`heldInput`, lane N).
        switch heldInput(engine: .claude, connection: server, tool: tool, input: input) {
        case let .refuse(refusal, message):
            return .refuseCall(refusal, message: message)
        case let .proposal(proposal):
            guard let target = try? ActTarget(binding: proposal.binding) else {
                return .refuseCall(.deviation, message: deviationMessage)
            }
            return .hold(target, proposal, askedByGlint: scope.asked.contains(tool))
        }
    }

    // MARK: - Timeouts of a conversation

    /// A turn that has written nothing for this long, with nothing of Glint's
    /// pending — no card held, no allowed call out — has stalled: past the
    /// connector call's own idle timeout. Counted from the CLI's last line or
    /// Glint's last deny, never across the user's time at a card.
    public static let turnSilence: Duration = .seconds(6 * 60)
    /// An idle conversation is closed after this long (T25).
    public static let conversationIdle: Duration = .seconds(10 * 60)

    // MARK: - The last word

    /// A conversation's last word once its process has gone, given what it
    /// wrote after Glint had decided — read until its output closed, never
    /// dropped (`ClaudeActSession.end`) — and the ledger (COMMIT-2). The word
    /// only ever moves towards "may have happened". THE BREAKER'S EVIDENCE IS
    /// READ WHATEVER THE WORD SAID (ACT-2): a call the provider ran on its
    /// side (ACT-1), or a late result the ledger ends on with a violation
    /// that trips, replaces a "may have happened" that does not trip; one
    /// that already trips stands. Then only a word that says nothing was sent
    /// can change: a late result the ledger cannot call a denial or a
    /// lookup, an allowed call still out, or an asked call nobody asked Glint
    /// about and no result came for.
    static func lastWord(after word: ActConversationEnd, ledger: CallLedger,
                         late: [StreamJSONMessage]) -> ActConversationEnd
    {
        if case let .mayHaveHappened(violation) = word, violation.tripsBreaker { return word }
        var ledger = ledger
        var ended: ActViolation?
        for message in late {
            switch message {
            case let .assistantMessage(assistant):
                _ = ledger.saw(assistant)
            case let .permissionRequest(request):
                // Asked, and never answered: the CLI waits for Glint, so the
                // call does not run on that request.
                _ = ledger.held(request)
            case let .user(line):
                for result in line.toolResults {
                    if case let .end(violation) = ledger.result(result) { ended = CallLedger.kept(ended, violation) }
                }
            default:
                continue
            }
        }
        if ledger.ranUngated { return .mayHaveHappened(.resultWithoutAllow) }
        if let ended, ended.tripsBreaker { return .mayHaveHappened(ended) }
        if case .mayHaveHappened = word { return word }
        if let ended { return .mayHaveHappened(ended) }
        if ledger.hasAllowedOutstanding { return .mayHaveHappened(.endedAfterAllow("the process ended")) }
        if ledger.hasUnaskedCallOut { return .mayHaveHappened(.unansweredCall) }
        return word
    }

    /// The breaker's evidence in what a process wrote before any message of
    /// Glint's (the safety-core review's ACT-3): the lines its pre-flight
    /// read that carry a call or a result, and every one it wrote while it
    /// was being ended. Glint had allowed nothing, so each is judged by the
    /// rule of the flow it was spawned for — a conversation's ledger, under
    /// which a read its rules let run unasked is no evidence; learn's watch;
    /// a bound act's, discovery's — and is the evidence only when that rule
    /// trips the breaker. `nil` otherwise: the refusal stands.
    static func preflightEvidence(_ purpose: ActRecipe.Purpose, lines: [StreamJSONMessage]) -> ActViolation? {
        let word: ActViolation? = switch purpose {
        case let .conversation(scope):
            if case let .mayHaveHappened(violation) = lastWord(after: .refused(.cancelled),
                                                               ledger: CallLedger(scope: scope), late: lines)
            { violation } else { nil }
        case let .learn(target):
            LearnWatch(tool: target.toolName).afterEnd(.refused(.cancelled), late: lines).breakerEvidence
        case .act, .discovery:
            if case let .mayHaveHappened(violation) = lastWord(after: .refused(.cancelled), calls: CallWatch(),
                                                               late: lines)
            { violation } else { nil }
        }
        return word.flatMap { $0.tripsBreaker ? $0 : nil }
    }
}

/// Every call of an act conversation's turn, by its `tool_use_id`, and what it
/// came to — a value the session only runs (the build spec §1.2).
struct CallLedger: Sendable, Equatable {
    enum Entry: Sendable, Equatable {
        /// A tool in `permissions.allow`: it runs unasked.
        case read
        /// Any other tool: its `can_use_tool` is due. A result before one is
        /// a call something other than Glint approved.
        case awaitingAsk
        /// A tool this process never loaded — a name Claude guessed, a Never
        /// tool: the CLI answers it itself, unrun (`ActRules.isNoSuchTool`),
        /// and any other result is a call something other than Glint ran.
        case notLoaded(String)
        /// Held at the card for this request.
        case held(requestID: String)
        /// Glint allowed it.
        case allowed(ActRules.AllowedCall)
        /// Glint denied it, with this message for Claude.
        case denied(requestID: String, message: String)
        /// The CLI withdrew the request while it was held.
        case withdrawn(requestID: String)
        /// Its result came, and was judged.
        case done
        /// A call of an accepted built-in (`EndConversation`, O7): it reaches
        /// no connector, needs no one's approval, and whatever its result
        /// says, says nothing about a connector.
        case accepted
    }

    /// What one `tool_result` comes to.
    enum ResultStep: Sendable, Equatable {
        /// A read ran.
        case lookedUp(toolUseID: String)
        /// The allowed call ran.
        case sent(toolUseID: String, ActSent)
        /// The allowed call came back an error.
        case vendorError(toolUseID: String, reply: String?)
        /// A call Glint denied — or the CLI denied unasked — did not run.
        case denialConfirmed(toolUseID: String)
        /// A call to a tool the process never loaded: the CLI had no such
        /// tool, and the turn goes on.
        case noSuchTool(toolUseID: String)
        /// A held or withdrawn call did not run, on the CLI's own word.
        case withdrawnConfirmed(toolUseID: String, requestID: String)
        /// An accepted built-in's call came back (O7).
        case accepted(toolUseID: String)
        /// The conversation ends: it may have happened.
        case end(ActViolation)
    }

    /// What a turn's `result` comes to.
    enum TurnEndStep: Sendable, Equatable {
        /// The turn is over; these withdrawn calls ended with no result, so
        /// nothing ran.
        case ok(withdrawn: [String])
        case end(ActConversationEnd)
    }

    /// What a withdrawal (`control_cancel_request`) was of.
    enum Withdrawal: Sendable, Equatable {
        /// A held call: its `tool_use_id`.
        case held(toolUseID: String)
        /// A call Glint had already allowed: the two crossed.
        case allowed
        /// Nothing the ledger holds.
        case unknown
    }

    /// The scope's servers, the tools it lets run unasked, and every tool the
    /// process loaded.
    let servers: [String]
    let reads: Set<String>
    /// Grows only by tools that join the scope after its pre-flight
    /// (`join`, CA-15).
    private(set) var loaded: Set<String>
    private(set) var entries: [String: Entry] = [:]
    /// Calls with no id, of a tool that is not a read: never answerable.
    private(set) var unnamedAsks = 0
    /// A message carried a call the provider ran on its side (ACT-1,
    /// `ActRules.blocks(of:)`): the breaker's evidence, whatever else was
    /// said. Never cleared: the conversation ends at it.
    private(set) var ranUngated = false

    init(scope: ActConversationScope) {
        servers = scope.servers
        reads = Set(scope.allowed)
        loaded = scope.loaded
    }

    /// Tools that joined the scope after its pre-flight (CA-15): asked about
    /// like any tool not in `permissions.allow`, never read unasked.
    mutating func join(_ tools: [String]) {
        loaded.formUnion(tools)
    }

    /// The model's calls in an assistant message: a read becomes `.read` —
    /// and the lookup the popover shows, with every URL and address in its
    /// input — a tool the process never loaded `.notLoaded`, any other
    /// `.awaitingAsk`. A synthetic message never reached the model and calls
    /// nothing. Any message's blocks are read first, as read mode reads them
    /// (ACT-1): a call the provider ran on its side is `ranUngated`.
    mutating func saw(_ assistant: AssistantMessage) -> [ActLookup] {
        if ActRules.blocks(of: assistant) == .ranUngated { ranUngated = true }
        guard !assistant.isSynthetic else { return [] }
        var lookups: [ActLookup] = []
        for call in assistant.toolUses {
            let tool = call.name ?? ""
            let isRead = reads.contains(tool)
            if ActRules.isAcceptedBuiltIn(call) {
                if let id = call.id, !id.isEmpty, entries[id] == nil { entries[id] = .accepted }
                continue
            }
            guard let id = call.id, !id.isEmpty else {
                if !isRead { unnamedAsks += 1 }
                continue
            }
            guard entries[id] == nil else { continue }
            if isRead {
                entries[id] = .read
                let server = servers.first { tool.hasPrefix(ActNames.prefix(of: $0)) } ?? ""
                lookups.append(ActLookup(toolUseID: id, serverName: server, toolName: tool,
                                         addresses: Self.addresses(in: call.input)))
            } else if !tool.isEmpty, !loaded.contains(tool) {
                entries[id] = .notLoaded(tool)
            } else {
                entries[id] = .awaitingAsk
            }
        }
        return lookups
    }

    /// A `can_use_tool` the gate held. False when its call is already past
    /// asking — allowed, denied, withdrawn or done — which no CLI does: a
    /// second request for one call.
    mutating func held(_ request: PermissionRequest) -> Bool {
        guard let toolUse = request.toolUseID, let id = request.requestID else { return false }
        switch entries[toolUse] {
        case nil, .read?, .awaitingAsk?, .notLoaded?:
            entries[toolUse] = .held(requestID: id)
            return true
        default:
            return false
        }
    }

    mutating func allowed(_ call: ActRules.AllowedCall) {
        entries[call.toolUseID] = .allowed(call)
    }

    mutating func denied(toolUseID: String, requestID: String, message: String) {
        entries[toolUseID] = .denied(requestID: requestID, message: message)
    }

    /// The CLI withdrew `requestID`.
    mutating func withdrew(requestID: String) -> Withdrawal {
        for (toolUse, entry) in entries {
            switch entry {
            case let .held(id) where id == requestID:
                entries[toolUse] = .withdrawn(requestID: id)
                return .held(toolUseID: toolUse)
            case var .allowed(call) where call.requestID == requestID:
                call.withdrawn = true
                entries[toolUse] = .allowed(call)
                return .allowed
            default:
                continue
            }
        }
        return .unknown
    }

    /// Whether `toolUseID` is still allowed and waiting for its result.
    func isAllowedOutstanding(_ toolUseID: String) -> Bool {
        if case .allowed? = entries[toolUseID] { true } else { false }
    }

    /// Whether `requestID`'s call is still withdrawn and waiting.
    func isWithdrawnOutstanding(requestID: String) -> Bool {
        entries.values.contains { if case let .withdrawn(id) = $0 { id == requestID } else { false } }
    }

    /// One `tool_result`, judged.
    mutating func result(_ result: ToolResult) -> ResultStep {
        guard let id = result.toolUseID, let entry = entries[id] else { return .end(.foreignResult) }
        switch entry {
        case .read:
            entries[id] = .done
            return .lookedUp(toolUseID: id)
        case .awaitingAsk:
            // No one asked Glint: only the CLI's own word says it did not run.
            guard ActRules.cliDidNotRun(result) else { return .end(Self.ran(result)) }
            entries[id] = .done
            return .denialConfirmed(toolUseID: id)
        case let .notLoaded(name):
            // Only the CLI's own "no such tool", for this very name: a tool
            // that joined mid-turn under someone else's allow could run and
            // come back a success or a vendor's error.
            guard ActRules.isNoSuchTool(result, name: name) else { return .end(Self.ran(result)) }
            entries[id] = .done
            return .noSuchTool(toolUseID: id)
        case let .held(requestID), let .withdrawn(requestID):
            guard ActRules.cliDidNotRun(result) else { return .end(Self.ran(result)) }
            entries[id] = .done
            return .withdrawnConfirmed(toolUseID: id, requestID: requestID)
        case let .denied(_, message):
            guard ActRules.isConfirmedDenial(result, message: message) else { return .end(Self.ran(result)) }
            entries[id] = .done
            return .denialConfirmed(toolUseID: id)
        case .accepted:
            entries[id] = .done
            return .accepted(toolUseID: id)
        case let .allowed(call):
            // The commit and a withdrawal crossed: what ran ran on another
            // answer, with values Glint cannot know.
            guard !call.withdrawn else { return .end(.withdrawnAfterAllow) }
            entries[id] = .done
            let tooLong = ActRules.isSpillReference(result.text)
            let reply = tooLong ? nil : result.text
            return result.succeeded ? .sent(toolUseID: id, ActSent(reply: reply, tooLongToShow: tooLong,
                                                                   sentInput: call.sent))
                : .vendorError(toolUseID: id, reply: reply)
        case .done:
            return .end(.foreignResult)
        }
    }

    /// Why a result for a call Glint did not allow may have happened: a
    /// `non_execution_kind` Glint has not measured (CA-13), or anything else.
    static func ran(_ result: ToolResult) -> ActViolation {
        ActRules.nonExecutionKindIsUnknown(result) ? .unknownNonExecutionKind : .resultWithoutAllow
    }

    /// Which of a line's ends the conversation ends on (ACT-2): the first —
    /// unless only `next`, a later one, trips the breaker. Every result is
    /// judged; none is dropped behind an end that said less.
    static func kept(_ first: ActViolation?, _ next: ActViolation) -> ActViolation {
        guard let first else { return next }
        return !first.tripsBreaker && next.tripsBreaker ? next : first
    }

    /// The turn's `result`. An allowed call with no result may have happened;
    /// an asked call nobody asked Glint about with no result may have run
    /// elsewhere — reads in the allow list are expected to run unasked, so
    /// only an asked one counts; a card still held is a turn the CLI ended
    /// under it. Then the ledger starts the next turn empty.
    mutating func atTurnEnd() -> TurnEndStep {
        if hasAllowedOutstanding { return .end(.mayHaveHappened(.noResultAfterAllow)) }
        if hasUnaskedCallOut { return .end(.mayHaveHappened(.unansweredCall)) }
        if entries.values.contains(where: { if case .held = $0 { true } else { false } }) {
            return .end(.refused(.protocolDrift("the turn ended while a call waited")))
        }
        let withdrawn = entries.compactMap { id, entry -> String? in
            if case .withdrawn = entry { id } else { nil }
        }.sorted()
        entries = [:]
        unnamedAsks = 0
        return .ok(withdrawn: withdrawn)
    }

    /// Whether a call Glint allowed has not come back.
    var hasAllowedOutstanding: Bool {
        entries.values.contains { if case .allowed = $0 { true } else { false } }
    }

    /// Whether an asked call is out that Glint was never asked about and saw
    /// no result for — a call to a tool the process never loaded among them:
    /// the CLI answers one at once, so one with no answer is not the CLI's.
    var hasUnaskedCallOut: Bool {
        unnamedAsks > 0 || entries.values.contains {
            switch $0 {
            case .awaitingAsk, .notLoaded: true
            default: false
            }
        }
    }

    /// Whether a call of the turn may still be running — a read the rules let
    /// run, or a call Glint allowed — so the CLI could still be writing its
    /// result.
    var hasRunningCall: Bool {
        entries.values.contains {
            switch $0 {
            case .read, .allowed: true
            default: false
            }
        }
    }

    /// Every URL and address in an input's strings, each once.
    static func addresses(in input: JSONValue?) -> [String] {
        guard let input else { return [] }
        var found: [String] = []
        for (_, value) in ActProposal.leaves(of: input) {
            guard case let .string(text) = value else { continue }
            for address in ActProposal.addresses(in: text) where !found.contains(address) {
                found.append(address)
            }
        }
        return found
    }
}
