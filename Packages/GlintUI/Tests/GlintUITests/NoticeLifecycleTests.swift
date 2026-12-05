//  NoticeLifecycleTests.swift — when a notice goes (DESIGN §3, §9.4).

import Testing
@testable import GlintUI

private let paste = NoticeKind.pasteUnchecked(appName: "Code")
private let secure = NoticeKind.secureInput(appName: "Terminal")

@Test func aNoticeStartsItsTimerWhenShownAndGoesWhenItFires() {
    var life = NoticeLifecycle()
    #expect(life.handle(.shown(secure)) == .startTimer)
    #expect(life.handle(.timerFired) == .dismiss)
    #expect(!life.isShowing)
}

@Test func thePasteNoticeHoldsWhileHoveredAndRestartsWhenThePointerLeaves() {
    var life = NoticeLifecycle()
    _ = life.handle(.shown(paste))
    #expect(life.handle(.hoverBegan) == .cancelTimer)
    // A timer that fired anyway — scheduled before the hover — does nothing.
    #expect(life.handle(.timerFired) == .nothing)
    #expect(life.isShowing)
    #expect(life.handle(.hoverEnded) == .startTimer)
    #expect(life.handle(.timerFired) == .dismiss)
}

@Test func aNoticeWithNothingToExplainIgnoresTheHover() {
    var life = NoticeLifecycle()
    _ = life.handle(.shown(secure))
    #expect(life.handle(.hoverBegan) == .nothing)
    #expect(life.handle(.timerFired) == .dismiss)
}

/// The reviewer's case: the pointer is already on the notice when it appears
/// (it lands just below the spark the user clicked), so the hold starts at once
/// — and the user carries on in the app. ⌘Z, typing, ⌘-Tab, a click: each is
/// attention moving away (DESIGN §3), hovered or not.
@Test func activityElsewhereEndsEvenAHeldNotice() {
    var life = NoticeLifecycle()
    _ = life.handle(.shown(paste))
    _ = life.handle(.hoverBegan)
    #expect(life.handle(.activityElsewhere) == .dismiss)
    #expect(!life.isShowing)
}

/// The reviewer's other case: a hover exit delivered as the window is ordered
/// out must not start a timer that later ends an unrelated session.
@Test func aHoverExitAfterTheNoticeHasGoneDoesNothing() {
    var life = NoticeLifecycle()
    _ = life.handle(.shown(paste))
    _ = life.handle(.hoverBegan)
    life.end()   // the hotkey was pressed, say
    #expect(life.handle(.hoverEnded) == .nothing)
    #expect(life.handle(.timerFired) == .nothing)
    #expect(life.handle(.activityElsewhere) == .nothing)
}

@Test func aNewNoticeForgetsTheOldOnesHover() {
    var life = NoticeLifecycle()
    _ = life.handle(.shown(paste))
    _ = life.handle(.hoverBegan)
    _ = life.handle(.shown(secure))
    #expect(life.handle(.timerFired) == .dismiss, "a hover on the previous notice held the next one")
}
