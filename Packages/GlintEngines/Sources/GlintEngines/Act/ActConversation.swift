//  ActConversation.swift — an act as a Claude conversation: what the popover
//  asks for, and what the session says back (the owner's block of 2026-11-12,
//  PLAN §3.9; the build spec §1.1).
//
//  An act is a conversation that sees what a Claude chat would: the user's
//  words, the selection as data in `<selection>`, and the connections the
//  words name. Claude chooses the tool, the place and the values; it may look
//  things up, ask a short question and go on when the user answers. Reads the
//  user's rules let run go without asking (`permissions.allow`); every other
//  call is held at Glint's gate, shown on a card and sent only on ⌘⏎ or
//  Always allow — or changed, or declined, and the conversation goes on.
//
//  These are the values `ActSession.startConversation`, `send` and `decide`
//  take and give. `ClaudeActSession` runs them on a real `claude`
//  (ClaudeActSession+Conversation.swift); `FakeActSession` plays one.

import Foundation
import GlintCore

/// Why a set of connections and lists cannot become an act conversation's
/// scope.
public enum ActScopeProblem: Error, Sendable, Equatable {
    case ambiguousServerName, badToolName, toolNotOfServer, noKeptTool, badOtherServer, badOtherTool
    /// No connection named.
    case noServer
    /// One tool in two of the lists.
    case toolInTwoLists
    /// A tool whose name makes it a write (`ActToolRules.kind`) in the allow
    /// list: it would run unread, past Glint's card and the sanitiser.
    case writeAllowed
}

/// What an act conversation's process holds: the connections the words named,
/// and their tools split by the user's rules (`ActToolLists`). Every name is
/// checked here, once, so nothing hostile reaches argv or the settings file.
public struct ActConversationScope: Sendable, Equatable {
    /// The connections' display names, sorted, at least one, none ambiguous
    /// (`ActNames.isAmbiguous`).
    public let servers: [String]
    /// `permissions.allow`: reads the rules let run without asking.
    public let allowed: [String]
    /// `permissions.ask`: everything else not set to Never — a write set to
    /// Always allow among it, which Glint answers itself.
    public let asked: [String]
    /// `--disallowedTools`.
    public let never: [String]
    /// Every other server seen, denied by name (`deniedMcpServers`; the recipe
    /// adds the browser's).
    public let otherServers: [String]
    /// Tools no scope server owns, or that appeared since discovery, removed
    /// by exact name (`--disallowedTools`) — refreshed by P5's one respawn.
    public let otherTools: [String]
    /// Tools of these connections that an `init` after a message listed new
    /// since the pre-flight (CA-15, `ActInvariant.checkLate`): loaded, and in
    /// neither `permissions` list — so the CLI asks about every call to one
    /// and the card holds it for a press (`askedByGlint` false: never sent
    /// without one). Never in the recipe's settings: a process only ever
    /// gains them after it was spawned.
    public let joined: [String]

    public init(servers: [String], allowed: [String], asked: [String], never: [String], otherServers: [String],
                otherTools: [String] = [], joined: [String] = []) throws(ActScopeProblem)
    {
        let named = Array(Set(servers)).sorted()
        guard !named.isEmpty else { throw .noServer }
        for server in named where ActNames.isAmbiguous(server) {
            throw .ambiguousServerName
        }
        let lists = [allowed, asked, never, joined]
        var seen: Set<String> = []
        for (index, list) in lists.enumerated() {
            for tool in Set(list) {
                // The second rule is what argv and the settings file are held
                // to: a very long server name can pass the first and not it.
                guard ActNames.isToolName(tool), ActNames.isSafeToolName(tool) else { throw .badToolName }
                let owners = named.filter { tool.hasPrefix(ActNames.prefix(of: $0)) }
                guard owners.count == 1, let owner = owners.first,
                      ActNames.isToolPart(String(tool.dropFirst(ActNames.prefix(of: owner).count)))
                else { throw .toolNotOfServer }
                guard seen.insert(tool).inserted else { throw .toolInTwoLists }
                // `permissions.allow` runs a tool with no card: never a write,
                // whatever a caller's lists say (the build spec §2).
                if index == 0, ActToolRules.kind(toolName: tool, serverName: owner) == .write { throw .writeAllowed }
            }
        }
        let loaded = Set(allowed).union(asked)
        guard !loaded.isEmpty else { throw .noKeptTool }
        for tool in otherTools {
            guard ActNames.isSafeToolName(tool), !loaded.contains(tool), !joined.contains(tool) else {
                throw .badOtherTool
            }
        }
        for server in otherServers {
            guard !server.isEmpty, !named.contains(server) else { throw .badOtherServer }
        }
        self.servers = named
        self.allowed = Array(Set(allowed)).sorted()
        self.asked = Array(Set(asked)).sorted()
        self.never = Array(Set(never)).sorted()
        self.otherServers = otherServers
        self.otherTools = otherTools
        self.joined = Array(Set(joined)).sorted()
    }

