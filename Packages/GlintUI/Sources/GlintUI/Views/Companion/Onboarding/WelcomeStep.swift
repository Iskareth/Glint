//  WelcomeStep.swift — onboarding's first screen (M6a lane O; DESIGN §9.5, §13.9,
//  decision 244).
//
//  The goal is five seconds: what Glint does and why it is different. So a small
//  monochrome hero in a light halo, `Welcome to Glint`, one line, three moves
//  read in order — Select, Ask, Press ⏎ — one quiet line of disclosure
//  (THREAT-MODEL Z2→Z4), and `Continue`, which ⏎ runs, in the footer's band,
//  where every step keeps its own. The shell draws no footer on Welcome
//  (`OnboardingFlow.footer`). A copy running from a disk image or a translocated
//  folder is asked to move first. `Copy.Onboarding.welcomeWords` is the screen's
//  budget, and `CopyOnboardingTests` holds it.

import SwiftUI

public struct WelcomeStepView: View {
    private let state: OnboardingState
    private let actions: any OnboardingActions

    public init(state: OnboardingState, actions: any OnboardingActions) {
        self.state = state
        self.actions = actions
    }

    public var body: some View {
        DesignContextBox { design in
            let welcome = Tokens.Obsidian.Welcome.self
            let footer = OnboardingShellLayout.footerBand
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    HeroBadge(side: welcome.badgeSide)
                        .background { HaloRings(badgeSide: welcome.badgeSide) }
                    Text(Copy.Onboarding.welcomeTitle)
                        .obsidianType(welcome.titleSize, .semibold, lineHeight: welcome.titleLineHeight,
                                      tracking: welcome.titleTracking)
                        .foregroundStyle(ObsidianSurface.ink(.primary, on: .base, design: design))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, welcome.titleGap)
                    Text(Copy.Onboarding.welcomeLine)
                        .obsidianType(welcome.lineSize, lineHeight: welcome.lineLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.strong, on: .base, design: design))
                        .padding(.top, welcome.lineGap)
                    points(design)
                        .padding(.top, welcome.pointsGap)
                    Text(Copy.Onboarding.privacy)
                        .obsidianType(welcome.privacySize, lineHeight: welcome.privacyLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.detail, on: .base, design: design))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, welcome.privacyGap)
                    if OnboardingState.asksToMove(state.installLocation) {
                        CompanionNoticeRow(glyph: "exclamationmark.triangle",
                                           sentence: Copy.Onboarding.moveToApplications)
                            .fixedSize()
                            .padding(.top, Tokens.Obsidian.Rhythm.group)
                    }
                }
                .frame(width: Tokens.Obsidian.Onboarding.contentWidth)
                .frame(maxHeight: .infinity)
                Button(Copy.Shell.continueTitle) { actions.continueFromWelcome() }
                    .buttonStyle(ObsidianButtonStyle(.primary, on: .base))
                    .keyboardShortcut(.defaultAction)
                    .frame(height: footer.upperBound - footer.lowerBound)
            }
            .frame(height: footer.upperBound)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }

    /// The three moves, left to right, with a chevron between them to say which
    /// comes next. The chevrons are decoration: VoiceOver hears them in order.
    private func points(_ design: DesignContext) -> some View {
        let welcome = Tokens.Obsidian.Welcome.self
        let moves = Copy.Onboarding.welcomePoints
        return HStack(alignment: .center, spacing: 0) {
            ForEach(moves.indices, id: \.self) { index in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: welcome.pointChevronSize, weight: .semibold))
                        .foregroundStyle(ObsidianSurface.ink(.chevron, on: .base, design: design))
                        .frame(width: welcome.pointGap)
                        .accessibilityHidden(true)
                }
                WelcomePointTile(point: moves[index])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Copy.Onboarding.welcomePointsLabel)
    }
}

/// One move: its symbol, its title, a few words. A panel, so it reads as one of
/// three things to take in, not three more lines to read.
struct WelcomePointTile: View {
    let point: WelcomePoint

    var body: some View {
        DesignContextBox { design in
            let welcome = Tokens.Obsidian.Welcome.self
            ObsidianPanel {
                VStack(alignment: .leading, spacing: 0) {
                    Image(systemName: point.symbol)
                        .font(.system(size: welcome.pointGlyphSize))
                        .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                        .frame(height: welcome.pointGlyphHeight)
                        .accessibilityHidden(true)
                    Text(point.title)
                        .obsidianType(welcome.pointTitleSize, .semibold, lineHeight: welcome.pointTitleLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                        .padding(.top, welcome.pointTitleGap)
                    Text(point.detail)
                        .obsidianType(welcome.pointDetailSize, lineHeight: welcome.pointDetailLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, welcome.pointDetailGap)
                }
                .padding(Tokens.Obsidian.Panel.padding)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
