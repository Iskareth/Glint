//  HeldKeyTests.swift — a held key acts once (M6b, C1 and the M6b review).
//
//  A key held down repeats, and the repeats arrive as ordinary key events with
//  `isARepeat` set. Nothing read that flag until M6b, so a ⏎ that sent a
//  prompt and was still held when the answer finished — a turn can be a
//  second long — came round again as Result's ⏎: Replace, on a press the user
//  made for the send. Likewise ⌘⏎ (Insert), ⌘C (Copy) and ⌘R (Regenerate).
//  The review then found the same in every other activation: ␣ on a focused
//  control is its press, and a held ␣ pasted again on `Paste`, asked to
//  forget on `Pin` and flipped `+ context` once per repeat.
//
//  The rule (`KeyMap.action(for:in:isRepeat:)`): a repeated ⏎, ⌘⏎, ⌘C or ⌘R
//  is a **claimed** `.inert` in every state — claimed, because an unclaimed ⏎
//  in the field types a newline, and a held one would type a stream of them —
//  and so is the repeat of any other key whose press acts
//  (`PopoverKeyAction.repeatsWhileHeld`). A repeat that moves focus, moves in
//  a list or the history, scrolls or types is the press again: a repeated
//  ⇧⏎ is still the field's newline, a held ␣ in the field types spaces, a
//  held ↓ keeps moving through the history. The repeat is carried beside the
//  chord, never in it: `KeyChord` is compared whole, and ↓'s claim from the
//  field matches `KeyChord(.downArrow)`.
//
//  The review's round 2 found the table answering too late: a press that
//  moves the keyboard sends the rest of its hold where the table never looks
//  — ⌫ on the screenshot's thumbnail removed it, moved focus to the field
//  and then deleted the draft. So a press that acts spends its hold
//  (`KeyHold`): until the next press no repeat reaches the table or the
//  field. Two layers, then: the hold for a press the panel saw, the table
//  for a repeat whose press it did not, or that did not act where it was
//  pressed and is held into a place where it would.
//
//  Ungated, all of it: the table's value per state, the router, and every
//  way a key reaches it — the field's `keyDown` → `doCommandBy` → `onReturn`
//  (in an off-screen window that is never made key or shown), the panel's
//  `keyDown` / `performKeyEquivalent` (no window shown at all), and the
//  panel's `sendEvent` with the popover in it (`hosted`, never shown).

import AppKit
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - The table

private let returnKey = KeyChord(.enterOrReturn)
private let shiftReturn = KeyChord(.enterOrReturn, shift: true)
private let commandReturn = KeyChord(.enterOrReturn, command: true)
private let shiftCommandReturn = KeyChord(.enterOrReturn, command: true, shift: true)
private let commandC = KeyChord(.character("c"), command: true)
private let shiftCommandC = KeyChord(.character("c"), command: true, shift: true)
private let commandR = KeyChord(.character("r"), command: true)

/// The keys that write, send, copy or regenerate when pressed once.
private let actingChords = [returnKey, commandReturn, shiftCommandReturn, commandC, shiftCommandC, commandR]

/// Keys whose repeat depends on what the press does where it lands: it
/// moves, scrolls or types in some contexts and acts in others.
private let otherChords = [
    shiftReturn, KeyChord(.downArrow), KeyChord(.upArrow), KeyChord(.tab), KeyChord(.tab, shift: true),
    KeyChord(.space), KeyChord(.character("a")), KeyChord(.delete), KeyChord(.escape),
    KeyChord(.character("1"), command: true), KeyChord(.pageDown), KeyChord(.leftArrow),
]

private let history = PanelList(kind: .history, rows: [
    PanelRow(id: "a", title: "Earlier", isEnabled: true, isDeletable: true),
    PanelRow(id: "b", title: "Older", isEnabled: true, isDeletable: true),
], focusedIndex: 0)

private let voices = PanelList(kind: .skills, rows: [
    PanelRow(id: "v", title: "Work email", isEnabled: true, isDeletable: false),
], focusedIndex: 0)

/// Every state, with the focuses and contents in which ⏎ means something
/// different.
private let contexts: [(String, KeyContext)] = [
    ("prompt/field", KeyContext(state: .prompt, mode: .edit, focus: .field, fieldHasText: true)),
    ("prompt/empty field", KeyContext(state: .prompt, mode: .edit, focus: .field)),
    ("prompt/chip", KeyContext(state: .prompt, mode: .edit, focus: .chip(0))),
    ("prompt/skills", KeyContext(state: .prompt, mode: .edit, focus: .skills)),
    ("prompt/history row", KeyContext(state: .prompt, mode: .compose, focus: .historyRow(1), history: history)),
    ("prompt/list row", KeyContext(state: .prompt, mode: .edit, focus: .listRow(0), list: voices)),
    ("streaming/field", KeyContext(state: .streaming, mode: .edit, focus: .field)),
    ("streaming/result", KeyContext(state: .streaming, mode: .edit, focus: .result)),
    ("streaming/stop", KeyContext(state: .streaming, mode: .edit, focus: .stopButton)),
    ("result/empty field", KeyContext(state: .result, mode: .edit, focus: .field, insertAvailable: true)),
    ("result/typed field", KeyContext(state: .result, mode: .edit, focus: .field, fieldHasText: true)),
    ("result/selection", KeyContext(state: .result, mode: .read, focus: .field, insertAvailable: true,
                                    fieldHasText: true, fieldHasSelection: true)),
    ("result/answer", KeyContext(state: .result, mode: .edit, focus: .result)),
    ("result/copy", KeyContext(state: .result, mode: .ask, focus: .field, destination: .copy)),
    ("result/show", KeyContext(state: .result, mode: .edit, focus: .field, destination: .show)),
    ("result/voice", KeyContext(state: .result, mode: .edit, focus: .skills)),
    ("error/field", KeyContext(state: .error, mode: .edit, focus: .field, errorButtonTitle: "Try again")),
    ("error/button", KeyContext(state: .error, mode: .edit, focus: .button, errorButtonTitle: "Try again")),
    ("error/answer", KeyContext(state: .error, mode: .edit, focus: .result)),
    ("error/selection", KeyContext(state: .error, mode: .edit, focus: .field, fieldHasText: true,
                                   fieldHasSelection: true)),
    ("engine missing", KeyContext(state: .engineMissing, mode: .edit, focus: .button)),
    ("notice", KeyContext(state: .notice, mode: .edit, focus: .field)),
]

@Test func aRepeatedActingKeyIsAClaimedInertInEveryState() {
    // The premise: pressed once, these keys act in these contexts — so the
    // repeat's `.inert` below is the rule, not the table already saying it.
    #expect(KeyMap.action(for: returnKey, in: contexts[9].1) == .primaryAction)
    #expect(KeyMap.action(for: commandReturn, in: contexts[9].1) == .insert)
    #expect(KeyMap.action(for: commandR, in: contexts[9].1) == .regenerate)
    #expect(KeyMap.action(for: commandC, in: contexts[12].1) == .copy)
    #expect(KeyMap.action(for: returnKey, in: contexts[0].1) == .send)
    #expect(KeyMap.action(for: returnKey, in: contexts[4].1) == .openHistoryRow)

    for (name, context) in contexts {
        for chord in actingChords {
            #expect(KeyMap.action(for: chord, in: context, isRepeat: true) == .inert,
                    "\(name): a held \(chord) did not come back inert")
        }
    }
}

