//  EngineSetup.swift — what an engine's card shows, in onboarding's Choose
//  your AI and in Settings › AI, and when it asks the engine again (PLAN §3.7,
//  §4.3; ENGINES §3.9; M6a D26, D39, D45).
//
//  Each engine has a status card. Not installed shows the official
//  installer commands; not signed in shows the provider's own sign-in; each
//  with Copy and Open Terminal. **Glint runs none of them.** It never pipes
//  anything to a shell, never writes a `.command` file (PLAN §4.3: fewer
//  prompts, and the sign-in demonstrably completes in the provider's own flow)
//  and never reads a token, a keychain item or a file to learn the result
//  (THREAT-MODEL T6) — it asks the engine's `status()`, which for Claude runs
//  `claude auth status`.
//
//  The commands themselves are not here. They are engine knowledge (ENGINES
//  §3.9), so each engine's module supplies a `SetupGuide` [Core] and the App
//  hands it in; an engine with no guide has no flow in this build. Nothing in
//  this file knows a provider's command or branches on which provider has a
//  flow (ARCHITECTURE §2.1 rule 2). What remains per engine is display copy —
//  the card's detail line and `Copy.label` — which names the provider in plain
//  text as `EngineID.displayName` does.
//
//  One engine signs in inside Glint instead (`SetupGuide.Connect.inApp`
//  — Codex's isolated home, PLAN §4.4): its Connect panel shows the
//  verification page and the one-time code the engine's own sign-in returned,
//  as `DeviceCodeState` says. Glint still runs nothing and reads nothing: the
//  page opens only when the user clicks Open sign-in page, the user finishes in
//  their browser, and the result is again the engine's `status()` to report.
//
//  Every rule here is a value, tested in `EngineSetupTests`: App has no test
//  target, and a rule that lives only in its caller is untested however right
//  it looks (CLAUDE.md, "a correct, tested helper that no caller calls"). The
//  App side renders `Card` and starts `EngineStatusPoller`, which runs the poll
//  `nextCheck` describes.

import Foundation
import GlintCore

public enum EngineSetup {
    // MARK: - Terminal

    /// Open Terminal opens this application and does nothing else: no
    /// document, no script, no arguments. The user pastes the command.
    public static let terminalBundleIdentifier = "com.apple.Terminal"

    // MARK: - What the card shows

    /// Which panel a card shows. The status decides it — with one exception,
    /// `panel(guide:status:signIn:)`: a failed status check does not take a
    /// live in-app sign-in off the card.
    public enum Panel: Sendable, Equatable {
        /// No status has come back yet.
        case checking
        /// The CLI is on no path Glint looks in (`EngineStatus.notInstalled`).
        case install
        /// Installed, not signed in.
        case connect
        /// Signed in; the card says as whom.
        case ready
        /// The status check itself failed, and says why in one sentence.
        case problem
        /// This build does not ship the engine's flow yet: it has no guide.
        case later
    }

    /// Everything one engine card draws, as plain values.
    public struct Card: Sendable, Equatable {
        public let engine: EngineID
        /// Text — "Claude Code CLI", "Codex CLI" — beside Glint's own glyph
        /// for the engine (`EngineGlyph`, decision 355). No provider logo,
        /// here or anywhere in the product (PLAN §11, DESIGN §9.1).
        public let title: String
        public let detail: String
        public let panel: Panel
        /// The state in one line: §9.4's sentence where there is something to
        /// do, the failed check's own line, and on the ready panel the
        /// readout's words. VoiceOver and the tests read it whole; the card
        /// draws it only where it says more than the readout (`statusLine`).
        public let status: String
        /// The state as an Obsidian readout beside the title (D39): a dot and
        /// a few words, uppercase by rendering — `READY · YOU@EXAMPLE.COM ·
        /// MAX`, `NOT SIGNED IN`, `NOT FOUND`, `CHECKING`. The dot's shape
        /// carries the state too, so it never rests on brightness alone
        /// (DESIGN §10).
        public let readout: EngineReadout
        /// What to do about it, when there is something to do.
        public let instruction: String?
        public let commands: [SetupGuide.Command]
        /// Shown under the commands. The sign-in assurance on the Connect
        /// panel, or the recorded-answers note on a simulated engine.
        public let footnote: String?
        /// The in-app sign-in, on the Connect panel of an engine whose guide
        /// signs in inside Glint; `nil` everywhere else.
        public internal(set) var deviceCode: DeviceCodePanel? = nil
        /// The usage meter's line (`UsageCopy`) and the share of the limit its
        /// bar fills (`UsageCopy.fraction`) — on the ready panel only, the
        /// one panel where the engine can answer and so has usage to speak of
        /// (DESIGN §9.5). No bar where no figure was reported.
        public internal(set) var usage: String? = nil
        public internal(set) var usageFraction: Double? = nil
        /// The model row, on the ready panel of an engine that offers a
        /// choice (`EngineMenu.offersModelChoice`): each model by its own
        /// display name, the chosen one with ` ✓` — never by speed (PLAN
        /// §3.6) — and the picker's closed label.
        public internal(set) var models: [ModelChoice] = []
        public internal(set) var modelLabel: String? = nil

