//  Fixtures+Skills.swift — lane S's demo fixtures (M9's seam split them out
//  of `Fixtures.swift`, so the skills and the memory lanes never edit the
//  same lines). A scenario in `PopoverFixtures.Scenario` names a builder
//  here; lane S adds its own the same way.

import Foundation
import GlintCore
import SwiftUI

extension PopoverFixtures {
    /// Three skills as the parser makes them, the first two on, in that
    /// order: what the demo's popover, pane and step are drawn with.
    static let sampleSkills: [Skill] = [
        sampleSkill("work-email", "Work email", summary: "How I write to clients",
                    guide: String(repeating: "Short sentences. Sign off with 'Best, Alex'. ", count: 120)),
        sampleSkill("team-words", "Team words", summary: "What we call things",
                    guide: String(repeating: "We say 'ship', never 'release'. ", count: 90)),
        sampleSkill("slack-casual", "Slack, casual", summary: "", guide: "Lowercase is fine. No sign-off."),
    ].compactMap { $0 }

    static let sampleSelection = SkillSelection(catalog: VoiceCatalog(voices: sampleSkills),
                                                enabledIDs: sampleSkills.prefix(2).map(\.id))

    /// The skills list as the popover draws it: every skill by name, a
    /// switch each, the ones on checked.
    static let sampleVoices = VoiceMenu.list(selection: sampleSelection)

    /// `Prompt (skills list open)`.
    static func promptVoiceList() -> SessionModel {
        let session = SessionModel()
        session.beginPrompt(
            mode: .edit, summary: summary(words: 88, app: "Slack", title: "#design"),
            chips: [], skillNames: sampleSelection.enabled.map(\.name),
            insertAvailable: true, voicesExist: true
        )
        session.focus = .skills
        session.openList(sampleVoices)
        return session
    }

    /// The same, after switching `Slack, casual` on was refused: the skills
    /// on would be over 30,000 together.
    static func promptSkillsRefused() -> SessionModel {
        let session = promptVoiceList()
        let refused = SkillBudgetRefusal.tooLongTogether(scalars: 31_204, limit: VoiceLimits.maxEnabledScalars)
        session.list = VoiceMenu.list(selection: sampleSelection, refusal: refused, focusedRowID: "slack-casual")
        session.focus = .listRow(session.list?.focusedIndex ?? 0)
        return session
    }

    /// A skill made the only way one can be — by the parser — or nil.
    private static func sampleSkill(_ id: String, _ name: String, summary: String, guide: String) -> Skill? {
        let data = Data(VoiceDocument.render(name: name, summary: summary, guide: guide).utf8)
        guard case let .success(parsed) = VoiceDocument.parse(data), let id = VoiceID(id) else { return nil }
        return parsed.makeVoice(id: id)
    }
}

/// The popover's context line and its skills list, for the demo's renders
/// (M9 lane S's design sign-off, OWNER-CHECKS): drawn from a fixture
/// session the way `PopoverView` draws them, without the field or the result
/// area, which `ImageRenderer` cannot draw.
public struct SkillsPopoverPreview: View {
    private let model: SessionModel

    /// `refused`: the list after a switch-on the budget refused.
    public init(refused: Bool = false) {
        model = refused ? PopoverFixtures.promptSkillsRefused() : PopoverFixtures.promptVoiceList()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The list's own rows, title first, without `PanelListView`'s
            // scroll view, which `ImageRenderer` does not draw.
            if let list = model.list {
                VStack(alignment: .leading, spacing: 0) {
                    if let title = list.title {
                        Text(verbatim: title)
                            .font(Tokens.Typography.context)
                            .foregroundStyle(Tokens.Palette.textTertiary)
                            .lineLimit(1)
                            .frame(height: Tokens.Metric.panelListLabelHeight)
                    }
                    ForEach(Array(list.rows.enumerated()), id: \.element.id) { index, row in
                        PanelRowView(row: row, height: Tokens.Metric.panelListRowHeight,
                                     isFocused: model.focus == .listRow(index), action: {})
                    }
                }
            }
        }
        .frame(width: Tokens.Metric.contentWidth, alignment: .topLeading)
        .padding(Tokens.Metric.popoverInset)
    }
}

