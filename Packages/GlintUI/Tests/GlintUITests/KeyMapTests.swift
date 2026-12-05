//  KeyMapTests.swift — the claimed-key table of DESIGN §4.3.
//
//  The rules that are easy to get wrong and expensive to get wrong:
//  ⏎ is focus-dependent and, below an answer, depends on whether the field is
//  empty; ␣ is not claimed in the field; ⌘⏎ is Insert only where an insertion
//  is possible; and in Streaming ⏎ and the keys that would act on a finished
//  answer are *inert* rather than unclaimed — otherwise they fall through to a
//  field that beeps.

import AppKit
import GlintCore
import Testing
@testable import GlintUI

private func action(
    _ chord: KeyChord,
    _ state: PopoverState,
    _ mode: Mode = .edit,
    focus: FocusTarget = .field,
    insertAvailable: Bool = false,
    hasResultArea: Bool = true,
    fieldHasText: Bool = false,
    fieldHasSelection: Bool = false
) -> PopoverKeyAction? {
    KeyMap.action(
        for: chord, state: state, mode: mode, focus: focus,
        insertAvailable: insertAvailable, hasResultArea: hasResultArea,
        fieldHasText: fieldHasText, fieldHasSelection: fieldHasSelection
    )
}

@Test func returnIsFocusDependentInPrompt() {
    #expect(action(KeyChord(.enterOrReturn), .prompt, focus: .field) == .send)
    #expect(action(KeyChord(.enterOrReturn), .prompt, focus: .chip(2)) == .runChip(2))
    #expect(action(KeyChord(.enterOrReturn), .prompt, focus: .skills) == .activateFocused)
    // ⌘⏎ sends too, so no key silently changes what happens to the text.
    #expect(action(KeyChord(.enterOrReturn, command: true), .prompt, focus: .field) == .send)
}

@Test func spaceIsNotClaimedInTheField() {
    // It types a space.
    #expect(action(KeyChord(.space), .prompt, focus: .field) == nil)
    // Everywhere else it activates what holds focus — the only keyboard route
    // to a sixth chip.
    #expect(action(KeyChord(.space), .prompt, focus: .chip(5)) == .activateFocused)
}

@Test func shiftReturnInsertsANewlineOnlyInTheField() {
    #expect(action(KeyChord(.enterOrReturn, shift: true), .prompt, focus: .field) == .newline)
    #expect(action(KeyChord(.enterOrReturn, shift: true), .prompt, focus: .chip(0)) == nil)
}

/// ⌘1–⌘5 ran the chips until M10a hid them (PLAN §3.4): unclaimed now, in
/// the field they are the field's. Mutation: the digit keys restored.
@Test func commandDigitsRunNoChipFromM10a() {
    for digit in ["1", "2", "5", "6"] {
        #expect(action(KeyChord(.character(Character(digit)), command: true), .prompt) == nil, "⌘\(digit)")
    }
}

@Test func arrowKeysMoveWithinAGroupOnlyWhenOneHasFocus() {
    #expect(action(KeyChord(.rightArrow), .prompt, focus: .chip(0)) == .moveWithinGroup(forward: true))
    #expect(action(KeyChord(.leftArrow), .prompt, focus: .skills) == .moveWithinGroup(forward: false))
    // In the field they are the caret's own movement.
    #expect(action(KeyChord(.leftArrow), .prompt, focus: .field) == nil)
}

@Test func escapeAndCommandPeriodAlwaysClose() {
    for state in [PopoverState.prompt, .result, .error, .engineMissing] {
        #expect(action(KeyChord(.escape), state) == .close)
        #expect(action(KeyChord(.character("."), command: true), state) == .close)
    }
    // In Streaming they interrupt instead.
    #expect(action(KeyChord(.escape), .streaming) == .interrupt)
    #expect(action(KeyChord(.character("."), command: true), .streaming) == .interrupt)
}

@Test func streamingDiscardsTheKeysItDoesNotUse() {
    // From the answer and from the follow-up field alike: nothing is sent,
    // inserted, regenerated or run mid-turn.
    for focus in [FocusTarget.result, .field] {
        for hasText in [false, true] {
            #expect(action(KeyChord(.enterOrReturn), .streaming, focus: focus, fieldHasText: hasText) == .inert,
                    "⏎ was live mid-turn (focus \(focus), text \(hasText))")
            #expect(action(KeyChord(.enterOrReturn, command: true), .streaming, focus: focus,
                           insertAvailable: true, fieldHasText: hasText) == .inert)
        }
        // ⌘1 ran no chip mid-turn either; from M10a it is the field's own
        // key there, and nothing away from it.
        #expect(action(KeyChord(.character("1"), command: true), .streaming, focus: focus)
            == (focus == .field ? nil : .inert))
        #expect(action(KeyChord(.character("r"), command: true), .streaming, focus: focus) == .inert)
        #expect(action(KeyChord(.downArrow, command: true), .streaming, focus: focus) == .scroll(.bottom))
    }
    // ⌘C copies what has arrived; with the answer focused the scroll keys
    // scroll it.
    #expect(action(KeyChord(.character("c"), command: true), .streaming, focus: .result) == .copy)
    #expect(action(KeyChord(.space), .streaming, focus: .result) == .scroll(.pageDown))
    #expect(action(KeyChord(.downArrow), .streaming, focus: .result) == .scroll(.lineDown))
    // A typed character is never discarded any more: it reaches the field.
    #expect(action(KeyChord(.character("a")), .streaming, focus: .result) == nil)
}

/// Decision 61: the field below the answer is editable while the answer
/// streams. Typing is the field's; ⏎ is not.
@Test func streamingLetsTheFollowUpFieldBeTypedInto() {
    #expect(action(KeyChord(.character("a")), .streaming, focus: .field) == nil)
    #expect(action(KeyChord(.space), .streaming, focus: .field) == nil, "␣ scrolled instead of typing")
    #expect(action(KeyChord(.leftArrow), .streaming, focus: .field) == nil)
    #expect(action(KeyChord(.upArrow), .streaming, focus: .field) == nil)
    #expect(action(KeyChord(.character("v"), command: true), .streaming, focus: .field) == nil)
    #expect(action(KeyChord(.enterOrReturn, shift: true), .streaming, focus: .field) == .newline)
    // …and Esc still stops the turn.
    #expect(action(KeyChord(.escape), .streaming, focus: .field) == .interrupt)
    // Tab moves between the answer and the field — both are on screen.
    #expect(action(KeyChord(.tab), .streaming, focus: .field) == .focusNext)
    #expect(action(KeyChord(.tab, shift: true), .streaming, focus: .result) == .focusPrevious)
    // Away from the field the editing chords have nothing to act on.
    #expect(action(KeyChord(.character("v"), command: true), .streaming, focus: .result) == .inert)
    #expect(action(KeyChord(.enterOrReturn, shift: true), .streaming, focus: .result) == .inert)
}

