//  ConnectionsPaneTests.swift — Settings › Connections (typed acts, 2026-11; the
//  act conversation, the build spec §7; DESIGN decision 265): a list from the
//  start, connected or not, one button per row; each listed connection's tools,
//  each with what it is by its name and the user's rule, its default marked; a
//  Reset to defaults; the switch for lookups that open web addresses; the note
//  an act left; and the residue, against what the threat model publishes.

import Foundation
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

@MainActor
private final class Recorder: ConnectionsActions {
    var connects: [String] = []
    var refreshes = 0
    var dismissals = 0
    var rules: [(String, ActToolRule?)] = []
    var webReads: [Bool] = []
    var resets: [String] = []
    func refresh() { refreshes += 1 }
    func connect(name: String) { connects.append(name) }
    func dismissNote() { dismissals += 1 }
    func setRule(tool: String, rule: ActToolRule?) { rules.append((tool, rule)) }
    func setWebReadsUnasked(_ on: Bool) { webReads.append(on) }
    func resetRules(connection: String) { resets.append(connection) }
}

@Suite("Settings › Connections")
@MainActor
struct ConnectionsPaneTests {
    private func connection(_ name: String, _ status: String? = "connected", tools: [String] = []) -> ActConnection {
        ActConnection(name: "claude.ai \(name)", status: status, tools: tools)
    }

    private static let linearTools = ["list_teams", "get_issue", "search_documentation", "save_issue", "delete_issue",
                                      "fetch_url"].map { "mcp__claude_ai_Linear__\($0)" }

    /// Before discovery has said anything there is still a list to act on.
    @Test func theListIsThereFromTheStart() {
        let rows = ConnectionsState().rows
        #expect(rows.map(\.name) == ["Linear", "Notion", "Slack", "Jira", "ClickUp", "PostHog", "Mixpanel"])
        #expect(rows.allSatisfy { $0.state == "Not connected" && $0.button == "Connect" && $0.tools.isEmpty })
        #expect(rows.first?.id == "Linear")
    }

