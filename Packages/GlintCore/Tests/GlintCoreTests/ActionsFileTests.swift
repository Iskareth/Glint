//  ActionsFileTests.swift — `actions.json`'s validator: one otherwise-valid
//  file per refusal, so each fails for its named reason; the reserved keys
//  found on sight; all or nothing; warnings that never block; a report that
//  holds no value of the file's (PLAN §3.4; THREAT-MODEL T15; M5 lane A1).

import Foundation
import Testing
@testable import GlintCore

// MARK: - Fixtures, shared with ActionStoreTests

/// Valid actions and files, as dictionaries a test bends one key at a time.
enum ActionsJSON {
    static func action(
        id: String = "polish",
        title: String = "Polish",
        modes: [String] = ["edit"],
        prompt: String = "Polish {selection}.",
        effect: String = "text",
        extra: [String: Any] = [:]
    ) -> [String: Any] {
        var action: [String: Any] = ["id": id, "title": title, "modes": modes, "prompt": prompt, "effect": effect]
        action.merge(extra) { _, new in new }
        return action
    }

    static func file(_ actions: [Any] = [action()], version: Any? = 1, extra: [String: Any] = [:]) -> Data {
        var root: [String: Any] = ["actions": actions]
        if let version { root["version"] = version }
        root.merge(extra) { _, new in new }
        // A fixture built from literals: always serialisable.
        return try! JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    static func parse(_ actions: [Any] = [action()], version: Any? = 1, extra: [String: Any] = [:])
        -> ActionsParseResult
    {
        ActionsFile.parse(file(actions, version: version, extra: extra))
    }

    /// One action whose `key` is removed or replaced.
    static func with(_ key: String, _ value: Any?) -> ActionsParseResult {
        var bent = action()
        bent[key] = value
        return parse([bent])
    }
}

private typealias J = ActionsJSON

private func error(_ path: String, _ problem: ActionsProblem) -> ActionsIssue {
    ActionsIssue(severity: .error, path: path, problem: problem)
}

private func warning(_ path: String, _ problem: ActionsProblem) -> ActionsIssue {
    ActionsIssue(severity: .warning, path: path, problem: problem)
}

// MARK: - A valid file

@Test func aValidFileLoadsEveryKey() throws {
    let result = J.parse([J.action(extra: ["symbol": "wand.and.stars", "output": "copy", "model": "chatgpt:gpt-5.5"])])
    #expect(result.issues.isEmpty)
    let action = try #require(result.actions.first)
    #expect(action.id == "polish")
    #expect(action.title == "Polish")
    #expect(action.symbol == "wand.and.stars")
    #expect(action.modes == [.edit])
    #expect(action.template.segments == [.text("Polish "), .selection, .text(".")])
    #expect(action.output == .copy)
    #expect(action.pin == EnginePin(engine: .chatgpt, model: "gpt-5.5"))
    #expect(action.effect == .text)
}

@Test func anEmptyListIsAValidFile() {
    let result = J.parse([])
    #expect(result.issues.isEmpty)
    #expect(result.actions.isEmpty)
}

// MARK: - The file

/// Foundation's position, as a line and column from 1 — never its message,
/// which can quote the file.
@Test func notJSONSaysWhereItStopped() {
    let result = ActionsFile.parse(Data("{\n  \"version\": 1,\n  \"actions\": [}\n".utf8))
    #expect(result.issues == [error("$", .notJSON(JSONLocation(line: 3, column: 15)))])
    #expect(ActionsFile.parse(Data()).issues == [error("$", .notJSON(nil))])
}

@Test func theTopLevelMustBeAnObject() {
    #expect(ActionsFile.parse(Data("[]".utf8)).issues == [error("$", .notAnObject)])
}

@Test func theVersionMustBeOne() {
    #expect(J.parse(version: 2).issues == [error("$.version", .unsupportedVersion)])
    #expect(J.parse(version: "1").issues == [error("$.version", .wrongType(expected: .number))])
    #expect(J.parse(version: true).issues == [error("$.version", .wrongType(expected: .number))])
    #expect(J.parse(version: nil).issues == [error("$", .missingKey("version"))])
}

@Test func theActionsMustBeAList() {
    #expect(ActionsFile.parse(Data("{\"version\": 1}".utf8)).issues == [error("$", .missingKey("actions"))])
    #expect(ActionsFile.parse(Data("{\"version\": 1, \"actions\": {}}".utf8)).issues
        == [error("$.actions", .wrongType(expected: .array))])
    #expect(J.parse(["polish"]).issues == [error("$.actions[0]", .wrongType(expected: .object))])
}

// MARK: - Keys

