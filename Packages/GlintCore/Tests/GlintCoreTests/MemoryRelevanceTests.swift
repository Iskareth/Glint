//  MemoryRelevanceTests.swift — "only when relevant" on realistic notes and
//  everyday texts, at every vault size a user passes through (the M9
//  milestone review, finding M9R-1, its re-review, and the review of the
//  fix, fb8fbac; PLAN §3.10; THREAT-MODEL T33).
//
//  The review found that in a small vault every word is rare, so a party
//  invite or a parcel notice picked a note about a colleague through "to",
//  "will" and "the". Its re-review found the next layer: with the stop words
//  gone, the ordinary nouns of a note's title and topics — booked, service,
//  appointment, application, deadline, feedback, design — still picked it
//  from a hotel booking, a hair appointment or a survey. So a note is now
//  picked only when the text names one of its people or projects
//  (`MemoryRelevance`), written with a capital. The review of that rule
//  (fb8fbac) found a person named by a last name or a ticker — a fare alert
//  from "Hopper", a shop in "Lund", "ADA is up 12 percent" — and a project
//  by its words across a sentence's end — "in Q3. Budget airlines" — and
//  Swedish genitives and first names that are stop words naming no one. So
//  a person is named by a first name or the whole name, a stop-word first
//  name only addressed or signed with, a whole name only within one clause
//  and with a capital in that place, a word in capitals throughout only as
//  the note writes it, and a genitive as its name.
//
//  The notes here are what ⌘S's draft makes — a short summary, a title,
//  people, projects and topics — in English and Swedish, as the owner writes
//  both, and none shares a template sentence with another. Two are about no
//  one and no project, as an errand's note is; one is about a project and no
//  one; one is about a man whose first name is a Swedish stop word. The
//  texts are what a popover opens over: mail, a chat, an ad, a
//  notice, a newsletter, short and up to the 2,000 characters the query
//  reads — among them, for every note, texts that share two or more words of
//  its title or its topics, some written with capitals. Every one is made
//  up.
//
//  At 1, 2, 3 and 10 notes, every run of that many notes is a vault of its
//  own, so each note meets each text alone and among others; at 30 and 3,000
//  all twelve sit among notes of made-up words that share nothing with any
//  text. Every index is built as App builds it, with the Mac user's name
//  (`owner`). What is sent to an engine: mutation-tested (the rule's pieces,
//  `MemoryRelevance` and `MemoryIndex.pick`, one at a time). No claim beyond
//  these texts — OWNER-CHECKS item 481 judges the rule on the owner's own
//  notes, and `whatTheRuleCannotTell` holds the texts it is known to get
//  wrong.

import Foundation
import Testing
@testable import GlintCore

// MARK: - The notes

private func note(_ day: Int, _ title: String, _ body: String, people: [String] = [], projects: [String] = [],
                  topics: [String] = []) -> StoredMemory
{
    StoredMemory(id: UUID(), fileName: "2026-10-\(10 + day) \(title).md",
                 created: Date(timeIntervalSince1970: TimeInterval(1_792_000_000 + day * 86_400)),
                 body: body, links: MemoryLinks(people: people, projects: projects, topics: topics))
}

/// The Mac user's full name, as App passes it (`NSFullUserName()`): it is
/// in note 9's people, as a draft of a thread he is in may put it.
private let owner = "Alex Morgan"

/// Twelve notes as ⌘S's draft writes them. Notes 4 and 8 are about no one
/// and no project; note 10 is about a project and no one; note 11's person
/// has a first name that is a Swedish stop word, "Per".
private let notes: [StoredMemory] = [
    note(0, "Q3 budget cut",
         "Ada wants the Q3 budget cut by ten percent before the offsite in May. She will send the revised plan "
             + "to the board.",
         people: ["Ada Lovelace"], projects: ["Q3 budget"], topics: ["Budget"]),
    note(1, "Hiring freeze until March",
         "Grace said the hiring freeze holds until March. The two open roles on the platform team wait until "
             + "then, and the candidates have been told.",
         people: ["Grace Hopper"], projects: ["Platform team"], topics: ["Hiring"]),
    note(2, "Kitchen renovation quote",
         "Jonas quoted 180,000 kronor for the kitchen renovation, cabinets included. He can start in the second "
             + "week of November if we confirm by Friday.",
         people: ["Jonas Berg"], projects: ["Kitchen renovation"], topics: ["Home"]),
    note(3, "Logo feedback from Linnea",
         "Linnea prefers the darker logo and wants the wordmark larger in the website header. She will send "
             + "the final files next week.",
         people: ["Linnea Ek"], projects: ["Rebrand"], topics: ["Design"]),
    note(4, "Car service booked",
         "The Volvo is booked for its service at the garage on the 14th. The winter tyres go on at the same "
             + "visit.",
         topics: ["Car"]),
    note(5, "Hyresavtalet för kontoret",
         "Hyresvärden vill förlänga hyresavtalet för kontoret på Södermalm med tre år och höja hyran med fyra "
             + "procent. Karin svarar före den sista november.",
         people: ["Karin Lund"], projects: ["Kontoret"], topics: ["Hyresavtal"]),
    note(6, "Midsommar hos Eva",
         "Eva bjuder in till midsommar på landet i Dalarna. Vi tar med sill, nypotatis och jordgubbar, och "
             + "sover över till söndagen.",
         people: ["Eva Lind"], topics: ["Midsommar"]),
    note(7, "Podcast interview prep",
         "Sam from the Shipping Code podcast will ask about Glint's privacy model and why it runs the official "
             + "command-line tools.",
         people: ["Sam Carter"], projects: ["Glint"], topics: ["Podcast"]),
    note(8, "Dentist appointment moved",
         "The dentist moved the check-up to Thursday at half past eight. Bring the insurance card.",
         topics: ["Health"]),
    note(9, "Grant application deadline",
         "The Nordlys grant application is due on 3 December. Maria writes the budget section and Alex the "
             + "technical plan.",
         people: ["Maria Wallin", "Alex Morgan"], projects: ["Nordlys grant"], topics: ["Funding"]),
    note(10, "Orbit beta feedback",
         "The Orbit beta testers asked for offline sync and a darker theme. The next build waits for the App "
             + "Store review.",
         projects: ["Orbit"], topics: ["Beta"]),
    note(11, "Avtalet med leverantören",
         "Per vill att vi skriver om avtalet med leverantören innan årsskiftet. Han skickar ett utkast till "
             + "oss.",
         people: ["Per Holm"], topics: ["Avtal"]),
]

// MARK: - The texts

