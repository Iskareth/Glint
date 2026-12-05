//  ActRouteTests.swift — whether the field's words ask for an act (the
//  owner's block of 2026-11-12; the build spec §8; DESIGN decision 266). The
//  value takes a string and a list of names, so no selection can reach it, by
//  type.
//
//  The corpus is the spec's, both ways, and more: a connection named as a place
//  and something to do there routes; a word of a name that is only a word —
//  "less linear", "the notion of", "for slack" with nothing to do — does not.

import AppKit
import Foundation
import GlintCore
import Testing
@testable import GlintUI

private func connection(_ name: String, status: String? = "connected") -> ActConnection {
    ActConnection(name: "claude.ai \(name)", status: status, tools: [])
}

private let linear = connection("Linear")
private let slack = connection("Slack")
private let notion = connection("Notion")
private let calendar = connection("Google Calendar")
private let drive = connection("Google Drive")
private let docs = connection("Google Docs")
private let everything = [linear, slack, notion, calendar, drive, docs]

/// Sentences that ask for an act, and the connections they name.
private let acts: [(String, [ActConnection])] = [
    ("create a linear issue out of this", [linear]),
    ("summarise this and send it to my colleague on Slack", [slack]),
    ("turn this into a Linear issue", [linear]),
    ("what linear issues mention this?", [linear]),
    ("file this in linear", [linear]),
    ("add this to google calendar", [calendar]),
    ("post this to slack", [slack]),
    ("send this to #design on Slack", [slack]),
    ("make a notion page from this", [notion]),
    ("save this to my Notion", [notion]),
    ("add it to what's suitable in linear", [linear]),
    ("log this as a bug in Linear", [linear]),
    ("create a ticket in linear for this", [linear]),
    ("put this in the Notion roadmap", [notion]),
    ("share this in the slack channel", [slack]),
    ("schedule this on google calendar for friday", [calendar]),
    ("find the linear issue this is about", [linear]),
    ("search Notion for the onboarding doc", [notion]),
    ("Is there a Linear issue for this?", [linear]),
    ("reply to this thread on Slack", [slack]),
    ("add this to linear and slack", [linear, slack]),
    ("create an event in my calendar for this", [calendar]),
    ("draft a slack message to the team", [slack]),
    ("open a new linear ticket", [linear]),
    ("attach this to the notion page about pricing", [notion]),
    ("check Google Drive for the contract", [drive]),
    ("turn these notes into tasks in linear", [linear]),
    ("remind me on slack tomorrow", [slack]),
    ("assign this to someone in Linear", [linear]),
    ("send a summary of this via slack", [slack]),
    ("update the linear issue with this", [linear]),
    ("track this in Linear please", [linear]),
    ("add these dates to my Google Calendar", [calendar]),
    ("post a recap in #general on slack", [slack]),
    ("which notion page covers this?", [notion]),
    ("move this into the Q4 project on linear", [linear]),
    ("raise a linear bug for this crash", [linear]),
    ("note this down in notion", [notion]),
    ("link this to the linear issue", [linear]),
    ("start a thread on slack about this", [slack]),
    ("add this to google docs", [docs]),
    ("post this to Linear and Slack", [linear, slack]),
]

/// Sentences that are Read's: a question for Claude, or a rewrite.
private let reads: [String] = [
    "rewrite this for slack",
    "rewrite this as a slack message",
    "rewrite this for Slack",
    "rewrite this as a Slack message",
    "write this as a slack message",
    "make this less linear",
    "make this sound less linear and more lively",
    "explain the notion of entropy",
    "what is the notion of fairness here?",
    // The spec counted this a false positive it would accept; under its own
    // rule `notion` before `of` names nothing, and it stays a question.
    "add the notion of time",
    "summarize this",
    "make this shorter",
    "translate this into French",
    "is this argument linear?",
    "make the tone less slack",
    "rephrase the notion that we can ship",
    "cut the slack in this paragraph",
    "fix the grammar",
    "what does this mean",
    "explain this to me like I'm five",
    "turn this into bullet points",
    "make a list of the action items",
    "send me a shorter version",
    "Create a summary",
    "add more detail",
    "explain the notion of time",
    "make it more google-able",
    "proofread this",
    "shorten this to one line",
    "list the key points",
    "check the spelling",
    "find the main argument",
    "what is this about?",
    "turn this into a haiku",
    "change the tone to friendly",
    "summarise this for the #linear channel",
    "send it",
    "translate this to google's style",
    "add this to google",
    "add this to the docs",
    "",
    "   ",
    "linear",
    "Slack",
]

@Suite("Whether the words ask for an act")
struct ActRouteTests {
    /// At least forty sentences each way, as the spec asks.
    @Test func theCorpusIsTheSpecsSize() {
        #expect(acts.count >= 40)
        #expect(reads.count >= 40)
    }

