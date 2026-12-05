//  GeometryTests.swift — DESIGN §8.1's coordinate flip, on more than one display.
//
//  "Getting this wrong is invisible on a single display and badly wrong on a
//  second one", so the fixtures here are deliberately multi-display: a screen
//  above the primary produces negative Quartz y, and one below produces Quartz
//  y past the primary's height.

import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import GlintAccess

@Test func aRectOnThePrimaryDisplayFlipsAroundItsOwnHeight() {
    let flipped = Geometry.flipToAppKit(CGRect(x: 100, y: 50, width: 200, height: 20),
                                        primaryFrameMaxY: 900)
    #expect(flipped == CGRect(x: 100, y: 830, width: 200, height: 20))
}

@Test func aRectOnADisplayAboveThePrimaryFlipsToAHigherAppKitY() {
    // Quartz y is negative above the primary display's top edge.
    let flipped = Geometry.flipToAppKit(CGRect(x: 0, y: -300, width: 100, height: 20),
                                        primaryFrameMaxY: 900)
    #expect(flipped.origin.y == 1180)
}

@Test func aRectOnADisplayBelowThePrimaryFlipsToANegativeAppKitY() {
    let flipped = Geometry.flipToAppKit(CGRect(x: 0, y: 1000, width: 100, height: 20),
                                        primaryFrameMaxY: 900)
    #expect(flipped.origin.y == -120)
}

@Test func theFlipIsItsOwnInverse() {
    let original = CGRect(x: 12, y: 345, width: 67, height: 8)
    let there = Geometry.flipToAppKit(original, primaryFrameMaxY: 900)
    let back = Geometry.flipToAppKit(there, primaryFrameMaxY: 900)
    #expect(back == original)
}

@Test func aCollapsedCaretIsAUsableAnchor() {
    // Zero WIDTH with a real height is Compose mode's caret and a perfectly
    // good anchor; zero height is not a rectangle at all.
    #expect(Geometry.looksUsable(CGRect(x: 10, y: 10, width: 0, height: 16)))
    #expect(!Geometry.looksUsable(CGRect(x: 10, y: 10, width: 100, height: 0)))
}

@Test func absurdOrNonFiniteRectsAreRejected() {
    #expect(!Geometry.looksUsable(CGRect(x: CGFloat.infinity, y: 0, width: 10, height: 10)))
    #expect(!Geometry.looksUsable(CGRect(x: 0, y: CGFloat.nan, width: 10, height: 10)))
    #expect(!Geometry.looksUsable(CGRect(x: 0, y: 0, width: 99999, height: 10)))
    #expect(!Geometry.looksUsable(CGRect(x: 0, y: 0, width: 10, height: -5)))
}

@Test func theWindowCentreIsAPointNotARectangle() {
    let centre = Geometry.centrePoint(of: CGRect(x: 0, y: 0, width: 400, height: 200))
    #expect(centre == CGRect(x: 200, y: 100, width: 1, height: 1))
}

// MARK: - Which rectangles have a usable trailing edge (owner report, M1)

/// `Placement.spark` anchors at `anchor.maxX`, so a rectangle's trailing edge
/// has to be where the text stops. A selection spanning several lines answers a
/// **union** covering all of them, whose right-hand edge is the text column's.
@Test func aUnionRectangleOverSeveralLinesIsNotASingleRunOfText() {
    // A long single line is fine however wide it is: its trailing edge is the
    // end of the text.
    #expect(Geometry.isSingleLine(CGRect(x: 0, y: 0, width: 900, height: 17)))
    #expect(Geometry.isSingleLine(CGRect(x: 0, y: 0, width: 40, height: 30)))
    // Two lines of ordinary text, and a whole message group.
    #expect(!Geometry.isSingleLine(CGRect(x: 0, y: 0, width: 900, height: 34)))
    #expect(!Geometry.isSingleLine(CGRect(x: 0, y: 0, width: 900, height: 600)))
}

