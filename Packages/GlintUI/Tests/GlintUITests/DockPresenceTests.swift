//  DockPresenceTests.swift — the Dock icon only while one of Glint's own
//  windows is open, and a reopen that opens the window (the owner,
//  2026-11-24; DESIGN decisions 351–353).
//
//  The rules are read over the plain facts they decide from, and over real
//  `NSWindow`s that are never ordered in — a subclass says what it is — so
//  nothing reaches the screen.

import AppKit
import GlintCore
import Testing
@testable import GlintUI

private typealias Facts = DockPresence.Window

/// A titled, ordinary window on screen — the companion, the Screenshots
/// window, the Inspector.
private let titledOnScreen = Facts(isVisible: true, isTitled: true, level: 0)
/// The status item's own window: untitled, at the status bar's level.
private let statusItem = Facts(isVisible: true, isTitled: false, level: 25)
/// The popover, a notice or the capture overlay: a borderless non-activating
/// panel at the status bar's level or above.
private let popover = Facts(isVisible: true, isTitled: false, level: 25, isNonactivatingPanel: true)

// MARK: - Which windows count

@Test func aTitledWindowOnScreenPutsGlintInTheDock() {
    #expect(DockPresence.counts(titledOnScreen))
    #expect(DockPresence.policy(among: [statusItem, titledOnScreen]) == .regular)
}

@Test func withNoWindowOfItsOwnGlintLeavesTheDock() {
    #expect(DockPresence.policy(among: []) == .accessory)
    #expect(DockPresence.policy(among: [statusItem]) == .accessory)
    var closed = titledOnScreen
    closed.isVisible = false
    #expect(!DockPresence.counts(closed), "a window ordered out keeps the Dock icon")
    #expect(DockPresence.policy(among: [statusItem, closed]) == .accessory)
}

/// A minimised window sits in the Dock: going back to an accessory would take
/// the Dock, and the window with it, away.
@Test func aMiniaturisedWindowKeepsTheDockIcon() {
    let minimised = Facts(isVisible: false, isMiniaturized: true, isTitled: true, level: 0)
    #expect(DockPresence.counts(minimised))
    #expect(DockPresence.policy(among: [statusItem, minimised]) == .regular)
}

/// The status item, the spark, the popover and the capture overlay never
/// put Glint in the Dock — each test alone leaves its window out.
@Test func theMenuBarTheSparkAndThePopoverNeverCount() {
    #expect(DockPresence.policy(among: [statusItem, popover]) == .accessory)
    var untitled = titledOnScreen
    untitled.isTitled = false
    var atTheStatusBar = titledOnScreen
    atTheStatusBar.level = Int(NSWindow.Level.statusBar.rawValue)
    var overlay = titledOnScreen
    overlay.level = Int(NSWindow.Level.screenSaver.rawValue)
    for window in [untitled, atTheStatusBar, overlay] {
        #expect(!DockPresence.counts(window), "\(window) puts Glint in the Dock")
    }
    var floating = titledOnScreen
    floating.level = Int(NSWindow.Level.floating.rawValue)
    #expect(DockPresence.counts(floating), "a titled window below the status bar does not count")
}

// MARK: - When it changes

@Test func presentingAWindowMakesGlintRegularFirst() {
    #expect(DockPresence.presenting == .regular)
}

/// A turn after a close, from every window left: back to an accessory only
/// when none counts, and never while a window still does.
@Test func aCloseLeavesTheDockOnlyWithTheLastWindow() {
    #expect(DockPresence.afterClose(among: [statusItem]) == .accessory)
    #expect(DockPresence.afterClose(among: [statusItem, titledOnScreen]) == .regular,
            "the Dock icon went while a window was still up")
}

/// Never while a popover is open: a non-activating panel on screen holds the
/// policy where it is, whatever the windows say — and only one on screen.
@Test func aPopoverOnScreenHoldsThePolicy() {
    #expect(DockPresence.afterClose(among: [statusItem, popover]) == nil)
    #expect(DockPresence.afterClose(among: [statusItem, popover, titledOnScreen]) == nil)
    var hidden = popover
    hidden.isVisible = false
    #expect(DockPresence.afterClose(among: [statusItem, hidden]) == .accessory,
            "a popover ordered out still holds the Dock icon")
}

// MARK: - Over real windows

private final class StandInWindow: NSWindow {
    var reportsVisible = false
    override var isVisible: Bool { reportsVisible }
}

private final class StandInPanel: NSPanel {
    var reportsVisible = false
    override var isVisible: Bool { reportsVisible }
}

