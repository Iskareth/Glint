//  ActRoute.swift — whether the prompt field's words ask for an act (the
//  owner's block of 2026-11-12; the build spec §8; DESIGN decision 266).
//
//  **It takes a `String` and a list of names, so no selection and no chip's
//  template can be passed to it.** App calls it in one place, `Coordinator
//  .send(_:)`, and the footer asks it the same question of the same words, so
//  the hint and the key cannot disagree.
//
//  An act is a conversation with the connections the words name. Two things
//  make one, both from the words alone:
//
//    A. A CONNECTION NAMED AS A PLACE. A whole word of a connection's name
//       (`claude.ai` dropped) counts where it reads as a place, not a word:
//       typed with a capital mid-sentence ("…on Slack"), or after one of a few
//       small words ("in linear", "a linear issue", "to my notion"), or before
//       a thing a tool keeps ("linear issues", "slack message") — Glint's
//       widening, so the spec's own "what linear issues mention this?" routes
//       — or after `and`/`or` behind one that did ("to linear and slack").
//       Never before `of` ("the notion of entropy"). `claude`, `google`,
//       `microsoft` and `docs` never name a connection alone, and where two
//       names share words the one named more fully wins.
//    B. SOMETHING TO DO THERE: a verb from the spec's list anywhere, or a
//       question mark at the end. `write` is deliberately not one: "write this
//       as a slack message" is a rewrite.
//
//  It is a route, not a guard: what a conversation may do is the user's rules
//  and the preview, never this. A false positive costs a spawn and a footer
//  that said so before ⏎; a false negative is a question for Claude.
//
//  CONNECT A MISSING SERVICE (the owner's decision of 2026-11-17, PLAN §3.9;
//  DESIGN decisions 286–289). Only with Claude selected **and a listing the
//  last discovery actually made** (`Routable.offersConnect`): otherwise the
//  route is the one above, byte for byte, with no card and no alias.
//
//  A false card takes the user's writing away; a missed one costs nothing new
//  — the answer they had before this. So the card's grammar is narrow, and
//  false negatives are preferred, firmly:
//
//    · THE WORDS OPEN WITH A SERVICE VERB, after `please` or `can you` at
//      most: create, file, open, log, raise, post, add, put, save, share,
//      upload, schedule, set up, book, move, send. Never reply, draft, write,
//      rewrite, make, change, convert, tell, mention, summarise, explain,
//      translate, update or note — those are writing, and a service verb
//      inside a reply ("reply saying I'll create the Jira ticket") never
//      counts.
//    · THEN ONE OF TWO SHAPES. S1: the verb, at most `a`/`the`/`my`/`new`,
//      the service, then **one of that service's own things**
//      (`ConnectorService.things`): "create a Linear issue", "file a Jira
//      bug", "send an Outlook invite". S2: the verb, an object, `to`, `in`,
//      `into` or — after post, share, send, schedule, book or put — `on`,
//      then `my`, `our` or `the` at most, the service, optionally one of its
//      own things or a `#channel`, then the clause's end or `from`, `for`,
//      `and`, `with`: "post this to Slack", "log this in Jira", "add this to
//      my linear backlog".
//    · A person's name (`Clay`, `Gong`, `Miro`, `Teams`…) is never a bare S2
//      destination — "send this to Clay" is to a person — and an ordinary
//      word written small (`box`, `linear`) never counts after `the`.
//
//  A LISTED connection is named by its own name exactly as above. Another
//  name its directory entry gives it (`jira` for a listed Atlassian, `Teams`
//  for Microsoft 365) names it only by the narrow grammar. A named listed
//  connection that needs signing in again (`needs-auth`, `failed`,
//  `disabled`) is the card's "sign in again" when the words ask it by the
//  narrow grammar — it would have been refused anyway — and otherwise the act
//  it always was. Words that name a listed connection that may act route to
//  it, whatever else they name: the card never takes over an act.

import Foundation
import GlintCore

