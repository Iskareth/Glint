//  DockGrepTests.swift — App runs the Dock, reopen, main-menu, settings-light
//  and engine-glyph rules it is given, and runs them where it should (DESIGN
//  decisions 351–355; CLAUDE.md pattern 2: a correct, tested helper that no
//  caller calls).
//
//  Read from the source, comment lines skipped.

import Foundation
import Testing

/// `Packages/GlintUI/Tests/GlintUITests/DockGrepTests.swift` → the repository.
private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

private func lines(of path: String) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: repository.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 10, "\(path) was not read: \(lines.count) code lines")
    return lines
}

private func squeezed(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

private func body(_ name: String, in path: String) throws -> [(line: String, depth: Int)] {
    let found = functionBody(name, in: try lines(of: path))
    #expect(!found.isEmpty, "\(path) has no `func \(name)(`")
    return found
}

/// Every Swift file of the product: App and each package's sources, the demo
/// left out.
private func productSwiftFiles() -> [String] {
    let roots = ["App"] + ["GlintCore", "GlintAccess", "GlintEngines", "GlintUI"].map { "Packages/\($0)/Sources" }
    var paths: [String] = []
    for root in roots {
        guard let walk = FileManager.default.enumerator(at: repository.appendingPathComponent(root),
                                                        includingPropertiesForKeys: nil) else { continue }
        for case let file as URL in walk where file.pathExtension == "swift" {
            let path = String(file.standardizedFileURL.path.dropFirst(repository.standardizedFileURL.path.count + 1))
            if !path.hasPrefix("Packages/GlintUI/Sources/GlintUIDemo/") { paths.append(path) }
        }
    }
    return paths.sorted()
}

private func filesNaming(_ needle: String) throws -> [String] {
    try productSwiftFiles().filter { path in
        codeLines(of: try String(contentsOf: repository.appendingPathComponent(path), encoding: .utf8))
            .contains { $0.contains(needle) }
    }
}

private let dockIcon = "App/DockIcon.swift"
private let companion = "App/Onboarding/CompanionWindowController.swift"
private let inspector = "App/Inspector/InspectorWindowController.swift"
private let screenshots = "App/Screenshots/ScreenshotSetupWindowController.swift"
private let updates = "App/Updates/UpdateController.swift"
private let delegate = "App/AppDelegate.swift"

// MARK: - The Dock icon (decision 351)

/// One file sets the activation policy, and only from `DockPresence`'s
/// answers: regular before a window is presented, and a turn after a close —
/// every window the app still has, none left out — or held.
@Test func onlyDockIconSetsThePolicyAndOnlyByTheRule() throws {
    #expect(try filesNaming("setActivationPolicy") == [dockIcon])
    let present = try body("willPresentWindow", in: dockIcon).map { squeezed($0.line) }
    #expect(present.contains("apply(DockPresence.presenting)"), "\(present)")
    let close = try body("windowDidClose", in: dockIcon)
    let async = try #require(close.firstIndex { squeezed($0.line) == "DispatchQueue.main.async {" },
                             "the policy is not set a turn later")
    let asked = try #require(close.firstIndex { squeezed($0.line).contains(
        "guard let policy = DockPresence.afterClose(among: NSApp.windows.map(DockPresence.Window.init)) else {"
    ) }, "the close does not ask the rule over every window")
    #expect(close[asked].depth == close[async].depth + 1, "the rule is not asked a turn later")
    #expect(close.contains { squeezed($0.line) == "apply(policy)" })
    let apply = try body("apply", in: dockIcon).map { squeezed($0.line) }
    #expect(apply.contains("let changed = NSApp.setActivationPolicy(wanted)"))
    #expect(apply.contains("case .regular: .regular") && apply.contains("case .accessory: .accessory"),
            "the policy is not the rule's: \(apply)")
}

