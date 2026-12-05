//  SparkTimingGrepTests.swift — the spark sliders reach the running observer
//  and the spark window (D9; DESIGN decision 146; the M6a review's
//  finding 7).
//
//  `GeneralStateTests` hold the hand-off to App, `SparkTimingSeamTests` the
//  spark window's property and `ObserverDwellTests` the observer's setter —
//  each on its own. What joins them is App's, which has no test target
//  (CLAUDE.md): deleting any of the lines read here left every test green
//  while the sliders stored, snapped and drew values that never changed the
//  spark, at once or after a relaunch. Comment lines are skipped
//  (`codeLines`).

import Foundation
import Testing

/// `Packages/GlintUI/Tests/GlintUITests/SparkTimingGrepTests.swift` → the
/// repository root.
private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

/// The body of `func name(` in `path`, which must exist and have been read.
private func body(_ name: String, in path: String) throws -> [(line: String, depth: Int)] {
    let lines = codeLines(of: try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 50, "\(path) was not read: \(lines.count) code lines")
    let found = functionBody(name, in: lines)
    #expect(!found.isEmpty, "\(path) has no `func \(name)(`")
    return found
}

/// The index of the first line of `body` holding `needle` in the function's
/// own block.
private func ownLine(_ needle: String, in body: [(line: String, depth: Int)], _ name: String) throws -> Int {
    let index = try #require(body.firstIndex { $0.line.contains(needle) }, "\(name) has no `\(needle)`")
    #expect(depth(of: needle, in: body) == 1, "\(name) does `\(needle)` inside another block")
    return index
}

/// The Coordinator keeps the timing, hands the delay to the live observer —
/// clamped there under its cap — and the stay to the spark window, which
/// reads it when its next timer starts; an observer started later (the
/// grant arriving) is built with the kept delay.
@Test func theTimingReachesTheObserverAndTheSpark() throws {
    let coordinator = "App/Coordinator.swift"
    let apply = try body("applySparkTiming", in: coordinator)
    for line in ["sparkTiming = timing", "observer?.setDwell(timing.delay)", "spark.autoDismissAfter = timing.stay"] {
        _ = try ownLine(line, in: apply, "Coordinator.applySparkTiming")
    }

    let start = try body("startObserving", in: coordinator)
    let made = try ownLine("var configuration = SelectionObserver.Configuration()", in: start, "startObserving")
    let dwell = try ownLine("configuration.dwell = sparkTiming.delay", in: start, "startObserving")
    let built = try ownLine("access.makeObserver(configuration: configuration,", in: start, "startObserving")
    #expect(made < dwell && dwell < built, "an observer started later is built without the delay")
}

/// General hands every change over at once, and the launch hands over the
/// stored timing — before `coordinator.start()`, which
/// `CompanionGrepTests.sectionsLaunchBeforeTheWarm` holds — so a relaunch
/// keeps it.
@Test func generalHandsTheTimingToTheCoordinator() throws {
    let settings = "App/Companion/ShortcutSettings.swift"
    let launch = try body("launch", in: settings)
    let snapshot = try ownLine("let snapshot = services.preferences.snapshot", in: launch, "ShortcutSettings.launch")
    let applied = try ownLine("services.coordinator.applySparkTiming(snapshot.sparkTiming)", in: launch,
                              "ShortcutSettings.launch")
    #expect(snapshot < applied)

    let change = try body("applySparkTiming", in: settings)
    _ = try ownLine("services.coordinator.applySparkTiming(timing)", in: change, "ShortcutSettings.applySparkTiming")
}