public enum ActRoute {
    public enum Outcome: Sendable, Equatable {
        /// Read mode, as ever.
        case none
        /// The words name these connections — their whole names — as places,
        /// and say something to do there: an act conversation with them.
        case act(connections: [String])
        /// The words ask to act in a well-known service the account has not
        /// connected, or in a listed one that needs signing in again: the
        /// Connect card. Nothing is sent.
        case notConnected(ActConnectSubject)
        /// The words ask to act in a well-known service by the narrow grammar,
        /// and acting with `EngineID` is off (its Experimental switch, acting
        /// with ChatGPT's D13): the Connect card's off route. Nothing is sent,
        /// and no act process starts.
        case actingOff(EngineID)
    }

    /// What the field's words may name: the connections as discovery last
    /// listed them, and whether a directory service the account lacks gets the
    /// Connect card. **Nothing unless Claude is selected** (`routable`).
    public struct Routable: Sendable, Equatable {
        public var connections: [ActConnection]
        /// The Connect card's route is on — Claude selected, and the last
        /// discovery listed: words asking to act in a well-known service the
        /// account has not connected, or a listed one that needs signing in
        /// again, get the card, and a listed connection's other names name it.
        /// Off, the route is decision 266's, byte for byte.
        public var offersConnect: Bool
        /// The engine the connections are listed for: what the footer and the
        /// conversation name.
        public var engine: EngineID
        /// Acting with `engine` is off: nothing routes to an act, and only
        /// words that ask to act in a well-known service by the narrow grammar
        /// get the off card (`Outcome.actingOff`).
        public var actingOff: Bool

        public init(connections: [ActConnection], offersConnect: Bool) {
            self.init(connections: connections, offersConnect: offersConnect, engine: .claude, actingOff: false)
        }

        public init(connections: [ActConnection], offersConnect: Bool, engine: EngineID, actingOff: Bool) {
            self.connections = connections
            self.offersConnect = offersConnect
            self.engine = engine
            self.actingOff = actingOff
        }

        /// Nothing to name, nothing to connect: another engine is selected.
        public static let nothing = Routable(connections: [], offersConnect: false)
    }

    /// What the words may name, with `selected` the engine chosen: **nothing
    /// unless it is Claude.** An act runs on Claude whatever is selected, and
    /// before ⏎ What's sent names the selected engine and the footer names none,
    /// so with another selected the words would go to one provider under a screen
    /// that names the other. With none to name they are that engine's question,
    /// and What's sent is true. OWNER-CHECKS item 508 asks; reversing it must name
    /// Claude before the press, in the footer, VoiceOver and What's sent.
    ///
    /// The Connect card follows the same rule: it says "your Claude account",
    /// and with another engine selected the words are that engine's question.
    /// **And only on a listing the last discovery made** (`listingIsFresh`):
    /// before the first since launch or an engine change, or after a refused
    /// one, the cache may be stale, and "Slack isn't connected" would be a
    /// guess. Then the route is decision 266's alone.
    public static func routable(_ connections: [ActConnection], selected: EngineID,
                                listingIsFresh: Bool) -> Routable
    {
        guard selected == .claude else { return .nothing }
        // The card only where the engine has one (lane N): never ChatGPT's in
        // 1.0, whenever this gate opens to it.
        return Routable(connections: connections,
                        offersConnect: listingIsFresh && ConnectorDirectory.offersConnect(selected))
    }

    /// What the words may name with `selected` chosen, per engine (acting with
    /// ChatGPT, §6 lane U). **Claude is `routable(_:selected:listingIsFresh:)`
    /// exactly.** ChatGPT with no act session registered is `.nothing`, as
    /// before; with one, and its Experimental switch off, it lists nothing and
    /// is the off route (`actingOff`), which only the narrow grammar can
    /// trigger, so an ordinary request stays a question; on, its own
    /// connections, with no Connect card (that is after 1.0).
    public static func routable(_ connections: [ActConnection], selected: EngineID, listingIsFresh: Bool,
                                hasActSession: Bool, experimental: Bool) -> Routable
    {
        switch selected {
        case .claude:
            return routable(connections, selected: selected, listingIsFresh: listingIsFresh)
        case .chatgpt:
            guard hasActSession else { return .nothing }
            guard experimental else {
                return Routable(connections: [], offersConnect: false, engine: selected, actingOff: true)
            }
            return Routable(connections: connections, offersConnect: false, engine: selected, actingOff: false)
        }
    }

