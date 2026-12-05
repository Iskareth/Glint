//  SkillsTurnTests.swift — the skills' budget where a turn is built and where
//  App writes a skill (M9 lane S; the owner's decision of 2026-10-23, PLAN
//  §3.5).
//
//  The skills on may come to 30,000 scalars together; over it, a first turn
//  is **refused with a sentence**, never sent with a skill dropped or cut. A
//  skill edited in another editor and read on Reload can put them over with
//  no switch pressed, so the turn itself asks (`SessionRules.refusal`), and
//  App runs that rule where every turn is built — `prepareTurn`, which ⌘R,
//  `Try again` and the other engine reach too. App has no test target
//  (CLAUDE.md), so where it runs the rules is held by reading its source,
//  as `NoVoiceAlertGrepTests` does; the rules are held here as values. These
//  are safety rules: each is mutation-tested.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private func skill(_ id: String, scalars: Int) -> Skill {
    let data = Data(VoiceDocument.render(name: id.capitalized, summary: "",
                                         guide: String(repeating: "g", count: scalars)).utf8)
    guard case let .success(parsed) = VoiceDocument.parse(data), let id = VoiceID(id) else {
        fatalError("test skill does not parse")
    }
    return parsed.makeVoice(id: id)
}

private func inputs(_ skills: [Skill], typed: String = "Polish") -> TurnInputs {
    TurnInputs(mode: .edit, selection: Selection(
        text: "See you then.", range: nil, bounds: nil, isEditable: true, pid: 7, bundleID: "com.apple.mail",
        windowTitle: nil, boundsSource: .selectionBounds, strategyUsed: .axSelectedText
    ), context: PromptBuilder.Context(appName: "Mail"), typedPrompt: typed, skills: skills)
}

private let over = [skill("big", scalars: 20_000), skill("large", scalars: 10_000), skill("one", scalars: 1)]

// MARK: - The rule

/// **Safety rule**: a first turn over the budget is refused, with the count;
/// at the budget it goes; a follow-up — which carries no skill — is never
/// refused for them. Mutations: refuse nothing; refuse follow-ups too.
@Test func aFirstTurnOverTheBudgetIsRefused() {
    #expect(SessionRules.refusal(of: inputs(over), continuesConversation: false)
        == .skillsOverBudget(.tooLongTogether(scalars: 30_001, limit: 30_000)))
    #expect(SessionRules.refusal(of: inputs(Array(over.prefix(2))), continuesConversation: false) == nil)
    #expect(SessionRules.refusal(of: inputs([]), continuesConversation: false) == nil)
    #expect(SessionRules.refusal(of: inputs(over), continuesConversation: true) == nil,
            "a follow-up sends no skill")
}

/// **Safety rule**: a first turn with a skill on whose file no longer loads
/// is refused — never sent without it — and says which file; a follow-up is
/// not. Mutation: ignore the unloadable skill.
@Test func aFirstTurnWithASkillThatNoLongerLoadsIsRefused() {
    #expect(SessionRules.refusal(of: inputs([]), continuesConversation: false, unloadable: ["work.md"])
        == .skillNotLoaded(fileName: "work.md"))
    #expect(SessionRules.refusal(of: inputs([]), continuesConversation: true, unloadable: ["work.md"]) == nil)
    let row = Copy.error(.skillNotLoaded(fileName: "work.md"))
    #expect(row.sentence == "A skill that's on can't be loaded: work.md. Fix it, or turn it off.")
    #expect(row.action == .chooseSkills)
}

/// The refusal is an error row — one sentence and `Choose skills`, which
/// opens the skills list in the panel and sends nothing — and the words the
/// turn would have sent are back in an empty field; a draft is never
/// overwritten. Mutation: leave the words out.
@MainActor
@Test func aRefusedTurnKeepsItsWordsAndOffersTheSkills() {
    let session = SessionModel()
    session.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: over.map(\.name), insertAvailable: true, voicesExist: true)
    guard let refusal = SessionRules.refusal(of: inputs(over), continuesConversation: false) else {
        Issue.record("not refused")
        return
    }
    SessionRules.refuse(refusal, keeping: "Polish", session: session)
    #expect(session.state == .error)
    #expect(session.error?.sentence == "Your skills are 30,001 characters together. The limit is 30,000.")
    #expect(session.error?.actionTitle == "Choose skills")
    #expect(session.error?.action == .chooseSkills)
    #expect(session.promptText == "Polish", "what was typed is not lost")
    #expect(VoiceRules.mayOpenList(session), "the skills list opens from the error row")

    session.promptText = "my draft"
    SessionRules.refuse(refusal, keeping: "Polish", session: session)
    #expect(session.promptText == "my draft", "a draft is never written over")
}

/// `Choose skills` stays in the popover, where the words and any screenshot
/// survive it, and repeats no turn — so a forgotten conversation's row keeps
/// it (DESIGN decision 99).
@Test func chooseSkillsStaysAndRepeatsNothing() {
    #expect(!ErrorAction.chooseSkills.closesPopover)
    #expect(!ErrorAction.chooseSkills.repeatsLastTurn)
    let row = Copy.error(.skillsOverBudget(.tooLongTogether(scalars: 31_000, limit: 30_000)))
    #expect(row.forgettingTurn() == row)
}

// MARK: - Where App runs it

private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

private func appLines(_ path: String) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 20, "\(path) was not read: \(lines.count) code lines")
    return lines
}

/// The index of the first line of `body` holding `needle`, or nil.
private func index(of needle: String, in body: [(line: String, depth: Int)]) -> Int? {
    body.firstIndex { $0.line.contains(needle) }
}

