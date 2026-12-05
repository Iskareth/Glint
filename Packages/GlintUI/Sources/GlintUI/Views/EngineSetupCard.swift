//  EngineSetupCard.swift — one engine's card, in Choose your AI and Settings ›
//  AI, on Obsidian (M6a lane I; DESIGN §13).
//
//  Renders an `EngineSetup.Card` and reports the user's intents — copy this
//  command, open Terminal, check again, choose a model, and for an in-app
//  sign-in start the browser sign-in, open its page again, get a code, open
//  the code's page, copy the code, cancel — back through closures. It copies
//  nothing and opens nothing itself (ARCHITECTURE §2.1 rule 4): the App wires
//  the pasteboard, `NSWorkspace` and the engine. Each page opens from here
//  only through its button's action, never on appearance (PLAN §11: Glint
//  does not drive the browser) — the browser sign-in's first opening is the
//  answer to the press that started it, run by `DeviceCodeSignIn`, not by
//  the card — and `DeviceCodeSetupTests` and `BrowserSignInSetupTests` read
//  this file to keep it so. It lives here rather
//  than in `App/` so that every panel can be drawn without the app — by
//  `AIRenderTests`, and by `swift run GlintUIDemo --render` for the
//  not-installed panel nobody can see on a Mac that has the CLI.
//
//  The card is a panel of the always-dark companion window: the title, its
//  readout — the state in a few uppercase words beside a dot whose shape says
//  it too (D39) — and the detail; then what there is to do; and, ready, the
//  model row and the usage line over its bar. Every word it shows is
//  `EngineSetup`'s or `Copy.AI`'s — the card's own controls included — so
//  DESIGN §9.5 and the tests see them, and no literal lives here (the rule
//  `Copy.swift` states for the popover).
//
//  The model picker is a SwiftUI `Menu` (`ObsidianPickerButton`), which
//  `ImageRenderer` cannot draw: it is judged on screen, and the rest of the
//  card is render-tested.

import GlintCore
import SwiftUI

public struct EngineSetupCard: View {
    let card: EngineSetup.Card
    let onCopy: (SetupGuide.Command) -> Void
    let onOpenTerminal: () -> Void
    let onCheckAgain: () -> Void
    let onChooseModel: (String) -> Void
    let onRequestCode: () -> Void
    let onRequestBrowserSignIn: () -> Void
    let onReopenSignInPage: (BrowserSignInPage) -> Void
    let onOpenSignInPage: (DeviceCodeChallenge) -> Void
    let onCopyCode: (DeviceCodeChallenge) -> Void
    let onCancelSignIn: () -> Void
    /// Under Choose your AI's tiles, which already name the engine and say what
    /// it runs on: one line, the status or the name beside the readout.
    let compact: Bool

    /// The command whose button says "Copied" for a moment. The copy has no
    /// other visible result — the clipboard is not on screen.
    @State private var justCopied: String?
    /// The same for the sign-in code's Copy.
    @State private var codeCopied = false