    /// The route: a listed connection named and something to do there (rule A
    /// and rule B) — or, offered, an alias of one by the narrow grammar, or
    /// the Connect card — or Read's.
    public static func decide(typed: String, connections routable: Routable) -> Outcome {
        let tokens = tokens(of: typed)
        guard !tokens.isEmpty else { return .none }
        // Acting with this engine is off: only the narrow grammar, asking to act
        // in a well-known service, gets the off card; anything else is a
        // question, as it would be with nothing listed.
        if routable.actingOff {
            let asked = ConnectorDirectory.services.contains { service in
                service.products.contains { asksToActIn($0, of: service, tokens) }
            }
            return asked ? .actingOff(routable.engine) : .none
        }
        let listed = routable.connections
        // Rule A and B, decision 266's, unchanged.
        let own = Set(named(in: placeWords(tokens), among: listed))
        let ownCounts = !own.isEmpty && saysWhatToDo(tokens, typed: typed)
        let aliases = routable.offersConnect ? aliasNamed(tokens, among: listed) : []
        let names = listed.map(\.name).filter { (ownCounts && own.contains($0)) || aliases.contains($0) }
        if !names.isEmpty {
            // A named connection that needs signing in again would be refused:
            // with the card offered, and the words asking it by the narrow
            // grammar, it is the card's instead. Otherwise decision 266's act,
            // refused as before.
            if routable.offersConnect,
               let stale = listed.first(where: { names.contains($0.name) && needsSigningIn($0) && asks($0, tokens) })
            {
                return .notConnected(ActConnectSubject.signInAgain(stale))
            }
            return .act(connections: names)
        }
        // A directory service the account has not listed, asked for by the
        // narrow grammar.
        guard routable.offersConnect else { return .none }
        for service in ConnectorDirectory.services where !listed.contains(where: { service.isListed(as: $0.name) }) {
            if let product = service.products.first(where: { asksToActIn($0, of: service, tokens) }) {
                return .notConnected(ActConnectSubject.notConnected(service, named: product))
            }
        }
        return .none
    }

    /// The listed connections only, nothing offered: what the route is under
    /// another engine's rule — the tests' corpus, never App's.
    static func decide(typed: String, connections: [ActConnection]) -> Outcome {
        decide(typed: typed, connections: Routable(connections: connections, offersConnect: false))
    }

    /// The statuses a listed connection needs signing in again with
    /// (`ActWiring.whyNot` [App] refuses an act for each).
    static let signInStatuses: Set<String> = ["needs-auth", "failed", "disabled"]

    static func needsSigningIn(_ connection: ActConnection) -> Bool {
        connection.status.map(signInStatuses.contains) ?? false
    }

    /// Whether the words ask a listed connection, by any of its names, to keep
    /// something — the narrow grammar. One Glint's list does not know is named
    /// by its listing's own words, and keeps no thing Glint knows of.
    static func asks(_ connection: ActConnection, _ tokens: [Token]) -> Bool {
        if let service = ConnectorDirectory.service(listed: connection.name) {
            return service.products.contains { asksToActIn($0, of: service, tokens) }
        }
        let name = ActProposal.connectionName(connection.name)
        let product = ConnectorProduct(name, words(of: name))
        let service = ConnectorService(name, listedAs: product.words, things: [], [product])
        return !product.words.isEmpty && asksToActIn(product, of: service, tokens)
    }