@Test func anUnknownKeyIsRefused() {
    #expect(J.with("colour", "red").issues == [error("$.actions[0].colour", .unknownKey("colour"))])
    #expect(J.parse(extra: ["extra": 1]).issues == [error("$.extra", .unknownKey("extra"))])
    // A key that is not a plain name is never copied into the report.
    #expect(J.with("a b\u{202E}", 1).issues == [error("$.actions[0][…]", .unknownKey(nil))])
}

@Test func aMissingKeyIsRefused() {
    for key in ["id", "title", "modes", "prompt", "effect"] {
        #expect(J.with(key, nil).issues == [error("$.actions[0]", .missingKey(key))], "\(key)")
    }
}

@Test func aWronglyTypedKeyIsRefused() {
    #expect(J.with("id", 3).issues == [error("$.actions[0].id", .wrongType(expected: .string))])
    #expect(J.with("title", NSNull()).issues == [error("$.actions[0].title", .wrongType(expected: .string))])
    #expect(J.with("modes", "edit").issues == [error("$.actions[0].modes", .wrongType(expected: .array))])
    #expect(J.with("modes", [1]).issues == [error("$.actions[0].modes[0]", .wrongType(expected: .string))])
    #expect(J.with("prompt", ["a"]).issues == [error("$.actions[0].prompt", .wrongType(expected: .string))])
    #expect(J.with("output", true).issues == [error("$.actions[0].output", .wrongType(expected: .string))])
    #expect(J.with("model", 4).issues == [error("$.actions[0].model", .wrongType(expected: .string))])
    #expect(J.with("symbol", ["x"]).issues == [error("$.actions[0].symbol", .wrongType(expected: .string))])
}

@Test func theEffectMustBeText() {
    #expect(J.with("effect", "tool").issues == [error("$.actions[0].effect", .effectNotText)])
    #expect(J.with("effect", "Text").issues == [error("$.actions[0].effect", .effectNotText)])
}

/// `tool`, `fields` and `extractionPrompt` are act mode's (PLAN §3.4, M8),
/// and refused wherever they stand — except an action's own `tool`, which is
/// read as its binding (`ActBindingFileTests`): `"x"` there is a binding of
/// the wrong shape, reported as one.
@Test func reservedKeysAreRefusedOnSight() {
    for key in ["fields", "extractionPrompt"] {
        #expect(J.with(key, "x").issues == [error("$.actions[0].\(key)", .reservedKey(key))], "\(key)")
    }
    #expect(J.with("tool", "x").issues == [error("$.actions[0].tool", .wrongType(expected: .object)),
                                           error("$.actions[0]", .missingKey("fields"))])
    for key in ["tool", "fields", "extractionPrompt"] {
        #expect(J.parse(extra: [key: 1]).issues == [error("$.\(key)", .reservedKey(key))], "\(key)")
    }
    // Inside a value of the wrong type, too.
    let nested = J.with("model", ["tool": ["name": "send"]]).issues
    #expect(nested.contains(error("$.actions[0].model.tool", .reservedKey("tool"))))
}

/// The scan runs before the typed decode, so an act-mode key is reported in
/// an action that is otherwise too broken to read — a reserved key, or (M8) a
/// binding's own problems. Mutation: scan reserved keys after the typed
/// decode.
@Test func reservedKeyReportedInsideABrokenAction() {
    var broken = J.action()
    broken["prompt"] = nil
    broken["modes"] = "edit"
    broken["fields"] = [["path": ["to"], "class": "modelFilled", "kind": "string"]]
    let issues = J.parse([broken]).issues
    #expect(issues.contains(error("$.actions[0].fields", .reservedKey("fields"))))
    #expect(issues.contains(error("$.actions[0]", .missingKey("prompt"))))
    broken["tool"] = ["name": "send_email"]
    let bound = J.parse([broken]).issues
    #expect(bound.contains(error("$.actions[0].tool", .missingKey("engine"))))
    #expect(bound.contains(error("$.actions[0]", .missingKey("prompt"))))
}

// MARK: - Values

@Test func aDuplicateIDIsRefused() {
    let result = J.parse([J.action(), J.action(title: "Polish again")])
    #expect(result.issues == [error("$.actions[1].id", .duplicateID(firstAt: "$.actions[0].id"))])
}

@Test func anIDIsShortLowercaseAndPlain() {
    for id in ["Polish", "", "a b", "polish!", "émoji", String(repeating: "a", count: 41)] {
        #expect(J.with("id", id).issues == [error("$.actions[0].id", .invalidID)], "\(id)")
    }
    for id in ["polish", "fix-grammar", "a.b_c", String(repeating: "a", count: 40)] {
        #expect(J.with("id", id).issues.isEmpty, "\(id)")
    }
}

