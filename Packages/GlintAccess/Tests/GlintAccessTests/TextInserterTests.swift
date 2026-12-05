//  TextInserterTests.swift — the insertion pipeline of ARCHITECTURE §7.
//
//  Headless: a fake clock (so the 8 s restore cap costs nothing), a fake
//  pasteboard, a fake event poster and a fake accessibility tree. The real
//  clipboard is never touched.

import CoreGraphics
import Foundation
import GlintCore
import Testing
@testable import GlintAccess

/// A handoff that never happens — Glint's panel kept key.
struct StuckFocusHandoff: FocusHandoff {
    func waitForPanelHandoff(timeout _: Duration) async -> Bool { false }
}

private func pasteHarness(
    bundleID: String = "com.example.editor",
    valueBefore: String = "the document so far",
    selectedText: String = "the selection",
    frontmostPID: pid_t = 42
) -> (harness: Harness, clock: FakeClock, focused: FakeElement, selection: Selection) {
    var harness = Harness()
    let clock = FakeClock()
    harness.clock = clock
    harness.pasteboard.clock = clock

    let (_, focused, _) = harness.stubApp(pid: 42, selectedText: selectedText, value: valueBefore)
    harness.workspace.frontmost = RunningApp(pid: frontmostPID, bundleID: bundleID, name: "Editor")

    // The app acts on the keystroke: it appends whatever is on the clipboard.
    harness.poster.onPost = { [pasteboard = harness.pasteboard, focused] keystroke, _ in
        guard keystroke == .commandV, let pasted = pasteboard.readString() else { return }
        let current = focused.values[AXAttribute.value]?.stringValue ?? ""
        focused.values[AXAttribute.value] = .string(current + pasted)
    }

    let selection = Selection(text: selectedText, range: nil, bounds: nil, isEditable: true,
                              pid: 42, bundleID: bundleID, windowTitle: "Untitled",
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)
    return (harness, clock, focused, selection)
}

// MARK: - The happy path

@Test func aPasteIsVerifiedAndTheClipboardComesBackByteForByte() async {
    let (harness, _, _, selection) = pasteHarness()
    let before = harness.pasteboard.capture()

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection, action: .replace)

    #expect(outcome == .verified(.paste))
    #expect(harness.poster.posts.map(\.0) == [.commandV])
    // Posted to the recorded pid, never globally (PLAN §4.7).
    #expect(harness.poster.posts.first?.1 == 42)
    // Tagged transient so clipboard managers skip it.
    #expect(harness.pasteboard.writtenTransient == ["the rewritten text"])
    // And the user's clipboard is exactly what it was: same items, same
    // flavours, same order, same bytes.
    #expect(harness.pasteboard.capture().matches(before))
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
}

@Test func anAppWithNothingToReadBackStillGetsItsPasteAndIsReportedHonestly() async {
    let (harness, _, focused, selection) = pasteHarness()
    // A web area: no AXValue to verify against, and no count either.
    focused.values.removeValue(forKey: AXAttribute.value)
    harness.poster.onPost = nil

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .uncheckable(.paste))
    #expect(harness.poster.posts.count == 1)
}

// MARK: - Never retry (PLAN §4.7, §11)

@Test func aFailedPasteIsNeverRetried() async {
    let (harness, _, _, selection) = pasteHarness()
    // The app ignores the keystroke, so the read-back cannot confirm anything.
    harness.poster.onPost = nil

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .unverifiable(.paste))
    // Exactly one ⌘V. A retry after the restore would paste the user's
    // previous clipboard, which may be a password.
    #expect(harness.poster.posts.count == 1)
    #expect(harness.pasteboard.writtenTransient.count == 1)
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
}

// MARK: - The refusals, each of which writes nothing

@Test func aChangedSelectionRefusesAndWritesNothing() async {
    let (harness, _, focused, selection) = pasteHarness()
    // The user moved on between the read and the Return.
    focused.values[AXAttribute.selectedText] = .string("something else entirely")

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .refused(.selectionChanged))
    #expect(harness.poster.posts.isEmpty)
    #expect(harness.pasteboard.writtenTransient.isEmpty)
}

@Test func aMovedRangeIsTreatedExactlyLikeAChangedSelection() async {
    let (harness, _, focused, _) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 90, length: 3))
    let selection = Selection(text: "the selection", range: NSRange(location: 0, length: 13),
                              bounds: nil, isEditable: true, pid: 42,
                              bundleID: "com.example.editor", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .refused(.selectionChanged))
    #expect(harness.pasteboard.writtenTransient.isEmpty)
}

@Test func athirdAppInFrontRefusesBeforeTheClipboardIsTouched() async {
    let (harness, _, _, selection) = pasteHarness(frontmostPID: 77)
    let before = harness.pasteboard.capture()

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .refused(.appSwitched))
    #expect(harness.poster.posts.isEmpty)
    #expect(harness.pasteboard.writtenTransient.isEmpty)
    #expect(harness.pasteboard.capture().matches(before))
}

/// The app-switch guard of step 2b runs before the app-element resolution, the
/// focused-element lookup, the role reads, the range read, the pasteboard
/// capture and a full `AXValue` read — a window measured at 183–304 ms on a
/// first touch. If the user leaves in that window, nothing may be written:
/// the caret move is an AX write into a background app and the pasteboard write
/// destroys the clipboard, and neither is undone by refusing afterwards.
@Test func leavingAfterTheAppSwitchGuardStillWritesNothing() async {
    let (harness, _, _, selection) = pasteHarness()
    let before = harness.pasteboard.capture()
    // The user switches away exactly while the field's value is being read —
    // after step 2b said yes, before anything has been written.
    harness.ax.onAttributeRead = { [workspace = harness.workspace] name in
        guard name == AXAttribute.value else { return }
        workspace.frontmost = RunningApp(pid: 77, bundleID: "com.other.app", name: "Other")
    }

    let outcome = await harness.makeInserter().apply("text", to: selection,
                                                     action: .insertAtCaret)

    #expect(outcome == .refused(.appSwitched))
    // No caret move: that is an AX write into an application that is no longer
    // in front, and nothing undoes it.
    #expect(harness.ax.attributeWrites.isEmpty)
    // And no cleared clipboard.
    #expect(harness.pasteboard.writtenTransient.isEmpty)
    #expect(harness.pasteboard.capture().matches(before))
    #expect(harness.poster.posts.isEmpty)
}

/// One pasteboard, two actors on two executors. The reader's explicit copy and
/// this cycle must not interleave over it.
@Test func aPasteRefusesWhileAnotherClipboardCycleHoldsTheBoard() async {
    let (harness, _, _, selection) = pasteHarness()
    let before = harness.pasteboard.capture()
    #expect(harness.clipboard.acquire())

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .refused(.clipboardChangedUnderUs))
    #expect(harness.pasteboard.writtenTransient.isEmpty)
    #expect(harness.pasteboard.capture().matches(before))
    #expect(harness.poster.posts.isEmpty)
    harness.clipboard.release()
}

/// And the lock is released on every path, including the refusals — otherwise
/// one refusal would disable the clipboard strategies for the rest of the
/// session.
@Test func theClipboardIsHandedBackAfterAPaste() async {
    let (harness, _, _, selection) = pasteHarness()

    _ = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(harness.clipboard.acquire())
    harness.clipboard.release()
}

@Test func aPanelThatKeepsFocusRefuses() async {
    let (harness, _, _, selection) = pasteHarness()

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace,
                                                     handoff: StuckFocusHandoff())

    #expect(outcome == .refused(.panelKeptFocus))
    #expect(harness.poster.posts.isEmpty)
}

@Test func anUnsnapshottableClipboardRefusesAndLeavesItAlone() async {
    let (harness, _, _, selection) = pasteHarness()
    harness.pasteboard.unreadableTypes = 1

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .refused(.clipboardNotSnapshottable))
    #expect(harness.poster.posts.isEmpty)
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
}

@Test func secureInputRefusesTheWriteToo() async {
    let (harness, _, _, selection) = pasteHarness()
    harness.secure.enabled = true

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .refused(.secureInput))
    #expect(harness.poster.posts.isEmpty)
}

@Test func aFailedKeystrokePutsTheClipboardBack() async {
    let (harness, _, _, selection) = pasteHarness()
    harness.poster.succeeds = false

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .refused(.eventPostFailed))
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
}

// MARK: - Restore timing (PLAN §4.7)

@Test func theRestoreWaitsForTheReadReceipt() async {
    let (harness, clock, _, selection) = pasteHarness()

    _ = await harness.makeInserter().apply("text", to: selection, action: .replace)

    // The app read the promised string straight away, so the wait is the
    // 200 ms settle and not the 8 s cap.
    #expect(harness.pasteboard.receipts?.readCount == 1)
    #expect(clock.sleeps.reduce(Duration.zero, +) < .seconds(8))
}

@Test func aReceiptThatNeverArrivesStillRestoresAtTheCap() async {
    let (harness, clock, _, selection) = pasteHarness()
    // An app that never reads the pasteboard at all.
    harness.pasteboard.readsImmediately = false
    harness.poster.onPost = nil

    _ = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(harness.pasteboard.receipts?.readCount == 0)
    // It waited the full cap rather than restoring early — restoring early is
    // what pastes the user's previous clipboard into their document.
    #expect(clock.sleeps.reduce(Duration.zero, +) >= .seconds(8))
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
}

