//  AXLiveTests.swift — the strategy chain against four real surfaces.
//
//  Opt-in (`GLINT_AX_TESTS=1`), never in CI, and skipped with a sentence saying
//  why when the machine cannot run them. `Tools/ax-tests.sh` sets all of it up.
//
//  **What these add that 230 headless tests cannot.** A fake `AXClient` answers
//  what its fixture says. A real one crosses a process boundary and can answer
//  slowly, partially, or not at all — and every bug that reached the owner in
//  M1 lived in exactly that gap. These are few on purpose: one per surface, on
//  the claim that surface exists to make.

import AppKit
import Foundation
import GlintCore
import Testing
@testable import GlintAccess

/// **Serialized, and it has to be.** swift-testing runs tests in parallel by
/// default, so the first version of this file launched five beds at once. They
/// fought each other for focus — which is the one thing every read depends on,
/// since "which app is in front" is the first question the chain asks — and a
/// bed that lost the fight failed a test that was really about something else.
/// The owner saw it as windows popping up repeatedly and one left behind.
///
/// Addressing the command channel by pid fixed the crosstalk; it cannot fix
/// focus, because there is only one frontmost app on a Mac. These are
/// inherently exclusive of each other and of the person using the machine.
@Suite(.serialized)
struct AccessibilityLiveTests {

/// Runs `body` against a freshly launched bed, or records a skip.
@MainActor
private static func withTestBed(_ body: (TestBed) async -> Void) async {
    switch AXTestGate.availability() {
    case .notRequested:
        // The normal case: `swift test` and CI run without the gate and stay
        // green. Silent on purpose — a line per test per run is noise.
        return
    case let .unavailable(reason):
        // Someone asked for these and did not get them. That is a failure:
        // a green tick for a test that did nothing is worse than a red one.
        Issue.record("GLINT_AX_TESTS=1 but these cannot run — \(reason)")
        return
    case .ready:
        break
    }
    guard let bed = await TestBed.launch() else {
        Issue.record("GlintTestBed did not start, or never answered")
        return
    }
    defer { bed.quit() }
    await body(bed)
}

// MARK: - The surfaces

/// `NSTextView` is the shape the whole chain is written for: an `AXTextArea`
/// answering `AXSelectedText`, a range, and bounds.
@MainActor
@Test static func aRealTextViewIsReadThroughAXSelectedText() async {
    await Self.withTestBed { bed in
        let selected = await bed.select("The quick brown fox jumps over the lazy dog.",
                                        range: NSRange(location: 4, length: 15), in: .textView)
        #expect(selected == "quick brown fox", "the bed did not select — \(selected ?? "nil")")

        let outcome = await bed.makeReader().passiveRead(bed.target())

        #expect(outcome.selection.text == "quick brown fox")
        #expect(outcome.selection.strategyUsed == .axSelectedText)
        #expect(outcome.selection.isEditable)
        // Bounds are what the spark is anchored to; a read without them falls
        // back to the pointer (PLAN §4.6 step 7).
        #expect(outcome.selection.bounds != nil)
        #expect(outcome.selection.boundsSource == .selectionBounds)
    }
}

/// `NSTextField` reports role `AXTextField` — the same role a secure field
/// reports. Having both is what makes the next test mean anything.
@MainActor
@Test static func aRealTextFieldIsReadAndIsEditable() async {
    await Self.withTestBed { bed in
        let selected = await bed.select("draft subject line",
                                        range: NSRange(location: 6, length: 7), in: .textField)
        #expect(selected == "subject", "the bed did not select — \(selected ?? "nil")")

        let outcome = await bed.makeReader().passiveRead(bed.target())

        #expect(outcome.selection.text == "subject")
        #expect(outcome.selection.isEditable)
    }
}

/// **The one THREAT-MODEL names.** A real `NSSecureTextField` reports role
/// `AXTextField` with subrole `AXSecureTextField`, and until this app existed
/// that shape had only ever been asserted against a fake that answered whatever
/// the fixture said. M2 is accepted on "nothing is read from password fields".
@MainActor
@Test static func aRealSecureFieldIsRefusedAndNothingIsRead() async {
    await Self.withTestBed { bed in
        let selected = await bed.select("hunter2-correct-horse",
                                        range: NSRange(location: 0, length: 21), in: .secureField)
        // The bed confirms a selection exists — so a refusal below is Glint's
        // guard working, not an empty field.
        #expect(selected == "hunter2-correct-horse", "the bed did not select — \(selected ?? "nil")")

        let outcome = await bed.makeReader().passiveRead(bed.target())

        guard case let .blocked(refusal, selection) = outcome else {
            Issue.record("a real secure field was not refused: \(outcome)")
            return
        }
        // **Either guard, and the first run measured which.** This asserted
        // `.secureField` until the owner's run on 2026-09-23, which answered
        // `.secureInput`: focusing a real `NSSecureTextField` turns on Secure
        // Event Input system-wide, so `GuardRail.beforeAnyRead` refuses before
        // a single accessibility call reaches the app, and the subrole check
        // never runs. That is the stronger of the two outcomes, not a weaker
        // one. The subrole guard is the backstop for password fields that do
        // *not* raise secure input — which a native one, it turns out, always
        // does — and its own headless tests still pin it.
        #expect(refusal == .secureInput || refusal == .secureField,
                "refused, but by \(refusal) — not a password guard")
        print("[ax] a real NSSecureTextField was refused by \(refusal)")
        #expect(selection.text.isEmpty)
        // Belt and braces: the password must not appear anywhere in what came
        // back, whatever shape the outcome takes.
        #expect(!String(describing: outcome).contains("hunter2"))
    }
}

