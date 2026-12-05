//  ReadModeActLineTests.swift — a Read-mode engine refuses act mode's lines.
//
//  M8 types `can_use_tool`, `elicitation`, `control_cancel_request` and the
//  `user` line's `tool_result` for the act session (`StreamJSONActMessages`).
//  Read mode's recipe has no tool, no server and no permission host, so a CLI
//  that sends any of them has left that recipe: the turn ends
//  `.invariantFailed`, nothing of it reaches the consumer, and the process
//  goes (ARCHITECTURE §3.5 step 4) — the same as an `init` reporting a tool.
//  An inbound control subtype nobody types is refused the same way. A `user`
//  line with no tool result — the CLI's own note after an interrupt — is not
//  (the interrupt tests run through one).
//
//  Red first: before M8 these were drift (a `can_use_tool`) or ignored (a
//  `user` line), and the turn ended `.protocolDrift` or `.done` with the
//  process kept.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("A Read-mode engine refuses act mode's lines")
struct ReadModeActLineTests {
    /// A turn whose stream carries `line` after its passing `init` and one
    /// delta of text.
    private static func refusal(after line: String) async -> (events: [EngineEvent], process: FakeClaudeProcess?) {
        var behaviour = ClaudeBehaviour.standard
        behaviour.turn = [WireFixtures.rewriteTurn[0], WireFixtures.rewriteTurn[4], line]
            + Array(WireFixtures.rewriteTurn.suffix(1))
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        return (events, host.processes.last)
    }

    private static func expectRefused(after line: String, _ label: String) async {
        let (events, process) = await refusal(after: line)
        if let process { await ClaudeTestbed.until { !process.isRunning } }
        #expect(events.last?.errorKind == .invariantFailed, "\(label): the turn was not refused")
        #expect(!events.contains { $0.isDone }, "\(label): the turn ended as done")
        #expect(process?.isRunning == false, "\(label): the process was kept")
    }

    @Test func aPermissionRequestIsRefused() async {
        await Self.expectRefused(after: ActWireFixtures.permissionRequest[0], "can_use_tool")
    }

    @Test func anElicitationIsRefused() async {
        await Self.expectRefused(after: ActWireFixtures.elicitation[0], "elicitation")
    }

    @Test func aCancelIsRefused() async {
        await Self.expectRefused(after: ActWireFixtures.cancel[0], "control_cancel_request")
    }

    /// A tool ran: the CLI echoes its result. Read mode never runs one —
    /// since lane A a tool in a plain answer, in its own words, and Claude
    /// answers paused for that version (CR-16, `ClaudeResilienceTests`).
    @Test func aToolResultIsRefused() async {
        let (events, process) = await Self.refusal(after: ActWireFixtures.toolResult[0])
        if let process { await ClaudeTestbed.until { !process.isRunning } }
        #expect(events.last?.errorKind == .toolInAnswer, "the turn was not refused as a tool in an answer")
        #expect(!events.contains { $0.isDone })
        #expect(process?.isRunning == false, "the process was kept")
    }

    /// An inbound subtype nobody types — before M8 a `.protocolDrift` that
    /// kept the process.
    @Test func anUnknownInboundControlRequestIsRefused() async {
        await Self.expectRefused(after: ActWireFixtures.hookCallback[0], "hook_callback")
    }

    /// The interrupt's own note is no tool result: the turn ends as it did.
    @Test func aUserNoteIsNotRefused() async {
        let (events, process) = await Self.refusal(after: ActWireFixtures.denied[1])
        #expect(events.last?.isDone == true)
        #expect(process?.isRunning == true)
    }
}