        /// Open Terminal appears exactly where there is a command to paste.
        public var offersTerminal: Bool { !commands.isEmpty }

        /// The status sentence under the title, where it says more than the
        /// readout: not on the ready panel, whose readout names the account,
        /// and not while checking, which the readout says.
        public var statusLine: String? {
            switch panel {
            case .ready, .checking: nil
            case .install, .connect, .problem, .later: status
            }
        }

        /// `Check again` — the login shell's `PATH` captured afresh, then the
        /// installation and the status looked at again (D26) — wherever the
        /// engine has a flow and is not ready: an npm or nvm install made
        /// since launch is found without a relaunch.
        public var offersCheckAgain: Bool {
            switch panel {
            case .checking, .install, .connect, .problem: true
            case .ready, .later: false
            }
        }
    }

    /// One model on the card's model row.
    public struct ModelChoice: Sendable, Equatable, Identifiable {
        /// The engine's own id, handed back to the registry's `chooseModel`.
        public let id: String
        /// `EngineMenu.modelTitle`: the engine's display name, ` ✓` when it
        /// is the one a request carries.
        public let title: String
    }

    /// The step's opening line. True of both ways a card signs in: Claude's
    /// command in Terminal, and ChatGPT's code shown on its card and entered
    /// on the provider's page — the sign-in is the provider's either way, and
    /// no password is ever typed into Glint. It once said "never here", on
    /// the step whose ChatGPT card offers `Get a sign-in code` (M4 review,
    /// finding 11). It names no provider: this file knows none (header).
    public static let intro = "Pick the AI you already pay for. "
        + "You sign in with its own flow; Glint never asks for your password."

    // MARK: The card's controls (DESIGN §9.5)

    /// The button under the commands. It opens Terminal and nothing else
    /// (`terminalBundleIdentifier`).
    public static let openTerminalTitle = "Open Terminal"

    /// The copy button beside each command: `Copy`, and `Copied` for a moment
    /// once pressed — the copy has no other visible result, the clipboard not
    /// being on screen.
    public static func copyTitle(copied: Bool) -> String {
        copied ? "Copied" : "Copy"
    }

    /// What VoiceOver calls a copy button: which command it copies, by its
    /// caption. Not the command itself — that is its own text element just
    /// before the button, and a label of `curl -fsSL https://…` reads a shell
    /// pipeline out a symbol at a time. Not `Copy {caption}` either, which
    /// makes the second installer `Copy Or with Homebrew`.
    public static func copyLabel(for command: SetupGuide.Command) -> String {
        "Copy command: \(command.caption)"
    }

    /// An engine with no guide has no flow in this build — Codex's is M4's
    /// (PLAN §7) — and its card says so plainly instead of offering a flow
    /// that does not exist, whatever its slot reports.
    ///
    /// `signIn` is the engine's in-app sign-in, if its guide has one. While an
    /// attempt is under way — a code being fetched or on screen — a status
    /// check that fails leaves the card on Connect: the poll keeps running
    /// beside the sign-in, and one check that times out must not take the
    /// code off the screen the user is copying it from (CLAUDE.md, "a correct
    /// guard fed a lying input"). A ready status still wins: the sign-in is
    /// done.
    public static func panel(guide: SetupGuide?, status: EngineStatus?, signIn: DeviceCodeState = .idle) -> Panel {
        guard let guide else { return .later }
        if guide.connect == .inApp, signIn.isUnderWay, case .error = status {
            return .connect
        }
        switch status {
        case nil: return .checking
        case .notInstalled: return .install
        case .notSignedIn: return .connect
        case .ready: return .ready
        case .error: return .problem
        }
    }

