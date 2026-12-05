//  MemoryRelevance.swift — when a memory is relevant enough to send (the M9
//  milestone review, finding M9R-1, its re-review, and the review of the fix,
//  fb8fbac; PLAN §3.10; THREAT-MODEL T33).
//
//  The owner's words: memories feed later answers **only when relevant**.
//  The first rule — two query words each in at most ⌊0.1·N⌋ notes — fell
//  apart where every user starts: in a vault of one or two notes every word
//  is in at most one note, so "to", "will" and "the" made a party invite
//  pick a note about a colleague. The second counted only content words of
//  a note's title and links, and the re-review found the ordinary nouns
//  there — booked, service, appointment, application, deadline, feedback,
//  design — picking a note from a hotel booking, a hair appointment, a job
//  ad or a survey in any vault. Words a note shares with everyday text
//  cannot say what it is about; what an everyday text rarely has is the
//  name of someone or something in it. So:
//
//  - **A person or a project must be named**, written with a capital,
//    anywhere in what the user sees. A person by a first name — any word of
//    their name but the last: "Ada", "Karin" of "Anna-Karin Lund" — or by
//    their whole name; never by the last name alone, which is so often an
//    app, a shop, a city or a word ("Hopper", "Carter's", "Lund"), and never
//    by the Mac user's own name, which every mail to them has
//    (`MemoryIndex(_:ownName:)`). A first name that is a stop word or under
//    three letters ("Per", "Bo", "May") names only where the text addresses
//    them by it or signs with it: a comma after it as it opens a clause
//    ("Per, …", not "In May, …"), or a greeting or a closing right before
//    it ("Hej Per", "Mvh Per"). A project only by its whole name — "Q3
//    budget", "Nordlys grant", "Glint" — since a project is often named in
//    everyday words: "Budget" at a sentence's start or "Grant" in a heading
//    names nothing. A whole name counts only within one clause — a full
//    stop, a comma, a colon, a dash or a line break between two of its
//    words, or the join of the selection and the window's title, breaks it:
//    "in Q3. Budget airlines" names no Q3 budget — and only with a capital
//    on one of its words in that place. A word in capitals throughout — a
//    ticker, a shouted heading: "ADA" — is no capital, except in a whole
//    name the note writes so ("IKEA kitchen"). A Swedish genitive is its
//    name ("Karins", "Glints"). A topic or the title never names, however
//    many of their words a text has. **A note about no one and no project
//    is never sent** — nothing in it can tell its errand from everyone's.
//  - **Only content words count**: not a stop word — English or Swedish,
//    function words and the words every message has (greetings, days,
//    months, numbers, "send", "next", "week") — and at least three letters,
//    or a letter with a digit (`q3`). A word that starts with a digit — a
//    number, a date, `14th`, `10am` — never counts.
//  - **Points**, once the note is named. A whole name found as a phrase — a
//    person's of two words or more, a project's of two content words or
//    more: "Ada Lovelace", "Q3 budget" — is worth `phrasePoints`; each other
//    word is worth one: a word of a name that names the note, and a word of
//    the note's title, summary or topics the text has, however many notes
//    share it. A note needs `minimumPoints`; a long text — more than
//    `longQueryWords` distinct content words, a paragraph or more — needs
//    `longQueryPoints`, since the more words a text has, the more of them
//    meet a note by chance. So a whole name, or a name and one more word of
//    the note, picks it from a line; a word of a name alone, or a name of
//    one word alone, never does; the title and topics only ever add.
//
//  Below the thresholds nothing is attached: no memory is better than a
//  wrong one. Every value here is a tested one (`MemoryRelevanceTests`).
//  What a rule of words cannot tell, and the tests hold as known
//  (`whatTheRuleCannotTell`): a name written with a capital for another
//  reason — a project named in everyday words at a sentence's start
//  ("Rebrand your business") or in a heading's capitals ("Join Our Platform
//  Team"), a first name that is also a word or a shop's name ("Grace period
//  ending: …", "Sam's Club: …"); another person or project of the same name
//  ("Q3 budget cut at the city"); and a name with one more word of the note
//  shared by chance ("Jonas, can you start the meeting?"). What it gives up:
//  a name written small, typed too ("what did jonas say?"), names no one,
//  nor does a last name alone; a first name that is a stop word or under
//  three letters names no one inside a clause ("Fråga Per om avtalet") or
//  after a slash ("/Per"); and a whole name longer than
//  `MemoryIndex.maxPhraseWords` is never found.