/// Texts about none of the notes. Most share words with some of them —
/// "the", "will", "send", "next week" — as everyday text does, and from
/// "the hotel booking" on each shares two or more words of a note's title
/// or topics, or a word of a project's name without the rest of it, or one
/// of its people's names written small, or names a person and shares
/// nothing else; from "a retail news line" on, a project's words across a
/// sentence's end, a last name, a ticker, a shouted heading, or a first
/// name that is a stop word opening a sentence.
private let unrelated: [(name: String, text: String, window: String?)] = [
    ("the party invite", "Thanks for the invite to the party. I will bring a cake.", "Inbox"),
    ("the parcel notice", "Your parcel is on its way and will arrive in two days.", "Inbox"),
    ("the shipped order", "Your order has shipped! It will be delivered by the end of the week. Track it with "
        + "the link below.", "Inbox"),
    ("the weather", "The weather is lovely today, so we are taking the kids to the park after lunch.", nil),
    ("a reply to Jonas about a draft", "Hi Jonas, thanks for sending the draft over. I'll have a look before "
        + "the meeting tomorrow and get back to you.", "Re: Draft"),
    ("the printer", "The printer on the third floor is out of toner again. Facilities say a new cartridge "
        + "arrives on Monday.", "Inbox"),
    ("an errand", "Can you pick up milk and bread on the way home?", "Messages"),
    ("lunch", "Lunch on Friday? There's a new ramen place near the station.", "#general"),
    ("a budget airline", "Fly for less this winter: budget fares to forty cities, booked by the end of the "
        + "month.", "Inbox"),
    ("thanks, in Swedish", "Hej! Tack för senast, det var jättetrevligt. Vi hörs nästa vecka.", "Meddelanden"),
    ("a parcel, in Swedish", "Ditt paket är på väg och levereras inom två dagar. Spåra försändelsen i appen.",
     "Inkorg"),
    ("a request, in Swedish", "Hej, kan du skicka över presentationen innan mötet på torsdag? Tack!", "Inkorg"),
    ("a calendar invite", "Invitation: Quarterly all-hands, Thursday 14:00 to 15:00. Join in person in the big "
        + "room or online.", "Calendar"),
    ("a deploy", "Deploying the hotfix to production now; the dashboard may be slow for a few minutes.", "#eng"),
    ("working from home", "The whole team is working from home on Friday, so the office will be quiet.",
     "#general"),
    ("a recipe", "Fry the onions until soft, add the garlic and tomatoes, and let it simmer for twenty minutes.",
     nil),
    ("a closed pool", "The pool is closed until March for repairs.", "Inbox"),
    ("a newsletter", newsletter, "Inbox"),
    ("a shipping notice", shippingNotice, "Inbox"),
    ("a meeting reply", meetingReply, "Re: Weekly sync"),
    ("a maintenance notice", maintenanceNotice, "Inbox"),
    ("a newsletter, in Swedish", swedishNewsletter, "Inkorg"),
    // The re-review's twelve: each shares two words of a note's title or
    // topics, and picked it under the title-and-links rule (b55452d).
    ("the hotel booking", "Your room is booked for 12 to 14 November. Room service is available around the "
        + "clock.", "Inbox"),
    ("a car rental", "Your car rental is booked. Pick it up at Arlanda Terminal 5.", "Inbox"),
    ("an insurance ad", "Get a free quote on your home insurance in under two minutes.", "Inbox"),
    ("the vet", "Bella's appointment at the vet has been moved to Tuesday at 10:30.", "Inbox"),
    ("a hair appointment", "Your hair appointment has been moved to Friday at 3 pm.", "Messages"),
    ("an application received", "Thank you for your application. The deadline for the second round is "
        + "1 December.", "Inbox"),
    ("a visa reminder", "Reminder: the deadline for your visa application is Friday.", "Inbox"),
    ("a podcast's newsletter", "This week on the podcast: an interview with a marine biologist about "
        + "octopuses.", "Inbox"),
    ("a job ad", "We're hiring! Join our platform team as a senior engineer.", "LinkedIn"),
    ("a survey", "We'd love your feedback on our new app design. Take our two-minute survey.", "Inbox"),
    ("a survey, in Swedish", "Vi vill gärna ha din feedback på vår nya design. Svara på enkäten.", "Inkorg"),
    ("a news line", "The council's budget cut will close two libraries next year.", "News"),
    // Two words or more of each note's title or topics — some with a
    // capital, at a sentence's start or in a heading — and a word of a
    // project's name without the rest of it ("Budget", "Platform",
    // "Grant"), or the whole of it written small: no one, and no project.
    ("a council's notice", "Budget cut: the council will close two libraries next year.", "News"),
    ("a careers newsletter", "Hiring freeze? Five ways to keep your career moving.", "Inbox"),
    ("a careers heading", "Platform Hiring Update: Roles Open Again", "Inbox"),
    ("a builder's ad", "Planning a kitchen renovation? Get a quote for your home today.", "Inbox"),
    ("a design blog", "Logo Design Feedback: Five Tips From Top Agencies", "Inbox"),
    ("a garage's offer", "Car service booked online this month comes with a free winter check.", "Inbox"),
    ("an office ad, in Swedish", "Behöver kontoret ett nytt hyresavtal? Vi hjälper företag att förhandla "
        + "hyran.", "Inkorg"),
    ("a summer ad, in Swedish", "Midsommar på Skansen: sill, nypotatis och dans för hela familjen.", "Inkorg"),
    ("a lighting ad", "Podcast studio lights with zero glint: interview-ready in minutes.", "Inbox"),
    ("a clinic's notice", "Dentist appointment moved? Book a new time in the app.", "Inbox"),
    ("a funding newsletter", "Funding news: the grant application deadline for the spring call is 15 March.",
     "Inbox"),
    ("a funding heading", "Grant Application Deadline Extended For The Spring Call", "Inbox"),
    ("a test invite", "Beta Feedback Wanted: Test Our New Budgeting App", "Inbox"),
    ("a space story", "The probe's orbit is stable, and the beta of our star map is out.", "News"),
    // A person's name written small, as an ordinary word. (With a capital,
    // at a sentence's start, it names her: `cannotTell`.)
    ("a grace period", "Good news: the platform team has extended the grace period on your account.", "Inbox"),
    // A project's whole name broken by a sentence's end, a comma, a line
    // break or the join of the selection and the window's title, and one
    // written small beside a word of it with a capital elsewhere (the
    // review of fb8fbac, finding 1).
    ("a retail news line", "Sales rose five percent in Q3. Budget airlines gained the most.", "News"),
    ("a retailer's results", retailResults, "News"),
    ("a quarter's news", "Up in Q3, budget airlines did best.", "News"),
    ("a SaaS welcome", "Welcome to the platform. Team plans start at $8 per user.", "Inbox"),
    ("a SaaS welcome over two lines", "Our new platform\nTeam plans start at $8 per user.", "Inbox"),
    ("a SaaS welcome and its window", "Thanks for joining the Platform", "Team settings – Acme"),
    ("a platform's update", "Platform update: the platform team shipped dark mode.", "Inbox"),
    // A person's last name alone — an app, a shop, a city — and a word of
    // the note; a first name in capitals throughout, a ticker (finding 2).
    ("a fare alert", "Hopper: prices for your trip to Lisbon are dropping. We recommend you wait.", "Inbox"),
    ("a fare tip", "Book with Hopper and wait for the price to drop.", "Inbox"),
    ("a clothing sale", "Carter's fall sale: free shipping on every order this weekend.", "Inbox"),
    ("a shop's ad, in Swedish", "Lund: upp till 50 procent på hela sortimentet i helgen!", "Inkorg"),
    ("an office in Lund, in Swedish", "Nytt kontor i Lund: hyran är fyra procent lägre än i Malmö.", "Inkorg"),
    ("a price alert", "ADA is up 12 percent in the last 24 hours.", "Coinbase"),
    ("a shouted heading", "GRACE PERIOD: THE PLATFORM TEAM WAITS FOR NO ONE", "Inbox"),
    // A first name that is a stop word, opening a sentence as that word
    // (finding 3).
    ("a terms notice, in Swedish", "Per den 1 januari gäller det nya avtalet för alla kunder.", "Inkorg"),
    // A person named, and nothing else of their note.
    ("a text to Sam", "Sam, can you water the plants while I am away?", "Messages"),
    ("a birthday", "Eva, happy birthday! Hope you have a wonderful day.", "Messages"),
    // The Mac user's own name — in every mail to him — and a word of the
    // note he is in.
    ("a help centre's mail to the owner", "Hi Alex, the technical section of our user guide has moved to the "
        + "help centre.", "Inbox"),
    ("a newsletter to the owner", "Alex, your new plan is ready: three new features in the app.",
     "Alex Morgan – Inbox"),
]

