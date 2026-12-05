//  UpdatesStateTests.swift — what About and the menu bar say about updates
//  (M7; DESIGN §9.5).

import GlintCore
import Testing
@testable import GlintUI

@Test func theCopyIsVerbatim() {
    typealias U = Copy.Updates
    #expect(U.checkForUpdates == "Check for updates…")
    #expect(U.updateAvailable("1.0.1") == "Update available — Glint 1.0.1…")
    #expect(U.updateAvailable(nil) == "Update available…")
    #expect(U.offerAutomaticChecks == "Check for updates automatically…")
    #expect(U.notSetUp == "Updates aren't set up in this build.")
    #expect(U.couldNotStart == "Glint couldn't start checking for updates.")
    #expect(U.showAnnouncement == "Show…")
    #expect(U.dismissAnnouncement == "Dismiss")
    #expect(U.automaticChecks == "Check for updates automatically")
    #expect(U.automaticChecksOn
        == "Once a day Glint asks GitHub whether there's a new version. Nothing installs until you agree.")
    #expect(U.automaticChecksOff == "Glint checks only when you ask. Nothing installs until you agree.")
    #expect(U.available("1.0.1") == "Glint 1.0.1 is available.")
    #expect(U.available(nil) == "A new version of Glint is available.")
    #expect(U.announcementsTitle == "Announcements")
    #expect(U.dismissLabel("Terms") == "Dismiss Terms")
}

/// A menu item that opens a window ends in an ellipsis; one that acts in
/// place does not (DESIGN §9.5). About's switch is not a menu item.
@Test func theEllipsisRule() {
    typealias U = Copy.Updates
    for opensAWindow in [U.checkForUpdates, U.updateAvailable("1.0.1"), U.updateAvailable(nil),
                         U.offerAutomaticChecks, U.showAnnouncement]
    {
        #expect(opensAWindow.hasSuffix("…"), "\(opensAWindow) opens a window")
    }
    for actsInPlace in [U.dismissAnnouncement, U.automaticChecks] {
        #expect(!actsInPlace.hasSuffix("…"), "\(actsInPlace) acts in place")
    }
}

@MainActor
@Test func aboutSaysWhatTheUpdaterIsDoing() {
    let state = UpdatesState()
    #expect(state.aboutDetail == "Updates aren't set up in this build.")
    #expect(!state.mayCheck)
    #expect(!state.offersSwitch, "a switch with no updater behind it")
    state.availability = .couldNotStart
    #expect(state.aboutDetail == "Glint couldn't start checking for updates.")
    #expect(!state.mayCheck)
    #expect(!state.offersSwitch, "a switch for an updater that did not start")
    state.availability = .ready
    #expect(state.offersSwitch)
    #expect(state.aboutDetail == Copy.Updates.automaticChecksOff)
    #expect(!state.mayCheck, "checkable before Sparkle said so")
    state.canCheck = true
    #expect(state.mayCheck)
    state.automaticChecks = true
    #expect(state.aboutDetail == Copy.Updates.automaticChecksOn)
    state.found = FoundUpdate(rawVersion: "1.0.1")
    #expect(state.aboutDetail == "Glint 1.0.1 is available.")
}

@MainActor
@Test func theFactsAreTheStatesAndTheFirstAnnouncement() {
    let state = UpdatesState()
    state.availability = .ready
    state.canCheck = true
    state.offerTaken = true
    state.announcements = [announcement("a"), announcement("b")]
    #expect(state.facts == UpdateFacts(availability: .ready, canCheck: true, automaticChecks: false, found: nil,
                                       offerTaken: true, announcement: announcement("a")))
    state.announcements = []
    #expect(state.facts.announcement == nil)
}

/// A version is shown only when it reads as one.
@Test func aFoundVersionIsCleaned() {
    #expect(FoundUpdate(rawVersion: "1.0.1").version == "1.0.1")
    #expect(FoundUpdate(rawVersion: " 2.0 (beta) ").version == "2.0 (beta)")
    #expect(FoundUpdate(rawVersion: "1.0.1-rc.2+3").version == "1.0.1-rc.2+3")
    for unreadable in ["", "   ", "1.0\u{202E}1", "1.0\n2", "Glint 1.0 is out — <b>now</b>",
                       String(repeating: "1", count: FoundUpdate.maxVersionLength + 1), "１.０"]
    {
        #expect(FoundUpdate(rawVersion: unreadable).version == nil, "showed \(unreadable)")
    }
    #expect(FoundUpdate(rawVersion: nil).version == nil)
    #expect(FoundUpdate(rawVersion: String(repeating: "1", count: FoundUpdate.maxVersionLength)).version != nil)
}

@Test func aMenuTitleIsCutAtAWord() {
    #expect(MenuTitle.capped("Short title") == "Short title")
    let exact = String(repeating: "a", count: MenuTitle.limit)
    #expect(MenuTitle.capped(exact) == exact)
    let long = "A provider changed its terms and Glint wants you to read about it today"
    let capped = MenuTitle.capped(long)
    #expect(capped == "A provider changed its terms and Glint wants…")
    #expect(capped.count <= MenuTitle.limit)
    let unbroken = String(repeating: "x", count: 60)
    #expect(MenuTitle.capped(unbroken) == String(repeating: "x", count: MenuTitle.limit - 1) + "…")
    #expect(MenuTitle.capped(unbroken).count == MenuTitle.limit)
}
