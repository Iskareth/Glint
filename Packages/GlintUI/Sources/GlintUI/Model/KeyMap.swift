//  KeyMap.swift — the claimed keys of DESIGN §4.3, as a pure function.
//
//  "Glint consumes exactly these while its panel is key. Everything else reaches
//  the panel's text field, except in Streaming, where it is discarded."
//
//  The panel asks this table what a key means before it does anything, so the
//  key map is testable without a window — which matters, because the rules are
//  focus-dependent in four states, depend on what the prompt field holds in
//  two, and are deliberately *inert* for ⏎ while a turn is streaming.
//
//  The prompt field asks it too. ⏎, Esc and Tab reach the field's own
//  `doCommandBy` rather than the panel, so the field routes them back here
//  (`PopoverKeyRouter.handleFromField`) — one table, whichever way a key
//  arrives.
//
//  M5 adds every key the new surfaces claim, here and nowhere else: the
//  capture button and the screenshot's thumbnail, What's sent, the
//  conversation control, the in-panel lists and the history, the Stop
//  control, and `Done` on an answer that is only shown. The stage-2 lanes fill
//  those surfaces; none of them edits this table. Two rules carry the hard
//  rule "nothing is applied without the key that means it":
//
//    · **An unsent screenshot is something to send** (DESIGN decision L22).
//      With one, ⏎ in an empty field sends it — a follow-up in Result and
//      Error — and never applies the answer or runs the error's action, both
//      of which would end the session and drop the capture unseen. ⌘⏎ Insert
//      is not offered while one waits, for the same reason.
//    · **`show` writes nothing.** An answer whose action narrows ⏎ to `show`
//      gets `Done`: the popover closes and nothing is written.
//    · **A ⏎ meant for something else never writes.** ⏎ on the Stop control
//      is inert (␣ and a click press it), the first ⏎ after a turn ended
//      under Stop does nothing, ⏎ and ␣ on the screenshot's thumbnail do
//      nothing (⌫ removes it), and an unfinished recalled answer offers no
//      write at all. The footer names ⏎ exactly when it acts, and
//      `theFooterNamesWhatReturnDoes` holds the two to that across every
//      context.
//    · **A held key acts once** (M6b). The keyboard's repeats of ⏎, ⌘⏎, ⌘C
//      and ⌘R are claimed and inert in every state (`actsOncePerPress`), so a
//      ⏎ held from the send past the answer's end never applies it. Since
//      the M6b review, so is the repeat of **any** key whose action acts
//      (`PopoverKeyAction.repeatsWhileHeld`): a held ␣ on `Paste` pasted
//      again each time the panel came back, on `Pin` it pinned and then
//      asked to forget, and on `+ context` it flipped the setting once per
//      repeat. A repeat may move focus, scroll or type; it never acts.

import Foundation
import GlintCore

/// A key press, reduced to what the table switches on.
public struct KeyChord: Sendable, Equatable, Hashable {
    public enum Key: Sendable, Equatable, Hashable {
        case enterOrReturn
        case space
        case escape
        case tab
        /// ⌫, which removes a screenshot or asks to forget a row (M5).
        case delete
        /// ⌦.
        case forwardDelete
        case character(Character)
        case upArrow, downArrow, leftArrow, rightArrow
        case pageUp, pageDown, home, end
    }

    public let key: Key
    public let command: Bool
    public let shift: Bool

    public init(_ key: Key, command: Bool = false, shift: Bool = false) {
        self.key = key
        self.command = command
        self.shift = shift
    }
}

/// Where a scroll key sends the result area.
public enum ScrollCommand: Sendable, Equatable {
    case lineUp, lineDown, pageUp, pageDown, top, bottom
}

/// What the panel does with a claimed key. `nil` from the table means the key is
/// **not** claimed and reaches the prompt field.
public enum PopoverKeyAction: Sendable, Equatable {
    /// Send the field's text as a turn.
    case send
    /// Send the field's text as a follow-up to the current result.
    case sendFollowUp
    case runChip(Int)
    /// ⏎ or ␣ on whatever holds focus: a chip, the
    /// skills or memory control, or a button.
    case activateFocused
    /// The mode's primary action (DESIGN §5): Replace, Insert or Copy.
    case primaryAction
    /// ⏎ on an answer whose destination is `show`: close and write nothing.
    case done
    case insert
    /// ⌘C as the Copy branch (DESIGN §4.2): the result area's selection, or
    /// the whole current turn. `Coordinator` owns it.
    case copy
    /// ⌘C as ordinary text editing in the prompt field: always in Prompt, and
    /// wherever else the field holds a non-empty selection (DESIGN §4.3,
    /// decision 61). It goes down the responder chain, never to `Coordinator`.
    case copyField
    case regenerate
    case interrupt
    case close
    case newline
    case focusNext
    case focusPrevious
    /// ←/→ inside the chip row or the context-line controls.
    case moveWithinGroup(forward: Bool)
    case scroll(ScrollCommand)
    case runErrorAction
    /// Claimed and discarded (DESIGN §4.3): ⏎ and the keys that would
    /// apply, regenerate or run a chip mid-turn, which have nothing finished
    /// to act on, and the repeat of a held key whose press acts (M6b).
    /// Unclaimed, they would fall through to the field and beep — or, for ␣,
    /// type into it.
    case inert

    // MARK: M5

    /// The capture button: draw a screenshot (O1).
    case startCapture
    /// The unsent screenshot's thumbnail: remove it; focus goes to the field.
    case removeAttachment
    /// The context line's leading text: open What's sent (L18).
    case showWhatsSent
    /// The conversation control: the picker in Prompt, the pin toggle after
    /// the first send (L15).
    case openConversationControl
    /// ↑/↓ within the open list.
    case moveInList(forward: Bool)
    /// ⏎/␣ on an enabled list row.
    case pickListRow
    /// ⌫ on a deletable list row.
    case deleteListRow
    /// ⏎ on a row asking to confirm a removal.
    case confirmRow
    /// Esc on a row asking to confirm a removal: the row is kept.
    case cancelConfirmation
    /// Esc or ⌘. while a list is open; focus returns to the control that
    /// opened it.
    case closeList
    /// ↓ from an empty field in Prompt: the first history row.
    case enterHistory
    /// ↑/↓ within the history; ↑ from its first row is the field again.
    case moveInHistory(forward: Bool)
    case openHistoryRow
    case forgetHistoryRow

    // MARK: M9

    /// ⌘S on an answer: draft a memory of it (M9 lane M, PLAN §3.10). Claimed
    /// only in Result while the engine holds the conversation and the answer
    /// is not a recalled one (`KeyContext.rememberOffer`); with memory off it
    /// is still claimed, and answered with one sentence. It acts, so a held
    /// ⌘S drafts once (`repeatsWhileHeld`).
    case remember
    /// ⏎ on ⌘S's card while it holds the field: write the note.
    case saveMemory
    /// Esc on ⌘S's card: drop it — and stop the draft still on its way.
    case dropMemoryCard
    /// ⏎ on a refused draft's card: the same card, empty.
    case writeMemoryYourself

    // MARK: M8

    /// ⌘⏎ on the Review card: commit — in `ready` — or, in `expired`, start
    /// the act again with the card's values (`KeyMap.actAction`). App lets it
    /// through only for a key-down after the card turned Ready on screen,
    /// with no marked text (`ActRules.keyMayCommit` [Engines]).
    case commitAct
    /// ⏎ with words in the field while a conversation's card is Ready: the
    /// words are a change to that call — denied, and Claude revises. It never
    /// commits (the build spec §6).
    case actTypedChange
    /// `Always allow` on a conversation's card: this call, and its tool from
    /// now on.
    case alwaysAllowAct
    /// The card's Cancel: this call is declined, and the conversation goes on.
    case declineAct
    /// ⏎ with words in the field while a conversation is idle: the reply.
    case actFollowUp
    /// ⏎ or ␣ on a button of the Connect card (the owner's decision of
    /// 2026-11-17). The router lets it through only for a press made after the
    /// card was drawn (`ActConnectCard.mayPress`).
    case pressConnectCard(ActConnectButton)

    // MARK: M10a (the seam)

