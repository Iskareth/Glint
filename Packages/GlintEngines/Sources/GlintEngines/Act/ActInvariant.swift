//  ActInvariant.swift — what every `init` and `system/status` of an
//  act-recipe process must say (M8 design §0.2).
//
//  It replaces G1 for the act profile. It runs on every `init` the process
//  emits — the first, after each `/clear`, and any that arrives mid-turn — and
//  on every `system/status`. For an act:
//
//    - `permissionMode` is `default` (`dontAsk` for learn-the-fields);
//    - `plugins` is empty — a plugin that is not a built-in refuses at once,
//      and built-ins (Claude Code 2.1.323, ENGINES §4f) spend the one free
//      respawn with them turned off; `memory_paths` absent or empty;
//    - `cwd` is this process's own folder; the model is the one asked for;
//    - `mcp_servers` is exactly `[{name: <bound>, status: connected,
//      source: claudeai}]`, and `tools` exactly `[<bound tool>]`;
//    - no other server's name collides with the bound one (P6).
//
//  ON A CLAUDE CODE GLINT HAS NOT SEEN (the owner's rule of 2026-11-26; the
//  resilience design's CA-1, CA-4, CA-5, CA-6, CA-9, CA-15): a measured
//  capability gone, a model id in a form Glint does not read and a connector
//  status word it does not know are reported (`warnings`), never refused — the
//  status is read as `pending`, and only `connected` is ever called;
//  `EndConversation` is accepted as it is (O7); a source word or a tool prefix
//  that no longer matches what the CLI names its account connectors with is
//  Claude Code having changed (`.cliShape`), never "connect it again"; and a
//  conversation's `init` after a message may carry a late tool of a
//  connection already checked, which joins its scope (`checkLate`).
//
//  An act conversation holds to the same for each connection its words named,
//  and `tools` may be any of the tools its process loaded — its reads and its
//  asked tools — and none other (`checkConversation`). An `init` comes after
//  every user message written (M1 c), and each must pass.
//
//  A failure is one of three things, never a warning (P4, P5): WAIT — the bound
//  connector is absent or `pending`, so the session sends `/clear` again (free)
//  and reads the next `init`; RESPAWN — an extra server or tool, the wrong mode
//  or built-in plugins, which one free respawn with lists refreshed from this
//  `init` (and the built-ins turned off) may clear, before any message is
//  written; REFUSE — anything else, at once, a plugin that is not a built-in
//  among it.
//  After the act message is written, every failure refuses: the session kills
//  the process (`ClaudeActSession`).

import Foundation
import GlintCore

