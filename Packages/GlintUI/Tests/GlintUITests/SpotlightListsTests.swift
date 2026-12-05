//  SpotlightListsTests.swift — the lists behind the icons (M10a lane P2;
//  DESIGN decisions 320–322; THREAT-MODEL T12, T17, T33).
//
//  The context line's jobs moved here, and their assertions with them:
//
//    · principle 5 — what a typed ⏎ sends is always visible up to ⏎ — is
//      the model & effort list's first line now, checked **against the
//      request** the way What's sent is (`manifestMatchesEnvelopeAndInputs`
//      [Core]): the counts, the app and the window read back out of the
//      envelope, never from the inputs alone;
//    · the skills control's switches are the list's Skills section;
//    · the memory guard (T33): every note going along is named in its list,
//      and a dropped one is never in the envelope;
//    · the pins (T17): nothing in past conversations pins.
//
//  The first line and the memory drop are privacy rules: mutation-tested
//  (`docs/OWNER-CHECKS.md` 615 lists the kills).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

// MARK: - Fixtures

private func selection(_ text: String, title: String? = "Re: Q3 budget", truncated: Bool = false) -> Selection {
    Selection(text: text, range: nil, bounds: nil, isEditable: true, pid: 1, bundleID: "com.apple.mail",
              windowTitle: title, boundsSource: .selectionBounds, strategyUsed: .axSelectedText,
              wasTruncated: truncated)
}

private let route = TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)

/// The `<selection>` frame's body as the request carries it, without the
/// zero-width spaces that disarm planted tags.
private func sentSelection(in user: String) -> String? {
    guard let open = user.range(of: "<selection>\n"),
          let close = user.range(of: "\n</selection>", range: open.upperBound ..< user.endIndex)
    else { return nil }
    return String(user[open.upperBound ..< close.lowerBound]).replacingOccurrences(of: "\u{200B}", with: "")
}

/// An attribute of the request's `<context …>` element, unescaped.
private func contextAttribute(_ name: String, in user: String) -> String? {
    guard let start = user.range(of: "<context "),
          let end = user[start.upperBound...].firstIndex(of: ">") else { return nil }
    let element = user[start.lowerBound ..< end]
    guard let found = element.range(of: " \(name)=\"") else { return nil }
    let rest = element[found.upperBound...]
    guard let quote = rest.firstIndex(of: "\"") else { return nil }
    return rest[..<quote]
        .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&lt;", with: "<")
        .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&amp;", with: "&")
}

/// The first line for `inputs`, as the list draws it at ⏎ — the seam's
/// `SendDisclosure` of the same manifest the request is built from, as
/// `SessionModel.sendDisclosure` makes it — and the request itself.
private func lineAndRequest(_ inputs: TurnInputs) -> (line: String, user: String) {
    let disclosure = SendDisclosure.of(SendSummary.of(PromptBuilder.manifest(inputs, route: route)))
    let list = ModelEffortList.list(.init(disclosure: disclosure, models: [], checkedModel: nil, effort: .low,
                                          skills: nil))
    #expect(list.title == disclosure.firstLine, "the list draws the disclosure's first line, nothing of its own")
    return (list.title ?? "", PromptBuilder.request(inputs, route: route).user)
}

// MARK: - The first line: what will be sent (principle 5, T12)

