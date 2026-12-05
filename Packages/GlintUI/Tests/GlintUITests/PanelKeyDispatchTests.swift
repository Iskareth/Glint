//  PanelKeyDispatchTests.swift — keys as AppKit dispatches them to a key panel.
//
//  The router tests call `handle` and `handleFromField` themselves, and
//  `FollowUpFieldTests` calls the field's `keyDown` itself. Neither can see the
//  one thing that decides which of the two a key reaches: AppKit's dispatch.
//  `NSApplication.sendEvent` offers a key with ⌃ or ⌘ to the key window's
//  `performKeyEquivalent` — where `PopoverPanel` asks the router — **before**
//  the first responder's `keyDown`, and a key without them goes straight to
//  the first responder (measured for the M3 review: ⏎, ⇧⏎ and ⌥⏎ never reach
//  the panel's `performKeyEquivalent` while the field is first responder; ⌃⏎
//  and ⌘⏎ do).
//
//  So these post real key events through `NSApplication.shared.sendEvent` to a
//  `PopoverPanelController`'s own panel — its key handlers are the
//  controller's, not a copy — made key without activating anything, at alpha 0
//  and 10 000 pt off every display.
//
//  **Opt-in: `GLINT_KEY_PANEL_TESTS=1`**, or `Tools/key-panel-tests.sh`.
//  A non-activating panel made key takes keyboard focus while another app
//  stays frontmost — that is how Glint's own popover works — so a run may
//  take the user's typing for its minute, invisibly; and with someone typing
//  in another app, the panel was measured never becoming key at all (every
//  test failed in `fieldIsReady`, 2026-10-05). So they run when asked, on an
//  idle Mac, and in CI; an ordinary `swift test` skips them. Asked for and
//  unable to run, they fail, as every opt-in gate here does (CLAUDE.md).

import AppKit
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - The harness

/// Every test that makes a panel key — here and in `PromptFieldScrollTests` —
/// belongs to this one serialized suite. An app has one key window, and these
/// tests spin the run loop while they wait, which is where the runner starts
/// the next main-actor test — so side by side, one test's keys go to the
/// other's panel. Measured: unserialized, two tests that pass alone failed.
/// The gate. Asked for, a test that cannot get a key panel fails in
/// `fieldIsReady`; not asked for, the suite is skipped. At file scope: the
/// suite's own attribute cannot name the suite.
let keyPanelTestsRequested = ProcessInfo.processInfo.environment["GLINT_KEY_PANEL_TESTS"] == "1"

@Suite(.serialized, .enabled(if: keyPanelTestsRequested,
                              "opt-in: GLINT_KEY_PANEL_TESTS=1 (they take keyboard focus)"))
@MainActor
struct KeyPanelTests {}

@MainActor
final class KeyPanel {
    let model: SessionModel
    let controller: PopoverPanelController
    let hosting: NSHostingView<PopoverView>
    /// Every callback the router reached, in order.
    private(set) var events: [String] = []

    /// - Parameter prepare: runs on the model before any view of it exists —
    ///   for a state the panel must open in, rather than reach.
    init(_ scenario: PopoverFixtures.Scenario, prepare: (SessionModel) -> Void = { _ in }) {
        _ = NSApplication.shared
        model = PopoverFixtures.model(for: scenario)
        prepare(model)
        controller = PopoverPanelController(model: model)
        hosting = NSHostingView(rootView: PopoverView(model: model, router: controller.router))
        model.callbacks = PopoverCallbacks(
            send: { [unowned self] in events.append("send:\($0)") },
            sendFollowUp: { [unowned self] in events.append("followUp:\($0)") },
            runChip: { [unowned self] chip, typed in events.append("chip:\(chip.title):\(typed)") },
            primaryAction: { [unowned self] in events.append("primary") },
            insert: { [unowned self] in events.append("insert") },
            copy: { [unowned self] in events.append("copy") },
            regenerate: { [unowned self] in events.append("regenerate") },
            interrupt: { [unowned self] in events.append("interrupt") },
            dismiss: { [unowned self] in events.append($0 == .escape ? "dismiss" : "dismiss:\($0)") },
            runErrorAction: { [unowned self] in events.append("error:\($0)") }
        )
        let panel = controller.panel
        // Transparent before it is ordered in, and nowhere near a display.
        panel.alphaValue = 0
        let frame = CGRect(x: -10_000, y: -10_000, width: Tokens.Metric.popoverWidth, height: 600)
        panel.setFrame(frame, display: false)
        hosting.sizingOptions = []
        hosting.frame = CGRect(origin: .zero, size: frame.size)
        panel.contentView?.addSubview(hosting)
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    var panel: PopoverPanel { controller.panel }
    var field: FieldTextView? { hosting.firstDescendant(of: FieldTextView.self) }

    /// Posts a key down as the window server would deliver it.
    func post(_ characters: String, keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = []) {
        guard let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: keyCode
        ) else {
            Issue.record("could not build the key event for keyCode \(keyCode)")
            return
        }
        NSApplication.shared.sendEvent(event)
    }