    /// ⌘−, ⌘+ (⌘= and ⌘⇧= too) and ⌘0: Glint's text size, one step, or
    /// back to 100 %. Matched by the **character**, so + is + on a layout
    /// where it is a key of its own (the owner's Swedish Pro). It acts —
    /// VoiceOver hears each change — so a held key changes it once.
    case textSize(TextScaleChange)
    /// ⏎, ␣ or a click on the memory icon: the list of the notes the first
    /// turn sends, where ⌫ on a row drops that note whatever the field holds
    /// (T33).
    case openMemoryNotes
    /// A sent screenshot in its exchange's line, larger — or small again
    /// (the plan's §2): ␣ or ⏎ on its thumbnail (`FocusTarget
    /// .sentScreenshot`, M10a lane P1), or a click.
    case enlargeScreenshot
    /// Esc while a sent screenshot is shown larger: it goes small again, and
    /// the popover stays (M10a lane P1; lane P2's question).
    case shrinkScreenshot
    /// ⏎ or ␣ on a decided act card's fold: it opens, or closes (M10a lane
    /// P1; lane C's question).
    case toggleFold(String)
    /// ⏎ or ␣ on one of the two icons: its in-panel list.
    case openIcon(PopoverIcon)
    /// ⏎ or ␣ on "Tell Glint's maker" (lane W, AL-5): the prefilled issue in
    /// the browser. Nothing is sent unless the user submits it there.
    case tellMaker

    /// Whether the keyboard's auto-repeat may do this again (the M6b review).
    /// A repeat may move focus, move in a list or the history, scroll, or
    /// type — the field's own newline — because doing those twice is what a
    /// held key is for. Everything else **acts**: it writes, sends, runs,
    /// copies, opens, asks, removes, toggles, stops or closes, and a press
    /// held down is still one press. `KeyMap` answers a repeat of an acting
    /// key with a claimed `.inert`, and the router spends the hold of a key
    /// whose press did one of these (`KeyHold`).
    ///
    /// A switch with no `default`, so a new action cannot be added without
    /// deciding this.
    public var repeatsWhileHeld: Bool {
        switch self {
        case .newline, .focusNext, .focusPrevious, .moveWithinGroup, .scroll,
             .moveInList, .enterHistory, .moveInHistory, .inert:
            true
        case .send, .sendFollowUp, .runChip, .activateFocused, .primaryAction, .done, .insert,
             .copy, .copyField, .regenerate, .interrupt, .close, .runErrorAction, .startCapture,
             .removeAttachment, .showWhatsSent, .openConversationControl, .pickListRow, .deleteListRow,
             .confirmRow, .cancelConfirmation, .closeList, .openHistoryRow, .forgetHistoryRow, .remember,
             .saveMemory, .dropMemoryCard, .writeMemoryYourself, .commitAct, .actTypedChange, .alwaysAllowAct,
             .declineAct, .actFollowUp, .pressConnectCard, .textSize, .openMemoryNotes, .enlargeScreenshot,
             .openIcon, .shrinkScreenshot, .toggleFold, .tellMaker:
            false
        }
    }
}

/// Everything the key table and the footer read about the popover. A value,
/// built by `SessionModel.keyContext`, so both are pure functions of it and
/// cannot disagree about what a key does.
public struct KeyContext: Sendable, Equatable {
    public var state: PopoverState
    public var mode: Mode
    public var focus: FocusTarget
    /// PLAN §3.3 — in Read mode `⌘⏎ Insert` exists only while the source app
    /// reports an editable focused element. Never in Ask.
    public var insertAvailable: Bool
    /// An Error keeps the result area only when the error carries a result
    /// (DESIGN §4.2), and the scroll keys follow it.
    public var hasResultArea: Bool
    /// The prompt field holds something other than whitespace. Below an
    /// answer, ⏎ in an **empty** field is the state's own action and ⏎ in a
    /// field with text sends it (decision 61).
    public var fieldHasText: Bool
    /// The prompt field holds a non-empty selection, so ⌘C there means the
    /// field's text rather than the answer.
    public var fieldHasSelection: Bool
    /// A screenshot is attached and not yet sent (DESIGN decision L22).
    public var hasUnsentAttachment: Bool
    /// What ⏎ does with the answer. `nil` is the mode's default.
    public var destination: Destination?
    /// False for a recalled answer: ⌘R is not claimed (DESIGN decision L4).
    public var canRegenerate: Bool
    /// False for a recalled answer that did not finish: it can be read and
    /// copied, never written into a document (DESIGN decision 65,
    /// `SessionRules.mayApply`), so neither ⏎ nor ⌘⏎ offers a write.
    public var resultIsApplicable: Bool
    /// The turn ended while the Stop control had focus (`SessionModel
    /// .endedUnderStop`): a ⏎ pressed then was meant for Stop, so the first
    /// one does not apply the answer or run the error's action.
    public var endedUnderStop: Bool
    /// The open in-panel list.
    public var list: PanelList?
    /// The history section, in Prompt.
    public var history: PanelList?
    /// The chips, so the footer can name a focused chip's destination and
    /// engine.
    public var chips: [ChipItem]
    public var conversationControl: ConversationControlState?
    /// The error row's button title, which an empty field's ⏎ runs.
    public var errorButtonTitle: String?
    /// An input method is composing in the field: marked text, which the
    /// field holds and `promptText` never does (`PromptFieldView`). Read
    /// from the field itself at the moment a key arrives
    /// (`PopoverPanelController.claimFromField`), never from the model, which
    /// cannot see a composition — so `fieldHasText` alone said "empty" while
    /// the first word was being composed, and ↓ meant for the candidates was
    /// taken into the history (the M5 review).
    public var fieldIsComposing: Bool
    /// ⌘S's card over Result, by phase (`MemoryCard`): while it is up it owns
    /// the keyboard (`memoryCardAction`). Nil with none.
    public var memoryCard: MemoryCard.Phase?
    /// What ⌘S does in Result (`RememberOffer`).
    public var rememberOffer: RememberOffer
    /// The Review card (M8), by status, in the Act state: it owns the
    /// keyboard (`KeyMap.actAction`) — ⌘⏎ commits only in `ready`, ⏎ never
    /// commits, Esc closes, which denies. Nil with no card, and outside Act.
    public var actCard: ActCardModel.Status?
    /// What ⌘⏎ does on the card, for the footer: `Create issue`.
    public var actCommitLabel: String?
    /// On an expired card, whether ⌘⏎ may send on the new Ready as well as
    /// start again (`ActCardModel.restartSends`), for the footer.
    public var actRestartSends: Bool
    /// How many model-filled fields the card has: Tab moves among them.
    public var actFieldCount: Int
    /// An act conversation's phase, in the Act state; nil for a bound chip's
    /// act and outside Act. Its field stays below everything until it ends.
    public var actPhase: ActConversationPhase?
    /// The head card's buttons in the Tab order, while it is Ready.
    public var actButtons: [ActCardButton]
    /// While idle, the reply names a connection the conversation does not
    /// have: what the footer says instead of `⏎ Reply`.
    public var actScopeNote: String?
    /// In Prompt, what the field's words would do (`ActRoute`), for the footer.
    public var actRoute: ActRoute.Outcome
    /// The engine an act the words route to would run on, for the footer's
    /// `Ask ChatGPT with Linear`.
    public var actRouteEngine: EngineID = .claude
    /// The head card's step has no approve path (`ActCardModel.withheld`): ⌘⏎
    /// is inert, and Approve and Always allow are neither drawn nor pressed
    /// (acting with ChatGPT, M4).
    public var actCardWithheld: Bool = false
    /// The Connect card, in the Act state (the owner's decision of
    /// 2026-11-17): it owns the keyboard (`KeyMap.connectCardAction`).
    public var connectCard: ActConnectCard?
    /// The memory icon is drawn: a note goes along with what the field's
    /// ⏎ sends (M10a; `SessionModel.showsMemoryIcon`).
    public var hasMemoryIcon: Bool
    /// A manifest exists, so ⌘I has a What's sent to open (M10a).
    public var hasWhatsSent: Bool
    /// The two icons, where drawn (M10a).
    public var icons: [PopoverIcon]
    /// A sent screenshot is shown larger under its `YOU` line, so Esc shows
    /// it small before it closes anything (M10a lane P1).
    public var screenshotEnlarged: Bool

