//  DestinationFooterTests.swift — the footer says what ⏎ will do with the
//  answer before it does it (DESIGN §2 principle 5, §9.3, M5).
//
//  With `actions.json` an action may narrow where its answer goes (`output`,
//  lane A1) and be pinned to another engine (L23). The hard rule closest to
//  breaking is that no footer understates what ⏎ does: these tests hold every
//  footer to the destination and the engine it will actually use.

import GlintCore
import Testing
@testable import GlintUI

private func footer(
    _ state: PopoverState,
    _ mode: Mode,
    focus: FocusTarget = .field,
    insertAvailable: Bool = true,
    fieldHasText: Bool = false,
    hasUnsentAttachment: Bool = false,
    destination: Destination? = nil,
    canRegenerate: Bool = true,
    chips: [ChipItem] = []
) -> String? {
    Copy.footer(KeyContext(
        state: state, mode: mode, focus: focus, insertAvailable: insertAvailable, fieldHasText: fieldHasText,
        hasUnsentAttachment: hasUnsentAttachment, destination: destination, canRegenerate: canRegenerate,
        chips: chips
    ))
}

/// Every destination in every mode, in Prompt and in Result: the Prompt
/// footer names where the answer will go, and the Result footer's ⏎ is that
/// write — and `show` is `Done`, which writes nothing.
@Test func everyDestinationInEveryModeIsNamed() {
    let statement: [Destination: String] = [
        .replace: "answer will Replace", .insert: "answer will Insert",
        .copy: "answer will Copy", .show: "answer is shown only",
    ]
    let enter: [Destination: String] = [.replace: "⏎ Replace", .insert: "⏎ Insert", .copy: "⏎ Copy", .show: "⏎ Done"]
    for mode in Mode.allCases {
        for destination in Destination.allCases {
            let prompt = footer(.prompt, mode, destination: destination)
            #expect(prompt == "⏎ Send · \(statement[destination] ?? "") · esc", "\(mode), \(destination)")
            let result = footer(.result, mode, destination: destination) ?? ""
            #expect(result.hasPrefix(enter[destination] ?? "?"), "\(mode), \(destination): \(result)")
        }
    }
    // The defaults are M4's strings.
    #expect(footer(.prompt, .edit) == "⏎ Send · answer will Replace · esc")
    #expect(footer(.prompt, .compose) == "⏎ Send · answer will Insert · esc")
    #expect(footer(.prompt, .read) == "⏎ Send · answer will Copy · esc")
    #expect(footer(.result, .edit) == "⏎ Replace · ⌘⏎ Insert · ⌘C Copy · esc")
    #expect(footer(.result, .compose) == "⏎ Insert · ⌘C Copy · ⌘R Regenerate · esc")
    #expect(footer(.result, .read) == "⏎ Copy · ⌘⏎ Insert · ⌘R Regenerate · esc")
    #expect(footer(.result, .ask) == "⏎ Copy · ⌘R Regenerate · esc")
}

/// An answer that is only shown: ⏎ closes and writes nothing, and the footer
/// offers no insertion.
@Test func aShownAnswersFooterIsDone() {
    for mode in Mode.allCases {
        #expect(footer(.result, mode, destination: .show) == "⏎ Done · ⌘C Copy · ⌘R Regenerate · esc", "\(mode)")
    }
}

/// A chip whose action narrows the destination says so before it runs.
@Test func chipFooterNamesNarrowerDestination() {
    let explain = ChipItem(id: "explain", title: "Explain", destination: .copy)
    #expect(footer(.prompt, .edit, focus: .chip(0), chips: [explain]) == "⏎ Run · answer will Copy · esc")
    let note = ChipItem(id: "note", title: "Note", destination: .show)
    #expect(footer(.prompt, .compose, focus: .chip(0), chips: [note]) == "⏎ Run · answer is shown only · esc")
    // A chip whose destination is the mode's own, or unset, is M4's footer.
    let polish = ChipItem(id: "polish", title: "Polish", destination: .replace)
    #expect(footer(.prompt, .edit, focus: .chip(0), chips: [polish]) == "⏎ Run · ⇥ Next · esc")
    #expect(footer(.prompt, .edit, focus: .chip(0), chips: [ChipItem(title: "Shorter")]) == "⏎ Run · ⇥ Next · esc")
}

