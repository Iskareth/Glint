//  ActSession.swift — the contract the act session keeps, and its values.
//
//  `ClaudeActSession` runs it on a real `claude`; `FakeActSession` plays it
//  for UI work at no cost. Neither is an `Engine`: an act is not a turn, its
//  process is spawned per act and never kept warm, and nothing of it is ever
//  replayed or recalled (M8 design §0, T25). An act conversation (the owner's
//  block of 2026-11-12) takes follow-ups on its own process, which lives no
//  longer than the popover, its idle timeout or twelve model calls a message
//  (`startConversation`, `send`, `decide`).
//
//  What follows is the bound act's order (the hidden chips, decision 234); a
//  conversation's is ClaudeActSession+Conversation.swift's.
//
//  ORDER, per act (§0 step 3): spawn → `/clear` → `init` → the act invariant →
//  the act message → the model's `tool_use` → `can_use_tool` → the gate →
//  Ready (the card) → the commit → `allow` with the card's object → the
//  vendor's `tool_result` → the process ends. Anything else at any step denies
//  with `interrupt`, ends the process and says which of two things it was:
//  REFUSED, nothing was approved; or MAY HAVE HAPPENED — after an allow, or
//  when something other than Glint answered — "check <destination>".

import Foundation
import GlintCore

/// One act, as the popover asks for it.
public struct ActRequest: Sendable, Equatable {
    public let target: ActTarget
    /// The user's own label for the destination, from binding time: what
    /// "may have happened — check …" names. Never sent anywhere.
    public let destinationLabel: String

    public init(target: ActTarget, destinationLabel: String) {
        self.target = target
        self.destinationLabel = destinationLabel
    }
}

/// The card's moment: the bound call is waiting for the user.
public struct ActReady: Sendable, Equatable {
    /// The process this Ready belongs to; a commit for another is stale.
    public let epoch: Int
    /// The `can_use_tool` request the commit answers.
    public let requestID: String
    public let toolUseID: String
    /// The request's keys and reason fields, for the card and for
    /// `ActRules.mayRecommit`.
    public let requestKeys: Set<String>
    public let reasonFields: [String: JSONValue]
    /// The request-shape part of auto's guard and S19's managed policy,
    /// asked at this Ready (`ActRules.autoVerdict`). Lane C's `ActAuto` adds
    /// the rest of §0.6; it never allows on anything but `.mayAllow`.
    public let autoVerdict: ActRules.AutoVerdict
    /// When the card turned Ready: a commit key pressed before this is
    /// dropped (`ActRules.keyMayCommit`).
    public let readyAt: ContinuousClock.Instant
    /// A conversation's held call, as a binding (`ActRules.conversationGate`);
    /// `nil` for a bound act, whose binding came first.
    public let proposal: ActProposal?
    /// Whether Glint's own rules asked for this call — the tool is in the
    /// conversation's `permissions.ask`. `false` when the tool is in
    /// `permissions.allow`: such a request can only come from someone else's
    /// rule, an organisation's ask among them, and is never sent without a
    /// press (PLAN §3.9 constraint 4). `true` for a bound act.
    public let askedByGlint: Bool
    /// Whether the step has no approve path at all: the sanitiser withheld
    /// it (`ActSanitiserReport.withheld` [Core], ChatGPT's steps only). Its
    /// card offers Turn down and typed words, never ⌘⏎ or Always allow, and
    /// the session refuses an allow for it (`ActRefusal.approvalWithheld`).
    /// Always `false` on Claude.
    public let approvalWithheld: Bool

    public init(epoch: Int, requestID: String, toolUseID: String, requestKeys: Set<String>,
                reasonFields: [String: JSONValue], autoVerdict: ActRules.AutoVerdict,
                readyAt: ContinuousClock.Instant, proposal: ActProposal? = nil, askedByGlint: Bool = true,
                approvalWithheld: Bool = false)
    {
        self.proposal = proposal
        self.askedByGlint = askedByGlint
        self.approvalWithheld = approvalWithheld
        self.epoch = epoch
        self.requestID = requestID
        self.toolUseID = toolUseID
        self.requestKeys = requestKeys
        self.reasonFields = reasonFields
        self.autoVerdict = autoVerdict
        self.readyAt = readyAt
    }
}

