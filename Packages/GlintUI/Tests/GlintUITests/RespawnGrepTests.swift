//  RespawnGrepTests.swift — the registry ends the selected engine's process
//  only in the engine's exclusive lane (M6a lane I; D24, D26; ENGINES §3.8).
//
//  `shutdown()` is not on the engine's chain and ends a live turn. The
//  respawn after a sign-in and the keep-warm teardown end the **selected**
//  engine's process, whose turn may be the one a popover just handed over, so
//  they go through `runExclusivelyWhenIdle` — the Coordinator's exclusive
//  lane, where a turn handed over meanwhile waits (`RespawnInterleavingTests`,
//  `CompanionGrepTests.theExclusiveSeamUsesTheExclusiveLane`). Never through
//  `whenQuiescent` plus a detached `shutdown()`: that waits for quiet, then
//  runs beside a popover's first turn. Only retiring the engine the user
//  switched **away** from may use `whenQuiescent`, behind
//  `EngineChoice.retires`. App has no test target (CLAUDE.md), so this is
//  held by reading `EngineRegistry.swift`; comment lines are skipped.

import Foundation
import Testing

/// The repository root, from this file's own path:
/// `Packages/GlintUI/Tests/GlintUITests/RespawnGrepTests.swift`.
private let checkout = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

private func registryCode() throws -> [String] {
    let path = checkout.appendingPathComponent("App/EngineRegistry.swift")
    let lines = codeLines(of: try String(contentsOf: path, encoding: .utf8))
    #expect(lines.count > 100, "EngineRegistry.swift was not read: \(lines.count) code lines")
    return lines
}

private func body(_ name: String, in lines: [String]) throws -> [(line: String, depth: Int)] {
    let found = functionBody(name, in: lines)
    try #require(!found.isEmpty, "EngineRegistry.swift has no `func \(name)(`")
    return found
}

/// The call that opens on the first line naming `opening`, read across lines
/// until its arguments close — and, when a trailing closure follows them,
/// until that closes too: the work handed to it is read whole. Nil when the
/// brackets never close.
private func call(opening: String, from start: Int, in lines: [String]) -> (text: String, end: Int)? {
    guard let index = lines[start...].firstIndex(where: { $0.contains(opening) }),
          let range = lines[index].range(of: opening) else { return nil }
    var text = ""
    var depth = 0
    var opened = false
    /// The arguments have closed: a `{` next, after spaces, is a trailing
    /// closure; anything else ends the call.
    var argumentsClosed = false
    for (offset, line) in lines[index...].enumerated() {
        for character in offset == 0 ? lines[index][range.lowerBound...] : Substring(line) {
            if argumentsClosed {
                if character == " " { text.append(character); continue }
                guard character == "{" else { return (text, index + offset) }
                argumentsClosed = false
            }
            text.append(character)
            switch character {
            case "(", "[", "{": depth += 1; opened = true
            case ")", "]", "}": depth -= 1
            default: break
            }
            if opened, depth <= 0 {
                // A closure is the call's last part; arguments may be
                // followed by one.
                if character == "}" { return (text, index + offset) }
                argumentsClosed = true
            }
        }
        if argumentsClosed { return (text, index + offset) }
        text.append("\n")
    }
    return nil
}

/// Every whole call of `opening` in `lines`.
private func calls(opening: String, in lines: [String]) -> [String] {
    var found: [String] = []
    var start = 0
    while start < lines.count, let next = call(opening: opening, from: start, in: lines) {
        found.append(next.text)
        start = next.end + 1
    }
    return found
}

/// The lines of a function that end an engine other than as the lane
/// closure's own awaited statement — `await engine.shutdown()`, alone on its
/// line, in the closure's own block (depth 2). In the function's own block
/// (depth 1) it runs outside the lane; wrapped in a `Task`, on one line or
/// several, it is detached: the exclusive work returns at once, the lane
/// lets the waiting turn begin, and the shutdown then cuts it off — the
/// hazard the lane is there for (D24, D26, ENGINES §3.8; review finding 3).
private func shutdownsNotAwaitedInTheLane(_ found: [(line: String, depth: Int)]) -> [String] {
    found.filter { $0.line.contains(".shutdown()") }
        .filter { $0.line.trimmingCharacters(in: .whitespaces) != "await engine.shutdown()" || $0.depth != 2 }
        .map(\.line)
}

