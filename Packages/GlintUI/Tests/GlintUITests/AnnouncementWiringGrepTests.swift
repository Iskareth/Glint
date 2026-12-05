//  AnnouncementWiringGrepTests.swift — the App half of DESIGN §10's
//  announcements (M6b lane A, item 8).
//
//  The rules are values in the package (`SessionModel.announceOpened`,
//  `announceApplied`, `Copy.Announcement.applied`), tested through the sink
//  in `AnnouncementTests`. `App/` has no test target (CLAUDE.md), so a rule
//  no caller calls — CLAUDE.md pattern 2 — would leave those tests green and
//  VoiceOver silent. The calls are held here by reading the files, comment
//  lines skipped, as `LaunchOrderGrepTests` holds the warm's launch order.

import Foundation
import Testing

/// The repository root, from this file's own path.
private let checkout = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

private func appCode(_ path: String) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: checkout.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 20, "\(path) was not read: \(lines.count) code lines")
    return lines
}

/// Every Swift file under `App/`, repository-relative.
private func appFiles() -> [String] {
    let root = checkout.appendingPathComponent("App")
    guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
    return walk.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        .map { String($0.path.dropFirst(checkout.path.count + 1)) }.sorted()
}

/// The lines of `body` from the one that contains `start` up to, not
/// including, the next `case` line at the same depth — one case of a
/// `switch`.
private func caseBlock(_ start: String, in body: [(line: String, depth: Int)]) -> [String] {
    guard let first = body.firstIndex(where: { $0.line.contains(start) }) else { return [] }
    let depth = body[first].depth
    var lines: [String] = []
    for entry in body[(first + 1)...] {
        let statement = entry.line.trimmingCharacters(in: .whitespaces)
        if entry.depth <= depth, statement.hasPrefix("case ") || statement.hasPrefix("default") || statement == "}" {
            break
        }
        lines.append(statement)
    }
    return lines
}

// MARK: - The popover opens

/// `presentPrompt` says the opening once, in its own block, after the
/// engine-missing check (whose card must open silently) and after the panel
/// is shown (so the focus move it follows has happened). Mutation: move the
/// call above `panel.show`, or delete it.
@Test func presentingAPromptAnnouncesItsOpeningOnce() throws {
    let body = functionBody("presentPrompt", in: try appCode("App/Coordinator+Present.swift"))
    let calls = body.indices.filter { body[$0].line.contains("session.announceOpened()") }
    #expect(calls.count == 1, "presentPrompt calls announceOpened \(calls.count) times")
    let call = try #require(calls.first)
    let show = try #require(body.firstIndex { $0.line.contains("panel.show(") }, "presentPrompt shows no panel")
    let missing = try #require(body.firstIndex { $0.line.contains("session.showEngineMissing()") },
                               "presentPrompt no longer checks for a missing engine")
    #expect(call > show, "the opening is announced before the panel is shown")
    #expect(call > missing, "the opening is announced before the engine-missing check")
    #expect(body[call].depth == 1, "the opening is announced inside a block: \(body[call].line)")
}

/// Nothing else in App says the opening: a follow-up, a re-shown error or a
/// recalled answer is not a popover opening. Mutation: call it from
/// `reshowError`.
@Test func onlyPresentPromptAnnouncesTheOpening() throws {
    let files = appFiles()
    #expect(files.count > 20, "App/ was not read: \(files.count) files")
    for path in files where path != "App/Coordinator+Present.swift" {
        let lines = codeLines(of: try String(contentsOf: checkout.appendingPathComponent(path), encoding: .utf8))
        #expect(!lines.contains { names($0, "announceOpened") }, "\(path) announces the popover opening")
    }
}

// MARK: - Applied

/// ⌘C and the Copy branch say `Copied` through the model, and a settled
/// write says the word for the write that completed: `.verified` its own
/// action, `.copied` the copy. Mutation: put back an `announce` of a word.
@Test func everyCompletedWriteIsAnnouncedThroughTheModel() throws {
    let lines = try appCode("App/Coordinator+Apply.swift")
    #expect(!lines.contains { $0.contains("session.announce(") }, "Apply still announces a word of its own")
    #expect(!lines.contains { $0.contains("Copy.Announcement.") }, "Apply still picks an announcement's word")

    for copy in ["copyWithinState", "copyAndClose"] {
        let body = functionBody(copy, in: lines)
        #expect(body.contains { $0.line.contains("session.announceApplied(.copy)") },
                "\(copy) does not announce Copied: \(body.map(\.line))")
    }
    let settle = functionBody("settle", in: lines)
    #expect(caseBlock("case .verified:", in: settle).contains("session.announceApplied(action)"),
            ".verified does not announce its own write: \(caseBlock("case .verified:", in: settle))")
    #expect(caseBlock("case .copied:", in: settle).contains("session.announceApplied(.copy)"),
            ".copied does not announce Copied: \(caseBlock("case .copied:", in: settle))")
    for silent in ["case .unverifiable:", "case .uncheckable:", "case let .refused"] {
        #expect(!caseBlock(silent, in: settle).contains { $0.contains("announceApplied") },
                "\(silent) announces a write nothing confirmed")
    }
}

/// The case reader stops at the next case of its own switch.
@Test func theCaseReaderReadsOneCase() {
    let body = functionBody("f", in: [
        "func f() {", "    switch x {", "    case .a:", "        one()", "        if y { two() }",
        "    case .b:", "        three()", "    }", "}",
    ])
    #expect(caseBlock("case .a:", in: body) == ["one()", "if y { two() }"])
    #expect(caseBlock("case .b:", in: body) == ["three()"])
}
