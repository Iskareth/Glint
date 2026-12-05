//  CodexActReadRuleTests.swift — the only Allow without a press (the ChatGPT
//  act build plan's M2): a read by its name, on a personal plan, with no
//  annotation that makes it a write (D15). The session never allows a write
//  itself — not even under Always allow, which is the card's and the App's
//  (D5) — and an annotation only ever tightens.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex act session: the read rule")
struct CodexActReadRuleTests {
    typealias Lines = CodexActLines
    typealias Testbed = CodexActTestbed

    static func asking(_ item: JSONValue) -> FakeCodexActHost {
        FakeCodexActHost { process, heard in
            guard case let .turnStart(_, _, turn) = heard else { return }
            process.emit(Lines.started(item, turn: turn))
            process.emit(Lines.question("q1", itemID: item.text("id") ?? "", turn: turn))
        }
    }

    /// Holds and writes nothing: the call waits on the card.
    static func holds(_ host: FakeCodexActHost, _ request: ActConversationRequest = Testbed.request()) async -> Bool {
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(request))
        let ready = await log.hold()
        let written = host.last?.answers(to: "q1").isEmpty == true
        let none = await session.allowsWritten.isEmpty
        await session.cancel()
        _ = await log.end()
        return ready != nil && written && none
    }

    @Test("Always allow on a write still holds it: the session never allows a write by rule")
    func alwaysAllowOnAWriteHolds() async {
        let host = Self.asking(Lines.call("call-1"))
        let scope = Testbed.scope(rules: Testbed.rules(.allow, tool: "linear_create_issue"))
        #expect(await Self.holds(host, Testbed.request(scope)))
    }

    @Test("D15: a read whose catalogue entry says destructive holds")
    func aCatalogueAnnotationTightens() async {
        let host = Self.asking(Lines.call("call-1", tool: "linear_search_issues", arguments: ["team": "Engineering"]))
        host.edits["mcpServerStatus/list"] = { entries in
            .array((entries.arrayValue ?? []).map { server in
                server.editing(["tools"]) { tools in
                    tools.editingMembers { members in
                        members["linear_search_issues"] = members["linear_search_issues"]?.editing(["annotations"]) {
                            _ in ["destructiveHint": true]
                        }
                    }
                }
            })
        }
        #expect(await Self.holds(host))
    }

    @Test("D15: a read whose item says it is not read-only holds")
    func anItemAnnotationTightens() async {
        let host = Self.asking(Lines.call("call-1", tool: "linear_search_issues", arguments: ["team": "Engineering"],
                                          readOnlyHint: false))
        #expect(await Self.holds(host))
    }

    @Test("an annotation never loosens: a write named so, marked read-only, still holds")
    func anAnnotationNeverLoosens() async {
        let host = Self.asking(Lines.call("call-1", readOnlyHint: true))
        let scope = Testbed.scope(rules: Testbed.rules(.allow, tool: "linear_create_issue"))
        #expect(await Self.holds(host, Testbed.request(scope)))
    }

    /// A read under the user's Allow, asked with 708's members after `edit`.
    static func readAsked(_ edit: (@Sendable (inout [String: JSONValue]) -> Void)?) -> FakeCodexActHost {
        let item = Lines.call("call-1", tool: "linear_search_issues", arguments: ["team": "Engineering"],
                              readOnlyHint: true)
        return FakeCodexActHost { process, heard in
            guard case let .turnStart(_, _, turn) = heard else { return }
            process.emit(Lines.started(item, turn: turn))
            process.emit(Lines.question("q1", itemID: "call-1", turn: turn, edit: edit))
        }
    }

    @Test("""
    a read under Allow, asked with members 708 did not measure, gets its card: \
    Allow waits for ⌘⏎ (correction 15)
    """)
    func anUnmeasuredAskHoldsARead() async throws {
        let scope = Testbed.scope(rules: Testbed.rules(.allow, tool: "linear_search_issues"))
        let edits: [(String, @Sendable (inout [String: JSONValue]) -> Void)] = [
            ("one member more", { $0["autoApprove"] = true }),
            ("autoResolutionMs missing", { $0.removeValue(forKey: "autoResolutionMs") }),
        ]
        for (name, edit) in edits {
            let host = Self.readAsked(edit)
            let session = Testbed.session(host)
            let log = ConversationLog(await session.startConversation(Testbed.request(scope)))
            let ready = try #require(await log.hold(), "\(name): \(log.events)")
            #expect(ready.autoVerdict == .showCard(reason: ""), "\(name)")
            #expect(host.last?.answers(to: "q1").isEmpty == true, "\(name): answered before a press")
            #expect(await session.allowsWritten.isEmpty, "\(name)")
            let decision = try #require(Testbed.allow(ready, values: ["team": "Engineering"]), "\(name)")
            #expect(await session.decide(decision) == .written, "\(name)")
            #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Allow"], "\(name)")
            #expect(await session.allowsWritten.map(\.byRule) == [false], "\(name): Allow came from the press")
            await session.cancel()
            _ = await log.end()
        }

        // The control: asked in exactly 708's shape, the same read is
        // allowed by the rule, with no card.
        let host = Self.readAsked(nil)
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request(scope)))
        await log.wait { events in events.contains { if case .looking = $0 { true } else { false } } }
        #expect(log.holds.isEmpty)
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Allow"])
        #expect(await session.allowsWritten.map(\.byRule) == [true])
        await session.cancel()
        _ = await log.end()
    }

    @Test("Ask on a read holds it")
    func askOnAReadHolds() async {
        let host = Self.asking(Lines.call("call-1", tool: "linear_search_issues", arguments: ["team": "Engineering"],
                                          readOnlyHint: true))
        let scope = Testbed.scope(rules: Testbed.rules(.ask, tool: "linear_search_issues"))
        #expect(await Self.holds(host, Testbed.request(scope)))
    }
}