/// What ran, after an allow.
public struct ActSent: Sendable, Equatable {
    /// The vendor's reply — its link and id among it — shown inert and never
    /// sent to a model by Glint. `nil` when it was too long to show: the CLI
    /// saved it to a file and handed back a pointer (L4a), which is never
    /// quoted; the file is never opened, and goes with the act's project
    /// folder after the run.
    public let reply: String?
    public let tooLongToShow: Bool
    /// The object Glint sent: what the result after an auto act shows in
    /// full (§0.6).
    public let sentInput: JSONValue

    public init(reply: String?, tooLongToShow: Bool, sentInput: JSONValue) {
        self.reply = reply
        self.tooLongToShow = tooLongToShow
        self.sentInput = sentInput
    }
}

/// Why the act may have happened without Glint knowing how it ended —
/// "may have happened — check <destination>".
public enum ActViolation: Sendable, Equatable {
    /// A `tool_result` arrived for a call Glint never allowed (N7: a managed
    /// hook won the race, or a mod approved it).
    case resultWithoutAllow
    /// A `tool_result` for another call than the one allowed.
    case foreignResult
    /// A second call after the allow, before the first's result.
    case secondCallAfterAllow
    /// The CLI withdrew its request and the outcome was not seen in time.
    case withdrawnUnresolved
    /// The CLI withdrew its request after Glint's allow was written — the
    /// commit and the withdrawal crossed. What ran, if anything, ran on
    /// someone else's answer, with values Glint cannot know.
    case withdrawnAfterAllow
    /// The process ended after the allow, before the result: Glint ended it
    /// (close, sleep, quit, its own timeout, an unexpected line) or it died.
    case endedAfterAllow(String)
    /// The turn ended after the allow with no result for the call.
    case noResultAfterAllow
    /// The act ended — a cancel, the process's end, the card's timeout, a
    /// refusal — with a call of the model's out that Glint was never asked
    /// about (no `can_use_tool`) and saw no result for: something other than
    /// Glint may have approved it, and its result may only have been on its
    /// way (M8 review COMMIT-2). In a conversation, only a call of a tool the
    /// rules ask about: a read in the allow list runs unasked by design.
    case unansweredCall
    /// A result for a call Glint did not allow came back with a
    /// `non_execution_kind` Glint has not measured (the resilience design's
    /// CA-13): the CLI's word for why it did not run, in a word Glint cannot
    /// read — so it may have. It trips acting's breaker (CA-14), as
    /// `resultWithoutAllow` and `foreignResult` do: the design has an
    /// unknown kind feed the breaker (`ActViolation.breakerReason`).
    case unknownNonExecutionKind
    /// Codex reported progress on an app call Glint never answered Allow
    /// (XA-6): something other than Glint let it start. ChatGPT's act
    /// session says it; it trips acting's breaker.
    case progressWithoutAllow
    /// Something ran that Glint never approved (XA-6): an app call that
    /// completed with a result without Glint's Allow, or a web search, an
    /// image, a command or a file change completed in an act. ChatGPT's act
    /// session says it; it trips acting's breaker.
    case ranWithoutApproval

    /// The case's name alone, for the log in the clear.
    public var label: String {
        switch self {
        case .resultWithoutAllow: "resultWithoutAllow"
        case .foreignResult: "foreignResult"
        case .secondCallAfterAllow: "secondCallAfterAllow"
        case .withdrawnUnresolved: "withdrawnUnresolved"
        case .withdrawnAfterAllow: "withdrawnAfterAllow"
        case .endedAfterAllow: "endedAfterAllow"
        case .noResultAfterAllow: "noResultAfterAllow"
        case .unansweredCall: "unansweredCall"
        case .unknownNonExecutionKind: "unknownNonExecutionKind"
        case .progressWithoutAllow: "progressWithoutAllow"
        case .ranWithoutApproval: "ranWithoutApproval"
        }
    }
}

