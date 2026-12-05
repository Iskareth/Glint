//  ActConnectRouteTests.swift — the Connect card's route (the owner's decision
//  of 2026-11-17, PLAN §3.9; DESIGN decisions 286–289): Glint's directory of
//  well-known services, the narrow grammar the card needs, aliases of listed
//  connections, "sign in again", and the corpora — the slim review's probe
//  (`review-C2`) among them. A false card takes the user's writing away; a
//  missed one costs nothing new. So every writing request below must route
//  exactly as it did before this branch.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private func listed(_ name: String, status: String? = "connected") -> ActConnection {
    ActConnection(name: "claude.ai \(name)", status: status, tools: [])
}

/// With Claude selected and a fresh listing: the card is offered.
private func claude(_ connections: [ActConnection]) -> ActRoute.Routable {
    ActRoute.routable(connections, selected: .claude, listingIsFresh: true)
}

private func route(_ typed: String, _ connections: [ActConnection] = []) -> ActRoute.Outcome {
    ActRoute.decide(typed: typed, connections: claude(connections))
}

/// The service and product the card would name, or nil when the words are not
/// the card's.
private func card(_ typed: String, _ connections: [ActConnection] = []) -> (service: String, product: String?)? {
    guard case let .notConnected(subject) = route(typed, connections), subject.kind == .notConnected else { return nil }
    return (subject.service, subject.product)
}

/// Decision 266's route, as it stood on 66faeb9: rule A and rule B over the
/// listing, nothing else.
private func oldRoute(_ typed: String, _ connections: [ActConnection]) -> ActRoute.Outcome {
    let tokens = ActRoute.tokens(of: typed)
    guard !tokens.isEmpty, ActRoute.saysWhatToDo(tokens, typed: typed) else { return .none }
    let names = ActRoute.named(in: ActRoute.placeWords(tokens), among: connections)
    return names.isEmpty ? .none : .act(connections: names)
}

/// Asks that must get the card with nothing listed, and the service — and
/// product — it names.
private let realAsks: [(String, String, String?)] = [
    // The review's.
    ("create a linear issue from this", "Linear", nil),
    ("file a bug in jira", "Atlassian", "Jira"),
    ("file a Jira bug", "Atlassian", "Jira"),
    ("create jira ticket", "Atlassian", "Jira"),
    ("add this to my linear backlog", "Linear", nil),
    ("post this to Slack", "Slack", nil),
    ("set up a meeting in outlook", "Microsoft 365", "Outlook"),
    ("send an Outlook invite", "Microsoft 365", "Outlook"),
    ("create a page in notion", "Notion", nil),
    // And more of the same two shapes.
    ("Create a Linear issue from this", "Linear", nil),
    ("can you create a linear issue from this?", "Linear", nil),
    ("please post this to slack", "Slack", nil),
    ("could you please log this in our jira", "Atlassian", "Jira"),
    ("add to my Linear backlog", "Linear", nil),
    ("send this to slack #general", "Slack", nil),
    ("share this in the Slack channel", "Slack", nil),
    ("create a ticket for this in linear", "Linear", nil),
    ("create linear issue", "Linear", nil),
    ("raise a bug in linear", "Linear", nil),
    ("move this to linear", "Linear", nil),
    ("post this to linear and slack", "Linear", nil),
    ("create an outlook event", "Microsoft 365", "Outlook"),
    ("post this on MS Teams", "Microsoft 365", "Teams"),
    ("send a Teams message about this", "Microsoft 365", "Teams"),
    ("schedule a meeting on google calendar", "Google Calendar", nil),
    ("book a meeting in google calendar", "Google Calendar", nil),
    ("save to google drive", "Google Drive", nil),
    ("send to Gmail drafts", "Gmail", nil),
    ("create a hubspot deal", "HubSpot", nil),
    ("create a Notion database for this", "Notion", nil),
    ("create a page in Confluence", "Atlassian", "Confluence"),
    ("create an asana task from this", "Asana", nil),
    ("add this to my Clay table", "Clay", nil),
    ("put this on the Miro board", "Miro", nil),
    ("save this to my box folder", "Box", nil),
    ("upload this to dropbox", "Dropbox", nil),
    ("open an incident in pagerduty", "PagerDuty", nil),
    ("create a stripe invoice for this", "Stripe", nil),
    ("put this on the trello board", "Trello", nil),
    ("create a clickup task for this", "ClickUp", nil),
]

