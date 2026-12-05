//  LoginShellRecaptureTests.swift — `Check again`'s fresh login-shell capture
//  (ENGINES §3.2, M6a D26): one shell per call, a capture under way joined
//  rather than doubled (CLAUDE.md pattern 5), and the last good environment
//  kept until a new one answers.
//
//  In memory: `GatedShellHost` answers only once the test opens it, so a
//  capture can be held "under way" for as long as the test needs.

import Foundation
import Testing
@testable import GlintEngines

/// A login shell that answers each launch with the next `PATH` in its list
/// (the last repeats), or fails to launch when that entry is nil.
private final class ChangingShellHost: ProcessHost, @unchecked Sendable {
    private let lock = NSLock()
    private var paths: [String?]
    private var launched = 0

    init(_ paths: [String?]) { self.paths = paths }

    var launches: Int { lock.withLock { launched } }

    func launch(_: SpawnSpec) throws -> any RunningProcess {
        let path = lock.withLock { () -> String? in
            launched += 1
            return paths.count > 1 ? paths.removeFirst() : paths[0]
        }
        guard let path else { throw POSIXError(.ENOENT) }
        let process = FakeClaudeProcess()
        let body = "\u{0}\(LoginShell.marker)\u{0}PATH=\(path)\u{0}HOME=/Users/tester\u{0}"
        process.emit([body])
        process.exit(0)
        return process
    }
}

private func makeShell(_ host: any ProcessHost) -> LoginShell {
    LoginShell(host: host, configuration: .init(timeout: .seconds(5)), base: ["HOME": "/Users/tester"])
}

/// Polls until `condition` holds or `limit` passes.
private func eventually(_ limit: Duration = .seconds(10), _ condition: () async -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + limit
    while clock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return await condition()
}

@Test func aRecaptureDuringACaptureJoinsIt() async {
    let host = GatedShellHost()
    let shell = makeShell(host)

    // The run's first capture, held under way.
    let first = Task { await shell.environment() }
    #expect(await eventually { host.launches == 1 }, "the first capture never started")

    let again = Task { await shell.recapture() }
    #expect(await eventually { await shell.joinedCaptures == 1 }, "the re-capture did not join")
    #expect(host.launches == 1, "a second shell started while one was running")

    host.open()
    _ = await first.value
    await again.value
    #expect(host.launches == 1)
    #expect(await shell.capturesStarted == 1)
}

@Test func aRecaptureAfterACaptureRunsExactlyOneMore() async {
    let host = ChangingShellHost(["/usr/bin:/bin", "/opt/nvm/bin:/usr/bin:/bin"])
    let shell = makeShell(host)

    #expect(await shell.environment()["PATH"] == "/usr/bin:/bin")
    #expect(await shell.environment()["PATH"] == "/usr/bin:/bin")
    #expect(host.launches == 1)

    await shell.recapture()
    #expect(host.launches == 2, "a re-capture ran \(host.launches - 1) shells")
    #expect(await shell.environment()["PATH"] == "/opt/nvm/bin:/usr/bin:/bin", "the new PATH was not kept")
    #expect(host.launches == 2, "reading after a re-capture started another shell")

    await shell.recapture()
    #expect(host.launches == 3)
}

@Test func aFailedRecaptureKeepsTheLastGoodEnvironment() async {
    let host = ChangingShellHost(["/opt/nvm/bin:/usr/bin:/bin", nil])
    let shell = makeShell(host)

    #expect(await shell.environment()["PATH"] == "/opt/nvm/bin:/usr/bin:/bin")
    await shell.recapture()
    #expect(host.launches == 2)
    #expect(await shell.environment()["PATH"] == "/opt/nvm/bin:/usr/bin:/bin",
            "a re-capture that failed replaced a working PATH with the fallback")
}

@Test func aRecaptureAsTheFirstCaptureIsTheCapture() async {
    let host = ChangingShellHost(["/usr/local/bin:/usr/bin"])
    let shell = makeShell(host)
    await shell.recapture()
    #expect(host.launches == 1)
    #expect(await shell.environment()["PATH"] == "/usr/local/bin:/usr/bin")
    #expect(host.launches == 1)
}
