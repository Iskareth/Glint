//  Copy.swift — every user-facing string in the popover, from docs/DESIGN.md §9.
//
//  DESIGN §11 step 8 is a review step: "every visible string appears verbatim in
//  §9; any string not in §9 is either added here or removed." Keeping them in
//  one file is what makes that step a diff rather than a hunt, and it is why no
//  view holds a literal.
//
//  Everything here is a pure function of values, so it is unit-tested.

import Foundation
import GlintCore

public enum Copy {
    /// ` · ` — the separator in the context line and the footer (DESIGN §9.3).
    public static let separator = " · "

    // MARK: - Engine labels (DESIGN §9.1)

    /// Engines are labelled **Claude** and **ChatGPT** in pickers and status;
    /// the onboarding cards use the CLI names, which is what
    /// `EngineID.displayName` [Core] carries.
    public static func label(_ engine: EngineID) -> String {
        switch engine {
        case .claude: "Claude"
        case .chatgpt: "ChatGPT"
        }
    }

    // MARK: - Placeholders (DESIGN §9.2)

    /// The prompt field's placeholder. Once a prompt has been sent the field
    /// sits below the answer, empty, and the semantic is a *change* to the
    /// result, not a new request (DESIGN §9.2, decision 61).
    public static func placeholder(mode: Mode, isFollowUp: Bool = false) -> String {
        if isFollowUp { return "Ask for a change…" }
        switch mode {
        case .read: return "Ask about this text…"
        case .edit: return "How should I change this?"
        case .compose: return "What should I write?"
        case .ask: return "Ask anything…"
        }
    }

    /// Spoken as part of the prompt field's hint (DESIGN §10).
    public static func modeName(_ mode: Mode) -> String {
        switch mode {
        case .read: "Read mode"
        case .edit: "Edit mode"
        case .compose: "Compose mode"
        case .ask: "Ask mode"
        }
    }

    // MARK: - Status and streaming

    /// The status line, which *is* the result area until the first delta
    /// (DESIGN §6.5).
    public static let thinking = "Thinking…"

    /// The status line while a turn waits for the last answer on the same
    /// engine to finish in the background (lane C, `statusLineOverride`).
    public static let waitingForLastAnswer = "Waiting for your last answer to finish…"

    /// The Streaming footer's control: `esc Stop`, clickable (M5).
    public static let stop = "Stop"

    // MARK: - Screenshots (PLAN §3.11)

    /// The sent-prompt row of a screenshot sent with no words (DESIGN
    /// decision L22).
    public static func imageOnlySentPrompt(app: String) -> String {
        "Screenshot of \(app)"
    }

    // MARK: - History (DESIGN §9.3, decision L21)

    public enum History {
        /// The history's two group labels, in this order.
        public static let pinned = "Pinned"
        public static let recent = "Recent"
    }

    // MARK: - Notices (DESIGN §9.4)

    public static func notice(_ kind: NoticeKind) -> String {
        switch kind {
        case let .secureInput(appName): "Secure input is on in \(appName)."
        case let .excludedApp(appName): "Glint is off in \(appName)."
        case .noSelection: "No text selected — asking without context."
        case .unreadableSelection: "Couldn't read the selection — asking without it."
        case let .pasteUnchecked(appName): "Pasted into \(appName) — Glint can't check it there."
        case .captureFailed: "Glint couldn't take the screenshot."
        }
    }

    /// What VoiceOver announces when a notice appears: the line, and the
    /// explanation after it where there is one. The explanation also sits on
    /// the row as its help, but a notice never takes focus and is gone in
    /// 2.5 s, and its hover hold follows the pointer, not the VoiceOver
    /// cursor — so the announcement is the only way a VoiceOver user reliably
    /// hears the ⌘Z recovery (DESIGN §9.4, §10).
    public static func noticeAnnouncement(_ kind: NoticeKind) -> String {
        [notice(kind), noticeHelp(kind)].compactMap { $0 }.joined(separator: " ")
    }

    /// The explanation a notice shows on hover, and VoiceOver reads as its
    /// help. Only the paste notice has one: the others say everything there is
    /// to say in their one line (DESIGN §9.4).
    public static func noticeHelp(_ kind: NoticeKind) -> String? {
        switch kind {
        case let .pasteUnchecked(appName):
            "\(appName) doesn't let Glint read back what it pasted, so Glint can't confirm it. "
                + "It most likely worked — if anything looks wrong, ⌘Z in \(appName) undoes it."
        default: nil
        }
    }

    /// The notice row's leading 13 pt glyph. Only the secure-input notice has
    /// one specified (`lock.fill`, DESIGN §4.2); the others share the
    /// information glyph.
    public static func noticeSymbol(_ kind: NoticeKind) -> String {
        switch kind {
        case .secureInput: "lock.fill"
        // The paste happened; the notice is about what Glint could not do after.
        case .pasteUnchecked: "checkmark.circle.fill"
        default: "exclamationmark.circle.fill"
        }
    }

    // MARK: - Errors (DESIGN §9.4)