    /// The scope of `connections` under `lists`: each list cut to these
    /// connections' own tools, every other server seen denied by name.
    public static func make(connections: [ActConnection], lists: ActToolLists,
                            otherServers: [String]) throws(ActScopeProblem) -> ActConversationScope
    {
        let names = connections.map(\.name)
        let prefixes = names.map(ActNames.prefix(of:))
        func ours(_ list: [String]) -> [String] {
            list.filter { tool in prefixes.contains(where: tool.hasPrefix) }
        }
        var others: [String] = []
        for server in otherServers where !names.contains(server) && !others.contains(server) {
            others.append(server)
        }
        return try ActConversationScope(servers: names, allowed: ours(lists.allowed), asked: ours(lists.asked),
                                        never: ours(lists.never), otherServers: others)
    }

    /// Every tool the process loads: what `init` may list.
    var loaded: Set<String> {
        Set(allowed + asked + joined)
    }

    /// The same scope with the recipe's lists refreshed from a later `init`
    /// (P5's one free respawn).
    func refreshed(otherServers: [String], otherTools: [String]) -> ActConversationScope? {
        try? ActConversationScope(servers: servers, allowed: allowed, asked: asked, never: never,
                                  otherServers: otherServers, otherTools: otherTools, joined: joined)
    }

    /// The same scope with `late` joined (CA-15); `nil` when a name will not
    /// do — not a tool of exactly one of these connections, or already in a
    /// list.
    func joining(_ late: [String]) -> ActConversationScope? {
        try? ActConversationScope(servers: servers, allowed: allowed, asked: asked, never: never,
                                  otherServers: otherServers, otherTools: otherTools, joined: joined + late)
    }
}

/// What a ChatGPT act conversation may reach: the connections the words
/// named, as ChatGPT lists them, and the user's ChatGPT tool rules as they
/// stood when it began. It holds no plan: the plan comes only from the
/// act's own pre-flight (`account/read`), so nothing App says can contradict
/// it (the build plan's D10). Names only — never a connector's url or id.
public struct ActChatGPTScope: Sendable, Equatable {
    /// The connections' names, as ChatGPT lists them.
    public let connections: [String]
    /// ChatGPT's rules (`ActToolRuleSet`, engine `.chatgpt`): asked about
    /// another engine's tool it answers Ask (T29).
    public let rules: ActToolRuleSet

    public init(connections: [String], rules: ActToolRuleSet) {
        self.connections = connections
        self.rules = rules
    }
}

/// One act conversation, as the popover asks for it: the scope and the first
/// message. **The message comes only from
/// `PromptBuilder.actConversationMessage`** — the user's words, the selection
/// in its frame and its context, and nothing else (no memory, skill or earlier
/// turn).
public struct ActConversationRequest: Sendable, Equatable {
    /// Which engine's act it is, and what it may reach. Each engine's session
    /// takes only its own: Claude's refuses a ChatGPT scope before anything
    /// spawns, and ChatGPT's a Claude one.
    public enum Scope: Sendable, Equatable {
        case claude(ActConversationScope)
        case chatgpt(ActChatGPTScope)
    }

    public let scope: Scope
    public let message: String
    /// The selection exactly as the first message's `<selection>` frame holds
    /// it (`PromptBuilder.actValuesSelection` [Core]): with `typedPrompt`, the
    /// only text a link on a card may survive from, for a session that
    /// sanitises its own held calls (ChatGPT's). Claude's session never reads
    /// it: App sanitises Claude's.
    public let sentSelection: String
    /// The words the user typed for the first message; each reply's come in
    /// `FollowUp.actWords` [Core].
    public let typedPrompt: String

    public init(scope: Scope, message: String, sentSelection: String, typedPrompt: String = "") {
        self.scope = scope
        self.message = message
        self.sentSelection = sentSelection
        self.typedPrompt = typedPrompt
    }

    /// A Claude act conversation, as it always was: Claude's session reads
    /// neither the selection nor the words from here.
    public init(scope: ActConversationScope, message: String) {
        self.init(scope: .claude(scope), message: message, sentSelection: "", typedPrompt: "")
    }
}

/// A read the user's rules let run, as it starts: the step the popover shows.
public struct ActLookup: Sendable, Equatable {
    public let toolUseID: String
    public let serverName: String
    public let toolName: String
    /// Every URL and address in its input (`ActProposal.addresses(in:)`),
    /// shown on the step: a lookup is where a selection could carry data out.
    public let addresses: [String]