/// Settings › Skills and onboarding's Your skills, filled with the demo's
/// skills, for the renders of M9's design sign-off (`GlintUIDemo --render`,
/// `skills-*.png`). Data only: nothing here reads a folder.
@MainActor
public enum SkillsDemo {
    /// The pane's list: two skills on, in order, and one off.
    public static func list() -> LibraryState {
        LibraryState(voices: window())
    }

    /// The list after a switch-on the budget refused.
    public static func refusedSwitch() -> LibraryState {
        let state = window()
        state.message = Copy.Skills.paneRefused(.tooLongTogether(scalars: 31_204, limit: VoiceLimits.maxEnabledScalars))
        return LibraryState(voices: state)
    }

    /// A skill's editor, the skill on.
    public static func editor() -> LibraryState {
        let state = window()
        if let skill = PopoverFixtures.sampleSkills.first {
            state.selectedID = skill.id
            state.editor = VoiceEditorModel(voice: skill)
        }
        return LibraryState(voices: state)
    }

    /// The importer: a skill imported, one changed upstream, a nameless one
    /// and one too large.
    public static func importer() -> LibraryState {
        let state = window()
        let importer = VoiceImportState()
        let candidates = sampleCandidates()
        var upstream: [String: SkillUpstream] = [:]
        if let work = VoiceID("work-email"), let team = VoiceID("team-words") {
            upstream[candidates[0].id] = .imported(work)
            upstream[candidates[1].id] = .changed(team)
        }
        importer.show(candidates, skippedRoots: [], upstream: upstream)
        state.importer = importer
        return LibraryState(voices: state)
    }

    /// The preview of a skill with no name of its own.
    public static func namelessPreview() -> LibraryState {
        let state = importer()
        if let nameless = state.voices.importer?.candidates.first(where: { $0.folderName == "plain-writing" }) {
            state.voices.importer?.choose(nameless.id)
            state.voices.importer?.previewedID = nameless.id
        }
        return state
    }

    /// Onboarding's step, two skills on.
    public static func step() -> LibraryState { list() }

    /// Actions that do nothing: the renders press nothing.
    public static func actions() -> any VoicePaneActions { InertPaneActions() }

    private static func window() -> VoicesWindowState {
        let state = VoicesWindowState()
        state.show(VoiceCatalog(voices: PopoverFixtures.sampleSkills),
                   enabled: PopoverFixtures.sampleSelection.enabledIDs)
        return state
    }

    private static func sampleCandidates() -> [SkillCandidate] {
        func candidate(_ root: SkillScanner.Root, _ folder: String, _ text: String, others: Int = 0) -> SkillCandidate {
            let path = "/Users/u/.claude/skills/\(folder)/SKILL.md"
            return SkillCandidate(folderName: folder, listedPath: path, root: root,
                                  state: .inside(SkillFile(path: path, bytes: Data(text.utf8), otherEntries: others)))
        }
        return [
            candidate(.claudeSkills, "work-email", "---\nname: Work email\n---\nShort sentences.\n"),
            candidate(.claudeSynced, "team-words", "---\nname: Team words\n---\nWe say 'ship'. Now also 'land'.\n"),
            candidate(.agentsSkills, "plain-writing", "Write plainly. No greetings in a reply.\n"),
            SkillCandidate(folderName: "brand-book", listedPath: "/Users/u/.claude/skills/brand-book/SKILL.md",
                           root: .claudeSkills, state: .unreadable(.tooLarge)),
        ]
    }
}

@MainActor
private final class InertPaneActions: VoicePaneActions {
    func newVoice() {}
    func select(_: VoiceID) {}
    func save(in _: LibraryPlace) {}
    func setOn(_: VoiceID, _: Bool) {}
    func move(_: VoiceID, by _: Int) {}
    func remove(_: VoiceID) {}
    func reload() {}
    func openImporter() {}
    func rescan() {}
    func readOutside(_: String) {}
    func importSelected(in _: LibraryPlace) {}
    func updateSelected() {}
    func closeImporter() {}
    func closeEditor() {}
}
