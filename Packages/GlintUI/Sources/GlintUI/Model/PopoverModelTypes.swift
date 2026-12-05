//  PopoverModelTypes.swift — the render-model vocabulary of the popover.
//
//  These are UI types: they describe what is on screen, not what happened.
//  Everything that crosses a module boundary is a GlintCore type (`Mode`,
//  `PrimaryAction`, `EngineID`, `EngineError.Kind`, `AnchorRect`), and this file
//  never redefines one.
//
//  `ChipItem` is the one type that looks like a domain type and is not: the
//  domain type is `Action` from `actions.json`, which lands in GlintCore in M5
//  (ARCHITECTURE §2). Until then — and after, since the view still needs an
//  index for ⌘1–⌘5 and a stable identity for SwiftUI — `Coordinator` maps an
//  action to a `ChipItem`. GlintUI must not reach for `actions.json` itself.

import Foundation
import GlintCore

/// The states DESIGN §4.2 gives the **panel**.
///
/// `Spark`, `Applying` and `Applied` are session states with no panel on
/// screen, so they are not here: `Applying` is "the panel has faded and been
/// ordered out" (DESIGN §4.2), which the panel controller expresses by being
/// hidden, and `Coordinator` owns the rest.
public enum PopoverState: String, Sendable, Equatable, CaseIterable {
    /// Prompt field, chips, footer. Also the *No selection* variant, which is
    /// this state plus `SessionModel.noticeRow`.
    case prompt
    /// The sent prompt, the status line or the growing result, the follow-up
    /// field below it, `esc Stop`.
    case streaming
    /// A finished turn, with the follow-up field below it.
    case result
    /// One sentence, one action, the result retained when the error carries one.
    case error
    /// Card layout: one sentence, one button, no field and no chips.
    case engineMissing
    /// Notice surface: one row, no input, no footer, auto-dismissed.
    case notice
    /// Act mode's own layout (M8, DESIGN decision 190): the sent prompt —
    /// the chip's title — then the Review card, or the line saying the
    /// fields are being written; no capsule, no chips, no answer to apply.
    /// The card owns the keyboard (`KeyMap.actAction`).
    case act
}

/// Where the prompt capsule sits in the standard layout (DESIGN §6.5).
///
/// One capsule, two places: under the context line while the user is writing
/// the first prompt, and **below the answer** from the moment it is sent, so the
/// user can keep talking without the field ever leaving the screen (decision
/// 61, owner 2026-10-04). It is one view in both places — `PopoverView` keeps it
/// in a single structural slot and moves the other rows around it — so the
/// field's text view, and with it the caret, survives the move.
public enum CapsulePlacement: Sendable, Equatable {
    /// Prompt: under the context line, above the chips.
    case top
    /// Streaming, Result and Error: under the result area, the error row and
    /// its button, above the footer — the follow-up field.
    case belowBody
}

