//  MemoryRetrieval.swift — which memories a first turn carries (M9 lane M,
//  PLAN §3.10; THREAT-MODEL T30, T33).
//
//  The owner's words: memories feed later answers **only when relevant** —
//  Glint picks the few most relevant notes on the Mac, lists them, and the
//  user can drop any. The lead's defaults, which OWNER-CHECKS items 480–483
//  confirm or reverse: keyword scoring and the links, no embeddings in 1.0;
//  at most 3 notes and 6,000 characters (2,000 each); the first turn only.
//
//  **"Only when relevant"**, as a rule (`MemoryRelevance`, the M9 review's
//  finding M9R-1, its re-review and the review of fb8fbac): **a note is
//  picked only when the text names one of its people or projects**,
//  written with a capital (in the selection's start, the window's title or
//  what is typed) — a person by a first name or the whole name, never a
//  last name alone nor the Mac user's own; a project by its whole name; a
//  whole name only within one clause. A topic or the title never names.
//  Then it needs points, from content words only (never a stop word,
//  English or Swedish, nor a word under three letters): a whole name of
//  two words or more found as a phrase is two; each other word one — a
//  name's word that names the note, or a word of the note's title, summary
//  or topics. A note needs two, or three over a long text: a whole name, or
//  a name and one more word of the note. A note about no one and no project
//  is never picked. Otherwise nothing is attached: no memory is better than
//  a wrong one. On the texts of `MemoryRelevanceTests`, at 1 note as at
//  3,000, no everyday text picks a note — a hotel booking, a hair
//  appointment or a survey shares the ordinary nouns of a title, never a
//  name; a fare alert from "Hopper" or a ticker "ADA" names no one — and
//  each of its texts about a note picks that note alone. What the rule
//  cannot tell (`whatTheRuleCannotTell`): a name written with a capital for
//  another reason — a project named by everyday words at a sentence's
//  start or in a heading's capitals, a first name that is also a word or a
//  shop's name — another person or project of the same name, and a name
//  with one more word of the note shared by chance.
//
//  **Ranking**, among the notes that qualify: BM25 (`k1` 1.2, `b` 0.75) over
//  Glint's own notes — never the rest of the vault, and never a note outside
//  the ledger (`MemoryStore`) — on content words only, a note's title and
//  link names counted twice and its words once; case-folded, diacritics kept
//  (Swedish å, ä and ö make other words); a whole link name found adds most.
//
//  **Following links.** With a slot left, at most one more note that shares
//  a link with the best one is added, as "linked from" it — the graph doing
//  what the owner asked links for — and only a note the text names, as
//  every note sent is.
//
//  **Steered retrieval (T33).** The query is the selection, which a
//  stranger may have written: an email naming "Ada Lovelace" pulls the
//  user's notes about Ada into a reply to that email's sender. Nothing here
//  can tell an attacker's name from a colleague's; the controls are
//  disclosure — `Memory · n` on the context line before anything is sent, the
//  list naming each note, ⌫ to drop one — and the first-turn-only, frame and
//  cap rules. Stated, not solved.
//
//  Nothing here touches the disk or the network, and nothing is kept: the
//  index is built in memory from a catalog and dropped with it.

import Foundation

/// The caps a turn's memories keep.
public struct MemoryBudget: Sendable, Equatable {
    public var notes: Int
    public var perNote: Int
    public var total: Int

    public init(notes: Int, perNote: Int, total: Int) {
        self.notes = notes
        self.perNote = perNote
        self.total = total
    }

    public static let `default` = MemoryBudget(notes: 3, perNote: 2_000, total: 6_000)
}

/// One memory a first turn would carry.
public struct MemoryPick: Sendable, Equatable, Identifiable {
    public let memory: StoredMemory
    /// What is sent: the note's words, at most the budget's per-note share.
    public let text: String
    /// The note was longer than `text`.
    public let shortened: Bool
    /// The best match this one was added for, through a shared link.
    public let linkedFrom: UUID?

    public var id: UUID { memory.id }

    /// What the turn carries (`TurnInputs.memories`).
    public var ref: MemoryRef {
        MemoryRef(id: memory.id.uuidString, title: memory.title, text: text, shortened: shortened,
                  saved: memory.created)
    }
}