@Test func everyOtherKeyRepeatsUnlessItsPressActs() {
    // A repeat is the press again where the press moves, scrolls or types,
    // unclaimed where the press is, and a claimed `.inert` where it acts.
    for (name, context) in contexts {
        for chord in otherChords {
            let press = KeyMap.action(for: chord, in: context)
            let expected = press.map { $0.repeatsWhileHeld ? $0 : PopoverKeyAction.inert }
            #expect(KeyMap.action(for: chord, in: context, isRepeat: true) == expected,
                    "\(name): a held \(chord) is not its press's repeat")
        }
    }
    // By name, so the rule above is not only checked against itself.
    // ⇧⏎ is the field's newline, held or not; ↓ keeps moving through the
    // history and the field's caret; Tab keeps moving focus; ␣ types in the
    // field and pages down the answer, and presses a control once; Esc
    // closes once.
    #expect(KeyMap.action(for: shiftReturn, in: contexts[0].1, isRepeat: true) == .newline)
    #expect(KeyMap.action(for: shiftReturn, in: contexts[9].1, isRepeat: true) == .newline)
    #expect(KeyMap.action(for: KeyChord(.downArrow), in: contexts[4].1, isRepeat: true)
        == .moveInHistory(forward: true))
    #expect(KeyMap.action(for: KeyChord(.tab), in: contexts[9].1, isRepeat: true) == .focusNext)
    #expect(KeyMap.action(for: KeyChord(.space), in: contexts[1].1, isRepeat: true) == nil)
    #expect(KeyMap.action(for: KeyChord(.space), in: contexts[12].1, isRepeat: true) == .scroll(.pageDown))
    #expect(KeyMap.action(for: KeyChord(.space), in: contexts[17].1) == .activateFocused)
    #expect(KeyMap.action(for: KeyChord(.space), in: contexts[17].1, isRepeat: true) == .inert)
    #expect(KeyMap.action(for: KeyChord(.escape), in: contexts[9].1) == .close)
    #expect(KeyMap.action(for: KeyChord(.escape), in: contexts[9].1, isRepeat: true) == .inert)
}

@Test func aKeyPressedOnceIsAnsweredAsBefore() {
    // `isRepeat` defaults to false, and false is the table as it was.
    for (name, context) in contexts {
        for chord in actingChords + otherChords {
            #expect(KeyMap.action(for: chord, in: context, isRepeat: false)
                == KeyMap.action(for: chord, in: context), "\(name): \(chord)")
        }
    }
}

// MARK: - The router

@MainActor
private final class CallbackLog {
    var events: [String] = []
}

@MainActor
private func wired(_ scenario: PopoverFixtures.Scenario) -> (SessionModel, PopoverKeyRouter, CallbackLog) {
    let model = PopoverFixtures.model(for: scenario)
    let log = CallbackLog()
    model.callbacks = PopoverCallbacks(
        send: { log.events.append("send:\($0)") },
        sendFollowUp: { log.events.append("followUp:\($0)") },
        runChip: { chip, typed in log.events.append("chip:\(chip.title):\(typed)") },
        primaryAction: { log.events.append("primary") },
        insert: { log.events.append("insert") },
        copy: { log.events.append("copy") },
        regenerate: { log.events.append("regenerate") },
        interrupt: { log.events.append("interrupt") },
        dismiss: { log.events.append("dismiss:\($0)") },
        runErrorAction: { log.events.append("error:\($0)") }
    )
    return (model, PopoverKeyRouter(model: model), log)
}

@MainActor
@Test func theRouterClaimsAHeldKeyAndRunsNothing() {
    let (model, router, log) = wired(.result)
    for chord in actingChords {
        #expect(router.handle(chord, isRepeat: true), "a held \(chord) was not claimed")
        #expect(router.handleFromField(chord, isRepeat: true), "a held \(chord) from the field was not claimed")
    }
    #expect(log.events.isEmpty, "a held key acted: \(log.events)")
    // A held ⇧⏎ is still the field's to type.
    #expect(!router.handleFromField(shiftReturn, isRepeat: true))
    // And the same key pressed afresh is the answer's write.
    model.focusField()
    #expect(router.handleFromField(returnKey))
    #expect(log.events == ["primary"])
}

@MainActor
@Test func aReturnHeldFromTheSendThroughTheAnswerNeverAppliesIt() {
    // Pressed to send, held while the answer streams and past its end.
    let (model, router, log) = wired(.prompt)
    model.promptText = "Make it friendlier"
    router.handleFromField(returnKey)
    #expect(log.events == ["send:Make it friendlier"])
    model.beginStreaming(sentPrompt: "Make it friendlier")
    router.handleFromField(returnKey, isRepeat: true)
    model.finishTurn()
    #expect(model.state == .result)
    router.handleFromField(returnKey, isRepeat: true)
    router.handle(returnKey, isRepeat: true)
    #expect(log.events == ["send:Make it friendlier"], "the held ⏎ reached the answer: \(log.events)")
}

// MARK: - The field, as AppKit delivers a key to it

/// The popover in a real window — first responder needs one — placed far off
/// any display and never ordered front. The caller closes it.
@MainActor
private func windowed(_ model: SessionModel) -> (PopoverPanel, NSHostingView<AnyView>) {
    _ = NSApplication.shared
    let window = PopoverPanel(
        contentRect: CGRect(x: -10_000, y: -10_000, width: Tokens.Metric.popoverWidth, height: 600),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    window.alphaValue = 0
    window.isReleasedWhenClosed = false
    let hosting = NSHostingView(rootView: AnyView(PopoverView(model: model)))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: 600)
    window.contentView?.addSubview(hosting)
    settle(hosting)
    return (window, hosting)
}

@MainActor
private func settle(_ view: NSView, for seconds: TimeInterval = 0.4) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    view.layoutSubtreeIfNeeded()
}

@MainActor
private func keyEvent(
    _ characters: String,
    keyCode: UInt16,
    _ modifiers: NSEvent.ModifierFlags = [],
    isRepeat: Bool,
    windowNumber: Int = 0
) -> NSEvent? {
    NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers,
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber, context: nil,
        characters: characters, charactersIgnoringModifiers: characters,
        isARepeat: isRepeat, keyCode: keyCode
    )
}

/// `keyDown(with:)` → `interpretKeyEvents` → the delegate's `doCommandBy` →
/// the closure `PopoverView` handed the field.
@MainActor
private func pressReturn(in field: NSTextView, shift: Bool = false, isRepeat: Bool) {
    guard let event = keyEvent("\r", keyCode: 36, shift ? .shift : [], isRepeat: isRepeat,
                               windowNumber: field.window?.windowNumber ?? 0)
    else {
        Issue.record("could not build ⏎")
        return
    }
    field.keyDown(with: event)
}