/// A fixed restore delay is set for apps that do **not** service pasteboard
/// promises, so handing one a promise means waiting blind for a receipt that
/// cannot arrive. `Tools/spike-ax.swift` switches to an eager `setString`
/// whenever `--restore fixed=Nms` is given, and so does this.
@Test func aProfileWithAFixedRestoreDelayWritesEagerlyAndWaitsThatLong() async {
    var (harness, clock, _, _) = pasteHarness(bundleID: "com.example.lazy")
    let lazy = AppProfile(match: "com.example.lazy", family: .electron,
                          insertion: .paste, restoreDelay: .milliseconds(400))
    harness.profiles = AppProfiles(byBundleID: ["com.example.lazy": lazy])
    let selection = Selection(text: "the selection", range: nil, bounds: nil, isEditable: true,
                              pid: 42, bundleID: "com.example.lazy", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    _ = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(harness.pasteboard.writtenEagerly == ["text"])
    // No promise was made, so no receipt can arrive and the delay is the answer.
    #expect(harness.pasteboard.receipts == nil)
    #expect(clock.sleeps.contains(.milliseconds(400)))
}

/// The other half of the rule: with no fixed delay the receipt path is what
/// runs, and a profile's delay never replaces it. `theRestoreWaitsForTheRead-
/// Receipt` covers the timing; this covers the write mode it depends on.
@Test func aProfileWithNoFixedDelayStillPromisesTheString() async {
    let (harness, _, _, selection) = pasteHarness()

    _ = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(harness.pasteboard.writtenTransient == ["text"])
    #expect(harness.pasteboard.writtenEagerly.isEmpty)
    #expect(harness.pasteboard.receipts?.readCount == 1)
}

// MARK: - Per-app repairs and the other strategies

@Test func slackStripsATrailingNewlineBeforeItIsPasted() async {
    let (harness, _, _, _) = pasteHarness(bundleID: "com.tinyspeck.slackmacgap")
    let selection = Selection(text: "the selection", range: nil, bounds: nil, isEditable: true,
                              pid: 42, bundleID: "com.tinyspeck.slackmacgap", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    _ = await harness.makeInserter().apply("sounds good\n", to: selection, action: .replace)

    // A trailing newline in the Slack composer sends the message (APP-COMPAT Q11).
    #expect(harness.pasteboard.writtenTransient == ["sounds good"])
}

@Test func insertBelowPrefixesANewline() async {
    let (harness, _, focused, selection) = pasteHarness()
    // Insert needs a caret, and a real `AXTextArea` reports one. Until the
    // collapse became a precondition this line was not here, and the test
    // passed *because of* the defect: with no range the old code fell through
    // to a ⌘V onto the standing selection, which replaced it — and the
    // assertion below, which only looks at the clipboard, could not tell.
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 9))

    _ = await harness.makeInserter().apply("a new paragraph", to: selection,
                                           action: .insertAtCaret, insertBelow: true)

    #expect(harness.pasteboard.writtenTransient == ["\na new paragraph"])
}

@Test func insertAtCaretCollapsesTheSelectionFirst() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 9))

    _ = await harness.makeInserter().apply("appended", to: selection, action: .insertAtCaret)

    #expect(focused.values[AXAttribute.selectedTextRange]?.rangeValue == NSRange(location: 13, length: 0))
}

/// TextEdit is on the AX-set allow-list (PLAN §4.7).
private func axSetSelection() -> Selection {
    Selection(text: "the selection", range: nil, bounds: nil, isEditable: true,
              pid: 42, bundleID: "com.apple.textedit", windowTitle: nil,
              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)
}

/// APP-COMPAT Q8: the API reports success and the app changes nothing at all —
/// not its value, not its selection.
private func ignoreTheWrite(_ focused: FakeElement, keeping selectedText: String) {
    focused.onSet = { [focused] name, _ in
        guard name == AXAttribute.selectedText else { return }
        focused.values[name] = .string(selectedText)
    }
}

/// An AX set whose read-back does not agree is **not** success — and it is not
/// `.refused` either. `InsertionOutcome.refused` promises "nothing was written
/// anywhere", and once `AXUIElementSetAttributeValue` has returned success that
/// promise cannot be made. `.unverifiable` is the honest answer: not applied,
/// still behind a Paste button, and no claim about the user's document.
@Test func anAXSetThatChangesNothingIsNotASuccess() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit")
    ignoreTheWrite(focused, keeping: "the selection")

    let outcome = await harness.makeInserter().apply("rewritten", to: axSetSelection(),
                                                     action: .replace)

    #expect(outcome == .unverifiable(.axSet))
    #expect(focused.values[AXAttribute.value]?.stringValue == "the document so far")
    // No clipboard involvement at all on this path.
    #expect(harness.pasteboard.writtenTransient.isEmpty)
}

/// The value read-back can disagree while the write landed — an AppKit text
/// view that substitutes a curly apostrophe makes `occurrences(of:)` miss. So
/// the value check does not return on its own: control falls through to the
/// attribute that was actually written, read straight back.
@Test func anAXSetIsVerifiedByReadingBackTheAttributeItWrote() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit")
    // The value is normalised beyond recognition; AXSelectedText is not.
    focused.onSet = { [focused] name, _ in
        guard name == AXAttribute.selectedText else { return }
        focused.values[AXAttribute.value] = .string("the document so far, rewritten\u{2019}")
    }

    let outcome = await harness.makeInserter().apply("rewritten", to: axSetSelection(),
                                                     action: .replace)

    #expect(outcome == .verified(.axSet))
}

/// A character-count delta is **not** the read-back CLAUDE.md and
/// THREAT-MODEL T14 require ("an AX set counts as success only when the
/// read-back matches"), so the AX-set path does not consult one at all. A count
/// that moved while both read-backs disagree stays `.unverifiable`.
@Test func anAXSetIsNeverVerifiedByACharacterCountAlone() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit")
    focused.values[AXAttribute.numberOfCharacters] = .int(19)
    focused.onSet = { [focused] name, _ in
        guard name == AXAttribute.selectedText else { return }
        focused.values[name] = .string("the selection")
        focused.values[AXAttribute.numberOfCharacters] = .int(37)
    }

    let outcome = await harness.makeInserter().apply("rewritten", to: axSetSelection(),
                                                     action: .replace)

    #expect(outcome == .unverifiable(.axSet))
}

/// And an app that answers neither read-back is unverifiable too — never
/// `.refused`, because the OS accepted the write.
@Test func anAXSetIntoAnAppThatAnswersNothingIsUnverifiable() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit")
    focused.values.removeValue(forKey: AXAttribute.value)
    ignoreTheWrite(focused, keeping: "the selection")

    let outcome = await harness.makeInserter().apply("rewritten", to: axSetSelection(),
                                                     action: .replace)

    #expect(outcome == .unverifiable(.axSet))
}

/// The one place on the AX-set path where `.refused` is honest: the OS itself
/// rejected the write, so nothing was written anywhere.
@Test func anAXSetTheOSRejectsIsARefusalBecauseNothingWasWritten() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit")
    focused.faults["set:" + AXAttribute.selectedText] = .cannotComplete

    let outcome = await harness.makeInserter().apply("rewritten", to: axSetSelection(),
                                                     action: .replace)

    #expect(outcome == .refused(.axSetFailed))
    #expect(focused.values[AXAttribute.value]?.stringValue == "the document so far")
}

@Test func anAXSetThatTheReadBackConfirmsIsASuccess() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit")
    focused.onSet = { name, value in
        guard name == AXAttribute.selectedText, let written = value.stringValue else { return }
        let current = focused.values[AXAttribute.value]?.stringValue ?? ""
        focused.values[AXAttribute.value] = .string(current + written)
    }
    let selection = Selection(text: "the selection", range: nil, bounds: nil, isEditable: true,
                              pid: 42, bundleID: "com.apple.textedit", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    let outcome = await harness.makeInserter().apply("rewritten", to: selection, action: .replace)

    #expect(outcome == .verified(.axSet))
}

@Test func copyPutsTheResultOnTheClipboardWithoutTheTransientMarkers() async {
    let (harness, _, _, selection) = pasteHarness()

    let outcome = await harness.makeInserter().apply("just copy this", to: selection, action: .copy)

    #expect(outcome == .copied)
    #expect(harness.pasteboard.writtenPlain == ["just copy this"])
    #expect(harness.pasteboard.writtenTransient.isEmpty)
    #expect(harness.poster.posts.isEmpty)
}

// MARK: - The frontmost guard, and Glint's own pid (owner report, M1)
//
// `AXFocusedApplication` on the system-wide element answered nothing at all on
// macOS 15.7.7 (APP-COMPAT §8), so route 2 — `AXFocusedUIElement` → owning pid
// — is load-bearing. Route 2 measures **keyboard focus**, which is Glint's own
// popover while it is key and for a moment after it is ordered out. Compared
// against the source pid, that is "the user switched away", and every insertion
// was refused. `Tools/spike-ax.swift` cannot hit this: it runs in a terminal
// process that never takes key while it measures.

/// Points the system-wide element's `AXFocusedUIElement` at `pid`.
private func stubSystemWideFocus(_ harness: Harness, ownedBy pid: pid_t) {
    let owner = harness.ax.application(pid: pid)
    let systemWide = FakeElement(role: "AXSystemWide")
    guard let element = FakeAXClient.element(owner) else { return }
    systemWide.values[AXAttribute.focusedUIElement] = .element(element.handle)
    harness.ax.systemWideElement = systemWide
}