/// A `contenteditable` web area is where the selection is an
/// `AXSelectedTextMarkerRange` and not a range at all — the path Gmail and
/// every Chromium target take (PLAN §4.6 step 3). WebKit here rather than
/// Chromium because it needs no `AXEnhancedUserInterface` and no browser
/// installed; the Chromium half stays a matrix row.
@MainActor
@Test static func aRealWebAreaIsReadThroughItsSelection() async {
    await Self.withTestBed { bed in
        let selected = await bed.select("Thanks for the update — I will take a look today.",
                                        range: NSRange(location: 0, length: 24), in: .webArea)
        #expect(selected == "Thanks for the update — ", "the bed did not select — \(selected ?? "nil")")

        let outcome = await bed.makeReader().passiveRead(bed.target())

        #expect(outcome.selection.text.contains("Thanks for the update"))
        // Which strategy answered is *recorded*, not asserted: WebKit may serve
        // this through `AXSelectedText` or through text markers depending on
        // where focus sits, and both are correct. What must hold is that a web
        // area is readable at all — the claim the Gmail matrix rows rest on.
        print("[ax] web area answered via \(String(describing: outcome.selection.strategyUsed))")
        #expect(outcome.selection.isEditable, "a contenteditable body was not classified editable")
    }
}

/// The guard that comes before any of them: the bed is not Glint, so a read of
/// it must not be refused as our own window. This is the live counterpart of
/// `theFocusedElementRouteNeverAnswersWithGlint`.
/// IME composition (PLAN §7, M2 — "IME composition added to the matrix"). The
/// bed types uncommitted text the way a Japanese or Pinyin input method does,
/// over a selection; this records what a real text view then tells
/// Accessibility. It measures before it guards: whatever Glint does about a
/// composition has to be built on what the attribute actually says, and the SDK
/// header only says it exists (`NSAccessibilityTextInputMarkedRangeAttribute`,
/// macOS 10.6).
@MainActor
@Test static func aRealCompositionIsVisibleToAccessibility() async {
    await Self.withTestBed { bed in
        let echo = await bed.compose("にほん", over: NSRange(location: 4, length: 5),
                                     of: "The quick brown fox.", in: .textView)
        guard let echo, let marked = echo.markedRange else {
            Issue.record("the bed did not compose — \(String(describing: echo))")
            return
        }
        // Three UTF-16 units, replacing "quick".
        #expect(marked == NSRange(location: 4, length: 3), "the bed marked \(marked)")

        let ax = SystemAXClient()
        let app = ax.application(pid: bed.pid)
        guard let focused = ax.element(AXAttribute.focusedUIElement, of: app) else {
            Issue.record("the bed reports no focused element")
            return
        }
        let reported = ax.value("AXTextInputMarkedRange", of: focused)?.rangeValue
        let selectedRange = ax.value(AXAttribute.selectedTextRange, of: focused)?.rangeValue
        let selectedText = ax.string(AXAttribute.selectedText, of: focused)
        // Positions and lengths only; the fixture text is ours, but the habit
        // is the product's (CLAUDE.md: never log a selection).
        print("""
        composition: bed marked \(marked); AX reports marked \(reported.map { "\($0)" } ?? "nothing"), \
        selected range \(selectedRange.map { "\($0)" } ?? "nothing"), \
        selected text \(selectedText.map { "\($0.utf16.count) units" } ?? "nothing")
        """)
        #expect(reported == marked, "AXTextInputMarkedRange did not report the composition")

        // And the guard built on it: the uncommitted word is not a selection.
        let outcome = await bed.makeReader().passiveRead(bed.target())
        #expect(!outcome.selection.hasText, "a real composition was read as a selection")
    }
}