/// Each of Glint's titled windows makes it regular before it is ordered
/// front, on every path that orders it front, and asks for activation the
/// macOS 14 way; each close hands the Dock icon back after the hide rule.
@Test func everyWindowCallsTheDockIcon() throws {
    for (path, show) in [(companion, "present"), (inspector, "show"), (screenshots, "show")] {
        let shown = try body(show, in: path).map { squeezed($0.line) }
        let fronts = shown.indices.filter { shown[$0] == "window.makeKeyAndOrderFront(nil)" }
        #expect(!fronts.isEmpty, "\(path) orders no window front in \(show)")
        for front in fronts {
            #expect(front > 0 && shown[front - 1] == "DockIcon.willPresentWindow()",
                    "\(path) orders its window front without the Dock icon first: \(shown[max(0, front - 1)])")
            #expect(front + 1 < shown.count && shown[front + 1] == "NSApp.activate()",
                    "\(path) does not ask for activation after ordering front")
        }
        #expect(!shown.contains { $0.contains("ignoringOtherApps") }, "\(path) still activates the old way")
        let close = try body("windowWillClose", in: path)
        let hide = try #require(close.firstIndex { $0.line.contains("if WindowCloseRule.hidesApp(") })
        let dock = try #require(close.firstIndex { squeezed($0.line) == "DockIcon.windowDidClose()" },
                                "\(path) never leaves the Dock")
        #expect(dock > hide && close[dock].depth == 1, "\(path) leaves the Dock before the hide rule or in a block")
    }
    // Sparkle's window kept the icon if one of Glint's closed under it.
    let session = try body("sessionDidEnd", in: updates)
    let dock = try #require(session.firstIndex { squeezed($0.line) == "DockIcon.windowDidClose()" },
                            "a Sparkle session's end never hands the Dock icon back")
    #expect(session[dock].depth == 2, "not a turn later")
}

/// A titled window no controller of Glint's watches — a system panel the
/// Edit menu opened (Spelling and Grammar), one of Sparkle's — keeps the Dock
/// icon if Glint's last window closed under it, so its own close asks again:
/// watched from the first window Glint presents, a turn later the two rules
/// a Sparkle session's end asks — focus back by `WindowCloseRule` while
/// Glint is active, then the Dock icon by every window left (decision 358).
@Test func everyTitledWindowsCloseAsksAgain() throws {
    let present = try body("willPresentWindow", in: dockIcon).map { squeezed($0.line) }
    #expect(present.first { $0.hasPrefix("watch") || $0.hasPrefix("apply") } == "watchEveryClose()",
            "the watch is not installed before the first window is presented: \(present)")
    let watch = try body("watchEveryClose", in: dockIcon)
    let lines = watch.map { squeezed($0.line) }
    #expect(lines.contains("guard closeWatch == nil else { return }"), "the watch is installed more than once")
    #expect(lines.contains("forName: NSWindow.willCloseNotification, object: nil, queue: .main"),
            "the watch does not see every window's close: \(lines)")
    let asked = try #require(watch.firstIndex { squeezed($0.line).contains(
        "DockPresence.closeAsksAgain(DockPresence.Window(window)) else { return }"
    ) }, "the watch asks for every window, the popover's too")
    let later = try #require(watch.firstIndex { squeezed($0.line) == "DispatchQueue.main.async {" },
                             "the watch does not wait for the window to go")
    let rule = "if NSApp.isActive, WindowCloseRule.hidesApp(closing: nil, among: NSApp.windows) { NSApp.hide(nil) }"
    let hide = try #require(watch.firstIndex { squeezed($0.line) == rule }, "the watch gives no focus back")
    let dock = try #require(watch.firstIndex { squeezed($0.line) == "windowDidClose()" }, "the watch leaves the Dock alone")
    #expect(asked < later && later < hide && hide < dock, "out of order: \(lines)")
    #expect(watch[hide].depth == watch[later].depth + 1 && watch[dock].depth == watch[hide].depth,
            "not a turn later, or in a block")
}

