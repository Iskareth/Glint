//  ConnectionsState.swift — what Settings › Connections draws (typed acts,
//  2026-11; the act conversation, the build spec §7; DESIGN decision 265). App
//  writes it.
//
//  One list from the start: every connection discovery listed, then the vendors
//  the owner named that it did not, each with one button, which opens claude.ai's
//  connectors page. Glint never signs in, so there are no sub-steps to go through.
//
//  "The limits are the user's" (PLAN §3.9, 2026-11-12): each listed connection
//  discloses its tools, each with its own name, what it is by its name — it
//  looks things up, looks things up at a web address, or changes things — and a
//  choice of Always allow, Ask or Never, its default marked — a web read's Ask
//  kept as the user's own, since the switch would loosen it. A connection's
//  "Reset to defaults" removes its overrides; one switch lets lookups that open
//  web addresses run without asking. Every rule is GlintCore's
//  (`ActToolRules`); this only says them.

import Foundation
import GlintCore
import Observation

/// What the pane asks of App.
@MainActor
public protocol ConnectionsActions: AnyObject {
    /// `Refresh`: discovery, which is free.
    func refresh()
    /// `Connect` or `Reconnect` on a connection's row.
    func connect(name: String)
    /// `Dismiss` on the note an act left.
    func dismissNote()
    /// A tool's rule chosen; `nil` returns it to its default.
    func setRule(tool: String, rule: ActToolRule?)
    /// The switch for lookups that open web addresses.
    func setWebReadsUnasked(_ on: Bool)
    /// `Reset to defaults` on a connection: its overrides go.
    func resetRules(connection: String)
    /// Acting with ChatGPT, per engine (§6): the Experimental switch, and
    /// ChatGPT's own rules, web reads switch and reset. Claude's stay the four
    /// above, word for word.
    func setActing(_ on: Bool, engine: EngineID)
    func setRule(_ rule: ActToolRule?, for ref: ActToolRef)
    func setWebReadsUnasked(_ on: Bool, engine: EngineID)
    func resetRules(engine: EngineID, connection: String)
}

/// What a screen with no ChatGPT acting in it does with ChatGPT's presses:
/// nothing (the previews' and the tests' own actions). App implements each.
public extension ConnectionsActions {
    func setActing(_: Bool, engine _: EngineID) {}
    func setRule(_: ActToolRule?, for _: ActToolRef) {}
    func setWebReadsUnasked(_: Bool, engine _: EngineID) {}
    func resetRules(engine _: EngineID, connection _: String) {}
}

/// Whether acting with `engine` has a switch to turn it on (acting with
/// ChatGPT, D2 and M1): only ChatGPT, only with an act session registered for
/// it, and **only while its residue is published** (`Copy.Act.Connections
/// .residue(for:)`): acting with ChatGPT is never offered without its
/// sentences. Not offered, ChatGPT acts as it did before: not at all.
public enum ActActingSwitch {
    public static func isOffered(_ engine: EngineID, hasActSession: Bool) -> Bool {
        switch engine {
        case .claude: false
        case .chatgpt: hasActSession && Copy.Act.Connections.residue(for: engine) != nil
        }
    }
}

/// One tool, as its row says it.
public struct ToolRuleRow: Sendable, Equatable, Identifiable {
    /// Its full name: what `setRule(tool:rule:)` is given.
    public let id: String
    /// Its own name: `save_issue`.
    public let name: String
    public let kind: ActToolKind
    /// `Changes things`.
    public let caption: String
    /// The rule it runs under now.
    public let rule: ActToolRule
    /// The rule it has when the user has set none.
    public let defaultRule: ActToolRule
    /// The connection as its engine lists it: what a ChatGPT rule is kept
    /// under beside the tool (`ActToolRef`). Claude's rows key on `id` alone.
    public var connection = ""
}

/// One row of the list.
public struct ConnectionRow: Sendable, Equatable, Identifiable {
    /// The whole name for a connection discovery listed, or the vendor's for one
    /// it did not: what `connect(name:)` is given.
    public let id: String
    /// As the user says it: `Linear`.
    public let name: String
    /// `Connected`, `Needs sign-in`, `Connecting…`, `Not connected`.
    public let state: String
    /// `Connect` for a vendor not listed, `Reconnect` for a listed connection
    /// that needs signing in again, failed or is off at claude.ai; none for one
    /// that is connected or still connecting (DESIGN decision 350).
    public let button: String?
    /// Its tools, by name and rule; none for a vendor discovery did not list.
    public let tools: [ToolRuleRow]
    /// `Tools · 4 look things up, 12 change things`; nil with no tools listed.
    public let toolsSummary: String?
    /// Whether any of its tools runs under the user's own rule.
    public let hasOverrides: Bool
}