/// Why an act — or a discovery or a learn — went no further. None of these
/// approved anything: nothing was sent to a connector.
public enum ActRefusal: Error, Sendable, Equatable {
    /// Another act, discovery or learn is running.
    case busy
    /// `claude` could not be found or started.
    case couldNotStart(String)
    /// The bound connector was absent or still connecting after the polls.
    case connectorNotReady(server: String)
    /// The bound connector needs signing in again at claude.ai, failed, or
    /// is disabled: "Reconnect <server> at claude.ai › Settings › Connectors".
    case reconnect(server: String, status: String)
    /// A status the act invariant does not know. Since CA-6 such a status is
    /// read as `pending` and, still not `connected` after the polls, refuses
    /// as Claude Code having changed (`.cliShape`), so nothing in the engine
    /// says this today; App keeps its words for it.
    case connectorStatus(server: String, status: String?)
    /// The bound server reported a source other than `claudeai`.
    case notAnAccountConnector(server: String)
    /// Another server's name collides with the bound one's (P6).
    case collision(server: String)
    /// The bound tool is not among the server's tools.
    case toolMissing(tool: String)
    /// An extra server or tool, the wrong mode or built-in plugins, still
    /// there after the one free respawn; or a plugin that is not a built-in,
    /// at once.
    case unexpectedSetup(String)
    /// Claude Code changed what the act recipe relies on. Since the owner's
    /// O3 (2026-11-26) a measured capability gone is reported, not refused
    /// (`ActInvariant.warnings`), so nothing in the engine says this today;
    /// App keeps its words for it.
    case cliChanged
    /// `memory_paths`, the working folder or the model is not what the
    /// recipe asked for.
    case invariant(String)
    /// The CLI answered in a shape act mode was not built against, of a kind
    /// that is not Claude Code changing: a request with no id, a turn that
    /// ended while a call waited, a result while idle, a call whose input is
    /// not an object.
    case protocolDrift(String)
    /// Claude Code changed in a way this Glint does not know — `/clear` not
    /// answered by the CLI itself or not answered at all, an `init` that
    /// cannot be read, a `/clear` that brought no `init`. The text is Glint's
    /// own, never the CLI's (the owner, 2026-11-17; PLAN §4.11 "Claude Code
    /// watch").
    case cliShape(String)
    /// A conversation's turn went silent past `ActRules.turnSilence` with
    /// nothing of Glint's pending: the CLI stopped answering, which is a
    /// stall, not a change.
    case stalled
    /// The model's call was not the bound one: another tool, another server,
    /// another source, no id (`ActRules.check`).
    case wrongCall(String)
    /// The model's input differed from the act message's constant. Refused,
    /// never corrected.
    case deviation
    /// A second `can_use_tool` while the first waited: both denied.
    case parallelCalls
    /// An inbound request act mode never answers: sampling, `hook_callback`,
    /// `mcp_message`, or one it cannot read.
    case unexpectedRequest(String)
    /// A `system/status` or `init` named another permission mode.
    case modeChanged
    /// The turn ended without a call: the model answered in words. Never
    /// retried.
    case noCall
    /// Esc, a close, `resignKey`, sleep or quit, before the commit — in a
    /// conversation, with nothing allowed outstanding: Esc ended the act, and
    /// nothing held was sent.
    case cancelled
    /// The CLI withdrew its request, or answered the call with its own
    /// measured denial (`ActRules.isMeasuredDenial`): no tool ran.
    case withdrawn
    /// The process ended before the commit.
    case processDied
    /// The values the card committed do not fit the binding (`ActRules`).
    case inputRejected(String)
    /// Acting with this engine is off: its breaker tripped after a call
    /// Glint never allowed ran, and no Glint build since has raised the
    /// breaker generation (`ActBreaker` [Core], the resilience design's
    /// §5.5). Nothing spawned.
    case breakerTripped
    /// Acting with this engine is off: the user has not turned on acting
    /// with ChatGPT, which is Experimental (`ActExperimental` [Core]).
    /// Nothing spawned.
    case actingOff
    /// An allow for a step whose approval is withheld
    /// (`ActReady.approvalWithheld`): nothing was answered, and the card
    /// stays for Turn down or typed words.
    case approvalWithheld
    /// The model's call would have sent a file from the Mac — a tool's file
    /// parameter, or a path in a value (THREAT-MODEL T41): turned down with
    /// no card, and nothing was sent.
    case fileFromMac

    /// Whether the act stopped because Claude Code changed in a way this
    /// Glint does not know — `cliChanged`, which nothing in the engine says
    /// since a measured capability gone is only reported (O3), or the
    /// start-up shapes act mode reads (`cliShape`: a
    /// `/clear` not answered locally or not at all, an `init` that cannot be
    /// read or never came) — rather than anything else, which keeps its own
    /// words: a process set up otherwise than asked, a call that differed, a
    /// stall, a Glint-side bug, the rest of `protocolDrift` (the owner,
    /// 2026-11-17; PLAN §4.11 "Claude Code watch"). App says the first as
    /// "Claude Code changed…" (`Copy.Act.Stop.cliChanged`).
    public var isCLIChange: Bool {
        switch self {
        case .cliChanged, .cliShape: true
        default: false
        }
    }