/// What an act session says about one act, in order. The stream ends after
/// the act's last word — `.sent`, `.vendorError`, `.refused`,
/// `.mayHaveHappened` or `.expired` — and, when it found one, `.spilled`.
public enum ActEvent: Sendable, Equatable {
    /// Spawned; waiting for the connector and the model's call.
    case connecting
    /// The bound call passed the gate and waits for the commit.
    case ready(ActReady)
    /// The CLI withdrew the request the card was for (`control_cancel_request`,
    /// never answered): the card closes, and the act's last word follows
    /// once Glint has seen whether anything ran (`ActRules.afterWithdrawal`).
    case withdrawing
    /// The allowed call ran.
    case sent(ActSent)
    /// The allowed call came back an error, shown inert.
    case vendorError(reply: String?)
    /// Nothing was approved; nothing was sent to the connector.
    case refused(ActRefusal)
    /// "May have happened — check <destination>."
    case mayHaveHappened(ActViolation)
    /// The card waited past `ActRules.beforeCommit`: denied, the process
    /// ended, nothing approved. The card keeps its values; a commit then
    /// starts a new process (`ActRules.mayRecommit`).
    case expired
    /// Something of the act is still on disk, or was written where it should
    /// not have been: the act's project folder — where the CLI saves a result
    /// over 50,000 characters (L4a) — which Glint would not remove (a link, a
    /// name not this act's, a configuration folder it cannot be sure of), or
    /// a file in the act's working folder. A spill Glint removed raises
    /// nothing (§0.7). Nothing in either is ever opened.
    case spilled
}

/// A commit's answer.
public enum ActCommitAnswer: Sendable, Equatable {
    /// The allow was written.
    case allowed
    /// Before Ready, or after the act ended: dropped, never queued.
    case notReady
    /// The token is not this request's, this process's or these values'.
    case stale
    /// The values do not fit the binding.
    case rejected(ActRefusal)
}

/// One connector, as discovery saw it.
public struct DiscoveredServer: Sendable, Equatable {
    public let name: String
    public let status: String?
    /// Its tools' full names, by its prefix — empty when ambiguous.
    public let tools: [String]
    /// Whether a tool of it may be bound at all: a connected account
    /// connector whose name is unambiguous and whose every tool name passes
    /// S8's rule (S18).
    public let bindable: Bool

    public init(name: String, status: String?, tools: [String], bindable: Bool) {
        self.name = name
        self.status = status
        self.tools = tools
        self.bindable = bindable
    }
}

public enum ActDiscoveryOutcome: Sendable, Equatable {
    /// The account connectors (`source: claudeai`) the last `init` listed,
    /// and the names of the other servers it loaded — never offered, and
    /// kept only to be denied by name (`recipeLists`).
    case servers([DiscoveredServer], otherServers: [String])
    case refused(ActRefusal)

    /// What a binding of `toolName` on `serverName` keeps out of its act
    /// process from the first spawn, as this listing saw it (M8 review
    /// PROCESS-1): every other server, by name, and every other tool of the
    /// bound server, by exact name — each name the binding's rules take
    /// (`ActBinding.recipeListProblems`), any other left out. `nil` when the
    /// listing has no such server or tool.
    public func recipeLists(serverName: String, toolName: String) -> (otherServers: [String], otherTools: [String])? {
        guard case let .servers(servers, others) = self,
              let bound = servers.first(where: { $0.name == serverName }), bound.tools.contains(toolName)
        else { return nil }
        var seen: Set<String> = [serverName]
        let named = (servers.map(\.name) + others).filter { seen.insert($0).inserted }
        var otherServers: [String] = []
        for name in named where ActBinding.recipeListProblems(serverName: serverName, toolName: toolName,
                                                              otherServers: [name], otherTools: []).isEmpty
        {
            otherServers.append(name)
        }
        var otherTools: [String] = []
        for tool in bound.tools where tool != toolName && !otherTools.contains(tool)
            && ActBinding.recipeListProblems(serverName: serverName, toolName: toolName, otherServers: [],
                                             otherTools: [tool]).isEmpty
        {
            otherTools.append(tool)
        }
        return (Array(otherServers.prefix(ActBinding.maxRecipeListCount)),
                Array(otherTools.prefix(ActBinding.maxRecipeListCount)))
    }
}

