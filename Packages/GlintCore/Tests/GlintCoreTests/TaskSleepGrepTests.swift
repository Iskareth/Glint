//  TaskSleepGrepTests.swift — no async closure is a default argument, no
//  closure default or stored timer calls `Task.sleep(for:)`, and every sleep
//  is on the continuous clock (M6b, C2).
//
//  Three rules over every product file — `App/`, `Practice/` and each
//  package's `Sources/`:
//
//    · **Measured** (`TaskSleep.swift`): an async closure literal given as a
//      default argument aborted debug processes when its sleep was
//      cancelled, whatever sleep it called; built in `init`'s body it ran
//      clean. So no closure literal that awaits is a default argument value:
//      the parameter is an optional and the function builds the real value.
//    · **The brief's**: no closure literal calling `Task.sleep(for:)` is a
//      default argument, a stored property's initialiser or any other value
//      given with `=` — the shape the abort was first seen in. Those call
//      `TaskSleep`. Direct `Task.sleep(for:)` calls inside a `Task { … }`
//      body are neither, and stay.
//    · **The review's** (2026-10-19): `TaskSleep` sleeps with
//      `clock: .continuous` spelled out, and nothing in the product sleeps
//      on the uptime or suspending clock (`everyTaskSleepIsOnTheContinuousClock`
//      has why).
//
//  Read from the sources through this file's own path; comment lines are
//  skipped (a comment may quote the old form, as `JSONRPCConnection`'s
//  does), and a closure split over lines is read whole. A default argument
//  is told from a stored property by its line: a type annotation before the
//  `=` and no `var` or `let` — a closure that opens on the line after its
//  `=` is not seen, and none does. The forbidden token is built by
//  concatenation so this file cannot match itself, and each detector is
//  tried on samples of every form first, so a detector that finds nothing
//  cannot pass for a clean tree.

import Foundation
import Testing

/// The repository root: `Packages/GlintCore/Tests/GlintCoreTests/<this>`.
private let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintCoreTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintCore
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

private let forbiddenCall = "Task.sleep" + "(for:"

/// Every Swift file of the product, repository-relative: the app, the
/// practice helper it embeds, and each package's sources.
private func productSwiftFiles() -> [String] {
    let roots = ["App", "Practice"] + ["GlintCore", "GlintAccess", "GlintEngines", "GlintUI"].map { "Packages/\($0)/Sources" }
    var paths: [String] = []
    for root in roots {
        let url = repositoryRoot.appendingPathComponent(root)
        guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
        for case let file as URL in walk where file.pathExtension == "swift" {
            paths.append(String(file.path.dropFirst(repositoryRoot.path.count + 1)))
        }
    }
    return paths.sorted()
}

/// A file's code lines: comment lines dropped, and a code line's trailing
/// comment too.
private func codeLines(of source: String) -> [String] {
    source.components(separatedBy: .newlines).compactMap { line in
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.hasPrefix("//") else { return nil }
        if let range = line.range(of: "// ") { return String(line[..<range.lowerBound]) }
        return line
    }
}

/// The closure from the `{` at `start` on `lines[index]` to the brace that
/// closes it, read across lines and joined with spaces. Nil when it never
/// closes.
private func closure(at start: String.Index, line index: Int, in lines: [String]) -> String? {
    var text = ""
    var depth = 0
    for (offset, line) in lines[index...].enumerated() {
        for character in offset == 0 ? lines[index][start...] : Substring(line) {
            text.append(character)
            if character == "{" { depth += 1 }
            if character == "}" {
                depth -= 1
                if depth == 0 { return text }
            }
        }
        text.append(" ")
    }
    return nil
}

/// Every closure literal given as a value — `= {` — with the code before
/// the `=` on its line and the line it opens on (1-based, among code lines).
/// `==`, `!=`, `<=`, `>=` and compound assignments are not a value given.
private func closureValues(in source: String) -> [(line: Int, prefix: String, text: String)] {
    let lines = codeLines(of: source)
    var found: [(line: Int, prefix: String, text: String)] = []
    for (index, line) in lines.enumerated() {
        var searchStart = line.startIndex
        while let equals = line.range(of: "=", range: searchStart ..< line.endIndex) {
            searchStart = equals.upperBound
            let before = equals.lowerBound > line.startIndex ? line[line.index(before: equals.lowerBound)] : " "
            let after = equals.upperBound < line.endIndex ? line[equals.upperBound] : " "
            guard !"=!<>+-*/%&|^".contains(before), after != "=" else { continue }
            let rest = line[equals.upperBound...]
            guard let brace = rest.firstIndex(where: { !$0.isWhitespace }), rest[brace] == "{" else { continue }
            guard let body = closure(at: brace, line: index, in: lines) else { continue }
            found.append((index + 1, String(line[..<equals.lowerBound]), body))
        }
    }
    return found
}

/// Whether `word` appears in `text` as a whole word.
private func hasWord(_ word: String, in text: String) -> Bool {
    text.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "_") }).contains { $0 == word }
}

