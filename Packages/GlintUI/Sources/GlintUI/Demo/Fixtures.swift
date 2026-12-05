//  Fixtures.swift — one `SessionModel` per state in DESIGN §4.2.
//
//  DESIGN §11 step 3 is "every state in §4.2 can be reached". These fixtures are
//  how that is checked in M1 without an engine, without AX and without the app
//  target: the previews and `GlintUIDemo` below drive them, and the M3 wiring
//  changes nothing about them.
//
//  Including the unglamorous ones — no selection, engine missing, secure input
//  blocked, error, empty result — because those are the states a design review
//  otherwise never sees.
//
//  Since M9's seam each M9 lane keeps its fixtures in a file of its own —
//  `Fixtures+Skills.swift` (lane S), `Fixtures+Memory.swift` (lane M) — and a
//  scenario here only names the builder there, so the two lanes never edit
//  the same lines.

import Foundation
import GlintCore

@MainActor
public enum PopoverFixtures {
    public static let sampleResult = """
    Thanks for the detailed breakdown. I've read through the Q3 numbers and the \
    short answer is that we can cover the shortfall without touching headcount.

    Two things stand out. Contractor spend is running 18 % over what we planned, \
    almost all of it in the two design engagements that were meant to end in \
    July. Second, the tooling line has a renewal we can defer a quarter.

    If that works for you, I'll put the revised figures in the sheet before \
    Friday and flag the two line items for your sign-off.
    """

    public static func summary(
        words: Int = 142,
        app: String = "Mail",
        title: String? = "Re: Q3 budget",
        truncated: Bool = false
    ) -> SelectionSummary {
        SelectionSummary(
            wordCount: words,
            characterCount: truncated ? SelectionSummary.selectionCharacterCap : words * 6,
            appName: app,
            windowTitle: title,
            wasTruncated: truncated
        )
    }

    // M10a: the popover offers no chips (DESIGN decision 327) and no
    // scenario gives it any; these stay for the tests of the chips' code kept
    // for after 1.0.
    public static let editChips = [
        ChipItem(title: "Polish"), ChipItem(title: "Shorter"), ChipItem(title: "Friendlier"),
        ChipItem(title: "More formal"), ChipItem(title: "Fix grammar"), ChipItem(title: "Translate"),
    ]

    public static let readChips = [
        ChipItem(title: "Reply"), ChipItem(title: "Summarize"), ChipItem(title: "Explain"),
        ChipItem(title: "Action items"), ChipItem(title: "Translate"),
    ]

    /// Every state a reviewer has to see, in the order DESIGN §4.2 lists them.
    public enum Scenario: String, CaseIterable, Identifiable, Sendable {
        case prompt = "Prompt (Edit)"
        case promptRead = "Prompt (Read)"
        case promptAsk = "Prompt (Ask, no chips)"
        case noSelection = "No selection"
        case streamingThinking = "Streaming (thinking)"
        case streaming = "Streaming (text arriving)"
        case result = "Result"
        /// The follow-up field below the answer with a draft in it, which is
        /// where ⏎ stops applying the answer and starts sending (decision 61).
        case resultFollowUp = "Result (follow-up typed)"
        case errorEmpty = "Error (empty result)"
        case errorWithResult = "Error (paste unverified)"
        case errorLimit = "Error (usage limit)"
        case engineMissing = "Engine missing"
        case secureInput = "Secure input blocked"
        case excludedApp = "Notice (app excluded)"
        case pasteUnchecked = "Notice (paste not checkable)"

        // M5's surfaces, so the design sign-off sees each one filled.
        /// Ask with a screenshot drawn and not yet sent: the thumbnail, the
        /// preview above the field, the capture button.
        case promptScreenshot = "Prompt (Ask, screenshot)"
        /// A capture taken from Result for a follow-up: ⏎ sends it.
        case resultScreenshot = "Result (follow-up screenshot)"
        /// The voice list open in the panel.
        case promptVoiceList = "Prompt (skills list open)"
        /// Compose with the history below the field and the conversation
        /// picker.
        case promptHistory = "Prompt (Compose, history)"
        /// A turn waiting for the last answer on its engine.
        case streamingWaiting = "Streaming (waiting for last answer)"
        /// An answer an action narrowed to `show`: ⏎ is Done.
        case resultShowOnly = "Result (shown only)"
        /// The capture failed: an inline notice row.
        case captureFailed = "Prompt (capture failed)"
        /// The model cannot read images.
        case errorImagesUnsupported = "Error (model can't read images)"

