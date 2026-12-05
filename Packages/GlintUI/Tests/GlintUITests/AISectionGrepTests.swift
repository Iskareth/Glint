//  AISectionGrepTests.swift — the App half of Settings › AI and Choose your
//  AI (M6a lane I; D24, D25, D45), held by reading the files.
//
//  The rules are values in GlintUI and tested there (`EngineChoice
//  .paneChecks`, `cardIsOpen`, `EngineSetup.nextCheck`, `AIState`); App has no
//  test target (CLAUDE.md), so `EngineSettings` could stop applying them and
//  every suite would stay green — pattern 2's other half (review finding 1).
//  What it must keep doing is held here: the poll checks only the open cards,
//  appearing checks no status, the stored settings are applied at launch, a
//  code request keeps its card, and the registry follows a sign-in until it
//  is confirmed. Comment lines are skipped (`codeLines`).

import Foundation
import Testing

/// The repository root, from this file's own path:
/// `Packages/GlintUI/Tests/GlintUITests/AISectionGrepTests.swift`.
private let checkout = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

private func code(_ path: String) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: checkout.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 100, "\(path) was not read: \(lines.count) code lines")
    return lines
}

private func section() throws -> [String] {
    try code("App/Companion/EngineSettings.swift")
}

/// The block that opens on the first line containing `opening` — a `func`,
/// a `var`, a type — to its closing brace, each line with the depth it
/// starts at, as `functionBody` reads a function.
private func block(_ opening: String, in lines: [String]) throws -> [(line: String, depth: Int)] {
    let start = try #require(lines.firstIndex { $0.contains(opening) }, "no `\(opening)`")
    var found: [(line: String, depth: Int)] = []
    var depth = 0
    var opened = false
    for line in lines[start...] {
        found.append((line, depth))
        let opens = line.filter { $0 == "{" }.count
        let closes = line.filter { $0 == "}" }.count
        depth += opens - closes
        opened = opened || opens > 0
        if opened, depth <= 0 { break }
    }
    return found
}

/// A block's text on one line, every run of white space one space and none
/// inside brackets, so an expression wrapped over lines reads as written on
/// one.
private func flat(_ block: [(line: String, depth: Int)]) -> String {
    flat(block.map(\.line).joined(separator: " "))
}

private func flat(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        .replacingOccurrences(of: "( ", with: "(")
        .replacingOccurrences(of: " )", with: ")")
}

/// D45: the engines the step and the pane ask about are the value's — the
/// selected one, what the user asked, a sign-in that still needs its card —
/// and nothing else. `Set(EngineID.allCases)` here would start
/// `codex app-server` for every Claude user who opens the pane.
@Test func theSectionChecksWhatTheValueSays() throws {
    let checks = flat(try block("var paneChecks: Set<EngineID>", in: try section()))
    #expect(checks.contains(
        "EngineChoice.paneChecks(selected: registry.selected, explicitlyAsked: state.asked, signingIn: registry.signingIn)"
    ), "paneChecks does not apply EngineChoice.paneChecks to the registry and the state: \(checks)")
    #expect(!checks.contains("allCases"), "paneChecks names every engine: \(checks)")
}

/// D26, D45: the poll checks a card only while the value says it is open, and
/// restarts on the same answer.
@Test func thePollChecksOnlyTheOpenCards() throws {
    let lines = try section()
    let poll = flat(functionBody("pollStatus", in: lines))
    #expect(poll.contains("cardExpanded: { [weak self] in self?.paneChecks.contains(engine) ?? false }"),
            "the poll does not ask paneChecks whether the card is open: \(poll)")
    let trigger = flat(functionBody("pollTrigger", in: lines))
    #expect(trigger.contains("cardExpanded: paneChecks.contains(engine))"),
            "the poll's trigger does not ask paneChecks whether the card is open: \(trigger)")
}

/// D45: appearing costs a filesystem look, the free usage figures and the
/// memory reading — never a status. The only status checks in the section
/// are the poll's, `Check`'s and the self-test's own afterwards.
@Test func everyStatusCheckInTheSectionIsAccountedFor() throws {
    let lines = try section()
    var checking: Set<String> = []
    for (index, line) in lines.enumerated() {
        guard let range = line.range(of: "func "),
              let name = line[range.upperBound...].split(separator: "(").first.map(String.init)
        else { continue }
        let body = functionBody(name, in: Array(lines[index...]))
        if body.contains(where: { names($0.line, "refreshStatus") || names($0.line, "refreshRoutineStatuses") }) {
            checking.insert(name)
        }
    }
    #expect(checking == ["pollStatus", "check", "startSelfTest"], "the section checks a status in \(checking.sorted())")
    for appearing in ["routeDidChange", "paneAppeared", "chooseAIAppeared"] {
        let body = functionBody(appearing, in: lines)
        #expect(!body.isEmpty, "EngineSettings.swift has no `func \(appearing)(`")
        #expect(!body.contains { names($0.line, "refreshStatus") || names($0.line, "refreshRoutineStatuses") },
                "\(appearing) checks a status")
    }
}

