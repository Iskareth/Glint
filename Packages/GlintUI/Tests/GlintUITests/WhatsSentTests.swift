//  WhatsSentTests.swift — the What's sent list: one plain sentence for each
//  thing a turn sends, and never a word of what it sends (THREAT-MODEL T12,
//  DESIGN decision 72).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

private func manifest(
    engine: EngineID = .claude,
    model: String = "sonnet",
    mode: Mode = .edit,
    appName: String = "Mail",
    windowTitle: String? = "Re: Q3 budget",
    characters: Int = 812,
    words: Int = 142,
    truncated: Bool = false,
    voice: String? = "Work email",
    memoryIDs: [String] = [],
    action: String? = nil,
    images: [SendManifest.ImageSummary] = [],
    earlier: SendManifest.EarlierSummary? = nil
) -> SendManifest {
    SendManifest(engine: engine, model: model, mode: mode, appName: appName, windowTitle: windowTitle,
                 selectionCharacters: characters, selectionWords: words, selectionWasTruncated: truncated,
                 skillNames: voice.map { [$0] } ?? [],
                 memoryIDs: memoryIDs, actionTitle: action,
                 hasTypedPrompt: true, images: images, earlier: earlier)
}

private func titles(_ manifest: SendManifest) -> [String] {
    WhatsSent.rows(manifest).map(\.title)
}

// MARK: - One sentence per thing sent

@Test func everyFieldOfAFullManifestIsOneSentence() {
    let full = manifest(
        action: "Polish",
        images: [.init(pixelWidth: 1_440, pixelHeight: 900, appName: "FL Studio", windowTitle: "beat.flp")],
        earlier: .init(title: "Q3 budget", included: 3, omitted: 2, characters: 9_000, shortened: .answer)
    )

    #expect(titles(full) == [
        "To Claude — sonnet",
        "From Mail — 'Re: Q3 budget'",
        "The selected text: 142 words",
        "Skill: 'Work email'",
        "Action: Polish",
        "A screenshot, 1440 × 900, of FL Studio — 'beat.flp'",
        "3 earlier turns, 2 left out · last turn shortened — 'Q3 budget'",
        "Never sent: your clipboard, other windows or notes.",
    ])
}

/// Below an answer a typed turn is a follow-up: it sends only the words and
/// any screenshot, into the conversation the engine holds, so the list says
/// that — where it goes, `Only what you type or draw, into the conversation`,
/// any screenshot, and what is never sent — and none of a first turn's source,
/// selection or voice rows, which it does not send again
/// (lane A2's review finding 3). Mutation: draw a follow-up as a first turn.
@Test func aFollowUpSaysItSendsOnlyTheWords() {
    let route = TurnRoute(engine: .chatgpt, model: "gpt-5.5", acceptsImages: true)
    var followUp = PromptBuilder.manifest(followUp: "", images: [], route: route, mode: .edit, appName: "Mail")
    #expect(titles(followUp) == [
        "To ChatGPT — gpt-5.5",
        "Only what you type or draw, into the conversation",
        "Never sent: your clipboard, other windows or notes.",
    ])
    followUp.images = [.init(pixelWidth: 1_440, pixelHeight: 900, appName: "FL Studio", windowTitle: "beat.flp")]
    #expect(titles(followUp) == [
        "To ChatGPT — gpt-5.5",
        "Only what you type or draw, into the conversation",
        "A screenshot, 1440 × 900, of FL Studio — 'beat.flp'",
        "Never sent: your clipboard, other windows or notes.",
    ])
    #expect(WhatsSent.rows(followUp).allSatisfy { !$0.isEnabled })
}

/// A follow-up's row names what a follow-up carries — what is typed or drawn
/// below the answer — and is true of every one: the list built before
/// anything is typed (`refreshDisclosure`, prompt `""`), a follow-up of words,
/// and one that sent a screenshot alone, after which no row may say words
/// went (stage-3 review finding 3). Mutations: the row back to `Your words,
/// …`; the row dropped when nothing was typed.
@Test func aFollowUpRowClaimsNoWordsThatWereNotSent() {
    let route = TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)
    let shot = SendManifest.ImageSummary(pixelWidth: 800, pixelHeight: 600, appName: "Preview", windowTitle: nil)
    var imageOnly = PromptBuilder.manifest(followUp: "", images: [], route: route, mode: .edit, appName: "Mail")
    imageOnly.images = [shot]
    var typed = PromptBuilder.manifest(followUp: "and in French?", images: [], route: route, mode: .edit,
                                       appName: "Mail")
    typed.images = [shot]
    #expect(!imageOnly.hasTypedPrompt && typed.hasTypedPrompt)

    #expect(titles(imageOnly) == titles(typed))
    #expect(!titles(imageOnly).contains { $0.localizedCaseInsensitiveContains("your words") },
            "\(titles(imageOnly))")
    #expect(titles(imageOnly).contains(Copy.Context.followUp))
}