/// Texts about one note each: the note they must pick, alone. Each names
/// one of its people or projects — in the text, or in the window's title.
private let related: [(text: String, window: String?, note: Int)] = [
    ("Ada, can we talk about the Q3 budget before the offsite?", "Re: Offsite", 0),
    ("Grace, any news on the hiring freeze? The candidates keep asking.", "Inbox", 1),
    ("Jonas, when can you start on the kitchen renovation?", "Messages", 2),
    ("Linnea, here is the new logo. Does the darker one work for you?", "Re: Rebrand", 3),
    ("Karin, har du hunnit titta på hyresavtalet för kontoret?", "Inkorg", 5),
    ("Eva, vad ska vi ta med till midsommar?", "Meddelanden", 6),
    ("Draft five questions for the podcast with Sam about Glint.", nil, 7),
    ("Maria, how far along is the budget section of the Nordlys grant?", "Inbox", 9),
    // The re-review's five: the person, and the note's own summary words.
    ("Did Ada send the revised plan to the board?", "Inbox", 0),
    ("Any news from Grace on the two open roles?", "Inbox", 1),
    ("Karin, har hyresvärden svarat om hyran?", "Inkorg", 5),
    ("Jonas, can you still start in the second week of November?", "Messages", 2),
    ("Sam, what will you ask me about privacy on the show?", "Inbox", 7),
    // The person in the window's title only.
    ("Is the Q3 budget cut final?", "Ada Lovelace – Messages", 0),
    (longAboutTheBudget, "Re: Q3 budget", 0),
    // A project named by its whole name, and no one: a name of two words
    // or more alone, a name of one word and one more word of the note.
    ("Is the Q3 budget cut final?", "Inbox", 0),
    ("Any update on the Nordlys grant?", "Inbox", 9),
    ("Questions about Glint's privacy model for the podcast.", nil, 7),
    ("What did the Orbit testers ask for?", nil, 10),
    // A Swedish genitive — the name and an s — of a person or a project
    // (finding 3).
    ("Har du sett Karins svar om hyresavtalet för kontoret?", "Inkorg", 5),
    ("Vad ska vi ha med till Evas midsommar?", "Meddelanden", 6),
    ("Hur går det med Marias del av ansökan till Nordlys?", "Inkorg", 9),
    ("Fem frågor till Sam om Glints integritet.", nil, 7),
    ("Orbits beta: vad bad testarna om?", nil, 10),
    // A first name that is a stop word, addressed — a comma after it, a
    // greeting before it — or signed with, and the whole name in the
    // window's title.
    ("Per, har du skickat utkastet till avtalet?", "Slack", 11),
    ("Hej Per! Hur går det med avtalet med leverantören?", "Inkorg", 11),
    ("Leverantören har skrivit på avtalet.\n\nMvh Per", "Inkorg", 11),
    ("Har leverantören svarat?", "Per Holm – Slack", 11),
]

/// Texts about the notes that are about no one and no project: they never
/// pick them.
private let aboutNoOne: [(text: String, window: String?, note: Int)] = [
    ("Reminder: your car is due for its service at the garage next week.", "Inbox", 4),
    ("The dentist called about your appointment on Thursday.", "Voicemail", 8),
    ("Car service booked: the Volvo, at the garage, with the winter tyres.", "Inbox", 4),
]

/// Texts the rule gets wrong, and knows it (OWNER-CHECKS item 481): each
/// names a person or a project of a note by the rule's letter and is about
/// something else, so it picks that note.
private let cannotTell: [(name: String, text: String, window: String?, note: Int)] = [
    // A project's whole name, written with a capital, names it — whoever's
    // Q3 budget it is.
    ("a city's road works", "Q3 budget cut at the city: the road works wait until spring.", "News", 0),
    // A project named by an everyday word, written with a capital at a
    // sentence's start, and a word of its title.
    ("an agency's ad", "Rebrand your business: a new logo and expert design feedback.", "Inbox", 3),
    // A project's whole name in a heading's capitals.
    ("a job ad in a heading's capitals", "We're Hiring! Join Our Platform Team As A Senior Engineer.", "LinkedIn",
     1),
    // A person named, and one more word of their note for another reason.
    ("Jonas, about a meeting", "Jonas, can you start the meeting?", "Messages", 2),
    // A first name that is an everyday word, with a capital at a
    // sentence's start, and a word of the note.
    ("a grace period ending", "Grace period ending: your team plan expires on Friday. Update your card to keep "
        + "access.", "Inbox", 1),
    // A shop named like a first name, and a word of the note.
    ("a warehouse club's sale", "Sam's Club: free shipping on every order this weekend.", "Inbox", 7),
]
private let newsletter = """
Hello and welcome to the October edition of our community newsletter! It has been a busy month, and we \
have plenty to share. First, a big thank you to everyone who joined our open day last weekend. More than \
two hundred people came by to tour the new building, meet the volunteers and try the café's autumn menu. If \
you missed it, the photos are now up on our website, and the next open day is planned for the spring. Our \
evening classes start again on the first Monday of November. This term we offer watercolour painting, \
beginner Spanish, a photography course for phone cameras and, back by popular demand, the bread-baking \
workshop. Places are limited, so sign up early at the front desk or online. The library corner has a new \
shelf of donated books, mostly crime novels and travel guides; borrow one and bring another in return. We \
would also love your feedback on the new design of the opening-hours board: tell us at the desk or reply \
to this email. A reminder for parents: the youth football team trains on Tuesdays and Thursdays at five, \
and new players are always welcome. Bring water and shoes with good grip, as the field gets muddy in the \
rain. Our annual winter market takes place on the second Saturday of December. We are looking for stall \
holders selling crafts, preserves, candles and knitwear. Stalls are free for members and cost a small fee \
for everyone else, and all profits go to the community garden. Thank you for being part of this \
neighbourhood. See you soon, and stay warm!
"""

private let shippingNotice = """
Good news: your order is on its way! Order 48213-77 was handed to our delivery partner this morning and is \
expected within two to four working days. You will get a text message on the day of delivery with a \
one-hour window. If nobody is home, the driver will leave the parcel with a neighbour or at your nearest \
pickup point, and a card will tell you where to collect it. Parcels are kept at the pickup point for \
fourteen days before they come back to us. Your order contains one pair of running shoes, size 43, colour \
graphite; two pairs of sports socks; and one water bottle, 750 ml. The total of 1,249 kronor was charged \
to your card when the order was placed. You can follow your parcel at any time in the app or on our \
website with your order number and postcode. The delivery address cannot be changed once the parcel has \
left our warehouse. If something is wrong with your order, you have thirty days to return it free of \
charge: print the return label from your account, pack the items in their original box and drop it off at \
any pickup point. Refunds go to the original payment method within five working days of the return \
reaching our warehouse. Questions? Our customer service team is available every day from eight in the \
morning to eight in the evening, by chat or phone. Thank you for shopping with us, and enjoy your new gear!
"""