    /// The in-app sign-in's intents (`EngineSetup.DeviceCodePanel`):
    /// `onRequestBrowserSignIn` starts the browser sign-in
    /// (`DeviceCodeSignIn.requestBrowser`) and `onReopenSignInPage` hands the
    /// App the waiting one's page to open again — a page, never a bare URL;
    /// `onRequestCode` starts a code's attempt (`DeviceCodeSignIn.request`);
    /// `onOpenSignInPage` hands the App a challenge that already passed the
    /// allow-list, whose page it opens with `NSWorkspace`; `onCopyCode` hands
    /// it the challenge whose code it writes with
    /// `EngineSetup.codeClipboardMarkerTypes`; `onCancelSignIn` cancels
    /// (`DeviceCodeSignIn.cancel`). Both hand over the challenge, never a bare
    /// URL or string: the page's address is credential material until
    /// redeemed as much as the code is (THREAT-MODEL A3), and the challenge
    /// stays redacted in any log line on the way. `onCheckAgain` re-captures
    /// the login shell's `PATH` and looks again (D26); `onChooseModel` hands
    /// back a model's id (`EngineSetup.ModelChoice`).
    public init(
        card: EngineSetup.Card,
        onCopy: @escaping (SetupGuide.Command) -> Void = { _ in },
        onOpenTerminal: @escaping () -> Void = {},
        onCheckAgain: @escaping () -> Void = {},
        onChooseModel: @escaping (String) -> Void = { _ in },
        onRequestCode: @escaping () -> Void = {},
        onRequestBrowserSignIn: @escaping () -> Void = {},
        onReopenSignInPage: @escaping (BrowserSignInPage) -> Void = { _ in },
        onOpenSignInPage: @escaping (DeviceCodeChallenge) -> Void = { _ in },
        onCopyCode: @escaping (DeviceCodeChallenge) -> Void = { _ in },
        onCancelSignIn: @escaping () -> Void = {},
        compact: Bool = false
    ) {
        self.card = card
        self.onCopy = onCopy
        self.onOpenTerminal = onOpenTerminal
        self.onCheckAgain = onCheckAgain
        self.onChooseModel = onChooseModel
        self.onRequestCode = onRequestCode
        self.onRequestBrowserSignIn = onRequestBrowserSignIn
        self.onReopenSignInPage = onReopenSignInPage
        self.onOpenSignInPage = onOpenSignInPage
        self.onCopyCode = onCopyCode
        self.onCancelSignIn = onCancelSignIn
        self.compact = compact
    }

    public var body: some View {
        DesignContextBox { design in
            ObsidianPanel {
                VStack(alignment: .leading, spacing: EngineCardLayout.gap) {
                    if compact {
                        // The engine's glyph only where the title is its
                        // name, not a status line (decision 355).
                        EngineCardHeader(title: card.statusLine ?? card.title, detail: nil, readout: card.readout,
                                         engine: card.statusLine == nil ? card.engine : nil)
                    } else {
                        EngineCardHeader(title: card.title, detail: card.detail, readout: card.readout,
                                         engine: card.engine)
                    }
                    setup(design)
                }
                .padding(Tokens.Obsidian.Panel.padding)
                if !card.models.isEmpty {
                    ObsidianRow(title: Copy.AI.model, separatorAbove: true) {
                        ObsidianPickerButton(
                            keycaps: [],
                            label: card.modelLabel ?? Copy.AI.engineDefaultModel,
                            accessibilityTitle: Copy.AI.model
                        ) {
                            ForEach(card.models) { model in
                                Button(model.title) { onChooseModel(model.id) }
                            }
                        }
                    }
                }
                if let usage = card.usage {
                    usageArea(usage, design: design)
                }
            }
        }
        .task(id: justCopied) {
            guard justCopied != nil else { return }
            do {
                try await Task.sleep(for: .seconds(Tokens.Motion.noticeAutoDismiss))
            } catch {
                return // A second copy replaced this one; its own task resets it.
            }
            justCopied = nil
        }
        .task(id: codeCopied) {
            guard codeCopied else { return }
            do {
                try await Task.sleep(for: .seconds(Tokens.Motion.noticeAutoDismiss))
            } catch {
                return
            }
            codeCopied = false
        }
    }

