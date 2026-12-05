//  VoiceMenu.swift — the lists of skills (M5 lane B's voices; M9 lane S):
//  the in-panel skills list the context line's skills control opens, and the
//  order the importer lists skills in.
//
//  The in-panel list is a `PanelList` (S2), drawn inside the popover — never
//  an `NSMenu` (DESIGN §3). Since M9 it is a list of **switches**: every
//  skill by name, the ones on checked, ⏎ or ␣ switching the focused one and
//  the list staying open (`VoiceRules.pick`). M5's `No voice` row is gone —
//  all off is every row unchecked. Rows stay in name order while the list is
//  open, so a switch never moves the row under the keyboard; the order the
//  skills are sent in is Settings › Skills', and What's sent lists them in
//  it.

import Foundation
import GlintCore

public enum VoiceMenu {
    /// The skills by name, localised and case-insensitive, then by id so two
    /// skills with one name keep one order.
    public static func sorted(_ voices: [Voice]) -> [Voice] {
        voices.sorted { lhs, rhs in
            switch lhs.name.localizedCaseInsensitiveCompare(rhs.name) {
            case .orderedAscending: true
            case .orderedDescending: false
            case .orderedSame: lhs.id.rawValue < rhs.id.rawValue
            }
        }
    }

    /// Every skill by name, each a switch: checked while it is on. Then each
    /// skill on whose file no longer loads, by its file's name, checked and
    /// `Can't be loaded` — never left out in silence, and turned off from
    /// here (`SkillSelection.unloadable`).
    public static func rows(selection: SkillSelection) -> [PanelRow] {
        sorted(selection.catalog.voices).map { skill in
            PanelRow(id: skill.id.rawValue, title: skill.name, isChecked: selection.isOn(skill.id))
        } + selection.unloadable.map { problem in
            PanelRow(id: String(problem.fileName.dropLast(3)), title: problem.fileName,
                     detail: Copy.Skills.notLoaded, isChecked: true)
        }
    }

    /// The in-panel list. The keyboard is on `focusedRowID` when the list is
    /// redrawn after a switch, otherwise on the first skill on, otherwise the
    /// first row. Its title is the sentence that says why a switch was
    /// refused (`refusal`, the refused row — `focusedRowID` — marked `Over
    /// the limit`) — or, with the skills on already over the budget (one
    /// edited in another editor), that one must go off — and none otherwise.
    public static func list(selection: SkillSelection, refusal: SkillBudgetRefusal? = nil,
                            focusedRowID: String? = nil) -> PanelList
    {
        var rows = rows(selection: selection)
        let focused = focusedRowID.flatMap { id in rows.firstIndex { $0.id == id } }
            ?? rows.firstIndex(where: \.isChecked) ?? 0
        if refusal != nil, let id = focusedRowID, let refused = rows.firstIndex(where: { $0.id == id }) {
            rows[refused].status = Copy.Library.overTheLimit
        }
        let title = refusal.map(Copy.Skills.switchRefused) ?? selection.refusal.map(Copy.Skills.overBudgetNow)
        return PanelList(kind: .skills, title: title, rows: rows, focusedIndex: focused)
    }

    // MARK: - The importer's order

    /// How the importer lists what a scan found: skills that are only text
    /// and parse first — the kind a style guide is — then the others that
    /// were read, then those outside the skill folders, then those that could
    /// not be read; by name within each.
    public static func importOrder(_ candidates: [SkillCandidate]) -> [SkillCandidate] {
        candidates.enumerated().sorted { lhs, rhs in
            let left = rank(lhs.element), right = rank(rhs.element)
            if left != right { return left < right }
            switch lhs.element.displayName.localizedCaseInsensitiveCompare(rhs.element.displayName) {
            case .orderedAscending: return true
            case .orderedDescending: return false
            case .orderedSame: return lhs.offset < rhs.offset
            }
        }
        .map(\.element)
    }

    private static func rank(_ candidate: SkillCandidate) -> Int {
        switch candidate.state {
        case let .inside(file):
            if case .success = file.parsed, file.isTextOnly { return 0 }
            return 1
        case .outside: return 2
        case .unreadable: return 3
        }
    }

    /// The markers a candidate's row carries, in order — what a rescan says
    /// of it first (M9): `Imported`, or `Changed in ~/.claude/skills —
    /// review to update`; a new one says nothing of it.
    public static func markers(_ candidate: SkillCandidate, upstream: SkillUpstream = .new) -> [String] {
        switch candidate.state {
        case let .inside(file):
            if case let .failure(rejection) = file.parsed {
                return [Copy.Voices.cannotImport(Copy.Voices.problem(rejection))]
            }
            var markers: [String] = []
            switch upstream {
            case .new: break
            case .imported: markers.append(Copy.Skills.imported)
            case .changed: markers.append(Copy.Skills.changedUpstream(candidate.root))
            }
            if file.isTextOnly { markers.append(Copy.Voices.textOnly) }
            if let others = file.otherEntries, others > 0 { markers.append(Copy.Voices.otherFiles(others)) }
            if file.asksForTools { markers.append(Copy.Voices.asksForTools) }
            // Read on request from outside the skill folders: its folder was
            // never listed, and it still is where it is.
            if file.otherEntries == nil { markers.append(Copy.Voices.outside) }
            return markers
        case .outside:
            return [Copy.Voices.outside]
        case let .unreadable(reason):
            return [Copy.Voices.cannotImport(Copy.Voices.unreadableSkill(reason))]
        }
    }
}
