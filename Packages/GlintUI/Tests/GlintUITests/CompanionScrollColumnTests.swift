//  CompanionScrollColumnTests.swift — a companion column is never clipped by a
//  scroller, whichever one macOS draws (owner, 2026-11-05: "lint runs on",
//  "rovider's own flow").
//
//  A legacy scroller, macOS's default with an external mouse attached, takes
//  15 pt. Both shells gave the scroll view and its content the same fixed width,
//  so under one SwiftUI's scroll view asked for 15 pt more than its frame and was
//  centred over it: the content moved 7.5 pt left, where the shell's fade mask —
//  as wide as the column — cut it off (measured below, and in the owner's
//  screenshots). The geometry alone looks healthy: the clip view shows all of
//  the content, and the first version of this test passed on the bug. So these
//  read the pixels as well. No render saw it either: `ImageRenderer` draws a
//  `ScrollView` as nothing, and no test hosted one.
//
//  These host the real shells in a window that is never ordered in, and set the
//  style on the backing `NSScrollView` — never the Mac's own preference.

import AppKit
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

/// Where the probe's content was last laid out, in the hosting view's
/// coordinates.
@MainActor
private final class ProbeBox {
    var frame = CGRect.zero
}

/// White content of a given height whose frame lands in `box`.
private struct Probe: View {
    let box: ProbeBox
    let height: CGFloat

    var body: some View {
        Color.white
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: ProbeFrameKey.self, value: proxy.frame(in: .global))
                }
            }
            .onPreferenceChange(ProbeFrameKey.self) { frame in
                Task { @MainActor in box.frame = frame }
            }
    }
}

private struct ProbeFrameKey: PreferenceKey {
    static let defaultValue = CGRect.zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

/// A shell hosted at the window's size, in a window that is never ordered in.
@MainActor
private struct HostedShell {
    let window: NSWindow
    let hosting: NSView

    init(_ shell: some View) {
        let size = Tokens.Obsidian.Window.size
        let hosting = NSHostingView(rootView: shell.environment(\.colorScheme, .dark))
        hosting.frame = CGRect(origin: .zero, size: size)
        window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        self.hosting = hosting
    }

    /// Lays out and yields, so what a preference hopped to the main actor has
    /// landed: a nested run loop would not run it, because a `@MainActor` test
    /// is itself a job on the main queue.
    func settle() async {
        for _ in 0 ..< 4 {
            hosting.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(40))
        }
        hosting.layoutSubtreeIfNeeded()
    }

    var scrollView: NSScrollView? { Self.firstScrollView(in: hosting) }

    /// What the scroll view shows, in the hosting view's coordinates.
    var visible: CGRect? {
        guard let clip = scrollView?.contentView else { return nil }
        return hosting.convert(clip.bounds, from: clip)
    }

    func use(_ style: NSScroller.Style) async {
        scrollView?.scrollerStyle = style
        await settle()
    }

    /// The first and last lit points along a row of the drawn window, from its
    /// leading edge. `cacheDisplay` draws the SwiftUI scroll view and the mask
    /// over it, which `ImageRenderer` does not.
    func litSpan(row y: CGFloat) -> ClosedRange<CGFloat>? {
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / hosting.bounds.width
        let pixelRow = Int(y * scale)
        var first: Int?
        var last: Int?
        for x in 0 ..< bitmap.pixelsWide {
            guard let colour = bitmap.colorAt(x: x, y: pixelRow)?.usingColorSpace(.sRGB),
                  colour.brightnessComponent > 0.5, colour.alphaComponent > 0.5
            else { continue }
            first = first ?? x
            last = x
        }
        guard let first, let last else { return nil }
        return CGFloat(first) / scale ... CGFloat(last + 1) / scale
    }

    private static func firstScrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for subview in view.subviews {
            if let found = firstScrollView(in: subview) { return found }
        }
        return nil
    }
}

/// Taller than any window: the scroller shows, and takes its room.
private let tall: CGFloat = 2_000

@MainActor
private func onboardingStep(_ box: ProbeBox, height: CGFloat) async -> HostedShell {
    let shell = HostedShell(OnboardingShell(route: .onboarding(.chooseAI), visited: [.welcome],
                                            onBack: {}, onContinue: {}) {
        Probe(box: box, height: height)
    })
    await shell.settle()
    return shell
}

