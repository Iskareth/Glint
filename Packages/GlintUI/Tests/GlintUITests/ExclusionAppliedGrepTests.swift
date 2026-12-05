//  ExclusionAppliedGrepTests.swift — the App half of Settings › Apps and
//  Advanced's switch, held by reading the file (M6a lane H, D11, D12).
//
//  `App/` has no test target (CLAUDE.md), so two promises
//  `HousekeepingSettings` keeps are held here, as `LaunchOrderGrepTests` and
//  `CompanionGrepTests` hold theirs:
//
//  1. `launch()` hands the stored exclusions and the preparation switch to the
//     live profile table **synchronously** — at depth 1, not in a task — so
//     they are in force before the observer starts (it runs before
//     `coordinator.start()`, `CompanionGrepTests.sectionsLaunchBeforeTheWarm`).
//     Without it the user's exclusions would be forgotten at every launch
//     until the pane was opened.
//  2. Every other function that changes either one asks the reader to
//     reconcile **after** the change (`SelectionReader.profilesChanged()`), so
//     a newly excluded Chromium app, or every one once the switch is off, is
//     unprepared at once rather than at its next selection. That the
//     reconcile itself works is S1's `PreparationReconcileTests`.
//  3. **What** is applied, not only that something is: `launch()` builds the
//     pane's list and its switch from the stored settings, and gives the
//     table that list — the ids as the pane normalises them (finding 16 of
//     the M6a review); every change to
//     the list stores and applies the user's whole list
//     (`exclusions.userIDs`), on the success path of every function that
//     changes it; and the switch stores, applies and shows the value it was
//     given. A one-line slip in any of these — a list built empty at launch,
//     `setUserExclusions([])`, an `Add` that never applies, a switch that
//     always applies `true` — would drop exclusions the user made, so a read
//     they refused would happen, with every value test green (review of
//     2026-10-15, finding 0).
//
//  4. Privacy's `On this Mac` draws each place from `StoredLocation`'s own
//     row and reveals only what its value keeps (stage 3).
//
//  And the built-ins the pane lists are `GuardRail`'s four groups, named
//  [Access]: GlintUI cannot import them, so `ExcludedAppsListTests` uses
//  stand-ins and this file holds that the App passes the real ones.
//
//  Comment lines are skipped (`codeLines`): a name may be mentioned in prose.

import Foundation
import Testing

/// `Packages/GlintUI/Tests/GlintUITests/ExclusionAppliedGrepTests.swift` →
/// the repository root.
private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

private let sectionPath = "App/Companion/HousekeepingSettings.swift"

/// The section's code lines, which must have been read.
private func sectionLines() throws -> [String] {
    let source = try String(contentsOf: root.appendingPathComponent(sectionPath), encoding: .utf8)
    let lines = codeLines(of: source)
    #expect(lines.count > 40, "\(sectionPath) was not read: \(lines.count) code lines")
    return lines
}

/// The calls that change what the live table holds.
private let changes = ["setUserExclusions(", "setPrepareApps("]

/// Every function in `lines` with a body, by name, with the index of its
/// declaration and of its last line — the brace-counting of `functionBody`.
private func functions(in lines: [String]) -> [(name: String, first: Int, last: Int)] {
    var found: [(name: String, first: Int, last: Int)] = []
    for (index, line) in lines.enumerated() {
        guard let start = line.range(of: "func ") else { continue }
        let rest = line[start.upperBound...]
        guard let open = rest.firstIndex(of: "(") else { continue }
        let name = String(rest[..<open])
        let body = functionBody(name, in: Array(lines[index...]))
        guard body.contains(where: { $0.line.contains("{") }) else { continue }
        found.append((name, index, index + body.count - 1))
    }
    return found
}

