//  SessionModel.swift — the @MainActor observable the popover renders.
//
//  ARCHITECTURE §2.1 rule 4: GlintUI never consumes an engine stream.
//  `Coordinator` [App] is the only consumer of
//  `AsyncThrowingStream<EngineEvent, Error>`; it pushes deltas, errors and state
//  changes into this object, `PopoverView` renders it, and user intent goes back
//  out through `PopoverCallbacks`. That is exactly what lets the M1 prototype
//  run with no engine and no AX wired — and what lets every state in DESIGN §4.2
//  be reached from a preview.
//
//  Nothing here talks to a provider, reads the pasteboard or touches AX.

import AppKit
import Foundation
import GlintCore
import Observation

/// What the view can ask for. `Coordinator` decides what any of it means; the
/// view never performs an action itself (PLAN §4.10: nothing is applied without
/// an explicit key press, and the key press is reported, not executed).
@MainActor
public struct PopoverCallbacks {
    public var send: (String) -> Void
    public var sendFollowUp: (String) -> Void
    public var runChip: (ChipItem, String) -> Void
    /// ⏎ on the result: the mode's primary action (Replace / Insert / Copy).
    public var primaryAction: () -> Void
    public var insert: () -> Void
    public var copy: () -> Void
    public var regenerate: () -> Void
    /// Esc during Streaming, and the Stop control.
    public var interrupt: () -> Void
    /// The popover should close, and why (`DismissReason`): the key router's
    /// Esc is `.escape`; the panel's own closes are `.resignKey`,
    /// `.spaceChanged` and `.screensChanged`.
    public var dismiss: (DismissReason) -> Void
    /// The skills control: the in-panel list (M5's voice control; M9).
    public var chooseSkills: () -> Void
    public var runErrorAction: (ErrorAction) -> Void
    /// The pointer entered (`true`) or left (`false`) the notice surface. A
    /// notice with an explanation must not vanish while it is being read
    /// (DESIGN §9.4); `Coordinator` owns the timer.
    public var hoverNotice: (Bool) -> Void

    // M5 — each routed by `Coordinator` [App] to the lane holder that owns it.

    /// The capsule's capture button (O1).
    public var startCapture: () -> Void
    /// ⌫ on the unsent screenshot's thumbnail.
    public var removeAttachment: () -> Void
    /// The context line's leading text: What's sent (L18).
    public var showWhatsSent: () -> Void
    /// The conversation control: the picker, or the pin toggle (L15).
    public var openConversationControl: () -> Void
    /// ⏎ and ⌫ on a history row, by the row's id.
    public var openHistoryRow: (String) -> Void
    public var forgetHistoryRow: (String) -> Void
    /// ⏎ and ⌫ on a row of the open list, by the list's kind and the row's id.
    public var pickListRow: (PanelList.Kind, String) -> Void
    public var deleteListRow: (PanelList.Kind, String) -> Void
    /// ⏎ and Esc on a row asking to confirm a removal.
    public var confirmRow: (PanelList.Kind, String) -> Void
    public var cancelConfirmation: (PanelList.Kind, String) -> Void
    /// The open list closed (Esc, ⌘., Tab); the model has already closed it.
    public var closeList: () -> Void

    // M9 — the seam's slots, which lane M fills.

    /// The context line's `Memory · n` control: the memories list.
    public var openMemories: () -> Void
    /// ⌘S on an answer: draft a memory of it (`PopoverKeyAction.remember`).
    public var remember: () -> Void
    /// ⏎ on ⌘S's card: write the card's text — the field's — as a note.
    public var saveMemory: (String) -> Void
    /// Esc on the card: drop it, stopping a draft still on its way.
    public var dropMemoryCard: () -> Void
    /// ⏎ on a refused draft's card: the same card, empty, to write by hand.
    public var writeMemoryYourself: () -> Void

    // M8 — act mode (lane C).

    /// ⌘⏎ on the Review card, with the key press it came from: App commits
    /// only a key-down after the card turned Ready on screen, never a
    /// repeat, never with marked text (`ActRules.keyMayCommit` [Engines]).
    public var commitAct: (ActCommitPress) -> Void
    /// ⏎ with words in the field while a conversation's card is Ready: a
    /// change to that call, which is denied and revised. It commits nothing.
    public var typedActChange: (String) -> Void
    /// `Always allow` on a conversation's card, judged as ⌘⏎ is.
    public var alwaysAllowAct: (ActCommitPress) -> Void
    /// The card's Cancel: the call is declined, and the conversation goes on.
    public var declineAct: () -> Void
    /// ⏎ with words while a conversation is idle: the reply.
    public var actFollowUp: (String) -> Void

    // The Connect card (the owner's decision of 2026-11-17, PLAN §3.9).

    /// `Connect Linear` on the card, pressed after it was drawn
    /// (`ActConnectCard.mayPress`): claude.ai's connectors page, and the
    /// popover closes.
    public var connectService: () -> Void = {}
    /// `Ask without Linear`: the card's words as an ordinary question.
    public var askWithoutService: () -> Void = {}
    /// The off card's `Use Claude instead` (acting with ChatGPT, D13): App
    /// selects Claude, as the Engine menu does, and puts the words back in
    /// the field. Nothing is sent.
    public var useClaudeInstead: () -> Void = {}

    // M10a — the seam's slots, which lane P fills.

    /// ⌘−, ⌘+, ⌘0 changed the text size: App keeps it
    /// (`PreferenceStore.setTextScale` [Core]). The model has already
    /// changed and said it.
    public var setTextScale: (TextScale) -> Void = { _ in }
    /// A sent screenshot in its exchange's line, larger (lane P's: a click
    /// on it performs `.enlargeScreenshot`).
    public var enlargeScreenshot: () -> Void = {}
    /// ⏎ or ␣ on an icon: the model & effort list, or past conversations.
    public var openIcon: (PopoverIcon) -> Void = { _ in }
    /// "Tell Glint's maker" on an act's stop (lane W, AL-5): App opens the
    /// prefilled issue in the browser. Nothing is sent.
    public var tellMaker: () -> Void = {}

    public init(
        send: @escaping (String) -> Void = { _ in },
        sendFollowUp: @escaping (String) -> Void = { _ in },
        runChip: @escaping (ChipItem, String) -> Void = { _, _ in },
        primaryAction: @escaping () -> Void = {},
        insert: @escaping () -> Void = {},
        copy: @escaping () -> Void = {},
        regenerate: @escaping () -> Void = {},
        interrupt: @escaping () -> Void = {},
        dismiss: @escaping (DismissReason) -> Void = { _ in },
        chooseSkills: @escaping () -> Void = {},
        runErrorAction: @escaping (ErrorAction) -> Void = { _ in },
        hoverNotice: @escaping (Bool) -> Void = { _ in },
        startCapture: @escaping () -> Void = {},
        removeAttachment: @escaping () -> Void = {},
        showWhatsSent: @escaping () -> Void = {},
        openConversationControl: @escaping () -> Void = {},
        openHistoryRow: @escaping (String) -> Void = { _ in },
        forgetHistoryRow: @escaping (String) -> Void = { _ in },
        pickListRow: @escaping (PanelList.Kind, String) -> Void = { _, _ in },
        deleteListRow: @escaping (PanelList.Kind, String) -> Void = { _, _ in },
        confirmRow: @escaping (PanelList.Kind, String) -> Void = { _, _ in },
        cancelConfirmation: @escaping (PanelList.Kind, String) -> Void = { _, _ in },
        closeList: @escaping () -> Void = {},
        openMemories: @escaping () -> Void = {},
        remember: @escaping () -> Void = {},
        saveMemory: @escaping (String) -> Void = { _ in },
        dropMemoryCard: @escaping () -> Void = {},
        writeMemoryYourself: @escaping () -> Void = {},
        commitAct: @escaping (ActCommitPress) -> Void = { _ in },
        typedActChange: @escaping (String) -> Void = { _ in },
        alwaysAllowAct: @escaping (ActCommitPress) -> Void = { _ in },
        declineAct: @escaping () -> Void = {},
        actFollowUp: @escaping (String) -> Void = { _ in }
    ) {
        self.send = send
        self.sendFollowUp = sendFollowUp
        self.runChip = runChip
        self.primaryAction = primaryAction
        self.insert = insert
        self.copy = copy
        self.regenerate = regenerate
        self.interrupt = interrupt
        self.dismiss = dismiss
        self.chooseSkills = chooseSkills
        self.runErrorAction = runErrorAction
        self.hoverNotice = hoverNotice
        self.startCapture = startCapture
        self.removeAttachment = removeAttachment
        self.showWhatsSent = showWhatsSent
        self.openConversationControl = openConversationControl
        self.openHistoryRow = openHistoryRow
        self.forgetHistoryRow = forgetHistoryRow
        self.pickListRow = pickListRow
        self.deleteListRow = deleteListRow
        self.confirmRow = confirmRow
        self.cancelConfirmation = cancelConfirmation
        self.closeList = closeList
        self.openMemories = openMemories
        self.remember = remember
        self.saveMemory = saveMemory
        self.dropMemoryCard = dropMemoryCard
        self.writeMemoryYourself = writeMemoryYourself
        self.commitAct = commitAct
        self.typedActChange = typedActChange
        self.alwaysAllowAct = alwaysAllowAct
        self.declineAct = declineAct
        self.actFollowUp = actFollowUp
    }
}