private let meetingReply = """
Hi everyone, thanks for the quick replies yesterday. To sum up where we landed: we keep the weekly sync on \
Wednesdays at ten, but cut it to thirty minutes and move the status updates into the shared document \
beforehand, so the meeting itself is for decisions and blockers only. Please add your notes by Tuesday \
evening. For the next two weeks I will be travelling, so Priya has kindly agreed to run the meeting and \
send out the minutes afterwards. If anything urgent comes up, message me directly and I will answer when I \
can. On the new tooling, nobody felt strongly either way, so we will try it for a month and review it at \
the end of November. I have opened a channel for questions and tips. Last thing: the room we usually book \
is being repainted next week, so we will meet in the small room on the second floor instead. It only fits \
eight people, so those who join remotely, please keep using the video link in the invite. Thanks again, \
and talk soon.
"""

private let maintenanceNotice = """
Scheduled maintenance: our online services will be unavailable on Sunday between one and five in the \
morning while we upgrade our servers. During this window you will not be able to log in, place orders or \
update your account details. Payments that are already scheduled will still go through as normal. We do \
maintenance at night to keep the disruption as small as possible, and we expect the work to finish ahead \
of time. If you try to use the service during the upgrade you will see a holding page; please try again \
later. After the upgrade you may be asked to sign in again on each of your devices. Your saved settings \
and history are not affected. We apologise for any inconvenience and thank you for your patience. For \
updates during the maintenance, follow our status page.
"""

private let retailResults = """
Quarterly results: the retailer said sales rose five percent in Q3. Budget brands did best, as shoppers \
traded down from premium labels, and the company plans to open twelve stores in the north next spring. \
Online orders grew faster than in-store sales for the first time, helped by free delivery on orders over \
five hundred kronor. The chief executive told analysts that prices on everyday goods would stay flat \
through the holidays, and that the cost savings programme announced in the spring was ahead of plan. \
The board proposed an unchanged dividend. Shares closed up two percent.
"""

private let swedishNewsletter = """
Hej alla grannar! Hösten är här och det har hänt mycket i föreningen sedan sist. Tack till alla som kom på \
städdagen i lördags, gården har aldrig sett så fin ut och korvarna tog slut på en timme. Nästa städdag blir \
i april. Styrelsen har beslutat att byta belysningen i trapphusen mot LED-lampor under november. Arbetet \
görs dagtid och elen kan vara avstängd en kortare stund. Tvättstugan får nya maskiner i december, och \
bokningen flyttas till appen samtidigt. Kom ihåg att cyklar som inte är märkta i cykelrummet tas bort \
efter den sista oktober. Märklappar finns i lådan vid entrén. Vi söker också fler som vill vara med i \
trädgårdsgruppen till våren, så hör av dig till styrelsen om du är intresserad. Varma hälsningar, \
styrelsen.
"""

private let longAboutTheBudget = """
Hi all, following up on Thursday's call. As agreed, the Q3 budget has to come down by ten percent before \
the offsite, and I would rather we choose the cuts ourselves than have them chosen for us. I have gone \
through the lines with finance. Travel and the conference stands are the obvious places to start, and the \
two contractor renewals in September can move to the next quarter without hurting the roadmap. That \
covers about seven of the ten percent. For the rest I need each of you to look at your own lines and send \
me one or two candidates by Monday, with a sentence on what we would lose. Please be concrete: a line \
item, an amount and the project it belongs to, rather than a general promise to spend less. Hardware \
refreshes, software licences nobody has opened since spring, and the catering for the customer day are \
all fair game, but the support rota and the security audit are not, and neither are salaries. I will put \
the revised plan together on Tuesday and share it with you before it goes to the board, so nobody is \
surprised. If you think a cut is a mistake, say so now rather than at the offsite; it is much easier to \
change the plan this week than to defend it in front of everyone. Thanks for taking this on with me. \
Best, Ada Lovelace
"""

// MARK: - The vaults

/// A note of made-up words for note `index`: letters only, so the word
/// breaker keeps them whole, and none in any text here.
private func filler(_ index: Int) -> StoredMemory {
    var letters = ""
    var value = index
    repeat {
        letters.append(Character(UnicodeScalar(UInt8(97 + value % 26))))
        value /= 26
    } while value > 0
    let first = "zq" + letters + "vok", second = "zq" + letters + "mir"
    return StoredMemory(id: UUID(), fileName: "2026-09-01 \(first) \(second).md", created: nil,
                        body: "Notes on \(first) and \(second).",
                        links: MemoryLinks(people: [first.capitalized], projects: [second.capitalized], topics: []))
}

private let fillers = (0 ..< 3_000).map(filler)

/// The vaults of `size` notes: below the twelve, every run of that many of
/// them; from twelve, all twelve, then made-up notes to `size`.
private func vaults(of size: Int) -> [[StoredMemory]] {
    if size < notes.count {
        return notes.indices.map { start in (0 ..< size).map { notes[(start + $0) % notes.count] } }
    }
    return [notes + fillers.prefix(size - notes.count)]
}

private let sizes = [1, 2, 3, 10, 30, 3_000]

/// What App picks for `text` under `window`.
private func picked(_ index: MemoryIndex, _ text: String, _ window: String?) -> [MemoryPick] {
    index.pick(for: MemoryQuery.text(selection: text, windowTitle: window, typed: ""))
}


// MARK: - The rule, on the texts

/// **Safety rule** (what is sent): a text about none of the notes picks
/// none, at every size — though most of them share function words, many
/// share two or more words of a note's title or topics, some a word of a
/// project's name, and some name one of a note's people and nothing more.
/// Mutations: no name needed; a topic or the title naming; a whole name
/// named by any word of it; a first name or a whole name written small
/// naming; the owner's first or whole name naming; one point enough; the
/// stop words emptied; words joined across a full stop, a comma or a line
/// break; a capital elsewhere naming a whole name; a last name naming;
/// capitals throughout read as a capital; a stop-word first name naming
/// wherever it has a capital, or with no comma asked for.
@Test(arguments: sizes)
func anEverydayTextPicksNoMemory(_ size: Int) {
    for vault in vaults(of: size) {
        let index = MemoryIndex(vault, ownName: owner)
        for probe in unrelated {
            let found = picked(index, probe.text, probe.window)
            #expect(found.isEmpty, "\(size) notes: \(probe.name) picked \(found.map(\.memory.title))")
        }
    }
}

/// A text about a note picks that note — and only it — at every size the
/// note is in. Mutations: three points wanted everywhere; a summary word
/// not counting; no first name naming, only whole names; a whole name never
/// naming; a whole name worth one; no genitive read; a stop-word first name
/// never naming; the greetings or the closings not read; a stop-word
/// person's whole name not naming.
@Test(arguments: sizes)
func aTextAboutANotePicksThatNote(_ size: Int) {
    var checked = 0
    for vault in vaults(of: size) {
        let index = MemoryIndex(vault, ownName: owner)
        for probe in related where vault.contains(where: { $0.id == notes[probe.note].id }) {
            checked += 1
            let found = picked(index, probe.text, probe.window).map(\.memory.title)
            #expect(found == [notes[probe.note].title], "\(size) notes: \(probe.text.prefix(40))… picked \(found)")
        }
    }
    #expect(checked >= related.count, "only \(checked) cases ran")
}