@Test func launchAppliesTheStoredSettingsSynchronously() throws {
    let lines = try sectionLines()
    let launch = functionBody("launch", in: lines)
    #expect(!launch.isEmpty, "\(sectionPath) has no `func launch(`")
    for change in changes {
        let depth = depth(of: change, in: launch)
        #expect(depth != nil, "launch() does not call \(change)")
        #expect(depth == 1, "launch() calls \(change) at depth \(depth ?? -1), inside a closure")
    }
    // From the stored settings, not from what the pane last drew.
    #expect(launch.contains { $0.line.contains("liveProfiles.setPrepareApps(stored.prepareApps)") },
            "launch() does not apply the stored switch")
    // And the pane starts from the same settings: a list built from anything
    // else would be stored over the user's at the first Add or Remove, and a
    // switch drawn from anything else would show what is not in force.
    for line in [
        "let stored = services.preferences.snapshot",
        "exclusions = ExcludedAppsList(userIDs: stored.excludedApps, builtIns: Self.builtIns)",
        "state.prepareApps = stored.prepareApps",
    ] {
        #expect(depth(of: line, in: launch) == 1, "launch() does not say, in its own block: \(line)")
    }
    // The table is given the list the pane draws — the stored ids as
    // `ExcludedAppsList` normalises them, trimmed and lowercased — built
    // first: given the stored ids as read, a hand-edited " com.apple.TextEdit"
    // was listed under `Excluded by you` while the guard read and captured
    // TextEdit (review finding 16).
    let statements = launch.map { $0.line.trimmingCharacters(in: .whitespaces) }
    let built = try #require(statements.firstIndex(
        of: "exclusions = ExcludedAppsList(userIDs: stored.excludedApps, builtIns: Self.builtIns)"
    ), "launch() builds no list from the stored exclusions")
    let applied = try #require(statements.firstIndex(of: "services.access.liveProfiles.setUserExclusions(exclusions.userIDs)"),
                               "launch() does not give the table the list the pane draws: \(statements)")
    #expect(built < applied, "launch() applies the list before it is built")
}

/// The user's list as a change leaves it is what is stored and what is
/// applied — the whole list, from the one value that holds it, in the same
/// function. Anything less would drop exclusions the user made.
@Test func everyChangeStoresAndAppliesTheWholeList() throws {
    let lines = try sectionLines()
    let all = functions(in: lines)
    var storing: Set<String> = []
    for (index, line) in lines.enumerated() {
        for call in ["setExcludedApps(", "setUserExclusions("] {
            guard let argument = callArgument(call, in: line) else { continue }
            guard let owner = all.last(where: { $0.first <= index && index <= $0.last }) else {
                Issue.record("\(sectionPath):\(index + 1) calls \(call) outside a function")
                continue
            }
            if owner.name == "launch" {
                // Launch applies what is stored, as the pane's list holds it,
                // and stores nothing.
                #expect(call == "setUserExclusions(" && argument == "exclusions.userIDs",
                        "launch() calls \(call)\(argument))")
            } else {
                #expect(argument == "exclusions.userIDs",
                        "\(owner.name) calls \(call)\(argument)), not the user's whole list")
                storing.insert(owner.name)
            }
        }
    }
    #expect(storing.contains("applyExclusions"), "applyExclusions() stores and applies nothing: \(storing.sorted())")
    for name in storing {
        guard let function = all.first(where: { $0.name == name }) else { continue }
        let body = lines[function.first ... function.last]
        #expect(body.contains { $0.contains("preferences.setExcludedApps(exclusions.userIDs)") },
                "\(name) applies the list without storing it")
        #expect(body.contains { $0.contains("liveProfiles.setUserExclusions(exclusions.userIDs)") },
                "\(name) stores the list without applying it")
    }
}

/// Every function that changes the list — an `Add`, a `Remove`, a new list —
/// calls `applyExclusions()` after the change, in its own block: on the path
/// where the change happened, not in a branch that refused it.
@Test func everyChangeToTheListIsApplied() throws {
    let lines = try sectionLines()
    let all = functions(in: lines)
    var changing: Set<String> = []
    for (index, line) in lines.enumerated() {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let changes = line.contains("exclusions.add(") || line.contains("exclusions.remove(")
            || trimmed.hasPrefix("exclusions = ") || trimmed.hasPrefix("self.exclusions = ")
        guard changes else { continue }
        // The stored property's own declaration is not a change.
        if trimmed.contains("var exclusions") { continue }
        guard let owner = all.last(where: { $0.first <= index && index <= $0.last }) else {
            Issue.record("\(sectionPath):\(index + 1) changes the list outside a function: \(line)")
            continue
        }
        // Launch builds the list from what is stored (above), and applies it
        // there; it stores nothing.
        if owner.name == "launch" { continue }
        changing.insert(owner.name)
        let body = functionBody(owner.name, in: Array(lines[owner.first...]))
        let applied = body.indices.contains { offset in
            guard owner.first + offset > index, body[offset].line.contains("applyExclusions()") else { return false }
            return depth(of: "applyExclusions()", in: [body[offset]]) == 1
        }
        #expect(applied, "\(owner.name) changes the list (\(sectionPath):\(index + 1)) and never applies it after")
    }
    // An Add and a Remove, at least.
    #expect(changing.count >= 2, "the functions that change the list: \(changing.sorted())")
}