@Test func glintsOwnPidIsNeverTheAnswerToWhichAppIsInFront() {
    let harness = Harness()
    harness.stubApp(pid: 42)
    harness.workspace.frontmost = RunningApp(pid: 42, bundleID: "com.example.editor", name: "Editor")
    stubSystemWideFocus(harness, ownedBy: harness.workspace.ownPID())

    // The accessibility routes name "Glint" here, which is true and useless.
    // The resolver excludes its own pid on every route, so the question the
    // insertion guard actually means is the only one it can be asked, and it
    // answers the source app through the route that can still see it.
    let answer = harness.frontmost.resolvePIDOnCurrentExecutor()
    #expect(answer?.pid == 42)
    #expect(answer?.route == .workspace)
}

@Test func anInsertionProceedsWhileTheFocusedElementIsStillGlintsOwn() async {
    let (harness, _, _, selection) = pasteHarness()
    stubSystemWideFocus(harness, ownedBy: harness.workspace.ownPID())

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection,
                                                     action: .replace)

    #expect(outcome == .verified(.paste))
    #expect(harness.poster.posts.map(\.1) == [42])
}

/// The guard still does its job: a **different** application in front refuses,
/// and nothing is written.
@Test func aThirdAppStillRefusesEvenWhenGlintHoldsKeyboardFocus() async {
    let (harness, _, _, selection) = pasteHarness(frontmostPID: 77)
    stubSystemWideFocus(harness, ownedBy: harness.workspace.ownPID())
    let before = harness.pasteboard.capture()

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .refused(.appSwitched))
    #expect(harness.poster.posts.isEmpty)
    #expect(harness.pasteboard.writtenTransient.isEmpty)
    #expect(harness.pasteboard.capture().matches(before))
}

// MARK: - The range check: overlap, not equality

@Test func anOffByOneRangeIsNotAChangedSelection() async {
    let (harness, _, focused, _) = pasteHarness()
    // Electron's documented off-by-one, and what an AppKit text view reports
    // after its window regains key.
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 1, length: 13))
    let selection = Selection(text: "the selection", range: NSRange(location: 0, length: 13),
                              bounds: nil, isEditable: true, pid: 42,
                              bundleID: "com.example.editor", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection,
                                                     action: .replace)

    #expect(outcome == .verified(.paste))
}

@Test func twoCaretsOneUnitApartAreTheSamePlace() {
    #expect(TextInserter.describeSameSelection(NSRange(location: 20, length: 0),
                                               NSRange(location: 21, length: 0)))
    #expect(!TextInserter.describeSameSelection(NSRange(location: 20, length: 0),
                                                NSRange(location: 90, length: 0)))
    #expect(TextInserter.describeSameSelection(NSRange(location: 4, length: 9),
                                               NSRange(location: 6, length: 9)))
    #expect(!TextInserter.describeSameSelection(NSRange(location: 0, length: 13),
                                                NSRange(location: 90, length: 3)))
}

/// Overlap is not sameness. A recorded selection of thirteen characters sits
/// entirely inside a ⌘A of five thousand, and an overlap test called that "the
/// same selection" — so Return would have replaced the user's whole document.
/// The content re-read of step 1 does not catch it: it does not fire when the
/// AX-only read returns `.empty`, which is the normal outcome in a web area,
/// nor in any profile with `reReadBeforeApply == false`.
@Test func aSelectAllIsNotTheSameSelectionJustBecauseItContainsTheOldOne() {
    #expect(!TextInserter.describeSameSelection(NSRange(location: 0, length: 13),
                                                NSRange(location: 0, length: 5000)))
    #expect(!TextInserter.describeSameSelection(NSRange(location: 40, length: 13),
                                                NSRange(location: 0, length: 5000)))
}

@Test func aSelectAllIsTreatedAsAChangedSelectionAndWritesNothing() async {
    let (harness, _, focused, _) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 0, length: 5000))
    // The re-read of step 1 cannot help here: this app answers no selected text
    // at all on the second look, which by design is not a refusal.
    focused.values.removeValue(forKey: AXAttribute.selectedText)
    let selection = Selection(text: "the selection", range: NSRange(location: 0, length: 13),
                              bounds: nil, isEditable: true, pid: 42,
                              bundleID: "com.example.editor", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .refused(.selectionChanged))
    #expect(harness.pasteboard.writtenTransient.isEmpty)
    #expect(harness.poster.posts.isEmpty)
}

// MARK: - Verification: a paste that landed is not reported as a failure

/// A web area answers no `AXValue`, which is most of the apps Glint exists for.
/// Stopping there reported every paste that actually landed as one that could
/// not be confirmed. `AXNumberOfCharacters` is a **count** — structure, not
/// content — and a field whose count moved took the write.
@Test func aPasteIntoAWebAreaIsVerifiedByItsCharacterCount() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values.removeValue(forKey: AXAttribute.value)
    focused.values[AXAttribute.numberOfCharacters] = .int(19)
    harness.poster.onPost = { [focused] keystroke, _ in
        guard keystroke == .commandV else { return }
        focused.values[AXAttribute.numberOfCharacters] = .int(37)
    }

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection,
                                                     action: .replace)

    #expect(outcome == .verified(.paste))
}

/// A count that moved by the **wrong amount** is not evidence. The realistic
/// trigger is a composer that clears or re-renders on focus change — Slack,
/// Gmail — which is exactly the app class the count check was added for, and a
/// false `.verified` there makes `Coordinator` announce "Replaced" and discard
/// the answer with no Paste button and no way to get it back.
@Test func aCharacterCountThatMovedByTheWrongAmountIsNotAVerification() async {
    let (harness, _, focused, _) = pasteHarness()
    focused.values.removeValue(forKey: AXAttribute.value)
    focused.values[AXAttribute.numberOfCharacters] = .int(19)
    // A successful replace of 13 units with 18 moves the count by +5, to 24.
    // This composer re-rendered instead.
    harness.poster.onPost = { [focused] keystroke, _ in
        guard keystroke == .commandV else { return }
        focused.values[AXAttribute.numberOfCharacters] = .int(25)
    }
    let selection = Selection(text: "the selection", range: NSRange(location: 0, length: 13),
                              bounds: nil, isEditable: true, pid: 42,
                              bundleID: "com.example.editor", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection,
                                                     action: .replace)

    #expect(outcome == .unverifiable(.paste))
}

/// And the exact delta is accepted.
@Test func aCharacterCountThatMovedByExactlyTheExpectedAmountVerifies() async {
    let (harness, _, focused, _) = pasteHarness()
    focused.values.removeValue(forKey: AXAttribute.value)
    focused.values[AXAttribute.numberOfCharacters] = .int(19)
    harness.poster.onPost = { [focused] keystroke, _ in
        guard keystroke == .commandV else { return }
        focused.values[AXAttribute.numberOfCharacters] = .int(24)
    }
    let selection = Selection(text: "the selection", range: NSRange(location: 0, length: 13),
                              bounds: nil, isEditable: true, pid: 42,
                              bundleID: "com.example.editor", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection,
                                                     action: .replace)

    #expect(outcome == .verified(.paste))
}

/// A readable `AXValue` is a read-back of the text itself, so its **negative**
/// is definitive and a weaker positive must not override it. The count check
/// therefore runs only where `AXValue` is absent.
@Test func aCountDeltaNeverOverridesAReadableValueThatSaysTheTextDidNotLand() async {
    let (harness, _, focused, selection) = pasteHarness()
    // The value is readable and does not contain the payload…
    harness.poster.onPost = { [focused] keystroke, _ in
        guard keystroke == .commandV else { return }
        // …while the field's character count moved for an unrelated reason.
        focused.values[AXAttribute.numberOfCharacters] = .int(37)
    }
    focused.values[AXAttribute.numberOfCharacters] = .int(19)

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection,
                                                     action: .replace)

    #expect(outcome == .unverifiable(.paste))
}

/// And an app that answers neither reading is reported as exactly that —
/// uncheckable, never Applied, and never behind a Paste button that would
/// paste a second copy of an answer that most likely landed (PLAN §4.7).
@Test func anAppThatAnswersNeitherReadingIsUncheckable() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values.removeValue(forKey: AXAttribute.value)
    harness.poster.onPost = nil

    let outcome = await harness.makeInserter().apply("text", to: selection, action: .replace)

    #expect(outcome == .uncheckable(.paste))
    #expect(harness.poster.posts.count == 1)
}

// MARK: - The AX set is judged by read-back, never by a settability probe

/// `Tools/spike-ax.swift` — the implementation that actually verified TextEdit's
/// Replace on 2026-09-20 — prints `AXUIElementIsAttributeSettable` as a field
/// and writes regardless. APP-COMPAT §3 carries `unreliable` as a value for the
/// editable-detection column because apps answer it inconsistently, and `.axSet`
/// has no fallback: a false `no` made TextEdit, the one app where Replace is
/// measured to work, unapplyable.
@Test func anAXSetIsAttemptedEvenWhenTheElementSaysItIsNotSettable() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit")
    focused.settable.remove(AXAttribute.selectedText)
    focused.onSet = { [focused] name, value in
        guard name == AXAttribute.selectedText, let written = value.stringValue else { return }
        let current = focused.values[AXAttribute.value]?.stringValue ?? ""
        focused.values[AXAttribute.value] = .string(current + written)
    }

    let outcome = await harness.makeInserter().apply("rewritten", to: axSetSelection(),
                                                     action: .replace)

    // The element said no and took the write anyway, which is why the answer
    // comes from the read-back and not from the probe.
    #expect(outcome == .verified(.axSet))
    #expect(harness.ax.attributeWrites.map(\.0) == [AXAttribute.selectedText])
    #expect(harness.pasteboard.writtenTransient.isEmpty)
}

