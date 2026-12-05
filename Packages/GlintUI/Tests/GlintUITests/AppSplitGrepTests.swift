//  AppSplitGrepTests.swift — the `+Request` / `+Turns` boundary in App (M5).
//
//  M5 split `Coordinator` into files that each have one owner in stage 2.
//  The turn in flight — its stream, watchdog, engine, token, hand-over,
//  activity clock and the session ending it waits behind — is read and written
//  only in `Coordinator.swift` and `Coordinator+Turns.swift`, which the
//  conversations lane (C) rebuilds around `RunBook`. `Coordinator+Request.swift`
//  is the actions lane's (A1): it says what a turn is and hands it over, and it
//  must not reach into the turn's running state — or C's rebuild breaks code it
//  cannot see, and a turn's state has two writers again.
//
//  `App/` has no test target (CLAUDE.md), so the rule is held here, by reading
//  the file. Comment lines are skipped: a field may be named in prose.

import Foundation
import Testing

/// The repository root, from this file's own path:
/// `Packages/GlintUI/Tests/GlintUITests/AppSplitGrepTests.swift`.
private let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

/// The turn-state fields of M4's `Coordinator`, and the names lane C gives
/// them: the book and the run on screen; the runs it knows and their
/// numbering; the book's own event queue; and the lanes' quiescence — the
/// waiters for a quiet engine, the self-test queued in its lane, and the
/// flush that releases them (Coordinator.swift's turn-state block, written
/// only there and in `+Turns`). A whole word, in strings too: a log line in
/// `+Request` saying "runs" is reworded rather than let through, which keeps
/// the check a plain one.
let turnStateFields = [
    "streamTask", "watchdog", "turnEngine", "turnToken", "handedOver", "lastActivity", "sessionEnding",
    "runBook", "attachedRun", "detachedRuns",
    "runs", "lastRunNumber", "pendingBookEvents", "applyingBook",
    "quiescentWaiters", "exclusiveWaiters", "exclusiveQueued", "quiescentFlushScheduled",
]

/// The code lines of a Swift file: comment lines dropped, and the trailing
/// comment of a code line too.
func codeLines(of source: String) -> [String] {
    source.components(separatedBy: .newlines).compactMap { line in
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.hasPrefix("//") else { return nil }
        if let range = line.range(of: "//") { return String(line[..<range.lowerBound]) }
        return line
    }
}

/// Whether `line` names `identifier` as a whole word.
func names(_ line: String, _ identifier: String) -> Bool {
    var searchStart = line.startIndex
    while let range = line.range(of: identifier, range: searchStart ..< line.endIndex) {
        let before = range.lowerBound > line.startIndex ? line[line.index(before: range.lowerBound)] : " "
        let after = range.upperBound < line.endIndex ? line[range.upperBound] : " "
        let isWord = { (character: Character) in character.isLetter || character.isNumber || character == "_" }
        if !isWord(before), !isWord(after) { return true }
        searchStart = range.upperBound
    }
    return false
}

@Test func requestNamesNoTurnStateField() throws {
    let file = repositoryRoot.appendingPathComponent("App/Coordinator+Request.swift")
    let source = try String(contentsOf: file, encoding: .utf8)
    let lines = codeLines(of: source)
    #expect(lines.count > 20, "Coordinator+Request.swift was not read: \(lines.count) code lines")
    for line in lines {
        for field in turnStateFields where names(line, field) {
            Issue.record("Coordinator+Request.swift names the turn-state field `\(field)`: \(line)")
        }
    }
}

/// The check finds what it is looking for: a line that names a field is
/// caught, one that names it only in a comment or inside a longer word is not.
@Test func theCheckSeesAFieldAndOnlyAField() {
    #expect(names("        _ = streamTask", "streamTask"))
    #expect(names("let x = self.turnEngine?.id", "turnEngine"))
    #expect(!names("let streamTasks = 1", "streamTask"))
    #expect(!names("let myWatchdog = 1", "watchdog"))
    #expect(codeLines(of: "    // streamTask is C's\n    send()").map { $0.contains("streamTask") } == [false])
    #expect(codeLines(of: "    send() // not streamTask").first?.contains("streamTask") == false)
}
