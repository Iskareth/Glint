//  SettingsSeamTests.swift — what Settings › AI and Choose your AI may ask an
//  engine for (M6a, D24, D26, D45), and what asking may never do.
//
//  `installation()` is shown on tiles and on the card of the engine the user
//  is not using, so it must cost nothing: no provider binary, and above all
//  no `codex app-server`, which a status check would start. A host that
//  records every launch — and refuses them all — is the oracle; `status()` on
//  the same host shows that it would have seen one.

import Darwin
import Foundation
import GlintCore
import Testing
@testable import GlintEngines

/// Records every launch and refuses it: nothing a test here does may run.
private final class LaunchRecorder: ProcessHost, @unchecked Sendable {
    struct Refused: Error {}
    private let lock = NSLock()
    private var recorded: [SpawnSpec] = []

    var specs: [SpawnSpec] { lock.withLock { recorded } }

    /// Whether any launch was of a provider: its binary, or `app-server`.
    var launchedAProvider: Bool {
        specs.contains { spec in
            ["claude", "codex"].contains(spec.executable.lastPathComponent) || spec.arguments.contains("app-server")
        }
    }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        lock.withLock { recorded.append(spec) }
        throw Refused()
    }
}

private enum Seams {
    static func claude(host: any ProcessHost = LaunchRecorder(), locator: CLILocator,
                       shell: LoginShell = LoginShell(host: LaunchRecorder())) -> ClaudeCodeEngine
    {
        ClaudeCodeEngine(host: host, locator: locator, shell: shell,
                         configuration: .init(paths: ClaudeTestbed.paths(), statusTimeout: .seconds(2),
                                              respawnBackoff: [.zero]))
    }

    static func codex(host: any ProcessHost = LaunchRecorder(), locator: CLILocator,
                      shell: LoginShell = LoginShell(host: LaunchRecorder())) -> CodexEngine
    {
        CodexEngine(host: host, locator: locator, shell: shell,
                    configuration: .init(paths: CodexTestbed.paths(), clientVersion: "0.4.0-test",
                                         requestTimeout: .seconds(2), statusTimeout: .seconds(2),
                                         respawnBackoff: [.zero]))
    }

    /// A locator whose known paths hold `found`, and whose login shell
    /// answers as `shell` says.
    static func locator(knownPath found: String? = nil,
                        shell: CLILocator.LoginShellLookup? = nil) -> CLILocator
    {
        CLILocator(fileProbe: CLILocator.FileProbe { path in found.map { path.hasSuffix($0) } ?? false },
                   loginShell: shell)
    }

    /// Both engines, over the same locator, as `any Engine`.
    static func both(_ locator: CLILocator) -> [any Engine] {
        [claude(locator: locator), codex(locator: locator)]
    }
}

// MARK: - installation()

@Test func aKnownPathIsFound() async {
    #expect(await Seams.claude(locator: Seams.locator(knownPath: "/.local/bin/claude")).installation() == .found)
    #expect(await Seams.codex(locator: Seams.locator(knownPath: "/opt/homebrew/bin/codex")).installation() == .found)
}

@Test func nothingOnAnyPathIsNotFound() async {
    // No login shell wired, and a shell that answered with no such tool.
    for locator in [Seams.locator(), Seams.locator(shell: { _ in nil })] {
        for engine in Seams.both(locator) {
            #expect(await engine.installation() == .notFound, "\(engine.id)")
        }
    }
}

@Test func aShellThatDidNotAnswerIsUnknown() async {
    let timedOut = Seams.locator(shell: { _ in throw LoginShell.Unavailable.timedOut(after: .seconds(10)) })
    let failed = Seams.locator(shell: { _ in throw LoginShell.Unavailable.failed(reason: "no shell") })
    for locator in [timedOut, failed] {
        for engine in Seams.both(locator) {
            #expect(await engine.installation() == .unknown, "\(engine.id)")
        }
    }
}

@Test func aToolOnTheLoginShellsPathIsFound() async {
    let locator = Seams.locator(knownPath: "/opt/nvm/bin/codex",
                                shell: { name in URL(fileURLWithPath: "/opt/nvm/bin/\(name)") })
    #expect(await Seams.codex(locator: locator).installation() == .found)
}

