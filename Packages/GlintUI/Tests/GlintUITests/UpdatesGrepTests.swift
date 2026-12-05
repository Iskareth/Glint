//  UpdatesGrepTests.swift — the App half of updates and announcements, held
//  by reading the files (M7; THREAT-MODEL A7, T10; DESIGN §3).
//
//  `App/` has no test target (CLAUDE.md), and every rule below is one line
//  away from a different product: Sparkle's controller would show its modal
//  on a failed start, a delegate's `feedParametersForUpdater` would put data
//  in the appcast's query, a `true` from the permission method would raise
//  Sparkle's prompt over whatever the user is doing. So the controller is
//  read: whole functions (`functionBody`), and calls split over lines read
//  whole (`expression`). Comment lines are skipped (`codeLines`).

import Foundation
import Testing

/// The repository root: `Packages/GlintUI/Tests/GlintUITests/<this>`.
private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

private let controller = "App/Updates/UpdateController.swift"

private func code(of path: String) throws -> [String] {
    codeLines(of: try String(contentsOf: repository.appendingPathComponent(path), encoding: .utf8))
}

/// `path`'s code lines, with a floor that says the file was read: most
/// files read here are long; `UpdateEndpoints.swift` is a few constants.
private func lines(of path: String, atLeast floor: Int = 21) throws -> [String] {
    let lines = try code(of: path)
    #expect(lines.count >= floor, "\(path) was not read: \(lines.count) code lines")
    return lines
}

private let endpointsFile = "Packages/GlintCore/Sources/GlintCore/Updates/UpdateEndpoints.swift"

private func body(_ name: String, in path: String) throws -> [(line: String, depth: Int)] {
    let found = functionBody(name, in: try lines(of: path))
    #expect(!found.isEmpty, "\(path) has no `func \(name)(`")
    return found
}

/// The lines of `var name`'s body, its closing brace included: the
/// declaration's own line opens it, so a stand-in for it opens the block.
private func property(_ name: String, in path: String) throws -> [String] {
    let all = try lines(of: path)
    guard let start = all.firstIndex(where: { $0.contains("var \(name)") && $0.contains("{") }) else { return [] }
    return functionBody("block", in: ["func block() {"] + all[(start + 1)...]).dropFirst().map(\.line)
}

/// Every Swift file the product is built from — App and each package's
/// sources — less GlintUIDemo, the design prototype's executable, which is
/// not shipped.
private func productSwiftFiles() -> [String] {
    let roots = ["App"] + ["GlintCore", "GlintAccess", "GlintEngines", "GlintUI"].map { "Packages/\($0)/Sources" }
    var paths: [String] = []
    for root in roots {
        guard let walk = FileManager.default.enumerator(at: repository.appendingPathComponent(root),
                                                        includingPropertiesForKeys: nil) else { continue }
        for case let file as URL in walk where file.pathExtension == "swift" {
            let path = String(file.path.dropFirst(repository.path.count + 1))
            if !path.hasPrefix("Packages/GlintUI/Sources/GlintUIDemo/") { paths.append(path) }
        }
    }
    return paths.sorted()
}

private func filesNaming(_ needle: String) throws -> [String] {
    try productSwiftFiles().filter { path in try code(of: path).contains { $0.contains(needle) } }
}

/// Whether `line` names GlintCore's `Announcement` type: the whole word, not
/// qualified by a dot and not `Copy`'s own `enum Announcement` — those are
/// VoiceOver's (M6b), `Copy.Announcement` and SwiftUI's
/// `AccessibilityNotification.Announcement`.
private func namesTheType(_ line: String) -> Bool {
    line.range(of: #"(?<![.\w])(?<!enum )Announcement(?!\w)"#, options: .regularExpression) != nil
}

/// The files whose code names `identifier` as a whole word (`names`).
private func filesNamingWord(_ identifier: String) throws -> [String] {
    try productSwiftFiles().filter { path in try code(of: path).contains { names($0, identifier) } }
}

private func squeezed(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// The statements of a function's own block, squeezed.
private func statements(_ body: [(line: String, depth: Int)]) -> [String] {
    body.filter { $0.depth == 1 }.map { squeezed($0.line) }.filter { !$0.isEmpty }
}

// MARK: - The updater starts only when it can verify (U3)

/// The build's own `#if DEBUG` decides, and the policy is asked with what the
/// built Info.plist says — the key and the feed Sparkle itself would read.
@Test func theLaunchAsksThePolicyWithTheBuildsOwnFacts() throws {
    let debug = try property("isDebugBuild", in: controller).map(squeezed)
    #expect(debug == ["#if DEBUG", "true", "#else", "false", "#endif", "}"], "isDebugBuild is \(debug)")
    let launch = try body("launch", in: controller)
    let joined = launch.map(\.line).joined(separator: " ")
    let decide = try #require(joined.range(of: "UpdatePolicy.decide(").map { String(joined[$0.lowerBound...]) },
                              "launch does not ask UpdatePolicy")
    let call = squeezed(String(decide.prefix { $0 != ")" })) + ")"
    for argument in ["isDebugBuild: Self.isDebugBuild",
                     #"publicEDKey: Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String"#,
                     #"feedURL: Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String"#]
    {
        #expect(squeezed(joined).contains(argument), "UpdatePolicy is not asked `\(argument)`: \(call)")
    }
    // Only a `.start` verdict reaches the updater; anything else returns
    // having said why.
    let own = statements(launch)
    let guardIndex = try #require(own.firstIndex { $0.hasPrefix("guard case let .start(publicKey) = verdict else {") },
                                  "launch does not guard on the verdict: \(own)")
    let start = try #require(own.firstIndex(of: "startUpdater(publicKey: publicKey)"), "launch never starts it")
    #expect(guardIndex < start)
    let elseBlock = launch.map { squeezed($0.line) }
    #expect(elseBlock.contains("state.availability = .notSetUp") && elseBlock.contains("return"))
    // And the only way to an updater is through `launch`.
    #expect(try code(of: controller).filter { $0.contains("startUpdater(publicKey:") }.count == 2,
            "startUpdater is called from somewhere other than launch")
}