    /// The case's name alone, for the log in the clear: never a server's,
    /// tool's or value's name, which the associated values can carry.
    public var label: String {
        switch self {
        case .busy: "busy"
        case .couldNotStart: "couldNotStart"
        case .connectorNotReady: "connectorNotReady"
        case .reconnect: "reconnect"
        case .connectorStatus: "connectorStatus"
        case .notAnAccountConnector: "notAnAccountConnector"
        case .collision: "collision"
        case .toolMissing: "toolMissing"
        case .unexpectedSetup: "unexpectedSetup"
        case .cliChanged: "cliChanged"
        case .invariant: "invariant"
        case .protocolDrift: "protocolDrift"
        case .cliShape: "cliShape"
        case .stalled: "stalled"
        case .wrongCall: "wrongCall"
        case .deviation: "deviation"
        case .parallelCalls: "parallelCalls"
        case .unexpectedRequest: "unexpectedRequest"
        case .modeChanged: "modeChanged"
        case .noCall: "noCall"
        case .cancelled: "cancelled"
        case .withdrawn: "withdrawn"
        case .processDied: "processDied"
        case .inputRejected: "inputRejected"
        case .breakerTripped: "breakerTripped"
        case .actingOff: "actingOff"
        case .approvalWithheld: "approvalWithheld"
        case .fileFromMac: "fileFromMac"
        }
    }
}

/// The act invariant.
public enum ActInvariant {
    /// What the process was asked to be.
    public struct Expectation: Sendable, Equatable {
        public let purpose: ActRecipe.Purpose
        /// The working folder, as the CLI resolves it (`/private/var/…`).
        public let workingDirectory: String
        /// The model alias asked for.
        public let model: String

        public init(purpose: ActRecipe.Purpose, workingDirectory: String, model: String) {
            self.purpose = purpose
            self.workingDirectory = workingDirectory
            self.model = model
        }
    }

    public enum Verdict: Sendable, Equatable {
        case pass
        /// The bound connector is absent or `pending`: `/clear` again.
        case waitForConnector
        /// One free respawn may clear this; the lists to respawn with. When
        /// `plugins` listed entries — each a built-in, or it refuses — the
        /// session turns them off for the respawn
        /// (`ClaudeBuiltInPlugins.learnable`).
        case respawn(otherServers: [String], otherTools: [String], reason: String)
        case refuse(ActRefusal)
    }

    /// Statuses that will not change by waiting (the `McpServerStatus` enum).
    static let reconnectStatuses: Set<String> = ["needs-auth", "failed", "disabled"]

    /// Every connector status word Glint knows. Any other — or none — is read
    /// as `pending` (CA-6): waited for, never called.
    static let knownStatuses: Set<String> = reconnectStatuses.union(["connected", "pending"])

    /// What a respawn names when `plugins` listed built-ins and nothing else.
    static let builtInPluginsReason = "built-in plugins"

    /// Built-ins an act-recipe `init` may list as they are (the owner's O7,
    /// 2026-11-26): Anthropic documents that `EndConversation` cannot be
    /// removed while connector tools remain and that it does nothing but end
    /// the conversation (code.claude.com/docs/en/tools-reference). Exactly
    /// this name — never a prefix — and logged when seen. Any other built-in
    /// still goes in the one free respawn, and one it cannot remove refuses.
    public static let acceptedBuiltIns: Set<String> = ["EndConversation"]

    /// How the CLI names its account connectors: `claude.ai Linear` (168 of
    /// 168 on 2.1.278, ENGINES §4e F5).
    static let accountConnectorNamePrefix = "claude.ai "

    /// The words a change in how the CLI names its connectors is refused with.
    static let sourceChanged = "the account connectors' source is in a word Glint does not know"
    static let prefixChanged = "a connector's tools are named under a prefix Glint does not know"

