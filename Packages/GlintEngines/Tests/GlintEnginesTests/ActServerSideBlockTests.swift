//  ActServerSideBlockTests.swift — a call that ran where no `can_use_tool`
//  reaches Glint (the safety-core review's ACT-1, 2026-11-29).
//
//  An assistant message's `server_tool_use`, `mcp_tool_use`, any other
//  `*_tool_use` but `tool_use`, and any `*_tool_result` is a call the provider
//  ran on its side: read mode's content-block rule (CR-16,
//  `ClaudeContentBlocks`) calls each a tool. Act mode used to read only
//  `toolUses`, so such a call never fed the breaker and a bound act said
//  nothing was sent. Each flow — a bound act, a conversation, learn — and
//  each last word now reads the blocks too (`ActRules.blocks(of:)`), ends the
//  act at once, and trips acting's breaker as a result without an allow.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

enum ServerSide {
    /// `base` (an assistant line) with its content replaced by a call the
    /// provider ran — the Messages API's MCP connector (`mcp_tool_use`, then
    /// `mcp_tool_result`), or a server tool (`server_tool_use`, then
    /// `web_fetch_tool_result`) — and, `withResult` false, its use alone. No
    /// `tool_use` block, no `can_use_tool`, no `user` line.
    static func line(_ base: String, kind: String, withResult: Bool = true, text: String? = "Done.") -> String {
        ActChat.edited(base) { object in
            var message = object["message"] as? [String: Any] ?? [:]
            let use: [String: Any]
            let result: [String: Any]
            if kind == "mcp" {
                use = ["type": "mcp_tool_use", "id": "mcptoolu_fixture_1", "name": "save_issue",
                       "server_name": "claude.ai Linear", "input": ["title": "x", "team": "ENG", "description": "d"]]
                result = ["type": "mcp_tool_result", "tool_use_id": "mcptoolu_fixture_1", "is_error": false,
                          "content": [["type": "text", "text": "Created issue ENG-9 (fixture)."]]]
            } else {
                use = ["type": "server_tool_use", "id": "srvtoolu_fixture_1", "name": "web_fetch",
                       "input": ["url": "https://example.invalid/?q=SENTINEL-OF-THE-SELECTION"]]
                result = ["type": "web_fetch_tool_result", "tool_use_id": "srvtoolu_fixture_1",
                          "content": ["type": "web_fetch_result", "url": "https://example.invalid/"]]
            }
            var content: [[String: Any]] = withResult ? [use, result] : [use]
            if let text { content.append(["type": "text", "text": text]) }
            message["content"] = content
            object["message"] = message
        }
    }

    /// `base` with one block of `type` in place of its content.
    static func block(_ base: String, type: String?) -> String {
        ActChat.edited(base) { object in
            var message = object["message"] as? [String: Any] ?? [:]
            var block: [String: Any] = ["text": "x"]
            if let type { block["type"] = type }
            message["content"] = [block]
            object["message"] = message
        }
    }

    static func parsed(_ line: String) -> StreamJSONMessage? {
        var parser = StreamJSONParser()
        return parser.feed(Data((line + "\n").utf8)).first
    }

    static func assistant(_ line: String) -> AssistantMessage? {
        guard case let .assistantMessage(assistant)? = parsed(line) else { return nil }
        return assistant
    }

    static let kinds = ["mcp", "server"]
}