/// Writing requests that mention a service — the review's table, round 1 and
/// round 2, and the earlier corpus — that must route as they did on 66faeb9:
/// `none` with nothing listed and with Atlassian and Microsoft 365 listed, and
/// unchanged under every listing the review diffed.
private let writingRequests: [String] = [
    // The review's round 1.
    "make this sound less corporate for Slack",
    "reply as if I'm on the linear team",
    "reply as if I'm on the Linear team",
    "make notes for the Teams meeting",
    "add a line about our Slack channel",
    "mention the Linear issue in the reply",
    "make it clear we track bugs in Jira",
    "change this to say the files are in Dropbox",
    "tell them to check Slack",
    "reply saying I'll send it on Slack",
    "draft a reply saying we moved to Notion",
    "reply saying I'll create the Jira ticket",
    "reply accepting the Teams invite",
    "reply to say the Figma designs are ready",
    "reply that the Notion doc is updated",
    "convert this for Slack",
    "make this shorter for Slack",
    "update this for Slack",
    "add Slack to the list of tools",
    "add \"Slack\" to the list of tools",
    "add Notion to the comparison table",
    "add Figma and Sketch to this list",
    "add Stripe to the list of vendors",
    "add Jira to the tools section",
    "add the Q3 Outlook to the report",
    "add Apollo to the timeline",
    "add Apollo and Gemini to the list",
    "draft a reply to Clay",
    "reply to Clay and say thanks",
    "send this to Clay for review",
    "reply to Miro and say thanks",
    "reply to Li Gong and confirm",
    "draft a reply to Lucid",
    "send this to Outreach for review",
    "draft a reply to Box",
    "put this in the box folder",
    "add this to granola",
    "make a linear list of steps",
    "add a sentence on notion",
    "turn this into a sentry report",
    "add a section on Loom",
    "make a list with Teams, Slack and Zoom",
    "share this with the Teams",
    "send this to the Teams",
    "list the teams on linear",
    "draft an invite for Gong",
    "add “Linear” to the glossary",
    "make this sound more Ölmez for Slack",
    "make a summary för Slack",
    // Round 2.
    "make a linear story",
    "turn this into a linear story",
    "turn this into a linear list",
    "make a linear template for onboarding",
    "make the box design simpler",
    "change the stripe design to blue",
    "update the outlook report",
    "make the outlook table clearer",
    "add a slack space between paragraphs",
    "make a granola list",
    "update the Teams list",
    "make this an update for Teams",
    "Create a summary for Linear",
    "add the Outlook numbers to this",
    "write a note to the Linear team",
    "draft a note to the Notion team",
    "reply to the Stripe team",
    "draft a reply to the Linear folks",
    "send a thank-you to the Figma team",
    "reply to Intercom support",
    "reply to the Slack support email",
    // The earlier corpus.
    "explain linear regression",
    "make a linear regression of this",
    "turn this into linear algebra notation",
    "explain the notion of entropy",
    "add the notion of time",
    "slack off",
    "add some slack to the schedule",
    "how does stripe work?",
    "write this as a slack message",
    "rewrite this as a Slack message and make it shorter",
    "Linear is noisy. Create a summary",
    "put this in a box",
    "update the outlook for next quarter",
    "record a loom of this",
    "make this read like a jira ticket",
    "is there an asana task for this?",
    "send this to Clay",
    "post a note on linear growth",
    "save the outlook for tomorrow",
    "add a note on the outlook",
    "put this in context for the sentry",
]