/// And when it really does not take the write, the read-back says so — as
/// `.unverifiable`, which keeps the Paste path open.
@Test func anAXSetOnAnUnsettableElementIsStillJudgedByItsReadBack() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit")
    focused.settable.remove(AXAttribute.selectedText)
    ignoreTheWrite(focused, keeping: "the selection")

    let outcome = await harness.makeInserter().apply("rewritten", to: axSetSelection(),
                                                     action: .replace)

    #expect(outcome == .unverifiable(.axSet))
    #expect(harness.pasteboard.writtenTransient.isEmpty)
}

/// Notes carries the plan's `.axSet` value untested (APP-COMPAT §8) and could
/// not take a write at M1, so it pastes like everything else.
@Test func notesPastesRatherThanSettingItsSelectedText() async {
    let (harness, _, _, _) = pasteHarness(bundleID: "com.apple.notes")
    let selection = Selection(text: "the selection", range: nil, bounds: nil, isEditable: true,
                              pid: 42, bundleID: "com.apple.notes", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection,
                                                     action: .replace)

    #expect(outcome == .verified(.paste))
    #expect(harness.poster.posts.map(\.0) == [.commandV])
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
}

// MARK: - Insert must have a caret, or write nothing at all

/// ⌘⏎ means "insert beside what I chose". Without the collapse, the ⌘V lands on
/// a standing selection and **replaces** it — so the failure mode of a missing
/// `AXSelectedTextRange` is not "insert behaves like replace", it is "Glint ate
/// the text the user asked it to keep".
///
/// The apps that do not answer the attribute are Gmail compose, the Slack
/// composer and Notion: the headline targets of the M2 matrix (PLAN §7, §8).
@Test func insertRefusesWhenTheAppReportsNoSelectedTextRange() async {
    let (harness, _, focused, selection) = pasteHarness()
    let before = harness.pasteboard.capture()
    focused.values[AXAttribute.selectedTextRange] = nil

    let outcome = await harness.makeInserter().apply("appended", to: selection, action: .insertAtCaret)

    #expect(outcome == .refused(.caretUnavailable))
    // Refused before the first write, so all three are untouched: the document,
    // the keyboard, and the user's clipboard.
    #expect(harness.pasteboard.writtenTransient.isEmpty)
    #expect(harness.pasteboard.capture().matches(before))
    #expect(harness.poster.posts.isEmpty)
    #expect(focused.values[AXAttribute.value]?.stringValue == "the document so far")
}

/// The set can report success and change nothing — measured of Google Docs,
/// VS Code and Pages for `AXSelectedText` (PLAN §4.7), and there is no reason
/// `AXSelectedTextRange` is exempt. So the caret is read back, exactly as the
/// AX-set insertion path reads its text back.
@Test func insertRefusesWhenTheCaretDoesNotMoveWhereItWasPut() async {
    let (harness, _, focused, selection) = pasteHarness()
    let before = harness.pasteboard.capture()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 9))
    // The app accepts the write and keeps its own selection, silently — the
    // same shape `ignoreTheWrite` models for `AXSelectedText`.
    focused.onSet = { [focused] name, _ in
        guard name == AXAttribute.selectedTextRange else { return }
        focused.values[name] = .range(NSRange(location: 4, length: 9))
    }

    let outcome = await harness.makeInserter().apply("appended", to: selection, action: .insertAtCaret)

    #expect(outcome == .refused(.caretUnavailable))
    #expect(harness.pasteboard.writtenTransient.isEmpty)
    #expect(harness.pasteboard.capture().matches(before))
    #expect(harness.poster.posts.isEmpty)
}

/// Replace is unaffected: it *wants* the selection standing, and it must keep
/// working in the same apps that cannot give Insert a caret.
@Test func replaceStillWorksInAnAppThatReportsNoSelectedTextRange() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = nil

    let outcome = await harness.makeInserter().apply("replacement", to: selection, action: .replace)

    #expect(outcome != .refused(.caretUnavailable))
    #expect(harness.pasteboard.writtenTransient == ["replacement"])
}

// MARK: - The clipboard is the user's property, even on the way out

/// Lets a test wait for a point *inside* the inserter's actor.
///
/// `TextInserter` can only interleave at a suspension, and after the ⌘V is
/// posted its next one is `waitBeforeRestore`. So opening this from
/// `poster.onPost` and awaiting it here puts the test exactly in the window
/// where the user's clipboard is Glint's — deterministically, with no sleeping
/// and no polling for a state to appear.
private final class TestGate: @unchecked Sendable {
    private let lock = NSLock()
    private var opened = false
    private var waiter: CheckedContinuation<Void, Never>?

    func open() {
        lock.lock()
        opened = true
        let waiting = waiter
        waiter = nil
        lock.unlock()
        waiting?.resume()
    }

    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if opened {
                lock.unlock()
                continuation.resume()
                return
            }
            waiter = continuation
            lock.unlock()
        }
    }
}

/// A paste holds the user's clipboard for up to `receiptCap` — eight seconds —
/// with the panel hidden and nothing on screen to say so. Quit inside that
/// window and the process used to die still holding it: Glint's answer left on
/// the board as an orphaned promise, and the user's own clipboard gone for
/// good. M2 is accepted on "clipboard restored every time" (PLAN §7).
@Test func quittingMidWaitPutsTheClipboardBack() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 9))
    let before = harness.pasteboard.capture()
    // An app that never reads the promise, so the wait runs to the 8 s cap —
    // the longest the clipboard is ever Glint's, and the window that matters.
    harness.pasteboard.readsImmediately = false
    let gate = TestGate()
    harness.poster.onPost = { _, _ in gate.open() }
    let inserter = harness.makeInserter()

    let paste = Task { await inserter.apply("the answer", to: selection, action: .replace) }
    await gate.wait()

    // The quit lands here, while the board is Glint's.
    let restore = await inserter.restorePendingNow()

    #expect(restore?.succeeded == true)
    #expect(harness.pasteboard.capture().matches(before))
    _ = await paste.value
}

/// The fix for losing a clipboard must not be a way to lose one. After the
/// shutdown restore, the suspended paste resumes and reaches its own restore,
/// which must not write the stale snapshot over whatever the user copied in
/// between.
///
/// What actually prevents that is `ownedChangeCount`, not anything in
/// `TextInserter`: the shutdown restore writes, which bumps the change count,
/// so the resuming paste is skipped as a foreign owner. This test is here
/// because that is a load-bearing interaction between two files and reads like
/// an accident — an explicit guard in `restoreNow` was written for it and then
/// deleted, because no mutation of it could make this test fail.
@Test func theResumedPasteIsSkippedAsAForeignOwner() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 9))
    harness.pasteboard.readsImmediately = false
    let gate = TestGate()
    harness.poster.onPost = { _, _ in gate.open() }
    let inserter = harness.makeInserter()

    let paste = Task { await inserter.apply("the answer", to: selection, action: .replace) }
    await gate.wait()
    await inserter.restorePendingNow()
    // The user copies something new after the shutdown restore.
    _ = harness.pasteboard.writePlain("copied after the quit")

    _ = await paste.value

    #expect(harness.pasteboard.readString() == "copied after the quit")
}

@Test func restoringWhenNothingIsOutstandingIsANoOp() async {
    let (harness, _, _, _) = pasteHarness()
    let before = harness.pasteboard.capture()
    let restore = await harness.makeInserter().restorePendingNow()
    #expect(restore == nil)
    #expect(harness.pasteboard.capture().matches(before))
}

/// A completed paste leaves no debt, so a later quit has nothing to put back.
@Test func aCompletedPasteLeavesNothingOutstanding() async {
    let (harness, _, _, selection) = pasteHarness()
    _ = await harness.makeInserter().apply("the answer", to: selection, action: .replace)
    // A fresh inserter would share nothing, so ask the same one.
    let inserter = harness.makeInserter()
    _ = await inserter.apply("the answer", to: selection, action: .replace)
    #expect(await inserter.restorePendingNow() == nil)
}

/// M2 is the milestone that adds `restoreDelay` rows for the lazy readers of
/// APP-COMPAT Q10, so M2 is when one gets written with a small value — or zero,
/// the natural first guess. Without a floor that clears the clipboard, posts
/// the paste and restores before the app has read, and the app then pastes the
/// user's *previous* clipboard into their document: THREAT-MODEL T4, "e.g. a
/// password copied from a password manager". A profile is data, and data is not
/// reviewed like code.
@Test func aProfileCannotDriveTheRestoreDelayBelowTheSettle() async {
    var (harness, clock, _, _) = pasteHarness(bundleID: "com.example.eager")
    let reckless = AppProfile(match: "com.example.eager", family: .electron,
                              insertion: .paste, restoreDelay: .zero)
    harness.profiles = AppProfiles(byBundleID: ["com.example.eager": reckless])
    let selection = Selection(text: "the selection", range: nil, bounds: nil, isEditable: true,
                              pid: 42, bundleID: "com.example.eager", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    _ = await harness.makeInserter().apply("the answer", to: selection, action: .replace)

    #expect(clock.sleeps.reduce(Duration.zero, +) >= TextInserter.Configuration().receiptSettle)
}

// MARK: - "Clipboard restored every time" (PLAN §7, M2 acceptance)

/// The inserter holds the pasteboard for up to `receiptCap` — eight seconds —
/// against the reader's ~200 ms, so it is the path where a competing copy is
/// most likely, and it is the only path with the ownership rule in its
/// acceptance line. The reader has had this test since M1; the inserter has
/// not, so a regression that made `.skippedForeignOwner` unreachable would have
/// written the stale snapshot over whatever the user had just copied, silently,
/// with `restore.succeeded` reporting success in the log.
@Test func aCopyDuringTheReceiptWaitIsNotOverwritten() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 9))
    // A clipboard manager, or the user, writing the board between the paste and
    // the restore.
    harness.poster.onPost = { [pasteboard = harness.pasteboard] _, _ in
        _ = pasteboard.writePlain("what the user copied while waiting")
    }

    _ = await harness.makeInserter().apply("the answer", to: selection, action: .replace)

    #expect(harness.pasteboard.restoreResults.first.map { result in
        if case .skippedForeignOwner = result { return true } else { return false }
    } == true, "the restore did not notice a foreign owner: \(harness.pasteboard.restoreResults)")
    #expect(harness.pasteboard.readString() == "what the user copied while waiting")
}

