//  PracticeSessionTests.swift — when Glint launches and signals the practice
//  helper (M6a lane O, D29; CLAUDE.md pattern 5).
//
//  `NSWorkspace.openApplication` answers on its own time, after the window
//  may have gone, and the helper can quit by itself — after which its pid may
//  be another process's. The two interleavings that matter are reproduced
//  here: a close while the launch is under way, and a close after the helper
//  quit by itself.

import Testing
@testable import GlintUI

@Test func openLaunchesAndCloseEndsWhatRuns() {
    var session = PracticeSession()
    #expect(session.handle(.open) == [.launch])
    #expect(session.state == .launching)
    #expect(session.handle(.launched(pid: 501)) == [])
    #expect(session.state == .running(pid: 501))
    #expect(session.handle(.open) == [.bringForward(pid: 501)], "a second click brings the email forward")
    #expect(session.handle(.close) == [.signal(pid: 501)])
    #expect(session.state == .ending(pid: 501))
    #expect(session.handle(.close) == [], "one signal per end")
    #expect(session.handle(.terminated(companionOnTryIt: true)) == [])
    #expect(session.state == .idle)
}

/// The window closes while the launch is under way; its completion arrives
/// afterwards, and the helper it reports is ended the moment it does.
@Test func closeWhileLaunchingEndsTheHelperWhenItArrives() {
    var session = PracticeSession()
    #expect(session.handle(.open) == [.launch])
    #expect(session.handle(.close) == [], "nothing to signal yet")
    #expect(session.state == .launching)
    #expect(session.endWhenLaunched, "the close is kept for the launch's answer")
    #expect(session.handle(.launched(pid: 502)) == [.signal(pid: 502)])
    #expect(session.state == .ending(pid: 502))
    #expect(session.handle(.terminated(companionOnTryIt: true)) == [])
    #expect(session.state == .idle)

    // Opened again before the launch answered: the close is taken back.
    var reopened = PracticeSession()
    _ = reopened.handle(.open)
    _ = reopened.handle(.close)
    #expect(reopened.handle(.open) == [], "still on its way")
    #expect(reopened.handle(.launched(pid: 503)) == [])
    #expect(reopened.state == .running(pid: 503))
}

/// The helper quit by itself — its window closed — and then the step was
/// left: its pid is not signalled, nor ever after.
@Test func aHelperThatQuitByItselfIsNeverSignalled() {
    var session = PracticeSession()
    _ = session.handle(.open)
    _ = session.handle(.launched(pid: 504))
    #expect(session.handle(.terminated(companionOnTryIt: false)) == [])
    #expect(session.state == .gone(pid: 504))
    #expect(session.handle(.close) == [])
    #expect(session.handle(.close) == [])
    // A completion that arrives for nothing the session waits on is ignored.
    #expect(session.handle(.launched(pid: 505)) == [])
    #expect(session.state == .gone(pid: 504))
    // A new click launches a new one.
    #expect(session.handle(.open) == [.launch])
}

/// Nothing is signalled from idle, a failed launch leaves nothing to end, and
/// a helper that died while launching is not signalled when it arrives.
@Test func noSignalWithoutAHelperGlintLaunched() {
    var idle = PracticeSession()
    #expect(idle.handle(.close) == [])
    #expect(idle.handle(.terminated(companionOnTryIt: true)) == [])

    var failed = PracticeSession()
    _ = failed.handle(.open)
    _ = failed.handle(.close)
    #expect(failed.handle(.launchFailed) == [])
    #expect(failed.state == .idle)
    #expect(failed.handle(.close) == [])

    var died = PracticeSession()
    _ = died.handle(.open)
    _ = died.handle(.close)
    #expect(died.handle(.terminated(companionOnTryIt: true)) == [])
    #expect(died.handle(.launched(pid: 506)) == [], "it is gone; its pid is not Glint's to signal")
}

// MARK: - The window comes back (DESIGN decision 245)

/// The owner's first live run: he closed the practice email, macOS brought
/// another app forward, and onboarding — behind it, with no Dock icon and no ⌘⇥
/// entry — was gone as far as he could tell. A helper that ends from `running`
/// with the window on Try it brings the window forward and makes it key.
@Test func theUserEndingTheEmailBringsTheWindowForward() {
    var session = PracticeSession()
    _ = session.handle(.open)
    _ = session.handle(.launched(pid: 510))
    let first = PracticeSession.forwardCheckDelays[0]
    #expect(session.handle(.terminated(companionOnTryIt: true)) == [.bringCompanionForward, .checkForward(after: first)])
    #expect(session.state == .gone(pid: 510))
}

/// Not when Glint ended it: `Back`, `Continue` and the window's own close end
/// the helper with a signal, and the user is already going somewhere else.
/// True is what the window would say a moment before the route changes.
@Test func glintEndingTheEmailBringsNothingForward() {
    var session = PracticeSession()
    _ = session.handle(.open)
    _ = session.handle(.launched(pid: 511))
    #expect(session.handle(.close) == [.signal(pid: 511)])
    #expect(session.handle(.terminated(companionOnTryIt: true)) == [])
    #expect(session.state == .idle)
    #expect(session.forwardChecksLeft == 0)

    // The window closed while the launch was still under way: Glint ended it.
    var whileLaunching = PracticeSession()
    _ = whileLaunching.handle(.open)
    _ = whileLaunching.handle(.close)
    #expect(whileLaunching.handle(.launched(pid: 512)) == [.signal(pid: 512)])
    #expect(whileLaunching.handle(.terminated(companionOnTryIt: true)) == [])
}

