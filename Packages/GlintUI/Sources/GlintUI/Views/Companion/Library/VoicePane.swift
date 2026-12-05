//  VoicePane.swift — Settings › Skills (M6a, D27; DESIGN §9.5, §13).
//
//  The Voices window's editor and importer, brought into the companion window
//  and re-laid out for its fixed 504 pt content column (D3) rather than hosted
//  at M5's 680–720 pt: one column, master–detail. The voices first
//  (`VoiceList`); a voice's editor in their place, with `‹ Voices` back
//  (`VoiceEditorPanel`); the importer as a flow in the same place — the skills
//  a scan found, then one skill's inert preview with `Import`, `‹ Skills` back
//  (`VoiceImporterPanel`). Which is on show is `LibraryState.mode`. The pane
//  scrolls in the column; the guide field and the preview scroll inside
//  themselves at a fixed height. Nothing here is wider than the column: no
//  split view, no sheet, no system dialog, no minimum frame
//  (`LibraryRenderTests.theVoicePaneFitsTheContentColumn`,
//  `NoVoiceAlertGrepTests`).
//
//  Its questions — unsaved changes before `‹ Voices` or another choice, and
//  `Remove` — are K1's in-window `CompanionConfirmation`, drawn over the pane
//  with nothing beneath it live (D32); leaving the pane or closing the window
//  is asked by the window itself (`LibraryState.confirmationBeforeLeaving`).
//
//  The pieces the Library's views share are `LibraryKit.swift`'s.

import GlintCore
import SwiftUI

public struct VoicePane: View {
    private let state: LibraryState
    private let actions: any VoicePaneActions

    public init(state: LibraryState, actions: any VoicePaneActions) {
        self.state = state
        self.actions = actions
    }

    public var body: some View {
        DesignContextBox { design in
            ZStack(alignment: .topLeading) {
                screen
                    .id(screenID)
                    .transition(ObsidianMotion.stepTransition(reduceMotion: design.reduceMotion))
            }
            .animation(ObsidianMotion.stepAnimation(reduceMotion: design.reduceMotion), value: screenID)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .companionConfirmation(state.question, onKeep: { state.keep() },
                                   onDiscard: { state.discard()?.run(on: actions) })
        }
    }

    @ViewBuilder
    private var screen: some View {
        switch state.mode {
        case .list:
            VoiceList(state: state, actions: actions)
        case .editor:
            if let editor = state.voices.editor {
                VoiceEditorPanel(state: state, editor: editor, actions: actions, place: .pane)
            }
        case .importer, .preview:
            if let importer = state.voices.importer {
                VoiceImporterPanel(state: state, importer: importer, actions: actions, place: .pane)
            }
        }
    }

    /// One identity per screen, so a change of screen is a new view with
    /// the step transition (DESIGN §13.6) — and typing in the editor, or a
    /// new voice's first Save, is not: the editor keeps its focus.
    private var screenID: String {
        switch state.mode {
        case .list: "list"
        case .editor: "editor"
        case .importer: "importer"
        case let .preview(id): "preview:" + id
        }
    }
}
