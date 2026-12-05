//  NoVoiceAlertGrepTests.swift — the voices ask inside the companion window,
//  fit its column, and App runs their rules (M6a lane L; D27, D32).
//
//  The Voices window retired in M6a: its editor and importer live in
//  Settings › Voice, re-laid out for the fixed window's 504 pt column, and
//  its questions — unsaved changes, Remove — are K1's in-window
//  `CompanionConfirmation`. So App's voices code opens no window and runs no
//  `NSAlert`, and the voices' views use none of what made the M5 window 720
//  wide or modal: a split view, a sheet, a system confirmation dialog.
//
//  The voices' rules are GlintUI's values (`LibraryState`, `LibraryVisit`,
//  `LibraryPlace`, `VoicesWindowState.opening`), tested there; App's
//  `LibrarySettings` and `VoicesPaneController` only run them — and a rule no
//  caller runs is no rule (CLAUDE.md pattern 2). The window's hooks are the
//  protocol's own requirements, so its do-nothing defaults cannot answer in
//  their place, and each runs its rule: the window asks before leaving the
//  voices, its discard drops the edit, a change of route resets and
//  refreshes them; what the step makes becomes the voice in use; and a
//  voices' start is asked only where the voices are on screen.
//
//  `App/` has no test target (CLAUDE.md), so this is held by reading the
//  files, comment lines skipped (`codeLines`); a statement split over
//  several lines is read whole (`braced(opening:in:)`).

import Foundation
import Testing

/// `Packages/GlintUI/Tests/GlintUITests/NoVoiceAlertGrepTests.swift` → the
/// repository root.
private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

/// Every Swift file under `folder`, as repository-relative paths.
private func swiftFiles(under folder: String) -> [String] {
    let url = root.appendingPathComponent(folder)
    guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { return [] }
    var paths: [String] = []
    for case let file as URL in walk where file.pathExtension == "swift" {
        paths.append(String(file.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1)))
    }
    return paths.sorted()
}

private func code(of path: String) throws -> [String] {
    codeLines(of: try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8))
}

/// App's voices code — the pane controller, the library and the section that
/// hosts them — shows nothing in a window of its own and asks nothing in an
/// alert. Mutation: restore the M5 window's `NSAlert` in
/// `VoicesPaneController`.
@Test func theVoicesAppOpensNoWindowAndNoAlert() throws {
    let files = swiftFiles(under: "App/Voices") + ["App/Companion/LibrarySettings.swift"]
    #expect(files.contains("App/Voices/VoicesPaneController.swift") && files.count >= 3,
            "App/Voices was not read: \(files)")
    for path in files {
        let lines = try code(of: path)
        #expect(lines.count > 20, "\(path) was not read: \(lines.count) code lines")
        for line in lines {
            #expect(!names(line, "NSAlert"), "\(path) asks in an NSAlert: \(line)")
            #expect(!line.contains("NSWindow("), "\(path) opens a window of its own: \(line)")
        }
    }
}

/// The voices' views — Settings › Voice, its panels, onboarding's step and
/// the shared state — hold no split view, sheet or confirmation dialog.
/// Mutation: restore the importer's `.sheet` on `VoicePane`.
@Test func theVoicesViewsHoldNoSplitSheetOrDialog() throws {
    let views = "Packages/GlintUI/Sources/GlintUI/Views/"
    let files = swiftFiles(under: views + "Voices") + swiftFiles(under: views + "Companion/Library")
    #expect(files.contains(views + "Companion/Library/VoicePane.swift") && files.count >= 9,
            "the voices' views were not read: \(files)")
    for path in files {
        for line in try code(of: path) {
            #expect(!names(line, "HSplitView"), "\(path) splits the column: \(line)")
            #expect(!line.contains(".sheet("), "\(path) asks in a sheet: \(line)")
            #expect(!line.contains(".confirmationDialog("), "\(path) asks in a system dialog: \(line)")
        }
    }
}

// MARK: - App runs the voices' rules

private let librarySettings = "App/Companion/LibrarySettings.swift"
private let paneController = "App/Voices/VoicesPaneController.swift"

/// The statement that starts where `opening` first appears in `lines`, read
/// to the close of the first brace it opens, its lines joined with spaces —
/// an `if`'s condition and its whole block, however many lines it takes.
/// Nil when `opening` is not there or its brace never closes.
private func braced(opening: String, in lines: [String]) -> String? {
    guard let index = lines.firstIndex(where: { $0.contains(opening) }),
          let start = lines[index].range(of: opening) else { return nil }
    var text = ""
    var depth = 0
    var opened = false
    for (offset, line) in lines[index...].enumerated() {
        for character in offset == 0 ? lines[index][start.lowerBound...] : Substring(line) {
            text.append(character)
            switch character {
            case "{": depth += 1; opened = true
            case "}": depth -= 1
            default: break
            }
            if opened, depth <= 0 { return text }
        }
        text.append(" ")
    }
    return nil
}

