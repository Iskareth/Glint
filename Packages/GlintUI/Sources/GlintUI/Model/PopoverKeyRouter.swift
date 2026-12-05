//  PopoverKeyRouter.swift — one place where a key becomes an intent.
//
//  `KeyMap` says what a chord means (DESIGN §4.3); this turns that meaning into
//  either a model change (focus, scrolling) or a callback to `Coordinator`
//  (send, copy, apply). It never applies anything itself: DESIGN §3 and PLAN
//  §4.10 require Replace / Insert / Copy to be an explicit key press reported
//  outward, and `GlintUI` has no access to the pasteboard pipeline anyway
//  (ARCHITECTURE §2.1 rule 4).
//
//  The panel (AppKit key events) and the prompt field (`doCommandBy`) both route
//  through here, so there is exactly one key table in the product.

import AppKit

@MainActor
public final class PopoverKeyRouter {
    public let model: SessionModel

    /// Whether the key being held has already acted (`KeyHold`).
    private var hold = KeyHold()

    /// The key event being handled, as a ⌘⏎ on the Review card needs it
    /// (`ActCommitPress`): set by the panel around `handle` and cleared
    /// after. A commit asked for with none — not from a key — is dropped.
    public var currentPress: ActCommitPress?

    public init(model: SessionModel) {
        self.model = model
    }

    /// A key-down as the panel receives it, before the table or the field
    /// reads it (`PopoverPanel.sendEvent`, and the panel's key handler for a
    /// key equivalent, which never passes `sendEvent`). False drops it: the
    /// rest of a held key whose press acted (`KeyHold`). Every other key-down
    /// passes, and a press starts a new hold.
    func admitsKey(isRepeat: Bool) -> Bool {
        hold.admits(isRepeat: isRepeat)
    }

    /// Returns true when the chord was claimed. An unclaimed chord reaches the
    /// prompt field (DESIGN §4.3).
    ///
    /// `.newline` is the table's answer and never a claim: ⇧⏎ is the field's to
    /// type. Claimed, it was swallowed on the panel's `performKeyEquivalent`
    /// before the field could see it; the field asks too (`handleFromField`)
    /// and types the newline itself when the answer is no.
    ///
    /// Any key the router hears ends `SessionModel.endedUnderStop`: it is
    /// answered from the context as it stood — so a ⏎ meant for Stop is
    /// inert — and cleared **before** the action runs, because an action can
    /// end a turn under Stop synchronously and set it afresh.
    ///
    /// `isRepeat` is the keyboard's auto-repeat of a key held down, which
    /// never acts — applies, sends, copies, regenerates, presses a control,
    /// picks, removes, stops or closes — and may only move, scroll or type
    /// (`KeyMap`, M6b and its review): the panel reads it from the event,
    /// the field from the key it interprets.
    ///
    /// A press that acts spends its hold (`KeyHold`), before the action
    /// runs: an action can move the keyboard — to the field, where the rest
    /// of the hold would never pass the table again.
    @discardableResult
    public func handle(_ chord: KeyChord, isRepeat: Bool = false) -> Bool {
        let context = model.keyContext
        // Written only when set: an observed write re-renders the footer.
        if model.endedUnderStop { model.endedUnderStop = false }
        guard let action = KeyMap.action(for: chord, in: context, isRepeat: isRepeat),
              action != .newline else { return false }
        if !action.repeatsWhileHeld { hold.pressActed() }
        perform(action)
        return true
    }

    /// A key the prompt field received itself — ⏎, ⇧⏎, Esc and Tab arrive
    /// through its `doCommandBy`, never the panel. False means the key is the
    /// field's own, which for ⇧⏎ is a newline it types.
    ///
    /// The field is first responder by definition when it gets one, so focus
    /// **is** `.field`, whatever the model last heard. This matters most for
    /// ⏎ below an answer: answered with a stale `.result`, the table would run
    /// the primary action — Replace — on a key the user pressed to send the
    /// text they had just typed.
    @discardableResult
    public func handleFromField(_ chord: KeyChord, isRepeat: Bool = false) -> Bool {
        model.focusField()
        return handle(chord, isRepeat: isRepeat)
    }

