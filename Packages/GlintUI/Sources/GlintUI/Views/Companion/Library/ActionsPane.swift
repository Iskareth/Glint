//  ActionsPane.swift — Settings › Actions (M6a; DESIGN §9.5, decision 84,
//  THREAT-MODEL T15).
//
//  What the menu bar's `Actions ▸` held until M6a (D21), with the report the
//  Inspector shows beside it: the file's status — `12 actions`, or
//  `actions.json has 2 problems` — and when it is read; `Reveal actions file`,
//  which shows the file in Finder, writing the built-in defaults first when
//  there is none, and `Reload actions`, which reads it again; why a Reveal
//  wrote nothing; the full report — where the actions came from, a refusal,
//  each issue, what a run found since (`Copy.Actions.reportLines`, paths,
//  keys and counts only, never a value of the file's); and that a visual
//  editor comes in v1.1. The file is read at launch and on Reload only:
//  nothing watches it.
//
//  Plain values in, two actions out: App's `LibrarySettings` reads the
//  actions' board and runs Reveal and Reload (`ActionsWiring`).
//
//  M8 adds act mode's sections (`ActConnectView`): the note an act left at
//  the top, until dismissed; "Connect an action to a tool" under the file;
//  and the residue, word for word, below it (constraint 5).

import GlintCore
import SwiftUI

public struct ActionsPane: View {
    private let report: ActionsLoadReport?
    private let runtimeIssues: [ActionsIssue]
    private let revealFailure: String?
    private let onReveal: @MainActor () -> Void
    private let onReload: @MainActor () -> Void
    /// Act mode's state (M8); `nil` draws the pane as M6a did.
    private let act: ActConnectState?

    public init(report: ActionsLoadReport?, runtimeIssues: [ActionsIssue], revealFailure: String?,
                act: ActConnectState? = nil,
                onReveal: @escaping @MainActor () -> Void, onReload: @escaping @MainActor () -> Void)
    {
        self.report = report
        self.runtimeIssues = runtimeIssues
        self.revealFailure = revealFailure
        self.act = act
        self.onReveal = onReveal
        self.onReload = onReload
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: LibraryLayout.blockSpacing) {
            if let act { ActNoteView(state: act) }
            ObsidianSection(title: Copy.Library.actionsFileSection) {
                ObsidianPanel {
                    ObsidianRow(title: report.map(Copy.Actions.status) ?? Copy.Library.actionsReadWhen,
                                detail: report == nil ? nil : Copy.Library.actionsReadWhen)
                    HStack(spacing: LibraryLayout.buttonGap) {
                        Button(Copy.Actions.reveal) { onReveal() }
                            .buttonStyle(ObsidianButtonStyle(.secondary, on: .panel))
                        Button(Copy.Actions.reload) { onReload() }
                            .buttonStyle(ObsidianButtonStyle(.secondary, on: .panel))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Tokens.Obsidian.Panel.padding)
                    .padding(.bottom, Tokens.Obsidian.Panel.padding)
                }
            }
            if let revealFailure {
                CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: revealFailure)
            }
            let lines = Copy.Actions.reportLines(report, runtimeIssues: runtimeIssues, revealFailure: nil)
            if !lines.isEmpty {
                ObsidianSection(title: Copy.Library.reportSection) {
                    ActionsReportView(lines: lines)
                }
            }
            if let act {
                ActConnectSection(state: act)
                ActResidueSection()
            }
            LibraryQuietLine(text: Copy.Library.visualEditorLater)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