    /// One sentence that says what happened, plus exactly one action. No error
    /// codes, no stack text, no apology, no provider jargon.
    public static func error(_ situation: ErrorSituation) -> ErrorPresentation {
        switch situation {
        case .noEngineConfigured:
            return ErrorPresentation(
                sentence: "Glint needs a connected AI engine.",
                actionTitle: "Open setup",
                action: .openSetup
            )
        case .selectionChanged:
            return ErrorPresentation(
                sentence: "The text changed, so Glint didn't replace it.",
                actionTitle: "Copy instead",
                action: .copyInstead
            )
        case .insertNeedsACaret:
            // Copy, not Paste: a ⌘V here lands on the standing selection and
            // replaces it, which is the exact outcome the refusal prevented.
            return ErrorPresentation(
                sentence: "Glint can't insert beside your selection here.",
                actionTitle: "Copy instead",
                action: .copyInstead
            )
        case .pasteUnverified:
            return ErrorPresentation(
                sentence: "Glint couldn't confirm the text was pasted.",
                actionTitle: "Paste",
                action: .paste
            )
        case let .sourceAppDidNotReturn(appName):
            return ErrorPresentation(
                sentence: "Glint didn't paste — \(appName) didn't come back.",
                actionTitle: "Paste",
                action: .paste
            )
        case .accessibilityPermissionMissing:
            return ErrorPresentation(
                sentence: "Glint needs Accessibility access to read your selection.",
                actionTitle: "Open Settings",
                action: .openSystemSettings
            )
        case let .skillsOverBudget(refusal):
            // Nothing was sent: the skills list opens in the panel, where one
            // can be turned off; the words typed are back in the field.
            return ErrorPresentation(
                sentence: Skills.turnRefused(refusal),
                actionTitle: Skills.chooseSkills,
                action: .chooseSkills
            )
        case let .skillNotLoaded(fileName):
            // The list shows it, checked, as `Can't be loaded`: turned off
            // there, the next turn goes.
            return ErrorPresentation(
                sentence: Skills.turnRefusedNotLoaded(fileName),
                actionTitle: Skills.chooseSkills,
                action: .chooseSkills
            )
        case let .engine(kind, engine, otherEngineReady, providerMessage, screenshotWasTheQuestion,
                         canCheckForUpdates):
            return engineError(kind: kind, engine: engine,
                               otherEngineReady: otherEngineReady,
                               providerMessage: providerMessage,
                               screenshotWasTheQuestion: screenshotWasTheQuestion,
                               canCheckForUpdates: canCheckForUpdates)
        }
    }

    private static func engineError(
        kind: EngineError.Kind,
        engine: EngineID,
        otherEngineReady: Bool,
        providerMessage: String?,
        screenshotWasTheQuestion: Bool,
        canCheckForUpdates: Bool
    ) -> ErrorPresentation {
        switch kind {
        case .notInstalled:
            // "The Claude Code CLI isn't installed." / "The Codex CLI isn't
            // installed." — `displayName` [Core] is exactly those two strings.
            return ErrorPresentation(
                sentence: "The \(engine.displayName) isn't installed.",
                actionTitle: "Show me how",
                action: .showInstallHelp
            )
        case .shellUnavailable:
            // Not "isn't installed": the CLI may well be there, on a PATH
            // only the login shell knows, and that shell did not answer. Setup
            // is where its status is checked again until it does (§9.4).
            return ErrorPresentation(
                sentence: "Your login shell didn't answer, so Glint couldn't find the \(engine.displayName).",
                actionTitle: "Open setup",
                action: .openSetup
            )
        case .notSignedIn, .authFailed:
            // §9.4 has one sentence for a sign-in problem; an auth failure is
            // the same thing from the user's side, so it reuses it rather than
            // inventing a string §11 step 8 would then find.
            return ErrorPresentation(
                sentence: "You're not signed in to \(label(engine)).",
                actionTitle: "Connect",
                action: .connect
            )
        case .noPlanAccess:
            // No usable engine: the same sentence and route as "no engine
            // configured", which is what the user has to fix.
            return ErrorPresentation(
                sentence: "Glint needs a connected AI engine.",
                actionTitle: "Open setup",
                action: .openSetup
            )
        case .rateLimit, .overloaded, .billing:
            // The provider's own message, trimmed (decision 58). The switch is
            // offered only when the other engine reports ready (PLAN §4.2).
            let other = engine.other
            return ErrorPresentation(
                sentence: trimmedProviderMessage(providerMessage),
                actionTitle: otherEngineReady ? "Use \(label(other)) instead" : "Open setup",
                action: otherEngineReady ? .useOtherEngine(other) : .openSetup
            )
        case .invariantFailed, .busy:
            // `busy` means a turn was already in flight (G12) — a Glint-side
            // sequencing bug, which is what "needs attention" plus the
            // self-test is for.
            return ErrorPresentation(
                sentence: "\(label(engine)) engine needs attention.",
                actionTitle: "Run self-test",
                action: .runSelfTest(engine)
            )
        case .imagesUnsupported:
            if screenshotWasTheQuestion {
                // Nothing to send without the screenshot: it was the whole
                // question. What can still answer it is a model that reads
                // images — the other engine's, when it is ready and its model
                // reads one (`SessionRules.errorSituation`), as the switch it
                // offers sends the turn there with its screenshot; otherwise
                // setup, as the usage-limit row falls back to (DESIGN §9.4).
                // Never a button that sends nothing. Setup fixes an engine
                // that is not ready; it has no model control, so for a ready
                // engine whose model cannot read images it would fix nothing
                // — accepted while that cannot arise: only ChatGPT refuses an
                // image, and every Claude model reads one
                // (`everyClaudeModelReadsImages`, stage-3 review finding 1).
                let other = engine.other
                return ErrorPresentation(
                    sentence: "\(label(engine))'s model can't read images.",
                    actionTitle: otherEngineReady ? "Use \(label(other)) instead" : "Open setup",
                    action: otherEngineReady ? .useOtherEngine(other) : .openSetup
                )
            }
            // The one way past a model that cannot read images without
            // removing the capture by hand (DESIGN decision L12). It stays in
            // the popover — no setup, no other engine — so the session and
            // the user's draft survive it (ARCHITECTURE §3.2).
            return ErrorPresentation(
                sentence: "\(label(engine))'s model can't read images.",
                actionTitle: "Send without screenshot",
                action: .sendWithoutScreenshot
            )
        case .protocolDrift:
            return ErrorPresentation(
                sentence: "\(label(engine)) engine needs an update.",
                actionTitle: "How to update",
                action: .howToUpdate
            )
        case .cliChanged:
            // The CLI changed and this Glint does not know the new shape
            // (the owner, 2026-11-17): the update is Glint's, so the row
            // never sends the user to the CLI or to a self-test. `Check for
            // updates` where this build runs the updater; elsewhere — a
            // Debug build, a beta — the other engine when it is ready, which
            // still answers, else `Close`: nothing on the row pretends to
            // fix it (DESIGN §9.4, decisions 283–284).
            let other = engine.other
            let action: (String, ErrorAction) = if canCheckForUpdates {
                (checkForUpdatesAction, .checkForUpdates)
            } else if otherEngineReady {
                ("Use \(label(other)) instead", .useOtherEngine(other))
            } else {
                (closeAction, .close)
            }
            return ErrorPresentation(
                sentence: cliChanged(engine),
                actionTitle: action.0,
                action: action.1
            )
        case .toolInAnswer:
            // A tool in a plain answer pauses the engine's answers for that
            // CLI version until the CLI or Glint updates (the owner's rule of
            // 2026-11-26): `Try again` would only stop again, and a self-test
            // would send the user to the wrong program. The other engine when
            // it is ready, else `Close` — never routed there unasked (the
            // owner declined automatic routing, 2026-11-26).
            let other = engine.other
            return ErrorPresentation(
                sentence: toolInAnswer(engine),
                actionTitle: otherEngineReady ? "Use \(label(other)) instead" : closeAction,
                action: otherEngineReady ? .useOtherEngine(other) : .close
            )
        case .managed:
            // An organisation's policy, which nothing in the popover changes.
            let other = engine.other
            return ErrorPresentation(
                sentence: managed(engine),
                actionTitle: otherEngineReady ? "Use \(label(other)) instead" : closeAction,
                action: otherEngineReady ? .useOtherEngine(other) : .close
            )
        case .processDied:
            return ErrorPresentation(
                sentence: "The engine stopped before finishing.",
                actionTitle: "Try again",
                action: .tryAgain
            )
        case .emptyResult:
            return ErrorPresentation(
                sentence: "The engine returned nothing.",
                actionTitle: "Try again",
                action: .tryAgain
            )
        case .timedOut:
            return ErrorPresentation(
                sentence: "The engine didn't respond.",
                actionTitle: "Try again",
                action: .tryAgain
            )
        }
    }