/// Glint makes the `SPUUpdater` itself and calls `try start()` — never
/// `SPUStandardUpdaterController`, whose failing start shows Sparkle's modal —
/// and, before it starts, clears an old feed URL from the defaults, turns the
/// profile off and fixes the language its requests carry.
@Test func theUpdaterIsGlintsOwnAndPreparedBeforeItStarts() throws {
    #expect(try filesNaming("SPUStandardUpdaterController").isEmpty, "Sparkle's controller is used")
    #expect(try filesNaming("startUpdater(").filter { $0 != controller }.isEmpty)
    #expect(try filesNaming("SPUUpdater(") == [controller], "an updater is made elsewhere")
    #expect(try filesNaming("import Sparkle") == [controller], "Sparkle is imported elsewhere")
    let start = try body("startUpdater", in: controller)
    let own = statements(start)
    func index(_ statement: String) throws -> Int {
        try #require(own.firstIndex(of: statement), "startUpdater has no `\(statement)` of its own: \(own)")
    }
    let made = try #require(own.firstIndex { $0.hasPrefix("let updater = SPUUpdater(hostBundle: Bundle.main,") })
    let tried = try #require(start.firstIndex { squeezed($0.line) == "try updater.start()" }, "no `try updater.start()`")
    let ownTried = try #require(own.firstIndex(of: "do {"))
    // Sparkle's requests use Foundation's default session, whose shared
    // cookie storage keeps what a server sets and sends it back: measured,
    // the default policy stored a local server's cookie and `.never`
    // stored none (ARCHITECTURE §9) — so GitHub can set no identifier that
    // follows one update check to the next.
    for prepared in ["updater.clearFeedURLFromUserDefaults()", "updater.sendsSystemProfile = false",
                     #"updater.httpHeaders = ["Accept-Language": "en"]"#,
                     "HTTPCookieStorage.shared.cookieAcceptPolicy = .never"]
    {
        let at = try index(prepared)
        #expect(made < at && at < ownTried, "`\(prepared)` is not between making the updater and starting it")
    }
    // A throw is Glint's sentence, and nothing more is set up.
    let catchAt = try #require(start.firstIndex { squeezed($0.line) == "} catch {" })
    #expect(tried < catchAt)
    let caught = start[catchAt...].prefix { squeezed($0.line) != "}" }.map { squeezed($0.line) }
    #expect(caught.contains("state.availability = .couldNotStart") && caught.contains("return"),
            "a failed start does not say so: \(caught)")
    #expect(try index("state.availability = .ready") > ownTried, "ready before it started")
    // The standard user driver, with this controller as its delegate.
    #expect(own.contains("let driver = SPUStandardUserDriver(hostBundle: Bundle.main, delegate: self)"))
}

/// The feed is the constant; nothing is appended to its query.
@Test func theDelegateNamesTheFeedAndAddsNothing() throws {
    let feed = try body("feedURLString", in: controller)
    #expect(statements(feed) == ["UpdateEndpoints.appcastString", "}"], "feedURLString returns \(statements(feed))")
    #expect(try filesNaming("feedParameters").isEmpty, "something adds parameters to the appcast request")
    #expect(try filesNaming("allowedSystemProfileKeys").isEmpty)
    #expect(try filesNaming("sendsSystemProfile = true").isEmpty)
    #expect(try filesNaming("setFeedURL").isEmpty, "a feed URL is stored in the defaults")
}

