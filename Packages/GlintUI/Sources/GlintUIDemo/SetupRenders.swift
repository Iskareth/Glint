//  SetupRenders.swift — every engine card panel, Choose your AI and Settings
//  › AI as PNGs, for looking at (M6a lane I).
//
//  The not-installed panel is the one a developer never sees: this Mac has the
//  CLI, and uninstalling it to look at a card is not a reasonable check. So it
//  is drawn here, from the same `EngineSetup.card` the app draws, at the width
//  of Settings' content column (504 pt), and the step and the pane are drawn
//  whole from the same `AIState` values.
//
//  Since M6a the card is Obsidian and always dark (O1), so there is no light
//  variant: each sheet is drawn over the glass's dark end (`#111114`), and the
//  pane and the step also under opaque chrome (Increase Contrast and Reduce
//  Transparency). `ImageRenderer` cannot blur what is behind a window, nor
//  draw an AppKit-backed control: the model row's picker (a SwiftUI `Menu`)
//  is left blank, and the owner judges both on screen.
//
//  The commands come from a copy of each guide, because the guides live in
//  GlintEngines and nothing in this package may import it (ARCHITECTURE §2.1
//  rule 4). The app draws the real ones, and `SetupGuideTests` [Engines] pins
//  them verbatim.
//
//  Files written (`--render <dir>`): `setup-<panel>.png` for each sample
//  below, `setup-choose-ai[-opaque].png` and `setup-settings-ai[-opaque].png`.

import AppKit
import GlintCore
import GlintUI
import SwiftUI

@MainActor
enum SetupRenders {
    /// Settings' content column (`Tokens.Obsidian.Content.width`).
    static let paneWidth = Tokens.Obsidian.Content.width