    /// The checks every act-recipe `init` shares, discovery's included.
    static func commonFailure(_ event: InitEvent, _ expectation: Expectation) -> Verdict? {
        // The capabilities the act recipe was measured with are reported when
        // one is gone, never refused (the owner's O3, 2026-11-26, reversing
        // half of 2026-11-17): act mode relies on none of them. What protects
        // a call is checked on every call: the scope, the request's measured
        // shape, the ledger's reading of every result (`warnings`).
        //
        // A plugin that is not a built-in is never learned and no respawn
        // turns it off: refused at once (ENGINES §4f). Built-ins are left to
        // each purpose's respawn.
        guard event.plugins.isEmpty || ClaudeBuiltInPlugins.learnable(event.plugins) != nil else {
            return .refuse(.unexpectedSetup("plugins"))
        }
        guard event.memoryPathCount == 0 else { return .refuse(.invariant("memory_paths is not empty")) }
        guard let cwd = event.cwd, sameFolder(cwd, expectation.workingDirectory) else {
            return .refuse(.invariant("the working folder is not the act's own"))
        }
        // Discovery sends no model message, so its model is never checked;
        // elsewhere only a model of another family refuses — a form Glint
        // does not read is reported (CA-4).
        if expectation.purpose != .discovery,
           modelReading(event.model, requested: expectation.model) == .anotherFamily
        {
            return .refuse(.invariant("the model is not the one asked for"))
        }
        return nil
    }

    // MARK: - Reported, never refused

    /// What one act-recipe `init` carries that Glint goes on past and
    /// reports: a measured capability gone (CA-1), a model id in a form Glint
    /// does not read (CA-4), an accepted built-in (CA-9), a connector status
    /// word Glint does not know (CA-6). Schema words and counts only.
    public struct Warnings: Sendable, Equatable {
        public var missingCapabilities: [String] = []
        public var modelUnread = false
        public var acceptedBuiltIns: [String] = []
        public var unknownStatuses = 0

        public var isEmpty: Bool {
            missingCapabilities.isEmpty && !modelUnread && acceptedBuiltIns.isEmpty && unknownStatuses == 0
        }
    }

    public static func warnings(_ event: InitEvent, _ expectation: Expectation) -> Warnings {
        var warnings = Warnings()
        warnings.missingCapabilities = ActRecipe.measuredCapabilities.subtracting(event.capabilities).sorted()
        warnings.modelUnread = expectation.purpose != .discovery
            && modelReading(event.model, requested: expectation.model) == .unread
        warnings.acceptedBuiltIns = acceptedBuiltIns.intersection(event.tools).sorted()
        warnings.unknownStatuses = event.servers.filter { !knownStatuses.contains($0.status ?? "") }.count
        return warnings
    }

    // MARK: - How the CLI names its connectors (CA-5)

    /// Whether `event`'s servers say the account connectors' source in a word
    /// Glint does not know: servers are listed, none says `claudeai`, and
    /// either none says any source at all or one named as the CLI names its
    /// account connectors (`claude.ai …`) says another. A user's own server
    /// of another source, alone, is not that.
    static func sourceWordChanged(_ event: InitEvent) -> Bool {
        guard !event.servers.isEmpty,
              !event.servers.contains(where: { $0.source == MCPServerEntry.accountConnectorSource })
        else { return false }
        return event.servers.allSatisfy { $0.source == nil }
            || event.servers.contains { $0.name.hasPrefix(accountConnectorNamePrefix) }
    }

    /// `mcp__` tools that no listed server's prefix owns.
    static func unownedServerTools(_ event: InitEvent) -> [String] {
        let prefixes = event.servers.map { ActNames.prefix(of: $0.name) }
        return event.tools.filter { tool in tool.hasPrefix("mcp__") && !prefixes.contains(where: tool.hasPrefix) }
    }