/// A release-notes link in an appcast is never fetched. Sparkle fetches a
/// `sparkle:releaseNotesLink` as soon as it finds an update — a scheduled,
/// gentle check included, before the user has agreed to anything — unless
/// the delegate says no (`SPUUIBasedUpdateDriver.m`, right after
/// `showUpdateFoundWithAppcastItem`). Glint's notes are embedded in the
/// signed appcast (`generate_appcast --embed-release-notes`,
/// `docs/RELEASING.md`), so the only requests are the appcast's and, once the
/// user agrees, the DMG's (THREAT-MODEL Z1 → GitHub, §7).
@Test func aReleaseNotesLinkIsNeverFetched() throws {
    let all = try lines(of: controller)
    let declared = all.indices.filter { all[$0].contains("shouldDownloadReleaseNotesForUpdate") }
    #expect(declared.count == 1, "shouldDownloadReleaseNotesForUpdate is named \(declared.count) times")
    let start = try #require(declared.first)
    #expect(squeezed(all[start]).hasPrefix("func updater(_: SPUUpdater, shouldDownloadReleaseNotesForUpdate _: SUAppcastItem)"),
            "not the delegate's method: \(all[start])")
    let answer = functionBody("updater", in: Array(all[start...]))
    #expect(statements(answer) == ["false", "}"], "a release-notes link is fetched: \(statements(answer))")
}

// MARK: - No activation Glint didn't ask for (U4)

@Test func sparkleNeverAsksNorShowsByItself() throws {
    let prompt = try body("updaterShouldPromptForPermissionToCheck", in: controller)
    #expect(statements(prompt) == ["false", "}"], "the permission prompt is \(statements(prompt))")
    #expect(try property("supportsGentleScheduledUpdateReminders", in: controller).map(squeezed) == ["true", "}"])
    let scheduled = try body("standardUserDriverShouldHandleShowingScheduledUpdate", in: controller)
    #expect(statements(scheduled) == ["false", "}"], "a scheduled update is shown by Sparkle: \(statements(scheduled))")
    let history = try body("standardUserDriverShouldShowVersionHistory", in: controller)
    #expect(statements(history) == ["false", "}"])
    // A scheduled update Glint shows is the menu's row.
    let shown = try body("standardUserDriverWillHandleShowingUpdate", in: controller)
    #expect(statements(shown).contains("guard !handleShowingUpdate else { return }"))
    #expect(statements(shown).contains("state.found = FoundUpdate(rawVersion: update.displayVersionString)"))
}

/// Never an activation policy, a Dock badge, a request for attention, a user
/// notification or an activation in the updates code — and none of the
/// first four anywhere in the product, but the activation policy in the one
/// file that puts Glint in the Dock while a window of its own is open
/// (`DockIcon`, DESIGN decision 351; `DockGrepTests`).
@Test func noActivationNoBadgeNoNotification() throws {
    let dockIcon: [String: Set<String>] = ["setActivationPolicy": ["App/DockIcon.swift"]]
    for never in ["setActivationPolicy", "dockTile", "UNUserNotificationCenter", "NSUserNotification",
                  "requestUserAttention", "UserNotifications"]
    {
        let found = try filesNaming(never).filter { !(dockIcon[never] ?? []).contains($0) }
        #expect(found.isEmpty, "the product names \(never): \(found)")
    }
    for line in try lines(of: controller) {
        #expect(!line.contains("activate("), "the updates code activates Glint: \(line)")
        #expect(!line.contains("activateIgnoringOtherApps"), "the updates code activates Glint: \(line)")
        #expect(!line.contains("orderFront"), "the updates code brings a window forward: \(line)")
        #expect(!line.contains("makeKeyAndOrderFront"), "the updates code brings a window forward: \(line)")
    }
}

/// When a session ends, a turn later — Sparkle's window has closed by then —
/// Glint gives focus back by the rule its own windows use, with no window
/// closing, and only while it is active (DESIGN §3, WindowCloseRule).
@Test func aSessionEndHandsFocusBackByTheRule() throws {
    let ended = try body("standardUserDriverWillFinishUpdateSession", in: controller)
    #expect(statements(ended) == ["sessionDidEnd()", "}"])
    let session = try body("sessionDidEnd", in: controller)
    let rule = "if NSApp.isActive, WindowCloseRule.hidesApp(closing: nil, among: NSApp.windows) { NSApp.hide(nil) }"
    let async = try #require(session.firstIndex { squeezed($0.line) == "DispatchQueue.main.async {" },
                             "sessionDidEnd does not wait a turn")
    let hide = try #require(session.firstIndex { squeezed($0.line) == rule }, "sessionDidEnd does not ask the rule")
    #expect(async < hide && session[hide].depth == session[async].depth + 1, "the rule is not asked a turn later")
    #expect(statements(session).contains("state.found = nil"), "the found update's row outlives its session")
}