/// An element frame has to pass both tests. The width ratio alone was not
/// enough for the app that prompted it: Slack's message column is about 79 % of
/// a 1440 pt window once the sidebar is taken off, so a full-width row passed a
/// 0.9 ratio and the spark still landed at the right-hand edge.
@Test func anElementFrameFailsTheTextRunTestOnEitherHeightOrWidth() {
    let window = CGRect(x: 0, y: 0, width: 1440, height: 900)
    // 79 % of the window and 600 pt tall: passes the ratio, fails on height.
    #expect(!Geometry.looksLikeTextRun(CGRect(x: 250, y: 0, width: 1140, height: 600),
                                       inWindow: window))
    // One line in the same column is a perfectly good rectangle.
    #expect(Geometry.looksLikeTextRun(CGRect(x: 250, y: 0, width: 1140, height: 18),
                                      inWindow: window))
    // A single line as wide as the window is still a container edge.
    #expect(!Geometry.looksLikeTextRun(CGRect(x: 0, y: 0, width: 1400, height: 18),
                                       inWindow: window))
    // With no window to compare against, only the line test applies.
    #expect(Geometry.looksLikeTextRun(CGRect(x: 0, y: 0, width: 1400, height: 18), inWindow: nil))
    #expect(!Geometry.looksLikeTextRun(CGRect(x: 0, y: 0, width: 100, height: 400), inWindow: nil))
}

// MARK: - Does the pointer corroborate a single-line rectangle's trailing edge?

/// Round one gated the trailing-edge anchor on `isSingleLine`. A full-line
/// selection in Notes is single-line and still mostly empty, so the gate passed
/// and the spark still went to the column's right-hand edge (owner report, M1
/// round 2). The pointer is the free evidence that tells the two apart — but
/// only when it is a **drag's** endpoint, which is what `evidence` states.
@Test func aPointerAtTheTrailingEdgeCorroboratesIt() {
    let rect = CGRect(x: 60, y: 860, width: 700, height: 20)
    // The end of an ordinary drag: on the line, at the end of the selection.
    #expect(Geometry.trailingEdge(of: rect, pointer: CGPoint(x: 755, y: 870),
                                  evidence: .selectionEndpoint) == .corroborated)
    // Past the trailing edge counts too — a drag that ran on into empty space
    // ended there because the user took it there.
    #expect(Geometry.trailingEdge(of: rect, pointer: CGPoint(x: 800, y: 870),
                                  evidence: .selectionEndpoint) == .corroborated)
}

@Test func aPointerWellInsideTheRectangleLeavesTheTrailingEdgeUnaccountedFor() {
    let rect = CGRect(x: 60, y: 860, width: 700, height: 20)
    // The triple click: the gesture ended on the text, 500 pt short of the edge.
    #expect(Geometry.trailingEdge(of: rect, pointer: CGPoint(x: 150, y: 870),
                                  evidence: .selectionEndpoint) == .short)
}

/// **The owner's gesture, in one test.** Clicking past the end of a short line
/// to select it is an ordinary way to use Notes, and it puts the pointer in the
/// blank tail of the column — inside the 30 pt tolerance of a trailing edge
/// that is 500 pt past the last word. Round one's rule called that
/// `.corroborated` and returned the untrimmed rectangle before the glyph probe
/// was ever reached. A click point proves nothing about an edge, whatever its x.
@Test func aClickPointNeverCorroboratesATrailingEdgeHoweverCloseItSits() {
    let rect = CGRect(x: 60, y: 860, width: 700, height: 20)
    for x in [720.0, 730.0, 731.0, 745.0, 759.0, 800.0] {
        #expect(Geometry.trailingEdge(of: rect, pointer: CGPoint(x: x, y: 870),
                                      evidence: .insideTheSelection) == .short, "x=\(x)")
    }
    // `.short` and not `.unrelated`: the pointer is still on this line and is
    // still the honest fallback once the probe has had its turn.
    #expect(Geometry.trailingEdge(of: rect, pointer: CGPoint(x: 745, y: 960),
                                  evidence: .insideTheSelection) == .unrelated)
}