    func close() { controller.invalidate() }
}

/// Runs the run loop until `condition` holds, for at most `timeout` seconds.
/// Never a fixed sleep: the machine may be loaded, and a sleep that is long
/// enough on one run is too short on the next.
@MainActor
func eventually(within timeout: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        guard Date() < deadline else { return false }
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
    }
    return true
}

extension Trait where Self == TimeLimitTrait {
    /// The time limit of every `KeyPanelTests` test.
    ///
    /// Not the one minute the rest of the repo uses. A limit's clock starts
    /// when the runner starts the test, not when its `@MainActor` body gets
    /// the main actor, so it also counts the wait behind every other GlintUI
    /// test the runner has queued there (M3 review of the ui lane). Measured:
    /// whichever of these the runner starts first takes 1.5 s alone and 44 to
    /// 47 s in the full suite; with one more main-actor test of 30 s beside
    /// it, a one-minute limit failed it with every expectation met.
    ///
    /// The limit cannot stop a synchronous body either — nothing preempts the
    /// main actor. What bounds these tests is `eventually`'s 10 s; the limit's
    /// one job is to name a test that never comes back, and five minutes still
    /// does that before the 600 s alarm around `swift test` ends the run with
    /// no name at all. It is also above the longest test's worst case — about
    /// 4 min with every one of its waits running out — so it does not pile a
    /// second failure onto one `eventually` has already reported.
    static var keyPanel: Self { .timeLimit(.minutes(5)) }
}

/// The panel is key and the field is its first responder — the state every
/// test below starts from, and the one the bugs need.
@MainActor
func fieldIsReady(_ harness: KeyPanel, _ label: String) -> FieldTextView? {
    guard eventually({ harness.panel.isKeyWindow && harness.field != nil }) else {
        Issue.record("\(label): the panel never became key with a field in it")
        return nil
    }
    guard let field = harness.field else { return nil }
    // What `PopoverPanelController.focusPromptField()` does when it shows the
    // panel: the field reports focus only from `updateNSView`, which has
    // nothing to redo in a state that did not change after the window came.
    harness.model.focusField()
    harness.panel.makeFirstResponder(field)
    guard eventually({ harness.panel.firstResponder === field }) else {
        Issue.record("\(label): the field never became first responder")
        return nil
    }
    return field
}

let returnKeyCode: UInt16 = 36

/// US ANSI key codes for the keys typed in these tests. The text system takes
/// the characters from the event; the codes are the physical keys that would
/// have produced them, so nothing here depends on a code being ignored.
let keyCodes: [Character: UInt16] = [
    "a": 0, "b": 11, "c": 8, "d": 2, "e": 14, "k": 40, "m": 46, " ": 49,
]

/// Types `text` one key at a time; a newline is typed as ⇧⏎, the field's own
/// newline (DESIGN §4.3).
@MainActor
func typeKeys(_ text: String, into harness: KeyPanel) {
    for character in text {
        if character == "\n" {
            harness.post("\r", keyCode: returnKeyCode, .shift)
        } else {
            harness.post(String(character), keyCode: keyCodes[character] ?? 0)
        }
    }
}

// MARK: - ⌥⏎ and ⌃⏎ are the field's line break (review finding 17)