@MainActor
@Observable
public final class SessionModel {
    // MARK: What is on screen

    public var state: PopoverState = .prompt
    public var mode: Mode = .read
    /// The context line's contents. `nil` in the card and notice layouts, which
    /// have no context line.
    public var summary: SelectionSummary?
    /// The inline notice row of the No-selection state — it stays for the
    /// popover session — or the single row of the notice surface.
    public var noticeRow: NoticeKind?
    public var chips: [ChipItem] = []
    /// What the user has typed into the prompt field. The field never leaves
    /// the screen once a prompt is sent — it moves below the answer — so this
    /// is also a follow-up typed while a turn streams, which survives into
    /// Result (decision 61). Emptied only when it is sent
    /// (`PopoverKeyRouter`) and when a popover session begins.
    public var promptText: String = ""
    /// Whether the prompt field holds a non-empty selection, as the field last
    /// reported it. ⌘C copies that selection rather than the answer
    /// (DESIGN §4.3).
    public var fieldHasSelection: Bool = false
    /// The prompt field's laid-out line count, as the field last reported it,
    /// 1…: the capsule is 44 pt per DESIGN §6.5 plus 20 pt per further line to
    /// three. It lives here rather than in the view because `PopoverLayout`
    /// must count it: below an answer the result area is the only compressible
    /// row, so a capsule growing to three lines that the arithmetic did not
    /// know about would be taken out of the answer instead of added to the
    /// window — the "request follows the grant" class `PopoverGrowthTests`
    /// pins.
    public var fieldLineCount: Int = 1
    /// The prompt that produced the answer on screen, shown in the quiet row
    /// above it from Streaming on (DESIGN §6.5, decision 61) — the latest
    /// exchange's (`exchanges`).
    public var sentPrompt: String?
    /// The conversation of this popover, oldest first (M10a's seam): every
    /// exchange, the latest last. The latest one's answer is `result`, live;
    /// an earlier one keeps the text it finished with. The keys act on the
    /// latest only (`ExchangeRules.actsOn`). Emptied when a popover session
    /// begins.
    public private(set) var exchanges: [Exchange] = []
    /// The pixels of the screenshot each exchange sent, by exchange (M10a
    /// lane P2): drawn small in its `YOU` line, larger on ␣ or a click
    /// (`enlargedScreenshot`). Only for an exchange whose `screenshots` —
    /// what its manifest says went — names one; what is said of it is the
    /// exchange's, these are only what is drawn. Memory only, as the image
    /// always is (PLAN §3.11); emptied with the exchanges.
    public private(set) var exchangeScreenshots: [Exchange.ID: AttachmentSummary] = [:]
    /// The exchange whose screenshot is drawn large, or none.
    public var enlargedScreenshot: Exchange.ID?
    /// Glint's own text size (M10a; ⌘−/⌘+/⌘0 and Settings › Appearance):
    /// what `PopoverLayout.scaled(_:by:)` multiplies by. Set by App from the
    /// preference when the popover opens, and by the keys.
    public var textScale: TextScale = .standard
    /// How clear the glass is (M10a; Settings › Appearance): set by App from
    /// the preference when the popover opens; the panel publishes it to every
    /// `DesignContextBox` (`glintDesign`).
    public var glassClearness: GlassClearness = .default
    public var focus: FocusTarget = .field
    /// The skills switched on, by name and in order, shown in the context
    /// line's skills control (M9). With none, the control is drawn only once
    /// skills exist (`voicesExist`), saying `No skills`.
    public var skillNames: [String] = []
    /// PLAN §3.3: in Read mode `⌘⏎ Insert` exists only while the source app
    /// reports an editable focused element.
    public var insertAvailable: Bool = false
    public var error: ErrorPresentation?
    /// The result area's cap — 50 % of the anchor screen's `visibleFrame`
    /// height, handed down by the panel controller (DESIGN §6.5).
    public var resultAreaMaxHeight: CGFloat = 320
    /// The visible height the panel comes to rest at (`PopoverPanelController`):
    /// the height its placement grants what the content last asked for — the
    /// spring's destination while it moves — or nil outside a panel. A
    /// placement pinned near the screen's edge may never grant the whole of
    /// it, and the conversation, the one compressible row, is then that much
    /// shorter for good: card B's on-screen rule counts that view, not the
    /// planned one, as whole (`PopoverView`'s `glintConversationViewport`;
    /// DESIGN decision 337; THREAT-MODEL T24; the M10a final review's G1).
    public var panelSettledHeight: CGFloat?
    /// Set while the thinking shimmer should run: from ~150 ms after send until
    /// the first delta (DESIGN §7.1).
    public var isThinking: Bool = false

    // MARK: M5 — slots the stage-2 lanes fill
    //
    // Each is drawn, keyed and laid out here; the lane that owns it only sets
    // it. None is set by an M4 session, which therefore renders, Tabs and
    // measures exactly as before.

    /// Where ⏎ sends the answer. The mode's default at `beginPrompt`; a chip
    /// whose action narrows it sets it for its turn (lane A1).
    public var destination: Destination = .copy
    /// The one in-panel list open. One at a time: `openList` replaces
    /// whatever is open.
    ///
    /// **The model & effort list's first line is what the field's ⏎ sends
    /// now** (principle 5; the M10a lane P1 review's F2): read from
    /// `sendDisclosure` whenever the list is, never kept from when it opened.
    /// A list held open while the disclosure changes — a sleep that ends the
    /// conversation an answer stood in, an error row's retry — says what a
    /// typed ⏎ will send, as VoiceOver already heard it.
    public var list: PanelList? {
        get {
            guard var open = storedList else { return nil }
            if open.kind == .modelEffort { open.title = ModelEffortList.firstLine(sendDisclosure) }
            return open
        }
        set { storedList = newValue }
    }

    /// The list as it was opened or last written (`list`).
    private var storedList: PanelList? {
        didSet { keepListFocusValid() }
    }
    /// The history section below the field in Compose and Ask (lane C).
    public var history: PanelList? {
        didSet { keepHistoryFocusValid() }
    }
    /// Whether the user has any skills, so the skills control shows `No
    /// skills` when none is on (lane B's voices; M9). The name is M5's.
    public var voicesExist: Bool = false
    /// The context line's `Memory · n` control — the memories the next first
    /// turn sends (M9 lane M). `nil` draws no control.
    public var memoryControl: MemoryControlState?
    /// ⌘S's card over Result (`MemoryCard`), or none.
    public var memoryCard: MemoryCard?
    /// What ⌘S does on the answer on screen; `.none` leaves it unclaimed.
    /// Set by `Coordinator` [App] as the conversation hold and memory's
    /// settings change (`MemoryRules.offer`).
    public var rememberOffer: RememberOffer = .none
    /// What What's sent says when a first turn carries no memory although
    /// memory is on (`WhatsSent.rows(_:memory:)`).
    public var memoryDisclosure: MemoryDisclosure?