/// A chip pinned to another engine names it before any text goes there
/// (DESIGN decision L23).
@Test func chipFooterNamesOtherEngine() {
    let pinned = ChipItem(id: "polish", title: "Polish", engineName: "ChatGPT")
    #expect(footer(.prompt, .edit, focus: .chip(0), chips: [pinned]) == "⏎ Run on ChatGPT · ⇥ Next · esc")
    let narrowed = ChipItem(id: "explain", title: "Explain", destination: .copy, engineName: "Claude")
    #expect(footer(.prompt, .edit, focus: .chip(0), chips: [narrowed])
        == "⏎ Run on Claude · answer will Copy · esc")
}

/// An empty field with an unsent screenshot sends it (L22), and the footer
/// says that rather than the answer's write — in Prompt, Result and Error.
@Test func theUnsentAttachmentFooterSaysSendScreenshot() {
    for state in [PopoverState.prompt, .result] {
        for mode in Mode.allCases {
            #expect(footer(state, mode, hasUnsentAttachment: true) == "⏎ Send screenshot · esc", "\(state), \(mode)")
        }
    }
    #expect(Copy.footer(KeyContext(state: .error, mode: .ask, focus: .field, hasUnsentAttachment: true,
                                   errorButtonTitle: "Send without screenshot")) == "⏎ Send screenshot · esc")
    // On the answer below it too, where ⏎ sends it as well.
    #expect(footer(.result, .edit, focus: .result, hasUnsentAttachment: true) == "⏎ Send screenshot · esc")
    // With words typed it is an ordinary send, and ⌘⏎ is not offered over
    // the screenshot.
    #expect(footer(.result, .edit, fieldHasText: true, hasUnsentAttachment: true) == "⏎ Send · ⌘C Copy · esc")
}

/// A recalled answer has nothing to regenerate (L4).
@Test func aRecalledAnswersFooterOffersNoRegenerate() {
    #expect(footer(.result, .compose, canRegenerate: false) == "⏎ Insert · ⌘C Copy · esc")
    #expect(footer(.result, .ask, canRegenerate: false) == "⏎ Copy · esc")
}

/// The footers of M5's controls and rows (DESIGN §9.3).
@Test func theM5ControlFootersMatchTheTable() {
    #expect(footer(.prompt, .ask, focus: .captureButton) == "⏎ Take a screenshot · ⇥ Next · esc")
    #expect(footer(.result, .ask, focus: .attachment, hasUnsentAttachment: true)
        == "⌫ Remove screenshot · ⇥ Next · esc")
    #expect(footer(.prompt, .edit, focus: .whatsSent) == "⏎ Show what's sent · ⇥ Next · esc")

    func conversation(_ kind: ConversationControlState.Kind) -> String? {
        Copy.footer(KeyContext(state: .prompt, mode: .ask, focus: .conversation,
                               conversationControl: ConversationControlState(title: "x", kind: kind,
                                                                             accessibilityLabel: "x")))
    }
    #expect(conversation(.picker) == "⏎ Choose conversation · ⇥ Next · esc")
    #expect(conversation(.pin(isPinned: false)) == "⏎ Pin conversation · ⇥ Next · esc")
    #expect(conversation(.pin(isPinned: true)) == "⏎ Unpin and forget · ⇥ Next · esc")

    let list = PanelList(kind: .conversations, rows: [PanelRow(id: "a", title: "A")])
    #expect(Copy.footer(KeyContext(state: .prompt, mode: .ask, focus: .listRow(0), list: list))
        == "↑↓ Choose · ⏎ Select · esc Close")
    // A skill's row is a switch, and the list stays open (M9).
    let skills = PanelList(kind: .skills, rows: [PanelRow(id: "a", title: "A", isChecked: true)])
    #expect(Copy.footer(KeyContext(state: .prompt, mode: .ask, focus: .listRow(0), list: skills))
        == "↑↓ Choose · ⏎ Turn on or off · esc Close")
    // A disabled row is drawn and read, and ⏎ on it does nothing.
    let withDisabled = PanelList(kind: .skills, rows: [PanelRow(id: "gone", title: "Gone", isEnabled: false)])
    #expect(Copy.footer(KeyContext(state: .prompt, mode: .ask, focus: .listRow(0), list: withDisabled))
        == "↑↓ Choose · esc Close")
    let whatsSent = PanelList(kind: .whatsSent, rows: [PanelRow(id: "a", title: "A", isEnabled: false)])
    #expect(Copy.footer(KeyContext(state: .result, mode: .ask, focus: .listRow(0), list: whatsSent)) == "esc Close")
    var confirming = PanelList(kind: .history, rows: [PanelRow(id: "a", title: "A", isDeletable: true)])
    #expect(Copy.footer(KeyContext(state: .prompt, mode: .ask, focus: .historyRow(0), history: confirming))
        == "⏎ Open · ⌫ Forget · esc")
    confirming.requestConfirmation(rowID: "a", text: "Forget 'A'?")
    #expect(Copy.footer(KeyContext(state: .prompt, mode: .ask, focus: .historyRow(0), history: confirming))
        == "⏎ Forget · esc Keep")
    // A row still finishing, or unreadable, opens nothing: ⏎ is not named
    // (decision 82), and ⌫ still forgets it.
    let finishing = PanelList(kind: .history, rows: [PanelRow(id: "f", title: "F", status: "Finishing…",
                                                               isEnabled: false, isDeletable: true)])
    #expect(Copy.footer(KeyContext(state: .prompt, mode: .ask, focus: .historyRow(0), history: finishing))
        == "⌫ Forget · esc")
    // Streaming's one hint, which the Stop control draws.
    #expect(footer(.streaming, .edit, focus: .stopButton) == "esc Stop")
}