    /// The listed connections the words name by **another** name their
    /// directory entry gives them — `jira` for a listed Atlassian, `Teams` for
    /// Microsoft 365, `gdrive` for Google Drive — and only by the narrow
    /// grammar. A name whose words are all the listing's own is rule A's, never
    /// this: the listing's own name routes as decision 266 says, byte for byte.
    static func aliasNamed(_ tokens: [Token], among connections: [ActConnection]) -> Set<String> {
        Set(connections.compactMap { connection -> String? in
            guard let service = ConnectorDirectory.service(listed: connection.name) else { return nil }
            let own = Set(words(of: ActProposal.connectionName(connection.name)))
            let aliases = service.products.filter { !Set($0.words).isSubset(of: own) }
            return aliases.contains { asksToActIn($0, of: service, tokens) } ? connection.name : nil
        })
    }

    // MARK: Rule A

    /// The small words after which a name reads as a place (spec §8).
    static let placeLeads: Set<String> = [
        "in", "into", "to", "on", "onto", "from", "via", "using", "through", "at", "a", "an", "the", "my", "our", "new",
    ]

    /// The things a tool keeps, before which a name reads as its tool's:
    /// "linear issues", "a notion page", "slack message".
    static let toolThings: Set<String> = [
        "issue", "issues", "ticket", "tickets", "task", "tasks", "project", "projects", "page", "pages", "doc",
        "docs", "database", "databases", "channel", "channels", "message", "messages", "thread", "threads", "dm",
        "dms", "event", "events", "invite", "card", "cards", "board", "boards", "comment", "comments", "workspace",
        "team", "teams", "cycle", "cycles", "epic", "epics", "story", "stories", "sprint", "sprints",
    ]

    /// Words that never name a connection alone: they are in many names, or
    /// are the product itself.
    static let neverAlone: Set<String> = ["claude", "google", "microsoft", "docs"]

    /// What joins two places: `to linear and slack`.
    static let joiners: Set<String> = ["and", "or", "&"]

    /// The lower-cased words that stand where a name reads as a place. A word
    /// after `and` or `or` stands where the one before it did.
    static func placeWords(_ tokens: [Token]) -> Set<String> {
        var found: Set<String> = []
        var placed: Set<Int> = []
        for (index, token) in tokens.enumerated() {
            let next = index + 1 < tokens.count ? tokens[index + 1].word : nil
            guard next != "of" else { continue }
            let before = tokens[max(0, index - 2) ..< index].map(\.word)
            let capitalised = token.isCapitalised && !token.startsSentence
            let afterALead = before.contains(where: placeLeads.contains)
            let beforeAThing = next.map(toolThings.contains) ?? false
            let joined = index >= 2 && joiners.contains(tokens[index - 1].word) && placed.contains(index - 2)
            if capitalised || afterALead || beforeAThing || joined {
                found.insert(token.word)
                placed.insert(index)
            }
        }
        return found
    }


    /// The connections `said` names, by whole words of the name: a connection
    /// is named by a word of its own that is not one that never names alone
    /// (or by two of those together), and of two that share words, one named
    /// by fewer of them than the other
    /// goes (`add this to google calendar` is Calendar, not Drive). Several
    /// named apart are all named, in the order given.
    static func named(in said: Set<String>, among connections: [ActConnection]) -> [String] {
        let matched: [(name: String, words: Set<String>)] = connections.compactMap { connection in
            let words = Set(words(of: ActProposal.connectionName(connection.name))).intersection(said)
            // One word alone that never names one names none; two together
            // do (`google docs`).
            guard words.count > 1 || !words.subtracting(neverAlone).isEmpty else { return nil }
            return (connection.name, words)
        }
        return matched.filter { candidate in
            !matched.contains { other in
                other.name != candidate.name && candidate.words.isStrictSubset(of: other.words)
            }
        }.map(\.name)
    }


    // MARK: The narrow grammar — asking a service to keep something

    /// The verbs an ask opens with: what a service does with something.
    /// Never a writing verb — reply, draft, write, rewrite, make, change,
    /// convert, tell, mention, summarise, explain, translate, update, note.
    static let serviceVerbs: Set<String> = [
        "create", "file", "open", "log", "raise", "post", "add", "put", "save", "share", "upload", "schedule", "book",
        "move", "send",
    ]