        // M9 lane M's memory surfaces (`Fixtures+Memory`).
        /// `Memory · 2` on the context line.
        case promptMemory = "Prompt (memory · 2)"
        /// The memories list open in the panel.
        case promptMemoryList = "Prompt (memories list open)"
        /// ⌘S pressed: the draft on its way.
        case resultMemoryDrafting = "Result (drafting a memory)"
        /// The card, its text in the field.
        case resultMemoryCard = "Result (memory card)"
        /// A draft the card refused.
        case resultMemoryRefused = "Result (memory draft refused)"

        // M8 lane C's act surfaces (`Fixtures+Act`).
        /// A chip bound to a tool was pressed: the fields being written.
        case actWriting = "Act (writing the fields)"
        /// The card, its connector still connecting.
        case actWaiting = "Act (card, waiting for Linear)"
        /// The card ready for ⌘⏎, with what sanitising did.
        case actReady = "Act (card ready)"
        /// A send that Claude Code asked about in its own words: the reason
        /// beside the send's own residue (`actWhole` has the managed one).
        case actReason = "Act (card with Claude Code's reason)"
        /// A value that isn't plain text and nothing else found: the held line
        /// alone, with why auto did not go (decision 230).
        case actHeld = "Act (card, not plain text)"
        /// The same beside what sanitising found: the line that says what
        /// isn't listed may still link (decision 230).
        case actHeldBeside = "Act (card, not plain text, with findings)"
        /// The vendor answered.
        case actSent = "Act (sent)"
        /// Sent by auto: the card read-only, the words Glint sent.
        case actAutoSent = "Act (sent without review)"
        /// It may have happened.
        case actMayHaveHappened = "Act (may have happened)"
        /// The connector did not connect: nothing was sent.
        case actStopped = "Act (stopped before the card)"
        /// Five minutes with no ⌘⏎ on a card that was Ready: the press sends
        /// on the new Ready.
        case actExpired = "Act (card expired)"
        /// Five minutes ran out before the card was ever Ready: the press only
        /// starts again (the M8 review's CR-1).
        case actExpiredBeforeReady = "Act (card expired, never Ready)"
        /// Every word on the card (the M8 review's CARD-1, CARD-2): a long
        /// description in an editor grown to it, every kept link listed
        /// whole, and on a Mac with managed settings Claude Code's reason
        /// beside the managed residue.
        case actWhole = "Act (card showing every word)"
        /// A learned tool's frozen literal, drawn whole (CARD-3).
        case actLiteral = "Act (a learned tool's literal, whole)"
        /// The act may have happened before its card (COMMIT-1).
        case actEndedBeforeCard = "Act (may have happened before the card)"
        // The act conversation (`Fixtures+Act`; the owner's block of 2026-11-12).
        /// The words routed: the connection's process is starting.
        case actChatConnecting = "Act conversation (connecting)"
        /// Claude's words, one lookup done and one under way.
        case actChatWorking = "Act conversation (working)"
        /// A held call's card, Approve live, the field below it.
        case actChatCard = "Act conversation (card)"
        /// The card with what there is to read, someone else's ask, and one
        /// more waiting.
        case actChatCardFound = "Act conversation (card with findings)"
        /// A change typed: the old card dimmed, Claude revising.
        case actChatChanged = "Act conversation (a change typed)"
        /// Claude asked a short question; the reply is typed below.
        case actChatQuestion = "Act conversation (idle, a question)"
        /// The call ran, the lookups folded and opened.
        case actChatSent = "Act conversation (sent)"
        /// A call that went unread under Always allow, every word listed.
        case actChatUnread = "Act conversation (sent without asking)"
        /// It may have happened.
        case actChatMayHaveHappened = "Act conversation (may have happened)"
        /// A call Glint never allowed ran: the breaker's sentence and "Tell
        /// Glint's maker" under it (lane W).
        case actChatBreaker = "Act conversation (the breaker tripped)"
        /// The conversation is over.
        case actChatEnded = "Act conversation (ended)"
        /// Every word of a long description, a laptop's screen capping it.
        case actChatLong = "Act conversation (a long card)"
        /// The owner's decision of 2026-11-17: words that name a service the
        /// account has not connected, before ⏎.
        case actConnectPrompt = "Connect card (the footer before ⏎)"
        /// …the card.
        case actConnectCard = "Connect card"
        /// …a product under an umbrella connector: Jira under Atlassian.
        case actConnectProduct = "Connect card (Jira under Atlassian)"
        /// …a listed connection that needs signing in again.
        case actConnectSignIn = "Connect card (sign in again)"
        /// …the check on the way back.
        case actConnectChecking = "Connect card (checking)"
        // Acting with ChatGPT (§6 lane U; `Fixtures+Act`).
        /// A ChatGPT step, approvable as it is, its findings marked and no
        /// Always allow.
        case actChatGPTCard = "ChatGPT act (card, findings marked)"
        /// …withheld: markup Glint took out.
        case actChatGPTWithheldMarkup = "ChatGPT act (withheld: markup)"
        /// …withheld: a link that isn't in the user's text.
        case actChatGPTWithheldLink = "ChatGPT act (withheld: a link)"
        /// …withheld: what would be sent did not settle.
        case actChatGPTWithheldSettle = "ChatGPT act (withheld: didn't settle)"
        /// …withheld: a Slack message with names or links to check.
        case actChatGPTWithheldSlack = "ChatGPT act (withheld: Slack)"
        /// It read from a connected app on its own with a call out: two lines.
        case actChatGPTResourceRead = "ChatGPT act (ended on a read)"
        /// Acting with ChatGPT is off: the off card, Claude set up.
        case actOffCard = "Off card (Use Claude instead)"
        /// …with Claude not set up: Ask without acting alone.
        case actOffCardAlone = "Off card (ChatGPT only)"

