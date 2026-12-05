//  IdleSampleScriptTests.swift — what `Tools/idle-sample.sh` reports (M6b;
//  the M6b review, findings 8 and 9).
//
//  Two things the review found the script got wrong:
//
//    · **IDLEW was a lifetime total.** `top`'s default mode prints a
//      process's idle wake-ups counted from its start — measured on macOS
//      15.7, a stand-in up for 17 hours read 86 447 and rising — and the
//      script averaged that as if it were one sample's count: a Glint up for
//      a day reported a mean in the millions whatever it did while sampled.
//      The column is now each sample's count less the one before, the
//      dropped first sample the baseline, labelled with the interval it
//      covers.
//    · **A failure read as "not idle".** `--interval 0.5` passed the check,
//      `top -s` refused it, and under `set -e` the script ended with top's
//      status, 1 — the not-idle code — with no table, verdict or message.
//      Counts are now whole numbers above 0 or a usage error (64), and a
//      `top` that fails is exit 3, with its first line.
//
//  The script runs for real here, with a stand-in `top` first on `PATH` that
//  prints a table of known counts in the shape macOS's prints (a `+` after a
//  counter that grew), and refuses an interval that is not a whole number as
//  macOS's does. The process sampled is a `sleep` these tests start and end
//  themselves — never Glint.

import Foundation
import Testing

/// The repository root: `Packages/GlintCore/Tests/GlintCoreTests/<this>`.
private let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintCoreTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintCore
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

private let script = repositoryRoot.appendingPathComponent("Tools/idle-sample.sh")

private struct Run {
    let status: Int32
    let output: String
}

/// A folder holding the stand-in `top`, and what it prints.
private struct FakeTop {
    let directory: URL