/// The model & effort list draws `SendDisclosure.firstLine` (the seam's
/// value; `SendDisclosureTests` is its as-drawn-at-⏎ oracle). These are lane
/// P2's assertions on it, kept against that one implementation.
@Suite("The model & effort list's first line")
struct SendLineTests {
    /// Over the cap: the line counts what the envelope carries, names the
    /// app and the window the envelope names, and says `truncated`.
    /// Mutations: count what was selected (`selectionWords` of the input);
    /// drop the window; drop ` · truncated`; take the app from the inputs'
    /// selection rather than the context.
    @Test func theFirstLineSaysWhatTheEnvelopeCarries() throws {
        let selected = String(repeating: "one ", count: 5_100)
        let inputs = TurnInputs(mode: .edit, selection: selection(selected),
                                context: .init(appName: "Mail", windowTitle: "Re: Q3 budget"), typedPrompt: "shorter")
        let (line, user) = lineAndRequest(inputs)
        let sent = try #require(sentSelection(in: user))
        let words = SendManifest.words(in: sent)
        #expect(words == 5_000, "the cap cut it")
        #expect(line.hasPrefix(Copy.ModelEffort.sourceCount(.init(words: words, characters: sent.count,
                                                                   truncated: true, appName: "Mail",
                                                                   windowTitle: nil)) + " from "))
        #expect(line.contains("5,000 words"))
        #expect(line.contains(" from " + (try #require(contextAttribute("app", in: user)))))
        #expect(line.contains("'" + (try #require(contextAttribute("title", in: user))) + "'"))
        #expect(line.hasSuffix(Copy.separator + "truncated"))
        #expect(line == "5,000 words from Mail — 'Re: Q3 budget' · truncated")
    }

    /// Under the cap: no `truncated`; no window title, none named.
    @Test func aWholeSelectionIsNotTruncatedAndAMissingTitleIsNotInvented() throws {
        let inputs = TurnInputs(mode: .edit, selection: selection("See you at ten.", title: nil),
                                context: .init(appName: "Notes", windowTitle: ""), typedPrompt: "warmer")
        let (line, user) = lineAndRequest(inputs)
        #expect(contextAttribute("title", in: user) == nil)
        #expect(line == "4 words from Notes")
        #expect(!line.contains("truncated"))
    }

    /// Where a word count would say nothing — one long run with no word
    /// breaks — the line counts characters, as the envelope's frame has
    /// them (decision 48); whichever it counts, it is the frame's count.
    @Test func whereWordsMeanNothingItCountsCharacters() throws {
        for text in [String(repeating: "x", count: 200), String(repeating: "日本語の文章です", count: 20)] {
            let inputs = TurnInputs(mode: .read, selection: selection(text, title: nil),
                                    context: .init(appName: "Pages", windowTitle: ""), typedPrompt: "explain")
            let (line, user) = lineAndRequest(inputs)
            let sent = try #require(sentSelection(in: user))
            let words = SendManifest.words(in: sent)
            let expected = words * 10 < sent.count ? "\(SelectionSummary.formatted(sent.count)) characters"
                : words == 1 ? "1 word" : "\(SelectionSummary.formatted(words)) words"
            #expect(line == expected + " from Pages")
        }
        let (line, _) = lineAndRequest(TurnInputs(mode: .read, selection: selection(String(repeating: "x", count: 200),
                                                                                     title: nil),
                                                  context: .init(appName: "Pages", windowTitle: ""), typedPrompt: "x"))
        #expect(line == "200 characters from Pages")
    }

    /// Nothing selected: the envelope carries no selection, and the line
    /// says only what it does carry — the app's name (and the window's
    /// title, when there is one), which go with every first turn (the
    /// seam's finding 1; THREAT-MODEL A2) — never that only the typed words
    /// go. A follow-up says only the reply goes — its request opens with the
    /// follow-up line and carries no selection frame. With no turn to
    /// describe, the line says nothing goes before ⏎.
    @Test func nothingSelectedAndAReplySaySo() throws {
        let inputs = TurnInputs(mode: .ask, selection: selection("", title: nil),
                                context: .init(appName: "Finder", windowTitle: ""), typedPrompt: "What is a monad?")
        let (line, user) = lineAndRequest(inputs)
        #expect(sentSelection(in: user) == nil || sentSelection(in: user) == "")
        #expect(line == "From " + (try #require(contextAttribute("app", in: user))))
        #expect(line == "From Finder")
        #expect(!line.contains("words") && !line.contains("characters"), "nothing selected counts nothing")

        let followUp = PromptBuilder.manifest(followUp: "", images: [], route: route, mode: .edit, appName: "Mail")
        let summary = SendSummary.of(followUp)
        #expect(summary.isFollowUp)
        #expect(SendDisclosure.of(summary).firstLine == Copy.ModelEffort.followUpFirstLine(screenshots: 0))
        #expect(SendDisclosure.of(summary).firstLine == "Only your reply goes")
        #expect(sentSelection(in: PromptBuilder.followUp(prompt: "and shorter").user) == nil)
        #expect(ModelEffortList.firstLine(nil) == Copy.ModelEffort.noTurnYet)
        let empty = ModelEffortList.list(.init(disclosure: nil, models: [], checkedModel: nil, effort: .low,
                                               skills: nil))
        #expect(empty.title == Copy.ModelEffort.noTurnYet)
    }

    /// VoiceOver hears the window and the cap in words: the list's header
    /// label is the disclosure's `firstLineLabel`.
    @Test func theSpokenLineNamesTheWindowAndTheCap() {
        let source = SendSummary.Source(words: 5_000, characters: 20_000, truncated: true, appName: "Mail",
                                        windowTitle: "Re: Q3 budget")
        let summary = SendSummary(source: source, memoryIDs: [], screenshots: [], continues: nil, isFollowUp: false)
        let spoken = ModelEffortList.firstLineLabel(SendDisclosure.of(summary))
        #expect(spoken == SendDisclosure.of(summary).firstLineLabel)
        #expect(spoken.contains("Re: Q3 budget"), "the window, said")
        #expect(spoken.contains("truncated at 20,000 characters"), "the cap, in words")
        #expect(spoken
            == "Sending 5,000 words from Mail, and the window's title, 'Re: Q3 budget', truncated at 20,000 characters")
        #expect(ModelEffortList.firstLineLabel(nil) == Copy.ModelEffort.noTurnYet)
    }

    /// The line is counts and names only: never a word of the selection.
    @Test func theLineNeverQuotesTheSelection() {
        let inputs = TurnInputs(mode: .edit, selection: selection("Confidential merger terms", title: nil),
                                context: .init(appName: "Mail", windowTitle: ""), typedPrompt: "x")
        let (line, _) = lineAndRequest(inputs)
        for word in ["Confidential", "merger", "terms"] { #expect(!line.contains(word)) }
    }
}

