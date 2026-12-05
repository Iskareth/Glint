//  PromptFieldView.swift — the editable half of the prompt capsule.
//
//  An `NSTextView` rather than a SwiftUI `TextField` for three reasons that
//  DESIGN makes requirements:
//
//    · ⇧⏎ inserts a newline and the capsule grows in 20 pt steps to three lines,
//      then scrolls internally (DESIGN §6.5) — a `TextField` cannot do that and
//      a `TextEditor` has no placeholder and no submit.
//    · ⏎, ⇧⏎, Esc and Tab must be *routed*, not swallowed: the claimed-key table
//      of DESIGN §4.3 decides what each one means, per state and per focus.
//    · The field draws no focus ring: its caret is its focus indicator
//      (DESIGN §6.3).

import AppKit
import SwiftUI

/// ⏎ as the prompt field received it, for `PopoverKeyRouter.handleFromField`.
/// The repeat travels beside the chord and never in it: `KeyChord` is
/// compared whole (`KeyMap.action(for:in:isRepeat:)`).
struct FieldReturnKey: Equatable {
    /// ⇧⏎, the field's newline.
    var shift: Bool
    /// The keyboard's auto-repeat of a ⏎ held down, which never applies or
    /// sends (M6b).
    var isRepeat: Bool
}

struct PromptFieldView: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    /// Spoken as the field's hint: `Edit mode` (DESIGN §10). The mode glyph is
    /// hidden from the tree, so this is the only thing that tells a VoiceOver
    /// user where Return will send the answer.
    let modeName: String
    let isFocused: Bool
    /// ⏎ or ⇧⏎: whether shift was held, and whether the key is held down and
    /// repeating. Returns whether the key was claimed; one that was not is the
    /// field's own, and it types a newline — which is what ⇧⏎ always is
    /// (DESIGN §4.3).
    let onReturn: (_ key: FieldReturnKey) -> Bool
    /// Esc (`cancelOperation:`), and whether it is held down and repeating:
    /// a held Esc stops a turn or closes a list once, and its repeats close
    /// nothing more (the M6b review).
    let onCancel: (_ isRepeat: Bool) -> Void
    let onTab: (_ forward: Bool) -> Void
    let onLineCountChange: (Int) -> Void
    /// Whether the field now holds a non-empty selection — what ⌘C turns on
    /// below an answer (DESIGN §4.3).
    let onSelectionChange: (_ hasSelection: Bool) -> Void
    /// The field became first responder. A click puts the caret here without
    /// any key passing through `KeyMap`, and focus has to follow it: left at
    /// `.result`, the next update would take the caret straight back out
    /// (`updateNSView` below), and the footer would name the wrong ⏎.
    let onBecomeFirstResponder: () -> Void
    /// The field's type: `type.prompt`, scaled by Glint's text size (M10a,
    /// decision 306). The line count follows it.
    var font: NSFont = Tokens.Typography.AppKitFont.prompt

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    /// The text view inside a scroll view of its own, because "beyond three
    /// lines the field scrolls internally" (DESIGN §6.5). `PromptCapsule`
    /// clamps the slot to three lines; the text view itself grows with its
    /// text, and the scroll view is what shows three of those lines — the
    /// ones around the caret. It was a bare text view in that slot, so a
    /// fourth line and the caret on it were laid out below the slot with
    /// nothing to bring them back, and, as views no longer clip by default on
    /// macOS 14, drawn over the rows below the capsule (M3 review).
    ///
    /// AppKit keeps the caret in view only while it is typed: the text view
    /// scrolls to it, and the clip view pulls its origin back into the
    /// document as the capsule grows. Two things it leaves are this view's —
    /// a caret placed in code, which includes the one a field opens with
    /// (`textViewDidChangeSelection`), and the slot coming to rest after the
    /// capsule's spring (`FieldScrollView`).
    func makeNSView(context: Context) -> NSScrollView {
        let textView = FieldTextView()
        textView.delegate = context.coordinator
        textView.onBecomeFirstResponder = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onBecomeFirstResponder()
        }
        // A field built into a popover already open, as a typed act's is after
        // the vendor's error: no update follows that would find it in its window,
        // and the opening's `focusPromptField` has long run.
        textView.onMovedToWindow = { [weak coordinator = context.coordinator, weak textView] in
            guard let coordinator, let textView, coordinator.parent.isFocused, let window = textView.window else { return }
            window.makeFirstResponder(textView)
        }
        textView.isRichText = false
        textView.drawsBackground = false
        textView.font = font
        // White on the dark glass, and a white caret: the caret alone shows
        // the field's focus (M10a; the popover is always dark).
        textView.textColor = Tokens.Palette.nsGlassPrimaryInk
        textView.insertionPointColor = Tokens.Palette.nsGlassPrimaryInk
        TextSelectionStyle.apply(to: textView)
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isVerticallyResizable = true
        // Text always wraps and never scrolls sideways (DESIGN §6.5): the text
        // view is as wide as the clip view, and its container — tracking its
        // width, the default — as wide as it.
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.placeholder = placeholder
        textView.string = text
        textView.setAccessibilityLabel(Copy.AXLabel.promptField)
        textView.setAccessibilityHelp(modeName)

        let scrollView = FieldScrollView()
        scrollView.documentView = textView
        // The capsule is the field's chrome; the scroll view adds none — no
        // scroller, no border, no background, no ring, no bounce.
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.verticalScrollElasticity = .none
        scrollView.horizontalScrollElasticity = .none
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.focusRingType = .none
        // What the field holds past three lines must not be drawn outside the
        // capsule. A clip view clips by default (measured — this line restates
        // it), but macOS 14 stopped views clipping in general, so it is stated
        // rather than assumed; `nothingPastTheThirdLineIsDrawnOutsideTheCapsule`
        // pins the outcome, and fails with this set to false.
        scrollView.contentView.clipsToBounds = true
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? FieldTextView else { return }
        let coordinator = context.coordinator
        coordinator.parent = self
        // The draft is written into the field when the two differ — except
        // while an input method composes in it and the model has not changed
        // the draft since. A composition is marked text the binding never
        // holds: AppKit reports it only once it is committed (measured —
        // `setMarkedText` posts no text change), so the two always differ
        // then, and writing the binding back threw the composition away on
        // the next update, which any key or delta causes
        // (`aCompositionInProgressSurvivesARerender`). A draft the model takes
        // away — a send or a chip consuming it — still leaves the field
        // mid-composition; kept, it came back into the model with the commit
        // and the next ⏎ sent it again
        // (`aDraftConsumedMidCompositionStillLeavesTheField`).
        if textView.string != text, !textView.hasMarkedText() || text != coordinator.agreedText {
            textView.string = text
        }
        coordinator.agreedText = text
        if textView.font != font {
            textView.font = font
            textView.needsDisplay = true
        }
        textView.placeholder = placeholder
        // No `setAccessibilityValue`: the text view reports its own string as
        // its value, and on an editable text view that setter *replaces* the
        // text — measured, a write of the same "abcd" moved the caret from 2
        // to 4. Run on every update — each key, each line the capsule gains,
        // each streaming delta — it sent the caret to the end of the draft,
        // and the next key typed mid-draft landed there, in the prompt and in
        // the follow-up written while a turn streams (decision 61).
        textView.setAccessibilityHelp(modeName)
        context.coordinator.reportLineCount(textView)

        guard let window = textView.window else { return }
        if isFocused {
            guard window.firstResponder !== textView else { return }
            // No animation may delay interaction: the field is typable on the
            // first frame of the morph, not at its end (DESIGN §7.2).
            window.makeFirstResponder(textView)
        } else if window.firstResponder === textView {
            // Focus moved to a chip or a control: the panel takes the keyboard
            // back so the claimed keys of DESIGN §4.3 reach `KeyMap` instead of
            // a text view that would beep at them.
            window.makeFirstResponder(nil)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PromptFieldView
        private var lastLineCount = 1
        /// The draft as the field and the model last agreed on it: what the
        /// field last reported, or what was last written into it. A binding
        /// that no longer reads this was changed by the model, not the field.
        var agreedText: String

        init(_ parent: PromptFieldView) {
            self.parent = parent
            agreedText = parent.text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            agreedText = textView.string
            (textView as? FieldTextView)?.needsDisplay = true
            reportLineCount(textView)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            let selection = textView.selectedRange()
            parent.onSelectionChange(selection.length > 0)
            // A caret placed in code scrolls nothing by itself — the text
            // view scrolls only for its own caret movement — so it is brought
            // among the lines shown here (DESIGN §6.5). A field opening on a
            // long draft was the case found — it showed the first three lines
            // with the caret on the fifth (measured) — and `FieldScrollView`
            // now covers that one as the slot is sized; this is for a caret
            // moved while the slot is still (`aCaretMovedInCodeIsBroughtIntoView`).
            (textView as? FieldTextView)?.scrollCaretToVisible()
        }

        func reportLineCount(_ textView: NSTextView) {
            guard let layoutManager = textView.layoutManager,
                  let container = textView.textContainer else { return }
            layoutManager.ensureLayout(for: container)
            var lines = 0
            var index = 0
            let glyphCount = layoutManager.numberOfGlyphs
            while index < glyphCount {
                var lineRange = NSRange()
                layoutManager.lineFragmentRect(forGlyphAt: index, effectiveRange: &lineRange)
                index = NSMaxRange(lineRange)
                lines += 1
            }
            // The empty line after a trailing newline has no glyph, so the loop
            // above never visits it — it is the extra line fragment. Uncounted,
            // ⇧⏎ put the caret on a line the capsule had no room for, and the
            // capsule grew only once a character was typed there.
            if layoutManager.extraLineFragmentRect.height > 0 { lines += 1 }
            let count = max(1, lines)
            guard count != lastLineCount else { return }
            lastLineCount = count
            parent.onLineCountChange(count)
        }

        /// DESIGN §4.3: ⏎, Esc and Tab are `KeyMap`'s — what ⏎ does depends on
        /// the state and on whether the field is empty — and ⇧⏎ inserts a
        /// newline. Everything else is the field's own.
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                // ⏎ and ⇧⏎ are the same selector — the standard key bindings
                // map both to `insertNewline:` — so the shift has to come from
                // the key itself. Lost, ⇧⏎ below an empty follow-up field was
                // ⏎: Replace, on a key meant to start a second line.
                let shift = (textView as? FieldTextView)?.shiftIsDown ?? false
                // A held ⏎ repeats as `insertNewline:` too; the repeat comes
                // from the key itself, as the shift does. Lost, a ⏎ held from
                // the send past the answer's end was Replace (M6b).
                let isRepeat = (textView as? FieldTextView)?.keyIsRepeat ?? false
                if !parent.onReturn(FieldReturnKey(shift: shift, isRepeat: isRepeat)) {
                    textView.insertText("\n", replacementRange: textView.selectedRange())
                }
                return true
            case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)),
                 // ⌥⏎ and ⌃⏎: unclaimed (DESIGN §4.3, `KeyChord(event:)`),
                 // so they are the field's line break — the same "\n" ⇧⏎
                 // types. `insertLineBreak:`'s own U+2028 would otherwise be
                 // sent to the engine as part of the prompt.
                 #selector(NSResponder.insertLineBreak(_:)):
                textView.insertText("\n", replacementRange: textView.selectedRange())
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                // Esc's repeat, from the key itself as ⏎'s is: lost, an Esc
                // held to stop a turn closed the popover over its answer.
                parent.onCancel((textView as? FieldTextView)?.keyIsRepeat ?? false)
                return true
            case #selector(NSResponder.insertTab(_:)):
                parent.onTab(true)
                return true
            case #selector(NSResponder.insertBacktab(_:)):
                parent.onTab(false)
                return true
            default:
                return false
            }
        }
    }
}