    /// The glass's dark end (DESIGN §13.1), as `CompanionRenders` draws it.
    static let glass = Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x14 / 255)

    /// A copy of `ClaudeRecipe.setupGuide`, for drawing only.
    static let claudeGuide = SetupGuide(
        install: [
            .init(caption: "Official installer", text: "curl -fsSL https://claude.ai/install.sh | bash"),
            .init(caption: "Or with Homebrew", text: "brew install --cask claude-code"),
        ],
        connect: .terminal(.init(caption: "Sign in", text: "claude auth login")),
        signInAssurance: "Sign-in happens in Anthropic's own flow, in Terminal and your browser. "
            + "Glint never sees your password or your token."
    )

    /// A copy of `CodexRecipe.setupGuide`'s shape: its install commands and
    /// an in-app Connect, for drawing the device-code sign-in.
    static let codexGuide = SetupGuide(
        install: [
            .init(caption: "With Homebrew", text: "brew install --cask codex"),
            .init(caption: "Or with npm", text: "npm i -g @openai/codex"),
        ],
        connect: .inApp,
        signInAssurance: "Sign-in happens in OpenAI's own flow, in your browser. "
            + "Glint never sees your password or your token."
    )

    private static let account = EngineStatus.ready(Account(email: "you@example.com", plan: "max"))

    static let models = [
        ModelInfo(id: "sonnet", displayName: "Sonnet", isDefault: true),
        ModelInfo(id: "opus", displayName: "Opus", isDefault: false),
        ModelInfo(id: "haiku", displayName: "Haiku", isDefault: false),
    ]

    private static var usage: UsageSnapshot {
        UsageSnapshot(primary: .init(usedFraction: 0.23, windowMinutes: 300, resetsAt: nil), secondary: nil,
                      usageAllowed: true, limitReached: false, observedAt: Date())
    }

    static let samples: [(name: String, engine: EngineID, guide: SetupGuide?, status: EngineStatus?,
                          signIn: EngineSetup.DeviceCodeState)] = {
        var samples: [(name: String, engine: EngineID, guide: SetupGuide?, status: EngineStatus?,
                       signIn: EngineSetup.DeviceCodeState)] = [
            ("claude-not-installed", .claude, claudeGuide, .notInstalled, .idle),
            ("claude-not-signed-in", .claude, claudeGuide, .notSignedIn, .idle),
            ("claude-ready", .claude, claudeGuide, account, .idle),
            ("claude-checking", .claude, claudeGuide, nil, .idle),
            ("claude-problem", .claude, claudeGuide, .error("claude auth status did not answer."), .idle),
            ("chatgpt-later", .chatgpt, nil, nil, .idle),
            ("chatgpt-not-installed", .chatgpt, codexGuide, .notInstalled, .idle),
            ("chatgpt-sign-in", .chatgpt, codexGuide, .notSignedIn, .idle),
            ("chatgpt-sign-in-requesting", .chatgpt, codexGuide, .notSignedIn, .requesting),
            ("chatgpt-sign-in-completed", .chatgpt, codexGuide, .notSignedIn, .completed),
            // A failure with no reason, drawn in the card's own words.
            ("chatgpt-sign-in-failed", .chatgpt, codexGuide, .notSignedIn,
             EngineSetup.DeviceCodeState.requesting.receiving(.failed(""))),
            ("chatgpt-sign-in-refused", .chatgpt, codexGuide, .notSignedIn,
             EngineSetup.DeviceCodeState.requesting.receiving(.rejectedPage(host: "evil.example"))),
            ("chatgpt-sign-in-cancelled", .chatgpt, codexGuide, .notSignedIn, .cancelled),
            // The browser sign-in, first since 2026-11-29: starting, failed
            // and cancelled; waiting is below, with its page.
            ("chatgpt-browser-opening", .chatgpt, codexGuide, .notSignedIn, .openingBrowser),
            ("chatgpt-browser-failed", .chatgpt, codexGuide, .notSignedIn,
             EngineSetup.DeviceCodeState.openingBrowser.receiving(.notStarted)),
            ("chatgpt-browser-refused", .chatgpt, codexGuide, .notSignedIn,
             EngineSetup.DeviceCodeState.openingBrowser.receiving(.rejectedPage(host: "evil.example"))),
            ("chatgpt-browser-cancelled", .chatgpt, codexGuide, .notSignedIn, .browserCancelled),
        ]
        // A placeholder challenge on an allowed host — never a real code.
        if let page = URL(string: "https://auth.openai.com/codex/device") {
            let challenge = DeviceCodeChallenge(verificationURL: page, userCode: "QWER-7531")
            samples.append(("chatgpt-sign-in-code", .chatgpt, codexGuide, .notSignedIn, .showing(challenge)))
        }
        // A placeholder browser page — nothing of a real flow — never drawn
        // as text.
        if let page = URL(string: "https://auth.openai.com/oauth/authorize?redirect_uri=http%3A%2F%2Flocalhost%3A1455") {
            samples.append(("chatgpt-browser-waiting", .chatgpt, codexGuide, .notSignedIn,
                            .inBrowser(BrowserSignInPage(url: page))))
        }
        return samples
    }()

    static func write(into directory: URL) {
        let now = Date()
        for sample in samples {
            let isReady = if case .ready = sample.status { true } else { false }
            let card = EngineSetup.card(
                for: sample.engine, guide: sample.guide, status: sample.status, isSimulated: false,
                signIn: sample.signIn,
                usageLine: isReady ? UsageCopy.line(usage, engine: sample.engine, now: now) : nil,
                usageFraction: UsageCopy.fraction(usage), models: models, checkedModel: "sonnet"
            )
            render(EngineSetupCard(card: card).frame(width: paneWidth),
                   to: directory.appendingPathComponent("setup-\(sample.name).png"))
        }

        let engines = [
            AIEngineFacts(engine: .claude, guide: claudeGuide, status: account, installation: .found, usage: usage,
                          models: models, checkedModel: "sonnet"),
            AIEngineFacts(engine: .chatgpt, guide: codexGuide, status: nil, installation: .found),
        ]
        let state = AIState()
        state.read(footprintBytes: 312 * 1_048_576, of: .claude)
        state.selfTestFinished(SelfTestCopy.message(
            for: SelfTestReport(outcome: .passed, firstToken: .milliseconds(843), total: .milliseconds(1021),
                                simulated: false),
            engine: .claude
        ))
        let pane = state.pane(selected: .claude, engines: engines, offerOther: true, keepWarm: true, now: now)
        let step = AIState.chooseAI(
            selected: .claude,
            engines: [AIEngineFacts(engine: .claude, guide: claudeGuide, status: .notInstalled,
                                    installation: .notFound),
                      AIEngineFacts(engine: .chatgpt, guide: codexGuide, status: nil, installation: .found)],
            asked: [], now: now
        )
        let actions = NoActions()
        let stepWidth = Tokens.Obsidian.Onboarding.contentWidth
        defer { DesignContextOverride.current = nil }
        for (suffix, opaque) in [("", false), ("-opaque", true)] {
            DesignContextOverride.current = DesignContext(reduceMotion: false, opaqueChrome: opaque, dark: true)
            render(AIPane(state: pane, actions: actions).frame(width: paneWidth),
                   backdrop: opaque ? Tokens.Obsidian.Opaque.root.color : glass,
                   to: directory.appendingPathComponent("setup-settings-ai\(suffix).png"))
            render(ChooseAIStep(state: step, actions: actions).frame(width: stepWidth),
                   backdrop: opaque ? Tokens.Obsidian.Opaque.root.color : glass,
                   to: directory.appendingPathComponent("setup-choose-ai\(suffix).png"))
        }
    }

    private static func render(_ view: some View, backdrop: Color = glass, to url: URL) {
        let renderer = ImageRenderer(content: view.padding(20).background(backdrop)
            .environment(\.colorScheme, .dark))
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else {
            FileHandle.standardError.write(Data("could not render \(url.lastPathComponent)\n".utf8))
            return
        }
        try? png.write(to: url)
    }
}

/// The renders only draw: nothing here acts.
@MainActor
private final class NoActions: AIActions {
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
