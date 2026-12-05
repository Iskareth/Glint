//  ActFixtureTests.swift — `fake-claude.sh`'s act data is `ActWireFixtures`.
//
//  The fake's act modes answer from `Tools/fixtures/fake-claude-act.jsonl`;
//  the parser and gate tests read `ActWireFixtures`. They are one table,
//  generated together and frozen, and this keeps them byte-identical, as
//  `theProtocolFixtureIsWireFixtures` does for Read mode's.

import Foundation
import Testing

@Suite("The act fixture")
struct ActFixtureTests {
    static var fixture: URL {
        LocalCaptures.fixturesDirectory.appending(path: "fake-claude-act.jsonl")
    }

    static let sections: [String: [String]] = [
        "actInit": ActWireFixtures.actInit,
        "clearAnswer": ActWireFixtures.clearAnswer,
        "toolUse": ActWireFixtures.toolUse,
        "permissionRequest": ActWireFixtures.permissionRequest,
        "toolResult": ActWireFixtures.toolResult,
        "closingText": ActWireFixtures.closingText,
        "denied": ActWireFixtures.denied,
        "elicitation": ActWireFixtures.elicitation,
        "cancel": ActWireFixtures.cancel,
        "statusModeChange": ActWireFixtures.statusModeChange,
        "hookCallback": ActWireFixtures.hookCallback,
        "orgAskPermissionRequest": ActWireFixtures.orgAskPermissionRequest,
        "secondPermissionRequest": ActWireFixtures.secondPermissionRequest,
        "discoveryInit": ActWireFixtures.discoveryInit,
        "learnToolUse": ActWireFixtures.learnToolUse,
        "vendorError": ActWireFixtures.vendorError,
        "permissionRequestWithoutRule": ActWireFixtures.permissionRequestWithoutRule,
        "spilledToolResult": ActWireFixtures.spilledToolResult,
        "maxTurnsResult": ActWireFixtures.maxTurnsResult,
        "learnDenied": ActWireFixtures.learnDenied,
        "chatInit": ActWireFixtures.chatInit,
        "chatMessageStart": ActWireFixtures.chatMessageStart,
        "chatTextDelta": ActWireFixtures.chatTextDelta,
        "chatText": ActWireFixtures.chatText,
        "chatReadToolUse": ActWireFixtures.chatReadToolUse,
        "chatReadResult": ActWireFixtures.chatReadResult,
        "chatWriteToolUse": ActWireFixtures.chatWriteToolUse,
        "chatPermissionRequest": ActWireFixtures.chatPermissionRequest,
        "chatWriteResult": ActWireFixtures.chatWriteResult,
        "chatChangeDenied": ActWireFixtures.chatChangeDenied,
        "chatResult": ActWireFixtures.chatResult,
        "chatMaxTurnsResult": ActWireFixtures.chatMaxTurnsResult,
        "actInit2_1_323": ActWireFixtures.actInit2_1_323,
    ]

    @Test func theActFixtureIsActWireFixtures() throws {
        let text = try String(contentsOf: Self.fixture, encoding: .utf8)
        var found: [String: [String]] = [:]
        var current: String?
        for line in text.split(separator: "\n") where !line.isEmpty {
            let object = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            if object?["fake_claude_act"] != nil { continue }
            if let name = object?["fake_claude_section"] as? String {
                current = name
                found[name] = []
                continue
            }
            let name = try #require(current, "a fixture line comes before any section header")
            found[name, default: []].append(String(line))
        }
        #expect(found.keys.sorted() == Self.sections.keys.sorted())
        for (name, lines) in Self.sections {
            #expect(found[name] == lines, "section \(name) differs from ActWireFixtures.\(name)")
        }
    }

    /// No real identifier reached a committed fixture: the scrub's
    /// placeholders only (CLAUDE.md, "Never do this").
    @Test func theActFixtureHoldsNoRealIdentifier() throws {
        let text = try String(contentsOf: Self.fixture, encoding: .utf8)
        #expect(!text.contains("/Users/"), "a home folder path")
        #expect(!text.contains("mcpsrv"), "a connector id")
        #expect(!text.contains("https://"), "a url")
        #expect(text.range(of: #"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b"#, options: .regularExpression)
            == nil, "an email address")
        #expect(text.range(of: #"msg_01[A-Za-z0-9]{10,}|toolu_01[A-Za-z0-9]{10,}|req_01[A-Za-z0-9]{10,}"#,
                           options: .regularExpression) == nil, "a captured message, tool use or request id")
    }
}