    public init(
        state: PopoverState,
        mode: Mode,
        focus: FocusTarget,
        insertAvailable: Bool = false,
        hasResultArea: Bool = true,
        fieldHasText: Bool = false,
        fieldHasSelection: Bool = false,
        hasUnsentAttachment: Bool = false,
        destination: Destination? = nil,
        canRegenerate: Bool = true,
        resultIsApplicable: Bool = true,
        endedUnderStop: Bool = false,
        list: PanelList? = nil,
        history: PanelList? = nil,
        chips: [ChipItem] = [],
        conversationControl: ConversationControlState? = nil,
        errorButtonTitle: String? = nil,
        fieldIsComposing: Bool = false,
        memoryCard: MemoryCard.Phase? = nil,
        rememberOffer: RememberOffer = .none,
        actCard: ActCardModel.Status? = nil,
        actCommitLabel: String? = nil,
        actRestartSends: Bool = false,
        actFieldCount: Int = 0,
        actPhase: ActConversationPhase? = nil,
        actButtons: [ActCardButton] = [],
        actScopeNote: String? = nil,
        actRoute: ActRoute.Outcome = .none,
        connectCard: ActConnectCard? = nil,
        hasMemoryIcon: Bool = false,
        hasWhatsSent: Bool = false,
        icons: [PopoverIcon] = [],
        screenshotEnlarged: Bool = false
    ) {
        self.screenshotEnlarged = screenshotEnlarged
        self.hasMemoryIcon = hasMemoryIcon
        self.hasWhatsSent = hasWhatsSent
        self.icons = icons
        self.state = state
        self.mode = mode
        self.focus = focus
        self.insertAvailable = insertAvailable
        self.hasResultArea = hasResultArea
        self.fieldHasText = fieldHasText
        self.fieldHasSelection = fieldHasSelection
        self.hasUnsentAttachment = hasUnsentAttachment
        self.destination = destination
        self.canRegenerate = canRegenerate
        self.resultIsApplicable = resultIsApplicable
        self.endedUnderStop = endedUnderStop
        self.list = list
        self.history = history
        self.chips = chips
        self.conversationControl = conversationControl
        self.errorButtonTitle = errorButtonTitle
        self.fieldIsComposing = fieldIsComposing
        self.memoryCard = memoryCard
        self.rememberOffer = rememberOffer
        self.actCard = actCard
        self.actCommitLabel = actCommitLabel
        self.actRestartSends = actRestartSends
        self.actFieldCount = actFieldCount
        self.actPhase = actPhase
        self.actButtons = actButtons
        self.actScopeNote = actScopeNote
        self.actRoute = actRoute
        self.connectCard = connectCard
    }

    /// The same context, with what acting with ChatGPT added (§6): the
    /// engine an act would run on, and whether the head card is withheld.
    public func withAct(routeEngine: EngineID, cardWithheld: Bool) -> KeyContext {
        var context = self
        context.actRouteEngine = routeEngine
        context.actCardWithheld = cardWithheld
        return context
    }

    /// Where ⏎ sends the answer: the destination, or the mode's own.
    public var resolvedDestination: Destination { destination ?? Destination.default(for: mode) }

    /// The list row the keyboard is on, when focus is on one.
    var focusedListRow: PanelRow? {
        guard case let .listRow(index) = focus, let list, list.rows.indices.contains(index) else { return nil }
        return list.rows[index]
    }

    /// The history row the keyboard is on, when focus is on one.
    var focusedHistoryRow: PanelRow? {
        guard case let .historyRow(index) = focus, let history, history.rows.indices.contains(index)
        else { return nil }
        return history.rows[index]
    }

    /// The history can be entered: Prompt, with rows to enter.
    var historyIsShown: Bool { state == .prompt && history?.rows.isEmpty == false }

    /// The open list takes the conversation's place: in the card, every
    /// state but Prompt (`SessionModel.listCoversConversation`). `list` is
    /// only ever set where a list is drawn.
    var listCoversConversation: Bool {
        list != nil && state != .prompt && state != .notice && state != .engineMissing
    }

    /// ⌘⏎ Insert is offered (PLAN §3.3), the destination does not forbid it
    /// (`show` writes nothing), no unsent screenshot would be dropped by it,
    /// and the answer may be written at all (an unfinished recalled one may
    /// not).
    var insertIsOffered: Bool {
        KeyMap.insertOffered(mode: mode, insertAvailable: insertAvailable)
            && resolvedDestination != .show && !hasUnsentAttachment && resultIsApplicable
    }

    /// What ⏎ does with a finished answer when nothing is typed and no
    /// screenshot waits: `Done` for an answer that is only shown, otherwise
    /// the destination's write — or nothing, for the first ⏎ after a turn
    /// ended under the Stop control, and for a recalled answer that did not
    /// finish where the write would go into a document (it can still be
    /// copied). The footer names ⏎ from this same value.
    var answerReturnAction: PopoverKeyAction {
        if endedUnderStop { return .inert }
        switch resolvedDestination {
        case .show: return .done
        case .copy: return .primaryAction
        case .replace, .insert: return resultIsApplicable ? .primaryAction : .inert
        }
    }
}

public enum KeyMap {
    /// The whole of DESIGN §4.3, in table order — M4's arguments, for the
    /// callers and tests that have nothing of M5 to say.
    public static func action(
        for chord: KeyChord,
        state: PopoverState,
        mode: Mode,
        focus: FocusTarget,
        insertAvailable: Bool = false,
        hasResultArea: Bool = true,
        fieldHasText: Bool = false,
        fieldHasSelection: Bool = false,
        hasUnsentAttachment: Bool = false
    ) -> PopoverKeyAction? {
        action(for: chord, in: KeyContext(
            state: state, mode: mode, focus: focus, insertAvailable: insertAvailable,
            hasResultArea: hasResultArea, fieldHasText: fieldHasText,
            fieldHasSelection: fieldHasSelection, hasUnsentAttachment: hasUnsentAttachment
        ))
    }

    /// The whole of DESIGN §4.3, M5's rows included.
    ///
    /// `isRepeat` is the keyboard's auto-repeat of a key held down
    /// (`NSEvent.isARepeat`), carried beside the chord rather than in it: a
    /// chord is compared whole, and a held ↓ must still be `KeyChord(.downArrow)`.
    ///
    /// A repeat is the press's own answer when that moves or types
    /// (`PopoverKeyAction.repeatsWhileHeld`) and a **claimed** `.inert` when
    /// it acts — claimed, because an unclaimed ␣ on a control is redirected
    /// into the field and would type a space per repeat
    /// (`PopoverPanelController.redirectToField`). A key the press leaves
    /// unclaimed stays unclaimed, so a held ␣ in the field types spaces —
    /// except ⏎, ⌘⏎, ⌘C and ⌘R, claimed in every state (`actsOncePerPress`).
    ///
    /// A repeat of a press that acted never gets here: the panel drops it
    /// first, wherever focus went (`KeyHold`). This answers the rest — a
    /// repeat whose press did not act, or was never seen, held into a place
    /// where pressing would act.
    public static func action(
        for chord: KeyChord,
        in context: KeyContext,
        isRepeat: Bool = false
    ) -> PopoverKeyAction? {
        guard isRepeat else { return pressAction(for: chord, in: context) }
        if actsOncePerPress(chord) { return .inert }
        guard let action = pressAction(for: chord, in: context) else { return nil }
        return action.repeatsWhileHeld ? action : .inert
    }

