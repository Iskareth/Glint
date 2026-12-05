//  PrivacyPane.swift — Settings › Privacy (M6a lane H; PLAN §4.10,
//  THREAT-MODEL §7).
//
//  Four sections, each a statement Glint can keep:
//
//  - **What Glint sends**: the popover's What's sent rows as standing
//    sentences (`Copy.Housekeeping.sentRows`), what is never sent, and a
//    pointer to What's sent, which says it for each turn.
//  - **On this Mac**: everything Glint keeps on disk (`StoredLocation`) —
//    the settings, the voices folder, `actions.json`, the pinned
//    conversations, the system prompt, Codex's own files and the empty
//    working folders — each saying what it holds where its title does not,
//    with `Reveal in Finder` — Finder selects it, nothing is opened — or
//    `Nothing here yet`; and the recent answers, kept in memory only, with
//    `Forget recent answers` (the menu bar's, the same call).
//  - **Permissions**: Accessibility and Screen & System Audio Recording, each
//    with its status as a readout. Nothing here prompts: Accessibility opens
//    System Settings' pane, and `Set up…` opens the Screenshots window, whose
//    `Allow…` is the only screen-recording prompt (PLAN §3.11 c7).
//  - **Logging**: no log file (owner, 2026-10-10, O9).

import GlintCore
import SwiftUI

public struct PrivacyPane: View {
    private let state: HousekeepingState
    private let actions: any HousekeepingActions

    public init(state: HousekeepingState, actions: any HousekeepingActions) {
        self.state = state
        self.actions = actions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Obsidian.Section.spacing) {
            ObsidianSection(title: Copy.Housekeeping.whatsSentTitle) {
                ObsidianPanel { sentRows }
                HousekeepingSentence(Copy.Housekeeping.whatsSentPointer)
            }
            ObsidianSection(title: Copy.Housekeeping.onThisMacTitle) {
                ObsidianPanel { storedRows }
                if state.recentAnswersForgotten {
                    CompanionNoticeRow(glyph: "checkmark.circle", sentence: Copy.Housekeeping.recentAnswersForgotten)
                }
            }
            ObsidianSection(title: Copy.Housekeeping.permissionsTitle) {
                ObsidianPanel { permissionRows }
            }
            ObsidianSection(title: Copy.Housekeeping.loggingTitle) {
                HousekeepingSentence(Copy.Housekeeping.logging)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: What Glint sends

    private var sentRows: some View {
        DesignContextBox { design in
            let panel = Tokens.Obsidian.Panel.self
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Copy.Housekeeping.sentRows, id: \.self) { sentence in
                    Text(sentence)
                        .obsidianType(panel.titleSize, lineHeight: panel.titleLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(Copy.Housekeeping.neverSent)
                    .obsidianType(panel.titleSize, .semibold, lineHeight: panel.titleLineHeight)
                    .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            .padding(panel.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: On this Mac

    @ViewBuilder
    private var storedRows: some View {
        ForEach(Array(state.locations.enumerated()), id: \.element.id) { index, row in
            ObsidianRow(title: row.location.title, detail: row.detail, separatorAbove: index > 0) {
                Button(Copy.Housekeeping.revealInFinder) { actions.reveal(row.location) }
                    .buttonStyle(ObsidianButtonStyle(.secondary))
                    .disabled(!row.canReveal)
                    .accessibilityLabel(Copy.Housekeeping.revealLabel(row.location))
            }
        }
        ObsidianRow(title: Copy.Housekeeping.recentAnswers,
                    detail: Copy.Housekeeping.recentAnswersDetail(capacity: RecallList.defaultCapacity),
                    separatorAbove: true)
        {
            Button(Copy.Conversations.forgetRecentAnswers) { actions.forgetRecentAnswers() }
                .buttonStyle(ObsidianButtonStyle(.secondary))
        }
    }

    // MARK: Permissions

    @ViewBuilder
    private var permissionRows: some View {
        ObsidianRow(title: Copy.Housekeeping.accessibility, detail: Copy.Housekeeping.accessibilityDetail) {
            PermissionAccessory(allowed: state.accessibilityAllowed) {
                Button(Copy.Housekeeping.openSystemSettings) { actions.openAccessibilitySettings() }
                    .buttonStyle(ObsidianButtonStyle(.secondary))
            }
        }
        ObsidianRow(title: Copy.Housekeeping.screenRecording, detail: Copy.Housekeeping.screenRecordingDetail,
                    separatorAbove: true)
        {
            PermissionAccessory(allowed: state.screenRecordingAllowed) {
                Button(Copy.Housekeeping.setUpScreenshots) { actions.setUpScreenshots() }
                    .buttonStyle(ObsidianButtonStyle(.secondary))
            }
        }
    }
}

/// A permission's status as a readout — the dot a shape and the words saying
/// it too (DESIGN §10) — beside its one action.
private struct PermissionAccessory<Action: View>: View {
    let allowed: Bool
    let action: Action

    init(allowed: Bool, @ViewBuilder action: () -> Action) {
        self.allowed = allowed
        self.action = action()
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            StatusReadout(allowed ? .detected : .missing, text: Copy.Housekeeping.permissionReadout(allowed),
                          on: .panel)
            action
        }
        .fixedSize()
    }
}