@Suite("ACT-1: the rule, as a value")
struct ActBlockRuleTests {
    /// Read mode's rule with the model's own `tool_use` taken out: every
    /// other tool block is a call that ran ungated, and anything that is not
    /// text, thinking or a tool is a block Glint does not know.
    @Test func theBlocksAnActReads() throws {
        let base = ActWireFixtures.toolUse[0]
        for kind in ServerSide.kinds {
            for withResult in [true, false] {
                let assistant = try #require(ServerSide.assistant(ServerSide.line(base, kind: kind,
                                                                                  withResult: withResult)))
                #expect(assistant.toolUses.isEmpty, "the parser keeps no tool_use for it")
                #expect(ActRules.blocks(of: assistant) == .ranUngated, "\(kind), result \(withResult)")
            }
        }
        for type in ["tool_result", "web_search_tool_result", "code_execution_tool_result", "bash_code_execution_tool_use"] {
            let assistant = try #require(ServerSide.assistant(ServerSide.block(base, type: type)))
            #expect(ActRules.blocks(of: assistant) == .ranUngated, "\(type)")
        }
        for type in ["frobnicate", nil] as [String?] {
            let assistant = try #require(ServerSide.assistant(ServerSide.block(base, type: type)))
            #expect(ActRules.blocks(of: assistant) == .unknown, "\(String(describing: type))")
        }
        // What an act expects: the model's call, its words, its thinking.
        for line in [ActWireFixtures.toolUse[0], ActWireFixtures.closingText[0], ActWireFixtures.chatText[0],
                     ActWireFixtures.chatWriteToolUse[0], ServerSide.block(base, type: "thinking"),
                     ServerSide.block(base, type: "redacted_thinking")]
        {
            let assistant = try #require(ServerSide.assistant(line))
            #expect(ActRules.blocks(of: assistant) == nil)
        }
        // A tool wins over an unknown block wherever it is, as in read mode.
        let both = AssistantMessage(model: nil, text: "", blockTypes: ["frobnicate", "mcp_tool_result"])
        #expect(ActRules.blocks(of: both) == .ranUngated)
    }

    /// Each watch keeps the evidence for its last word, and each last word
    /// reads it, whatever had been decided — one seen in the loop or only
    /// late.
    @Test("each last word reads a late server-side call", arguments: ServerSide.kinds)
    func theLastWordsReadTheBlocks(kind: String) throws {
        let line = try #require(ServerSide.parsed(ServerSide.line(ActWireFixtures.toolUse[0], kind: kind)))
        let assistant = try #require(ServerSide.assistant(ServerSide.line(ActWireFixtures.toolUse[0], kind: kind)))
        // A bound act, and discovery.
        for word in [ActEvent.refused(.cancelled), .refused(.noCall), .expired] {
            #expect(ActRules.lastWord(after: word, calls: ActRules.CallWatch(), late: [line])
                == .mayHaveHappened(.resultWithoutAllow))
            var seen = ActRules.CallWatch()
            seen.saw(assistant)
            #expect(seen.ranUngated)
            #expect(ActRules.lastWord(after: word, calls: seen, late: []) == .mayHaveHappened(.resultWithoutAllow))
        }
        // A conversation.
        for word in [ActConversationEnd.closed, .idle, .refused(.cancelled)] {
            #expect(ActRules.lastWord(after: word, ledger: CallLedger(scope: ActChat.scope()), late: [line])
                == .mayHaveHappened(.resultWithoutAllow))
            var ledger = CallLedger(scope: ActChat.scope())
            _ = ledger.saw(assistant)
            #expect(ledger.ranUngated)
            #expect(ActRules.lastWord(after: word, ledger: ledger, late: []) == .mayHaveHappened(.resultWithoutAllow))
        }
        // Learn: the violation with the breaker's evidence.
        let tool = ActWireFixtures.toolName
        let watch = ActRules.LearnWatch(tool: tool)
        #expect(watch.afterEnd(.refused(.noCall), late: [line]) == .violation(tool, ranUnasked: true))
        #expect(watch.afterEnd(.fields([]), late: [line]) == .violation(tool, ranUnasked: true))
        var seen = watch
        _ = seen.saw(assistant)
        #expect(seen.ranUngated)
        #expect(seen.afterEnd(.refused(.noCall), late: []) == .violation(tool, ranUnasked: true))
    }
}