    /// What a key pressed once means: the whole table.
    private static func pressAction(for chord: KeyChord, in context: KeyContext) -> PopoverKeyAction? {
        // Esc and ⌘. are claimed in every state that has a panel.
        if chord.key == .escape || (chord.command && chord.key == .character(".")) {
            return escapeAction(context)
        }

        switch context.state {
        case .notice:
            // The panel does not become key; if it somehow is, Esc (above)
            // dismisses and nothing else is claimed.
            return nil
        case .engineMissing:
            // Card layout: one button, ⏎ runs it.
            if chord.key == .enterOrReturn || chord.key == .space { return .activateFocused }
            return nil
        default:
            break
        }

        // Glint's text size, in every state with a panel (M10a): it changes
        // how the popover reads, never what it does.
        if chord.command, let change = textSizeChange(chord) { return .textSize(change) }

        // ⌘S's card owns the keyboard while it is up (M9 lane M).
        if context.state == .result, let card = context.memoryCard {
            return memoryCardAction(chord, card: card, context: context)
        }

        // ⌘I opens What's sent (M10a), from the field or anywhere else — the
        // model & effort list's last row does the same. Claimed with none to
        // open, so the field does not beep at it.
        if chord.command, !chord.shift, chord.key == .character("i") {
            return context.hasWhatsSent ? .showWhatsSent : .inert
        }

        // An icon and the memory icon have their own keys (M10a); a ⌘ chord
        // there still means what it means in the state.
        if !chord.command, context.state == .prompt || context.state == .result || context.state == .error {
            if case let .icon(icon) = context.focus { return iconAction(chord, icon: icon) }
            if context.focus == .memoryIcon { return memoryIconAction(chord, context) }
        }

        // A fold's and a sent screenshot's keys (M10a lane P1): what the
        // stop is for, and nothing else — never the answer's write.
        if !chord.command, case let .fold(id) = context.focus {
            return context.state == .act ? foldAction(chord, id: id) : .inert
        }
        if !chord.command, context.focus == .reportLink {
            return context.state == .act ? reportLinkAction(chord) : .inert
        }
        if !chord.command, context.focus == .sentScreenshot {
            return context.state == .result || context.state == .error ? sentScreenshotAction(chord) : .inert
        }

        // A key on a Review card field outside the Act state — which no
        // ring offers — acts on nothing, and never on an answer (M8).
        if case .actField = context.focus, context.state != .act { return .inert }

        // A row of the open list or of the history has its own keys; a ⌘
        // chord there still means what it means in the state.
        if !chord.command {
            if let row = context.focusedListRow { return listRowAction(chord, row: row, context: context) }
            if context.historyIsShown, let row = context.focusedHistoryRow {
                return historyRowAction(chord, row: row)
            }
        }

        // A list opened in the card takes the conversation's place (M10a):
        // while it is up, nothing it covers is written, inserted, approved or
        // sent — ⌘⏎ and a ⏎ away from its rows are claimed and do nothing,
        // on a list row too, where a ⌘ chord means what it means in the state
        // (the lane P1 review's F1, K1). ⇧⏎ in the field is still its
        // newline; Esc closes the list first (`escapeAction`), and a click in
        // the field or a letter typed closes it (`SessionModel.focusField`).
        if context.listCoversConversation, chord.key == .enterOrReturn {
            return chord.shift && !chord.command && context.focus == .field ? .newline : .inert
        }
        // Nor is anything the list hides reached from beside its rows — the
        // keyboard left in the field, or on a stop under it (the M10a final
        // review's L1; decision 339): Tab and ⇧Tab close the list, as they
        // do on a row, so the ring walks only what is drawn, and every other
        // key the table is asked about on a hidden stop — ␣ on a card's
        // Cancel or Approve, an arrow on a fold — is claimed and does
        // nothing. The field keeps its typing. (`keepActFocusValid` keeps an
        // act's events from moving the keyboard off the list at all.)
        if context.listCoversConversation, !chord.command, context.focusedListRow == nil {
            if chord.key == .tab { return .closeList }
            if context.focus != .field { return .inert }
        }

        switch context.state {
        case .prompt:
            return promptAction(chord, context)
        case .streaming:
            return streamingAction(chord, context)
        case .result:
            return resultAction(chord, context)
        case .error:
            return errorAction(chord, context)
        case .act:
            return actAction(chord, context)
        case .notice, .engineMissing:
            return nil
        }
    }

    /// PLAN §3.3's rule for `⌘⏎ Insert`: Edit and Compose always; Read only
    /// while the source app reports an editable focused element; never in Ask,
    /// which is defined by having no editable focus. The key table and the
    /// footer (`Copy.footer`) both ask this, so the hint and the key cannot
    /// disagree.
    public static func insertOffered(mode: Mode, insertAvailable: Bool) -> Bool {
        switch mode {
        case .edit, .compose: true
        case .read: insertAvailable
        case .ask: false
        }
    }

    /// The keys that apply, send, copy or regenerate — ⏎, ⌘⏎ (⇧⌘⏎ too), ⌘C
    /// and ⌘R — act once per press, never on the keyboard's repeats (M6b). A
    /// ⏎ that sent a prompt and is still held when the answer finishes would
    /// otherwise come round again as Result's ⏎, Replace, on a press made for
    /// the send; a held ⌘⏎ would insert as often as the key repeats. Their
    /// repeats are a **claimed** `.inert` in every state, never `nil`, even
    /// where the press is unclaimed: an unclaimed ⏎ in the field types a
    /// newline, and a held one would type a stream of them. ⇧⏎ is the
    /// field's newline and repeats as one. Every other key's repeat is
    /// decided by what the press does (`PopoverKeyAction.repeatsWhileHeld`).
    private static func actsOncePerPress(_ chord: KeyChord) -> Bool {
        switch chord.key {
        case .enterOrReturn: chord.command || !chord.shift
        case .character("c"), .character("r"): chord.command
        default: false
        }
    }

    /// Esc and ⌘.: a row's question is answered "keep" first, an open list
    /// closes next — in Streaming too, where What's sent can be open over
    /// the turn being sent (DESIGN §9.3) — and only then Stop in Streaming,
    /// or the popover. Stop came first until the M5 review (finding 7): Esc
    /// on a list opened mid-turn stopped the turn and left the list open,
    /// under a footer that said `esc Stop`.
    private static func escapeAction(_ context: KeyContext) -> PopoverKeyAction {
        // ⌘S's card goes first: the answer under it stays (M9 lane M).
        if context.state == .result, context.memoryCard != nil { return .dropMemoryCard }
        if context.focusedListRow?.pendingConfirmation != nil { return .cancelConfirmation }
        if context.historyIsShown, context.focusedHistoryRow?.pendingConfirmation != nil {
            return .cancelConfirmation
        }
        if context.list != nil, context.state != .notice, context.state != .engineMissing { return .closeList }
        // A sent screenshot shown larger goes small first (M10a lane P1):
        // Esc on what the user just opened shuts that, not the popover, and
        // never the turn under it.
        if context.screenshotEnlarged, [.streaming, .result, .error].contains(context.state) {
            return .shrinkScreenshot
        }
        if context.state == .streaming { return .interrupt }
        return .close
    }

    /// ⌘−, ⌘+ and ⌘0, by the character the key types — `+` on a layout
    /// where it is its own key, `=` (with or without ⇧) where + is ⇧=, `-`
    /// for smaller and `0` for the default (M10a). ⌘0 was nothing before:
    /// ⌘1–⌘5 ran chips and stopped at 5.
    static func textSizeChange(_ chord: KeyChord) -> TextScaleChange? {
        guard chord.command, case let .character(character) = chord.key else { return nil }
        switch character {
        case "+", "=": return .larger
        case "-": return .smaller
        case "0": return chord.shift ? nil : .standard
        default: return nil
        }
    }

    /// An icon's keys (M10a): ⏎ and ␣ open its list; ←/→ move between the
    /// two; Tab follows the ring; typing goes to the field.
    private static func iconAction(_ chord: KeyChord, icon: PopoverIcon) -> PopoverKeyAction? {
        switch chord.key {
        case .enterOrReturn, .space:
            return chord.shift ? .inert : .openIcon(icon)
        case .leftArrow:
            return .moveWithinGroup(forward: false)
        case .rightArrow:
            return .moveWithinGroup(forward: true)
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .delete, .forwardDelete, .upArrow, .downArrow, .pageUp, .pageDown, .home, .end:
            return .inert
        case .character, .escape:
            return nil
        }
    }

