//  SpacesTests.swift — the spark and the popover across Spaces and over
//  full-screen apps (PLAN §4.8, ARCHITECTURE §8; M6b, lane B).
//
//  Both windows are `.statusBar` with `[.canJoinAllSpaces,
//  .fullScreenAuxiliary, .transient, .ignoresCycle]`: above a browser's
//  autofill, on whichever Space the user is on — a full-screen app's
//  included — never in a Space's own window list or in ⌘` cycling. Nothing
//  pinned that until M6b, so a change to either would have passed every test.
//  Read from controllers that are never shown: building one orders nothing on
//  screen.
//
//  And the spark ends on an active-Space change **through its lifecycle**, so
//  `onAutoDismiss` runs and the Coordinator's phase leaves `.spark`
//  (`sparkFaded()`); a window that only faded would leave the phase stuck,
//  and the next selection's spark would be refused by its guard.

import AppKit
import Testing
@testable import GlintUI

private let everySpace: NSWindow.CollectionBehavior = [
    .canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle,
]

@MainActor
@Test func theSparkJoinsEverySpaceAboveFullScreenApps() {
    let window = SparkWindowController(spaceChanges: NotificationCenter()).windowForTesting
    #expect(window.level == .statusBar, "the spark's level is \(window.level.rawValue)")
    #expect(window.collectionBehavior == everySpace,
            "the spark's collection behaviour is \(window.collectionBehavior.rawValue)")
}

@MainActor
@Test func thePopoverJoinsEverySpaceAboveFullScreenApps() {
    let controller = PopoverPanelController(model: SessionModel())
    defer { controller.invalidate() }
    #expect(controller.panel.level == .statusBar, "the popover's level is \(controller.panel.level.rawValue)")
    #expect(controller.panel.collectionBehavior == everySpace,
            "the popover's collection behaviour is \(controller.panel.collectionBehavior.rawValue)")
}

/// Waits a few run-loop turns for a notification delivered on the main queue.
@MainActor
private func settle(until done: () -> Bool) async {
    for _ in 0 ..< 50 where !done() {
        await Task.yield()
    }
}

@MainActor
@Test func aSpaceChangeEndsTheSparkThroughItsLifecycle() async {
    let center = NotificationCenter()
    let spark = SparkWindowController(spaceChanges: center)
    var faded = 0
    spark.onAutoDismiss = { faded += 1 }

    // No spark: a Space change does nothing.
    center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    await settle { faded > 0 }
    #expect(faded == 0, "a Space change with no spark reported one fading")

    spark.noteShownForTesting(pointer: CGPoint(x: 400, y: 300))
    #expect(spark.isVisible)
    center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    await settle { faded > 0 }
    #expect(faded == 1, "the Space change did not reach onAutoDismiss — the phase would stay at .spark")
    #expect(!spark.isVisible)

    // Once.
    center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    await settle { faded > 1 }
    #expect(faded == 1)
}

/// The observer is NSWorkspace's centre's by default — the one the system
/// posts Space changes on, never `NotificationCenter.default`.
@Test func theSparkListensWhereTheSystemPostsSpaceChanges() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let source = try String(
        contentsOf: root.appendingPathComponent("Packages/GlintUI/Sources/GlintUI/Windows/SparkWindow.swift"),
        encoding: .utf8
    )
    let lines = codeLines(of: source)
    let initialiser = try #require(lines.first { $0.contains("public init(spaceChanges:") })
    #expect(initialiser.contains("= NSWorkspace.shared.notificationCenter"), "\(initialiser)")
    let body = functionBody("handleSpaceChange", in: lines)
    #expect(body.contains { $0.line.contains("life.handle(.spaceChanged)") },
            "the Space change does not go through SparkLifecycle")
}