/// `InsertionOutcome.refused` promises "nothing was written anywhere, not onto
/// the clipboard". On this path something *has* been written — the transient is
/// already on the board — so the refusal has to undo it, and the only thing
/// that made the promise true was a single line the whole suite accepted the
/// deletion of.
@Test func switchingAppBetweenTheWriteAndTheKeystrokeRestoresTheClipboard() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 9))
    let before = harness.pasteboard.capture()
    // The user goes to a third app in the window between `writeTransient` and
    // the ⌘V — the guard that catches it runs immediately before the post.
    harness.pasteboard.onWriteTransient = { [workspace = harness.workspace] in
        workspace.frontmost = RunningApp(pid: 77, bundleID: "com.other.app", name: "Other")
    }

    let outcome = await harness.makeInserter().apply("the answer", to: selection, action: .replace)

    #expect(outcome == .refused(.appSwitched))
    #expect(harness.poster.posts.isEmpty, "a paste was posted into another app")
    // The promise: nothing was written anywhere, including the clipboard.
    #expect(harness.pasteboard.capture().matches(before))
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
}

/// `PasteboardSnapshot` is documented to exist because a clipboard "restored in
/// a different order comes back preferring a different flavour than the user
/// copied". With the single-flavour fake every restore assertion was
/// unfalsifiable — there is no order to get wrong in a list of one.
@Test func aMultiFlavourClipboardComesBackInTheSameOrder() async {
    var harness = Harness()
    let clock = FakeClock()
    harness.clock = clock
    harness.pasteboard = FakePasteboard.richClipboard()
    harness.pasteboard.clock = clock
    let (_, focused, _) = harness.stubApp(pid: 42, selectedText: "the selection",
                                          value: "the document so far")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 9))
    harness.workspace.frontmost = RunningApp(pid: 42, bundleID: "com.example.editor", name: "Editor")
    let before = harness.pasteboard.capture()
    #expect(before.items.count == 2)
    #expect(before.items[0].count == 3)

    _ = await harness.makeInserter().apply("the answer", to: selection(for: harness),
                                           action: .replace)

    let after = harness.pasteboard.capture()
    #expect(after.items.count == before.items.count)
    for (restored, original) in zip(after.items, before.items) {
        #expect(restored.map(\.type) == original.map(\.type), "the flavour order changed")
        #expect(restored.map(\.data) == original.map(\.data), "a flavour's bytes changed")
    }
}

private func selection(for _: Harness) -> Selection {
    Selection(text: "the selection", range: NSRange(location: 4, length: 13), bounds: nil,
              isEditable: true, pid: 42, bundleID: "com.example.editor", windowTitle: nil,
              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)
}

/// PLAN §4.7: restore "200 ms after the last read". Nothing asserted the
/// settle, and no test had ever seen a receipt arrive *after* the paste — the
/// fake recorded it during `writeTransient`, so every restore-timing test was
/// really measuring a receipt that had already happened.
///
/// The settle is not padding. An app that pulls the promised string more than
/// once — reads the types, then the data a few milliseconds later — gets the
/// user's previous clipboard for its second read if the restore lands between
/// them. That is PLAN §5's "paste the user's previous clipboard, e.g. a
/// password", reached through the very mechanism added to prevent it.
/// A `ContinuousClock.Instant` a `@Sendable` closure may write and the test may
/// read. The fakes' hooks are `@Sendable`, so a plain captured `var` does not
/// compile under strict concurrency — and a class with a lock is the honest
/// shape rather than an `@unchecked` escape.
private final class InstantBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: ContinuousClock.Instant?

    var instant: ContinuousClock.Instant? {
        lock.withLock { value }
    }

    /// Records only the first time, so a hook that fires repeatedly still names
    /// the moment the test means.
    func recordOnce(_ moment: ContinuousClock.Instant) {
        lock.withLock { if value == nil { value = moment } }
    }

    func record(_ moment: ContinuousClock.Instant) {
        lock.withLock { value = moment }
    }
}

@Test func theRestoreWaitsTheSettleAfterTheReceiptArrives() async {
    let (harness, clock, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 9))
    harness.pasteboard.readsImmediately = false
    // The app reads the promise when the keystroke lands, not before.
    let receipt = InstantBox()
    harness.poster.onPost = { [pasteboard = harness.pasteboard] _, _ in
        receipt.recordOnce(clock.now())
        pasteboard.receipts?.recordRead(at: clock.now())
    }

    _ = await harness.makeInserter().apply("the answer", to: selection, action: .replace)

    guard let receiptAt = receipt.instant else {
        Issue.record("no receipt was recorded")
        return
    }
    let settle = TextInserter.Configuration().receiptSettle
    #expect(clock.now() - receiptAt >= settle,
            "the restore came \(clock.now() - receiptAt) after the receipt, inside the \(settle) settle")
    // And it did not simply run to the cap, which would pass the line above for
    // the wrong reason.
    #expect(clock.sleeps.reduce(Duration.zero, +) < TextInserter.Configuration().receiptCap)
}

/// "200 ms after the **last** read": a second receipt during the settle pushes
/// the restore out again. An app that reads the types and then the data is
/// exactly this shape.
@Test func aSecondReceiptDuringTheSettlePushesTheRestoreOut() async {
    let (harness, clock, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 9))
    harness.pasteboard.readsImmediately = false
    let first = InstantBox()
    let second = InstantBox()
    harness.poster.onPost = { [pasteboard = harness.pasteboard] _, _ in
        first.recordOnce(clock.now())
        pasteboard.receipts?.recordRead(at: clock.now())
    }
    // A second read two polls into the settle.
    clock.onSleep = { [pasteboard = harness.pasteboard] sleeps in
        guard sleeps == 2, first.instant != nil, second.instant == nil else { return }
        second.record(clock.now())
        pasteboard.receipts?.recordRead(at: clock.now())
    }

    _ = await harness.makeInserter().apply("the answer", to: selection, action: .replace)

    guard let secondReceiptAt = second.instant else {
        Issue.record("the second receipt never landed")
        return
    }
    #expect(harness.pasteboard.receipts?.readCount == 2)
    #expect(clock.now() - secondReceiptAt >= TextInserter.Configuration().receiptSettle,
            "the restore did not wait for the *last* read")
}

// MARK: - Chromium applies accessibility writes late (owner's capture, 2026-09-24)

/// Holds a value back until it has been read a set number of times — an app that
/// accepts a change and only shows it on a later read, which is how Chromium
/// (Gmail's compose box, and Slack, which is Chromium underneath) updates its
/// accessibility tree.
private final class LateValue: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: AXValueBox?
    private var readsSincePending = 0
    private let appliesAfter: Int

    init(appliesAfterReads: Int) { appliesAfter = appliesAfterReads }

    func hold(_ value: AXValueBox) {
        lock.withLock { pending = value; readsSincePending = 0 }
    }

    /// The value to surface on this read, once enough reads have happened.
    func tick() -> AXValueBox? {
        lock.withLock {
            guard let pending else { return nil }
            readsSincePending += 1
            return readsSincePending >= appliesAfter ? pending : nil
        }
    }
}

/// The owner's capture: Insert refused in Gmail and Slack with "the caret did not
/// move where it was put", while Notes worked. The move was accepted and read back
/// once, immediately — before Chromium had applied it.
@Test func aCaretThatLandsLateIsWaitedForRatherThanRefused() async {
    let (harness, _, focused, selection) = pasteHarness()
    let original = NSRange(location: 4, length: 9)
    focused.values[AXAttribute.selectedTextRange] = .range(original)
    let late = LateValue(appliesAfterReads: 3)
    focused.onSet = { [focused, late] name, value in
        guard name == AXAttribute.selectedTextRange else { return }
        late.hold(value)
        focused.values[name] = .range(original)   // accepted, not yet visible
    }
    harness.ax.onAttributeRead = { [focused, late] name in
        guard name == AXAttribute.selectedTextRange, let landed = late.tick() else { return }
        focused.values[name] = landed
    }

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome != .refused(.caretUnavailable), "a late caret was refused instead of waited for")
    #expect(!harness.pasteboard.writtenTransient.isEmpty, "nothing was pasted")
}

/// Still a refusal when the caret never lands — and a bounded one. A paste onto a
/// standing selection replaces it, which is the thing Insert exists not to do.
@Test func aCaretThatNeverLandsIsStillRefusedWithinTheSettle() async {
    let (harness, clock, focused, selection) = pasteHarness()
    let original = NSRange(location: 4, length: 9)
    focused.values[AXAttribute.selectedTextRange] = .range(original)
    focused.onSet = { [focused] name, _ in
        guard name == AXAttribute.selectedTextRange else { return }
        focused.values[name] = .range(original)
    }

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome == .refused(.caretUnavailable))
    #expect(harness.pasteboard.writtenTransient.isEmpty)
    // Every sleep in the attempt: the focus-handoff settle that precedes the
    // caret move, then the caret polling, which may overrun its settle by at
    // most one poll.
    let waited = clock.sleeps.reduce(Duration.zero, +)
    let config = TextInserter.Configuration()
    let bound = config.settleDelay + config.caretSettle + config.pollInterval
    #expect(waited <= bound, "waited \(waited) for a caret that never landed; the bound is \(bound)")
}