@Test func returnInResultRunsThePrimaryActionOrSendsAFollowUp() {
    #expect(action(KeyChord(.enterOrReturn), .result, focus: .result) == .primaryAction)
    #expect(action(KeyChord(.enterOrReturn), .result, focus: .field, fieldHasText: true) == .sendFollowUp)
}

/// Decision 61: focus is in the follow-up field whenever a turn finishes, so ⏎
/// there must still apply the answer when nothing has been typed — "select,
/// ask, Return, Return" — and send only once there is something to send.
@Test func returnInAnEmptyFollowUpFieldAppliesTheAnswer() {
    for mode in Mode.allCases {
        #expect(action(KeyChord(.enterOrReturn), .result, mode, focus: .field, fieldHasText: false)
            == .primaryAction, "\(mode): an empty field did not apply")
        #expect(action(KeyChord(.enterOrReturn), .result, mode, focus: .field, fieldHasText: true)
            == .sendFollowUp, "\(mode): a typed follow-up was not sent")
    }
    // With the answer focused, a draft in the field does not turn ⏎ into a send.
    #expect(action(KeyChord(.enterOrReturn), .result, focus: .result, fieldHasText: true) == .primaryAction)
    // ⇧⏎ is a newline in the field either way.
    #expect(action(KeyChord(.enterOrReturn, shift: true), .result, focus: .field, fieldHasText: true) == .newline)
}

/// ⌘⏎ inserts the answer on screen whatever is in the field below it.
@Test func commandReturnInsertsWhateverTheFieldHolds() {
    for hasText in [false, true] {
        #expect(action(KeyChord(.enterOrReturn, command: true), .result, .edit, focus: .field,
                       fieldHasText: hasText) == .insert)
        #expect(action(KeyChord(.enterOrReturn, command: true), .result, .compose, focus: .field,
                       fieldHasText: hasText) == .insert)
        #expect(action(KeyChord(.enterOrReturn, command: true), .result, .read, focus: .field,
                       insertAvailable: true, fieldHasText: hasText) == .insert)
        // And the PLAN §3.3 refusals hold from the field too.
        #expect(action(KeyChord(.enterOrReturn, command: true), .result, .read, focus: .field,
                       insertAvailable: false, fieldHasText: hasText) == nil)
        #expect(action(KeyChord(.enterOrReturn, command: true), .result, .ask, focus: .field,
                       insertAvailable: true, fieldHasText: hasText) == nil)
    }
}

/// ⌘C copies the answer — unless the user has selected some of their own
/// words in the field, which is the field's ordinary copy.
@Test func commandCCopiesTheAnswerUnlessTheFieldHasASelection() {
    let copy = KeyChord(.character("c"), command: true)
    for state in [PopoverState.result, .streaming] {
        #expect(action(copy, state, focus: .field, fieldHasText: true, fieldHasSelection: false) == .copy,
                "\(state): ⌘C in the field without a selection did not copy the answer")
        #expect(action(copy, state, focus: .field, fieldHasText: true, fieldHasSelection: true) == .copyField,
                "\(state): ⌘C on a selection in the field copied the answer instead")
        // A selection left in the field does not matter once focus is elsewhere.
        #expect(action(copy, state, focus: .result, fieldHasSelection: true) == .copy)
    }
    // In Prompt the field's text is the only text there is.
    #expect(action(copy, .prompt, focus: .field) == .copyField)
    // In Error only the field's own copy is claimed; the error's one action is
    // its button.
    #expect(action(copy, .error, focus: .field, fieldHasSelection: true) == .copyField)
    #expect(action(copy, .error, focus: .field, fieldHasSelection: false) == nil)
    #expect(action(copy, .error, focus: .button, fieldHasSelection: true) == nil)
}

@Test func commandReturnInsertsOnlyWhereAnInsertionIsPossible() {
    // Edit and Compose always.
    #expect(action(KeyChord(.enterOrReturn, command: true), .result, .edit, focus: .result) == .insert)
    #expect(action(KeyChord(.enterOrReturn, command: true), .result, .compose, focus: .result) == .insert)
    // Read only while the source app reports an editable focused element.
    #expect(action(KeyChord(.enterOrReturn, command: true), .result, .read, focus: .result,
                   insertAvailable: true) == .insert)
    #expect(action(KeyChord(.enterOrReturn, command: true), .result, .read, focus: .result,
                   insertAvailable: false) == nil)
    // Never in Ask, which is defined by having no editable focus.
    #expect(action(KeyChord(.enterOrReturn, command: true), .result, .ask, focus: .result,
                   insertAvailable: true) == nil)
}

@Test func regenerateAndCopyExistOnlyWhereTheyShould() {
    #expect(action(KeyChord(.character("r"), command: true), .result, focus: .result) == .regenerate)
    #expect(action(KeyChord(.character("r"), command: true), .result, focus: .field) == .regenerate)
    #expect(action(KeyChord(.character("c"), command: true), .result, focus: .result) == .copy)
    // Neither is the Copy branch in Prompt (⌘C there copies the field) or in
    // Error.
    #expect(action(KeyChord(.character("r"), command: true), .prompt) == nil)
    #expect(action(KeyChord(.character("c"), command: true), .prompt) == .copyField)
    #expect(action(KeyChord(.character("c"), command: true), .error, focus: .button) == nil)
    #expect(action(KeyChord(.character("r"), command: true), .error, focus: .button) == nil)
}

@Test func errorReturnRunsTheActionOrSendsTheField() {
    #expect(action(KeyChord(.enterOrReturn), .error, focus: .button) == .runErrorAction)
    // Text in the field is a new turn when there is no answer to change…
    #expect(action(KeyChord(.enterOrReturn), .error, focus: .field,
                   hasResultArea: false, fieldHasText: true) == .send)
    // …and a change to the retained answer when there is one.
    #expect(action(KeyChord(.enterOrReturn), .error, focus: .field,
                   hasResultArea: true, fieldHasText: true) == .sendFollowUp)
    // An empty field's ⏎ is the button's action — never the mode's primary
    // action, which after a refused Insert would Replace the selection the
    // user chose to keep.
    for hasResultArea in [false, true] {
        #expect(action(KeyChord(.enterOrReturn), .error, .edit, focus: .field,
                       hasResultArea: hasResultArea, fieldHasText: false) == .runErrorAction)
    }
    // The scroll keys follow the retained result area, and are unclaimed when
    // the error carries none.
    #expect(action(KeyChord(.pageDown), .error, focus: .result, hasResultArea: true) == .scroll(.pageDown))
    #expect(action(KeyChord(.pageDown), .error, focus: .result, hasResultArea: false) == nil)
}