public enum ActLearnOutcome: Sendable, Equatable {
    /// The example call's top-level field names and types — never its values.
    case fields([ActRules.LearnedField])
    case refused(ActRefusal)
    /// "Claude may have just run <tool> with example values — check
    /// <vendor>": a `can_use_tool` or a successful result arrived, which
    /// `dontAsk` should have made impossible. `spilled` when the learn's
    /// process then left something on disk Glint would not remove — the
    /// call may have run, so its reply may be what the CLI saved (M8 review
    /// PROCESS-5): the same note an act's `.spilled` raises.
    ///
    /// `ranUnasked` when what said so was a result for an example call that
    /// is not the CLI's own denial: under `dontAsk` the one sign that
    /// something other than Glint approved it (P9), so the breaker's
    /// evidence (CA-14), which the session records. A call seen whose result
    /// never came, or a `can_use_tool` Glint denied, may have run but proves
    /// nothing ran: `ranUnasked` stays false and the breaker is left alone.
    case violation(String, spilled: Bool = false, ranUnasked: Bool = false)

    /// The breaker's evidence in this outcome, as an act's would read
    /// (`ActViolation.breakerReason`): a result for an example call Glint
    /// never allowed is `resultWithoutAllow` — in learn Glint allows none.
    /// `nil` for every other outcome.
    public var breakerEvidence: ActViolation? {
        guard case .violation(_, _, ranUnasked: true) = self else { return nil }
        return .resultWithoutAllow
    }
}

/// What the launch-time sweep found (M8 review PROCESS-6, CROSSCUT-6).
public enum ActLeftovers: Sendable, Equatable {
    /// Nothing an act-recipe process left.
    case none
    /// What an earlier run left — Glint could not end it — and Glint removed
    /// it, nothing opened.
    case removed
    /// Something is still there that Glint would not remove (a link, a
    /// configuration folder it cannot be sure of): the menu bar says so, as
    /// an act's `.spilled` does.
    case kept
}

/// The act session's contract.
public protocol ActSession: Actor {
    /// Whether this session replays a script rather than running `claude`.
    var isSimulated: Bool { get }
    /// The free listing: `/clear` only.
    func discover() async -> ActDiscoveryOutcome
    /// One small turn under `dontAsk`; the target's constant input is not
    /// used.
    func learnFields(_ target: ActTarget) async -> ActLearnOutcome
    /// Spawns the act process at once and runs it to Ready or to its end.
    func start(_ request: ActRequest) -> AsyncStream<ActEvent>
    /// An act conversation (the owner's block of 2026-11-12): spawned at
    /// once, it lives through follow-ups and changes until the popover
    /// closes, Esc, sleep or quit, its idle timeout or its death, and it is
    /// the session's one operation for its whole life. The stream ends after
    /// `.ended`.
    func startConversation(_ request: ActConversationRequest) -> AsyncStream<ActConversationEvent>
    /// A follow-up in the conversation, built by `PromptBuilder.followUp`:
    /// written only while it is idle.
    func send(_ followUp: FollowUp) async -> ActSendAnswer
    /// The user's answer to a held call: allow with the card's values, a
    /// typed change, or the card's Cancel.
    func decide(_ decision: ActDecision) async -> ActDecisionAnswer
    /// The card's ⌘⏎.
    func commit(_ token: ActRules.CommitToken, values: JSONValue) async -> ActCommitAnswer
    /// Esc, a close, `resignKey`: before the commit, deny and end; after it,
    /// end, and the act may have happened. A conversation's too.
    func cancel() async
    /// Quit and sleep: as `cancel`, and nothing spawns after it returns.
    func shutdown() async
    /// At launch, before any act: what a run Glint could not end left
    /// behind, removed under the same rules as after every run.
    func sweepLeftovers() async -> ActLeftovers
    /// The simulated session's stand-in for signing in to `service` at
    /// claude.ai (the Connect card, 2026-11-17): from its next listing the
    /// service is connected. **The real session does nothing** — Glint never
    /// signs in, and only claude.ai's own page connects anything (PLAN §3.9).
    func simulateConnection(_ service: String) async
    /// The CLI version the last act process's `init` named, if any: what an
    /// act stopped because the CLI changed names in "Tell Glint's maker"
    /// (AL-5). A version, never anything of the user's.
    func lastCLIVersion() async -> String?
}

extension ActSession {
    /// Nothing: a real session's listing is claude.ai's to change.
    public func simulateConnection(_: String) async {}

    /// None: a session that spawns nothing names no version.
    public func lastCLIVersion() async -> String? { nil }
}