    /// The one two-word verb.
    static let setUp = ["set", "up"]

    /// The politeness an ask may open with, before its verb.
    static let politeLeads: [[String]] = [
        ["can", "you"], ["could", "you"], ["would", "you"], ["will", "you"], ["please"], ["pls"], ["kindly"],
    ]

    /// The verbs `on` may follow — post on Slack, schedule on a calendar —
    /// never "add a sentence on notion", which is about it.
    static let onVerbs: Set<String> = ["post", "share", "send", "schedule", "book", "put"]

    /// At most two of these between the verb and the service in S1: `a`, `my`,
    /// `a new`.
    static let leadingDeterminers: Set<String> = ["a", "an", "the", "my", "our", "your", "this", "new", "another"]

    /// The prepositions of S2, and what may stand between one and the service.
    static let destinationPrepositions: Set<String> = ["to", "in", "into", "on"]
    static let destinationDeterminers: Set<String> = ["my", "our", "the"]

    /// What may follow the place in S2, besides the clause's end.
    static let destinationFollowers: Set<String> = ["from", "for", "and", "with"]

    /// Whether `words` stand in `tokens` from `index`, all of them.
    static func matches(_ words: [String], at index: Int, in tokens: [Token]) -> Bool {
        guard index >= 0, index + words.count <= tokens.count else { return false }
        return words.indices.allSatisfy { tokens[index + $0].word == words[$0] }
    }

    /// The service verb the words open with — after `please`, `can you` or
    /// both — and where what follows it begins; nil when they open with
    /// anything else.
    static func opening(_ tokens: [Token]) -> (verb: String, next: Int)? {
        var index = 0
        for _ in 0 ..< 2 {
            guard let lead = politeLeads.first(where: { matches($0, at: index, in: tokens) }) else { break }
            index += lead.count
        }
        if matches(setUp, at: index, in: tokens), !tokens[index].endsClause {
            return ("set up", index + setUp.count)
        }
        guard index < tokens.count, serviceVerbs.contains(tokens[index].word) else { return nil }
        return (tokens[index].word, index + 1)
    }

    /// Whether the words ask `product` — a name of `service` — to keep
    /// something: they open with a service verb, then S1 or S2.
    static func asksToActIn(_ product: ConnectorProduct, of service: ConnectorService, _ tokens: [Token]) -> Bool {
        guard let (verb, next) = opening(tokens), next > 0, !tokens[next - 1].endsClause else { return false }
        let things = service.things(of: product)
        return asksForAThing(product, things: things, tokens, from: next)
            || asksAtADestination(product, things: things, tokens, verb: verb, from: next)
    }

    /// S1: at most two determiners, the service, then one of its own things —
    /// `create a Linear issue`, `file a Jira bug`, `create jira ticket` — with
    /// no clause's end between the verb and the thing.
    static func asksForAThing(_ product: ConnectorProduct, things: Set<String>, _ tokens: [Token],
                              from start: Int) -> Bool
    {
        var index = start
        while index < tokens.count, index - start < 2, leadingDeterminers.contains(tokens[index].word),
              !tokens[index].endsClause
        {
            index += 1
        }
        guard matches(product.words, at: index, in: tokens) else { return false }
        let thing = index + product.words.count
        guard thing < tokens.count, !tokens[start ..< thing].contains(where: \.endsClause),
              !tokens[thing].startsSentence
        else { return false }
        return things.contains(tokens[thing].word)
    }

    /// S2: an object, `to`/`in`/`into` — or `on` after a verb that posts —
    /// then `my`, `our` or `the` at most, the service, optionally one of its
    /// own things or a `#channel`, then the clause's end or `from`, `for`,
    /// `and`, `with`. Within the verb's own clause. A person's name needs its
    /// own thing; an ordinary word written small never follows `the`.
    static func asksAtADestination(_ product: ConnectorProduct, things: Set<String>, _ tokens: [Token],
                                   verb: String, from start: Int) -> Bool
    {
        var index = start
        while index < tokens.count {
            if index > start, tokens[index - 1].endsClause || tokens[index].startsSentence { return false }
            let word = tokens[index].word
            if destinationPrepositions.contains(word), word != "on" || onVerbs.contains(verb),
               isDestination(product, things: things, tokens, after: index)
            {
                return true
            }
            index += 1
        }
        return false
    }

