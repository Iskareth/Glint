//  VoiceEditorPanel.swift — one skill's editor, in the list's place (M6a,
//  D27; M9 lane S; DESIGN §9.5, decisions 95 and 98).
//
//  `‹ Your skills` back to the list; the name, the description (shown only
//  here, never sent) and — for a skill already saved — its switch in a
//  panel; the instructions in `PlainTextEditor` — plain text, every
//  substitution off, so what is typed is what is sent — at a fixed 180 pt
//  that scrolls inside itself, with the live `n / 20,000` counter beneath,
//  counted as the parser counts (`VoiceEditorModel`); the parser's refusal of
//  what Save would write, and the budget's when the skill is on and its new
//  text would put the skills on over 30,000 together; then `Remove` (to the
//  Trash, asked every time) and `Save` (⌘S, offered only when the file would
//  parse, the budget holds and something changed).
//
//  On onboarding's step the panel is compact (`LibraryPlace.isCompact`): the
//  name and the instructions, and `Save`, which turns the skill on.

import GlintCore
import SwiftUI

struct VoiceEditorPanel: View {
    let state: LibraryState
    @Bindable var editor: VoiceEditorModel
    let actions: any VoicePaneActions
    let place: LibraryPlace

    private var voices: VoicesWindowState { state.voices }
    /// The budget's refusal of what Save would write (M9), or nil.
    private var budgetProblem: String? { voices.budgetProblem(for: editor) }

    var body: some View {
        VStack(alignment: .leading, spacing: LibraryLayout.blockSpacing) {
            if !place.isCompact {
                LibraryBackLink(title: Copy.Library.backToVoices) { state.back()?.run(on: actions) }
            }
            ObsidianPanel {
                ObsidianRow(title: Copy.Voices.nameLabel) {
                    LibraryTextField(label: Copy.Voices.nameLabel, text: $editor.name)
                        .frame(width: LibraryLayout.fieldWidth)
                }
                if !place.isCompact {
                    ObsidianRow(title: Copy.Voices.descriptionLabel, detail: Copy.Voices.descriptionHelp,
                                separatorAbove: true) {
                        LibraryTextField(label: Copy.Voices.descriptionLabel, text: $editor.summary)
                            .frame(width: LibraryLayout.fieldWidth)
                    }
                    if let id = editor.voiceID {
                        ObsidianRow(title: Copy.Skills.onLabel, detail: Copy.Skills.onHelp, separatorAbove: true) {
                            Toggle(Copy.Skills.switchLabel(editor.name),
                                   isOn: Binding(get: { voices.isOn(id) }, set: { actions.setOn(id, $0) }))
                                .toggleStyle(ObsidianToggleStyle())
                        }
                    }
                }
            }
            ObsidianSection(title: Copy.Voices.guideLabel) {
                VStack(alignment: .leading, spacing: LibraryLayout.lineSpacing) {
                    LibraryTextWell(height: LibraryLayout.guideHeight) {
                        PlainTextEditor(text: $editor.guide, accessibilityLabel: Copy.Voices.guideLabel)
                    }
                    GuideCounter(counter: editor.counter, isOverCap: editor.isOverCap)
                    LibraryQuietLine(text: Copy.Voices.guideHelp)
                }
            }
            ForEach(editor.problems, id: \.self) { problem in
                CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: problem)
            }
            if let budgetProblem {
                CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: budgetProblem)
            }
            if let message = voices.message {
                CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: message)
            }
            buttons
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var buttons: some View {
        HStack(spacing: LibraryLayout.buttonGap) {
            if !place.isCompact, editor.voiceID != nil {
                Button(Copy.Voices.remove) { state.askToRemove() }
                    .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
            }
            Spacer(minLength: 0)
            // No return glyph: ⏎ in the instructions is a new line, not Save.
            Button(Copy.Voices.save) { actions.save(in: place) }
                .buttonStyle(ObsidianButtonStyle(.primary, on: .base, returnGlyph: false))
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!editor.canSave || budgetProblem != nil)
        }
    }
}

/// `1,234 / 20,000` under the guide, as a readout (D39); over the cap it says
/// so in words and a glyph too, so the state never rests on brightness or
/// colour alone (DESIGN §10).
struct GuideCounter: View {
    let counter: String
    let isOverCap: Bool

    var body: some View {
        DesignContextBox { design in
            let readout = Tokens.Obsidian.Readout.self
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Obsidian.WarningLine.glyphGap) {
                if isOverCap {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: Tokens.Obsidian.WarningLine.glyphSize))
                        .foregroundStyle(ObsidianSurface.ink(.glyph, on: .base, design: design))
                        .accessibilityHidden(true)
                    Text(Copy.Library.overTheLimit)
                        .obsidianType(Tokens.Obsidian.WarningLine.size, lineHeight: Tokens.Obsidian.WarningLine.lineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.row, on: .base, design: design))
                }
                Spacer(minLength: 0)
                Text(counter)
                    .obsidianType(readout.size, .medium, lineHeight: readout.lineHeight,
                                  tracking: readout.tracking, uppercase: true, tabular: true)
                    .foregroundStyle(ObsidianSurface.ink(isOverCap ? .row : .readout, on: .base, design: design))
            }
            .accessibilityElement(children: .combine)
        }
    }
}
