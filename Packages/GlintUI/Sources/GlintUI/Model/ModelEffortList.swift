//  ModelEffortList.swift — the list behind the sliders icon (M10a lane P2;
//  the plan's §2 rows for the context line, the skills control and effort;
//  DESIGN decisions 320–322).
//
//  From M10a the field carries no tag, so what a typed ⏎ sends is said here,
//  as the list's **quiet first line** (the owner's 2026-11-23 call): `142
//  words from Mail — 'Re: Q3 budget'` — `SendDisclosure.firstLine`, drawn
//  from `SendSummary` [Core], the manifest's projection, and nothing else,
//  so it cannot say what the envelope does not do (`SendDisclosureTests`
//  and `SendLineTests` check it against the request).
//  Then, each a section under a rule:
//
//    · **Model** — the selected engine's models, the chosen one checked,
//      as `Engine ▸ Model` offers them;
//    · **Effort** — Low (the default), Medium, High, the higher ones saying
//      they use more of the plan; then two quiet sentences: a change applies
//      from the next conversation, and acts always run on Sonnet at low
//      effort (`ActRecipe.conversationModel` [Engines]);
//    · **Skills** — every skill by name, those on checked, a switch each, as
//      the context line's skills control was (`VoiceMenu`, `VoiceRules`);
//    · `What's sent ⌘I`, the full list.
//
//  It is an in-panel `PanelList` — never an `NSMenu` (DESIGN §3) — so the
//  key table, the focus and the ⏎/␣ of every list are its own. A row's id
//  says what picking it does (`pick(rowID:)`); App runs it.

import Foundation
import GlintCore

public enum ModelEffortList {
    /// What the list is made from, as App knows it when the icon opens it.
    public struct Inputs: Sendable, Equatable {
        /// What a typed ⏎ would send, as the popover says it
        /// (`SessionModel.sendDisclosure`): its `firstLine` is the list's.
        /// `nil` with no turn to describe.
        public var disclosure: SendDisclosure?
        /// The selected engine's models (`EngineRegistry.availableModels`),
        /// and the one `Engine ▸ Model` checks.
        public var models: [ModelInfo]
        public var checkedModel: String?
        /// The selected engine's effort (`EngineRegistry.effort(for:)`).
        public var effort: Effort
        /// The skills, as `VoiceMenu` lists them; `nil` draws no Skills
        /// section — no skill exists.
        public var skills: SkillSelection?
        /// A switch just refused over the skills' budget, and its row.
        public var skillRefusal: SkillBudgetRefusal?

        public init(disclosure: SendDisclosure?, models: [ModelInfo], checkedModel: String?, effort: Effort,
                    skills: SkillSelection?, skillRefusal: SkillBudgetRefusal? = nil)
        {
            self.disclosure = disclosure
            self.models = models
            self.checkedModel = checkedModel
            self.effort = effort
            self.skills = skills
            self.skillRefusal = skillRefusal
        }
    }

    /// What picking a row does.
    public enum Pick: Sendable, Equatable {
        case model(String)
        case effort(Effort)
        /// A skill switches on or off (`VoiceRules.pick`), by its row id in
        /// `VoiceMenu`'s list.
        case skill(String)
        case whatsSent
        /// A sentence: nothing to pick.
        case nothing
    }

    // The row ids. A prefix per section, so no model id can be taken for a
    // skill's and no skill can be named `whats-sent`.
    static let modelPrefix = "model:"
    static let effortPrefix = "effort:"
    static let skillPrefix = "skill:"
    public static let whatsSentRowID = "whats-sent"
    static let appliesNextRowID = "note:applies-next"
    static let actsFixedRowID = "note:acts-fixed"

    /// The list. The keyboard starts on the checked model — the first
    /// choice row — or on `focusedRowID` when the list is redrawn after a
    /// pick, so a pick never moves the row under the keyboard.
    public static func list(_ inputs: Inputs, focusedRowID: String? = nil) -> PanelList {
        let rows = modelRows(inputs) + effortRows(inputs) + skillRows(inputs) + [whatsSentRow]
        let focused = focusedRowID.flatMap { id in rows.firstIndex { $0.id == id } }
            ?? rows.firstIndex { $0.isChecked && $0.isEnabled } ?? 0
        return PanelList(kind: .modelEffort, title: firstLine(inputs.disclosure), rows: rows,
                         focusedIndex: focused)
    }

    /// The list's first line: what the disclosure says goes, or, with no turn
    /// to describe yet, that nothing goes before ⏎.
    public static func firstLine(_ disclosure: SendDisclosure?) -> String {
        disclosure?.firstLine ?? Copy.ModelEffort.noTurnYet
    }

    /// What VoiceOver hears for the first line (`SpotlightListView`'s
    /// `headerLabel`): the window and the cap in words.
    public static func firstLineLabel(_ disclosure: SendDisclosure?) -> String {
        disclosure?.firstLineLabel ?? Copy.ModelEffort.noTurnYet
    }