    /// The place after the preposition at `preposition`, as S2 reads it.
    private static func isDestination(_ product: ConnectorProduct, things: Set<String>, _ tokens: [Token],
                                      after preposition: Int) -> Bool
    {
        guard !tokens[preposition].endsClause else { return false }
        var index = preposition + 1
        var determiner: String?
        if index < tokens.count, destinationDeterminers.contains(tokens[index].word), !tokens[index].endsClause {
            determiner = tokens[index].word
            index += 1
        }
        guard matches(product.words, at: index, in: tokens),
              !tokens[index ..< index + product.words.count - 1].contains(where: \.endsClause)
        else { return false }
        if product.cautions.contains(.ordinaryWord), determiner == "the", !tokens[index].isCapitalised {
            return false
        }
        var end = index + product.words.count
        var keepsAThing = false
        if end < tokens.count, !tokens[end - 1].endsClause, !tokens[end].startsSentence {
            if things.contains(tokens[end].word) {
                keepsAThing = true
                end += 1
            } else if tokens[end].word.hasPrefix("#") {
                end += 1
            }
        }
        if product.cautions.contains(.personName), !keepsAThing { return false }
        guard end < tokens.count else { return true }
        if tokens[end - 1].endsClause || tokens[end].startsSentence { return true }
        return destinationFollowers.contains(tokens[end].word)
    }

    // MARK: Rule B

    /// What makes the words something to do (spec §8).
    static let doingWords: Set<String> = [
        "create", "make", "add", "send", "post", "put", "draft", "file", "log", "save", "open", "schedule", "comment",
        "share", "reply", "record", "note", "start", "new", "turn", "convert", "update", "edit", "change", "move",
        "assign", "close", "archive", "delete", "remove", "mark", "set", "attach", "link", "tag", "label", "invite",
        "remind", "track", "raise", "report", "find", "search", "look", "check", "list", "get", "show", "fetch",
        "read", "see",
    ]

    static func saysWhatToDo(_ tokens: [Token], typed: String) -> Bool {
        tokens.contains { doingWords.contains($0.word) }
            || typed.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
    }

    // MARK: Words

    /// One word of the field, lower-cased, with what its case and place said.
    struct Token: Equatable {
        let word: String
        /// Its first letter was a capital.
        let isCapitalised: Bool
        /// It is the first word, or the first after `.`, `!` or `?`.
        let startsSentence: Bool
        /// A clause's mark follows it: `,`, `;`, `:`, `.`, `!`, `?`, `)`.
        var endsClause = false
    }

    /// `text`'s words: split on anything but a letter, a digit and `#@-_'`,
    /// so `#linear` and `re-run` are words of their own, neither `linear` nor
    /// `run`.
    static func tokens(of text: String) -> [Token] {
        var tokens: [Token] = []
        var current = ""
        var sentenceStart = true
        func flush() {
            guard let first = current.first else { return }
            tokens.append(Token(word: current.lowercased(), isCapitalised: first.isUppercase,
                                startsSentence: sentenceStart))
            current = ""
            sentenceStart = false
        }
        for character in text {
            if character.isLetter || character.isNumber || "#@-_'".contains(character) {
                current.append(character)
            } else {
                flush()
                if ",;:.!?)".contains(character), !tokens.isEmpty { tokens[tokens.count - 1].endsClause = true }
                if ".!?".contains(character) { sentenceStart = true }
            }
        }
        flush()
        return tokens
    }

    /// `text`'s words, lower-cased (`tokens`).
    static func words(of text: String) -> [String] {
        tokens(of: text).map(\.word)
    }
}
