//  MemoryAppRulesGrepTests.swift — App's half of "a memory goes only in a
//  first turn, and a repeat sends again only what is still sendable at the
//  press" (the M9 review, finding M9R-2; THREAT-MODEL T30, T31).
//
//  The rules are tested values — `MemoryRules.firstTurnMemories` and
//  `MemoryRules.stillSendable` (`MemoryPopoverTests`) — but App is the only
//  place they run, and App has no test target (CLAUDE.md). The review
//  showed it: App could stop calling them, a repeat after Forget or with
//  memory off could send a memory again, and every test stayed green
//  (CLAUDE.md pattern 2). So where App runs them is held here by reading
//  its source, whole bracket-balanced expressions with their whitespace
//  folded, as `SkillsTurnTests` holds the skills' budget. Safety rules:
//  each check was mutation-tested against the App edit it names.

import Foundation
import Testing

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

/// `name`'s body, its lines joined and every run of whitespace one space.
private func folded(_ name: String, in lines: [String]) -> String {
    fold(functionBody(name, in: lines).map(\.line).joined(separator: " "))
}

private func fold(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// The first call that starts a word with `opening` — which ends in its
/// `(` — through the bracket that closes it, or nil: `TurnInputs(`, never
/// inside `makeTurnInputs(`.
private func call(_ opening: String, in text: String) -> String? {
    var from = text.startIndex
    var found: Range<String.Index>?
    while found == nil, let range = text.range(of: opening, range: from ..< text.endIndex) {
        let before = range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : " "
        if !(before.isLetter || before.isNumber || before == "_") { found = range }
        from = range.upperBound
    }
    guard let start = found else { return nil }
    var depth = 1
    var index = start.upperBound
    while index < text.endIndex {
        switch text[index] {
        case "(": depth += 1
        case ")": depth -= 1
        default: break
        }
        if depth == 0 { return String(text[start.lowerBound ... index]) }
        index = text.index(after: index)
    }
    return nil
}

/// Every `.swift` file under `App/`, as code lines, by path.
private func allAppCode() throws -> [String: [String]] {
    let app = checkout.appendingPathComponent("App")
    guard let walker = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil) else { return [:] }
    var files: [String: [String]] = [:]
    for case let url as URL in walker where url.pathExtension == "swift" {
        files[url.path] = codeLines(of: try String(contentsOf: url, encoding: .utf8))
    }
    #expect(files.count > 30, "App/ was not read: \(files.count) Swift files")
    return files
}

/// How many times `needle` — a name and what follows it — starts a word in
/// `files`: `TurnInputs(` but not `makeTurnInputs(`.
private func count(_ needle: String, in files: [String: [String]]) -> Int {
    var found = 0
    for line in files.values.joined() {
        var from = line.startIndex
        while let range = line.range(of: needle, range: from ..< line.endIndex) {
            let before = range.lowerBound > line.startIndex ? line[line.index(before: range.lowerBound)] : " "
            if !(before.isLetter || before.isNumber || before == "_") { found += 1 }
            from = range.upperBound
        }
    }
    return found
}

// MARK: - A repeat

/// **Safety rule**: ⌘R, `Try again`, the other engine and `Send without
/// screenshot` all reach `replay`, which sends the turn's memories only as
/// `MemoryWiring.stillSendable` passes them at the press — and begins the
/// turn from those inputs; the error row's What's sent describes the retry
/// the same way. No other App code begins a turn from inputs already
/// assembled. Mutations: `replay` passes `kept.memories`; `discloseRetry`
/// passes `lastTurn.inputs.memories`; `replay` begins `kept`.
@Test func aRepeatReChecksMemoryAtThePress() throws {
    let request = try appCode("App/Coordinator+Request.swift")

    let replay = folded("replay", in: request)
    let rederived = call("SessionRules.inputsForRegenerate(", in: replay)
    #expect(rederived?.contains("memories: memory.stillSendable(kept.memories)") == true,
            "replay does not re-check the memories at the press: \(rederived ?? "no inputsForRegenerate")")
    #expect(replay.contains("let inputs = SessionRules.inputsForRegenerate("))
    #expect(replay.contains("beginTurn(inputs: inputs, sentPrompt: last.sentPrompt"),
            "replay does not begin the turn it re-derived")

    let disclose = folded("discloseRetry", in: request)
    let manifest = call("SessionRules.retryManifest(", in: disclose)
    #expect(manifest?.contains("memories: memory.stillSendable(lastTurn.inputs.memories)") == true,
            "the retry's What's sent does not re-check the memories: \(manifest ?? "no retryManifest")")

    // Every turn begun from assembled inputs is `replay`'s, or a new one's.
    let files = try allAppCode()
    #expect(count("beginTurn(inputs:", in: files) == 3, "a turn is begun from inputs outside replay")
    #expect(replay.contains("beginTurn(inputs:"))
    #expect(folded("beginTurn", in: request).contains("guard let inputs = makeTurnInputs("))
}