/// D24, D25: the two stored settings are in place at launch, before the
/// launch warm reads keep-warm (`CompanionGrepTests.sectionsLaunchBeforeTheWarm`),
/// and the switches apply what they store.
@Test func theStoredSettingsAreAppliedAtLaunchAndOnTheSwitch() throws {
    let lines = try section()
    let launch = functionBody("launch", in: lines)
    let statements = launch.filter { $0.depth == 1 }.map { $0.line.trimmingCharacters(in: .whitespaces) }
    #expect(statements.contains("let stored = services.preferences.snapshot"), "launch reads no stored settings")
    #expect(statements.contains("registry.restoreKeepWarm(stored.keepEnginesWarm)"),
            "launch does not restore keep-warm: \(statements)")
    #expect(statements.contains("services.coordinator.offersOtherEngine = stored.offerOtherEngine"),
            "launch does not restore offer-the-other: \(statements)")
    let offer = flat(functionBody("setOfferOther", in: lines))
    #expect(offer.contains("services.preferences.setOfferOtherEngine(on)")
        && offer.contains("services.coordinator.offersOtherEngine = on"), "the offer switch: \(offer)")
    let warm = flat(functionBody("setKeepWarm", in: lines))
    #expect(warm.contains("services.preferences.setKeepEnginesWarm(on)")
        && warm.contains("registry.setKeepWarm(on)"), "the keep-warm switch: \(warm)")
}

/// Review findings 0 and 6: asking for a sign-in code asks about the engine,
/// before the sign-in starts, so its card stays open and checked for the
/// visit; every route change forgets what was asked, first and whatever the
/// route; and the step draws what was asked, as the pane does.
@Test func whatTheUserAskedIsKeptForTheVisit() throws {
    let lines = try section()
    let request = functionBody("requestCode", in: lines).filter { $0.depth == 1 }
        .map { $0.line.trimmingCharacters(in: .whitespaces) }
    let ask = try #require(request.firstIndex(of: "state.ask(engine)"), "a code request does not ask: \(request)")
    let start = try #require(request.firstIndex(of: "registry.requestSignIn(engine)"),
                             "a code request starts no sign-in: \(request)")
    #expect(ask < start, "the card is asked about after the sign-in starts")

    let route = functionBody("routeDidChange", in: lines).dropFirst()
        .filter { !$0.line.trimmingCharacters(in: .whitespaces).isEmpty }
    #expect(route.first?.line.trimmingCharacters(in: .whitespaces) == "state.routeChanged()"
        && route.first?.depth == 1, "a route change does not first forget what was asked: \(route.first?.line ?? "none")")

    let step = flat(try block("private struct ChooseAIHost", in: lines))
    #expect(step.contains("AIState.chooseAI(selected: section.services.registry.selected, engines: section.facts(), asked: section.state.asked,"),
            "the step does not draw what was asked: \(step)")
}