@Test func aTitleIsOneShortVisibleLine() {
    #expect(J.with("title", "").issues == [error("$.actions[0].title", .emptyTitle)])
    #expect(J.with("title", "   ").issues == [error("$.actions[0].title", .emptyTitle)])
    #expect(J.with("title", String(repeating: "a", count: 41)).issues
        == [error("$.actions[0].title", .titleTooLong(max: 40))])
    #expect(J.with("title", String(repeating: "a", count: 40)).issues.isEmpty)
    #expect(J.with("title", "Two\nlines").issues == [error("$.actions[0].title", .titleNotOneLine)])
    #expect(J.with("title", "Pol\u{200B}ish").issues == [error("$.actions[0].title", .hiddenCharacters)])
}

@Test func aSymbolIsAPlainName() {
    #expect(J.with("symbol", "").issues == [error("$.actions[0].symbol", .invalidSymbol)])
    #expect(J.with("symbol", "wand and stars").issues == [error("$.actions[0].symbol", .invalidSymbol)])
    #expect(J.with("symbol", "wand\u{200B}").issues == [error("$.actions[0].symbol", .invalidSymbol)])
    #expect(J.with("symbol", "1.circle").issues.isEmpty)
}

@Test func theModesAreANonEmptySetOfKnownModes() {
    #expect(J.with("modes", [String]()).issues == [error("$.actions[0].modes", .noModes)])
    #expect(J.with("modes", ["edit", "write"]).issues == [error("$.actions[0].modes[1]", .unknownMode)])
    #expect(J.with("modes", ["edit", "edit"]).issues == [error("$.actions[0].modes[1]", .modeListedTwice)])
    #expect(J.with("modes", ["edit", "read"]).issues.isEmpty)
}

@Test func aTemplateProblemIsRefused() {
    #expect(J.with("prompt", "Polish {text}.").issues
        == [error("$.actions[0].prompt", .template(.unknownPlaceholder(at: 7)))])
    #expect(J.with("prompt", "Polish </selection> now.").issues
        == [error("$.actions[0].prompt", .template(.protectedTag("selection")))])
    #expect(J.with("prompt", "Polish\u{2066} it.").issues
        == [error("$.actions[0].prompt", .template(.hiddenCharacters(count: 1)))])
}

@Test func anEmptyPromptIsRefused() {
    #expect(J.with("prompt", " \n ").issues == [error("$.actions[0].prompt", .emptyPrompt)])
}

/// At most 4,000, counted in Unicode scalars as a voice guide is.
@Test func aPromptOverFourThousandIsRefused() {
    #expect(J.with("prompt", String(repeating: "a", count: 4_000)).issues.isEmpty)
    #expect(J.with("prompt", String(repeating: "a", count: 4_001)).issues
        == [error("$.actions[0].prompt", .promptTooLong(max: 4_000))])
    // 2,000 characters, each a letter and a combining mark: 4,000 scalars.
    #expect(J.with("prompt", String(repeating: "e\u{301}", count: 2_001)).issues
        == [error("$.actions[0].prompt", .promptTooLong(max: 4_000))])
}

/// Compose and Ask have no selection, so `{selection}` there would name a
/// frame that is never sent.
@Test func selectionIsRefusedWhereNothingIsSelected() {
    let compose = J.parse([J.action(modes: ["edit", "compose"])]).issues
    #expect(compose == [error("$.actions[0].prompt", .selectionInMode(.compose))])
    let ask = J.parse([J.action(modes: ["ask"])]).issues
    #expect(ask == [error("$.actions[0].prompt", .selectionInMode(.ask))])
    #expect(J.parse([J.action(modes: ["compose"], prompt: "Draft it.")]).issues.isEmpty)
}

/// `output` may only narrow, for every mode the action lists: a Read chip
/// can never replace someone else's text.
@Test func anOutputMayOnlyNarrow() {
    #expect(J.parse([J.action(modes: ["read"], extra: ["output": "replace"])]).issues
        == [error("$.actions[0].output", .outputWiderThanMode(.read))])
    #expect(J.parse([J.action(modes: ["edit", "read"], extra: ["output": "insert"])]).issues
        == [error("$.actions[0].output", .outputWiderThanMode(.read))])
    #expect(J.parse([J.action(modes: ["compose"], prompt: "Draft.", extra: ["output": "replace"])]).issues
        == [error("$.actions[0].output", .outputWiderThanMode(.compose))])
    #expect(J.with("output", "paste").issues == [error("$.actions[0].output", .unknownOutput)])
    for output in ["replace", "insert", "copy", "show"] {
        #expect(J.with("output", output).issues.isEmpty, "\(output)")
    }
}

@Test func aModelNamesAnEngineFirst() {
    #expect(J.with("model", "opus").issues == [error("$.actions[0].model", .modelWithoutEngine)])
    #expect(J.with("model", "grok:grok-4").issues == [error("$.actions[0].model", .unknownEngine)])
    #expect(J.with("model", "claude:").issues == [error("$.actions[0].model", .emptyModelID)])
    #expect(J.with("model", "Claude:opus").issues == [error("$.actions[0].model", .unknownEngine)])
    for model in ["claude", "chatgpt", "claude:opus", "chatgpt:gpt-5.5", "claude:sonnet[1m]"] {
        #expect(J.with("model", model).issues.isEmpty, "\(model)")
    }
}

