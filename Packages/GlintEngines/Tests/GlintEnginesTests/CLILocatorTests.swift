//  CLILocatorTests.swift — discovery order, tilde expansion, and the timeout.
//
//  Every test injects both seams, so nothing here touches the real filesystem
//  and nothing spawns a shell. That is the same reason the default locator has
//  no login-shell lookup in M1.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

private func probe(existing: Set<String>) -> CLILocator.FileProbe {
    CLILocator.FileProbe { path in existing.contains(path) }
}

private let neverSleeps: @Sendable (Duration) async throws -> Void = { _ in
    try await Task.sleep(for: .seconds(3600))
}

@Suite("CLILocator")
struct CLILocatorTests {
    @Test("the known paths are the spike's, in the spike's order")
    func knownPathOrder() {
        // ENGINES §3.1 / Tools/spike-claude.py CLAUDE_SEARCH_PATHS.
        #expect(CLILocator.Tool.claude.knownPaths == [
            "~/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ])
        #expect(CLILocator.Tool.codex.name == "codex")
    }

    @Test("a known path wins, and the first match wins")
    func firstKnownPathWins() async throws {
        let home = NSHomeDirectory()
        let locator = CLILocator(
            fileProbe: probe(existing: ["\(home)/.local/bin/claude", "/usr/local/bin/claude"]),
            sleeper: neverSleeps
        )
        let found = try await locator.locate(.claude).get()
        #expect(found.source == .knownPath)
        #expect(found.url.path == "\(home)/.local/bin/claude")
    }

    @Test("the tilde is expanded before the filesystem is asked")
    func tildeIsExpanded() async throws {
        // A probe that only ever sees a literal "~" would never match; the
        // spike expands, so this must too.
        let locator = CLILocator(
            fileProbe: CLILocator.FileProbe { path in !path.hasPrefix("~") && path.hasSuffix("/.local/bin/claude") },
            sleeper: neverSleeps
        )
        let found = try await locator.locate(.claude).get()
        #expect(found.url.path.hasPrefix(NSHomeDirectory()))
    }

    @Test("with no known path and no shell wired, the failure says exactly that")
    func noShellWiredInM1() async {
        let locator = CLILocator(fileProbe: probe(existing: []), sleeper: neverSleeps)
        let result = await locator.locate(.claude)

        guard case let .failure(failure) = result else {
            Issue.record("expected a failure")
            return
        }
        guard case let .loginShellNotWired(tool, searched) = failure else {
            Issue.record("expected .loginShellNotWired, got \(failure)")
            return
        }
        #expect(tool == "claude")
        #expect(searched.count == 3)
        #expect(searched.allSatisfy { !$0.hasPrefix("~") })
        #expect(failure.engineStatus == .notInstalled)
    }

    @Test("the login shell is the fallback, and its answer is verified")
    func loginShellFallback() async throws {
        let shellAnswer = "/opt/custom/bin/claude"
        let locator = CLILocator(
            fileProbe: probe(existing: [shellAnswer]),
            loginShell: { _ in URL(fileURLWithPath: shellAnswer) },
            sleeper: neverSleeps
        )
        let found = try await locator.locate(.claude).get()
        #expect(found.source == .loginShell)
        #expect(found.url.path == shellAnswer)
    }

    @Test("a shell answer that is not executable is not accepted")
    func shellAnswerMustBeExecutable() async {
        // A login shell prints noise as well as answers; the spike takes the
        // last line that is a path to a file, and verifies it.
        let locator = CLILocator(
            fileProbe: probe(existing: []),
            loginShell: { _ in URL(fileURLWithPath: "/tmp/not-a-binary") },
            sleeper: neverSleeps
        )
        guard case let .failure(failure) = await locator.locate(.claude) else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure == .notFound(
            tool: "claude",
            searched: CLILocator.Tool.claude.knownPaths.map { ($0 as NSString).expandingTildeInPath }
        ))
    }

    @Test("a shell that never answers times out instead of hanging the app")
    func loginShellTimeout() async {
        // The sleeper fires immediately, so the 10 s budget is exercised
        // without spending it — a slow shell profile is the case this guards.
        let locator = CLILocator(
            fileProbe: probe(existing: []),
            loginShell: { _ in
                try await Task.sleep(for: .seconds(3600))
                return nil
            },
            loginShellTimeout: .seconds(10),
            sleeper: { _ in }
        )
        guard case let .failure(failure) = await locator.locate(.claude) else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure == .loginShellTimedOut(tool: "claude", seconds: 10))
        if case let .error(message) = failure.engineStatus {
            // Step 4 searches the `PATH` the shell printed; it runs no
            // `command -v`, so the sentence must not say it did.
            #expect(message == "Your login shell didn't answer within 10 s, "
                + "so Glint couldn't look for claude on its PATH.")
        } else {
            Issue.record("a timeout is not the same thing as 'not installed'")
        }
    }

    @Test("a shell that fails is reported, not swallowed")
    func loginShellFailure() async {
        struct NoShell: Error {}
        let locator = CLILocator(
            fileProbe: probe(existing: []),
            loginShell: { _ in throw NoShell() },
            sleeper: neverSleeps
        )
        guard case let .failure(failure) = await locator.locate(.claude) else {
            Issue.record("expected a failure")
            return
        }
        guard case .loginShellFailed = failure else {
            Issue.record("expected .loginShellFailed, got \(failure)")
            return
        }
    }

    @Test("a shell that answers nothing is 'not installed'")
    func loginShellFindsNothing() async {
        let locator = CLILocator(
            fileProbe: probe(existing: []),
            loginShell: { _ in nil },
            sleeper: neverSleeps
        )
        guard case let .failure(failure) = await locator.locate(.claude) else {
            Issue.record("expected a failure")
            return
        }
        guard case .notFound = failure else {
            Issue.record("expected .notFound, got \(failure)")
            return
        }
        #expect(failure.engineStatus == .notInstalled)
    }

    @Test("the login shell is not consulted when a known path matches")
    func knownPathShortCircuits() async throws {
        final class Counter: @unchecked Sendable { var calls = 0 }
        let counter = Counter()
        let home = NSHomeDirectory()
        let locator = CLILocator(
            fileProbe: probe(existing: ["\(home)/.local/bin/claude"]),
            loginShell: { _ in
                counter.calls += 1
                return nil
            },
            sleeper: neverSleeps
        )
        _ = try await locator.locate(.claude).get()
        #expect(counter.calls == 0, "paying for a login shell when the binary is on a known path is the bug")
    }
}
