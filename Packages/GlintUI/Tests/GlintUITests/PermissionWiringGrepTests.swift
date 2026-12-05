//  PermissionWiringGrepTests.swift — the Permissions step runs its rule the
//  way the rule assumes (M6a lane O, D19).
//
//  `PermissionStep`'s tests (S1) hold what it decides; whether the App feeds
//  it as it must is held here, by reading the section, because `App/` has no
//  test target: **one** step per window opening, built when the window first
//  shows — never on an appearance of the step, or a Back onto a granted step
//  would bounce forward again — and armed by `OnboardingState
//  .relaunchArmsPermissions`; every appearance fed to it before anything
//  else; a grant, or its loss, fed to it through `permissionEvent`; every
//  effect drawn through `OnboardingState.draw`; and `Restart Glint` wired to
//  the relaunch that reopens this step. The three `OnboardingState` rules
//  the section applies are tested here as values, each against the
//  interleaving it exists for.
//
//  Done's wiring (LD4) is held here too, since it is the same section: the
//  login item asked of `LaunchAtLogin.appliesOnDone` with the box and the
//  location, and the record completed through `OnboardingState.completed`.
//  Comment lines are skipped (`codeLines`).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// `Packages/GlintUI/Tests/GlintUITests/PermissionWiringGrepTests.swift` →
/// the repository root.
private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

private let section = "App/Companion/OnboardingSteps.swift"

private func code(_ path: String) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 50, "\(path) was not read: \(lines.count) code lines")
    return lines
}

private func body(_ name: String, in lines: [String]) -> [(line: String, depth: Int)] {
    let found = functionBody(name, in: lines)
    #expect(!found.isEmpty, "\(section) has no `func \(name)(`")
    return found
}

/// The lines from `start` until its brackets close, each trimmed and joined
/// by one space: a call split over lines, read whole.
private func statement(from start: Int, in lines: [(line: String, depth: Int)]) -> String {
    var text = ""
    var open = 0
    for entry in lines[start...] {
        text += entry.line.trimmingCharacters(in: .whitespaces) + " "
        open += entry.line.filter { "([{".contains($0) }.count - entry.line.filter { ")]}".contains($0) }.count
        if open <= 0 { break }
    }
    return text
}

/// One `PermissionStep` per window opening: built once in the file, inside
/// `routeDidChange`'s block for the window newly on screen, armed by
/// `relaunchArmsPermissions` from the reason the window opened with and the
/// route it opened on — never from a constant, and never on an appearance of
/// the step.
@Test func onePermissionStepPerWindowOpening() throws {
    let lines = try code(section)
    let builds = lines.filter { $0.contains("PermissionStep(resumedAfterRelaunch:") }
    #expect(builds.count == 1, "\(section) builds a PermissionStep \(builds.count) times")

    let change = body("routeDidChange", in: lines)
    let build = try #require(change.firstIndex { $0.line.contains("PermissionStep(resumedAfterRelaunch:") },
                             "routeDidChange does not build the PermissionStep")
    let call = statement(from: build, in: change)
    // Armed by the tested rule, from the reason the window opened with and
    // the route it opened on — a relaunch into another step arms nothing.
    #expect(call.contains(
        "OnboardingState.relaunchArmsPermissions(reason: services.model.onboardingReason, openedOn: route)"
    ), "the step is not armed by relaunchArmsPermissions from the reason and the route: \(call)")
    // Inside the block for the window newly on screen, and only there.
    let opener = try #require(change[..<build].lastIndex { $0.depth < change[build].depth },
                              "no block around the build")
    #expect(change[opener].line.trimmingCharacters(in: .whitespaces) == "if windowOpened {",
            "the step is built outside the window's opening: \(change[opener].line)")
    #expect(change.contains { $0.line.contains("let windowOpened = windowOnScreen && !self.windowOnScreen") },
            "windowOpened is not the window coming on screen")

    let appeared = body("permissionsAppeared", in: lines)
    #expect(!appeared.contains { names($0.line, "PermissionStep") }, "the step is built on an appearance")
}

/// Every appearance of the step reaches the rule as `.appeared(trusted:)`,
/// before any other event — that is what consumes the relaunch.
@Test func everyAppearanceIsFedToTheRuleFirst() throws {
    let lines = try code(section)
    let change = body("routeDidChange", in: lines)
    #expect(change.contains { $0.line.contains("case .onboarding(.permissions): permissionsAppeared()") },
            "routeDidChange does not tell the rule the step appeared")
    let appeared = body("permissionsAppeared", in: lines)
    let feeds = appeared.filter { $0.line.contains("feedPermissionStep(") }
    #expect(feeds.first?.line.contains("feedPermissionStep(.appeared(trusted: services.model.isAccessibilityTrusted))")
        == true, "the appearance is not the first event the rule hears: \(feeds.map(\.line))")
}