@Test func aPointerThatIsNotOnTheRectangleDescribesSomethingElse() {
    let rect = CGRect(x: 60, y: 860, width: 700, height: 20)
    // No gesture at all: the hotkey, or ⇧+arrow.
    #expect(Geometry.trailingEdge(of: rect, pointer: nil,
                                  evidence: .selectionEndpoint) == .unrelated)
    // Two lines above, and far to the leading side.
    #expect(Geometry.trailingEdge(of: rect, pointer: CGPoint(x: 150, y: 960),
                                  evidence: .selectionEndpoint) == .unrelated)
    #expect(Geometry.trailingEdge(of: rect, pointer: CGPoint(x: -400, y: 870),
                                  evidence: .selectionEndpoint) == .unrelated)
    // A non-finite pointer is not a pointer.
    #expect(Geometry.trailingEdge(of: rect, pointer: CGPoint(x: CGFloat.nan, y: 870),
                                  evidence: .selectionEndpoint) == .unrelated)
}

/// The tolerance scales with the line so it means the same thing in body text
/// and in a heading, and it has a floor so a small line does not make it
/// meaninglessly tight. A drag lands within half a character of the boundary it
/// selects to; a word-granularity drag can leave the pointer a word behind.
@Test func theTrailingToleranceScalesWithTheLineAndHasAFloor() {
    #expect(Geometry.trailingTolerance(for: CGRect(x: 0, y: 0, width: 200, height: 16)) == 24)
    #expect(Geometry.trailingTolerance(for: CGRect(x: 0, y: 0, width: 200, height: 28)) == 42)
    let heading = CGRect(x: 0, y: 0, width: 600, height: 28)
    // 30 pt short of the edge is within a 42 pt tolerance on a 28 pt line and
    // outside the 24 pt floor a 16 pt line would get.
    #expect(Geometry.trailingEdge(of: heading, pointer: CGPoint(x: 570, y: 14),
                                  evidence: .selectionEndpoint) == .corroborated)
}

// MARK: - Trimming a rectangle to where its glyphs stop

@Test func aMeasuredGlyphEndTrimsTheRectangleToIt() {
    let rect = CGRect(x: 60, y: 860, width: 700, height: 20)
    #expect(Geometry.trimmedToGlyphEnd(rect, glyphEndX: 260)
        == CGRect(x: 60, y: 860, width: 200, height: 20))
}

/// A probe that answers "the text reaches the edge" is an **answer**, not a
/// failure: the caller must keep the rectangle rather than fall back to the
/// pointer, so the trim returns the rectangle unchanged instead of nil.
@Test func aGlyphEndAtOrPastTheEdgeKeepsTheRectangle() {
    let rect = CGRect(x: 60, y: 860, width: 700, height: 20)
    #expect(Geometry.trimmedToGlyphEnd(rect, glyphEndX: 760) == rect)
    #expect(Geometry.trimmedToGlyphEnd(rect, glyphEndX: 900) == rect)
}

/// Nonsense is refused rather than trimmed to nothing: a zero- or
/// negative-width anchor would put the spark at the leading edge of the
/// selection, which is the opposite of the fix.
@Test func aGlyphEndAtOrBeforeTheLeadingEdgeIsRefused() {
    let rect = CGRect(x: 60, y: 860, width: 700, height: 20)
    #expect(Geometry.trimmedToGlyphEnd(rect, glyphEndX: 60) == nil)
    #expect(Geometry.trimmedToGlyphEnd(rect, glyphEndX: 10) == nil)
    #expect(Geometry.trimmedToGlyphEnd(rect, glyphEndX: .nan) == nil)
}

/// The guard on the probe. An app that answers the bounds of a trailing line
/// break with the next line's rectangle, or with the extra line fragment below
/// the text, must not trim the anchor onto a line the user did not select.
@Test func aProbeOnAnotherLineIsNotAMeasurementOfThisOne() {
    let rect = CGRect(x: 60, y: 860, width: 700, height: 20)
    #expect(Geometry.isOnSameLine(CGRect(x: 60, y: 862, width: 200, height: 16), as: rect))
    #expect(!Geometry.isOnSameLine(CGRect(x: 60, y: 840, width: 200, height: 16), as: rect))
    #expect(!Geometry.isOnSameLine(CGRect(x: 60, y: 890, width: 200, height: 16), as: rect))
}