public struct MemoryIndex: Sendable {
    public static let k1 = 1.2
    public static let b = 0.75
    /// What a whole link name found adds to a note's score: more than any
    /// one word.
    public static let entityBoost = 3.0
    /// Title and link names count this many times a body word.
    static let fieldWeight = 2.0
    /// Phrases up to this many words are matched against link names.
    static let maxPhraseWords = 4

    struct Document: Sendable {
        let memory: StoredMemory
        /// Content words only, the title's and the links' weighted: what
        /// ranks it.
        let frequencies: [String: Double]
        let length: Double
        /// Each link name, as words joined by a space — what the linked
        /// fill-in shares.
        let entities: Set<String>
        /// Its whole names worth a phrase's points
        /// (`MemoryRelevance.phrasePoints`), keyed (`key`), with their
        /// words: a person's of two name words or more, none with a word of
        /// the user's own name, and a project's of two content words or
        /// more.
        let phrases: [String: Set<String>]
        /// Its people's first names — every word of a name but the last,
        /// the one word of a one-word name — none the user's own: written
        /// with a capital, one names the note; one that is not a content
        /// word ("Per", "Bo") only where the text addresses them by it.
        let given: Set<String>
        /// Its whole names, keyed, with the words naming by one gives: a
        /// person's of two name words or more, none the user's own, and
        /// each project's, by its content words. Found with a capital on
        /// one of its words in that place, it names the note.
        let names: [String: Set<String>]
        /// The words of its names it writes in capitals throughout, as an
        /// acronym: only these, so written, name a whole name.
        let shouted: Set<String>
        /// The content words of its title, its summary and its topics: what
        /// earns its points beside its names.
        let words: Set<String>
    }

    /// One run of a query's words, wherever it is found.
    struct Run {
        /// Somewhere, one of its words has a capital.
        var capital = false
        /// The words it writes in capitals throughout, somewhere.
        var shouted: Set<String> = []
    }

    /// What a query is, read once.
    struct Query {
        /// Its content words, the user's own name left out.
        let terms: Set<String>
        /// The words it writes with a capital, somewhere — not in capitals
        /// throughout.
        let capital: Set<String>
        /// The words it addresses someone by, or signs with
        /// (`MemoryIndex.addresses`).
        let addressed: Set<String>
        /// Every run of 1 to `maxPhraseWords` of its words, keyed.
        let runs: [String: Run]
        /// The points a note needs for it.
        let needed: Int
    }

    let documents: [Document]
    let frequency: [String: Int]
    let averageLength: Double
    /// The name words of the Mac user's own name: in every mail to them, so
    /// a query's are left out — they name no one and count for nothing —
    /// and no name with one is a person's whole name.
    let ownWords: Set<String>
    /// Every word of every note's people's and projects' names: what a
    /// Swedish genitive is read back to.
    let nameWords: Set<String>