/// A relaunch arms the step only when it reopened Permissions itself: one
/// into Shortcut & spark (the Screenshots window's restart) arms nothing, so
/// a later Back onto a granted Permissions shows the grant and waits for
/// Continue instead of bouncing forward (D19).
@Test func aRelaunchArmsOnlyThePermissionsItReopened() {
    #expect(OnboardingState.relaunchArmsPermissions(reason: .resumedAfterRelaunch, openedOn: .onboarding(.permissions)))
    let elsewhere: [CompanionRoute?] = OnboardingStep.allCases.filter { $0 != .permissions }.map { .onboarding($0) }
        + [.onboardingDone, .settings(.general), nil]
    for route in elsewhere {
        #expect(!OnboardingState.relaunchArmsPermissions(reason: .resumedAfterRelaunch, openedOn: route),
                "a relaunch into \(String(describing: route)) arms Permissions")
    }
    for reason in [OnboardingReason.none, .hotkeyNeedsAccessibility, .accessibilityLost] {
        #expect(!OnboardingState.relaunchArmsPermissions(reason: reason, openedOn: .onboarding(.permissions)),
                "\(reason) is not Glint's own relaunch")
    }

    // The bounce: relaunched into Shortcut & spark, then Back onto Permissions
    // while trusted — the step's first appearance.
    var back = PermissionStep(resumedAfterRelaunch:
        OnboardingState.relaunchArmsPermissions(reason: .resumedAfterRelaunch, openedOn: .onboarding(.hotkey)))
    #expect(back.handle(.appeared(trusted: true), now: .now) == [.showGranted], "Back onto a granted step bounced forward")
    // Relaunched into Permissions itself: it moves on by itself, once.
    var resumed = PermissionStep(resumedAfterRelaunch:
        OnboardingState.relaunchArmsPermissions(reason: .resumedAfterRelaunch, openedOn: .onboarding(.permissions)))
    #expect(resumed.handle(.appeared(trusted: true), now: .now)
        == [.showGranted, .advance(after: PermissionStep.advanceDelay)])
}

/// The grant was on, went while the step is shown, and came back: the rule
/// hears the loss as an untrusted appearance, so the second grant shows,
/// brings the window forward and advances — told nothing, it would ignore
/// that grant as one it already had, and the step would sit on
/// `Accessibility isn't on yet.` while Glint is trusted.
@Test func aLostGrantIsWaitedForAgain() {
    #expect(OnboardingState.permissionEvent(trusted: true) == .grantArrived)
    #expect(OnboardingState.permissionEvent(trusted: false) == .appeared(trusted: false))

    var step = PermissionStep(resumedAfterRelaunch: false)
    #expect(step.handle(.appeared(trusted: true), now: .now) == [.showGranted])
    #expect(step.handle(OnboardingState.permissionEvent(trusted: false), now: .now) == [])
    #expect(step.handle(OnboardingState.permissionEvent(trusted: true), now: .now)
        == [.showGranted, .bringForward, .advance(after: PermissionStep.advanceDelay)],
        "a grant after a lost one is ignored")
}

/// A grant takes the stale-grant hint away: `Accessibility is on.` never
/// stands beside `Already on in System Settings? … Restart Glint`. The
/// effects the section performs draw nothing.
@MainActor
@Test func theGrantTakesTheStaleHintAway() {
    let state = OnboardingState()
    state.draw(.showStaleHint)
    #expect(state.showsStaleHint)
    #expect(!state.showsGranted)
    state.draw(.showGranted)
    #expect(state.showsGranted)
    #expect(!state.showsStaleHint, "the stale-grant hint stays beside the grant")
    state.draw(.bringForward)
    state.draw(.advance(after: PermissionStep.advanceDelay))
    #expect(state.showsGranted)
    #expect(!state.showsStaleHint)
}

/// A change of the grant while the step is on screen reaches the rule
/// through `permissionEvent`: a grant as `.grantArrived`, a lost grant as an
/// untrusted appearance — so the rule waits for the next grant instead of
/// ignoring it as one it already has. A lost grant also takes the granted
/// state and any pending advance away, and restarts the stale-grant clock.
@Test func aChangeOfTheGrantIsFedToTheRule() throws {
    let lines = try code(section)
    let trust = body("trustDidChange", in: lines)
    #expect(depth(of: "apply(feedPermissionStep(OnboardingState.permissionEvent(trusted: trusted)))", in: trust) == 1,
            "a change of the grant is not fed to the rule through permissionEvent")
    let lost = try #require(trust.firstIndex { $0.line.trimmingCharacters(in: .whitespaces) == "if !trusted {" },
                            "trustDidChange has no block for a lost grant")
    let block = trust[(lost + 1)...].prefix { $0.depth > trust[lost].depth }.map {
        $0.line.trimmingCharacters(in: .whitespaces)
    }
    for needed in ["state.showsGranted = false", "advance?.cancel()"] {
        #expect(block.contains(needed), "a lost grant does not `\(needed)`: \(block)")
    }
    #expect(trust.contains { $0.line.trimmingCharacters(in: .whitespaces) == "if !trusted { startClock() }" },
            "a lost grant does not restart the stale-grant clock")
}

