//  CaptureScopeTests.swift — Glint's own windows are never in a capture
//  (PLAN §3.11 c4; THREAT-MODEL T18; the M5 review, finding 2).
//
//  The filter leaves Glint out by its process when the system lists Glint
//  among the shareable apps. When it does not — unmeasured, OWNER-CHECKS
//  item 76 asks — only ordering keeps Glint out, and the capture path orders
//  out only the overlay and, on the button path, the popover. The Voices
//  window, the Inspector, the setup and onboarding windows and an alert stay
//  on screen, so with one of them shown the capture is refused rather than
//  taken with it in the image. The rule is the scope's, a value; the system
//  adapter only asks it (rule (c) of `NoImageFilesTests` keeps ungated tests
//  away from the adapter itself).

import CoreGraphics
import Testing
@testable import GlintAccess

private func scope(ownWindowsShown: Bool) -> CaptureScope {
    CaptureScope(displayID: CGDirectDisplayID(1), exclusions: CaptureExclusions(profiles: nil), ownPID: 42,
                 ownWindowsShown: ownWindowsShown)
}

/// Listed, the filter names Glint and every window of it is out, whatever
/// is on screen. Not listed, Glint is out only while no window of its own
/// but those the capture orders out is shown. Mutation: answer "out"
/// whenever Glint is not listed, as the code did.
@Test func glintIsOutByTheFilterOrByOrderingNeverByHope() {
    #expect(scope(ownWindowsShown: true).leavesGlintOut(glintListed: true))
    #expect(scope(ownWindowsShown: false).leavesGlintOut(glintListed: true))
    #expect(scope(ownWindowsShown: false).leavesGlintOut(glintListed: false))
    #expect(!scope(ownWindowsShown: true).leavesGlintOut(glintListed: false),
            "a capture with the companion window on screen and Glint unlisted would take it")
}

/// A scope made as before — by the plan, with nothing said of Glint's other
/// windows — claims none, so a caller that says nothing changes nothing.
@Test func aScopeClaimsNoOtherWindowUnlessTold() {
    let plain = CaptureScope(displayID: CGDirectDisplayID(1), exclusions: CaptureExclusions(profiles: nil), ownPID: 42)
    #expect(!plain.ownWindowsShown)
    #expect(scope(ownWindowsShown: true).ownWindowsShown)
}