/// A parameter's default: `label: Type = {` — a type annotation before the
/// `=`, and no `var` or `let` to make it a property or a local.
private func isDefaultArgument(_ prefix: String) -> Bool {
    prefix.contains(":") && !hasWord("var", in: prefix) && !hasWord("let", in: prefix)
}

/// The closure values that call `Task.sleep(for:)` (the brief's rule).
private func sleepingClosureValues(in source: String) -> [(line: Int, text: String)] {
    closureValues(in: source).filter { $0.text.contains(forbiddenCall) }.map { ($0.line, $0.text) }
}

/// The async closure literals given as default arguments (the measured rule).
private func asyncClosureDefaults(in source: String) -> [(line: Int, text: String)] {
    closureValues(in: source).filter { isDefaultArgument($0.prefix) && hasWord("await", in: $0.text) }
        .map { ($0.line, $0.text) }
}

@Test func theSleepDetectorFindsEveryFormAndNothingElse() {
    let call = forbiddenCall
    let forbidden = [
        "    sleeper: @escaping Sleeper = { try await \(call) $0) }",
        "    var turnWaitTimer: @Sendable (Duration) async -> Void = { try? await \(call) $0) }",
        "    sleep: @escaping Sleep = { duration in try await \(call) duration) }",
        "    timer: Timer = { (wait: Duration) in\n        try? await \(call) wait)\n    }",
        "    let nap = {\n        try await \(call) $0)\n    }",
        "        self.sleeper = { try await \(call) $0) }",
    ]
    for sample in forbidden {
        #expect(sleepingClosureValues(in: sample).count == 1, "not found: \(sample)")
    }
    let allowed = [
        "    task = Task { try? await \(call) .seconds(1)) }",
        "    Task {\n        try? await \(call) delay)\n    }",
        "    public func sleep(for duration: Duration) async throws { try await \(call) duration) }",
        "    sleeper: @escaping Sleeper = { try await TaskSleep.sleepThrowing(for: $0) }",
        "    // sleeper: @escaping Sleeper = { try await \(call) $0) }",
        "    if wait == { try await \(call) $0) } {}",
        "    FakeEngine(sleeper: { try await \(call) $0) })",
        "        self.sleeper = sleeper ?? { try await \(call) $0) }",
    ]
    for sample in allowed {
        #expect(sleepingClosureValues(in: sample).isEmpty, "flagged: \(sample)")
    }
}

@Test func theDefaultArgumentDetectorFindsAwaitingDefaultsOnly() {
    let forbidden = [
        "        sleeper: @escaping Sleeper = { try await TaskSleep.sleepThrowing(for: $0) }",
        "        timer: @escaping Timer = { await JSONRPCConnection.sleep(for: $0) },",
        "    init(clock: Clock = SystemClock(), wait: Wait = { try await Task.sleep(for: $0) }) {}",
        "        poll: @escaping Poll = { engine in\n            await engine.status()\n        }",
    ]
    for sample in forbidden {
        #expect(asyncClosureDefaults(in: sample).count == 1, "not found: \(sample)")
    }
    let allowed = [
        // A stored timer: the brief's rule covers it when it calls Task.sleep(for:).
        "    var callTimer: JSONRPCConnection.Timer = { await JSONRPCConnection.sleep(for: $0) }",
        "    private let sleeper: Sleeper = { try await TaskSleep.sleepThrowing(for: $0) }",
        // A synchronous default.
        "        now: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now },",
        // Built in the body, from an optional.
        "        self.sleeper = sleeper ?? { try await TaskSleep.sleepThrowing(for: $0) }",
        "        sleeper: Sleeper? = nil",
        // A local.
        "        let wait: Wait = { await gate.open() }",
        // A name that only contains `await`.
        "        label: String = { awaitingReply }()",
    ]
    for sample in allowed {
        #expect(asyncClosureDefaults(in: sample).isEmpty, "flagged: \(sample)")
    }
}

@Test func noAsyncClosureDefaultAndNoClosureValueCallsTaskSleepFor() throws {
    let files = productSwiftFiles()
    #expect(files.count > 150, "the product files were not read: \(files.count)")
    #expect(files.contains("Packages/GlintEngines/Sources/GlintEngines/Fake/FakeEngine.swift"))
    #expect(files.contains { $0.hasPrefix("App/") })
    #expect(files.contains("Practice/main.swift"))
    var sleeping: [String] = []
    var defaults: [String] = []
    for path in files {
        let source = try String(contentsOf: repositoryRoot.appendingPathComponent(path), encoding: .utf8)
        for (line, text) in sleepingClosureValues(in: source) {
            sleeping.append("\(path) (code line \(line)): \(text)")
        }
        for (line, text) in asyncClosureDefaults(in: source) {
            defaults.append("\(path) (code line \(line)): \(text)")
        }
    }
    #expect(sleeping.isEmpty, "call TaskSleep instead:\n\(sleeping.joined(separator: "\n"))")
    #expect(defaults.isEmpty,
            "take an optional and build the closure in the body:\n\(defaults.joined(separator: "\n"))")
}