@MainActor
@Observable
public final class ConnectionsState {
    public var connections: [ActConnection] = []
    /// The user's overrides, by full tool name (`ActToolRuleStore.overrides`).
    public var overrides: [String: ActToolRule] = [:]
    /// Lookups that open web addresses run without asking.
    public var webReadsUnasked = false
    public var refreshing = false
    /// What an act left for the user to check, until dismissed.
    public var note: ActAttention?
    /// The connections whose tools are shown, by whole name.
    public var expanded: Set<String> = []
    public weak var actions: (any ConnectionsActions)?
    /// The engine the pane shows (§6): the selected one when acting with it is
    /// offered, otherwise Claude, as before.
    public var engine: EngineID = .claude
    /// The ChatGPT switch is drawn (`ActActingSwitch.isOffered`).
    public var actingSwitchOffered = false
    /// The ChatGPT switch is on (`ActExperimental`). While it is off the pane
    /// is the switch and its warning alone, and nothing is listed.
    public var actingOn = false
    /// ChatGPT's own overrides, by its keys (`ActToolRef.Key`); Claude's are
    /// `overrides`.
    public var chatGPTOverrides: [ActToolRef.Key: ActToolRule] = [:]

    public init() {}

    /// A product list, not tool knowledge: the owner's seven, each by the name a
    /// connector goes by. Jira comes as Atlassian's.
    static let namedVendors: [(name: String, alsoAs: [String])] = [
        ("Linear", []), ("Notion", []), ("Slack", []), ("Jira", ["Atlassian"]), ("ClickUp", []), ("PostHog", []),
        ("Mixpanel", []),
    ]

    /// Every connection discovery listed, then the named vendors it did not.
    public var rows: [ConnectionRow] {
        if engine == .chatgpt { return chatGPTRows }
        let listed = connections.map { connection in
            let tools = toolRows(of: connection)
            let lookups = tools.filter { $0.kind != .write }.count
            return ConnectionRow(id: connection.name, name: ActProposal.connectionName(connection.name),
                                 state: Copy.Act.Connections.state(connection.status),
                                 button: Copy.Act.Connections.button(connection.status), tools: tools,
                                 toolsSummary: tools.isEmpty ? nil
                                     : Copy.Act.Connections.tools(lookups: lookups, writes: tools.count - lookups),
                                 hasOverrides: tools.contains { overrides[$0.id] != nil })
        }
        let present = Set(listed.map { $0.name.lowercased() })
        let missing = Self.namedVendors.filter { vendor in
            !([vendor.name] + vendor.alsoAs).contains { present.contains($0.lowercased()) }
        }
        return listed + missing.map { vendor in
            ConnectionRow(id: vendor.name, name: vendor.name, state: Copy.Act.Connections.notConnected,
                          button: Copy.Act.Connections.connect, tools: [], toolsSummary: nil, hasOverrides: false)
        }
    }

    /// A connection's tools, as the act conversation would load them: each
    /// that is one of its own (`ActToolRules.kind`), with the rule it runs under
    /// — the user's, or its kind's default — in the CLI's order.
    public func toolRows(of connection: ActConnection) -> [ToolRuleRow] {
        if engine == .chatgpt { return chatGPTToolRows(of: connection) }
        return connection.tools.compactMap { tool in
            let part = Copy.Act.toolPart(tool, serverName: connection.name)
            guard part != tool, ActToolRules.isToolName(tool) else { return nil }
            let kind = ActToolRules.kind(toolName: tool, serverName: connection.name)
            let base = ActToolRules.defaultRule(for: kind, webReadsUnasked: webReadsUnasked)
            return ToolRuleRow(id: tool, name: part, kind: kind, caption: Copy.Act.Connections.kind(kind),
                               rule: overrides[tool] ?? base, defaultRule: base)
        }
    }