    /// An index over `memories`. `ownName` is the Mac user's full name (App
    /// passes `NSFullUserName()`): a draft may list them among a note's
    /// people, and every mail to them has it.
    public init(_ memories: [StoredMemory], ownName: String = "") {
        let own = Set(Self.words(ownName).filter(MemoryRelevance.isNameWord))
        var frequency: [String: Int] = [:]
        var nameWords: Set<String> = []
        documents = memories.map { memory in
            let content = { (text: String) in Self.words(text).filter(MemoryRelevance.isContent) }
            var counts: [String: Double] = [:]
            for word in content(memory.title) { counts[word, default: 0] += Self.fieldWeight }
            for name in memory.links.all {
                for word in content(name) { counts[word, default: 0] += Self.fieldWeight }
            }
            for word in content(memory.body) { counts[word, default: 0] += 1 }
            for word in counts.keys { frequency[word, default: 0] += 1 }
            var phrases: [String: Set<String>] = [:], names: [String: Set<String>] = [:]
            var given: Set<String> = [], shouted: Set<String> = []
            for name in memory.links.people {
                let tokens = Self.tokens(name)
                let words = tokens.map(\.word).filter(MemoryRelevance.isNameWord)
                given.formUnion((words.count > 1 ? words.dropLast() : words[...]).filter { !own.contains($0) })
                if Set(words).count >= 2, own.isDisjoint(with: words) {
                    names[Self.key(tokens[...])] = Set(words)
                    phrases[Self.key(tokens[...])] = Set(words)
                }
                shouted.formUnion(tokens.filter { $0.capital == .throughout }.map(\.word))
                nameWords.formUnion(tokens.map(\.word))
            }
            for name in memory.links.projects {
                let tokens = Self.tokens(name)
                let distinct = Set(tokens.map(\.word).filter(MemoryRelevance.isContent))
                guard !distinct.isEmpty else { continue }
                names[Self.key(tokens[...])] = distinct
                if distinct.count >= 2 { phrases[Self.key(tokens[...])] = distinct }
                shouted.formUnion(tokens.filter { $0.capital == .throughout }.map(\.word))
                nameWords.formUnion(tokens.map(\.word))
            }
            let words = Set([memory.title, memory.body].flatMap(content) + memory.links.topics.flatMap(content))
            let entities = Set(memory.links.all.map { Self.words($0).joined(separator: " ") }.filter { !$0.isEmpty })
            return Document(memory: memory, frequencies: counts, length: counts.values.reduce(0, +),
                            entities: entities, phrases: phrases, given: given, names: names, shouted: shouted,
                            words: words)
        }
        self.frequency = frequency
        self.nameWords = nameWords
        ownWords = own
        let total = documents.reduce(0.0) { $0 + $1.length }
        averageLength = documents.isEmpty ? 0 : total / Double(documents.count)
    }

    public var count: Int { documents.count }

    /// `text` read as a query. A Swedish genitive — a word with a capital
    /// that is a word of a note's names and an s, and no name itself
    /// ("Karins", "Glints") — is read as that word.
    func query(_ text: String) -> Query {
        var tokens = Self.tokens(text)
        for index in tokens.indices where tokens[index].capital != .small {
            let word = tokens[index].word
            guard word.count > 2, word.hasSuffix("s"), !nameWords.contains(word) else { continue }
            if nameWords.contains(String(word.dropLast())) { tokens[index].word = String(word.dropLast()) }
        }
        let terms = Set(tokens.map(\.word).filter(MemoryRelevance.isContent)).subtracting(ownWords)
        return Query(terms: terms, capital: Set(tokens.filter { $0.capital == .initial }.map(\.word)),
                     addressed: Set(tokens.indices.filter { Self.addresses(tokens, at: $0) }.map { tokens[$0].word }),
                     runs: Self.runs(tokens), needed: MemoryRelevance.pointsNeeded(contentWords: terms.count))
    }

    /// Whether the word at `index` addresses someone by it, or signs with
    /// it: with a capital, and a comma after it as it opens a clause ("Per,
    /// …", "Tack, Per, …"), or a greeting or a closing right before it
    /// ("Hej Per!", "Hi Will", "Mvh Per", "Thanks,\nPer").
    static func addresses(_ tokens: [Token], at index: Int) -> Bool {
        guard tokens[index].capital == .initial else { return false }
        if tokens[index].comma, index == 0 || !tokens[index].joined { return true }
        return index > 0 && tokens[index].near && MemoryRelevance.greetings.contains(tokens[index - 1].word)
    }

    /// The words by which `query` names `document`: each of its people's
    /// first names it writes with a capital — one that is not a content
    /// word only where it addresses them by it — and the words of each of
    /// its whole names it has in a row, with a capital on one of them in
    /// that place; there a word in capitals throughout counts where the
    /// note writes it so. None, and the note is not relevant, whatever else
    /// they share.
    func named(in document: Document, by query: Query) -> Set<String> {
        var named: Set<String> = []
        for word in document.given
            where MemoryRelevance.isContent(word) ? query.capital.contains(word) : query.addressed.contains(word)
        {
            named.insert(word)
        }
        for (key, words) in document.names {
            guard let run = query.runs[key], run.capital || !run.shouted.isDisjoint(with: document.shouted)
            else { continue }
            named.formUnion(words)
        }
        return named
    }