    /// A key a Review card field received itself — ⏎, ⇧⏎, Esc and Tab
    /// arrive through its `doCommandBy` (M8). The field is first responder
    /// when it gets one, so focus **is** that field, whatever the model last
    /// heard. False means the key is the field's own: ⏎ and ⇧⏎ are its new
    /// line, never a commit (`KeyMap.actAction`).
    @discardableResult
    public func handleFromActField(_ index: Int, _ chord: KeyChord, isRepeat: Bool = false) -> Bool {
        model.focusActField(index)
        return handle(chord, isRepeat: isRepeat)
    }

    /// A chip activated by the pointer. The same path as ⌘1–⌘5, so a click
    /// consumes the field's text exactly as a key does.
    public func run(_ chip: ChipItem) {
        guard let index = model.chips.firstIndex(of: chip) else { return }
        perform(.runChip(index))
    }

    /// `Approve` or `Always allow` clicked on a conversation's card: the press
    /// is the click's, with the event's own time, and App judges it by the rule
    /// it judges ⌘⏎ by (`ActRules.keyMayCommit` [Engines]). A click holds no key
    /// down, so it spends no hold, and nothing else makes a press.
    public func performClick(_ action: PopoverKeyAction) {
        let uptime = ProcessInfo.processInfo.systemUptime
        currentPress = ActCommitPress(
            downAt: ActCommitPress.downAt(eventTimestamp: NSApplication.shared.currentEvent?.timestamp ?? uptime,
                                          uptime: uptime, now: .now),
            isRepeat: false, hasMarkedText: false
        )
        defer { currentPress = nil }
        perform(action)
    }