/// The work `function` hands `runExclusivelyWhenIdle`: present, ending the
/// engine as the closure's own awaited statement — never in the function's
/// own block, never detached — and nowhere a `whenQuiescent`.
private func expectExclusive(_ function: String, in lines: [String]) throws {
    let found = try body(function, in: lines)
    let lane = try #require(calls(opening: "runExclusivelyWhenIdle(", in: found.map(\.line)).first,
                            "\(function) does not use the exclusive lane")
    #expect(lane.split(separator: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == "await engine.shutdown()" },
            "\(function) does not await the engine's shutdown in the exclusive lane: \(lane)")
    #expect(!found.contains { names($0.line, "whenQuiescent") }, "\(function) waits with whenQuiescent")
    #expect(shutdownsNotAwaitedInTheLane(found).isEmpty,
            "\(function) ends the engine outside the lane's own block, or detached: \(shutdownsNotAwaitedInTheLane(found))")
}

/// D26: a status that turns ready from a sign-in respawns — through the
/// rule's value — and the respawn ends the process in the engine's lane.
@Test func theRespawnAfterSignInWaitsInTheExclusiveLane() throws {
    let lines = try registryCode()
    // The check itself, not the budgeted wait for it declared above it.
    let start = try #require(lines.firstIndex { $0.contains("func refreshStatus(of id: EngineID) async") },
                             "EngineRegistry.swift has no refreshStatus(of:)")
    let refresh = try body("refreshStatus", in: Array(lines[start...]))
    #expect(refresh.contains { $0.line.contains("EngineChoice.respawnsAfterSignIn(previous: answered, now: status)") },
            "refreshStatus does not ask whether a sign-in finished, from the last status that answered")
    // The last answer is read before the new status replaces it, and kept
    // past a failed check by the rule's value (review finding 7).
    let read = try #require(refresh.firstIndex { $0.line.contains("let answered = answeredStatuses[id]") },
                            "refreshStatus does not read the last status that answered")
    let kept = try #require(refresh.firstIndex {
        $0.line.contains("answeredStatuses[id] = EngineChoice.lastAnswer(before: answered, now: status)")
    }, "refreshStatus does not keep the last status that answered through EngineChoice.lastAnswer")
    #expect(read < kept, "the last answer is read after it is replaced")
    #expect(refresh.contains { $0.line.contains("respawnAfterSignIn(id)") }, "refreshStatus does not respawn")
    try expectExclusive("respawnAfterSignIn", in: lines)
}

/// D24: turning keep-warm off ends the selected engine's warm process in its
/// lane — through the setting's value — and only while it is still off.
@Test func theKeepWarmTeardownWaitsInTheExclusiveLane() throws {
    let lines = try registryCode()
    let setter = try body("setKeepWarm", in: lines)
    #expect(setter.contains { $0.line.contains("EngineChoice.keepWarmChange(from: keepWarm, to: on)") },
            "setKeepWarm does not ask what the change does")
    #expect(setter.contains { $0.line.contains("endWarmProcess()") }, "turning keep-warm off ends nothing")
    try expectExclusive("endWarmProcess", in: lines)
    let lane = try #require(calls(opening: "runExclusivelyWhenIdle(", in: try body("endWarmProcess", in: lines)
            .map(\.line)).first)
    #expect(lane.contains("EngineChoice.endsWarmProcess(keepWarm: keepWarm,"),
            "the teardown does not read the setting again when its moment comes")
}