@Test func theBottomLeadingCornerIsAPointInsideTheSelection() {
    // AppKit y grows upward, so minY is the bottom.
    let corner = Geometry.bottomLeadingPoint(of: CGRect(x: 10, y: 20, width: 300, height: 60))
    #expect(corner == CGRect(x: 10, y: 20, width: 1, height: 1))
}

// MARK: - Frontmost resolution (APP-COMPAT §8, 2026-09-19)

@Test func theFrontmostAppIsResolvedThroughTheAccessibilityAPIFirst() async {
    let ax = FakeAXClient()
    let workspace = FakeWorkspace(frontmost: RunningApp(pid: 1, bundleID: "com.stale.app", name: "Stale"))
    let front = FakeElement(role: "AXApplication")
    ax.apps[7] = front
    let systemWide = FakeElement(role: "AXSystemWide")
    systemWide.values[AXAttribute.focusedApplication] = .element(front.handle)
    ax.systemWideElement = systemWide

    let resolved = await FrontmostResolver(ax: ax, workspace: workspace).resolvePID()

    #expect(resolved?.pid == 7)
    #expect(resolved?.route == .focusedApplication)
}

@Test func theFocusedElementAnswersWhereTheFocusedApplicationDoesNot() async {
    // Measured on macOS 15.7.7: AXFocusedApplication returned nothing at all,
    // so a single-route implementation degraded silently to no answer.
    let ax = FakeAXClient()
    let workspace = FakeWorkspace(frontmost: RunningApp(pid: 1, bundleID: "com.stale.app", name: "Stale"))
    let front = FakeElement(role: "AXTextArea")
    ax.apps[9] = front
    let systemWide = FakeElement(role: "AXSystemWide")
    systemWide.values[AXAttribute.focusedUIElement] = .element(front.handle)
    ax.systemWideElement = systemWide

    let resolved = await FrontmostResolver(ax: ax, workspace: workspace).resolvePID()

    #expect(resolved?.pid == 9)
    #expect(resolved?.route == .focusedUIElement)
}

@Test func theWorkspaceIsTheLastResortAndSaysSo() async {
    let ax = FakeAXClient()
    let workspace = FakeWorkspace(frontmost: RunningApp(pid: 3, bundleID: "com.example", name: "Example"))

    let resolved = await FrontmostResolver(ax: ax, workspace: workspace).resolvePID()

    #expect(resolved?.pid == 3)
    #expect(resolved?.route == .workspace)
}

@Test func noRouteAnsweringIsReportedAsUnknownNotAsUnchanged() async {
    let resolver = FrontmostResolver(ax: FakeAXClient(), workspace: FakeWorkspace())
    let resolved = await resolver.resolvePID()
    #expect(resolved == nil)
}

/// Glint's own pid is excluded on **every** route, and that exclusion is a
/// property of the resolver rather than an argument its callers remember.
///
/// Route 2 asks which element has keyboard focus, which is Glint's own popover
/// while it is key and for a moment after it is ordered out. A `SelectionTarget`
/// built around that pid is refused as `.ownWindow` and the spark never appears,
/// in silence — and the hotkey shipped exactly that defect, because
/// `Coordinator.beginFromHotkey` called the lookup without the opt-in argument
/// this test used to pass by hand. The argument is gone; these assert the
/// behaviour it used to buy.
@Test func theFocusedElementRouteNeverAnswersWithGlint() async {
    let ax = FakeAXClient()
    let workspace = FakeWorkspace(frontmost: RunningApp(pid: 42,
                                                        bundleID: "com.tinyspeck.slackmacgap",
                                                        name: "Slack"))
    let ownHandle = ax.application(pid: workspace.ownPID())
    guard let ownElement = FakeAXClient.element(ownHandle) else {
        Issue.record("the fake did not hand back an element")
        return
    }
    let systemWide = FakeElement(role: "AXSystemWide")
    systemWide.values[AXAttribute.focusedUIElement] = .element(ownElement.handle)
    ax.systemWideElement = systemWide

    // Asked plainly — the way every caller asks — it names the source app, not
    // the process whose window merely holds the keyboard.
    let answer = await FrontmostResolver(ax: ax, workspace: workspace).resolve()
    #expect(answer?.app.pid == 42)
    #expect(answer?.app.bundleIdentifier == "com.tinyspeck.slackmacgap")
    #expect(answer?.route == .workspace)
}