/// Where keyboard focus is inside the panel (DESIGN §4.3, §10).
///
/// M5's targets are each in the Tab order only while the state that draws
/// them is set (`FocusRing.order`), so a session with none of it set Tabs
/// exactly as M4 did.
public enum FocusTarget: Sendable, Equatable, Hashable {
    case field
    /// The memory icon at the field's right end (M10a; T33's guard), there
    /// while a note goes along, typing or not (`SessionModel
    /// .showsMemoryIcon`). ⇧⇥ from the field reaches it in Prompt and below
    /// an answer — it is the ring's last stop — and ⏎, ␣ or a click opens its
    /// list of the notes, where ⌫ on a row drops one (`KeyMap`).
    case memoryIcon
    /// One of the two icons beside the bar — or in the card's corner once it
    /// has grown — model & effort and past conversations (M10a). Always in
    /// the Tab order where drawn, tucked in or not: Tab brings them out, and
    /// VoiceOver sees them while they are tucked.
    case icon(PopoverIcon)
    /// The context line's skills control — M5's voice control, renamed by
    /// M9's seam (lane S makes it the skills').
    case skills
    /// The context line's `Memory · n` control (M9 lane M). The seam draws
    /// none, so it is in no Tab order yet.
    case memory
    case chip(Int)
    case result
    case button
    /// The context line's leading text, which opens What's sent (L18).
    case whatsSent
    /// The screenshot's thumbnail in the context line, while it is unsent:
    /// ⌫ removes it (L1).
    case attachment
    /// The capsule's trailing capture button (O1).
    case captureButton
    /// The context line's conversation control (L15).
    case conversation
    /// A row of the open in-panel list (`SessionModel.list`).
    case listRow(Int)
    /// A row of the history section below the field (L21).
    case historyRow(Int)
    /// Streaming's Stop control, in the footer.
    case stopButton
    /// A model-filled field of the Review card (M8), by its index in
    /// `ActCardModel.fields` (`ActCardModel.editableFieldIndices`): in the
    /// Tab order of the Act state only, where the card's keys are its own
    /// (`KeyMap.actAction`).
    case actField(Int)
    /// A button of an act conversation's head card (the build spec §6: Tab
    /// cycles field → card editors → buttons). ⏎ and ␣ press it.
    case actButton(ActCardButton)
    /// A button of the Connect card (the owner's decision of 2026-11-17):
    /// `Connect Linear` or `Ask without Linear`. ⏎ and ␣ press it.
    case connectButton(ActConnectButton)
    /// A decided act card's fold, by its call's `tool_use_id` (M10a lane P1;
    /// lane C's question): ⏎ or ␣ opens or closes it. In the Act state's
    /// ring after Claude's words, in the order the folds are drawn.
    case fold(String)
    /// The latest exchange's sent screenshot, small at the end of its `YOU`
    /// line (M10a lane P1; DESIGN decision 325): ␣ or ⏎ shows it larger and
    /// small again, and Esc shows it small before it closes the popover. A
    /// stop below a finished answer or an error, where the exchange's
    /// manifest says a screenshot went.
    case sentScreenshot
    /// "Tell Glint's maker" under an act's stop (lane W, AL-5): ⏎ or ␣ opens
    /// the prefilled issue in the browser. In the Act state's ring last of
    /// the closing lines, only while the ended conversation offers it.
    case reportLink
}

/// The buttons of a conversation's preview, in their order.
public enum ActCardButton: Sendable, Equatable, Hashable, CaseIterable {
    /// Declines this call; the conversation goes on.
    case cancel
    /// Approves this call and, once it has gone, sets its tool to Always allow.
    case alwaysAllow
    /// ⌘⏎: approves this call alone.
    case approve
}

/// One quick-action chip (DESIGN §5).
public struct ChipItem: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    /// Where the action's answer goes, when it narrows the mode's own
    /// (`actions.json`'s `output`). `nil` is the mode's default. The chip's
    /// footer names a narrower one before it runs (DESIGN §5).
    public let destination: Destination?
    /// The engine the action is pinned to, when that is not the selected
    /// one — `ChatGPT` — so the footer can say `Run on ChatGPT` before any
    /// text goes there (DESIGN decision L23). `nil` runs on the selected
    /// engine.
    public let engineName: String?
    /// The label of the destination an action bound to a tool writes to, as
    /// the user (M8): the chip says `writes to ENG triage as you` before it
    /// runs, in its footer, tooltip and VoiceOver hint (`ChipDisclosure`).
    /// `nil` for an action that only answers with text.
    public let actLabel: String?

    public init(id: String, title: String, destination: Destination? = nil, engineName: String? = nil,
                actLabel: String? = nil)
    {
        self.id = id
        self.title = title
        self.destination = destination
        self.engineName = engineName
        self.actLabel = actLabel
    }

    public init(title: String) {
        self.init(id: title, title: title)
    }
}

/// Which notice line is shown — as the *notice surface* (auto-dismissed after
/// `motion.noticeAutoDismiss`) or as the inline row of the No-selection state,
/// where it stays for the popover session (DESIGN §4.2).
public enum NoticeKind: Sendable, Equatable {
    /// `Secure input is on in {App}.` — the only one with a `lock.fill` glyph.
    case secureInput(appName: String)
    /// `Glint is off in {App}.` — the excluded-app case only.
    case excludedApp(appName: String)
    /// `No text selected — asking without context.`
    case noSelection
    /// `Couldn't read the selection — asking without it.`
    case unreadableSelection
    /// `Pasted into {App} — Glint can't check it there.` The one notice that is
    /// not about something being blocked: the paste happened, into an app that
    /// offers nothing to read it back from (PLAN §4.7, decided 2026-09-24). It
    /// replaces the error row's Paste action, which there would paste a second
    /// copy, and it explains itself on hover (DESIGN §9.4).
    case pasteUnchecked(appName: String)
    /// `Glint couldn't take the screenshot.` An inline row like No selection,
    /// never a surface: the popover stays, with whatever it held (L11).
    case captureFailed

