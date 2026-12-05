//  MemoryPane.swift — Settings › Memory (M9 lane M; PLAN §3.10; DESIGN
//  decisions 223–227).
//
//  Four things, each a statement Glint keeps:
//
//  - **What memory is**, in the owner's words, and how to save one.
//  - **The folder**: chosen with the Open panel, its path, what it means
//    that it may sync — always said, and said more strongly when Glint can
//    see that it does (T31) — and the switch, offered once a folder is
//    chosen.
//  - **The notes**: Glint's own, each with Forget — asked in the row, then
//    unlinked at once, never to the Trash; the notes in `Glint/` this Mac
//    did not save, each with an explicit Use (T32); and the ones not used,
//    with why: forgotten and back, not downloaded, refused.
//  - **What Forget cannot reach**: iCloud's Recently Deleted, Obsidian's file
//    recovery, a sync service's history, Git.
//
//  A note's title is the user's own file name, shown to them here and
//  nowhere else; nothing here quotes a note's words.

import GlintCore
import SwiftUI

public struct MemoryPane: View {
    private let state: MemoryPaneState

    public init(state: MemoryPaneState) {
        self.state = state
    }

    private typealias Pane = Copy.Memory.Pane

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Obsidian.Section.spacing) {
            ObsidianSection(title: Pane.title) {
                MemorySentence(Pane.intro)
                MemorySentence(Pane.howToSave)
            }
            ObsidianSection(title: Pane.folder) {
                ObsidianPanel { folderRows }
                MemorySentence(state.folderSentence)
                MemorySentence(Pane.whereNotesGo)
            }
            ObsidianSection(title: Pane.savedTitle) {
                ObsidianPanel { savedRows }
                if state.catalog.overLimit { MemorySentence(Pane.overLimit) }
                if state.catalog.folderNotDownloaded { MemorySentence(Pane.folderNotDownloaded) }
                if let notice = state.notice {
                    CompanionNoticeRow(glyph: "info.circle", sentence: notice)
                }
                MemorySentence(Pane.forgetReach)
            }
            if !state.catalog.notSavedHere.isEmpty {
                ObsidianSection(title: Pane.notSavedTitle) {
                    ObsidianPanel { notSavedRows }
                    MemorySentence(Pane.notSavedAbout)
                }
            }
            if !unusedRows.isEmpty {
                ObsidianSection(title: Pane.refusedTitle) {
                    ObsidianPanel {
                        ForEach(Array(unusedRows.enumerated()), id: \.offset) { index, row in
                            ObsidianRow(title: row.title, detail: row.detail, separatorAbove: index > 0)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: The folder

    @ViewBuilder
    private var folderRows: some View {
        ObsidianRow(title: Pane.folder, detail: state.folderDetail) {
            HStack(spacing: 8) {
                if state.folder.isReady {
                    Button(Pane.revealFolder) { state.actions?.revealMemoryFolder() }
                        .buttonStyle(ObsidianButtonStyle(.secondary))
                }
                Button(state.folder == .notChosen ? Pane.chooseFolder : Pane.changeFolder) {
                    state.actions?.chooseMemoryFolder()
                }
                .buttonStyle(ObsidianButtonStyle(.secondary))
            }
            .fixedSize()
        }
        ObsidianRow(title: Pane.useMemories, detail: Pane.useMemoriesDetail, separatorAbove: true) {
            Toggle(Pane.useMemories, isOn: Binding(get: { state.isEnabled },
                                                   set: { state.actions?.setMemoryEnabled($0) }))
                .toggleStyle(ObsidianToggleStyle())
                .disabled(!state.canToggle)
        }
    }

    // MARK: The notes

    @ViewBuilder
    private var savedRows: some View {
        if state.catalog.notes.isEmpty {
            ObsidianRow(title: Pane.noneSaved)
        }
        ForEach(Array(state.catalog.notes.enumerated()), id: \.element.id) { index, note in
            if state.confirmingForget == note.id {
                ObsidianRow(title: Pane.forgetQuestion(note.title), separatorAbove: index > 0) {
                    HStack(spacing: 8) {
                        Button(Pane.keep) { state.actions?.cancelForgetMemory() }
                            .buttonStyle(ObsidianButtonStyle(.secondary))
                        Button(Pane.forget) { state.actions?.confirmForgetMemory(note.id) }
                            .buttonStyle(ObsidianButtonStyle(.primary))
                    }
                    .fixedSize()
                }
            } else {
                ObsidianRow(title: note.title, detail: Copy.Memory.links(note.links), separatorAbove: index > 0) {
                    Button(Pane.forget) { state.actions?.askToForgetMemory(note.id) }
                        .buttonStyle(ObsidianButtonStyle(.secondary))
                        .accessibilityLabel(Pane.forgetLabel(note.title))
                }
            }
        }
    }

    @ViewBuilder
    private var notSavedRows: some View {
        ForEach(Array(state.catalog.notSavedHere.enumerated()), id: \.element.id) { index, note in
            ObsidianRow(title: note.title, separatorAbove: index > 0) {
                Button(Pane.use) { state.actions?.useMemory(note.id) }
                    .buttonStyle(ObsidianButtonStyle(.secondary))
                    .accessibilityLabel(Pane.useLabel(note.title))
            }
        }
    }

    /// Everything listed but not used, with why.
    private var unusedRows: [(title: String, detail: String)] {
        state.catalog.cameBack.map { ($0.title, Pane.cameBackTitle) }
            + state.catalog.notDownloaded.map { (MemoryFileName.title(of: $0), Pane.notDownloadedTitle) }
            + state.catalog.refused.map { ($0.title, Pane.refusedReason($0.reason)) }
    }
}

/// A sentence under a section's panel.
private struct MemorySentence: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.WarningLine.self
            Text(text)
                .obsidianType(tokens.size, lineHeight: tokens.lineHeight)
                .foregroundStyle(ObsidianSurface.ink(.detail, on: .base, design: design))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, Tokens.Obsidian.Section.labelInset)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