    /// `top` as the script calls it: records each call, refuses a `-s` that
    /// is not a whole number (measured: macOS's prints "invalid argument
    /// for sleep interval (not an integer)" and exits 1), and otherwise
    /// prints `table`.
    init(table: String) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-idle-sample-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try table.write(to: directory.appendingPathComponent("table"), atomically: true, encoding: .utf8)
        let top = directory.appendingPathComponent("top")
        try """
        #!/bin/bash
        here="$(dirname "$0")"
        echo "$*" >> "$here/calls"
        while [ $# -gt 0 ]; do
            if [ "$1" = -s ]; then
                case "$2" in ''|*[!0-9]*)
                    echo "invalid argument for sleep interval (not an integer): $2" >&2
                    exit 1 ;;
                esac
            fi
            shift
        done
        cat "$here/table"

        """.write(to: top, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: top.path)
    }

    /// Every call the script made to `top`, one line each.
    var calls: [String] {
        let text = (try? String(contentsOf: directory.appendingPathComponent("calls"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

/// Runs the script with `arguments`, the stand-in `top` first on `PATH`,
/// stdin closed.
private func idleSample(_ arguments: [String], top: FakeTop) throws -> Run {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [script.path] + arguments
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = top.directory.path + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
    process.environment = environment
    process.standardInput = FileHandle.nullDevice
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return Run(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
}

/// A `sleep` to sample, ended when `body` returns.
private func withStandIn<T>(_ body: (Int32) throws -> T) throws -> T {
    let sleeper = Process()
    sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
    sleeper.arguments = ["60"]
    sleeper.standardInput = FileHandle.nullDevice
    try sleeper.run()
    defer {
        sleeper.terminate()
        sleeper.waitUntilExit()
    }
    return try body(sleeper.processIdentifier)
}

/// One sample as macOS's `top -l … -stats pid,command,cpu,idlew,mem` prints
/// it: the header lines, then a row per process.
private func sample(_ rows: [String]) -> String {
    """
    Processes: 612 total, 3 running, 609 sleeping, 3021 threads
    2026/10/20 10:54:02
    Load Avg: 3.41, 5.49, 6.33

    PID    COMMAND %CPU IDLEW  MEM
    \(rows.joined(separator: "\n"))

    """
}

// MARK: - Idle wake-ups per sample (finding 8)

@Test func idleWakeUpsAreCountedPerSampleNotSinceTheProcessStarted() throws {
    try withStandIn { pid in
        // The stand-in, up a long while: 1 534 028 wake-ups before the first
        // sample, then 13, 14 and 5 in the three kept. A second process
        // first appears in the third sample — no baseline there — and wakes
        // 7 times by the fourth.
        let late = "424242"
        let table = [
            sample(["\(pid)  sleep   0.0  1534028  572K"]),
            sample(["\(pid)  sleep   0.2  1534041+ 572K"]),
            sample(["\(pid)  sleep   0.1  1534055+ 572K", "\(late) helper  0.0  500  1024K"]),
            sample(["\(pid)  sleep   0.3  1534060+ 576K", "\(late) helper  0.4  507+ 1024K"]),
        ].joined()
        let top = try FakeTop(table: table)
        defer { top.remove() }

        let run = try idleSample(["--pid", "\(pid)", "--samples", "3", "--interval", "2"], top: top)
        #expect(run.status == 0, "the script failed: \(run.output)")
        #expect(top.calls.count == 1 && top.calls.first?.contains("-l 4 -s 2") == true,
                "the premise: one top call, four samples two seconds apart: \(top.calls)")

        let lines = run.output.split(separator: "\n").map(String.init)
        #expect(lines.contains { $0.contains("IDLEW/2s mean") && $0.contains("IDLEW/2s peak") },
                "the column does not say what it counts: \(run.output)")
        let row = lines.first { $0.hasPrefix("\(pid) ") }?.split(separator: " ").map(String.init) ?? []
        // PID, COMMAND, CPU mean, CPU peak, IDLEW mean, IDLEW peak, MEM.
        #expect(row.count == 7, "no row for the stand-in: \(run.output)")
        #expect(row.dropFirst(4).first == "10.7", "the stand-in's wake-ups per sample: \(row)")
        #expect(row.dropFirst(5).first == "14", "the stand-in's busiest sample: \(row)")
        #expect(row.last == "576K", "memory is the last sample's, as it was: \(row)")
        let lateRow = lines.first { $0.hasPrefix("\(late) ") }?.split(separator: " ").map(String.init) ?? []
        #expect(lateRow.dropFirst(4).first == "7.0" && lateRow.dropFirst(5).first == "7",
                "a process with no baseline in its first sample: \(lateRow)")
        // Per sample, the tree: 13, 14 (the late one has no figure yet), 5 + 7.
        #expect(run.output.contains("13.0 idle wake-ups per 2 s"), "the tree's line: \(run.output)")
        #expect(!run.output.contains("1534"), "a lifetime count reached the report: \(run.output)")
    }
}

// MARK: - Counts and failures (finding 9)

@Test func aCountThatIsNotAWholeNumberAboveZeroIsAUsageError() throws {
    try withStandIn { pid in
        let top = try FakeTop(table: sample(["\(pid)  sleep   0.0  0  572K"]))
        defer { top.remove() }
        let refused: [(String, String)] = [
            ("--interval", "0.5"), ("--interval", "1.0"), ("--interval", "0"), ("--interval", "abc"),
            ("--interval", "-1"), ("--samples", "0"), ("--samples", "1.5"), ("--samples", "x"),
        ]
        for (option, value) in refused {
            let run = try idleSample(["--pid", "\(pid)", option, value], top: top)
            #expect(run.status == 64, "\(option) \(value): exit \(run.status), \(run.output)")
            #expect(run.output.contains("\(option) takes") && run.output.contains("(not \(value))"),
                    "\(option) \(value) said nothing of what it takes: \(run.output)")
        }
        #expect(top.calls.isEmpty, "top was run on a refused count: \(top.calls)")

        // A leading zero is still the number it reads as.
        let run = try idleSample(["--pid", "\(pid)", "--samples", "01", "--interval", "02"], top: top)
        #expect(top.calls.last?.contains("-l 2 -s 2") == true, "01 and 02: \(top.calls), \(run.output)")
    }
}

@Test func aTopThatFailsIsNotANotIdleVerdict() throws {
    try withStandIn { pid in
        let top = try FakeTop(table: "")
        defer { top.remove() }
        // A `top` that fails whatever it is asked: the script's own checks
        // pass, and the failure is top's.
        try """
        #!/bin/bash
        echo "$*" >> "$(dirname "$0")/calls"
        echo "top: something went wrong" >&2
        exit 1

        """.write(to: top.directory.appendingPathComponent("top"), atomically: true, encoding: .utf8)
        let run = try idleSample(["--pid", "\(pid)", "--samples", "1", "--interval", "1"], top: top)
        #expect(top.calls.count == 1, "the premise: top was run: \(run.output)")
        #expect(run.status == 3, "a failed top came back as exit \(run.status), not 3: \(run.output)")
        #expect(run.output.contains("top failed: top: something went wrong"), "no reason given: \(run.output)")
        #expect(!run.output.contains("verdict"), "a verdict without a sample: \(run.output)")
    }
}