// MARK: - The footer and the key table cannot disagree about ⏎

/// A draft in the field, the answer focused and a screenshot waiting unsent:
/// ⏎ sends the draft and the screenshot (`KeyMap`), so the footer says
/// `Send` — not the answer's write, and not the error's action (the
/// 2026-10-07 review).
@Test func aDraftBesideAnUnsentScreenshotIsNamedAsASend() {
    #expect(footer(.result, .edit, focus: .result, fieldHasText: true, hasUnsentAttachment: true)
        == "⏎ Send · ⌘C Copy · esc")
    #expect(Copy.footer(KeyContext(state: .error, mode: .edit, focus: .result, hasResultArea: true,
                                   fieldHasText: true, hasUnsentAttachment: true, errorButtonTitle: "Try again"))
        == "⏎ Send · esc")
    // Without the screenshot ⏎ on the answer is still the answer's own.
    #expect(footer(.result, .edit, focus: .result, fieldHasText: true) == "⏎ Replace · ⌘⏎ Insert · ⌘C Copy · esc")
}

/// A recalled answer that did not finish can be read and copied, never
/// written (DESIGN decision 65): its footer offers no Replace or Insert.
@Test func anUnfinishedRecalledAnswersFooterOffersNoWrite() {
    func unfinished(_ mode: Mode, destination: Destination? = nil) -> String? {
        Copy.footer(KeyContext(state: .result, mode: mode, focus: .field, insertAvailable: true,
                               destination: destination, canRegenerate: false, resultIsApplicable: false))
    }
    #expect(unfinished(.compose) == "⌘C Copy · esc")
    #expect(unfinished(.edit) == "⌘C Copy · esc")
    #expect(unfinished(.ask) == "⏎ Copy · esc")
    #expect(unfinished(.read) == "⏎ Copy · esc")
    #expect(unfinished(.compose, destination: .show) == "⏎ Done · ⌘C Copy · esc")
}

/// A turn that ended under the Stop control: the first ⏎ writes nothing, so
/// the footer names none until it has passed.
@Test func theFooterAfterATurnEndedUnderStopNamesNoReturn() {
    func ended(_ mode: Mode) -> String? {
        Copy.footer(KeyContext(state: .result, mode: mode, focus: .field, insertAvailable: true,
                               endedUnderStop: true))
    }
    #expect(ended(.edit) == "⌘⏎ Insert · ⌘C Copy · esc")
    #expect(ended(.compose) == "⌘C Copy · ⌘R Regenerate · esc")
    #expect(ended(.read) == "⌘⏎ Insert · ⌘C Copy · ⌘R Regenerate · esc")
    #expect(Copy.footer(KeyContext(state: .error, mode: .edit, focus: .field, endedUnderStop: true,
                                   errorButtonTitle: "Try again")) == "⇧⇥ Back · esc")
    // A screenshot waiting unsent changes nothing (the M5 review, finding 9):
    // `⏎ Send screenshot · esc` without its ⏎, in Result and in Error, with
    // or without a retained answer. Mutation: keep the hint under Stop.
    for state in [PopoverState.result, .error] {
        for hasResultArea in [true, false] where state == .error || hasResultArea {
            let context = KeyContext(state: state, mode: .edit, focus: .field, insertAvailable: true,
                                     hasResultArea: hasResultArea, hasUnsentAttachment: true,
                                     endedUnderStop: true, errorButtonTitle: "Try again")
            #expect(Copy.footer(context) == "esc", "\(state), answer retained \(hasResultArea)")
        }
    }
    // In Prompt nothing ends under Stop, and the screenshot is the send.
    #expect(Copy.footer(KeyContext(state: .prompt, mode: .ask, focus: .field, hasUnsentAttachment: true,
                                   endedUnderStop: true)) == "⏎ Send screenshot · esc")
}