/// Not with the window closed or on another step: the rule is told, and does
/// not infer it from the state. Glint must not open a window nobody asked for.
@Test func anEndAwayFromTryItBringsNothingForward() {
    var session = PracticeSession()
    _ = session.handle(.open)
    _ = session.handle(.launched(pid: 513))
    #expect(session.handle(.terminated(companionOnTryIt: false)) == [])
    #expect(session.state == .gone(pid: 513), "the helper's end is still heard")
    #expect(session.forwardChecksLeft == 0)
}

/// Not for a process it never held as running: nothing was on screen for the
/// user to end, and a second notice is not a second end.
@Test func onlyARunningHelpersEndBringsTheWindowForward() {
    var idle = PracticeSession()
    #expect(idle.handle(.terminated(companionOnTryIt: true)) == [])

    var launching = PracticeSession()
    _ = launching.handle(.open)
    #expect(launching.handle(.terminated(companionOnTryIt: true)) == [])

    var twice = PracticeSession()
    _ = twice.handle(.open)
    _ = twice.handle(.launched(pid: 514))
    _ = twice.handle(.terminated(companionOnTryIt: false))
    #expect(twice.handle(.terminated(companionOnTryIt: true)) == [])
}

/// A session with the email just ended and the first bring-forward done.
private func justEnded() -> PracticeSession {
    var session = PracticeSession()
    _ = session.handle(.open)
    _ = session.handle(.launched(pid: 520))
    _ = session.handle(.terminated(companionOnTryIt: true))
    return session
}

/// macOS activates the next app at about the same moment, and either may land
/// last. So the window is checked twice more, and brought forward again only
/// when Glint has lost the front — then the checks stop for good, and a late
/// one does nothing.
@Test func theWindowIsCheckedAgainTwiceAndOnlyBroughtForwardIfItLostTheFront() {
    let delays = PracticeSession.forwardCheckDelays
    #expect(delays.count == 2)

    var lost = justEnded()
    #expect(lost.handle(.forwardCheck(companionOnTryIt: true, companionIsFront: false))
        == [.bringCompanionForward, .checkForward(after: delays[1])])
    #expect(lost.handle(.forwardCheck(companionOnTryIt: true, companionIsFront: false)) == [.bringCompanionForward])
    #expect(lost.forwardChecksLeft == 0)
    #expect(lost.handle(.forwardCheck(companionOnTryIt: true, companionIsFront: false)) == [], "there is no third")

    var kept = justEnded()
    #expect(kept.handle(.forwardCheck(companionOnTryIt: true, companionIsFront: true)) == [.checkForward(after: delays[1])],
            "in front now is no promise: the other app may land next")
    #expect(kept.handle(.forwardCheck(companionOnTryIt: true, companionIsFront: false)) == [.bringCompanionForward])

    var never = PracticeSession()
    #expect(never.handle(.forwardCheck(companionOnTryIt: true, companionIsFront: false)) == [],
            "a check with no end behind it brings nothing forward")
}

/// The user moved on before a check came due: opened the email again — Glint
/// must never activate while they work in it — left the step, or closed the
/// window. The check then does nothing, whatever it is told.
@Test func aCheckAfterTheUserMovedOnBringsNothingForward() {
    var reopened = justEnded()
    #expect(reopened.handle(.open) == [.launch])
    #expect(reopened.forwardChecksLeft == 0)
    #expect(reopened.handle(.forwardCheck(companionOnTryIt: true, companionIsFront: false)) == [])
    #expect(reopened.handle(.launched(pid: 521)) == [])
    #expect(reopened.handle(.forwardCheck(companionOnTryIt: true, companionIsFront: false)) == [])

    var left = justEnded()
    #expect(left.handle(.close) == [])
    #expect(left.handle(.forwardCheck(companionOnTryIt: true, companionIsFront: false)) == [])

    // The route changed and the close has not reached the session yet.
    var away = justEnded()
    #expect(away.handle(.forwardCheck(companionOnTryIt: false, companionIsFront: false)) == [])
    #expect(away.forwardChecksLeft == 0)
    #expect(away.handle(.forwardCheck(companionOnTryIt: true, companionIsFront: false)) == [], "and it stays stopped")
}

/// Nothing here runs while the helper does: no effect brings the window
/// forward from any event with the email open, so the user working in it is
/// never interrupted.
@Test func nothingBringsTheWindowForwardWhileTheEmailIsOpen() {
    var session = PracticeSession()
    let open: [PracticeSession.Event] = [
        .open, .launched(pid: 530), .open,
        .forwardCheck(companionOnTryIt: true, companionIsFront: false),
    ]
    for event in open {
        #expect(!session.handle(event).contains(.bringCompanionForward), "\(event)")
    }
    #expect(session.state == .running(pid: 530))
}