    /// `guide` is the engine's own (`EngineID.setupGuide` [Engines]), or `nil`
    /// when this build has no flow for it.
    ///
    /// `isSimulated` is `EngineRegistry.isSimulated` — a `FakeEngine` replaying
    /// recordings. Its status is whatever the fake was given, so the card says
    /// what the engine is rather than letting "Ready" pass for a sign-in
    /// that never happened (`Engine.isSimulated`).
    ///
    /// `signIn` is where the engine's in-app sign-in is (`DeviceCodeSignIn`
    /// keeps it); it is read only on the Connect panel of a guide whose
    /// Connect is `.inApp`.
    ///
    /// `usageLine` is the engine's meter as `UsageCopy.line` phrases it, and
    /// `usageFraction` its bar (`UsageCopy.fraction`); `models` what the
    /// engine offers and `checkedModel` the one a request carries
    /// (`EngineChoice.checkedModel`). All four are drawn only on the
    /// ready panel — the one where the engine can answer — and `nil` or
    /// empty draws none; the model row only where there is a choice to make
    /// (`EngineMenu.offersModelChoice`).
    public static func card(
        for engine: EngineID,
        guide: SetupGuide?,
        status: EngineStatus?,
        isSimulated: Bool,
        signIn: DeviceCodeState = .idle,
        usageLine: String? = nil,
        usageFraction: Double? = nil,
        models: [ModelInfo] = [],
        checkedModel: String? = nil
    ) -> Card {
        let panel = panel(guide: guide, status: status, signIn: signIn)
        let simulatedNote = isSimulated ? recordedAnswersNote : nil
        let title = engine.displayName
        let detail = detail(for: engine)

        switch panel {
        case .checking:
            return Card(engine: engine, title: title, detail: detail, panel: panel,
                        status: "Checking…", readout: EngineReadout(.checking, Copy.AI.checking),
                        instruction: nil, commands: [], footnote: simulatedNote)
        case .install:
            // DESIGN §9.4's own sentence for a missing binary.
            return Card(engine: engine, title: title, detail: detail, panel: panel,
                        status: "The \(engine.displayName) isn't installed.",
                        readout: EngineReadout(.missing, Copy.AI.notFound),
                        instruction: "Copy a command, paste it into Terminal and press Return. "
                            + "This card updates once it's installed.",
                        commands: guide?.install ?? [], footnote: simulatedNote)
        case .connect:
            // DESIGN §9.4's own sentence for a missing sign-in.
            let status = "You're not signed in to \(Copy.label(engine))."
            let notSignedIn = EngineReadout(.missing, Copy.AI.notSignedIn)
            guard case let .terminal(command)? = guide?.connect else {
                // The in-app device-code sign-in: nothing to paste, and so no
                // Terminal to open. Once the provider says it is done, the
                // readout says the check is under way rather than "not signed
                // in" beside a line saying the opposite (review 2026-10-05).
                let deviceCode = deviceCodePanel(signIn, engine: engine)
                return Card(engine: engine, title: title, detail: detail, panel: panel,
                            status: deviceCode.status ?? status,
                            readout: deviceCode.status == nil ? notSignedIn
                                : EngineReadout(.checking, Copy.AI.checking),
                            instruction: deviceCode.instruction, commands: [],
                            footnote: simulatedNote ?? guide?.signInAssurance,
                            deviceCode: deviceCode)
            }
            return Card(engine: engine, title: title, detail: detail, panel: panel,
                        status: status, readout: notSignedIn,
                        instruction: "Copy the command, paste it into Terminal and finish signing in there. "
                            + "This card updates once you're signed in.",
                        commands: [command],
                        footnote: simulatedNote ?? guide?.signInAssurance)
        case .ready:
            let account: Account? = if case let .ready(account) = status { account } else { nil }
            let ready = readyLine(account)
            let offered = EngineMenu.offersModelChoice(models) ? models : []
            return Card(engine: engine, title: title, detail: detail, panel: panel,
                        status: ready, readout: EngineReadout(.detected, ready),
                        instruction: nil, commands: [], footnote: simulatedNote,
                        usage: usageLine, usageFraction: usageLine == nil ? nil : usageFraction,
                        models: offered.map { model in
                            ModelChoice(id: model.id,
                                        title: EngineMenu.modelTitle(model, checked: model.id == checkedModel))
                        },
                        modelLabel: offered.isEmpty ? nil : modelLabel(checked: checkedModel, offered: offered))
        case .problem:
            let text: String? = if case let .error(text) = status { text } else { nil }
            return Card(engine: engine, title: title, detail: detail, panel: panel,
                        status: problemSentence(text, engine: engine),
                        readout: EngineReadout(.missing, Copy.AI.couldNotCheck),
                        instruction: "Glint keeps checking while this page is open.",
                        commands: [], footnote: simulatedNote)
        case .later:
            return Card(engine: engine, title: title, detail: detail, panel: panel,
                        status: "Arrives in a later update.",
                        readout: EngineReadout(.missing, Copy.AI.notAvailable),
                        instruction: nil, commands: [], footnote: nil)
        }
    }