extension KeyPanelTests {
    /// DESIGN §4.3 claims ⏎, ⇧⏎ and ⌘⏎ and nothing else on Return. ⌥⏎ and ⌃⏎
    /// are unlisted, so they are the field's: the standard key bindings make
    /// them `insertNewlineIgnoringFieldEditor:` and `insertLineBreak:`.
    /// `KeyChord` used to keep only ⌘ and ⇧, so ⌃⏎ — which AppKit offers the
    /// panel first — was read as ⏎: below an empty follow-up field it ran the
    /// primary action, Replace, on a key meant to start a second line (PLAN
    /// §4.10: nothing is applied without the explicit key). In Prompt it sent;
    /// in Streaming it was swallowed; in Error it ran the button's action.
    @Test(.keyPanel)
    func optionAndControlReturnTypeALineBreakInEveryStateAndActOnNothing() {
        let modifiers: [(String, NSEvent.ModifierFlags)] = [("⌥⏎", .option), ("⌃⏎", .control)]
        for scenario in [PopoverFixtures.Scenario.prompt, .streaming, .result, .errorWithResult] {
            for (name, flags) in modifiers {
                let label = "\(scenario.rawValue), \(name)"
                let harness = KeyPanel(scenario)
                defer { harness.close() }
                guard let field = fieldIsReady(harness, label) else { continue }
                #expect(harness.model.promptText.isEmpty, "\(label): the field was not empty to begin with")

                harness.post("\r", keyCode: returnKeyCode, flags)

                #expect(eventually { field.string == "\n" },
                        "\(label): the field reads \(field.string.debugDescription)")
                // `\n`, never U+2028: `insertLineBreak:` would otherwise put a
                // line separator into the prompt the engine is sent.
                #expect(!field.string.unicodeScalars.contains("\u{2028}"), "\(label): a line separator was typed")
                #expect(harness.model.promptText == "\n", "\(label): the line break never reached the model")
                #expect(harness.events.isEmpty, "\(label) acted: \(harness.events)")
            }
        }
    }
}

/// The translation itself: Return with ⌥ or ⌃ — and no ⌘ — is a chord the
/// table does not describe, so it is nobody's but the field's. ⌘⏎ keeps its
/// meaning with an extra modifier held, and ⇧⏎ stays ⇧⏎. No window, so not
/// in the serialized suite.
@MainActor
@Test func optionAndControlReturnAreNotChordsTheTableDescribes() {
    func chord(_ flags: NSEvent.ModifierFlags) -> KeyChord? {
        guard let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags,
            timestamp: 0, windowNumber: 0, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: returnKeyCode
        ) else {
            Issue.record("could not build Return with \(flags)")
            return nil
        }
        return KeyChord(event: event)
    }
    #expect(chord(.option) == nil)
    #expect(chord(.control) == nil)
    #expect(chord([.option, .shift]) == nil)
    #expect(chord([.control, .option]) == nil)
    #expect(chord([]) == KeyChord(.enterOrReturn))
    #expect(chord(.shift) == KeyChord(.enterOrReturn, shift: true))
    #expect(chord(.command) == KeyChord(.enterOrReturn, command: true))
    #expect(chord([.command, .option]) == KeyChord(.enterOrReturn, command: true))
}

// MARK: - An error mid-draft leaves the keys with the field (review finding 18)

extension KeyPanelTests {
    /// Decision 61 asks the user to write the next message while a turn
    /// streams, and a turn can sit at `Thinking…` for the whole 20 s timeout.
    /// The error used to take focus to its button the moment it arrived, so
    /// the next ␣ typed into the draft ran `Try again` (a turn), `Connect` or
    /// `Open setup` (the popover gone, and the draft with it) — and so did a ⏎
    /// meant to send the draft. Focus now stays in the field (decision 62): ␣
    /// is a space, ⏎ sends what was typed, and VoiceOver still hears the
    /// sentence.
    @Test(.keyPanel)
    func anErrorMidDraftLeavesSpaceAndReturnToTheDraft() {
        let kinds: [EngineError.Kind] = [.timedOut, .notSignedIn, .rateLimit]
        for kind in kinds {
            let label = "\(kind)"
            let harness = KeyPanel(.streamingThinking)
            defer { harness.close() }
            var announced: [String] = []
            harness.model.announcementSink = { message, _ in announced.append(message) }
            guard let field = fieldIsReady(harness, label) else { continue }

            typeKeys("make", into: harness)
            #expect(eventually { harness.model.promptText == "make" },
                    "\(label): the draft reads \(field.string.debugDescription)")

            let situation = ErrorSituation.engine(
                kind: kind, engine: .claude, otherEngineReady: false, providerMessage: nil
            )
            harness.model.showError(situation)
            // The error has reached the field's `updateNSView` — the one place
            // that hands first responder to the field or takes it away — once
            // the field shows the placeholder of a field with no answer above.
            let errorPlaceholder = Copy.placeholder(mode: harness.model.mode)
            #expect(eventually { field.placeholder == errorPlaceholder }, "\(label): the error never reached the field")
            #expect(harness.model.focus == .field, "\(label): focus went to \(harness.model.focus)")
            #expect(harness.panel.firstResponder === field, "\(label): the field let go of the keyboard")
            #expect(announced == [Copy.error(situation).sentence], "\(label): VoiceOver heard \(announced)")

            typeKeys(" ", into: harness)
            #expect(eventually { harness.model.promptText == "make " },
                    "\(label): the draft reads \(field.string.debugDescription)")
            #expect(harness.events.isEmpty, "\(label): ␣ acted: \(harness.events)")