    /// The provider's own usage-limit message, trimmed to its **first sentence
    /// and at most 140 characters** (DESIGN §9.4, decision 58). The untrimmed
    /// text belongs in the Inspector.
    public static let providerMessageLimit = 140

    public static func trimmedProviderMessage(_ message: String?) -> String {
        let fallback = "The engine stopped before finishing."
        guard let message else { return fallback }
        let collapsed = message
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return fallback }

        var sentence = collapsed
        if let end = collapsed.rangeOfCharacter(from: CharacterSet(charactersIn: ".!?")) {
            sentence = String(collapsed[collapsed.startIndex ... end.lowerBound])
        }
        guard sentence.count > providerMessageLimit else { return sentence }
        let cut = sentence.index(sentence.startIndex, offsetBy: providerMessageLimit - 1)
        return String(sentence[sentence.startIndex ..< cut]).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// The action of an error row whose turn's conversation was forgotten,
    /// in place of one that would send the turn again (DESIGN §9.4).
    public static let closeAction = "Close"

    /// The row of a CLI that changed in a way this Glint does not know
    /// (`.cliChanged`; DESIGN §9.4, decision 283): what happened, in the
    /// CLI's own name, and that the fix is a Glint update already on its way
    /// — the Claude Code watch tells the owner the day a release breaks
    /// Glint (PLAN §4.11).
    public static func cliChanged(_ engine: EngineID) -> String {
        "\(cliName(engine)) changed in a way this version of Glint doesn't know yet. A Glint update is on its way."
    }

    /// The row of a CLI that used a tool inside a plain answer
    /// (`.toolInAnswer`; the resilience design's §5.7): what it did, and that
    /// the engine's answers stay paused until the CLI or Glint updates.
    public static func toolInAnswer(_ engine: EngineID) -> String {
        "\(cliName(engine)) used a tool in a plain answer, so Glint has paused \(label(engine)) answers "
            + "until \(cliName(engine)) or Glint updates."
    }

    /// The row of a CLI an organisation manages on this Mac (`.managed`; the
    /// resilience design's §5.7).
    public static func managed(_ engine: EngineID) -> String {
        "Your organisation manages \(cliName(engine)) on this Mac, so Glint can't use \(label(engine)) here."
    }

    /// The CLI's own product name, as plain text (PLAN §11).
    public static func cliName(_ engine: EngineID) -> String {
        switch engine {
        case .claude: "Claude Code"
        case .chatgpt: "Codex"
        }
    }

    /// The `.cliChanged` row's action where the updater runs: the menu's
    /// `Check for updates…` without its ellipsis, since a popover button acts
    /// in place (DESIGN §9.5).
    public static let checkForUpdatesAction = "Check for updates"

    // MARK: - Card layout (DESIGN §4.2, Engine missing)

    public static let engineMissingSentence = "Glint needs a connected AI engine."
    public static let engineMissingButton = "Open setup"

    // MARK: - Footer hints (DESIGN §9.3)

    /// One run of the footer. DESIGN §9.3: "Key glyphs use `type.key`" — in a
    /// 10 pt monochrome footer the weight difference is the only thing
    /// separating a key from prose, so the split has to survive into the view.
    public enum FooterPart: Sendable, Equatable {
        /// `⏎`, `⌘⏎`, `⌘C`, `⌘R`, `⇥`, `⇧⇥`, `esc` — drawn in `type.key`.
        case key(String)
        /// Everything else, including `answer will Replace`, which is a
        /// statement and carries no key glyph. Drawn in `type.footer`.
        case text(String)

        var string: String {
            switch self {
            case let .key(value), let .text(value): value
            }
        }
    }