    public init(toolUseID: String, serverName: String, toolName: String, addresses: [String]) {
        self.toolUseID = toolUseID
        self.serverName = serverName
        self.toolName = toolName
        self.addresses = addresses
    }
}

/// How one call ended.
public enum ActCallOutcome: Sendable, Equatable {
    /// A read ran, unasked.
    case lookedUp
    /// A held call, allowed, ran: the vendor's reply, inert.
    case sent(ActSent)
    /// A held call, allowed, came back an error, shown inert, never retried.
    case vendorError(reply: String?)
    /// The user typed a change: denied, and Claude revises.
    case changed
    /// The user pressed the card's Cancel: denied, and the conversation goes on.
    case declined
    /// The card waited past `ActRules.beforeCommit`: denied.
    case expired
    /// The CLI withdrew its request, and nothing ran.
    case withdrawn
    /// Glint refused the call at its gate (`ActRules.conversationGate`'s
    /// `refuseCall`): denied, and the conversation goes on.
    case refused(ActRefusal)
}

/// How one turn ended: the conversation goes on, idle, waiting for the user.
public enum ActTurnEnd: Sendable, Equatable {
    /// Claude answered: a reply, a question, or a line saying what it did.
    case answered
    /// `error_max_turns`: Claude stopped after the recipe's steps — the user
    /// says how to go on.
    case maxTurns
    /// The turn ended in an error; the CLI's text, if any, shown inert.
    case error(String?)
}

/// How a conversation ended: its last word.
public enum ActConversationEnd: Sendable, Equatable {
    /// Closed with nothing held or allowed outstanding: the popover closed,
    /// Esc, or the process ended while idle.
    case closed
    /// Idle past its timeout, closed quietly (T25).
    case idle
    /// Ended by a refusal; nothing held was sent.
    case refused(ActRefusal)
    /// "May have happened — check <connection>."
    case mayHaveHappened(ActViolation)
    /// ChatGPT reached for a connection's resources rather than one of its
    /// tools, which Glint does not let an act do: the act ended at once and
    /// says so (the owner's option A; residue sentence 10). With a violation
    /// when a call Glint allowed had not finished — "may have happened"
    /// comes first. Never breaker evidence. Claude's session never says it.
    case endedOnResourceRead(ActViolation?)
}

/// What an act conversation's session says, in order. The stream ends after
/// `.ended`, and, when something was left on disk and not said yet, `.spilled`.
public enum ActConversationEvent: Sendable, Equatable {
    /// Spawned; waiting for the connections and the pre-flight.
    case connecting
    /// The pre-flight passed and the first message was written.
    case connected
    /// Claude's words, streamed: a delta, to be appended.
    case text(String)
    /// A read the rules allow started.
    case looking(ActLookup)
    /// A call waits for the user; its `proposal` is never nil.
    case hold(ActReady)
    /// The CLI withdrew a held request: its card leaves the queue.
    case holdWithdrawn(requestID: String)
    /// A call ended, by its `tool_use_id`.
    case callEnded(toolUseID: String, ActCallOutcome)
    /// A turn ended; the conversation is idle and takes a follow-up.
    case turnEnded(ActTurnEnd)
    /// The last word.
    case ended(ActConversationEnd)
    /// Something of the conversation is still on disk (as `ActEvent.spilled`):
    /// after the last word, or as soon as Glint had to leave the act's own
    /// project folder while the CLI waited on it — once a conversation.
    case spilled
}

/// What the user decided about a held call.
public enum ActDecision: Sendable, Equatable {
    /// ⌘⏎, Always allow, or App's own unread allow (`ActAlways`): the card's
    /// complete object, held to the call's binding by `ActRules.fit`.
    case allow(ActRules.CommitToken, values: JSONValue)
    /// ⏎ with words while a card is held: denied, and Claude is told what to
    /// change.
    case change(requestID: String, words: String)
    /// The card's Cancel: denied, and the conversation goes on.
    case decline(requestID: String)
}

/// A decision's answer.
public enum ActDecisionAnswer: Sendable, Equatable {
    /// The answer was written to the CLI.
    case written
    /// No such call is held, or the conversation has ended: dropped.
    case notReady
    /// The token is not this request's, this process's or these values'.
    case stale
    /// The values do not fit the call, or the change is over its cap.
    case rejected(ActRefusal)
}

/// A follow-up's answer.
public enum ActSendAnswer: Sendable, Equatable {
    /// Written: a new turn has started.
    case sent
    /// A turn is running; the words stay in the field.
    case busy
    /// The conversation has ended.
    case ended
}