/// The review's whole probe (`review-C2/ReviewC2ProbeTests.swift`): writing,
/// people's names, ordinary words, punctuation, other languages and real
/// asks.
private let probes: [String] = writingRequests + realAsks.map(\.0) + [
    "make this sound less corporate for slack", "turn this into a notion-style outline",
    "turn this into a Notion-style outline", "turn this into a notion style outline", "summarise for the Teams call",
    "make a summary for the Teams call", "explain how Stripe charges work", "check how Stripe charges work",
    "add granola to the shopping list", "add the slack to the schedule", "make the list linear",
    "add a linear scale to the chart", "check the stripe on the flag", "add a stripe to the table",
    "add a stripe in the table", "put stripes on the logo", "make the outlook more positive for investors",
    "change the outlook to neutral", "update the outlook in the report", "make a note on linear algebra",
    "add sentry duty to the rota", "draft a note to the sentry", "make the teams list", "share this with my teams",
    "Gong is great. Make a summary", "Slack: make this friendlier", "Notion. Make this shorter",
    "Linear, make a summary", "Hi! Slack me later. Make it shorter", "Hey team\nSlack is down, make a note",
    "make this read like a 'Linear' issue", "skicka det här till Slack", "crea un ticket en Jira",
    "make a Jira-ticket", "make a jira-ticket of this", "put this on my calendar", "post this to the #general channel",
    "post this in #general", "slack this to the team", "make this a Linear ticket", "make this a linear ticket",
    "log this in jira's backlog", "post this to Slack's #general", "add this to Notion's roadmap",
    "send this as a Slack DM to Ann", "send this as a dm on slack", "send it as a message on Slack",
    "email this to bob via gmail", "send this to bob in gmail", "save to drive", "save to my drive",
    "save this to Drive", "add this to my calendar", "add this to my google cal", "make a calendar invite in Outlook",
    "open a PR on github", "open a zendesk ticket", "make a confluence page from this", "draft a teams message",
    "draft a Teams message",
]

/// The review's eight listings.
private let listings: [(String, [ActConnection])] = [
    ("Slack", [listed("Slack")]),
    ("Linear+Slack+Notion", [listed("Linear"), listed("Slack"), listed("Notion")]),
    ("Atlassian+M365", [listed("Atlassian"), listed("Microsoft 365")]),
    ("Box+Dropbox+GDrive", [listed("Box"), listed("Dropbox"), listed("Google Drive")]),
    ("GCal+Gmail(needs-auth)", [listed("Google Calendar"), listed("Gmail", status: "needs-auth")]),
    ("Slack+Gmail(needs-auth)", [listed("Slack"), listed("Gmail", status: "needs-auth")]),
    ("Stripe+Sentry", [listed("Stripe"), listed("Sentry")]),
    ("Clay", [listed("Clay")]),
]

@Suite("The Connect card's route")
struct ActConnectRouteTests {
    // MARK: The directory