@Test func theCardLayoutClaimsOnlyItsButtonAndEscape() {
    #expect(action(KeyChord(.enterOrReturn), .engineMissing, focus: .button) == .activateFocused)
    #expect(action(KeyChord(.character("c"), command: true), .engineMissing, focus: .button) == nil)
}

@Test func theNoticeSurfaceClaimsNothingButEscape() {
    #expect(action(KeyChord(.escape), .notice) == .close)
    #expect(action(KeyChord(.enterOrReturn), .notice) == nil)
    #expect(action(KeyChord(.tab), .notice) == nil)
}

// MARK: - Focus order (DESIGN §10)

/// M10a's Tab order (DESIGN decision 305): the field, then the two icons —
/// Tab from the field focuses them — then the capture button, the unsent
/// screenshot, any chip still drawn, the history, and the memory icon last,
/// so ⇧⇥ from the field is the ring's own step back to it. The context
/// line's stops are gone. Mutations: the memory icon first after the field;
/// the skills control back in the ring; the screenshot's stop left out.
@Test func tabOrderIsFieldThenIconsWithTheMemoryIconLast() {
    let order = FocusRing.order(
        state: .prompt, icons: PopoverIcon.allCases, hasMemoryIcon: true, chipCount: 1, hasResultArea: false,
        hasCaptureButton: true, hasUnsentAttachment: true, hasWhatsSent: true, hasConversation: true,
        hasHistory: true
    )
    #expect(order == [.field, .icon(.modelEffort), .icon(.pastConversations), .captureButton, .attachment,
                      .chip(0), .historyRow(0), .memoryIcon])
    #expect(FocusRing.next(from: .field, in: order) == .icon(.modelEffort))
    #expect(FocusRing.next(from: .field, in: order, forward: false) == .memoryIcon)
    for gone in [FocusTarget.whatsSent, .conversation, .skills, .memory] {
        #expect(!order.contains(gone), "\(gone) is a context-line stop, gone with the line")
    }
}

@Test func omittedControlsLeaveTheTabOrder() {
    // No memory icon with no note going, no screenshot stop with none
    // unsent, and no icons where none is drawn.
    let order = FocusRing.order(state: .prompt, chipCount: 2, hasResultArea: false)
    #expect(order == [.field, .chip(0), .chip(1)])
}

@Test func resultAndErrorHaveTheirOwnOrders() {
    // M4's two Result stops, then the icons and the Pin in the card's corner,
    // and the memory icon last (M10a).
    #expect(FocusRing.order(state: .result, chipCount: 5, hasResultArea: true) == [.field, .result])
    #expect(FocusRing.order(state: .result, icons: PopoverIcon.allCases, hasMemoryIcon: true, hasResultArea: true,
                            hasConversation: true)
        == [.field, .result, .icon(.modelEffort), .icon(.pastConversations), .conversation, .memoryIcon])
    #expect(FocusRing.order(state: .error, chipCount: 0, hasResultArea: false) == [.button, .field])
    // The icons are drawn below an error, so they are stops there too (the
    // seam review's finding).
    #expect(FocusRing.order(state: .error, icons: PopoverIcon.allCases, hasMemoryIcon: true, hasResultArea: false)
        == [.button, .field, .icon(.modelEffort), .icon(.pastConversations), .memoryIcon])
}

/// **Tab and ⇧⇥ walk every stop, both ways, from the field** — in Prompt,
/// below an answer and below an error, with every stop drawn (the seam
/// review's finding: ⇧⇥ from the field jumped to the last tag, and ⇧⇥ from
/// the first tag back to the field, so going backwards cycled and never
/// reached the icons; and the icons were no stop below an error). ⇧⇥ from the
/// field is the memory icon in Prompt and Result, and Error's `Back` to its
/// button (decision 62). Mutations: a ⇧⇥ special case from the field; the
/// icons out of the Error ring.
@Test func tabAndShiftTabWalkEveryStopFromTheField() {
    func walk(_ order: [FocusTarget], forward: Bool) -> [FocusTarget] {
        var seen: [FocusTarget] = []
        var focus = FocusTarget.field
        for _ in 0 ..< order.count {
            focus = FocusRing.next(from: focus, in: order, forward: forward)
            seen.append(focus)
        }
        return seen
    }
    let orders: [(PopoverState, [FocusTarget])] = [
        (.prompt, FocusRing.order(state: .prompt, icons: PopoverIcon.allCases, hasMemoryIcon: true, chipCount: 2,
                                  hasResultArea: false, hasCaptureButton: true, hasUnsentAttachment: true,
                                  hasHistory: true)),
        (.result, FocusRing.order(state: .result, icons: PopoverIcon.allCases, hasMemoryIcon: true,
                                  hasResultArea: true, hasCaptureButton: true, hasUnsentAttachment: true,
                                  hasConversation: true)),
        (.error, FocusRing.order(state: .error, icons: PopoverIcon.allCases, hasMemoryIcon: true,
                                 hasResultArea: true, hasCaptureButton: true, hasUnsentAttachment: true)),
    ]
    for (state, order) in orders {
        for forward in [true, false] {
            let seen = walk(order, forward: forward)
            #expect(Set(seen) == Set(order), "\(state), forward \(forward): reached \(seen) of \(order)")
            #expect(seen.last == .field, "\(state), forward \(forward): the walk comes home")
        }
        #expect(order.contains(.icon(.modelEffort)) && order.contains(.icon(.pastConversations)), "\(state)")
        // What the keys do with the ring: ⇥ and ⇧⇥ from the field are plain
        // ring steps, in every state.
        let context = KeyContext(state: state, mode: .edit, focus: .field, hasResultArea: state != .prompt,
                                 hasMemoryIcon: true, icons: PopoverIcon.allCases)
        #expect(KeyMap.action(for: KeyChord(.tab, shift: true), in: context) == .focusPrevious, "\(state)")
        #expect(KeyMap.action(for: KeyChord(.tab), in: context) == .focusNext, "\(state)")
        let back = FocusRing.next(from: .field, in: order, forward: false)
        #expect(back == (state == .error ? .button : .memoryIcon), "\(state): ⇧⇥ from the field is \(back)")
    }
}

