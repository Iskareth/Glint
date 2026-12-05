//  ShimmerPauseTests.swift — the thinking shimmer stops in a hidden popover
//  (idle CPU, PLAN §7 M6b; DESIGN §7.2).
//
//  Dismissed mid-Thinking, the turn detaches and the popover is ordered out,
//  but its hosting view stays in the hidden panel until the next `show`, and
//  nothing clears the model's `isThinking` until the next turn begins — so the
//  shimmer's `TimelineView(.animation)` went on ticking, once a frame, in a
//  window nobody could see. The clock now pauses on `glintOnScreen`, which
//  `PopoverChrome` publishes from the controller's `PopoverVisibility`.
//
//  SwiftUI publishes no running timeline to a test, and `ImageRenderer` draws
//  one frame whatever the schedule, so the pause is held in three parts: the
//  value (`MarkShimmer.isPaused`), every hide path run on a controller that is
//  never shown, and the source — the clock reads the value, the chrome
//  publishes the flag, and every path that orders the panel in or out sets it.

import AppKit
import SwiftUI
import Testing
@testable import GlintUI

@MainActor
@Test func theShimmersClockPausesOffScreen() {
    #expect(MarkShimmer.isPaused(onScreen: false), "the shimmer's clock runs in a window that is off screen")
    #expect(!MarkShimmer.isPaused(onScreen: true), "the shimmer's clock is paused on screen")
    // Outside a popover nobody says, and a glyph drawn there is on screen.
    #expect(EnvironmentValues().glintOnScreen)
}

@MainActor
@Test func theShimmerStopsInAHiddenPopover() {
    let controller = PopoverPanelController(model: PopoverFixtures.model(for: .prompt))
    defer { controller.invalidate() }
    #expect(!controller.visibility.isOnScreen, "a controller that was never shown says it is on screen")

    let hides: [(name: String, run: () -> Void)] = [
        ("hide()", { controller.hide() }),
        ("hideImmediately()", { controller.hideImmediately() }),
        ("hideForCapture()", { controller.hideForCapture() }),
        ("invalidate()", { controller.invalidate() }),
    ]
    for hide in hides {
        controller.visibility.isOnScreen = true
        hide.run()
        #expect(!controller.visibility.isOnScreen, "\(hide.name) left the popover's tree on screen")
    }
}

// MARK: - The source

private let checkout = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

private func lines(of path: String) throws -> [String] {
    let source = try String(contentsOf: checkout.appendingPathComponent(path), encoding: .utf8)
    let lines = codeLines(of: source)
    #expect(lines.count > 100, "\(path) was not read: \(lines.count) code lines")
    return lines
}

/// The indices of the block that opens on the first line containing
/// `opening`, from that line to its closing brace.
private func blockIndices(opening: String, in lines: [String]) -> Range<Int> {
    guard let start = lines.firstIndex(where: { $0.contains(opening) }) else { return 0 ..< 0 }
    let renamed = ["func block() {"] + lines[(start + 1)...]
    return start ..< start + functionBody("block", in: renamed).count
}

/// Every path in `PopoverPanelController` that orders the panel in says the
/// tree is on screen, and every path that orders it out says it is not.
@Test func everyPathThatMovesThePanelSetsItsVisibility() throws {
    let source = try lines(of: "Packages/GlintUI/Sources/GlintUI/Windows/PopoverPanel.swift")
    let controller = blockIndices(opening: "final class PopoverPanelController", in: source)
    #expect(controller.count > 300, "PopoverPanelController was not found: \(controller)")

    var ordersIn: Set<String> = []
    var ordersOut: Set<String> = []
    for index in controller where source[index].contains("func ") && source[index].contains("{") {
        guard let range = source[index].range(of: "func "),
              let name = source[index][range.upperBound...].split(separator: "(").first.map(String.init)
        else { continue }
        let body = functionBody(name, in: Array(source[index...])).map(\.line)
        if body.contains(where: { $0.contains("orderFrontRegardless()") }) {
            ordersIn.insert(name)
            #expect(body.contains { $0.contains("visibility.isOnScreen = true") },
                    "\(name) orders the panel in and leaves its tree off screen")
        }
        if body.contains(where: { $0.contains("orderOut(") || $0.contains("WindowFade.out(") }) {
            ordersOut.insert(name)
            #expect(body.contains { $0.contains("visibility.isOnScreen = false") },
                    "\(name) orders the panel out and leaves its tree on screen")
        }
    }
    // Not vacuous: the paths this file is known to have were all read.
    #expect(ordersIn.isSuperset(of: ["show", "reshow", "reshowAfterCapture"]), "ordered in by: \(ordersIn)")
    #expect(ordersOut.isSuperset(of: ["hide", "hideImmediately", "invalidate"]), "ordered out by: \(ordersOut)")
}

/// The chrome publishes the flag to its tree, and the shimmer's clock reads it.
@Test func theChromePublishesTheFlagAndTheClockReadsIt() throws {
    let panel = try lines(of: "Packages/GlintUI/Sources/GlintUI/Windows/PopoverPanel.swift")
    let chrome = blockIndices(opening: "struct PopoverChrome: View", in: panel)
    #expect(panel[chrome].contains { $0.contains(".environment(\\.glintOnScreen, visibility.isOnScreen)") },
            "PopoverChrome does not publish the panel's visibility to its tree")
    let installs = functionBody("installHosting", in: panel).map(\.line)
    #expect(installs.contains { $0.contains("visibility: visibility") },
            "the hosting view is built without the controller's visibility")

    let materials = try lines(of: "Packages/GlintUI/Sources/GlintUI/DesignSystem/Materials.swift")
    let shimmer = blockIndices(opening: "struct MarkShimmer: View", in: materials)
    #expect(materials[shimmer].contains {
        $0.contains("TimelineView(.animation(minimumInterval: nil, paused: Self.isPaused(onScreen: onScreen)))")
    }, "the shimmer's clock does not pause off screen")
}