    /// Whether the tool prefix the CLI names a server's tools with changed:
    /// server tools are listed and no listed server owns any of them.
    static func prefixSchemeChanged(_ event: InitEvent) -> Bool {
        let serverTools = event.tools.filter { $0.hasPrefix("mcp__") }
        return !serverTools.isEmpty && serverTools.count == unownedServerTools(event).count
    }

    /// Whether one of `servers` is `connected` in `event` and owns none of its
    /// tools while `mcp__` tools no server owns are listed: the prefix
    /// changed under it — never "this tool is gone" (CA-5).
    static func connectedServerLostItsTools(_ event: InitEvent, servers: [String]) -> Bool {
        guard !unownedServerTools(event).isEmpty else { return false }
        let names = event.servers.map(\.name)
        return servers.contains { server in
            event.servers.first(where: { $0.name == server })?.status == "connected"
                && (ActNames.tools(of: server, in: event.tools, servers: names) ?? []).isEmpty
        }
    }

    /// Whether one of `servers` is listed in `event` with a status word Glint
    /// does not know, or none: what a wait that ran out on it says (CA-6).
    static func hasUnknownStatus(_ event: InitEvent?, servers: [String]) -> Bool {
        guard let event else { return false }
        return servers.contains { server in
            guard let entry = event.servers.first(where: { $0.name == server }) else { return false }
            return !knownStatuses.contains(entry.status ?? "")
        }
    }

    /// The refusal for a server whose source is not `claudeai`: Claude Code
    /// having changed when the whole `init` says so (`sourceWordChanged`),
    /// else a server that is not an account connector.
    static func notAccountConnector(_ server: String, in event: InitEvent) -> ActRefusal {
        sourceWordChanged(event) ? .cliShape(sourceChanged) : .notAnAccountConnector(server: server)
    }

    /// Checks one `init` of an act or learn process (`.discovery` has its own,
    /// `discoveryFailure`).
    public static func check(_ event: InitEvent, _ expectation: Expectation) -> Verdict {
        if let failure = commonFailure(event, expectation) { return failure }
        if let scope = expectation.purpose.conversationScope {
            return checkConversation(event, scope: scope, expectation)
        }
        guard let target = expectation.purpose.target else { return discoveryFailure(event, expectation) ?? .pass }
        let bound = target.serverName
        // Hard refusals first: nothing a respawn or a wait could change.
        guard !ActNames.isAmbiguous(bound) else { return .refuse(.collision(server: bound)) }
        if let other = event.servers.first(where: { ActNames.collides($0.name, with: bound) }) {
            return .refuse(.collision(server: other.name))
        }
        // Exactly one entry by the bound name: a second with the very same
        // name — of any source — is a list no check below could tell apart.
        guard event.servers.filter({ $0.name == bound }).count <= 1 else { return .refuse(.collision(server: bound)) }
        let names = event.servers.map(\.name)
        guard let boundTools = ActNames.tools(of: bound, in: event.tools, servers: names) else {
            return .refuse(.collision(server: bound))
        }
        let entry = event.servers.first { $0.name == bound }
        if let entry {
            guard entry.source == "claudeai" else { return .refuse(notAccountConnector(bound, in: event)) }
            // `connected`, `pending`, and a word Glint does not know, read as
            // `pending` (CA-6): only `connected` is ever called.
            if let status = entry.status, reconnectStatuses.contains(status) {
                return .refuse(.reconnect(server: bound, status: status))
            }
        }
        // The bound connector connected, its tool not listed, and server
        // tools no server owns: the CLI names tools under another prefix now
        // (CA-5) — Claude Code changed, not "the tool is gone".
        if !event.tools.contains(target.toolName), connectedServerLostItsTools(event, servers: [bound]) {
            return .refuse(.cliShape(prefixChanged))
        }
        // What one free respawn may clear, with lists from this init. An
        // accepted built-in stays (O7).
        let otherServers = names.filter { $0 != bound }
        let otherBoundTools = boundTools.filter { $0 != target.toolName }
        let unattributed = event.tools.filter { tool in
            !tool.hasPrefix(ActNames.prefix(of: bound)) && !names.contains { tool.hasPrefix(ActNames.prefix(of: $0)) }
                && !acceptedBuiltIns.contains(tool)
        }
        // A tool no server owns (`ListMcpResourcesTool`, `EndConversation`)
        // cannot be denied with its server; it is denied by exact name instead
        // — if its name is one argv can carry safely. A CLI that will not
        // remove it fails again after the respawn, and refuses.
        guard unattributed.allSatisfy(ActNames.isSafeToolName), otherBoundTools.allSatisfy(ActNames.isSafeToolName)
        else {
            return .refuse(.unexpectedSetup("a tool with a name Glint will not pass on"))
        }
        var reasons: [String] = []
        if event.permissionMode != expectation.purpose.permissionMode { reasons.append("permission mode") }
        if !event.plugins.isEmpty { reasons.append(builtInPluginsReason) }
        if !otherServers.isEmpty { reasons.append("\(otherServers.count) other server(s)") }
        if !otherBoundTools.isEmpty || !unattributed.isEmpty { reasons.append("other tools") }
        if !reasons.isEmpty {
            return .respawn(otherServers: Array(Set(otherServers + target.otherServers)).sorted(),
                            otherTools: Array(Set(otherBoundTools + unattributed + target.otherTools)).sorted(),
                            reason: reasons.joined(separator: ", "))
        }
        guard let entry, entry.status == "connected" else { return .waitForConnector }
        guard event.tools.contains(target.toolName) else { return .refuse(.toolMissing(tool: target.toolName)) }
        // Exactly the one, beside an accepted built-in: a name listed twice
        // is a tool list Glint has not seen, not a second tool a respawn
        // could remove.
        guard event.tools.filter({ !acceptedBuiltIns.contains($0) }) == [target.toolName] else {
            return .refuse(.unexpectedSetup("the tool list is not the bound tool alone"))
        }
        return .pass
    }