// MARK: - Model, effort, skills

private let models = [
    ModelInfo(id: "sonnet", displayName: "Sonnet", isDefault: true),
    ModelInfo(id: "opus", displayName: "Opus", isDefault: false),
]

private func skill(_ id: String, _ name: String) -> Voice {
    Voice(id: VoiceID(id)!, name: name, summary: "", guide: "Write plainly.", asksForTools: false)
}

private func skills(on: [String]) -> SkillSelection {
    let catalog = VoiceCatalog(voices: [skill("work-email", "Work email"), skill("plain", "Plain words")])
    return SkillSelection(catalog: catalog, enabledIDs: on.compactMap(VoiceID.init))
}

@Suite("The model & effort list")
struct ModelEffortListTests {
    @Test func itListsModelEffortSkillsThenWhatsSent() {
        let list = ModelEffortList.list(.init(disclosure: nil, models: models, checkedModel: "opus", effort: .medium,
                                              skills: skills(on: ["plain"])))
        #expect(list.kind == .modelEffort)
        #expect(list.groupLabels.map(\.label) == [Copy.ModelEffort.modelSection, Copy.ModelEffort.effortSection,
                                                  Copy.ModelEffort.skillsSection])
        #expect(list.rows.filter { $0.group == Copy.ModelEffort.modelSection }.map(\.title) == ["Sonnet", "Opus"])
        #expect(list.rows.first { $0.isChecked }?.title == "Opus", "the keyboard starts on the checked model")
        #expect(list.focusedRow?.title == "Opus")
        let efforts = list.rows.filter { $0.id.hasPrefix("effort:") }
        #expect(efforts.map(\.title) == ["Low", "Medium", "High"])
        #expect(efforts.map(\.detail) == ["Default", Copy.ModelEffort.usesMore, Copy.ModelEffort.usesMore])
        #expect(efforts.filter(\.isChecked).map(\.title) == ["Medium"])
        // The two sentences every change is read with, as rows nothing picks.
        let sentences = list.rows.filter { !$0.isEnabled }.map(\.title)
        #expect(sentences.contains(Copy.ModelEffort.appliesNext))
        #expect(sentences.contains(Copy.ModelEffort.actsFixed))
        // Skills by name, the one on checked.
        let skillRows = list.rows.filter { $0.group == Copy.ModelEffort.skillsSection }
        #expect(skillRows.map(\.title) == ["Plain words", "Work email"])
        #expect(skillRows.filter(\.isChecked).map(\.title) == ["Plain words"])
        // What's sent last, with its key, after a rule.
        #expect(list.rows.last?.title == Copy.ModelEffort.whatsSent)
        #expect(list.rows.last?.hint == "⌘I")
        #expect(SpotlightListLayout.startsFooter(list, at: list.rows.count - 1))
    }

    /// One model: no choice to make, no Model section (as `Engine ▸ Model`).
    /// No skills: no Skills section.
    @Test func sectionsWithNothingToChooseAreLeftOut() {
        let list = ModelEffortList.list(.init(disclosure: nil, models: [models[0]], checkedModel: "sonnet", effort: .low,
                                              skills: nil))
        #expect(list.groupLabels.map(\.label) == [Copy.ModelEffort.effortSection])
        #expect(list.focusedRow?.title == "Low")
    }

    /// A row's id says what it does, and no id can pass for another's: a
    /// model named `whats-sent` is a model, an unoffered effort nothing.
    @Test func eachRowSaysWhatPickingItDoes() {
        #expect(ModelEffortList.pick(rowID: ModelEffortList.modelRowID("opus")) == .model("opus"))
        #expect(ModelEffortList.pick(rowID: ModelEffortList.modelRowID("whats-sent")) == .model("whats-sent"))
        #expect(ModelEffortList.pick(rowID: ModelEffortList.effortRowID(.high)) == .effort(.high))
        #expect(ModelEffortList.pick(rowID: ModelEffortList.effortRowID(.max)) == .nothing, "never offered")
        #expect(ModelEffortList.pick(rowID: "effort:nonsense") == .nothing)
        #expect(ModelEffortList.pick(rowID: ModelEffortList.skillRowID("plain")) == .skill("plain"))
        #expect(ModelEffortList.pick(rowID: ModelEffortList.whatsSentRowID) == .whatsSent)
        #expect(ModelEffortList.pick(rowID: "note:applies-next") == .nothing)
        #expect(ModelEffortList.pick(rowID: "plain") == .nothing, "an unprefixed id is no skill")
    }

    /// The skills control's rule, in its new home: a switch redraws the
    /// Skills section in place and the list stays open on the same row —
    /// the model, the effort and the first line as drawn — the conversation
    /// ends, and nothing re-runs.
    @MainActor
    @Test func aSwitchRedrawsTheSkillsSectionInPlace() throws {
        let session = PopoverFixtures.model(for: .result)
        session.voicesExist = true
        // The first line is what the session's field sends (the lane P1
        // review's F2): a first turn of three words from Mail.
        let inputs = TurnInputs(mode: .edit, selection: selection("See you soon", title: nil),
                                context: .init(appName: "Mail", windowTitle: nil), typedPrompt: "shorter")
        session.manifest = PromptBuilder.manifest(inputs, route: route)
        let selection = skills(on: [])
        let summary = SendSummary(source: .init(words: 3, characters: 12, truncated: false, appName: "Mail",
                                                windowTitle: nil), memoryIDs: [], screenshots: [], continues: nil,
                                  isFollowUp: false)
        #expect(SendDisclosure.of(summary).firstLine == ModelEffortList.firstLine(session.sendDisclosure))
        session.openList(ModelEffortList.list(.init(disclosure: SendDisclosure.of(summary), models: models,
                                                    checkedModel: "sonnet", effort: .low, skills: selection)))
        let host = RecordingHost()
        let pick = VoiceRules.pick(rowID: "work-email", session: session, selection: selection, host: host)
        #expect(pick == .changed(to: [VoiceID("work-email")!]))
        let list = try #require(session.list)
        #expect(list.kind == .modelEffort, "still the model & effort list, not a skills list in its place")
        #expect(list.title == "3 words from Mail")
        #expect(list.focusedRow?.id == ModelEffortList.skillRowID("work-email"))
        #expect(list.rows.first { $0.id == ModelEffortList.skillRowID("work-email") }?.isChecked == true)
        #expect(list.rows.filter { $0.id.hasPrefix("model:") }.count == 2)
        #expect(host.ended == 1)
        #expect(host.persisted == [[VoiceID("work-email")!]])
    }

    /// Over the budget, the refused row says so on itself.
    @Test func aRefusedSwitchSaysWhyOnItsRow() throws {
        let open = ModelEffortList.list(.init(disclosure: nil, models: [], checkedModel: nil, effort: .low,
                                              skills: skills(on: [])))
        let refusal = SkillBudgetRefusal.tooLongTogether(scalars: 31_000, limit: 30_000)
        let redrawn = ModelEffortList.replacingSkills(in: open, selection: skills(on: []), refusal: refusal,
                                                      focusedRowID: ModelEffortList.skillRowID("work-email"))
        let row = try #require(redrawn.rows.first { $0.id == ModelEffortList.skillRowID("work-email") })
        #expect(row.status == Copy.Library.overTheLimit)
        #expect(row.detail == Copy.Skills.switchRefused(refusal))
        #expect(redrawn.focusedRow?.id == row.id)
        #expect(redrawn.rows.count == open.rows.count)
    }
}

