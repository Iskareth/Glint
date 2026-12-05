//  ActRouteChatGPTTests.swift — the route per engine (acting with ChatGPT, §6
//  lane U; M1's route half): Claude's exactly as it was, ChatGPT's nothing
//  without an act session, the off card only by the narrow grammar while its
//  switch is off, and its own connections while it is on. `ActRouteTests`
//  holds Claude's corpus, unmodified.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@Suite("Acting with ChatGPT: the route")
struct ActRouteChatGPTTests {
    static let claudeLinear = ActConnection(name: "claude.ai Linear", status: "connected", tools: [])
    static let claudeSlack = ActConnection(name: "claude.ai Slack", status: "needs-auth", tools: [])
    static let linear = ActConnection(name: "Linear", status: "connected", tools: [])
    static let notion = ActConnection(name: "Notion", status: "connected", tools: [])

    static let asking = ["create a linear issue out of this", "post this to slack", "create a page in notion",
                         "file a bug in jira"]
    static let ordinary = ["summarise this", "what does this mean?", "make this shorter", "translate this to French",
                           "is linear algebra hard?"]

    /// Claude is `routable(_:selected:listingIsFresh:)` exactly, whatever the
    /// other two say.
    @Test func claudeIsExactlyAsItWas() {
        let listed = [Self.claudeLinear, Self.claudeSlack]
        for fresh in [true, false] {
            let before = ActRoute.routable(listed, selected: .claude, listingIsFresh: fresh)
            for session in [true, false] {
                for experimental in [true, false] {
                    let now = ActRoute.routable(listed, selected: .claude, listingIsFresh: fresh,
                                                hasActSession: session, experimental: experimental)
                    #expect(now == before)
                    #expect(!now.actingOff && now.engine == .claude)
                }
            }
        }
    }

    /// No ChatGPT act session registered: nothing to name, as before.
    @Test func chatGPTWithNoSessionRoutesNothing() {
        for experimental in [true, false] {
            let routable = ActRoute.routable([Self.linear], selected: .chatgpt, listingIsFresh: true,
                                             hasActSession: false, experimental: experimental)
            #expect(routable == .nothing)
            for words in Self.asking + Self.ordinary {
                #expect(ActRoute.decide(typed: words, connections: routable) == .none, "\(words)")
            }
        }
    }

    /// Off: nothing is listed, even what discovery once listed, and words that
    /// ask to act in a well-known service get the off card; any other words
    /// are a question. **Never `.act`** (M1: route ChatGPT-off to `.act`).
    @Test func chatGPTOffIsTheOffCardByTheNarrowGrammarOnly() {
        let routable = ActRoute.routable([Self.linear, Self.notion], selected: .chatgpt, listingIsFresh: true,
                                         hasActSession: true, experimental: false)
        #expect(routable.actingOff)
        #expect(routable.connections.isEmpty)
        #expect(!routable.offersConnect)
        for words in Self.asking {
            #expect(ActRoute.decide(typed: words, connections: routable) == .actingOff(.chatgpt), "\(words)")
        }
        for words in Self.ordinary {
            #expect(ActRoute.decide(typed: words, connections: routable) == .none, "\(words)")
        }
        // Even handed the listing it once had, an off route never acts.
        var handed = routable
        handed.connections = [Self.linear]
        for words in Self.asking + Self.ordinary {
            if case .act = ActRoute.decide(typed: words, connections: handed) {
                Issue.record("acted while off: \(words)")
            }
        }
    }

    /// On: ChatGPT's own connections, by Codex's names, and no Connect card.
    @Test func chatGPTOnRoutesItsOwnConnections() {
        let routable = ActRoute.routable([Self.linear], selected: .chatgpt, listingIsFresh: true,
                                         hasActSession: true, experimental: true)
        #expect(!routable.actingOff && routable.engine == .chatgpt && !routable.offersConnect)
        #expect(ActRoute.decide(typed: "create a linear issue out of this", connections: routable)
            == .act(connections: ["Linear"]))
        // A service it has not listed is a question: no Connect card in 1.0.
        #expect(ActRoute.decide(typed: "post this to slack", connections: routable) == .none)
        #expect(ActRoute.decide(typed: "summarise this", connections: routable) == .none)
    }

    /// The footer names the engine the words would act with.
    @Test func theFooterNamesTheEngine() {
        #expect(Copy.Act.Conversation.askWith(["Linear"], engine: .chatgpt) == "Ask ChatGPT with Linear")
        #expect(Copy.Act.Conversation.askWith(["claude.ai Linear"]) == "Ask Claude with Linear")
        let context = KeyContext(state: .prompt, mode: .read, focus: .field, fieldHasText: true,
                                 actRoute: .act(connections: ["Linear"]))
            .withAct(routeEngine: .chatgpt, cardWithheld: false)
        #expect(Copy.footer(context)?.contains("Ask ChatGPT with Linear") == true)
        let off = KeyContext(state: .prompt, mode: .read, focus: .field, fieldHasText: true,
                             actRoute: .actingOff(.chatgpt))
        #expect(Copy.footer(off)?.contains("Acting with ChatGPT is off") == true)
    }
}
