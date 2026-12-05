//  MemoryDraftGrepTests.swift — App's half of "⌘S's draft is never kept or
//  repeated" (M9 lane M; THREAT-MODEL T36). `App/` has no test target, so
//  the rule is held by reading `Coordinator+Turns.swift`: the function that
//  starts the draft sets no last turn, records nothing into the conversation
//  book and is no run on screen; and the draft's stream reaches the card,
//  never the answer.

import Foundation
import Testing

private let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

/// The code lines of `name`'s body in `lines`, from its declaration to the
/// brace that closes it.
private func body(of name: String, in lines: [String]) -> [String] {
    guard let start = lines.firstIndex(where: { $0.contains("func \(name)(") }) else { return [] }
    var depth = 0
    var collected: [String] = []
    for line in lines[start...] {
        collected.append(line)
        depth += line.filter { $0 == "{" }.count - line.filter { $0 == "}" }.count
        if depth == 0, collected.count > 1 || line.contains("}") { break }
    }
    return collected
}

private func turnsFile() throws -> [String] {
    let text = try String(contentsOf: repositoryRoot.appendingPathComponent("App/Coordinator+Turns.swift"),
                          encoding: .utf8)
    return text.components(separatedBy: .newlines).filter {
        !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
    }
}

@Test func theDraftIsNeverTheLastTurnNorRecorded() throws {
    let lines = try turnsFile()
    let begin = body(of: "beginMemoryDraft", in: lines)
    #expect(begin.count > 5, "beginMemoryDraft was not found")
    let code = begin.joined(separator: "\n")
    #expect(code.contains(".requestedDraft("), "the draft is not asked for as its own kind of run")
    #expect(code.contains("isDraft: true"))
    for forbidden in ["lastTurn =", "lastTurn=", "conversations.turnStarted", "attachedRun =",
                      "beginStreaming", ".requested(id"]
    {
        #expect(!code.contains(forbidden), "beginMemoryDraft names \(forbidden)")
    }
}

@Test func theDraftsWordsReachTheCardNeverTheAnswer() throws {
    let lines = try turnsFile()
    let perform = body(of: "performDraft", in: lines).joined(separator: "\n")
    #expect(perform.contains("memory.draftArrived"), "performDraft was not found")
    for forbidden in ["session.appendDelta", "finishOnScreen", "failOnScreen", "conversations."] {
        #expect(!perform.contains(forbidden), "the draft's stream reaches \(forbidden)")
    }
    // Every run's actions go to it first when the run is a draft.
    let performAll = body(of: "perform", in: lines).joined(separator: "\n")
    #expect(performAll.contains("if run.isDraft {") && performAll.contains("performDraft(actions, for: run)"))
}

@Test func theBodyFinderReadsWhatItNames() {
    let lines = ["func a() {", "    x()", "}", "func b() {", "}"]
    #expect(body(of: "a", in: lines) == ["func a() {", "    x()", "}"])
    #expect(body(of: "c", in: lines).isEmpty)
}