/// **Safety rule**: a note about no one and no project is never sent — not
/// even for a text about it, nor for its own title — since nothing in it can
/// tell its errand from everyone's. Mutation: no name needed.
@Test(arguments: sizes)
func aNoteAboutNoOneAndNoProjectIsNeverSent(_ size: Int) {
    let texts = aboutNoOne.map { ($0.text, $0.window) } + related.map { ($0.text, $0.window) }
        + notes.map { ($0.title, nil as String?) }
    for vault in vaults(of: size) {
        let index = MemoryIndex(vault, ownName: owner)
        for (text, window) in texts {
            let found = picked(index, text, window)
            #expect(!found.contains { $0.memory.links.people.isEmpty && $0.memory.links.projects.isEmpty },
                    "\(size) notes: \(text.prefix(40))… picked \(found.map(\.memory.title))")
        }
    }
}

/// Whether `text` names `memory` by the rule's letter — written apart from
/// `MemoryIndex`'s own reading, as patterns over the raw text, so a flaw in
/// one is not the other's (the review of fb8fbac found the old check
/// joining words across a full stop just as the index did): a first name of
/// one of its people — a word of their name but the last — with a capital,
/// and not in capitals throughout, or with an s after it; one that is no
/// content word only with a comma after it or a greeting or a closing
/// before it; or a whole name, a person's of two words or more or a
/// project's, its words in a row with nothing but spaces, hyphens and
/// apostrophes between them, and a capital among them. Never a word of the
/// owner's name. Looser than the rule where that is simpler — it is a floor
/// every pick must clear.
private func names(_ text: String, _ memory: StoredMemory) -> Bool {
    let text = text.replacingOccurrences(of: "\u{2019}", with: "'")
    let own = Set(MemoryIndex.words(owner))
    func matches(_ pattern: String, ignoringCase: Bool = false) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: ignoringCase ? [.caseInsensitive] : [])
        else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }
    let start = "(?<![\\p{L}\\p{N}])", end = "(?:'s|s)?(?![\\p{L}\\p{N}])"
    for person in memory.links.people {
        let words = MemoryIndex.words(person).filter { $0.count >= 2 }
        for word in words.count > 1 ? words.dropLast() : words[...] where !own.contains(word) {
            let written = NSRegularExpression.escapedPattern(for: word.prefix(1).uppercased() + word.dropFirst())
            if MemoryRelevance.isContent(word) {
                if !matches(start + written + end).isEmpty { return true }
            } else if !matches(start + written + "\\h*,").isEmpty
                || !matches("(?i:hi|hello|hey|dear|thanks|cheers|regards|best|hej|hejsan|hallå|tjena|tjenare|kära|bästa"
                    + "|tack|mvh|hälsningar)[\\s,]+" + written + "(?![\\p{L}\\p{N}])").isEmpty
            {
                return true
            }
        }
    }
    let wholes = memory.links.people.filter {
        let words = MemoryIndex.words($0).filter { $0.count >= 2 }
        return words.count >= 2 && own.isDisjoint(with: words)
    } + memory.links.projects
    for name in wholes {
        let words = MemoryIndex.words(name).map { NSRegularExpression.escapedPattern(for: $0) }
        let found = matches(start + words.joined(separator: "[\\h'-]+") + end, ignoringCase: true)
        if found.contains(where: { $0.contains(where: \.isUppercase) }) { return true }
    }
    return false
}

/// **Safety rule**, the invariant the rule gives: every note picked, the
/// linked fill-in too, is named by the text (`names`). Checked over every
/// text and vault here (the linked fill-in's own case is
/// `oneLinkedNoteFillsASlot`). Mutations: no name needed; a topic or the
/// title naming; the owner's first or whole name naming; a whole name named
/// by any word of it; a name written small naming; a last name naming;
/// words joined across a full stop, a comma or a line break; a capital
/// elsewhere naming a whole name; capitals throughout read as a capital; a
/// stop-word first name naming wherever it has a capital.
@Test(arguments: sizes)
func everyNoteSentIsNamedByTheText(_ size: Int) {
    let texts = unrelated.map { ($0.text, $0.window) } + related.map { ($0.text, $0.window) }
        + aboutNoOne.map { ($0.text, $0.window) } + cannotTell.map { ($0.text, $0.window) }
    for vault in vaults(of: size) {
        let index = MemoryIndex(vault, ownName: owner)
        for (text, window) in texts {
            let query = MemoryQuery.text(selection: text, windowTitle: window, typed: "")
            for pick in index.pick(for: query) {
                #expect(names(query, pick.memory), "\(size) notes: \(pick.memory.title) for \(text.prefix(40))…")
            }
        }
    }
}

/// The check above holds what it says: it finds the names the rule names
/// by, and not the ones it does not.
@Test func theNamingCheckReadsNamesAsTheRuleDoes() {
    let ada = notes[0], grace = notes[1], per = notes[11], grant = notes[9]
    #expect(names("Ada, the budget?", ada) && names("Adas budget", ada) && names("Is the Q3 budget cut?", ada))
    #expect(!names("ADA is up", ada) && !names("ada, the budget?", ada) && !names("Lovelace: the budget", ada))
    #expect(!names("Up in Q3. Budget airlines", ada) && !names("Up in Q3\nBudget airlines", ada))
    #expect(names("Grace Hopper", grace) && !names("Book with Hopper", grace))
    #expect(names("Per, avtalet?", per) && names("Hej Per!", per) && names("Mvh,\nPer", per))
    #expect(!names("Per den 1 januari", per) && !names("Fråga Per om", per))
    #expect(!names("Hi Alex", grant) && names("Hi Maria", grant))
}

/// What the rule gets wrong, held so it is known, not found: a project's
/// whole name or a person's name, written with a capital, names the note
/// whoever's it is and whatever the text is about — a city's Q3 budget, an
/// ad that opens with "Rebrand", a job ad in a heading's capitals, Jonas
/// asked about something else. Each picks its note, at every size it is in.
/// OWNER-CHECKS item 481 names them; a rule that gets them right changes
/// this test.
@Test(arguments: sizes)
func whatTheRuleCannotTell(_ size: Int) {
    for vault in vaults(of: size) {
        let index = MemoryIndex(vault, ownName: owner)
        for probe in cannotTell where vault.contains(where: { $0.id == notes[probe.note].id }) {
            let found = picked(index, probe.text, probe.window).map(\.memory.title)
            #expect(found == [notes[probe.note].title], "\(size) notes: \(probe.name) picked \(found)")
        }
    }
}

/// What is typed in Ask or Compose is a query too: a question about a note
/// picks it, an everyday one does not — and a name typed small names no
/// one.
@Test func whatIsTypedIsHeldToTheSameRule() {
    let index = MemoryIndex(notes, ownName: owner)
    let asked = index.pick(for: MemoryQuery.text(selection: "", windowTitle: nil,
                                                 typed: "What did Jonas quote for the kitchen?"))
    #expect(asked.map(\.memory.title) == ["Kitchen renovation quote"])
    let everyday = index.pick(for: MemoryQuery.text(selection: "", windowTitle: nil,
                                                    typed: "Write a short note to say I will be late today"))
    #expect(everyday.isEmpty, "picked \(everyday.map(\.memory.title))")
    let unnamed = index.pick(for: MemoryQuery.text(selection: "", windowTitle: nil,
                                                   typed: "What was the quote for the kitchen renovation?"))
    #expect(unnamed.isEmpty, "picked \(unnamed.map(\.memory.title))")
    let small = index.pick(for: MemoryQuery.text(selection: "", windowTitle: nil,
                                                 typed: "what did jonas quote for the kitchen?"))
    #expect(small.isEmpty, "picked \(small.map(\.memory.title))")
}