    /// One `init` of an act conversation's process (the build spec §3) — the
    /// one its pre-flight `/clear` brings and the one after **every** user
    /// message (M1 c). Each connection the words named holds to a bound act's
    /// hard rules, and `tools` may hold any tool the process loaded — its
    /// reads and its asked tools — and none other. **A tool new since
    /// discovery is disallowed by the one respawn, never adopted**: it shows in
    /// Settings after the next listing, under its kind's default.
    static func checkConversation(_ event: InitEvent, scope: ActConversationScope,
                                  _ expectation: Expectation) -> Verdict
    {
        let names = event.servers.map(\.name)
        // 1. Hard refusals first, per connection: nothing a respawn or a wait
        //    could change.
        for server in scope.servers {
            guard !ActNames.isAmbiguous(server) else { return .refuse(.collision(server: server)) }
            if let other = event.servers.first(where: { ActNames.collides($0.name, with: server) }) {
                return .refuse(.collision(server: other.name))
            }
            guard names.filter({ $0 == server }).count <= 1 else { return .refuse(.collision(server: server)) }
            guard let entry = event.servers.first(where: { $0.name == server }) else { continue }
            guard entry.source == "claudeai" else { return .refuse(notAccountConnector(server, in: event)) }
            // A word Glint does not know is read as `pending` (CA-6).
            if let status = entry.status, reconnectStatuses.contains(status) {
                return .refuse(.reconnect(server: server, status: status))
            }
        }
        // A connection connected with none of its tools listed, beside server
        // tools no server owns: the prefix changed under it (CA-5).
        if connectedServerLostItsTools(event, servers: scope.servers) {
            return .refuse(.cliShape(prefixChanged))
        }
        // 2. What the connections list, against what the process loaded. A
        //    tool the recipe already disallowed and listed all the same: the
        //    CLI did not take it out, and no respawn will.
        var listed: [String] = []
        for server in scope.servers {
            guard let tools = ActNames.tools(of: server, in: event.tools, servers: names) else {
                return .refuse(.collision(server: server))
            }
            listed += tools
        }
        let extra = Set(listed).subtracting(scope.loaded)
        guard extra.isDisjoint(with: scope.never + scope.otherTools) else {
            return .refuse(.unexpectedSetup("a disallowed tool is listed"))
        }
        // 3. Every name a respawn would put in argv: one argv can carry.
        let otherServers = names.filter { !scope.servers.contains($0) }
        let owners = names + scope.servers
        let unattributed = event.tools.filter { tool in
            !owners.contains { tool.hasPrefix(ActNames.prefix(of: $0)) } && !acceptedBuiltIns.contains(tool)
        }
        guard unattributed.allSatisfy(ActNames.isSafeToolName), extra.allSatisfy(ActNames.isSafeToolName) else {
            return .refuse(.unexpectedSetup("a tool with a name Glint will not pass on"))
        }
        // 4. What one free respawn may clear, with lists from this init.
        var reasons: [String] = []
        if event.permissionMode != expectation.purpose.permissionMode { reasons.append("permission mode") }
        if !event.plugins.isEmpty { reasons.append(builtInPluginsReason) }
        if !otherServers.isEmpty { reasons.append("\(otherServers.count) other server(s)") }
        if !extra.isEmpty || !unattributed.isEmpty { reasons.append("other tools") }
        if !reasons.isEmpty {
            return .respawn(otherServers: Array(Set(otherServers + scope.otherServers)).sorted(),
                            otherTools: Array(extra.union(unattributed).union(scope.otherTools)).sorted(),
                            reason: reasons.joined(separator: ", "))
        }
        // 5. Every connection present and connected, or wait.
        for server in scope.servers {
            guard event.servers.first(where: { $0.name == server })?.status == "connected" else {
                return .waitForConnector
            }
        }
        // 6. A name listed twice is a tool list Glint has not seen; nothing
        //    listed is no tool to act with.
        guard !listed.isEmpty else { return .refuse(.toolMissing(tool: scope.loaded.sorted().first ?? "")) }
        guard Set(event.tools).count == event.tools.count else {
            return .refuse(.unexpectedSetup("a tool is listed twice"))
        }
        return .pass
    }