    /// A rule chosen on a tool's row: its default clears the override, so a
    /// later change of the default — the web switch — still reaches it.
    /// **Ask on a web read is kept as Ask** (the act review's
    /// AC-WEBASK-CLEARED): it is stricter than the switch can make it, so a
    /// later turn of the switch must not loosen what the user chose here.
    public func choose(_ rule: ActToolRule, for row: ToolRuleRow) {
        guard engine == .chatgpt else {
            actions?.setRule(tool: row.id, rule: Self.stored(rule, for: row))
            return
        }
        guard let ref = ActToolRef(engine: .chatgpt, connection: row.connection, tool: row.id) else { return }
        actions?.setRule(Self.stored(rule, for: row), for: ref)
    }

    // MARK: Per engine (acting with ChatGPT, §6)

    /// The switch, at the top, when the pane is ChatGPT's.
    public var showsActingSwitch: Bool { engine == .chatgpt && actingSwitchOffered }
    /// The connections, the rules and the residue: always for Claude; for
    /// ChatGPT only while its switch is on.
    public var showsConnections: Bool { engine == .claude || actingOn }

    /// ChatGPT's connections as Codex lists them, and nothing else: no vendor
    /// rows and no Connect (that is after 1.0), and none while the switch is
    /// off.
    private var chatGPTRows: [ConnectionRow] {
        guard actingOn else { return [] }
        return connections.map { connection in
            let tools = toolRows(of: connection)
            let lookups = tools.filter { $0.kind != .write }.count
            let overridden = tools.contains { row in
                ActToolRef(engine: .chatgpt, connection: connection.name, tool: row.id)
                    .map { chatGPTOverrides[$0.key] != nil } ?? false
            }
            return ConnectionRow(id: connection.name, name: connection.name,
                                 state: Copy.Act.Connections.state(connection.status), button: nil, tools: tools,
                                 toolsSummary: tools.isEmpty ? nil
                                     : Copy.Act.Connections.tools(lookups: lookups, writes: tools.count - lookups),
                                 hasOverrides: overridden)
        }
    }

    private func chatGPTToolRows(of connection: ActConnection) -> [ToolRuleRow] {
        connection.tools.compactMap { tool in
            guard let ref = ActToolRef(engine: .chatgpt, connection: connection.name, tool: tool) else { return nil }
            let base = ActToolRules.defaultRule(for: ref.kind, webReadsUnasked: webReadsUnasked)
            var row = ToolRuleRow(id: tool, name: tool, kind: ref.kind, caption: Copy.Act.Connections.kind(ref.kind),
                                  rule: chatGPTOverrides[ref.key] ?? base, defaultRule: base)
            row.connection = connection.name
            return row
        }
    }

    /// A connection's Reset to defaults, for the pane's engine.
    public func reset(_ row: ConnectionRow) {
        if engine == .chatgpt {
            actions?.resetRules(engine: .chatgpt, connection: row.id)
        } else {
            actions?.resetRules(connection: row.id)
        }
    }

    /// The web reads switch, for the pane's engine.
    public func setWebReads(_ on: Bool) {
        if engine == .chatgpt {
            actions?.setWebReadsUnasked(on, engine: .chatgpt)
        } else {
            actions?.setWebReadsUnasked(on)
        }
    }

    /// The Experimental switch: only where it is drawn.
    public func setActing(_ on: Bool) {
        guard showsActingSwitch else { return }
        actions?.setActing(on, engine: engine)
    }

    /// What `choose` stores for `rule` on `row`: nothing for its default, but
    /// for a web read's Ask, which the switch would otherwise loosen.
    static func stored(_ rule: ActToolRule, for row: ToolRuleRow) -> ActToolRule? {
        if row.kind == .webRead, rule == .ask { return .ask }
        return rule == row.defaultRule ? nil : rule
    }

    /// The note's sentence, as the pane says it.
    public var noteSentence: String? {
        note.map(Copy.ActConnect.note)
    }

    /// What is left after an act, as this pane says it.
    public var residue: [String] {
        engine == .claude ? Copy.Act.Connections.residue : Copy.Act.Connections.residue(for: engine) ?? []
    }

    /// The residue section: only over sentences to list, never its heading
    /// and promise over an empty list. Claude's is never empty.
    public var showsResidue: Bool { !residue.isEmpty }
}
