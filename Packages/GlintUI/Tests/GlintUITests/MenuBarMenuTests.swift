//  MenuBarMenuTests.swift — the menu-bar item's rows after M6a (D21), and
//  M7's update and announcement rows.

import GlintCore
import Testing
@testable import GlintUI

private let ready = EngineStatus.ready(Account(email: nil, plan: nil))

private func facts(trusted: Bool = true, status: EngineStatus? = ready,
                   completed: Bool = true) -> MenuBarAttention.Facts
{
    MenuBarAttention.Facts(trusted: trusted, engine: .claude, engineRegistered: true, engineStatus: status,
                           chord: .none, sparkPaused: false, onboardingCompleted: completed)
}

/// An updater that runs, checks on, nothing found: the plain menu.
private let running = UpdateFacts(availability: .ready, canCheck: true, automaticChecks: true)

@Test func theExactRows() {
    #expect(MenuBarMenu.rows(facts: facts(), simulated: false, updates: running)
        == [.openGlint(title: "Open Glint"), .pauseSpark, .engine, .forgetRecentAnswers,
            .checkForUpdates(enabled: true), .quit])
}

@Test func theHeadlineGoesOnTop() throws {
    let rows = MenuBarMenu.rows(facts: facts(trusted: false), simulated: false, updates: running)
    let headline = try #require(MenuBarAttention.headline(facts(trusted: false)))
    #expect(rows == [.headline(headline), .openGlint(title: "Open Glint"), .pauseSpark, .engine,
                     .forgetRecentAnswers, .checkForUpdates(enabled: true), .quit])
}

@Test func simulatedModeKeepsItsRowsBeforeQuit() {
    #expect(MenuBarMenu.rows(facts: facts(), simulated: true, updates: .notSetUp)
        == [.openGlint(title: "Open Glint"), .pauseSpark, .engine, .forgetRecentAnswers,
            .updatesUnavailable("Updates aren't set up in this build."), .simulatedNote, .nextAnswer, .quit])
}

/// Usage, the self-test, Actions, Voices and the Inspector live in Settings
/// now: the menu has no row that could draw them.
@Test func theItemsSettingsTookAreGone() {
    let allowed: Set<String> = ["headline", "announcement", "openGlint", "pauseSpark", "engine",
                                "forgetRecentAnswers", "offerAutomaticChecks", "checkForUpdates",
                                "updateAvailable", "updatesUnavailable", "simulatedNote", "nextAnswer", "quit"]
    for simulated in [false, true] {
        for given in [facts(), facts(trusted: false), facts(status: .notSignedIn, completed: false)] {
            for updates in [running, .notSetUp, UpdateFacts(availability: .ready, announcement: announcement())] {
                for row in MenuBarMenu.rows(facts: given, simulated: simulated, updates: updates) {
                    let name = String(describing: row).prefix { $0 != "(" }
                    #expect(allowed.contains(String(name)), "an unexpected row: \(row)")
                }
            }
        }
    }
}

@Test func forgetRecentAnswersAppearsOnce() {
    for simulated in [false, true] {
        for given in [facts(), facts(trusted: false)] {
            #expect(MenuBarMenu.rows(facts: given, simulated: simulated, updates: running)
                .filter { $0 == .forgetRecentAnswers }.count == 1)
        }
    }
}

@Test func openGlintSaysFinishSettingUpUntilCompleted() {
    #expect(MenuBarMenu.rows(facts: facts(completed: false), simulated: false, updates: running).first
        == .openGlint(title: "Finish setting up…"))
    #expect(MenuBarMenu.rows(facts: facts(completed: true), simulated: false, updates: running).first
        == .openGlint(title: "Open Glint"))
}

// MARK: - M7: updates

/// Exactly one row about updates, in `Check for updates…`'s place, whatever
/// the updater's state.
@Test func oneRowIsAboutUpdates() {
    let updateRows: (MenuBarMenu.Row) -> Bool = {
        switch $0 {
        case .checkForUpdates, .updateAvailable, .updatesUnavailable: true
        default: false
        }
    }
    for updates in [running, .notSetUp, UpdateFacts(availability: .couldNotStart),
                    UpdateFacts(availability: .ready, found: FoundUpdate(rawVersion: "1.0.1"))]
    {
        let rows = MenuBarMenu.rows(facts: facts(), simulated: false, updates: updates)
        #expect(rows.filter(updateRows).count == 1, "\(updates) → \(rows)")
        // After `Forget recent answers`, and the offer when there is one.
        let after = rows.firstIndex(of: .offerAutomaticChecks) ?? rows.firstIndex(of: .forgetRecentAnswers)
        #expect(rows.firstIndex(where: updateRows) == after.map { $0 + 1 })
    }
}

@Test func aBuildWithoutTheUpdaterSaysSo() {
    #expect(MenuBarMenu.rows(facts: facts(), simulated: false, updates: .notSetUp)
        .contains(.updatesUnavailable("Updates aren't set up in this build.")))
    #expect(MenuBarMenu.rows(facts: facts(), simulated: false, updates: UpdateFacts(availability: .couldNotStart))
        .contains(.updatesUnavailable("Glint couldn't start checking for updates.")))
}

