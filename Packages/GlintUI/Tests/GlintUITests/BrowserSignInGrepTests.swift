//  BrowserSignInGrepTests.swift — the App half of the browser sign-in
//  (2026-11-29; PLAN §4.4, §11; THREAT-MODEL T6), held by reading the files.
//
//  The rules are values in GlintUI and tested there (`DeviceCodeSignIn
//  .requestBrowser`, `DeviceCodeState.pageToOpen`, `EngineSetup.menuSignIn`,
//  `leavingCancelsSignIn`, `BrowserSignInPage.rejection`); App has no test
//  target (CLAUDE.md), so the App could stop running them and every suite
//  would stay green — pattern 2's other half. What it must keep doing is held
//  here: the card's and the menu's presses start the browser sign-in through
//  the runner that opens its page once; the one opener checks the page and
//  logs, copies and stores nothing of it; the menu starts it only where the
//  value says; and leaving for the other AI surface ends nothing. Comment
//  lines are skipped (`codeLines`).

import Foundation
import Testing

/// The repository root, from this file's own path.
private let checkout = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

private func code(_ path: String) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: checkout.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 50, "\(path) was not read: \(lines.count) code lines")
    return lines
}

/// A function's body on one line, every run of white space one space and
/// none inside brackets.
private func flat(_ name: String, in lines: [String]) -> String {
    functionBody(name, in: lines).map(\.line).joined(separator: " ")
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        .replacingOccurrences(of: "( ", with: "(")
        .replacingOccurrences(of: " )", with: ")")
}

/// Every App Swift file, as code lines, by its path under the repository.
private func appFiles() throws -> [(path: String, lines: [String])] {
    let root = checkout.appendingPathComponent("App")
    guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
    var files: [(String, [String])] = []
    for case let url as URL in walker where url.pathExtension == "swift" {
        let path = "App/" + url.path.dropFirst(root.path.count + 1)
        files.append((path, codeLines(of: try String(contentsOf: url, encoding: .utf8))))
    }
    return files.sorted { $0.0 < $1.0 }
}