    /// `document`'s relevance points for `query` (`MemoryRelevance`): none
    /// unless the query names one of its people or projects; then two for
    /// each of its phrases found (`Document.phrases`), whose words are not
    /// counted again, and one for each other word — each name's word that
    /// names it, and each word of the note's title, summary or topics it
    /// has.
    func points(of document: Document, for query: Query) -> Int {
        let named = named(in: document, by: query)
        guard !named.isEmpty else { return 0 }
        var counted: Set<String> = []
        var found = 0
        for (phrase, words) in document.phrases where query.runs[phrase] != nil {
            found += 1
            counted.formUnion(words)
        }
        let words = named.union(query.terms.intersection(document.words)).subtracting(counted)
        return found * MemoryRelevance.phrasePoints + words.count
    }

    /// `document`'s rank for `query`: BM25 over its content words, and
    /// `entityBoost` for each link's whole name found.
    func score(of document: Document, for query: Query) -> Double {
        let count = Double(documents.count)
        var score = 0.0
        for term in query.terms {
            guard let tf = document.frequencies[term] else { continue }
            let df = Double(frequency[term] ?? 0)
            let idf = log(1 + (count - df + 0.5) / (df + 0.5))
            let norm = tf + Self.k1 * (1 - Self.b + Self.b * document.length / max(averageLength, 1))
            score += idf * tf * (Self.k1 + 1) / norm
        }
        let found = document.phrases.keys.filter { query.runs[$0] != nil }.count
        return score + Double(found) * Self.entityBoost
    }

    /// The memories `query` calls for, best first, within `budget` — none
    /// when nothing is relevant (`MemoryRelevance`). `excluding` never comes
    /// back: a dropped memory is not replaced by another, and not by itself.
    public func pick(for query: String, budget: MemoryBudget = .default, excluding: Set<UUID> = []) -> [MemoryPick] {
        guard budget.notes > 0, budget.total > 0, !documents.isEmpty else { return [] }
        let query = self.query(query)

        var scored: [(document: Document, score: Double)] = []
        for document in documents where !excluding.contains(document.memory.id) {
            guard points(of: document, for: query) >= query.needed else { continue }
            scored.append((document, score(of: document, for: query)))
        }
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            let left = lhs.document.memory.created ?? .distantPast
            let right = rhs.document.memory.created ?? .distantPast
            if left != right { return left > right }
            return lhs.document.memory.id.uuidString < rhs.document.memory.id.uuidString
        }