    /// A fold's keys (M10a lane P1): ⏎ and ␣ open or close it; Tab follows
    /// the ring; typing goes to the field. Nothing on a fold commits,
    /// cancels or sends: it shows what a decided card held.
    private static func foldAction(_ chord: KeyChord, id: String) -> PopoverKeyAction? {
        switch chord.key {
        case .enterOrReturn, .space:
            return chord.shift ? .inert : .toggleFold(id)
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .delete, .forwardDelete, .leftArrow, .rightArrow, .upArrow, .downArrow, .pageUp, .pageDown, .home, .end:
            return .inert
        case .character, .escape:
            return nil
        }
    }

    /// "Tell Glint's maker"'s keys (lane W): ⏎ and ␣ open the report, Tab
    /// follows the ring, Esc and typing are the state's.
    private static func reportLinkAction(_ chord: KeyChord) -> PopoverKeyAction? {
        switch chord.key {
        case .enterOrReturn, .space:
            return chord.shift ? .inert : .tellMaker
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .delete, .forwardDelete, .leftArrow, .rightArrow, .upArrow, .downArrow, .pageUp, .pageDown, .home, .end:
            return .inert
        case .character, .escape:
            return nil
        }
    }

    /// A sent screenshot's keys (M10a lane P1): ␣ and ⏎ show it larger, or
    /// small again; Tab follows the ring; typing goes to the field. ⏎ here
    /// never applies the answer — the keyboard is on the picture.
    private static func sentScreenshotAction(_ chord: KeyChord) -> PopoverKeyAction? {
        switch chord.key {
        case .enterOrReturn, .space:
            return chord.shift ? .inert : .enlargeScreenshot
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .delete, .forwardDelete, .leftArrow, .rightArrow, .upArrow, .downArrow, .pageUp, .pageDown, .home, .end:
            return .inert
        case .character, .escape:
            return nil
        }
    }

    /// The memory icon's keys (M10a; T33): ⏎ and ␣ open its list of the
    /// notes, where ⌫ on a row drops one; Tab follows the ring; typing goes
    /// to the field. ⌫ on the icon itself drops nothing — a note is dropped
    /// by name, from its row.
    private static func memoryIconAction(_ chord: KeyChord, _ context: KeyContext) -> PopoverKeyAction? {
        switch chord.key {
        case .enterOrReturn, .space:
            return chord.shift || !context.hasMemoryIcon ? .inert : .openMemoryNotes
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .delete, .forwardDelete, .leftArrow, .rightArrow, .upArrow, .downArrow, .pageUp, .pageDown, .home, .end:
            return .inert
        case .character, .escape:
            return nil
        }
    }

    /// ⏎ and ␣ on a context-line or capsule control, in any state that draws
    /// it: what the control is for, and nothing else — never the answer's
    /// write.
    private static func controlAction(_ focus: FocusTarget) -> PopoverKeyAction? {
        switch focus {
        case .captureButton: .startCapture
        // ⌫ and ⌦ remove the screenshot (`deleteAction`); ⏎ and ␣ there
        // mean nothing, because everywhere else ⏎ sends or goes, and a
        // picture is not a button that says "Remove".
        case .attachment: .inert
        case .whatsSent: .showWhatsSent
        case .conversation: .openConversationControl
        case .skills, .memory, .button, .chip: .activateFocused
        // ␣ presses Stop; ⏎ there is Streaming's inert ⏎ (`streamingAction`).
        case .stopButton: .interrupt
        // The Review card's fields take their keys from the card's own rows
        // (`actAction`); an icon's and the memory icon's are their own (M10a).
        case .field, .result, .listRow, .historyRow, .actField, .memoryIcon, .icon, .fold, .sentScreenshot,
             .reportLink: nil
        // A card's button is pressed by ⏎ and ␣ (`actAction`), the Connect
        // card's too (`connectCardAction`).
        case .actButton, .connectButton: nil
        }
    }

    /// The context-line controls ←/→ moves among.
    private static func isContextControl(_ focus: FocusTarget) -> Bool {
        switch focus {
        case .skills, .memory, .whatsSent, .conversation: true
        default: false
        }
    }

    /// ⌫ and ⌦ remove an unsent screenshot whose thumbnail has focus.
    private static func deleteAction(_ chord: KeyChord, focus: FocusTarget) -> PopoverKeyAction? {
        guard chord.key == .delete || chord.key == .forwardDelete else { return nil }
        return focus == .attachment ? .removeAttachment : nil
    }

    /// An open list is the keyboard's while a row of it has focus: ↑/↓ move,
    /// ⏎/␣ choose an enabled row, ⌫ asks to remove a deletable one, Tab
    /// closes it. A row asking to confirm answers ⏎ only — ␣ and ⌫ there are
    /// swallowed so a stray key cannot forget anything. What's sent is a
    /// disclosure, not a choice: its rows pick nothing, as its footer
    /// (`esc Close`) says.
    private static func listRowAction(_ chord: KeyChord, row: PanelRow, context: KeyContext) -> PopoverKeyAction? {
        let confirming = row.pendingConfirmation != nil
        // The memories list is a choice by removal only: ⌫ drops a memory,
        // and there is nothing to pick (M9 lane M).
        let picks = row.isEnabled && context.list?.kind != .whatsSent && context.list?.kind != .memories
        switch chord.key {
        case .upArrow: return .moveInList(forward: false)
        case .downArrow: return .moveInList(forward: true)
        case .enterOrReturn:
            if chord.shift { return .inert }
            if confirming { return .confirmRow }
            return picks ? .pickListRow : .inert
        case .space:
            return !confirming && picks ? .pickListRow : .inert
        case .delete, .forwardDelete:
            return !confirming && row.isDeletable ? .deleteListRow : .inert
        case .tab:
            return .closeList
        case .leftArrow, .rightArrow, .pageUp, .pageDown, .home, .end:
            return .inert
        case .character, .escape:
            // A typed character reaches the field (`redirectToField`); Esc
            // never gets here.
            return nil
        }
    }

    /// The history's rows (DESIGN decision L21): ↑/↓ move, ↑ from the first
    /// row is the field again, ⏎ opens, ⌫ asks to forget. Tab follows the
    /// ring. A row asking to confirm answers ⏎ only. A disabled row — still
    /// `Finishing…`, or a pinned file that cannot be read (DESIGN decision
    /// L6) — opens nothing: ⏎ and ␣ there are claimed and do nothing, as the
    /// footer, which then names no ⏎, says (decision 82). ⌫ still forgets it.
    private static func historyRowAction(_ chord: KeyChord, row: PanelRow) -> PopoverKeyAction? {
        let confirming = row.pendingConfirmation != nil
        switch chord.key {
        case .upArrow: return .moveInHistory(forward: false)
        case .downArrow: return .moveInHistory(forward: true)
        case .enterOrReturn:
            if chord.shift { return .inert }
            if confirming { return .confirmRow }
            return row.isEnabled ? .openHistoryRow : .inert
        case .space:
            return !confirming && row.isEnabled ? .openHistoryRow : .inert
        case .delete, .forwardDelete:
            return !confirming && row.isDeletable ? .forgetHistoryRow : .inert
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .leftArrow, .rightArrow, .pageUp, .pageDown, .home, .end:
            return .inert
        case .character, .escape:
            return nil
        }
    }

    /// ⌘C once a prompt has been sent. The field's own copy when it holds a
    /// selection — the user selected their own words to copy them — and the
    /// Copy branch otherwise, which is what ⌘C has always meant beside an
    /// answer (DESIGN §4.3, decisions 53 and 61).
    private static func copyAction(focus: FocusTarget, fieldHasSelection: Bool) -> PopoverKeyAction {
        focus == .field && fieldHasSelection ? .copyField : .copy
    }