    /// What there is to do: the status sentence where it says more than the
    /// readout, the instruction, the commands or the in-app sign-in, the
    /// buttons and the footnote.
    @ViewBuilder
    private func setup(_ design: DesignContext) -> some View {
        if !compact, let statusLine = card.statusLine {
            Text(statusLine)
                .obsidianType(Tokens.Obsidian.Panel.titleSize, lineHeight: Tokens.Obsidian.Panel.titleLineHeight)
                .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                .fixedSize(horizontal: false, vertical: true)
        }
        if let instruction = card.instruction {
            Text(instruction)
                .obsidianType(Tokens.Obsidian.Panel.detailSize, lineHeight: Tokens.Obsidian.Panel.detailLineHeight)
                .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(card.commands) { command in
            commandRow(command, design: design)
        }
        if let deviceCode = card.deviceCode {
            deviceCodeArea(deviceCode, design: design)
        }
        if card.offersTerminal || card.offersCheckAgain {
            HStack(spacing: EngineCardLayout.buttonGap) {
                if card.offersTerminal {
                    Button(EngineSetup.openTerminalTitle, action: onOpenTerminal)
                        .buttonStyle(ObsidianButtonStyle(.secondary))
                }
                if card.offersCheckAgain {
                    Button(Copy.AI.checkAgain, action: onCheckAgain)
                        .buttonStyle(ObsidianButtonStyle(.secondary))
                }
            }
        }
        if let footnote = card.footnote {
            Text(footnote)
                .obsidianType(Tokens.Obsidian.Panel.detailSize, lineHeight: Tokens.Obsidian.Panel.detailLineHeight)
                .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The caption beside its command, so two commands read as two lines.
    private func commandRow(_ command: SetupGuide.Command, design: DesignContext) -> some View {
        HStack(alignment: .center, spacing: EngineCardLayout.wellPadding) {
            Text(command.caption)
                .obsidianType(Tokens.Obsidian.Panel.detailSize, lineHeight: Tokens.Obsidian.Panel.detailLineHeight)
                .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: EngineCardLayout.captionWidth, alignment: .leading)
            HStack(alignment: .center, spacing: 8) {
                // Selectable as well as copyable: some people will want to read
                // it, or copy half of it, before they run it.
                Text(command.text)
                    .font(EngineCardLayout.mono)
                    .textSelection(.enabled)
                    .foregroundStyle(ObsidianSurface.ink(.strong, on: .control, design: design))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(EngineSetup.copyTitle(copied: justCopied == command.text)) {
                    onCopy(command)
                    justCopied = command.text
                    AccessibilityNotification.Announcement(Copy.Announcement.copied).post()
                }
                .buttonStyle(ObsidianButtonStyle(.secondary, on: .control))
                .accessibilityLabel(EngineSetup.copyLabel(for: command))
            }
            .padding(.leading, EngineCardLayout.wellPadding)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .background { EngineCardWell(design: design) }
        }
    }

    // MARK: The model row and the meter

    /// The usage line, uppercase and tabular as a readout (D39), over its bar.
    private func usageArea(_ usage: String, design: DesignContext) -> some View {
        let readout = Tokens.Obsidian.Readout.self
        return VStack(alignment: .leading, spacing: 6) {
            Text(usage)
                .obsidianType(readout.size, .medium, lineHeight: readout.lineHeight, tracking: readout.tracking,
                              uppercase: true, tabular: true)
                .foregroundStyle(ObsidianSurface.ink(.readout, on: .panel, design: design))
                .fixedSize(horizontal: false, vertical: true)
            if let fraction = card.usageFraction {
                UsageBar(fraction: fraction)
            }
        }
        .padding(Tokens.Obsidian.Panel.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(ObsidianSurface.separator(on: .panel, design: design).color)
                .frame(height: ObsidianSurface.hairlineWidth(design))
                .padding(.leading, Tokens.Obsidian.Panel.separatorInset)
                .accessibilityHidden(true)
        }
    }

    // MARK: The in-app sign-in

    private func deviceCodeArea(_ panel: EngineSetup.DeviceCodePanel, design: DesignContext) -> some View {
        VStack(alignment: .leading, spacing: EngineCardLayout.gap) {
            if let challenge = panel.challenge, let address = panel.address {
                pageRow(challenge, address: address, design: design)
                codeRow(challenge, design: design)
            }
            if let progress = panel.progress {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(progress)
                        .obsidianType(Tokens.Obsidian.Panel.titleSize, lineHeight: Tokens.Obsidian.Panel.titleLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.strong, on: .panel, design: design))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if panel.offersCancel, panel.browserPage == nil {
                        Button(EngineSetup.cancelSignInTitle, action: onCancelSignIn)
                            .buttonStyle(ObsidianButtonStyle(.secondary))
                    }
                }
            }
            if let retry = panel.retryLine {
                Text(retry)
                    .obsidianType(Tokens.Obsidian.Panel.detailSize, lineHeight: Tokens.Obsidian.Panel.detailLineHeight)
                    .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let hint = panel.expiryHint {
                Text(hint)
                    .obsidianType(Tokens.Obsidian.Panel.detailSize, lineHeight: Tokens.Obsidian.Panel.detailLineHeight)
                    .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if panel.requestTitle != nil || panel.browserFallbackTitle != nil {
                // A code's request and, quietly beside it after a code's
                // attempt ended, the way back to the browser sign-in.
                HStack(alignment: .center, spacing: EngineCardLayout.buttonGap) {
                    if let title = panel.requestTitle {
                        Button(title, action: onRequestCode)
                            .buttonStyle(ObsidianButtonStyle(.secondary))
                    }
                    if let title = panel.browserFallbackTitle {
                        Button(title, action: onRequestBrowserSignIn)
                            .buttonStyle(ObsidianButtonStyle(.link, on: .panel))
                            .padding(.leading, EngineCardLayout.buttonGap)
                    }
                }
            }
            if panel.browserTitle != nil || panel.browserPage != nil || panel.codeFallback != nil {
                signInActions(panel, design: design)
            }
            Text(panel.separateSignInNote)
                .obsidianType(Tokens.Obsidian.Panel.detailSize, lineHeight: Tokens.Obsidian.Panel.detailLineHeight)
                .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The browser sign-in's buttons — `Sign in to ChatGPT` to start one, or,
    /// while one waits, its page opened again and Cancel — and, quietly
    /// beside them, the way to the device code, with the sentence that says
    /// what the code needs on the provider's side: one row, so the usual
    /// Connect panel fits its band. The page opens again from its button's
    /// action only, with the page itself, never a bare URL, and is never drawn
    /// as text: the user checks the host in the browser's own address bar.
    private func signInActions(_ panel: EngineSetup.DeviceCodePanel, design: DesignContext) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: EngineCardLayout.buttonGap) {
                if let title = panel.browserTitle {
                    Button(title, action: onRequestBrowserSignIn)
                        .buttonStyle(ObsidianButtonStyle(.secondary))
                }
                if let page = panel.browserPage {
                    Button(EngineSetup.reopenPageTitle) {
                        onReopenSignInPage(page)
                    }
                    .buttonStyle(ObsidianButtonStyle(.secondary))
                    if panel.offersCancel {
                        Button(EngineSetup.cancelSignInTitle, action: onCancelSignIn)
                            .buttonStyle(ObsidianButtonStyle(.secondary))
                    }
                }
                if let fallback = panel.codeFallback {
                    Button(fallback.title, action: onRequestCode)
                        .buttonStyle(ObsidianButtonStyle(.link, on: .panel))
                        .padding(.leading, EngineCardLayout.buttonGap)
                }
            }
            if let note = panel.codeFallback?.note {
                Text(note)
                    .obsidianType(Tokens.Obsidian.Panel.detailSize, lineHeight: Tokens.Obsidian.Panel.detailLineHeight)
                    .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The page as text the user can read — and check the host of — before
    /// opening it, and select to type into a browser of their choosing. The
    /// text is `EngineSetup.shownAddress(of:)`, never the URL itself: the
    /// selectable text carries no query, fragment or code.
    private func pageRow(_ challenge: DeviceCodeChallenge, address: String, design: DesignContext) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(address)
                .font(EngineCardLayout.mono)
                .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(EngineSetup.openSignInPageTitle) {
                onOpenSignInPage(challenge)
            }
            .buttonStyle(ObsidianButtonStyle(.secondary))
        }
    }

    /// The code, large and monospaced, to be read off the screen and typed or
    /// pasted into the browser. **Not selectable**: the Copy button is the
    /// only way it reaches the clipboard, so every copy carries the transient
    /// and concealed markers (`EngineSetup.codeClipboardMarkerTypes`).
    private func codeRow(_ challenge: DeviceCodeChallenge, design: DesignContext) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(challenge.userCode)
                .font(EngineCardLayout.code)
                .foregroundStyle(ObsidianSurface.ink(.primary, on: .control, design: design))
                .accessibilityLabel(EngineSetup.spokenCode(challenge.userCode))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(EngineSetup.copyTitle(copied: codeCopied)) {
                onCopyCode(challenge)
                codeCopied = true
                AccessibilityNotification.Announcement(Copy.Announcement.copied).post()
            }
            .buttonStyle(ObsidianButtonStyle(.secondary, on: .control))
            .accessibilityLabel(EngineSetup.copyCodeLabel)
        }
        .padding(.horizontal, EngineCardLayout.wellPadding)
        .padding(.vertical, 8)
        .background { EngineCardWell(design: design) }
    }
}