    /// Curated, and of the size the owner asked for.
    @Test func theDirectoryIsCuratedAndSized() {
        let services = ConnectorDirectory.services
        #expect((40 ... 80).contains(services.count), "\(services.count) services")
        #expect(Set(services.map(\.name)).count == services.count, "a service is listed twice")
        for service in services {
            #expect(!service.name.isEmpty)
            #expect(!service.listedAs.isEmpty, "\(service.name)")
            #expect(!service.products.isEmpty, "\(service.name)")
            #expect(!service.things.isEmpty, "\(service.name) keeps nothing of its own")
            // Names only: never an address, an id or a uuid.
            for text in [service.name] + service.products.map(\.name) {
                for mark in ["http", "/", "@", "mcp", "uuid", "__"] {
                    #expect(!text.lowercased().contains(mark), "\(service.name): \(text)")
                }
                #expect(text.range(of: #"[0-9a-f]{8}-[0-9a-f]{4}"#, options: .regularExpression) == nil, "\(text)")
            }
            for product in service.products {
                #expect(product.words == ActRoute.words(of: product.words.joined(separator: " ")),
                        "\(service.name): \(product.words) are not the route's own words")
                #expect(!product.words.isEmpty)
                #expect(!service.things(of: product).isEmpty, "\(product.name) keeps nothing")
            }
        }
    }

    /// One phrase names one service, and a listing of one service is never
    /// taken for another.
    @Test func everyNameIsOneServicesAndEveryListingItsOwn() {
        var owners: [[String]: String] = [:]
        for service in ConnectorDirectory.services {
            for product in service.products {
                if let other = owners[product.words], other != service.name {
                    Issue.record("\(product.words) names both \(other) and \(service.name)")
                }
                owners[product.words] = service.name
            }
        }
        for service in ConnectorDirectory.services {
            let listing = "claude.ai \(service.name)"
            #expect(service.isListed(as: listing), "\(service.name) does not know its own listing")
            #expect(ConnectorDirectory.service(listed: listing)?.name == service.name, "\(service.name)")
            for other in ConnectorDirectory.services where other.name != service.name {
                #expect(!other.isListed(as: listing), "\(other.name) takes \(service.name)'s listing")
            }
        }
    }

    /// Things are each service's own: a generic noun is a thing only where it
    /// really is that service's term — Canva's designs, Clay's and Airtable's
    /// tables, Confluence's spaces — never one list for all.
    @Test func genericNounsAreNoOnesThing() {
        for service in ConnectorDirectory.services {
            let allowed = ConnectorDirectory.ownTermExceptions[service.name] ?? []
            var things = service.things
            for product in service.products { things.formUnion(service.things(of: product)) }
            let generic = things.intersection(ConnectorDirectory.genericNouns)
            #expect(generic.isSubset(of: allowed), "\(service.name) keeps the generic \(generic.subtracting(allowed))")
        }
        // Confluence's `space`, never Jira's.
        let atlassian = ConnectorDirectory.services.first { $0.name == "Atlassian" }
        let jira = atlassian?.products.first { $0.name == "Jira" }
        #expect(jira.map { atlassian?.things(of: $0).contains("space") } == false)
    }

    // MARK: The narrow grammar

    @Test func everyRealAskGetsTheCard() {
        for (typed, service, product) in realAsks {
            let named = card(typed)
            #expect(named?.service == service && named?.product == product,
                    "\(typed): \(String(describing: named))")
        }
        #expect(realAsks.count >= 40)
    }

    /// Writing that mentions a service routes as it did before this branch:
    /// `none`, with nothing listed and with the two umbrella connectors listed
    /// whose other names are aliases.
    @Test func writingRequestsStayRead() {
        let umbrellas = [listed("Atlassian"), listed("Microsoft 365")]
        for typed in writingRequests {
            #expect(route(typed) == .none, "\(typed): \(route(typed))")
            #expect(route(typed, umbrellas) == .none, "\(typed), umbrellas listed: \(route(typed, umbrellas))")
        }
        #expect(writingRequests.count >= 90)
    }

    /// The review's diff, kept: under each of its eight listings, every
    /// writing request routes exactly as 66faeb9 did, and anything that
    /// changed at all opens with a service verb.
    @Test func theProbeDiffsOnlyWhereTheWordsAsk() {
        for (label, connections) in listings {
            for typed in writingRequests {
                #expect(route(typed, connections) == oldRoute(typed, connections),
                        "[\(label)] \(typed): new \(route(typed, connections)), old \(oldRoute(typed, connections))")
            }
            for typed in probes where route(typed, connections) != oldRoute(typed, connections) {
                #expect(ActRoute.opening(ActRoute.tokens(of: typed)) != nil,
                        "[\(label)] \(typed) changed without opening with a service verb")
            }
        }
    }

    /// Off — another engine, or no fresh listing — the route is 66faeb9's,
    /// byte for byte, for every probe under every listing: no card, no alias.
    @Test func offTheRouteIsTheOldOne() {
        for (label, connections) in listings + [("nothing", [])] {
            for typed in probes {
                let stale = ActRoute.decide(typed: typed, connections: ActRoute.routable(connections, selected: .claude,
                                                                                         listingIsFresh: false))
                #expect(stale == oldRoute(typed, connections), "[\(label)] \(typed): \(stale)")
            }
        }
    }

    /// The opening verb: a writing verb never opens an ask, and a service verb
    /// inside a reply never counts.
    @Test func onlyAServiceVerbOpensAnAsk() {
        for verb in ["reply", "draft", "write", "rewrite", "make", "change", "convert", "tell", "mention",
                     "summarise", "summarize", "explain", "translate", "update", "note"]
        {
            #expect(!ActRoute.serviceVerbs.contains(verb), "\(verb)")
            #expect(route("\(verb) a linear issue from this") == .none, "\(verb)")
            #expect(route("\(verb) this to slack") == .none, "\(verb)")
        }
        #expect(route("reply saying I'll create the Jira ticket") == .none)
        #expect(route("draft a reply and post it to slack") == .none, "the verb that opens is draft")
        #expect(card("please create a linear issue")?.service == "Linear")
        #expect(card("can you please create a linear issue")?.service == "Linear")
        #expect(route("hi, create a linear issue") == .none, "the ask opens with the verb, or a politeness lead")
    }

    /// A person's name is never a bare destination; with its own thing it is
    /// one.
    @Test func aPersonsNameNeedsItsOwnThing() {
        for name in ["Clay", "Gong", "Miro", "Lucid", "Apollo", "Outreach", "Box", "Teams", "Granola", "Railway",
                     "Snowflake", "Amplitude", "Fireflies"]
        {
            #expect(route("send this to \(name)") == .none, "\(name)")
            #expect(route("send this to \(name) for review") == .none, "\(name)")
            #expect(route("add this to my \(name)") == .none, "\(name)")
        }
        #expect(card("add this to my Clay table")?.service == "Clay")
        #expect(card("put this on the Miro board")?.service == "Miro")
        #expect(card("create a Clay table from this")?.service == "Clay", "S1")
    }

    /// `on` after a verb that posts only; an ordinary word written small never
    /// after `the`; the place ends where a place ends.
    @Test func theDestinationIsAPlace() {
        #expect(route("add a sentence on notion") == .none)
        #expect(card("post this on notion")?.service == "Notion")
        #expect(route("put this in the box folder") == .none)
        #expect(card("put this in the Box folder")?.service == "Box")
        #expect(route("add this to linear algebra notes") == .none)
        #expect(card("add this to linear, then tell me")?.service == "Linear")
        #expect(card("add this to linear for the platform team")?.service == "Linear")
        #expect(route("add this to linear because it matters") == .none)
    }

    /// Rule B's closing `?` is never enough: the card needs its verb.
    @Test func aQuestionMarkAloneIsNotEnough() {
        #expect(route("is there an asana task for this?") == .none)
        #expect(route("what linear issues mention this?") == .none)
        // A listed connection's question still routes, as it always has.
        #expect(route("what linear issues mention this?", [listed("Linear")]) == .act(connections: ["claude.ai Linear"]))
    }

    // MARK: Listed connections

    /// Words naming a listed connection by its own name route exactly as they
    /// did, the card offered or not.
    @Test func aListedConnectionRoutesAsBefore() {
        let both = [listed("Linear"), listed("Slack")]
        for typed in ["create a linear issue out of this", "post this to slack", "what linear issues mention this?",
                      "add this to linear and slack", "send this to #design on Slack", "make this shorter for Slack"]
        {
            #expect(route(typed, both) == oldRoute(typed, both), "\(typed)")
        }
        // An unlisted service beside a listed one: the act, as before.
        #expect(route("post this to linear and asana", [listed("Linear")]) == .act(connections: ["claude.ai Linear"]))
    }

    /// An alias of a listed connection names it only by the narrow grammar.
    @Test func anAliasNamesItsListedConnectionOnlyWhenAsked() {
        let atlassian = listed("Atlassian")
        let microsoft = listed("Microsoft 365")
        let both = [atlassian, microsoft]
        for typed in ["create a jira ticket from this", "file a bug in jira", "log this in our jira",
                      "create a page in Confluence"]
        {
            #expect(route(typed, both) == .act(connections: [atlassian.name]), "\(typed)")
        }
        for typed in ["send an Outlook invite", "set up a meeting in outlook", "post this on MS Teams"] {
            #expect(route(typed, both) == .act(connections: [microsoft.name]), "\(typed)")
        }
        for typed in ["make it clear we track bugs in Jira", "add Jira to the tools section",
                      "make notes for the Teams meeting", "send this to the Teams", "add the Q3 Outlook to the report",
                      "make this read like a jira ticket", "reply saying I'll create the Jira ticket"]
        {
            #expect(route(typed, both) == .none, "\(typed)")
        }
        // Off, aliases name nothing: decision 266's route alone.
        #expect(ActRoute.decide(typed: "create a jira ticket from this", connections: both) == .none)
    }

    /// A listed connection that needs signing in again gets the card's "sign
    /// in again" — when the words ask it by the narrow grammar — named as
    /// Glint's list names it; otherwise the act it always was. Connected and
    /// pending act.
    @Test func aListedConnectionThatNeedsSigningInGetsTheCard() {
        for status in ["needs-auth", "failed", "disabled"] {
            let gmail = listed("Gmail", status: status)
            for typed in ["create a gmail draft from this", "send this to bob in gmail"] {
                guard case let .notConnected(subject) = route(typed, [gmail]) else {
                    Issue.record("\(status), \(typed): no card")
                    continue
                }
                #expect(subject.kind == .signInAgain && subject.service == "Gmail", "\(status)")
            }
            // Writing that names it is decision 266's act, refused as before —
            // never a card over it.
            #expect(route("draft a reply to this in gmail", [gmail]) == .act(connections: ["claude.ai Gmail"]),
                    "\(status)")
        }
        for status in ["connected", "pending"] {
            #expect(route("create a gmail draft from this", [listed("Gmail", status: status)])
                == .act(connections: ["claude.ai Gmail"]), "\(status)")
        }
        guard case let .notConnected(subject) = route("add this to acme", [listed("Acme", status: "needs-auth")])
        else {
            Issue.record("no card for an unknown listed connection")
            return
        }
        #expect(subject.service == "Acme" && subject.kind == .signInAgain)
        // Off, as before: the act, which refuses.
        #expect(ActRoute.decide(typed: "create a gmail draft from this",
                                connections: [listed("Gmail", status: "needs-auth")])
            == .act(connections: ["claude.ai Gmail"]))
    }

    /// The card's name is Glint's, never the words verbatim.
    @Test func theCardNamesTheServiceAsGlintsListDoes() {
        #expect(card("CREATE A LINEAR ISSUE FROM THIS")?.service == "Linear")
        #expect(card("create a JIRA ticket from this")?.product == "Jira")
        #expect(card("add this to Google Calendar")?.service == "Google Calendar")
        #expect(card("add this to gcal")?.service == "Google Calendar")
        #expect(card("add this to gcal")?.product == nil, "an abbreviation is the service's own name")
    }

    /// Only with Claude selected and a fresh listing (`ActRoute.routable`).
    @Test func onlyWithClaudeSelectedAndAFreshListing() {
        for (typed, _, _) in realAsks {
            #expect(ActRoute.decide(typed: typed, connections: ActRoute.routable([], selected: .chatgpt,
                                                                                 listingIsFresh: true)) == .none,
                    "\(typed)")
            #expect(ActRoute.decide(typed: typed, connections: ActRoute.routable([], selected: .claude,
                                                                                 listingIsFresh: false)) == .none,
                    "\(typed)")
        }
    }

    /// A listing is fresh only once a discovery listed, and not after an
    /// engine change or a refused one.
    @Test func aListingIsFreshOnlyAfterADiscoveryListed() {
        var freshness = ActListingFreshness()
        #expect(!freshness.isFresh, "not before the first listing")
        freshness.selected(.claude)
        #expect(!freshness.isFresh)
        freshness.listed(engine: .claude)
        #expect(freshness.isFresh)
        freshness.selected(.claude)
        #expect(freshness.isFresh, "the same engine published again")
        freshness.refused()
        #expect(!freshness.isFresh, "a refused discovery")
        freshness.listed(engine: .claude)
        freshness.selected(.chatgpt)
        #expect(!freshness.isFresh, "an engine change")
        freshness.selected(.claude)
        #expect(!freshness.isFresh, "back again, until the next listing")
        freshness.listed(engine: .claude)
        #expect(freshness.isFresh)
    }
}