    private static func promptAction(_ chord: KeyChord, _ context: KeyContext) -> PopoverKeyAction? {
        let focus = context.focus
        // ⌘1–⌘5 ran the chips until M10a, which hides them (PLAN §3.4): they
        // are unclaimed now, and ⌘0 is the text size's.
        // In Prompt the field's text is the only text there is (DESIGN §4.3).
        if chord.command, chord.key == .character("c") { return focus == .field ? .copyField : .copy }

        switch chord.key {
        case .enterOrReturn:
            if chord.shift { return focus == .field ? .newline : nil }
            // ⌘⏎ sends too (DESIGN §4.3). An empty field with an unsent
            // screenshot sends the screenshot (L22): `send` already is that.
            switch focus {
            case .field, .result: return .send
            case let .chip(index): return .runChip(index)
            default: return controlAction(focus)
            }
        case .space:
            // Not claimed while the prompt field has focus — it types a space.
            return focus == .field ? nil : controlAction(focus)
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .leftArrow, .rightArrow:
            switch focus {
            case .chip: return .moveWithinGroup(forward: chord.key == .rightArrow)
            default:
                // Otherwise the field's own caret movement.
                return isContextControl(focus) ? .moveWithinGroup(forward: chord.key == .rightArrow) : nil
            }
        case .downArrow:
            // Only from an **empty** field: with text in it, ↓ is the caret's
            // own line movement (DESIGN decision L21). Nor while an input
            // method composes there — the field looks empty to the model, and
            // ↓ is how the input method steps through its candidates.
            guard focus == .field, !context.fieldHasText, !context.fieldIsComposing, context.historyIsShown
            else { return nil }
            return .enterHistory
        case .delete, .forwardDelete:
            return deleteAction(chord, focus: focus)
        default:
            return nil
        }
    }

    /// Streaming, with the follow-up field below the answer (decision 61). The
    /// field is editable — the user may write the next message while this one
    /// arrives — but **⏎ never sends mid-turn**, and nothing that applies,
    /// regenerates or runs a chip is live: those keys are inert rather than
    /// unclaimed, because unclaimed they fall through to a field that beeps.
    /// With the field focused the keys it needs for typing are its own; with
    /// the result area focused (Tab) the scroll keys scroll it. The Stop
    /// control and Pin take ␣, the key that presses a focused button; ⏎ on
    /// either is inert like every other ⏎ here, because the turn's end moves
    /// focus to the field, where a second ⏎ meant for Stop would be the
    /// answer's write (`SessionModel.endedUnderStop` covers a ⏎ that lands as the
    /// turn ends on its own).
    private static func streamingAction(_ chord: KeyChord, _ context: KeyContext) -> PopoverKeyAction? {
        let focus = context.focus
        let inField = focus == .field
        if chord.command {
            switch chord.key {
            case .character("c"): return copyAction(focus: focus, fieldHasSelection: context.fieldHasSelection)
            case .upArrow: return .scroll(.top)
            case .downArrow: return .scroll(.bottom)
            case .enterOrReturn, .character("r"): return .inert
            // ⌘A, ⌘X, ⌘V, ⌘Z belong to the field's own editing; away from it
            // there is nothing for them to act on.
            default: return inField ? nil : .inert
            }
        }
        switch chord.key {
        case .enterOrReturn:
            // ⇧⏎ is a newline the field types; ⏎ stays inert (DESIGN §4.3),
            // on the Stop control too.
            return chord.shift && inField ? .newline : .inert
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .space:
            if focus == .stopButton { return .interrupt }
            // Pin in the card's corner is a stop while a turn streams (M10a
            // lane P1): ␣ presses it, as a click does; ⏎ on it is Streaming's
            // inert ⏎, as on Stop (the lane P1 review's K3).
            if focus == .conversation { return controlAction(focus) }
            return inField ? nil : .scroll(.pageDown)
        case .upArrow: return inField ? nil : .scroll(.lineUp)
        case .downArrow: return inField ? nil : .scroll(.lineDown)
        case .pageUp: return inField ? nil : .scroll(.pageUp)
        case .pageDown: return inField ? nil : .scroll(.pageDown)
        case .home: return inField ? nil : .scroll(.top)
        case .end: return inField ? nil : .scroll(.bottom)
        case .leftArrow, .rightArrow, .delete, .forwardDelete: return inField ? nil : .inert
        case .character, .escape:
            // A typed character reaches the field from wherever focus is: the
            // field is no longer read-only (DESIGN §4.3). Esc never gets here.
            return nil
        }
    }

    private static func resultAction(_ chord: KeyChord, _ context: KeyContext) -> PopoverKeyAction? {
        let focus = context.focus
        if chord.command {
            switch chord.key {
            case .character("c"): return copyAction(focus: focus, fieldHasSelection: context.fieldHasSelection)
            // A recalled answer has nothing to regenerate from (L4), and a
            // screenshot waiting unsent is not in the turn ⌘R repeats — it
            // waits to be sent, as with ⌘⏎ (L22).
            case .character("r"): return context.canRegenerate && !context.hasUnsentAttachment ? .regenerate : nil
            // ⌘S remembers the answer — only while the engine holds its
            // conversation, never on a recalled answer (M9 lane M).
            case .character("s") where !chord.shift:
                return context.rememberOffer != .none && context.canRegenerate ? .remember : nil
            case .enterOrReturn:
                // Whatever the field holds: ⌘⏎ inserts the answer on screen,
                // so no draft below it changes what it does (PLAN §3.2) —
                // where an insertion is offered at all.
                return context.insertIsOffered ? .insert : nil
            case .upArrow: return .scroll(.top)
            case .downArrow: return .scroll(.bottom)
            default: return nil
            }
        }

        switch chord.key {
        case .enterOrReturn:
            if chord.shift { return focus == .field ? .newline : nil }
            switch focus {
            case .field, .result:
                // The field holds focus whenever a turn has finished
                // (decision 61), so ⏎ in it has to keep "select, ask, Return,
                // Return" working: nothing typed means the answer is wanted as
                // it is. Whitespace is nothing — a stray space must not turn
                // Replace into an empty send. An unsent screenshot is
                // something to send, and the answer is never applied over it
                // (L22) — but not by the first ⏎ after a turn ended under
                // Stop, which was meant for Stop and must not spend a turn
                // either (decision 81; the M5 review, finding 9).
                if focus == .field, context.fieldHasText { return .sendFollowUp }
                if context.hasUnsentAttachment {
                    // From the answer a draft goes with the screenshot.
                    return context.endedUnderStop && !context.fieldHasText ? .inert : .sendFollowUp
                }
                return context.answerReturnAction
            default:
                return controlAction(focus)
            }
        case .space:
            switch focus {
            case .result: return .scroll(.pageDown)
            case .field: return nil
            default: return controlAction(focus)
            }
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .leftArrow, .rightArrow:
            return isContextControl(focus) ? .moveWithinGroup(forward: chord.key == .rightArrow) : nil
        case .upArrow: return focus == .result ? .scroll(.lineUp) : nil
        case .downArrow: return focus == .result ? .scroll(.lineDown) : nil
        case .pageUp: return focus == .result ? .scroll(.pageUp) : nil
        case .pageDown: return focus == .result ? .scroll(.pageDown) : nil
        case .home: return focus == .result ? .scroll(.top) : nil
        case .end: return focus == .result ? .scroll(.bottom) : nil
        case .delete, .forwardDelete:
            return deleteAction(chord, focus: focus)
        case .character, .escape:
            return nil
        }
    }

    private static func errorAction(_ chord: KeyChord, _ context: KeyContext) -> PopoverKeyAction? {
        let focus = context.focus
        let hasResultArea = context.hasResultArea
        if chord.command {
            // Copying a selection out of the field is text editing; nothing
            // else is claimed — the error's one action is its button (§9.4).
            if chord.key == .character("c"), focus == .field, context.fieldHasSelection { return .copyField }
            return nil
        }
        switch chord.key {
        case .enterOrReturn:
            if chord.shift { return focus == .field ? .newline : nil }
            switch focus {
            // Pin in the card's corner (M10a lane P1): its own press, never
            // the error's action.
            case .captureButton, .attachment, .conversation:
                return controlAction(focus)
            case .field, .result:
                // An empty field's ⏎ is the one action the state offers — never
                // the mode's primary action, which after a refused Insert would
                // be a Replace of the very selection the user chose to keep.
                // Typed text, or an unsent screenshot (L22), is a change to a
                // retained answer, or a new turn where there is none — never
                // the error's action, which would drop the capture.
                // The first ⏎ after a turn ended under the Stop control was
                // meant for Stop — not for `Try again`, and not for a
                // screenshot waiting unsent either (finding 9). Words typed
                // since are a send.
                // A draft goes from the field, and from the answer with a
                // screenshot waiting.
                let draftGoes = context.fieldHasText && (focus == .field || context.hasUnsentAttachment)
                if context.endedUnderStop, !draftGoes { return .inert }
                guard draftGoes || context.hasUnsentAttachment else { return .runErrorAction }
                return hasResultArea ? .sendFollowUp : .send
            default:
                return .runErrorAction
            }
        case .space:
            switch focus {
            case .result: return hasResultArea ? .scroll(.pageDown) : nil
            case .button: return .activateFocused
            case .captureButton, .attachment, .conversation: return controlAction(focus)
            default: return nil
            }
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .upArrow, .downArrow, .pageUp, .pageDown, .home, .end:
            guard hasResultArea, focus == .result else { return nil }
            switch chord.key {
            case .upArrow: return .scroll(.lineUp)
            case .downArrow: return .scroll(.lineDown)
            case .pageUp: return .scroll(.pageUp)
            case .pageDown: return .scroll(.pageDown)
            case .home: return .scroll(.top)
            default: return .scroll(.bottom)
            }
        case .delete, .forwardDelete:
            return deleteAction(chord, focus: focus)
        default:
            return nil
        }
    }