/// `Check for updates…` opens a window, so it ends in an ellipsis; it is
/// unavailable while Sparkle says it cannot check.
@Test func checkForUpdatesFollowsSparkle() {
    #expect(Copy.Updates.checkForUpdates == "Check for updates…")
    let busy = UpdateFacts(availability: .ready, canCheck: false, automaticChecks: true)
    #expect(MenuBarMenu.rows(facts: facts(), simulated: false, updates: busy).contains(.checkForUpdates(enabled: false)))
}

/// A found update takes the row, with its version, until the session ends.
@Test func aFoundUpdateIsARowTheUserOpens() {
    let found = UpdateFacts(availability: .ready, canCheck: true, automaticChecks: true,
                            found: FoundUpdate(rawVersion: "1.0.1"))
    let rows = MenuBarMenu.rows(facts: facts(), simulated: false, updates: found)
    #expect(rows.contains(.updateAvailable(title: "Update available — Glint 1.0.1…")))
    #expect(!rows.contains(.checkForUpdates(enabled: true)))
    let unreadable = UpdateFacts(availability: .ready, found: FoundUpdate(rawVersion: "1.0.1\u{202E}evil"))
    #expect(MenuBarMenu.rows(facts: facts(), simulated: false, updates: unreadable)
        .contains(.updateAvailable(title: "Update available…")))
}

/// The opt-in is offered once onboarding is completed, while the updater
/// runs, until answered — never while checks are on, never before
/// onboarding, never without an updater.
@Test func theAutomaticChecksOfferShowsOnceAndOnlyThen() {
    let off = UpdateFacts(availability: .ready, canCheck: true, automaticChecks: false)
    #expect(MenuBarMenu.rows(facts: facts(), simulated: false, updates: off).contains(.offerAutomaticChecks))
    // Just before the update row.
    let rows = MenuBarMenu.rows(facts: facts(), simulated: false, updates: off)
    #expect(rows.firstIndex(of: .offerAutomaticChecks).map { $0 + 1 } == rows.firstIndex(of: .checkForUpdates(enabled: true)))
    var answered = off
    answered.offerTaken = true
    var on = off
    on.automaticChecks = true
    var notRunning = off
    notRunning.availability = .notSetUp
    var failed = off
    failed.availability = .couldNotStart
    for updates in [answered, on, notRunning, failed] {
        #expect(!MenuBarMenu.rows(facts: facts(), simulated: false, updates: updates).contains(.offerAutomaticChecks),
                "offered with \(updates)")
    }
    #expect(!MenuBarMenu.rows(facts: facts(completed: false), simulated: false, updates: off)
        .contains(.offerAutomaticChecks), "offered before onboarding was completed")
    #expect(Copy.Updates.offerAutomaticChecks == "Check for updates automatically…")
}

// MARK: - M7: announcements

/// Under the headline, its title capped to what a menu item can show.
@Test func anAnnouncementIsARowUnderTheHeadline() throws {
    let updates = UpdateFacts(availability: .ready, canCheck: true, automaticChecks: true, announcement: announcement())
    let rows = MenuBarMenu.rows(facts: facts(trusted: false), simulated: false, updates: updates)
    let headline = try #require(MenuBarAttention.headline(facts(trusted: false)))
    #expect(Array(rows.prefix(2)) == [.headline(headline),
                                      .announcement(id: "policy", title: "A provider changed its terms")])
    #expect(MenuBarMenu.rows(facts: facts(), simulated: false, updates: updates).first
        == .announcement(id: "policy", title: "A provider changed its terms"))
    // Under the parser's 80 scalars, over the menu's 48 characters.
    let long = String(repeating: "word ", count: 15)
    let capped = MenuBarMenu.rows(facts: facts(), simulated: false,
                                  updates: UpdateFacts(availability: .notSetUp, announcement: announcement(title: long)))
    guard case let .announcement(_, title)? = capped.first else {
        Issue.record("no announcement row: \(capped)")
        return
    }
    #expect(title.count <= MenuTitle.limit)
    #expect(title.hasSuffix("…"))
}

/// An announcement shows whether or not the updater runs here: it rode the
/// last check, and the menu holds what the board shows.
@Test func noAnnouncementNoRow() {
    for updates in [running, .notSetUp] {
        #expect(!MenuBarMenu.rows(facts: facts(), simulated: false, updates: updates).contains {
            if case .announcement = $0 { return true }
            return false
        })
    }
}

/// Neither an update nor an announcement wears the dot: the icon is
/// `MenuBarAttention`'s, and the menu's rows do not feed it (DESIGN §1).
@Test func neitherRowWearsTheDot() {
    // `iconState` reads only the attention facts; there is no update input
    // to give it. The same facts draw the same icon with any update rows.
    let plain = MenuBarAttention.iconState(facts())
    #expect(plain == .normal)
    let busy = UpdateFacts(availability: .ready, canCheck: true, found: FoundUpdate(rawVersion: "2.0"),
                           announcement: announcement())
    #expect(MenuBarMenu.rows(facts: facts(), simulated: false, updates: busy).count
        > MenuBarMenu.rows(facts: facts(), simulated: false, updates: running).count)
    #expect(MenuBarAttention.headline(facts()) == nil, "an update or announcement made a headline")
}
