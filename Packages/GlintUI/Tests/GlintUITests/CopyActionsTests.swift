//  CopyActionsTests.swift — the strings of `actions.json`: Settings ›
//  Actions (M5's `Actions ▸`, moved in M6a), the Inspector's report, and the
//  popover's engine notes (M5 lane A1; DESIGN §5, §9.5, decisions L17, L18,
//  L23).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

private let at = Date(timeIntervalSince1970: 1_800_000_000)

private func report(loaded: Int, errors: Int = 0, warnings: Int = 0,
                    source: ActionsLoadReport.Source = .file) -> ActionsLoadReport
{
    let issues = (0 ..< errors).map { ActionsIssue(severity: .error, path: "$.actions[\($0)]", problem: .noModes) }
        + (0 ..< warnings).map { ActionsIssue(severity: .warning, path: "$.actions[\($0)].title",
                                              problem: .titleOverThreeWords) }
    return ActionsLoadReport(source: source, loaded: loaded, issues: issues, at: at)
}

// MARK: - Settings › Actions

@Test func theActionsMenuSaysWhatDesignSays() {
    #expect(Copy.Actions.reveal == "Reveal actions file")
    #expect(Copy.Actions.reload == "Reload actions")
}

/// `{n} actions`, or `actions.json has {n} problems` when the file was
/// refused — no longer "— see Inspector": Settings › Actions shows the report
/// under it (M6a). A warning is not a problem: the file loaded. Mutations:
/// count warnings as problems; point at the Inspector again.
@Test func theStatusRowCountsActionsOrProblems() {
    #expect(Copy.Actions.status(report(loaded: 12)) == "12 actions")
    #expect(Copy.Actions.status(report(loaded: 1)) == "1 action")
    #expect(Copy.Actions.status(report(loaded: 0)) == "0 actions")
    #expect(Copy.Actions.status(report(loaded: 12, warnings: 2)) == "12 actions")
    #expect(Copy.Actions.status(report(loaded: 12, errors: 2, warnings: 1))
        == "actions.json has 2 problems")
    #expect(Copy.Actions.status(report(loaded: 12, errors: 1)) == "actions.json has 1 problem")
}

// MARK: - The popover

/// The chip footer's `Run on ChatGPT` (L23): only for an engine other than
/// the selected one. Mutation: name the pin's engine always.
@Test func aChipNamesItsEngineOnlyWhenItIsAnother() {
    let chatgpt = EnginePin(engine: .chatgpt, model: nil)
    let opus = EnginePin(engine: .claude, model: "opus")
    #expect(Copy.Actions.chipEngineName(pin: chatgpt, selected: .claude) == "ChatGPT")
    #expect(Copy.Actions.chipEngineName(pin: opus, selected: .chatgpt) == "Claude")
    #expect(Copy.Actions.chipEngineName(pin: opus, selected: .claude) == nil)
    #expect(Copy.Actions.chipEngineName(pin: nil, selected: .claude) == nil)
    // The footer reads it as DESIGN §9.3 writes it.
    #expect(Copy.runLabel(engineName: Copy.Actions.chipEngineName(pin: chatgpt, selected: .claude))
        == "Run on ChatGPT")
}

/// ` · ChatGPT` after the sent prompt (L18), only when the turn ran off the
/// selected engine.
@Test func theSentPromptNamesAnotherEngine() {
    #expect(Copy.Actions.engineNote(ranOn: .chatgpt, selected: .claude) == " · ChatGPT")
    #expect(Copy.Actions.engineNote(ranOn: .claude, selected: .chatgpt) == " · Claude")
    #expect(Copy.Actions.engineNote(ranOn: .claude, selected: .claude) == nil)
}

/// The title on an empty field (DESIGN §5); `Title: words` with words typed,
/// as M4's row read and as a replayed turn's `asked` is written.
@Test func aChipsSentPromptIsItsTitleAndAnyWords() {
    #expect(Copy.Actions.sentPrompt(title: "Polish", typed: "") == "Polish")
    #expect(Copy.Actions.sentPrompt(title: "Translate", typed: "into German") == "Translate: into German")
}

// MARK: - Inspector

@Test func theSourceSaysWhereTheActionsCameFrom() {
    #expect(Copy.Actions.source(report(loaded: 12, source: .builtInDefaults))
        == "Glint's built-in actions (no actions.json) — 12 actions")
    #expect(Copy.Actions.source(report(loaded: 1)) == "From actions.json — 1 action")
}

