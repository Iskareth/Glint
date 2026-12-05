//  IdleHygieneTests.swift — a paused spark stops the per-gesture work (M6b, C3).
//
//  The rule is a value, `SparkGate.reportsGestures(paused:)`: the observer
//  reports gestures unless the spark is paused. Only the pause — a gesture
//  dropped because the engine is not installed or not signed in is what asks
//  the registry for a re-check (`SparkGate.asksForRecheck`, M6a's way of
//  bringing the spark back after a sign-in in Terminal), so those gestures
//  must still arrive. The shortcut needs nothing from the observer.
//
//  `App/` has no test target, so the two places that run the rule are held
//  by reading `App/Coordinator.swift` (comment lines skipped, blocks read
//  whole): the `sparkPaused` didSet, **before** its `guard` — after it,
//  un-pausing would never turn reporting back on — and `startObserving()`,
//  which builds a fresh observer when the grant arrives, before that
//  observer starts.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@Test func gesturesAreReportedUnlessTheSparkIsPaused() {
    #expect(SparkGate.reportsGestures(paused: false))
    #expect(!SparkGate.reportsGestures(paused: true))
}

/// Every gesture the gate drops for the engine's own state asks for a
/// re-check, and only arrives to ask while reporting is on: it is, for any
/// verdict that is not the pause.
@Test func everyGestureThatAsksForARecheckIsStillReported() {
    let statuses: [EngineStatus?] = [nil, .notInstalled, .notSignedIn, .error("x"),
                                     .ready(Account(email: nil, plan: "max"))]
    for paused in [false, true] {
        for trusted in [false, true] {
            for registered in [false, true] {
                for status in statuses {
                    let verdict = SparkGate.verdict(paused: paused, trusted: trusted,
                                                    engineRegistered: registered, engineStatus: status)
                    if SparkGate.asksForRecheck(verdict) {
                        #expect(SparkGate.reportsGestures(paused: paused),
                                "a gesture that would ask for a re-check is not reported: \(verdict)")
                    }
                    if verdict == .allowed {
                        #expect(SparkGate.reportsGestures(paused: paused), "an allowed spark gets no gestures")
                    }
                }
            }
        }
    }
}

// MARK: - The App runs it

/// `Packages/GlintUI/Tests/GlintUITests/<this>` → the repository.
private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

private func coordinatorLines() throws -> [String] {
    let source = try String(contentsOf: repository.appendingPathComponent("App/Coordinator.swift"), encoding: .utf8)
    let lines = codeLines(of: source)
    #expect(lines.count > 100, "App/Coordinator.swift was not read: \(lines.count) code lines")
    return lines
}

/// The lines of the block that opens on the first line containing
/// `opening`, through the brace that closes it.
private func block(opening: String, in lines: [String]) -> [String] {
    guard let start = lines.firstIndex(where: { $0.contains(opening) }) else { return [] }
    var depth = 0
    var opened = false
    var found: [String] = []
    for line in lines[start...] {
        found.append(line)
        depth += line.filter { $0 == "{" }.count - line.filter { $0 == "}" }.count
        opened = opened || line.contains("{")
        if opened, depth <= 0 { break }
    }
    return found
}

private let applied = "setReportsGestures(SparkGate.reportsGestures(paused: sparkPaused))"

@Test func thePauseTurnsReportingOffAndBackOn() throws {
    let didSet = block(opening: "var sparkPaused = false {", in: try coordinatorLines())
    #expect(didSet.count > 3, "no sparkPaused didSet: \(didSet)")
    guard let call = didSet.firstIndex(where: { $0.contains("observer?." + applied) }) else {
        Issue.record("the sparkPaused didSet does not apply SparkGate.reportsGestures to the observer")
        return
    }
    if let firstReturn = didSet.firstIndex(where: { $0.contains("return") }) {
        #expect(call < firstReturn, "applied after the didSet's guard: un-pausing would never turn it back on")
    }
}

@Test func aFreshObserverIsToldBeforeItStarts() throws {
    let body = functionBody("startObserving", in: try coordinatorLines()).map(\.line)
    #expect(body.count > 3, "no startObserving()")
    guard let call = body.firstIndex(where: { $0.contains("observer." + applied) }) else {
        Issue.record("startObserving() does not apply SparkGate.reportsGestures to the observer it builds")
        return
    }
    guard let start = body.firstIndex(where: { $0.contains("observer.start()") }) else {
        Issue.record("startObserving() no longer starts the observer")
        return
    }
    #expect(call < start, "the observer started before it was told whether to report")
}
