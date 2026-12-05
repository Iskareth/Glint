//  DoneStep.swift — onboarding's seventh screen, outside the timeline (M6a
//  lane O; D5, D17, LD4).
//
//  What was set up, as four readouts — the AI, Accessibility, the shortcut,
//  the voice — then where Glint lives, the login item, and `Done`, which ⏎
//  runs and which alone completes onboarding:
//
//    · `Open Glint when you log in` is a **pre-checked** box, offered only
//      when Glint runs from `/Applications` (D17, LD4, built literally), and
//      applied only by `Done` — leaving it checked changes nothing until then;
//      anywhere else the row says to move Glint there first;
//    · when something the menu bar's dot stands for is missing, one sentence
//      says the dot stays until it is fixed — onboarding finishes anyway
//      (PLAN §7 M6a: "completes even with no engine installed").

import SwiftUI

public struct DoneStepView: View {
    @Bindable private var state: OnboardingState
    private let actions: any OnboardingActions

    public init(state: OnboardingState, actions: any OnboardingActions) {
        self.state = state
        self.actions = actions
    }

    /// The summary's column: narrower than Welcome's body, so the readouts
    /// read as one block.
    static let columnWidth: CGFloat = 440

    public var body: some View {
        DesignContextBox { design in
            let welcome = Tokens.Obsidian.Welcome.self
            VStack(spacing: 0) {
                Text(state.summary.dotStays ? Copy.Onboarding.doneTitleMissing : Copy.Onboarding.doneTitle)
                    .obsidianType(welcome.titleSize, .semibold, lineHeight: welcome.titleLineHeight,
                                  tracking: welcome.titleTracking)
                    .foregroundStyle(ObsidianSurface.ink(.primary, on: .base, design: design))
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: Tokens.Obsidian.Rhythm.group) {
                    summary
                    loginItem
                    Text(Copy.Onboarding.menuBarHome)
                        .obsidianType(welcome.bodySize, lineHeight: welcome.bodyLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.strong, on: .base, design: design))
                    if state.summary.dotStays {
                        CompanionNoticeRow(glyph: "exclamationmark.circle", sentence: Copy.Onboarding.dotStays)
                    }
                }
                .frame(width: Self.columnWidth)
                .padding(.top, Tokens.Obsidian.Rhythm.section)
                Button(Copy.Onboarding.done) { actions.finish() }
                    .buttonStyle(ObsidianButtonStyle(.primary, on: .base))
                    .keyboardShortcut(.defaultAction)
                    .padding(.top, Tokens.Obsidian.Rhythm.section)
            }
            .frame(maxWidth: .infinity)
            .frame(height: OnboardingShellLayout.footerBand.upperBound)
        }
    }

    private var summary: some View {
        ObsidianPanel {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(state.summary.rows.enumerated()), id: \.offset) { _, row in
                    StatusReadout(row.state, text: row.text, on: .panel)
                }
            }
            .padding(Tokens.Obsidian.Panel.padding)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Copy.Onboarding.summaryLabel)
    }

    @ViewBuilder
    private var loginItem: some View {
        if OnboardingState.offersOpenAtLogin(state.installLocation) {
            ObsidianPanel {
                ObsidianRow(title: Copy.Onboarding.openAtLogin) {
                    Toggle(Copy.Onboarding.openAtLogin, isOn: $state.openAtLogin)
                        .toggleStyle(ObsidianToggleStyle())
                }
            }
        } else {
            CompanionNoticeRow(glyph: "info.circle", sentence: Copy.Onboarding.openAtLoginMoveFirst)
        }
    }
}
