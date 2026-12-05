//  RefusalDiscardGrepTests.swift — the popover throws a refused turn's text
//  away by asking the error, never its kind alone (the 2026-11-29 fix
//  round's WORDS-OLDER).
//
//  A refusal's words need not be a refusal's kind: on a Claude Code older
//  than every version a build was verified on, a safety refusal reads "How
//  to update" (`.protocolDrift`), the kind a turn that merely failed keeps
//  its text under. `SessionRules.discardsStreamedText(_ error:)` asks
//  `EngineError.isRefusal` too (`SessionRulesTests`); App has no test target
//  (CLAUDE.md), so that `Coordinator.failOnScreen` asks it — and that no App
//  file asks the kind's table instead — is held here, by reading the files.
//  Comment lines are skipped (`codeLines`).

import Foundation
import Testing

/// The repository root, from this file's own path:
/// `Packages/GlintUI/Tests/GlintUITests/RefusalDiscardGrepTests.swift`.
private let checkout = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

/// `failOnScreen` discards on the error it was given, in its own block, and
/// before the error row is shown. Mutation: ask `error.kind`, as before —
/// red.
@Test func thePopoverAsksTheRefusalNotItsKind() throws {
    let path = checkout.appendingPathComponent("App/Coordinator+Turns.swift")
    let lines = codeLines(of: try String(contentsOf: path, encoding: .utf8))
    #expect(lines.count > 100, "Coordinator+Turns.swift was not read: \(lines.count) code lines")
    let body = functionBody("failOnScreen", in: lines)
    try #require(!body.isEmpty, "Coordinator+Turns.swift has no `func failOnScreen(`")
    let ask = try #require(body.firstIndex { $0.line.contains("if SessionRules.discardsStreamedText(error) {") },
                           "failOnScreen does not ask SessionRules.discardsStreamedText(error)")
    #expect(body[ask].depth == 1, "the discard is not in failOnScreen's own block")
    #expect(body[ask + 1].line.trimmingCharacters(in: .whitespaces) == "session.discardResult()",
            "the discard does not discard: \(body[ask + 1].line)")
    let shown = try #require(body.firstIndex { $0.line.contains("session.showError(") }, "failOnScreen shows no error")
    #expect(ask < shown, "the error row is shown before the text is discarded")
}

/// Nowhere in App is the kind's table asked in its place: every call names
/// the error. Mutation: a second call with `.kind` in any App file — red.
@Test func noAppFileAsksTheKindsTableForADiscard() throws {
    let app = checkout.appendingPathComponent("App")
    let enumerator = try #require(FileManager.default.enumerator(atPath: app.path), "App/ could not be listed")
    let files = enumerator.compactMap { $0 as? String }.filter { $0.hasSuffix(".swift") }
    #expect(files.count > 50, "App/ was not listed: \(files.count) files")
    var calls: [String] = []
    for file in files {
        let source = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
        for line in codeLines(of: source) where line.contains("discardsStreamedText(") {
            calls.append("\(file): \(line.trimmingCharacters(in: .whitespaces))")
        }
    }
    #expect(calls == ["Coordinator+Turns.swift: if SessionRules.discardsStreamedText(error) {"], "\(calls)")
}
