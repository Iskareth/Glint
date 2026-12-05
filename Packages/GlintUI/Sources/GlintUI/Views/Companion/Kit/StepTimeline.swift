//  StepTimeline.swift — onboarding's steps along the bottom of the window
//  (DESIGN §13, D5).
//
//  Centred, 20 pt from the bottom, 18 pt between items. Each item is its
//  number and title, `01  Welcome`, 9.5 pt semibold, uppercase and tabular,
//  under a 2 pt bar as wide as the label:
//
//    · current — the bar white 92 % with a glow, the label white 95 %;
//    · done — the bar white 40 %, the label white 80 % (not in the mockup,
//      which shows only the current and the upcoming; D5);
//    · upcoming — the bar white 14 %, the label white 66 % (D40: .62 → .66).
//
//  Done is the seventh screen and is not in the timeline. The shell computes
//  the items from the route and the visited steps (S2); this view draws what
//  it is given.

import SwiftUI

public enum TimelineItemState: Sendable, Equatable {
    case done, current, upcoming
}

public struct TimelineItem: Sendable, Equatable, Identifiable {
    public let number: Int
    public let title: String
    public let state: TimelineItemState

    public var id: Int { number }

    public init(number: Int, title: String, state: TimelineItemState) {
        self.number = number
        self.title = title
        self.state = state
    }
}

public struct StepTimeline: View {
    private let items: [TimelineItem]

    public init(items: [TimelineItem]) {
        self.items = items
    }

    public var body: some View {
        DesignContextBox { design in
            HStack(alignment: .top, spacing: Tokens.Obsidian.Timeline.gap) {
                ForEach(items) { item in
                    entry(item, design: design)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func entry(_ item: TimelineItem, design: DesignContext) -> some View {
        let tokens = Tokens.Obsidian.Timeline.self
        let look = Self.look(for: item.state)
        return Text(Self.label(for: item))
            .obsidianType(tokens.labelSize, .semibold, lineHeight: tokens.labelLineHeight,
                          tracking: tokens.labelTracking, uppercase: true, tabular: true)
            .foregroundStyle(look.label.whiteColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.top, tokens.barHeight + tokens.barToLabel)
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: tokens.barRadius)
                    .fill(look.bar.color)
                    .frame(height: tokens.barHeight)
                    .shadow(color: look.glows && !design.opaqueChrome ? tokens.currentGlow.color : .clear,
                            radius: tokens.currentGlowRadius / 2)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.label(for: item))
            .accessibilityAddTraits(item.state == .current ? .isSelected : [])
    }

    /// `01  Welcome`: the number, two non-breaking spaces, the title. The
    /// title stays sentence case; the view draws it uppercase (D4).
    public static func label(for item: TimelineItem) -> String {
        String(format: "%02d", item.number) + "\u{00A0}\u{00A0}" + item.title
    }

    /// The bar, the label's ink and whether the bar glows, for a state.
    public static func look(for state: TimelineItemState) -> (bar: ObsidianRGBA, label: Double, glows: Bool) {
        let tokens = Tokens.Obsidian.Timeline.self
        return switch state {
        case .current: (tokens.currentBar, tokens.currentLabel, true)
        case .done: (tokens.doneBar, tokens.doneLabel, false)
        case .upcoming: (tokens.upcomingBar, tokens.upcomingLabel, false)
        }
    }
}
