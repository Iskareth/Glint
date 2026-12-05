//  SelectionReaderTests.swift — the strategy chain, the guards and the race.
//
//  All headless, all against fakes: nothing here touches the real
//  accessibility API, the real clipboard or the real clock.

import CoreGraphics
import Foundation
import GlintCore
import Testing
@testable import GlintAccess

// MARK: - 5a: the blocking guards, before any read

@Test func secureInputRefusesBeforeAnyRead() async {
    let harness = Harness()
    harness.stubApp(pid: 42, selectedText: "a secret")
    harness.secure.enabled = true

    let outcome = await harness.makeReader().passiveRead(harness.target())

    #expect(outcome == .blocked(.secureInput, harness.target().emptySelection()))
    // The point of 5a: not one accessibility call was made against the target.
    #expect(harness.ax.attributeReads.isEmpty)
    #expect(harness.pasteboard.readStringCalls == 0)
}

@Test func excludedAppRefusesBeforeAnyRead() async {
    let harness = Harness()
    harness.stubApp(pid: 42, selectedText: "a vault entry")
    let target = harness.target(pid: 42, bundleID: "com.1password.1password", appName: "1Password")

    let outcome = await harness.makeReader().passiveRead(target)

    guard case let .blocked(refusal, _) = outcome else {
        Issue.record("expected a refusal, got \(outcome)")
        return
    }
    #expect(refusal == .excludedApp(bundleID: "com.1password.1password", appName: "1Password"))
    #expect(harness.ax.attributeReads.isEmpty)
}

@Test func glintsOwnWindowsAreNeverATarget() async {
    var harness = Harness()
    harness.ownPID = 42
    harness.stubApp(pid: 42, selectedText: "our own popover")

    let outcome = await harness.makeReader().passiveRead(harness.target(pid: 42))

    guard case let .blocked(refusal, _) = outcome else {
        Issue.record("expected a refusal, got \(outcome)")
        return
    }
    #expect(refusal == .ownWindow)
    #expect(harness.ax.attributeReads.isEmpty)
}

@Test func withoutTheAccessibilityGrantTheRefusalSaysSo() async {
    let harness = Harness()
    harness.stubApp(pid: 42, selectedText: "anything")
    harness.ax.trusted = false

    let outcome = await harness.makeReader().passiveRead(harness.target())

    guard case let .blocked(refusal, _) = outcome else {
        Issue.record("expected a refusal, got \(outcome)")
        return
    }
    #expect(refusal == .notTrusted)
}

/// `GuardRail.afterFocus` refuses on `role == AXSecureTextField` **or**
/// `subrole == AXSecureTextField`, because it is reported as the role in some
/// apps and the subrole in others (AXClient.swift). Both clauses need a test,
/// and for a long time only the role had one — see
/// `aSecureFieldReportedAsASubroleRefusesToo`, which is the shape that actually
/// occurs on this platform.
@Test func aSecureFieldRefusesBeforeAnyTextIsRead() async {
    let harness = Harness()
    harness.stubApp(pid: 42, role: AXRole.secureTextFieldSubrole, selectedText: "hunter2")

    let outcome = await harness.makeReader().passiveRead(harness.target())

    guard case let .blocked(refusal, _) = outcome else {
        Issue.record("expected a refusal, got \(outcome)")
        return
    }
    #expect(refusal == .secureField)
    // The role is structure and had to be read; the text never was.
    #expect(harness.ax.attributeReads.contains(AXAttribute.role))
    #expect(!harness.ax.attributeReads.contains(AXAttribute.selectedText))
}

/// **The shape a real password field reports.** An `NSSecureTextField` is role
/// `AXTextField` with subrole `AXSecureTextField`, and a web password input in
/// Chrome is the same — so the subrole clause is the one that fires on an actual
/// password, and it was the untested half. A refactor that dropped it, or
/// compared against `kAXTextFieldRole` by mistake, passed the whole suite while
/// `read()` went on to ask for `AXSelectedText` on a secure field.
///
/// This is one of M2's four acceptance clauses: "nothing is read from password
/// fields" (PLAN §7).
@Test func aSecureFieldReportedAsASubroleRefusesToo() async {
    let harness = Harness()
    harness.stubApp(pid: 42, role: AXRole.textField, subrole: AXRole.secureTextFieldSubrole,
                    selectedText: "hunter2")

    let outcome = await harness.makeReader().passiveRead(harness.target())

    guard case let .blocked(refusal, _) = outcome else {
        Issue.record("expected a refusal, got \(outcome)")
        return
    }
    #expect(refusal == .secureField)
    #expect(!harness.ax.attributeReads.contains(AXAttribute.selectedText))
    #expect(!harness.ax.attributeReads.contains(AXAttribute.value))
}

/// The explicit path is the one with the clipboard strategies on it, so a guard
/// that only held for passive reads would leave the spark click free to press
/// Edit ▸ Copy over a password field.
@Test func aSecureFieldReportedAsASubroleRefusesTheExplicitReadToo() async {
    let harness = Harness()
    harness.stubApp(pid: 42, role: AXRole.textField, subrole: AXRole.secureTextFieldSubrole,
                    selectedText: "hunter2")

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    guard case let .blocked(refusal, _) = outcome else {
        Issue.record("expected a refusal, got \(outcome)")
        return
    }
    #expect(refusal == .secureField)
    #expect(!harness.ax.attributeReads.contains(AXAttribute.selectedText))
    // And nothing was copied: no menu press, no ⌘C, no pasteboard read.
    #expect(harness.poster.posts.isEmpty)
    #expect(harness.pasteboard.readStringCalls == 0)
}

// MARK: - The chain (PLAN §4.6 step 3)

@Test func axSelectedTextIsTheFirstStrategy() async {
    var harness = Harness()
    harness.stubApp(pid: 42, selectedText: "Hello, world",
                    selectedRange: NSRange(location: 6, length: 12),
                    selectionRect: CGRect(x: 10, y: 20, width: 100, height: 16))

    let outcome = await harness.makeReader().passiveRead(harness.target())

    guard case let .text(selection) = outcome else {
        Issue.record("expected text, got \(outcome)")
        return
    }
    #expect(selection.text == "Hello, world")
    #expect(selection.strategyUsed == .axSelectedText)
    #expect(selection.range == NSRange(location: 6, length: 12))
    #expect(selection.isEditable)
    #expect(selection.windowTitle == "Untitled")
    #expect(selection.boundsSource == .selectionBounds)
    // Flipped: 1080 - (20 + 16) = 1044 (DESIGN §8.1).
    #expect(selection.bounds == CGRect(x: 10, y: 1044, width: 100, height: 16))
}

@Test func theMarkerChainAnswersWhenSelectedTextDoesNot() async {
    var harness = Harness()
    let (_, focused, _) = harness.stubApp(pid: 42, role: AXRole.group, settable: false)
    // A Chromium web area: the focused element is the page itself.
    focused.values[AXAttribute.role] = .string(AXRole.webArea)
    let markerRange = FakeElement(role: "AXTextMarkerRange")
    focused.values[AXAttribute.selectedTextMarkerRange] = .opaque(markerRange.handle)
    focused.parameterized[AXAttribute.stringForTextMarkerRange] = .string("from the page")
    focused.parameterized[AXAttribute.boundsForTextMarkerRange] = .rect(CGRect(x: 5, y: 100, width: 60, height: 14))

    let outcome = await harness.makeReader().passiveRead(harness.target(bundleID: "com.google.chrome"))

    guard case let .text(selection) = outcome else {
        Issue.record("expected text, got \(outcome)")
        return
    }
    #expect(selection.text == "from the page")
    #expect(selection.strategyUsed == .textMarkerRange)
    // The marker chain describes a different selection from AXSelectedTextRange.
    #expect(selection.range == nil)
    #expect(selection.boundsSource == .selectionBounds)
    #expect(selection.bounds == CGRect(x: 5, y: 1080 - 114, width: 60, height: 14))
}

/// Measured in Gmail 2026-09-19: the text arrives through `AXSelectedText`
/// while the only usable rectangle comes from the marker chain.
@Test func boundsFallBackToTheMarkerChainEvenWhenTextDidNot() async {
    var harness = Harness()
    let (_, focused, _) = harness.stubApp(pid: 42, role: AXRole.webArea,
                                          selectedText: "Gmail body text",
                                          selectedRange: NSRange(location: 0, length: 15))
    let markerRange = FakeElement(role: "AXTextMarkerRange")
    focused.values[AXAttribute.selectedTextMarkerRange] = .opaque(markerRange.handle)
    focused.parameterized[AXAttribute.boundsForTextMarkerRange] = .rect(CGRect(x: 7, y: 40, width: 80, height: 18))
    // AXBoundsForRange is simply absent, as it is in a Chromium page.

    let outcome = await harness.makeReader().passiveRead(harness.target(bundleID: "com.google.chrome"))

    #expect(outcome.selection.strategyUsed == .axSelectedText)
    #expect(outcome.selection.boundsSource == .selectionBounds)
    #expect(outcome.selection.bounds == CGRect(x: 7, y: 1080 - 58, width: 80, height: 18))
}

