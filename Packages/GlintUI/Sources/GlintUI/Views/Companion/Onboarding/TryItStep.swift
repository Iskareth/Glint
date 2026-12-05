//  TryItStep.swift — the guided first rewrite (M6a lane O; D29, D30, D44).
//
//  Glint never acts on its own windows, so the rewrite happens in the practice
//  helper — a separate small app holding a sample email — and this step is
//  its instructions and its checklist:
//
//    · with the grant missing, or no AI ready, one empty state with the one
//      way forward (`Allow Accessibility`, `Set up an AI`);
//    · otherwise `Open the practice email`, the four items ticking as the
//      Coordinator reports them (`TryItProgress`), the disclosure that a real
//      rewrite spends a little of the user's plan — said before it starts —
//      and, once done, `That's it. ⌘Z undoes a rewrite in any app.`;
//    · with the spark paused, the same steps with item 1 naming the shortcut,
//      which still works, and `Turn the spark on` (D44).
//
//  The rows mark their state with a shape — a tick, a dot in a ring, a ring —
//  and say it to VoiceOver, never by brightness alone (DESIGN §10).

import SwiftUI

public struct TryItStepView: View {
    private let state: OnboardingState
    private let actions: any OnboardingActions

    public init(state: OnboardingState, actions: any OnboardingActions) {
        self.state = state
        self.actions = actions
    }

    /// The empty states' height: centred in the column's visible band.
    static let emptyStateHeight: CGFloat = 340

    public var body: some View {
        switch state.readiness {
        case .needsAccessibility:
            CompanionEmptyState(
                title: Copy.Onboarding.needsAccessibilityTitle,
                sentence: Copy.Onboarding.needsAccessibilitySentence,
                action: CompanionAction(Copy.Onboarding.needsAccessibilityAction) { actions.showPermissions() }
            )
            .frame(height: Self.emptyStateHeight)
        case .needsEngine:
            CompanionEmptyState(
                title: Copy.Onboarding.needsEngineTitle,
                sentence: Copy.Onboarding.needsEngineSentence,
                action: CompanionAction(Copy.Onboarding.needsEngineAction) { actions.showChooseAI() }
            )
            .frame(height: Self.emptyStateHeight)
        case .ready, .sparkPaused:
            steps
        }
    }

    private var steps: some View {
        DesignContextBox { design in
            let welcome = Tokens.Obsidian.Welcome.self
            let rhythm = Tokens.Obsidian.Rhythm.self
            VStack(alignment: .leading, spacing: rhythm.section) {
                VStack(alignment: .leading, spacing: rhythm.group) {
                    Text(Copy.Onboarding.tryItIntro(state.invocation))
                        .obsidianType(welcome.bodySize, lineHeight: welcome.bodyLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.strong, on: .base, design: design))
                        .fixedSize(horizontal: false, vertical: true)
                    Button(Copy.Onboarding.openPracticeEmail) { actions.openPracticeEmail() }
                        .buttonStyle(ObsidianButtonStyle(.primary, on: .base, returnGlyph: false))
                }
                VStack(alignment: .leading, spacing: rhythm.group) {
                    checklist
                    if state.readiness == .sparkPaused {
                        CompanionNoticeRow(glyph: "pause.circle", sentence: Copy.Onboarding.sparkPaused,
                                           action: CompanionAction(Copy.Onboarding.turnSparkOn) { actions.turnSparkOn() })
                    }
                    if state.progress.isComplete {
                        CompanionNoticeRow(glyph: "checkmark.circle", sentence: Copy.Onboarding.tryItComplete)
                    }
                    Text(state.simulated ? Copy.Onboarding.disclosureSimulated : Copy.Onboarding.disclosure(state.engine))
                        .obsidianType(Tokens.Obsidian.WarningLine.size, lineHeight: Tokens.Obsidian.WarningLine.lineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.detail, on: .base, design: design))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var checklist: some View {
        ObsidianPanel {
            ForEach(TryItProgress.Item.allCases, id: \.self) { item in
                TryItChecklistRow(
                    title: item == .select && state.readiness == .sparkPaused
                        ? Copy.Onboarding.itemWhilePaused(state.invocation) : Copy.Onboarding.item(item),
                    state: state.progress.state(of: item),
                    separatorAbove: item != .select
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Copy.Onboarding.checklistLabel)
    }
}

/// One checklist item: its state's mark and its words.
struct TryItChecklistRow: View {
    let title: String
    let state: TryItProgress.ItemState
    let separatorAbove: Bool

    /// A shape for each state, so the state never rests on brightness.
    nonisolated static func glyph(_ state: TryItProgress.ItemState) -> String {
        switch state {
        case .done: "checkmark.circle.fill"
        case .current: "smallcircle.filled.circle"
        case .upcoming: "circle"
        }
    }

    var body: some View {
        DesignContextBox { design in
            let panel = Tokens.Obsidian.Panel.self
            let role: ObsidianInk = state == .upcoming ? .detail : .row
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: Self.glyph(state))
                    .font(.system(size: panel.titleSize))
                    .foregroundStyle(ObsidianSurface.ink(state == .upcoming ? .ring : .row, on: .panel, design: design))
                    .accessibilityHidden(true)
                Text(title)
                    .obsidianType(panel.titleSize, state == .current ? .semibold : .regular,
                                  lineHeight: panel.titleLineHeight)
                    .foregroundStyle(ObsidianSurface.ink(role, on: .panel, design: design))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, panel.padding)
            .padding(.vertical, 10)
            .overlay(alignment: .top) {
                if separatorAbove {
                    Rectangle()
                        .fill(ObsidianSurface.separator(on: .panel, design: design).color)
                        .frame(height: ObsidianSurface.hairlineWidth(design))
                        .padding(.leading, panel.separatorInset)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title + ", " + Copy.Onboarding.itemState(state))
        }
    }
}