/// D11's switch stores, applies and shows the value it was given — the
/// function's one `Bool` — and nothing else sets what the pane shows.
@Test func theSwitchStoresAppliesAndShowsItsOwnValue() throws {
    let lines = try sectionLines()
    let all = functions(in: lines)
    var switching: [String: String] = [:]
    for (index, line) in lines.enumerated() {
        guard let argument = callArgument("setPrepareApps(", in: line) else { continue }
        guard let owner = all.last(where: { $0.first <= index && index <= $0.last }) else {
            Issue.record("\(sectionPath):\(index + 1) calls setPrepareApps( outside a function")
            continue
        }
        if owner.name == "launch" {
            #expect(argument == "stored.prepareApps", "launch() calls setPrepareApps(\(argument))")
            continue
        }
        let parameter = boolParameter(of: lines[owner.first])
        #expect(parameter != nil, "\(owner.name) does not take the switch's value as its one Bool")
        #expect(argument == parameter, "\(owner.name) calls setPrepareApps(\(argument)), not its own value")
        if let parameter { switching[owner.name] = parameter }
    }
    #expect(!switching.isEmpty, "nothing after launch changes the switch")
    for (name, parameter) in switching {
        guard let function = all.first(where: { $0.name == name }) else { continue }
        let body = lines[function.first ... function.last]
        for expected in ["preferences.setPrepareApps(\(parameter))", "liveProfiles.setPrepareApps(\(parameter))",
                         "state.prepareApps = \(parameter)"]
        {
            #expect(body.contains { $0.contains(expected) }, "\(name) does not say \(expected)")
        }
    }
    // What the switch shows is set only from what is stored or what was
    // chosen.
    for (index, line) in lines.enumerated() where line.contains("state.prepareApps =") {
        let owner = all.last { $0.first <= index && index <= $0.last }
        let expected = owner?.name == "launch" ? "stored.prepareApps" : owner.flatMap { switching[$0.name] }
        let assigned = line.components(separatedBy: "state.prepareApps =").last?
            .trimmingCharacters(in: .whitespaces)
        #expect(expected != nil && assigned == expected,
                "\(sectionPath):\(index + 1) shows a switch from neither the settings nor the choice: \(line)")
    }
}

@Test func everyChangeAfterLaunchIsReconciledAfterwards() throws {
    let lines = try sectionLines()
    let all = functions(in: lines)
    // Every line that changes the table is inside a function that is checked.
    var changing: Set<String> = []
    for (index, line) in lines.enumerated() where changes.contains(where: { line.contains($0) }) {
        let owner = all.last { $0.first <= index && index <= $0.last }
        #expect(owner != nil, "\(sectionPath):\(index + 1) changes the table outside a function: \(line)")
        if let owner { changing.insert(owner.name) }
    }
    #expect(changing.contains("launch"), "launch() changes nothing")
    let others = changing.subtracting(["launch"])
    // The exclusions' path and the switch's path, at least.
    #expect(others.count >= 2, "the functions that change the table after launch: \(others.sorted())")
    for name in others {
        guard let function = all.first(where: { $0.name == name }) else { continue }
        let body = Array(lines[function.first ... function.last])
        let lastChange = body.lastIndex { line in changes.contains { line.contains($0) } }
        let reconcile = body.lastIndex { $0.contains("profilesChanged(") }
        #expect(reconcile != nil, "\(name) changes the table and never asks the reader to reconcile")
        if let lastChange, let reconcile {
            #expect(reconcile > lastChange, "\(name) reconciles before its last change")
            #expect(body[reconcile].contains("reader.profilesChanged()"),
                    "\(name) does not ask the access kit's reader: \(body[reconcile])")
        }
    }
    // Each of the two settings has a path of its own after launch.
    for change in changes {
        let paths = others.filter { name in
            guard let function = all.first(where: { $0.name == name }) else { return false }
            return lines[function.first ... function.last].contains { $0.contains("liveProfiles." + change) }
        }
        #expect(!paths.isEmpty, "nothing after launch changes the table through \(change)")
    }
}

@Test func theBuiltInsAreGuardRailsFourGroups() throws {
    let code = try sectionLines().joined(separator: "\n")
    for group in ["passwordManagers", "terminals", "system", "glint"] {
        #expect(code.contains("ExcludedAppsGroup(.\(group), ids: GuardRail.\(group))"),
                "the pane's built-ins do not take GuardRail.\(group)")
    }
}