@Test func installationNeverSpawnsTheProvider() async {
    let claudeHost = LaunchRecorder()
    let codexHost = LaunchRecorder()
    let claudeLocator = Seams.locator(knownPath: "/.local/bin/claude")
    let codexLocator = Seams.locator(knownPath: "/.local/bin/codex")
    let claude = Seams.claude(host: claudeHost, locator: claudeLocator)
    let codex = Seams.codex(host: codexHost, locator: codexLocator)

    #expect(await claude.installation() == .found)
    #expect(await codex.installation() == .found)
    #expect(claudeHost.specs.isEmpty, "installation() launched \(claudeHost.specs.map(\.executable.path))")
    #expect(codexHost.specs.isEmpty, "installation() launched \(codexHost.specs.map(\.executable.path))")
    #expect(await claude.residentProcessIdentifiers().isEmpty)
    #expect(await codex.residentProcessIdentifiers().isEmpty)

    // The oracle can see a spawn: a status check on the same hosts asks the
    // provider — `claude auth status`, and Codex's `app-server`.
    _ = await claude.status()
    _ = await codex.status()
    #expect(claudeHost.launchedAProvider)
    #expect(codexHost.launchedAProvider)
    #expect(codexHost.specs.contains { $0.arguments.contains("app-server") })
}

@Test func theFakeEngineMirrorsItsScriptedStatus() async {
    #expect(await FakeEngine(script: .designPrototype).installation() == .found)
    #expect(await FakeEngine(script: .designPrototype, status: .notInstalled).installation() == .notFound)
    #expect(await FakeEngine(script: .designPrototype, status: .notSignedIn).installation() == .found)
    #expect(await FakeEngine(script: .designPrototype).residentProcessIdentifiers().isEmpty)
}

// MARK: - refreshEnvironment()

@Test func refreshEnvironmentRecaptures() async {
    for kind in ["claude", "codex"] {
        let shellHost = GatedShellHost()
        shellHost.open()
        let shell = LoginShell(host: shellHost, base: ["HOME": "/Users/tester"])
        // `FakeShellHost`'s answer puts /usr/bin on PATH; the tool is there.
        let probe = CLILocator.FileProbe { $0 == "/usr/bin/\(kind)" }
        let locator = CLILocator(fileProbe: probe, loginShell: { name in
            try await shell.lookup(name, isExecutable: probe.isExecutableFile)
        })
        let engine: any Engine = kind == "claude"
            ? Seams.claude(locator: locator, shell: shell)
            : Seams.codex(locator: locator, shell: shell)

        #expect(await engine.installation() == .found, "\(kind)")
        #expect(shellHost.launches == 1, "\(kind): the first lookup captures once")
        #expect(await engine.installation() == .found)
        #expect(shellHost.launches == 1, "\(kind): a second lookup reuses the capture")

        await engine.refreshEnvironment()
        #expect(shellHost.launches == 2, "\(kind): refreshEnvironment() ran no new shell")
    }
}

// MARK: - residentProcessIdentifiers(), against a real child process

@Suite("Resident processes against fake-claude.sh", .serialized)
struct ResidentProcessTests {
    @Test(.timeLimit(.minutes(3)))
    func theWarmProcessIsResidentUntilShutdown() async throws {
        let rig = try ClaudeProcessTestbed.rig(["answer"])
        #expect(await rig.engine.residentProcessIdentifiers().isEmpty, "nothing runs before warm()")

        await rig.engine.warm()
        let process = try #require(rig.host.processes.first, "warm() spawned nothing")
        let resident = await rig.engine.residentProcessIdentifiers()
        #expect(resident == [process.processIdentifier])

        // A live reading of it, the one Settings › AI shows.
        let bytes = try #require(SystemMemoryFootprint().footprintBytes(of: process.processIdentifier))
        #expect(bytes > 0)

        await rig.engine.shutdown()
        #expect(await rig.engine.residentProcessIdentifiers().isEmpty, "shutdown() left a resident pid")
        #expect(await RealProcess.isGone(process.processIdentifier))
    }
}