/// The card's title, its readout and its detail line. Pure SwiftUI, shared
/// with Settings › AI's closed card, so the two read alike.
struct EngineCardHeader: View {
    let title: String
    let detail: String?
    let readout: EngineReadout
    /// The engine the title names, whose glyph goes beside it (decision 355);
    /// nil where the title is a status line, under a tile that names it.
    var engine: EngineID?

    var body: some View {
        DesignContextBox { design in
            VStack(alignment: .leading, spacing: 2) {
                // The readout beside the title while both fit on one line;
                // under it when a long email would not.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        titleText(design)
                        Spacer(minLength: 0)
                        readoutView.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        titleText(design)
                        readoutView
                    }
                }
                if let detail {
                    Text(detail)
                        .obsidianType(Tokens.Obsidian.Panel.detailSize,
                                      lineHeight: Tokens.Obsidian.Panel.detailLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func titleText(_ design: DesignContext) -> some View {
        HStack(alignment: .center, spacing: Tokens.Obsidian.EngineGlyph.gap) {
            if let engine {
                // Glint's own glyph for the engine, never a provider's logo;
                // hidden from VoiceOver, which reads the name (decision 355).
                EngineGlyph(engine, size: Tokens.Obsidian.EngineGlyph.cardSize,
                            ink: ObsidianSurface.ink(.row, on: .panel, design: design))
            }
            Text(title)
                .obsidianType(Tokens.Obsidian.Panel.titleSize, .semibold,
                              lineHeight: Tokens.Obsidian.Panel.titleLineHeight)
                .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var readoutView: some View {
        StatusReadout(readout.state, text: readout.text, on: .panel)
    }
}

/// The dark well a command or the sign-in code sits in: the picker's control
/// layer (`ObsidianSurface.fill(.control, _:)`).
struct EngineCardWell: View {
    let design: DesignContext

    var body: some View {
        let fill = ObsidianSurface.fill(.control, design)
        let shape = RoundedRectangle(cornerRadius: Tokens.Obsidian.Picker.radius, style: .continuous)
        ZStack {
            if let paint = fill.paint { shape.fill(paint.color) }
            if let border = fill.border {
                shape.strokeBorder(border.color, lineWidth: ObsidianSurface.hairlineWidth(design))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The card's spacing and its two monospaced faces.
enum EngineCardLayout {
    /// Between the card's blocks.
    static let gap: CGFloat = 10
    static let buttonGap: CGFloat = 8
    /// Inside a command's or the code's well.
    static let wellPadding: CGFloat = 10
    /// A command's caption, beside its well: `Official installer` on one line.
    static let captionWidth: CGFloat = 104
    /// A command, and the sign-in page's address.
    static let mono = Font.system(size: 12, design: .monospaced)
    /// The one-time code, read off the screen and typed.
    static let code = Font.system(size: 24, weight: .semibold, design: .monospaced)
}