/// The field's scroll view: it brings the caret's line back into view each
/// time it tiles, which it does on every change of its size — the capsule
/// growing or shrinking a line, one spring tick at a time (DESIGN §6.5, §7).
///
/// Nothing else does. The capsule's spring overshoots three lines and settles
/// back, and as the slot shrinks back the clip view keeps its origin, so its
/// lower edge comes to rest inside the line being typed. Measured at 2×
/// (`atRestTheLineBeingTypedIsShownWhole`): at rest the field showed 30.6 to
/// 79.1 with the caret's line at 64 to 80 — the origin set during the
/// overshoot and left there while the slot settled from 48.7 to 48.5 pt.
/// Re-running on every size change, rather than once at the end, is what a
/// spring allows: no state of the view says it has settled.
final class FieldScrollView: NSScrollView {
    override func tile() {
        super.tile()
        (documentView as? FieldTextView)?.scrollCaretToVisible()
    }
}

/// Adds the placeholder, which `NSTextView` does not have, says when it
/// becomes first responder, which `NSTextViewDelegate` does not, keeps the
/// modifiers of the key it is interpreting, which `doCommandBy` does not pass,
/// and keeps all of its caret's line among the lines shown, where AppKit
/// keeps the caret only while it is typed, and only the caret.
final class FieldTextView: NSTextView {
    var placeholder: String = "" {
        didSet { needsDisplay = true }
    }