/// Once a prompt is sent the rows read result → button → field top to bottom,
/// and Tab walks them in that order (decision 61). Read from the button, which
/// holds focus when an error appears: Tab goes down to the field the footer
/// calls `⇥ Prompt`, and ⇧Tab from the field comes back up to the button.
@Test func theTabOrderFollowsTheRowsBelowTheAnswer() {
    let error = FocusRing.order(state: .error, chipCount: 0, hasResultArea: true)
    #expect(error == [.button, .field, .result])
    #expect(FocusRing.next(from: .button, in: error) == .field)
    #expect(FocusRing.next(from: .field, in: error, forward: false) == .button)
    #expect(FocusRing.next(from: .result, in: error) == .button)

    // Streaming: the field, once text has arrived the answer to scroll, and
    // the Stop control (M5).
    #expect(FocusRing.order(state: .streaming, chipCount: 5, hasResultArea: true) == [.field, .result, .stopButton])
    let thinking = FocusRing.order(state: .streaming, chipCount: 5, hasResultArea: false)
    #expect(thinking == [.field, .stopButton])
    #expect(FocusRing.next(from: .field, in: thinking) == .stopButton)
    #expect(FocusRing.next(from: .stopButton, in: thinking) == .field)
}

/// ←/→ between the two icons (M10a); the memory icon is a group of one.
@Test func arrowsMoveBetweenTheIcons() {
    let icons = PopoverIcon.allCases
    #expect(FocusRing.withinGroup(from: .icon(.modelEffort), forward: true, chipCount: 0, icons: icons,
                                  hasSkills: false) == .icon(.pastConversations))
    #expect(FocusRing.withinGroup(from: .icon(.pastConversations), forward: true, chipCount: 0, icons: icons,
                                  hasSkills: false) == .icon(.pastConversations))
    #expect(FocusRing.withinGroup(from: .memoryIcon, forward: false, chipCount: 0, icons: icons, hasSkills: false)
        == .memoryIcon)
}

@Test func arrowsWrapWithinTheChipRow() {
    #expect(FocusRing.withinGroup(from: .chip(2), forward: true, chipCount: 3,
                                  hasSkills: true) == .chip(0))
    #expect(FocusRing.withinGroup(from: .chip(0), forward: false, chipCount: 3,
                                  hasSkills: true) == .chip(2))
    #expect(FocusRing.withinGroup(from: .whatsSent, forward: true, chipCount: 3,
                                  hasSkills: true, hasWhatsSent: true) == .skills)
    // With no skills control there is nowhere else to go.
    #expect(FocusRing.withinGroup(from: .whatsSent, forward: true, chipCount: 3,
                                  hasSkills: false, hasWhatsSent: true) == .whatsSent)
}

// MARK: - The unclaimed key reaches the field (DESIGN §4.3)

private func keyEvent(_ characters: String, keyCode: UInt16, flags: NSEvent.ModifierFlags = []) -> NSEvent? {
    NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
        windowNumber: 0, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
    )
}

@MainActor
@Test func aTypedCharacterIsTextEntryAndAChordIsNot() {
    // KeyMap claims nothing for a bare letter, and DESIGN §4.3's other half is
    // "Everything else reaches the panel's text field". Before this, a letter
    // typed with focus on a chip reached `NSWindow.keyDown`, beeped and was
    // lost.
    #expect(KeyMap.action(for: KeyChord(.character("a")), state: .prompt, mode: .edit,
                          focus: .chip(0)) == nil)

    guard let letter = keyEvent("a", keyCode: 0) else {
        Issue.record("could not build a key event")
        return
    }
    #expect(PopoverPanelController.isTextEntry(letter))

    // A ⌘ chord nothing claimed is left alone rather than forced into the field.
    guard let chord = keyEvent("v", keyCode: 9, flags: .command) else { return }
    #expect(!PopoverPanelController.isTextEntry(chord))

    // Function and navigation keys arrive as private-use scalars: they would
    // move the caret, not type.
    guard let arrow = keyEvent("\u{F701}", keyCode: 125) else { return }
    #expect(!PopoverPanelController.isTextEntry(arrow))

    // So do control characters (⌫, ⏎ — both claimed elsewhere anyway).
    guard let backspace = keyEvent("\u{7F}", keyCode: 51) else { return }
    #expect(!PopoverPanelController.isTextEntry(backspace))
}

// MARK: - M5's keys (DESIGN §4.3)

private let enter = KeyChord(.enterOrReturn)
private let space = KeyChord(.space)
private let delete = KeyChord(.delete)

private func m5(
    _ chord: KeyChord,
    _ state: PopoverState,
    _ mode: Mode = .edit,
    focus: FocusTarget = .field,
    hasResultArea: Bool = true,
    fieldHasText: Bool = false,
    hasUnsentAttachment: Bool = false,
    destination: Destination? = nil,
    canRegenerate: Bool = true,
    resultIsApplicable: Bool = true,
    endedUnderStop: Bool = false,
    list: PanelList? = nil,
    history: PanelList? = nil
) -> PopoverKeyAction? {
    KeyMap.action(for: chord, in: KeyContext(
        state: state, mode: mode, focus: focus, hasResultArea: hasResultArea, fieldHasText: fieldHasText,
        hasUnsentAttachment: hasUnsentAttachment, destination: destination, canRegenerate: canRegenerate,
        resultIsApplicable: resultIsApplicable, endedUnderStop: endedUnderStop, list: list, history: history
    ))
}

private let voices = PanelList(kind: .skills, rows: [
    PanelRow(id: "", title: "No voice"),
    PanelRow(id: "work", title: "Work email", isChecked: true, isDeletable: true),
    PanelRow(id: "gone", title: "Unreadable voice", isEnabled: false),
])

private let history = PanelList(kind: .history, rows: [
    PanelRow(id: "a", title: "Q3 budget reply", isDeletable: true, group: "Pinned"),
    PanelRow(id: "b", title: "Release notes", isDeletable: true, group: "Recent"),
])