@MainActor
@Test func theFactsAreReadFromTheWindowsThemselves() {
    let companion = StandInWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable],
                                  backing: .buffered, defer: true)
    companion.reportsVisible = true
    let panel = StandInPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
                             backing: .buffered, defer: true)
    panel.level = .statusBar
    panel.reportsVisible = true
    #expect(DockPresence.Window(companion) == Facts(isVisible: true, isTitled: true, level: 0))
    #expect(DockPresence.Window(panel) == Facts(isVisible: true, isTitled: false, level: 25,
                                               isNonactivatingPanel: true))
    #expect(DockPresence.policy(among: [companion, panel].map(DockPresence.Window.init)) == .regular)
    #expect(DockPresence.afterClose(among: [companion, panel].map(DockPresence.Window.init)) == nil)
    panel.reportsVisible = false
    companion.reportsVisible = false
    #expect(DockPresence.afterClose(among: [companion, panel].map(DockPresence.Window.init)) == .accessory)
}

// MARK: - A window no controller of Glint's watches (decision 358)

/// Counts boxed for a notification's block.
private final class Tally: @unchecked Sendable {
    var count = 0
}

/// The Edit menu's Spelling and Grammar panel as AppKit builds it — never
/// ordered in — with the facts its close reads: on screen.
@MainActor
private func spellingPanelAtItsClose() -> Facts {
    var facts = DockPresence.Window(NSSpellChecker.shared.spellingPanel)
    facts.isVisible = true
    return facts
}

/// Settings closed while the Spelling panel was up: the panel kept Glint in
/// the Dock, as any titled window does. Its own close is watched by no
/// controller of Glint's, so it asks the rule again — or Glint stays regular,
/// in the Dock and ⌘⇥, with nothing on screen.
@MainActor
@Test func aSystemPanelThatKeptTheDockIconAsksAgainAtItsClose() {
    let spelling = spellingPanelAtItsClose()
    #expect(DockPresence.afterClose(among: [statusItem, spelling]) == .regular,
            "the Spelling panel no longer counts — the rule changed under this test")
    #expect(DockPresence.closeAsksAgain(spelling),
            "the Spelling panel's close leaves Glint in the Dock with nothing on screen")
    var gone = spelling
    gone.isVisible = false
    #expect(DockPresence.afterClose(among: [statusItem, gone]) == .accessory)
    #expect(DockPresence.closeAsksAgain(titledOnScreen))
    let minimised = Facts(isVisible: false, isMiniaturized: true, isTitled: true, level: 0)
    #expect(DockPresence.closeAsksAgain(minimised), "a minimised window closed from the Dock keeps the icon")
}

/// The status item's window, the spark, the popover, a notice and the
/// capture overlay never ask: their close is the popover path, where the
/// policy never changes (DESIGN §3).
@Test func aClosingPopoverNeverAsks() {
    #expect(!DockPresence.closeAsksAgain(statusItem))
    #expect(!DockPresence.closeAsksAgain(popover))
    var overlay = titledOnScreen
    overlay.level = Int(NSWindow.Level.screenSaver.rawValue)
    #expect(!DockPresence.closeAsksAgain(overlay))
}

/// What the watch relies on, measured on the real panel — never ordered
/// in: its close button posts `willClose` (AppKit's `_close:` goes through
/// `close`), so the watch sees the user close it.
@MainActor
@Test func theSpellingPanelsCloseButtonPostsWillClose() throws {
    let panel = NSSpellChecker.shared.spellingPanel
    let button = try #require(panel.standardWindowButton(.closeButton), "the Spelling panel has no close button")
    let posted = Tally()
    let token = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel,
                                                       queue: nil) { _ in posted.count += 1 }
    defer { NotificationCenter.default.removeObserver(token) }
    button.performClick(nil)
    #expect(posted.count == 1, "the Spelling panel closes without posting willClose: \(posted.count)")
}

// MARK: - Opening Glint again while it runs (decision 352)

/// From Finder, Apps, Launchpad, Spotlight or the Dock: the companion window
/// where the menu's `Open Glint` goes, or, open already, forward where it is.
@Test func aReopenOpensTheWindowWhereOpenGlintGoes() {
    #expect(ReopenRule.action(companionOpen: false) == .open(.openGlint))
    #expect(ReopenRule.action(companionOpen: true) == .bringForward)
    #expect(ReopenRule.appKitActsToo == false, "AppKit would act on a reopen Glint has answered")
}

/// The main menu's `About Glint` opens Settings › About, before onboarding is
/// completed too — never AppKit's standard About panel (decision 353).
@Test func aboutGoesToAbout() {
    let unfinished = OnboardingRecord(opened: true, completedVersion: nil, lastStepID: "voice")
    for record in [unfinished, OnboardingRecord()] {
        #expect(CompanionRouting.route(for: .about, record: record) == (.settings(.about), .none))
    }
    let finished = OnboardingRecord(opened: true, completedVersion: OnboardingRecord.currentVersion, lastStepID: "tryIt")
    #expect(CompanionRouting.route(for: .about, record: finished) == (.settings(.about), .none))
}