@Test func theFocusedApplicationRouteNeverAnswersWithGlintEither() async {
    // Route 1 is the one that measured empty on macOS 15.7.7, but it is tried
    // first, so it is the one that would answer on any machine where it works.
    let ax = FakeAXClient()
    let workspace = FakeWorkspace(frontmost: RunningApp(pid: 42, bundleID: "com.apple.Notes", name: "Notes"))
    let ownHandle = ax.application(pid: workspace.ownPID())
    guard let ownElement = FakeAXClient.element(ownHandle) else {
        Issue.record("the fake did not hand back an element")
        return
    }
    let systemWide = FakeElement(role: "AXSystemWide")
    systemWide.values[AXAttribute.focusedApplication] = .element(ownElement.handle)
    ax.systemWideElement = systemWide

    let answer = await FrontmostResolver(ax: ax, workspace: workspace).resolve()
    #expect(answer?.app.pid == 42)
    #expect(answer?.route == .workspace)
}

@Test func whenEveryRouteAnswersGlintTheLookupAnswersNothingRatherThanGlint() async {
    // The last route is `NSWorkspace`, and Glint is `LSUIElement` with a
    // non-activating panel, so it should never be the frontmost *application*.
    // If it somehow is, "unknown" is the safe answer: a target carrying Glint's
    // own pid is the input that makes every downstream guard refuse in silence.
    let ax = FakeAXClient()
    let workspace = FakeWorkspace()
    workspace.frontmost = RunningApp(pid: workspace.ownPID(), bundleID: "com.iskareth.glint", name: "Glint")
    let answer = await FrontmostResolver(ax: ax, workspace: workspace).resolve()
    #expect(answer == nil)
}

// MARK: - Which screen the flip is taken against

/// DESIGN §8.1's flip is `NSScreen.screens[0].frame.maxY` — the **primary**
/// display's **full** frame — and nothing pinned it. Every other test in this
/// file injects the number by hand, which is right for the arithmetic and
/// leaves the one line that supplies it untested.
///
/// The three substitutions §8.1 names by name all compile and all pass the rest
/// of the suite:
///
///   · `NSScreen.main?.frame.maxY` — the screen with the **key window**, which
///     once Glint's own popover takes key is *Glint's* screen, not the source
///     app's;
///   · `screens.first?.visibleFrame.maxY` — short by the menu bar, so every
///     spark on the primary display sits ~25 pt low;
///   · an anchor-screen lookup, which is right for placement and wrong here,
///     because Quartz's origin is the primary display's corner whatever screen
///     the rectangle is on.
///
/// Each puts the spark on the wrong display or at the wrong height, and each is
/// invisible on a single-display machine. So this asserts the identity
/// directly, and then asserts the differences it would have to survive — which
/// only bite on a second display, and are skipped rather than faked when there
/// is only one.
@MainActor
@Test func theFlipIsTakenAgainstThePrimaryDisplaysFullFrame() throws {
    let screens = NSScreen.screens
    try #require(!screens.isEmpty, "no displays attached — this test needs a window server")
    let measured = SystemScreenGeometry().primaryFrameMaxY()

    #expect(measured == screens[0].frame.maxY)

    // `visibleFrame` is short by the menu bar on the primary display. When they
    // differ, the flip must follow `frame`.
    if screens[0].visibleFrame.maxY != screens[0].frame.maxY {
        #expect(measured != screens[0].visibleFrame.maxY,
                "the flip is taken against visibleFrame — every spark sits a menu bar too low")
    }

    // `NSScreen.main` is the key window's screen. On a second display it is
    // routinely not the primary one, and Glint's own popover takes key.
    if let main = NSScreen.main, main.frame.maxY != screens[0].frame.maxY {
        #expect(measured != main.frame.maxY,
                "the flip follows the key window's screen — it will move with Glint's own panel")
    }
}