// MARK: - The rule's pieces

/// The thresholds are these values, and the boundary is where they say.
@Test func theThresholdsAreTheTestedValues() {
    #expect(MemoryRelevance.minimumCharacters == 3)
    #expect(MemoryRelevance.phrasePoints == 2)
    #expect(MemoryRelevance.minimumPoints == 2)
    #expect(MemoryRelevance.longQueryWords == 40)
    #expect(MemoryRelevance.longQueryPoints == 3)
    #expect(MemoryRelevance.pointsNeeded(contentWords: 0) == 2)
    #expect(MemoryRelevance.pointsNeeded(contentWords: 40) == 2)
    #expect(MemoryRelevance.pointsNeeded(contentWords: 41) == 3)
}

/// **Safety rule**: a stop word — English or Swedish — a word under three
/// letters, and a word that starts with a digit never count; a word of
/// three letters or more, or a letter with a digit, does. Mutations: the
/// stop words emptied; the floor at one character; numbers let in.
@Test func aContentWordIsNoStopWordAndHasThreeLetters() {
    for word in ["the", "will", "to", "send", "next", "week", "thanks", "i'll", "don't", "och", "att", "för",
                 "nästa", "vecka", "tack", "hej"]
    {
        #expect(!MemoryRelevance.isContent(word), "\(word) counts")
    }
    for word in ["ek", "is", "år", "2026", "14th", "10am", "3d"] {
        #expect(!MemoryRelevance.isContent(word), "\(word) counts")
    }
    for word in ["budget", "ada", "mål", "kontoret", "q3", "m9", "glint"] {
        #expect(MemoryRelevance.isContent(word), "\(word) does not count")
    }
    #expect(MemoryRelevance.contentWords(of: "Thanks, I'll send it to Ada next week.") == ["ada"])
}

/// A named word is a content word the text writes with a capital at least
/// once: at a sentence's start too, in any script with case, and a letter
/// with a digit when its letter is a capital — but not a word in capitals
/// throughout, as a ticker or a shouted heading writes any word.
@Test func aNamedWordIsWrittenWithACapital() {
    #expect(MemoryRelevance.namedWords(of: "Grace met ada, Åsa and Q3's team. The grace period ends.")
        == ["grace", "åsa", "q3"])
    #expect(MemoryRelevance.namedWords(of: "ÉLODIE, call Jonas\u{2019}s office") == ["jonas"])
    #expect(MemoryRelevance.namedWords(of: "Thanks, The End") == ["end"])
    #expect(MemoryIndex.tokens("ÉLODIE, Q3 IKEA's iPhone M9").map(\.capital)
        == [.throughout, .initial, .throughout, .small, .initial])
}

/// "Glint's" is "glint", with either apostrophe; "it's" is "it".
@Test func aPossessiveIsItsWord() {
    #expect(MemoryIndex.words("Glint's privacy") == ["glint", "privacy"])
    #expect(MemoryIndex.words("Glint\u{2019}s privacy") == ["glint", "privacy"])
    #expect(MemoryIndex.words("It's late") == ["it", "late"])
    #expect(MemoryIndex.tokens("Glint\u{2019}s privacy").map(\.capital) == [.initial, .small])
}

/// What stands between two words: only spaces, a hyphen or an apostrophe
/// join them; a full stop, a comma, a colon, a dash, a slash, a bracket, a
/// quote or a line break does not. Whether only spaces, commas and line
/// breaks stand between them, as after a greeting. And whether a comma
/// follows a word.
@Test func whatStandsBetweenTwoWordsIsRead() {
    let tokens = MemoryIndex.tokens("Hej Per, the Q3-budget. Budget\nTeam – “Acme” / O'Brien's rock 'n' roll")
    #expect(tokens.map(\.word) == ["hej", "per", "the", "q3", "budget", "budget", "team", "acme", "o'brien", "rock",
                                    "n", "roll"])
    #expect(tokens.map(\.joined) == [false, true, false, true, true, false, false, false, false, true, true, true])
    #expect(tokens.map(\.near) == [false, true, true, true, false, false, true, false, false, true, false, false])
    #expect(tokens.map(\.comma) == [false, true, false, false, false, false, false, false, false, false, false, false])
}

/// **Safety rule**: only a person or a project the text names makes a note
/// relevant — never a topic or the title, however many of their words it
/// shares — and the window's title can name them. Mutations: no name
/// needed; a topic or the title naming; a project never naming.
@Test func onlyAPersonOrAProjectTheTextNamesMakesANoteRelevant() {
    let index = MemoryIndex([notes[0]], ownName: owner) // Ada Lovelace; Q3 budget; Budget
    #expect(index.pick(for: "Budget: the cut, and the revised plan for the board.").isEmpty,
            "a topic, the title and the summary name no one")
    #expect(index.pick(for: "Ada, is the cut final?").map(\.memory.id) == [notes[0].id])
    #expect(index.pick(for: "Is the Q3 budget cut final?").map(\.memory.id) == [notes[0].id], "the project names")
    #expect(picked(index, "Is the cut final?", "Ada Lovelace").map(\.memory.id) == [notes[0].id])
    let glint = MemoryIndex([notes[7]], ownName: owner) // Sam Carter; Glint; Podcast
    #expect(glint.pick(for: "Questions about the privacy model for the podcast.").isEmpty)
    #expect(glint.pick(for: "Questions about Glint's privacy model.").map(\.memory.id) == [notes[7].id])
    #expect(glint.pick(for: "Podcast Interview Prep: Ten Questions").isEmpty, "the title, in capitals, names no one")
}

/// **Safety rule**: a project is named only by its whole name — a word of
/// it, "Budget" at a sentence's start or "Grant" in a heading, names
/// nothing, since a project's name is often everyday words. (A person is
/// named by a first name: `aLastNameAloneNamesNoOne`.) Mutation: a whole
/// name named by any word of it.
@Test func aProjectIsNamedOnlyByItsWholeName() {
    let budget = MemoryIndex([notes[0]], ownName: owner) // Q3 budget
    #expect(budget.pick(for: "Budget cut: the council will close two libraries.").isEmpty)
    #expect(budget.pick(for: "Q3 numbers: is the cut final?").isEmpty, "a word of a project's name is not it")
    #expect(budget.pick(for: "Q3 budget: is the cut final?").map(\.memory.id) == [notes[0].id])
    let grant = MemoryIndex([notes[9]], ownName: owner) // Maria Wallin; Nordlys grant
    #expect(grant.pick(for: "Grant Application Deadline Extended").isEmpty)
    #expect(grant.pick(for: "Nordlys Grant Application Deadline").map(\.memory.id) == [notes[9].id])
}

