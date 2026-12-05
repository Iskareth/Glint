//  MotionBudgetGrepTests.swift — nothing loops but the thinking shimmer
//  (DESIGN §7; idle CPU, PLAN M6b).
//
//  A loop in the companion window would run the whole time it is open, and
//  one in the popover the whole time it is shown. The three ways SwiftUI makes
//  one are held here: no `repeatForever`; no SF Symbol effect that can run
//  indefinitely — bounce, pulse, variable colour, and macOS 15's breathe,
//  rotate and wiggle, in any form, since each has an indefinite form that
//  runs for as long as it is active; and `TimelineView(.animation` — a
//  per-frame clock — only where the shimmer is drawn (`Materials.swift`),
//  and, from M10a, where Approve's light is (`CardBViews.swift`, lane C:
//  `Tokens.Motion.Loop.approveShimmer`), its clock paused whenever the light
//  does not move — Reduce Motion, a button that takes no press, a hidden
//  panel — where the edge light turns (`EdgeLightView.swift`, lane P1), its
//  clock paused unless it turns, and where the settings light makes its one
//  pass (`SettingsLight.swift`, the companion; its clock only while it moves,
//  `DockGrepTests`). Read from the source across GlintUI and App, comment
//  lines skipped.

import Foundation
import Testing

/// `Packages/GlintUI/Tests/GlintUITests/MotionBudgetGrepTests.swift` → the
/// repository root.
private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

private let shimmerHome = "Packages/GlintUI/Sources/GlintUI/DesignSystem/Materials.swift"
/// Approve's light (M10a lane C).
private let approveShimmerHome = "Packages/GlintUI/Sources/GlintUI/Views/CardBViews.swift"
/// The edge light's turn while Claude works (M10a lane P1; decision 308): the
/// popover's one moving indicator, admitted by name, its clock paused unless
/// it turns — Reduce Motion, idle and a hidden panel all stop it
/// (`EdgeLightPhase.isMoving`).
private let edgeLightHome = "Packages/GlintUI/Sources/GlintUI/Views/Spotlight/EdgeLightView.swift"
/// The settings light (M10a, DESIGN decision 354): one pass, its clock only
/// while it moves (`DockGrepTests.theLightsClockRunsOnlyWhileItMoves`).
private let settingsLightHome = "Packages/GlintUI/Sources/GlintUI/Views/Companion/Kit/SettingsLight.swift"

/// Every Swift file under GlintUI's sources and App, by its path from the
/// root, as code lines.
private func codeFiles() -> [String: [String]] {
    var files: [String: [String]] = [:]
    for scanned in ["Packages/GlintUI/Sources", "App"] {
        let directory = root.appendingPathComponent(scanned)
        guard let walker = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { continue }
        for case let url as URL in walker where url.pathExtension == "swift" {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let relative = String(url.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
            files[relative] = codeLines(of: text)
        }
    }
    return files
}

private let loopingSymbolEffect = #"symbolEffect\(\s*\.(bounce|pulse|variableColor|breathe|rotate|wiggle)\b"#
private let animationClock = #"TimelineView\(\s*\.animation"#

@Test func nothingRepeatsForever() {
    let files = codeFiles()
    #expect(files.count > 100, "the sources were not read: \(files.count) files")
    for (path, lines) in files {
        for line in lines where line.contains("repeatForever") {
            Issue.record("\(path) loops an animation: \(line.trimmingCharacters(in: .whitespaces))")
        }
        for line in lines where line.range(of: loopingSymbolEffect, options: .regularExpression) != nil {
            Issue.record("\(path) animates a symbol in a loop: \(line.trimmingCharacters(in: .whitespaces))")
        }
    }
}

@Test func theOnlyAnimationClockIsTheShimmers() {
    var clocks: [String] = []
    for (path, lines) in codeFiles() {
        if lines.contains(where: { $0.range(of: animationClock, options: .regularExpression) != nil }) {
            clocks.append(path)
        }
    }
    #expect(clocks.sorted() == [shimmerHome, approveShimmerHome, edgeLightHome, settingsLightHome].sorted(),
            "a per-frame clock outside the shimmers, the edge light and the settings light: \(clocks)")
    let edge = codeFiles()[edgeLightHome] ?? []
    let edgeClock = edge.filter { $0.range(of: animationClock, options: .regularExpression) != nil }
    #expect(edgeClock.count == 1 && edgeClock.allSatisfy { $0.contains("paused: !isMoving") }, "\(edgeClock)")
    #expect(edge.contains { $0.contains("let isMoving = phase.isMoving") })
    // Approve's clock is paused whenever its light does not move, which is
    // `ApproveShimmer.isMoving`'s answer — off screen included.
    let approve = codeFiles()[approveShimmerHome] ?? []
    let clock = approve.filter { $0.range(of: animationClock, options: .regularExpression) != nil }
    #expect(clock.count == 1 && clock.allSatisfy { $0.contains("paused: !isMoving") }, "\(clock)")
    #expect(approve.contains { $0.contains("isMoving: ApproveShimmer.isMoving(") })
}

/// The patterns find what they are for.
@Test func theLoopPatternsMatch() {
    #expect("Image(systemName: \"x\").symbolEffect(.pulse)".range(of: loopingSymbolEffect, options: .regularExpression) != nil)
    #expect(".symbolEffect(.bounce, value: n)".range(of: loopingSymbolEffect, options: .regularExpression) != nil)
    for indefinite in [".symbolEffect(.variableColor)", ".symbolEffect(.variableColor.iterative.reversing)",
                       ".symbolEffect(.breathe)", ".symbolEffect(.rotate, isActive: on)", ".symbolEffect(.wiggle)"] {
        #expect(indefinite.range(of: loopingSymbolEffect, options: .regularExpression) != nil, "\(indefinite)")
    }
    for still in [".symbolEffect(.appear, isActive: on)", ".symbolEffect(.disappear)", ".symbolEffect(.scale.up)",
                  ".contentTransition(.symbolEffect(.replace))"] {
        #expect(still.range(of: loopingSymbolEffect, options: .regularExpression) == nil, "\(still)")
    }
    #expect("TimelineView(.animation) { _ in }".range(of: animationClock, options: .regularExpression) != nil)
    #expect("TimelineView(.periodic(from: .now, by: 1))".range(of: animationClock, options: .regularExpression) == nil)
}
