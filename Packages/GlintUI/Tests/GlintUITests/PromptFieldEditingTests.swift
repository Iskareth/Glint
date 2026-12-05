//  PromptFieldEditingTests.swift — the field keeps what the user is doing in
//  it while the popover re-renders around it.
//
//  `PromptFieldView.updateNSView` runs on every SwiftUI update of the capsule:
//  a key typed, the capsule gaining or losing a line, a streaming delta that
//  re-lays out the popover, a focus change. Since M1 it wrote the draft into
//  the field's accessibility value each time, and on an editable `NSTextView`
//  that setter replaces the text and puts the caret at its end — measured: the
//  caret at 2 of "abcd" went to 4 on a write of the same "abcd", and with the
//  caret at 2 the first key typed landed there and the second at the end. So
//  nothing could be typed mid-draft, in the prompt or a follow-up, and
//  decision 61 asks the user to write while a turn streams.
//
//  It also wrote the binding back over the field whenever the two differed,
//  and while an input method composes they always do: the composition is the
//  field's, and reaches the binding only when it is committed (measured —
//  `setMarkedText` posts no text change). The next re-render threw it away.

import AppKit
import SwiftUI
import Testing
@testable import GlintUI

/// The answer area: the scroll view of the one text view in the popover that
/// is not the field.
@MainActor
func answerArea(in root: NSView) -> NSScrollView? {
    for subview in root.subviews {
        if let textView = subview as? NSTextView, !(textView is FieldTextView) {
            return textView.enclosingScrollView
        }
        if let area = answerArea(in: subview) { return area }
    }
    return nil
}

/// Streams `delta` into the answer and waits until the popover has laid the
/// answer area out taller — so until SwiftUI has run the update that delta
/// caused, which re-renders the capsule and calls the field's `updateNSView`
/// before anything is laid out. `delta` must add lines, or nothing grows; and
/// the harness must be built with `uncappedAnswer`, or a delta past the
/// area's cap (`resultAreaMaxHeight`, 320 pt in a harness) scrolls instead of
/// growing — measured: the second of two deltas did, and the wait failed.
@MainActor
func streamLines(_ delta: String, into harness: KeyPanel) -> Bool {
    guard let area = answerArea(in: harness.hosting) else {
        Issue.record("the popover has no answer area")
        return false
    }
    let before = area.frame.height
    harness.model.appendDelta(delta)
    return eventually { area.frame.height > before + 1 }
}

private let twoMoreLines = "\n\nAnother paragraph of the answer arrives."

/// For a harness whose answer must grow with every delta `streamLines` waits
/// on: no cap, so nothing scrolls instead.
@MainActor
private func uncappedAnswer(_ model: SessionModel) {
    model.resultAreaMaxHeight = 10_000
}

@MainActor private var oneLine: CGFloat { Tokens.Typography.AppKitFont.promptLineHeight }

/// Whether the field's slot — its scroll view, which `PromptCapsule` sizes to
/// the lines it shows — is `lines` tall, to half a point.
@MainActor
private func slotIs(_ lines: Int, _ field: NSTextView) -> Bool {
    guard let slot = field.enclosingScrollView?.frame else { return false }
    return abs(slot.height - CGFloat(lines) * oneLine) < 0.5
}

private let caretAtTwo = NSRange(location: 2, length: 0)