    // MARK: M8 — act mode (lane C)

    /// The card on screen in the Act state: an act conversation's head card
    /// (`ActConversationModel.head`) while there is a conversation, otherwise a
    /// bound chip's Review card once the values are written — `nil` before,
    /// while `actLine` says why there is none. Writing it edits the head card,
    /// and never puts another in its place (`ActConversationModel.replaceHead`).
    public var actCard: ActCardModel? {
        get { actConversation.map(\.head) ?? boundActCard }
        set {
            if actConversation != nil {
                if let newValue { actConversation?.replaceHead(newValue) }
            } else {
                boundActCard = newValue
            }
        }
    }

    /// A bound chip's Review card (decision 234's hidden chips).
    public internal(set) var boundActCard: ActCardModel?
    /// The act conversation in the Act state (the owner's block of 2026-11-12):
    /// its phase, steps, held cards and live line. `nil` for a bound chip's act.
    public internal(set) var actConversation: ActConversationModel?
    /// The Act state's one line while there is no card: the fields being
    /// written, or why the act stopped before they were.
    public var actLine: ActLine?
    /// What the act session said while there was no card yet, for the card
    /// when it comes (`ActBeforeCard`; the M8 review's COMMIT-1, CARD-4).
    public internal(set) var actBeforeCard = ActBeforeCard()
    /// Where an act writes, for What's sent's `Writes to` (`WhatsSent`).
    public var actDisclosure: ActDisclosure?
    /// The connections as discovery last listed them, and whether the Connect
    /// card is offered, for `ActRoute`'s footer hint. App writes them
    /// (`ActRoute.routable`).
    public var actConnections: ActRoute.Routable = .nothing
    /// The Connect card, or `Checking for Linear…` while discovery looks for
    /// the service (the owner's decision of 2026-11-17): in the Act state,
    /// with no conversation and no bound card.
    public internal(set) var connectCard: ActConnectCard?
    /// What a typed prompt would send, as counts and names: What's sent
    /// (⌘I) lists it (lanes A1, A2). On an error row it is the turn `Try
    /// again` sends (DESIGN §9.3), which a typed ⏎ does not — that one is
    /// `fieldManifest`.
    public var manifest: SendManifest?
    /// **On an error row, what the field's typed ⏎ sends** (the M10a seam
    /// review's finding): a first turn over the selection where no answer
    /// is retained, a follow-up below one while an engine holds the
    /// conversation — never the failed turn's retry, which `manifest`
    /// describes. Set by App with the retry (`Coordinator.discloseRetry`),
    /// after an engine's error. Emptied as every error row is shown, so none
    /// outlives its row; a row App sets no retry for — Apply's, a refusal's —
    /// keeps the field's turn in `manifest`, which is then read.
    public var fieldManifest: SendManifest?
    /// The screenshot, sent or not (lane D).
    public var attachment: AttachmentSummary?
    /// The conversation control (lane C).
    public var conversationControl: ConversationControlState?
    /// Whether the capture button is drawn: the permission flow and the
    /// route's model allow it (lane D's wiring).
    public var captureAvailable: Bool = false
    /// ` · ChatGPT`, appended to the sent-prompt row when the turn ran on an
    /// engine other than the selected one (DESIGN decision L18, lane A1).
    public var sentPromptEngineNote: String?
    /// Replaces `Thinking…` while a turn waits for the last answer on its
    /// engine (lane C).
    public var statusLineOverride: String?
    /// False for a recalled answer: there is no turn to repeat (L4).
    public var canRegenerate: Bool = true
    /// False for a recalled answer that did not finish: it can be read and
    /// copied, never applied (`SessionRules.mayApply`).
    public var resultIsApplicable: Bool = true
    /// The turn ended — stopped, or on its own — while the Stop control had
    /// focus, or a row of a list open over the turn did (What's sent). A ⏎
    /// that arrives then was meant for that, not for the answer that took
    /// its place, so the first one after the end writes nothing, sends
    /// nothing and runs no error action (`KeyMap`); the footer shows no ⏎
    /// until it has passed. Set by `finishTurn` and `showError`, cleared by
    /// the next key the router hears (`PopoverKeyRouter.handle`).
    public var endedUnderStop: Bool = false
    /// The conversation this session's turns went to was forgotten (DESIGN
    /// decision 99): nothing of its last turn may be sent again — ⌘R is not
    /// claimed, and an error row offers `Close` where it would repeat the
    /// turn — until the user begins a turn of their own
    /// (`lastTurnWasForgotten`, `SessionRules.replayable`).
    public private(set) var lastTurnForgotten: Bool = false

    /// The control focus returns to when the open list closes.
    private var listReturnFocus: FocusTarget?

    /// The streamed text. Deliberately **not** an observable property: the
    /// result lives in an `NSTextStorage` that receives appended deltas, because
    /// a re-rendered SwiftUI `Text` stutters on long output (PLAN §4.8).
    public let result: ResultTextStore

    /// The Review card's scroll view, for the keys (M8; `ActCardScroller`).
    public let actCardScroller = ActCardScroller()

    public var callbacks: PopoverCallbacks

    public init(result: ResultTextStore = ResultTextStore(), callbacks: PopoverCallbacks = PopoverCallbacks()) {
        self.result = result
        self.callbacks = callbacks
    }

    // MARK: Derived

    /// The result area exists in Streaming once text has arrived, in Result,
    /// and in an Error that carries a result — a failed or refused Applying,
    /// where the `Paste` action needs text the user can still see (DESIGN §4.2).
    ///
    /// Before the first delta there is no result area at all: the status line
    /// **is** the result area until then (DESIGN §6.5), so showing both would
    /// put `Thinking…` above an empty text view.
    public var hasResultArea: Bool {
        switch state {
        case .streaming, .error: result.hasText
        case .result: true
        // An act conversation's streamed answer, once Claude has said a word.
        case .act: actConversation != nil && result.hasText
        case .prompt, .engineMissing, .notice: false
        }
    }

    /// The chip row is hidden in Streaming, Result and Error, and omitted with
    /// its padding when there are no chips (DESIGN §6.5).
    public var showsChipRow: Bool { state == .prompt && !chips.isEmpty }

    /// The status line *is* the result area until the first delta.
    public var showsStatusLine: Bool { state == .streaming && !result.hasText }

    /// Where the capsule is drawn, or nil in the card and notice layouts
    /// (DESIGN §6.5). Under the context line until the first send, and below
    /// the answer from then on, so the user can keep talking (decision 61).
    public var capsulePlacement: CapsulePlacement? {
        switch state {
        case .prompt: .top
        case .streaming, .result, .error: .belowBody
        // The Review card owns the keyboard, and a bound act takes no follow-up
        // (M8): no field at all. An act conversation keeps its field below
        // everything until it has ended: a change, a reply, or a draft of one
        // while Claude works (the build spec §6).
        case .act: showsActField ? .belowBody : nil
        case .engineMissing, .notice: nil
        }
    }

    /// An act conversation's field is drawn until the conversation ends.
    var showsActField: Bool {
        guard state == .act, let actConversation else { return false }
        return actConversation.phase != .ended
    }

    public var showsCapsule: Bool { capsulePlacement != nil }

    /// True once the field sits below an answer and anything sent from it is a
    /// change to that answer: the follow-up placeholder (DESIGN §9.2). Not in
    /// an Error with no answer to change, where a send is a new turn.
    public var isFollowUpField: Bool {
        switch state {
        case .streaming, .result: true
        case .error: hasResultArea
        case .prompt, .engineMissing, .notice, .act: false
        }
    }