    var onBecomeFirstResponder: (() -> Void)?
    var onMovedToWindow: (() -> Void)?

    /// The modifiers of the key event `keyDown` is interpreting, for exactly as
    /// long as it interprets it.
    private var interpretingModifiers: NSEvent.ModifierFlags?

    /// Whether the key event `keyDown` is interpreting is an auto-repeat, for
    /// exactly as long as it interprets it.
    private var interpretingRepeat: Bool?

    /// Whether shift is held on the key that produced the current command.
    /// From the key event itself while `keyDown` runs — both the panel's
    /// redirect and AppKit's own delivery come through it — and from the
    /// application's current event for a command that arrives any other way.
    var shiftIsDown: Bool {
        let flags = interpretingModifiers ?? NSApplication.shared.currentEvent?.modifierFlags ?? []
        return flags.contains(.shift)
    }

    /// Whether the key that produced the current command is held down and
    /// repeating — from the same places as `shiftIsDown`. A command that
    /// arrives with no key event behind it is no repeat.
    var keyIsRepeat: Bool {
        if let interpretingRepeat { return interpretingRepeat }
        guard let event = NSApplication.shared.currentEvent else { return false }
        return KeyChord.isRepeat(event)
    }

    override func keyDown(with event: NSEvent) {
        interpretingModifiers = event.modifierFlags
        interpretingRepeat = KeyChord.isRepeat(event)
        defer {
            interpretingModifiers = nil
            interpretingRepeat = nil
        }
        super.keyDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onBecomeFirstResponder?() }
        return became
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onMovedToWindow?()
    }

    /// Scrolls the least that shows the whole line the caret is on: "the three
    /// lines shown are always the ones around the caret" (DESIGN §6.5).
    ///
    /// The line fragment, not the caret: `scrollRangeToVisible` counts a
    /// caret as shown while part of its line is not. Measured at 2×, under
    /// load, in one opening of a long draft in forty: the slot came to rest
    /// at 31.56 to 79.56 with the line at 64 to 80, and scrolling to the
    /// caret, asked at every tick to the spring's last, moved nothing
    /// (`aSlotLeftShortOfTheCaretsLineIsBroughtToAllOfIt`).
    ///
    /// A range is left alone: scrolling to it mid-drag would fight the text
    /// view's own autoscroll.
    func scrollCaretToVisible() {
        let selection = selectedRange()
        guard selection.length == 0, let line = lineFragment(at: selection.location) else { return }
        scrollToVisible(line)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        // The glass's quiet grey, #C7C7C7 — the placeholder, never the label
        // (DESIGN §10; M10a decision 307).
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font ?? Tokens.Typography.AppKitFont.prompt,
            .foregroundColor: Tokens.Palette.nsGlassSecondaryInk,
        ]
        let origin = CGPoint(x: textContainerInset.width, y: textContainerInset.height)
        placeholder.draw(at: origin, withAttributes: attributes)
    }

    /// The field shows focus with its caret, so nothing else is drawn for it.
    override var focusRingType: NSFocusRingType {
        get { .none }
        set { _ = newValue }
    }
}

extension NSTextView {
    /// The line fragment holding the character at `location`, in this view's
    /// coordinates. At the end of the text after a trailing newline that is
    /// the extra line fragment, which has no glyph — the empty line ⇧⏎ makes.
    func lineFragment(at location: Int) -> CGRect? {
        guard let layoutManager, let textContainer else { return nil }
        layoutManager.ensureLayout(for: textContainer)
        let length = (string as NSString).length
        let line: CGRect
        if location >= length, layoutManager.extraLineFragmentRect.height > 0 {
            line = layoutManager.extraLineFragmentRect
        } else if length > 0 {
            let glyph = layoutManager.glyphIndexForCharacter(at: min(location, length - 1))
            line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        } else {
            return nil
        }
        return line.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }
}