/// A list open while a turn streams — What's sent, which DESIGN §9.3 shows
/// for the turn being sent — has its own footer, as in every other state:
/// `esc Close`, because that is what Esc does there now, and the Stop
/// control comes back with `esc Stop` once the list is gone (the M5
/// review, finding 7). Until then the footer said `esc Stop` over a list
/// Esc did not close. Mutation: return `esc Stop` before the list hints.
@Test func aListOpenWhileATurnStreamsHasItsOwnFooter() {
    let whatsSent = PanelList(kind: .whatsSent, rows: [PanelRow(id: "route", title: "To Claude", isEnabled: false)])
    func streaming(_ focus: FocusTarget, _ list: PanelList?) -> String? {
        Copy.footer(KeyContext(state: .streaming, mode: .edit, focus: focus, list: list))
    }
    #expect(streaming(.listRow(0), whatsSent) == "esc Close")
    #expect(streaming(.field, whatsSent) == "esc Close")
    #expect(streaming(.field, nil) == "esc Stop")
    #expect(streaming(.stopButton, nil) == "esc Stop")
    var asking = PanelList(kind: .conversations, rows: [PanelRow(id: "c1", title: "T")])
    asking.requestConfirmation(rowID: "c1", text: "Forget 'T'?")
    #expect(streaming(.listRow(0), asking) == "⏎ Forget · esc Keep")
}

/// The label the footer gives ⏎, or nil when it names no ⏎ at all.
private func returnLabel(_ context: KeyContext) -> String? {
    guard let parts = Copy.footerParts(context) else { return nil }
    for (index, part) in parts.enumerated() where part == .key("⏎") {
        guard parts.indices.contains(index + 1), case let .text(label) = parts[index + 1] else { return "" }
        return label.trimmingCharacters(in: .whitespaces)
    }
    return nil
}

/// What a footer must call ⏎ when the key table gives it `action`: nil for
/// a key that does nothing.
private func expectedLabel(for action: PopoverKeyAction?, in context: KeyContext) -> String? {
    let chipLabel: (Int) -> String = { index in
        Copy.runLabel(engineName: context.chips.indices.contains(index) ? context.chips[index].engineName : nil)
    }
    switch action {
    case nil, .inert?, .newline?:
        return nil
    case .send?, .sendFollowUp?:
        return !context.fieldHasText && context.hasUnsentAttachment ? "Send screenshot" : "Send"
    case .primaryAction?:
        switch context.resolvedDestination {
        case .replace: return "Replace"
        case .insert: return "Insert"
        case .copy: return "Copy"
        case .show: return "Done"
        }
    case .done?:
        return "Done"
    case .runErrorAction?:
        return context.errorButtonTitle ?? "Try again"
    case .activateFocused?:
        switch context.focus {
        case .button: return context.errorButtonTitle ?? "Try again"
        case .skills: return "Choose skills"
        case let .chip(index): return chipLabel(index)
        default: return "<activateFocused on \(context.focus)>"
        }
    case let .runChip(index)?:
        return chipLabel(index)
    case .startCapture?:
        return "Take a screenshot"
    case .removeAttachment?:
        return "Remove screenshot"
    case .showWhatsSent?:
        return "Show what's sent"
    case .openConversationControl?:
        return Copy.conversationControlAction(context.conversationControl)
    case .pickListRow?:
        // A skill's row is a switch (M9): the list stays open.
        return context.list?.kind == .skills ? "Turn on or off" : "Select"
    case .confirmRow?:
        return "Forget"
    case .openHistoryRow?:
        return "Open"
    case let other?:
        // Stop's ⏎ included: the footer in Streaming is `esc Stop`, so a ⏎
        // that stopped the turn would be one the footer never named.
        return "<\(other)>"
    }
}