import Foundation

public enum MemoryRelevance {
    /// The fewest characters a content word has — unless it mixes a letter
    /// with a digit (`q3`, `m9`).
    public static let minimumCharacters = 3
    /// What a link's whole name, found as a phrase, is worth.
    public static let phrasePoints = 2
    /// What a note needs to be sent.
    public static let minimumPoints = 2
    /// A text with more distinct content words than this is long — about a
    /// short email's worth: the everyday texts of `MemoryRelevanceTests`
    /// measured 1 to 9 for a line or two, 38 to 53 for a notice or a reply
    /// of a paragraph, 74 to 100 for a newsletter…
    public static let longQueryWords = 40
    /// …and a note needs this many points for it.
    public static let longQueryPoints = 3

    /// The points a note needs for a query of `contentWords` distinct
    /// content words.
    public static func pointsNeeded(contentWords: Int) -> Int {
        contentWords > longQueryWords ? longQueryPoints : minimumPoints
    }

    /// Whether `word` — folded as `MemoryIndex.words` folds it — can say
    /// what a text is about.
    public static func isContent(_ word: String) -> Bool {
        guard let first = word.first, first.isLetter, !stopWords.contains(word) else { return false }
        return word.count >= minimumCharacters || word.contains(where: \.isNumber)
    }

    /// The distinct content words of `text`.
    public static func contentWords(of text: String) -> Set<String> {
        Set(MemoryIndex.words(text).filter(isContent))
    }

    /// Whether `word` — folded — can be a word of a name: two characters or
    /// more, a letter first. A name's words need not be content words:
    /// "Per", "Bo" (`MemoryIndex.named(in:by:)`).
    public static func isNameWord(_ word: String) -> Bool {
        word.count >= 2 && word.first?.isLetter == true
    }

    /// The content words `text` writes with a capital letter at least once —
    /// the words that can name a person or a project. A capital at a
    /// sentence's start counts: that is where a name opens a message ("Ada,
    /// …"). A word in capitals throughout does not — a ticker or a shouted
    /// heading writes any word so — except where a note writes its name so
    /// (`MemoryIndex.named(in:by:)`).
    public static func namedWords(of text: String) -> Set<String> {
        Set(MemoryIndex.tokens(text).filter { $0.capital == .initial && isContent($0.word) }.map(\.word))
    }

    /// The greetings and closings that, right before a name, address its
    /// person by it or sign with it ("Hej Per", "Hi Will", "Mvh Per",
    /// "Thanks,\nPer"), folded.
    public static let greetings: Set<String> = [
        "hi", "hello", "hey", "dear", "thanks", "cheers", "regards", "best",
        "hej", "hejsan", "hallå", "tjena", "tjenare", "kära", "bästa", "tack", "mvh", "hälsningar",
    ]

    /// Function words and the words every message has, in English and
    /// Swedish, folded. A word here never makes a note relevant.
    public static let stopWords: Set<String> = Set((english + swedish).split(separator: " ").map(String.init))

