//  OnboardingShell.swift — the frame around every onboarding screen (M6a, D2,
//  D5, D8; DESIGN §13).
//
//  The shell draws what every step shares and nothing a step owns:
//
//    · the three corner ticks (the traffic lights hold the fourth corner);
//    · on a step with a footer, the step's title at the top of the column — as
//      Settings draws a pane's — the step's content scrolling beneath it
//      (`ObsidianScrollColumn`), and the footer: `Back` and the primary
//      `Continue`, which ⏎ runs (`OnboardingFlow.footer`). No step gates Continue;
//    · on Welcome and Done, nothing but the ticks and the timeline: Welcome
//      draws its own centred Continue and title (the mockup), and Done has
//      nothing to go on to. Their content gets the whole window, unclipped,
//      so Welcome's halo rings can reach past its column;
//    · the timeline along the bottom (`StepTimeline`): the six steps, the
//      current one lit, the ones the user has been on done, the rest
//      upcoming (D5). Done is a seventh screen outside it, where every step
//      the user walked reads done and none is current.
//
//  Which buttons the footer has, and each step's place on the timeline, are
//  values here (`footerLayout`, `timelineItems`) so the tests read what the
//  view draws.

import SwiftUI

public struct OnboardingShell<Content: View>: View {
    private let route: CompanionRoute
    private let visited: Set<OnboardingStep>
    private let onBack: () -> Void
    private let onContinue: () -> Void
    private let content: Content

    public init(route: CompanionRoute, visited: Set<OnboardingStep>,
                onBack: @escaping () -> Void, onContinue: @escaping () -> Void,
                @ViewBuilder content: () -> Content)
    {
        self.route = route
        self.visited = visited
        self.onBack = onBack
        self.onContinue = onContinue
        self.content = content()
    }

    // MARK: - Values

    /// The footer on `route`, or nil for none: Welcome and Done draw none
    /// (`OnboardingFlow.footer`), and Back goes where there is a step before.
    public nonisolated static func footerLayout(for route: CompanionRoute) -> OnboardingShellFooter? {
        guard OnboardingFlow.footer(for: route) == .backAndContinue else { return nil }
        return OnboardingShellFooter(showsBack: OnboardingFlow.previous(before: route) != nil,
                                     showsContinue: OnboardingFlow.next(after: route) != nil)
    }

    /// The timeline on `route`: every step, numbered, with S1's titles —
    /// current where the route is that step, done where the user has been,
    /// upcoming otherwise. Empty outside onboarding.
    public nonisolated static func timelineItems(route: CompanionRoute, visited: Set<OnboardingStep>) -> [TimelineItem] {
        switch route {
        case .settings:
            return []
        case .onboarding, .onboardingDone:
            return OnboardingStep.allCases.map { step in
                let state: TimelineItemState = if route == .onboarding(step) {
                    .current
                } else if visited.contains(step) {
                    .done
                } else {
                    .upcoming
                }
                return TimelineItem(number: step.number, title: step.title, state: state)
            }
        }
    }

    /// The title a step with a footer is drawn under: the step's own.
    nonisolated static func title(for route: CompanionRoute) -> String? {
        guard footerLayout(for: route) != nil, case let .onboarding(step) = route else { return nil }
        return step.title
    }

    // MARK: - Body

    public var body: some View {
        DesignContextBox { design in
            let window = Tokens.Obsidian.Window.size
            ZStack(alignment: .top) {
                CornerTicks()
                if let footer = Self.footerLayout(for: route) {
                    column(footer: footer, design: design)
                } else {
                    content
                        .frame(width: window.width, height: window.height, alignment: .top)
                }
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    StepTimeline(items: Self.timelineItems(route: route, visited: visited))
                        .accessibilityLabel(Copy.Shell.timelineLabel)
                        .padding(.bottom, Tokens.Obsidian.Timeline.bottom)
                }
            }
            .frame(width: window.width, height: window.height)
        }
    }

    /// The title, the scrolling content and the footer, in the column; the
    /// footer's foot on the column's, title or not. The scroll view alone runs
    /// the window's width, so a scroller stands beside the column
    /// (`ObsidianScrollColumn`).
    private func column(footer: OnboardingShellFooter, design: DesignContext) -> some View {
        typealias Layout = OnboardingShellLayout
        let column = Tokens.Obsidian.Onboarding.self
        let window = Tokens.Obsidian.Window.size
        let titleHeight = Tokens.Obsidian.Content.titleLineHeight
        let title = Self.title(for: route)
        let titleBand = title == nil ? 0 : titleHeight + Layout.titleGap
        let scrollHeight = column.contentHeight - titleBand - Layout.footerGap - Layout.footerHeight
        return VStack(spacing: 0) {
            if let title {
                Text(title)
                    .obsidianType(Tokens.Obsidian.Content.titleSize, .semibold,
                                  tracking: Tokens.Obsidian.Content.titleTracking)
                    .foregroundStyle(ObsidianSurface.ink(.primary, on: .base, design: design))
                    .frame(width: column.contentWidth, height: titleHeight, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, Layout.titleGap)
            }
            ObsidianScrollColumn(width: column.contentWidth, leading: (window.width - column.contentWidth) / 2,
                                 height: scrollHeight) {
                content
            }
            footerBar(footer)
                .frame(width: column.contentWidth)
                .padding(.top, Layout.footerGap)
        }
        .frame(width: window.width, alignment: .top)
        .padding(.top, column.contentTop)
    }

    private func footerBar(_ footer: OnboardingShellFooter) -> some View {
        HStack(spacing: 0) {
            if footer.showsBack {
                Button(Copy.Shell.back) { onBack() }
                    .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
            }
            Spacer(minLength: 0)
            if footer.showsContinue {
                Button(Copy.Shell.continueTitle) { onContinue() }
                    .buttonStyle(ObsidianButtonStyle(.primary, on: .base))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(height: OnboardingShellLayout.footerHeight)
    }

}

/// The footer's buttons on one onboarding screen (`OnboardingShell.footerLayout`).
public struct OnboardingShellFooter: Sendable, Equatable {
    public let showsBack: Bool
    public let showsContinue: Bool

    public init(showsBack: Bool, showsContinue: Bool) {
        self.showsBack = showsBack
        self.showsContinue = showsContinue
    }
}

/// Where things sit in the window. The column is `Tokens.Obsidian.Onboarding`;
/// the title is drawn as Settings draws a pane's.
enum OnboardingShellLayout {
    static let footerHeight = Tokens.Obsidian.PrimaryButton.size.height
    /// Between the scrolling content and the footer.
    static let footerGap: CGFloat = 16
    /// Between the title and the content.
    static let titleGap: CGFloat = 20
    /// The footer's band, from the window's top: the column's last
    /// `footerHeight` points.
    static var footerBand: ClosedRange<CGFloat> {
        let bottom = Tokens.Obsidian.Onboarding.contentTop + Tokens.Obsidian.Onboarding.contentHeight
        return (bottom - footerHeight) ... bottom
    }
}