/// What is not sent says so, rather than being left out: no selected text, no
/// voice. An engine with no model chosen names its own.
@Test func whatIsNotSentIsSaid() {
    let sparse = manifest(engine: .chatgpt, model: Request.engineDefaultModel, mode: .ask, appName: "Finder",
                          windowTitle: nil, characters: 0, words: 0, voice: nil)

    #expect(titles(sparse) == [
        "To ChatGPT — its default model",
        "From Finder",
        "No selected text",
        "No skills",
        "Never sent: your clipboard, other windows or notes.",
    ])
}

/// A cut selection says so after its count — not where it was cut, which ran
/// past the row's one line; the context line names the cap (stage-3 seam 5).
@Test func aCutSelectionSaysItWasCut() {
    #expect(titles(manifest(characters: 20_000, words: 3_100, truncated: true))[2]
        == "The selected text: 3,100 words · truncated")
    #expect(titles(manifest(characters: 20_000, words: 3_100, truncated: false))[2]
        == "The selected text: 3,100 words")
    // A script counted in characters: the count is the cap.
    #expect(titles(manifest(characters: 20_000, words: 40, truncated: true))[2]
        == "The selected text: 20,000 characters · truncated")
}

@Test func theSelectionIsCountedAsTheContextLineCountsIt() {
    #expect(titles(manifest(characters: 5, words: 1))[2] == "The selected text: 1 word")
    // Decision 48: under one word in ten characters is counted in characters.
    #expect(titles(manifest(characters: 300, words: 2))[2] == "The selected text: 300 characters")
}

/// D1 (M10a; THREAT-MODEL T12): no text around the selection is sent, so no
/// row speaks of it — not even to say there is none, which would read as a
/// setting. Replaces M5's `surroundingsAroundACaretSayTheCaret`. Mutation:
/// the Surroundings row re-added.
@Test func noRowSpeaksOfTextAroundTheSelection() {
    for mode in Mode.allCases {
        for row in titles(manifest(mode: mode)) {
            for word in ["surrounding", "before it", "after it", "the caret", "context"] {
                #expect(!row.localizedCaseInsensitiveContains(word), "\(mode): \(row)")
            }
        }
    }
    #expect(!WhatsSent.rows(manifest()).contains { $0.id == "surroundings" })
}

@Test func oneEarlierTurnAndNoneLeftOut() {
    let one = manifest(earlier: .init(title: "Draft", included: 1, omitted: 0, characters: 40, shortened: nil))
    #expect(titles(one).contains("1 earlier turn — 'Draft'"))
}

// MARK: - One line each (DESIGN §6.5)

/// Every What's sent row is one 22 pt line (DESIGN §6.5's in-panel list), so
/// a sentence wider than the row's title is cut at its tail — and three were:
/// `Never sent: …` at 387 pt, a truncated selection at 350 pt and an
/// earlier-turns row at 377 pt, against 310 pt (lane A2's seam request).
/// The fixed sentences fit at their widest counts; a row carrying a name of
/// the user's — a window, a voice, a conversation — puts it last, so a long
/// one is what is cut and the counts never are. Measured at `type.result`
/// on the row's own title width. Mutations: the old `Never sent` sentence;
/// the cap after a word count; the conversation's name before the counts.
@MainActor
@Test func everyRowFitsItsLineAndCutsOnlyAName() {
    let widest = [
        Copy.Context.route(engine: .chatgpt, model: Request.engineDefaultModel),
        titles(manifest(characters: 20_000, words: 10_000, truncated: true))[2],
        titles(manifest(characters: 20_000, words: 40, truncated: true))[2],
        Copy.Context.noSelectedText, Copy.Context.noSkills,
        Copy.Context.followUp, Copy.Context.neverSent,
        Copy.Context.earlier(turns: 99, conversation: "", omitted: 99, shortened: true),
    ]
    for sentence in widest {
        #expect(PopoverLayout.fitsPanelRow(sentence), "cut at its tail: \(sentence)")
    }
    // A name of the user's comes last, after every count.
    let earlier = Copy.Context.earlier(turns: 3, conversation: "Q3 budget", omitted: 2, shortened: true)
    #expect(earlier.hasSuffix("'Q3 budget'"), "\(earlier)")
    #expect(PopoverLayout.fitsPanelRow(String(earlier.dropLast("'Q3 budget'".count))))
    #expect(Copy.Context.source(app: "Mail", title: "Q3").hasSuffix("'Q3'"))
    #expect(Copy.Context.skills(["Work email", "Team"]).hasSuffix("'Work email', 'Team'"))
    // The measure is the row's: what overflowed it does.
    #expect(!PopoverLayout.fitsPanelRow("Never sent: other windows, your clipboard, anything you didn't draw."))
    #expect(PopoverLayout.panelRowTitleWidth > 300 && PopoverLayout.panelRowTitleWidth < 320)
}