/// Every open panel Glint shows is a sheet on the companion window, never a
/// window of its own: a free panel outlived the window that opened it — with
/// Settings closed under it, the panel kept Glint in the Dock, and once it was
/// cancelled nothing asked again (decision 358). The sheet's window is found
/// by its identifier, set where the window is made.
@Test func everyOpenPanelIsASheetOnTheCompanionWindow() throws {
    let opening = try filesNaming("NSOpenPanel(")
    #expect(opening == ["App/Companion/AppPicker.swift", "App/Wiring/MemoryWiring.swift"], "\(opening)")
    for path in opening {
        let code = try lines(of: path).map(squeezed)
        #expect(code.contains { $0.hasPrefix("CompanionWindowController.beginSheet(panel) {") },
                "\(path) shows its open panel past the companion window")
    }
    for path in productSwiftFiles() {
        let code = codeLines(of: try String(contentsOf: repository.appendingPathComponent(path), encoding: .utf8))
        for line in code.map(squeezed) where line.contains(".begin {") || line.contains(".begin(completionHandler")
            || (line.contains("beginSheetModal(") && path != companion)
        {
            Issue.record("\(path) shows a panel by itself: \(line)")
        }
    }
    let sheet = try body("beginSheet", in: companion).map { squeezed($0.line) }
    #expect(sheet.contains(
        "guard let window = NSApp.windows.first(where: { $0.identifier == windowIdentifier && $0.isVisible }) else {"
    ), "\(sheet)")
    #expect(sheet.contains("panel.beginSheetModal(for: window) { response in"))
    #expect(!sheet.contains { $0.contains(".begin {") || $0.contains("runModal") })
    let made = try body("makeWindow", in: companion).map { squeezed($0.line) }
    #expect(made.contains("window.identifier = Self.windowIdentifier"), "the sheet's window cannot be found")
}

/// The policy changes only from those windows, the end of a Sparkle session
/// and `DockIcon`'s own watch on a titled window's close — no other file names
/// it, the spark's, the popover's and the coordinator's included.
@Test func nothingOnThePopoverPathTouchesTheDock() throws {
    #expect(try filesNaming("DockIcon.") == [companion, inspector, screenshots, updates].sorted(),
            "the Dock icon is changed from somewhere else")
}

// MARK: - Opening Glint again (decision 352)

/// The reopen event is answered by Glint itself, registered before the
/// launch's own events, and AppKit's delegate route answers the same way,
/// telling AppKit to do nothing further; both run `ReopenRule`.
@Test func aReopenIsAnsweredByTheRule() throws {
    let early = try body("applicationWillFinishLaunching", in: delegate).map(\.line).joined(separator: " ")
    #expect(squeezed(early).contains("NSAppleEventManager.shared().setEventHandler( self, andSelector: "
            + "#selector(handleReopenEvent(_:withReplyEvent:)), forEventClass: AEEventClass(kCoreEventClass), "
            + "andEventID: AEEventID(kAEReopenApplication) )"), "\(squeezed(early))")
    let event = try body("handleReopenEvent", in: delegate).map { squeezed($0.line) }
    #expect(event.contains("reopen()"))
    let appKit = try body("applicationShouldHandleReopen", in: delegate).map { squeezed($0.line) }
    #expect(appKit.contains("reopen()") && appKit.contains("return ReopenRule.appKitActsToo"), "\(appKit)")
    let reopen = try body("reopen", in: delegate).map { squeezed($0.line) }
    #expect(reopen.contains("switch ReopenRule.action(companionOpen: model.companionRoute != nil) {"))
    #expect(reopen.contains("case let .open(entry): openCompanion(entry)"))
    #expect(reopen.contains("case .bringForward: companion.reopenWhereItIs()"))
    let forward = try body("reopenWhereItIs", in: companion).map { squeezed($0.line) }
    #expect(forward.contains("if window.isMiniaturized { window.deminiaturize(nil) }") && forward.contains("present()"),
            "\(forward)")
}

// MARK: - The main menu (decision 353)

/// The scene carries Glint's commands; they add no key equivalent — a menu
/// key would open a window from the popover — and About opens Settings ›
/// About.
@Test func theMainMenuAddsNoKeyAndAboutOpensAbout() throws {
    let app = try lines(of: "App/GlintApp.swift").map(squeezed)
    #expect(app.contains(".commands { GlintCommands(delegate: delegate) }"))
    let menu = try lines(of: "App/MainMenu.swift").map(squeezed)
    #expect(!menu.contains { $0.contains("keyboardShortcut") }, "the main menu adds a key equivalent")
    #expect(menu.contains("CommandGroup(replacing: .appInfo) {"))
    #expect(menu.contains("Button(Copy.MainMenu.about) { delegate.openCompanion(.about) }"))
    #expect(!menu.contains { $0.contains("orderFrontStandardAboutPanel") })
}

// MARK: - The settings light (decision 354)