/// **Safety rule**: the re-check asks `MemoryRules.stillSendable` with what
/// is true now — memory on, the folder ready, the note still saved by the
/// ledger, not forgotten — and returns nothing else. Mutation: the body
/// returns `memories`.
@Test func stillSendableAsksTheRuleWithWhatIsTrueNow() throws {
    let wiring = try appCode("App/Wiring/MemoryWiring.swift")
    let body = folded("stillSendable", in: wiring)
    let rule = call("MemoryRules.stillSendable(", in: body)
    #expect(rule?.hasPrefix("MemoryRules.stillSendable(memories, memoryOn: preferences.isEnabled, "
        + "folderReady: folder.isReady)") == true, "stillSendable asks the rule something else: \(rule ?? "nothing")")
    #expect(body.contains("ledger.standing(of: $0) == .saved"), "a forgotten memory is not left out")
    let returns = body.components(separatedBy: "return ").dropFirst()
    #expect(returns.count == 1 && returns.allSatisfy { $0.hasPrefix("MemoryRules.stillSendable(") },
            "stillSendable returns something other than the rule's answer: \(body)")
}

// MARK: - A first turn

/// **Safety rule**: the only `TurnInputs` App builds is `makeTurnInputs`'s,
/// and its memories are `MemoryWiring.memoriesForFirstTurn()` — which is
/// nothing with memory off, and otherwise what `MemoryRules.firstTurnMemories`
/// says for the popover's state now, so a turn typed below an answer
/// carries none. Mutations: `makeTurnInputs` passes `[]`… or anything else;
/// `memoriesForFirstTurn` asks with `state: .prompt`; drops its guard.
@Test func onlyAFirstTurnCarriesMemories() throws {
    let request = try appCode("App/Coordinator+Request.swift")
    let make = folded("makeTurnInputs", in: request)
    let inputs = call("TurnInputs(", in: make)
    #expect(inputs?.contains("memories: memory.memoriesForFirstTurn(),") == true,
            "a turn's memories are not the first turn's: \(inputs ?? "no TurnInputs")")
    #expect(count("TurnInputs(", in: try allAppCode()) == 1, "App builds a TurnInputs outside makeTurnInputs")
    // M8: the one other, an act's values turn's record — GlintCore's, which
    // carries no memory (`ActValuesRequestTests.theValuesTurnsRecordCarriesNothingElse`)
    // and is never what the engine is sent — made in `beginActValues` alone.
    #expect(count("TurnInputs.", in: try allAppCode()) == 1, "App makes a TurnInputs another way")
    let values = folded("beginActValues", in: try appCode("App/Coordinator+Turns.swift"))
    #expect(values.contains("let inputs = TurnInputs.actValuesRecord(mode: mode, selection: selection, appName: appName)"),
            "the values turn's record is not GlintCore's: \(values)")

    let wiring = try appCode("App/Wiring/MemoryWiring.swift")
    let first = folded("memoriesForFirstTurn", in: wiring)
    #expect(first.contains("guard let host, isOn else { return [] }"), "memories go with memory off: \(first)")
    let returns = first.components(separatedBy: "return ").dropFirst()
    #expect(returns.count == 2, "memoriesForFirstTurn returns something else: \(first)")
    #expect(returns.last?.hasPrefix("MemoryRules.firstTurnMemories(shown, state: host.session.state)") == true,
            "the first-turn rule is not asked with the popover's state now: \(first)")
    #expect(wiring.contains { fold($0) == "var isOn: Bool { preferences.isEnabled && folder.isReady }" },
            "memory counts as on without its switch and a ready folder")
}