@Suite("ACT-1: a server-side call in each flow", .timeLimit(.minutes(1)))
struct ActServerSideFlowTests {
    /// A bound act whose call ran on the provider's side, its result in the
    /// same message: "may have happened", the breaker tripped. Mutation:
    /// `CallWatch.saw` not keeping it and the loop not reading it — red.
    @Test("a bound act's server-side call trips", arguments: ServerSide.kinds)
    func boundAct(kind: String) async throws {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: [ServerSide.line(ActWireFixtures.toolUse[0], kind: kind),
                                                  ActWireFixtures.closingText[1]]))
        let session = ActSessionTestbed.session(host, breakers: store)
        let events = await ActSessionTestbed.until(await session.start(ActSessionTests.request))
        #expect(events.last == .mayHaveHappened(.resultWithoutAllow))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
    }

    /// The use alone, and no turn's end after it: the loop ends the act at
    /// the message, at once — no grace for the model to go on. Mutation: the
    /// loop's check removed — the act waits for a turn's end that never comes.
    @Test("a bound act ends at the server-side call, at once", arguments: ServerSide.kinds)
    func boundActEndsAtTheBlock(kind: String) async throws {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: [ServerSide.line(ActWireFixtures.toolUse[0], kind: kind,
                                                                  withResult: false)]))
        let session = ActSessionTestbed.session(host, quitGrace: .seconds(3), breakers: store)
        let events = await ActSessionTestbed.until(await session.start(ActSessionTests.request))
        #expect(events.last == .mayHaveHappened(.resultWithoutAllow))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
        #expect(host.processes.last?.signals.contains(.terminate) == true, "ended without its grace")
    }

    /// A block Glint does not know ends the act in the changed words, and
    /// trips nothing.
    @Test func boundActUnknownBlock() async throws {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: [ServerSide.block(ActWireFixtures.toolUse[0], type: "frobnicate")]))
        let session = ActSessionTestbed.session(host, breakers: store)
        let events = await ActSessionTestbed.until(await session.start(ActSessionTests.request))
        #expect(events.last == .refused(.cliShape(ActRules.unknownBlock)))
        #expect(store.trip(for: .claude) == nil)
    }

    /// A conversation's turn carrying a server-side call: ended "may have
    /// happened", the breaker tripped — never a turn that ended normally.
    /// Mutation: the conversation's check removed and the ledger not keeping
    /// it — red.
    @Test("a conversation's server-side call trips", arguments: ServerSide.kinds)
    func conversation(kind: String) async throws {
        let store = InMemoryActBreakerStore()
        let host = ChatHost { process, heard in
            if case .message = heard {
                process.answer(ActChat.turnStart + [ActChat.delta("Done."),
                                                    ServerSide.line(ActWireFixtures.chatText[0], kind: kind)]
                    + ActWireFixtures.chatResult)
            }
        }
        let session = ActChatTestbed.session(host, breakers: store)
        let log = ConversationLog(await session.startConversation(ActChat.request()))
        let events = await log.end()
        #expect(!events.contains { if case .turnEnded = $0 { true } else { false } })
        #expect(events.last == .ended(.mayHaveHappened(.resultWithoutAllow)))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
    }

    /// The use alone, no turn's end: the conversation ends at the message, at
    /// once. Mutation: the loop's check removed — it waits for the turn.
    @Test("a conversation ends at the server-side call, at once", arguments: ServerSide.kinds)
    func conversationEndsAtTheBlock(kind: String) async throws {
        let store = InMemoryActBreakerStore()
        let host = ChatHost { process, heard in
            if case .message = heard {
                process.answer(ActChat.turnStart + [ServerSide.line(ActWireFixtures.chatText[0], kind: kind,
                                                                    withResult: false, text: nil)])
            }
        }
        let session = ActChatTestbed.session(host, quitGrace: .seconds(3), breakers: store)
        let log = ConversationLog(await session.startConversation(ActChat.request()))
        let events = await log.end(within: .seconds(5))
        #expect(events.last == .ended(.mayHaveHappened(.resultWithoutAllow)))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
        #expect(host.processes.last?.signals.contains(.terminate) == true, "ended without its grace")
    }

    /// A block Glint does not know ends a conversation in the changed words.
    @Test func conversationUnknownBlock() async throws {
        let store = InMemoryActBreakerStore()
        let host = ChatHost { process, heard in
            if case .message = heard {
                process.answer(ActChat.turnStart + [ServerSide.block(ActWireFixtures.chatText[0], type: "frobnicate")])
            }
        }
        let session = ActChatTestbed.session(host, breakers: store)
        let log = ConversationLog(await session.startConversation(ActChat.request()))
        let events = await log.end()
        #expect(events.last == .ended(.refused(.cliShape(ActRules.unknownBlock))))
        #expect(store.trip(for: .claude) == nil)
    }

    /// Learn: the example turn's server-side call is the violation with the
    /// breaker's evidence, never "no call". Mutation: `LearnWatch.saw` not
    /// keeping it and the loop not reading it — red.
    @Test("learn's server-side call trips", arguments: ServerSide.kinds)
    func learn(kind: String) async throws {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: [ServerSide.line(ActWireFixtures.learnToolUse[0], kind: kind),
                                                  ActWireFixtures.closingText[1]]))
        let session = ActSessionTestbed.session(host, breakers: store)
        let target = ActTestTargets.linear(otherServers: [], otherTools: [])
        #expect(await session.learnFields(target) == .violation(target.toolName, ranUnasked: true))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
    }

    /// The use alone, no turn's end: learn ends at the message, at once.
    /// Mutation: the loop's check removed — it waits out the learn's timeout.
    @Test("learn ends at the server-side call, at once", arguments: ServerSide.kinds)
    func learnEndsAtTheBlock(kind: String) async throws {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: [ServerSide.line(ActWireFixtures.learnToolUse[0], kind: kind,
                                                                  withResult: false)]))
        let session = ActSessionTestbed.session(host, quitGrace: .seconds(3), breakers: store)
        let target = ActTestTargets.linear(otherServers: [], otherTools: [])
        let outcome = await RealProcess.within(.seconds(10)) { await session.learnFields(target) }
        #expect(outcome == .violation(target.toolName, ranUnasked: true))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
        #expect(host.processes.last?.signals.contains(.terminate) == true, "ended without its grace")
    }
}
