//  OnboardingStepsRenderTests.swift — Welcome, Permissions, Try it and Done
//  draw, and draw light on the glass (M6a lane O; §2.4 of the M6a plan:
//  render tests prove pixels, not sizes).
//
//  Each screen, in each state that changes what it draws, is rendered by
//  `ImageRenderer`, composited over the Obsidian stand-in (`#0E0E12`) and
//  its lit pixels counted (`ObsidianMeasure`): at least 0.2 brighter in
//  relative luminance than the stand-in. Each has a stated minimum, about half
//  of what it measured on this Mac (a 1×-display host, rendered at 2×), in
//  the glass and under Increase Contrast — the window is always dark.
//
//  The steps are rendered on their own, at the width the shell gives them:
//  the shell's scrolling column draws empty under `ImageRenderer`
//  (`CompanionShellTests`), and the shells have their own render tests.
//  Done's login box is a SwiftUI toggle in the kit's style, which renders;
//  the Welcome badge is K2's, which renders.

import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

@MainActor
private final class NoActions: OnboardingActions {
    func continueFromWelcome() {}
    func allowAccessibility() {}
    func openAccessibilitySettings() {}
    func restartGlint() {}
    func setUpScreenshots() {}
    func openPracticeEmail() {}
    func turnSparkOn() {}
    func showPermissions() {}
    func showChooseAI() {}
    func finish() {}
}

private struct Screen {
    let name: String
    let minimumLit: Int
    let view: @MainActor () -> AnyView
}

private let column = Tokens.Obsidian.Onboarding.contentWidth
private let window = Tokens.Obsidian.Window.size

@MainActor
private func state(_ configure: (OnboardingState) -> Void) -> OnboardingState {
    let state = OnboardingState()
    configure(state)
    return state
}

@MainActor
private func progress(_ events: [TryItEvent]) -> TryItProgress {
    var progress = TryItProgress()
    for event in events { progress.handle(event) }
    return progress
}

@MainActor
private let actions = NoActions()

@MainActor
private let screens: [Screen] = [
    Screen(name: "Welcome", minimumLit: 32000) {
        AnyView(WelcomeStepView(state: state { _ in }, actions: actions)
            .frame(width: window.width, height: window.height, alignment: .top))
    },
    Screen(name: "Welcome, from a disk image", minimumLit: 33000) {
        AnyView(WelcomeStepView(state: state {
            $0.installLocation = .diskImage
        }, actions: actions).frame(width: window.width, height: window.height, alignment: .top))
    },
    Screen(name: "Permissions, not granted", minimumLit: 22000) {
        AnyView(PermissionsStepView(state: state { _ in }, actions: actions).frame(width: column))
    },
    Screen(name: "Permissions, granted", minimumLit: 12000) {
        AnyView(PermissionsStepView(state: state {
            $0.trusted = true
            $0.showsGranted = true
        }, actions: actions).frame(width: column))
    },
    Screen(name: "Permissions, summoned, stale hint", minimumLit: 27000) {
        AnyView(PermissionsStepView(state: state {
            $0.reason = .hotkeyNeedsAccessibility
            $0.showsStaleHint = true
        }, actions: actions).frame(width: column))
    },
    Screen(name: "Try it, two items done", minimumLit: 19000) {
        AnyView(TryItStepView(state: state {
            $0.progress = progress([.popoverOpened(bundleID: GlintBundleID.practice),
                                    .turnStarted(bundleID: GlintBundleID.practice)])
        }, actions: actions).frame(width: column))
    },
    Screen(name: "Try it, spark paused, simulated", minimumLit: 21000) {
        AnyView(TryItStepView(state: state {
            $0.readiness = .sparkPaused
            $0.simulated = true
        }, actions: actions).frame(width: column))
    },
    Screen(name: "Try it, complete", minimumLit: 20000) {
        AnyView(TryItStepView(state: state {
            $0.progress = progress([.applied(bundleID: GlintBundleID.practice, verified: true)])
        }, actions: actions).frame(width: column))
    },
    Screen(name: "Try it, needs Accessibility", minimumLit: 13500) {
        AnyView(TryItStepView(state: state { $0.readiness = .needsAccessibility }, actions: actions)
            .frame(width: column))
    },
    Screen(name: "Try it, needs an AI", minimumLit: 13500) {
        AnyView(TryItStepView(state: state { $0.readiness = .needsEngine }, actions: actions).frame(width: column))
    },
    Screen(name: "Done, from Applications", minimumLit: 19000) {
        AnyView(DoneStepView(state: state {
            $0.summary = DoneSummary.make(engine: .claude, engineRegistered: true,
                                          engineStatus: .ready(Account(email: nil, plan: nil)), trusted: true,
                                          invocation: .doubleTap(.control), skills: ["Plain"], dotShows: false)
        }, actions: actions).frame(width: window.width, height: window.height, alignment: .top))
    },
    Screen(name: "Done, something missing, elsewhere", minimumLit: 19000) {
        AnyView(DoneStepView(state: state {
            $0.installLocation = .elsewhere
            $0.summary = DoneSummary.make(engine: .chatgpt, engineRegistered: true, engineStatus: .notSignedIn,
                                          trusted: false, invocation: .none, skills: [], dotShows: true)
        }, actions: actions).frame(width: window.width, height: window.height, alignment: .top))
    },
]