/// Two sleeps that are not closure values but were moved with them: the
/// default `SystemClock` every GlintAccess seam is built with, and
/// `JSONRPCConnection`'s timer, which the history started in.
@Test func theClockAndTheCallTimerSleepThroughTaskSleep() throws {
    func code(_ path: String) throws -> [String] {
        codeLines(of: try String(contentsOf: repositoryRoot.appendingPathComponent(path), encoding: .utf8))
    }
    let clock = try code("Packages/GlintAccess/Sources/GlintAccess/Clock.swift")
    let systemClock = clock.drop { !$0.contains("struct SystemClock") }
    #expect(!systemClock.isEmpty, "Clock.swift has no SystemClock")
    #expect(systemClock.contains { $0.contains("TaskSleep.sleepThrowing(for:") })
    #expect(!clock.contains { $0.contains(forbiddenCall) }, "SystemClock sleeps through Task.sleep(for:)")

    let connection = try code("Packages/GlintEngines/Sources/GlintEngines/JSONRPC/JSONRPCConnection.swift")
    guard let start = connection.firstIndex(where: { $0.contains("static func sleep(for duration: Duration)") })
    else {
        Issue.record("JSONRPCConnection has no sleep(for:)")
        return
    }
    let body = connection[start...].prefix(4).joined(separator: " ")
    #expect(body.contains("TaskSleep.sleep(for: duration)"), "JSONRPCConnection.sleep does not forward: \(body)")
}

/// Every `Task` sleep in the product is on the **continuous** clock: the one
/// `SystemClock.now()` reads, `Task.sleep(for:)`'s default, and what every
/// timer here ran on before M6b — except `JSONRPCConnection`'s call timer,
/// moved to `Task.sleep(nanoseconds:)` on 2026-10-07 for a crash its form
/// turned out not to cause. That form is on the **uptime** clock: the
/// runtime enqueues it with `dispatch_time(DISPATCH_TIME_NOW, …)`, so time
/// the Mac spends asleep does not count (M6b review, from this Mac's
/// `libswift_Concurrency.dylib`). M6b's first `TaskSleep` used it and moved
/// five timers onto that clock unannounced. The two clocks differ only
/// across a system sleep, which no test can cause, so this reads the source.
///
/// Since the M6b review each entry hands the continuous clock to a generic
/// twin, which sleeps on the clock it is given — the seam `TaskSleepTests`
/// holds the zero guard and the clamp through. So the entries are read for
/// `on: .continuous`, and the twins for sleeping, clamped, on their clock.
@Test func everyTaskSleepIsOnTheContinuousClock() throws {
    let taskSleep = codeLines(of: try String(
        contentsOf: repositoryRoot.appendingPathComponent("Packages/GlintCore/Sources/GlintCore/TaskSleep.swift"),
        encoding: .utf8))
    /// The body of the function whose declaration holds `signature`, from
    /// the first `{` on or after that line — a `where` clause may wrap.
    func body(of signature: String) -> String? {
        guard let index = taskSleep.firstIndex(where: { $0.contains(signature) }),
              let open = taskSleep[index...].firstIndex(where: { $0.contains("{") }),
              let brace = taskSleep[open].firstIndex(of: "{")
        else { return nil }
        return closure(at: brace, line: open, in: taskSleep)
    }
    for (signature, forward) in [
        ("static func sleep(for duration: Duration) async {", "sleep(for: duration, on: .continuous)"),
        ("static func sleepThrowing(for duration: Duration) async throws {",
         "sleepThrowing(for: duration, on: .continuous)"),
    ] {
        guard let body = body(of: signature) else {
            Issue.record("TaskSleep has no `\(signature)`")
            continue
        }
        #expect(body.contains(forward), "`\(signature)` does not sleep on the continuous clock: \(body)")
    }
    for twin in ["static func sleep<C: Clock>(for duration: Duration, on clock: C)",
                 "static func sleepThrowing<C: Clock>(for duration: Duration, on clock: C)"] {
        guard let body = body(of: twin) else {
            Issue.record("TaskSleep has no `\(twin)`")
            continue
        }
        #expect(body.contains("Task.sleep(for: min(duration, longest), clock: clock)"),
                "`\(twin)` does not sleep, clamped, on the clock it is given: \(body)")
    }

    let otherClocks = ["Task.sleep" + "(nanoseconds:", "Suspending" + "Clock", "clock: ." + "suspending"]
    var found: [String] = []
    for path in productSwiftFiles() {
        let lines = codeLines(of: try String(contentsOf: repositoryRoot.appendingPathComponent(path),
                                             encoding: .utf8))
        for (index, line) in lines.enumerated() where otherClocks.contains(where: line.contains) {
            found.append("\(path) (code line \(index + 1)): \(line.trimmingCharacters(in: .whitespaces))")
        }
    }
    #expect(found.isEmpty, "a sleep on another clock than the continuous one:\n\(found.joined(separator: "\n"))")
}
