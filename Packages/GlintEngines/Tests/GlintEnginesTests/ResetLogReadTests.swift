//  ResetLogReadTests.swift — the reset the owner reads in the log after a
//  session's last turn (OWNER-CHECKS items 94, 95 and 98).
//
//  Those items told him to find "the engine's /clear" in the log, and on
//  Claude nothing wrote a line by that name or any other (M5 review,
//  finding 11). `ClaudeCodeEngine.logReset` writes one now, pinned by
//  `aConfirmedResetIsLoggedNamingItsProcess`; this holds the other half, the
//  way `item37NamesLinesTheEngineWrites` does for item 37: every engine line
//  the three items name — a code span with ` on pid ` in it, every value a
//  placeholder such as `P` or "…" — is a notice or an error some engine
//  writes, and each item names both engines' reset. App's own lines (`ending the conversation on
//  claude`, `run N handed to claude`) are App's, which has no test target.

import Foundation
import Testing

@Test("every engine line OWNER-CHECKS items 94, 95 and 98 read is one an engine writes, at a level log show shows",
      .enabled(if: LocalCaptures.hasOwnerChecks, "a private working file, not in the public repository"))
func resetItemsNameLinesTheEnginesWrite() throws {
    let checks = try String(contentsOf: LocalCaptures.repositoryRoot.appending(path: "docs/OWNER-CHECKS.md"),
                            encoding: .utf8)
    var templates: [String] = []
    for folder in ["Claude", "Codex", "Core"] {
        let url = LocalCaptures.repositoryRoot.appending(path: "Packages/GlintEngines/Sources/GlintEngines")
            .appending(path: folder)
        for name in try FileManager.default.contentsOfDirectory(atPath: url.path) where name.hasSuffix(".swift") {
            let text = try String(contentsOf: url.appending(path: name), encoding: .utf8)
            templates += CodexSources.logCalls(in: text)
                .filter { CodexLogReadTests.isShownWithoutInfo($0) }
                .map { CodexLogReadTests.template(of: $0) }
        }
    }
    #expect(templates.contains("conversation reset on pid …: /clear answered locally after … ms"))

    for number in [94, 95, 98] {
        let item = try #require(CodexLogReadTests.item(number, in: checks), "OWNER-CHECKS has no item \(number)")
        let engineLines = CodexLogReadTests.backticked(in: item).filter { $0.contains(" on pid ") }
        #expect(engineLines.contains { $0.hasPrefix("conversation reset on pid ") },
                "item \(number) reads no reset on Claude")
        #expect(engineLines.contains { $0.hasPrefix("thread/unsubscribe on pid ") },
                "item \(number) reads no reset on ChatGPT")
        for line in engineLines {
            #expect(templates.contains { writes(line, template: $0) },
                    "item \(number) reads \"\(line)\", which no engine notice or error writes")
        }
    }
}

/// A line as an item names it — every value a placeholder — against what a
/// log call writes, whose every interpolation is "…": a value matches any
/// placeholder but never nothing, and the literal is matched as written.
/// Mutations: let a value be empty; match the literal as a pattern.
@Test func anItemsLineMatchesTheTemplateThatWritesIt() {
    let template = "turn … on pid … ended …: …"
    #expect(writes("turn … on pid … ended done: …", template: template))
    #expect(!writes("turn … on pid … finished: …", template: template))
    #expect(!writes("turn … on pid  ended done: …", template: template), "a value is never empty")
    #expect(writes("a (bracketed) line", template: "a (bracketed) line"), "the literal is matched as written")
}

private func writes(_ line: String, template: String) -> Bool {
    let pattern = "^" + NSRegularExpression.escapedPattern(for: template).replacingOccurrences(of: "…", with: ".+")
        + "$"
    return line.range(of: pattern, options: .regularExpression) != nil
}