@MainActor
private func settingsPane(_ box: ProbeBox, height: CGFloat) async -> HostedShell {
    let shell = HostedShell(SettingsShell(selection: .constant(.general), version: "Glint 1.0") {
        Probe(box: box, height: height)
    })
    await shell.settle()
    return shell
}

/// The column as each shell states it, in the window's points.
private let onboardingColumn: ClosedRange<CGFloat> = {
    let window = Tokens.Obsidian.Window.size.width
    let width = Tokens.Obsidian.Onboarding.contentWidth
    return (window - width) / 2 ... (window + width) / 2
}()

private let settingsColumn: ClosedRange<CGFloat> =
    Tokens.Obsidian.Content.x ... Tokens.Obsidian.Content.x + Tokens.Obsidian.Content.width

@MainActor
private let bothShells: [(name: String, column: ClosedRange<CGFloat>, row: CGFloat,
                          make: @MainActor (ProbeBox, CGFloat) async -> HostedShell)] = [
    ("onboarding", onboardingColumn, 200, onboardingStep(_:height:)),
    ("settings", settingsColumn, 200, settingsPane(_:height:)),
]

/// The whole width of the column is drawn under a legacy scroller, in both
/// shells, and the scroller stands clear of it. The bug these were written for
/// lost 7.5 pt of onboarding's column on its leading side.
@MainActor
@Test func aLegacyScrollerClipsNothingInEitherShell() async throws {
    for shell in bothShells {
        let box = ProbeBox()
        let hosted = await shell.make(box, tall)
        await hosted.use(.legacy)
        let scroll = try #require(hosted.scrollView, "\(shell.name) has no scroll view")
        #expect(scroll.scrollerStyle == .legacy, "\(shell.name) would not take the legacy style")
        let scroller = try #require(scroll.verticalScroller, "\(shell.name) has no scroller")
        #expect(!scroller.isHidden, "\(shell.name): the content is tall enough for a scroller, and none shows")

        let span = try #require(hosted.litSpan(row: shell.row), "\(shell.name): no content drawn")
        #expect(abs(span.lowerBound - shell.column.lowerBound) <= 1,
                "\(shell.name): the content starts at \(span.lowerBound), the column at \(shell.column.lowerBound)")
        #expect(abs(span.upperBound - shell.column.upperBound) <= 1,
                "\(shell.name): the content ends at \(span.upperBound), the column at \(shell.column.upperBound)")

        let visible = try #require(hosted.visible)
        #expect(box.frame.minX >= visible.minX - 0.5 && box.frame.maxX <= visible.maxX + 0.5,
                "\(shell.name): the content \(box.frame) is wider than what is visible, \(visible)")
        let knob = hosted.hosting.convert(scroller.bounds, from: scroller)
        #expect(knob.minX >= shell.column.upperBound,
                "\(shell.name): the scroller at \(knob.minX) stands on the column, which ends at \(shell.column.upperBound)")
    }
}

/// The column does not move when the scroller changes: the layout is the same
/// with either style.
@MainActor
@Test func theColumnSitsInTheSamePlaceUnderEitherScroller() async throws {
    for shell in bothShells {
        let box = ProbeBox()
        let hosted = await shell.make(box, tall)
        await hosted.use(.overlay)
        let overlay = box.frame
        await hosted.use(.legacy)
        let legacy = box.frame
        #expect(overlay.width > 400, "\(shell.name): the probe was not laid out: \(overlay)")
        #expect(abs(overlay.minX - legacy.minX) <= 0.5 && abs(overlay.width - legacy.width) <= 0.5,
                "\(shell.name): overlay \(overlay), legacy \(legacy)")
    }
}

// MARK: - The fade

/// The fade is as long as what is left below, up to its token: nothing with
/// nothing below, so it cannot ghost a sentence with nothing to scroll to.
@Test func theFadeIsAsLongAsWhatIsLeft() {
    let fade = Tokens.Obsidian.ScrollColumn.fadeLength
    #expect(ScrollColumnFade.length(below: -40) == 0)
    #expect(ScrollColumnFade.length(below: 0) == 0)
    #expect(ScrollColumnFade.length(below: 3) == 3)
    #expect(ScrollColumnFade.length(below: fade) == fade)
    #expect(ScrollColumnFade.length(below: 900) == fade)
}

