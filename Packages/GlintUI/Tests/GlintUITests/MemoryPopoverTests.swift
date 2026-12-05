//  MemoryPopoverTests.swift — memory in the popover: the card over Result,
//  the `Memory · n` control and its list, What's sent's rows, and the rules
//  `MemoryWiring` [App] runs (M9 lane M; DESIGN decisions 216–221;
//  THREAT-MODEL T12, T30, T36). What a turn sends and what ⏎ writes are
//  safety rules: mutation-tested.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

private let draft = MemoryDraft.Draft(
    title: "Q3 budget with Ada", note: "Ada wants Monday.",
    links: MemoryLinks(people: ["Ada Lovelace"], projects: [], topics: ["Hiring"])
)

@MainActor
private func answered(draft field: String = "") -> SessionModel {
    let model = PopoverFixtures.model(for: .result)
    model.promptText = field
    return model
}

private func stored(_ index: Int, links: MemoryLinks = .none, body: String = "Words.") -> StoredMemory {
    StoredMemory(id: UUID(), fileName: "2026-10-23 Note \(index).md", created: nil, body: body, links: links)
}

private func pick(_ memory: StoredMemory, linkedFrom: UUID? = nil) -> MemoryPick {
    MemoryPick(memory: memory, text: memory.body, shortened: false, linkedFrom: linkedFrom)
}

// MARK: - The card

/// The card's text is the field's: the draft goes in, the user's own draft
/// is set aside, and it comes back however the card goes.
@MainActor
@Test func theCardBorrowsTheFieldAndGivesItBack() {
    let model = answered(draft: "make it warmer")
    #expect(model.beginMemoryDraft(folderName: "Vault"))
    #expect(model.memoryCard?.phase == .drafting)
    #expect(model.promptText == "make it warmer", "nothing taken while drafting")
    model.showMemoryDraft(draft)
    #expect(model.memoryCard?.phase == .editing)
    #expect(model.promptText == "Q3 budget with Ada\nAda wants Monday.")
    #expect(model.placeholder == Copy.Memory.cardPlaceholder)
    model.promptText += " Two roles."
    #expect(model.closeMemoryCard())
    #expect(model.promptText == "make it warmer")
    #expect(model.memoryCard == nil)
}

@MainActor
@Test func aCardOpensOnlyOverAFinishedAnswerAndOneAtATime() {
    let prompt = PopoverFixtures.model(for: .prompt)
    #expect(!prompt.beginMemoryDraft(folderName: "Vault"))
    #expect(!prompt.showMemoryUnavailable(Copy.Memory.memoryOff, folderName: ""))
    let model = answered()
    #expect(model.beginMemoryDraft(folderName: "Vault"))
    #expect(!model.beginMemoryDraft(folderName: "Vault"))
    #expect(!model.showMemoryUnavailable(Copy.Memory.memoryOff, folderName: ""))
}

/// A draft that arrives after the card went is shown nowhere; a refused one
/// offers only "Write it yourself", which is the same card, empty.
@MainActor
@Test func aRefusedDraftOffersOnlyWritingItYourself() {
    let model = answered(draft: "keep me")
    model.beginMemoryDraft(folderName: "Vault")
    model.refuseMemoryDraft(Copy.Memory.refused(.shape))
    #expect(model.memoryCard?.phase == .refused(Copy.Memory.refused(.shape)))
    #expect(model.promptText == "keep me")
    model.showMemoryDraft(draft)
    #expect(model.memoryCard?.phase == .refused(Copy.Memory.refused(.shape)), "a late draft changes nothing")
    model.writeMemoryYourself()
    #expect(model.memoryCard?.phase == .editing)
    #expect(model.memoryCard?.links == MemoryLinks.none)
    #expect(model.promptText.isEmpty)
    model.closeMemoryCard()
    #expect(model.promptText == "keep me")
    let gone = answered()
    gone.showMemoryDraft(draft)
    #expect(gone.memoryCard == nil && gone.promptText.isEmpty)
}

/// A failed write keeps the card and its text, and says why — nothing is
/// retried.
@MainActor
@Test func aFailedWriteKeepsTheCardAndItsText() {
    let model = answered()
    model.beginMemoryDraft(folderName: "Vault")
    model.showMemoryDraft(draft)
    model.memorySaving()
    #expect(model.memoryCard?.phase == .saving)
    model.memoryProblem(Copy.Memory.writeFailed(.noSpace))
    #expect(model.memoryCard?.phase == .editing)
    #expect(model.memoryCard?.problem == Copy.Memory.writeFailed(.noSpace))
    #expect(model.promptText == MemoryCardText.compose(draft))
    model.memorySaved()
    #expect(model.memoryCard == nil)
}