@Test func objectReplacementCharactersAreCleanedAndLineBreaksSurvive() async {
    var harness = Harness()
    // Slack, measured 2026-09-20: U+FFFC for an emoji and a mention chip, and
    // a line break that really is a line break.
    harness.stubApp(pid: 42, selectedText: "hey \u{FFFC} look\nat \u{FFFC} this")

    let outcome = await harness.makeReader().passiveRead(
        harness.target(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack"))

    #expect(outcome.selection.text == "hey look\nat this")
    #expect(!outcome.selection.text.contains("\u{FFFC}"))
    #expect(outcome.selection.text.contains("\n"))
}

@Test func aUTF16RangeIsCarriedThroughUnchanged() async {
    var harness = Harness()
    // "👋 hi" — the emoji is two UTF-16 units, so a range in UTF-16 units is
    // not the same as one in characters. The reader must not reinterpret it.
    let range = NSRange(location: 3, length: 2)
    harness.stubApp(pid: 42, selectedText: "hi", selectedRange: range)

    let outcome = await harness.makeReader().passiveRead(harness.target())

    #expect(outcome.selection.range == range)
    #expect(outcome.selection.range?.location == 3)
    #expect(outcome.selection.range?.length == 2)
}

// MARK: - The passive path never touches the clipboard

@Test func aPassiveReadNeverTouchesThePasteboard() async {
    var harness = Harness()
    // Nothing is readable through AX, so the chain would reach menu-Copy and
    // ⌘C — if it were ever allowed to on a gesture.
    harness.stubApp(pid: 42, settable: false)

    let outcome = await harness.makeReader().passiveRead(harness.target(trigger: .gesture))

    #expect(outcome.selection.strategyUsed == .none)
    #expect(harness.pasteboard.readStringCalls == 0)
    #expect(harness.pasteboard.writtenTransient.isEmpty)
    #expect(harness.poster.posts.isEmpty)
}

/// Builds an Edit menu whose Copy item is titled in German and carries the
/// ⌘C equivalent — the shape every non-English system has.
private func stubEditMenu(
    on app: FakeElement,
    title: String,
    cmdChar: String?,
    cmdModifiers: Int? = 0,
    onPress: @escaping () -> Void
) -> FakeElement {
    let menuBar = FakeElement(role: "AXMenuBar")
    let editMenu = FakeElement(role: "AXMenuBarItem")
    let editSubmenu = FakeElement(role: "AXMenu")
    let item = FakeElement(role: "AXMenuItem")
    item.values[AXAttribute.title] = .string(title)
    if let cmdChar { item.values[AXAttribute.menuItemCmdChar] = .string(cmdChar) }
    if let cmdModifiers { item.values[AXAttribute.menuItemCmdModifiers] = .int(cmdModifiers) }
    item.onPress = onPress
    editSubmenu.children = [item]
    editMenu.children = [editSubmenu]
    menuBar.children = [editMenu]
    app.values[AXAttribute.menuBar] = .element(menuBar.handle)
    return item
}

@Test func theExplicitChainMayCopyAndAlwaysPutsTheClipboardBack() async {
    var harness = Harness()
    harness.clock = FakeClock()
    let (app, _, _) = harness.stubApp(pid: 42, settable: false)

    // "Kopieren", not "Copy": strategy 3c is found by the ⌘C equivalent, which
    // is the same on every system, and never by an English title, which is not.
    let copyItem = stubEditMenu(on: app, title: "Kopieren", cmdChar: "c") {
        [pasteboard = harness.pasteboard] in
        _ = pasteboard.writePlain("what the user selected")
    }

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(outcome.selection.text == "what the user selected")
    #expect(outcome.selection.strategyUsed == .menuCopy)
    #expect(copyItem.pressCount == 1)
    // And the user's clipboard is back.
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
}

@Test func aModifiedCopyCommandIsNeverPressedInPlaceOfPlainCopy() async {
    var harness = Harness()
    harness.clock = FakeClock()
    let (app, _, _) = harness.stubApp(pid: 42, settable: false)
    // ⌥⌘C — "Copy Style" and friends. Same command character, different command.
    let wrongItem = stubEditMenu(on: app, title: "Copy Style", cmdChar: "c", cmdModifiers: 8) {
        [pasteboard = harness.pasteboard] in
        _ = pasteboard.writePlain("the wrong thing entirely")
    }
    harness.poster.onPost = { [pasteboard = harness.pasteboard] keystroke, _ in
        if keystroke == .commandC { _ = pasteboard.writePlain("copied by ⌘C") }
    }

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(wrongItem.pressCount == 0)
    // 3c found nothing, so the chain moved on to 3d rather than pressing it.
    #expect(outcome.selection.strategyUsed == .commandC)
}

@Test func theExplicitChainFallsBackToCommandCAimedAtTheSourcePID() async {
    var harness = Harness()
    harness.clock = FakeClock()
    harness.stubApp(pid: 42, settable: false)
    harness.poster.onPost = { [pasteboard = harness.pasteboard] keystroke, _ in
        if keystroke == .commandC { _ = pasteboard.writePlain("copied by ⌘C") }
    }

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(outcome.selection.text == "copied by ⌘C")
    #expect(outcome.selection.strategyUsed == .commandC)
    #expect(harness.poster.posts.count == 1)
    #expect(harness.poster.posts.first?.0 == .commandC)
    #expect(harness.poster.posts.first?.1 == 42)
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
}

@Test func anExplicitCopyIsRefusedWhenTheClipboardCannotBeRestored() async {
    let harness = Harness()
    harness.stubApp(pid: 42, settable: false)
    harness.pasteboard.unreadableTypes = 1
    harness.poster.onPost = { [pasteboard = harness.pasteboard] _, _ in
        _ = pasteboard.writePlain("should never happen")
    }

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(outcome.selection.strategyUsed == .none)
    #expect(harness.poster.posts.isEmpty)
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
}

/// THREAT-MODEL T3 states the rule: "a copy-based read is accepted only when
/// `changeCount` has incremented since the value recorded immediately before
/// the Copy was issued. A non-empty pasteboard whose `changeCount` did not move
/// is a **failed read, never a selection**." So when the count does not move,
/// the clipboard is neither **read** — what is on it is the user's own, and
/// sending that to an engine is forbidden outright (PLAN §5) — nor **restored**,
/// because it was never overwritten and rewriting it would bump the change
/// count and add a clipboard-manager entry for nothing.
@Test func aCopyThatNeverHappenedIsNeitherReadNorRestored() async {
    var harness = Harness()
    harness.clock = FakeClock()
    harness.stubApp(pid: 42, settable: false)
    // The app ignores ⌘C entirely: nothing is ever copied.
    harness.poster.onPost = nil
    let countBefore = harness.pasteboard.changeCount()

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(outcome.selection.text.isEmpty)
    #expect(outcome.selection.strategyUsed == .none)
    #expect(harness.pasteboard.changeCount() == countBefore)
    #expect(harness.pasteboard.restoreResults.isEmpty)
    // The heart of it: the user's clipboard was never even looked at, so it
    // cannot have been mistaken for the selection.
    #expect(harness.pasteboard.readStringCalls == 0)
}

/// The same rule, stated from the other side: the string is read **only after**
/// the change count has been seen to move. Reading it first and testing the
/// count afterwards is what let a copy serviced in between hand back the user's
/// own clipboard with a change count that said a copy had happened.
@Test func thePasteboardIsReadOnlyOnceTheCopyHasBeenObserved() async {
    var harness = Harness()
    harness.clock = FakeClock()
    // Two polls inside the settle, so "one poll late" is an exact statement.
    harness.readerConfiguration.copySettle = .milliseconds(20)
    harness.readerConfiguration.copyPoll = .milliseconds(10)
    harness.stubApp(pid: 42, settable: false)
    // The app services the ⌘C **after** the first poll — which is exactly where
    // the old ordering had already read the string and would have handed back
    // the user's own clipboard with a change count saying a copy happened.
    harness.pasteboard.onChangeCount = { [pasteboard = harness.pasteboard] reads in
        guard reads == 1 else { return }
        _ = pasteboard.writePlain("what the user really selected")
    }

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(outcome.selection.text == "what the user really selected")
    #expect(outcome.selection.strategyUsed == .commandC)
    // One read, and it happened after the copy — never before it.
    #expect(harness.pasteboard.readStringCalls == 1)
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
}

/// The other half of the same window. A copy that lands **after** the poll has
/// given up leaves the user's own selection on the clipboard, and the chain
/// runs 3c then 3d: without this, 3d would snapshot that selection as "the
/// user's clipboard" and write it back at the end, making the loss permanent.
@Test func aCopyThatLandsAfterGivingUpStopsTheNextStrategyFromCompoundingIt() async {
    var harness = Harness()
    harness.clock = FakeClock()
    // Three polls: reads at 0, 10 and 20 ms, the last of which gives up.
    harness.readerConfiguration.copySettle = .milliseconds(20)
    harness.readerConfiguration.copyPoll = .milliseconds(10)
    let (app, _, _) = harness.stubApp(pid: 42, settable: false)
    // 3c presses Edit ▸ Copy and the app does nothing with it — yet.
    let copyItem = stubEditMenu(on: app, title: "Kopieren", cmdChar: "c") {}
    harness.pasteboard.onChangeCount = { [pasteboard = harness.pasteboard] reads in
        // Straight after 3c's last poll, and before 3d snapshots.
        guard reads == 3 else { return }
        _ = pasteboard.writePlain("the user's own selection, copied late")
    }

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(copyItem.pressCount == 1)
    #expect(outcome.selection.strategyUsed == .none)
    // 3d refused outright: no keystroke, no read, and above all no restore that
    // would have overwritten the clipboard with the selection.
    #expect(harness.poster.posts.isEmpty)
    #expect(harness.pasteboard.readStringCalls == 0)
    #expect(harness.pasteboard.restoreResults.isEmpty)
}

/// `Pasteboard.restore`'s contract: `ownedChangeCount` is the count observed
/// **after** the copy, never one read at the moment of the call. Reading it
/// there compares a value with itself, so `.skippedForeignOwner` can never fire
/// and a clipboard manager's write in the copy window is silently destroyed.
@Test func aForeignWriteDuringTheCopyWindowIsNotOverwritten() async {
    var harness = Harness()
    harness.clock = FakeClock()
    harness.stubApp(pid: 42, settable: false)
    harness.poster.onPost = { [pasteboard = harness.pasteboard] keystroke, _ in
        if keystroke == .commandC { _ = pasteboard.writePlain("copied by ⌘C") }
    }
    // A clipboard manager — or the user's own ⌘C in a third app — writes
    // between the read and the restore.
    harness.pasteboard.onReadString = { [pasteboard = harness.pasteboard] in
        pasteboard.bumpChangeCount()
    }

    _ = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    guard case .skippedForeignOwner = harness.pasteboard.restoreResults.first else {
        Issue.record("expected the restore to be skipped, got \(harness.pasteboard.restoreResults)")
        return
    }
}

/// PLAN §4.7 lets the inserter hold the clipboard for up to 8 s waiting on a
/// read receipt. A hotkey in that window must not snapshot Glint's own answer
/// as "the user's clipboard" and write it back over the real one.
@Test func anExplicitCopyRefusesWhileAnotherClipboardCycleHoldsIt() async {
    var harness = Harness()
    harness.clock = FakeClock()
    harness.stubApp(pid: 42, settable: false)
    harness.poster.onPost = { [pasteboard = harness.pasteboard] _, _ in
        _ = pasteboard.writePlain("should never be copied")
    }
    #expect(harness.clipboard.acquire())
    let countBefore = harness.pasteboard.changeCount()

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(outcome.selection.strategyUsed == .none)
    #expect(harness.poster.posts.isEmpty)
    #expect(harness.pasteboard.changeCount() == countBefore)
    #expect(harness.pasteboard.readString() == "the user's own clipboard")
    harness.clipboard.release()
}

/// Belt and braces for the same hazard, independent of the lock: Glint's own
/// transient write is recognisable by its `org.nspasteboard.source` marker
/// together with the transient one.
@Test func anExplicitCopyRefusesWhenGlintsOwnAnswerIsOnTheClipboard() async {
    var harness = Harness()
    harness.clock = FakeClock()
    harness.stubApp(pid: 42, settable: false)
    _ = harness.pasteboard.writeTransient("an answer awaiting its receipt",
                                          source: PasteboardMarker.source)
    harness.poster.onPost = { [pasteboard = harness.pasteboard] _, _ in
        _ = pasteboard.writePlain("should never be copied")
    }

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(outcome.selection.strategyUsed == .none)
    #expect(harness.poster.posts.isEmpty)
    #expect(harness.pasteboard.readString() == "an answer awaiting its receipt")
}

/// The command the user copied from onboarding carries Glint's source label but
/// is the user's clipboard: they are about to paste it into Terminal. An
/// explicit copy goes ahead over it, and puts it back afterwards.
@Test func anExplicitCopyGoesAheadOverACommandTheUserCopiedFromOnboarding() async {
    var harness = Harness()
    harness.clock = FakeClock()
    harness.stubApp(pid: 42, settable: false)
    _ = harness.pasteboard.writeSourced("claude auth login", source: PasteboardMarker.source)
    harness.poster.onPost = { [pasteboard = harness.pasteboard] keystroke, _ in
        if keystroke == .commandC { _ = pasteboard.writePlain("copied by ⌘C") }
    }

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(outcome.selection.text == "copied by ⌘C")
    #expect(outcome.selection.strategyUsed == .commandC)
    #expect(harness.pasteboard.readString() == "claude auth login")
}

// MARK: - PLAN §4.6 step 4: the three outcomes of the race

@Test func theRaceAnswersInsideTheBudgetWithText() async {
    var harness = Harness()
    harness.stubApp(pid: 42, selectedText: "answered in time")

    let outcome = await harness.makeReader().passiveRead(harness.target())

    guard case let .text(selection) = outcome else {
        Issue.record("expected text, got \(outcome)")
        return
    }
    #expect(selection.text == "answered in time")
    #expect(outcome.hasReadableText)
}

@Test func theRaceAnswersInsideTheBudgetWithNothing() async {
    var harness = Harness()
    harness.stubApp(pid: 42, selectedText: "   \n  ")

    let outcome = await harness.makeReader().passiveRead(harness.target())

    guard case let .empty(selection) = outcome else {
        Issue.record("expected empty, got \(outcome)")
        return
    }
    #expect(!selection.hasText)
    #expect(!outcome.hasReadableText)
    // The anchor still resolves, so a hotkey invocation still knows where it is.
    #expect(selection.pid == 42)
}

@Test func theRaceReportsWhenTheBudgetIsExceeded() async {
    var harness = Harness()
    // Notes' first touch was measured at 183 ms and 304 ms (APP-COMPAT §8);
    // 400 ms against a 20 ms budget is the same shape, ten times over.
    harness.readerConfiguration.passiveBudget = .milliseconds(20)
    harness.ax.readDelay = 0.4
    harness.stubApp(pid: 42, selectedText: "too slow to matter")

    let outcome = await harness.makeReader().passiveRead(harness.target())

    guard case let .budgetExceeded(selection) = outcome else {
        Issue.record("expected the budget to be exceeded, got \(outcome)")
        return
    }
    // Detect-time facts survive, which is what lets the spark be placed anyway.
    #expect(selection.pid == 42)
    #expect(selection.text.isEmpty)
    #expect(selection.strategyUsed == .none)
    #expect(selection.boundsSource == .mouseUpPoint)
    #expect(selection.bounds == CGRect(x: 300, y: 400, width: 1, height: 1))
}

// MARK: - Anchors (PLAN §4.6 step 7)

@Test func theAnchorFallsBackToTheMouseUpPointBeforeTheElementFrame() async {
    var harness = Harness()
    let (_, focused, _) = harness.stubApp(pid: 42, selectedText: "no bounds here")
    focused.values[AXAttribute.position] = .point(CGPoint(x: 1, y: 2))
    focused.values[AXAttribute.size] = .size(CGSize(width: 10, height: 10))

    let outcome = await harness.makeReader().passiveRead(harness.target())

    #expect(outcome.selection.boundsSource == .mouseUpPoint)
    #expect(outcome.selection.bounds == CGRect(x: 300, y: 400, width: 1, height: 1))
}

@Test func withNoMouseUpPointTheAnchorFallsBackToTheElementFrame() async {
    var harness = Harness()
    let (_, focused, _) = harness.stubApp(pid: 42, selectedText: "keyboard selection")
    focused.values[AXAttribute.position] = .point(CGPoint(x: 1, y: 2))
    focused.values[AXAttribute.size] = .size(CGSize(width: 10, height: 10))

    let outcome = await harness.makeReader().passiveRead(harness.target(mouseUpPoint: nil))

    #expect(outcome.selection.boundsSource == .elementFrame)
    #expect(outcome.selection.bounds == CGRect(x: 1, y: 1080 - 12, width: 10, height: 10))
}

@Test func theLastLinkIsTheCentreOfTheFrontWindow() async {
    var harness = Harness()
    let (_, _, window) = harness.stubApp(pid: 42, selectedText: "somewhere")
    window.values[AXAttribute.position] = .point(CGPoint(x: 0, y: 0))
    window.values[AXAttribute.size] = .size(CGSize(width: 400, height: 200))

    let outcome = await harness.makeReader().passiveRead(harness.target(mouseUpPoint: nil))

    #expect(outcome.selection.boundsSource == .windowCentre)
    // Flip first, then take the centre: 1080 - (0 + 200) = 880 … 1080.
    #expect(outcome.selection.bounds == CGRect(x: 200, y: 980, width: 1, height: 1))
}

// MARK: - Editable focus, and preparation

@Test func editableFocusIsReportedFromTheFocusedElement() async {
    let harness = Harness()
    harness.stubApp(pid: 42, role: AXRole.group, settable: false)
    let reader = harness.makeReader()
    #expect(await reader.editableFocusAvailable(pid: 42) == false)

    harness.stubApp(pid: 43, role: AXRole.textArea, settable: true)
    #expect(await reader.editableFocusAvailable(pid: 43) == true)
}

@Test func aSecureFieldNeverCountsAsEditableFocus() async {
    let harness = Harness()
    harness.stubApp(pid: 42, role: AXRole.secureTextFieldSubrole, settable: true)
    #expect(await harness.makeReader().editableFocusAvailable(pid: 42) == false)
}

/// ARCHITECTURE §5 step 4 defines `editableFocusAvailable` as "§6 step 6's test
/// applied to the focused element", and §6 step 6 has three clauses: settable,
/// an editable role, **or** an `AXEditableAncestor` web hint. A web composer —
/// Gmail compose, the Slack message box when it reports as a contenteditable
/// group — answers only the third. Omitting it made the same element editable
/// in the `Selection` and not editable for the footer, and `⌘⏎ Insert`
/// disappeared in exactly the app class Glint exists for.
@Test func anElementWithOnlyAnEditableAncestorIsEditableInBothPlaces() async {
    var harness = Harness()
    let (_, focused, _) = harness.stubApp(pid: 42, role: AXRole.group,
                                          selectedText: "a line in a web composer",
                                          settable: false)
    focused.values[AXAttribute.editableAncestor] = .bool(true)

    let outcome = await harness.makeReader().passiveRead(harness.target())

    #expect(outcome.selection.isEditable)
    #expect(await harness.makeReader().editableFocusAvailable(pid: 42) == true)
}

// MARK: - The web-area search (PLAN §4.6 step 3, the 80 ms budget)

@Test func aNativeAppNeverDescendsTheWindowLookingForAWebArea() async {
    var harness = Harness()
    let (_, _, window) = harness.stubApp(pid: 42, selectedText: "an ordinary paragraph")
    // A deep tree under the window. If the descent ran, every node would be
    // visited and its role read, for a guaranteed miss.
    var child = window
    for _ in 0 ..< 20 {
        let node = FakeElement(role: AXRole.group)
        child.children = [node]
        child = node
    }

    let outcome = await harness.makeReader().passiveRead(harness.target())

    #expect(outcome.selection.text == "an ordinary paragraph")
    // The descent's fingerprint is a children read. The chain never makes one.
    #expect(!harness.ax.attributeReads.contains(AXAttribute.children))
}

/// The other half of the same rule: when 3a answers and the range rectangle
/// answers too, the web area is never resolved at all — not even the cheap
/// ancestor walk.
@Test func theWebAreaIsNotResolvedWhenNothingNeedsIt() async {
    var harness = Harness()
    harness.stubApp(pid: 42, selectedText: "Hello, world",
                    selectedRange: NSRange(location: 0, length: 12),
                    selectionRect: CGRect(x: 10, y: 20, width: 100, height: 16))

    let outcome = await harness.makeReader().passiveRead(harness.target())

    #expect(outcome.selection.boundsSource == .selectionBounds)
    #expect(!harness.ax.attributeReads.contains(AXAttribute.parent))
    #expect(!harness.ax.attributeReads.contains(AXAttribute.children))
}

@Test func aChromiumAppStillDescendsToFindThePage() async {
    var harness = Harness()
    // Focus is on browser chrome; the page is a sibling further down, which is
    // the normal state of a browser (a mouse-selected paragraph in Gmail).
    let (_, _, window) = harness.stubApp(pid: 42, role: AXRole.group, settable: false)
    let page = FakeElement(role: AXRole.webArea)
    let markerRange = FakeElement(role: "AXTextMarkerRange")
    page.values[AXAttribute.selectedTextMarkerRange] = .opaque(markerRange.handle)
    page.parameterized[AXAttribute.stringForTextMarkerRange] = .string("from the page")
    window.children = [page]

    let outcome = await harness.makeReader().passiveRead(harness.target(bundleID: "com.google.chrome"))

    #expect(outcome.selection.text == "from the page")
    #expect(outcome.selection.strategyUsed == .textMarkerRange)
}

// MARK: - The race's cooperative deadline

/// The losing racer must stop making accessibility calls rather than holding
/// the reader's serial executor while the spark click queues behind it. Driven
/// by the injected clock, with no wall-clock sleeping.
@Test func aReadThatRunsPastItsDeadlineStopsMakingCalls() async {
    var harness = Harness()
    let clock = FakeClock()
    harness.clock = clock
    harness.ax.clock = clock
    // Three accessibility calls and the 80 ms budget is gone — the shape of a
    // cold app, where a first touch was measured at 183 ms and 304 ms.
    harness.ax.perCallCost = .milliseconds(30)
    harness.readerConfiguration.passiveBudget = .milliseconds(80)
    harness.stubApp(pid: 42, selectedText: "too slow to matter")

    let reader = harness.makeReader()
    let deadline = clock.now().advanced(by: .milliseconds(80))
    let outcome = await reader.read(harness.target(), allowExplicit: false, deadline: deadline)

    guard case let .budgetExceeded(selection) = outcome else {
        Issue.record("expected the deadline to fire, got \(outcome)")
        return
    }
    #expect(selection.pid == 42)
    #expect(selection.text.isEmpty)
}

// MARK: - Preparation, and its inverse (PLAN §4.6 step 2)

@Test func electronAppsArePreparedOnceAndOnlyOnce() async {
    let harness = Harness()
    harness.stubApp(pid: 42)
    let reader = harness.makeReader()
    let target = harness.target(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack")

    await reader.prepareIfNeeded(target)
    await reader.prepareIfNeeded(target)

    let writes = harness.ax.attributeWrites.filter { $0.0 == AXAttribute.manualAccessibility }
    #expect(writes.count == 1)
}

@Test func anExcludedAppIsNeverPrepared() async {
    let harness = Harness()
    harness.stubApp(pid: 42)
    let reader = harness.makeReader()

    await reader.prepareIfNeeded(harness.target(bundleID: "com.1password.1password", appName: "1Password"))

    #expect(harness.ax.attributeWrites.isEmpty)
}

/// PLAN §4.6 step 2: `AXEnhancedUserInterface` is unset when Glint quits or the
/// toggle goes off. The flag has known side effects on window managers, so
/// leaving every Chromium browser the user touched in enhanced-accessibility
/// mode until it is relaunched is not an option.
@Test func chromiumIsPutBackTheWayItWasFound() async {
    let harness = Harness()
    harness.stubApp(pid: 42)
    let reader = harness.makeReader()
    let target = harness.target(bundleID: "com.google.chrome", appName: "Google Chrome")

    await reader.prepareIfNeeded(target)
    await reader.unprepareAll()

    let writes = harness.ax.attributeWrites.filter { $0.0 == AXAttribute.enhancedUserInterface }
    #expect(writes.count == 2)
    #expect(harness.ax.apps[42]?.values[AXAttribute.enhancedUserInterface]?.boolValue == false)
}

@Test func forgettingAnAppAlsoUnsetsItsChromiumFlag() async {
    let harness = Harness()
    harness.stubApp(pid: 42)
    let reader = harness.makeReader()

    await reader.prepareIfNeeded(harness.target(bundleID: "com.google.chrome", appName: "Google Chrome"))
    await reader.forget(pid: 42)

    #expect(harness.ax.apps[42]?.values[AXAttribute.enhancedUserInterface]?.boolValue == false)
}

/// Electron's `AXManualAccessibility` is write-only and has no documented
/// unset, so it is deliberately left alone — the asymmetry is the platform's.
@Test func electronsManualAccessibilityIsNeverUnset() async {
    let harness = Harness()
    harness.stubApp(pid: 42)
    let reader = harness.makeReader()

    await reader.prepareIfNeeded(harness.target(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack"))
    await reader.unprepareAll()

    let writes = harness.ax.attributeWrites.filter { $0.0 == AXAttribute.manualAccessibility }
    #expect(writes.count == 1)
    #expect(harness.ax.apps[42]?.values[AXAttribute.manualAccessibility]?.boolValue == true)
}

// MARK: - The Slack shape (APP-COMPAT §8, 2026-09-20)
//
// `Tools/spike-ax.swift` reads Slack correctly every time: an `AXGroup` or
// `AXRow` holds the selection, `AXSelectedText` answers or does not, the marker
// chain answers on whatever element is available, and
// `AXBoundsForTextMarkerRange` answers every time. The app did not, which is
// what these cover.

/// Builds the shape the spike measured: a read-only row that answers only the
/// marker attributes.
@discardableResult
private func stubSlackRow(
    _ harness: Harness,
    pid: pid_t = 42,
    role: String = "AXRow",
    selectedText: String? = nil,
    markerText: String? = "a message in a channel",
    markerBounds: CGRect? = CGRect(x: 120, y: 300, width: 220, height: 17)
) -> (focused: FakeElement, window: FakeElement) {
    let (_, focused, window) = harness.stubApp(pid: pid, role: role, settable: false)
    if let selectedText {
        focused.values[AXAttribute.selectedText] = .string(selectedText)
    }
    let markerRange = FakeElement(role: "AXTextMarkerRange")
    focused.values[AXAttribute.selectedTextMarkerRange] = .opaque(markerRange.handle)
    if let markerText {
        focused.parameterized[AXAttribute.stringForTextMarkerRange] = .string(markerText)
    }
    if let markerBounds {
        focused.parameterized[AXAttribute.boundsForTextMarkerRange] = .rect(markerBounds)
    }
    return (focused, window)
}

private func slackTarget(_ harness: Harness, mouseUpPoint: CGPoint? = CGPoint(x: 300, y: 400),
                         trigger: InvocationTrigger = .gesture) -> SelectionTarget
{
    harness.target(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack",
                   mouseUpPoint: mouseUpPoint, trigger: trigger)
}

@Test func aSlackRowIsReadThroughItsOwnMarkerChain() async {
    var harness = Harness()
    stubSlackRow(harness)

    let outcome = await harness.makeReader().passiveRead(slackTarget(harness))

    guard case let .text(selection) = outcome else {
        Issue.record("expected text, got \(outcome)")
        return
    }
    #expect(selection.text == "a message in a channel")
    #expect(selection.strategyUsed == .textMarkerRange)
    #expect(selection.boundsSource == .selectionBounds)
    #expect(selection.bounds == CGRect(x: 120, y: 1080 - 317, width: 220, height: 17))
    #expect(!selection.isEditable)
}

/// The regression the owner hit: a page **is** found, and it answers nothing.
/// The spike asks `focus.webArea ?? focus.element` and says in as many words
/// that the focused element is "the second chance"; asking only the web area
/// made that second chance unreachable the moment a page existed at all.
@Test func theMarkerChainFallsBackFromTheWebAreaToTheFocusedElement() async {
    var harness = Harness()
    let (focused, window) = stubSlackRow(harness)
    // A page **above** the row — found by the cheap ancestor walk, which runs
    // for every app — that answers no marker range of its own.
    let page = FakeElement(role: AXRole.webArea)
    focused.values[AXAttribute.parent] = .element(page.handle)
    window.children = [page]

    let outcome = await harness.makeReader().passiveRead(slackTarget(harness))

    guard case let .text(selection) = outcome else {
        Issue.record("expected text, got \(outcome)")
        return
    }
    #expect(selection.text == "a message in a channel")
    #expect(selection.strategyUsed == .textMarkerRange)
    #expect(selection.boundsSource == .selectionBounds)
}

/// Electron is Chromium. The spike descends for **every** app
/// (`readFocus(descend:)` defaults to true); excluding Electron here made the
/// app less thorough than the tool it was ported from.
@Test func anElectronAppDescendsForItsPageJustLikeTheSpike() async {
    var harness = Harness()
    // Focus is on a container that answers nothing; the page is further down.
    let (_, _, window) = harness.stubApp(pid: 42, role: AXRole.group, settable: false)
    let page = FakeElement(role: AXRole.webArea)
    let markerRange = FakeElement(role: "AXTextMarkerRange")
    page.values[AXAttribute.selectedTextMarkerRange] = .opaque(markerRange.handle)
    page.parameterized[AXAttribute.stringForTextMarkerRange] = .string("from the Slack page")
    window.children = [FakeElement(role: AXRole.group), page]

    let outcome = await harness.makeReader().passiveRead(slackTarget(harness))

    #expect(outcome.selection.text == "from the Slack page")
    #expect(outcome.selection.strategyUsed == .textMarkerRange)
}

/// A candidate was accepted on `!isEmpty` and the outcome judged on
/// `hasContent` of the *cleaned* text. Slack substitutes `U+FFFC` for emoji and
/// mention chips (measured), so a selection made of them committed the chain to
/// a strategy that evaluated to nothing — and the marker chain, menu-Copy and
/// ⌘C were never reached. "No text selected", with text plainly on screen.
@Test func aSelectionOfChipsAloneDoesNotStarveTheRestOfTheChain() async {
    var harness = Harness()
    stubSlackRow(harness, selectedText: "\u{FFFC}\u{FFFC}")

    let outcome = await harness.makeReader().passiveRead(slackTarget(harness))

    guard case let .text(selection) = outcome else {
        Issue.record("expected the chain to continue past the chips, got \(outcome)")
        return
    }
    #expect(selection.text == "a message in a channel")
    #expect(selection.strategyUsed == .textMarkerRange)
}

/// The same rule on the explicit path, where the clipboard strategies exist.
@Test func whitespaceFromAXSelectedTextStillReachesTheExplicitStrategies() async {
    var harness = Harness()
    harness.clock = FakeClock()
    let (_, focused, _) = harness.stubApp(pid: 42, settable: false)
    focused.values[AXAttribute.selectedText] = .string("   \n ")
    harness.poster.onPost = { [pasteboard = harness.pasteboard] keystroke, _ in
        if keystroke == .commandC { _ = pasteboard.writePlain("what the user really selected") }
    }

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(outcome.selection.text == "what the user really selected")
    #expect(outcome.selection.strategyUsed == .commandC)
}

// MARK: - Anchor degradation (owner report, M1: the spark at the window edge)

/// `Placement.spark` anchors at `anchor.maxX`, so a container-sized element
/// frame puts the spark at the right-hand edge of the window — which is exactly
/// what was reported in Slack. Such a frame is a usable *point* and a useless
/// rectangle, so it degrades to its own centre.
@Test func aContainerSizedElementFrameAnchorsAtItsCentre() async {
    var harness = Harness()
    let (_, focused, window) = harness.stubApp(pid: 42, role: AXRole.group, settable: false)
    focused.values[AXAttribute.selectedText] = .string("a message in a channel")
    focused.values[AXAttribute.position] = .point(CGPoint(x: 0, y: 100))
    focused.values[AXAttribute.size] = .size(CGSize(width: 1000, height: 600))
    window.values[AXAttribute.position] = .point(.zero)
    window.values[AXAttribute.size] = .size(CGSize(width: 1000, height: 800))

    let outcome = await harness.makeReader().passiveRead(slackTarget(harness, mouseUpPoint: nil))

    #expect(outcome.selection.boundsSource == .elementFrame)
    // A 1×1 point in the middle of the pane, never a rectangle 1000 pt wide
    // whose trailing edge is the window's own.
    #expect(outcome.selection.bounds?.size == CGSize(width: 1, height: 1))
    #expect(outcome.selection.bounds?.origin.x == 500)
}

/// And a frame that really is a run of text keeps its rectangle, so the spark
/// still lands at the end of the line (DESIGN §8.2).
@Test func aTextSizedElementFrameKeepsItsRectangle() async {
    var harness = Harness()
    let (_, focused, window) = harness.stubApp(pid: 42, selectedText: "one line of text")
    focused.values[AXAttribute.position] = .point(CGPoint(x: 40, y: 100))
    focused.values[AXAttribute.size] = .size(CGSize(width: 180, height: 18))
    window.values[AXAttribute.position] = .point(.zero)
    window.values[AXAttribute.size] = .size(CGSize(width: 1000, height: 800))

    let outcome = await harness.makeReader().passiveRead(harness.target(mouseUpPoint: nil))

    #expect(outcome.selection.boundsSource == .elementFrame)
    #expect(outcome.selection.bounds == CGRect(x: 40, y: 1080 - 118, width: 180, height: 18))
}

/// The link the reported path actually reaches. APP-COMPAT §8 (2026-09-20)
/// measured Slack answering `AXBoundsForTextMarkerRange` **every time**, so the
/// selection rectangle wins and the element-frame degradation never runs. A
/// row-level or multi-line selection's marker bounds is a union rectangle
/// spanning the whole message column, and `Placement.spark` anchors at
/// `maxX` — the far right of the Slack window, exactly as reported.
@Test func aMultiLineSelectionRectangleDoesNotAnchorAtItsTrailingEdge() async {
    var harness = Harness()
    stubSlackRow(harness, markerBounds: CGRect(x: 120, y: 300, width: 900, height: 68))

    let outcome = await harness.makeReader().passiveRead(slackTarget(harness))

    #expect(outcome.selection.text == "a message in a channel")
    #expect(outcome.selection.boundsSource == .mouseUpPoint)
    #expect(outcome.selection.bounds == CGRect(x: 300, y: 400, width: 1, height: 1))
}

/// With no mouse-up point — a ⇧+arrow selection, or the hotkey — the union
/// rectangle degrades to its own bottom-leading corner rather than being
/// discarded: it is still the selection, and the corner is inside it.
@Test func aMultiLineSelectionWithNoPointerAnchorsAtItsBottomLeadingCorner() async {
    var harness = Harness()
    stubSlackRow(harness, markerBounds: CGRect(x: 120, y: 300, width: 900, height: 68))

    let outcome = await harness.makeReader().passiveRead(slackTarget(harness, mouseUpPoint: nil))

    #expect(outcome.selection.boundsSource == .selectionBounds)
    // Flipped: 1080 - (300 + 68) = 712, and the leading edge is 120 — never
    // 1020, which is where the union's trailing edge is.
    #expect(outcome.selection.bounds == CGRect(x: 120, y: 712, width: 1, height: 1))
}

/// The mouse-up point outranks the element frame, whatever the frame's size:
/// a point beside the text beats an exact rectangle around the wrong thing.
@Test func theMouseUpPointOutranksAContainerSizedFrame() async {
    var harness = Harness()
    let (_, focused, window) = harness.stubApp(pid: 42, role: AXRole.group, settable: false)
    focused.values[AXAttribute.selectedText] = .string("a message in a channel")
    focused.values[AXAttribute.position] = .point(.zero)
    focused.values[AXAttribute.size] = .size(CGSize(width: 1000, height: 800))
    window.values[AXAttribute.position] = .point(.zero)
    window.values[AXAttribute.size] = .size(CGSize(width: 1000, height: 800))

    let outcome = await harness.makeReader().passiveRead(slackTarget(harness))

    #expect(outcome.selection.boundsSource == .mouseUpPoint)
    #expect(outcome.selection.bounds == CGRect(x: 300, y: 400, width: 1, height: 1))
}

// MARK: - The anchor chain pays no descent it cannot use

/// Resolving the web area inside the anchor chain can cost a whole
/// breadth-first descent — up to `passiveDescentCap` nodes at two accessibility
/// calls each, which at Slack's measured first-touch cost exceeds the 80 ms
/// budget outright (APP-COMPAT §8). The race latch has already settled by then,
/// so the rectangle it buys is discarded with the read. The deadline is
/// therefore checked inside the anchor chain, not only before it.
@Test func anExpiredBudgetSkipsTheAnchorsWebAreaDescent() async {
    var harness = Harness()
    let clock = FakeClock()
    harness.clock = clock
    harness.ax.clock = clock
    // Focus is on a container that answers AXSelectedText but no rectangle;
    // the page with the bounds is further down the window.
    let (_, _, window) = harness.stubApp(pid: 42, role: AXRole.group,
                                         selectedText: "a message in a channel", settable: false)
    let page = FakeElement(role: AXRole.webArea)
    let markerRange = FakeElement(role: "AXTextMarkerRange")
    page.values[AXAttribute.selectedTextMarkerRange] = .opaque(markerRange.handle)
    page.parameterized[AXAttribute.boundsForTextMarkerRange] = .rect(CGRect(x: 5, y: 10, width: 60, height: 14))
    window.children = [page]
    // The budget runs out while the window title is read — after the chain has
    // succeeded, before the anchor asks for the page.
    harness.ax.onAttributeRead = { [clock] name in
        guard name == AXAttribute.title else { return }
        clock.advance(by: .milliseconds(200), asSleep: false)
    }

    let reader = harness.makeReader()
    let deadline = clock.now().advanced(by: .milliseconds(80))
    let outcome = await reader.read(slackTarget(harness), allowExplicit: false, deadline: deadline)

    #expect(outcome.selection.text == "a message in a channel")
    #expect(outcome.selection.boundsSource == .mouseUpPoint)
    // The descent's fingerprint is a children read, and it never happened.
    #expect(!harness.ax.attributeReads.contains(AXAttribute.children))
}

/// The control: with budget to spare the same shape resolves the page and gets
/// its rectangle, which is the Gmail case measured 2026-09-19 — text from
/// `AXSelectedText`, bounds only from the marker chain.
@Test func anIntactBudgetStillPaysForTheAnchorsWebAreaDescent() async {
    var harness = Harness()
    let (_, _, window) = harness.stubApp(pid: 42, role: AXRole.group,
                                         selectedText: "a message in a channel", settable: false)
    let page = FakeElement(role: AXRole.webArea)
    let markerRange = FakeElement(role: "AXTextMarkerRange")
    page.values[AXAttribute.selectedTextMarkerRange] = .opaque(markerRange.handle)
    page.parameterized[AXAttribute.boundsForTextMarkerRange] = .rect(CGRect(x: 5, y: 10, width: 60, height: 14))
    window.children = [page]

    let outcome = await harness.makeReader().passiveRead(slackTarget(harness))

    #expect(outcome.selection.boundsSource == .selectionBounds)
    #expect(outcome.selection.bounds == CGRect(x: 5, y: 1080 - 24, width: 60, height: 14))
}

// MARK: - Preparation is retried when the write did not take

/// Recording the preparation before attempting it meant one failed write — an
/// app still building its tree — disabled the preparation for that process for
/// the rest of the session, silently and permanently.
@Test func aPreparationThatFailedIsTriedAgain() async {
    let harness = Harness()
    let (app, _, _) = harness.stubApp(pid: 42)
    app.faults["set:" + AXAttribute.manualAccessibility] = .cannotComplete
    let reader = harness.makeReader()
    let target = harness.target(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack")

    await reader.prepareIfNeeded(target)
    app.faults.removeValue(forKey: "set:" + AXAttribute.manualAccessibility)
    await reader.prepareIfNeeded(target)

    #expect(harness.ax.apps[42]?.values[AXAttribute.manualAccessibility]?.boolValue == true)
}

/// An app that needs no preparation is still only asked once.
@Test func anAppThatNeedsNoPreparationIsStillRecordedAsDone() async {
    let harness = Harness()
    harness.stubApp(pid: 42)
    let reader = harness.makeReader()

    await reader.prepareIfNeeded(harness.target(bundleID: "com.apple.textedit", appName: "TextEdit"))
    await reader.prepareIfNeeded(harness.target(bundleID: "com.apple.textedit", appName: "TextEdit"))

    #expect(harness.ax.attributeWrites.isEmpty)
}

// MARK: - Anchor: one line is not the same as a tight trailing edge
//
// Owner report, M1 round 2: in Notes a double or triple click selects the whole
// line, the rectangle the app answers spans the text column, and the spark
// landed at the far right of that rectangle — a long way past the last word.
// The round-one gate was `isSingleLine`, and a full-line rectangle passes it.

/// Notes, measured 2026-09-20 (APP-COMPAT §8): a native `AXTextArea`, the first
/// app to answer `AXBoundsForRange` rather than the marker chain.
///
/// The fixture is the reported shape. The selection is a line of text plus the
/// line break a triple click takes with it, so:
///
/// - the whole range answers the **text column** — 60 → 760 in Quartz points,
///   one line tall, and empty from 260 onward;
/// - the last character is that line break, which the app fills out to the
///   column's edge — the behaviour that produced the union in the first place;
/// - the range without it is the glyph run, which stops at 260.
private func stubNotesFullLine(
    _ harness: Harness,
    answersSubRanges: Bool = true
) {
    let selected = "A line of text with a break at its end.\n"
    let range = NSRange(location: 0, length: (selected as NSString).length)
    let (_, focused, window) = harness.stubApp(pid: 42, selectedText: selected, selectedRange: range)
    window.values[AXAttribute.position] = .point(.zero)
    window.values[AXAttribute.size] = .size(CGSize(width: 900, height: 700))
    focused.boundsForRange = { asked in
        if asked == range { return CGRect(x: 60, y: 200, width: 700, height: 20) }
        guard answersSubRanges else { return nil }
        if asked == NSRange(location: range.length - 1, length: 1) {
            return CGRect(x: 260, y: 200, width: 500, height: 20)
        }
        if asked == NSRange(location: 0, length: range.length - 1) {
            return CGRect(x: 60, y: 200, width: 200, height: 20)
        }
        return nil
    }
}

private func notesTarget(_ harness: Harness, mouseUpPoint: CGPoint?,
                         pointerEvidence: Geometry.PointerEvidence = .selectionEndpoint)
    -> SelectionTarget
{
    harness.target(bundleID: "com.apple.notes", appName: "Notes", mouseUpPoint: mouseUpPoint,
                   pointerEvidence: pointerEvidence)
}

private func boundsForRangeCalls(_ harness: Harness) -> Int {
    harness.ax.attributeReads.filter { $0 == AXAttribute.boundsForRange }.count
}

/// An app that answers **every** sub-range with the line's own rectangle —
/// returning the line's `firstRect` rather than a per-character one is a common
/// shortcut, and APP-COMPAT §8 has measured no sub-range call in any app, so
/// nothing rules it out. Every probe then reports the column edge, which is
/// indistinguishable from "the text fills the line" and must not be trusted as
/// one.
private func stubNotesLineAnsweringApp(_ harness: Harness) {
    let selected = "A line of text with a break at its end.\n"
    let range = NSRange(location: 0, length: (selected as NSString).length)
    let (_, focused, window) = harness.stubApp(pid: 42, selectedText: selected, selectedRange: range)
    window.values[AXAttribute.position] = .point(.zero)
    window.values[AXAttribute.size] = .size(CGSize(width: 900, height: 700))
    focused.boundsForRange = { _ in CGRect(x: 60, y: 200, width: 700, height: 20) }
}

/// A double-clicked word in the same app: the rectangle is already tight, and
/// the sub-ranges differ, which is how the app proves it measures them.
/// `word` is 60 pt wide, its last character 8 pt of that.
private func stubNotesWord(_ harness: Harness, onProbe: (@Sendable () -> Void)? = nil) {
    let selected = "phrase"
    let range = NSRange(location: 0, length: (selected as NSString).length)
    let (_, focused, window) = harness.stubApp(pid: 42, selectedText: selected, selectedRange: range)
    window.values[AXAttribute.position] = .point(.zero)
    window.values[AXAttribute.size] = .size(CGSize(width: 900, height: 700))
    focused.boundsForRange = { asked in
        if asked == range { return CGRect(x: 60, y: 200, width: 60, height: 20) }
        onProbe?()
        if asked == NSRange(location: range.length - 1, length: 1) {
            return CGRect(x: 112, y: 200, width: 8, height: 20)
        }
        if asked == NSRange(location: 0, length: range.length - 1) {
            return CGRect(x: 60, y: 200, width: 52, height: 20)
        }
        return nil
    }
}

/// The fix. The gesture ended in the middle of the line, so nothing corroborates
/// the rectangle's trailing edge; the glyph probe says the text stops at 260 and
/// the anchor is trimmed to it. Flipped: 1080 − (200 + 20) = 860.
@Test func aFullLineSelectionAnchorsWhereItsGlyphsStopNotAtTheColumnEdge() async {
    var harness = Harness()
    stubNotesFullLine(harness)

    let outcome = await harness.makeReader().passiveRead(
        notesTarget(harness, mouseUpPoint: CGPoint(x: 150, y: 870))
    )

    #expect(outcome.selection.boundsSource == .selectionBounds)
    #expect(outcome.selection.bounds == CGRect(x: 60, y: 860, width: 200, height: 20))
    // Never 760, which is where the column — and the old anchor — ended.
    #expect(outcome.selection.bounds?.maxX == 260)
    // One call for the rectangle and **one** probe, not two: the reader knows
    // the selection ends in a line break, so it measures the one sub-range that
    // is exact for that case instead of measuring both and taking the smaller.
    #expect(boundsForRangeCalls(harness) == 2)
}

// MARK: - The gesture the owner actually made
//
// Round one gated the trailing-edge anchor on the rectangle being one line;
// round two added the pointer as evidence. Both let this through: clicking in
// the blank space to the right of a short Notes line still selects the
// paragraph, and the click then sits inside `trailingTolerance` of a trailing
// edge 500 pt past the last word. The pointer was being read as proof of
// something it cannot speak for.

/// The report, reproduced: a triple click that landed at x = 745 in a column
/// whose glyphs stop at 260. Before this round the anchor came back untrimmed
/// and the spark was drawn at 766.
@Test func aTripleClickInTheBlankTailOfALineIsStillTrimmedToItsGlyphs() async {
    var harness = Harness()
    stubNotesFullLine(harness)

    for x in [720.0, 730.0, 731.0, 745.0, 759.0] {
        let outcome = await harness.makeReader().passiveRead(
            notesTarget(harness, mouseUpPoint: CGPoint(x: x, y: 870),
                        pointerEvidence: .insideTheSelection)
        )
        #expect(outcome.selection.boundsSource == .selectionBounds, "x=\(x)")
        #expect(outcome.selection.bounds?.maxX == 260, "x=\(x)")
    }
}

/// And the same rectangle reached by a **drag** that took the line break with
/// it: the pointer really is the drag's endpoint, and it still cannot
/// corroborate the edge, because a selection ending in a line break has an
/// empty trailing region by construction. Two independent reasons, one rule.
@Test func aDragThatTookTheLineBreakWithItCannotCorroborateTheColumnEdge() async {
    var harness = Harness()
    stubNotesFullLine(harness)

    let outcome = await harness.makeReader().passiveRead(
        notesTarget(harness, mouseUpPoint: CGPoint(x: 745, y: 870),
                    pointerEvidence: .selectionEndpoint)
    )

    #expect(outcome.selection.bounds?.maxX == 260)
}

/// An app that answers every sub-range with the line's rectangle has measured
/// nothing, and "the glyphs reach the edge" from such an app would put the
/// spark straight back in the empty column. It falls to the pointer instead —
/// below-the-pointer, which is the placement the owner asked for by name.
@Test func anAppThatAnswersEverySubRangeWithTheLineFallsBackToThePointer() async {
    var harness = Harness()
    stubNotesLineAnsweringApp(harness)

    let outcome = await harness.makeReader().passiveRead(
        notesTarget(harness, mouseUpPoint: CGPoint(x: 745, y: 870),
                    pointerEvidence: .insideTheSelection)
    )

    #expect(outcome.selection.boundsSource == .mouseUpPoint)
    #expect(outcome.selection.bounds == CGRect(x: 745, y: 870, width: 1, height: 1))
    // The rectangle, the exact sub-range, and the one confirmation that proved
    // the app was not measuring. Never a fourth.
    #expect(boundsForRangeCalls(harness) == 3)
}

/// The commonest gesture in the app, and the one this round must not make
/// worse. A double-clicked word answers a rectangle that is already tight, so
/// the anchor has to stay exactly on it: the spark sits 6 pt past the last
/// character (DESIGN §8.2), not over it and not back under the pointer. The
/// app proves it measures sub-ranges by answering two of them differently,
/// which is what makes "the glyphs reach the trailing edge" an answer here and
/// not in the test above.
@Test func aDoubleClickedWordKeepsItsExactRectangle() async {
    var harness = Harness()
    stubNotesWord(harness)

    let outcome = await harness.makeReader().passiveRead(
        // Mid-word, where a double click leaves the pointer.
        notesTarget(harness, mouseUpPoint: CGPoint(x: 90, y: 870),
                    pointerEvidence: .insideTheSelection)
    )

    #expect(outcome.selection.boundsSource == .selectionBounds)
    #expect(outcome.selection.bounds == CGRect(x: 60, y: 860, width: 60, height: 20))
    // 120, the word's true end — not 112, which is where the earlier two-probe
    // `min` landed, one character short and with the spark over the last glyph.
    #expect(outcome.selection.bounds?.maxX == 120)
    // And it is the *measurement* that answered, not the pointer: three calls,
    // the rectangle plus the two sub-ranges whose different answers are what
    // prove this app measures them.
    #expect(boundsForRangeCalls(harness) == 3)
}

/// Each `AXBoundsForRange` is bounded only by the 0.3 s per-element messaging
/// timeout, and Notes has been measured at 183.1 ms and 304.5 ms on a first
/// touch against an 80 ms budget (APP-COMPAT §8) — so the deadline is checked
/// **between** the probes, not only before the first. Here the first probe eats
/// the whole budget; the second is never made and the anchor degrades to the
/// pointer rather than spending another 0.3 s nobody is waiting for.
@Test func aProbeThatOutlivesItsDeadlineStopsBeforeTheNextCall() async {
    var harness = Harness()
    let clock = FakeClock()
    harness.clock = clock
    harness.ax.clock = clock
    stubNotesWord(harness, onProbe: { clock.advance(by: .milliseconds(300), asSleep: false) })

    let reader = harness.makeReader()
    let deadline = clock.now().advanced(by: .milliseconds(80))
    let outcome = await reader.read(
        notesTarget(harness, mouseUpPoint: CGPoint(x: 90, y: 870),
                    pointerEvidence: .insideTheSelection),
        allowExplicit: false, deadline: deadline
    )

    #expect(outcome.selection.boundsSource == .mouseUpPoint)
    // The rectangle and one probe. The confirmation probe is the one the
    // deadline check between them stops.
    #expect(boundsForRangeCalls(harness) == 2)
}

/// The same selection made with the keyboard: ⇧+arrow leaves no pointer, so
/// there is nothing to corroborate the edge with and nothing to fall back to.
/// The measurement is what saves it, which is why the probe is not gated on
/// there having been a mouse gesture.
@Test func aKeyboardSelectionWithNoPointerIsStillTrimmedToItsGlyphs() async {
    var harness = Harness()
    stubNotesFullLine(harness)

    let outcome = await harness.makeReader().passiveRead(notesTarget(harness, mouseUpPoint: nil))

    #expect(outcome.selection.boundsSource == .selectionBounds)
    #expect(outcome.selection.bounds == CGRect(x: 60, y: 860, width: 200, height: 20))
}

/// When the app will not measure its sub-ranges there is nothing exact to fall
/// back on, and the pointer is the honest answer: it is where the gesture ended
/// and it is on the text by construction. This is the Slack placement the owner
/// asked for — "the icon is placed just below the mouse".
@Test func aFullLineSelectionFallsBackToThePointerWhenNoSubRangeAnswers() async {
    var harness = Harness()
    stubNotesFullLine(harness, answersSubRanges: false)

    let outcome = await harness.makeReader().passiveRead(
        notesTarget(harness, mouseUpPoint: CGPoint(x: 150, y: 870))
    )

    #expect(outcome.selection.boundsSource == .mouseUpPoint)
    #expect(outcome.selection.bounds == CGRect(x: 150, y: 870, width: 1, height: 1))
}

/// The ordinary drag, which was never broken and must stay exact. The pointer
/// is at the end of the drag, so it is at the end of the selection, so the
/// rectangle's trailing edge is proven — and **no probe is paid for**: one
/// `AXBoundsForRange` call, the one that fetched the rectangle.
@Test func anOrdinaryDragKeepsItsRectangleAndPaysForNoProbe() async {
    var harness = Harness()
    let range = NSRange(location: 0, length: 20)
    let (_, focused, _) = harness.stubApp(pid: 42, selectedText: "a phrase in the line",
                                          selectedRange: range)
    focused.boundsForRange = { asked in
        asked == range ? CGRect(x: 60, y: 200, width: 200, height: 20) : nil
    }

    let outcome = await harness.makeReader().passiveRead(
        // 255 in AppKit x, against a rectangle that ends at 260.
        notesTarget(harness, mouseUpPoint: CGPoint(x: 255, y: 870))
    )

    #expect(outcome.selection.boundsSource == .selectionBounds)
    #expect(outcome.selection.bounds == CGRect(x: 60, y: 860, width: 200, height: 20))
    #expect(boundsForRangeCalls(harness) == 1)
}

/// A pointer that is nowhere near the rectangle is not describing this
/// selection — the hotkey path, or a pointer that has been moved since. It must
/// not drag the anchor away from the text: with no measurement either, the
/// rectangle stands.
@Test func aPointerThatIsNotOnTheSelectionNeverBecomesTheAnchor() async {
    var harness = Harness()
    let range = NSRange(location: 0, length: 20)
    let (_, focused, _) = harness.stubApp(pid: 42, selectedText: "a phrase in the line",
                                          selectedRange: range)
    focused.boundsForRange = { asked in
        asked == range ? CGRect(x: 60, y: 200, width: 200, height: 20) : nil
    }

    let outcome = await harness.makeReader().passiveRead(
        notesTarget(harness, mouseUpPoint: CGPoint(x: 900, y: 120))
    )

    #expect(outcome.selection.boundsSource == .selectionBounds)
    #expect(outcome.selection.bounds == CGRect(x: 60, y: 860, width: 200, height: 20))
}

/// A selection over several lines never reaches the new rule at all: its
/// rectangle is a union and the multi-line degradation of round one still owns
/// it. Here through the native path, to show the two rules do not overlap.
@Test func aMultiLineNativeSelectionStillDegradesToThePointer() async {
    var harness = Harness()
    let range = NSRange(location: 0, length: 60)
    let (_, focused, _) = harness.stubApp(pid: 42, selectedText: "two lines, wrapped",
                                          selectedRange: range)
    focused.boundsForRange = { _ in CGRect(x: 60, y: 200, width: 700, height: 60) }

    let outcome = await harness.makeReader().passiveRead(
        notesTarget(harness, mouseUpPoint: CGPoint(x: 150, y: 830))
    )

    #expect(outcome.selection.boundsSource == .mouseUpPoint)
    #expect(outcome.selection.bounds == CGRect(x: 150, y: 830, width: 1, height: 1))
}

/// The Slack shape, which the owner reported as good and which must stay good.
/// A message read through the marker chain has **no range**, so no sub-range can
/// ever be measured; the pointer decides on its own. At the end of the drag it
/// corroborates the rectangle, and the rectangle is kept.
@Test func aSlackDragKeepsItsMarkerRectangleWhenThePointerCorroboratesIt() async {
    var harness = Harness()
    stubSlackRow(harness, markerBounds: CGRect(x: 120, y: 300, width: 220, height: 17))

    // The rectangle is 120 → 340 in x and 763 → 780 in AppKit y.
    let outcome = await harness.makeReader().passiveRead(
        slackTarget(harness, mouseUpPoint: CGPoint(x: 336, y: 770))
    )

    #expect(outcome.selection.boundsSource == .selectionBounds)
    #expect(outcome.selection.bounds == CGRect(x: 120, y: 763, width: 220, height: 17))
    #expect(boundsForRangeCalls(harness) == 0)
}

/// And a double click in the same message: the pointer sits well inside the
/// rectangle, nothing can measure the glyphs, so the spark goes to the pointer
/// rather than to a trailing edge nothing supports.
@Test func aSlackClickWellInsideItsRectangleAnchorsAtThePointer() async {
    var harness = Harness()
    stubSlackRow(harness, markerBounds: CGRect(x: 120, y: 300, width: 220, height: 17))

    let outcome = await harness.makeReader().passiveRead(
        slackTarget(harness, mouseUpPoint: CGPoint(x: 160, y: 770))
    )

    #expect(outcome.selection.boundsSource == .mouseUpPoint)
    #expect(outcome.selection.bounds == CGRect(x: 160, y: 770, width: 1, height: 1))
}

/// The probe is gated on the rectangle having come from `AXBoundsForRange`.
/// A web area answers its bounds through the marker chain and does not
/// implement the range attribute at all (Gmail and Slack, APP-COMPAT §8), so
/// probing it would be two calls that can only fail — on the 80 ms budget that
/// same section flags as the live risk. The pointer decides instead.
@Test func aRectangleFromTheMarkerChainIsNeverProbedForItsGlyphs() async {
    var harness = Harness()
    let (focused, _) = stubSlackRow(harness, markerBounds: CGRect(x: 120, y: 300, width: 220, height: 17))
    focused.values[AXAttribute.selectedText] = .string("a message in a channel")
    focused.values[AXAttribute.selectedTextRange] = .range(NSRange(location: 0, length: 22))
    // The range attribute is unsupported, exactly as it is in a real web area.
    focused.boundsForRange = { _ in nil }

    let outcome = await harness.makeReader().passiveRead(
        slackTarget(harness, mouseUpPoint: CGPoint(x: 160, y: 770))
    )

    #expect(outcome.selection.boundsSource == .mouseUpPoint)
    // At most the one attempt link 1 makes; never the two extra probe calls.
    #expect(boundsForRangeCalls(harness) <= 1)
}

// MARK: - The per-element messaging timeout (PLAN §4.6 step 3)

/// Every element the chain talks to is given the 0.3 s timeout **before** it is
/// read, and the app element is given one too.
///
/// Without it a read falls back to the accessibility default — six seconds in
/// practice — and a cold app blocks the reader's serial executor for that long.
/// Measured on this machine, a first touch of Notes already costs 183 ms and
/// 304 ms (APP-COMPAT §8); 304 ms *is* the per-element timeout firing, which is
/// what the budget of step 4 is designed around.
@Test func everyElementIsGivenTheMessagingTimeoutBeforeItIsRead() async {
    var harness = Harness()
    harness.readerConfiguration.messagingTimeout = 0.3
    let (app, focused, _) = harness.stubApp(pid: 42, selectedText: "the selection")

    _ = await harness.makeReader().passiveRead(harness.target())

    #expect(harness.ax.hasTimeout(app.handle), "the application element was never given a timeout")
    #expect(harness.ax.hasTimeout(focused.handle), "the focused element was never given a timeout")
    let seconds = harness.ax.messagingTimeouts.map(\.seconds)
    #expect(seconds.allSatisfy { $0 == 0.3 }, "a timeout other than the configured one was set: \(seconds)")
}

/// **Never the system-wide element** (CLAUDE.md, and `FrontmostResolver` says
/// why in its own comment): `AXUIElementSetMessagingTimeout` on the system-wide
/// element changes the default for *every* element in this process for the rest
/// of the session, which would silently override the per-element 0.3 s above.
///
/// The tempting place to add one is the frontmost lookup, which has no timeout
/// and can block — so that is the path this drives.
@Test func theSystemWideElementIsNeverGivenAMessagingTimeout() async {
    let ax = FakeAXClient()
    let workspace = FakeWorkspace(frontmost: RunningApp(pid: 42, bundleID: "com.apple.notes",
                                                        name: "Notes"))
    let systemWide = FakeElement(role: "AXSystemWide")
    ax.systemWideElement = systemWide

    _ = await FrontmostResolver(ax: ax, workspace: workspace).resolve()

    #expect(!ax.hasTimeout(systemWide.handle),
            "a messaging timeout was set on the system-wide element, which makes it the process default")
}

/// And the reader does not set one there either, on any path.
@Test func noReadEverTimesOutTheSystemWideElement() async {
    var harness = Harness()
    let systemWide = FakeElement(role: "AXSystemWide")
    harness.ax.systemWideElement = systemWide
    harness.stubApp(pid: 42, selectedText: "the selection")

    _ = await harness.makeReader().passiveRead(harness.target())
    _ = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(!harness.ax.hasTimeout(systemWide.handle))
}

/// The clipboard strategies are kept off the passive path by **two** separate
/// mechanisms, and this is the one that had no test: the passive read iterates
/// `passiveChain`, which does not contain them at all.
///
/// Driven by giving the profile a chain of *nothing but* clipboard strategies.
/// A passive read must then find no strategy to run rather than falling through
/// to one — if it ran `.menuCopy` and was stopped by the per-case guard, this
/// would still pass, so the assertion is on the pasteboard and the poster,
/// which a guard-only implementation would also leave untouched. What it really
/// pins is that `passiveChain` is consulted: with `readerChain` iterated
/// instead, the guard is the only thing standing between a passive gesture and
/// Edit ▸ Copy.
@Test func aPassiveReadUsesTheChainWithoutTheClipboardStrategies() async {
    var harness = Harness()
    let clipboardOnly = AppProfile(match: "com.example.editor", family: .native,
                                   readerChain: [.menuCopy, .commandC], insertion: .paste)
    harness.profiles = AppProfiles(byBundleID: ["com.example.editor": clipboardOnly])
    #expect(clipboardOnly.passiveChain.isEmpty, "the fixture no longer isolates the chain")
    harness.stubApp(pid: 42, selectedText: "the selection")
    harness.workspace.frontmost = RunningApp(pid: 42, bundleID: "com.example.editor", name: "Editor")

    let outcome = await harness.makeReader().passiveRead(
        SelectionTarget(pid: 42, bundleID: "com.example.editor", appName: "Editor",
                        mouseUpPoint: nil, trigger: .gesture)
    )

    #expect(outcome.selection.text.isEmpty)
    #expect(harness.pasteboard.readStringCalls == 0)
    #expect(harness.poster.posts.isEmpty)

    // And the explicit path *does* use them, so the fixture proves the chain is
    // being read rather than that nothing works.
    let explicit = await harness.makeReader().explicitRead(
        SelectionTarget(pid: 42, bundleID: "com.example.editor", appName: "Editor",
                        mouseUpPoint: nil, trigger: .explicit)
    )
    #expect(explicit.selection.strategyUsed == .menuCopy || harness.poster.posts.isEmpty == false,
            "the explicit path did not reach a clipboard strategy either — the fixture is inert")
}

// MARK: - The trailing glyph is a grapheme, not a UTF-16 unit

/// A selection ending in an emoji.
///
/// `AXBoundsForRange` counts UTF-16, so "hi 👋" is five units for four
/// characters and the last *unit* is a lone low surrogate. The probe used to
/// ask about exactly that — half a character — and what an app answers is
/// unspecified. This fixture models the two readings that matter: the app
/// measures the whole emoji when asked about the whole emoji, and refuses
/// (`nil`) when asked about half of one.
private func stubNotesEmoji(_ harness: Harness) -> (range: NSRange, focused: FakeElement) {
    let selected = "hi 👋"
    let range = NSRange(location: 0, length: (selected as NSString).length)   // 5
    let (_, focused, window) = harness.stubApp(pid: 42, selectedText: selected, selectedRange: range)
    window.values[AXAttribute.position] = .point(.zero)
    window.values[AXAttribute.size] = .size(CGSize(width: 900, height: 700))
    focused.boundsForRange = { asked in
        if asked == range { return CGRect(x: 60, y: 200, width: 60, height: 20) }
        // The emoji, asked about whole: the last two UTF-16 units.
        if asked == NSRange(location: 3, length: 2) {
            return CGRect(x: 100, y: 200, width: 20, height: 20)
        }
        // Everything before it.
        if asked == NSRange(location: 0, length: 3) {
            return CGRect(x: 60, y: 200, width: 40, height: 20)
        }
        // Half a surrogate pair. A real app may answer anything here; refusing
        // is the honest model, and it is what makes the old probe fall back.
        return nil
    }
    return (range, focused)
}

@Test func theTrailingGlyphProbeAsksAboutTheWholeEmoji() async {
    var harness = Harness()
    _ = stubNotesEmoji(harness)

    let outcome = await harness.makeReader().passiveRead(
        notesTarget(harness, mouseUpPoint: CGPoint(x: 90, y: 870),
                    pointerEvidence: .insideTheSelection)
    )

    // The measurement answered, so the anchor is the glyphs' true end — 120,
    // the emoji's trailing edge — and not the 60 pt column's.
    #expect(outcome.selection.bounds?.maxX == 120)
    #expect(outcome.selection.boundsSource == .selectionBounds)
}

/// The same fixture with the probe sliced the old way: the app is asked about
/// the low surrogate alone, refuses, and the measurement is lost. Nothing is
/// *wrong* on screen here — the anchor falls back to the full rectangle — but
/// it is the benign half of an unspecified answer, and the other half puts the
/// spark on top of the emoji.
@Test func askingAboutHalfASurrogatePairLosesTheMeasurement() async {
    var harness = Harness()
    let (range, focused) = stubNotesEmoji(harness)

    // Exactly what the old code asked for: the final UTF-16 unit.
    let halfAPair = NSRange(location: range.length - 1, length: 1)
    #expect(focused.boundsForRange?(halfAPair) == nil,
            "the fixture answers for half a pair — it no longer models the hazard")
    // While the whole grapheme, which is what the probe asks for now, measures.
    #expect(focused.boundsForRange?(NSRange(location: 3, length: 2)) != nil)
}

// MARK: - IME composition (PLAN §7, M2)

/// Half-way through typing 日本語 with an input method, NSTextView reports the
/// uncommitted "日本" as the selection (measured, 2026-09-24). It is not one.
@Test func aFieldWhereAnInputMethodIsComposingHasNoSelection() async {
    var harness = Harness()
    let ring = TraceRing()
    harness.inspection = ring
    let (_, focused, _) = harness.stubApp(pid: 42, selectedText: "日本", value: "Hello 日本語world")
    focused.values[AXAttribute.textInputMarkedRange] = .range(NSRange(location: 6, length: 3))

    let outcome = await harness.makeReader().passiveRead(harness.target())

    #expect(outcome == .empty(harness.target().emptySelection()), "uncommitted text was read as \(outcome)")
    #expect(ring.latest?.inputMethodComposing == true)
    #expect(!harness.ax.attributeReads.contains(AXAttribute.selectedText), "the marked text was read")
}

/// With nothing marked, NSTextView answers `{document length, 0}` — not
/// `{NSNotFound, 0}` — so presence of the attribute proves nothing; only a
/// length above zero means composing.
@Test func aFieldWithNothingMarkedIsReadAsUsual() async {
    var harness = Harness()
    let ring = TraceRing()
    harness.inspection = ring
    let (_, focused, _) = harness.stubApp(pid: 42, selectedText: "brown fox", value: "The quick brown fox")
    focused.values[AXAttribute.textInputMarkedRange] = .range(NSRange(location: 19, length: 0))

    let outcome = await harness.makeReader().passiveRead(harness.target())

    #expect(outcome.selection.text == "brown fox")
    #expect(ring.latest?.inputMethodComposing == false)
}

/// The hotkey mid-composition: no menu Copy (disabled while text is marked) and
/// no synthetic ⌘C (the input method would see it first).
@Test func anExplicitReadWhileComposingCopiesNothing() async {
    var harness = Harness()
    harness.clock = FakeClock()
    let (app, focused, _) = harness.stubApp(pid: 42, selectedText: "日本", settable: false)
    focused.values[AXAttribute.textInputMarkedRange] = .range(NSRange(location: 6, length: 3))
    let copyItem = stubEditMenu(on: app, title: "Copy", cmdChar: "c") { [pasteboard = harness.pasteboard] in
        _ = pasteboard.writePlain("the uncommitted word")
    }

    let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

    #expect(!outcome.selection.hasText)
    #expect(copyItem.pressCount == 0)
    #expect(harness.poster.posts.isEmpty)
}

// MARK: - The trusted caret (DESIGN decision L9, F3 of the M5 plan)

/// The hotkey at a bare caret in an app whose collapsed range is trusted.
private func caretInTrustedApp(bundleID: String, appName: String) async
    -> (harness: Harness, copyItem: FakeElement, outcome: PassiveReadOutcome)
{
    var harness = Harness()
    harness.clock = FakeClock()
    let (app, _, _) = harness.stubApp(pid: 42, selectedText: "", selectedRange: NSRange(location: 7, length: 0))
    let copyItem = stubEditMenu(on: app, title: "Copy", cmdChar: "c") { [pasteboard = harness.pasteboard] in
        _ = pasteboard.writePlain("the line the caret is on")
    }
    harness.poster.onPost = { [pasteboard = harness.pasteboard] keystroke, _ in
        if keystroke == .commandC { _ = pasteboard.writePlain("the line the caret is on") }
    }
    let outcome = await harness.makeReader().explicitRead(
        harness.target(bundleID: bundleID, appName: appName, trigger: .explicit))
    return (harness, copyItem, outcome)
}

/// The app has said nothing is selected, so no ⌘C is posted into the document
/// and Edit ▸ Copy is not pressed — and the clipboard is neither snapshotted
/// nor read. The selection keeps the caret's range for Compose's surrounding
/// read.
@Test func aCollapsedCaretInTextEditPressesNoMenuItemAndPostsNoCommandC() async {
    for (bundleID, appName) in [("com.apple.TextEdit", "TextEdit"), ("com.apple.Notes", "Notes")] {
        let (harness, copyItem, outcome) = await caretInTrustedApp(bundleID: bundleID, appName: appName)

        #expect(copyItem.pressCount == 0, "\(bundleID)")
        #expect(harness.poster.posts.isEmpty, "\(bundleID)")
        #expect(harness.pasteboard.readStringCalls == 0, "\(bundleID)")
        #expect(harness.pasteboard.restoreResults.isEmpty, "\(bundleID)")
        #expect(!outcome.hasReadableText, "\(bundleID)")
        #expect(outcome.selection.range == NSRange(location: 7, length: 0), "\(bundleID)")
        #expect(outcome.selection.isEditable, "\(bundleID)")
    }
}

/// Mail is native too, and its caret was never measured: no trust, so the
/// explicit chain runs exactly as in M4 — menu-Copy, then ⌘C.
@Test func mailCollapsedRangeStillRunsCopyStrategies() async {
    var harness = Harness()
    harness.clock = FakeClock()
    let (app, _, _) = harness.stubApp(pid: 42, selectedText: "", selectedRange: NSRange(location: 7, length: 0))
    let copyItem = stubEditMenu(on: app, title: "Copy", cmdChar: "c") {}

    _ = await harness.makeReader().explicitRead(
        harness.target(bundleID: "com.apple.mail", appName: "Mail", trigger: .explicit))

    #expect(copyItem.pressCount == 1)
    #expect(harness.poster.posts.count == 1)
    #expect(harness.poster.posts.first?.0 == .commandC)
}

/// An Inspector export shows a trusted caret's skip (lane A2's seam request;
/// until now only the `access.read` log line said it): `true` where
/// menu-Copy and ⌘C were skipped, `false` where the check ran and did not
/// trust the caret, nothing where no clipboard strategy was about to run.
/// Mutations: never record it; record it before the check ran.
@Test func theTraceSaysWhetherATrustedCaretSkippedTheCopies() async {
    func trace(bundleID: String, appName: String, trigger: InvocationTrigger) async -> ReadTrace? {
        var harness = Harness()
        harness.clock = FakeClock()
        let ring = TraceRing()
        harness.inspection = ring
        let (app, _, _) = harness.stubApp(pid: 42, selectedText: "", selectedRange: NSRange(location: 7, length: 0))
        _ = stubEditMenu(on: app, title: "Copy", cmdChar: "c") {}
        let target = harness.target(bundleID: bundleID, appName: appName, trigger: trigger)
        if trigger == .explicit {
            _ = await harness.makeReader().explicitRead(target)
        } else {
            // The AX-only chain: no clipboard strategy, so nothing to skip.
            _ = await harness.makeReader().axOnlyRead(target)
        }
        return ring.latest
    }

    let textEdit = await trace(bundleID: "com.apple.TextEdit", appName: "TextEdit", trigger: .explicit)
    #expect(textEdit?.trustedCaret == true)
    #expect(textEdit?.strategiesTried.contains("menuCopy") == false)
    let mail = await trace(bundleID: "com.apple.mail", appName: "Mail", trigger: .explicit)
    #expect(mail?.trustedCaret == false)
    let axOnly = await trace(bundleID: "com.apple.TextEdit", appName: "TextEdit", trigger: .gesture)
    #expect(axOnly != nil)
    #expect(axOnly?.trustedCaret == nil)
}

/// Chromium: a web area's range is stale or collapsed whatever is selected, so
/// an empty `AXSelectedText` there proves nothing and the chain runs.
@Test func aChromiumCaretStillRunsCopyStrategies() async {
    var harness = Harness()
    harness.clock = FakeClock()
    harness.stubApp(pid: 42, selectedText: "", selectedRange: NSRange(location: 0, length: 0))
    harness.poster.onPost = { [pasteboard = harness.pasteboard] keystroke, _ in
        if keystroke == .commandC { _ = pasteboard.writePlain("what the page had selected") }
    }

    let outcome = await harness.makeReader().explicitRead(
        harness.target(bundleID: "com.google.Chrome", appName: "Google Chrome", trigger: .explicit))

    #expect(outcome.selection.text == "what the page had selected")
    #expect(outcome.selection.strategyUsed == .commandC)
}

/// Trust is in what the app said, all of it: `""` (not silence), a zero-length
/// range, and an editable element. Each missing piece leaves the chain whole.
@Test func aTrustedAppStillCopiesWhenItsCaretIsNotProvablyEmpty() async {
    struct Case {
        let label: String
        let selectedText: String?
        let range: NSRange?
        var role = AXRole.textArea
        var settable = true
    }
    let cases = [
        Case(label: "AXSelectedText unanswered", selectedText: nil, range: NSRange(location: 7, length: 0)),
        Case(label: "a range with length", selectedText: "", range: NSRange(location: 7, length: 4)),
        Case(label: "no range", selectedText: "", range: nil),
        Case(label: "not editable", selectedText: "", range: NSRange(location: 7, length: 0), role: AXRole.group,
             settable: false),
    ]
    for testCase in cases {
        var harness = Harness()
        harness.clock = FakeClock()
        harness.stubApp(pid: 42, role: testCase.role, selectedText: testCase.selectedText,
                        selectedRange: testCase.range, settable: testCase.settable)
        harness.poster.onPost = { [pasteboard = harness.pasteboard] keystroke, _ in
            if keystroke == .commandC { _ = pasteboard.writePlain("copied") }
        }

        let outcome = await harness.makeReader().explicitRead(harness.target(trigger: .explicit))

        #expect(outcome.selection.strategyUsed == .commandC, "\(testCase.label)")
    }
}