private let contexts = [
    ("glass", DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)),
    ("Increase Contrast", DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)),
]

/// Renders `view` in `design` on the main actor — the override is
/// process-wide, so it is set only for this synchronous render — and leaves
/// the counting to the caller, off the main actor.
@MainActor
private func render(_ view: some View, in design: DesignContext) -> ObsidianMeasure.Bitmap? {
    DesignContextOverride.current = design
    defer { DesignContextOverride.current = nil }
    return ObsidianMeasure.bitmap(view)
}

/// Counts lit pixels off the main actor: a count of a whole window's pixels
/// held it long enough, under load, to time out the main-actor tests that
/// wait on it (`UsageMeterTests`).
private func lit(_ bitmap: ObsidianMeasure.Bitmap, margin: Double = 0.2) async -> Int {
    await Task.detached { bitmap.litCount(margin: margin) }.value
}

@MainActor
@Test func everyOnboardingScreenDrawsLightOnTheGlass() async {
    for (contextName, context) in contexts {
        for screen in screens {
            let bitmap = render(screen.view(), in: context)
            #expect(bitmap != nil, "\(screen.name) did not render (\(contextName))")
            guard let bitmap else { continue }
            let count = await lit(bitmap)
            #expect(count >= screen.minimumLit, """
            \(screen.name) (\(contextName)) lit \(count) pixels, under its minimum of \(screen.minimumLit)
            """)
        }
    }
}

/// The granted state is drawn, not just set: `Allow Accessibility…` — the
/// step's one near-white button — goes, and the step is shorter for it
/// (measured: 2,651 near-white pixels granted against 11,416 not).
@MainActor
@Test func permissionsGrantedStateIsDrawn() async throws {
    let glass = contexts[0].1
    let missing = try #require(render(PermissionsStepView(state: state { _ in }, actions: actions)
        .frame(width: column), in: glass))
    let granted = try #require(render(PermissionsStepView(state: state {
        $0.trusted = true
        $0.showsGranted = true
    }, actions: actions).frame(width: column), in: glass))
    // The button is the brightest thing on the step: without it, far fewer
    // pixels are lit to near white.
    let nearWhite = 0.8
    let grantedWhite = await lit(granted, margin: nearWhite)
    let missingWhite = await lit(missing, margin: nearWhite)
    #expect(grantedWhite * 2 < missingWhite, """
    the granted step still draws the Allow button: \(grantedWhite) near-white pixels against \(missingWhite)
    """)
    #expect(granted.height < missing.height, "the granted step is no shorter without its buttons")
}

/// Lit pixels in the leading `points` of `bitmap` — a row's glyph column —
/// counted off the main actor.
private func litLeading(_ bitmap: ObsidianMeasure.Bitmap, points: CGFloat) async -> Int {
    await Task.detached {
        let columns = min(bitmap.width, Int(points * bitmap.scale))
        var count = 0
        for y in 0 ..< bitmap.height {
            for x in 0 ..< columns where bitmap.isLit(x, y) {
                count += 1
            }
        }
        return count
    }.value
}

/// The status row draws the grant, not only its words: granted, its glyph
/// is the filled ✓ — a lit disc — where the missing grant draws a ring
/// (DESIGN §10: a mark, never colour alone). Measured on this Mac at 2×,
/// in both contexts: 468 lit pixels in the glyph column granted, 130 not;
/// the floor is about half. `PermissionWiringGrepTests
/// .theStatusRowFollowsTheStep` holds that the step hands it the grant.
@MainActor
@Test func thePermissionStatusRowDrawsTheGrant() async throws {
    for (contextName, context) in contexts {
        let on = try #require(render(PermissionStatusRow(granted: true).frame(width: column, alignment: .leading),
                                     in: context), "the granted row did not render (\(contextName))")
        let off = try #require(render(PermissionStatusRow(granted: false).frame(width: column, alignment: .leading),
                                      in: context), "the missing row did not render (\(contextName))")
        let glyph = Tokens.Obsidian.Panel.titleSize
        let onLit = await litLeading(on, points: glyph)
        let offLit = await litLeading(off, points: glyph)
        #expect(onLit >= 200, "the granted glyph lit \(onLit) pixels (\(contextName))")
        #expect(onLit > offLit * 2, """
        the granted row draws no ✓ (\(contextName)): \(onLit) lit pixels in its glyph column against \(offLit)
        """)
    }
}