/// M9's seam names the rows by what they will hold: `skills` where M5's
/// `voice` row was, then `memories` — drawn only when a turn carries a
/// memory, by count — before the action, so lane S and lane M each fill
/// their own row in place. Mutations: keep the row id `voice`; draw the
/// memories' row with none.
@Test func theRowsAreNamedForSkillsAndMemories() {
    #expect(WhatsSent.rows(manifest(action: "Polish")).map(\.id)
        == ["route", "source", "selection", "skills", "action", "never"])
    let remembered = WhatsSent.rows(manifest(memoryIDs: ["a", "b"], action: "Polish"))
    #expect(remembered.map(\.id)
        == ["route", "source", "selection", "skills", "memories", "action", "never"])
    #expect(remembered.first { $0.id == "memories" }?.title == "2 memories you saved, sent first")
    #expect(WhatsSent.rows(manifest(memoryIDs: ["a"])).first { $0.id == "memories" }?.title
        == "1 memory you saved, sent first")
    #expect(remembered.allSatisfy { !$0.isEnabled }, "a disclosure is not a choice")
}

/// The skills row names every skill the turn sends, in the order sent — the
/// order the first wins in — or says none (M9 lane S, PLAN §3.5). Mutations:
/// name only the first; sort the names.
@MainActor
@Test func theSkillsRowNamesEverySkillInOrder() {
    func row(_ names: [String]) -> String? {
        WhatsSent.rows(SendManifest(engine: .claude, model: "sonnet", mode: .edit, appName: "Mail", windowTitle: nil,
                                    selectionCharacters: 5, selectionWords: 1, selectionWasTruncated: false,
                                    skillNames: names, memoryIDs: [],
                                    actionTitle: nil, hasTypedPrompt: true, images: [], earlier: nil))
            .first { $0.id == "skills" }?.title
    }
    #expect(row([]) == "No skills")
    #expect(row(["Work email"]) == "Skill: 'Work email'")
    #expect(row(["Zeta", "Alpha", "Mid"]) == "Skills: 'Zeta', 'Alpha', 'Mid'")
    // The fixed part fits the row's line; the names after it are what the
    // line cuts.
    #expect(PopoverLayout.fitsPanelRow("Skills: "))
}

/// A memory is named by count only: neither its title nor a word of its
/// note reaches a row (T12; M9's seam). Mutation: name the memory's row by
/// the titles.
@Test func whatsSentNeverNamesAMemory() {
    let memory = MemoryRef(id: "0E3F5C2A-6B1D-4F7A-9C2E-1A2B3C4D5E6F", title: "MEMORY-TITLE-SECRET",
                           text: "MEMORY-NOTE-SECRET")
    let inputs = TurnInputs(mode: .edit, selection: Selection(
        text: "See you then.", range: nil, bounds: nil, isEditable: true, pid: 7, bundleID: "com.apple.mail",
        windowTitle: "Re: Q3 budget", boundsSource: .selectionBounds, strategyUsed: .axSelectedText
    ), context: PromptBuilder.Context(appName: "Mail"), typedPrompt: "Shorter", memories: [memory])
    let rows = WhatsSent.rows(PromptBuilder.manifest(inputs, route: TurnRoute(engine: .claude, model: "sonnet",
                                                                                acceptsImages: true)))
    #expect(rows.contains { $0.id == "memories" })
    for row in rows {
        for secret in ["MEMORY-TITLE-SECRET", "MEMORY-NOTE-SECRET", memory.id] {
            #expect(!row.title.contains(secret), "row \(row.id) names \(secret)")
        }
    }
}