@MainActor
@Test static func aRealOtherApplicationIsNotMistakenForOurOwnWindow() async {
    await Self.withTestBed { bed in
        await bed.select("some text", range: NSRange(location: 0, length: 9), in: .textView)
        let outcome = await bed.makeReader().passiveRead(bed.target())
        if case let .blocked(refusal, _) = outcome {
            #expect(refusal != .ownWindow, "the bed was mistaken for Glint's own window")
        }
    }
}

// MARK: - The bed itself

/// **Is the fixture working?** — asked separately, and without the
/// Accessibility grant, because the two diagnoses are otherwise
/// indistinguishable: a failing read means either "Glint could not read it" or
/// "nothing was ever selected", and those are completely different bugs.
///
/// This needs only a window server and a built bed, so it runs on a machine
/// that has not granted Accessibility to anything — which is the state a
/// contributor is in on their first attempt.
@MainActor
@Test static func theTestBedAnswersOnEverySurface() async {
    switch AXTestGate.canDriveTheBed() {
    case .notRequested: return
    case let .unavailable(reason):
        Issue.record("GLINT_AX_TESTS=1 but the bed cannot be driven — \(reason)")
        return
    case .ready: break
    }
    guard let bed = await TestBed.launch() else {
        Issue.record("GlintTestBed did not start, or never answered")
        return
    }
    defer { bed.quit() }

    // Each surface selects, and says what it selected. The web area's is the
    // one worth watching: its selection is made by the page's own JavaScript,
    // so an empty answer here means the document never loaded.
    let cases: [(TestBedSurface, String, NSRange, String)] = [
        (.textView, "The quick brown fox jumps over the lazy dog.", NSRange(location: 4, length: 15), "quick brown fox"),
        (.textField, "draft subject line", NSRange(location: 6, length: 7), "subject"),
        (.secureField, "hunter2-correct-horse", NSRange(location: 0, length: 21), "hunter2-correct-horse"),
        (.webArea, "Thanks for the update.", NSRange(location: 0, length: 21), "Thanks for the update"),
    ]
    for (surface, text, range, expected) in cases {
        let answered = await bed.select(text, range: range, in: surface)
        #expect(answered == expected,
                "\(surface.rawValue) selected \(answered.map { "\"\($0)\"" } ?? "nothing")")
    }
}

}