/// The menu item opens a window, and says so.
@Test func theMenuItemsAreGlintsWords() throws {
    let app = try lines(of: "App/GlintApp.swift").map(squeezed)
    #expect(app.contains("Button(Copy.Updates.checkForUpdates) { model.updateActions?.checkForUpdates() }"))
    #expect(app.contains("Button(title) { model.updateActions?.checkForUpdates() }"),
            "the found update's row does not open Sparkle's window")
    #expect(!app.contains { $0.contains("Button(\"Check for updates\")") }, "M6a's placeholder is still drawn")
}

// MARK: - Nothing checks, or turns checks on, unasked (THREAT-MODEL Z1, §7)
//
// The opt-in, held in code (the M7 review [0]). Each of these, added to
// `startUpdater`, passed every test: a background check (GitHub contacted at
// every launch of a keyed Release build), automatic checks forced on (the
// user's off overridden at every launch, so a check on the first and then
// daily), a direct announcements load (`notices.json` fetched at launch with
// checks off), and the controller's own `setAutomaticChecks(true)` or
// `checkForUpdates()`. The rules below are by name across the whole product,
// so one moved into `refreshCanCheck`, the observation or another file is
// held as well; reads of the updater's properties stay allowed.

/// Every product code line naming `identifier` as a whole word, squeezed, by
/// file.
private func lines(naming identifier: String) throws -> [String: [String]] {
    var found: [String: [String]] = [:]
    for path in try filesNamingWord(identifier) {
        found[path] = try code(of: path).filter { names($0, identifier) }.map(squeezed)
    }
    return found
}

private let housekeeping = "App/Companion/HousekeepingSettings.swift"
private let aboutPane = "Packages/GlintUI/Sources/GlintUI/Views/Companion/Housekeeping/AboutPane.swift"

/// What would make Sparkle contact GitHub by itself is named nowhere in the
/// product: a background check, a probe for update information, a cycle
/// reset, the settings object that can turn checks or downloads on, the
/// downloads switch, or — as strings, for the defaults or key-value coding —
/// the keys Sparkle keeps those answers in.
@Test func nothingInTheProductChecksByItself() throws {
    for never in ["checkForUpdatesInBackground", "checkForUpdateInformation", "resetUpdateCycle",
                  "SPUUpdaterSettings", "automaticallyDownloadsUpdates", #""SUEnableAutomaticChecks""#,
                  #""SUAutomaticallyUpdate""#, #""automaticallyChecksForUpdates""#]
    {
        let found = try filesNaming(never)
        #expect(found.isEmpty, "the product names \(never): \(found)")
    }
}

/// Automatic checks change only at About's switch. Sparkle's property is
/// assigned once in the product — `updater.automaticallyChecksForUpdates =
/// on`, in `setAutomaticChecks`'s own block — and only read otherwise; the
/// controller never calls `setAutomaticChecks` itself; and the one call is
/// About's action, which only the switch's binding calls.
@Test func checksTurnOnOnlyAtAboutsSwitch() throws {
    #expect(try lines(naming: "automaticallyChecksForUpdates") == [controller: [
        "state.automaticChecks = updater.automaticallyChecksForUpdates",
        #"updater started: automatic checks \(updater.automaticallyChecksForUpdates ? "on" : "off", privacy: .public)"#,
        "updater.automaticallyChecksForUpdates = on",
        "state.automaticChecks = updater.automaticallyChecksForUpdates",
    ]], "Sparkle's automatic checks are named elsewhere")
    let assignments = try productSwiftFiles().flatMap { path in
        try code(of: path).filter { $0.contains(/automaticallyChecksForUpdates\s*=(?!=)/) }
    }
    #expect(assignments.map(squeezed) == ["updater.automaticallyChecksForUpdates = on"], "\(assignments)")
    let set = try body("setAutomaticChecks", in: controller)
    #expect(set.contains { $0.depth == 1 && squeezed($0.line) == "updater.automaticallyChecksForUpdates = on" },
            "the switch's answer is not what Sparkle is given: \(statements(set))")
    #expect(try lines(naming: "setAutomaticChecks") == [
        controller: ["func setAutomaticChecks(_ on: Bool) {"],
        housekeeping: ["services.model.updateActions?.setAutomaticChecks(on)"],
        "Packages/GlintUI/Sources/GlintUI/Model/Updates/UpdatesState.swift": ["func setAutomaticChecks(_ on: Bool)"],
    ], "setAutomaticChecks is called from somewhere other than About's switch")
    let about = try body("setAutomaticUpdateChecks", in: housekeeping)
    #expect(statements(about) == ["services.model.updateActions?.setAutomaticChecks(on)", "}"])
    #expect(try lines(naming: "setAutomaticUpdateChecks") == [
        housekeeping: ["func setAutomaticUpdateChecks(_ on: Bool) {"],
        "Packages/GlintUI/Sources/GlintUI/Model/HousekeepingState.swift": ["func setAutomaticUpdateChecks(_ on: Bool)"],
        aboutPane: ["set: { actions.setAutomaticUpdateChecks($0) }"],
    ], "About's switch action is called from somewhere other than the switch")
}