/// Review finding 11: the tiles — and Settings › AI's card that shows only
/// its installation — follow the CLI while the step is on screen. Each
/// engine gets a look restarted by its own trigger, run by the poller's
/// `lookForInstallation` with the value's readers, whose work is the
/// registry's filesystem look and nothing that asks a status.
@Test func theTilesFollowTheirCLIWhileTheStepIsOnScreen() throws {
    let lines = try section()
    let polls = flat(try block("private struct AIPolls", in: lines))
    #expect(polls.contains(
        ".task(id: section.installationTrigger(for: engine, on: route)) { await section.pollInstallation(of: engine, on: route) }"
    ), "the step does not look at each tile's installation on its own trigger: \(polls)")
    #expect(polls.contains(
        ".task(id: section.pollTrigger(for: engine, on: route)) { await section.pollStatus(of: engine, on: route) }"
    ), "the status poll is gone: \(polls)")

    let poll = flat(functionBody("pollInstallation", in: lines))
    #expect(poll.contains("""
    await statusPoller.lookForInstallation(engine, installation: { registry.installations[engine] }, \
    stepShowing: { model.companionRoute == route }, windowOnScreen: { model.isCompanionWindowOnScreen }, \
    look: { await registry.refreshInstallation(of: engine) })
    """), "pollInstallation does not run the poller's look with the registry's installation: \(poll)")

    let trigger = flat(functionBody("installationTrigger", in: lines))
    #expect(trigger.contains("""
    EngineSetup.installationLookTrigger(installation: registry.installations[engine], \
    stepShowing: services.model.companionRoute == route, windowOnScreen: services.model.isCompanionWindowOnScreen)
    """), "the look's trigger does not follow the installation, the route and the window: \(trigger)")
}

/// Review finding 11: the registry's look reads the installation alone — no
/// status, no process — and every status check publishes the installation
/// with the status it read, so an open card's tile never lags its card.
@Test func everyStatusCheckPublishesTheInstallationWithIt() throws {
    let lines = try code("App/EngineRegistry.swift")
    let look = functionBody("refreshInstallation", in: lines).dropFirst()
        .map { $0.line.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != "}" }
    #expect(look == ["guard let engine = engines[id] else { return }", "installations[id] = await engine.installation()"],
            "refreshInstallation does more than look: \(look)")
    let all = flat(functionBody("refreshInstallations", in: lines))
    #expect(all.contains("for id in engines.keys { await refreshInstallation(of: id) }"),
            "refreshInstallations does not look at every engine through refreshInstallation: \(all)")

    let start = try #require(lines.firstIndex { $0.contains("func refreshStatus(of id: EngineID) async") })
    let check = functionBody("refreshStatus", in: Array(lines[start...]))
        .map { $0.line.trimmingCharacters(in: .whitespaces) }
    let status = try #require(check.firstIndex(of: "let status = await engine.status()"))
    let installation = try #require(check.firstIndex(of: "let installation = await engine.installation()"),
                                    "a status check does not look at the installation: \(check)")
    let published = try #require(check.firstIndex(of: "statuses[id] = status"))
    let publishedInstallation = try #require(check.firstIndex(of: "installations[id] = installation"),
                                             "a status check does not publish the installation: \(check)")
    #expect(status < installation && installation < published, "the installation is read after the status is published")
    #expect(publishedInstallation == published + 1, "the installation is not published with the status")
}

/// Review finding 13: an error row's `Run self-test` opens Settings › AI,
/// then asks about the tested engine — after the route change, which forgets
/// what was asked — then starts the test, all in the function's own block.
/// The engine that ran the failed turn may not be the selected one, and its
/// card would otherwise stay closed under a result that points at it.
@Test func theErrorRowsSelfTestAsksAboutItsEngineAfterTheShow() throws {
    let lines = try section()
    let start = try #require(lines.firstIndex { $0.contains("func runSelfTest(on id: EngineID)") },
                             "EngineSettings.swift has no runSelfTest(on:)")
    let statements = functionBody("runSelfTest", in: Array(lines[start...])).filter { $0.depth == 1 }
        .map { $0.line.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != "}" }
    #expect(statements == [
        "services.show(.settings(.ai))",
        "state.selfTestRequested(on: id, selected: registry.selected)",
        "startSelfTest(on: id)",
    ], "runSelfTest(on:) does not show the pane, ask about the tested engine, then start it: \(statements)")
}

/// Review finding 0: the registry follows a sign-in, for the cards and the
/// poll, until a status check confirms it (`keepsItsCard`) — and retiring an
/// engine still asks whether one is under way.
@Test func theRegistryFollowsASignInUntilItIsConfirmed() throws {
    let lines = try code("App/EngineRegistry.swift")
    let signingIn = flat(try block("var signingIn: Set<EngineID>", in: lines))
    #expect(signingIn.contains("signIn.state(for: $0).keepsItsCard"),
            "the registry stops following a sign-in before it is confirmed: \(signingIn)")
    let retire = flat(functionBody("retireWhenIdle", in: lines))
    #expect(retire.contains("signIn.state(for: previous).isUnderWay"), "retiring asks the card's rule: \(retire)")
}

/// The helpers read what they name: a wrapped expression reads flat, and a
/// block stops at its own closing brace.
@Test func theSectionChecksSeeWhatTheyName() throws {
    let lines = codeLines(of: """
    var paneChecks: Set<EngineID> {
        EngineChoice.paneChecks(selected: registry.selected, explicitlyAsked: state.asked,
                                signingIn: registry.signingIn)
    }
    func after() { refreshStatus(of: .chatgpt) }
    """)
    let checks = try block("var paneChecks", in: lines)
    #expect(checks.count == 4)
    #expect(flat(checks).contains(
        "EngineChoice.paneChecks(selected: registry.selected, explicitlyAsked: state.asked, signingIn: registry.signingIn)"
    ))
    #expect(flat("f( a,\n   b )") == "f(a, b)")
}