/// The window starts the light's moments and tells it when nobody can see it;
/// the placement is the rule's, from the build's own `#if DEBUG`; the menu's
/// switch is drawn only where the rule allows it.
@Test func theWindowRunsTheSettingsLight() throws {
    let present = try body("present", in: companion).map { squeezed($0.line) }
    #expect(present.contains("let opening = !window.isVisible && !window.isMiniaturized"))
    #expect(present.contains("if opening { root.windowDidOpen() }"))
    #expect(present.contains("root.isOnScreen = true"))
    let occlusion = try body("windowDidChangeOcclusionState", in: companion).map { squeezed($0.line) }
    #expect(occlusion.contains("root.isOnScreen = model.isCompanionWindowOnScreen"))
    let close = try body("windowWillClose", in: companion).map { squeezed($0.line) }
    #expect(close.contains("root.windowDidClose()") && close.contains("root.isOnScreen = false"))

    // One writer of the light's placement, through the rule; until it is
    // used the window's model draws its default (`SettingsLightTests`).
    #expect(try filesNaming("setSettingsLight(") == [delegate, companion].sorted())
    let delegateLines = try lines(of: delegate).map(squeezed)
    #expect(delegateLines.filter { $0.contains("setSettingsLight(") } == [
        "companion.setSettingsLight(CompanionGlint.placement(choice: placement, prototype: PrototypeBuild.isDebug))",
    ], "the light is set past the rule")
    let choose = try body("chooseSettingsLight", in: delegate).map { squeezed($0.line) }
    #expect(choose.contains("companion.setSettingsLight(CompanionGlint.placement(choice: placement, "
            + "prototype: PrototypeBuild.isDebug))"))
    let debug = try lines(of: "App/PrototypeMenu.swift").map(squeezed)
    let flag = try #require(debug.firstIndex(of: "static var isDebug: Bool {"))
    #expect(Array(debug[(flag + 1) ... (flag + 5)]) == ["#if DEBUG", "true", "#else", "false", "#endif"])
    let app = try lines(of: "App/GlintApp.swift").map(squeezed)
    #expect(app.contains("updates: model.updates.facts, prototype: PrototypeBuild.isDebug)"))
    #expect(app.contains("delegate.chooseSettingsLight(placement)"))
}

/// The light's per-frame clock lives in one file and runs only during a pass
/// that moves (`MotionBudgetGrepTests` holds the home).
@Test func theLightsClockRunsOnlyWhileItMoves() throws {
    let light = try lines(of: "Packages/GlintUI/Sources/GlintUI/Views/Companion/Kit/SettingsLight.swift").map(squeezed)
    let clock = light.filter { $0.contains("TimelineView(.animation") }
    #expect(clock == ["TimelineView(.animation(minimumInterval: nil, paused: !moving)) { context in"], "\(clock)")
    #expect(light.contains("} else if let startedAt, moving {"))
    #expect(light.contains("let moving = CompanionGlint.isMoving(reduceMotion: design.reduceMotion, onScreen: onScreen)"))
    #expect(light.contains("try await Task.sleep(for: .seconds(CompanionGlint.length))"))
}

// MARK: - The engine glyphs (decision 355)

/// The tile and the card draw the engine's glyph beside its name, from the
/// standard set — nothing in the product picks another — hidden from
/// VoiceOver.
@Test func theEnginesNamesWearTheirGlyph() throws {
    let tile = try lines(of: "Packages/GlintUI/Sources/GlintUI/Views/Companion/AI/EngineTile.swift").map(squeezed)
    #expect(tile.contains("EngineGlyph(tile.engine, size: Tokens.Obsidian.EngineGlyph.tileSize,"))
    let card = try lines(of: "Packages/GlintUI/Sources/GlintUI/Views/EngineSetupCard.swift").map(squeezed)
    #expect(card.contains("EngineGlyph(engine, size: Tokens.Obsidian.EngineGlyph.cardSize,"))
    #expect(try filesNaming("engineGlyphSet") == ["Packages/GlintUI/Sources/GlintUI/DesignSystem/Companion/EngineGlyph.swift"],
            "the product draws another set than the standard one")
    let glyph = try lines(of: "Packages/GlintUI/Sources/GlintUI/DesignSystem/Companion/EngineGlyph.swift").map(squeezed)
    #expect(glyph.contains(".accessibilityHidden(true)"))
}