/// A check starts only when the user asks: Sparkle's `checkForUpdates()` is
/// called in the controller's own and nowhere else, and that is called only
/// by the menu bar's two rows, About's button (through About's action) and —
/// since 2026-11-17 — the popover's `Check for updates` on the row of a CLI
/// that changed, a button the user presses (`ErrorAction.checkForUpdates`,
/// DESIGN decision 284).
@Test func aCheckStartsOnlyWhenTheUserAsks() throws {
    #expect(try lines(naming: "checkForUpdates") == [
        controller: ["func checkForUpdates() {", "updater.checkForUpdates()"],
        "App/Coordinator+Errors.swift": ["case .checkForUpdates:", "updateActions?.checkForUpdates()"],
        "Packages/GlintUI/Sources/GlintUI/Model/Copy.swift": ["(checkForUpdatesAction, .checkForUpdates)"],
        "Packages/GlintUI/Sources/GlintUI/Model/PopoverModelTypes.swift": [
            "case checkForUpdates",
            "case .openSetup, .showInstallHelp, .connect, .runSelfTest, .howToUpdate, .checkForUpdates,",
            "case .openSetup, .showInstallHelp, .connect, .runSelfTest, .howToUpdate, .checkForUpdates, .copyInstead,",
        ],
        "App/GlintApp.swift": ["case let .checkForUpdates(enabled):",
                               "Button(Copy.Updates.checkForUpdates) { model.updateActions?.checkForUpdates() }",
                               "Button(title) { model.updateActions?.checkForUpdates() }"],
        housekeeping: ["func checkForUpdates() {", "services.model.updateActions?.checkForUpdates()"],
        "Packages/GlintUI/Sources/GlintUI/Model/HousekeepingState.swift": ["func checkForUpdates()"],
        "Packages/GlintUI/Sources/GlintUI/Model/MenuBarMenu.swift": ["case checkForUpdates(enabled: Bool)",
                                                                     "return .checkForUpdates(enabled: updates.canCheck)"],
        "Packages/GlintUI/Sources/GlintUI/Model/Copy+Updates.swift": [#"public static let checkForUpdates = "Check for updates…""#],
        "Packages/GlintUI/Sources/GlintUI/Model/Updates/UpdatesState.swift": ["func checkForUpdates()"],
        aboutPane: ["Button(Copy.Updates.checkForUpdates) { actions.checkForUpdates() }"],
    ], "a check is started from somewhere the user did not ask")
    let check = try body("checkForUpdates", in: controller)
    #expect(statements(check) == ["guard let updater, updater.canCheckForUpdates else { return }",
                                  "updater.checkForUpdates()", "}"], "\(statements(check))")
    let about = try body("checkForUpdates", in: housekeeping)
    #expect(statements(about) == ["services.model.updateActions?.checkForUpdates()", "}"])
}

