//  CompanionGrepTests.swift — the App half of the M6a scaffold, held by
//  reading the files (M6a lane S2).
//
//  `App/` has no test target (CLAUDE.md), so the rules the companion window,
//  the launch, the relaunch and the Coordinator's seams rely on are held here,
//  as `LaunchOrderGrepTests` and `AppSplitGrepTests` hold theirs: the grant is
//  re-read on activation; the prompt for it runs only behind the Permissions
//  step's button; the ways into the window ask `CompanionRouting`; the login
//  item is never registered at launch; both spark guards ask the gate and
//  return its answer; the sections launch before anything reads a setting;
//  the launch asks `LaunchSurface` with what is true of it; the spark's pause
//  and the onboarding record each have one writer, and the window keeps the
//  record as it is walked; the window asks the section on screen before it
//  leaves a route and tells every section it closed (D32); closing a window
//  hides Glint only when it was the last of its own; Glint's own relaunch
//  carries its arguments; the exclusive seam runs in the engine's lane and
//  queues a refusal again; and Try it's events carry bundle ids and nothing
//  else. Comment lines are skipped (`codeLines`): a name may be mentioned in
//  prose. A call split over several lines is read whole
//  (`expression(at:line:in:)`).

import Foundation
import Testing
@testable import GlintUI

/// The repository root, from this file's own path:
/// `Packages/GlintUI/Tests/GlintUITests/CompanionGrepTests.swift`.
private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

/// The code lines of a file this test names, which must have been read.
private func lines(of path: String) throws -> [String] {
    let lines = try code(of: path)
    #expect(lines.count > 10, "\(path) was not read: \(lines.count) code lines")
    return lines
}

/// The code lines of any file, however short.
private func code(of path: String) throws -> [String] {
    codeLines(of: try String(contentsOf: repository.appendingPathComponent(path), encoding: .utf8))
}

/// Every Swift file of the product: `App/` and each package's `Sources/`,
/// as repository-relative paths.
private func productSwiftFiles() -> [String] {
    let roots = ["App"] + ["GlintCore", "GlintAccess", "GlintEngines", "GlintUI"].map { "Packages/\($0)/Sources" }
    var paths: [String] = []
    for root in roots {
        let url = repository.appendingPathComponent(root)
        guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
        for case let file as URL in walk where file.pathExtension == "swift" {
            paths.append(String(file.path.dropFirst(repository.path.count + 1)))
        }
    }
    return paths.sorted()
}

/// The files among `productSwiftFiles()` whose code names `identifier`.
private func filesNaming(_ identifier: String) throws -> [String] {
    try productSwiftFiles().filter { path in try code(of: path).contains { names($0, identifier) } }
}

/// Every body of a function called `name` that has one — a protocol's
/// requirement has none, and is skipped — with the brace depth of each line
/// (`functionBody`).
private func bodies(of name: String, in lines: [String]) -> [[(line: String, depth: Int)]] {
    lines.indices.filter { lines[$0].contains("func \(name)(") && lines[$0].contains("{") }
        .map { functionBody(name, in: Array(lines[$0...])) }
}

/// The lines of the block that opens on the first line containing `opening`
/// — an initialiser, which `functionBody` cannot find by `func`.
private func block(opening: String, in lines: [String]) -> [String] {
    guard let start = lines.firstIndex(where: { $0.contains(opening) }) else { return [] }
    let renamed = ["func block("] + lines[(start + 1)...]
    return functionBody("block", in: renamed).dropFirst().map(\.line)
}

private func body(_ name: String, in path: String) throws -> [(line: String, depth: Int)] {
    let found = functionBody(name, in: try lines(of: path))
    #expect(!found.isEmpty, "\(path) has no `func \(name)(`")
    return found
}

/// The expression that starts at `start` on `lines[index]`, read across the
/// lines after it until the first bracket it opens — `(`, `[` or `{` — is
/// closed again, joined with spaces: a call split over several lines is read
/// whole, and a one-line call stops at its own closing parenthesis. Nil when
/// the brackets never close.
private func expression(at start: String.Index, line index: Int, in lines: [String]) -> String? {
    var text = ""
    var depth = 0
    var opened = false
    for (offset, line) in lines[index...].enumerated() {
        for character in offset == 0 ? lines[index][start...] : Substring(line) {
            text.append(character)
            switch character {
            case "(", "[", "{": depth += 1; opened = true
            case ")", "]", "}": depth -= 1
            default: break
            }
            if opened, depth <= 0 { return text }
        }
        text.append(" ")
    }
    return nil
}

/// The expression that starts where `opening` first appears in `lines`
/// (`expression(at:line:in:)`).
private func expression(opening: String, in lines: [String]) -> String? {
    guard let index = lines.firstIndex(where: { $0.contains(opening) }),
          let range = lines[index].range(of: opening) else { return nil }
    return expression(at: range.lowerBound, line: index, in: lines)
}

// MARK: - The grant

/// Activation re-reads the grant in its own block — not in a task, which
/// would let the menu render the old state first (ARCHITECTURE §5, D19).
@Test func activationRefreshesTrust() throws {
    let activation = try body("applicationDidBecomeActive", in: "App/AppDelegate.swift")
    #expect(depth(of: "refreshTrust()", in: activation) == 1,
            "applicationDidBecomeActive no longer calls refreshTrust() in its own block")
}