/// D20: a gesture the spark gate dropped asks for a re-check at most once per
/// interval per engine, and the time is recorded **before** the check starts,
/// in the function's own block — so the gestures that follow inside the
/// interval ask nothing. Without the write, every dropped gesture runs a
/// status check, and on ChatGPT each more than a minute apart starts `codex
/// app-server` again: the cost `SparkGate.recheckInterval` exists to avoid
/// (review finding 8). `SparkGateTests` holds the interval; this holds the
/// App's use of it.
@Test func aDroppedGestureRecordsItsRecheckBeforeTheCheck() throws {
    let lines = try registryCode()
    let found = try body("recheckAfterDroppedGesture", in: lines)
    let own = found.filter { $0.depth == 1 }.map { $0.line.trimmingCharacters(in: .whitespaces) }
    let engine = try #require(own.firstIndex(of: "let engine = selected"),
                              "the re-check is not of the selected engine: \(own)")
    let now = try #require(own.firstIndex(of: "let now = ContinuousClock.now"), "the re-check reads no time: \(own)")
    let gate = try #require(own.firstIndex(
        of: "guard SparkGate.recheckDue(last: lastDroppedGestureRecheck[engine], now: now, engine: engine) else { return }"
    ), "the re-check does not ask SparkGate.recheckDue with the engine's last re-check: \(own)")
    let write = try #require(own.firstIndex(of: "lastDroppedGestureRecheck[engine] = now"),
                             "the re-check's time is not recorded in the function's own block: \(own)")
    let check = try #require(own.firstIndex(of: "Task { await refreshStatus(of: engine) }"),
                             "the re-check checks nothing: \(own)")
    #expect(engine < gate && now < gate, "the gate is asked before what it is given is read")
    #expect(gate < write, "the time is recorded before the gate is asked")
    #expect(write < check, "the time is recorded after the check starts")
    // Written nowhere else: a second write — a reset — would undo the limit.
    let writers = lines.indices.filter { lines[$0].contains("lastDroppedGestureRecheck[") && lines[$0].contains("] =") }
    #expect(writers.count == 1, "the re-check's time is written \(writers.count) times")
}

/// D24, review finding 10: turning keep-warm off never ends an in-app
/// sign-in. The teardown asks `EngineChoice.endsWarmProcess` — the setting
/// as it is then **and** whether the engine's sign-in is under way — in the
/// lane, when the moment comes, before it ends anything. Ending a Codex
/// process mid-sign-in kills the code the user may be typing in the browser.
@Test func theKeepWarmTeardownLeavesASignInAlone() throws {
    let lines = try registryCode()
    let lane = try #require(calls(opening: "runExclusivelyWhenIdle(", in: try body("endWarmProcess", in: lines)
            .map(\.line)).first, "endWarmProcess does not use the exclusive lane")
    let statements = lane.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    let reads = try #require(statements.firstIndex(of: "let signingIn = signIn.state(for: id).isUnderWay"),
                             "the teardown does not read the engine's sign-in when its moment comes: \(lane)")
    let asks = try #require(statements.firstIndex {
        $0.hasPrefix("guard EngineChoice.endsWarmProcess(keepWarm: keepWarm, signInUnderWay: signingIn) else")
    }, "the teardown does not ask endsWarmProcess with the setting and the sign-in: \(lane)")
    let ends = try #require(statements.firstIndex(of: "await engine.shutdown()"))
    #expect(reads < asks && asks < ends, "the teardown ends the engine before it asks: \(lane)")
}

/// No `shutdown()` of the selected engine sits inside a `whenQuiescent`
/// closure: the one `whenQuiescent` that ends an engine — retiring the one
/// switched away from — asks `EngineChoice.retires` first, which is false for
/// the engine selected then.
@Test func noShutdownOfTheSelectedEngineWaitsOnlyForQuiet() throws {
    let lines = try registryCode()
    // Called unwrapped (`guard let whenQuiescent`) or through the optional.
    let quiet = calls(opening: "whenQuiescent(", in: lines) + calls(opening: "whenQuiescent?(", in: lines)
    #expect(!quiet.isEmpty, "the registry no longer retires an engine through whenQuiescent")
    for closure in quiet where closure.contains("shutdown(") {
        let retires = try #require(closure.range(of: "EngineChoice.retires("),
                                   "a whenQuiescent closure ends an engine without asking retires: \(closure)")
        let shutdown = try #require(closure.range(of: "shutdown("))
        #expect(retires.lowerBound < shutdown.lowerBound, "the engine is ended before retires is asked: \(closure)")
    }
}