/// The scroll band's last row of pixels, as each shell lays it out.
private let onboardingBandFoot = OnboardingShellLayout.footerBand.lowerBound - OnboardingShellLayout.footerGap
private let settingsBandFoot = Tokens.Obsidian.Window.size.height

/// How tall the content can be and still fit each band.
@MainActor
private let fadeShells: [(name: String, foot: CGFloat, fits: CGFloat, make: @MainActor (ProbeBox, CGFloat) async -> HostedShell)] = [
    ("onboarding", onboardingBandFoot,
     onboardingBandFoot - Tokens.Obsidian.Onboarding.contentTop - Tokens.Obsidian.Content.titleLineHeight
         - OnboardingShellLayout.titleGap,
     onboardingStep(_:height:)),
    ("settings", settingsBandFoot,
     settingsBandFoot - Tokens.Obsidian.Content.bodyTop - SettingsShellLayout.bottomInset,
     settingsPane(_:height:)),
]

/// Content that fits draws to the band's foot, with no fade over it: the owner's
/// screenshots had a real sentence ghosted with nothing to scroll to. Content
/// that runs on fades there, and once scrolled to its end no longer does.
@MainActor
@Test func theFadeShowsOnlyWhileThereIsMoreBelow() async throws {
    for shell in fadeShells {
        // Sampled well inside the fade's last point, clear of the row's own
        // antialiasing.
        let footRow = shell.foot - 2
        let fitting = await shell.make(ProbeBox(), shell.fits)
        // A bottom inset is empty: read the content's own last rows.
        let contentFoot = shell.foot - (shell.name == "settings" ? SettingsShellLayout.bottomInset : 0) - 2
        #expect(fitting.litSpan(row: contentFoot) != nil,
                "\(shell.name): content that fits is faded at its foot, with nothing to scroll to")

        let running = await shell.make(ProbeBox(), tall)
        #expect(running.litSpan(row: footRow) == nil,
                "\(shell.name): content runs on below the band, and its foot does not fade")

        let scroll = try #require(running.scrollView)
        let document = try #require(scroll.documentView)
        // A SwiftUI scroll view's document is flipped: its end is at its maxY.
        #expect(document.isFlipped)
        scroll.contentView.scroll(to: CGPoint(x: 0, y: document.bounds.maxY - scroll.contentView.bounds.height))
        scroll.reflectScrolledClipView(scroll.contentView)
        await running.settle()
        #expect(running.litSpan(row: contentFoot) != nil,
                "\(shell.name): scrolled to its end, the content is still faded at its foot")
    }
}

// MARK: - The sweep

/// Every scroll view in the companion window goes through the column: a bare
/// `ScrollView` brings back both of these bugs, which no render can see.
@Test func theColumnIsTheCompanionsOnlyScrollView() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Sources/GlintUI/Views/Companion")
    let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    #expect(files.count > 30, "only \(files.count) files read under \(root.path)")
    var users: [String] = []
    for file in files {
        let lines = codeLines(of: try String(contentsOf: file, encoding: .utf8))
        if lines.contains(where: { $0.contains("ScrollView {") || $0.contains("ScrollView(") }) {
            users.append(file.lastPathComponent)
        }
    }
    #expect(users == ["ObsidianScrollColumn.swift"], "a bare ScrollView in \(users)")
}

// MARK: - The steps fit

/// The scroll band of a step with a footer.
private let stepBand = OnboardingShellLayout.footerBand.lowerBound - OnboardingShellLayout.footerGap
    - Tokens.Obsidian.Onboarding.contentTop - Tokens.Obsidian.Content.titleLineHeight - OnboardingShellLayout.titleGap

@MainActor
private final class InertAI: AIActions {
    func pick(_: EngineID) {}
    func check(_: EngineID) {}
    func checkAgain(_: EngineID) {}
    func copyCommand(_: SetupGuide.Command) {}
    func openTerminal() {}
    func requestCode(_: EngineID) {}
    func openSignInPage(_: DeviceCodeChallenge) {}
    func requestBrowserSignIn(_: EngineID) {}
    func reopenSignInPage(_: BrowserSignInPage) {}
    func copyCode(_: DeviceCodeChallenge) {}
    func cancelSignIn(_: EngineID) {}
    func chooseModel(_: String, for _: EngineID) {}
    func setOfferOther(_: Bool) {}
    func setKeepWarm(_: Bool) {}
    func runSelfTest() {}
}