    public func perform(_ action: PopoverKeyAction) {
        switch action {
        case .send:
            consumeField { model.callbacks.send($0) }
        case .sendFollowUp:
            consumeField { model.callbacks.sendFollowUp($0) }
        case let .runChip(index):
            runChip(at: index)
        case .activateFocused:
            activateFocused()
        case .primaryAction, .done:
            // `Done` is the primary action of an answer that is only shown:
            // `Coordinator` keys the write on `SessionModel.destination`, and
            // for `show` it closes and writes nothing.
            model.callbacks.primaryAction()
        case .insert:
            model.callbacks.insert()
        case .copy:
            // The Copy branch (DESIGN §4.2), which `Coordinator` owns: it
            // writes `NSPasteboard.general` once, plainly, with no snapshot and
            // no restore.
            model.callbacks.copy()
        case .copyField:
            // Ordinary text editing, which belongs to the responder chain: the
            // field is first responder and copies its own selection.
            // `NSApplication.shared`, not `NSApp`: that is an implicitly
            // unwrapped optional, nil until something creates the application,
            // and a router test reaching this line first crashed the run on it.
            NSApplication.shared.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
        case .regenerate:
            model.callbacks.regenerate()
        case .interrupt:
            model.callbacks.interrupt()
        case .close:
            model.callbacks.dismiss(.escape)
        case .newline:
            break // Never claimed (`handle`): the field types it.
        case .focusNext:
            model.moveFocus(forward: true)
        case .focusPrevious:
            model.moveFocus(forward: false)
        case let .moveWithinGroup(forward):
            model.moveWithinGroup(forward: forward)
        case let .scroll(command):
            // The state's own scrolling text: a card scrolls itself, and an act
            // conversation's answer scrolls where it has the keyboard or no
            // card is up.
            if model.state == .act, model.actCard != nil, model.focus != .result {
                model.actCardScroller.scroll(command)
            } else {
                model.result.scroll(command)
            }
        case .runErrorAction:
            runErrorAction()
        case .inert:
            break // Claimed and discarded (Streaming, and a held key's repeats).
        case .startCapture:
            model.callbacks.startCapture()
        case .removeAttachment:
            // The thumbnail it was on goes with it.
            model.focusField()
            model.callbacks.removeAttachment()
        case .showWhatsSent:
            model.callbacks.showWhatsSent()
        case .openConversationControl:
            model.callbacks.openConversationControl()
        case let .moveInList(forward):
            model.moveListFocus(forward: forward)
        case .pickListRow:
            guard let list = model.list, let row = list.focusedRow, row.isEnabled else { return }
            model.callbacks.pickListRow(list.kind, row.id)
        case .deleteListRow:
            guard let list = model.list, let row = list.focusedRow, row.isDeletable else { return }
            model.callbacks.deleteListRow(list.kind, row.id)
        case .confirmRow:
            guard let (kind, row) = focusedRow() else { return }
            model.callbacks.confirmRow(kind, row.id)
        case .cancelConfirmation:
            guard let (kind, row) = focusedRow() else { return }
            model.callbacks.cancelConfirmation(kind, row.id)
        case .closeList:
            model.closeList()
            model.callbacks.closeList()
        case .enterHistory:
            model.enterHistory()
        case let .moveInHistory(forward):
            model.moveHistoryFocus(forward: forward)
        case .openHistoryRow:
            // A click performs this on the row it focuses, whatever the row:
            // one still finishing, or unreadable, opens nothing, as ⏎ on it
            // does not (`KeyMap`).
            guard let (_, row) = focusedRow(), row.isEnabled else { return }
            model.callbacks.openHistoryRow(row.id)
        case .forgetHistoryRow:
            guard let (_, row) = focusedRow(), row.isDeletable else { return }
            model.callbacks.forgetHistoryRow(row.id)
        case .remember:
            model.callbacks.remember()
        case .saveMemory:
            // The card's text is the field's (`MemoryCard`): what is there is
            // what is written, and nothing else.
            model.callbacks.saveMemory(model.promptText)
        case .dropMemoryCard:
            model.callbacks.dropMemoryCard()
        case .writeMemoryYourself:
            model.callbacks.writeMemoryYourself()
        case .commitAct:
            // Only from a key: the press it came from is what App judges
            // (`ActCommitPress`). Nothing else commits an act.
            guard let press = currentPress else { return }
            model.callbacks.commitAct(press)
        case .actTypedChange:
            consumeField { model.callbacks.typedActChange($0) }
        case .alwaysAllowAct:
            guard let press = currentPress else { return }
            model.callbacks.alwaysAllowAct(press)
        case .declineAct:
            model.callbacks.declineAct()
        case .actFollowUp:
            consumeField { model.callbacks.actFollowUp($0) }
        case let .textSize(change):
            // Said to VoiceOver by the model, kept by App.
            let scale = model.changeTextScale(change)
            model.callbacks.setTextScale(scale)
        case .openMemoryNotes:
            model.callbacks.openMemories()
        case .enlargeScreenshot:
            model.callbacks.enlargeScreenshot()
        case .shrinkScreenshot:
            // Small again, and the popover stays (M10a lane P1).
            model.enlargedScreenshot = nil
        case let .toggleFold(id):
            model.toggleActFold(id)
        case let .openIcon(icon):
            model.callbacks.openIcon(icon)
        case .tellMaker:
            // Only a key or a click on the link the ended conversation
            // offers; App opens the page, and nothing is sent.
            guard model.actConversation?.offersReport == true else { return }
            model.callbacks.tellMaker()
        case let .pressConnectCard(button):
            // Only a press made after the card was drawn — a key-down, or a
            // click (`performClick`) — never one with no press behind it.
            guard let press = currentPress, model.connectCardOnScreen?.mayPress(press) == true else { return }
            switch button {
            case .connect: model.callbacks.connectService()
            case .askWithout: model.callbacks.askWithoutService()
            case .useClaude: model.callbacks.useClaudeInstead()
            }
        }
    }

    /// The row the keyboard is on — of the open list or of the history — and
    /// the list it belongs to.
    private func focusedRow() -> (PanelList.Kind, PanelRow)? {
        switch model.focus {
        case let .listRow(index):
            guard let list = model.list, list.rows.indices.contains(index) else { return nil }
            return (list.kind, list.rows[index])
        case let .historyRow(index):
            guard let history = model.history, history.rows.indices.contains(index) else { return nil }
            return (history.kind, history.rows[index])
        default:
            return nil
        }
    }