/// Esc closes the open list before it closes anything else, so a user who
/// opened the voice list by mistake loses neither the popover nor a draft.
@Test func escClosesListFirst() {
    for state in [PopoverState.prompt, .result, .error] {
        #expect(m5(KeyChord(.escape), state, focus: .listRow(1), list: voices) == .closeList, "\(state)")
        #expect(m5(KeyChord(.character("."), command: true), state, focus: .listRow(1), list: voices) == .closeList)
        // Even with focus elsewhere: the list is what Esc ends first.
        #expect(m5(KeyChord(.escape), state, focus: .field, list: voices) == .closeList)
        // With nothing open, Esc closes the popover as before.
        #expect(m5(KeyChord(.escape), state, focus: .field) == .close)
    }
    // In Streaming too (DESIGN §9.3: What's sent opens while a turn streams,
    // `esc Close`): Esc and ⌘. close the list and leave the turn running,
    // and are Stop again once it is gone (the M5 review, finding 7).
    // Mutation: test Streaming before the list again.
    let whatsSent = PanelList(kind: .whatsSent, rows: [PanelRow(id: "route", title: "To Claude", isEnabled: false)])
    #expect(m5(KeyChord(.escape), .streaming, focus: .listRow(0), list: whatsSent) == .closeList)
    #expect(m5(KeyChord(.character("."), command: true), .streaming, focus: .listRow(0), list: whatsSent)
        == .closeList)
    #expect(m5(KeyChord(.escape), .streaming, focus: .field, list: whatsSent) == .closeList)
    #expect(m5(KeyChord(.escape), .streaming, focus: .field) == .interrupt)
    #expect(m5(KeyChord(.escape), .streaming, focus: .stopButton) == .interrupt)
    // A row asking a question is answered "keep" first, in every state.
    var confirming = voices
    confirming.requestConfirmation(rowID: "work", text: "Forget 'Work email'?")
    #expect(m5(KeyChord(.escape), .streaming, focus: .listRow(1), list: confirming) == .cancelConfirmation)
}

@Test func theOpenListOwnsItsKeys() {
    #expect(m5(KeyChord(.downArrow), .prompt, focus: .listRow(0), list: voices) == .moveInList(forward: true))
    #expect(m5(KeyChord(.upArrow), .result, focus: .listRow(1), list: voices) == .moveInList(forward: false))
    #expect(m5(enter, .prompt, focus: .listRow(1), list: voices) == .pickListRow)
    #expect(m5(space, .prompt, focus: .listRow(1), list: voices) == .pickListRow)
    // A disabled row is drawn and read, and ⏎ on it does nothing.
    #expect(m5(enter, .prompt, focus: .listRow(2), list: voices) == .inert)
    #expect(m5(space, .prompt, focus: .listRow(2), list: voices) == .inert)
    // ⌫ asks to remove a deletable row only.
    #expect(m5(delete, .prompt, focus: .listRow(1), list: voices) == .deleteListRow)
    #expect(m5(delete, .prompt, focus: .listRow(0), list: voices) == .inert)
    // Tab leaves the list; a typed letter reaches the field.
    #expect(m5(KeyChord(.tab), .prompt, focus: .listRow(1), list: voices) == .closeList)
    #expect(m5(KeyChord(.character("a")), .prompt, focus: .listRow(1), list: voices) == nil)
    // ⏎ on a list row is never the answer's write.
    #expect(m5(enter, .result, focus: .listRow(1), list: voices) == .pickListRow)
}

/// A row asking to confirm a removal answers ⏎ (forget) and Esc (keep), and
/// swallows the keys that could forget it by accident.
@Test func aConfirmingRowAnswersReturnAndEscOnly() {
    var confirming = voices
    confirming.requestConfirmation(rowID: "work", text: "Forget 'Work email'?")
    #expect(m5(enter, .prompt, focus: .listRow(1), list: confirming) == .confirmRow)
    #expect(m5(KeyChord(.escape), .prompt, focus: .listRow(1), list: confirming) == .cancelConfirmation)
    #expect(m5(space, .prompt, focus: .listRow(1), list: confirming) == .inert)
    #expect(m5(delete, .prompt, focus: .listRow(1), list: confirming) == .inert)

    var forgetting = history
    forgetting.requestConfirmation(rowID: "b", text: "Forget 'Release notes'?")
    #expect(m5(enter, .prompt, .compose, focus: .historyRow(1), history: forgetting) == .confirmRow)
    #expect(m5(KeyChord(.escape), .prompt, .compose, focus: .historyRow(1), history: forgetting)
        == .cancelConfirmation)
}

/// ↓ enters the history only from an **empty** field: with text in it, ↓ is
/// the caret's own line movement in a multi-line field.
@Test func downEntersHistoryOnlyFromEmptyField() {
    #expect(m5(KeyChord(.downArrow), .prompt, .compose, focus: .field, history: history) == .enterHistory)
    #expect(m5(KeyChord(.downArrow), .prompt, .compose, focus: .field, fieldHasText: true, history: history) == nil)
    // No history, or a state that does not show it: the field's own key.
    #expect(m5(KeyChord(.downArrow), .prompt, .compose, focus: .field) == nil)
    #expect(m5(KeyChord(.downArrow), .prompt, .compose, focus: .field,
               history: PanelList(kind: .history, rows: [])) == nil)
    #expect(m5(KeyChord(.downArrow), .result, .compose, focus: .field, history: history) == nil)
}

/// …nor while an input method composes there: the field is empty to the
/// model, which never holds marked text, and ↓ steps through the input
/// method's candidates (the M5 review, finding 8). Mutation: drop
/// `fieldIsComposing` from the ↓ rule.
@Test func downIsTheInputMethodsWhileItComposes() {
    let composing = KeyContext(state: .prompt, mode: .compose, focus: .field, history: history,
                               fieldIsComposing: true)
    #expect(KeyMap.action(for: KeyChord(.downArrow), in: composing) == nil)
    var committed = composing
    committed.fieldIsComposing = false
    #expect(KeyMap.action(for: KeyChord(.downArrow), in: committed) == .enterHistory)
}

@Test func theHistoryRowsOwnTheirKeys() {
    #expect(m5(KeyChord(.upArrow), .prompt, .ask, focus: .historyRow(0), history: history)
        == .moveInHistory(forward: false))
    #expect(m5(KeyChord(.downArrow), .prompt, .ask, focus: .historyRow(0), history: history)
        == .moveInHistory(forward: true))
    #expect(m5(enter, .prompt, .ask, focus: .historyRow(1), history: history) == .openHistoryRow)
    #expect(m5(delete, .prompt, .ask, focus: .historyRow(1), history: history) == .forgetHistoryRow)
    #expect(m5(KeyChord(.tab), .prompt, .ask, focus: .historyRow(1), history: history) == .focusNext)
    // Esc from a history row closes the popover, as from any Prompt control.
    #expect(m5(KeyChord(.escape), .prompt, .ask, focus: .historyRow(1), history: history) == .close)
}