/// `startUpdater` is exactly this: made, prepared, started, kept, observed,
/// logged — and nothing more, at any depth. Any statement added to it, a
/// check or a fetch included, fails here first.
@Test func startUpdaterDoesExactlyWhatItSays() throws {
    let start = try body("startUpdater", in: controller).filter { !squeezed($0.line).isEmpty }
        .map { "\($0.depth) \(squeezed($0.line))" }
    #expect(start == [
        "0 private func startUpdater(publicKey: Data) {",
        "1 let driver = SPUStandardUserDriver(hostBundle: Bundle.main, delegate: self)",
        "1 let updater = SPUUpdater(hostBundle: Bundle.main, applicationBundle: Bundle.main, userDriver: driver,",
        "1 delegate: self)",
        "1 updater.clearFeedURLFromUserDefaults()",
        "1 updater.sendsSystemProfile = false",
        #"1 updater.httpHeaders = ["Accept-Language": "en"]"#,
        "1 HTTPCookieStorage.shared.cookieAcceptPolicy = .never",
        "1 do {",
        "2 try updater.start()",
        "2 } catch {",
        "2 state.availability = .couldNotStart",
        #"2 log.error("the updater did not start: \(error.localizedDescription, privacy: .public)")"#,
        "2 return",
        "2 }",
        "1 self.updater = updater",
        "1 userDriver = driver",
        "1 announcementsLoader = AnnouncementsLoader(fetcher: URLSessionAnnouncementsFetcher(appVersion: appVersion),",
        "1 publicKey: publicKey)",
        "1 state.availability = .ready",
        "1 state.automaticChecks = updater.automaticallyChecksForUpdates",
        "1 state.canCheck = updater.canCheckForUpdates",
        #"1 canCheckObservation = updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, _ in"#,
        "2 Task { @MainActor [weak self] in self?.refreshCanCheck() }",
        "2 }",
        "1 log.notice(\"\"\"",
        #"1 updater started: automatic checks \(updater.automaticallyChecksForUpdates ? "on" : "off", privacy: .public)"#,
        #"1 """)"#,
        "1 }",
    ], "startUpdater is now: \(start)")
    let refresh = try body("refreshCanCheck", in: controller)
    #expect(statements(refresh) == ["state.canCheck = updater?.canCheckForUpdates ?? false", "}"],
            "\(statements(refresh))")
}

/// The launch hands the menu and About the controller and starts it, in its
/// own block.
@Test func theLaunchStartsTheController() throws {
    let launch = try body("applicationDidFinishLaunching", in: "App/AppDelegate.swift")
    #expect(depth(of: "model.updateActions = updates", in: launch) == 1)
    #expect(depth(of: "updates.launch()", in: launch) == 1)
    let set = try #require(launch.firstIndex { $0.line.contains("model.updateActions = updates") })
    let started = try #require(launch.firstIndex { $0.line.contains("updates.launch()") })
    #expect(set < started)
}

// MARK: - Announcements (U6)

/// They ride Sparkle's checks: fetched from `updater(_:didFinishLoading:)`,
/// and from nowhere else — no timer of Glint's own, and no load or fetch but
/// `loadAnnouncements`'s: `.load(seen:` once in the product, in that
/// function's task, and `.fetch(` only in GlintCore's loader. Counting the
/// callers of `loadAnnouncements()` alone let a direct `loader.load(seen:
/// nil)` in `startUpdater` through (the M7 review [0]).
@Test func announcementsAreFetchedOnlyAfterSparkleLoadsTheAppcast() throws {
    let loaded = try lines(of: controller)
    let calls = loaded.filter { $0.contains("loadAnnouncements()") && !$0.contains("func loadAnnouncements()") }
    #expect(calls.map(squeezed) == ["loadAnnouncements()"], "announcements are fetched from \(calls)")
    let didFinish = try body("updater", in: controller)
    #expect(statements(didFinish).contains("loadAnnouncements()"), "the first `updater(` is not didFinishLoading")
    #expect(didFinish.first.map { squeezed($0.line) } == "func updater(_: SPUUpdater, didFinishLoading _: SUAppcast) {")
    #expect(try filesNaming("URLSessionAnnouncementsFetcher(") == [controller])
    #expect(try filesNaming("AnnouncementsLoader(") == [controller])
    var loads: [String: [String]] = [:]
    for path in try filesNaming(".load(seen:") {
        loads[path] = try code(of: path).filter { $0.contains(".load(seen:") }.map(squeezed)
    }
    #expect(loads == [controller: ["let outcome = await loader.load(seen: seen)"]], "announcements are loaded from \(loads)")
    let load = try body("loadAnnouncements", in: controller)
    #expect(load.contains { squeezed($0.line) == "let outcome = await loader.load(seen: seen)" },
            "the one load is not loadAnnouncements': \(load.map(\.line))")
    #expect(try filesNaming(".fetch(") == ["Packages/GlintCore/Sources/GlintCore/Updates/AnnouncementsLoader.swift"],
            "something other than the loader fetches")
    // And nothing in the product schedules a fetch of its own.
    for line in loaded {
        #expect(!line.contains("Timer"), "the updates code keeps a timer: \(line)")
        #expect(!line.contains("Task.sleep") && !line.contains("TaskSleep"), "the updates code sleeps: \(line)")
    }
}

/// The statements of one `case` of a `switch` in `body`, squeezed: from the
/// line after `start` up to the next `case`, `default` or closing brace at
/// its depth.
private func caseStatements(_ start: String, in body: [(line: String, depth: Int)]) -> [String] {
    guard let first = body.firstIndex(where: { squeezed($0.line) == start }) else { return [] }
    let depth = body[first].depth
    var lines: [String] = []
    for entry in body[(first + 1)...] {
        let statement = squeezed(entry.line)
        if entry.depth <= depth, statement.hasPrefix("case ") || statement.hasPrefix("default") || statement == "}" {
            break
        }
        if !statement.isEmpty { lines.append(statement) }
    }
    return lines
}