    /// What an engine's tile — and Settings › AI's other card, until the user
    /// asks about it — says: its installation, from the filesystem alone, so
    /// showing it starts no process (D26, D45). Not known yet, or not
    /// knowable (a login shell that did not answer), reads as checking.
    public static func installationReadout(_ installation: EngineInstallation?) -> EngineReadout {
        switch installation {
        case .found: EngineReadout(.detected, Copy.AI.found)
        case .notFound: EngineReadout(.missing, Copy.AI.notFound)
        case .unknown, nil: EngineReadout(.checking, Copy.AI.checking)
        }
    }

    // MARK: Pieces

    static func detail(for engine: EngineID) -> String {
        switch engine {
        case .claude: "Runs Claude Code with your Claude subscription."
        case .chatgpt: "Runs Codex with your ChatGPT account."
        }
    }

    static let recordedAnswersNote = "This build replays recorded answers, so nothing you try costs usage."

    /// "Ready · {email} · {plan}", with whichever half the CLI reported and
    /// the plan's first letter capitalised (`Copy.AI.ready`). The email is the
    /// user's own, on their own screen; it is never logged.
    static func readyLine(_ account: Account?) -> String {
        Copy.AI.ready(email: account?.email.flatMap(nonBlank),
                      plan: account?.plan.flatMap(nonBlank).map(capitalisedFirst))
    }

    /// The model picker's closed label: the display name of the model a
    /// request carries, or — when the engine names no default and none was
    /// chosen — `Engine default`, rather than a guess.
    static func modelLabel(checked: String?, offered: [ModelInfo]) -> String {
        offered.first { $0.id == checked }?.displayName ?? Copy.AI.engineDefaultModel
    }

    /// The longest status sentence a card shows, matching DESIGN §9.4's cap on
    /// a provider's message.
    static let problemLimit = Copy.providerMessageLimit

    /// `EngineStatus.error` carries one sentence — Glint's own, or the first
    /// line of something the CLI printed. The card shows its first non-blank
    /// line, capped; never a stack of output.
    ///
    /// Not `Copy.trimmedProviderMessage`, which stops at the first full stop:
    /// a version number ("2.1.278") or a path would cut this one mid-word.
    static func problemSentence(_ text: String?, engine: EngineID) -> String {
        firstLine(of: text) ?? "Glint couldn't check the \(engine.displayName)."
    }

    /// The first non-blank line of something an engine reported, its runs of
    /// whitespace collapsed and capped at `problemLimit` with the ellipsis
    /// counted; `nil` when there is no such line.
    static func firstLine(of text: String?) -> String? {
        guard let text else { return nil }
        let line = text.split(whereSeparator: \.isNewline)
            .lazy
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .first { !$0.isEmpty }
        guard let line else { return nil }
        guard line.count > problemLimit else { return line }
        let cut = line.index(line.startIndex, offsetBy: problemLimit - 1)
        return String(line[..<cut]).trimmingCharacters(in: .whitespaces) + "…"
    }