/// `AXIsProcessTrustedWithOptions` — the call that can show the system's
/// prompt — runs only behind the Permissions step's own `Allow
/// Accessibility…` (ARCHITECTURE §5). Held call by call, not file by file:
/// the file that holds the prompt also holds the section's `launch()`, its
/// route changes, the step's appearances and the grant's changes, and a
/// prompt added to any of them — at every launch, or every time the step
/// appears — passed a check of which file names the call (the M6a review's
/// finding 1). So: the call is named only inside `promptForAccessibility`;
/// that is called once, in `allowAccessibility()`'s own block; and that is
/// called once in the whole product, by the step's button.
@Test func onlyThePermissionsStepPrompts() throws {
    #expect(productSwiftFiles().count > 200, "the walk read \(productSwiftFiles().count) files")
    let path = "App/Companion/OnboardingSteps.swift"
    #expect(try filesNaming("AXIsProcessTrustedWithOptions") == [path])
    let section = try lines(of: path)

    let prompt = try body("promptForAccessibility", in: path)
    let named = section.filter { names($0, "AXIsProcessTrustedWithOptions") }
    #expect(named.count == 1, "the prompt is named \(named.count) times: \(named)")
    #expect(named.allSatisfy { line in prompt.contains { $0.line == line } },
            "the prompt is called outside promptForAccessibility: \(named)")
    #expect(depth(of: "AXIsProcessTrustedWithOptions(", in: prompt) == 1)

    var asks: [String] = []
    for file in productSwiftFiles() {
        for line in try code(of: file) where line.contains("promptForAccessibility(")
            && !line.contains("func promptForAccessibility(")
        {
            asks.append("\(file): \(line.trimmingCharacters(in: .whitespaces))")
        }
    }
    #expect(asks == ["\(path): Self.promptForAccessibility()"], "the prompt is asked for from elsewhere: \(asks)")
    let allow = try body("allowAccessibility", in: path)
    #expect(depth(of: "Self.promptForAccessibility()", in: allow) == 1,
            "Allow Accessibility… does not raise the prompt in its own block")

    var presses: [String] = []
    for file in productSwiftFiles() {
        for line in try code(of: file) where line.contains("allowAccessibility()")
            && !line.contains("func allowAccessibility(")
        {
            presses.append("\(file): \(line.trimmingCharacters(in: .whitespaces))")
        }
    }
    #expect(presses == [
        "Packages/GlintUI/Sources/GlintUI/Views/Companion/Onboarding/PermissionsStep.swift: "
            + "Button(Copy.Onboarding.allowAccessibility) { actions.allowAccessibility() }",
    ], "Allow Accessibility… is run by something but its button: \(presses)")
}

// MARK: - The ways in

/// The ways into the window go where `CompanionRouting` says (D22), so the
/// rule its tests hold (`CompanionRouteTests`) is the rule Glint runs: the
/// shortcut pressed while untrusted — the hotkey's own guard and the explicit
/// read's refusal — is the entry `.hotkeyUntrusted`; every entry is routed by
/// it; the voices' section asks it for the pane. Only the error row's
/// `Open Settings`, which the user pressed, names Permissions itself, with
/// no reason.
@Test func theWaysInAskCompanionRouting() throws {
    for (path, name) in [("App/Coordinator.swift", "invokeFromHotkey"), ("App/Coordinator+Notices.swift", "present")] {
        let found = try body(name, in: path)
        #expect(found.contains { $0.line.contains("openCompanion(.hotkeyUntrusted)") },
                "\(path)'s \(name) does not open Permissions through CompanionRouting")
    }
    for path in productSwiftFiles() where path.hasPrefix("App/") {
        for line in try code(of: path) where line.contains("openPermissions(") {
            #expect(line.contains("openPermissions(.none)"), "\(path) opens Permissions past CompanionRouting: \(line)")
        }
    }

    let entries = try body("openCompanion", in: "App/AppDelegate.swift")
    #expect(entries.contains { $0.line.contains("CompanionRouting.route(for: entry, record: model.onboardingRecord)") },
            "AppDelegate.openCompanion does not ask CompanionRouting")
    let voices = try body("open", in: "App/Companion/LibrarySettings.swift")
    #expect(voices.contains { $0.line.contains("CompanionRouting.route(for: .openVoices,") },
            "the voices' way in does not ask CompanionRouting")
}

// MARK: - The login item

/// `Open Glint when you log in` is the user's choice (D17, LD4): the system
/// service is named in one file, the login item is registered or
/// unregistered only from Settings › General's toggle and Done, and neither
/// `applicationDidFinishLaunching` nor any section's `launch()` registers it —
/// directly or through either of those two.
@Test func loginItemIsNeverRegisteredAtLaunch() throws {
    #expect(try filesNaming("SMAppService") == ["App/Companion/LoginItem.swift"])

    // `register(` covers `unregister(` too; the other two are the only
    // functions allowed to register, so calling one at launch is registering.
    func registers(_ line: String) -> Bool {
        ["register(", "setOpenAtLogin(", "finishOnboarding("].contains { line.contains($0) }
    }
    let launch = try body("applicationDidFinishLaunching", in: "App/AppDelegate.swift")
    #expect(!launch.contains { registers($0.line) }, "applicationDidFinishLaunching registers something")

    let companion = productSwiftFiles().filter { $0.hasPrefix("App/Companion/") }
    #expect(companion.count >= 7, "App/Companion holds \(companion.count) files")
    for path in companion {
        for launchBody in bodies(of: "launch", in: try code(of: path)) {
            if let line = launchBody.first(where: { registers($0.line) }) {
                Issue.record("\(path)'s launch() registers: \(line.line)")
            }
        }
    }

    let allowed = [
        ("App/Companion/ShortcutSettings.swift", "setOpenAtLogin"),
        ("App/Companion/OnboardingSteps.swift", "finishOnboarding"),
    ]
    let allowedLines = try allowed.flatMap { path, name in try body(name, in: path).map { "\(path)\t\($0.line)" } }
    for path in productSwiftFiles() where path.hasPrefix("App/") {
        for line in try code(of: path)
            where line.contains("loginItem.register(") || line.contains("loginItem.unregister(")
        {
            #expect(allowedLines.contains("\(path)\t\(line)"),
                    "\(path) registers the login item outside setOpenAtLogin and finishOnboarding: \(line)")
        }
    }
}

// MARK: - The spark gate