    /// Whether the notice surface stays while the pointer is on it. True
    /// exactly for a notice that explains itself on hover (`Copy.noticeHelp`):
    /// it must not vanish in the middle of being read, and it goes 2.5 s after
    /// the pointer leaves (DESIGN §9.4). The others keep their plain 2.5 s.
    public var holdsWhileHovered: Bool { Copy.noticeHelp(self) != nil }
}

/// What the one action of an Error or card layout does. The view reports it
/// back; `Coordinator` decides what it means.
public enum ErrorAction: Sendable, Equatable {
    case openSetup
    case showInstallHelp
    case connect
    case useOtherEngine(EngineID)
    /// The self-test of the engine the row names — the one that ran the
    /// turn, which after a menu switch is not the selected one
    /// (`SessionRules.errorSituation`).
    case runSelfTest(EngineID)
    case howToUpdate
    /// `Check for updates`: Sparkle's window, at the user's request — the
    /// menu's `Check for updates…` from the row of a CLI that changed in a
    /// way this Glint does not know (`.cliChanged`). Offered only in a build
    /// whose updater runs (`ErrorSituation.engine`'s `canCheckForUpdates`).
    case checkForUpdates
    case tryAgain
    case copyInstead
    case paste
    case openSystemSettings
    /// `Send without screenshot`: the last turn again, with its image left
    /// out — the one way past a model that cannot read images without
    /// removing the capture by hand (DESIGN decision L12).
    case sendWithoutScreenshot
    /// The Screenshots setup window (DESIGN decision L11).
    case openScreenshotSetup
    /// `Close`: the row of a turn whose conversation was forgotten, where
    /// the action would have sent that turn again (DESIGN decision 99,
    /// `ErrorPresentation.forgettingTurn`). The popover closes, as Esc
    /// closes it.
    case close
    /// `Choose skills`: the skills list, in the panel, where one can be
    /// turned off — the row of a turn refused because the skills on are over
    /// the budget (M9). It sends nothing.
    case chooseSkills

    /// Whether running the action closes the popover first: the actions that
    /// go to a window — setup, Settings, the self-test's alert — and leave
    /// the popover session behind, and `Close`. The others stay in the
    /// popover, where an unsent screenshot and the user's draft survive
    /// them. `Coordinator` [App] closes on exactly these (`runErrorAction`).
    public var closesPopover: Bool {
        switch self {
        case .openSetup, .showInstallHelp, .connect, .runSelfTest, .howToUpdate, .checkForUpdates,
             .openSystemSettings, .openScreenshotSetup, .close:
            true
        case .useOtherEngine, .tryAgain, .copyInstead, .paste, .sendWithoutScreenshot, .chooseSkills:
            false
        }
    }

    /// Whether the action sends the last turn again — `Try again`, `Use
    /// {Other} instead`, `Send without screenshot` — which nothing may do
    /// once that turn's conversation is forgotten (DESIGN decision 99).
    public var repeatsLastTurn: Bool {
        switch self {
        case .tryAgain, .useOtherEngine, .sendWithoutScreenshot:
            true
        case .openSetup, .showInstallHelp, .connect, .runSelfTest, .howToUpdate, .checkForUpdates, .copyInstead,
             .paste, .openSystemSettings, .openScreenshotSetup, .close, .chooseSkills:
            false
        }
    }
}