    private static func nonBlank(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func capitalisedFirst(_ value: String) -> String {
        value.prefix(1).uppercased() + value.dropFirst()
    }

    // MARK: - When to ask again

    /// ENGINES §3.9: while a flow is open, `claude auth status` every 2 s.
    public static let pollInterval: Duration = .seconds(2)

    /// How long to wait before asking an engine for its status again; `nil`
    /// means stop.
    ///
    /// * Never for an engine with no setup flow (no guide): there is nothing
    ///   for the card to follow.
    /// * Only while the step is showing **and** its window is on screen — not
    ///   closed, not miniaturised, not fully covered. Each check spawns a
    ///   process, and idle CPU is an acceptance item (PLAN M6b). Coming back
    ///   on screen checks at once, so the card is right as soon as the user
    ///   looks at it again after signing in.
    /// * Only for the **expanded** card (D26, D45): the picked engine's, one
    ///   the user asked about, one whose sign-in is under way
    ///   (`EngineChoice.cardIsOpen`). A card showing only its installation is
    ///   never polled — ChatGPT's check starts `codex app-server`, and a tile
    ///   on screen is not a request for it.
    /// * Not ready: every `pollInterval`, measured from the end of the last
    ///   check, so checks never overlap however long one takes.
    /// * Ready: once, when the step comes on screen, so a sign-out made
    ///   elsewhere shows — then nothing.
    /// * Never two checks closer than `pollInterval`, whatever restarted the
    ///   loop: a status that flapped between ready and not would otherwise
    ///   restart it, and check, on every flap.
    public static func nextCheck(
        hasSetupFlow: Bool,
        status: EngineStatus?,
        sinceLastCheck: Duration?,
        stepShowing: Bool,
        windowOnScreen: Bool,
        cardExpanded: Bool
    ) -> Duration? {
        guard stepShowing, windowOnScreen, cardExpanded, hasSetupFlow else { return nil }
        if case .ready = status {
            guard let since = sinceLastCheck else { return .zero }
            return since >= pollInterval ? .zero : nil
        }
        guard let since = sinceLastCheck else { return .zero }
        return since >= pollInterval ? .zero : pollInterval - since
    }

    /// What the poll restarts on. The App runs it as `.task(id:)`, so the
    /// loop is cancelled the moment the step leaves the screen or the card
    /// closes, and restarted when it comes back or opens — and restarted when
    /// a status that was ready stops being ready, which `nextCheck` alone
    /// would otherwise never see: it has already said "stop" by then.
    public struct PollTrigger: Sendable, Hashable {
        /// The card is open, on a step or pane that is showing, in a window
        /// that is on screen.
        public let onScreen: Bool
        public let isReady: Bool
    }

    public static func pollTrigger(
        status: EngineStatus?,
        stepShowing: Bool,
        windowOnScreen: Bool,
        cardExpanded: Bool
    ) -> PollTrigger {
        let isReady = if case .ready = status { true } else { false }
        return PollTrigger(onScreen: stepShowing && windowOnScreen && cardExpanded, isReady: isReady)
    }

    // MARK: - When to look at the installation again (review finding 11)

    /// How long to wait before looking for an engine's CLI again — a tile on
    /// Choose your AI, Settings › AI's card that shows only its installation;
    /// `nil` means stop. The tiles drew the installation of the moment the
    /// step appeared, so a CLI installed from the card's own commands left
    /// its tile `Not found` above a card that said `Ready`.
    ///
    /// The look runs no provider binary and never `codex app-server` — it is
    /// the known paths and the captured login-shell `PATH`
    /// (`Engine.installation()`) — so **every** tile is looked at, open card
    /// or not, at the cards' own polite cadence (`nextCheck`):
    /// * only while the step or pane is showing and its window is on screen;
    /// * not found, or not looked at yet: every `pollInterval`, measured from
    ///   the end of the last look;
    /// * found: once, when the step comes on screen — then nothing, as a
    ///   ready card is checked once;
    /// * not known — the login shell has not answered: once, when the step
    ///   comes on screen, as found is. A look then asks that shell again once
    ///   its back-off has passed (`LoginShell.retryAfter`, a minute), which
    ///   runs the user's whole profile — the one that just failed or timed
    ///   out — so polling would re-run it about once a minute for each engine,
    ///   the one whose card is closed included. `Check again`, the next
    ///   appearance and the open card's own status check ask it instead
    ///   (review finding 11, second round);
    /// * never two looks closer than `pollInterval`, whatever restarted the
    ///   loop.
    public static func nextInstallationLook(
        installation: EngineInstallation?,
        sinceLastLook: Duration?,
        stepShowing: Bool,
        windowOnScreen: Bool
    ) -> Duration? {
        guard stepShowing, windowOnScreen else { return nil }
        guard let since = sinceLastLook else { return .zero }
        if installationLookSettles(installation) { return since >= pollInterval ? .zero : nil }
        return since >= pollInterval ? .zero : pollInterval - since
    }

    /// What the installation look restarts on, as `pollTrigger` is for the
    /// status: the step and its window coming on screen, and an installation
    /// the look stopped at — found, or not known — turning not found, which
    /// `nextInstallationLook`, stopped by then, would never see: a CLI that
    /// was removed, or a shell that answered at last through `Check again` or
    /// the card's status check. `isReady` here is "the look stops".
    public static func installationLookTrigger(
        installation: EngineInstallation?,
        stepShowing: Bool,
        windowOnScreen: Bool
    ) -> PollTrigger {
        PollTrigger(onScreen: stepShowing && windowOnScreen, isReady: installationLookSettles(installation))
    }

    /// Where the installation look stops until the step comes back: found,
    /// and not known (`nextInstallationLook`).
    static func installationLookSettles(_ installation: EngineInstallation?) -> Bool {
        installation == .found || installation == .unknown
    }
}

/// An engine's state as an Obsidian readout (`StatusReadout`, D39): the dot's
/// shape and a few words, sentence case here and uppercase in the view (D4).
public struct EngineReadout: Sendable, Equatable {
    public let state: StatusReadoutState
    public let text: String

    public init(_ state: StatusReadoutState, _ text: String) {
        self.state = state
        self.text = text
    }
}