/// `prepareTurn` — where every turn is built, the repeats too — asks the
/// rule of the inputs it builds from, on whether the turn continues a
/// conversation, **before** the request is made of them and before
/// `lastTurn` is replaced, and on a refusal shows it and builds nothing.
/// Mutations: drop the check; move it below the request.
@Test func everyTurnIsHeldToTheBudgetBeforeItsRequestIsBuilt() throws {
    let body = functionBody("prepareTurn", in: try appLines("App/Coordinator+Request.swift"))
    let check = index(of: "if let refusal = SessionRules.refusal(of: inputs, continuesConversation: target.continues,",
                      in: body)
    #expect(index(of: "unloadable: voices.unloadableSkillFiles)", in: body) == check.map { $0 + 1 },
            "the skills on that no longer load are not asked about")
    let request = index(of: "PromptBuilder.request(inputs, route: route)", in: body)
    let last = index(of: "lastTurn = LastTurn(", in: body)
    #expect(check != nil, "prepareTurn does not hold a turn to the skills' budget")
    #expect(request != nil && last != nil, "prepareTurn was not read whole")
    if let check, let request, let last {
        #expect(check < request, "the request is built before the budget is asked")
        #expect(check < last, "a refused repeat would replace the turn it repeats")
        let refused = body[check ..< min(check + 5, body.count)].map(\.line).joined(separator: " ")
        #expect(refused.contains("SessionRules.refuse(refusal, keeping: inputs.typedPrompt, session: session)"),
                "a refused turn is not shown: \(refused)")
        #expect(refused.contains("return nil"), "a refused turn is still built: \(refused)")
    }
}

/// The error row's `Choose skills` opens the skills list, and nothing else.
@Test func chooseSkillsOpensTheSkillsList() throws {
    let body = functionBody("runErrorAction", in: try appLines("App/Coordinator+Errors.swift")).map(\.line)
    guard let start = body.firstIndex(where: { $0.contains("case .chooseSkills:") }) else {
        Issue.record("runErrorAction has no case for Choose skills")
        return
    }
    let rest = body[(start + 1)...]
    let end = rest.firstIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix("case ") } ?? body.endIndex
    let lines = body[(start + 1) ..< end].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    #expect(lines.first == "voices.openList()", "\(lines)")
}

/// `VoiceLibrary` asks the budget before the store writes: a save of a skill
/// on, and an update from its source, each refused — writing nothing — when
/// the skills on would be over it; and the launch's read migrates M5's voice
/// by `SkillMigration`. Mutations: write before asking; skip the migration.
@Test func theLibraryAsksTheBudgetBeforeItWrites() throws {
    let lines = try appLines("App/Voices/VoiceLibrary.swift")
    for (function, rule, write) in [
        ("save", "selection.refusalForSave(of: id, name: name, scalars: length)", "store.save("),
        ("update", "selection.refusalForUpdate(of: id, to: parsed)", "store.replaceVerbatim("),
    ] {
        let body = functionBody(function, in: lines)
        let asks = index(of: rule, in: body)
        let writes = index(of: write, in: body)
        #expect(asks != nil, "\(function) does not ask the budget")
        #expect(writes != nil, "\(function) was not read whole")
        if let asks, let writes {
            #expect(asks < writes, "\(function) writes before it asks the budget")
            #expect(body[asks ... min(asks + 2, writes)].contains { $0.line.contains("throw SkillBudgetRefused") },
                    "\(function) does not stop on a refusal")
        }
    }
    let reload = functionBody("reload", in: lines)
    #expect(index(of: "SkillMigration.enabled(stored: preferences.storedEnabled,", in: reload) != nil,
            "the launch's read does not migrate M5's voice")
    // A switch from the window is the popover's rule, refusal and all.
    let wiring = try appLines("App/Wiring/VoiceWiring.swift")
    #expect(depth(of: "VoiceRules.set(id, on: on, selection: library.selection, session: session, host: self)",
                  in: functionBody("setFromWindow", in: wiring)) == 1, "a switch in Settings is not the rule's")
}

// MARK: - The list's keys

/// A skill's row is a switch, and switching acts: ⏎ and ␣ switch the row
/// the keyboard is on, a held one switches once — its repeats a claimed
/// `.inert` (M6b's rule) — and the list stays open, so the next row can be
/// switched in the same visit (M9). Mutation: let `pickListRow` repeat.
@MainActor
@Test func aHeldKeyOnASkillsRowSwitchesOnce() {
    let list = VoiceMenu.list(selection: SkillSelection(
        catalog: VoiceCatalog(voices: [skill("work", scalars: 3), skill("team", scalars: 3)]),
        enabledIDs: [VoiceID("work")].compactMap { $0 }
    ))
    let context = KeyContext(state: .result, mode: .edit, focus: .listRow(list.focusedIndex), list: list)
    for key in [KeyChord(.enterOrReturn), KeyChord(.space)] {
        #expect(KeyMap.action(for: key, in: context) == .pickListRow, "\(key)")
        #expect(KeyMap.action(for: key, in: context, isRepeat: true) == .inert, "\(key) held")
    }

    var picked: [String] = []
    let model = SessionModel(callbacks: PopoverCallbacks(pickListRow: { kind, id in
        picked.append("\(kind.rawValue):\(id)")
    }))
    model.beginPrompt(mode: .edit, summary: SelectionSummary.counting(text: "Hello", appName: "Notes", windowTitle: nil,
                                                                     wasTruncated: false),
                      chips: [], skillNames: ["Work"], insertAvailable: true, voicesExist: true)
    model.openList(list)
    let router = PopoverKeyRouter(model: model)
    router.handle(KeyChord(.space))
    #expect(picked == ["skills:work"])
    #expect(model.list?.kind == .skills, "the router leaves the list open; the rule redraws it")
}