@MainActor
private final class RecordingHost: VoiceRulesHost {
    var persisted: [[VoiceID]] = []
    var ended = 0
    func persistEnabledSkills(_ ids: [VoiceID]) { persisted.append(ids) }
    func conversationSettingsChanged() { ended += 1 }
    func preferWarmPrompt(for _: [Skill]) {}
    func refreshDisclosure() {}
}

// MARK: - Past conversations (T17)

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func item(_ title: String, pinned: Bool, status: HistoryRows.Item.Status? = nil) -> HistoryRows.Item {
    HistoryRows.Item(id: UUID(), title: title, appName: "Mail", updatedAt: now.addingTimeInterval(-120),
                     isPinned: pinned, status: status)
}

@Suite("Past conversations")
struct PastConversationsListTests {
    @Test func pinnedThenRecentEachSayingWhatDeleteDoes() {
        let pinned = item("Q3 budget", pinned: true)
        let recent = [item("Trip plan", pinned: false), pinned]
        let list = PastConversationsList.list(pinned: [pinned], recent: recent, now: now)
        #expect(list.kind == .conversations)
        #expect(list.title == Copy.PastConversations.title)
        #expect(list.rows.map(\.title) == ["Q3 budget", "Trip plan"], "a pinned one is listed once")
        #expect(list.groupLabels.map(\.label) == [Copy.PastConversations.pinnedSection,
                                                  Copy.PastConversations.recentSection])
        #expect(list.rows.map(\.hint) == [Copy.Lists.unpinHint, Copy.Lists.forgetHint])
        #expect(list.rows.allSatisfy { $0.isDeletable })
        #expect(list.rows[0].glyph == HistoryRows.pinGlyph)
    }

    /// A row still finishing, or unreadable, opens nothing and can still be
    /// forgotten; the keyboard starts on one that opens.
    @Test func aRowThatCannotOpenOpensNothing() {
        let finishing = item("Draft", pinned: false, status: .finishing)
        let done = item("Done", pinned: false)
        let list = PastConversationsList.list(pinned: [], recent: [finishing, done], now: now)
        #expect(list.rows[0].isEnabled == false)
        #expect(list.focusedRow?.title == "Done")
        #expect(PastConversationsList.effectOfReturn(rowID: list.rows[0].id, opens: false, confirming: false)
            == .nothing)
        #expect(PastConversationsList.effectOfDelete(rowID: list.rows[0].id, isDeletable: true)
            == .ask(finishing.id))
    }

    @Test func nothingYetIsOneQuietRow() {
        let list = PastConversationsList.list(pinned: [], recent: [], now: now)
        #expect(list.rows.map(\.title) == [Copy.PastConversations.empty])
        #expect(list.rows[0].isEnabled == false && list.rows[0].isDeletable == false)
    }

    /// Unpinning forgets the file at once, and the question says so.
    @Test func theQuestionSaysWhatUnpinningForgets() {
        let row = PanelRow(id: UUID().uuidString, title: "Q3 budget")
        #expect(PastConversationsList.question(for: row, isPinned: true, isUnreadable: false)
            == "Unpin 'Q3 budget' and forget it? This deletes it at once.")
        #expect(PastConversationsList.question(for: row, isPinned: false, isUnreadable: false)
            == Copy.Conversations.forgetQuestion(title: "Q3 budget"))
        #expect(PastConversationsList.question(for: row, isPinned: true, isUnreadable: true)
            == Copy.Conversations.forgetUnreadableQuestion)
    }

    /// T17: nothing is pinned without a press of Pin. No key on any row of
    /// past conversations reaches the pin toggle, and no effect of a row is
    /// a pin — the rows open, ask and forget. Mutation: map ⏎ on a row to
    /// `.openConversationControl` in the router's table; give `Effect` a pin.
    @Test func noRowOfThePastConversationsListPins() {
        let list = PastConversationsList.list(pinned: [item("A", pinned: true)], recent: [item("B", pinned: false)],
                                              now: now)
        let keys = [KeyChord(.enterOrReturn), KeyChord(.space), KeyChord(.delete), KeyChord(.forwardDelete),
                    KeyChord(.enterOrReturn, command: true), KeyChord(.character("p"), command: true)]
        for state in [PopoverState.prompt, .result, .error] {
            for index in list.rows.indices {
                let context = KeyContext(state: state, mode: .ask, focus: .listRow(index), list: list)
                for key in keys {
                    #expect(KeyMap.action(for: key, in: context) != .openConversationControl, "\(state) \(key)")
                }
            }
        }
        for row in list.rows {
            for confirming in [false, true] {
                switch PastConversationsList.effectOfReturn(rowID: row.id, opens: row.isEnabled, confirming: confirming) {
                case .open, .ask, .forget, .nothing: break
                }
            }
        }
    }
}

