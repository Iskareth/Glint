//  LaunchOrderGrepTests.swift — the App half of the warm voice's launch order
//  (lane B's race, stage-3 seam 8 and review finding 4).
//
//  The warm process should start with the active voice's system prompt. The
//  engine half — the preference handed over and the warm, back to back on the
//  engine's actor — is GlintEngines' `aWarmAskedWithAPreferenceSpawnsWithIt`.
//  The App half is four synchronous steps, in this order, with no `Task` or
//  `await` between them: `AppDelegate` runs `voices.launch()` before it starts
//  the warm's task; `VoiceWiring.launch` prefers the warm prompt; that calls
//  `EngineRegistry.preferSystemPrompt`, which stores it at once; and
//  `warmCurrent` reads the stored prompt before its first `await`. Any one of
//  them put back inside a `Task` races the warm again — lane B's original
//  bug — and every other test stays green, because `App/` has no test target
//  (CLAUDE.md). So the rule is held here, by reading the files, as
//  `AppSplitGrepTests` holds the `+Request` boundary.

import Foundation
import Testing

/// The lines of the first `func name(` in `lines`, from its declaration to
/// its closing brace, each with the brace depth it starts at: 0 for the
/// declaration, 1 for a line in the function's own block, more for a line
/// inside a closure — a `Task { … }` — or a nested block. Braces in strings
/// count too, which none of the functions read here has.
func functionBody(_ name: String, in lines: [String]) -> [(line: String, depth: Int)] {
    guard let start = lines.firstIndex(where: { $0.contains("func \(name)(") }) else { return [] }
    var body: [(line: String, depth: Int)] = []
    var depth = 0
    var opened = false
    for line in lines[start...] {
        body.append((line, depth))
        let opens = line.filter { $0 == "{" }.count
        let closes = line.filter { $0 == "}" }.count
        depth += opens - closes
        opened = opened || opens > 0
        if opened, depth <= 0 { break }
    }
    return body
}

/// The brace depth at which `needle` first appears in `body`: the depth its
/// line starts at, plus the braces opened before it on that line — so a call
/// wrapped in a one-line `Task { … }` counts as inside the closure. Nil when
/// it does not appear.
func depth(of needle: String, in body: [(line: String, depth: Int)]) -> Int? {
    for entry in body {
        guard let range = entry.line.range(of: needle) else { continue }
        let before = entry.line[..<range.lowerBound]
        return entry.depth + before.filter { $0 == "{" }.count - before.filter { $0 == "}" }.count
    }
    return nil
}

/// The repository root, from this file's own path:
/// `Packages/GlintUI/Tests/GlintUITests/LaunchOrderGrepTests.swift`.
private let checkoutRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

private func appLines(_ path: String) throws -> [String] {
    let source = try String(contentsOf: checkoutRoot.appendingPathComponent(path), encoding: .utf8)
    let lines = codeLines(of: source)
    #expect(lines.count > 20, "\(path) was not read: \(lines.count) code lines")
    return lines
}

/// `AppDelegate` loads the voices — and with them the warm preference —
/// synchronously, in its launch's own block, before the line that warms.
@Test func theVoicesLoadBeforeTheLaunchWarm() throws {
    let body = functionBody("applicationDidFinishLaunching", in: try appLines("App/AppDelegate.swift"))
    let launch = body.firstIndex { $0.line.contains("coordinator.voices.launch()") }
    let warm = body.firstIndex { $0.line.contains("warmCurrent()") }
    let launchLine = try #require(launch, "AppDelegate no longer loads the voices at launch")
    let warmLine = try #require(warm, "AppDelegate no longer warms at launch")
    #expect(launchLine < warmLine, "the voices load after the launch warm is asked for")
    #expect(depth(of: "coordinator.voices.launch()", in: body) == 1,
            "the voices load inside a closure: \(body[launchLine].line)")
}

/// `VoiceWiring` prefers the warm prompt synchronously at launch, and its
/// preference reaches the registry with no task or `await` in between.
@Test func theVoicePreferenceIsHandedOverSynchronously() throws {
    let lines = try appLines("App/Wiring/VoiceWiring.swift")
    let launch = functionBody("launch", in: lines)
    let prefer = try #require(depth(of: "preferWarmPrompt(", in: launch),
                              "VoiceWiring.launch no longer prefers the warm prompt")
    #expect(prefer == 1, "the launch's preference runs inside a closure")

    let wiring = functionBody("preferWarmPrompt", in: lines)
    let call = try #require(depth(of: "preferSystemPrompt(", in: wiring),
                            "preferWarmPrompt no longer tells the registry")
    #expect(call == 1, "the registry is told inside a closure")
    #expect(!wiring.contains { $0.line.contains("await") || $0.line.contains("Task") },
            "preferWarmPrompt waits before the registry is told")
}

/// The registry stores the preference at once, and the warm reads it before
/// anything is awaited, so a warm asked for after the preference carries it.
@Test func theRegistryHoldsThePreferenceForTheNextWarm() throws {
    let lines = try appLines("App/EngineRegistry.swift")
    let prefer = functionBody("preferSystemPrompt", in: lines)
    let declaration = try #require(prefer.first, "EngineRegistry.preferSystemPrompt is gone")
    #expect(!declaration.line.contains("async"), "preferSystemPrompt is async again: \(declaration.line)")
    #expect(depth(of: "preferredSystemPrompt =", in: prefer) == 1,
            "preferSystemPrompt no longer stores the preference in its own block")
    #expect(!prefer.contains { $0.line.contains("Task") || $0.line.contains("await") })

    let warm = functionBody("warmCurrent", in: lines)
    let read = try #require(warm.firstIndex { $0.line.contains("preferredSystemPrompt") },
                            "warmCurrent no longer reads the preference")
    let firstAwait = try #require(warm.firstIndex { $0.line.contains("await") }, "warmCurrent awaits nothing")
    #expect(read < firstAwait, "warmCurrent awaits before it reads the preference")
    #expect(warm[firstAwait].line.contains("warm(model:"), "the warm's own call is not the first await")
}

/// The check finds what it is looking for: a call wrapped in a `Task` sits
/// deeper than the function's own block — on its own line or on the
/// closure's one line — a one-line closure does not hide the line after it,
/// and the body ends at its closing brace.
@Test func theDepthCheckSeesAClosure() {
    let lines = codeLines(of: """
    func launch() {
        library.onChange = { [weak self] in self?.changed() }
        preferWarmPrompt(for: voice)
        Task { @MainActor in
            preferWarmPrompt(for: task)
        }
        Task { @MainActor in preferWarmPrompt(for: oneLine) }
    }
    func next() {
        preferWarmPrompt(for: other)
    }
    """)
    let body = functionBody("launch", in: lines)
    #expect(body.map(\.depth) == [0, 1, 1, 1, 2, 2, 1, 1])
    #expect(depth(of: "preferWarmPrompt(for: voice)", in: body) == 1)
    #expect(depth(of: "preferWarmPrompt(for: task)", in: body) == 2)
    #expect(depth(of: "preferWarmPrompt(for: oneLine)", in: body) == 2)
    #expect(depth(of: "self?.changed()", in: body) == 2)
    #expect(depth(of: "preferWarmPrompt(for: other)", in: body) == nil)
    #expect(functionBody("missing", in: lines).isEmpty)
}
