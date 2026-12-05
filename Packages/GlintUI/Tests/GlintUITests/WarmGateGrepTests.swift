//  WarmGateGrepTests.swift — the App half of `Keep engines warm` (M6a lane I,
//  D24), held by reading the files, as `LaunchOrderGrepTests` holds the warm's
//  launch order.
//
//  `WarmPolicy` [UI] says which triggers may warm with the setting off; App
//  has no test target (CLAUDE.md), so that the registry asks it — first,
//  synchronously, before anything is awaited — and that every warm says who
//  asked is held here. A gate after the first `await` would let a warm start
//  before the answer; a warm that named the user's trigger (`.spark`) for a
//  launch or a sign-in would warm with the setting off. Comment lines are
//  skipped (`codeLines`).

import Foundation
import Testing

/// The repository root, from this file's own path:
/// `Packages/GlintUI/Tests/GlintUITests/WarmGateGrepTests.swift`.
private let checkout = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

/// `path`'s code lines, with at least `minimum` of them: a file that was not
/// read would hide what it calls. The walk over every App file asks only
/// that each was read, since some are a dozen lines long.
private func appCode(_ path: String, minimum: Int = 21) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: checkout.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count >= minimum, "\(path) was not read: \(lines.count) code lines")
    return lines
}

/// `warmCurrent`'s first statement asks `WarmPolicy` about its own trigger
/// and the registry's `keepWarm`, in the function's own block, before its
/// first `await` — and returns when the answer is no.
@Test func warmCurrentIsGatedBeforeItsFirstAwait() throws {
    let warm = functionBody("warmCurrent", in: try appCode("App/EngineRegistry.swift"))
    let statements = warm.dropFirst().filter { !$0.line.trimmingCharacters(in: .whitespaces).isEmpty }
    let gate = try #require(warm.firstIndex { $0.line.contains("WarmPolicy.shouldWarm(") },
                            "warmCurrent does not ask WarmPolicy")
    let firstAwait = try #require(warm.firstIndex { $0.line.contains("await") }, "warmCurrent awaits nothing")
    #expect(gate < firstAwait, "warmCurrent awaits before it asks WarmPolicy")
    #expect(depth(of: "WarmPolicy.shouldWarm(", in: warm) == 1, "the gate is inside a closure: \(warm[gate].line)")
    #expect(statements.first?.line.contains("WarmPolicy.shouldWarm(") == true,
            "the gate is not warmCurrent's first statement: \(statements.first?.line ?? "none")")
    let line = warm[gate].line
    #expect(line.contains("guard") && line.contains("WarmPolicy.shouldWarm(trigger, keepWarm: keepWarm)"),
            "the gate does not guard on this call's trigger and the registry's setting: \(line)")
    // The guard's else returns before anything warms.
    let afterGate = warm[(gate + 1)...].prefix { $0.depth > 1 }
    #expect(afterGate.contains { $0.line.trimmingCharacters(in: .whitespaces) == "return" },
            "the gate's else does not return")
}

/// Every Swift file under `App/`, at any depth, by its path from the
/// repository root (`App/Companion/EngineSettings.swift`).
private func appSwiftFiles() throws -> [String] {
    let app = checkout.appendingPathComponent("App")
    let enumerator = try #require(FileManager.default.enumerator(atPath: app.path), "App/ could not be listed")
    return enumerator.compactMap { $0 as? String }.filter { $0.hasSuffix(".swift") }.map { "App/\($0)" }.sorted()
}

/// Every warm in App — in every folder of it, `Companion/` and `Wiring/`
/// too — says who asked, and each asks as itself: the launch's bare call
/// (`.launch`, `LaunchOrderGrepTests`) and the wake in AppDelegate; a
/// selection, a sign-in and the setting in the registry; the spark and the
/// popover — the user reaching for an answer, which warms whatever the
/// setting — in the Coordinator, and Try it's practice step in onboarding. Any other file that warms fails: a `.spark`
/// warm in a section's `launch()` would warm with keep-warm off at launch.
@Test func everyWarmSaysWhoAsked() throws {
    let expected: [String: [String]] = [
        "App/AppDelegate.swift": ["warmCurrent()", "warmCurrent(because: .wake)"],
        "App/EngineRegistry.swift": ["warmCurrent(because: .selected)", "warmCurrent(because: .signedIn)",
                                     "warmCurrent(because: .settingChanged)"],
        "App/Coordinator+Spark.swift": ["warmCurrent(because: .spark)"],
        "App/Coordinator+Present.swift": ["warmCurrent(because: .popover)"],
        "App/Companion/OnboardingSteps.swift": ["warmCurrent(because: .tryIt)"],
    ]
    let calls = try Regex(#"warmCurrent\((because: \.[a-zA-Z]+)?\)"#)
    let appFiles = try appSwiftFiles()
    for path in appFiles {
        let found = try appCode(path, minimum: 1).flatMap { line in
            line.matches(of: calls).map { String(line[$0.range]) }
        }
        #expect(found.sorted() == (expected[path] ?? []).sorted(), "\(path) warms as \(found)")
    }
    // The walk reaches the top level and the folders under it, and every
    // file expected to warm is among what it read.
    #expect(appFiles.contains("App/EngineRegistry.swift"), "the App folder was not read")
    #expect(appFiles.contains("App/Companion/EngineSettings.swift"), "App's folders were not read")
    #expect(Set(expected.keys).isSubset(of: appFiles), "a file expected to warm was not read")
}

/// The checks see what they look for: a gate after an await is after it, and
/// a call is read with its trigger.
@Test func theWarmChecksSeeWhatTheyName() throws {
    let lines = codeLines(of: """
    func warmCurrent(because trigger: WarmTrigger = .launch) async {
        guard let current else { return }
        await current.warm(model: m, system: s)
        guard WarmPolicy.shouldWarm(trigger, keepWarm: keepWarm) else { return }
    }
    """)
    let warm = functionBody("warmCurrent", in: lines)
    let gate = try #require(warm.firstIndex { $0.line.contains("WarmPolicy.shouldWarm(") })
    let firstAwait = try #require(warm.firstIndex { $0.line.contains("await") })
    #expect(firstAwait < gate)
    let calls = try Regex(#"warmCurrent\((because: \.[a-zA-Z]+)?\)"#)
    let line = "Task { await registry.warmCurrent(because: .spark) }; await registry.warmCurrent()"
    #expect(line.matches(of: calls).map { String(line[$0.range]) }
        == ["warmCurrent(because: .spark)", "warmCurrent()"])
}