// MARK: - The memory notes (T33)

private func stored(_ index: Int) -> StoredMemory {
    StoredMemory(id: UUID(), fileName: "2026-11-23 Note \(index).md", created: nil,
                 body: "Secret body \(index).", links: .none)
}

private func pick(_ memory: StoredMemory) -> MemoryPick {
    MemoryPick(memory: memory, text: memory.body, shortened: false, linkedFrom: nil)
}

@Suite("The memory notes")
struct MemoryNotesTests {
    /// The icon's list names every note going along, one row each, each
    /// dropped by ⌫ and nothing to pick.
    @Test func theListNamesEachNote() {
        let picks = [pick(stored(1)), pick(stored(2))]
        let list = MemoryRules.list(picks)
        #expect(list.kind == .memories)
        #expect(list.rows.map(\.title) == ["Note 1", "Note 2"])
        #expect(list.rows.allSatisfy { $0.isDeletable && $0.isChecked && $0.hint == Copy.Lists.deleteKey })
        #expect(list.title == "2 memory notes go along")
        #expect(Copy.Lists.memoryHeader(count: 1) == "A memory note goes along")
        #expect(Copy.Lists.memoryHeader(count: 2) == "2 memory notes go along")
    }

    /// ⌫ on a row drops that note **whatever the field holds**: the key
    /// table claims it with words in the field too.
    @Test func deleteOnARowDropsItWhateverTheFieldHolds() {
        let list = MemoryRules.list([pick(stored(1)), pick(stored(2))])
        for typed in [false, true] {
            let context = KeyContext(state: .prompt, mode: .edit, focus: .listRow(1), fieldHasText: typed, list: list)
            #expect(KeyMap.action(for: KeyChord(.delete), in: context) == .deleteListRow, "typed: \(typed)")
        }
    }

