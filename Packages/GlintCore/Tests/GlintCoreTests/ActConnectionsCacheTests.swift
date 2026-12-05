//  ActConnectionsCacheTests.swift — `act.connections`, read strictly back
//  (typed acts, 2026-11; the build spec §C3). What is in `UserDefaults` is
//  anyone's to write, and these names reach a spawn's argv through `ActScope`:
//  an entry that is not what discovery wrote is read as never kept.

import Foundation
import Testing
@testable import GlintCore

@Suite("The connections cache")
struct ActConnectionsCacheTests {
    static let linear = ActConnection(name: "claude.ai Linear", status: "connected",
                                      tools: ["mcp__claude_ai_Linear__save_issue", "mcp__claude_ai_Linear__list_issues"])

    @Test func whatIsWrittenIsReadBack() {
        let connections = [Self.linear, ActConnection(name: "claude.ai Gmail", status: nil, tools: [])]
        #expect(ActConnectionsCache.decode(ActConnectionsCache.encode(connections)) == connections)
    }

    @Test func eachStatusIsReadBack() {
        for status in ["connected", "pending", "needs-auth", "failed", "disabled"] {
            let connection = ActConnection(name: "claude.ai Linear", status: status, tools: [])
            #expect(ActConnectionsCache.decode(ActConnectionsCache.encode([connection])) == [connection], "\(status)")
        }
    }

    /// A bad entry goes, and the good ones beside it stay.
    @Test func aBadEntryDropsThatEntryAlone() {
        let good = ActConnectionsCache.encode([Self.linear])[0]
        let tool = "mcp__claude_ai_Linear__save_issue"
        let bad: [Any] = [
            "not a dictionary",
            ["status": "connected", "tools": [tool]], // no name
            ["name": "", "tools": []],
            ["name": String(repeating: "x", count: 129), "tools": []],
            ["name": "claude.ai Lin\u{0}ear", "tools": []],
            ["name": "claude.ai Lin\nar", "tools": []],
            ["name": "claude.ai Lin\u{200B}ear", "tools": []],
            ["name": 7, "tools": []],
            ["name": "claude.ai Linear"], // no tools
            ["name": "claude.ai Linear", "tools": "save_issue"],
            ["name": "claude.ai Linear", "tools": [7]],
            ["name": "claude.ai Linear", "tools": ["save_issue"]], // not a full name
            ["name": "claude.ai Linear", "tools": ["--dangerously-skip-permissions"]],
            ["name": "claude.ai Linear", "tools": ["mcp__claude_ai_Slack__slack_send_message"]], // another server's
            ["name": "claude.ai Linear", "tools": ["mcp__claude_ai_Linear__x y"]],
            ["name": "claude.ai Linear", "status": "bad", "tools": []],
            ["name": "claude.ai Linear", "status": 1, "tools": []],
        ]
        for entry in bad {
            #expect(ActConnectionsCache.decode([entry]).isEmpty, "\(entry)")
        }
        #expect(ActConnectionsCache.decode(bad + [good]) == [Self.linear])
    }

    /// A listing of nothing says nothing: the CLI's `init` lists no connector when
    /// its fetch failed or was slow, and routing must not stop for it.
    @Test func aListingOfNothingKeepsTheList() {
        #expect(ActConnectionsCache.merged([], over: [Self.linear]) == [Self.linear])
        #expect(ActConnectionsCache.merged([], over: []).isEmpty)
    }

    /// One still connecting keeps the tools it had, and says it is connecting.
    /// One listed with tools, or in any other state, is as listed.
    @Test func oneStillConnectingKeepsItsTools() {
        let pending = ActConnection(name: Self.linear.name, status: "pending", tools: [])
        #expect(ActConnectionsCache.merged([pending], over: [Self.linear])
            == [ActConnection(name: Self.linear.name, status: "pending", tools: Self.linear.tools)])
        #expect(ActConnectionsCache.merged([pending], over: []) == [pending], "nothing known to keep")

        let signedOut = ActConnection(name: Self.linear.name, status: "needs-auth", tools: [])
        #expect(ActConnectionsCache.merged([signedOut], over: [Self.linear]) == [signedOut])
        let listed = ActConnection(name: Self.linear.name, status: "pending", tools: ["mcp__claude_ai_Linear__save_issue"])
        #expect(ActConnectionsCache.merged([listed], over: [Self.linear]) == [listed])

        // A connection the listing left out goes: only an empty listing says nothing.
        let gmail = ActConnection(name: "claude.ai Gmail", status: "connected", tools: [])
        #expect(ActConnectionsCache.merged([gmail], over: [Self.linear]) == [gmail])
    }

    @Test func whatIsNoListIsNothing() {
        #expect(ActConnectionsCache.decode(nil).isEmpty)
        #expect(ActConnectionsCache.decode("text").isEmpty)
        #expect(ActConnectionsCache.decode(["name": "claude.ai Linear"]).isEmpty)
    }
}