@MainActor
@Test func aReturnHeldInTheFieldAsTheTurnEndsAppliesNothingAndTypesNothing() {
    let (model, _, log) = wired(.streaming)
    let (window, hosting) = windowed(model)
    defer { window.close() }
    model.focusField()
    settle(hosting)
    guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no field mid-turn")
        return
    }
    // Mid-turn ⏎ is inert anyway; the key is held through the turn's end.
    pressReturn(in: field, isRepeat: false)
    pressReturn(in: field, isRepeat: true)
    model.finishTurn()
    settle(hosting)
    #expect(model.state == .result)
    #expect(window.firstResponder === field, "the premise: focus is in the field below the answer")

    pressReturn(in: field, isRepeat: true)
    pressReturn(in: field, isRepeat: true)
    settle(hosting)
    #expect(log.events.isEmpty, "a held ⏎ acted on the answer: \(log.events)")
    #expect(field.string.isEmpty, "a held ⏎ typed into the field: \(field.string.debugDescription)")
    #expect(model.promptText.isEmpty)

    // Released and pressed again: the answer as it is.
    pressReturn(in: field, isRepeat: false)
    #expect(log.events == ["primary"])
}

@MainActor
@Test func aReturnHeldInTheFieldSendsOnceAndTypesNoNewlines() {
    let (model, _, log) = wired(.prompt)
    let (window, hosting) = windowed(model)
    defer { window.close() }
    model.focusField()
    settle(hosting)
    guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no prompt field")
        return
    }
    model.promptText = "Shorter"
    settle(hosting)
    field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0))
    // A press that arrives only as repeats — the first went elsewhere —
    // sends nothing and leaves the draft as it was.
    pressReturn(in: field, isRepeat: true)
    pressReturn(in: field, isRepeat: true)
    settle(hosting)
    #expect(log.events.isEmpty, "a held ⏎ sent: \(log.events)")
    #expect(field.string == "Shorter", "a held ⏎ typed into the field: \(field.string.debugDescription)")
    #expect(model.promptText == "Shorter")

    // A held ⇧⏎ still types its newlines.
    pressReturn(in: field, shift: true, isRepeat: false)
    pressReturn(in: field, shift: true, isRepeat: true)
    settle(hosting)
    #expect(field.string == "Shorter\n\n", "a held ⇧⏎ reads \(field.string.debugDescription)")
    #expect(log.events.isEmpty)
}

// MARK: - The panel, as AppKit delivers a key to it

@MainActor
@Test func aKeyHeldOnThePanelAsTheTurnEndsActsOnNothing() {
    let (model, _, log) = wired(.streaming)
    let controller = PopoverPanelController(model: model)
    defer { controller.invalidate() }
    guard let commandReturnDown = keyEvent("\r", keyCode: 36, .command, isRepeat: false),
          let commandReturnHeld = keyEvent("\r", keyCode: 36, .command, isRepeat: true),
          let returnHeld = keyEvent("\r", keyCode: 36, isRepeat: true),
          let copyHeld = keyEvent("c", keyCode: 8, .command, isRepeat: true),
          let regenerateHeld = keyEvent("r", keyCode: 15, .command, isRepeat: true),
          let regenerateDown = keyEvent("r", keyCode: 15, .command, isRepeat: false)
    else {
        Issue.record("could not build the key events")
        return
    }
    // ⌘⏎ pressed mid-turn — inert — and held past the turn's end.
    model.focus = .result
    #expect(controller.panel.performKeyEquivalent(with: commandReturnDown))
    model.finishTurn()
    #expect(model.state == .result)
    model.focus = .result

    #expect(controller.panel.performKeyEquivalent(with: commandReturnHeld), "a held ⌘⏎ was not claimed")
    controller.panel.keyDown(with: returnHeld)
    #expect(controller.panel.performKeyEquivalent(with: copyHeld), "a held ⌘C was not claimed")
    #expect(controller.panel.performKeyEquivalent(with: regenerateHeld), "a held ⌘R was not claimed")
    #expect(log.events.isEmpty, "a held key acted on the answer: \(log.events)")

    // The same keys pressed afresh do what they say.
    #expect(controller.panel.performKeyEquivalent(with: commandReturnDown))
    #expect(controller.panel.performKeyEquivalent(with: regenerateDown))
    #expect(log.events == ["insert", "regenerate"])
}

// MARK: - Every activation acts once (the M6b review)
//
// C1 stopped the keys that apply, send, copy and regenerate. The review found
// the same press-made-many in every other activation: ␣ on a focused control
// is its press, and nothing made its repeat inert. A held ␣ on the error
// row's `Paste` pasted again each time the panel came back; on `Pin` it
// pinned and then asked to forget what it had just pinned; on `+ context` it
// flipped the setting once per repeat. The rule is now the action's, not the
// key's: a repeat that would act — write, send, run, open, ask, remove,
// toggle, stop or close — is a claimed `.inert`; one that moves focus,
// moves in a list, scrolls or types repeats as it always did.

private let space = KeyChord(.space)

@MainActor
private final class Recorder {
    var events: [String] = []
}

/// The model with every callback a held key could reach logged, and a
/// controller whose panel takes the keys — never shown.
///
/// What the panel offers the field is logged too, as `field:` and the key's
/// characters (the review's round 2, finding 2). A key the table leaves
/// unclaimed goes to `redirectToField`, which moves focus to the field and
/// types the key there — but only in a panel on screen, and this one never
/// is: an unclaimed held ␣ typed nothing here, so `promptText` stayed empty
/// whether or not the repeat was claimed. The offer is the observation that
/// can fail. `redirectToField` typing what it is offered is
/// `PanelKeyDispatchTests`' (a key panel, opt-in).
@MainActor
private func panelled(
    _ scenario: PopoverFixtures.Scenario,
    wire: (SessionModel, Recorder, inout PopoverCallbacks) -> Void = { _, _, _ in }
) -> (SessionModel, PopoverPanelController, Recorder) {
    let model = PopoverFixtures.model(for: scenario)
    let log = Recorder()
    var callbacks = PopoverCallbacks(
        send: { log.events.append("send:\($0)") },
        sendFollowUp: { log.events.append("followUp:\($0)") },
        runChip: { chip, _ in log.events.append("chip:\(chip.title)") },
        primaryAction: { log.events.append("primary") },
        insert: { log.events.append("insert") },
        copy: { log.events.append("copy") },
        regenerate: { log.events.append("regenerate") },
        interrupt: { log.events.append("interrupt") },
        dismiss: { log.events.append("dismiss:\($0)") },
        chooseSkills: { log.events.append("voice") },
        runErrorAction: { log.events.append("error:\($0)") },
        startCapture: { log.events.append("capture") },
        removeAttachment: { log.events.append("removeAttachment") },
        showWhatsSent: { log.events.append("whatsSent") },
        openConversationControl: { log.events.append("conversation") },
        openHistoryRow: { log.events.append("openHistory:\($0)") },
        forgetHistoryRow: { log.events.append("forgetHistory:\($0)") },
        pickListRow: { log.events.append("pick:\($0):\($1)") },
        deleteListRow: { log.events.append("delete:\($0):\($1)") },
        confirmRow: { log.events.append("confirm:\($0):\($1)") },
        cancelConfirmation: { log.events.append("keep:\($0):\($1)") },
        closeList: { log.events.append("closeList") }
    )
    wire(model, log, &callbacks)
    model.callbacks = callbacks
    let controller = PopoverPanelController(model: model)
    let redirect = controller.panel.unclaimedKeyHandler
    controller.panel.unclaimedKeyHandler = { event in
        log.events.append("field:\(event.characters ?? "")")
        return redirect?(event) ?? false
    }
    return (model, controller, log)
}