    private func activateFocused() {
        switch model.focus {
        case let .chip(index):
            runChip(at: index)
        case .skills:
            model.callbacks.chooseSkills()
        case .memory:
            model.callbacks.openMemories()
        case .button:
            runErrorAction()
        case .field:
            consumeField { model.callbacks.send($0) }
        case .result:
            model.callbacks.primaryAction()
        case .captureButton:
            perform(.startCapture)
        case .attachment:
            // Nothing presses the thumbnail: ⌫ and ⌦ remove it (`KeyMap`).
            break
        case .whatsSent:
            perform(.showWhatsSent)
        case .conversation:
            perform(.openConversationControl)
        case .stopButton:
            model.callbacks.interrupt()
        case .listRow:
            perform(.pickListRow)
        case .historyRow:
            perform(.openHistoryRow)
        case .actField:
            // Nothing presses a Review card's field: it is typed in, and ⌘⏎
            // is the card's only commit (M8).
            break
        case .memoryIcon:
            // A click on the memory icon: its list of the notes, as ⏎ opens it.
            perform(.openMemoryNotes)
        case .icon:
            // An icon's ⏎ and ␣ are its own (`KeyMap`), never this; a click
            // goes through `perform` with its own action.
            break
        case let .actButton(button):
            // ⏎ and ␣ come through the table (`KeyMap.actAction`); this is
            // only reached from elsewhere, and presses nothing a key did not.
            _ = button
        case .connectButton:
            // The same for the Connect card's buttons (`connectCardAction`).
            break
        case let .fold(id):
            // A click on a fold: it opens or closes, as ⏎ does (M10a lane P1).
            perform(.toggleFold(id))
        case .sentScreenshot:
            perform(.enlargeScreenshot)
        case .reportLink:
            perform(.tellMaker)
        }
    }

    private func runChip(at index: Int) {
        guard index < model.chips.count else { return }
        let chip = model.chips[index]
        consumeField { model.callbacks.runChip(chip, $0) }
    }

    private func runErrorAction() {
        guard let action = model.error?.action else { return }
        model.callbacks.runErrorAction(action)
    }

    /// Hands the field's text to a send and empties the field as it goes.
    ///
    /// The field stays on screen below the answer (decision 61), so what was
    /// sent has to leave it — the sent-prompt row shows it now — or the next
    /// ⏎ would send it again. Emptied **here**, where the text is consumed,
    /// rather than in `SessionModel.beginStreaming`: a turn that did not come
    /// from the field (⌘R, `Try again`) must not throw away a follow-up the
    /// user is in the middle of writing.
    ///
    /// Emptied before the callback runs. Every way `Coordinator` can decline a
    /// send is either nothing to send (an empty or whitespace field, which
    /// loses nothing) or the card layout, which has no field to put it back in.
    private func consumeField(_ deliver: (String) -> Void) {
        let text = model.promptText
        model.clearField()
        deliver(text)
    }
}

/// Whether the key being held has already acted (the M6b review, round 2).
///
/// `KeyMap` answers a repeat where it lands: a claimed `.inert` where its
/// press would act there, the press again where that moves, scrolls or
/// types. That is not enough once the press itself has moved the keyboard.
/// `⌫` on the screenshot's thumbnail removes it and puts focus in the field,
/// and the rest of the same hold — the field's own key there, which never
/// passes the table — deleted the draft a character at a time, in a field
/// with no undo. `␣` on Stop, a chip or a history row typed spaces into the
/// field after its press the same way, and Tab that closed a list went on
/// round the ring.
///
/// So a press that acts spends its hold: until the next press, no repeat
/// reaches anything — not the table, not the field, wherever focus has
/// gone. A press that only moves, scrolls or types, and one nothing claims,
/// spends nothing, and its repeats are the table's to answer: a held `␣` in
/// the field types spaces, a held `↓` walks the history. Only a key spends a
/// hold; a click acts on no key.
///
/// Neither the key's code nor its key-up is kept: a repeat belongs to the
/// latest press, and the next press, of any key, starts a new hold. A
/// repeat whose press the panel never saw — one made before it took the
/// keyboard — is judged by the last press it did see: dropped if that one
/// acted and nothing has been pressed since, left to the table otherwise.
/// The router lives as long as the app, so that last press can be one from
/// an earlier popover; dropping a stray repeat costs nothing.
struct KeyHold: Equatable {
    /// The press being held has acted.
    private(set) var isSpent = false

    /// A key-down arrives. False drops it: a repeat of a press that acted.
    mutating func admits(isRepeat: Bool) -> Bool {
        guard isRepeat else {
            isSpent = false
            return true
        }
        return !isSpent
    }

    /// The press being held has acted: the rest of its hold is spent.
    mutating func pressActed() {
        isSpent = true
    }
}