    /// `list` with its Skills section drawn again from `selection` — after a
    /// switch, a refusal or a catalogue change — every other row as it was,
    /// the keyboard where it was or on `focusedRowID`.
    public static func replacingSkills(in list: PanelList, selection: SkillSelection?,
                                       refusal: SkillBudgetRefusal? = nil, focusedRowID: String? = nil) -> PanelList
    {
        guard list.kind == .modelEffort else { return list }
        let before = list.rows.prefix { !isSkillsSection($0.id) && $0.id != whatsSentRowID }
        let inputs = Inputs(disclosure: nil, models: [], checkedModel: nil, effort: .low, skills: selection,
                            skillRefusal: refusal)
        let skills = skillRows(inputs, refusedRowID: focusedRowID)
        let rows = Array(before) + skills + [whatsSentRow]
        let keep = focusedRowID ?? list.focusedRow?.id
        let focused = keep.flatMap { id in rows.firstIndex { $0.id == id } } ?? min(list.focusedIndex, rows.count - 1)
        return PanelList(kind: .modelEffort, title: list.title, rows: rows, focusedIndex: focused)
    }

    /// What picking `rowID` does.
    public static func pick(rowID: String) -> Pick {
        if rowID == whatsSentRowID { return .whatsSent }
        if rowID.hasPrefix(modelPrefix) { return .model(String(rowID.dropFirst(modelPrefix.count))) }
        if rowID.hasPrefix(effortPrefix) {
            guard let effort = Effort(rawValue: String(rowID.dropFirst(effortPrefix.count))),
                  EngineChoice.offeredEfforts.contains(effort) else { return .nothing }
            return .effort(effort)
        }
        if rowID.hasPrefix(skillPrefix) { return .skill(String(rowID.dropFirst(skillPrefix.count))) }
        return .nothing
    }

    /// The Skills section's first row, for an error row's `Choose skills`.
    public static func firstSkillRow(in list: PanelList) -> Int? {
        list.rows.firstIndex { $0.id.hasPrefix(skillPrefix) }
    }

    /// The row id of a skill's switch, for the keyboard to stay on.
    public static func skillRowID(_ voiceRowID: String) -> String { skillPrefix + voiceRowID }
    public static func modelRowID(_ model: String) -> String { modelPrefix + model }
    public static func effortRowID(_ effort: Effort) -> String { effortPrefix + effort.rawValue }

    // MARK: - The sections

    /// The models, when there is a choice to make (`EngineMenu
    /// .offersModelChoice`): one engine's offer, the checked one checked.
    static func modelRows(_ inputs: Inputs) -> [PanelRow] {
        guard EngineMenu.offersModelChoice(inputs.models) else { return [] }
        return inputs.models.map { model in
            PanelRow(id: modelRowID(model.id), title: model.displayName, isChecked: model.id == inputs.checkedModel,
                     group: Copy.ModelEffort.modelSection)
        }
    }

    /// Low, Medium, High — the higher ones `Uses more of your plan` — then
    /// the two sentences every change is read with.
    static func effortRows(_ inputs: Inputs) -> [PanelRow] {
        EngineChoice.offeredEfforts.map { effort in
            PanelRow(id: effortRowID(effort), title: Copy.Lists.effortTitle(effort),
                     detail: Copy.ModelEffort.effortDetail(effort), isChecked: effort == inputs.effort,
                     group: Copy.ModelEffort.effortSection)
        } + [
            PanelRow(id: appliesNextRowID, title: Copy.ModelEffort.appliesNext, isEnabled: false,
                     group: Copy.ModelEffort.effortSection),
            PanelRow(id: actsFixedRowID, title: Copy.ModelEffort.actsFixed, isEnabled: false,
                     group: Copy.ModelEffort.effortSection),
        ]
    }

    /// The skills as the in-panel skills list had them — by name, a switch
    /// each, one that no longer loads named — under `Skills`. A refused
    /// switch says why on its own row (`Over the limit`, and the sentence);
    /// skills already over the budget say so in a sentence of their own.
    static func skillRows(_ inputs: Inputs, refusedRowID: String? = nil) -> [PanelRow] {
        guard let selection = inputs.skills, selection.skillsExist || !selection.unloadable.isEmpty else { return [] }
        let voiceList = VoiceMenu.list(selection: selection, refusal: inputs.skillRefusal,
                                       focusedRowID: refusedRowID.map(stripSkillPrefix))
        let sentence = voiceList.title
        var rows = voiceList.rows.map { row in
            PanelRow(id: skillRowID(row.id), title: row.title,
                     detail: row.status != nil ? sentence ?? row.detail : row.detail,
                     status: row.status, isChecked: row.isChecked, group: Copy.ModelEffort.skillsSection)
        }
        if let sentence, !rows.contains(where: { $0.status != nil }) {
            rows.append(PanelRow(id: overBudgetRowID, title: sentence, isEnabled: false,
                                 group: Copy.ModelEffort.skillsSection))
        }
        return rows
    }

    static let overBudgetRowID = "note:skills-over-budget"

    static var whatsSentRow: PanelRow {
        PanelRow(id: whatsSentRowID, title: Copy.ModelEffort.whatsSent, hint: Copy.ModelEffort.whatsSentKey)
    }

    private static func isSkillsSection(_ id: String) -> Bool {
        id.hasPrefix(skillPrefix) || id == overBudgetRowID
    }

    private static func stripSkillPrefix(_ id: String) -> String {
        id.hasPrefix(skillPrefix) ? String(id.dropFirst(skillPrefix.count)) : id
    }
}