/// A row still `Finishing…`, or one whose file cannot be read, opens nothing
/// (DESIGN decisions L6, 82; lane C's seam request): ⏎ and ␣ on it are
/// claimed and do nothing, and ⌫ still forgets it. Until now ⏎ there was
/// `openHistoryRow`, which `ConversationBook.openRow` had to ignore, under a
/// footer that said `⏎ Open`. Mutation: open every row.
@Test func aDisabledHistoryRowOpensNothing() {
    var rows = history
    rows.rows.append(PanelRow(id: "c", title: "Finishing", status: "Finishing…", isEnabled: false,
                              isDeletable: true, group: "Recent"))
    #expect(m5(enter, .prompt, .ask, focus: .historyRow(2), history: rows) == .inert)
    #expect(m5(space, .prompt, .ask, focus: .historyRow(2), history: rows) == .inert)
    #expect(m5(KeyChord(.enterOrReturn, shift: true), .prompt, .ask, focus: .historyRow(2), history: rows) == .inert)
    #expect(m5(delete, .prompt, .ask, focus: .historyRow(2), history: rows) == .forgetHistoryRow)
    #expect(m5(KeyChord(.upArrow), .prompt, .ask, focus: .historyRow(2), history: rows)
        == .moveInHistory(forward: false))
    // Asked to forget, it answers ⏎ as any row does.
    rows.requestConfirmation(rowID: "c", text: "Forget 'Finishing'?")
    #expect(m5(enter, .prompt, .ask, focus: .historyRow(2), history: rows) == .confirmRow)
    // The enabled rows open as before.
    #expect(m5(enter, .prompt, .ask, focus: .historyRow(1), history: rows) == .openHistoryRow)
    #expect(m5(space, .prompt, .ask, focus: .historyRow(1), history: rows) == .openHistoryRow)
}

/// ⌫ and ⌦ remove the unsent screenshot whose thumbnail has focus — and only
/// they do. ⏎ and ␣ there are claimed and discarded: everywhere else in the
/// popover ⏎ means "send" or "go", and a user who Tabbed onto the picture
/// and pressed it to send would have lost the capture with no footer naming
/// the key (the 2026-10-07 review). The footer names ⌫, and VoiceOver offers
/// `Remove`.
@Test func deleteRemovesAttachment() {
    for key in [KeyChord(.delete), KeyChord(.forwardDelete)] {
        #expect(m5(key, .prompt, .ask, focus: .attachment, hasUnsentAttachment: true) == .removeAttachment)
    }
    #expect(m5(enter, .prompt, .ask, focus: .attachment, hasUnsentAttachment: true) == .inert)
    #expect(m5(space, .prompt, .ask, focus: .attachment, hasUnsentAttachment: true) == .inert)
    // ⌫ in the field is the field's own.
    #expect(m5(delete, .prompt, .ask, focus: .field, hasUnsentAttachment: true) == nil)
}

/// A capture taken from Result or Error for a follow-up is removable there
/// too (DESIGN decision L1), by the same keys.
@Test func deleteRemovesAttachmentInResult() {
    for state in [PopoverState.result, .error] {
        for key in [delete, KeyChord(.forwardDelete)] {
            #expect(m5(key, state, focus: .attachment, hasUnsentAttachment: true) == .removeAttachment,
                    "\(state), \(key.key)")
        }
        for key in [enter, space] {
            #expect(m5(key, state, focus: .attachment, hasUnsentAttachment: true) == .inert,
                    "\(state), \(key.key)")
        }
    }
}

/// L22: an unsent screenshot is something to send. ⏎ in an empty field below
/// an answer sends it as a follow-up — never applies the answer, which would
/// end the session and drop the capture unseen.
@Test func returnWithUnsentAttachmentSendsInsteadOfApplying() {
    for mode in Mode.allCases {
        #expect(m5(enter, .result, mode, focus: .field, hasUnsentAttachment: true) == .sendFollowUp, "\(mode)")
        #expect(m5(enter, .result, mode, focus: .result, hasUnsentAttachment: true) == .sendFollowUp, "\(mode)")
        // ⌘⏎ Insert is not offered over it either.
        #expect(m5(KeyChord(.enterOrReturn, command: true), .result, mode, focus: .field,
                   hasUnsentAttachment: true) == nil, "\(mode)")
    }
    // Without one, ⏎ is the answer's own, as in M4.
    #expect(m5(enter, .result, focus: .field) == .primaryAction)
    // In Prompt it is the first turn's send.
    #expect(m5(enter, .prompt, .ask, focus: .field, hasUnsentAttachment: true) == .send)
}

/// …and in Error it sends — a follow-up over a retained answer, a new turn
/// otherwise — never the error's action, which could leave the popover.
@Test func returnWithUnsentAttachmentInErrorSends() {
    #expect(m5(enter, .error, focus: .field, hasResultArea: true, hasUnsentAttachment: true) == .sendFollowUp)
    #expect(m5(enter, .error, focus: .field, hasResultArea: false, hasUnsentAttachment: true) == .send)
    // The button is still the button's.
    #expect(m5(enter, .error, focus: .button, hasUnsentAttachment: true) == .runErrorAction)
    // Without a screenshot an empty field runs the action, as before.
    #expect(m5(enter, .error, focus: .field, hasResultArea: true) == .runErrorAction)
}

/// `show` writes nothing: ⏎ is Done — never Copy.
@Test func returnOnShowWritesNothing() {
    for mode in Mode.allCases {
        #expect(m5(enter, .result, mode, focus: .field, destination: .show) == .done, "\(mode)")
        #expect(m5(enter, .result, mode, focus: .result, destination: .show) == .done, "\(mode)")
        // ⌘⏎ Insert is not offered on an answer that is only shown.
        #expect(m5(KeyChord(.enterOrReturn, command: true), .result, mode, focus: .field, destination: .show)
            == nil, "\(mode)")
    }
    // A typed follow-up is still a follow-up, and an unsent screenshot is
    // still sent.
    #expect(m5(enter, .result, focus: .field, fieldHasText: true, destination: .show) == .sendFollowUp)
    #expect(m5(enter, .result, focus: .field, hasUnsentAttachment: true, destination: .show) == .sendFollowUp)
    // Every other destination is the primary action.
    for destination in [Destination.replace, .insert, .copy] {
        #expect(m5(enter, .result, focus: .field, destination: destination) == .primaryAction)
    }
}

@Test func theCaptureButtonAndTheContextControlsTakeReturnAndSpace() {
    for state in [PopoverState.prompt, .result, .error] {
        #expect(m5(enter, state, focus: .captureButton) == .startCapture, "\(state)")
        #expect(m5(space, state, focus: .captureButton) == .startCapture, "\(state)")
    }
    for state in [PopoverState.prompt, .result] {
        #expect(m5(enter, state, focus: .whatsSent) == .showWhatsSent, "\(state)")
        #expect(m5(space, state, focus: .whatsSent) == .showWhatsSent, "\(state)")
        #expect(m5(enter, state, focus: .conversation) == .openConversationControl, "\(state)")
        #expect(m5(space, state, focus: .conversation) == .openConversationControl, "\(state)")
        // The voice control chooses a voice — in Result too, where ⏎ on it
        // must never apply the answer.
        #expect(m5(enter, state, focus: .skills) == .activateFocused, "\(state)")
    }
    // ←/→ move among the context-line controls in Result as in Prompt.
    #expect(m5(KeyChord(.rightArrow), .result, focus: .whatsSent) == .moveWithinGroup(forward: true))
}