/// The owner, 2026-09-24: Replace landed in Gmail and Glint still said it could
/// not confirm the paste — behind a Paste button that would have pasted it twice.
/// Gmail's editor rewrites what it is given: spaces become non-breaking, a line
/// break becomes a paragraph.
@Test func aPasteTheEditorReformatsIsStillRecognised() async {
    let (harness, _, focused, selection) = pasteHarness()
    harness.poster.onPost = { [pasteboard = harness.pasteboard, focused] keystroke, _ in
        guard keystroke == .commandV, let pasted = pasteboard.readString() else { return }
        let reformatted = pasted
            .replacingOccurrences(of: " ", with: "\u{00A0}")
            .replacingOccurrences(of: "\n", with: "\n\n")
        let current = focused.values[AXAttribute.value]?.stringValue ?? ""
        focused.values[AXAttribute.value] = .string(current + reformatted)
    }

    let outcome = await harness.makeInserter().apply("Sounds good.\nSee you Friday.",
                                                     to: selection, action: .replace)

    #expect(outcome == .verified(.paste), "a reformatted paste was reported as \(outcome)")
}

@Test func aPasteThatAppearsLateIsWaitedFor() async {
    let (harness, _, focused, selection) = pasteHarness()
    let late = LateValue(appliesAfterReads: 4)
    harness.poster.onPost = { [pasteboard = harness.pasteboard, focused, late] keystroke, _ in
        guard keystroke == .commandV, let pasted = pasteboard.readString() else { return }
        let current = focused.values[AXAttribute.value]?.stringValue ?? ""
        late.hold(.string(current + pasted))
    }
    harness.ax.onAttributeRead = { [focused, late] name in
        guard name == AXAttribute.value, let landed = late.tick() else { return }
        focused.values[name] = landed
    }

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .replace)

    #expect(outcome == .verified(.paste), "a paste that appeared late was reported as \(outcome)")
}

/// Different words are still a failure: the normalisation forgives an editor's
/// spacing, not a different answer.
@Test func aPasteWhoseWordsNeverAppearIsStillUnverifiable() async {
    let (harness, _, _, selection) = pasteHarness()
    harness.poster.onPost = nil   // the app ignores the keystroke entirely

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .replace)

    #expect(outcome == .unverifiable(.paste))
}

// MARK: - A space between the selection and what is inserted beside it

@Test func insertBesideASelectionAddsASeparatingSpace() async {
    let (harness, _, focused, selection) = pasteHarness(selectedText: "see you then")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 12))

    _ = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(harness.pasteboard.writtenTransient == [" Sounds good."])
}

@Test func theSeparatingSpaceRule() {
    #expect(TextInserter.needsSeparatingSpace(after: "see you then", before: "Sounds good."))
    #expect(!TextInserter.needsSeparatingSpace(after: "see you then ", before: "Sounds good."))
    #expect(!TextInserter.needsSeparatingSpace(after: "see you then", before: " Sounds good."))
    #expect(!TextInserter.needsSeparatingSpace(after: "see you then", before: ", and thanks."))
    #expect(!TextInserter.needsSeparatingSpace(after: "line one\n", before: "line two"))
    #expect(!TextInserter.needsSeparatingSpace(after: "", before: "anything"))
}

/// Replace is unchanged: it swaps the selection, so there is nothing to separate.
@Test func replaceAddsNoSpace() async {
    let (harness, _, _, selection) = pasteHarness(selectedText: "see you then")
    _ = await harness.makeInserter().apply("Sounds good.", to: selection, action: .replace)
    #expect(harness.pasteboard.writtenTransient == ["Sounds good."])
}

// MARK: - Read-back judged against the whole field (owner's capture, 2026-09-24)

/// An editor that behaves like a real one: ⌘V replaces whatever range is
/// selected and leaves the caret after what it pasted. `pasteHarness`'s app
/// appends instead, which cannot show where a paste went.
///
/// `ignoresCaretMoves` models the failure Insert exists to prevent: the
/// accessibility tree accepts the caret move, but the paste still lands on the
/// selection as it was.
private func actLikeAnEditor(_ harness: Harness, _ focused: FakeElement, value: String,
                             selecting selected: NSRange, ignoresCaretMoves: Bool = false,
                             reformats: Bool = false)
{
    focused.values[AXAttribute.value] = .string(value)
    focused.values[AXAttribute.selectedTextRange] = .range(selected)
    harness.poster.onPost = { [pasteboard = harness.pasteboard, focused] keystroke, _ in
        guard keystroke == .commandV, let pasted = pasteboard.readString(),
              let current = focused.values[AXAttribute.value]?.stringValue,
              let range = ignoresCaretMoves ? selected : focused.values[AXAttribute.selectedTextRange]?.rangeValue
        else { return }
        let next = (current as NSString).replacingCharacters(in: range, with: pasted)
        // Gmail's compose box: every space it holds reads back non-breaking,
        // and a line break becomes a paragraph.
        let shown = reformats
            ? next.replacingOccurrences(of: " ", with: "\u{00A0}").replacingOccurrences(of: "\n", with: "\n\n")
            : next
        focused.values[AXAttribute.value] = .string(shown)
        focused.values[AXAttribute.selectedTextRange] =
            .range(NSRange(location: range.location + (pasted as NSString).length, length: 0))
    }
}

private let recordedAnswer = "Sounds good, see you Friday."

/// Gmail, 274 → 139 characters: the whole draft was replaced by the answer, and
/// the draft already held a copy of it from an earlier round. One copy before,
/// one after — "one more copy" can never be true, though the paste is perfect.
@Test func aReplaceOverTextThatAlreadyHoldsTheAnswerIsVerified() async {
    let field = "An earlier line. " + recordedAnswer
    let (harness, _, focused, selection) = pasteHarness(valueBefore: field, selectedText: field)
    actLikeAnEditor(harness, focused, value: field, selecting: NSRange(location: 0, length: field.utf16.count))

    let outcome = await harness.makeInserter().apply(recordedAnswer, to: selection, action: .replace)

    #expect(focused.string(AXAttribute.value) == recordedAnswer)
    #expect(outcome == .verified(.paste), "a correct paste was reported as \(outcome)")
}

/// Gmail, 139 → 279 characters: Insert after a part of an earlier copy splits
/// that copy in two, so the count of whole copies does not move.
@Test func anInsertThatSplitsAnEarlierCopyIsVerified() async {
    let selected = NSRange(location: 0, length: "Sounds good,".utf16.count)
    let (harness, _, focused, selection) = pasteHarness(valueBefore: recordedAnswer, selectedText: "Sounds good,")
    actLikeAnEditor(harness, focused, value: recordedAnswer, selecting: selected)

    let outcome = await harness.makeInserter().apply(recordedAnswer, to: selection, action: .insertAtCaret)

    #expect(focused.string(AXAttribute.value) == "Sounds good, " + recordedAnswer + " see you Friday.")
    #expect(outcome == .verified(.paste), "a correct insert was reported as \(outcome)")
}

/// 139 → 139: an answer identical to the selection — "Fix grammar" on a correct
/// sentence does this with a real engine. The field reads exactly as asked.
@Test func aReplaceWithIdenticalTextIsVerified() async {
    let (harness, _, focused, selection) = pasteHarness(valueBefore: recordedAnswer, selectedText: recordedAnswer)
    actLikeAnEditor(harness, focused, value: recordedAnswer,
                    selecting: NSRange(location: 0, length: recordedAnswer.utf16.count))

    let outcome = await harness.makeInserter().apply(recordedAnswer, to: selection, action: .replace)

    #expect(outcome == .verified(.paste), "an identical replace was reported as \(outcome)")
}

/// The opposite error, which counting made: an Insert that landed on the
/// selection instead of beside it adds a copy of the answer, so it counted as
/// verified — and the popover would have closed over the user's lost text.
@Test func anInsertThatReplacedTheSelectionIsNotVerified() async {
    let (harness, _, focused, selection) = pasteHarness(valueBefore: "see you then", selectedText: "see you then")
    actLikeAnEditor(harness, focused, value: "see you then", selecting: NSRange(location: 0, length: 12),
                    ignoresCaretMoves: true)

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(focused.string(AXAttribute.value) == " Sounds good.", "the fixture did not replace the selection")
    #expect(outcome == .unverifiable(.paste), "an insert that ate the selection was reported as \(outcome)")
}

/// A range the value cannot hold — Electron's off-by-one, or offsets counted
/// over different text — makes no prediction, and counting still decides.
@Test func aRangeOutsideTheValueFallsBackToCounting() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 400, length: 5))

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection, action: .replace)

    #expect(outcome == .verified(.paste))
}

// MARK: - Insert on the AX-set path

/// TextEdit writes by AX set, and the caret collapse lived only on the paste
/// path — so ⌘⏎ in TextEdit set `AXSelectedText` over a standing selection,
/// which replaces it. The same bug the M2 audit closed for paste, one branch over.
@Test func insertInAnAXSetAppCollapsesTheSelectionBeforeWriting() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 9))

    _ = await harness.makeInserter().apply("rewritten", to: axSetSelection(), action: .insertAtCaret)

    let writes = harness.ax.attributeWrites.map(\.0)
    #expect(writes == [AXAttribute.selectedTextRange, AXAttribute.selectedText],
            "wrote \(writes) — the selection was not collapsed before the text went in")
    #expect(focused.values[AXAttribute.selectedText]?.stringValue == " rewritten")
}