/// A new turn, a recalled answer or a new session takes no card with it.
@MainActor
@Test func noCardOutlivesItsAnswer() {
    let model = answered(draft: "mine")
    model.beginMemoryDraft(folderName: "Vault")
    model.showMemoryDraft(draft)
    model.beginStreaming(sentPrompt: "warmer")
    #expect(model.memoryCard == nil && model.promptText == "mine")
    let recalled = answered()
    recalled.beginMemoryDraft(folderName: "Vault")
    recalled.beginRecalledResult(answer: "Old", sentPrompt: "Old", applicable: true)
    #expect(recalled.memoryCard == nil)
    let next = answered()
    next.beginMemoryDraft(folderName: "Vault")
    next.rememberOffer = .draft
    next.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: [], insertAvailable: true)
    #expect(next.memoryCard == nil && next.rememberOffer == .none)
}

/// The card's key context reaches the table only in Result.
@MainActor
@Test func theCardIsInTheKeyContextOnlyInResult() {
    let model = answered()
    model.beginMemoryDraft(folderName: "Vault")
    #expect(model.keyContext.memoryCard == .drafting)
    #expect(model.footerText == "esc Cancel")
    model.state = .streaming
    #expect(model.keyContext.memoryCard == nil)
}

/// What the card says, line by line — and the addresses in the note before
/// ⏎ writes it.
@MainActor
@Test func theCardSurfacesItsLinksAndAddresses() throws {
    let model = answered()
    model.beginMemoryDraft(folderName: "Vault")
    #expect(model.memoryCardLines == [.sentence(Copy.Memory.drafting)])
    model.showMemoryDraft(draft)
    let lines = try #require(model.memoryCardLines)
    #expect(lines.first == .heading(Copy.Memory.cardTitle, detail: "Saves to Vault/Glint"))
    #expect(lines.contains(.detail("People: Ada Lovelace · Topics: Hiring")))
    #expect(!lines.contains { if case .warning = $0 { true } else { false } })
    model.promptText += " See obsidian://open?vault=Work"
    #expect(model.memoryCardLines?.contains(.warning("Holds a link: obsidian://open?vault=Work")) == true)
}

// MARK: - The control and the list

@Test func theControlCountsAndTheListNamesEachMemory() {
    let first = stored(1, links: MemoryLinks(people: [], projects: ["Q3"], topics: []))
    let picks = [pick(first), pick(stored(2), linkedFrom: first.id)]
    #expect(MemoryRules.control(for: []) == nil)
    let control = MemoryRules.control(for: picks)
    #expect(control?.count == 2)
    // M10a's memory icon names each note in its list, by the id the manifest
    // names it by (`SendDisclosure.memoryNotes`).
    #expect(control?.notes.map(\.title) == ["Note 1", "Note 2"])
    #expect(control?.notes.map(\.id) == picks.map(\.id.uuidString))
    #expect(Copy.Memory.control(count: 2) == "Memory · 2")
    let list = MemoryRules.list(picks)
    #expect(list.kind == .memories)
    #expect(list.rows.map(\.title) == ["Note 1", "Note 2"])
    #expect(list.rows.allSatisfy { $0.isChecked && $0.isDeletable })
    #expect(list.rows[1].detail == "linked from 'Note 1'")
    #expect(list.rows.map(\.id) == picks.map(\.id.uuidString))
}

/// A dropped memory is gone, and nothing takes its place; typing in Ask
/// picks again only while nothing is shown or dropped.
@Test func aDroppedMemoryIsNeverReplaced() {
    let picks = [pick(stored(1)), pick(stored(2))]
    let kept = MemoryRules.dropping(picks[0].id.uuidString, from: picks)
    #expect(kept == [picks[1]])
    #expect(MemoryRules.requeriesWhileTyping(shown: [], dropped: [], hasSelection: false))
    #expect(!MemoryRules.requeriesWhileTyping(shown: kept, dropped: [], hasSelection: false))
    #expect(!MemoryRules.requeriesWhileTyping(shown: [], dropped: [picks[0].id], hasSelection: false))
    #expect(!MemoryRules.requeriesWhileTyping(shown: [], dropped: [], hasSelection: true))
}