/// The Stop control is pressed by ␣ — the key that presses a focused button
/// on macOS — and by a click. ⏎ on it stays inert like the rest of
/// Streaming: the turn's end moves focus to the field, where ⏎ is the
/// answer's write, so a second ⏎ meant for Stop Replaced the selection with
/// the partial answer (the 2026-10-07 review).
@Test func theStopControlTakesSpaceNotReturn() {
    #expect(m5(space, .streaming, focus: .stopButton) == .interrupt)
    #expect(m5(enter, .streaming, focus: .stopButton) == .inert)
    #expect(m5(KeyChord(.enterOrReturn, shift: true), .streaming, focus: .stopButton) == .inert)
    // Elsewhere in Streaming ⏎ stays inert.
    #expect(m5(enter, .streaming, focus: .field) == .inert)
    #expect(m5(enter, .streaming, focus: .result) == .inert)
}

/// A turn that ended while Stop had focus: the first ⏎ was meant for Stop.
/// It neither applies the answer nor runs the error's action — but a typed
/// follow-up is still sent, and the key after it is ordinary again.
@Test func theFirstReturnAfterATurnEndedUnderStopWritesNothing() {
    for destination in Destination.allCases {
        #expect(m5(enter, .result, focus: .field, destination: destination, endedUnderStop: true) == .inert,
                "\(destination)")
        #expect(m5(enter, .result, focus: .result, destination: destination, endedUnderStop: true) == .inert,
                "\(destination)")
        #expect(m5(enter, .result, focus: .field, destination: destination, endedUnderStop: false) != .inert,
                "\(destination)")
    }
    #expect(m5(enter, .error, focus: .field, endedUnderStop: true) == .inert)
    #expect(m5(enter, .error, focus: .field, endedUnderStop: false) == .runErrorAction)
    // Words typed after the stop are something to send.
    #expect(m5(enter, .result, focus: .field, fieldHasText: true, endedUnderStop: true) == .sendFollowUp)
    #expect(m5(enter, .error, focus: .field, hasResultArea: false, fieldHasText: true, endedUnderStop: true)
        == .send)
}

/// …and a screenshot waiting unsent does not override it (the M5 review,
/// finding 9). `Try again` replays the failed turn's own images and leaves a
/// capture drawn in Error unsent; a ⏎ meant for Stop as that turn ended sent
/// the capture as a follow-up and spent a turn. The first ⏎ stays inert in
/// Result and in Error, with or without a retained answer; the key after it
/// sends the screenshot as before, and words typed after the stop still go,
/// the screenshot with them. Mutation: check the screenshot before
/// `endedUnderStop` again, in either table.
@Test func theFirstReturnAfterStopIsInertOverAnUnsentScreenshotToo() {
    for focus in [FocusTarget.field, .result] {
        #expect(m5(enter, .result, focus: focus, hasUnsentAttachment: true, endedUnderStop: true) == .inert,
                "Result, \(focus)")
    }
    #expect(m5(enter, .error, focus: .field, hasResultArea: true, hasUnsentAttachment: true,
               endedUnderStop: true) == .inert)
    #expect(m5(enter, .error, focus: .result, hasResultArea: true, hasUnsentAttachment: true,
               endedUnderStop: true) == .inert)
    #expect(m5(enter, .error, focus: .field, hasResultArea: false, hasUnsentAttachment: true,
               endedUnderStop: true) == .inert)
    // The next ⏎ — `endedUnderStop` gone with the first key — sends it.
    #expect(m5(enter, .result, focus: .field, hasUnsentAttachment: true) == .sendFollowUp)
    #expect(m5(enter, .error, focus: .field, hasResultArea: false, hasUnsentAttachment: true) == .send)
    // Words typed after the stop are something to send.
    #expect(m5(enter, .result, focus: .field, fieldHasText: true, hasUnsentAttachment: true,
               endedUnderStop: true) == .sendFollowUp)
    #expect(m5(enter, .error, focus: .field, hasResultArea: true, fieldHasText: true, hasUnsentAttachment: true,
               endedUnderStop: true) == .sendFollowUp)
    // …from the answer too, where a draft goes with the screenshot.
    #expect(m5(enter, .result, focus: .result, fieldHasText: true, hasUnsentAttachment: true,
               endedUnderStop: true) == .sendFollowUp)
}

/// A recalled answer has no turn to regenerate (DESIGN decision L4): ⌘R is
/// not claimed.
@Test func commandRIsNotClaimedWithoutATurnToRepeat() {
    let commandR = KeyChord(.character("r"), command: true)
    #expect(m5(commandR, .result, focus: .field, canRegenerate: false) == nil)
    #expect(m5(commandR, .result, focus: .field, canRegenerate: true) == .regenerate)
}

/// ⌘R repeats the last turn, which does not carry a screenshot drawn since —
/// so while one waits unsent ⌘R is not claimed, as ⌘⏎ is not (L22). The
/// footer offers `⏎ Send screenshot` and nothing else that acts.
@Test func commandRIsNotClaimedOverAnUnsentScreenshot() {
    let commandR = KeyChord(.character("r"), command: true)
    for focus in [FocusTarget.field, .result] {
        #expect(m5(commandR, .result, focus: focus, hasUnsentAttachment: true) == nil, "\(focus)")
        #expect(m5(commandR, .result, focus: focus, fieldHasText: true, hasUnsentAttachment: true) == nil)
        #expect(m5(commandR, .result, focus: focus, hasUnsentAttachment: false) == .regenerate)
    }
}