/// `panelled`, with the popover in the controller's own panel as
/// `installHosting` puts it there — the controller's router behind the
/// field's keys as well as the panel's — and still never shown or made key.
/// Keys go in through `sendEvent`, as AppKit hands a window every key-down
/// that is not a key equivalent: to the field when it is first responder,
/// to the panel's `keyDown` when nothing is.
@MainActor
private func hosted(
    _ scenario: PopoverFixtures.Scenario,
    wire: (SessionModel, Recorder, inout PopoverCallbacks) -> Void = { _, _, _ in }
) -> (SessionModel, PopoverPanelController, NSHostingView<PopoverView>, Recorder) {
    let (model, controller, log) = panelled(scenario, wire: wire)
    let hosting = NSHostingView(rootView: PopoverView(model: model, router: controller.router))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: 600)
    controller.panel.alphaValue = 0
    controller.panel.setFrame(CGRect(x: -10_000, y: -10_000, width: Tokens.Metric.popoverWidth, height: 600),
                              display: false)
    controller.panel.contentView?.addSubview(hosting)
    settle(hosting)
    return (model, controller, hosting, log)
}

/// A key-down for the hosted panel, as the window server would address it.
@MainActor
private func key(
    _ characters: String,
    _ keyCode: UInt16,
    isRepeat: Bool,
    for controller: PopoverPanelController
) -> NSEvent? {
    keyEvent(characters, keyCode: keyCode, isRepeat: isRepeat, windowNumber: controller.panel.windowNumber)
}

@MainActor
private func spaceEvent(isRepeat: Bool) -> NSEvent? {
    keyEvent(" ", keyCode: 49, isRepeat: isRepeat)
}

@MainActor
private func escapeEvent(isRepeat: Bool) -> NSEvent? {
    keyEvent("\u{1B}", keyCode: 53, isRepeat: isRepeat)
}

@Test func aRepeatedActivationIsAClaimedInert() {
    // The review's three, in the table: each is an activation pressed once.
    let errorButton = KeyContext(state: .error, mode: .edit, focus: .button, errorButtonTitle: "Paste")
    let pin = KeyContext(state: .result, mode: .edit, focus: .conversation,
                         conversationControl: ConversationControlState(
                             title: "Pin", kind: .pin(isPinned: false), accessibilityLabel: "Pin"))
    let toggle = KeyContext(state: .prompt, mode: .edit, focus: .skills)
    #expect(KeyMap.action(for: space, in: errorButton) == .activateFocused)
    #expect(KeyMap.action(for: space, in: pin) == .openConversationControl)
    #expect(KeyMap.action(for: space, in: toggle) == .activateFocused)
    for (name, context) in [("error/button", errorButton), ("result/pin", pin), ("prompt/skills", toggle)] {
        #expect(KeyMap.action(for: space, in: context, isRepeat: true) == .inert,
                "\(name): a held ␣ pressed it again")
    }

    // Every other control ␣ presses, every list row it picks, ⌫ on what it
    // removes, Esc on what it closes or answers, Tab where it closes a list,
    // ⌘1 on a chip.
    let rowList = PanelList(kind: .conversations, rows: [PanelRow(id: "c", title: "Q3", isDeletable: true)])
    let asking = PanelList(kind: .conversations, rows: [
        PanelRow(id: "c", title: "Q3", isDeletable: true, pendingConfirmation: "Forget 'Q3'?"),
    ])
    let held: [(String, KeyChord, KeyContext)] = [
        ("prompt/chip ␣", space, KeyContext(state: .prompt, mode: .edit, focus: .chip(0))),
        ("prompt/voice ␣", space, KeyContext(state: .prompt, mode: .edit, focus: .skills)),
        ("prompt/what's sent ␣", space, KeyContext(state: .prompt, mode: .edit, focus: .whatsSent)),
        ("prompt/picker ␣", space, KeyContext(state: .prompt, mode: .edit, focus: .conversation)),
        ("prompt/capture ␣", space, KeyContext(state: .prompt, mode: .ask, focus: .captureButton)),
        ("prompt/list row ␣", space, KeyContext(state: .prompt, mode: .edit, focus: .listRow(0), list: rowList)),
        ("prompt/list row ⌫", KeyChord(.delete),
         KeyContext(state: .prompt, mode: .edit, focus: .listRow(0), list: rowList)),
        ("prompt/history row ␣", space,
         KeyContext(state: .prompt, mode: .compose, focus: .historyRow(0), history: history)),
        ("prompt/history row ⌫", KeyChord(.delete),
         KeyContext(state: .prompt, mode: .compose, focus: .historyRow(0), history: history)),
        ("prompt/screenshot ⌫", KeyChord(.delete),
         KeyContext(state: .prompt, mode: .ask, focus: .attachment, hasUnsentAttachment: true)),
        ("prompt ⌘+", KeyChord(.character("+"), command: true),
         KeyContext(state: .prompt, mode: .edit, focus: .field)),
        ("prompt/icon ␣", space, KeyContext(state: .prompt, mode: .edit, focus: .icon(.modelEffort))),
        ("streaming/stop ␣", space, KeyContext(state: .streaming, mode: .edit, focus: .stopButton)),
        ("streaming Esc", KeyChord(.escape), KeyContext(state: .streaming, mode: .edit, focus: .field)),
        ("result Esc", KeyChord(.escape), KeyContext(state: .result, mode: .edit, focus: .field)),
        ("list Esc", KeyChord(.escape), KeyContext(state: .prompt, mode: .edit, focus: .listRow(0), list: rowList)),
        ("engine missing ␣", space, KeyContext(state: .engineMissing, mode: .edit, focus: .button)),
        ("result/voice ␣", space, KeyContext(state: .result, mode: .edit, focus: .skills)),
        ("result/what's sent ␣", space, KeyContext(state: .result, mode: .edit, focus: .whatsSent)),
        ("error/capture ␣", space, KeyContext(state: .error, mode: .ask, focus: .captureButton)),
        ("error/screenshot ⌦", KeyChord(.forwardDelete),
         KeyContext(state: .error, mode: .ask, focus: .attachment, hasUnsentAttachment: true)),
        ("list row Esc, asking", KeyChord(.escape), KeyContext(state: .result, mode: .edit, focus: .listRow(0),
                                                              list: asking)),
        ("history row Esc, asking", KeyChord(.escape),
         KeyContext(state: .prompt, mode: .compose, focus: .historyRow(0), history: asking)),
        ("list Tab", KeyChord(.tab), KeyContext(state: .prompt, mode: .edit, focus: .listRow(0), list: rowList)),
        ("result ⌘.", KeyChord(.character("."), command: true),
         KeyContext(state: .result, mode: .edit, focus: .field)),
    ]
    for (name, chord, context) in held {
        let press = KeyMap.action(for: chord, in: context)
        #expect(press != nil && press != .inert, "\(name): the premise — pressed once, it acts")
        #expect(KeyMap.action(for: chord, in: context, isRepeat: true) == .inert, "\(name): a held key acted again")
    }
}