    /// What discovery listed comes first, by the name the user says, in its own
    /// state; each vendor it listed is not offered twice.
    @Test func whatDiscoveryListedComesFirst() {
        let state = ConnectionsState()
        state.connections = [connection("Linear"), connection("Slack", "needs-auth"),
                             connection("Google Calendar", "pending")]
        #expect(state.rows.map(\.name) == ["Linear", "Slack", "Google Calendar", "Notion", "Jira", "ClickUp", "PostHog",
                                           "Mixpanel"])
        #expect(state.rows.prefix(3).map(\.state) == ["Connected", "Needs sign-in", "Connecting…"])
        #expect(state.rows.prefix(3).map(\.button) == [nil, "Reconnect", nil])
        #expect(state.rows.prefix(3).map(\.id) == ["claude.ai Linear", "claude.ai Slack", "claude.ai Google Calendar"])
        #expect(state.rows.suffix(5).allSatisfy { $0.button == "Connect" })
    }

    /// A connection that works offers no button; one the user has to see to at
    /// claude.ai offers Reconnect; a state Glint has no word for reads `Not
    /// connected` and offers Connect, so the row never says one thing and offers
    /// another (DESIGN decision 350).
    @Test func aRowOffersOnlyWhatItsStateNeeds() {
        let state = ConnectionsState()
        let statuses = ["connected", "pending", "needs-auth", "failed", "disabled", "something-new"]
        state.connections = statuses.enumerated().map { connection("Service \($0.offset)", $0.element) }
        let listed = Array(state.rows.prefix(statuses.count))
        #expect(listed.map(\.state) == ["Connected", "Connecting…", "Needs sign-in", "Failed to connect",
                                         "Off at claude.ai", "Not connected"])
        #expect(listed.map(\.button) == [nil, nil, "Reconnect", "Reconnect", "Reconnect", "Connect"])
        #expect(state.rows.dropFirst(statuses.count).allSatisfy { $0.button == "Connect" })
    }

    /// Jira comes as Atlassian's connector, and is not then "not connected".
    @Test func aVendorByAnotherNameIsNotMissing() {
        let state = ConnectionsState()
        state.connections = [connection("Atlassian")]
        #expect(!state.rows.contains { $0.name == "Jira" })
        #expect(state.rows.first?.name == "Atlassian")
    }

    /// Each row's state, by what the cache may hold.
    @Test func everyStatusHasItsWord() {
        for (status, word) in [("connected", "Connected"), ("pending", "Connecting…"), ("needs-auth", "Needs sign-in"),
                               ("failed", "Failed to connect"), ("disabled", "Off at claude.ai")]
        {
            #expect(Copy.Act.Connections.state(status) == word)
        }
        #expect(Copy.Act.Connections.state(nil) == "Not connected")
    }

    /// Each tool says what it is by its name and the rule it runs under: reads
    /// run unasked, web reads and writes ask; the user's override wins, and the
    /// default stays named.
    @Test func eachToolSaysItsKindAndItsRule() throws {
        let state = ConnectionsState()
        state.connections = [connection("Linear", tools: Self.linearTools)]
        state.overrides = ["mcp__claude_ai_Linear__save_issue": .allow, "mcp__claude_ai_Linear__get_issue": .never]
        let row = try #require(state.rows.first)
        #expect(row.toolsSummary == "Tools · 4 look things up, 2 change things")
        #expect(row.hasOverrides)
        let tools = Dictionary(uniqueKeysWithValues: row.tools.map { ($0.name, $0) })
        #expect(tools["list_teams"]?.kind == .read)
        #expect(tools["list_teams"]?.rule == .allow && tools["list_teams"]?.defaultRule == .allow)
        #expect(tools["fetch_url"]?.kind == .webRead)
        #expect(tools["fetch_url"]?.rule == .ask)
        #expect(tools["delete_issue"]?.kind == .write && tools["delete_issue"]?.rule == .ask)
        #expect(tools["save_issue"]?.rule == .allow && tools["save_issue"]?.defaultRule == .ask)
        #expect(tools["get_issue"]?.rule == .never && tools["get_issue"]?.defaultRule == .allow)
        #expect(tools["save_issue"]?.caption == "Changes things")
        #expect(tools["list_teams"]?.caption == "Looks things up")
        #expect(Copy.Act.Connections.ruleIsDefault(.ask) == "Ask (default)")
        // The switch moves the web reads' default, and nothing else.
        state.webReadsUnasked = true
        let after = Dictionary(uniqueKeysWithValues: (state.rows.first?.tools ?? []).map { ($0.name, $0) })
        #expect(after["fetch_url"]?.rule == .allow)
        #expect(after["delete_issue"]?.rule == .ask)
        // A name not the connection's own is not listed.
        state.connections = [connection("Linear", tools: ["mcp__claude_ai_Slack__x", "mcp__claude_ai_Linear__list_teams"])]
        #expect(state.rows.first?.tools.map(\.name) == ["list_teams"])
    }

    /// Choosing a tool's default clears its override; anything else sets it.
    @Test func choosingTheDefaultClearsTheOverride() throws {
        let state = ConnectionsState()
        let recorder = Recorder()
        state.actions = recorder
        state.connections = [connection("Linear", tools: Self.linearTools)]
        let save = try #require(state.rows.first?.tools.first { $0.name == "save_issue" })
        state.choose(.allow, for: save)
        state.choose(.ask, for: save)
        state.choose(.never, for: save)
        #expect(recorder.rules.map(\.0) == Array(repeating: "mcp__claude_ai_Linear__save_issue", count: 3))
        #expect(recorder.rules.map(\.1) == [.allow, nil, .never])
    }

    /// **An explicit Ask on a web read is kept** (the act review's
    /// AC-WEBASK-CLEARED): it is stricter than the web-reads switch can make
    /// it, so Always allow then Ask, with the switch off, stores Ask — and
    /// turning the switch on later leaves that tool asking. Every other
    /// default still clears.
    @Test func anExplicitAskOnAWebReadIsKept() throws {
        let state = ConnectionsState()
        let recorder = Recorder()
        state.actions = recorder
        state.connections = [connection("Linear", tools: Self.linearTools)]
        let fetch = try #require(state.rows.first?.tools.first { $0.name == "fetch_url" })
        #expect(fetch.kind == .webRead && fetch.defaultRule == .ask)
        state.choose(.allow, for: fetch)
        state.choose(.ask, for: fetch)
        #expect(recorder.rules.map(\.1) == [.allow, .ask], "Ask is stored, never cleared")
        // As App applies it: the switch turned on later leaves it asking.
        state.overrides["mcp__claude_ai_Linear__fetch_url"] = recorder.rules.last?.1
        state.webReadsUnasked = true
        let after = try #require(state.rows.first?.tools.first { $0.name == "fetch_url" })
        #expect(after.rule == .ask)
        #expect(ActToolLists.make(connections: state.connections, overrides: state.overrides, webReadsUnasked: true)
            .asked.contains("mcp__claude_ai_Linear__fetch_url"))
        // With the switch on, Always allow is the web read's default and clears.
        state.choose(.allow, for: after)
        #expect(recorder.rules.last?.1 == nil)
        // A plain read's and a write's defaults still clear.
        let list = try #require(state.rows.first?.tools.first { $0.name == "list_teams" })
        state.choose(.allow, for: list)
        #expect(recorder.rules.last?.1 == nil)
        let save = try #require(state.rows.first?.tools.first { $0.name == "save_issue" })
        state.choose(.ask, for: save)
        #expect(recorder.rules.last?.1 == nil)
    }

    @Test func theNoteIsTheOneActsLeave() {
        let state = ConnectionsState()
        #expect(state.noteSentence == nil)
        state.note = .mayHaveHappened(label: "Linear")
        #expect(state.noteSentence == Copy.ActConnect.noteMayHaveHappened(label: "Linear"))
    }

    /// The residue: the threat model's sentences that still hold, word for
    /// word, and what a conversation adds — no learning, Always allow the
    /// user's own choice, three unread at most.
    @Test func theResidueIsAConversations() {
        let residue = ConnectionsState().residue
        #expect(!residue.contains(Copy.Act.residue[5]), "auto is gone")
        #expect(!residue.contains(Copy.Act.residue[8]), "nothing is learned")
        for index in [0, 1, 2, 3, 4, 6, 7, 9, 10] {
            #expect(residue.contains(Copy.Act.residue[index]), "\(index)")
        }
        #expect(residue.contains { $0.contains("At most three go unread") })
        #expect(residue.contains { $0.contains("Lookups run without asking") })
    }

    /// Every press reaches App with the row's own name; nothing here signs in,
    /// opens anything or stores a rule itself.
    @Test func thePressesGoToApp() throws {
        let view = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/GlintUI/Views/Companion/Library/ConnectionsPane.swift")
        let source = try String(contentsOf: view, encoding: .utf8)
        for called in ["state.actions?.connect(name: row.id)", "state.actions?.refresh()", "state.actions?.dismissNote()",
                       "state.choose($0, for: tool)", "state.actions?.setWebReadsUnasked($0)",
                       "state.actions?.resetRules(connection: row.id)"]
        {
            #expect(source.contains(called), "\(called)")
        }
        #expect(!source.contains("NSWorkspace"), "opening the page is App's")
        #expect(!source.contains("UserDefaults"), "storing a rule is App's")
        // The old sections are gone.
        #expect(!source.contains("forgetPlace") && !source.contains("removeRule"))
    }

    /// It lays out in the companion's column in each state.
    @Test func thePaneLaysOut() {
        for (name, state) in PopoverFixtures.connectionsStates() {
            let host = NSHostingView(rootView: ConnectionsPane(state: state).frame(width: 504))
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.height > 300, "\(name)")
            #expect(host.fittingSize.width <= 504, "\(name)")
        }
    }
}