/// Both guards — before the read and after it — ask `SparkGate` through one
/// `sparkAllowed`, which asks the registry for a re-check when the engine's
/// own state dropped the gesture (D20). Neither is the bare pause any more.
@Test func bothSparkGuardsConsultTheGate() throws {
    let path = "App/Coordinator+Spark.swift"
    for guardName in ["gestureDetected", "considerSpark"] {
        let guardBody = try body(guardName, in: path)
        #expect(guardBody.contains { names($0.line, "sparkAllowed") }, "\(guardName) does not ask sparkAllowed")
        #expect(!guardBody.contains { $0.line.contains("!sparkPaused") }, "\(guardName) guards on !sparkPaused")
    }
    let gate = try body("sparkAllowed", in: path)
    let verdict = try #require(expression(opening: "SparkGate.verdict(", in: gate.map(\.line)),
                               "sparkAllowed does not ask SparkGate")
    // The gate is given the live facts, each as it is now — not a constant
    // that would keep the spark on with no engine ready (D20, LD5).
    for argument in [
        "paused: sparkPaused", "trusted: access.isTrusted()",
        "engineRegistered: registry.current != nil", "engineStatus: registry.currentStatus",
    ] {
        #expect(verdict.contains(argument + ",") || verdict.contains(argument + ")"),
                "sparkAllowed does not give the gate `\(argument)`: \(verdict)")
    }
    // …and its answer is the guard's: a pause-only rule after asking it
    // would undo the gate with the call still there.
    #expect(gate.contains { $0.line.contains("let verdict = SparkGate.verdict(") }
        && gate.contains { $0.line.contains("return verdict == .allowed") },
        "sparkAllowed does not return the gate's verdict")
    #expect(gate.contains { $0.line.contains("SparkGate.asksForRecheck(") && $0.line.contains("recheckAfterDroppedGesture()") },
            "a dropped gesture no longer asks for a re-check")
}

// MARK: - The launch

/// The sections launch in `applicationDidFinishLaunching`'s own block, after
/// the M5 holders and before the observer starts, the hotkey is installed
/// and the engine warms — so what a section applies from the stored settings
/// is in place before anything reads it.
@Test func sectionsLaunchBeforeTheWarm() throws {
    let launch = try body("applicationDidFinishLaunching", in: "App/AppDelegate.swift")
    func index(_ needle: String) throws -> Int {
        try #require(launch.firstIndex { $0.line.contains(needle) }, "applicationDidFinishLaunching has no `\(needle)`")
    }
    let sections = try index("$0.launch()")
    #expect(try index("coordinator.voices.launch()") < sections, "the sections launch before the voices")
    // M9's seam: memory's holder launches with the M5 holders, before the
    // sections — lane M's Settings › Memory reads what it applies.
    #expect(try index("coordinator.memory.launch()") < sections, "the sections launch before memory's holder")
    #expect(sections < (try index("coordinator.start()")), "the observer starts before the sections launch")
    #expect(sections < (try index("hotkey.install(")), "the hotkey is installed before the sections launch")
    #expect(sections < (try index("warmCurrent()")), "the launch warm comes before the sections launch")
    #expect(depth(of: "sections.forEach { $0.launch() }", in: launch) == 1,
            "the sections launch inside a closure: \(launch[sections].line)")
}