/// First turn only: what is shown goes while nothing has been sent, and
/// nothing goes from any other state.
@Test func onlyTheFirstTurnCarriesMemories() {
    let picks = [pick(stored(1)), pick(stored(2))]
    #expect(MemoryRules.firstTurnMemories(picks, state: .prompt).map(\.id) == picks.map(\.id.uuidString))
    for state in [PopoverState.streaming, .result, .error, .engineMissing, .notice] {
        #expect(MemoryRules.firstTurnMemories(picks, state: state).isEmpty, "\(state)")
    }
}

/// A repeat sends again only what is still usable at the press.
@Test func aRepeatRechecksMemoryAtThePress() {
    let picks = [pick(stored(1)), pick(stored(2))]
    let refs = picks.map(\.ref)
    let usable = Set([picks[1].id])
    #expect(MemoryRules.stillSendable(refs, memoryOn: true, folderReady: true, isUsable: usable.contains)
        == [refs[1]], "a memory forgotten since does not go again")
    #expect(MemoryRules.stillSendable(refs, memoryOn: false, folderReady: true, isUsable: { _ in true }).isEmpty)
    #expect(MemoryRules.stillSendable(refs, memoryOn: true, folderReady: false, isUsable: { _ in true }).isEmpty)
}

@Test func commandSIsOfferedWhileTheConversationIsHeld() {
    #expect(MemoryRules.offer(conversationHeld: true, recalled: false, memoryOn: true, folderReady: true) == .draft)
    #expect(MemoryRules.offer(conversationHeld: true, recalled: false, memoryOn: false, folderReady: true)
        == .unavailable)
    #expect(MemoryRules.offer(conversationHeld: true, recalled: false, memoryOn: true, folderReady: false)
        == .unavailable)
    #expect(MemoryRules.offer(conversationHeld: false, recalled: false, memoryOn: true, folderReady: true) == .none)
    #expect(MemoryRules.offer(conversationHeld: true, recalled: true, memoryOn: true, folderReady: true) == .none)
    #expect(MemoryRules.unavailableSentence(memoryOn: false) == Copy.Memory.memoryOff)
    #expect(MemoryRules.unavailableSentence(memoryOn: true) == Copy.Memory.folderNotReady)
}

@Test func aModelsReplyBecomesACardOrASentence() throws {
    let reply = "TITLE: Q3\nNOTE: Ada wants Monday.\nPEOPLE: none\nPROJECTS: none\nTOPICS: none"
    #expect(try MemoryRules.card(for: reply).get().title == "Q3")
    #expect(MemoryRules.card(for: "Sure!") == .failure(MemoryDraftRefused(sentence: Copy.Memory.refused(.shape))))
}

// MARK: - What's sent (T12)

private func manifest(memoryIDs: [String]) -> SendManifest {
    SendManifest(engine: .claude, model: "sonnet", mode: .edit, appName: "Mail", windowTitle: "Re: Q3",
                 selectionCharacters: 12, selectionWords: 3, selectionWasTruncated: false, skillNames: [], memoryIDs: memoryIDs, actionTitle: nil, hasTypedPrompt: true,
                 images: [], earlier: nil)
}

/// Memories are counted, never named, and the never-sent row is still last —
/// and still true — with memories in the turn.
@Test func whatsSentCountsMemoriesAndStillEndsWithWhatIsNeverSent() {
    let rows = WhatsSent.rows(manifest(memoryIDs: ["A", "B"]))
    #expect(rows.first { $0.id == "memories" }?.title == "2 memories you saved, sent first")
    #expect(rows.last?.id == "never")
    #expect(rows.last?.title == Copy.Context.neverSent)
    #expect(!rows.contains { $0.title.contains("A") && $0.id == "memories" && $0.title.contains("'") })
    #expect(WhatsSent.rows(manifest(memoryIDs: ["A"])).first { $0.id == "memories" }?.title
        == "1 memory you saved, sent first")
}

