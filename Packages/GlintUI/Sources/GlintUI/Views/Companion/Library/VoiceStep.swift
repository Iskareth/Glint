//  VoiceStep.swift — onboarding's step 5, Your skills (M6a's Your voice; M9
//  lane S; DESIGN §9.5). The step's raw id stays `voice` (`OnboardingStep`).
//
//  What a skill is, and the two ways to make one — `Import a skill…` and
//  `Write one…` — which open the same importer and editor as Settings ›
//  Skills inline, under the buttons, compact (`LibraryPlace.step`). A skill
//  imported or saved here is turned on, and the step says so: `Using
//  '{name}'` — or, when the budget would not turn it on, says why, under
//  the buttons. Under them, memory, said before anything is saved — the
//  owner's disclosure (PLAN §3.10) — and where it is set up. Skipping is the
//  footer's `Continue`; leaving with unsaved changes is asked by the window,
//  as from the pane.
//
//  The buttons do not open anything themselves: they ask for the voices'
//  start (`onStart`), which App runs through the voices' one way in
//  (`AppModel.openVoices` → `LibrarySettings.open(start:)`), so a choice made
//  over unsaved changes asks first, as `New` does.

import GlintCore
import SwiftUI

public struct VoiceStep: View {
    private let state: LibraryState
    private let actions: any VoicePaneActions
    private let onStart: @MainActor (VoicesWindowState.Start) -> Void

    public init(state: LibraryState, actions: any VoicePaneActions,
                onStart: @escaping @MainActor (VoicesWindowState.Start) -> Void)
    {
        self.state = state
        self.actions = actions
        self.onStart = onStart
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Obsidian.Rhythm.section) {
            VStack(alignment: .leading, spacing: Tokens.Obsidian.Rhythm.group) {
                VStack(alignment: .leading, spacing: Tokens.Obsidian.Rhythm.line) {
                    LibraryParagraph(text: Copy.Voices.onboardingIntro)
                    LibraryQuietLine(text: Copy.Voices.onboardingDetail)
                }
                HStack(spacing: LibraryLayout.buttonGap) {
                    Button(Copy.Voices.onboardingImport) { onStart(.importer) }
                        .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
                    Button(Copy.Voices.onboardingWrite) { onStart(.newVoice) }
                        .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
                }
                if let using = Copy.Library.using(state.usingNames) {
                    CompanionNoticeRow(glyph: "checkmark.circle", sentence: using)
                }
            }
            panel
            memory
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .companionConfirmation(state.question, onKeep: { state.keep() },
                               onDiscard: { state.discard()?.run(on: actions) })
    }

    /// Memory, as the step says it: what a memory is, where it is kept, when
    /// it is sent — before anything is saved — and where it is set up. A
    /// row of words, nothing to switch here (lane M's Settings › Memory).
    private var memory: some View {
        ObsidianSection(title: Copy.Skills.memoryTitle) {
            ObsidianPanel {
                ObsidianRow(title: Copy.Skills.memoryDisclosure, detail: Copy.Skills.memorySetUp)
            }
        }
    }

    /// Under the buttons: the editor or the importer while one is open,
    /// each saying its own sentences; otherwise the last sentence an action
    /// left — above all why the budget would not turn on a skill the step
    /// just made, set once the editor or importer has closed (`made(_:in:)`
    /// [App]; the M9 review, finding S1). Only here on the buttons, so the
    /// editor's own sentence is never drawn twice.
    @ViewBuilder
    private var panel: some View {
        switch state.mode {
        case .list:
            if let message = state.voices.message {
                CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: message)
            }
        case .editor:
            if let editor = state.voices.editor {
                VoiceEditorPanel(state: state, editor: editor, actions: actions, place: .step)
            }
        case .importer, .preview:
            if let importer = state.voices.importer {
                VoiceImporterPanel(state: state, importer: importer, actions: actions, place: .step)
            }
        }
    }
}
