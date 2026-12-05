//  VoiceList.swift — Settings › Skills' first screen: the skills (M6a, D27;
//  M9 lane S; DESIGN §9.5).
//
//  `New`, `Import…` and `Reload` above; then the skills **on**, in the order
//  they are sent — the first wins where two disagree — each with its switch
//  and, when there are two or more, `↑` and `↓` to move it; the readout of
//  what they come to together, `12,400 / 30,000`, saying `Over the limit` in
//  words past it; then the skills **off**, by name, each with its switch.
//  Every row opens the skill's editor. The files that are not offered sit
//  under `Not loaded`, each with why; a folder Glint cannot use, or the last
//  thing that did not happen — a switch refused over the budget among them —
//  is a notice; and a line says where skills made on claude.ai come from
//  (PLAN §4.3). The folder is read at launch, after Glint's own writes and on
//  `Reload` — nothing watches it, so nothing changes the list behind the
//  user's back.

import GlintCore
import SwiftUI

struct VoiceList: View {
    let state: LibraryState
    let actions: any VoicePaneActions

    private var voices: VoicesWindowState { state.voices }

    var body: some View {
        VStack(alignment: .leading, spacing: LibraryLayout.blockSpacing) {
            buttons
            if voices.voices.isEmpty {
                ObsidianPanel { ObsidianRow(title: Copy.Voices.empty) }
            } else {
                onSection
                if !voices.offVoices.isEmpty { offSection }
            }
            if let problem = voices.folderProblem {
                CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: Copy.Voices.folderProblem(problem))
            }
            if let message = voices.message {
                CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: message)
            }
            if !voices.problems.isEmpty {
                ObsidianSection(title: Copy.Voices.problemsTitle) {
                    ObsidianPanel {
                        ForEach(Array(voices.problems.enumerated()), id: \.element.id) { index, problem in
                            ObsidianRow(title: problem.fileName, detail: Copy.Voices.reason(problem.reason),
                                        separatorAbove: index > 0)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Copy.Voices.problemRow(problem))
                        }
                    }
                }
            }
            LibraryQuietLine(text: Copy.Library.syncedFolder)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var buttons: some View {
        HStack(spacing: LibraryLayout.buttonGap) {
            Button(Copy.Voices.new) { voices.choose(.newVoice)?.run(on: actions) }
                .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
            Button(Copy.Voices.importSkill) { voices.choose(.importer)?.run(on: actions) }
                .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
            Spacer(minLength: 0)
            Button(Copy.Voices.reload) { actions.reload() }
                .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
                .help(Copy.Voices.reloadHelp)
        }
    }

    // MARK: - On, in order

    private var onSection: some View {
        let enabled = voices.enabledVoices
        let unloadable = voices.unloadable
        return ObsidianSection(title: Copy.Skills.onSection) {
            VStack(alignment: .leading, spacing: LibraryLayout.lineSpacing) {
                ObsidianPanel {
                    if enabled.isEmpty, unloadable.isEmpty {
                        ObsidianRow(title: Copy.Skills.noneOn)
                    } else {
                        ForEach(Array(enabled.enumerated()), id: \.element.id) { index, voice in
                            row(voice, separatorAbove: index > 0, place: (index, enabled.count))
                        }
                        // On, and no longer loading: said, and turned off
                        // here — never left out in silence.
                        ForEach(Array(unloadable.enumerated()), id: \.element.id) { index, problem in
                            unloadableRow(problem, separatorAbove: index > 0 || !enabled.isEmpty)
                        }
                    }
                }
                if !enabled.isEmpty {
                    GuideCounter(counter: Copy.Skills.budget(voices.budgetLength), isOverCap: voices.isOverBudget)
                    if enabled.count > 1 { LibraryQuietLine(text: Copy.Skills.orderHelp) }
                }
            }
        }
    }

    // MARK: - Off

    private var offSection: some View {
        ObsidianSection(title: Copy.Skills.offSection) {
            ObsidianPanel {
                ForEach(Array(voices.offVoices.enumerated()), id: \.element.id) { index, voice in
                    row(voice, separatorAbove: index > 0, place: nil)
                }
            }
        }
    }

    /// One skill: its name and description, then — for a skill on among
    /// others — `↑` and `↓`, its switch, and the chevron that opens its
    /// editor (a click on the row opens it too). The switch sends the change;
    /// what it shows follows what App did, so a refused switch-on stays off.
    private func row(_ voice: Voice, separatorAbove: Bool, place: (index: Int, count: Int)?) -> some View {
        let open = { voices.choose(.voice(voice.id))?.run(on: actions) }
        return ObsidianRow(title: voice.name, detail: voice.summary.isEmpty ? nil : voice.summary,
                           separatorAbove: separatorAbove) {
            HStack(spacing: LibraryLayout.buttonGap) {
                if let place, place.count > 1 {
                    MoveButton(glyph: "chevron.up", label: Copy.Skills.moveUp(voice.name),
                               enabled: place.index > 0) { actions.move(voice.id, by: -1) }
                    MoveButton(glyph: "chevron.down", label: Copy.Skills.moveDown(voice.name),
                               enabled: place.index < place.count - 1) { actions.move(voice.id, by: 1) }
                }
                Toggle(Copy.Skills.switchLabel(voice.name),
                       isOn: Binding(get: { voices.isOn(voice.id) }, set: { actions.setOn(voice.id, $0) }))
                    .toggleStyle(ObsidianToggleStyle())
                Button { open() } label: { LibraryRowChevron().padding(4) }
                    .buttonStyle(LibraryRowButtonStyle())
                    .accessibilityLabel(Copy.Library.editVoice(voice.name))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { open() }
    }

    /// A skill on whose file no longer loads: its file's name, `Can't be
    /// loaded`, and its switch, on, to turn it off.
    private func unloadableRow(_ problem: VoiceProblem, separatorAbove: Bool) -> some View {
        let id = VoiceID(String(problem.fileName.dropLast(3)))
        return ObsidianRow(title: problem.fileName, detail: Copy.Skills.notLoaded, separatorAbove: separatorAbove) {
            if let id {
                Toggle(Copy.Skills.switchLabel(problem.fileName),
                       isOn: Binding(get: { voices.isOn(id) }, set: { actions.setOn(id, $0) }))
                    .toggleStyle(ObsidianToggleStyle())
            }
        }
    }
}

/// `↑` / `↓` beside a skill on: one place in the order.
private struct MoveButton: View {
    let glyph: String
    let label: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: glyph)
                .font(.system(size: Tokens.Obsidian.Picker.chevronSize, weight: .semibold))
                .accessibilityHidden(true)
        }
        .buttonStyle(ObsidianButtonStyle(.link, on: .panel))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}
