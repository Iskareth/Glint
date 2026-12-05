//  ClaudeCodeWatchScriptTests.swift — `Tools/claude-code-watch.sh` exits 0
//  only on a report that says Glint would accept the CLI.
//
//  `swift test --filter` with a filter that matches nothing exits 0, having
//  run nothing (the review of 2026-11-17 measured it), so a green `swift
//  test` is never enough: no report, or one that does not say "accept", is
//  red. The script runs here with a stand-in `swift` (its `SWIFT` variable)
//  that writes whatever report a case needs — never the real suite, never
//  `claude`.

import Foundation
import Testing
@testable import GlintEngines

@Suite("Tools/claude-code-watch.sh exits 0 only on an accepting report", .serialized)
struct ClaudeCodeWatchScriptTests {
    static var script: URL {
        LocalCaptures.repositoryRoot.appending(path: "Tools").appending(path: "claude-code-watch.sh")
    }

    /// A stand-in `swift`: checks it was asked for the gated test, writes
    /// `report` (none when `nil`) where the script said, exits `status`.
    static func run(report: String?, status: Int32) async throws -> Int32 {
        let folder = try RealProcess.temporaryFolder("watch-script")
        let write = report.map { "printf '%s\\n' \(RealProcess.quoted($0)) > \"$GLINT_CLAUDE_WATCH_REPORT\"" } ?? ":"
        let swift = try RealProcess.script("""
        [ "$1" = "test" ] && [ "$3" = "ClaudeCodeWatchTests/theInstalledClaudeCodeIsOneGlintAccepts" ] || exit 70
        [ "$GLINT_CLAUDE_WATCH" = "1" ] || exit 71
        \(write)
        exit \(status)
        """, named: "swift", in: folder)
        let spec = RealProcess.spec("/bin/sh", [Self.script.path],
                                    environment: ["PATH": "/usr/bin:/bin", "SWIFT": swift.path,
                                                  "TMPDIR": FileManager.default.temporaryDirectory.path],
                                    in: folder)
        let result = try await FoundationProcessHost().run(spec, timeout: .seconds(60))
        return result.status
    }

    static let accepting = "# Claude Code watch — Claude Code 9.9.9\n\n**Glint would accept this Claude Code.**"
    static let adapted = accepting + "\n\n" + ClaudeCodeWatch.adaptedMarker
    static let refusing = "# Claude Code watch — Claude Code 9.9.9\n\n**Glint would refuse this Claude Code** — …"

    /// Nothing ran — the stand-in exits 0 and writes no report, as a filter
    /// matching no test does — and the script is red. Mutation: drop the
    /// missing-report exit — this goes red.
    @Test(.timeLimit(.minutes(1))) func noReportIsRedEvenWhenSwiftTestPasses() async throws {
        #expect(try await Self.run(report: nil, status: 0) == 1)
    }

    /// A report that does not say "accept" is red even with a green suite;
    /// a red suite is red whatever the report says; only both together pass.
    /// Mutation: drop the final `grep` — the second row goes red.
    @Test(.timeLimit(.minutes(1))) func onlyAnAcceptingReportAndAGreenSuitePass() async throws {
        #expect(try await Self.run(report: Self.accepting, status: 0) == 0)
        #expect(try await Self.run(report: Self.refusing, status: 0) == 1)
        #expect(try await Self.run(report: Self.refusing, status: 1) == 1)
        #expect(try await Self.run(report: Self.accepting, status: 1) == 1)
    }

    /// Lane A: an adapted run is an accepted one — exit 0 — and a refused
    /// run that somehow carried the marker is still red.
    @Test(.timeLimit(.minutes(1))) func anAdaptedRunIsAccepted() async throws {
        #expect(try await Self.run(report: Self.adapted, status: 0) == 0)
        #expect(try await Self.run(report: Self.refusing + "\n\n" + ClaudeCodeWatch.adaptedMarker, status: 0) == 1)
    }
}