    /// The first of `scope`'s connections `event` does not list as
    /// `connected`: what a wait that ran out names.
    static func firstNotConnected(_ event: InitEvent?, scope: ActConversationScope) -> String {
        scope.servers.first { server in
            event?.servers.first(where: { $0.name == server })?.status != "connected"
        } ?? scope.servers.first ?? ""
    }

    /// Discovery's `init`: no bound server, so only the shared checks, the
    /// mode and the plugins; every server is read, the connectors among them
    /// offered (`ActDiscovery`). Built-in plugins — the only plugins
    /// `commonFailure` lets through — are discovery's one respawn, with them
    /// turned off; it has no lists to refresh. A listing whose source word or
    /// tool prefix Glint no longer reads is Claude Code having changed (CA-5):
    /// refused, so the popover never says "isn't connected" of a connector
    /// that is.
    static func discoveryFailure(_ event: InitEvent, _ expectation: Expectation) -> Verdict? {
        guard event.permissionMode == expectation.purpose.permissionMode else { return .refuse(.modeChanged) }
        guard event.plugins.isEmpty else {
            return .respawn(otherServers: [], otherTools: [], reason: builtInPluginsReason)
        }
        if sourceWordChanged(event) { return .refuse(.cliShape(sourceChanged)) }
        if prefixSchemeChanged(event) { return .refuse(.cliShape(prefixChanged)) }
        return nil
    }

    // MARK: - After a conversation's message (CA-15)

    /// What an `init` of a conversation's process after a message says.
    public enum LateVerdict: Sendable, Equatable {
        /// It holds, with these tools of the conversation's own connections
        /// new since its pre-flight: they join its scope, asked at the card
        /// like any tool Glint's rules did not let run.
        case pass(joined: [String])
        case refuse(ActRefusal)
    }