@Test func insertInAnAXSetAppIsRefusedWhenTheCaretCannotMove() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit")
    focused.values.removeValue(forKey: AXAttribute.selectedTextRange)

    let outcome = await harness.makeInserter().apply("rewritten", to: axSetSelection(), action: .insertAtCaret)

    #expect(outcome == .refused(.caretUnavailable))
    #expect(harness.ax.attributeWrites.isEmpty, "something was written after the refusal")
}

/// The AX-set path has a second reading — `AXSelectedText` equal to what was
/// written — and it must not overrule the first when the first is evidence of
/// harm: an app that selects what it just wrote would otherwise turn an Insert
/// that replaced the selection into a success.
@Test func anAXSetInsertThatReplacedTheSelectionIsNotVerified() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit", valueBefore: "see you then")
    let original = NSRange(location: 0, length: 12)
    focused.values[AXAttribute.selectedTextRange] = .range(original)
    focused.onSet = { [focused] name, value in
        guard name == AXAttribute.selectedText, let written = value.stringValue else { return }
        let current = focused.values[AXAttribute.value]?.stringValue ?? ""
        focused.values[AXAttribute.value] = .string((current as NSString).replacingCharacters(in: original, with: written))
        focused.values[AXAttribute.selectedText] = .string(written)   // and leaves it selected
    }

    let outcome = await harness.makeInserter().apply("Sounds good.", to: axSetSelection(), action: .insertAtCaret)

    #expect(focused.string(AXAttribute.value) == " Sounds good.", "the fixture did not replace the selection")
    #expect(outcome == .unverifiable(.axSet), "an insert that ate the selection was reported as \(outcome)")
}

/// Apps can report `NSNotFound` as a location. With a length on top, adding the
/// two halves overflows and traps — Glint would crash on the app's bad answer.
@Test func aRangeThatIsNotFoundIsRefusedForInsertRatherThanCrashing() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: NSNotFound, length: 5))

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome == .refused(.caretUnavailable))
    #expect(harness.pasteboard.writtenTransient.isEmpty)
}

@Test func aRangeThatIsNotFoundMakesNoPredictionForReplace() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: NSNotFound, length: 5))

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection, action: .replace)

    #expect(outcome == .verified(.paste))
}

// MARK: - An app whose range is not the selection (VS Code, 2026-09-24)

/// VS Code's editor answers accessibility through a hidden, empty text area:
/// `AXValue` empty and `AXSelectedTextRange` 0+0, while the user has eleven
/// characters selected in the editor itself — read by the explicit menu-Copy
/// strategy, which records no range. Collapsing 0+0 "succeeded", the caret read
/// back exactly where it was put, and the ⌘V replaced the real selection. The
/// owner: "command+enter just pasted as well, it did not add the contents after
/// the marked text". A correct guard, fed a range that described nothing.
@Test func insertIsRefusedWhenTheAppsRangeCannotBeTheSelection() async {
    let (harness, _, focused, selection) = pasteHarness(valueBefore: "", selectedText: "hello world")
    focused.values[AXAttribute.selectedText] = .string("")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 0, length: 0))
    let before = harness.pasteboard.capture()

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome == .refused(.caretUnavailable))
    #expect(harness.poster.posts.isEmpty, "⌘V was posted onto a selection Glint could not collapse")
    #expect(harness.pasteboard.capture().matches(before))
    #expect(harness.ax.attributeWrites.isEmpty)
}

/// Compose — the hotkey on a bare caret — has no selection, and there an empty
/// range is the truth rather than a sign of a range that describes nothing.
@Test func insertWithNothingSelectedStillWritesAtTheCaret() async {
    let (harness, _, focused, selection) = pasteHarness(valueBefore: "Hi team,", selectedText: "")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 8, length: 0))

    let outcome = await harness.makeInserter().apply(" Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome == .verified(.paste))
    #expect(focused.string(AXAttribute.value) == "Hi team, Sounds good.")
}

/// The same rule on the AX-set path, which shares the collapse and must be
/// handed the same fact: an `AXSelectedText` set over a standing selection
/// replaces it exactly as a ⌘V does.
@Test func insertInAnAXSetAppIsRefusedWhenItsRangeCannotBeTheSelection() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit", valueBefore: "")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 0, length: 0))

    let outcome = await harness.makeInserter().apply("rewritten", to: axSetSelection(), action: .insertAtCaret)

    #expect(outcome == .refused(.caretUnavailable))
    #expect(harness.ax.attributeWrites.isEmpty)
}

// MARK: - Nothing to check against (PLAN §4.7, decided 2026-09-24)

/// VS Code's editor: the value is empty before and after, whatever is selected,
/// because its accessibility text area is not the editor. The owner's Enter
/// pasted correctly and was told Glint "couldn't confirm", beside a Paste
/// button that would have pasted it twice.
@Test func aPasteIntoAnAppWhoseValueCannotBeTheFieldIsUncheckable() async {
    let (harness, _, focused, selection) = pasteHarness(valueBefore: "", selectedText: "hello world")
    focused.values[AXAttribute.selectedText] = .string("")
    harness.poster.onPost = nil   // the paste lands in the editor; the text area never changes

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .replace)

    #expect(outcome == .uncheckable(.paste))
    #expect(harness.poster.posts.count == 1)
}

/// An empty field with **nothing** selected is a real field — Compose into an
/// empty draft — and its silence after a paste is evidence, not absence of it.
@Test func anEmptyFieldWithNothingSelectedIsStillChecked() async {
    let (harness, _, focused, selection) = pasteHarness(valueBefore: "", selectedText: "")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 0, length: 0))
    harness.poster.onPost = nil

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome == .unverifiable(.paste))
}

/// A count that answered before the paste and not after is a field that changed
/// under it — something to report behind the Paste button, not an app that
/// offers nothing.
@Test func aCountThatVanishesAfterThePasteIsNotUncheckable() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values.removeValue(forKey: AXAttribute.value)
    focused.values[AXAttribute.numberOfCharacters] = .int(19)
    harness.poster.onPost = { [focused] keystroke, _ in
        guard keystroke == .commandV else { return }
        focused.values.removeValue(forKey: AXAttribute.numberOfCharacters)
    }

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection, action: .replace)

    #expect(outcome == .unverifiable(.paste))
}

// MARK: - The review of 2026-09-24

/// The two Gmail captures the prediction exists for, with Gmail's reformatting
/// on: the prediction has to forgive the spacing, or both fall back to a count
/// that cannot see them.
@Test func theGmailCapturesStillVerifyWhenTheEditorReformats() async {
    let field = "An earlier line. " + recordedAnswer
    let (harness, _, focused, selection) = pasteHarness(valueBefore: field, selectedText: field)
    actLikeAnEditor(harness, focused, value: field,
                    selecting: NSRange(location: 0, length: field.utf16.count), reformats: true)
    #expect(await harness.makeInserter().apply(recordedAnswer, to: selection, action: .replace) == .verified(.paste))

    let (second, _, secondFocused, secondSelection) = pasteHarness(valueBefore: recordedAnswer,
                                                                   selectedText: "Sounds good,")
    actLikeAnEditor(second, secondFocused, value: recordedAnswer,
                    selecting: NSRange(location: 0, length: 12), reformats: true)
    #expect(await second.makeInserter().apply(recordedAnswer, to: secondSelection, action: .insertAtCaret)
        == .verified(.paste))
}

/// Different words are a failure, and they must reach the `.differs` verdict to
/// prove it — the older "different words" test pasted nothing at all.
@Test func aPasteThatLandsAsDifferentWordsIsUnverifiable() async {
    let (harness, _, focused, selection) = pasteHarness()
    harness.poster.onPost = { [focused] keystroke, _ in
        guard keystroke == .commandV else { return }
        focused.values[AXAttribute.value] = .string("the document so far, and something else entirely")
    }

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .replace)

    #expect(outcome == .unverifiable(.paste))
}

/// …and a value that passes through something different on its way to the
/// answer — the selection gone, the answer not in yet — is waited out.
@Test func aValueThatDiffersOnTheWayIsWaitedFor() async {
    let (harness, _, focused, selection) = pasteHarness()
    let reads = ReadCounter()
    harness.poster.onPost = { [focused] keystroke, _ in
        guard keystroke == .commandV else { return }
        focused.values[AXAttribute.value] = .string("the document")   // mid-edit
    }
    harness.ax.onAttributeRead = { [focused, reads] name in
        guard name == AXAttribute.value, focused.values[AXAttribute.value]?.stringValue == "the document",
              reads.next() >= 3
        else { return }
        focused.values[AXAttribute.value] = .string("the document so far Sounds good.")
    }

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .replace)

    #expect(outcome == .verified(.paste), "a value still changing was judged as \(outcome)")
}

/// "Join these lines": an answer that differs from the selection only in
/// whitespace normalises to the field it came from. If the paste never lands,
/// an untouched field must not read as the prediction.
@Test func aRespacingReplaceThatNeverLandsIsNotVerified() async {
    let lines = "one\ntwo\nthree"
    let (harness, _, focused, selection) = pasteHarness(valueBefore: lines, selectedText: lines)
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 0, length: 13))
    harness.poster.onPost = nil   // the ⌘V is swallowed

    let outcome = await harness.makeInserter().apply("one two three", to: selection, action: .replace)

    #expect(outcome == .unverifiable(.paste), "an untouched field was reported as \(outcome)")
}

