//  ConnectionsPaneModelTests.swift — Settings › Connections per engine (acting
//  with ChatGPT, §6 lane U; M1's pane half): ChatGPT's Experimental switch at
//  the top, offered only with an act session and its residue; while it is off,
//  the switch alone, nothing listed; while it is on, ChatGPT's own connections
//  and rules, kept apart from Claude's. `ConnectionsPaneTests` holds Claude's,
//  unmodified.

import AppKit
import Foundation
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

@MainActor
final class ChatGPTPaneRecorder: ConnectionsActions {
    var calls: [String] = []
    func refresh() { calls.append("refresh") }
    func connect(name: String) { calls.append("connect \(name)") }
    func dismissNote() { calls.append("dismiss") }
    func setRule(tool: String, rule: ActToolRule?) { calls.append("claude rule \(tool) \(String(describing: rule))") }
    func setWebReadsUnasked(_ on: Bool) { calls.append("claude web \(on)") }
    func resetRules(connection: String) { calls.append("claude reset \(connection)") }
    func setActing(_ on: Bool, engine: EngineID) { calls.append("acting \(engine) \(on)") }
    func setRule(_ rule: ActToolRule?, for ref: ActToolRef) {
        calls.append("rule \(ref.engine) \(ref.connection) \(ref.tool) \(String(describing: rule))")
    }

    func setWebReadsUnasked(_ on: Bool, engine: EngineID) { calls.append("web \(engine) \(on)") }
    func resetRules(engine: EngineID, connection: String) { calls.append("reset \(engine) \(connection)") }
}

@MainActor
@Suite("Acting with ChatGPT: Settings › Connections")
struct ConnectionsPaneModelTests {
    static let linear = ActConnection(name: "Linear", status: "connected",
                                      tools: ["list_teams", "save_issue"])

    static func chatGPT(on: Bool, offered: Bool = true) -> (ConnectionsState, ChatGPTPaneRecorder) {
        let state = ConnectionsState()
        let recorder = ChatGPTPaneRecorder()
        state.actions = recorder
        state.engine = .chatgpt
        state.actingSwitchOffered = offered
        state.actingOn = on
        state.connections = [Self.linear]
        return (state, recorder)
    }

    /// Offered only for ChatGPT, only with a session, and only with its
    /// residue published: never offered without its sentences.
    @Test func theSwitchIsOfferedOnlyWithASessionAndItsResidue() {
        #expect(!ActActingSwitch.isOffered(.claude, hasActSession: true))
        #expect(!ActActingSwitch.isOffered(.chatgpt, hasActSession: false))
        #expect(ActActingSwitch.isOffered(.chatgpt, hasActSession: true)
            == (Copy.Act.Connections.residue(for: .chatgpt) != nil))
    }

    /// Off: the switch and its warning, and nothing else — no row, no rule,
    /// no residue list (M1: let the pane discover while off).
    @Test func offIsTheSwitchAlone() {
        let (state, recorder) = Self.chatGPT(on: false)
        #expect(state.showsActingSwitch)
        #expect(!state.showsConnections)
        #expect(state.rows.isEmpty)
        state.setActing(true)
        #expect(recorder.calls == ["acting chatgpt true"])
        #expect(Copy.Act.Connections.actWithChatGPT == "Act with ChatGPT")
        #expect(Copy.Act.Connections.experimentalLine == "Experimental · Less tested than acting with Claude.")
    }

    /// Not offered, the switch is not drawn and does nothing when pressed.
    @Test func notOfferedTheSwitchDoesNothing() {
        let (state, recorder) = Self.chatGPT(on: false, offered: false)
        #expect(!state.showsActingSwitch)
        state.setActing(true)
        #expect(recorder.calls.isEmpty)
    }

    /// On: ChatGPT's connections by Codex's names, no vendor rows and no
    /// Connect, each tool keyed by the connection and the tool.
    @Test func onListsChatGPTsOwn() throws {
        let (state, recorder) = Self.chatGPT(on: true)
        #expect(state.showsConnections)
        #expect(state.rows.map(\.name) == ["Linear"])
        let row = try #require(state.rows.first)
        #expect(row.button == nil)
        #expect(row.tools.map(\.name) == ["list_teams", "save_issue"])
        #expect(row.tools.allSatisfy { $0.connection == "Linear" })
        let save = try #require(row.tools.last)
        #expect(save.kind == .write && save.rule == .ask)
        state.choose(.allow, for: save)
        state.reset(row)
        state.setWebReads(true)
        #expect(recorder.calls == ["rule chatgpt Linear save_issue Optional(GlintCore.ActToolRule.allow)",
                                   "reset chatgpt Linear", "web chatgpt true"])
        // ChatGPT's own overrides drive its rows; Claude's never do.
        state.overrides = ["save_issue": .allow]
        #expect(state.rows.first?.tools.last?.rule == .ask)
        state.chatGPTOverrides = [ActToolRef.Key.chatgpt(connection: "Linear", tool: "save_issue"): .allow]
        #expect(state.rows.first?.tools.last?.rule == .allow)
        #expect(state.rows.first?.hasOverrides == true)
    }

    /// It lays out in the companion's column, and an empty residue list has
    /// no section: the pane draws it only through `showsResidue`.
    @Test func thePaneLaysOutWithNoEmptyResidueSection() throws {
        for (name, state) in PopoverFixtures.chatGPTConnectionsStates() {
            let host = NSHostingView(rootView: ConnectionsPane(state: state).frame(width: 504))
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width <= 504, "\(name)")
            #expect(state.showsResidue == !state.residue.isEmpty, "\(name)")
        }
        let (chatGPT, _) = Self.chatGPT(on: true)
        #expect(chatGPT.showsResidue == (Copy.Act.Connections.residue(for: .chatgpt) != nil))
        #expect(ConnectionsState().showsResidue)
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/GlintUI/Views/Companion/Library/ConnectionsPane.swift").standardized
        let source = try String(contentsOf: url, encoding: .utf8)
        let section = try #require(source.range(of: "ObsidianSection(title: Copy.ActConnect.residueTitle)"))
        let before = source[..<section.lowerBound].split(separator: "\n").last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        #expect(before?.trimmingCharacters(in: .whitespaces) == "if state.showsResidue {")
    }

    /// Claude's pane is as it was: its vendor rows, its rules, its presses.
    @Test func claudeIsAsItWas() {
        let state = ConnectionsState()
        let recorder = ChatGPTPaneRecorder()
        state.actions = recorder
        #expect(state.engine == .claude)
        #expect(!state.showsActingSwitch && state.showsConnections)
        #expect(state.rows.contains { $0.name == "Linear" && $0.button == Copy.Act.Connections.connect })
        #expect(state.residue == Copy.Act.Connections.residue)
        state.setWebReads(true)
        state.setActing(true)
        #expect(recorder.calls == ["claude web true"])
        #expect(Copy.Act.Connections.intro(.claude) == Copy.Act.Connections.intro)
    }
}