// MARK: - Retrieval

/// **Safety rule**: the index App picks from is built with the Mac user's
/// own name, so a mail that opens "Hi Alex" names no one — a draft may list
/// him among a note's people (`MemoryRelevance`; the M9 review's
/// re-review of finding M9R-1). Every other index App makes is empty.
/// Mutations: the index built without the name; with another.
@Test func theIndexIsBuiltWithTheUsersOwnName() throws {
    let wiring = try appCode("App/Wiring/MemoryWiring.swift")
    let joined = fold(wiring.joined(separator: " "))
    #expect(joined.contains("let ownName = NSFullUserName()"), "the index is not given the user's own name")
    #expect(count("MemoryIndex($0.notes, ownName: ownName)", in: ["wiring": [joined]]) == 1,
            "the index is built without the user's own name")
    let files = try allAppCode()
    #expect(count("MemoryIndex(", in: files) == count("MemoryIndex([])", in: files) + 1,
            "App builds an index of notes other than the one with the user's own name")
}

// MARK: - Settings › Privacy

/// Settings › Privacy's `Memories` row, and its Reveal, take the folder
/// from `MemoryWiring.privacyFolder`, which asks
/// `MemoryFolderRules.privacyFolder` with the folder's state, its URL while
/// ready and the path stored beside the bookmark — so a folder chosen
/// before memory was turned off is named though it was never resolved this
/// run, and nothing resolves the bookmark to name it (the M9 review,
/// finding M9R-3; DESIGN decisions 224 and 227). Mutations: the pane takes
/// the ready folder only; the stored path left out.
@Test func privacyNamesTheChosenMemoryFolderWithMemoryOff() throws {
    let settings = try appCode("App/Companion/HousekeepingSettings.swift")
    #expect(settings.contains { fold($0) == "private var memoryFolder: URL? { services.coordinator.memory.privacyFolder }" },
            "Privacy's Memories row does not take the folder the rule names")
    let row = folded("storedLocations", in: settings)
    #expect(row.contains("$0.row(exists: Self.exists, memoryFolder: memoryFolder)"))
    let reveal = folded("reveal", in: settings)
    #expect(reveal.contains("location.revealed(exists: Self.exists, memoryFolder: memoryFolder)"))

    let wiring = try appCode("App/Wiring/MemoryWiring.swift")
    let joined = fold(wiring.joined(separator: " "))
    let property = call("MemoryFolderRules.privacyFolder(", in: joined)
    #expect(property == "MemoryFolderRules.privacyFolder(state: folder, readyURL: folderURL, "
        + "storedPath: preferences.folderDisplay)", "privacyFolder asks the rule something else: \(property ?? "nothing")")
    #expect(joined.contains("var privacyFolder: URL? { MemoryFolderRules.privacyFolder(state: folder, readyURL: "
        + "folderURL, storedPath: preferences.folderDisplay) }"), "privacyFolder is more than the rule's answer")
}

/// The readers find what they name: a call through its own closing
/// bracket, across lines folded to one.
@Test func theCallReaderReadsWholeCalls() {
    let text = fold("let x = f(a: g(b),\n      c: h(d)) + y(z)")
    #expect(call("f(", in: text) == "f(a: g(b), c: h(d))")
    #expect(call("q(", in: text) == nil)
    #expect(call("y(", in: "y(unclosed") == nil)
    #expect(call("TurnInputs(", in: "func makeTurnInputs(a) { return TurnInputs(b: c(d)) }") == "TurnInputs(b: c(d))")
    let files = ["a": ["return TurnInputs(", "func makeTurnInputs(", "x = TurnInputs(a), TurnInputs(b)"]]
    #expect(count("TurnInputs(", in: files) == 3)
}