/// Across every context the popover can be in, the footer names ⏎ exactly
/// as the key table acts on it: when ⏎ does something, the footer says what;
/// when it does nothing, the footer names no ⏎. `KeyContext` exists so the
/// two are pure functions of one value — this holds them to it, where the
/// table-by-table tests above only sample it.
@Test func theFooterNamesWhatReturnDoes() {
    let chips = [ChipItem(id: "shorter", title: "Shorter"),
                 ChipItem(id: "explain", title: "Explain", destination: .copy, engineName: "ChatGPT")]
    let voices = PanelList(kind: .skills, rows: [
        PanelRow(id: "", title: "No voice"),
        PanelRow(id: "work", title: "Work email", isChecked: true, isDeletable: true),
        PanelRow(id: "gone", title: "Unreadable voice", isEnabled: false),
    ])
    var confirmingVoices = voices
    confirmingVoices.requestConfirmation(rowID: "work", text: "Forget 'Work email'?")
    let whatsSent = PanelList(kind: .whatsSent, rows: [PanelRow(id: "selection", title: "142 words"),
                                                      PanelRow(id: "app", title: "Mail")])
    var history = PanelList(kind: .history, rows: [PanelRow(id: "a", title: "A", isDeletable: true),
                                                   PanelRow(id: "b", title: "B", isDeletable: true),
                                                   PanelRow(id: "c", title: "C", status: "Finishing…",
                                                            isEnabled: false, isDeletable: true)])
    history.requestConfirmation(rowID: "b", text: "Forget 'B'?")
    let conversation = ConversationControlState(title: "x", kind: .pin(isPinned: false), accessibilityLabel: "x")

    var checked = 0
    var failures: [String] = []
    for state in [PopoverState.prompt, .streaming, .result, .error] {
        // Every state, Streaming included: a list can be open mid-turn —
        // What's sent (DESIGN §9.3) — and its footer replaces the Stop
        // control's until it closes (the M5 review, finding 7). Streaming
        // closing a list as it begins said nothing about one opened after.
        let lists: [PanelList?] = [nil, voices, confirmingVoices, whatsSent]
        for mode in Mode.allCases {
            for destination in [nil] + Destination.allCases.map(Optional.some) {
                for flags in 0 ..< 64 {
                    let fieldHasText = flags & 1 != 0
                    let unsent = flags & 2 != 0
                    let applicable = flags & 4 != 0
                    let endedUnderStop = flags & 8 != 0
                    let hasResultArea = flags & 16 != 0
                    let insertAvailable = flags & 32 != 0
                    for list in lists {
                        let shownHistory = state == .prompt ? history : nil
                        var context = KeyContext(
                            state: state, mode: mode, focus: .field, insertAvailable: insertAvailable,
                            hasResultArea: hasResultArea, fieldHasText: fieldHasText,
                            hasUnsentAttachment: unsent, destination: destination,
                            canRegenerate: applicable, resultIsApplicable: applicable,
                            endedUnderStop: endedUnderStop, list: list, history: shownHistory,
                            chips: chips, conversationControl: conversation,
                            errorButtonTitle: state == .error ? "Send without screenshot" : nil
                        )
                        var targets = FocusRing.order(
                            state: state, chipCount: state == .prompt ? chips.count : 0, hasResultArea: hasResultArea,
                            hasCaptureButton: true, hasWhatsSent: true,
                            hasConversation: true, hasHistory: shownHistory != nil
                        )
                        if let list { targets += list.rows.indices.map { FocusTarget.listRow($0) } }
                        if let shownHistory { targets += shownHistory.rows.indices.map { FocusTarget.historyRow($0) } }
                        for focus in targets {
                            context.focus = focus
                            let action = KeyMap.action(for: KeyChord(.enterOrReturn), in: context)
                            let expected = expectedLabel(for: action, in: context)
                            let named = returnLabel(context)
                            checked += 1
                            if expected != named {
                                failures.append("""
                                \(state) \(mode) \(String(describing: destination)) focus \(focus) \
                                text \(fieldHasText) unsent \(unsent) applicable \(applicable) \
                                stop \(endedUnderStop) area \(hasResultArea) list \
                                \(String(describing: list?.kind)): ⏎ is \(String(describing: action)), \
                                the footer says \(String(describing: named)) — \(Copy.footer(context) ?? "nil")
                                """)
                            }
                        }
                    }
                }
            }
        }
    }
    #expect(checked > 10000, "the sweep checked only \(checked) contexts")
    #expect(failures.isEmpty, "\(failures.count) of \(checked) disagree; first: \(failures.prefix(5))")
}