/// The situation an Error row describes. Engine failures arrive as an
/// `EngineError.Kind` — the only thing the UI switches on (GlintCore) — and the
/// Glint-side failures of the insertion pipeline arrive as their own cases.
public enum ErrorSituation: Sendable, Equatable {
    /// `screenshotWasTheQuestion`: the failed turn carried a screenshot and
    /// nothing else to ask — no words typed, no action's instruction
    /// (`ErrorAction.turnWithoutScreenshot` gives nil). Only `.imagesUnsupported`
    /// reads it: `Send without screenshot` would have nothing to send, so the
    /// row offers what can still answer the question (`Copy.error`).
    ///
    /// `canCheckForUpdates`: this build runs the updater (M7 — a Release
    /// build with its key, `UpdateAvailability.ready`). Only `.cliChanged`
    /// reads it: the row offers `Check for updates` where there is one to
    /// check, and something that works where there is not (`Copy.error`).
    case engine(kind: EngineError.Kind, engine: EngineID, otherEngineReady: Bool, providerMessage: String?,
                screenshotWasTheQuestion: Bool = false, canCheckForUpdates: Bool = false)
    case noEngineConfigured
    /// The pre-insertion re-read found different text (DESIGN §4.2).
    case selectionChanged
    /// The read-back after a paste did not match (PLAN §4.7).
    case pasteUnverified
    /// **Insert** could not put a caret beside the selection, so nothing was
    /// written at all.
    ///
    /// Distinct from `pasteUnverified` because that sentence says the document
    /// may have changed, and here it certainly did not: the refusal happens
    /// before the first write. Saying "couldn't confirm" would send the user to
    /// look for text that is not there.
    case insertNeedsACaret
    /// The bounded wait in Applying ended with the source app still away.
    case sourceAppDidNotReturn(appName: String)
    case accessibilityPermissionMissing
    /// A first turn the skills on may not carry — over the 30,000 together,
    /// once a skill edited in another editor was read (M9; `PromptBuilder
    /// .skillsRefusal`). Nothing was sent; nothing was dropped or cut.
    case skillsOverBudget(SkillBudgetRefusal)
    /// A first turn with a skill on whose file no longer loads — edited in
    /// another editor past a cap, say (M9; `SkillSelection.unloadable`).
    /// Nothing was sent; the skill was not left out in silence.
    case skillNotLoaded(fileName: String)
}

/// One sentence plus exactly one action (DESIGN §9.4).
public struct ErrorPresentation: Sendable, Equatable {
    public let sentence: String
    public let actionTitle: String
    public let action: ErrorAction
    /// The error row's glyph, 13 pt (DESIGN §6.5): from M10a the monochrome
    /// warning, ⚠︎ at its weight (`WarningMark`).
    public let symbolName: String

    public init(
        sentence: String,
        actionTitle: String,
        action: ErrorAction,
        symbolName: String = WarningMark.symbol
    ) {
        self.sentence = sentence
        self.actionTitle = actionTitle
        self.action = action
        self.symbolName = symbolName
    }
}

extension ErrorPresentation {
    /// The row once the turn it is about belongs to a forgotten conversation
    /// (DESIGN decision 99; the M5 review, findings 0 and 5): the same
    /// sentence, and `Close` where the action would send that turn again —
    /// with every earlier turn a continued conversation replayed — to be
    /// answered from and recorded once more. A row whose action repeats
    /// nothing is left as it is.
    public func forgettingTurn() -> ErrorPresentation {
        guard action.repeatsLastTurn else { return self }
        return ErrorPresentation(sentence: sentence, actionTitle: Copy.closeAction, action: .close,
                                 symbolName: symbolName)
    }
}

extension ErrorAction {
    /// What `Send without screenshot` sends (DESIGN decision L12): the failed
    /// turn with its screenshot left out — or nothing, when the screenshot
    /// was the question.
    ///
    /// The turn needs words of its own: something typed, or an action's
    /// instruction. The selection is not a question. A follow-up never
    /// carries it, so a screenshot sent alone below an answer would go out
    /// as an empty follow-up; a first turn would go out as a bare selection
    /// with nothing asked of it. Either spends the user's usage on a turn
    /// that says nothing, under a sent-prompt row still reading
    /// `Screenshot of {App}` (the 2026-10-07 review). With words, the
    /// sent-prompt row is those words, so it never names the screenshot.
    public static func turnWithoutScreenshot(_ inputs: TurnInputs) -> TurnInputs? {
        let typed = inputs.typedPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty || inputs.instruction != nil else { return nil }
        var inputs = inputs
        inputs.images = []
        return inputs
    }
}

/// The two icons that pinch off the bar's end (M10a; the plan's §1 step 2).
public enum PopoverIcon: String, CaseIterable, Sendable, Hashable {
    /// The in-panel model & effort list, with its Skills section; its first
    /// line says what is sent (`SendDisclosure.firstLine`).
    case modelEffort
    /// Past conversations: recent (memory only) and pinned.
    case pastConversations

    /// Its SF Symbol (the glass probe's).
    public var symbolName: String {
        switch self {
        case .modelEffort: "slider.horizontal.3"
        case .pastConversations: "clock.arrow.circlepath"
        }
    }
}
