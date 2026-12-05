//  PermissionsStep.swift — onboarding's Accessibility step (M6a lane O; D19,
//  D31; ARCHITECTURE §5).
//
//  In the shell's column, under the step's title and above its footer
//  (whose `Continue` ⏎ runs, and which never waits for the grant):
//
//    · when a key press or a lost grant is what opened the window, one
//      sentence that says so (DESIGN §9.4);
//    · what the grant is for, and what Glint never reads, kept from M1;
//    · the live status — `Accessibility is on.` with a ✓ once
//      `PermissionStep` says so — and, until then, one primary
//      `Allow Accessibility…` (the only place the system's prompt is asked
//      for) beside the link `Open System Settings`;
//    · the stale-grant hint with `Restart Glint`, when `PermissionStep` says
//      so: 15 s after Allow or Open with no grant, or at once after a restart
//      that did not bring it;
//    · screenshots, offered and never asked for: one sentence and
//      `Set up screenshots…` (LD3).
//
//  Whether the grant is on screen, when the hint shows and when the step
//  moves on are `PermissionStep`'s; this view draws what the section copied
//  into `OnboardingState`.

import SwiftUI

public struct PermissionsStepView: View {
    private let state: OnboardingState
    private let actions: any OnboardingActions

    public init(state: OnboardingState, actions: any OnboardingActions) {
        self.state = state
        self.actions = actions
    }

    /// The sentence that says what opened the window, if anything did and
    /// the grant is still missing.
    nonisolated static func summonedSentence(reason: OnboardingReason, trusted: Bool) -> String? {
        guard !trusted else { return nil }
        switch reason {
        case .hotkeyNeedsAccessibility: return Copy.Onboarding.permissionsSummoned
        case .accessibilityLost: return Copy.Onboarding.permissionsLost
        case .none, .resumedAfterRelaunch: return nil
        }
    }

    public var body: some View {
        DesignContextBox { design in
            let welcome = Tokens.Obsidian.Welcome.self
            let rhythm = Tokens.Obsidian.Rhythm.self
            VStack(alignment: .leading, spacing: rhythm.section) {
                if let sentence = Self.summonedSentence(reason: state.reason, trusted: state.trusted) {
                    CompanionNoticeRow(glyph: "exclamationmark.circle", sentence: sentence)
                }
                VStack(alignment: .leading, spacing: rhythm.line) {
                    Text(Copy.Onboarding.permissionsIntro)
                        .obsidianType(welcome.bodySize, lineHeight: welcome.bodyLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.strong, on: .base, design: design))
                    Text(Copy.Onboarding.permissionsGuards)
                        .obsidianType(welcome.bodySize, lineHeight: welcome.bodyLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.detail, on: .base, design: design))
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: rhythm.group) {
                    PermissionStatusRow(granted: state.showsGranted)
                    if !state.showsGranted {
                        HStack(spacing: rhythm.group) {
                            Button(Copy.Onboarding.allowAccessibility) { actions.allowAccessibility() }
                                .buttonStyle(ObsidianButtonStyle(.primary, on: .base, returnGlyph: false))
                            Button(Copy.Onboarding.openSystemSettings) { actions.openAccessibilitySettings() }
                                .buttonStyle(ObsidianButtonStyle(.link, on: .base))
                        }
                    }
                    if state.showsStaleHint {
                        CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: Copy.Onboarding.staleHint,
                                           action: CompanionAction(Copy.Onboarding.restartGlint) { actions.restartGlint() })
                    }
                }
                CompanionNoticeRow(glyph: "camera.viewfinder", sentence: Copy.Onboarding.screenshots,
                                   action: CompanionAction(Copy.Onboarding.setUpScreenshots) {
                                       actions.setUpScreenshots()
                                   })
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The step's live status: `✓ Accessibility is on.` once `PermissionStep`
/// says so, `○ Accessibility isn't on yet.` until then — a mark and the
/// words, never colour alone (DESIGN §10).
struct PermissionStatusRow: View {
    let granted: Bool

    var body: some View {
        DesignContextBox { design in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: Tokens.Obsidian.Panel.titleSize))
                    .foregroundStyle(ObsidianSurface.ink(granted ? .row : .glyph, on: .base, design: design))
                    .accessibilityHidden(true)
                Text(granted ? Copy.Onboarding.accessibilityOn : Copy.Onboarding.accessibilityOff)
                    .obsidianType(Tokens.Obsidian.Panel.titleSize, granted ? .semibold : .regular,
                                  lineHeight: Tokens.Obsidian.Panel.titleLineHeight)
                    .foregroundStyle(ObsidianSurface.ink(.row, on: .base, design: design))
            }
            .accessibilityElement(children: .combine)
        }
    }
}