    /// The memory icon's list opens with no context line (M10a drops it):
    /// in Prompt, while notes go along, the list is drawn and its rows take
    /// the keys, so ⌫ reaches a note — never in Result, where no memory
    /// goes, and no list is drawn in the card or notice layouts. Mutations:
    /// `openMemoriesList` back on `showsMemoryControl`; `showsList` back on
    /// `showsContextLine`.
    @MainActor
    @Test func theMemoryListOpensWithNoContextLineAndItsRowsTakeTheKeys() {
        let model = SessionModel()
        model.beginPrompt(mode: .ask, summary: nil, chips: [], skillNames: [], insertAvailable: false)
        model.memoryControl = MemoryControlState(notes: [.init(id: "a", title: "Note 1")])
        model.openMemoriesList(MemoryRules.list([pick(stored(1))]))
        #expect(model.list?.kind == .memories)
        #expect(model.showsList)
        #expect(model.focus == .listRow(0))
        #expect(model.keyContext.list?.kind == .memories, "the keys reach its rows")
        #expect(KeyMap.action(for: KeyChord(.delete), in: model.keyContext) == .deleteListRow)

        model.closeList()
        model.beginStreaming(sentPrompt: "x")
        model.finishTurn()
        #expect(model.state == .result)
        model.openMemoriesList(MemoryRules.list([pick(stored(1))]))
        #expect(model.list == nil, "no memory goes after the first turn")

        model.showNotice(.noSelection)
        model.list = MemoryRules.list([pick(stored(1))])
        #expect(!model.showsList, "no list in the notice layout")
    }