/// Every action, decided: the ones a repeat may do again move, scroll or
/// type. A switch with no `default` makes a new action decide too; this
/// holds the decisions the table cannot reach with a key that is not ⏎,
/// ⌘⏎, ⌘C or ⌘R (whose repeats are inert by key).
@Test func theActionsARepeatMayDoAgainMoveScrollOrType() {
    let again: [PopoverKeyAction] = [
        .newline, .focusNext, .focusPrevious, .moveWithinGroup(forward: true), .scroll(.pageDown),
        .moveInList(forward: false), .enterHistory, .moveInHistory(forward: true), .inert,
    ]
    let once: [PopoverKeyAction] = [
        .send, .sendFollowUp, .runChip(2), .activateFocused, .primaryAction, .done, .insert, .copy, .copyField,
        .regenerate, .interrupt, .close, .runErrorAction, .startCapture, .removeAttachment, .showWhatsSent,
        .openConversationControl, .pickListRow, .deleteListRow, .confirmRow, .cancelConfirmation, .closeList,
        .openHistoryRow, .forgetHistoryRow,
        // M9's seam: ⌘S drafts a memory — once, however long it is held.
        .remember,
    ]
    for action in again { #expect(action.repeatsWhileHeld, "\(action) stopped repeating") }
    for action in once { #expect(!action.repeatsWhileHeld, "\(action) acts again on a repeat") }
}

@Test func aRepeatThatMovesOrTypesStillRepeats() {
    let rowList = PanelList(kind: .conversations, rows: [
        PanelRow(id: "c", title: "Q3"), PanelRow(id: "d", title: "Q4"),
    ])
    let moving: [(String, KeyChord, KeyContext, PopoverKeyAction?)] = [
        // ␣ in the field types a space, held or not.
        ("prompt/field ␣", space, KeyContext(state: .prompt, mode: .edit, focus: .field), nil),
        ("result/field ␣", space, KeyContext(state: .result, mode: .edit, focus: .field), nil),
        ("streaming/field ␣", space, KeyContext(state: .streaming, mode: .edit, focus: .field), nil),
        // ␣ on the answer pages down it.
        ("result/answer ␣", space, KeyContext(state: .result, mode: .edit, focus: .result), .scroll(.pageDown)),
        ("streaming/answer ␣", space, KeyContext(state: .streaming, mode: .edit, focus: .result),
         .scroll(.pageDown)),
        ("list ↓", KeyChord(.downArrow), KeyContext(state: .prompt, mode: .edit, focus: .listRow(0), list: rowList),
         .moveInList(forward: true)),
        ("history ↓", KeyChord(.downArrow),
         KeyContext(state: .prompt, mode: .compose, focus: .historyRow(0), history: history),
         .moveInHistory(forward: true)),
        ("chips →", KeyChord(.rightArrow), KeyContext(state: .prompt, mode: .edit, focus: .chip(0)),
         .moveWithinGroup(forward: true)),
        ("Tab", KeyChord(.tab), KeyContext(state: .result, mode: .edit, focus: .field), .focusNext),
        ("⇧⏎", shiftReturn, KeyContext(state: .result, mode: .edit, focus: .field), .newline),
        ("⌘↓", KeyChord(.downArrow, command: true), KeyContext(state: .result, mode: .edit, focus: .result),
         .scroll(.bottom)),
        ("context ←", KeyChord(.leftArrow), KeyContext(state: .result, mode: .edit, focus: .skills),
         .moveWithinGroup(forward: false)),
        ("history ↑ to the field", KeyChord(.upArrow),
         KeyContext(state: .prompt, mode: .compose, focus: .historyRow(0), history: history),
         .moveInHistory(forward: false)),
        ("history Tab", KeyChord(.tab),
         KeyContext(state: .prompt, mode: .compose, focus: .historyRow(0), history: history), .focusNext),
        ("error/answer ⇟", KeyChord(.pageDown), KeyContext(state: .error, mode: .edit, focus: .result),
         .scroll(.pageDown)),
    ]
    for (name, chord, context, expected) in moving {
        #expect(KeyMap.action(for: chord, in: context) == expected, "\(name): the premise")
        #expect(KeyMap.action(for: chord, in: context, isRepeat: true) == expected, "\(name): a held key stopped")
    }
}

/// Finding 3 (`held-space-reruns-paste`). After a paste the app could not
/// confirm, the error row offers `Paste` with focus on it. ␣ pastes; the
/// panel hides and comes back with focus still on the button
/// (`reshowError`), and the key's repeats reach it there. Each one pasted
/// again — no new press, a second write into the user's document, which
/// CLAUDE.md forbids outright ("never auto-retry a paste").
@MainActor
@Test func aSpaceHeldOnPasteAfterAFailedPastePastesOnce() {
    let (model, controller, log) = panelled(.result)
    defer { controller.invalidate() }
    guard let returnDown = keyEvent("\r", keyCode: 36, isRepeat: false),
          let spaceDown = spaceEvent(isRepeat: false), let spaceHeld = spaceEvent(isRepeat: true)
    else {
        Issue.record("could not build the key events")
        return
    }
    model.focus = .result
    controller.panel.keyDown(with: returnDown)
    model.showError(.pasteUnverified)
    #expect(model.focus == .button, "the premise: focus is on the error row's button")
    #expect(model.error?.action == .paste)

    controller.panel.keyDown(with: spaceDown)
    model.showError(.pasteUnverified) // `reshowError`: focus stays on the button
    for _ in 0 ..< 3 {
        controller.panel.keyDown(with: spaceHeld)
        model.showError(.pasteUnverified)
    }
    #expect(log.events == ["primary", "error:paste"], "a held ␣ pasted again: \(log.events)")
}

/// Finding 4 (`held-space-pin-then-forget-question`). ␣ on `Pin` pins; the
/// control turns into the unpin toggle under the key, and the first repeat
/// opened `Forget 'Q3 budget'?` with focus on it — one ⏎ from deleting the
/// conversation the user had just asked to keep. The callback flips the
/// control and opens the question exactly as `ConversationBook` does.
@MainActor
@Test func aSpaceHeldOnPinPinsOnceAndAsksNothing() {
    let (model, controller, log) = panelled(.result) { model, log, callbacks in
        callbacks.openConversationControl = {
            switch model.conversationControl?.kind {
            case .pin(isPinned: false):
                log.events.append("pin")
                model.conversationControl = ConversationControlState(
                    title: "Pinned", kind: .pin(isPinned: true), accessibilityLabel: "Pinned")
            case .pin(isPinned: true):
                log.events.append("askToUnpin")
                model.openList(PanelList(kind: .conversations, rows: [
                    PanelRow(id: "c", title: "Q3 budget", pendingConfirmation: "Forget 'Q3 budget'?"),
                ]))
            default:
                log.events.append("picker")
            }
        }
    }
    defer { controller.invalidate() }
    guard let spaceDown = spaceEvent(isRepeat: false), let spaceHeld = spaceEvent(isRepeat: true) else {
        Issue.record("could not build ␣")
        return
    }
    model.conversationControl = ConversationControlState(title: "Pin", kind: .pin(isPinned: false),
                                                         accessibilityLabel: "Pin")
    model.focus = .conversation

    controller.panel.keyDown(with: spaceDown)
    for _ in 0 ..< 3 { controller.panel.keyDown(with: spaceHeld) }
    #expect(log.events == ["pin"], "a held ␣ did more than pin: \(log.events)")
    #expect(model.list == nil, "a held ␣ opened the Forget question")
    #expect(model.focus == .conversation)

    // Released and pressed again: the unpin question, as asked for.
    controller.panel.keyDown(with: spaceDown)
    #expect(log.events == ["pin", "askToUnpin"])
}

/// The same shape in Prompt: ␣ on the conversation picker opens the list
/// with focus on its first row, and a repeat there picked it — a
/// conversation chosen by holding the key that opened the list.
@MainActor
@Test func aSpaceHeldOnThePickerOpensItAndPicksNothing() {
    let (model, controller, log) = panelled(.promptHistory) { model, log, callbacks in
        callbacks.openConversationControl = {
            log.events.append("picker")
            model.openList(PanelList(kind: .conversations, rows: [
                PanelRow(id: "q3", title: "Q3 budget"), PanelRow(id: "new", title: "New conversation"),
            ]))
        }
    }
    defer { controller.invalidate() }
    guard let spaceDown = spaceEvent(isRepeat: false), let spaceHeld = spaceEvent(isRepeat: true) else {
        Issue.record("could not build ␣")
        return
    }
    model.focus = .conversation
    controller.panel.keyDown(with: spaceDown)
    #expect(model.focus == .listRow(0), "the premise: the list is open with focus on its first row")
    for _ in 0 ..< 3 { controller.panel.keyDown(with: spaceHeld) }
    #expect(log.events == ["picker"], "a held ␣ picked a conversation: \(log.events)")
}

/// Finding 5 (`held-space-flips-context`) held that a ␣ held on `+ context`
/// flipped it once. The toggle went with D1 in M10a (no text around the
/// selection is read), so the test retired; the rule it held — a held key
/// acts once — is `aRepeatedActivationIsAClaimedInert`'s, on the skills
/// control, the Pin and the error's button.

/// A chip pressed with ␣ (the reviewers' second panel case): the press runs
/// it, a repeat on the same chip runs nothing.
@MainActor
@Test func aSpaceHeldOnAChipRunsItOnce() {
    let (model, controller, log) = panelled(.prompt)
    defer { controller.invalidate() }
    // The popover offers no chips (M10a, decision 327); the chips' kept code
    // is given its own.
    model.chips = PopoverFixtures.editChips
    guard let spaceDown = spaceEvent(isRepeat: false), let spaceHeld = spaceEvent(isRepeat: true),
          let first = model.chips.first
    else {
        Issue.record("could not build ␣, or the fixture has no chip")
        return
    }
    model.focus = .chip(0)
    controller.panel.keyDown(with: spaceDown)
    for _ in 0 ..< 3 { controller.panel.keyDown(with: spaceHeld) }
    #expect(log.events == ["chip:\(first.title)"], "a held ␣ ran the chip again: \(log.events)")
}

/// Esc pressed to stop a turn, and still held as the turn ends: the press
/// stops it, and the repeats — now Result's Esc, which closes the popover —
/// close nothing. On the panel's path and the field's alike: with the field
/// first responder Esc arrives through its `cancelOperation:`, and the
/// field passes the repeat on as it does for ⏎.
@MainActor
@Test func anEscapeHeldToStopATurnClosesNothing() {
    let (model, controller, log) = panelled(.streaming)
    defer { controller.invalidate() }
    guard let escapeDown = escapeEvent(isRepeat: false), let escapeHeld = escapeEvent(isRepeat: true) else {
        Issue.record("could not build Esc")
        return
    }
    model.focus = .result
    controller.panel.keyDown(with: escapeDown)
    model.finishTurn()
    model.focus = .result
    for _ in 0 ..< 3 { controller.panel.keyDown(with: escapeHeld) }
    #expect(log.events == ["interrupt"], "a held Esc closed the popover after stopping the turn: \(log.events)")
}

@MainActor
@Test func anEscapeHeldInTheFieldClosesNothingAfterItsPress() {
    let (model, _, log) = wired(.streaming)
    let (window, hosting) = windowed(model)
    defer { window.close() }
    model.focusField()
    settle(hosting)
    guard let field = hosting.firstDescendant(of: FieldTextView.self),
          let escapeDown = escapeEvent(isRepeat: false), let escapeHeld = escapeEvent(isRepeat: true)
    else {
        Issue.record("no field mid-turn, or no Esc")
        return
    }
    #expect(window.firstResponder === field, "the premise: the field holds the keyboard")
    field.keyDown(with: escapeDown)
    model.finishTurn()
    settle(hosting)
    #expect(window.firstResponder === field)
    field.keyDown(with: escapeHeld)
    field.keyDown(with: escapeHeld)
    #expect(log.events == ["interrupt"], "a held Esc in the field closed the popover: \(log.events)")
}

/// What the rule leaves alone: ␣ held in the field types spaces, as in any
/// text field.
@MainActor
@Test func aSpaceHeldInTheFieldStillTypesSpaces() {
    let (model, _, log) = wired(.result)
    let (window, hosting) = windowed(model)
    defer { window.close() }
    model.focusField()
    settle(hosting)
    guard let field = hosting.firstDescendant(of: FieldTextView.self),
          let spaceDown = spaceEvent(isRepeat: false), let spaceHeld = spaceEvent(isRepeat: true)
    else {
        Issue.record("no field below the answer, or no ␣")
        return
    }
    field.keyDown(with: spaceDown)
    field.keyDown(with: spaceHeld)
    field.keyDown(with: spaceHeld)
    settle(hosting)
    #expect(field.string == "   ", "a held ␣ in the field reads \(field.string.debugDescription)")
    #expect(log.events.isEmpty)
}

@MainActor
@Test func aHeldDownArrowStillWalksTheHistory() {
    // ↓'s claim from the field matches `KeyChord(.downArrow)` whole; a repeat
    // carried in the chord would have stopped a held ↓ at the field.
    let model = PopoverFixtures.model(for: .promptHistory)
    let controller = PopoverPanelController(model: model)
    defer { controller.invalidate() }
    guard let downHeld = keyEvent("\u{F701}", keyCode: 125, isRepeat: true) else {
        Issue.record("could not build ↓")
        return
    }
    #expect(controller.claimFromField(downHeld), "a held ↓ did not enter the history")
    #expect(model.focus == .historyRow(0))
    controller.panel.keyDown(with: downHeld)
    #expect(model.focus == .historyRow(1), "a held ↓ stopped at the first row")
}

// MARK: - The table's half alone (the review's round 2, finding 2)
//
// With a press seen, two layers stop its repeats: the hold the press spent
// (`KeyHold`, below) and the table's own answer to a repeat. The tests above
// cannot tell them apart — a repeat the table let through unclaimed would be
// dropped by the hold first. Here no press reaches the panel, so the hold
// has nothing spent and the table alone answers: every control's repeat is a
// claimed `.inert`, never run and never offered to the field, which would
// type a space per repeat. A press the panel never saw is the case: one made
// before the panel took the keyboard, held as it did.

@MainActor
@Test func aRepeatWhosePressThePanelNeverSawRunsNoControlAndTypesNothing() {
    guard let spaceHeld = spaceEvent(isRepeat: true) else {
        Issue.record("could not build ␣")
        return
    }
    let pin = ConversationControlState(title: "Pin", kind: .pin(isPinned: false), accessibilityLabel: "Pin")
    let controls: [(String, PopoverFixtures.Scenario, (SessionModel) -> Void)] = [
        ("error/Paste", .result, { model in
            model.focus = .result
            model.showError(.pasteUnverified)
        }),
        ("result/Pin", .result, { model in
            model.conversationControl = pin
            model.focus = .conversation
        }),
        ("prompt/chip", .prompt, { $0.focus = .chip(0) }),
        ("prompt/picker", .promptHistory, { $0.focus = .conversation }),
        ("streaming/Stop", .streaming, { $0.focus = .stopButton }),
        ("result/voice", .result, { $0.focus = .skills }),
        ("result/what's sent", .result, { $0.focus = .whatsSent }),
    ]
    for (name, scenario, prepare) in controls {
        let (model, controller, log) = panelled(scenario)
        prepare(model)
        let focus = model.focus
        #expect(KeyMap.action(for: space, in: model.keyContext) != nil,
                "\(name): the premise — ␣ pressed there is claimed")
        for _ in 0 ..< 3 { controller.panel.keyDown(with: spaceHeld) }
        #expect(log.events.isEmpty, "\(name): a held ␣ ran the control or went to the field: \(log.events)")
        #expect(model.focus == focus, "\(name): a held ␣ moved focus")
        controller.invalidate()
    }
}

// MARK: - A press that acts spends its hold (the review's round 2, finding 1)
//
// The table answers a repeat where it lands. That is not enough once the
// press has moved the keyboard: ⌫ on the screenshot's thumbnail removes it
// and puts focus in the field, and the rest of the same hold — the field's
// own key there, which never passes the table — deleted the draft a
// character at a time, in a field with no undo. ␣ on Stop typed spaces into
// the field below the stopped answer the same way. A press that acts now
// spends its hold (`KeyHold`): until the next press nothing sees a repeat.

@MainActor
@Test func aDeleteHeldOnTheScreenshotRemovesItAndLeavesTheDraft() {
    let (model, controller, hosting, log) = hosted(.promptScreenshot) { model, log, callbacks in
        callbacks.removeAttachment = {
            log.events.append("removeAttachment")
            model.attachment = nil
        }
    }
    defer { controller.invalidate() }
    guard let deleteDown = key("\u{7F}", 51, isRepeat: false, for: controller),
          let deleteHeld = key("\u{7F}", 51, isRepeat: true, for: controller)
    else {
        Issue.record("could not build ⌫")
        return
    }
    model.promptText = "Make it shorter"
    settle(hosting)
    model.focus = .attachment
    settle(hosting)
    guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no prompt field")
        return
    }
    #expect(model.attachment != nil, "the premise: a screenshot is attached")
    #expect(field.string == "Make it shorter", "the premise: the draft is in the field")
    #expect(controller.panel.firstResponder !== field, "the premise: the thumbnail, not the field, has the keyboard")

    controller.panel.sendEvent(deleteDown)
    #expect(log.events == ["removeAttachment"])
    #expect(model.focus == .field)
    settle(hosting)
    #expect(controller.panel.firstResponder === field, "the premise: the field has the keyboard back")

    for _ in 0 ..< 5 { controller.panel.sendEvent(deleteHeld) }
    settle(hosting)
    #expect(model.promptText == "Make it shorter",
            "a held ⌫ went on into the draft: \(model.promptText.debugDescription)")
    #expect(field.string == "Make it shorter")
    #expect(log.events == ["removeAttachment"])

    // Released and pressed again in the field: the field's own ⌫, which
    // repeats as it does in any text field.
    controller.panel.sendEvent(deleteDown)
    controller.panel.sendEvent(deleteHeld)
    controller.panel.sendEvent(deleteHeld)
    settle(hosting)
    #expect(model.promptText == "Make it shor",
            "a fresh ⌫ and two repeats in the field read \(model.promptText.debugDescription)")
}