    /// The footer as typed runs. `footer(...)` is this, flattened — the two
    /// cannot drift because one is built from the other.
    public static func footerParts(
        state: PopoverState,
        mode: Mode,
        focus: FocusTarget,
        insertAvailable: Bool,
        errorButtonTitle: String? = nil,
        fieldHasText: Bool = false
    ) -> [FooterPart]? {
        footerParts(KeyContext(
            state: state, mode: mode, focus: focus, insertAvailable: insertAvailable,
            fieldHasText: fieldHasText, errorButtonTitle: errorButtonTitle
        ))
    }

    /// The footer for everything the key table reads (`KeyContext`), M5's
    /// surfaces included.
    public static func footerParts(_ context: KeyContext) -> [FooterPart]? {
        hints(context).map { hints in
            var parts: [FooterPart] = []
            for (index, hint) in hints.enumerated() {
                if index > 0 { parts.append(.text(separator)) }
                parts.append(contentsOf: hint.parts)
            }
            return parts
        }
    }

    /// One hint: a key glyph and what it does, or a statement with no key.
    private struct Hint {
        let key: String?
        let label: String

        var parts: [FooterPart] {
            guard let key else { return [.text(label)] }
            return label.isEmpty ? [.key(key)] : [.key(key), .text(" " + label)]
        }

        var string: String {
            guard let key else { return label }
            return label.isEmpty ? key : key + " " + label
        }

        init(_ key: String?, _ label: String = "") {
            self.key = key
            self.label = label
        }

        /// A statement, not a key hint (DESIGN §9.3).
        static func statement(_ text: String) -> Hint { Hint(nil, text) }
    }

    /// Key glyphs are drawn in `type.key`; `esc` is lower case and the only key
    /// written as a word. Hints truncate from the trailing end, never wrap.
    ///
    /// `insertAvailable` is PLAN §3.3's rule for Read mode: `⌘⏎ Insert` is
    /// offered only while the source app reports an editable focused element.
    ///
    /// `fieldHasText` is the follow-up field's (decision 61): below an answer
    /// ⏎ applies the answer while the field is empty and sends the field once
    /// it holds text, and the footer names whichever one is live.
    public static func footer(
        state: PopoverState,
        mode: Mode,
        focus: FocusTarget,
        insertAvailable: Bool,
        errorButtonTitle: String? = nil,
        fieldHasText: Bool = false
    ) -> String? {
        footer(KeyContext(
            state: state, mode: mode, focus: focus, insertAvailable: insertAvailable,
            fieldHasText: fieldHasText, errorButtonTitle: errorButtonTitle
        ))
    }

    public static func footer(_ context: KeyContext) -> String? {
        hints(context)?
            .map(\.string)
            .joined(separator: separator)
    }

    // MARK: - What the keys do, spoken (DESIGN §10)

    /// The footer as VoiceOver says it: `Return: Replace. Command-Return:
    /// Insert. Command-C: Copy. Escape: Close.` The footer is hidden from
    /// VoiceOver and no popover button has a key equivalent, so this is how
    /// a VoiceOver user learns what ⏎ will do — the result area's help, and
    /// the field's hint below an answer (`SessionModel`). Built from the
    /// footer's own runs, so the two never say different things; nil where
    /// there is no footer. Words only: nothing here is an action.
    public static func spokenKeys(_ context: KeyContext) -> String? {
        footerParts(context).flatMap(spokenKeys)
    }