@Test func theReportSaysWhenTheFileWasRead() throws {
    let utc = try #require(TimeZone(identifier: "UTC"))
    // 1_800_000_000 s after 1970 is 08:00:00 UTC; 7 h 30 min 5 s later is an
    // afternoon, which a 12-hour clock would write as 03:30:05.
    #expect(Copy.Actions.readAt(at, timeZone: utc) == "Read at 08:00:00")
    #expect(Copy.Actions.readAt(at.addingTimeInterval(27_005), timeZone: utc) == "Read at 15:30:05")
}

/// The Inspector's Export writes the `Actions` section beside the reads, as
/// the window shows it (lane A1's seam request: the Export left it out).
/// Mutations: drop what a run found since; drop the refusal line.
@Test func theExportedReportIsTheSectionsLines() throws {
    let utc = try #require(TimeZone(identifier: "UTC"))
    let refused = report(loaded: 12, errors: 1)
    let gaveWay = ActionsIssue(severity: .warning, path: "$.actions[3].model", problem: .modelNotOffered(.chatgpt))
    #expect(Copy.Actions.reportLines(refused, runtimeIssues: [gaveWay], revealFailure: "Reveal failed.",
                                     timeZone: utc)
        == [
            "From actions.json — 12 actions · Read at 08:00:00",
            Copy.Actions.keptPrevious,
            Copy.Actions.issueLine(refused.issues[0]),
            Copy.Actions.whileRunning,
            Copy.Actions.issueLine(gaveWay),
            "Reveal failed.",
        ])
    #expect(Copy.Actions.reportLines(report(loaded: 12, source: .builtInDefaults), runtimeIssues: [],
                                     revealFailure: nil, timeZone: utc)
        == ["Glint's built-in actions (no actions.json) — 12 actions · Read at 08:00:00", Copy.Actions.noIssues])
    #expect(Copy.Actions.reportLines(nil, runtimeIssues: [], revealFailure: nil).isEmpty)
}

@Test func anIssueLineNamesItsSeverityPathAndProblem() {
    let error = ActionsIssue(severity: .error, path: "$.actions[2].effect", problem: .effectNotText)
    #expect(Copy.Actions.issueLine(error) == "Error · $.actions[2].effect — effect must be \"text\".")
    let warning = ActionsIssue(severity: .warning, path: "$.actions", problem: .moreThanFiveInMode(.edit, count: 6))
    #expect(Copy.Actions.issueLine(warning)
        == "Warning · $.actions — 6 actions in edit: ⌘1–⌘5 reach the first five, and the rest scroll.")
}

/// A Reveal that wrote nothing says why, without the path, which holds the
/// user's home folder.
@Test func aFailedRevealSaysWhyWithoutAPath() {
    let home = "/Users/someone/Library/Application Support/Glint"
    #expect(Copy.Actions.revealFailed(OwnerOnlyFileError.system(path: home, call: "open", errno: 13))
        == "Reveal couldn't write actions.json (open, error 13).")
    #expect(Copy.Actions.revealFailed(OwnerOnlyFileError.symlink(path: home))
        == "Reveal couldn't write actions.json: its folder is a symbolic link.")
    #expect(Copy.Actions.revealFailed(OwnerOnlyFileError.notOwned(path: home))
        == "Reveal couldn't write actions.json: its folder belongs to another user.")
    #expect(Copy.Actions.revealFailed(CocoaError(.fileWriteUnknown)) == "Reveal couldn't write actions.json.")
}

/// Said in the Inspector when a pinned model gave way to the engine's
/// default (`EngineChoice.requestModel`).
@Test func aPinnedModelThatGaveWaySaysWhichEngine() {
    #expect(Copy.Actions.problem(.modelNotOffered(.chatgpt))
        == "ChatGPT doesn't offer this model, so its default model ran instead.")
}

@Test func aFileThatIsNotJSONSaysWhereItStopped() {
    #expect(Copy.Actions.problem(.notJSON(JSONLocation(line: 3, column: 15))) == "Not JSON (line 3, column 15).")
    #expect(Copy.Actions.problem(.notJSON(nil)) == "Not JSON.")
}