@MainActor
@Test func aSpaceHeldOnStopStopsTheTurnAndTypesNothingAfter() {
    let (model, controller, hosting, log) = hosted(.streaming) { model, log, callbacks in
        // `Coordinator` ends the turn under Stop; `finishTurn` moves focus to
        // the field below the answer.
        callbacks.interrupt = {
            log.events.append("interrupt")
            model.finishTurn()
        }
    }
    defer { controller.invalidate() }
    guard let spaceDown = key(" ", 49, isRepeat: false, for: controller),
          let spaceHeld = key(" ", 49, isRepeat: true, for: controller)
    else {
        Issue.record("could not build ␣")
        return
    }
    model.focus = .stopButton
    settle(hosting)
    guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no follow-up field")
        return
    }
    #expect(controller.panel.firstResponder !== field, "the premise: Stop, not the field, has the keyboard")

    controller.panel.sendEvent(spaceDown)
    #expect(log.events == ["interrupt"])
    #expect(model.state == .result)
    settle(hosting)
    #expect(controller.panel.firstResponder === field, "the premise: the field has the keyboard after the turn")

    for _ in 0 ..< 3 { controller.panel.sendEvent(spaceHeld) }
    settle(hosting)
    #expect(field.string.isEmpty, "a held ␣ typed into the field after Stop: \(field.string.debugDescription)")
    #expect(model.promptText.isEmpty)
    #expect(log.events == ["interrupt"])

    // Pressed again, it is the field's space.
    controller.panel.sendEvent(spaceDown)
    settle(hosting)
    #expect(field.string == " ")
}