    /// The field holds something other than whitespace — the one fact ⏎ below
    /// an answer turns on (`KeyMap`, decision 61).
    public var fieldHasText: Bool {
        !promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The sent prompt as its one quiet line: runs of whitespace — a ⇧⏎
    /// newline included — become one space, so the row truncates at its tail
    /// rather than at the first line break. `nil` hides the row.
    public var sentPromptLine: String? {
        // An act's chip title stands where a sent prompt would (M8), though
        // the Act state has no capsule below it.
        guard capsulePlacement == .belowBody || state == .act, let sentPrompt else { return nil }
        let line = sentPrompt
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return line.isEmpty ? nil : line + (sentPromptEngineNote ?? "")
    }

    public var showsSentPromptRow: Bool { sentPromptLine != nil }

    /// The sent-prompt row's VoiceOver value: the prompt as it was sent,
    /// line breaks kept and never truncated (DESIGN §10) — where
    /// `sentPromptLine` folds it into the one line the row draws and runs
    /// the engine note into it. `nil` while the row is hidden.
    public var sentPromptAccessibilityValue: String? {
        guard showsSentPromptRow else { return nil }
        return sentPrompt
    }

    /// The row's VoiceOver hint: `Sent to ChatGPT` when the turn ran on an
    /// engine other than the selected one — the ` · ChatGPT` the row draws
    /// after the prompt (decision L18), said apart from it. `nil` otherwise.
    public var sentPromptAccessibilityHint: String? {
        guard showsSentPromptRow else { return nil }
        return Copy.AXLabel.sentPromptHint(engineNote: sentPromptEngineNote)
    }

    /// Everything the key table and the footer read, as one value.
    public var keyContext: KeyContext {
        KeyContext(
            state: state, mode: mode, focus: focus,
            insertAvailable: insertAvailable,
            hasResultArea: hasResultArea,
            fieldHasText: fieldHasText,
            fieldHasSelection: fieldHasSelection,
            hasUnsentAttachment: hasUnsentAttachment,
            destination: destination,
            canRegenerate: canRegenerate,
            resultIsApplicable: resultIsApplicable,
            endedUnderStop: endedUnderStop,
            list: showsList ? list : nil,
            history: showsHistory ? history : nil,
            chips: chips,
            conversationControl: conversationControl,
            errorButtonTitle: error?.actionTitle,
            memoryCard: state == .result ? memoryCard?.phase : nil,
            rememberOffer: rememberOffer,
            actCard: state == .act ? actCardStatusForKeys : nil,
            actCommitLabel: actCard?.commitLabel,
            actRestartSends: actCard?.restartSends ?? false,
            actFieldCount: actCard?.editableFieldIndices.count ?? 0,
            actPhase: state == .act ? actConversation?.phase : nil,
            actButtons: state == .act ? actCardButtons : [],
            actScopeNote: actScopeNote,
            actRoute: actRouteForFooter,
            connectCard: connectCardOnScreen,
            hasMemoryIcon: showsMemoryIcon,
            hasWhatsSent: manifest != nil,
            icons: icons,
            screenshotEnlarged: enlargedScreenshot != nil
        ).withAct(routeEngine: actConnections.engine,
                  cardWithheld: state == .act && actConversation != nil && actCard?.withheld != nil)
    }

    /// The Connect card, while the Act state draws it.
    public var connectCardOnScreen: ActConnectCard? {
        state == .act ? connectCard : nil
    }

    /// The head card's buttons the keyboard can reach, in their order: Cancel,
    /// Always allow where offered, Approve — while it is Ready.
    var actCardButtons: [ActCardButton] {
        guard actConversation != nil, let card = actCard, card.style == .typed, card.status == .ready else { return [] }
        // A withheld step: Cancel alone (acting with ChatGPT, M4).
        guard card.withheld == nil else { return [.cancel] }
        return card.alwaysAllowOffered ? [.cancel, .alwaysAllow, .approve] : [.cancel, .approve]
    }

    /// While a conversation is idle, a reply that names a connection it was not
    /// started with: the footer says what it has (the build spec §0.2).
    private var actScopeNote: String? {
        guard state == .act, let actConversation, actConversation.phase == .idle, fieldHasText else { return nil }
        let words = ActRoute.placeWords(ActRoute.tokens(of: promptText))
        let named = ActRoute.named(in: words, among: actConnections.connections).map(ActProposal.connectionName)
        guard named.contains(where: { !actConversation.connections.contains($0) }) else { return nil }
        return Copy.Act.Conversation.scopeOnly(actConversation.connections)
    }

    /// What the field's words would do, as the footer says it: Read and Edit
    /// only, where there is a selection for an act to take its words from, and
    /// not with a screenshot waiting, which an act would drop unseen (L22).
    private var actRouteForFooter: ActRoute.Outcome {
        guard state == .prompt, mode == .read || mode == .edit, !hasUnsentAttachment else { return .none }
        return ActRoute.decide(typed: promptText, connections: actConnections)
    }

    /// The flattened footer. `footerParts` is what the view draws; this is the
    /// same string, and is what DESIGN §11 step 8 diffs against §9.3.
    public var footerText: String? { Copy.footer(keyContext) }

    /// The footer as typed runs, so the key glyphs carry `type.key`
    /// (DESIGN §9.3).
    public var footerParts: [Copy.FooterPart]? { Copy.footerParts(keyContext) }

    /// What the keys do now, as VoiceOver says it — the footer on screen, in
    /// words (`Copy.spokenKeys`, DESIGN §10). The result area's help: read
    /// there, it names what ⏎ does from wherever the keyboard is, which is
    /// what the footer names.
    public var spokenKeys: String? { Copy.spokenKeys(keyContext) }

    /// The prompt field's VoiceOver hint: the mode (`Edit mode`, DESIGN
    /// §10), and once the field sits below an answer, what its keys do —
    /// focus is in the field after a turn (`finishTurn`), where an empty
    /// field's ⏎ applies the answer, and the footer that says so is hidden
    /// from VoiceOver. The field's own keys, whatever holds focus now: the
    /// hint is heard on the field, where typing goes.
    public var fieldAccessibilityHint: String {
        let modeName = Copy.modeName(mode)
        guard capsulePlacement == .belowBody else { return modeName }
        var context = keyContext
        context.focus = .field
        guard let keys = Copy.spokenKeys(context) else { return modeName }
        return modeName + ". " + keys
    }

    public var placeholder: String {
        if memoryCard?.holdsField == true { return Copy.Memory.cardPlaceholder }
        if state == .act, let actConversation {
            guard actConversation.head?.status == .ready else { return Copy.Act.Conversation.placeholderReply }
            return actConversation.head?.withheld == nil
                ? Copy.Act.Conversation.placeholderCard : Copy.Act.Conversation.placeholderWithheld
        }
        // The bare field's words (M10a; DESIGN §9.2): what the model &
        // effort list's first line names is what goes, so the field asks
        // only whether there is a selection to ask about.
        return Copy.Field.placeholder(hasSelection: (summary?.characterCount ?? 0) > 0,
                                      inConversation: isFollowUpField)
    }

    /// The skills control is drawn — and is a Tab stop — when a skill is
    /// on, or once any skill exists, where it says `No skills`.
    public var showsSkillsControl: Bool { !skillNames.isEmpty || voicesExist }

    /// What the skills control says: the one skill on, `{n} skills`, or `No
    /// skills` (M9 lane S; `Copy.Skills.controlTitle`).
    public var skillsControlTitle: String? {
        guard showsSkillsControl else { return nil }
        return Copy.Skills.controlTitle(skillNames) ?? Copy.Skills.none
    }

    /// A screenshot is attached and has not been sent (L22).
    public var hasUnsentAttachment: Bool { attachment?.isSent == false }

    /// The states that can take a screenshot: Prompt, Result and Error.
    private var takesScreenshots: Bool { state == .prompt || state == .result || state == .error }

    /// The capsule's capture button is drawn.
    public var showsCaptureButton: Bool { captureAvailable && takesScreenshots }

    /// The preview row above the capsule: an unsent screenshot, shown before
    /// it is sent, wherever it can be sent from (L1).
    public var showsPreviewRow: Bool { hasUnsentAttachment && takesScreenshots }

    /// The history section: Prompt, with rows (L21).
    public var showsHistory: Bool { state == .prompt && history?.rows.isEmpty == false }

    /// The open list is drawn: in every state of the field or the
    /// conversation — Prompt, Streaming, Result, Error and Act — never in
    /// the card or notice layouts. From M10a the lists open from the two
    /// icons and the memory icon, not the context line, so they no longer
    /// wait on one (the context line M10a's shell removed).
    public var showsList: Bool {
        guard list != nil else { return false }
        switch state {
        case .prompt, .streaming, .result, .error, .act: return true
        case .engineMissing, .notice: return false
        }
    }

    /// The open list takes the conversation's place (M10a lane P1): in the
    /// card — every state but Prompt, where it hangs below the bar on glass
    /// of its own — the conversation under it is not drawn and not heard
    /// (`PopoverView.cardAbove`). While it is up, nothing under it is
    /// applied, inserted or approved: ⏎ and ⌘⏎ away from its rows do nothing
    /// (`KeyMap`), a Review card under it is not on screen (`actCardSighting`,
    /// T24), and going back to the field closes it (`focusField`). The lane
    /// P1 review's F1.
    public var listCoversConversation: Bool { showsList && state != .prompt }

    /// The status line's words.
    public var statusLine: String { statusLineOverride ?? Copy.thinking }

    /// Whether activating the conversation control does anything now: not
    /// the unpin while a turn streams (`ConversationRules.mayActivate`), so
    /// it is drawn disabled then.
    public var conversationControlIsEnabled: Bool {
        conversationControl.map { ConversationRules.mayActivate($0.kind, in: state) } ?? false
    }

    /// Streaming's footer is the Stop control (decision 81) — except while a
    /// list is open over the turn, when the footer is the list's (`esc
    /// Close`, DESIGN §9.3) and Esc closes the list: a control reading `esc
    /// Close` that stopped the turn would be one more thing that does other
    /// than it says. Nor is it a Tab stop then (`focusOrder`).
    public var showsStopControl: Bool { state == .streaming && !showsList }

    public var focusOrder: [FocusTarget] {
        FocusRing.order(
            state: state,
            actFields: state == .act ? actCard?.editableFieldIndices ?? [] : [],
            actButtons: state == .act ? actCardButtons : [],
            connectButtons: connectCardOnScreen?.buttons ?? [],
            hasActField: showsActField,
            icons: icons,
            hasMemoryIcon: showsMemoryIcon,
            chipCount: chips.count,
            hasResultArea: hasResultArea,
            hasCaptureButton: showsCaptureButton,
            hasUnsentAttachment: showsPreviewRow,
            // No context line draws What's sent any more (M10a): ⌘I and the
            // model & effort list's last row open it.
            hasWhatsSent: false,
            // Pin in the card's corner, where the corner draws it enabled
            // (`PinCorner.state`, M10a lane P1): a stop below an answer, an
            // error and while a turn streams; never the Prompt picker, which
            // past conversations replaced.
            hasConversation: showsPinCorner,
            hasHistory: showsHistory,
            hasStopControl: showsStopControl,
            folds: actFoldIDs,
            hasSentScreenshot: sentScreenshotStop != nil,
            hasReportLink: showsReportLink
        )
    }

    /// The card's corner row is drawn (M10a lane P1): the two icons small
    /// below an answer or an error, and Pin wherever it shows.
    public var showsCornerRow: Bool {
        guard state == .streaming || state == .result || state == .error else { return false }
        return !icons.isEmpty || pinCorner != nil
    }

    /// The bar's footer (M10a lane P1, DESIGN decision 316): drawn under the
    /// bare bar only while the field's words would act — `⏎ Ask Claude with
    /// Linear`, or that the service is not connected — so what ⏎ will do with
    /// a connection is said before it is pressed, as the footer said it
    /// before M10a (THREAT-MODEL T37's disclosure, the build spec §8). An
    /// ordinary question needs no footer: its answer always comes into the
    /// popover first, and where it goes after is said under the answer.
    public var promptFooterParts: [Copy.FooterPart]? {
        guard state == .prompt, focus == .field, keyContext.actRoute != .none else { return nil }
        return footerParts
    }

    /// Claude is working on a turn: the edge light turns (decision 308) —
    /// the one moving indicator — while a turn streams and while an act
    /// conversation connects or works.
    public var claudeIsWorking: Bool {
        switch state {
        case .streaming: true
        case .act: actConversation.map { $0.phase == .connecting || $0.phase == .working } ?? (actLine != nil)
        case .prompt, .result, .error, .engineMissing, .notice: false
        }
    }

    /// The pointer has moved since the bar opened, past its settle (the
    /// plan's §1 step 2): the beads may come out. Set by the panel.
    public var pointerMoved = false

    /// The two icons are out beside the bar (`SpotlightBeads.areOut`).
    public var beadsOut: Bool {
        SpotlightBeads.areOut(state: state, pointerMoved: pointerMoved, fieldHasText: fieldHasText,
                              focus: focus, listKind: showsList ? list?.kind : nil)
    }

    /// What the card's corner shows for Pin (`PinCorner.state`) in a state
    /// that draws the corner — Streaming, Result and Error — or nil.
    public var pinCorner: PinCorner? {
        guard state == .streaming || state == .result || state == .error else { return nil }
        return PinCorner.state(conversationControl, in: state)
    }

    /// Pin is drawn and takes a press: a Tab stop (M10a lane P1). The busy
    /// pinned mark is drawn disabled, so the ring passes it by.
    var showsPinCorner: Bool { pinCorner?.isEnabled == true }

    /// The latest exchange's sent screenshot, where its thumbnail is a stop:
    /// below a finished answer or an error, and only one its manifest says
    /// went (`ConversationViewRules.sentScreenshot`).
    public var sentScreenshotStop: SentScreenshot? {
        guard state == .result || state == .error, let latest = exchanges.last else { return nil }
        return ConversationViewRules.sentScreenshot(of: latest, in: self)
    }

    /// The five chips ⌘1–⌘5 address, in display order. A longer list overflows
    /// into the row's horizontal scroll (DESIGN §5).
    public var keyedChips: [ChipItem] {
        Array(chips.prefix(Tokens.Metric.maxVisibleChips))
    }

    // MARK: Transitions — called by Coordinator, and by the demo harness

    /// A new popover session. Everything a previous session set is reset
    /// here — the slots of M5 included — so nothing of it can show in this
    /// one; the lanes then fill theirs (`Coordinator.presentPrompt`).
    ///
    /// - Parameters:
    ///   - destination: where ⏎ sends the answer; `nil` is the mode's own.
    ///   - skillNames: the skills on, by name and in order; `[]` for none.
    ///   - voicesExist: the skills control shows `No skills` with none on.
    ///   - attachment: a screenshot the invocation began with (the
    ///     capture-first path, L10).
    public func beginPrompt(
        mode: Mode,
        summary: SelectionSummary?,
        chips: [ChipItem],
        skillNames: [String],
        insertAvailable: Bool,
        notice: NoticeKind? = nil,
        destination: Destination? = nil,
        voicesExist: Bool = false,
        attachment: AttachmentSummary? = nil
    ) {
        state = .prompt
        self.mode = mode
        self.summary = summary
        self.chips = chips
        self.skillNames = skillNames
        self.insertAvailable = insertAvailable
        self.destination = destination ?? Destination.default(for: mode)
        self.voicesExist = voicesExist
        self.attachment = attachment
        noticeRow = notice
        // The beads wait for this popover's own pointer movement (M10a).
        pointerMoved = false
        clearField()
        sentPrompt = nil
        exchanges = []
        exchangeScreenshots = [:]
        enlargedScreenshot = nil
        nextTurnRepeats = false
        sentPromptEngineNote = nil
        statusLineOverride = nil
        error = nil
        isThinking = false
        listReturnFocus = nil
        list = nil
        history = nil
        manifest = nil
        fieldManifest = nil
        conversationControl = nil
        memoryControl = nil
        memoryCard = nil
        rememberOffer = .none
        memoryDisclosure = nil
        actConversation = nil
        boundActCard = nil
        actBeforeCard = ActBeforeCard()
        actLine = nil
        actDisclosure = nil
        connectCard = nil
        canRegenerate = true
        resultIsApplicable = true
        endedUnderStop = false
        lastTurnForgotten = false
        focus = .field
        opensUnannounced = true
        result.beginTurn()
    }

    /// A recalled answer, opened from the history (DESIGN decision L4): the
    /// Result state, with ⏎ applying it through this invocation's mode and
    /// nothing to regenerate. One that did not finish is view-only.
    public func beginRecalledResult(answer: String, sentPrompt: String, applicable: Bool) {
        state = .result
        self.sentPrompt = sentPrompt
        // A recalled answer is a conversation of its own, one exchange long.
        exchanges = [Exchange(id: (exchanges.last?.id ?? 0) + 1, prompt: sentPrompt, outcome: .complete,
                              isRecalled: true)]
        exchangeScreenshots = [:]
        enlargedScreenshot = nil
        sentPromptEngineNote = nil
        statusLineOverride = nil
        error = nil
        isThinking = false
        canRegenerate = false
        resultIsApplicable = applicable
        endedUnderStop = false
        lastTurnForgotten = false
        closeMemoryCard()
        closeList()
        result.beginTurn()
        result.append(answer)
        focus = .field
    }

    /// A whole conversation, opened from past conversations (M10a lane P2;
    /// the plan's §2 row: "the whole conversation, not just its last
    /// answer"): every turn an exchange, oldest first, the earlier ones
    /// read-only, the last one's answer in the result store as
    /// `beginRecalledResult` puts it — so ⏎, ⌘C and what may be applied are
    /// exactly a recalled answer's. Nothing is sent and nothing is pinned.
    public func beginRecalledConversation(_ turns: [RecalledTurn], applicable: Bool) {
        guard let last = turns.last else { return }
        beginRecalledResult(answer: last.answer, sentPrompt: last.prompt, applicable: applicable)
        exchanges = turns.enumerated().map { index, turn in
            let isLatest = index == turns.count - 1
            return Exchange(id: index + 1, prompt: turn.prompt, answer: isLatest ? "" : turn.answer,
                            outcome: turn.finished ? .complete : .failed, isRecalled: true)
        }
    }

    /// Prompt → Streaming (DESIGN §7.1): the chips go, the sent prompt takes
    /// the capsule's place as a quiet row, the status line appears under it,
    /// and the capsule moves below them as the follow-up field.
    ///
    /// Focus stays in the field, which is editable throughout: the user may
    /// write the next message while this one arrives (⏎ there is inert until
    /// the turn ends — `KeyMap`). The field is **not** emptied here. A send
    /// from the field empties it as the text leaves (`PopoverKeyRouter`); a
    /// turn that did not come from the field — ⌘R, `Try again`, an engine
    /// switch — leaves whatever the user is writing where it is.
    ///
    /// `engineNote` is the turn's ` · ChatGPT` (`sentPromptEngineNote`), set
    /// here with the row it belongs to rather than after the turn begins,
    /// where a later Streaming start would clear it (lane A1's seam request).
    ///
    /// `sends` is what the turn sends (`SendSummary` [Core] of its own
    /// manifest); without it, the manifest the turn was prepared with. It is
    /// what the exchange says went: its screenshots, small in its `YOU` line,
    /// and a continued conversation's replay, `n earlier left out` atop it.
    /// `screenshot` is the image the turn carries, for that thumbnail's
    /// pixels (M10a lane P2) — kept only where `sends` says a screenshot
    /// went, so nothing is drawn as sent that the manifest does not name.
    public func beginStreaming(sentPrompt: String, engineNote: String? = nil, sends: SendSummary? = nil,
                               screenshot: AttachmentSummary? = nil)
    {
        let sent = sends ?? manifest.map(SendSummary.of)
        // No card outlives the answer it was opened over (M9).
        closeMemoryCard()
        // The answer on screen becomes an earlier exchange, its text kept as
        // it finished; the new one is the latest, its answer the live store.
        // A repeat — ⌘R, `Try again`, the other engine — replaces the latest
        // exchange instead, as it replaced the answer before M10a.
        if nextTurnRepeats, !exchanges.isEmpty {
            let replaced = exchanges.removeLast()
            exchangeScreenshots[replaced.id] = nil
        } else {
            settleLatestExchange()
        }
        nextTurnRepeats = false
        let exchange = Exchange(id: (exchanges.last?.id ?? 0) + 1, prompt: sentPrompt, engineNote: engineNote,
                                screenshots: sent?.screenshots ?? [], earlier: sent?.continues)
        exchanges.append(exchange)
        if let screenshot, !exchange.screenshots.isEmpty {
            exchangeScreenshots[exchange.id] = AttachmentSummary(image: screenshot.image, isSent: true)
        }
        enlargedScreenshot = nil
        state = .streaming
        self.sentPrompt = sentPrompt
        sentPromptEngineNote = engineNote
        statusLineOverride = nil
        error = nil
        closeList()
        focus = .field
        isThinking = true
        canRegenerate = true
        resultIsApplicable = true
        endedUnderStop = false
        // A turn of the user's own: one asked after a Forget goes to a new
        // conversation, and is as repeatable as any other.
        lastTurnForgotten = false
        result.beginTurn()
    }

    /// One delta. `Coordinator` owns the stream; this is the only way text gets
    /// into the popover.
    public func appendDelta(_ delta: String) {
        if isThinking {
            isThinking = false
            // "First delta arrives → `Responding`, priority low" — one of the
            // six announcements DESIGN §10 allows, and the only signal a
            // VoiceOver user gets between send and `Result ready`.
            announce(Copy.Announcement.responding, priority: .low)
        }
        result.append(delta)
    }

    /// A turn that ended with text. A turn that ended **without** non-whitespace
    /// text goes to Error, not Result (DESIGN §4.2) — `Coordinator` makes that
    /// call and uses `showError(.engine(kind: .emptyResult, …))`.
    ///
    /// The follow-up field below the answer takes focus, caret blinking, so
    /// the user can simply keep typing (owner, 2026-10-04). ⏎ in it with
    /// nothing typed is still the mode's primary action (`KeyMap`), so
    /// "Return, Return" applies the answer exactly as it did when the result
    /// area held focus.
    ///
    /// Ending with focus on the Stop control, the next ⏎ was meant for it,
    /// so that ⏎ applies nothing (`endedUnderStop`).
    ///
    /// `next` is What's sent for the turn the field would send now — below
    /// an answer, while an engine holds the conversation, a follow-up's
    /// shape — so the list under a finished answer says what a typed turn
    /// sends next, as `manifest` promises, rather than describing the turn
    /// just sent until something else refreshes it (stage-3 review finding
    /// 2). `nil`, nothing to describe, keeps the sent turn's. Taken here, with
    /// the state it belongs to, so the App cannot finish a turn and forget it.
    public func finishTurn(disclosing next: SendManifest?) {
        finishTurn()
        if let next { manifest = next }
    }

    /// `finishTurn(disclosing:)` without a new disclosure: the demos' and the
    /// tests', which have no turn to describe.
    func finishTurn() {
        // A ⏎ meant for the Stop control — or for a row of a list open over
        // the turn — must not be the answer's write (decision 81).
        endedUnderStop = Self.keyWasMeantForAControl(focus)
        if var latest = exchanges.last, latest.outcome == .streaming {
            latest.outcome = .complete
            exchanges[exchanges.count - 1] = latest
        }
        state = .result
        isThinking = false
        statusLineOverride = nil
        // No list outlives the turn it was opened under, as none outlives
        // `beginStreaming`, `showError` or a recalled answer — least of all a
        // question, whose ⏎ would forget with focus already in the field
        // (the M5 review, finding 7).
        closeList()
        focus = .field
        announce(Copy.Announcement.resultReady)
    }

    /// Runs `begin` — which starts a repeat of the latest exchange: ⌘R, `Try
    /// again`, the other engine, `Send without screenshot` — so that the
    /// `beginStreaming` inside it takes that exchange's place rather than
    /// adding one. A repeat that never began leaves nothing behind.
    public func repeatingLatest(_ begin: () -> Void) {
        nextTurnRepeats = true
        begin()
        nextTurnRepeats = false
    }

    @ObservationIgnored private var nextTurnRepeats = false

    /// The latest exchange takes the answer as it stands — before the result
    /// store is emptied for the next turn — and how it ended.
    private func settleLatestExchange() {
        guard var latest = exchanges.last else { return }
        latest.answer = result.text
        if latest.outcome == .streaming { latest.outcome = state == .error ? .failed : .complete }
        exchanges[exchanges.count - 1] = latest
    }

    /// The exchange a key acts on: the latest (`ExchangeRules.actsOn`).
    public func exchangeActedOn(by action: PopoverKeyAction) -> Exchange? {
        guard let id = ExchangeRules.actsOn(action, in: exchanges) else { return nil }
        return exchanges.first { $0.id == id }
    }

    /// ␣ on a sent screenshot, or a click on it (M10a lane P2): drawn large,
    /// or small again. `exchange` nil is the key's: the latest exchange that
    /// carried one. A screenshot no exchange carried is never enlarged here.
    public func toggleEnlargedScreenshot(_ exchange: Exchange.ID? = nil) {
        let target = exchange ?? exchanges.last(where: { exchangeScreenshots[$0.id] != nil })?.id
        guard let target, exchangeScreenshots[target] != nil else {
            enlargedScreenshot = nil
            return
        }
        enlargedScreenshot = enlargedScreenshot == target ? nil : target
    }

    /// The two icons, where drawn (M10a): beside the bar in Prompt, in the
    /// card's corner below an answer or an error.
    public var icons: [PopoverIcon] {
        state == .prompt || state == .result || state == .error ? PopoverIcon.allCases : []
    }

    /// The manifest of what the field's ⏎ sends: `fieldManifest` on an
    /// error row that has one, where `manifest` is the retry's; `manifest`
    /// elsewhere.
    var fieldTurnManifest: SendManifest? {
        state == .error ? fieldManifest ?? manifest : manifest
    }

    /// What the field's ⏎ would send, as counts and names (`SendSummary`
    /// [Core]): what the popover says is sent.
    public var sendSummary: SendSummary? { fieldTurnManifest.map(SendSummary.of) }

    /// **What the popover says is sent** (M10a; no tag in the field, the
    /// owner's 2026-11-23 call): the model & effort list's first line, the
    /// memory icon's notes, the screenshots and a continued conversation's
    /// `n earlier left out` — all of what the field's ⏎ sends, named from the
    /// memory control (`SendDisclosure`). Where the field sends: Prompt, and
    /// below a finished answer or an error. Nil while a turn streams, in the
    /// Act state, and in the card and notice layouts.
    public var sendDisclosure: SendDisclosure? {
        guard state == .prompt || state == .result || state == .error, let summary = sendSummary else { return nil }
        return SendDisclosure.of(summary, memoryNotes: memoryControl?.notes ?? [])
    }

    /// The memory icon is drawn, at the field's right end: a note goes along
    /// with what the field's ⏎ sends, typing or not (T33).
    public var showsMemoryIcon: Bool { sendDisclosure?.showsMemoryIcon ?? false }

    /// The quiet line atop a continued conversation: `2 earlier left out`.
    /// Once a turn has replayed earlier ones, what the latest such exchange
    /// replayed (`Exchange.earlier`) — the first exchange of a picked
    /// conversation, or a reply to one opened whole from past conversations
    /// (M10a integration, DESIGN decision 311); before any has, what the
    /// field's ⏎ would replay (`sendDisclosure`, where the field sends).
    public var earlierLeftOutLine: String? {
        if let replayed = exchanges.last(where: { $0.earlier != nil }) {
            return replayed.earlier.flatMap(Copy.PastConversations.earlierLeftOut)
        }
        return sendDisclosure?.earlierLeftOut
    }

    /// ⌘−, ⌘+, ⌘0 (M10a): one step of `TextScale`, said to VoiceOver
    /// (`Copy.Appearance.sizeAnnouncement`). Returns the new size, for App to
    /// keep (`PreferenceStore.setTextScale` [Core]); the same size at an end
    /// is said again, so a press is never silent.
    @discardableResult
    public func changeTextScale(_ change: TextScaleChange) -> TextScale {
        switch change {
        case .larger: textScale = textScale.larger
        case .smaller: textScale = textScale.smaller
        case .standard: textScale = .standard
        }
        announce(Copy.Appearance.sizeAnnouncement(textScale))
        return textScale
    }

    /// Focus on Stop, or on a row of an open list, as a turn ends: the next
    /// ⏎ was meant for that, never for the answer or the error's action.
    private static func keyWasMeantForAControl(_ focus: FocusTarget) -> Bool {
        focus == .stopButton || isListRow(focus)
    }

    /// The error row and its one button. Focus goes to the button **only**
    /// when nothing was being typed (decision 62).
    ///
    /// The field keeps focus when the error ends a turn — the user may be
    /// writing the next message while it streams (decision 61), and a turn can
    /// sit at `Thinking…` for the whole 20 s timeout — and whenever the field
    /// held focus or text as the error arrived. Taken to the button, the next
    /// ␣ meant for the draft ran the button: `Try again` spent a turn, and
    /// `Connect` or `Open setup` closed the popover with the draft in it. Kept
    /// in the field nothing is lost: an empty field's ⏎ is the button's action
    /// (DESIGN §4.3) and the footer says so, ⏎ with text sends it, ⇧⇥ reaches
    /// the button, and VoiceOver hears the sentence either way. PLAN §4.10's
    /// rule — nothing acts without the key that means it — is the reason.
    public func showError(_ situation: ErrorSituation) {
        // A row's typed turn is its own (`fieldManifest`): App sets it after
        // an engine's error, with the retry.
        fieldManifest = nil
        let userWasTyping = state == .streaming || focus == .field || fieldHasText
        // The answer a Forget stopped arrives as an error after the Forget:
        // its row repeats nothing of the forgotten turn.
        let row = Copy.error(situation)
        error = lastTurnForgotten ? row.forgettingTurn() : row
        if var latest = exchanges.last, latest.outcome == .streaming {
            latest.outcome = .failed
            exchanges[exchanges.count - 1] = latest
        }
        state = .error
        isThinking = false
        statusLineOverride = nil
        // A turn stopped from the Stop control before anything arrived — or
        // ended with a list's row focused: the next ⏎ was meant for that,
        // not for `Try again`.
        endedUnderStop = Self.keyWasMeantForAControl(focus)
        closeList()
        focus = userWasTyping ? .field : .button
        if let sentence = error?.sentence { announce(sentence) }
    }

    /// The conversation this session's turns went to was forgotten — unpin,
    /// Forget, `Forget recent answers` (DESIGN decision 99). The popover
    /// stays, its answer with it, but nothing of the turn is sent again: ⌘R
    /// is not claimed or named, an error row already showing offers `Close`
    /// in place of a repeat, and so does the one the stopped answer brings
    /// afterwards (`showError`). `Coordinator` [App] drops its last turn too.
    public func lastTurnWasForgotten() {
        lastTurnForgotten = true
        canRegenerate = false
        if let error { self.error = error.forgettingTurn() }
    }

    /// Throws away what the turn streamed: the text leaves the result area at
    /// once (`ResultTextStore.beginTurn`), so the Error that follows carries
    /// no result — nothing to apply, copy or ask a change to, and a typed ⏎
    /// is a new turn (`isFollowUpField`). For a turn that was refused
    /// (`SessionRules.discardsStreamedText`); call it before `showError`.
    public func discardResult() {
        result.beginTurn()
    }

    /// The card layout: one sentence, one button, no field and no chips.
    public func showEngineMissing() {
        state = .engineMissing
        error = ErrorPresentation(
            sentence: Copy.engineMissingSentence,
            actionTitle: Copy.engineMissingButton,
            action: .openSetup
        )
        summary = nil
        noticeRow = nil
        chips = []
        focus = .button
    }

    /// The notice surface: one row, no input, no footer, gone after
    /// `motion.noticeAutoDismiss`.
    public func showNotice(_ kind: NoticeKind) {
        state = .notice
        noticeRow = kind
        summary = nil
        chips = []
        error = nil
        listReturnFocus = nil
        list = nil
        history = nil
        attachment = nil
        announce(Copy.noticeAnnouncement(kind))
    }

    /// Focus is in the prompt field. Nothing else changes but a list over the
    /// conversation (below): the field is always editable and keeps what was
    /// typed in it — Tab to the answer and back does not cost a draft. (Until decision 61 this emptied the field, which
    /// then stood in for the sent prompt.)
    ///
    /// Only assigns when focus is elsewhere, because the field reports itself
    /// becoming first responder, and `updateNSView` makes it first responder
    /// when focus already says so: an unconditional write there is a model
    /// mutation in the middle of a view update.
    ///
    /// Back in the field from a list that took the conversation's place
    /// (`listCoversConversation`) — a click in it, a letter typed — the list
    /// closes first, so the answer or the card the field's keys act on is
    /// drawn again before any of them can (the lane P1 review's F1, F2). A
    /// list below the bar in Prompt covers nothing and stays.
    public func focusField() {
        guard focus != .field else { return }
        if listCoversConversation {
            listReturnFocus = nil
            list = nil
        }
        focus = .field
    }

    public func moveFocus(forward: Bool) {
        focus = FocusRing.next(from: focus, in: focusOrder, forward: forward)
        if case let .actField(index) = focus { actCardScroller.revealField(index) }
    }

    /// Empties the prompt field and what the field reports about itself, in
    /// one step, so the field's own reports while it re-lays out an empty
    /// string find nothing to change.
    func clearField() {
        promptText = ""
        fieldHasSelection = false
        fieldLineCount = 1
    }

    public func moveWithinGroup(forward: Bool) {
        // The context-line controls of the current ring.
        focus = FocusRing.withinGroup(
            from: focus, forward: forward,
            chipCount: chips.count,
            icons: icons,
            // The context line's controls went with it (M10a): ←/→ moves
            // between the two icons, and the chips the popover no longer
            // offers.
            hasSkills: false
        )
    }

    // MARK: In-panel lists (M5)

    /// Opens `list` directly below the context line, replacing any list
    /// already open — one at a time — and puts the keyboard on its focused
    /// row. Focus goes back to the control that opened it when it closes.
    public func openList(_ list: PanelList) {
        if listReturnFocus == nil {
            listReturnFocus = Self.isListRow(focus) ? .field : focus
        }
        self.list = list
        if !list.rows.isEmpty { focus = .listRow(list.focusedIndex) }
    }

    /// Closes the open list; focus returns to the control that opened it,
    /// or to the field when that is no longer a stop.
    public func closeList() {
        let back = listReturnFocus
        listReturnFocus = nil
        guard list != nil else { return }
        list = nil
        if let back, back == .field || focusOrder.contains(back) {
            focus = back
        } else if Self.isListRow(focus) {
            focus = .field
        }
    }

    /// ↑/↓ in the open list.
    public func moveListFocus(forward: Bool) {
        guard var list else { return }
        list.moveFocus(forward: forward)
        self.list = list
        focus = .listRow(list.focusedIndex)
    }

    /// A click on a row of the open list puts the keyboard there too, so the
    /// pick the click makes is the row the list reports.
    public func focusListRow(_ index: Int) {
        guard var list, list.rows.indices.contains(index) else { return }
        list.focus(index: index)
        self.list = list
        focus = .listRow(index)
    }

    /// The same for a history row.
    public func focusHistoryRow(_ index: Int) {
        guard var history, history.rows.indices.contains(index) else { return }
        history.focus(index: index)
        self.history = history
        focus = .historyRow(index)
    }

    /// ↓ from an empty field: the first history row (L21).
    public func enterHistory() {
        guard showsHistory, var history else { return }
        history.focus(index: 0)
        self.history = history
        focus = .historyRow(0)
    }

    /// ↑/↓ in the history; ↑ from the first row is the field again.
    public func moveHistoryFocus(forward: Bool) {
        guard var history, case let .historyRow(index) = focus else { return }
        if !forward, index == 0 {
            focus = .field
            return
        }
        history.focus(index: index)
        history.moveFocus(forward: forward)
        self.history = history
        focus = .historyRow(history.focusedIndex)
    }

    static func isListRow(_ focus: FocusTarget) -> Bool {
        if case .listRow = focus { return true }
        return false
    }

    /// A list replaced or emptied by its lane must not leave the keyboard on
    /// a row that is gone.
    private func keepListFocusValid() {
        guard case let .listRow(index) = focus else { return }
        guard let list, !list.rows.isEmpty else {
            focus = listReturnFocus ?? .field
            listReturnFocus = nil
            return
        }
        if index != list.focusedIndex { focus = .listRow(list.focusedIndex) }
    }

    private func keepHistoryFocusValid() {
        guard case let .historyRow(index) = focus else { return }
        guard let history, !history.rows.isEmpty else {
            focus = .field
            return
        }
        if !history.rows.indices.contains(index) { focus = .historyRow(history.rows.count - 1) }
    }

    // MARK: VoiceOver

    /// "Popover opens — the context line, then the placeholder", at default
    /// priority (DESIGN §10): what was read and what the field asks for, said
    /// once as the popover comes up, below the field's own label that the
    /// focus move speaks. `Coordinator.presentPrompt` [App] calls it once the
    /// panel is on screen; a popover says it at most once, so no follow-up,
    /// recalled answer or second call says it again, and the card layout —
    /// one sentence and its focused button, no line and no field — never
    /// does.
    public func announceOpened() {
        guard opensUnannounced else { return }
        opensUnannounced = false
        guard state == .prompt else { return }
        // What goes, as the model & effort list's first line says it to
        // VoiceOver (M10a: no context line, no tag in the field).
        let line = sendDisclosure?.firstLineLabel
        announce(Copy.Announcement.opened(contextLine: line, placeholder: placeholder), priority: .medium)
    }

    /// `Replaced`, `Inserted` or `Copied` for the write that completed
    /// (`Copy.Announcement.applied`). The App says which write it was — a
    /// verified insertion's action, or `.copy` for the Copy branch and ⌘C —
    /// and never picks the word itself.
    public func announceApplied(_ write: PrimaryAction) {
        announce(Copy.Announcement.applied(write))
    }

    /// Set by `beginPrompt`, spent by `announceOpened`: the opening is said
    /// once per popover.
    @ObservationIgnored private var opensUnannounced = false

    /// DESIGN §10 allows exactly these announcements and nothing else.
    public func announce(_ message: String, priority: NSAccessibilityPriorityLevel = .high) {
        announcementSink(message, priority)
    }

    /// Where `announce` sends its words: VoiceOver. Replaced only by tests,
    /// which cannot hear an `announcementRequested` any other way — and a
    /// focus rule that moved the caret away from a sentence VoiceOver must
    /// still speak needs both halves checked (DESIGN §10, decision 62).
    @ObservationIgnored
    var announcementSink: @MainActor (String, NSAccessibilityPriorityLevel) -> Void = { message, priority in
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: priority.rawValue,
            ]
        )
    }
}