    private static let english = [
        // Function words.
        "a about above across after again against ago all almost along already also although always am among an "
            + "and another any anybody anyone anything anyway anywhere are around as at away back be became because "
            + "become becomes been before being below beside besides between beyond both but by can cannot could "
            + "did do does doing done down during each either else enough etc even ever every everybody everyone "
            + "everything everywhere few for from further had has have having he her here hers herself him himself "
            + "his how however if in inside instead into is it its itself just least less lot lots many may maybe "
            + "me might mine more most much must my myself near neither never no nobody none nor not nothing now "
            + "of off often on once one only onto or other others otherwise ought our ours ourselves out outside "
            + "over own per perhaps quite rather really same shall she should since so some somebody someone "
            + "something somehow sometimes somewhere still such than that the their theirs them themselves then "
            + "there therefore these they this those though through throughout thus till to too toward towards "
            + "under unless until up upon us very via was we were what whatever when whenever where wherever "
            + "whether which while who whoever whom whose why will with within without would yet you your yours "
            + "yourself yourselves",
        // Contractions, as the word breaker keeps them (a trailing "'s" is
        // already gone: `MemoryIndex.words`).
        "i'm i've i'll i'd you're you've you'll you'd he'll he'd she'll she'd we're we've we'll we'd they're "
            + "they've they'll they'd it'll that'll there'll who'll isn't aren't wasn't weren't don't doesn't "
            + "didn't won't wouldn't can't couldn't shouldn't haven't hasn't hadn't mustn't needn't ain't",
        // What every message says: greetings and thanks, time and dates,
        // numbers, and the verbs and adjectives any request uses.
        "hi hello hey dear thank thanks regards cheers sincerely kind kindly best wishes greetings please sorry "
            + "yes ok okay fine sure great good nice lovely happy glad welcome soon later today tonight tomorrow "
            + "yesterday now day days week weeks weekend month months year years morning afternoon evening night "
            + "time times hour hours minute minutes monday tuesday wednesday thursday friday saturday sunday "
            + "january february march april june july august september october november december "
            + "two three four five six seven eight nine ten eleven twelve hundred thousand first second third "
            + "last next new old big small little long short early late right left able sure "
            + "get gets getting got gotten make makes making made take takes taking took taken come comes coming "
            + "came give gives giving gave given going goes went gone know knows knew known think thinks thought "
            + "want wants wanted need needs needed look looks looking looked see sees saw seen say says said tell "
            + "tells told ask asks asked use uses used find found keep kept put try tries tried call called let "
            + "send sends sending sent seem seems feel help hope like likes love let's thing things way bit part "
            + "kind sort also anyway",
    ].joined(separator: " ")

    private static let swedish = [
        // Function words.
        "alla allt alltid andra annan annat att av bakom bara bland bli blev blir blivit både de dem den denna "
            + "denne dess dessa det detta dig din dina ditt du där då efter ej eller emot en er era ert ett från för "
            + "före genom ha hade han hans har hela hellre hen henne hennes hit hon honom hos hur här i icke igen "
            + "ingen inget inga inom inte jag ju kan kanske kunde man med mellan men mer mest mig min mina mitt mot "
            + "mycket många måste ni nog nu när någon något några och också oss på redan sedan sen sig sin sina sitt "
            + "själv ska skall skulle som så sådan sådana sådant till tills trots under upp ut utan utom vad var "
            + "vara varför varit varje vars vart vem vi vid vilka vilken vilket vill ville vår våra vårt än ännu "
            + "åt även över",
        // What every message says.
        "hej hallå hejsan tjena tack hälsningar mvh vänliga bästa idag imorgon igår ikväll dag dagar dagen "
            + "vecka veckan veckor månad månaden år året timme timmar minut minuter morgon förmiddag eftermiddag "
            + "kväll natt helg helgen måndag tisdag onsdag torsdag fredag lördag söndag januari februari mars "
            + "april maj juni juli augusti september oktober november december snart senare gärna bra fint kul "
            + "trevligt jättetrevligt hörs ses senast nästa förra sista första tredje göra gör gjorde gjort säga "
            + "säger sade tar tog ger gav ser såg veta vet visste tycker tror tänker behöver hoppas får fick fått "
            + "går gick kommer komma kom två tre fyra fem sex sju åtta nio tio väl ganska lite mindre ny nya nytt "
            + "stor stora liten små lång kort",
    ].joined(separator: " ")
}
