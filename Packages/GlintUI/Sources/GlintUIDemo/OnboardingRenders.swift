//  OnboardingRenders.swift — every onboarding screen and Settings pane in its
//  real shell, as PNGs, for the owner's review (`onboarding-*.png`,
//  `settings-*.png`; OWNER-CHECKS 494–496).
//
//  `ImageRenderer` draws a SwiftUI `ScrollView` as nothing, so no render before
//  these ever showed a step inside its shell, or a scroller of any kind. These
//  host the real `CompanionRootView` in an `NSHostingView`, in a window that is
//  never ordered in — nothing appears and nothing takes focus — and draw it with
//  `cacheDisplay`. macOS decides the scroller style for the Mac it runs on: this
//  one, with an external mouse, gets legacy scrollers unless told otherwise.
//  `-AppleShowScrollBars Always` or `-AppleShowScrollBars WhenScrolling` after
//  the `--render` arguments picks one.
//
//  The glass is drawn as what it resolves to at its dark end, as
//  `CompanionRenders` does; the real glass is judged on screen. Run alone with
//  `--render-onboarding <dir>`.

import AppKit
import GlintCore
import GlintUI
import SwiftUI

@MainActor
enum OnboardingRenders {
    private static let glass = Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x14 / 255)
    private static let walked: Set<OnboardingStep> = [.welcome, .chooseAI, .permissions, .hotkey, .voice]

    static func write(into directory: URL) {
        DesignContextOverride.current = DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)
        defer { DesignContextOverride.current = nil }
        for (name, route, view) in screens() + panes() {
            snapshot(route: route, content: view, to: directory.appendingPathComponent("\(name).png"))
        }
        // Increase Contrast and Reduce Transparency: no glass, no bloom.
        DesignContextOverride.current = DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)
        for (name, route, view) in screens().filter({ $0.0 == "onboarding-1-welcome" || $0.0 == "onboarding-3-permissions" }) {
            snapshot(route: route, content: view, backdrop: Tokens.Obsidian.Opaque.root.color,
                     to: directory.appendingPathComponent("\(name)-opaque.png"))
        }
    }

    // MARK: - Onboarding

    private static func state(_ configure: (OnboardingState) -> Void = { _ in }) -> OnboardingState {
        let state = OnboardingState()
        configure(state)
        return state
    }

    private static func progress(_ events: [TryItEvent]) -> TryItProgress {
        var progress = TryItProgress()
        for event in events { progress.handle(event) }
        return progress
    }

    private static let account = EngineStatus.ready(Account(email: "you@example.com", plan: "max"))

    private static func chooseAI(selected: EngineID = .claude, claude: EngineStatus?, claudeInstalled: Bool = true,
                                 chatGPT: EngineStatus?, chatGPTInstalled: Bool = true,
                                 signIn: EngineSetup.DeviceCodeState = .idle) -> AnyView
    {
        let step = AIState.chooseAI(selected: selected, engines: [
            AIEngineFacts(engine: .claude, guide: SetupRenders.claudeGuide, status: claude,
                          installation: claudeInstalled ? .found : .notFound),
            AIEngineFacts(engine: .chatgpt, guide: SetupRenders.codexGuide, status: chatGPT,
                          installation: chatGPTInstalled ? .found : .notFound, signIn: signIn),
        ], asked: [], now: Date())
        return AnyView(ChooseAIStep(state: step, actions: NoAIActions()))
    }

    /// A placeholder challenge on an allowed host — never a real code.
    private static func chatGPTCode() -> AnyView {
        guard let page = URL(string: "https://auth.openai.com/codex/device") else { return AnyView(EmptyView()) }
        let challenge = DeviceCodeChallenge(verificationURL: page, userCode: "QWER-7531")
        return chooseAI(selected: .chatgpt, claude: nil, chatGPT: .notSignedIn, signIn: .showing(challenge))
    }

    private static func screens() -> [(String, CompanionRoute, AnyView)] {
        let actions = NoOnboardingActions()
        func tryIt(_ configure: @escaping (OnboardingState) -> Void) -> AnyView {
            AnyView(TryItStepView(state: state(configure), actions: actions))
        }
        var screens: [(String, CompanionRoute, AnyView)] = [
            ("onboarding-1-welcome", .onboarding(.welcome),
             AnyView(WelcomeStepView(state: state(), actions: actions))),
            ("onboarding-1-welcome-move", .onboarding(.welcome),
             AnyView(WelcomeStepView(state: state { $0.installLocation = .diskImage }, actions: actions))),
            ("onboarding-2-ai-ready", .onboarding(.chooseAI), chooseAI(claude: account, chatGPT: nil)),
            ("onboarding-2-ai-checking", .onboarding(.chooseAI), chooseAI(claude: nil, chatGPT: nil)),
            ("onboarding-2-ai-not-installed", .onboarding(.chooseAI),
             chooseAI(claude: .notInstalled, claudeInstalled: false, chatGPT: nil, chatGPTInstalled: false)),
            ("onboarding-2-ai-not-signed-in", .onboarding(.chooseAI), chooseAI(claude: .notSignedIn, chatGPT: nil)),
            ("onboarding-2-ai-problem", .onboarding(.chooseAI),
             chooseAI(claude: .error("claude auth status did not answer."), chatGPT: nil)),
            ("onboarding-2-ai-chatgpt-not-installed", .onboarding(.chooseAI),
             chooseAI(selected: .chatgpt, claude: nil, chatGPT: .notInstalled, chatGPTInstalled: false)),
            ("onboarding-2-ai-chatgpt-sign-in", .onboarding(.chooseAI),
             chooseAI(selected: .chatgpt, claude: nil, chatGPT: .notSignedIn)),
            ("onboarding-2-ai-chatgpt-code", .onboarding(.chooseAI), chatGPTCode()),
            ("onboarding-3-permissions", .onboarding(.permissions),
             AnyView(PermissionsStepView(state: state(), actions: actions))),
            ("onboarding-3-permissions-granted", .onboarding(.permissions),
             AnyView(PermissionsStepView(state: state {
                 $0.trusted = true
                 $0.showsGranted = true
             }, actions: actions))),
            ("onboarding-3-permissions-summoned-stale", .onboarding(.permissions),
             AnyView(PermissionsStepView(state: state {
                 $0.reason = .hotkeyNeedsAccessibility
                 $0.showsStaleHint = true
             }, actions: actions))),
            ("onboarding-4-shortcut", .onboarding(.hotkey), shortcut { _ in }),
            ("onboarding-4-shortcut-practised", .onboarding(.hotkey), shortcut { $0.practiceDone = true }),
            ("onboarding-4-shortcut-no-notes", .onboarding(.hotkey), shortcut { $0.chordNotes = [.controlSpaceSlip] }),
            ("onboarding-4-shortcut-double-tap", .onboarding(.hotkey), shortcut {
                $0.invokeChord = nil
                $0.chordNotes = []
                $0.doubleTap = .shift
            }),
            ("onboarding-4-shortcut-dictation-note", .onboarding(.hotkey), shortcut {
                $0.invokeChord = nil
                $0.chordNotes = []
                $0.doubleTap = .control
                $0.doubleTapNotes = [.dictationControlTwice]
            }),
            ("onboarding-4-shortcut-chord", .onboarding(.hotkey), shortcut {
                $0.invokeChord = ChordLabel(modifiers: ["⌥", "⌘"], key: "G")
                $0.chordNotes = []
            }),
            ("onboarding-4-shortcut-spark-only", .onboarding(.hotkey), shortcut {
                $0.invokeChord = nil
                $0.chordNotes = []
                $0.waysIn = .warn(.sparkIsTheOnlyWayIn)
            }),
            // ⌃Space before a press of it has reached Glint (decisions 280–282):
            // the practice leads, ⌃⌃ stands in unseen; after five seconds with
            // no press, where macOS lists ⌃Space, the offer; macOS's list
            // letting go; the user's no; and before the Accessibility grant.
            ("onboarding-4-shortcut-unproven", .onboarding(.hotkey), shortcut { unproven($0, waited: false) }),
            ("onboarding-4-shortcut-offer", .onboarding(.hotkey), shortcut { unproven($0, waited: true) }),
            ("onboarding-4-shortcut-offer-untrusted", .onboarding(.hotkey), shortcut {
                unproven($0, waited: true, trusted: false)
            }),
            ("onboarding-4-shortcut-freed", .onboarding(.hotkey), shortcut {
                unproven($0, waited: true)
                $0.updateControlSpaceAsk(controlSpace: true, heldByMacOS: false, seenWorking: false, declined: false)
            }),
            ("onboarding-4-shortcut-kept-macos", .onboarding(.hotkey), shortcut {
                unproven($0, waited: true)
                $0.tapIsStandIn = false
                $0.keepsMacOSShortcut = true
                $0.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: false, declined: true)
            }),
            ("onboarding-4-shortcut-kept-macos-untrusted", .onboarding(.hotkey), shortcut {
                unproven($0, waited: true, trusted: false)
                $0.tapIsStandIn = false
                $0.keepsMacOSShortcut = true
                $0.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: false, declined: true)
            }),
            ("onboarding-4-shortcut-working", .onboarding(.hotkey), shortcut {
                $0.chordNotes = [.codeCompletion(names: ["VS Code", "Xcode"]), .controlSpaceSlip]
                $0.practiceDone = true
            }),
            ("onboarding-5-skills", .onboarding(.voice),
             AnyView(VoiceStep(state: SkillsDemo.step(), actions: SkillsDemo.actions()) { _ in })),
            ("onboarding-5-skills-editor", .onboarding(.voice),
             AnyView(VoiceStep(state: SkillsDemo.editor(), actions: SkillsDemo.actions()) { _ in })),
            ("onboarding-6-try-it", .onboarding(.tryIt), tryIt { _ in }),
            ("onboarding-6-try-it-progress", .onboarding(.tryIt), tryIt {
                $0.progress = progress([.popoverOpened(bundleID: GlintBundleID.practice),
                                        .turnStarted(bundleID: GlintBundleID.practice)])
            }),
            ("onboarding-6-try-it-paused", .onboarding(.tryIt), tryIt { $0.readiness = .sparkPaused }),
            ("onboarding-6-try-it-complete", .onboarding(.tryIt), tryIt {
                $0.progress = progress([.applied(bundleID: GlintBundleID.practice, verified: true)])
            }),
            ("onboarding-6-try-it-needs-accessibility", .onboarding(.tryIt),
             tryIt { $0.readiness = .needsAccessibility }),
            ("onboarding-6-try-it-needs-ai", .onboarding(.tryIt), tryIt { $0.readiness = .needsEngine }),
        ]
        screens.append(("onboarding-7-done", .onboardingDone, AnyView(DoneStepView(state: state {
            $0.summary = DoneSummary.make(engine: .claude, engineRegistered: true, engineStatus: account, trusted: true,
                                          invocation: .chord("⌃Space"), skills: ["Plain"], dotShows: false)
        }, actions: actions))))
        screens.append(("onboarding-7-done-missing", .onboardingDone, AnyView(DoneStepView(state: state {
            $0.installLocation = .elsewhere
            $0.summary = DoneSummary.make(engine: .chatgpt, engineRegistered: true, engineStatus: .notSignedIn,
                                          trusted: false, invocation: .none, skills: [], dotShows: true)
        }, actions: actions))))
        return screens
    }

    /// The step's recorder is App's; its face stands in, as the render tests'.
    /// A store that writes nothing: `simulated` keeps it in memory.
    private static func shortcut(_ configure: (GeneralState) -> Void) -> AnyView {
        let state = generalState()
        configure(state)
        return AnyView(ShortcutSparkStep(state: state) {
            ShortcutField(chord: state.invokeChord, isRecording: false)
        })
    }

    /// ⌃Space before a press of it has reached Glint, on a Mac as it ships
    /// (decisions 280–282): the double tap of ⌃ standing in, macOS listing
    /// ⌃Space, VS Code and Xcode installed.
    private static func unproven(_ state: GeneralState, waited: Bool, trusted: Bool = true) {
        state.invokeChord = ChordLabel(modifiers: ["⌃"], key: "Space")
        state.doubleTap = .control
        state.tapIsStandIn = true
        state.trusted = trusted
        state.doubleTapNotes = trusted ? [.dictationControlTwice] : [.dictationControlTwice, .tapNeedsAccessibility]
        state.chordNotes = [.inputSourceShortcut, .codeCompletion(names: ["VS Code", "Xcode"]), .controlSpaceSlip]
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: false, declined: false)
        state.stepWaitedForPress = waited
    }

    /// ⌃Space as the owner's Mac has it (decisions 251, 254): the default
    /// chord, the double tap off, macOS's input-source shortcut on, VS Code
    /// and Xcode installed.
    private static func generalState() -> GeneralState {
        let state = GeneralState(preferences: PreferenceStore(defaults: UserDefaults(), simulated: true),
                                 loginRow: LaunchAtLogin.row(status: .notRegistered, location: .applications),
                                 sparkShown: true, captureEnabled: false)
        state.invokeChord = ChordLabel(modifiers: ["⌃"], key: "Space")
        state.doubleTap = nil
        state.trusted = true
        state.chordNotes = [.inputSourceShortcut, .codeCompletion(names: ["VS Code", "Xcode"]), .controlSpaceSlip]
        return state
    }

    // MARK: - Settings

    private static func panes() -> [(String, CompanionRoute, AnyView)] {
        let general = generalState()
        let offering = generalState()
        unproven(offering, waited: false)
        let freed = generalState()
        unproven(freed, waited: false)
        freed.updateControlSpaceAsk(controlSpace: true, heldByMacOS: false, seenWorking: false, declined: false)
        let working = generalState()
        working.chordNotes = [.codeCompletion(names: ["VS Code", "Xcode"]), .controlSpaceSlip]
        let now = Date()
        let usage = UsageSnapshot(primary: .init(usedFraction: 0.23, windowMinutes: 300, resetsAt: nil), secondary: nil,
                                  usageAllowed: true, limitReached: false, observedAt: now)
        let ai = AIState().pane(selected: .claude, engines: [
            AIEngineFacts(engine: .claude, guide: SetupRenders.claudeGuide, status: account, installation: .found,
                          usage: usage, models: SetupRenders.models, checkedModel: "sonnet"),
            AIEngineFacts(engine: .chatgpt, guide: SetupRenders.codexGuide, status: nil, installation: .found),
        ], offerOther: true, keepWarm: true, now: now)
        let housekeeping = HousekeepingState()
        housekeeping.version = "1.0"
        housekeeping.build = "1"
        let actions = NoHousekeepingActions()
        let memory = MemoryPaneState()
        memory.isEnabled = true
        memory.folder = .ready(path: NSString(string: "~/Documents/Vault").expandingTildeInPath, sync: .notDetected)
        return [
            ("settings-general", .settings(.general), AnyView(GeneralPane(state: general) {
                ShortcutField(chord: general.invokeChord, isRecording: false)
            } captureRecorder: {
                ShortcutField(chord: nil, isRecording: false)
            })),
            ("settings-general-offer", .settings(.general), generalPane(offering)),
            ("settings-general-freed", .settings(.general), generalPane(freed)),
            ("settings-general-working", .settings(.general), generalPane(working)),
            ("settings-appearance", .settings(.appearance),
             AnyView(AppearancePane(state: AppearanceState(clearness: .balanced, textScale: TextScale(percent: 125))))),
            ("settings-ai", .settings(.ai), AnyView(AIPane(state: ai, actions: NoAIActions()))),
            ("settings-skills", .settings(.skills),
             AnyView(VoicePane(state: SkillsDemo.list(), actions: SkillsDemo.actions()))),
            ("settings-memory", .settings(.memory), AnyView(MemoryPane(state: memory))),
            ("settings-actions", .settings(.actions), AnyView(ActionsPane(
                report: ActionsLoadReport(source: .file, loaded: 6, issues: [],
                                          at: Date(timeIntervalSince1970: 1_800_000_000)),
                runtimeIssues: [], revealFailure: nil, act: PopoverFixtures.actConnectStates().first?.1,
                onReveal: {}, onReload: {}
            ))),
            ("settings-apps", .settings(.apps), AnyView(AppsPane(state: housekeeping, actions: actions))),
            ("settings-privacy", .settings(.privacy), AnyView(PrivacyPane(state: housekeeping, actions: actions))),
            ("settings-about", .settings(.about), AnyView(AboutPane(state: housekeeping, actions: actions))),
            ("settings-advanced", .settings(.advanced), AnyView(AdvancedPane(state: housekeeping, actions: actions))),
        ]
    }

    private static func generalPane(_ state: GeneralState) -> AnyView {
        AnyView(GeneralPane(state: state) {
            ShortcutField(chord: state.invokeChord, isRecording: false)
        } captureRecorder: {
            ShortcutField(chord: nil, isRecording: false)
        })
    }

    // MARK: - Drawing

    /// Draws `content` in the real root view through AppKit. The window is
    /// never ordered in, so nothing appears and nothing takes focus.
    private static func snapshot(route: CompanionRoute, content: AnyView, backdrop: Color = glass, to url: URL) {
        let size = Tokens.Obsidian.Window.size
        let model = CompanionRootModel(route: route, visited: walked)
        let root = CompanionRootView(model: model, version: "Glint 1.0", content: { _ in content },
                                     onBack: {}, onContinue: {}, onSelectPane: { _ in }, onKeep: {}, onDiscard: {})
        let hosting = NSHostingView(rootView: root.background(backdrop).environment(\.colorScheme, .dark))
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = hosting
        // The scroll column measures its content over a turn or two of the
        // run loop.
        for _ in 0 ..< 3 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        hosting.layoutSubtreeIfNeeded()
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            FileHandle.standardError.write(Data("could not render \(url.lastPathComponent)\n".utf8))
            return
        }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }
}

// MARK: - Actions that do nothing

@MainActor
private final class NoOnboardingActions: OnboardingActions {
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

@MainActor
private final class NoAIActions: AIActions {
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
private final class NoHousekeepingActions: HousekeepingActions {
    func beginAddingApp() {}
    func cancelAddingApp() {}
    func chooseApp() {}
    func addRunningApp(_: String) {}
    func removeExcludedApp(_: String) {}
    func reveal(_: StoredLocation) {}
    func forgetRecentAnswers() {}
    func openAccessibilitySettings() {}
    func setUpScreenshots() {}
    func openRepository() {}
    func showSetupAgain() {}
    func checkForUpdates() {}
    func setAutomaticUpdateChecks(_: Bool) {}
    func dismissAnnouncement(_: String) {}
    func openInspector() {}
    func togglePreparation(_: Bool) {}
}