/// The M8 review's BINDINGS-3: the list describes a typed prompt, so with
/// ChatGPT selected its route names ChatGPT — while a chip bound to a tool
/// sends the selection to Claude, whatever is selected. Such a chip says so
/// here too, by its title, before the line of what is never sent; a chip that
/// runs on the route's engine, or that only answers, adds nothing. Mutations:
/// the row dropped; every chip listed; the route's engine not compared.
@MainActor @Test func aChipBoundToAToolThatGoesElsewhereIsNamed() {
    let bound = ChipItem(id: "file", title: "File in Linear", engineName: "Claude", actLabel: "ENG triage")
    let pinned = ChipItem(id: "polish", title: "Polish", engineName: "Claude")
    let plain = ChipItem(id: "shorter", title: "Shorter")
    let here = ChipItem(id: "post", title: "Post to #eng", actLabel: "#eng")
    let chips = [plain, pinned, bound, here]

    let rows = WhatsSent.rows(manifest(engine: .chatgpt, model: Request.engineDefaultModel), chips: chips)
    #expect(rows.first?.title == Copy.Context.route(engine: .chatgpt, model: Request.engineDefaultModel))
    #expect(rows.suffix(2).map(\.title) == ["To Claude instead with the chip 'File in Linear'", Copy.Context.neverSent])
    #expect(rows.allSatisfy { !$0.isEnabled })
    #expect(rows.count == WhatsSent.rows(manifest(engine: .chatgpt, model: Request.engineDefaultModel)).count + 1)
    // On Claude's own route, as a usage-limit switch can leave it, "instead" says nothing.
    #expect(WhatsSent.rows(manifest(engine: .claude), chips: chips) == WhatsSent.rows(manifest(engine: .claude)))
    #expect(WhatsSent.list(manifest(engine: .chatgpt), chips: chips).rows
        == WhatsSent.rows(manifest(engine: .chatgpt), chips: chips))
    // The row's one line cuts the title, last, and no more.
    #expect(PopoverLayout.fitsPanelRow(Copy.Context.boundChip(title: "File in Linear", engine: "ChatGPT")))
    #expect(PopoverLayout.fitsPanelRow(String(Copy.Context.boundChip(title: "", engine: "ChatGPT").dropLast())))
}

@Test func whatsSentIsAListOfDisclosuresEndingWithWhatIsNever() {
    let rows = WhatsSent.rows(manifest(action: "Polish"))
    #expect(rows.allSatisfy { !$0.isEnabled && !$0.isDeletable && !$0.isChecked })
    #expect(Set(rows.map(\.id)).count == rows.count)
    #expect(rows.last?.title == Copy.Context.neverSent)
    #expect(WhatsSent.list(manifest()).kind == .whatsSent)
    #expect(WhatsSent.list(manifest()).rows == WhatsSent.rows(manifest()))
}

// MARK: - Never content

/// The rows come from the manifest, which `PromptBuilder` builds from the same
/// inputs as the request. Planted in every place a turn carries content —
/// the selection, the text around it, the typed prompt, the voice's guide,
/// the action's instruction, the earlier turns' text — none of it may appear
/// in a row; only names (the app, the title, the voice, the action, the
/// conversation) and counts do.
@Test func whatsSentNeverQuotesContent() throws {
    let planted = [
        "SELECTED-SECRET", "TYPED-SECRET", "GUIDE-SECRET",
        "INSTRUCTION-SECRET", "EARLIER-SELECTED", "EARLIER-ASKED", "EARLIER-ANSWERED",
    ]
    let selection = Selection(
        text: "Please review SELECTED-SECRET before Friday's numbers go out",
        range: NSRange(location: 40, length: 60), bounds: nil, isEditable: true, pid: 7,
        bundleID: "com.apple.mail", windowTitle: "Re: Q3 budget", boundsSource: .selectionBounds,
        strategyUsed: .axSelectedText
    )
    let earlier = try #require(ReplayBudget.plan([
        EarlierTurn(app: "Mail", mode: .edit, windowTitle: "Re: Q3 budget",
                    selection: "EARLIER-SELECTED text", asked: "EARLIER-ASKED question",
                    answered: "EARLIER-ANSWERED reply", outcome: .complete),
    ], title: "Q3 budget"))
    let voice = try Voice(id: #require(VoiceID("work")), name: "Work", summary: "summary",
                          guide: "GUIDE-SECRET: sign off as Alex", asksForTools: false)
    let inputs = TurnInputs(
        mode: .edit,
        selection: selection,
        context: PromptBuilder.Context(appName: "Mail", windowTitle: "Re: Q3 budget"),
        instruction: ActionInstruction(title: "Polish", text: "INSTRUCTION-SECRET: tighten the selection"),
        typedPrompt: "make it TYPED-SECRET shorter",
        earlier: earlier,
        skills: [voice],
        appHints: nil
    )
    let route = TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)
    // The request really does carry every one of them...
    let sent = PromptBuilder.request(inputs, route: route)
    for secret in planted {
        #expect((sent.user + sent.system).contains(secret), "the fixture lost \(secret)")
    }

    let rows = WhatsSent.rows(PromptBuilder.manifest(inputs, route: route))

    // ...and no row says any of it.
    for row in rows {
        let shown = [row.title, row.detail, row.status, row.pendingConfirmation].compactMap { $0 }.joined()
        for secret in planted {
            #expect(!shown.contains(secret), "row \(row.id) quotes \(secret)")
        }
    }
    // What it does say: names and counts.
    #expect(rows.map(\.title).contains("From Mail — 'Re: Q3 budget'"))
    #expect(rows.map(\.title).contains("Skill: 'Work'"))
    #expect(rows.map(\.title).contains("Action: Polish"))
}