/// **Safety rule** (the review of fb8fbac, finding 1): a whole name is
/// found only within one clause — a full stop, a comma, a colon, a dash or
/// a line break between two of its words, or the join of the selection and
/// the window's title, breaks it; a hyphen does not — and it names only
/// where one of its words has a capital in that very place, not one
/// elsewhere in the text. A name's own punctuation is part of it.
/// Mutations: words joined across a break; a line break joining; a comma
/// joining; a capital elsewhere naming; a name's own punctuation dropped.
@Test func aNameIsFoundOnlyWithinOneClause() {
    let budget = MemoryIndex([notes[0]], ownName: owner) // Q3 budget
    #expect(budget.pick(for: "Sales rose in Q3. Budget airlines did best, ten percent up.").isEmpty)
    #expect(budget.pick(for: "Sales rose in Q3\nBudget airlines did best, ten percent up.").isEmpty)
    #expect(budget.pick(for: "Up in Q3, budget airlines did best, ten percent up.").isEmpty)
    #expect(budget.pick(for: "Budget news: is our q3 budget cut final?").isEmpty, "the capital is elsewhere")
    #expect(budget.pick(for: "The Q3-budget: is the cut final?").map(\.memory.id) == [notes[0].id], "a hyphen joins")
    let team = MemoryIndex([notes[1]], ownName: owner) // Platform team
    #expect(picked(team, "Thanks for joining the Platform", "Team settings – Acme").isEmpty)
    #expect(picked(team, "Our Platform team: the hiring freeze?", nil).map(\.memory.id) == [notes[1].id])
    let acme = note(20, "Acme invoice", "Acme, Inc. sent the invoice late.", projects: ["Acme, Inc."])
    let index = MemoryIndex([acme], ownName: owner)
    #expect(index.pick(for: "Is the invoice from Acme, Inc. paid?").map(\.memory.id) == [acme.id],
            "a name's own comma is part of it")
}

/// **Safety rule** (finding 2): a person is named by a first name — a word
/// of their name but the last — or by their whole name, never by the last
/// name alone: it is so often an app, a shop, a city or a word (Hopper,
/// Carter's, Lund). A one-word name is a first name. Mutation: a last name
/// naming.
@Test func aLastNameAloneNamesNoOne() {
    let grace = MemoryIndex([notes[1]], ownName: owner) // Grace Hopper
    #expect(grace.pick(for: "Book with Hopper and wait for the price to drop.").isEmpty)
    #expect(grace.pick(for: "Grace, should the roles wait?").map(\.memory.id) == [notes[1].id])
    #expect(grace.pick(for: "Grace Hopper says so.").map(\.memory.id) == [notes[1].id], "the whole name")
    let grant = MemoryIndex([notes[9]], ownName: owner) // Maria Wallin
    #expect(grant.pick(for: "Wallin: the application?").isEmpty)
    #expect(grant.pick(for: "Maria: the application?").map(\.memory.id) == [notes[9].id])
    let rent = note(21, "Hyran", "Anna-Karin vill höja hyran.", people: ["Anna-Karin Lund"])
    let index = MemoryIndex([rent], ownName: owner)
    #expect(index.pick(for: "Karin, hyran?").map(\.memory.id) == [rent.id], "each first name names her")
    #expect(index.pick(for: "Lund: hyran sänks!").isEmpty)
    let sam = MemoryIndex([note(22, "Sam's bike", "Sam lends the bike.", people: ["Sam"])], ownName: owner)
    #expect(sam.pick(for: "Sam, the bike?").count == 1, "a one-word name is a first name")
}

/// **Safety rule** (finding 2): a word in capitals throughout — a ticker, a
/// shouted heading — names only a name the note writes so, an acronym.
/// Mutations: capitals throughout read as a capital; never naming.
@Test func aWordInCapitalsThroughoutNamesOnlyANameWrittenSo() {
    let ada = MemoryIndex([notes[0]], ownName: owner) // Ada Lovelace
    #expect(ada.pick(for: "ADA is up ten percent.").isEmpty)
    #expect(ada.pick(for: "Ada: ten percent?").map(\.memory.id) == [notes[0].id])
    let kitchen = note(23, "IKEA kitchen order", "The IKEA kitchen ships in May.", projects: ["IKEA kitchen"])
    let index = MemoryIndex([kitchen], ownName: owner)
    #expect(index.pick(for: "IKEA kitchen: when?").map(\.memory.id) == [kitchen.id], "the note writes it so")
    #expect(index.pick(for: "Ikea kitchen: when?").map(\.memory.id) == [kitchen.id])
}

/// A Swedish genitive — the name and an s, no apostrophe — is the name,
/// a person's or a project's: "Karins", "Glints" (finding 3); a word that
/// is itself a name is never cut to another, and a word written small is
/// never read so — "Q3 budgets" is no Q3 budget. Mutations: no genitive
/// read; a name cut to another; a word written small read so.
@Test func aSwedishGenitiveIsItsName() {
    let karin = MemoryIndex([notes[5]], ownName: owner) // Karin Lund
    #expect(karin.pick(for: "Har du sett Karins svar om hyran?").map(\.memory.id) == [notes[5].id])
    #expect(karin.pick(for: "har du sett karins svar om hyran?").isEmpty, "written small")
    let glint = MemoryIndex([notes[7]], ownName: owner) // Glint
    #expect(glint.pick(for: "Glints integritet i podcast?").map(\.memory.id) == [notes[7].id])
    let jona = note(24, "Jona's bike", "Jona lends the bike on Sunday.", people: ["Jona Ek"])
    let both = MemoryIndex([notes[2], jona], ownName: owner) // Jonas Berg; Jona Ek
    #expect(both.pick(for: "Jonas, about the kitchen?").map(\.memory.id) == [notes[2].id])
    let budget = MemoryIndex([notes[0]], ownName: owner) // Q3 budget
    #expect(budget.pick(for: "Q3 budgets: every team sends one.").isEmpty, "a plural written small")
}

/// A first name that is a stop word or under three letters — Per, Bo —
/// names only where the text addresses them by it or signs with it: a
/// comma after it as it opens a clause ("Per, …", "Tack, Per, …", not "In
/// May, …"), or a greeting or a closing right before it, across nothing but
/// spaces, commas and line breaks ("Hej Per!", "Mvh Per", "Hälsningar,\nPer")
/// — and in their whole name ("Per Holm"); never as the word it also is
/// ("Per den 1 januari…", "Tack. Per den…", "Bo i…"). Inside a clause it
/// names no one ("Fråga Per om…"): given up (finding 3). Mutations: such a name naming
/// wherever it has a capital; never naming; the greeting not read; a
/// greeting read across a full stop; no comma asked for; the comma read
/// inside a clause; the closings not read; the whole name not naming.
@Test func aFirstNameThatIsAStopWordNamesOnlyWhenAddressed() {
    let per = MemoryIndex([notes[11]], ownName: owner) // Per Holm
    #expect(per.pick(for: "Per, har du skickat avtalet?").map(\.memory.id) == [notes[11].id])
    #expect(per.pick(for: "Tack, Per, för avtalet!").map(\.memory.id) == [notes[11].id])
    #expect(per.pick(for: "Hej Per! Hur går det med avtalet?").map(\.memory.id) == [notes[11].id])
    #expect(per.pick(for: "Utkastet till avtalet är klart.\nHälsningar,\nPer").map(\.memory.id) == [notes[11].id])
    #expect(per.pick(for: "Avtalet är klart. Mvh Per").map(\.memory.id) == [notes[11].id])
    #expect(picked(per, "Har leverantören svarat?", "Per Holm – Slack").map(\.memory.id) == [notes[11].id])
    #expect(per.pick(for: "Per den 1 januari gäller det nya avtalet.").isEmpty)
    #expect(per.pick(for: "Tack. Per den 1 januari gäller det nya avtalet.").isEmpty)
    #expect(per.pick(for: "Fråga Per om avtalet.").isEmpty, "given up")
    let may = note(26, "Offsite in June", "May is planning the offsite in June.", people: ["May Lind"])
    let index = MemoryIndex([may], ownName: owner)
    #expect(index.pick(for: "May, is the offsite still on?").map(\.memory.id) == [may.id])
    #expect(index.pick(for: "In May, the offsite moves.").isEmpty, "a comma after it, inside a clause")
    let boat = note(25, "Båten", "Bo säljer båten i vår.", people: ["Bo Ek"])
    let bo = MemoryIndex([boat], ownName: owner)
    #expect(bo.pick(for: "Bo, båten?").map(\.memory.id) == [boat.id])
    #expect(bo.pick(for: "Bo i båten i sommar?").isEmpty)
}