/// Every `shutdown()` in the registry is one of the four known: sleep and quit
/// (`shutdownAll`), the engine switched away from (`retireWhenIdle`), and the
/// two in the exclusive lane. A fifth would end an engine past these rules.
@Test func everyShutdownIsAccountedFor() throws {
    let lines = try registryCode()
    var ending: Set<String> = []
    for (index, line) in lines.enumerated() {
        guard let range = line.range(of: "func "),
              let name = line[range.upperBound...].split(separator: "(").first.map(String.init)
        else { continue }
        let found = functionBody(name, in: Array(lines[index...]))
        if found.contains(where: { $0.line.contains("shutdown(") && !$0.line.contains("func ") }) {
            ending.insert(name)
        }
    }
    #expect(ending == ["shutdownAll", "retireWhenIdle", "respawnAfterSignIn", "endWarmProcess"],
            "the registry ends engines in \(ending.sorted())")
}

/// The checks see what they look for: a closure handed to a call is read
/// whole, and a shutdown in a function's own block sits at depth 1.
@Test func theRespawnChecksSeeWhatTheyName() throws {
    let lines = codeLines(of: """
    func respawn(_ id: EngineID) {
        runExclusivelyWhenIdle(id) { [weak self] in
            await engine.shutdown()
        }
        whenQuiescent(id) { Task { await engine.shutdown() } }
    }
    """)
    let found = calls(opening: "runExclusivelyWhenIdle(", in: lines)
    #expect(found.count == 1 && found[0].contains(".shutdown()"))
    let quiet = calls(opening: "whenQuiescent(", in: lines)
    #expect(quiet.count == 1 && quiet[0].contains("shutdown(") && !quiet[0].contains("EngineChoice.retires("))
    // Through the optional too.
    let optional = calls(opening: "whenQuiescent?(", in: codeLines(of: "whenQuiescent?(id) { Task { await engine.shutdown() } }"))
    #expect(optional.count == 1 && optional[0].contains("shutdown("))
    let respawn = functionBody("respawn", in: lines)
    #expect(respawn.first { $0.line.contains(".shutdown()") }?.depth == 2)

    // A shutdown awaited in the lane's own block passes; one detached in a
    // `Task` inside the lane — on one line or several — or one in the
    // function's own block does not.
    let awaited = functionBody("respawn", in: codeLines(of: """
    func respawn(_ id: EngineID) {
        runExclusivelyWhenIdle(id) { [weak self] in
            guard let self, let engine = engines[id] else { return }
            await engine.shutdown()
            Task { await self.loadModels(for: id) }
        }
    }
    """))
    #expect(shutdownsNotAwaitedInTheLane(awaited).isEmpty)
    let detachedOnOneLine = functionBody("respawn", in: codeLines(of: """
    func respawn(_ id: EngineID) {
        runExclusivelyWhenIdle(id) { [weak self] in
            Task { await engine.shutdown() }
        }
    }
    """))
    #expect(shutdownsNotAwaitedInTheLane(detachedOnOneLine) == ["        Task { await engine.shutdown() }"])
    let detachedOnSeveral = functionBody("respawn", in: codeLines(of: """
    func respawn(_ id: EngineID) {
        runExclusivelyWhenIdle(id) {
            Task {
                await engine.shutdown()
            }
        }
    }
    """))
    #expect(shutdownsNotAwaitedInTheLane(detachedOnSeveral).count == 1)
    let outside = functionBody("respawn", in: codeLines(of: """
    func respawn(_ id: EngineID) {
        await engine.shutdown()
        runExclusivelyWhenIdle(id) { [weak self] in }
    }
    """))
    #expect(shutdownsNotAwaitedInTheLane(outside).count == 1)
}