    /// ⌘S's card, while it is up (M9 lane M; DESIGN decision 219). It owns
    /// the keyboard: Tab goes nowhere, nothing that applies, regenerates or
    /// remembers is live, and Esc drops it (`escapeAction`). While the field
    /// holds the card's text, ⏎ writes it, ⇧⏎ is the field's newline, and the
    /// field's editing keys are its own; a refused draft's ⏎ is "Write it
    /// yourself". Nothing here applies the answer.
    private static func memoryCardAction(_ chord: KeyChord, card: MemoryCard.Phase,
                                         context: KeyContext) -> PopoverKeyAction?
    {
        let editing = card == .editing && context.focus == .field
        if chord.command {
            switch chord.key {
            // Copying the field's own selection is text editing.
            case .character("c"): return context.fieldHasSelection && context.focus == .field ? .copyField : .inert
            // ⌘A, ⌘X, ⌘V, ⌘Z: the field's, while it holds the card.
            case .character("a"), .character("x"), .character("v"), .character("z"): return editing ? nil : .inert
            default: return .inert
            }
        }
        switch chord.key {
        case .enterOrReturn:
            if chord.shift { return editing ? .newline : .inert }
            switch card {
            case .editing: return .saveMemory
            case .refused: return .writeMemoryYourself
            case .drafting, .saving, .unavailable: return .inert
            }
        case .tab:
            return .inert
        case .space, .delete, .forwardDelete, .leftArrow, .rightArrow, .upArrow, .downArrow,
             .pageUp, .pageDown, .home, .end:
            return editing ? nil : .inert
        case .character:
            // Typing reaches the field — the card's text while editing; the
            // field's own draft otherwise, which the card sets aside.
            return nil
        case .escape:
            return .dropMemoryCard
        }
    }

    /// The Review card (M8; DESIGN decisions 190, 191), which owns the
    /// keyboard in the Act state. ⌘⏎ commits only while the card is
    /// `ready` — in `expired` it starts the act again — and is claimed and
    /// inert otherwise: dropped, never queued. ⏎ never commits: in a field
    /// it is the field's new line, on What's sent it opens it, anywhere else
    /// nothing. Tab moves among the model-filled fields. Page Up, Page Down,
    /// Home and End scroll the card, from a field too, which is as tall as
    /// its text and has nothing of its own to scroll, and away from a field so
    /// do ↑ and ↓: the keyboard alone reads everything ⌘⏎ is live for (the M8
    /// review's CR-3). A field's own editing keys are its own; away from a
    /// field, and in every ⌘ chord but the field's editing ones, nothing else
    /// acts — no chip, no ⌘R, no ⌘S, no answer written. Esc closes the
    /// popover, which denies (`escapeAction`).
    ///
    /// AN ACT CONVERSATION (the build spec §6; DESIGN decision 263) keeps the
    /// prompt field below everything until it ends, and ⏎ there means what the
    /// conversation stands at: with a card Ready, words are a change to its
    /// call; idle, words are the reply; working, ⏎ is inert and the field
    /// drafts. ⏎ with nothing typed never acts. ⌘⏎ approves only a Ready card;
    /// ⏎ and ␣ press a card's focused button. ⌘C copies a selection in a field,
    /// otherwise Claude's words. Esc ends the conversation.
    private static func actAction(_ chord: KeyChord, _ context: KeyContext) -> PopoverKeyAction? {
        if let card = context.connectCard { return connectCardAction(chord, card: card, focus: context.focus) }
        let conversation = context.actPhase != nil
        let inPromptField = conversation && context.focus == .field
        let inCardField: Bool = if case .actField = context.focus { true } else { false }
        let inField = inCardField || inPromptField
        // Once a conversation has ended nothing in it can be answered.
        let cardReady = context.actCard == .ready && context.actPhase != .ended
        if chord.command {
            switch chord.key {
            case .enterOrReturn:
                guard context.actPhase != .ended else { return .inert }
                // A withheld step has nothing to approve.
                guard !context.actCardWithheld else { return .inert }
                return context.actCard?.mayCommit == true ? .commitAct : .inert
            // Copy goes down the responder chain to the field, as the prompt
            // field's does; select all, cut, paste and undo are the field's.
            case .character("c"):
                if inField, !conversation || context.fieldHasSelection || inCardField { return .copyField }
                return conversation && context.hasResultArea ? .copy : .inert
            case .character("a"), .character("x"), .character("v"), .character("z"):
                return inField ? nil : .inert
            default:
                return .inert
            }
        }
        if case let .actButton(button) = context.focus, chord.key == .enterOrReturn || chord.key == .space {
            guard cardReady, context.actButtons.contains(button) else { return .inert }
            // On a withheld step only Cancel is drawn, and only Cancel presses.
            guard !context.actCardWithheld || button == .cancel else { return .inert }
            switch button {
            case .cancel: return .declineAct
            case .alwaysAllow: return .alwaysAllowAct
            case .approve: return .commitAct
            }
        }
        switch chord.key {
        case .enterOrReturn:
            if context.focus == .whatsSent { return .showWhatsSent }
            if inPromptField, !chord.shift {
                guard context.fieldHasText else { return .inert }
                if cardReady { return .actTypedChange }
                return context.actPhase == .idle ? .actFollowUp : .inert
            }
            return inField ? .newline : .inert
        case .space:
            if context.focus == .whatsSent { return .showWhatsSent }
            return inField ? nil : .inert
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .escape:
            return .close
        case .pageUp:
            return .scroll(.pageUp)
        case .pageDown:
            return .scroll(.pageDown)
        case .home:
            return .scroll(.top)
        case .end:
            return .scroll(.bottom)
        case .upArrow:
            return inField ? nil : .scroll(.lineUp)
        case .downArrow:
            return inField ? nil : .scroll(.lineDown)
        case .character:
            // A conversation's field takes typing from anywhere, as the
            // follow-up field does (`redirectToField`).
            return inField || conversation ? nil : .inert
        case .delete, .forwardDelete, .leftArrow, .rightArrow:
            return inField ? nil : .inert
        }
    }

    /// The Connect card (the owner's decision of 2026-11-17; DESIGN decision
    /// 294), which owns the keyboard while it is up: there is no field to type
    /// in and nothing to apply. ⏎ and ␣ press the focused button — only once
    /// it is shown, and the router lets the press through only if it came
    /// after the card was drawn (`ActConnectCard.mayPress`); a held key acts
    /// once (`actsOncePerPress`, `repeatsWhileHeld`). Tab, ⇧Tab, ← and → move
    /// between the two buttons. Every ⌘ chord, and every other key, is
    /// claimed and does nothing: no chip, no ⌘R, no ⌘S, no answer written.
    /// Esc closes the popover and ends the connect (`escapeAction`).
    private static func connectCardAction(_ chord: KeyChord, card: ActConnectCard,
                                          focus: FocusTarget) -> PopoverKeyAction?
    {
        guard !chord.command else { return .inert }
        switch chord.key {
        case .enterOrReturn, .space:
            guard !chord.shift, case let .connectButton(button) = focus, card.buttons.contains(button) else {
                return .inert
            }
            return .pressConnectCard(button)
        case .tab:
            return chord.shift ? .focusPrevious : .focusNext
        case .leftArrow:
            return card.buttons.isEmpty ? .inert : .focusPrevious
        case .rightArrow:
            return card.buttons.isEmpty ? .inert : .focusNext
        case .escape:
            return .close
        case .delete, .forwardDelete, .character, .upArrow, .downArrow, .pageUp, .pageDown, .home, .end:
            return .inert
        }
    }