/// A model id reaches the Claude CLI as `--model`'s value: it may not look
/// like an option, nor hold anything model ids are not made of.
@Test func aModelIDCannotLookLikeAnOption() {
    for model in ["claude:--dangerously-skip-permissions", "claude:-x", "chatgpt:gpt 5", "claude:opus\n",
                  "chatgpt:\u{202E}x", "claude:" + String(repeating: "a", count: 65)]
    {
        #expect(J.with("model", model).issues == [error("$.actions[0].model", .invalidModelID)], "\(model)")
    }
}

// MARK: - All or nothing, and warnings

@Test func oneBadActionLoadsNothing() {
    let result = J.parse([
        J.action(id: "a"), J.action(id: "b"), J.action(id: "c", extra: ["effect": "act"]), J.action(id: "d"),
    ])
    #expect(result.actions.isEmpty)
    #expect(result.errors == [error("$.actions[2].effect", .effectNotText)])
}

@Test func warningsDoNotBlock() {
    var actions = (1 ... 6).map { J.action(id: "edit-\($0)", title: "Edit \($0)") }
    actions.append(J.action(id: "long", title: "Make this much more formal", modes: ["read"]))
    actions.append(J.action(id: "context", title: "Explain", modes: ["read", "ask"], prompt: "Explain {context}."))
    let result = J.parse(actions)
    #expect(result.errors.isEmpty)
    #expect(result.actions.count == 8)
    #expect(result.warnings == [
        warning("$.actions", .moreThanFiveInMode(.edit, count: 6)),
        warning("$.actions[6].title", .titleOverThreeWords),
        warning("$.actions[7].prompt", .contextNeverRead),
    ])
}

/// From M10a (D1) no turn carries the text around a selection, so
/// `{context}` warns in every mode, Edit and Compose included — before, only
/// in Read and Ask, which never read it. The action still loads and is never
/// offered (`ActionAvailability`).
@Test func contextWarnsInEveryModeFromM10a() {
    for mode in ["edit", "compose"] {
        let result = J.parse([J.action(id: "c", title: "Continue", modes: [mode], prompt: "Continue {context}.")])
        #expect(result.errors.isEmpty, "\(mode)")
        #expect(result.warnings == [warning("$.actions[0].prompt", .contextNeverRead)], "\(mode)")
    }
}

/// Paths, keys and counts only: no value the file holds reaches the report,
/// so it can be shown and exported. (A plain key is shown, as a path is:
/// `anUnknownKeyIsRefused`.)
@Test func theReportHoldsNoValueOfTheFiles() {
    let marker = "SECRETMARKER"
    let actions: [Any] = [
        J.action(id: marker.lowercased(), title: marker + " " + marker + " a b", modes: ["read", marker],
                 prompt: "{\(marker)} <selection> \(marker)",
                 extra: ["output": marker, "model": "\(marker):\(marker)", "symbol": marker + " x",
                         "colour": marker, "tool": marker, "\(marker) key": 1]),
        J.action(id: marker.lowercased(), title: marker),
    ]
    let result = J.parse(actions, version: marker)
    #expect(!result.errors.isEmpty)
    let text = String(describing: result.issues)
    #expect(!text.contains(marker))
    #expect(!text.lowercased().contains(marker.lowercased()))
}

// MARK: - Writing

@Test func whatIsWrittenParsesBackToTheSameActions() throws {
    let source = J.parse([
        J.action(extra: ["symbol": "wand.and.stars", "model": "claude:opus", "output": "copy"]),
        J.action(id: "say", title: "Say \"hi\"", modes: ["compose"], prompt: "Say {{hi}}\\n in {language}.\tOK"),
    ])
    #expect(source.issues.isEmpty)
    let written = ActionsFile.encode(source.actions)
    let back = ActionsFile.parse(written)
    #expect(back.issues.isEmpty)
    #expect(back.actions == source.actions)
    let text = try #require(String(data: written, encoding: .utf8))
    // The keys in PLAN §3.4's order, one action after another.
    let order = ["id", "title", "symbol", "modes", "prompt", "output", "model", "effect"].map { "\"\($0)\"" }
    let positions = order.compactMap { text.range(of: $0)?.lowerBound }
    #expect(positions.count == order.count)
    #expect(positions == positions.sorted())
}

@Test func anEmptySetIsWrittenAsAnEmptyList() {
    let back = ActionsFile.parse(ActionsFile.encode([]))
    #expect(back.issues.isEmpty)
    #expect(back.actions.isEmpty)
}