    /// T33: a dropped note is never sent. Picks → ⌫ on one → what the first
    /// turn carries → the request: the dropped note's id and body are
    /// nowhere in the envelope, the kept one's are, and What's sent counts
    /// what goes. Mutations: `dropping` returns the picks unchanged;
    /// `firstTurnMemories` sends the picks shown before the drop.
    @Test func aDroppedNoteIsNeverSent() {
        let picks = [pick(stored(1)), pick(stored(2))]
        let kept = MemoryRules.dropping(picks[0].id.uuidString, from: picks)
        let memories = MemoryRules.firstTurnMemories(kept, state: .prompt)
        let inputs = TurnInputs(mode: .edit, selection: selection("Ada, re the budget", title: nil),
                                context: .init(appName: "Mail", windowTitle: ""), typedPrompt: "reply",
                                memories: memories)
        let user = PromptBuilder.request(inputs, route: route).user
        #expect(!user.contains("title=\"Note 1\""), "the dropped note's frame")
        #expect(!user.contains("Secret body 1."), "the dropped note's words")
        #expect(user.contains("title=\"Note 2\""))
        #expect(user.contains("Secret body 2."))
        let manifest = PromptBuilder.manifest(inputs, route: route)
        #expect(manifest.memoryIDs == [picks[1].id.uuidString])
        #expect(SendSummary.of(manifest).memoryIDs.count == 1)
        let whatsSent = WhatsSent.rows(manifest).map(\.title)
        #expect(whatsSent.contains(Copy.Memory.sent(1)), "What's sent counts what goes")
    }
}