    @Test func everyActRoutesToTheConnectionsItNames() {
        for (typed, named) in acts {
            #expect(ActRoute.decide(typed: typed, connections: everything) == .act(connections: named.map(\.name)),
                    "\(typed)")
        }
    }

    @Test func everyReadStaysRead() {
        for typed in reads {
            #expect(ActRoute.decide(typed: typed, connections: everything) == .none, "\(typed)")
        }
    }

    /// With the Connect card offered (Claude selected, 2026-11-17) both
    /// corpora route exactly as they did: every connection they name is
    /// listed and connected, so the card takes nothing over.
    @Test func theConnectCardChangesNeitherCorpus() {
        let offered = ActRoute.routable(everything, selected: .claude, listingIsFresh: true)
        for (typed, named) in acts {
            #expect(ActRoute.decide(typed: typed, connections: offered) == .act(connections: named.map(\.name)),
                    "\(typed)")
        }
        for typed in reads {
            #expect(ActRoute.decide(typed: typed, connections: offered) == .none, "\(typed)")
        }
    }

    /// Rule B alone is not enough, nor rule A alone: both, or Read.
    @Test func bothRulesAreNeeded() {
        #expect(ActRoute.decide(typed: "file this", connections: everything) == .none, "B without A")
        #expect(ActRoute.decide(typed: "this is in linear", connections: everything) == .none, "A without B")
        #expect(ActRoute.decide(typed: "is this in linear?", connections: everything)
            == .act(connections: [linear.name]), "A, and a question")
    }

    /// No connection, nothing routes; a connection not listed is not named.
    @Test func onlyListedConnectionsAreNamed() {
        #expect(ActRoute.decide(typed: "post this to slack", connections: []) == .none)
        #expect(ActRoute.decide(typed: "post this to slack", connections: [linear]) == .none)
        #expect(ActRoute.decide(typed: "post this to slack and linear", connections: [linear, slack])
            == .act(connections: [linear.name, slack.name]))
    }

    /// A capital at a sentence's start says nothing; mid-sentence it does.
    @Test func aCapitalCountsOnlyMidSentence() {
        #expect(ActRoute.decide(typed: "Linear is noisy. Create a summary", connections: everything) == .none)
        #expect(ActRoute.decide(typed: "Create a summary for Linear", connections: everything)
            == .act(connections: [linear.name]))
        let tokens = ActRoute.tokens(of: "Hi. Slack it to Linear!")
        #expect(tokens.map(\.startsSentence) == [true, true, false, false, false])
        #expect(tokens.map(\.isCapitalised) == [true, true, false, false, true])
    }

    /// Hyphens and marks are part of a word: `re-run` is not `run`, and a
    /// channel named `#linear` is not the connection.
    @Test func wordsAreWhole() {
        #expect(ActRoute.words(of: "Send it to #glint-test, @bob's (now)!") == ["send", "it", "to", "#glint-test",
                                                                                "@bob's", "now"])
        #expect(ActRoute.words(of: "re-run this") == ["re-run", "this"])
    }

    /// Of two names that share words, the one named more fully wins; one named
    /// apart is named too; and `google` alone names none.
    @Test func theMostFullyNamedConnectionWins() {
        func named(_ text: String) -> [String] {
            ActRoute.named(in: ActRoute.placeWords(ActRoute.tokens(of: text)), among: everything)
        }
        #expect(named("add this to google calendar") == [calendar.name])
        #expect(named("add this to google") == [])
        #expect(named("add this to google docs") == [docs.name])
        #expect(named("post this to linear and slack") == [linear.name, slack.name])
        #expect(named("add this to google calendar and slack") == [slack.name, calendar.name])
        #expect(named("make this shorter").isEmpty)
        #expect(named("create a linears issue").isEmpty, "linears is not linear")
    }
}

@Suite("The footer says what the words would do")
@MainActor
struct ActRouteFooterTests {
    private func session(mode: Mode = .read, typed: String,
                         connections: ActRoute.Routable = ActRoute.routable(everything, selected: .claude, listingIsFresh: true)) -> SessionModel
    {
        let session = SessionModel()
        session.beginPrompt(mode: mode, summary: PopoverFixtures.summary(), chips: [], skillNames: [], insertAvailable: false)
        session.actConnections = connections
        session.promptText = typed
        return session
    }

    /// Before ⏎ the footer says the words go to Claude with the connections
    /// they name; a rewrite's footer is Read's.
    @Test func theFooterSaysWhereTheWordsGo() {
        #expect(session(typed: "create a linear issue out of this").footerText == "⏎ Ask Claude with Linear · esc")
        #expect(session(typed: "post this to linear and slack").footerText
            == "⏎ Ask Claude with Linear and Slack · esc")
        let plain = session(typed: "").footerText
        for typed in reads {
            #expect(session(typed: typed).keyContext.actRoute == .none, "\(typed)")
        }
        #expect(session(typed: "rewrite this for slack").footerText != session(typed: "post this to slack").footerText)
        #expect(plain?.hasPrefix("⏎ Send") == true)
    }

    /// Only in Read and Edit, and never with a screenshot waiting.
    @Test func onlyReadAndEditRoute() {
        for mode in [Mode.read, .edit] {
            #expect(session(mode: mode, typed: "post this to slack").keyContext.actRoute == .act(connections: [slack.name]))
        }
        for mode in [Mode.ask, .compose] {
            #expect(session(mode: mode, typed: "post this to slack").keyContext.actRoute == .none)
        }
    }

    /// With another engine selected nothing routes, so the footer and ⏎ say the
    /// same, and it is what What's sent says: the words go to that engine. App
    /// gives both this list (`aChatGPTUsersWordsNeverRoute`).
    @Test func withAnotherEngineSelectedNothingIsRoutable() {
        #expect(ActRoute.routable(everything, selected: .claude, listingIsFresh: true)
            == ActRoute.Routable(connections: everything, offersConnect: true))
        #expect(ActRoute.routable(everything, selected: .chatgpt, listingIsFresh: true) == .nothing)
        let chatgpt = session(typed: "post this to slack", connections: ActRoute.routable(everything, selected: .chatgpt, listingIsFresh: true))
        #expect(chatgpt.keyContext.actRoute == .none)
        // Nor the Connect card: it says "your Claude account", and the words
        // are ChatGPT's question.
        let unlisted = session(typed: "create an asana task from this",
                               connections: ActRoute.routable([], selected: .chatgpt, listingIsFresh: true))
        #expect(unlisted.keyContext.actRoute == .none)
        #expect(session(typed: "create an asana task from this", connections: ActRoute.routable([], selected: .claude, listingIsFresh: true))
            .keyContext.actRoute != .none)
    }
}