@Test func whatsSentSaysWhyNoMemoryWent() {
    let none = WhatsSent.rows(manifest(memoryIDs: []), memory: .noneRelevant)
    #expect(none.first { $0.id == "memories" }?.title == Copy.Memory.noneRelevant)
    let missing = WhatsSent.rows(manifest(memoryIDs: []),
                                 memory: MemoryRules.disclosure(memoryOn: true, folder: .missing(path: "/x")))
    #expect(missing.first { $0.id == "memories" }?.title == "No memories: the folder isn't there")
    #expect(WhatsSent.rows(manifest(memoryIDs: [])).allSatisfy { $0.id != "memories" })
    #expect(MemoryRules.disclosure(memoryOn: false, folder: .ready(path: "/x", sync: .notDetected)) == nil)
    #expect(MemoryRules.disclosure(memoryOn: true, folder: .ready(path: "/x", sync: .notDetected)) == .noneRelevant)
    // A ready folder whose read failed says so, not "nothing relevant".
    #expect(MemoryRules.disclosure(memoryOn: true, folder: .ready(path: "/x", sync: .notDetected), readFailed: true)
        == .notSent(Copy.Memory.notRead))
    // The count wins over a disclosure: a turn that carries memories says so.
    let both = WhatsSent.rows(manifest(memoryIDs: ["A"]), memory: .noneRelevant)
    #expect(both.first { $0.id == "memories" }?.title == "1 memory you saved, sent first")
}

/// Every memory sentence What's sent can show fits its one line.
@MainActor
@Test func everyMemorySentenceFitsItsRow() {
    let sentences = [Copy.Memory.sent(1), Copy.Memory.sent(3), Copy.Memory.noneRelevant, Copy.Memory.notRead,
                     Copy.Context.neverSent]
        + [MemoryFolderState.missing(path: "/x"), .notConnected(path: "/x"), .refused(path: "/x", .symlink)]
        .compactMap(Copy.Memory.notSent)
    for sentence in sentences {
        #expect(PopoverLayout.fitsPanelRow(sentence), "cut at its tail: \(sentence)")
    }
}

// MARK: - The pane

@MainActor
@Test func thePaneAlwaysSaysWhereMemoriesMayGo() {
    let state = MemoryPaneState()
    #expect(!state.canToggle)
    #expect(state.folderSentence == Copy.Memory.Pane.mayLeave)
    #expect(state.folderDetail == Copy.Memory.Pane.noFolder)
    state.folder = .ready(path: "/Users/x/Vault", sync: .notDetected)
    #expect(state.canToggle && state.folderSentence == Copy.Memory.Pane.mayLeave)
    state.folder = .ready(path: "/Users/x/Vault", sync: .detected)
    #expect(state.folderSentence == Copy.Memory.Pane.syncs)
    state.folder = .refused(path: "/Users/x/.claude", .insideToolConfiguration)
    #expect(state.folderSentence == Copy.Memory.Pane.refused(.insideToolConfiguration))
}

// MARK: - The router

/// ⏎ on the card hands on exactly what the field holds — the card's text —
/// and Esc drops the card; neither applies the answer.
@MainActor
@Test func theRouterSavesWhatTheFieldHolds() {
    let model = answered(draft: "mine")
    var saved: [String] = []
    var dropped = 0
    var applied = 0
    model.callbacks = PopoverCallbacks(primaryAction: { applied += 1 }, saveMemory: { saved.append($0) },
                                       dropMemoryCard: { dropped += 1 })
    let router = PopoverKeyRouter(model: model)
    model.beginMemoryDraft(folderName: "Vault")
    model.showMemoryDraft(draft)
    model.promptText += " Two roles."
    #expect(router.handleFromField(KeyChord(.enterOrReturn)))
    #expect(saved == ["Q3 budget with Ada\nAda wants Monday. Two roles."])
    #expect(router.handleFromField(KeyChord(.escape)))
    #expect(dropped == 1 && applied == 0)
}

/// The notes' list opens only in Prompt: memories go with the first turn.
/// M10a: the `Memory · n` control went with the context line; its list now
/// opens from the memory icon (`openMemoriesList`), whose stop follows the
/// manifest (`SendDisclosureTests`), and the control itself is no stop.
@MainActor
@Test func theMemoryControlIsDrawnOnlyBeforeTheFirstTurn() {
    let notes = PanelList(kind: .memories, rows: [PanelRow(id: "a", title: "Q3 budget with Ada")])
    let prompt = PopoverFixtures.model(for: .promptMemory)
    #expect(prompt.memoryControl != nil && !prompt.focusOrder.contains(.memory))
    prompt.openMemoriesList(notes)
    #expect(prompt.showsList && prompt.list?.kind == .memories)
    let result = answered()
    result.memoryControl = MemoryControlState(count: 2)
    result.openMemoriesList(notes)
    #expect(result.list == nil && !result.focusOrder.contains(.memory))
}