    /// The runs, hint by hint — a key and what it does, or a statement —
    /// each said as its own sentence.
    static func spokenKeys(_ parts: [FooterPart]) -> String? {
        var hints: [[FooterPart]] = [[]]
        for part in parts {
            if part == .text(separator) {
                hints.append([])
            } else {
                hints[hints.count - 1].append(part)
            }
        }
        let sentences = hints.compactMap(spokenHint)
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    /// `⏎ Replace` → `Return: Replace.`; `answer will Replace` → `Answer will
    /// Replace.`; a bare `esc`, which closes the popover, → `Escape: Close.`
    private static func spokenHint(_ parts: [FooterPart]) -> String? {
        var key: String?
        var words = ""
        for part in parts {
            switch part {
            case let .key(glyph): key = glyph
            case let .text(text): words += text
            }
        }
        let label = words.trimmingCharacters(in: .whitespaces)
        guard let key else { return label.isEmpty ? nil : capitalizingFirst(label) + "." }
        let action = label.isEmpty && key == "esc" ? bareEscape : label
        return action.isEmpty ? spokenKeyName(key) + "." : "\(spokenKeyName(key)): \(action)."
    }

    /// What a bare `esc` does, said: it closes the popover — the word the
    /// footer gives `esc` where it closes a list (DESIGN §9.3).
    private static let bareEscape = "Close"

    /// A footer glyph by name, as VoiceOver should say it: `⌘⏎` is
    /// `Command-Return`. A glyph with no name is returned as it is.
    static func spokenKeyName(_ glyph: String) -> String {
        switch glyph {
        case "⏎": "Return"
        case "⌘⏎": "Command-Return"
        case "⌘C": "Command-C"
        case "⌘R": "Command-R"
        case "⇥": "Tab"
        case "⇧⇥": "Shift-Tab"
        case "esc": "Escape"
        case "⌫": "Delete"
        case "↑↓": "Up or Down Arrow"
        case "⇧⏎": "Shift-Return"
        default: glyph
        }
    }

    /// `answer will Replace`, `answer will Insert`, `answer will Copy`, or
    /// `answer is shown only` — where ⏎ sends an answer, stated before the
    /// first Return (DESIGN §2 principle 5).
    public static func destinationStatement(_ destination: Destination) -> String {
        switch destination {
        case .replace: "answer will Replace"
        case .insert: "answer will Insert"
        case .copy: "answer will Copy"
        case .show: "answer is shown only"
        }
    }

    /// `⏎ Run`, or `⏎ Run on ChatGPT` for a chip pinned to an engine other
    /// than the selected one (DESIGN decision L23).
    public static func runLabel(engineName: String?) -> String {
        guard let engineName else { return "Run" }
        return "Run on \(engineName)"
    }

    /// What a chip says before it runs beyond its title (DESIGN decision
    /// 76): the engine it is pinned to, when that is not the selected one,
    /// and where its answer goes, when its action narrows the mode's own.
    /// Its footer, its VoiceOver hint and its tooltip all say it from this
    /// one value, so a pointer or VoiceOver user hears it before a click as
    /// a keyboard user reads it before ⏎ (the M5 review, finding 10).
    public struct ChipDisclosure: Sendable, Equatable {
        /// `ChatGPT` for a chip pinned to it while Claude is selected.
        public let engineName: String?
        /// The action's `output`, when it is narrower than the mode's own.
        public let narrowedDestination: Destination?
        /// The label an action bound to a tool writes to, as the user (M8).
        public let actLabel: String?

        public init(chip: ChipItem, mode: Mode) {
            engineName = chip.engineName
            actLabel = chip.actLabel
            if let destination = chip.destination, destination != Destination.default(for: mode) {
                narrowedDestination = destination
            } else {
                narrowedDestination = nil
            }
        }

        /// Nothing to say: the chip runs as the mode would.
        public var isEmpty: Bool { engineName == nil && narrowedDestination == nil && actLabel == nil }

        /// `writes to ENG triage as you`, `runs on ChatGPT`, `answer will
        /// Copy`, in that order: a chip that writes as the user says so
        /// first (M8, DESIGN decision 196).
        var phrases: [String] {
            (actLabel.map { [writesAsYou($0)] } ?? [])
                + (engineName.map { ["runs on \($0)"] } ?? [])
                + (narrowedDestination.map { [destinationStatement($0)] } ?? [])
        }
    }

    /// `writes to ENG triage as you`: what an action bound to a tool does,
    /// said before it runs (M8).
    public static func writesAsYou(_ label: String) -> String {
        "writes to \(label) as you"
    }

    /// A chip's tooltip — what a pointer user sees before the click: `Runs
    /// on ChatGPT · answer will Copy`, `Answer is shown only`; nil for a chip
    /// that runs as the mode would (DESIGN §9.3).
    public static func chipHelp(_ chip: ChipItem, mode: Mode) -> String? {
        let phrases = ChipDisclosure(chip: chip, mode: mode).phrases
        guard !phrases.isEmpty else { return nil }
        return capitalizingFirst(phrases.joined(separator: separator))
    }

    /// `runs on ChatGPT` → `Runs on ChatGPT`.
    static func capitalizingFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    private static func hints(_ context: KeyContext) -> [Hint]? {
        let focus = context.focus
        switch context.state {
        case .engineMissing, .notice:
            return nil // The button carries the action; a notice has none.
        default:
            break
        }

        // ⌘S's card owns the keyboard, and the footer is the card's (M9 lane
        // M, DESIGN decision 219).
        if context.state == .result, let card = context.memoryCard {
            return memoryCardHints(card)
        }

        // M5's controls and rows say what their own keys do, in every state
        // that draws them — Streaming too, where What's sent can be open over
        // the turn being sent (DESIGN §9.3).
        if let row = context.focusedListRow, let list = context.list {
            if row.pendingConfirmation != nil { return confirmationHints }
            if list.kind == .whatsSent { return [Hint("esc", "Close")] }
            // A memory is dropped, never picked (M9 lane M).
            if list.kind == .memories { return [Hint("↑↓", "Choose"), Hint("⌫", "Don't send"), Hint("esc", "Close")] }
            // A disabled row is drawn and read, and ⏎ on it does nothing.
            guard row.isEnabled else { return [Hint("↑↓", "Choose"), Hint("esc", "Close")] }
            // A skill's row is a switch, and the list stays open (M9).
            let pick = list.kind == .skills ? "Turn on or off" : "Select"
            return [Hint("↑↓", "Choose"), Hint("⏎", pick), Hint("esc", "Close")]
        }
        // A list opened in the card takes the conversation's place (M10a):
        // away from its rows ⏎ and ⌘⏎ do nothing (`KeyMap`) and Esc closes
        // it, so the footer is the list's in every state of the card — over
        // a streaming turn too, where the Stop control is not drawn
        // (`SessionModel.showsStopControl`; the M5 review, finding 7; the
        // lane P1 review's F1).
        if context.listCoversConversation { return [Hint("esc", "Close")] }
        if context.state == .streaming {
            // The Stop control is this hint, drawn as a button (`StopControl`).
            return [Hint("esc", stop)]
        }
        if context.historyIsShown, let row = context.focusedHistoryRow {
            if row.pendingConfirmation != nil { return confirmationHints }
            // A row still finishing, or unreadable, opens nothing (`KeyMap`):
            // ⏎ is not named (decision 82), and ⌫ still forgets it.
            guard row.isEnabled else { return [Hint("⌫", "Forget"), Hint("esc")] }
            return [Hint("⏎", "Open"), Hint("⌫", "Forget"), Hint("esc")]
        }
        switch focus {
        case .captureButton:
            return [Hint("⏎", "Take a screenshot"), Hint("⇥", "Next"), Hint("esc")]
        case .attachment:
            return [Hint("⌫", "Remove screenshot"), Hint("⇥", "Next"), Hint("esc")]
        case .whatsSent:
            return [Hint("⏎", "Show what's sent"), Hint("⇥", "Next"), Hint("esc")]
        case .conversation:
            return [Hint("⏎", conversationControlAction(context.conversationControl)), Hint("⇥", "Next"),
                    Hint("esc")]
        case .memoryIcon:
            // M10a: ⏎ opens the notes (`KeyMap.memoryIconAction`).
            return (context.hasMemoryIcon ? [Hint("⏎", "Show notes")] : []) + [Hint("⇥", "Next"), Hint("esc")]
        case let .icon(icon):
            let title = icon == .modelEffort ? Copy.ModelEffort.title : Copy.PastConversations.title
            return [Hint("⏎", title), Hint("⇥", "Next"), Hint("esc")]
        case .fold where context.state == .act:
            // M10a lane P1: what ⏎ does on a decided card's line.
            return [Hint("⏎", Copy.Cards.foldToggle), Hint("⇥", "Next"),
                    Hint("esc", context.actPhase == .ended ? Act.Conversation.close : Act.Conversation.end)]
        case .reportLink where context.state == .act:
            // Lane W: ⏎ opens the prefilled report; the conversation has ended.
            return [Hint("⏎", Resilience.tellMaker), Hint("⇥", "Next"), Hint("esc", Act.Conversation.close)]
        case .sentScreenshot where context.state == .result || context.state == .error:
            return [Hint("␣", context.screenshotEnlarged ? Copy.SentScreenshot.shrink : Copy.SentScreenshot.enlarge),
                    Hint("⇥", "Next"), Hint("esc")]
        default:
            break
        }

        // An empty field with an unsent screenshot sends it (DESIGN decision
        // L22) — and so does ⏎ on the answer below which it waits, taking a
        // draft in the field with it (`KeyMap`). A draft with the field
        // focused falls through to the state's own `⏎ Send`. The first ⏎
        // after a turn ended under Stop sends nothing (decision 81), so that
        // row is named without its ⏎ until a key has passed.
        if context.hasUnsentAttachment, focus == .field || (focus == .result && context.state != .prompt) {
            if !context.fieldHasText {
                let returnSends = !(context.endedUnderStop && context.state != .prompt)
                return (returnSends ? [Hint("⏎", "Send screenshot")] : []) + [Hint("esc")]
            }
            if focus == .result {
                // ⌘C on the answer copies it in Result; Error claims no ⌘C.
                return context.state == .result
                    ? [Hint("⏎", "Send"), Hint("⌘C", "Copy"), Hint("esc")]
                    : [Hint("⏎", "Send"), Hint("esc")]
            }
        }

        switch context.state {
        case .prompt:
            return promptHints(context)
        case .result:
            return resultHints(context)
        case .error:
            return errorHints(context)
        case .act:
            return actHints(context)
        case .streaming, .engineMissing, .notice:
            return nil
        }
    }

    /// The Review card's keys (M8; `KeyMap.actAction`): ⌘⏎ named only
    /// where it acts — `ready`, or `expired`, where it starts again — and ⏎
    /// never, because ⏎ never commits. Esc cancels before ⌘⏎ and closes
    /// after it.
    private static func actHints(_ context: KeyContext) -> [Hint] {
        if let card = context.connectCard { return connectCardHints(context, card: card) }
        if let phase = context.actPhase { return conversationHints(context, phase: phase) }
        guard let status = context.actCard else { return [Hint("esc", Act.cancel)] }
        let next = context.actFieldCount > 1 ? [Hint("⇥", Act.nextField)] : []
        switch status {
        case .waiting:
            return next + [Hint("esc", Act.cancel)]
        case .ready:
            return [Hint("⌘⏎", context.actCommitLabel ?? Act.commitLabel(nil))] + next + [Hint("esc", Act.cancel)]
        case .expired:
            return [Hint("⌘⏎", context.actRestartSends ? Act.startAgainAndSend : Act.startAgain),
                    Hint("esc", Act.close)]
        case .sending, .withdrawing, .sent, .vendorError, .refused, .mayHaveHappened:
            return [Hint("esc", Act.close)]
        }
    }

    /// An act conversation's keys (the build spec §6's table; `KeyMap
    /// .actAction`): ⌘⏎ where a card is Ready; ⏎ only where it acts — a change
    /// with a card Ready, the reply while idle, each with words in the field —
    /// or on a focused button, by its name; Esc ends the conversation, and
    /// closes once it has ended.
    private static func conversationHints(_ context: KeyContext, phase: ActConversationPhase) -> [Hint] {
        let typing = context.focus == .field && context.fieldHasText
        if case let .actButton(button) = context.focus, context.actCard == .ready, phase != .ended {
            let name = switch button {
            case .cancel: Act.Conversation.cancel
            case .alwaysAllow: Act.Conversation.alwaysAllow
            case .approve: Act.Conversation.approve
            }
            return [Hint("⏎", name), Hint("⇥", "Next"), Hint("esc", Act.Conversation.end)]
        }
        switch phase {
        case .ended:
            return [Hint("esc", Act.Conversation.close)]
        case .idle:
            if let note = context.actScopeNote { return [.statement(note), Hint("esc", Act.Conversation.close)] }
            return (typing ? [Hint("⏎", Act.Conversation.reply)] : []) + [Hint("esc", Act.Conversation.close)]
        case .connecting, .working:
            guard context.actCard == .ready else { return [Hint("esc", Act.Conversation.end)] }
            // A withheld step has no approve path: ⌘⏎ is inert, so it is never
            // named, shown or spoken (acting with ChatGPT, M4).
            let approve: [Hint] = context.actCardWithheld ? [] : [Hint("⌘⏎", Act.Conversation.approve)]
            return approve + (typing ? [Hint("⏎", Act.Conversation.change)] : [])
                + [Hint("esc", Act.Conversation.end)]
        }
    }

    /// The Connect card's keys (`KeyMap.connectCardAction`): ⏎ named by the
    /// focused button's title, only while the card is shown; Esc closes.
    private static func connectCardHints(_ context: KeyContext, card: ActConnectCard) -> [Hint] {
        guard case let .connectButton(button) = context.focus, card.buttons.contains(button) else {
            return [Hint("esc", Act.Connect.close)]
        }
        return [Hint("⏎", Act.Connect.button(button, card.subject)), Hint("⇥", "Next"),
                Hint("esc", Act.Connect.close)]
    }

    private static let confirmationHints = [Hint("⏎", "Forget"), Hint("esc", "Keep")]

    /// ⌘S's card: ⏎ named only where it acts (`KeyMap.memoryCardAction`).
    private static func memoryCardHints(_ card: MemoryCard.Phase) -> [Hint] {
        switch card {
        case .drafting: [Hint("esc", "Cancel")]
        case .editing: [Hint("⏎", "Save"), Hint("⇧⏎", "New line"), Hint("esc", "Discard")]
        // A write ⏎ started runs to its end: Esc only closes the card.
        case .saving: [Hint("esc", "Close")]
        case .refused: [Hint("⏎", Copy.Memory.writeItYourself), Hint("esc", "Close")]
        case .unavailable: [Hint("esc", "Close")]
        }
    }

    /// What ⏎ on the conversation control does (DESIGN decision L15).
    static func conversationControlAction(_ control: ConversationControlState?) -> String {
        switch control?.kind {
        case .pin(isPinned: true): "Unpin and forget"
        case .pin(isPinned: false): "Pin conversation"
        case .picker, nil: "Choose conversation"
        }
    }

    private static func promptHints(_ context: KeyContext) -> [Hint] {
        switch context.focus {
        case let .chip(index):
            // A chip says what it will do before it runs (DESIGN §5, L23):
            // the engine when it is pinned to another, and where the answer
            // goes when its action narrows the mode's destination — the same
            // value its tooltip and VoiceOver hint say (`ChipDisclosure`).
            let chip = context.chips.indices.contains(index) ? context.chips[index] : nil
            let disclosure = chip.map { ChipDisclosure(chip: $0, mode: context.mode) }
            let run = Hint("⏎", runLabel(engineName: disclosure?.engineName))
            // A chip bound to a tool writes as the user: said before ⏎ (M8).
            if let label = disclosure?.actLabel {
                return [run, .statement(writesAsYou(label)), Hint("esc")]
            }
            if let narrower = disclosure?.narrowedDestination {
                return [run, .statement(destinationStatement(narrower)), Hint("esc")]
            }
            return [run, Hint("⇥", "Next"), Hint("esc")]
        case .skills:
            return [Hint("⏎", "Choose skills"), Hint("⇥", "Next"), Hint("esc")]
        case .memory:
            return [Hint("⏎", "Show memories"), Hint("⇥", "Next"), Hint("esc")]
        default:
            // The field — and the stops Prompt never focuses, which fall back
            // to the field's footer so no string outside §9.3 can be shown.
            // What the words would do comes first when they would act: said
            // before ⏎, as a chip's writing is (`ActRoute`): `⏎ Ask Claude
            // with Linear` (the build spec §8).
            switch context.actRoute {
            case let .act(connections):
                return [Hint("⏎", Act.Conversation.askWith(connections, engine: context.actRouteEngine)), Hint("esc")]
            case let .actingOff(engine):
                // Acting with the engine is off: ⏎ shows the off card, and
                // nothing is sent (D13).
                let subject = ActConnectSubject.actingOff(engine)
                return [.statement(Act.Connect.footerStatement(subject)), Hint("⏎", Act.Connect.footerNext),
                        Hint("esc")]
            case let .notConnected(subject):
                // Before ⏎, the footer says the service is not connected; ⏎
                // shows the card, and nothing is sent (decision 294).
                return [.statement(Act.Connect.footerStatement(subject)), Hint("⏎", Act.Connect.footerNext),
                        Hint("esc")]
            case .none:
                return [Hint("⏎", "Send"), .statement(destinationStatement(context.resolvedDestination)), Hint("esc")]
            }
        }
    }

    private static func resultHints(_ context: KeyContext) -> [Hint] {
        if context.focus == .skills {
            return [Hint("⏎", "Choose skills"), Hint("⇥", "Next"), Hint("esc")]
        }
        // A draft below the answer: ⏎ sends it, and ⌘⏎ still inserts the
        // answer on screen wherever an insertion is possible — or, where it
        // is not, ⌘C still copies it (DESIGN §9.3, decision 61). An empty
        // field falls through to the answer's own hints, because that is
        // what its ⏎ does.
        if context.focus == .field, context.fieldHasText {
            return context.insertIsOffered
                ? [Hint("⏎", "Send"), Hint("⌘⏎", "Insert"), Hint("esc")]
                : [Hint("⏎", "Send"), Hint("⌘C", "Copy"), Hint("esc")]
        }
        // Keyed on where ⏎ sends the answer, so a chip that narrowed it is
        // stated as it is (DESIGN §5); the defaults are M4's strings. ⏎ is
        // named only while it acts (`KeyContext.answerReturnAction`): not on
        // an unfinished recalled answer whose write would go into a document,
        // and not for the first ⏎ after a turn ended under the Stop control.
        let regenerate: [Hint] = context.canRegenerate ? [Hint("⌘R", "Regenerate")] : []
        let insert: [Hint] = context.insertIsOffered ? [Hint("⌘⏎", "Insert")] : []
        let copy = Hint("⌘C", "Copy")
        let returnActs = context.answerReturnAction != .inert
        switch context.resolvedDestination {
        case .replace:
            return (returnActs ? [Hint("⏎", "Replace")] : []) + insert + [copy, Hint("esc")]
        case .insert:
            return (returnActs ? [Hint("⏎", "Insert")] : []) + [copy] + regenerate + [Hint("esc")]
        case .copy:
            // ⏎ is the copy; when it does nothing, ⌘C is named in its place.
            return (returnActs ? [Hint("⏎", "Copy")] + insert : insert + [copy]) + regenerate + [Hint("esc")]
        case .show:
            return (returnActs ? [Hint("⏎", "Done")] : []) + [copy] + regenerate + [Hint("esc")]
        }
    }

    private static func errorHints(_ context: KeyContext) -> [Hint] {
        let action = context.errorButtonTitle ?? "Try again"
        // The first ⏎ after a turn ended under the Stop control runs nothing
        // from the field or the answer (KeyMap), so none is named.
        let returnRuns = !context.endedUnderStop
        if context.focus == .field {
            // An empty field's ⏎ runs the button's action (KeyMap), so the
            // footer names the button until something is typed.
            if context.fieldHasText { return [Hint("⏎", "Send"), Hint("⇧⇥", "Back"), Hint("esc")] }
            return (returnRuns ? [Hint("⏎", action)] : []) + [Hint("⇧⇥", "Back"), Hint("esc")]
        }
        if context.focus == .result {
            // The rows read result → button → field (decision 61), so Tab
            // from a retained answer goes down to the button, not to the
            // field: `⇥ Prompt` here would name a key that does not.
            return (returnRuns ? [Hint("⏎", action)] : []) + [Hint("esc")]
        }
        return [Hint("⏎", action), Hint("⇥", "Prompt"), Hint("esc")]
    }

    // MARK: - VoiceOver (DESIGN §10)

    public enum Announcement {
        public static let responding = "Responding"
        public static let resultReady = "Result ready"
        public static let replaced = "Replaced"
        public static let inserted = "Inserted"
        public static let copied = "Copied"

        /// "Popover opens — the context line, then the placeholder"
        /// (DESIGN §10): `142 words · Mail — 'Re: Q3 budget'. How should I
        /// change this?`, or the placeholder alone where there is no line.
        public static func opened(contextLine: String?, placeholder: String) -> String {
            [contextLine, placeholder].compactMap { $0 }.joined(separator: ". ")
        }

        /// The word a completed write says (DESIGN §10): `Replaced` and
        /// `Inserted` after a verified insertion, `Copied` after the Copy
        /// branch and after ⌘C, which have no insertion to verify.
        public static func applied(_ write: PrimaryAction) -> String {
            switch write {
            case .replace: replaced
            case .insertAtCaret: inserted
            case .copy: copied
            }
        }
    }

    public enum AXLabel {
        public static let spark = "Ask Glint about the selected text"
        public static let sparkHint = "Opens the Glint prompt"
        public static let promptField = "Prompt"
        /// The quiet row above the answer that says what was asked
        /// (DESIGN §6.5, decision 61). Not `Prompt`: that is the field below,
        /// and two elements with one label are one too many for VoiceOver.
        public static let sentPrompt = "Sent prompt"

        /// The sent-prompt row's hint: `Sent to ChatGPT`, from the ` ·
        /// ChatGPT` the row draws when a turn ran on an engine other than
        /// the selected one (`Copy.Actions.engineNote`, decision L18). Nil
        /// with no note.
        public static func sentPromptHint(engineNote: String?) -> String? {
            guard let engineNote else { return nil }
            let engine = engineNote.hasPrefix(separator) ? String(engineNote.dropFirst(separator.count)) : engineNote
            let name = engine.trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : "Sent to \(name)"
        }

        /// The skills control (M5's voice control; M9). Its value names the
        /// skills on (`Copy.Skills.controlValue`).
        public static let skills = "Skills"
        public static let result = "Result"
        /// The capsule's capture button (DESIGN §10).
        public static let captureButton = "Take a screenshot"
        /// The screenshot thumbnail's one action.
        public static let removeScreenshot = "Remove"
        /// The context line's leading text, as the control it is (L18).
        public static let whatsSent = "What's sent"
        /// The conversation control (L15).
        public static let conversation = "Conversation"

        /// The menu-bar item's label (DESIGN §10).
        public static let menuBarItem = "Glint"

        /// The menu-bar item's value: the state its mark draws — 40 % ink
        /// for paused, the dot for needs attention (DESIGN §1) — in words.
        public static func menuBarValue(_ state: MenuBarIcon.State) -> String {
            switch state {
            case .normal: "ready"
            case .paused: "paused"
            case .needsAttention: "needs attention"
            }
        }

        /// Streaming's Stop control.
        public static let stop = "Stop"

        /// The screenshot thumbnail: `Screenshot, 640 by 400, from FL Studio`.
        public static func screenshot(width: Int, height: Int, app: String) -> String {
            "Screenshot, \(width) by \(height), from \(app)"
        }

        /// What VoiceOver calls an in-panel list.
        public static func list(_ kind: PanelList.Kind) -> String {
            switch kind {
            case .skills: "Skills"
            case .whatsSent: "What's sent"
            case .conversations: "Conversations"
            case .history: "Recent answers"
            case .memories: "Memories"
            case .modelEffort: "Model & effort"
            }
        }
        public static let on = "on"
        public static let off = "off"

        /// A chip's key hint: none since M10a, which took ⌘1–⌘5 off the
        /// chips (they are hidden for 1.0, PLAN §3.4); it said `Command {n}`
        /// for the first five (DESIGN §10).
        public static func chipHint(index _: Int) -> String? {
            nil
        }

        /// A chip's VoiceOver hint: `Command {n}`, then what its footer says
        /// before it runs — `Command 1, runs on ChatGPT, answer will Copy`
        /// (DESIGN §10, decision 76). The footer is hidden from VoiceOver,
        /// so without this a VoiceOver user ran a chip pinned elsewhere with
        /// no word of where the selection was going (the M5 review, finding
        /// 10). Nil for a chip past the fifth that runs as the mode would.
        public static func chipHint(_ chip: ChipItem, index: Int, mode: Mode) -> String? {
            let parts = [chipHint(index: index)].compactMap { $0 }
                + ChipDisclosure(chip: chip, mode: mode).phrases
            guard !parts.isEmpty else { return nil }
            return capitalizingFirst(parts.joined(separator: ", "))
        }
    }

}