    /// An `init` after a conversation's message (M1 c): held to everything
    /// the pre-flight's was — **except** that a tool of a connection already
    /// checked, new since the pre-flight, joins the scope (CA-15): it was
    /// never in `permissions.allow`, so a call to it is asked about and held
    /// for a press (`ActConversationScope.joined`). A new server, a new mode,
    /// a Never tool listed, anything a respawn would have had to clear, ends
    /// the conversation as before.
    public static func checkLate(_ event: InitEvent, scope: ActConversationScope,
                                 _ expectation: Expectation) -> LateVerdict
    {
        let names = event.servers.map(\.name)
        var late: Set<String> = []
        for server in scope.servers {
            guard let tools = ActNames.tools(of: server, in: event.tools, servers: names) else { break }
            late.formUnion(tools.filter { !scope.loaded.contains($0) && !scope.never.contains($0)
                    && !scope.otherTools.contains($0) })
        }
        let joined = late.sorted()
        guard let widened = joined.isEmpty ? scope : scope.joining(joined) else {
            return .refuse(.unexpectedSetup("a tool Glint will not hold"))
        }
        let widenedExpectation = Expectation(purpose: .conversation(widened),
                                             workingDirectory: expectation.workingDirectory,
                                             model: expectation.model)
        switch check(event, widenedExpectation) {
        case .pass: return .pass(joined: joined)
        case let .refuse(refusal): return .refuse(refusal)
        case .respawn, .waitForConnector: return .refuse(.unexpectedSetup("an init after the message"))
        }
    }

    /// A `system/status` naming a permission mode other than the asserted one
    /// refuses (S9). One naming none says nothing about it.
    public static func check(_ status: StatusEvent, _ expectation: Expectation) -> Verdict {
        guard let mode = status.permissionMode else { return .pass }
        return mode == expectation.purpose.permissionMode ? .pass : .refuse(.modeChanged)
    }

    /// The model the CLI reports for the alias asked for: the alias itself,
    /// or a full id of its family — `haiku` → `claude-haiku-4-5-20251001`
    /// (L1), `sonnet` → `claude-sonnet-5` (M0).
    static func modelMatches(_ reported: String?, requested: String) -> Bool {
        guard let reported else { return false }
        return reported == requested || reported == "claude-\(requested)" || reported.hasPrefix("claude-\(requested)-")
    }

    /// How the reported model reads against the one asked for (CA-4).
    enum ModelReading: Sendable, Equatable {
        /// The alias, or a full id of its family.
        case asked
        /// None or a form Glint does not read — `anthropic.claude-haiku-…`,
        /// `haiku-4.5`: reported, never refused. The model id's format is
        /// Claude Code's to change; the model is still the one `--model` named.
        case unread
        /// It names another family and not this one — `claude-opus-5` for
        /// `haiku`: refused, as before.
        case anotherFamily
    }

    /// The families a Claude model id names.
    static let modelFamilies = ["haiku", "sonnet", "opus"]

    static func modelReading(_ reported: String?, requested: String) -> ModelReading {
        if modelMatches(reported, requested: requested) { return .asked }
        guard let reported else { return .unread }
        let lower = reported.lowercased()
        let asked = requested.lowercased()
        guard !lower.contains(asked) else { return .unread }
        return modelFamilies.contains { $0 != asked && lower.contains($0) } ? .anotherFamily : .unread
    }

    /// The same folder once both are resolved: the CLI reports
    /// `/private/var/folders/…` for `NSTemporaryDirectory()`'s `/var/folders/…`.
    static func sameFolder(_ reported: String, _ expected: String) -> Bool {
        func resolved(_ path: String) -> String {
            URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
        }
        return reported == expected || resolved(reported) == resolved(expected)
    }
}