@Suite("the browser sign-in's App wiring")
struct BrowserSignInGrepTests {
    /// The card's `Sign in to ChatGPT` asks about the engine — its card stays
    /// open and checked for the visit — then starts the browser sign-in
    /// through the registry, whose page goes to the controller's opener.
    @Test func theCardsPressStartsTheBrowserSignInThroughTheRegistry() throws {
        let section = try code("App/Companion/EngineSettings.swift")
        let request = functionBody("requestBrowserSignIn", in: section).filter { $0.depth == 1 }
            .map { $0.line.trimmingCharacters(in: .whitespaces) }
        let ask = try #require(request.firstIndex(of: "state.ask(engine)"), "the press asks nothing: \(request)")
        let start = try #require(request.firstIndex(of:
            "registry.requestBrowserSignIn(engine) { [services] page in services.openBrowserSignInPage(page) }"),
            "the press starts no browser sign-in, or opens its page elsewhere: \(request)")
        #expect(ask < start, "the card is asked about after the sign-in starts")
        #expect(flat("reopenSignInPage", in: section).contains("services.openBrowserSignInPage(page)"),
                "Open the page again opens nothing, or something else")
    }

    /// The registry runs the press through `requestBrowser`, the runner that
    /// opens the page once as it arrives — never `request`, whose attempt has
    /// no opener — and asks the engine for the browser sign-in; the code's
    /// request still asks for the code.
    @Test func theRegistryStartsEachMethodThroughItsOwnRunner() throws {
        let registry = try code("App/EngineRegistry.swift")
        #expect(flat("requestBrowserSignIn", in: registry).contains(
            "signIn.requestBrowser(id, start: { await engine.beginSignIn(.browser) }, open: open)"
        ), "the browser sign-in is not run by the runner that opens its page once")
        #expect(flat("requestSignIn", in: registry).contains(
            "signIn.request(id) { await engine.beginSignIn(.deviceCode) }"
        ), "the code's request does not ask for the code")
    }

    /// The one opener: the page's check first, then the default browser, and
    /// nothing of the link in a log line.
    @Test func theOneOpenerChecksThePageAndLogsNothingOfIt() throws {
        let controller = try code("App/Onboarding/CompanionWindowController.swift")
        let body = functionBody("openBrowserSignInPage", in: controller).map {
            $0.line.trimmingCharacters(in: .whitespaces)
        }
        let check = try #require(body.firstIndex(of: "guard page.rejection == nil else {"), "\(body)")
        let open = try #require(body.firstIndex(of: "guard NSWorkspace.shared.open(page.url) else {"), "\(body)")
        #expect(check < open, "the page opens before its check")
        for line in body where line.contains("log.") {
            #expect(!line.contains("\\("), "a log line interpolates: \(line)")
        }
        let services = try code("App/AppDelegate.swift").joined(separator: "\n")
        #expect(services.contains(
            "openBrowserSignInPage: { page in CompanionWindowController.openBrowserSignInPage(page) },"
        ), "the services do not hand the page to the one opener")
    }

    /// Nowhere else in the App reads a page's link, opens one, writes one to
    /// the pasteboard or stores one.
    @Test func nothingElseInTheAppTouchesThePagesLink() throws {
        var links: [String] = []
        for (path, lines) in try appFiles() {
            let builds = { (line: String) in line.range(of: #"\bBrowserSignInPage\("#, options: .regularExpression) != nil }
            for line in lines where line.contains("page.url") || builds(line) {
                links.append("\(path): \(line.trimmingCharacters(in: .whitespaces))")
            }
            for line in lines where line.contains("BrowserSignInPage") {
                for sink in ["writeSourced", "writeConcealed", "UserDefaults", "setString", ".write(", "print("] {
                    #expect(!line.contains(sink), "\(path): a page reaches \(sink): \(line)")
                }
            }
        }
        #expect(links == ["App/Onboarding/CompanionWindowController.swift: guard NSWorkspace.shared.open(page.url) else {"],
                "\(links)")
    }

    /// The menu's `Sign in to {Engine}…` — both of them — moves the window
    /// first, then lets the value decide; the section starts the browser
    /// sign-in only on its word.
    @Test func theMenuStartsTheBrowserSignInOnlyWhereTheValueSays() throws {
        let section = try code("App/Companion/EngineSettings.swift")
        let menu = flat("signInFromMenu", in: section)
        #expect(menu.contains(
            "guard EngineSetup.menuSignIn(guide: engine.setupGuide, routeOnScreen: services.model.companionRoute) == .browser"
        ), "the menu's sign-in does not ask the value: \(menu)")
        #expect(menu.contains("requestBrowserSignIn(engine)"), "\(menu)")

        let delegate = try code("App/AppDelegate.swift")
        let signIn = functionBody("signIn", in: delegate).filter { $0.depth == 1 }
            .map { $0.line.trimmingCharacters(in: .whitespaces) }
            .filter { $0 != "}" }
        #expect(signIn == [
            "if let route { showCompanion(route) } else { openCompanion(.setup) }",
            "engineSettings.signInFromMenu(engine)",
        ], "the menu does not move the window before it signs in: \(signIn)")

        let app = try code("App/GlintApp.swift").joined(separator: "\n")
        #expect(app.contains("Button(signIn) { delegate.signIn(fromMenu: registry.selected) }"),
                "Engine ▸'s Sign in… does not sign in")
        #expect(app.contains("if let engine = headline.signsIn {")
            && app.contains("delegate.signIn(fromMenu: engine, route: headline.route)"),
            "the headline's Sign in… does not sign in")
    }

    /// Both AI hosts ask the route now on screen before they cancel, so the
    /// menu's move from Choose your AI to Settings › AI ends nothing it just
    /// started.
    @Test func leavingAnAIHostAsksWhereTheWindowIsNow() throws {
        let section = try code("App/Companion/EngineSettings.swift")
        let asks = section.filter {
            $0.contains("if EngineSetup.leavingCancelsSignIn(nowShowing: section.services.model.companionRoute) {")
        }
        #expect(asks.count == 2, "the hosts do not both ask: \(asks)")
        #expect(!section.contains { $0.contains("cancelsSignIn(.otherStep)") },
                "a host still cancels without asking where the window is")
    }
}