        public var id: String { rawValue }
    }

    /// A made-up screenshot, unsent.
    static func screenshot(app: String = "FL Studio", title: String? = "beat-04.flp") -> AttachmentSummary? {
        DemoScreenshot.attachment(app: app, title: title).map { AttachmentSummary(image: $0, isSent: false) }
    }

    static let sampleHistory = PanelList(kind: .history, rows: [
        PanelRow(id: "a", title: "Q3 budget reply", detail: "Mail · yesterday", glyph: "pin.fill",
                 isDeletable: true, group: Copy.History.pinned),
        PanelRow(id: "b", title: "Release notes draft", detail: "Notes · 12 min ago",
                 isDeletable: true, group: Copy.History.recent),
        PanelRow(id: "c", title: "What does this error mean?", detail: "Chrome · 1 h ago", status: "Stopped",
                 isDeletable: true, group: Copy.History.recent),
    ])

    public static func model(for scenario: Scenario) -> SessionModel {
        let session = SessionModel()
        switch scenario {
        case .prompt:
            session.beginPrompt(
                mode: .edit, summary: summary(words: 88, app: "Slack", title: "#design"),
                chips: [], skillNames: ["Work email"],
                insertAvailable: true
            )
        case .promptRead:
            session.beginPrompt(
                mode: .read, summary: summary(), chips: [],
                skillNames: ["Work email"], insertAvailable: false
            )
        case .promptAsk:
            session.beginPrompt(
                mode: .ask, summary: summary(words: 0, app: "Chrome", title: nil),
                chips: [], skillNames: [], insertAvailable: false
            )
        case .noSelection:
            session.beginPrompt(
                mode: .ask, summary: summary(words: 0, app: "Chrome", title: "Inbox (12)"),
                chips: [], skillNames: [], insertAvailable: false,
                notice: .noSelection
            )
        case .streamingThinking:
            session.beginPrompt(
                mode: .edit, summary: summary(), chips: [],
                skillNames: ["Work email"], insertAvailable: true
            )
            session.beginStreaming(sentPrompt: "Make this friendlier and a little shorter")
        case .streaming:
            session.beginPrompt(
                mode: .edit, summary: summary(), chips: [],
                skillNames: ["Work email"], insertAvailable: true
            )
            session.beginStreaming(sentPrompt: "Make this friendlier and a little shorter")
            session.appendDelta(String(sampleResult.prefix(180)))
        case .result:
            session.beginPrompt(
                mode: .edit, summary: summary(), chips: [],
                skillNames: ["Work email"], insertAvailable: true
            )
            session.beginStreaming(sentPrompt: "Make this friendlier and a little shorter")
            session.appendDelta(sampleResult)
            session.finishTurn()
        case .resultFollowUp:
            let base = Self.model(for: .result)
            base.promptText = "Shorter, and drop the last sentence"
            return base
        case .errorEmpty:
            session.beginPrompt(
                mode: .edit, summary: summary(), chips: [],
                skillNames: ["Work email"], insertAvailable: true
            )
            session.beginStreaming(sentPrompt: "Fix the grammar")
            session.showError(.engine(
                kind: .emptyResult, engine: .claude, otherEngineReady: false, providerMessage: nil
            ))
        case .errorWithResult:
            let base = Self.model(for: .result)
            base.showError(.pasteUnverified)
            return base
        case .errorLimit:
            session.beginPrompt(
                mode: .edit, summary: summary(), chips: [],
                skillNames: ["Work email"], insertAvailable: true
            )
            session.beginStreaming(sentPrompt: "Polish this paragraph")
            session.showError(.engine(
                kind: .rateLimit, engine: .claude, otherEngineReady: true,
                providerMessage: "You've reached your usage limit. Your limit resets at 6:00 PM."
            ))
        case .engineMissing:
            session.showEngineMissing()
        case .secureInput:
            session.showNotice(.secureInput(appName: "1Password"))
        case .excludedApp:
            session.showNotice(.excludedApp(appName: "Terminal"))
        case .pasteUnchecked:
            session.showNotice(.pasteUnchecked(appName: "Code"))
        case .promptScreenshot:
            session.beginPrompt(
                mode: .ask, summary: summary(words: 0, app: "Chrome", title: "Inbox (12)"),
                chips: [], skillNames: [], insertAvailable: false,
                attachment: screenshot()
            )
            session.captureAvailable = true
        case .resultScreenshot:
            let base = Self.model(for: .result)
            base.captureAvailable = true
            base.attachment = screenshot(app: "Mail", title: "Re: Q3 budget")
            return base
        case .promptVoiceList:
            return promptVoiceList()
        case .promptHistory:
            session.beginPrompt(
                mode: .compose, summary: summary(words: 0, app: "Notes", title: "Release notes"),
                chips: [ChipItem(title: "Draft…")],
                skillNames: [], insertAvailable: true, voicesExist: true
            )
            session.history = sampleHistory
            session.conversationControl = ConversationControlState(
                title: "New conversation", kind: .picker, accessibilityLabel: "Conversation: new"
            )
        case .streamingWaiting:
            let base = Self.model(for: .streamingThinking)
            base.statusLineOverride = Copy.waitingForLastAnswer
            return base
        case .resultShowOnly:
            session.beginPrompt(
                mode: .read, summary: summary(), chips: [],
                skillNames: ["Work email"], insertAvailable: false
            )
            session.destination = .show
            session.beginStreaming(sentPrompt: "Explain")
            session.appendDelta(sampleResult)
            session.finishTurn()
        case .captureFailed:
            session.beginPrompt(
                mode: .ask, summary: summary(words: 0, app: "Chrome", title: "Inbox (12)"),
                chips: [], skillNames: [], insertAvailable: false,
                notice: .captureFailed
            )
            session.captureAvailable = true
        case .errorImagesUnsupported:
            session.beginPrompt(
                mode: .ask, summary: summary(words: 0, app: "Chrome", title: nil),
                chips: [], skillNames: [], insertAvailable: false,
                attachment: screenshot()
            )
            session.beginStreaming(sentPrompt: "What is this plugin?")
            session.showError(.engine(kind: .imagesUnsupported, engine: .chatgpt, otherEngineReady: false,
                                      providerMessage: nil))
        case .promptMemory, .promptMemoryList, .resultMemoryDrafting, .resultMemoryCard, .resultMemoryRefused:
            return memoryScenario(scenario)
        case .actWriting, .actWaiting, .actReady, .actReason, .actHeld, .actHeldBeside, .actSent, .actAutoSent,
             .actMayHaveHappened,
             .actStopped, .actExpired, .actExpiredBeforeReady, .actWhole, .actLiteral, .actEndedBeforeCard:
            return actScenario(scenario)
        case .actChatConnecting, .actChatWorking, .actChatCard, .actChatCardFound, .actChatChanged, .actChatQuestion,
             .actChatSent, .actChatUnread, .actChatMayHaveHappened, .actChatBreaker, .actChatEnded, .actChatLong:
            return actChatScenario(scenario)
        case .actConnectPrompt, .actConnectCard, .actConnectProduct, .actConnectSignIn, .actConnectChecking:
            return actConnectScenario(scenario)
        case .actChatGPTCard, .actChatGPTWithheldMarkup, .actChatGPTWithheldLink, .actChatGPTWithheldSettle,
             .actChatGPTWithheldSlack, .actChatGPTResourceRead, .actOffCard, .actOffCardAlone:
            return actChatGPTScenario(scenario)
        }
        return session
    }
}