/// The lines of a `switch` case: from the line holding `label` to the line
/// before the next `case`, or the body's end.
private func caseLines(_ label: String, in body: [String]) -> [String] {
    guard let start = body.firstIndex(where: { $0.contains(label) }) else { return [] }
    let rest = body[(start + 1)...]
    let end = rest.firstIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix("case ") } ?? body.endIndex
    return Array(body[start ..< end])
}

/// A declaration as a caller sees it: from `func` to its brace, with each
/// parameter's internal name dropped — what a protocol's requirement and
/// the method that satisfies it share. A method that differs in any of it
/// is another method, and the protocol's default answers instead.
private func signature(_ line: String) -> String? {
    guard let start = line.range(of: "func ") else { return nil }
    var declaration = String(line[start.lowerBound...])
    if let brace = declaration.range(of: "{") { declaration = String(declaration[..<brace.lowerBound]) }
    var words = declaration.trimmingCharacters(in: .whitespaces)
    // `label name:` → `label:`, `_ name:` → `_:`.
    while let pair = words.range(of: #"\w+ \w+:"#, options: .regularExpression) {
        let label = words[pair].split(separator: " ")[0]
        words.replaceSubrange(pair, with: label + ":")
    }
    return words
}

/// The requirements of the companion window's `CompanionSection` (S2's), as
/// declared: the lines of the protocol's own block.
private func sectionRequirements() throws -> [String] {
    let lines = try code(of: "App/Companion/CompanionSection.swift")
    guard let start = lines.firstIndex(where: { $0.contains("protocol CompanionSection") }) else { return [] }
    let rest = lines[(start + 1)...]
    let end = rest.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "}" } ?? lines.endIndex
    return Array(lines[(start + 1) ..< end])
}

/// The window's hooks in `LibrarySettings` run the voices' rules: before it
/// leaves the voices — another pane or step, or closing — the window asks
/// `LibraryState`'s question; its discard drops the edit; a change of route
/// resets and refreshes the voices as `LibraryVisit` says; Glint coming
/// forward refreshes them; and a start opens them in place. Each hook is the
/// requirement itself, word for word, so `CompanionSection`'s do-nothing
/// default — which would leave without asking, then reset the voices and
/// drop the guide — cannot stand in for it. Mutations: rename the
/// `confirmationBeforeLeaving` hook; `routeDidChange` never resets.
@Test func theWindowsHooksRunTheVoicesRules() throws {
    let section = try code(of: librarySettings)
    let requirements = try sectionRequirements()
    #expect(section.contains { $0.contains("final class LibrarySettings: CompanionSection") },
            "LibrarySettings is not a CompanionSection")
    for hook in ["confirmationBeforeLeaving", "discardChanges", "routeDidChange", "appDidBecomeActive"] {
        let required = requirements.first { $0.contains("func \(hook)(") }.flatMap(signature)
        let implemented = section.first { $0.contains("func \(hook)(") }.flatMap(signature)
        #expect(required != nil, "CompanionSection no longer requires \(hook)")
        #expect(implemented == required,
                "LibrarySettings' \(hook) is not the requirement, so the default answers: \(String(describing: implemented))")
    }

    let asks = functionBody("confirmationBeforeLeaving", in: section)
    #expect(depth(of: "guard LibraryState.holdsVoices(route) else { return nil }", in: asks) == 1,
            "the window's question is not asked of the voices' routes alone")
    #expect(depth(of: "return voices.state.confirmationBeforeLeaving()", in: asks) == 1,
            "the window leaves the voices without LibraryState's question")

    let discards = functionBody("discardChanges", in: section)
    #expect(depth(of: "guard LibraryState.holdsVoices(route) else { return }", in: discards) == 1)
    #expect(depth(of: "voices.discardChanges()", in: discards) == 1, "the window's discard keeps the edit")

    let changes = functionBody("routeDidChange", in: section)
    #expect(depth(of: "let change = LibraryVisit.change(from: routeOnScreen, to: route)", in: changes) == 1,
            "a change of route is not LibraryVisit's to judge")
    #expect(depth(of: "routeOnScreen = route", in: changes) == 1, "the route on screen is not kept")
    let lines = changes.map(\.line)
    #expect(braced(opening: "if change.resets", in: lines)?.contains("voices.reset()") == true,
            "leaving the voices does not reset them")
    #expect(braced(opening: "if change.refreshes", in: lines)?.contains("voices.refresh()") == true,
            "arriving at the voices does not refresh them")

    let forward = functionBody("appDidBecomeActive", in: section)
    #expect(depth(of: "guard LibraryState.holdsVoices(routeOnScreen) else { return }", in: forward) == 1)
    #expect(depth(of: "voices.refresh()", in: forward) == 1, "Glint coming forward does not refresh the voices")

    let opens = functionBody("open", in: section).map(\.line)
    let inPlace = braced(opening: "if let start, LibraryState.holdsVoices(services.model.companionRoute)", in: opens)
    #expect(inPlace?.contains("voices.start(start)") == true, "a start does not open the voices on screen")
}