        var picks: [MemoryPick] = []
        var used = 0
        func add(_ memory: StoredMemory, linkedFrom: UUID?) -> Bool {
            let room = min(budget.perNote, budget.total - used)
            guard room > 0, picks.count < budget.notes else { return false }
            let text = String(memory.body.prefix(room))
            picks.append(MemoryPick(memory: memory, text: text, shortened: text.count < memory.body.count,
                                    linkedFrom: linkedFrom))
            used += text.count
            return true
        }
        for entry in scored {
            guard add(entry.document.memory, linkedFrom: nil) else { break }
        }
        // One linked fill-in, from the best match's links — one the query
        // names, as every note sent is.
        if let best = picks.first, picks.count < budget.notes {
            let picked = Set(picks.map(\.id))
            let shared = documents.first { $0.memory.id == best.id }?.entities ?? []
            let linked = documents
                .filter { !picked.contains($0.memory.id) && !excluding.contains($0.memory.id) }
                .filter { !named(in: $0, by: query).isEmpty && !$0.entities.isDisjoint(with: shared) }
                .max { ($0.memory.created ?? .distantPast) < ($1.memory.created ?? .distantPast) }
            if let linked { _ = add(linked.memory, linkedFrom: best.id) }
        }
        return picks
    }

    /// How a word is written.
    enum Capital: Sendable, Equatable {
        /// Without a capital first letter: "budget", "iPhone".
        case small
        /// With one: "Ada", "Q3", "McDonald".
        case initial
        /// In capitals throughout, two cased letters or more: "ADA",
        /// "IKEA" — as a ticker, an acronym or a shouted heading writes it.
        case throughout

        init(_ word: some StringProtocol) {
            guard word.first?.isUppercase == true else { self = .small; return }
            let cased = word.filter { $0.isUppercase || $0.isLowercase }
            self = cased.count >= 2 && !cased.contains(where: \.isLowercase) ? .throughout : .initial
        }
    }

    /// One word of a text, as the rule reads it.
    struct Token: Sendable, Equatable {
        /// Case-folded, an English "'s" dropped.
        var word: String
        let capital: Capital
        /// Only spaces, a hyphen or an apostrophe stand between it and the
        /// word before — not a full stop, a comma, a colon, a dash, a slash,
        /// a bracket, a quote or a line break. Never the first word's.
        let joined: Bool
        /// Only spaces, commas and line breaks stand between it and the
        /// word before — as after a greeting or a closing. Never the first
        /// word's.
        let near: Bool
        /// A comma follows it.
        let comma: Bool
    }

    /// Words as the context line counts them, case-folded, a typographic
    /// apostrophe read as a plain one, and an English "'s" dropped — so
    /// "Glint's" is "glint", and "it's" is "it".
    static func words(_ text: String) -> [String] {
        tokens(text).map(\.word)
    }

    /// `words`, each with how the text writes it and what stands around it.
    static func tokens(_ text: String) -> [Token] {
        let text = text.precomposedStringWithCanonicalMapping.replacingOccurrences(of: "\u{2019}", with: "'")
        var ranges: [Range<String.Index>] = []
        text.enumerateSubstrings(in: text.startIndex ..< text.endIndex, options: [.byWords, .localized]) {
            word, range, _, _ in
            if word != nil { ranges.append(range) }
        }
        return ranges.indices.map { index in
            var word = text[ranges[index]]
            if word.lowercased().hasSuffix("'s"), word.count > 2 { word = word.dropLast(2) }
            let before = index == 0 ? nil : text[ranges[index - 1].upperBound ..< ranges[index].lowerBound]
            let after = text[ranges[index].upperBound ..< (index + 1 < ranges.count ? ranges[index + 1].lowerBound
                                                                                     : text.endIndex)]
            return Token(word: word.lowercased(), capital: Capital(word),
                         joined: before.map { $0.allSatisfy(Self.joins) } ?? false,
                         near: before.map { $0.allSatisfy { $0.isWhitespace || $0 == "," } } ?? false,
                         comma: after.first { !Self.isSpace($0) } == ",")
        }
    }

    /// Whether `character` may stand between two words of one name.
    static func joins(_ character: Character) -> Bool {
        isSpace(character) || "-\u{2010}\u{2011}'".contains(character)
    }

    static func isSpace(_ character: Character) -> Bool {
        character.isWhitespace && !character.isNewline
    }

    /// `tokens` as one key: their words, a space between two that are
    /// joined, " | " between two that are not — so a name is found only
    /// within one clause, and a name with its own punctuation ("Acme,
    /// Inc.") where the text has punctuation there too.
    static func key(_ tokens: ArraySlice<Token>) -> String {
        var key = ""
        for (offset, token) in tokens.enumerated() {
            if offset > 0 { key += token.joined ? " " : " | " }
            key += token.word
        }
        return key
    }

    /// Every run of 1 to `maxPhraseWords` of `tokens`, keyed.
    static func runs(_ tokens: [Token]) -> [String: Run] {
        var runs: [String: Run] = [:]
        for start in tokens.indices {
            for length in 1 ... maxPhraseWords where start + length <= tokens.count {
                let run = tokens[start ..< start + length]
                let key = key(run)
                var found = runs[key] ?? Run()
                found.capital = found.capital || run.contains { $0.capital == .initial }
                found.shouted.formUnion(run.filter { $0.capital == .throughout }.map(\.word))
                runs[key] = found
            }
        }
        return runs
    }
}

/// What a first turn's memories are picked for: what the user sees — the
/// selection's start and the window's title — or, with nothing selected, what
/// they typed.
public enum MemoryQuery {
    /// How much of the selection the query reads.
    public static let selectionPrefix = 2_000

    public static func text(selection: String, windowTitle: String?, typed: String) -> String {
        [String(selection.prefix(selectionPrefix)), windowTitle ?? "", typed]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}