/// **Safety rule**: a name counts only written with a capital — "grace" in
/// "the grace period" names no one, "the platform team" no project, and a
/// capital on "Platform" elsewhere in the text does not lend it one.
/// Mutations: a first name written small naming; a whole name written small
/// naming; a capital elsewhere naming a whole name.
@Test func aNameWrittenSmallNamesNoOne() {
    let index = MemoryIndex([notes[1]], ownName: owner) // Grace Hopper; Platform team; Hiring
    #expect(index.pick(for: "The platform team extended the grace period for hiring.").isEmpty)
    #expect(index.pick(for: "Platform update: the platform team shipped hiring tools.").isEmpty,
            "a capital on another of its words, elsewhere")
    #expect(index.pick(for: "Grace, the platform team extended the hiring freeze.").map(\.memory.id)
        == [notes[1].id])
    #expect(index.pick(for: "Our Platform team extended the hiring freeze.").map(\.memory.id) == [notes[1].id])
}

/// **Safety rule**: the Mac user's own name names no one and is worth
/// nothing — every mail to him has it — whole or in part, though a note's
/// people list him — and his first name is left out even when it is a stop
/// word ("Per"). Mutations: his first name naming; his whole name naming
/// and a phrase; counting as a word; his stop-word first name kept.
@Test func theUsersOwnNameNamesNoOne() {
    let grant = notes[9] // Maria Wallin, Alex Morgan
    let mail = "Hi Alex, the technical plan is attached."
    #expect(MemoryIndex([grant]).pick(for: mail).map(\.memory.id) == [grant.id], "without his name, Alex names")
    let index = MemoryIndex([grant], ownName: owner)
    #expect(index.pick(for: mail).isEmpty)
    #expect(index.pick(for: "Alex Morgan: the technical plan.").isEmpty)
    #expect(index.pick(for: "Maria, the technical plan?").map(\.memory.id) == [grant.id])
    #expect(index.pick(for: "Maria, it is Alex.").isEmpty, "his name is a point")
    #expect(index.pick(for: "Maria Wallin, from Alex Morgan.").map(\.memory.id) == [grant.id],
            "her whole name is two points")
    #expect(index.pick(for: "Maria, from Alex Morgan.").isEmpty, "his whole name is two points")
    let per = MemoryIndex([notes[11]], ownName: "Per Holm")
    #expect(per.pick(for: "Hej Per, avtalet med leverantören?").isEmpty, "a first name that is a stop word too")
}

/// **Safety rule**: a link's whole name of two content words or more is
/// worth two points and its words are not counted again; one word of it,
/// or a name of one word, is worth one. So "Ada Lovelace" or "Nordlys
/// grant" alone picks its note from a short text but not from a long one,
/// where a third point is needed — and written small, it names no one.
/// Mutations: the phrase worth one; its words counted again as well.
@Test func aWholeLinkNameIsWorthTwoPoints() {
    let index = MemoryIndex([notes[0]], ownName: owner)
    #expect(index.pick(for: "A reply to Ada Lovelace.").map(\.memory.id) == [notes[0].id])
    #expect(index.pick(for: "A reply to Ada.").isEmpty, "one word of a name is one point")
    #expect(index.pick(for: "a reply to ada lovelace").isEmpty, "a name written small names no one")
    #expect(index.pick(for: shippingNotice + " Ada Lovelace").isEmpty, "a long text needs a third point")
    #expect(index.pick(for: shippingNotice + " Ada Lovelace, about the budget.").map(\.memory.id) == [notes[0].id])
    let grant = MemoryIndex([notes[9]], ownName: owner)
    #expect(grant.pick(for: "The Nordlys grant.").map(\.memory.id) == [notes[9].id])
    let orbit = MemoryIndex([notes[10]], ownName: owner) // Orbit; Beta
    #expect(orbit.pick(for: "A reply about Orbit.").isEmpty, "a name of one word is one point")
    #expect(orbit.pick(for: "Orbit, the testers?").map(\.memory.id) == [notes[10].id])
}

/// **Safety rule**: once a note is named, one more content word of it —
/// its title's, its summary's or a topic's — makes the second point.
/// Mutations: the summary's words not counting; the topics' not counting.
@Test func aSecondWordComesFromTheTitleTheSummaryOrATopic() {
    let index = MemoryIndex([notes[3]], ownName: owner) // Linnea Ek; Rebrand; Design
    #expect(index.pick(for: "Linnea, the logo?").map(\.memory.id) == [notes[3].id], "the title")
    #expect(index.pick(for: "Linnea, the wordmark?").map(\.memory.id) == [notes[3].id], "the summary")
    #expect(index.pick(for: "Linnea, the design?").map(\.memory.id) == [notes[3].id], "a topic")
    #expect(index.pick(for: "Linnea, lunch?").isEmpty)
}

/// **Safety rule**: a name and one more word pick a note from a short
/// text, not from a long one. Mutation: no extra point for a long text.
@Test func aLongTextNeedsAThirdPoint() {
    let index = MemoryIndex([notes[3]], ownName: owner) // Linnea Ek; Rebrand; Design
    #expect(index.pick(for: "Linnea, the logo?").map(\.memory.id) == [notes[3].id])
    #expect(index.pick(for: "Any feedback on the design?").isEmpty, "no one is named")
    #expect(index.pick(for: meetingReply + " Linnea liked the logo.").isEmpty)
    #expect(index.pick(for: meetingReply + " Linnea liked the darker logo.").map(\.memory.id) == [notes[3].id])
}

/// The long texts are long by the rule, the short ones short — so each
/// case above meets the threshold it is written for.
@Test func theLongTextsAreLong() {
    for text in [newsletter, shippingNotice, meetingReply, longAboutTheBudget] {
        #expect(text.count <= MemoryQuery.selectionPrefix, "\(text.count) characters")
        let count = MemoryRelevance.contentWords(of: text).count
        #expect(count > MemoryRelevance.longQueryWords, "\(count) content words: \(text.prefix(30))…")
    }
    for probe in related where probe.text != longAboutTheBudget {
        #expect(MemoryRelevance.contentWords(of: probe.text).count <= MemoryRelevance.longQueryWords)
    }
}
