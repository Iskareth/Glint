//  HotkeyCheckTests.swift — when the hot key's check may probe Carbon, and
//  when it keeps the last verdict (M6a; the review's finding 9).

import Testing
@testable import GlintAccess

/// Nothing holds the hot keys off on purpose: the check probes.
@Test func withNothingInTheWayTheCheckProbes() {
    #expect(HotkeyCheck.skip(menuIsTracking: false, recorderMayBeActive: false, recordingEnded: false) == nil)
    #expect(HotkeyCheck.skip(menuIsTracking: false, recorderMayBeActive: false, recordingEnded: true) == nil)
}

/// A menu tracking turns every hot key off until it closes, whatever else
/// is true: a probe then answers `.free` truthfully and uselessly, and a
/// repair would fight the library — even straight after a recording.
@Test func aTrackingMenuAlwaysSkips() {
    for recorder in [false, true] {
        for ended in [false, true] {
            #expect(HotkeyCheck.skip(menuIsTracking: true, recorderMayBeActive: recorder, recordingEnded: ended)
                == .menuTracking)
        }
    }
}

/// The recorder's window being key means a recording may hold the hot keys
/// off, so the check skips — unless the caller knows the recording just
/// ended: the recorder's own commit gave the hot keys back before it told
/// the section, and the window being key says nothing more. Skipped there,
/// General kept `Glint isn't receiving this shortcut` under the chord
/// Carbon had just taken, with the menu's dot, until the window lost focus.
@Test func aRecordingThatEndedIsCheckedAtOnce() {
    #expect(HotkeyCheck.skip(menuIsTracking: false, recorderMayBeActive: true, recordingEnded: false)
        == .recorderMayBeActive)
    #expect(HotkeyCheck.skip(menuIsTracking: false, recorderMayBeActive: true, recordingEnded: true) == nil,
            "a chord just recorded is not checked while the window stays key")
}

/// What the log line names.
@Test func eachSkipSaysWhy() {
    #expect(HotkeyCheck.Skip.menuTracking.cause == "a menu is tracking")
    #expect(HotkeyCheck.Skip.recorderMayBeActive.cause == "the recorder may be active")
}