/// Positions count from 1, as an editor does; the caps are written as the
/// copy writes numbers.
@Test func templateProblemsSayWhere() {
    #expect(Copy.Actions.problem(.template(.unknownPlaceholder(at: 7)))
        == "Unknown placeholder at character 8: use {selection}, {context} or {language}.")
    #expect(Copy.Actions.problem(.template(.protectedTag("selection")))
        == "prompt can't contain Glint's <selection> tag.")
    #expect(Copy.Actions.problem(.template(.hiddenCharacters(count: 1)))
        == "prompt holds 1 character that can't be seen.")
    #expect(Copy.Actions.problem(.promptTooLong(max: 4_000)) == "prompt is longer than 4,000 characters.")
    #expect(Copy.Actions.grouped(999) == "999")
    #expect(Copy.Actions.grouped(1_234_567) == "1,234,567")
    #expect(Copy.Actions.problem(.unreadable(.tooLarge(cap: 262_144))) == "actions.json is larger than 256 KB.")
}

/// Every way an act binding is refused (M8, lane B).
private let actBindingProblems: [ActFieldsProblem] = {
    let title = ActFieldPath(key: "title")
    return [
        .toolNotBindable, .engineNotSupported, .tableMismatch, .notModelFillable(title), .notAString(title), .upsertID,
        .fieldListedTwice(title), .badFieldName(title), .missingField(title), .autoNotAllowed, .badLabel,
        .fieldNotAllowed(title), .hiddenCharacters(title),
    ]
}()

/// An act binding's refusal names the field by its path when the path is
/// plain, and "A field" when the load report left it out (lane B).
@Test func aBindingRefusalNamesItsFieldOnlyWhenPlain() {
    #expect(Copy.Actions.problem(.actBinding(.missingField(ActFieldPath(key: "team")))) == "team must be set.")
    #expect(Copy.Actions.problem(.actBinding(.badFieldName(ActFieldPath([]))))
        == "A field isn't a field name Glint sends: letters, digits and . _ - only.")
    #expect(Copy.Actions.problem(.actBinding(.notModelFillable(
        ActFieldPath([.key("pages"), .index(0), .key("properties"), .key("title")])
    ))) == "pages.[0].properties.title can't be filled from the selection: type its value, or leave it unset.")
    #expect(Copy.Actions.problem(.unknownActValue(expected: ["manual", "auto"])) == "Must be one of: manual, auto.")
}

/// Every problem has a sentence, and none is a placeholder left unfilled.
@Test func everyProblemHasASentence() {
    let problems: [ActionsProblem] = [
        .notJSON(nil), .unreadable(.symlink), .unreadable(.notARegularFile), .unreadable(.tooLarge(cap: 1024)),
        .unreadable(.system(call: "open", errno: 13)), .notAnObject, .unsupportedVersion, .unknownKey("x"),
        .unknownKey(nil), .reservedKey("tool"), .missingKey("id"), .wrongType(expected: .string),
        .wrongType(expected: .number), .wrongType(expected: .array), .wrongType(expected: .object), .effectNotText,
        .invalidID, .duplicateID(firstAt: "$.actions[0].id"), .emptyTitle, .titleTooLong(max: 40),
        .titleNotOneLine, .invalidSymbol, .noModes, .unknownMode, .modeListedTwice, .emptyPrompt,
        .promptTooLong(max: 4_000), .template(.unknownPlaceholder(at: 0)), .template(.unbalancedBrace(at: 0)),
        .template(.protectedTag("voice")), .template(.hiddenCharacters(count: 2)), .selectionInMode(.ask),
        .unknownOutput, .outputWiderThanMode(.read), .modelWithoutEngine, .unknownEngine, .emptyModelID,
        .invalidModelID, .hiddenCharacters, .moreThanFiveInMode(.edit, count: 6), .titleOverThreeWords,
        .contextNeverRead, .modelNotOffered(.chatgpt), .unknownActValue(expected: ["manual", "auto"]),
    ] + actBindingProblems.map(ActionsProblem.actBinding)
    var seen = Set<String>()
    for problem in problems {
        let sentence = Copy.Actions.problem(problem)
        #expect(!sentence.isEmpty, "\(problem)")
        #expect(sentence.hasSuffix("."), "\(problem)")
        #expect(!sentence.contains("\\("), "\(problem)")
        seen.insert(sentence)
    }
    // No two problems read alike.
    #expect(seen.count == problems.count)
}
