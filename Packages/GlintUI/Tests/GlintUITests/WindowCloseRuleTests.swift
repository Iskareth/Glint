//  WindowCloseRuleTests.swift — closing one of Glint's windows hides the app
//  only when no other window of its own stays open (DESIGN §3, the M6a
//  review's blocking finding).
//
//  `NSApp.hide` orders out every window of the app, and since M6a the
//  companion opens the Screenshots window and the Inspector from inside
//  itself: a close that always hid took the window still in use with it,
//  and the next spark brought it back unasked. The rule is read here twice —
//  over the plain facts it decides from, and over real `NSWindow`s, which
//  are never ordered in: a subclass says it is visible, so nothing reaches
//  the screen.

import AppKit
import Testing
@testable import GlintUI

private typealias Facts = WindowCloseRule.Window

/// A titled, ordinary window on screen — the companion, the Screenshots
/// window, the Inspector.
private let titledOnScreen = Facts(isVisible: true, isTitled: true, level: 0)

// MARK: - The facts

@Test func aTitledWindowStillOnScreenKeepsTheAppShown() {
    #expect(WindowCloseRule.keepsTheAppShown(titledOnScreen))
    #expect(!WindowCloseRule.hidesApp(others: [titledOnScreen]))
}

@Test func nothingElseOpenHidesTheApp() {
    #expect(WindowCloseRule.hidesApp(others: []))
    var closed = titledOnScreen
    closed.isVisible = false
    #expect(!WindowCloseRule.keepsTheAppShown(closed), "a window ordered out keeps the app shown")
    #expect(WindowCloseRule.hidesApp(others: [closed]))
}

/// The status item's own window (untitled, at the status bar's level), the
/// spark and the popover (borderless panels at the status bar's level) are
/// always on screen or about to be: counted, they would keep Glint active
/// with nothing of its own showing — the case the hide is for.
@Test func theMenuBarTheSparkAndThePopoverDoNotCount() {
    let statusItem = Facts(isVisible: true, isTitled: false, level: 25)
    let panel = Facts(isVisible: true, isTitled: false, level: 25)
    #expect(WindowCloseRule.hidesApp(others: [statusItem, panel]))

    // Each test alone leaves the window out.
    var untitled = titledOnScreen
    untitled.isTitled = false
    var high = titledOnScreen
    high.level = Int(NSWindow.Level.statusBar.rawValue)
    var overlay = titledOnScreen
    overlay.level = Int(NSWindow.Level.screenSaver.rawValue)
    for window in [untitled, high, overlay] {
        #expect(!WindowCloseRule.keepsTheAppShown(window), "\(window) keeps the app shown")
    }
    var floating = titledOnScreen
    floating.level = Int(NSWindow.Level.floating.rawValue)
    #expect(WindowCloseRule.keepsTheAppShown(floating), "a titled window below the status bar does not count")
}

// MARK: - Real windows

/// A window that says it is on screen without being ordered in.
private final class ShownWindow: NSWindow {
    override var isVisible: Bool { true }
}

private final class ShownPanel: NSPanel {
    override var isVisible: Bool { true }
}

@MainActor
private func window(_ style: NSWindow.StyleMask, shown: Bool = true) -> NSWindow {
    let rect = CGRect(x: 0, y: 0, width: 200, height: 100)
    let made = shown
        ? ShownWindow(contentRect: rect, styleMask: style, backing: .buffered, defer: true)
        : NSWindow(contentRect: rect, styleMask: style, backing: .buffered, defer: true)
    made.isReleasedWhenClosed = false
    return made
}

/// The facts are read from the window as AppKit answers them.
@MainActor
@Test func theFactsAreTheWindowsOwn() {
    let titled = window([.titled, .closable])
    #expect(Facts(titled) == Facts(isVisible: true, isTitled: true, level: 0))
    titled.level = .floating
    #expect(Facts(titled).level == Int(NSWindow.Level.floating.rawValue))

    let ordered = window([.titled, .closable], shown: false)
    #expect(!Facts(ordered).isVisible)

    let panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered,
                        defer: true)
    panel.level = .statusBar
    #expect(Facts(panel) == Facts(isVisible: false, isTitled: false, level: Int(NSWindow.Level.statusBar.rawValue)))
}

/// The companion closing while the Screenshots window is open: Glint stays.
/// Inside `windowWillClose` the closing window still reads visible, so it is
/// left out by identity — counted, nothing would ever hide.
@MainActor
@Test func theClosingWindowIsLeftOutByIdentity() {
    let closing = window([.titled, .closable, .miniaturizable, .fullSizeContentView])
    let screenshots = window([.titled, .closable])
    #expect(!WindowCloseRule.hidesApp(closing: closing, among: [closing, screenshots]),
            "closing the companion hid the Screenshots window")
    #expect(!WindowCloseRule.hidesApp(closing: screenshots, among: [closing, screenshots]),
            "closing the Screenshots window hid the companion")
    #expect(WindowCloseRule.hidesApp(closing: closing, among: [closing]),
            "the last window closed and Glint stayed active with nothing on screen")
}

/// The last titled window closing, with the menu bar's and the spark's
/// windows still in the list: Glint hides. A window that is not on screen —
/// the Inspector closed earlier, kept for its next show — does not hold it.
@MainActor
@Test func theLastWindowClosingHidesWhateverElseTheAppHolds() {
    let closing = window([.titled, .closable])
    let statusItem = window([.borderless])
    statusItem.level = .statusBar
    let spark = ShownPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered,
                           defer: true)
    spark.level = .statusBar
    let inspectorClosed = window([.titled, .closable, .resizable], shown: false)
    #expect(WindowCloseRule.hidesApp(closing: closing, among: [statusItem, closing, spark, inspectorClosed]))
    #expect(!WindowCloseRule.hidesApp(closing: nil, among: [closing]),
            "a closing window nobody named is not the last one")
}