/// Privacy's `On this Mac` draws every place `StoredLocation` names, each
/// row from its own value — something is there when any of its places is —
/// and `Reveal in Finder` selects only what `revealed(exists:)` keeps: the
/// section asks the file system and decides nothing (stage 3, from lane H's
/// review, finding 6). A place gone by the time Reveal is clicked is redrawn
/// rather than revealed as nothing. Since M9 each is given the memory folder,
/// which `Memories` is in.
@Test func privacyShowsAndRevealsWhatTheValuesSay() throws {
    let lines = try sectionLines()
    let rows = functionBody("storedLocations", in: lines).map(\.line)
    #expect(rows.contains {
        $0.contains("StoredLocation.allCases.map { $0.row(exists: Self.exists, memoryFolder: memoryFolder) }")
    },
            "a place is drawn past its own row: \(rows)")
    // Read whole, in order: a place gone since the pane was drawn is
    // redrawn as `Nothing here yet` and Finder is never handed an empty
    // selection — the guard between the two went unheld until the seam
    // review's finding 2.
    let reveal = functionBody("reveal", in: lines).map { $0.line.trimmingCharacters(in: .whitespaces) }
    #expect(reveal == [
        "func reveal(_ location: StoredLocation) {",
        "let urls = location.revealed(exists: Self.exists, memoryFolder: memoryFolder)",
        "guard !urls.isEmpty else {",
        "state.locations = storedLocations()",
        "return",
        "}",
        "NSWorkspace.shared.activateFileViewerSelecting(urls)",
        "}",
    ], "Reveal does not select only what is there, or say when nothing is: \(reveal)")
    let exists = functionBody("exists", in: lines).map(\.line)
    #expect(exists.contains { $0.contains("FileManager.default.fileExists(atPath: url.path)") })
}

/// The function finder sees what it is asked about: a function, its last
/// line, and nothing outside it.
@Test func theFunctionFinderReadsWhatItNames() {
    let lines = [
        "final class A {",
        "    func launch() {",
        "        set(1)",
        "    }",
        "    private func change(_ on: Bool) {",
        "        Task { await go() }",
        "    }",
        "    func required(_ x: Int)",
        "}",
    ]
    let found = functions(in: lines)
    #expect(found.map(\.name) == ["launch", "change"])
    #expect(found.map(\.first) == [1, 4])
    #expect(found.map(\.last) == [3, 6])
}

/// What a call is given: the text between its parentheses, nested ones
/// included; nil where the line does not make the call.
private func callArgument(_ call: String, in line: String) -> String? {
    guard let start = line.range(of: call) else { return nil }
    var depth = 1
    var argument = ""
    for character in line[start.upperBound...] {
        if character == "(" { depth += 1 }
        if character == ")" { depth -= 1 }
        if depth == 0 { return argument.trimmingCharacters(in: .whitespaces) }
        argument.append(character)
    }
    return nil
}

/// The name a function's one `Bool` parameter goes by inside it; nil where
/// it takes anything else.
private func boolParameter(of declaration: String) -> String? {
    guard let open = declaration.range(of: "func ")
        .flatMap({ declaration[$0.upperBound...].firstIndex(of: "(") }),
        let close = declaration[open...].firstIndex(of: ")") else { return nil }
    let parameters = declaration[declaration.index(after: open) ..< close]
    guard !parameters.contains(","), let colon = parameters.firstIndex(of: ":") else { return nil }
    guard parameters[parameters.index(after: colon)...].trimmingCharacters(in: .whitespaces) == "Bool" else {
        return nil
    }
    return parameters[..<colon].split(separator: " ").last.map(String.init)
}

/// The two readers see what they are asked about.
@Test func theArgumentReadersReadWhatTheyName() {
    #expect(callArgument("set(", in: "    a.set(b.c)") == "b.c")
    #expect(callArgument("set(", in: "    a.set(f(x), y) // z") == "f(x), y")
    #expect(callArgument("set(", in: "    a.set([])") == "[]")
    #expect(callArgument("set(", in: "    a.set()") == "")
    #expect(callArgument("put(", in: "    a.set(b)") == nil)
    #expect(boolParameter(of: "    func toggle(_ on: Bool) {") == "on")
    #expect(boolParameter(of: "    private func toggle(isOn: Bool) {") == "isOn")
    #expect(boolParameter(of: "    func toggle(_ on: Bool, _ x: Int) {") == nil)
    #expect(boolParameter(of: "    func toggle(_ id: String) {") == nil)
    #expect(boolParameter(of: "    func toggle() {") == nil)
}