/// The panel's own path: Tab on a row of an open list closes it, and focus
/// goes back to the control that opened it. Tab there moves focus — the
/// table would let a repeat do that — but the hold is spent: the list closed
/// on the press, and the rest of the hold moves nothing. Through the panel's
/// `keyDown` and its key handler, the way `performKeyEquivalent` reaches the
/// same handler with a ⌘ or ⌃ chord, which never passes `sendEvent`.
@MainActor
@Test func aTabHeldToCloseAListMovesFocusNoFurther() {
    let (model, controller, log) = panelled(.prompt)
    defer { controller.invalidate() }
    guard let tabDown = keyEvent("\t", keyCode: 48, isRepeat: false),
          let tabHeld = keyEvent("\t", keyCode: 48, isRepeat: true)
    else {
        Issue.record("could not build Tab")
        return
    }
    model.focus = .icon(.modelEffort)
    model.openList(voices)
    #expect(model.focus == .listRow(0), "the premise: the list is open with focus on its row")
    #expect(KeyMap.action(for: KeyChord(.tab), in: model.keyContext) == .closeList)

    controller.panel.keyDown(with: tabDown)
    #expect(model.list == nil)
    #expect(log.events == ["closeList"])
    #expect(model.focus == .icon(.modelEffort), "the premise: focus is back on the control that opened the list")
    #expect(KeyMap.action(for: KeyChord(.tab), in: model.keyContext, isRepeat: true) == .focusNext,
            "the premise: the table alone would move focus on")

    for _ in 0 ..< 3 { controller.panel.keyDown(with: tabHeld) }
    #expect(model.focus == .icon(.modelEffort), "a held Tab went on moving focus after closing the list: \(model.focus)")
    #expect(log.events == ["closeList"])

    // Pressed again, Tab moves on.
    controller.panel.keyDown(with: tabDown)
    #expect(model.focus != .icon(.modelEffort))
}