/// `VoicesPaneController` runs what the rules decide: the window's discard
/// and a reset reach `LibraryState`; a start runs what
/// `VoicesWindowState.opening` returns; and a Save or an Import follows
/// `LibraryPlace.afterMaking` — on the step, the voice made becomes the one
/// in use. Mutation: `.useAndReturn` never activates the voice.
@Test func thePaneControllerRunsWhatTheRulesSay() throws {
    let controller = try code(of: paneController)

    #expect(depth(of: "state.discardChanges()", in: functionBody("discardChanges", in: controller)) == 1,
            "the window's discard does not reach LibraryState")
    let reset = functionBody("reset", in: controller)
    #expect(depth(of: "state.reset()", in: reset) == 1, "a reset does not reach LibraryState")
    #expect(depth(of: "stopScan()", in: reset) == 1, "a reset leaves the scan running")

    let start = functionBody("start", in: controller).map(\.line)
    #expect(braced(opening: "if case let .run(choice) = state.voices.opening(start)", in: start)?
        .contains("choice.run(on: self)") == true, "a start does not run what opening returns")

    for maker in ["save", "importSelected"] {
        #expect(depth(of: "made(id, in: place)", in: functionBody(maker, in: controller)) != nil,
                "\(maker) does not follow LibraryPlace.afterMaking")
    }
    let made = functionBody("made", in: controller).map(\.line)
    #expect(made.contains { $0.contains("switch place.afterMaking(id)") }, "what follows is not LibraryPlace's")
    #expect(caseLines("case let .useAndReturn(id):", in: made).contains { $0.contains("library.activate?(id)") },
            "the step makes a voice and does not use it")
    #expect(caseLines("case let .editor(id):", in: made).contains { $0.contains("select(id)") },
            "the pane does not open the voice it made")
}

/// A voices' start — onboarding's `Import from a skill…` or `Write one…` — is
/// asked only by the step, which is drawn only where the voices are on
/// screen, so `LibrarySettings.open(start:)` opens it in place and has no
/// start to keep for a later route. Every other way in passes none.
/// Mutation: the popover's way in asks for the importer.
@Test func onlyTheStepAsksForAVoicesStart() throws {
    var starts: [String] = []
    for path in swiftFiles(under: "App") {
        for line in try code(of: path) {
            if !line.contains("func open("), let call = line.range(of: "open(start: ") {
                let argument = line[call.upperBound...].prefix { $0 != ")" }
                let forwards = argument == "start" && line.contains("model.openVoices = {")
                #expect(argument == "nil" || forwards, "\(path) asks the voices for a start: \(line)")
            }
            if line.contains("openVoices("), !line.contains("openVoices()") { starts.append(path) }
        }
    }
    #expect(starts == [librarySettings], "only the step asks AppModel.openVoices for a start: \(starts)")
    let content = functionBody("content", in: try code(of: librarySettings)).map(\.line)
    #expect(caseLines("case .onboarding(.voice):", in: content).contains { $0.contains("model.openVoices(start)") },
            "the start is asked from somewhere other than the step")
}

/// The checks see what they name, and not what they do not.
@Test func theVoiceChecksSeeWhatTheyName() {
    #expect(names("let alert = NSAlert()", "NSAlert"))
    #expect(!names("// NSAlerts are gone", "NSAlert"), "a longer word is not the name")
    #expect(codeLines(of: "// let alert = NSAlert()\nlet x = 1").count == 1, "comment lines are skipped")
    #expect(names("HSplitView {", "HSplitView"))

    // A statement is read to the close of its first brace, across lines.
    let lines = ["    if let a, holds(b) {", "        run(a)", "    }", "    after()"]
    #expect(braced(opening: "if let a", in: lines) == "if let a, holds(b) {         run(a)     }")
    #expect(braced(opening: "if x", in: ["if x { y() }"]) == "if x { y() }")
    #expect(braced(opening: "if x", in: ["_ = x"]) == nil)
    #expect(braced(opening: "if x {", in: ["if x {", "  y()"]) == nil, "a brace that never closes reads nothing")
    #expect(caseLines("case .a:", in: ["switch v {", "case .a:", "  one()", "case .b:", "  two()", "}"])
        == ["case .a:", "  one()"])

    // A signature drops internal names, keeps labels, types and the result.
    #expect(signature("    func discardChanges(on route: CompanionRoute) {") == "func discardChanges(on: CompanionRoute)")
    #expect(signature("func routeDidChange(to route: CompanionRoute?, windowOnScreen _: Bool) {")
        == signature("func routeDidChange(to route: CompanionRoute?, windowOnScreen: Bool)"))
    #expect(signature("func ask(_ route: CompanionRoute) -> LeaveConfirmation? {")
        == "func ask(_: CompanionRoute) -> LeaveConfirmation?")
    #expect(signature("func ask(_ route: CompanionRoute?) -> LeaveConfirmation? {")
        != signature("func ask(_ route: CompanionRoute) -> LeaveConfirmation?"), "another type is another method")
    #expect(signature("func ask(route: CompanionRoute) {") != signature("func ask(_ route: CompanionRoute)"),
            "another label is another method")
}