@MainActor
private final class InertOnboarding: OnboardingActions {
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

/// Claude's guide, as `SetupGuides` has it: two install commands, and a sign-in
/// with a terminal command.
private let terminalGuide = SetupGuide(
    install: [
        .init(caption: "Official installer", text: "curl -fsSL https://claude.ai/install.sh | bash"),
        .init(caption: "Or with Homebrew", text: "brew install --cask claude-code"),
    ],
    connect: .terminal(.init(caption: "Sign in", text: "claude auth login")),
    signInAssurance: "Sign-in happens in the provider's own flow, in Terminal and your browser. "
        + "Glint never sees your password or your token."
)

/// ChatGPT's guide, as `CodexSetupGuide` has it: two install commands, and a
/// sign-in inside Glint, the taller of the two sign-in cards.
private let inAppGuide = SetupGuide(
    install: [
        .init(caption: "With Homebrew", text: "brew install --cask codex"),
        .init(caption: "Or with npm", text: "npm i -g @openai/codex"),
    ],
    connect: .inApp,
    signInAssurance: "Sign-in happens in OpenAI's own flow, in your browser. "
        + "Glint never sees your password or your token."
)

/// A step's height at the column's width, measured by AppKit as the shell lays
/// it out.
@MainActor
private func height(of step: some View) -> CGFloat {
    let hosting = NSHostingView(rootView: step.frame(width: Tokens.Obsidian.Onboarding.contentWidth)
        .environment(\.colorScheme, .dark))
    return hosting.fittingSize.height
}

/// In its usual state a step fits with no scrolling (owner, 2026-11-05: "not a
/// lot of space"). The tallest usual states are a CLI not installed, where a
/// newcomer starts, and ChatGPT's not signed in, where they arrive once it is
/// installed: its sign-in is in the card. A code on screen, a sign-in that failed
/// or was cancelled, and the skill editor run on, and the scroll column says so.
@MainActor
@Test func everyStepFitsItsBandInItsUsualState() throws {
    let now = Date()
    func ai(_ status: EngineStatus?, _ installation: EngineInstallation) -> ChooseAIStep {
        ChooseAIStep(state: AIState.chooseAI(selected: .claude, engines: [
            AIEngineFacts(engine: .claude, guide: terminalGuide, status: status, installation: installation),
            AIEngineFacts(engine: .chatgpt, guide: inAppGuide, status: nil, installation: installation),
        ], asked: [], now: now), actions: InertAI())
    }
    func chatGPT(_ status: EngineStatus?, _ installation: EngineInstallation,
                 signIn: EngineSetup.DeviceCodeState = .idle) -> ChooseAIStep
    {
        ChooseAIStep(state: AIState.chooseAI(selected: .chatgpt, engines: [
            AIEngineFacts(engine: .claude, guide: terminalGuide, status: nil, installation: installation),
            AIEngineFacts(engine: .chatgpt, guide: inAppGuide, status: status, installation: installation,
                          signIn: signIn),
        ], asked: [], now: now), actions: InertAI())
    }
    let onboarding = OnboardingState()
    let actions = InertOnboarding()
    let steps: [(String, CGFloat)] = [
        ("Choose your AI, not installed", height(of: ai(.notInstalled, .notFound))),
        ("Choose your AI, not signed in", height(of: ai(.notSignedIn, .found))),
        ("Choose your AI, ready", height(of: ai(.ready(Account(email: "you@example.com", plan: "max")), .found))),
        ("Choose your AI, ChatGPT not installed", height(of: chatGPT(.notInstalled, .notFound))),
        ("Choose your AI, ChatGPT not signed in", height(of: chatGPT(.notSignedIn, .found))),
        ("Choose your AI, ChatGPT asking for a code",
         height(of: chatGPT(.notSignedIn, .found, signIn: .requesting))),
        // The browser sign-in, first since 2026-11-29: starting, and waiting
        // for the browser with its page open — the usual state while the
        // user signs in.
        ("Choose your AI, ChatGPT opening the sign-in page",
         height(of: chatGPT(.notSignedIn, .found, signIn: .openingBrowser))),
        ("Choose your AI, ChatGPT waiting for the browser",
         height(of: chatGPT(.notSignedIn, .found, signIn: .inBrowser(BrowserSignInPage(url: try #require(URL(
             string: "https://auth.openai.com/oauth/authorize?redirect_uri=http%3A%2F%2Flocalhost%3A1455%2Fcb"
         ))))))),
        ("Permissions", height(of: PermissionsStepView(state: onboarding, actions: actions))),
        ("Your skills", height(of: VoiceStep(state: SkillsDemo.step(), actions: SkillsDemo.actions()) { _ in })),
        ("Try it", height(of: TryItStepView(state: onboarding, actions: actions))),
    ]
    #expect(stepBand > 300, "the band is \(stepBand)")
    for (name, height) in steps {
        #expect(height > 60, "\(name) was not laid out: \(height)")
        #expect(height <= stepBand, "\(name) is \(height) pt tall in a band of \(stepBand)")
    }
    withScratchDefaults { defaults in
        let general = GeneralState(preferences: PreferenceStore(defaults: defaults, simulated: false),
                                   loginRow: LaunchAtLogin.row(status: .notRegistered, location: .applications),
                                   sparkShown: true, captureEnabled: false)
        // The usual state since decision 251, as on the owner's Mac: ⌃Space
        // with every note it can carry — macOS's input-source shortcut, VS
        // Code and Xcode installed, the slip — the double tap off.
        let controlSpace = ChordLabel(modifiers: ["⌃"], key: "Space")
        general.doubleTap = nil
        general.invokeChord = controlSpace
        general.chordNotes = [.inputSourceShortcut, .codeCompletion(names: ["VS Code", "JetBrains IDEs", "Xcode"]),
                              .controlSpaceSlip]
        let shortcut = height(of: ShortcutSparkStep(state: general) {
            ShortcutField(chord: controlSpace, isRecording: false)
        })
        #expect(shortcut <= stepBand, "Shortcut & spark is \(shortcut) pt tall in a band of \(stepBand)")
        // The double tap's own state, with no chord.
        general.invokeChord = nil
        general.chordNotes = []
        general.doubleTap = .control
        general.doubleTapNotes = [.dictationControlTwice]
        let tap = height(of: ShortcutSparkStep(state: general) {
            ShortcutField(chord: nil, isRecording: false)
        })
        #expect(tap <= stepBand, "Shortcut & spark with the double tap is \(tap) pt tall in a band of \(stepBand)")

        // The usual state on a Mac as it ships (decision 280): ⌃Space not yet
        // received, so the double tap of ⌃ stands in — its row not drawn —
        // and macOS lists ⌃Space. First the practice alone; then, with no
        // press after the wait, the offer under it, with the grant and
        // before it.
        general.invokeChord = controlSpace
        general.chordNotes = [.inputSourceShortcut, .codeCompletion(names: ["VS Code", "JetBrains IDEs", "Xcode"]),
                              .controlSpaceSlip]
        general.doubleTap = .control
        general.tapIsStandIn = true
        general.doubleTapNotes = [.dictationControlTwice]
        general.trusted = true
        general.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: false, declined: false)
        let practising = height(of: ShortcutSparkStep(state: general) {
            ShortcutField(chord: controlSpace, isRecording: false)
        })
        #expect(practising <= stepBand, "Shortcut & spark waiting for ⌃Space is \(practising) pt tall in \(stepBand)")
        general.stepWaitedForPress = true
        for trusted in [true, false] {
            general.trusted = trusted
            general.doubleTapNotes = trusted ? [.dictationControlTwice] : [.dictationControlTwice, .tapNeedsAccessibility]
            let offered = height(of: ShortcutSparkStep(state: general) {
                ShortcutField(chord: controlSpace, isRecording: false)
            })
            #expect(offered <= stepBand,
                    "Shortcut & spark offering to free ⌃Space (trusted \(trusted)) is \(offered) pt tall in \(stepBand)")
        }
        // macOS's list lets go: the follow-up, and the practice.
        general.trusted = true
        general.updateControlSpaceAsk(controlSpace: true, heldByMacOS: false, seenWorking: false, declined: false)
        #expect(general.controlSpaceAsk == .freed)
        let freed = height(of: ShortcutSparkStep(state: general) {
            ShortcutField(chord: controlSpace, isRecording: false)
        })
        #expect(freed <= stepBand, "Shortcut & spark with ⌃Space freed is \(freed) pt tall in a band of \(stepBand)")
    }
}