    /// ⌘1–⌘5 address the first five chips in display order (DESIGN §5).
    static func chipIndex(for character: Character) -> Int? {
        guard let digit = character.wholeNumberValue, digit >= 1,
              digit <= Tokens.Metric.maxVisibleChips
        else { return nil }
        return digit - 1
    }
}

// MARK: - Focus order

/// Tab order (DESIGN §10, decision 61), from M10a's seam (DESIGN decision
/// 305): **the field, then the two icons** — Tab from the field brings them
/// out and focuses them, and VoiceOver sees them while they are tucked in —
/// and **the memory icon last**, so ⇧⇥ from the field is the ring's own step
/// back to it (the owner's 2026-11-23 call: no tag in the field; T33). The
/// context line's stops — What's sent, the conversation control, skills,
/// memory — left the ring with the line: What's sent is ⌘I or the model &
/// effort list's last row, the skills are a section of that list, the
/// memories are the memory icon, and the conversation picker is the past
/// conversations icon. Each stop is in the ring only while it is drawn, and
/// Tab and ⇧⇥ walk every one of them, both ways:
///
/// - Prompt: field → icons → capture button → the unsent screenshot → chips
///   (while any are drawn; hidden from M10a) → history → memory icon → field.
/// - Streaming: field ↔ answer (once text has arrived) → Stop → field.
/// - Result: field → capture button → the unsent screenshot → answer → icons
///   → Pin → memory icon → field.
/// - Error: button → field → capture button → the unsent screenshot → answer
///   (when retained) → icons → memory icon → button: ⇧⇥ from the field is
///   still decision 62's `Back` to the button.
/// - Act: unchanged — the card's own stops, then What's sent.
///
/// `←`/`→` move *within* the icons and the chip row (`withinGroup`).
public enum FocusRing {
    ///
    /// `hasStopControl` is false while a list is open over a streaming turn,
    /// whose footer is then the list's (`SessionModel.showsStopControl`).
    /// `hasConversation` is the Pin in the card's corner, below an answer.
    public static func order(
        state: PopoverState,
        actFields: [Int] = [],
        actButtons: [ActCardButton] = [],
        connectButtons: [ActConnectButton] = [],
        hasActField: Bool = false,
        icons: [PopoverIcon] = [],
        hasMemoryIcon: Bool = false,
        chipCount: Int = 0,
        hasResultArea: Bool,
        hasCaptureButton: Bool = false,
        hasUnsentAttachment: Bool = false,
        hasWhatsSent: Bool = false,
        hasConversation: Bool = false,
        hasHistory: Bool = false,
        hasStopControl: Bool = true,
        folds: [String] = [],
        hasSentScreenshot: Bool = false,
        hasReportLink: Bool = false
    ) -> [FocusTarget] {
        let iconStops: [FocusTarget] = icons.map { .icon($0) }
        // Pin in the card's corner, wherever the corner draws it
        // (`PinCorner.state`, M10a lane P1): below an answer, below an error
        // and while a turn streams.
        let pin: [FocusTarget] = hasConversation ? [.conversation] : []
        // The latest exchange's sent screenshot, before the answer under it.
        let sent: [FocusTarget] = hasSentScreenshot ? [.sentScreenshot] : []
        // The unsent screenshot is a stop of its own, so ⌫ can remove it
        // before it is sent (T18) — with no tag in the field, the preview
        // above it is where the keyboard reaches it.
        let capture: [FocusTarget] = (hasCaptureButton ? [.captureButton] : [])
            + (hasUnsentAttachment ? [.attachment] : [])
        let memory: [FocusTarget] = hasMemoryIcon ? [.memoryIcon] : []
        switch state {
        case .notice:
            return []
        case .engineMissing:
            return [.button]
        case .prompt:
            var targets: [FocusTarget] = [.field] + iconStops + capture
            targets.append(contentsOf: (0 ..< chipCount).map { .chip($0) })
            if hasHistory { targets.append(.historyRow(0)) }
            return targets + memory
        case .streaming:
            // Before the first delta there is no result area to scroll.
            return [.field] + (hasResultArea ? [.result] : []) + (hasStopControl ? [.stopButton] : []) + pin
        case .result:
            return [.field] + capture + sent + [.result] + iconStops + pin + memory
        case .error:
            // The cycle button → field → … → result, entered at the field when
            // the user was typing as the error arrived and at the button
            // otherwise (`SessionModel.showError`, decision 62): Tab goes down
            // from the button to the field (`⇥ Prompt`) and ⇧Tab from the
            // field back up to it (`⇧⇥ Back`). The icons are drawn below an
            // error too (`SessionModel.icons`), so they are stops here.
            return [.button, .field] + capture + sent + (hasResultArea ? [.result] : []) + iconStops + pin + memory
        case .act:
            // A bound card's model-filled fields, in its order, then What's
            // sent (M8): no button, so no default one (DESIGN §4.2's Review
            // row). An act conversation's field comes first (`hasActField`),
            // then Claude's words, the head card's editors and its buttons —
            // Cancel, Always allow, Approve; none is a default — and What's
            // sent (the build spec §6). The Connect card is its two buttons
            // alone: it sends nothing, so there is no What's sent.
            if !connectButtons.isEmpty { return connectButtons.map { .connectButton($0) } }
            // A decided card's fold comes after Claude's words, in the order
            // the folds are drawn, before the head card's editors (M10a lane
            // P1): ⏎ or ␣ opens it.
            return (hasActField ? [.field] : []) + (hasActField && hasResultArea ? [.result] : [])
                + folds.map { .fold($0) }
                + actFields.map { .actField($0) } + actButtons.map { .actButton($0) }
                // "Tell Glint's maker", last of the closing lines (lane W).
                + (hasReportLink ? [.reportLink] : [])
                + (hasWhatsSent ? [.whatsSent] : [])
        }
    }

    /// The next stop. A history row counts as the history's one stop, so Tab
    /// from any of its rows leaves it; a target not in the ring goes to the
    /// first stop.
    public static func next(from focus: FocusTarget, in order: [FocusTarget], forward: Bool = true) -> FocusTarget {
        guard !order.isEmpty else { return focus }
        let stop: FocusTarget = if case .historyRow = focus { .historyRow(0) } else { focus }
        guard let index = order.firstIndex(of: stop) else { return order[0] }
        let step = forward ? 1 : -1
        let count = order.count
        let nextIndex = ((index + step) % count + count) % count
        return order[nextIndex]
    }

    /// ←/→ within the focused control's own group: the two icons, the chip
    /// row, or the context-line controls the Act state still draws (What's
    /// sent).
    public static func withinGroup(
        from focus: FocusTarget,
        forward: Bool,
        chipCount: Int,
        icons: [PopoverIcon] = [],
        hasSkills: Bool,
        hasMemory: Bool = false,
        hasWhatsSent: Bool = false,
        hasConversation: Bool = false
    ) -> FocusTarget {
        switch focus {
        case let .icon(icon):
            guard let index = icons.firstIndex(of: icon) else { return focus }
            let next = forward ? index + 1 : index - 1
            return icons.indices.contains(next) ? .icon(icons[next]) : focus
        case let .chip(index):
            guard chipCount > 0 else { return focus }
            let step = forward ? 1 : -1
            let next = ((index + step) % chipCount + chipCount) % chipCount
            return .chip(next)
        case .skills, .memory, .whatsSent, .conversation:
            var group: [FocusTarget] = []
            if hasWhatsSent { group.append(.whatsSent) }
            if hasConversation { group.append(.conversation) }
            if hasSkills { group.append(.skills) }
            if hasMemory { group.append(.memory) }
            guard group.contains(focus) else { return focus }
            return next(from: focus, in: group, forward: forward)
        default:
            return focus
        }
    }
}