/// The receiving half of D18: the launch asks `LaunchSurface` with what is
/// true of this launch — the record as read, the grant as checked at the
/// launch's start, the step Glint's own relaunch carried in the process
/// arguments, and whether this run is simulated — and opens what it says.
/// A constant for any of them passes `LaunchSurfaceTests` and opens the
/// wrong thing: `Restart Glint` coming back to no window, an untrusted
/// launch after completion opening nothing (the M6a review's finding 4).
@Test func theLaunchAsksLaunchSurfaceWithWhatIsTrue() throws {
    let path = "App/AppDelegate.swift"
    let launch = try body("applicationDidFinishLaunching", in: path)
    let launchLines = launch.map(\.line)
    func index(_ needle: String) throws -> Int {
        try #require(launchLines.firstIndex { $0.contains(needle) }, "applicationDidFinishLaunching has no `\(needle)`")
    }
    let resume = "let resumeStep = LaunchArguments.resumeStep(in: ProcessInfo.processInfo.arguments)"
    let trust = "model.isAccessibilityTrusted = access.isTrusted()"
    let opening = "if case let .open(route, reason) = surface {"
    for needed in [trust, resume, "let surface = LaunchSurface.decide(", opening] {
        #expect(depth(of: needed, in: launch) == 1, "the launch does not `\(needed)` in its own block")
    }
    #expect(try index(trust) < index("LaunchSurface.decide("), "the surface is decided before the grant is read")
    let decide = try #require(expression(opening: "LaunchSurface.decide(", in: launchLines))
    #expect(squeezed(decide) == """
    LaunchSurface.decide(record: model.onboardingRecord, trusted: model.isAccessibilityTrusted, \
    resumeStep: resumeStep, simulated: simulated)
    """, "the launch asks LaunchSurface with something else: \(squeezed(decide))")
    #expect(try lines(of: path).contains {
        $0.contains("let simulated = UserDefaults.standard.bool(forKey: EngineRegistry.simulatedEnginesKey)")
    }, "simulated is not this run's flag")

    // What it decided: the window opens on that route, for that reason, and a
    // relaunch's earlier steps read done (DESIGN decision 139).
    let opened = try index(opening)
    let block = launch[(opened + 1)...].prefix { $0.depth > launch[opened].depth }
    let blockLines = block.map { $0.line.trimmingCharacters(in: .whitespaces) }
    #expect(blockLines.contains("showCompanion(route, because: reason)"), "the decision opens nothing: \(blockLines)")
    let resumed = try #require(blockLines.firstIndex(of: "if reason == .resumedAfterRelaunch, let resumeStep {"),
                               "a relaunch's steps are not seeded")
    #expect(blockLines[resumed + 1] == "companion.seedVisited(OnboardingFlow.visitedBefore(resumeStep))",
            "a relaunch does not mark the steps before its own visited: \(blockLines[resumed + 1])")
    #expect(try body("seedVisited", in: controllerPath).contains {
        $0.line.trimmingCharacters(in: .whitespaces) == "root.visited.formUnion(steps)"
    }, "seedVisited keeps nothing")
}

// MARK: - The grant (D19)

/// A grant with Permissions on screen brings the window forward once:
/// `PermissionStep` says when, and its `.bringForward` effect is performed by
/// the onboarding section alone, through `services.bringForward`. Nothing
/// else orders the window front on a grant — `refreshTrust`'s own
/// bring-forward ordered it front a second time in the same turn (lane O's
/// seam request 1).
@Test func aGrantBringsTheWindowForwardOnce() throws {
    var orders: [String] = []
    var asks: [String] = []
    for path in productSwiftFiles() where path.hasPrefix("App/") {
        for line in try code(of: path) {
            let call = "\(path): \(line.trimmingCharacters(in: .whitespaces))"
            if line.contains("bringForwardOnce()"), !line.contains("func bringForwardOnce(") { orders.append(call) }
            if line.contains("services.bringForward()") { asks.append(call) }
        }
    }
    #expect(orders == ["App/AppDelegate.swift: bringForward: { [weak self] in self?.companion.bringForwardOnce() },"],
            "the window is ordered front past the services' one closure: \(orders)")
    #expect(asks == ["App/Companion/OnboardingSteps.swift: services.bringForward()"],
            "something but the Permissions step's effect brings the window forward: \(asks)")
    let apply = try body("apply", in: "App/Companion/OnboardingSteps.swift").map(\.line)
    let effect = try #require(apply.firstIndex { $0.contains("case .bringForward:") }, "apply has no `.bringForward`")
    let performer = try #require(apply.firstIndex { $0.contains("services.bringForward()") })
    #expect(performer > effect && !apply[effect + 1 ..< performer].contains { $0.contains("case ") },
            "`services.bringForward()` is not what `.bringForward` does")
    let refresh = try body("refreshTrust", in: "App/AppDelegate.swift")
    #expect(refresh.count > 5, "refreshTrust was not read")
    #expect(!refresh.contains { $0.line.contains("bringForward") }, "refreshTrust brings the window forward itself")
}

// MARK: - Leaving a route (D32)

private let controllerPath = "App/Onboarding/CompanionWindowController.swift"

/// The trimmed code lines of `name`'s body in the controller.
private func controllerBody(_ name: String) throws -> [String] {
    try body(name, in: controllerPath).map { $0.line.trimmingCharacters(in: .whitespaces) }
}

/// The controller's half of D32: every departure asks `CompanionRootModel
/// .request` with the section on screen's question — the window open on
/// another route (`show`), `close()` (Done) and the close button
/// (`windowShouldClose`) — and goes only on its answer; a discard has the
/// section drop what was unsaved before the window goes. Without these the
/// rules' tests stay green while an unsaved voice is dropped with no
/// question (the M6a review's finding 2).
@Test func theWindowAsksTheSectionBeforeLeaving() throws {
    let question = "confirmation: { self.confirmationBeforeLeaving() })"
    #expect(try controllerBody("windowShouldClose") == [
        "func windowShouldClose(_: NSWindow) -> Bool {",
        "root.request(.close, \(question) == .close",
        "}",
    ], "the close button closes without the section's answer")
    #expect(try controllerBody("close") == [
        "func close() {",
        "guard model.companionRoute != nil else { return }",
        "guard root.request(.close, \(question) == .close else { return }",
        "closeNow()",
        "}",
    ], "close() closes without the section's answer")

    let show = try controllerBody("show")
    let closed = try #require(show.firstIndex(of: "if model.companionRoute == nil {"), "show() has no closed branch")
    let open = try #require(show.firstIndex(of: "} else if root.request(.route(route), \(question) != nil {"),
                            "show() leaves an open window's route without the section's answer: \(show)")
    let waiting = try #require(show.firstIndex(of: "} else {"), "show() has no branch for a question waiting")
    #expect(closed < open && open < waiting)
    #expect(show[open + 1] == "go(to: route, reason: reason)", "an allowed departure does not go: \(show[open + 1])")
    #expect(Array(show[(waiting + 1)...]).contains("pendingReason = reason"))
    #expect(!show[(waiting + 1)...].contains { $0.contains("go(to:") }, "a waiting question goes anyway")
    #expect(try controllerBody("confirmationBeforeLeaving").contains(
        "section(for: root.route)?.confirmationBeforeLeaving(root.route)"
    ), "the question is not the section on screen's")

    // The discard: the section drops its changes, then the window goes where
    // it was asked to.
    let discard = try controllerBody("discard")
    let destination = try #require(discard.firstIndex(of: "guard let destination = root.discard() else { return }"))
    let drop = try #require(discard.firstIndex(of: "section(for: leaving)?.discardChanges(on: leaving)"),
                            "a discard does not have the section drop what was unsaved")
    let route = try #require(discard.firstIndex(of: "case let .route(route): go(to: route, reason: reason)"))
    let close = try #require(discard.firstIndex(of: "case .close: closeNow()"))
    #expect(discard.contains("let leaving = root.route") && destination < drop && drop < route && drop < close,
            "the window goes before the section drops its changes: \(discard)")
}

/// Every section hears every route the window shows, and the window's
/// closing as a nil route: that is how the practice helper ends with the
/// window (D29), how Permissions' pending advance learns the step has gone
/// — kept on Permissions, its 1 s advance reopened the closed window by
/// itself — and how an unsaved voice is let go. Closing also ends a sign-in
/// nothing shows any more (THREAT-MODEL A3).
@Test func everySectionHearsTheWindowClose() throws {
    let close = try body("windowWillClose", in: controllerPath)
    let everySection = "for section in sections {"
    let loop = try #require(close.firstIndex { $0.line.trimmingCharacters(in: .whitespaces) == everySection },
                            "windowWillClose tells no section")
    #expect(close[loop].depth == 1, "the sections are told inside another block")
    #expect(close[loop + 1].line.trimmingCharacters(in: .whitespaces)
        == "section.routeDidChange(to: nil, windowOnScreen: false)",
        "the sections are not told the window closed: \(close[loop + 1].line)")
    for needed in ["model.companionRoute = nil", "model.isCompanionWindowOnScreen = false",
                   "if EngineSetup.cancelsSignIn(.windowClosed) { model.registry.cancelSignIns() }", "onRouteChange()"]
    {
        #expect(depth(of: needed, in: close) == 1, "windowWillClose does not `\(needed)` in its own block")
    }

    let go = try body("go", in: controllerPath)
    let shown = try #require(go.firstIndex { $0.line.trimmingCharacters(in: .whitespaces) == everySection },
                             "go(to:reason:) tells no section")
    #expect(go[shown].depth == 1)
    #expect(go[shown + 1].line.trimmingCharacters(in: .whitespaces)
        == "section.routeDidChange(to: route, windowOnScreen: true)")
}

// MARK: - Closing a window (DESIGN §3)

/// Closing the companion window, the Screenshots window or the Inspector
/// hides Glint only when `WindowCloseRule` finds no other window of Glint's
/// own still open, asked with the window closing and every window the app
/// holds — never a bare `NSApp.hide`, which ordered out the window still in
/// use (the onboarding window behind the Screenshots window, the Inspector
/// beside Settings) for the next spark to bring back unasked (the M6a
/// review's blocking finding). And every one of them asks: the Inspector,
/// once closing Settings no longer took it along, was the window most often
/// closed last, and its close left Glint active with nothing on screen (the
/// lane's second review, finding 0). Each handler asks in its own block,
/// before it lets go of its window — asked with `closing: nil`, the window
/// closing counts as still open and nothing ever hides.
@Test func aCloseHidesOnlyTheLastWindow() throws {
    let rule = "if WindowCloseRule.hidesApp(closing: window, among: NSApp.windows) { NSApp.hide(nil) }"
    let screenshots = "App/Screenshots/ScreenshotSetupWindowController.swift"
    let inspector = "App/Inspector/InspectorWindowController.swift"
    for path in [controllerPath, screenshots, inspector] {
        let close = try body("windowWillClose", in: path)
        let asked = try #require(expression(opening: "if WindowCloseRule.hidesApp(", in: close.map(\.line)),
                                 "\(path)'s windowWillClose does not ask WindowCloseRule")
        // One line: the condition, and the hide as its whole block.
        let block = try #require(close.firstIndex { $0.line.contains("if WindowCloseRule.hidesApp(") })
        #expect(squeezed(close[block].line) == rule,
                "\(path) hides on something other than the rule: \(squeezed(close[block].line)) (\(asked))")
        #expect(depth(of: "if WindowCloseRule.hidesApp(", in: close) == 1, "\(path) asks the rule inside a block")
        let letGo = close.firstIndex { ["window = nil", "self.window = nil"].contains(squeezed($0.line)) }
        #expect(letGo.map { $0 > block } ?? true, "\(path) lets go of its window before it asks the rule")
    }
    // Every mention of `hide` in the product is the rule's line in one of
    // those handlers, or one `hidesNoApp` knows is not the app's. Not a list
    // of the ways to hide an app, which missed one —
    // `NSRunningApplication.current.hide()` hid Glint and this stayed green
    // (the lane's second review, finding 1) — and a list only names the ways
    // its author thought of.
    var hides: [String] = []
    for path in productSwiftFiles() {
        for line in try chainsJoined(of: path) where wholeWordRanges(of: "hide", in: line)
            .contains(where: { !hidesNoApp(line, at: $0, in: path) })
        {
            hides.append("\(path): \(squeezed(line))")
        }
    }
    // M7: when a Sparkle session ends, a turn later, the same rule with no
    // window closing — Sparkle's own has gone — and only while Glint is
    // active (`UpdatesGrepTests.aSessionEndHandsFocusBackByTheRule`).
    let updates = "App/Updates/UpdateController.swift"
    let afterSession = "if NSApp.isActive, WindowCloseRule.hidesApp(closing: nil, among: NSApp.windows) { NSApp.hide(nil) }"
    // M10a: the same, a turn after a titled window no controller of Glint's
    // watches closed — the Spelling panel, say (`DockGrepTests
    // .everyTitledWindowsCloseAsksAgain`, DESIGN decision 358).
    let dockIcon = "App/DockIcon.swift"
    #expect(hides == ["\(dockIcon): \(afterSession)", "\(inspector): \(rule)", "\(controllerPath): \(rule)",
                      "\(screenshots): \(rule)", "\(updates): \(afterSession)"],
            "the app is hidden past WindowCloseRule, or by a `hide` this test does not know: \(hides)")
}

/// The code lines of `path`, with a chained call that goes on over lines —
/// a line that opens with a dot, or one that ends with one — joined into one
/// line: `NSRunningApplication.current` over `.hide()` reads as
/// `NSRunningApplication.current.hide()`.
private func chainsJoined(of path: String) throws -> [String] {
    try code(of: path).joined(separator: "\n")
        .replacingOccurrences(of: #"\s*\n\s*\."#, with: ".", options: .regularExpression)
        .replacingOccurrences(of: #"\.[ \t]*\n\s*"#, with: ".", options: .regularExpression)
        .components(separatedBy: "\n")
}

/// Where `word` appears in `line` as a whole word — `hide`, not `hidesApp`
/// or `isHidden`; a selector's `"hide:"` counts.
private func wholeWordRanges(of word: String, in line: String) -> [Range<String.Index>] {
    let isWord = { (character: Character) in character.isLetter || character.isNumber || character == "_" }
    var found: [Range<String.Index>] = []
    var start = line.startIndex
    while let range = line.range(of: word, range: start ..< line.endIndex) {
        let before = range.lowerBound > line.startIndex ? line[line.index(before: range.lowerBound)] : " "
        let after = range.upperBound < line.endIndex ? line[range.upperBound] : " "
        if !isWord(before), !isWord(after) { found.append(range) }
        start = range.upperBound
    }
    return found
}

/// Whether the `hide` at `range` in `line` of `path` hides something other
/// than the app: a popover panel's fade (`panel.hide()`); a type declaring
/// its own `hide()`; `SparkDecision`'s `.hide` verdict — its `case`, or an
/// implicit member with nothing before the dot; or GlintUI's demo harness
/// closing its own windows (`windows.hide()`, `self?.hide()`, `hide()`).
/// Anything else — `NSApp`, `NSApplication`, `NSRunningApplication`, a
/// variable holding one, a selector — is not known to spare the app.
private func hidesNoApp(_ line: String, at range: Range<String.Index>, in path: String) -> Bool {
    let before = line[..<range.lowerBound]
    let after = line[range.upperBound...]
    if before.hasSuffix("panel."), after.hasPrefix("()") { return true }
    if before.hasSuffix("func "), after.hasPrefix("()") { return true }
    if before.hasSuffix("case "), after.hasPrefix("(") { return true }
    if before.hasSuffix("."), after.hasPrefix("("),
       let receiver = before.dropLast().last, !(receiver.isLetter || receiver.isNumber || "_)]?!\"".contains(receiver))
    {
        return true
    }
    if path.hasPrefix("Packages/GlintUI/Sources/GlintUI/Demo/"), after.hasPrefix("()") {
        let bare = before.last.map { $0 == " " || $0 == "{" } ?? true
        return bare || before.hasSuffix("windows.") || before.hasSuffix("self?.")
    }
    return false
}

// MARK: - The menu bar's Pause spark (D15)

/// `text` with every run of white space one space, and none just inside a
/// bracket: a call split over lines compares with its one-line form.
private func squeezed(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        .replacingOccurrences(of: "( ", with: "(").replacingOccurrences(of: " )", with: ")")
}

/// The menu bar's `Pause spark` asks the ways in as Settings › General's
/// switch does (D15, lane G's seam request 1): the item is unavailable when
/// `InvocationRules.maySetSparkPaused` refuses the change it would make,
/// judged from the ways in `ShortcutSettings` mirrors into the model — the
/// hot keys cannot be observed, the model can — and its click goes through
/// `AppDelegate.pauseSparkFromMenu`, which asks again from what is in force
/// before the one writer. Each call is read whole.
@Test func pauseSparkAsksTheWaysIn() throws {
    let menu = try lines(of: "App/GlintApp.swift")
    let start = try #require(menu.firstIndex { $0.contains("case .pauseSpark:") }, "the menu has no Pause spark row")
    let end = menu[(start + 1)...].firstIndex { $0.contains("case .") } ?? menu.endIndex
    let row = Array(menu[start ..< end])
    let toggle = try #require(expression(opening: "Toggle(\"Pause spark\"", in: row), "the row draws no toggle")
    #expect(squeezed(toggle).contains("set: { delegate.pauseSparkFromMenu($0) }"),
            "the item's click does not ask the ways in: \(squeezed(toggle))")
    let disabled = try #require(expression(opening: ".disabled(", in: row), "the item is never unavailable")
    #expect(squeezed(disabled) == """
    .disabled(!InvocationRules.maySetSparkPaused(!model.sparkPaused, doubleTap: model.doubleTap, \
    chord: model.invokeChord))
    """)
    #expect(!menu.contains { $0.contains("setSparkPaused") }, "the menu writes the spark past the ways in")

    let click = try body("pauseSparkFromMenu", in: "App/AppDelegate.swift")
    let clickLines = click.map(\.line)
    let asked = try #require(expression(opening: "guard InvocationRules.maySetSparkPaused(", in: clickLines),
                             "the click does not ask InvocationRules")
    #expect(squeezed(asked) == """
    guard InvocationRules.maySetSparkPaused(paused, doubleTap: hotkey.doubleTapModifier, \
    chord: hotkey.invokeChordState)
    """)
    #expect(depth(of: "guard InvocationRules.maySetSparkPaused(", in: click) == 1)
    let refusal = try #require(expression(opening: "else {", in: clickLines), "the guard has no else")
    #expect(squeezed(refusal).hasSuffix("return }"), "a refused click goes on: \(squeezed(refusal))")
    let guardIndex = try #require(clickLines.firstIndex { $0.contains("guard InvocationRules.maySetSparkPaused(") })
    let writeIndex = try #require(clickLines.firstIndex { $0.contains("setSparkPaused(paused)") },
                                  "the click never writes the spark")
    #expect(guardIndex < writeIndex && depth(of: "setSparkPaused(paused)", in: click) == 1,
            "the spark is written before, or beside, the ways in are asked")

    let refresh = try body("refreshShortcuts", in: "App/Companion/ShortcutSettings.swift")
    let mirrored = try #require(expression(opening: "model.mirrorKeyboardWaysIn(", in: refresh.map(\.line)),
                                "refreshShortcuts does not mirror the ways in")
    #expect(squeezed(mirrored)
        == "model.mirrorKeyboardWaysIn(doubleTap: hotkey.doubleTapModifier, chord: chord)")
    // …the chord as Glint has seen it: one no press of which has arrived is
    // no way in (decision 280).
    #expect(refresh.contains { $0.line.contains("let chord = hotkey.invokeChordState") && $0.depth == 1 },
            "the menu is handed a chord state that is not whether a press arrived")
    #expect(depth(of: "model.mirrorKeyboardWaysIn(", in: refresh) == 1)
    #expect(try filesNaming("mirrorKeyboardWaysIn") == ["App/AppModel.swift", "App/Companion/ShortcutSettings.swift"])
    let model = try lines(of: "App/AppModel.swift")
    for property in ["var doubleTap:", "var invokeChord:"] {
        #expect(model.contains { $0.contains("private(set) \(property)") }, "AppModel's `\(property)` has other writers")
    }
    // The mirror keeps both halves of what it is handed, as handed, and is
    // the model's one writer of either. A dropped or constant assignment
    // draws the item wrong while the click's own guard still holds — an
    // item that does nothing when chosen, or one greyed out while a way in
    // exists (the seam review's finding 0).
    let mirror = try body("mirrorKeyboardWaysIn", in: "App/AppModel.swift").map {
        $0.line.trimmingCharacters(in: .whitespaces)
    }
    #expect(mirror == [
        "func mirrorKeyboardWaysIn(doubleTap: DoubleTapModifier?, chord: InvokeChordState) {",
        "self.doubleTap = doubleTap", "invokeChord = chord", "}",
    ], "the mirror does not keep what it is handed: \(mirror)")
    let writes = model.map { $0.trimmingCharacters(in: .whitespaces) }.filter { line in
        !line.contains("var ") && !line.contains("==")
            && (line.contains("doubleTap =") || line.contains("invokeChord ="))
    }
    #expect(writes == ["self.doubleTap = doubleTap", "invokeChord = chord"],
            "AppModel writes the mirrored ways in outside the mirror: \(writes)")
}

// MARK: - One writer each

/// The spark's pause is written in one place, `AppDelegate.setSparkPaused`,
/// which also tells the Coordinator; a second writer would change the stored
/// setting and leave the observer as it was.
@Test func oneWriterOfTheSparkSetting() throws {
    let writer = try body("setSparkPaused", in: "App/AppDelegate.swift").map(\.line)
    var writes = 0
    for path in productSwiftFiles() {
        for line in try code(of: path) where line.contains(".set(")
            && (line.contains("sparkPausedKey") || line.contains("GlintPreferenceKey.sparkPaused")
                || line.contains("\"sparkPaused\""))
        {
            writes += 1
            #expect(path == "App/AppDelegate.swift" && writer.contains(line),
                    "\(path) writes the spark's pause outside setSparkPaused: \(line)")
        }
    }
    #expect(writes == 1, "the spark's pause is written \(writes) times")
}

/// The onboarding record changes only through `AppModel.recordOnboarding`,
/// which mirrors it in memory and hands it to the store — the one caller of
/// `PreferenceStore.recordOnboarding`, which writes nothing when simulated
/// (D37). The model's initialiser reads it once at launch.
@Test func oneWriterOfTheOnboardingRecord() throws {
    let model = "App/AppModel.swift"
    let writer = try body("recordOnboarding", in: model).map(\.line)
    let initialiser = block(opening: "init(registry:", in: try lines(of: model))
    #expect(!initialiser.isEmpty, "AppModel's initialiser was not found")
    let assignment = try Regex(#"\bonboardingRecord\s*=(?!=)"#)
    var stores = 0
    for path in productSwiftFiles() where path.hasPrefix("App/") {
        for line in try code(of: path) {
            if line.contains(assignment) {
                #expect(path == model && (writer.contains(line) || initialiser.contains(line)),
                        "\(path) assigns the onboarding record: \(line)")
            }
            if line.contains("preferences.recordOnboarding(") {
                stores += 1
                #expect(path == model && writer.contains(line),
                        "\(path) stores the onboarding record past AppModel.recordOnboarding: \(line)")
            }
        }
    }
    #expect(stores == 1, "the record is stored from \(stores) places")
}

/// The window keeps the record as onboarding is walked (DESIGN decision 139): every
/// route it puts on screen marks the record opened and, for a step, keeps it
/// as the last one shown — through `CompanionRootModel.record`, the tested
/// rule, and the one writer. Without the call nothing writes `opened` before
/// Done, so every launch would be a first run and `Finish setting up…` would
/// always start again at Welcome.
@Test func theWindowRecordsEachRouteItShows() throws {
    let go = try body("go", in: "App/Onboarding/CompanionWindowController.swift")
    let call = "model.recordOnboarding(CompanionRootModel.record(model.onboardingRecord, showing: route))"
    #expect(depth(of: call, in: go) == 1, "the window does not record the route it shows in go(to:reason:)")
}

// MARK: - The relaunch

/// Glint's own relaunch hands the next process its arguments (D18): the
/// script passes everything after the bundle to `open --args`, the arguments
/// carry them, `now` builds them from the simulated flag as the launch reads
/// it and from the step on screen, and the launch says how to read that step.
@Test func aGlintRelaunchCarriesItsArguments() throws {
    let path = "App/Screenshots/Relaunch.swift"
    let source = try lines(of: path)
    let start = try #require(source.firstIndex { $0.contains("static let script") }, "Relaunch has no script")
    let script = source[start ..< min(start + 3, source.count)].joined()
    #expect(script.contains(#"--args \"$@\""#), "the script no longer passes the launch arguments: \(script)")
    #expect(script.contains(#"shift 2"#), "the script passes the pid and the bundle as launch arguments")

    let arguments = try body("arguments", in: path)
    #expect(arguments.contains { $0.line.contains("+ launchArguments") }, "Relaunch.arguments drops the launch arguments")

    let now = try body("now", in: path)
    let build = try #require(expression(opening: "LaunchArguments.forRelaunch(", in: now.map(\.line)),
                             "now() builds no launch arguments")
    #expect(build.contains("simulated: UserDefaults.standard.bool(forKey: EngineRegistry.simulatedEnginesKey)"),
            "now() does not read the simulated flag as the launch does: \(build)")
    #expect(!now.contains { $0.line.contains("simulated: false") }, "now() passes a literal simulated: false")
    // The step on screen is asked for, and it is what the arguments carry —
    // not merely asked for and then dropped for a nil.
    #expect(now.contains { $0.line.contains("let step = resumeStep()") }, "now() does not ask for the step on screen")
    #expect(build.contains(try Regex(#"resumeStep:\s*step\s*\)"#)),
            "now() does not hand the step on screen to the arguments: \(build)")
    #expect(now.contains { $0.line.contains("launchArguments: launchArguments") }, "now() does not pass its arguments on")

    // Both callers read the step through `Relaunch.resumeStep`, so the launch
    // must point it at the companion's route, not leave it answering nil.
    let launch = try body("applicationDidFinishLaunching", in: "App/AppDelegate.swift")
    let reader = try #require(expression(opening: "Relaunch.resumeStep = ", in: launch.map(\.line)),
                              "the launch does not set Relaunch.resumeStep")
    #expect(reader.contains("LaunchArguments.resumeStep(showing:") && reader.contains("model.companionRoute)"),
            "Relaunch.resumeStep does not read the step on screen: \(reader)")
}

/// The flag a relaunch passes is the very key the next launch reads
/// (`EngineRegistry.simulatedEnginesKey`): "-" and the key, so a
/// `--simulated` Glint comes back simulated, never real.
@Test func theSimulatedFlagIsTheRegistrysKey() throws {
    let registry = try lines(of: "App/EngineRegistry.swift")
    let declaration = try #require(registry.first { $0.contains("static let simulatedEnginesKey") },
                                   "EngineRegistry no longer declares simulatedEnginesKey")
    let literal = try #require(declaration.split(separator: "\"").dropFirst().first.map(String.init),
                               "simulatedEnginesKey is not a literal: \(declaration)")
    #expect(LaunchArguments.simulatedFlag == "-" + literal)
    #expect(LaunchArguments.forRelaunch(simulated: true, resumeStep: nil) == ["-" + literal, "YES"])
}

// MARK: - The Coordinator's seams

/// Work handed to the exclusive seam — the keep-warm teardown, the respawn
/// after a sign-in — runs in the engine's own lane once no popover is open,
/// queued again on a refusal; never beside a popover's first turn through
/// `whenQuiescent`, and never by ending the engine under a live turn (D24,
/// D26; ENGINES §3.8).
@Test func theExclusiveSeamUsesTheExclusiveLane() throws {
    let seam = try body("runExclusivelyWhenIdle", in: "App/Coordinator+Turns.swift")
    #expect(seam.contains { $0.line.contains("runExclusively(") }, "the seam does not run in the exclusive lane")
    #expect(seam.contains { names($0.line, "whenIdle") }, "the seam does not wait for no popover")
    // A refusal — a session opened between the idle flush and the call — is
    // queued again: dropped, a keep-warm teardown or a respawn after a
    // sign-in would be lost without a word.
    #expect(seam.contains {
        $0.line.contains("!runExclusively(on: engine, work)") && $0.line.contains("runExclusivelyWhenIdle(on: engine, work)")
    }, "a refusal of the exclusive lane is dropped, not queued again")
    #expect(!seam.contains { names($0.line, "whenQuiescent") }, "the seam falls back to whenQuiescent")
    #expect(!seam.contains { $0.line.contains("shutdown(") }, "the seam shuts an engine down itself")

    let delegate = try lines(of: "App/AppDelegate.swift")
    #expect(delegate.contains { $0.contains("coordinator.runExclusivelyWhenIdle(on:") },
            "AppDelegate does not hand the registry the exclusive seam")
}

/// Try it hears what happened and in which app — never what was selected,
/// asked or answered (D30): every emission names only its event, the bundle
/// id, the target it is read from, and the apply's verdict.
@Test func tryItEventsCarryNoContent() throws {
    let allowed: Set<String> = [
        "onTryItEvent", "sparkShown", "popoverOpened", "turnStarted", "answerArrived", "applied", "closed",
        "bundleID", "verified", "target", "true", "false",
    ]
    let identifier = try Regex(#"[A-Za-z_][A-Za-z0-9_]*"#)
    var events: Set<String> = []
    for path in productSwiftFiles() where path.hasPrefix("App/") {
        let lines = try code(of: path)
        for (index, line) in lines.enumerated() {
            guard let call = line.range(of: "onTryItEvent?(") else { continue }
            // The whole call, however many lines it spans: an argument on
            // the line after the call's is still handed over.
            guard let emitted = expression(at: call.lowerBound, line: index, in: lines) else {
                Issue.record("\(path): an emission whose parentheses never close: \(line)")
                continue
            }
            for match in emitted.matches(of: identifier) {
                let name = String(emitted[match.range])
                events.insert(name)
                #expect(allowed.contains(name), "\(path) hands Try it `\(name)`: \(emitted)")
            }
        }
    }
    for event in ["sparkShown", "popoverOpened", "turnStarted", "answerArrived", "applied", "closed"] {
        #expect(events.contains(event), "no line emits .\(event)")
    }
}

/// The checks find what they look for: a body with one is read past a
/// protocol requirement without one, and an identifier inside a longer word
/// is not an emission's.
@Test func theCompanionChecksSeeWhatTheyName() throws {
    let source = codeLines(of: """
    protocol P {
        func launch()
    }
    final class S: P {
        func launch() {
            try? services.loginItem.register()
        }
    }
    """)
    let found = bodies(of: "launch", in: source)
    #expect(found.count == 1)
    #expect(found.first?.contains { $0.line.contains("register(") } == true)
    let assignment = try Regex(#"\bonboardingRecord\s*=(?!=)"#)
    #expect("onboardingRecord = record".contains(assignment))
    #expect(!"record != onboardingRecord".contains(assignment))
    #expect(!"guard record == onboardingRecord".contains(assignment))

    // A call split over two lines is read whole; a one-line call stops at its
    // own closing parenthesis; brackets that never close give nothing.
    let calls = codeLines(of: """
    onTryItEvent?(.popoverOpened(
        bundleID: selection.text))
    if let target { onTryItEvent?(.closed(bundleID: target.bundleID)) }
    """)
    #expect(expression(opening: "onTryItEvent?(", in: calls)?.contains("selection.text") == true)
    let second = try #require(calls[2].range(of: "onTryItEvent?("))
    #expect(expression(at: second.lowerBound, line: 2, in: calls) == "onTryItEvent?(.closed(bundleID: target.bundleID))")
    #expect(expression(opening: "never(", in: ["never(", "    open"]) == nil)
}