/// A recalled answer that did not finish can be read and copied, never
/// written (DESIGN decision 65): ⏎ offers no write where its destination
/// would write into a document, and ⌘⏎ Insert is not claimed. ⏎ still
/// copies where the destination is Copy, and `Done` still closes.
@Test func anUnfinishedRecalledAnswerOffersNoWrite() {
    let commandReturn = KeyChord(.enterOrReturn, command: true)
    for mode in Mode.allCases {
        for focus in [FocusTarget.field, .result] {
            let unfinished = m5(enter, .result, mode, focus: focus, canRegenerate: false, resultIsApplicable: false)
            switch Destination.default(for: mode) {
            case .replace, .insert: #expect(unfinished == .inert, "\(mode), \(focus)")
            case .copy: #expect(unfinished == .primaryAction, "\(mode), \(focus)")
            case .show: #expect(unfinished == .done, "\(mode), \(focus)")
            }
            #expect(m5(commandReturn, .result, mode, focus: focus, resultIsApplicable: false) == nil,
                    "\(mode), \(focus)")
        }
        #expect(m5(enter, .result, mode, focus: .field, destination: .show, resultIsApplicable: false) == .done)
    }
    // A finished one is applied as before.
    #expect(m5(enter, .result, .compose, focus: .field, canRegenerate: false) == .primaryAction)
    #expect(m5(commandReturn, .result, .compose, focus: .field, canRegenerate: false) == .insert)
}

/// What's sent is a disclosure, not a choice: its rows answer ⏎ and ␣ with
/// nothing, as its footer (`esc Close`) says.
@Test func whatsSentRowsPickNothing() {
    let whatsSent = PanelList(kind: .whatsSent, rows: [
        PanelRow(id: "selection", title: "142 words of the selection"),
        PanelRow(id: "app", title: "Mail — 'Re: Q3 budget'"),
    ])
    #expect(m5(enter, .prompt, focus: .listRow(0), list: whatsSent) == .inert)
    #expect(m5(space, .result, focus: .listRow(1), list: whatsSent) == .inert)
    #expect(m5(KeyChord(.downArrow), .prompt, focus: .listRow(0), list: whatsSent) == .moveInList(forward: true))
    #expect(m5(KeyChord(.escape), .prompt, focus: .listRow(0), list: whatsSent) == .closeList)
}

/// ⌫ and ⌦ are claimed only bare: ⌥⌫, ⌃⌫ and ⌘⌫ are the field's word and
/// line deletions, and read as ⌫ they removed the screenshot from the
/// thumbnail or asked to forget a list row.
@MainActor
@Test func onlyABareDeleteIsReadAsDelete() {
    for keyCode: UInt16 in [51, 117] {
        let character = keyCode == 51 ? "\u{7F}" : "\u{F728}"
        let bare = keyEvent(character, keyCode: keyCode).flatMap(KeyChord.init(event:))
        #expect(bare?.key == (keyCode == 51 ? .delete : .forwardDelete), "\(keyCode)")
        for flags: NSEvent.ModifierFlags in [.option, .control, .command, [.option, .shift]] {
            let chord = keyEvent(character, keyCode: keyCode, flags: flags).flatMap(KeyChord.init(event:))
            #expect(chord == nil, "\(keyCode) with \(flags.rawValue) was read as \(String(describing: chord))")
        }
    }
}

/// The stops join the ring only while what they stand for is drawn: the
/// capture button, the unsent screenshot, the history, the icons and the
/// memory icon. With no tag in the field (the owner's 2026-11-23 call), the
/// unsent screenshot's preview above the field is its stop again, so ⌫ can
/// remove it before it is sent (T18). Mutation: `.attachment` out of the
/// ring.
@MainActor
@Test func theStopsJoinTheRingOnlyWhenDrawn() {
    let prompt = FocusRing.order(state: .prompt, chipCount: 1, hasResultArea: false, hasCaptureButton: true,
                                 hasWhatsSent: true, hasConversation: true, hasHistory: true)
    #expect(prompt == [.field, .captureButton, .chip(0), .historyRow(0)])
    let error = FocusRing.order(state: .error, chipCount: 0, hasResultArea: true, hasCaptureButton: true)
    #expect(error == [.button, .field, .captureButton, .result])
    // Tab from any history row leaves the history.
    #expect(FocusRing.next(from: .historyRow(1), in: prompt) == .field)

    // An unsent screenshot is a stop, and ⌫ there removes it; a sent one is
    // no stop.
    let model = PopoverFixtures.model(for: .resultScreenshot)
    #expect(model.hasUnsentAttachment == model.focusOrder.contains(.attachment))
    #expect(KeyMap.action(for: KeyChord(.delete), in: KeyContext(state: .prompt, mode: .edit, focus: .attachment,
                                                                hasUnsentAttachment: true)) == .removeAttachment)
    let unsent = FocusRing.order(state: .prompt, hasResultArea: false, hasCaptureButton: true,
                                 hasUnsentAttachment: true)
    #expect(unsent == [.field, .captureButton, .attachment])
}

// MARK: - M9's seam

/// With no conversation held — `rememberOffer` `.none`, as every context
/// here has it — ⌘S means what it meant before M9: nothing in Prompt,
/// Result and Error, Streaming's inert away from the field, and never
/// `.remember`. Lane M claims it in Result only while a conversation is held
/// (`MemoryKeyTests.commandSIsClaimedOnlyOnAnAnswerWhoseConversationIsHeld`).
/// Its action acts, so a held ⌘S drafts once
/// (`theActionsARepeatMayDoAgainMoveScrollOrType`). Mutation: claim ⌘S in
/// Result whatever the offer.
@Test func commandSIsUnclaimedWithNoConversationHeld() {
    let commandS = KeyChord(.character("s"), command: true)
    let focuses: [FocusTarget] = [.field, .result, .button, .chip(0), .skills, .memory, .whatsSent,
                                  .conversation, .captureButton, .stopButton]
    for state in [PopoverState.prompt, .streaming, .result, .error] {
        for focus in focuses {
            let context = KeyContext(state: state, mode: .edit, focus: focus)
            let pressed = KeyMap.action(for: commandS, in: context)
            #expect(pressed != .remember, "⌘S is claimed in \(state) on \(focus)")
            #expect(KeyMap.action(for: commandS, in: context, isRepeat: true) != .remember)
            switch state {
            case .streaming: #expect(pressed == (focus == .field ? nil : .inert), "\(state) \(focus)")
            default: #expect(pressed == nil, "⌘S is claimed in \(state) on \(focus): \(String(describing: pressed))")
            }
        }
    }
    #expect(!PopoverKeyAction.remember.repeatsWhileHeld)
}

/// M9's `Memory · n` control left the ring with the context line (M10a): the
/// memory icon at the field's right end is its stop, the ring's last. ⏎ and
/// ␣ on the control, where a view still draws one, still activate it.
@MainActor
@Test func theMemoryControlIsNoLongerAStop() {
    for state in [PopoverState.prompt, .result] {
        #expect(!FocusRing.order(state: state, chipCount: 1, hasResultArea: state == .result).contains(.memory))
        let context = KeyContext(state: state, mode: .edit, focus: .memory)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: context) == .activateFocused)
        #expect(KeyMap.action(for: KeyChord(.space), in: context) == .activateFocused)
    }
}