/// A load is told the highest sequence this Mac has accepted, read before
/// the load starts, and a document that loads is accepted through the store
/// — its sequence remembered and only the dismissals it still lists kept —
/// so an older signed document served again is refused and cannot undo a
/// `Dismiss` (`AnnouncementsLoader`, `PreferenceStore.acceptAnnouncements`
/// [Core]; THREAT-MODEL T10). Nothing else writes the sequence.
@Test func aLoadIsToldWhatThisMacAcceptedAndAcceptsThroughTheStore() throws {
    let load = try body("loadAnnouncements", in: controller)
    let own = statements(load)
    let seen = try #require(own.firstIndex(of: "let seen = preferences.announcementsSequence"),
                            "the load is not told what this Mac accepted: \(own)")
    let task = try #require(own.firstIndex { $0.hasPrefix("announcementsLoad = Task {") }, "no load task: \(own)")
    #expect(seen < task, "the sequence is read inside the load, after it started")
    #expect(load.contains { squeezed($0.line) == "let outcome = await loader.load(seen: seen)" },
            "the loader is not given the sequence: \(load.map(\.line))")
    let finished = try body("announcementsDidLoad", in: controller)
    let loaded = caseStatements("case let .loaded(document):", in: finished)
    #expect(loaded.contains("announcementsLoaded = document.announcements"), "what loads is not shown: \(loaded)")
    #expect(loaded.contains("preferences.acceptAnnouncements(document)"), "what loads is not accepted: \(loaded)")
    let refused = caseStatements("case let .refused(refusal):", in: finished)
    #expect(!refused.isEmpty, "the refused case was not read")
    #expect(!refused.contains { $0.contains("preferences.") || $0.contains("announcementsLoaded") },
            "a refused document changes what is kept or shown: \(refused)")
    let store = "Packages/GlintCore/Sources/GlintCore/Settings/PreferenceStore.swift"
    #expect(try filesNaming("recordAnnouncementsSequence(") == [store], "the sequence is written outside the store")
    #expect(try filesNaming("setDismissedAnnouncements(").sorted() == [controller, store].sorted())
    #expect(try filesNaming("acceptAnnouncements(").sorted() == [controller, store].sorted())
}

/// Glint's own code makes one kind of network request: the announcements'
/// (THREAT-MODEL §7, "Network only through the CLIs").
@Test func theOnlyURLSessionIsTheAnnouncementsFetcher() throws {
    #expect(try filesNamingWord("URLSession") == ["Packages/GlintCore/Sources/GlintCore/Updates/AnnouncementsFetcher.swift"])
    for never in ["NSURLConnection", "CFHTTPMessage", "NWConnection", "URLSession.shared", "dataTask("] {
        #expect(try filesNaming(never).isEmpty, "the product names \(never)")
    }
}

/// The owner's words are drawn inert: `Text(verbatim:)` and nothing that
/// parses Markdown or opens a link (THREAT-MODEL T10).
@Test func announcementsAreDrawnVerbatim() throws {
    let list = try lines(of: "Packages/GlintUI/Sources/GlintUI/Views/Companion/Housekeeping/AnnouncementList.swift")
    let texts = list.filter { $0.contains("Text(") }
    #expect(texts.count == 2, "the list draws \(texts.count) texts")
    for text in texts {
        #expect(text.contains("Text(verbatim:"), "an announcement is drawn through a LocalizedStringKey: \(text)")
    }
    for never in ["LocalizedStringKey", "AttributedString", "Link(", "openURL", "markdown", "NSDataDetector",
                  "onOpenURL", "NSWorkspace"]
    {
        #expect(!list.contains { $0.contains(never) }, "the announcements' view names \(never)")
    }
    // The menu's row draws its title verbatim too.
    let app = try lines(of: "App/GlintApp.swift").map(squeezed)
    #expect(app.contains("Text(verbatim: title)"))
    // About hands the announcements to the list and reads none of their text.
    let about = try lines(of: "Packages/GlintUI/Sources/GlintUI/Views/Companion/Housekeeping/AboutPane.swift")
    #expect(about.contains { $0.contains("AnnouncementList(announcements: state.updates.announcements)") })
    #expect(!about.contains { $0.contains(".body") || $0.contains("announcement.title") })
}