/// What the rule decides is drawn through `OnboardingState.draw`, every
/// effect, before the section performs its own part — so the granted state
/// takes the stale-grant hint away with it.
@Test func everyEffectIsDrawnByTheState() throws {
    let apply = body("apply", in: try code(section))
    #expect(depth(of: "state.draw(effect)", in: apply) == 2, "apply does not draw each effect through the state")
    #expect(!apply.contains { $0.line.contains("state.showsGranted =") || $0.line.contains("state.showsStaleHint =") },
            "apply sets the step's flags itself instead of drawing the effect")
}

/// `Restart Glint` — the stale-grant hint's action — relaunches Glint into
/// this step (D18); the view's button calls the section's `restartGlint`.
@Test func restartGlintRelaunchesIntoTheStep() throws {
    let lines = try code(section)
    #expect(body("restartGlint", in: lines).contains { $0.line.contains("services.relaunch()") },
            "Restart Glint does not relaunch")
    let view = codeLines(of: try String(contentsOf: root.appendingPathComponent(
        "Packages/GlintUI/Sources/GlintUI/Views/Companion/Onboarding/PermissionsStep.swift"), encoding: .utf8))
    #expect(view.contains { $0.contains("Copy.Onboarding.restartGlint) { actions.restartGlint() }") },
            "the hint's Restart Glint does not call restartGlint")
}

/// The status row draws what the rule decided: the step hands it
/// `state.showsGranted`, and the row's own render test holds the ✓
/// (`thePermissionStatusRowDrawsTheGrant`).
@Test func theStatusRowFollowsTheStep() throws {
    let view = codeLines(of: try String(contentsOf: root.appendingPathComponent(
        "Packages/GlintUI/Sources/GlintUI/Views/Companion/Onboarding/PermissionsStep.swift"), encoding: .utf8))
    #expect(view.filter { $0.contains("PermissionStatusRow(granted:") }
        .map { $0.trimmingCharacters(in: .whitespaces) } == ["PermissionStatusRow(granted: state.showsGranted)"],
            "the step does not draw its status from state.showsGranted")
}

// MARK: - Done (LD4)

/// Done registers the login item only when `LaunchAtLogin.appliesOnDone`
/// says so, asked with the box as the user left it, where this copy runs
/// from (assessed at launch from the real bundle path) and the system's
/// status; and it completes the record through the tested rule.
@Test func doneAppliesWhatTheUserLeftChecked() throws {
    let lines = try code(section)
    let finish = body("finishOnboarding", in: lines)
    let gate = try #require(finish.firstIndex { $0.line.contains("LaunchAtLogin.appliesOnDone(") },
                            "Done does not ask LaunchAtLogin.appliesOnDone")
    #expect(finish[gate].line.trimmingCharacters(in: .whitespaces).hasPrefix("if LaunchAtLogin.appliesOnDone("),
            "the login item is not gated by appliesOnDone: \(finish[gate].line)")
    let ask = statement(from: gate, in: finish)
    #expect(ask.contains("LaunchAtLogin.appliesOnDone(checked: state.openAtLogin, location: state.installLocation, "
            + "status: services.loginItem.status)"), "Done asks with something else: \(ask)")
    #expect(finish.filter { $0.line.contains("loginItem.register()") }.count == 1, "Done registers more than once")
    // The `if`'s own block: from its opening brace until the depth falls back.
    let opening = try #require(finish[gate...].firstIndex { $0.line.contains("{") }, "appliesOnDone opens no block")
    let block = finish[(opening + 1)...].prefix { $0.depth > finish[gate].depth }
    #expect(block.contains { $0.line.contains("try services.loginItem.register()") },
            "Done registers outside appliesOnDone's block")
    #expect(depth(of: "services.recordOnboarding(OnboardingState.completed(services.model.onboardingRecord))",
                  in: finish) == 1, "Done does not complete the record through OnboardingState.completed")

    #expect(depth(of: "state.installLocation = InstallLocation.assess(bundlePath: Bundle.main.bundlePath)",
                  in: body("launch", in: lines)) == 1, "where Glint runs is not assessed from its bundle at launch")
    let change = body("routeDidChange", in: lines)
    let opened = try #require(change.firstIndex { $0.line.trimmingCharacters(in: .whitespaces) == "if windowOpened {" })
    #expect(change[opened...].contains { $0.line.trimmingCharacters(in: .whitespaces) == "state.openAtLogin = true" },
            "the box is not checked again when the window opens")
}