extension KeyPanelTests {
    /// ⇧⏎ mid-draft grows the capsule, so SwiftUI updates the field — and the
    /// next key goes where the caret is, not to the end of the draft.
    @Test(.keyPanel)
    func aKeyTypedMidDraftLandsAtTheCaretAsTheCapsuleGrows() {
        for scenario in [PopoverFixtures.Scenario.prompt, .result] {
            let label = scenario.rawValue
            let harness = KeyPanel(scenario)
            defer { harness.close() }
            guard let field = fieldIsReady(harness, label) else { continue }
            typeKeys("abcd", into: harness)
            #expect(eventually { harness.model.promptText == "abcd" },
                    "\(label): the draft reads \(field.string.debugDescription)")
            field.setSelectedRange(caretAtTwo)

            typeKeys("\n", into: harness)
            // The slot at two lines: SwiftUI has updated the capsule, and the
            // field with it, for the line ⇧⏎ added.
            #expect(eventually { harness.model.fieldLineCount == 2 && slotIs(2, field) },
                    "\(label): the capsule never grew to two lines")
            #expect(field.selectedRange() == NSRange(location: 3, length: 0),
                    "\(label): the capsule's update moved the caret to \(field.selectedRange())")

            typeKeys("k", into: harness)
            #expect(field.string == "ab\nkcd", "\(label): the field reads \(field.string.debugDescription)")
            #expect(eventually { harness.model.promptText == "ab\nkcd" },
                    "\(label): the draft reads \(harness.model.promptText.debugDescription)")
            // What the removed write was for: VoiceOver still reads the draft,
            // from the text view's own value.
            #expect(field.accessibilityValue() == "ab\nkcd",
                    "\(label): VoiceOver reads \(String(describing: field.accessibilityValue()))")
            #expect(field.accessibilityLabel() == Copy.AXLabel.promptField)
            // The mode, and below an answer what the field's keys do after
            // it (M6b, `SpokenKeysTests`).
            #expect(field.accessibilityHelp() == harness.model.fieldAccessibilityHint)
            #expect(field.accessibilityHelp()?.hasPrefix(Copy.modeName(harness.model.mode)) == true)
        }
    }

    /// Decision 61: the next message is written while this one streams, and
    /// every delta re-lays out the popover around the field.
    @Test(.keyPanel)
    func aKeyTypedMidDraftWhileATurnStreamsLandsAtTheCaret() {
        let harness = KeyPanel(.streaming, prepare: uncappedAnswer)
        defer { harness.close() }
        guard let field = fieldIsReady(harness, "streaming") else { return }
        typeKeys("abcd", into: harness)
        #expect(eventually { harness.model.promptText == "abcd" },
                "the draft reads \(field.string.debugDescription)")
        field.setSelectedRange(caretAtTwo)

        #expect(streamLines(twoMoreLines, into: harness), "the popover never laid out the first delta")
        #expect(field.selectedRange() == caretAtTwo, "a delta moved the caret to \(field.selectedRange())")
        typeKeys("k", into: harness)
        #expect(streamLines(twoMoreLines, into: harness), "the popover never laid out the second delta")
        #expect(field.selectedRange() == NSRange(location: 3, length: 0),
                "a delta moved the caret to \(field.selectedRange())")
        typeKeys("m", into: harness)

        #expect(field.string == "abkmcd", "the field reads \(field.string.debugDescription)")
        #expect(eventually { harness.model.promptText == "abkmcd" },
                "the draft reads \(harness.model.promptText.debugDescription)")
    }

    /// An input method's composition — marked text, which the binding never
    /// holds — lives through a re-render, and reaches the model when it is
    /// committed.
    @Test(.keyPanel)
    func aCompositionInProgressSurvivesARerender() {
        let harness = KeyPanel(.streaming, prepare: uncappedAnswer)
        defer { harness.close() }
        guard let field = fieldIsReady(harness, "composition") else { return }
        typeKeys("abcd", into: harness)
        #expect(eventually { harness.model.promptText == "abcd" },
                "the draft reads \(field.string.debugDescription)")
        field.setSelectedRange(caretAtTwo)
        field.setMarkedText("ka", selectedRange: caretAtTwo, replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(field.hasMarkedText() && field.string == "abkacd", "nothing is being composed: nothing to test")
        #expect(harness.model.promptText == "abcd", "the composition reached the model before it was committed")

        #expect(streamLines(twoMoreLines, into: harness), "the popover never laid out the delta")
        #expect(field.hasMarkedText(), "the re-render ended the composition; the field reads \(field.string.debugDescription)")
        #expect(field.markedRange() == NSRange(location: 2, length: 2), "the marked range is \(field.markedRange())")
        #expect(field.string == "abkacd", "the field reads \(field.string.debugDescription)")

        field.unmarkText()
        #expect(eventually { harness.model.promptText == "abkacd" },
                "the committed composition never reached the model: \(harness.model.promptText.debugDescription)")
    }

    /// ↓ through real AppKit dispatch while an input method composes the
    /// first word of an empty field with the history shown: the panel asks
    /// the table before the field sees the key, and to the model the field is
    /// empty — so without asking the field whether it composes, ↓ went to the
    /// history and the resign that followed ended the composition (the M5
    /// review, finding 8). `downIsNotClaimedWhileAnInputMethodComposes` holds
    /// the same rule without a key panel.
    @Test(.keyPanel)
    func downMidCompositionStaysWithTheInputMethod() {
        let harness = KeyPanel(.promptHistory)
        defer { harness.close() }
        guard let field = fieldIsReady(harness, "composing ↓") else { return }
        #expect(harness.model.showsHistory, "the fixture shows no history: nothing to test")
        field.setMarkedText("ka", selectedRange: NSRange(location: 2, length: 0),
                            replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(field.hasMarkedText(), "nothing is being composed: nothing to test")
        #expect(harness.model.promptText.isEmpty, "the composition reached the model before it was committed")

        harness.post("\u{F701}", keyCode: 125, [.function, .numericPad])
        #expect(harness.model.focus == .field, "↓ mid-composition moved focus to \(harness.model.focus)")
        #expect(harness.panel.firstResponder === field, "the field lost the keyboard mid-composition")
    }

    /// The other side of the composition rule: a draft the model takes away —
    /// a chip run by the pointer consumes it — leaves the field even while
    /// something is being composed in it. Left there, the text just sent came
    /// back into the model when the composition was committed, and the next ⏎
    /// sent it again (decision 61).
    @Test(.keyPanel)
    func aDraftConsumedMidCompositionStillLeavesTheField() {
        let harness = KeyPanel(.prompt)
        defer { harness.close() }
        guard let field = fieldIsReady(harness, "consumed") else { return }
        typeKeys("abcd", into: harness)
        #expect(eventually { harness.model.promptText == "abcd" },
                "the draft reads \(field.string.debugDescription)")
        field.setSelectedRange(caretAtTwo)
        field.setMarkedText("ka", selectedRange: caretAtTwo, replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(field.hasMarkedText(), "nothing is being composed: nothing to test")
        guard let chip = harness.model.chips.first else {
            Issue.record("the prompt has no chip to run")
            return
        }

        harness.controller.router.run(chip)
        #expect(harness.events == ["chip:\(chip.title):abcd"], "the chip did \(harness.events)")
        #expect(eventually { field.string.isEmpty && !field.hasMarkedText() },
                "the consumed draft is still in the field: \(field.string.debugDescription)")
        // The input method letting go brings nothing back.
        field.unmarkText()
        #expect(harness.model.promptText.isEmpty,
                "the sent draft came back: \(harness.model.promptText.debugDescription)")
    }
}