/// T10's listed test: no announcement field reaches the spawn, the install
/// command or the update URL. The `Announcement` type — what carries the
/// owner's text — is named only where announcements are fetched, read, kept
/// and drawn; and nothing that builds a spawn, an envelope, an install
/// command or a request names announcements at all: the engines, the
/// selection pipeline, the envelope, the setup guide and the endpoints, which
/// are constants (`static let`), never set.
@Test func noAnnouncementFieldReachesASpawnAnInstallCommandOrAnUpdateURL() throws {
    let carriesTheText: Set<String> = [
        "App/Updates/UpdateController.swift",
        "Packages/GlintCore/Sources/GlintCore/Updates/Announcement.swift",
        "Packages/GlintCore/Sources/GlintCore/Updates/AnnouncementFeed.swift",
        "Packages/GlintCore/Sources/GlintCore/Updates/AnnouncementsLoader.swift",
        "Packages/GlintUI/Sources/GlintUI/Model/Updates/UpdatesState.swift",
        "Packages/GlintUI/Sources/GlintUI/Views/Companion/Housekeeping/AnnouncementList.swift",
    ]
    // GlintCore's type, unqualified: `Copy.Announcement` and SwiftUI's
    // `AccessibilityNotification.Announcement` are VoiceOver's (M6b), and
    // carry none of the owner's text.
    let naming = try productSwiftFiles().filter { path in try code(of: path).contains(where: namesTheType) }
    #expect(Set(naming) == carriesTheText, "the Announcement type is named in \(naming)")
    // The places a spawn, an envelope, an install command or a request is
    // made name no announcement, in any spelling.
    let spawnAndRequestFiles: Set<String> = [
        "Packages/GlintCore/Sources/GlintCore/SetupGuide.swift",
        "Packages/GlintCore/Sources/GlintCore/PromptBuilder.swift",
        "Packages/GlintCore/Sources/GlintCore/TurnInputs.swift",
        "App/EngineRegistry.swift",
    ]
    let never = productSwiftFiles().filter { path in
        path.hasPrefix("Packages/GlintEngines/") || path.hasPrefix("Packages/GlintAccess/")
            || path.hasPrefix("App/Coordinator") || path.hasPrefix("App/Wiring/") || spawnAndRequestFiles.contains(path)
    }
    #expect(never.count > 40, "the engine and pipeline files were not found: \(never.count)")
    for path in never {
        let lines = try code(of: path)
        #expect(!lines.contains { $0.lowercased().contains("announcement") }, "\(path) names an announcement")
    }
    // The endpoints and the policy take nothing from an announcement — the
    // endpoints name the announcements' address and are constants.
    let policy = "Packages/GlintCore/Sources/GlintCore/Updates/UpdatePolicy.swift"
    #expect(!(try lines(of: endpointsFile, atLeast: 10)).contains(where: namesTheType), "the endpoints take one")
    #expect(!(try lines(of: policy)).contains(where: namesTheType), "the policy takes an announcement")
    let endpoints = try lines(of: endpointsFile, atLeast: 10)
    #expect(!endpoints.contains { $0.contains(" var ") }, "an endpoint can be set")
    #expect(endpoints.filter { $0.contains("static let") }.count == 6)
    // The fetcher asks only for the two resources, each a constant.
    let fetcher = try lines(of: "Packages/GlintCore/Sources/GlintCore/Updates/AnnouncementsFetcher.swift").map(squeezed)
    #expect(fetcher.contains("case .document: UpdateEndpoints.announcements"))
    #expect(fetcher.contains("case .signature: UpdateEndpoints.announcementsSignature"))
}

/// Every log line the owner's checks read (OWNER-CHECKS 302, 304, 307) is
/// one the controller writes, in the `updates` category, at a level
/// `log show` shows — a check that greps for a line nobody writes passes for
/// the wrong reason, or fails for one.
@Test func theLogLinesTheOwnerReadsAreWritten() throws {
    let source = try String(contentsOf: repository.appendingPathComponent(controller), encoding: .utf8)
    #expect(source.contains(#"Logger(subsystem: "com.iskareth.glint", category: "updates")"#))
    for line in ["log.notice(\"no updater in this build: ", "log.notice(\"an update is available: ",
                 "log.notice(\"no announcements: ", "updater started: automatic checks "]
    {
        #expect(source.contains(line), "the controller no longer logs `\(line)`")
    }
    // The owner's checklist is a private working file until 1.0: the public
    // repository checks the controller's half only.
    let checksFile = repository.appendingPathComponent("docs/OWNER-CHECKS.md")
    guard FileManager.default.fileExists(atPath: checksFile.path) else { return }
    let checks = try String(contentsOf: checksFile, encoding: .utf8)
    for read in ["`updater started`", "`an update is available: 1.0.1`", "`no announcements`",
                 "`no updater in this build: refuse(...noPublicKey)`"]
    {
        #expect(checks.contains(read), "OWNER-CHECKS no longer reads \(read)")
    }
}