@Test func aRespacingReplaceThatLandsIsVerified() async {
    let lines = "one\ntwo\nthree"
    let (harness, _, focused, selection) = pasteHarness(valueBefore: lines, selectedText: lines)
    actLikeAnEditor(harness, focused, value: lines, selecting: NSRange(location: 0, length: 13))

    let outcome = await harness.makeInserter().apply("one two three", to: selection, action: .replace)

    #expect(outcome == .verified(.paste))
}

/// VS Code, hotkey on a blank line: Compose, nothing selected, the text area
/// empty before and after. The generic rule cannot tell that from a real empty
/// draft; the measured profile fact can — and the Paste button it would
/// otherwise offer pastes a second copy.
@Test func composeInVSCodeIsUncheckable() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.microsoft.vscode", valueBefore: "",
                                                selectedText: "")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 0, length: 0))
    harness.poster.onPost = nil   // the paste lands in the editor, not the text area
    let selection = Selection(text: "", range: nil, bounds: nil, isEditable: true, pid: 42,
                              bundleID: "com.microsoft.vscode", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .menuCopy)

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome == .uncheckable(.paste))
}

/// A value that answered before the paste and not after is a field that changed
/// under it — report it behind the Paste button, never as "Pasted".
@Test func aValueThatVanishesAfterThePasteIsNotUncheckable() async {
    let (harness, _, focused, selection) = pasteHarness()
    harness.poster.onPost = { [focused] keystroke, _ in
        guard keystroke == .commandV else { return }
        focused.values.removeValue(forKey: AXAttribute.value)
    }

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection, action: .replace)

    #expect(outcome == .unverifiable(.paste))
}

/// An Insert whose answer equals the selection makes "replaced" read the same
/// as "untouched", so a stale first read is not harm — it is Chromium not
/// having applied the paste yet.
@Test func anInsertOfTheSelectionItselfIsWaitedForNotCalledHarm() async {
    let field = "Hi. Sounds good."
    let (harness, _, focused, selection) = pasteHarness(valueBefore: field, selectedText: "Sounds good.")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 4, length: 12))
    let late = LateValue(appliesAfterReads: 4)
    harness.poster.onPost = { [late] keystroke, _ in
        guard keystroke == .commandV else { return }
        late.hold(.string("Hi. Sounds good. Sounds good."))
    }
    harness.ax.onAttributeRead = { [focused, late] name in
        guard name == AXAttribute.value, let landed = late.tick() else { return }
        focused.values[name] = landed
    }

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome == .verified(.paste), "a late insert was reported as \(outcome)")
}

/// Insert-below from Read mode: the selection is in read-only content, and the
/// focused field's bare caret is where the answer goes — not a range that
/// "cannot be the selection".
@Test func insertBelowFromReadModeIsNotRefusedForABareCaret() async {
    // The re-read before applying still finds the paragraph where it was.
    let (harness, _, focused, _) = pasteHarness(selectedText: "a paragraph someone sent")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 19, length: 0))
    let selection = Selection(text: "a paragraph someone sent", range: nil, bounds: nil, isEditable: false,
                              pid: 42, bundleID: "com.example.editor", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret,
                                                     insertBelow: true)

    #expect(outcome != .refused(.caretUnavailable), "refused as \(outcome)")
    #expect(harness.poster.posts.count == 1, "ended as \(outcome) without a paste")
}

/// The first place an Apply meets the app's range is the recorded-range check,
/// before either of the later NSNotFound guards — and it added the halves.
@Test func aRecordedSelectionMeetingANotFoundRangeIsRefusedRatherThanCrashing() async {
    let (harness, _, focused, _) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: NSNotFound, length: 5))
    let selection = Selection(text: "the selection", range: NSRange(location: 4, length: 9), bounds: nil,
                              isEditable: true, pid: 42, bundleID: "com.example.editor", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .replace)

    #expect(outcome == .refused(.selectionChanged))
    #expect(harness.poster.posts.isEmpty)
}

@Test func describeSameSelectionRejectsRangesNoSelectionCanHave() {
    let real = NSRange(location: 4, length: 9)
    #expect(!TextInserter.describeSameSelection(real, NSRange(location: NSNotFound, length: 5)))
    #expect(!TextInserter.describeSameSelection(NSRange(location: NSNotFound, length: 5), real))
    #expect(!TextInserter.describeSameSelection(real, NSRange(location: Int.max - 2, length: 5)))
    #expect(TextInserter.describeSameSelection(real, NSRange(location: 5, length: 9)))
}

/// A range that starts inside the value and ends past it — Electron's
/// off-by-one at the end of a field — makes no prediction and does not crash.
@Test func aRangeEndingPastTheValueFallsBackToCounting() async {
    let (harness, _, focused, selection) = pasteHarness()
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 15, length: 9))

    let outcome = await harness.makeInserter().apply("the rewritten text", to: selection, action: .replace)

    #expect(outcome == .verified(.paste))
}

/// `.refused` promises the user's selection is as they left it. An Insert has
/// already collapsed it by the time the AX set fails, so it is put back.
@Test func anAXSetInsertThatFailsPutsTheSelectionBack() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit")
    let original = NSRange(location: 4, length: 9)
    focused.values[AXAttribute.selectedTextRange] = .range(original)
    focused.faults["set:" + AXAttribute.selectedText] = .cannotComplete

    let outcome = await harness.makeInserter().apply("rewritten", to: axSetSelection(), action: .insertAtCaret)

    #expect(outcome == .refused(.axSetFailed))
    #expect(focused.values[AXAttribute.selectedTextRange]?.rangeValue == original)
}

@Test func aPasteInsertThatCannotBePostedPutsTheSelectionBack() async {
    let (harness, _, focused, selection) = pasteHarness()
    let original = NSRange(location: 4, length: 9)
    focused.values[AXAttribute.selectedTextRange] = .range(original)
    harness.poster.succeeds = false

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome == .refused(.eventPostFailed))
    #expect(focused.values[AXAttribute.selectedTextRange]?.rangeValue == original)
}

/// The caret can take up to `caretSettle` to land, and anything copied in that
/// time is what the transient write would destroy.
@Test func aClipboardChangeWhileTheCaretSettlesIsRefusedAndTheSelectionPutBack() async {
    let (harness, _, focused, selection) = pasteHarness()
    let original = NSRange(location: 4, length: 9)
    focused.values[AXAttribute.selectedTextRange] = .range(original)
    let copies = ReadCounter()
    harness.ax.onAttributeRead = { [pasteboard = harness.pasteboard, focused, copies] name in
        // Keyed to the caret having moved, not to a read count: the re-read
        // before applying reads the range too, and a count-keyed copy landed
        // before the *first* clipboard check — so this test passed without
        // ever reaching the one it is named for.
        guard name == AXAttribute.selectedTextRange,
              focused.values[name]?.rangeValue == NSRange(location: 13, length: 0),
              copies.next() == 1
        else { return }
        pasteboard.count += 1   // the user copies something
    }

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome == .refused(.clipboardChangedUnderUs))
    #expect(harness.pasteboard.writtenTransient.isEmpty)
    #expect(focused.values[AXAttribute.selectedTextRange]?.rangeValue == original)
}

/// Compose on the AX-set path: a bare caret with nothing selected is written at,
/// not refused.
@Test func composeInAnAXSetAppWritesAtTheCaret() async {
    let (harness, _, focused, _) = pasteHarness(bundleID: "com.apple.textedit", valueBefore: "Hi team,")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 8, length: 0))
    let selection = Selection(text: "", range: nil, bounds: nil, isEditable: true, pid: 42,
                              bundleID: "com.apple.textedit", windowTitle: nil,
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    let outcome = await harness.makeInserter().apply(" Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome != .refused(.caretUnavailable))
    #expect(harness.ax.attributeWrites.map(\.0) == [AXAttribute.selectedTextRange, AXAttribute.selectedText])
}

/// Each closing mark is pinned, and so is the decision that straight quotes are
/// not closing marks.
@Test func theSeparatingSpaceKnowsClosersFromOpeners() {
    for closer in [".", ",", ";", ":", "!", "?", ")", "]", "}", "…", "’", "”"] {
        #expect(!TextInserter.needsSeparatingSpace(after: "see you then", before: closer + " rest"),
                "\(closer) got a space in front of it")
    }
    #expect(TextInserter.needsSeparatingSpace(after: "She wrote", before: "\"Sounds good.\""))
    #expect(TextInserter.needsSeparatingSpace(after: "She wrote", before: "'Sounds good.'"))
    #expect(TextInserter.needsSeparatingSpace(after: "She wrote", before: "“Sounds good.”"))
}

private final class ReadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func next() -> Int { lock.withLock { count += 1; return count } }
}

@Test func anInsertWhoseAppLeavesBeforeTheKeystrokePutsTheSelectionBack() async {
    let (harness, _, focused, selection) = pasteHarness()
    let original = NSRange(location: 4, length: 9)
    focused.values[AXAttribute.selectedTextRange] = .range(original)
    // The user switches away between the clipboard write and the ⌘V.
    harness.pasteboard.onWriteTransient = { [workspace = harness.workspace] in
        workspace.frontmost = RunningApp(pid: 77, bundleID: "com.other.app", name: "Other")
    }

    let outcome = await harness.makeInserter().apply("Sounds good.", to: selection, action: .insertAtCaret)

    #expect(outcome == .refused(.appSwitched))
    #expect(focused.values[AXAttribute.selectedTextRange]?.rangeValue == original)
}