            harness.post("\r", keyCode: returnKeyCode)
            #expect(eventually { !harness.events.isEmpty }, "\(label): ⏎ did nothing")
            // No answer is retained, so the draft is a new turn (DESIGN §4.3).
            #expect(harness.events == ["send:make "], "\(label): ⏎ did \(harness.events)")
        }
    }

    /// M5: a screenshot drawn from the popover hides the panel without ending
    /// the session — the resign-key a hidden key panel sends is not a
    /// dismissal — and whatever the capture's outcome the panel comes back
    /// key (`hideForCapture`, `reshowAfterCapture`).
    @Test(.keyPanel)
    func aCaptureHidesThePanelWithoutDismissingAndBringsItBack() {
        let harness = KeyPanel(.resultScreenshot)
        defer { harness.close() }
        guard fieldIsReady(harness, "capture") != nil else { return }
        var reasons: [DismissReason] = []
        harness.controller.onDismiss = { reasons.append($0) }
        harness.controller.hideForCapture()
        #expect(!harness.panel.isVisible)
        #expect(harness.controller.suppressesResignKeyDismissal)
        harness.controller.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        #expect(reasons.isEmpty, "hiding for a capture dismissed: \(reasons)")
        harness.controller.reshowAfterCapture()
        #expect(eventually { harness.panel.isVisible && harness.panel.isKeyWindow }, "the panel did not come back key")
        #expect(!harness.controller.suppressesResignKeyDismissal)
    }

    /// ⌫ with the screenshot's thumbnail focused reaches the table through
    /// real dispatch — the field has let go of the keyboard — and removes it.
    @Test(.keyPanel)
    func deleteOnTheThumbnailRemovesTheScreenshot() {
        var removed = 0
        let harness = KeyPanel(.resultScreenshot)
        defer { harness.close() }
        guard fieldIsReady(harness, "thumbnail") != nil else { return }
        harness.model.callbacks.removeAttachment = { removed += 1 }
        harness.model.focus = .attachment
        #expect(eventually { harness.panel.firstResponder !== harness.field }, "the field kept the keyboard")
        harness.post("\u{7F}", keyCode: 51)
        #expect(eventually { removed == 1 }, "⌫ did not remove the screenshot")
        #expect(harness.model.focus == .field)
    }

    /// The other half of the rule: with nothing typed, ⏎ in the field is still
    /// the error's one action, and ⇧⇥ still reaches its button (DESIGN §4.3).
    @Test(.keyPanel)
    func anEmptyFieldsReturnIsStillTheErrorsAction() {
        let harness = KeyPanel(.streamingThinking)
        defer { harness.close() }
        guard let field = fieldIsReady(harness, "empty field") else { return }
        harness.model.showError(.engine(kind: .timedOut, engine: .claude, otherEngineReady: false, providerMessage: nil))
        #expect(eventually { field.placeholder == Copy.placeholder(mode: harness.model.mode) })
        #expect(harness.panel.firstResponder === field)

        harness.post("\r", keyCode: returnKeyCode)
        #expect(eventually { !harness.events.isEmpty }, "⏎ did nothing")
        #expect(harness.events == ["error:tryAgain"])

        harness.post("\u{19}", keyCode: 48, .shift)
        #expect(eventually { harness.model.focus == .button }, "⇧⇥ from the field went to \(harness.model.focus)")
    }
}