/// What the hold leaves to the table: a press that moves, scrolls or types,
/// or that nothing claims, spends nothing, and its repeats go on.
@MainActor
@Test func aPressThatOnlyMovesOrTypesKeepsItsRepeats() {
    // Tab moves focus round the ring, and a held Tab keeps moving it.
    let (model, controller, log) = panelled(.result)
    defer { controller.invalidate() }
    guard let tabDown = keyEvent("\t", keyCode: 48, isRepeat: false),
          let tabHeld = keyEvent("\t", keyCode: 48, isRepeat: true)
    else {
        Issue.record("could not build Tab")
        return
    }
    model.focus = .result
    var expected = model.focus
    controller.panel.keyDown(with: tabDown)
    expected = FocusRing.next(from: expected, in: model.focusOrder, forward: true)
    #expect(model.focus == expected)
    for _ in 0 ..< 2 {
        controller.panel.keyDown(with: tabHeld)
        expected = FocusRing.next(from: expected, in: model.focusOrder, forward: true)
        #expect(model.focus == expected, "a held Tab stopped moving")
    }
    #expect(log.events.isEmpty)
}

@MainActor
@Test func aSpaceHeldInTheHostedFieldStillTypesSpaces() {
    let (model, controller, hosting, log) = hosted(.result)
    defer { controller.invalidate() }
    guard let spaceDown = key(" ", 49, isRepeat: false, for: controller),
          let spaceHeld = key(" ", 49, isRepeat: true, for: controller)
    else {
        Issue.record("could not build ␣")
        return
    }
    model.focusField()
    settle(hosting)
    guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no follow-up field")
        return
    }
    #expect(controller.panel.firstResponder === field, "the premise: the field has the keyboard")
    controller.panel.sendEvent(spaceDown)
    controller.panel.sendEvent(spaceHeld)
    controller.panel.sendEvent(spaceHeld)
    settle(hosting)
    #expect(field.string == "   ", "a held ␣ in the field reads \(field.string.debugDescription)")
    #expect(log.events.isEmpty)
}

@Test func aHoldIsSpentByItsPressAndRenewedByTheNext() {
    var hold = KeyHold()
    // `#expect` cannot call a mutating member, so each key-down is admitted
    // first and its answer checked after.
    var admitted: [Bool] = []
    func keyDown(isRepeat: Bool) { admitted.append(hold.admits(isRepeat: isRepeat)) }
    // A repeat whose press was never seen: nothing spent, the table decides.
    keyDown(isRepeat: true)
    // A press, and its repeats while it has not acted.
    keyDown(isRepeat: false)
    keyDown(isRepeat: true)
    #expect(admitted == [true, true, true], "a press that has not acted lost its repeats: \(admitted)")
    hold.pressActed()
    keyDown(isRepeat: true)
    keyDown(isRepeat: true)
    #expect(admitted.suffix(2) == [false, false], "the rest of an acting press's hold passed: \(admitted)")
    // The next press, and its repeats.
    keyDown(isRepeat: false)
    keyDown(isRepeat: true)
    #expect(admitted.suffix(2) == [true, true], "the next press, or its repeats, were dropped: \(admitted)")
}

/// Which presses spend their hold: the ones whose action acts — never one
/// the table leaves unclaimed, never ⇧⏎'s newline, never a claimed `.inert`
/// (a ⏎ mid-turn), never one that moves, and never a click.
@MainActor
@Test func theRouterSpendsAHoldOnlyOnAKeyThatActs() {
    let (model, router, log) = wired(.prompt)
    // The chips' kept code, given its own (M10a, decision 327).
    model.chips = PopoverFixtures.editChips
    let pressed: [(String, KeyChord, () -> Void, Bool)] = [
        ("a letter in the field", KeyChord(.character("a")), { model.focusField() }, false),
        ("⇧⏎ in the field", shiftReturn, { model.focusField() }, false),
        ("Tab", KeyChord(.tab), { model.focusField() }, false),
        ("␣ on a chip", space, { model.focus = .chip(0) }, true),
        ("⏎ mid-turn", returnKey, {
            model.beginStreaming(sentPrompt: "Shorter")
            model.focusField()
        }, false),
        ("Esc mid-turn", KeyChord(.escape), { model.focusField() }, true),
    ]
    for (name, chord, prepare, acts) in pressed {
        prepare()
        #expect(router.admitsKey(isRepeat: false))
        router.handle(chord)
        #expect(router.admitsKey(isRepeat: true) == !acts,
                "\(name): \(acts ? "its hold went on after it acted" : "its hold was spent without acting")")
    }
    #expect(log.events.count == 2 && log.events.first?.hasPrefix("chip:") == true && log.events.last == "interrupt",
            "the premise: the two that act, acted: \(log.events)")

    // A click acts on no key, and leaves a hold as it found it.
    model.finishTurn()
    #expect(router.admitsKey(isRepeat: false))
    model.focus = .chip(0)
    if let chip = model.chips.first { router.run(chip) }
    router.perform(.interrupt)
    #expect(router.admitsKey(isRepeat: true), "a click spent the hold of the key being pressed")
}
