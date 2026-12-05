//  PracticeGrepTests.swift — the practice helper writes nothing, and Glint
//  signals it only while it runs (M6a lane O, D29).
//
//  Neither `Practice/` nor `App/` has a test target, so the helper's promises
//  are held here by reading the files, as `CompanionGrepTests` holds the
//  scaffold's: the helper names no API that writes a file or a setting, turns
//  its window state off, watches its parent and installs its own menu; the
//  launcher launches a new instance, hears its termination, and sends
//  `SIGTERM` only after checking the process it kept is still running as the
//  helper — never an Apple Event; the helper is built where the launcher
//  looks for it, as an agent app; the sample email is a constant in the
//  helper and nowhere else; and the helper, like the app and the packages it
//  ships with, has no force unwrap, `try!` or `as!`. Comment lines are
//  skipped (`codeLines`).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// `Packages/GlintUI/Tests/GlintUITests/PracticeGrepTests.swift` → the
/// repository root.
private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

private let helper = "Practice/main.swift"
private let launcher = "App/Companion/PracticeLauncher.swift"

private func source(_ path: String) throws -> String {
    try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
}

/// The code lines of `path`, which must have been read.
private func code(_ path: String) throws -> [String] {
    let lines = codeLines(of: try source(path))
    #expect(lines.count > 20, "\(path) was not read: \(lines.count) code lines")
    return lines
}

// MARK: - The helper

/// No file, no document, no setting written: the sample and its rewrite live
/// in the text view's memory and go with the process.
@Test func thePracticeHelperWritesNothing() throws {
    let lines = try code(helper)
    let writes = [
        "write" + "(to:", "write" + "(toFile:", "create" + "File(", "UserDefaults.standard" + ".set",
        "NS" + "Document", "FileHandle" + "(forWriting", "FrameAutosave" + "Name", "frameAutosave" + "Name",
    ]
    for line in lines {
        for write in writes where line.contains(write) {
            Issue.record("\(helper) names `\(write)`: \(line.trimmingCharacters(in: .whitespaces))")
        }
    }
}

/// It keeps no window state, quits with its window, on `SIGTERM` and with its
/// parent, and installs the menu whose keys make ⌘V, ⌘Z and Edit ▸ Copy work
/// in it — each done, not only named: the launch calls them in its own
/// block, and each does what it says.
@Test func thePracticeHelperEndsWithGlintAndHasItsMenu() throws {
    let lines = try code(helper)
    let launched = functionBody("applicationDidFinishLaunching", in: lines)
    #expect(!launched.isEmpty, "\(helper) has no applicationDidFinishLaunching")
    for call in ["watchParent()", "endOnSIGTERM()", "NSApp.mainMenu = Self.mainMenu()", "window.isRestorable = false",
                 "window.delegate = self"]
    {
        #expect(depth(of: call, in: launched) == 1, "the helper's launch does not run `\(call)`")
    }

    let watch = functionBody("watchParent", in: lines).map(\.line)
    #expect(watch.contains { $0.contains("DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit") },
            "the helper does not watch its parent's exit")
    let sigterm = functionBody("endOnSIGTERM", in: lines).map(\.line)
    #expect(sigterm.contains { $0.contains("DispatchSource.makeSignalSource(signal: SIGTERM") },
            "the helper does not end on SIGTERM")
    for source in [watch, sigterm] {
        #expect(source.contains { $0.contains("source.setEventHandler { exit(0) }") }, "a watch does not end the helper")
        #expect(source.contains { $0.contains("source.resume()") }, "a watch is never started")
    }
    #expect(functionBody("windowWillClose", in: lines).contains { $0.line.contains("NSApp.terminate(nil)") },
            "the helper does not quit when its window closes")

    let menu = functionBody("mainMenu", in: lines).map(\.line)
    for item in [#"Selector(("undo:")), keyEquivalent: "z""#, #"#selector(NSText.copy(_:)), keyEquivalent: "c""#,
                 #"#selector(NSText.paste(_:)), keyEquivalent: "v""#]
    {
        #expect(menu.contains { $0.contains(item) }, "the helper's Edit menu has no `\(item)`")
    }
}

/// The sample email is a constant in the helper and nowhere else: Glint
/// never holds it, so nothing of it can reach Glint's logs or disk.
@Test func theSampleLivesOnlyInTheHelper() throws {
    let sentence = "because last month's were wrong"
    #expect(try source(helper).contains(sentence), "the sample's second paragraph changed; update this test")
    var holders: [String] = []
    for folder in ["App", "Packages/GlintCore/Sources", "Packages/GlintAccess/Sources",
                   "Packages/GlintEngines/Sources", "Packages/GlintUI/Sources", "Tools"]
    {
        let url = root.appendingPathComponent(folder)
        guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
        for case let file as URL in walk where ["swift", "sh", "py", "jsonl", "json"].contains(file.pathExtension) {
            if let text = try? String(contentsOf: file, encoding: .utf8), text.contains(sentence) {
                holders.append(file.lastPathComponent)
            }
        }
    }
    #expect(holders.isEmpty, "the sample is held outside the helper: \(holders)")
}

// MARK: - The section

/// Leaving Try it ends the helper — another step, Done, Settings, or the
/// window closing, whose route is nil. So the section ends it on every route
/// but Try it's, in `routeDidChange`'s own block and before the early return
/// that a closed window (no route) takes. That the window's close reaches
/// this as a nil route is the controller's half,
/// `CompanionGrepTests.everySectionHearsTheWindowClose`.
@Test func leavingTryItEndsTheHelper() throws {
    let lines = try code("App/Companion/OnboardingSteps.swift")
    let change = functionBody("routeDidChange", in: lines)
    let ends = change.indices.filter { change[$0].line.contains("practice.end()") }
    #expect(ends.count == 1, "routeDidChange ends the helper from \(ends.count) places")
    let end = try #require(ends.first, "routeDidChange never ends the helper")
    #expect(change[end].line.trimmingCharacters(in: .whitespaces) == "if route != .onboarding(.tryIt) { practice.end() }",
            "the helper is ended on some other condition: \(change[end].line)")
    #expect(change[end].depth == 1, "the helper is ended inside a block: \(change[end].line)")
    let early = try #require(change.firstIndex { $0.line.contains("guard let route") }, "no early return in routeDidChange")
    #expect(end < early, "a closed window returns before the helper is ended")
}

/// The practice email opens beside the companion window (`TryItLayout`),
/// placed from that window's own frame and its screen's visible frame —
/// handed over by the window's controller through `CompanionServices` —
/// never from whatever window happens to be key (lane O's seam request 3,
/// which had to infer that the key window was the companion's).
@Test func thePracticeOpensBesideTheCompanionWindow() throws {
    let lines = try code("App/Companion/OnboardingSteps.swift")
    let place = functionBody("practiceFrame", in: lines).map(\.line)
    #expect(place.count > 2, "OnboardingSteps has no practiceFrame")
    #expect(!place.contains { $0.contains("keyWindow") || $0.contains("mainWindow") || $0.contains("NSApp.") },
            "the practice is placed from a window it guesses")
    #expect(place.contains { $0.contains("guard let companion = services.companionFrame() else { return nil }") })
    #expect(place.contains { $0.contains("TryItLayout.frame(screen: companion.screen, window: companion.window)") })

    let controller = try code("App/Onboarding/CompanionWindowController.swift")
    let frame = functionBody("frameOnScreen", in: controller).map(\.line)
    #expect(frame.contains { $0.contains("guard let window, window.isVisible, let screen = window.screen") },
            "the frame is not the companion window's own, on its own screen: \(frame)")
    #expect(frame.contains { $0.contains("return (window: window.frame, screen: screen.visibleFrame)") })
    #expect(try code("App/AppDelegate.swift").contains {
        $0.contains("companionFrame: { [weak self] in self?.companion.frameOnScreen() },")
    }, "CompanionServices is not handed the companion window's frame")
}

// MARK: - The launcher

/// A new instance, its termination heard — named here, and held done by
/// `theLauncherHandsOverItsArgumentsAndHearsTheEnd`; never `terminate()` or
/// an AppleScript, which are Apple Events and would ask for Automation (D29).
@Test func theLauncherLaunchesFreshAndSendsNoAppleEvent() throws {
    let lines = try code(launcher)
    for needed in ["kill(", "isTerminated", "createsNewApplicationInstance", "didTerminateApplicationNotification"] {
        #expect(lines.contains { $0.contains(needed) }, "\(launcher) no longer names `\(needed)`")
    }
    for forbidden in ["terminate()", "forceTerminate(", "NSAppleScript", "NSAppleEventDescriptor"] {
        #expect(!lines.contains { $0.contains(forbidden) }, "\(launcher) names `\(forbidden)`")
    }
}

/// The trimmed code lines of `name`'s body in `path`, which must exist.
private func trimmedBody(_ name: String, in path: String) throws -> [String] {
    let found = functionBody(name, in: try code(path))
    #expect(!found.isEmpty, "\(path) has no `func \(name)(`")
    return found.map { $0.line.trimmingCharacters(in: .whitespaces) }
}

/// What the names above stand for, done: the launch hands the helper
/// Glint's pid and the frame — without `--parent` its parent watch returns
/// at once, and a Glint crash leaves the practice window behind (D29) — on
/// a new instance; the launch's answer installs the termination observer
/// once the app is kept, so the helper quitting on its own window's close
/// is heard — unheard, the session stays `.running` and `Open the practice
/// email` is dead for the rest of the process (the M6a review's finding 3);
/// and the observer ends the session only for the helper it holds. The
/// helper reads the same two flags.
@Test func theLauncherHandsOverItsArgumentsAndHearsTheEnd() throws {
    let launch = try trimmedBody("launch", in: launcher)
    let opening = "NSWorkspace.shared.openApplication(at: url, configuration: configuration)"
    let open = try #require(launch.firstIndex { $0.hasPrefix(opening) }, "the launch opens nothing")
    for needed in [
        "configuration.createsNewApplicationInstance = true",
        #"var arguments = ["--parent", String(ProcessInfo.processInfo.processIdentifier)]"#,
        #"if let frame { arguments += ["--frame", TryItLayout.argument(frame)] }"#,
        "configuration.arguments = arguments",
    ] {
        let index = try #require(launch.firstIndex(of: needed), "launch(frame:) does not `\(needed)`")
        #expect(index < open, "`\(needed)` comes after the helper is opened")
    }
    #expect(launch.contains("Task { @MainActor [weak self] in self?.launched(pid: pid, errorCode: code) }"),
            "the launch's answer is not handed back")

    let launched = functionBody("launched", in: try code(launcher))
    let lines = launched.map { $0.line.trimmingCharacters(in: .whitespaces) }
    let kept = try #require(lines.firstIndex(of: "runningApp = app"), "the launched helper is not kept")
    let observed = try #require(lines.firstIndex(of: "observeTermination()"), "the helper's end is never listened for")
    let told = try #require(lines.firstIndex(of: "handle(.launched(pid: pid))"))
    #expect(kept < observed && observed < told, "the observer is installed out of order: \(lines)")
    #expect(depth(of: "observeTermination()", in: launched) == 1, "the observer is installed inside a block")

    let observer = try trimmedBody("observeTermination", in: launcher)
    #expect(observer.contains("guard terminationObserver == nil else { return }"))
    #expect(observer.contains("terminationObserver = NSWorkspace.shared.notificationCenter.addObserver("),
            "the observer is not kept")
    #expect(observer.contains("forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main"))
    let guarded = try #require(observer.firstIndex(of:
        "guard let self, let pid, pid == self.runningApp?.processIdentifier else { return }"),
        "the observer does not check it is the helper Glint launched")
    let ended = try #require(observer.firstIndex(of: "self.handle(.terminated(companionOnTryIt: self.companionOnTryIt()))"),
                             "a heard end does not end the session, or the session is not told where the window is")
    #expect(guarded < ended && observer[guarded ..< ended].contains("self.runningApp = nil"))

    let helperLines = try code(helper)
    for flag in [#"case "--parent":"#, #"case "--frame":"#] {
        #expect(helperLines.contains { $0.trimmingCharacters(in: .whitespaces) == flag },
                "the helper does not read \(flag)")
    }
}

/// The window comes back when the user ends the email (DESIGN decision 245),
/// and `PracticeSession` holds when. What only reading can hold: the section
/// tells the rule where the window really is — a constant here would make every
/// helper's end bring it forward, or none — and the session's effects are done;
/// the window's half orders front whether or not it is activated, and never
/// reopens a window; a launch that died by itself is not called the user's.
@Test func theWindowComesBackOnTheWordOfTheSessionAlone() throws {
    let launch = try trimmedBody("launch", in: "App/Companion/OnboardingSteps.swift")
    #expect(launch.contains("return self.windowOnScreen && self.route == .onboarding(.tryIt)"),
            "the rule is not told where the window is: \(launch)")
    #expect(launch.contains("practice.bringCompanionForward = { [weak self] in self?.services.comeForward() }"))
    #expect(launch.contains("practice.companionIsFront = { [weak self] in self?.services.companionIsFront() ?? false }"))

    let perform = try trimmedBody("perform", in: launcher)
    #expect(perform.contains("case .bringCompanionForward: comeForward()"))
    #expect(perform.contains("case let .checkForward(delay): scheduleForwardCheck(after: delay)"))
    let check = try trimmedBody("scheduleForwardCheck", in: launcher).joined(separator: " ")
    #expect(check.contains(
        "self.handle(.forwardCheck(companionOnTryIt: self.companionOnTryIt(), companionIsFront: self.companionIsFront()))"
    ), "a check is not told what is true when it comes due: \(check)")
    #expect(try trimmedBody("launched", in: launcher).contains("handle(.terminated(companionOnTryIt: false))"),
            "a helper that died before Glint heard of it brings the window forward")

    let window = try trimmedBody("comeForward", in: "App/Onboarding/CompanionWindowController.swift")
    #expect(window.contains("guard let window, window.isVisible else { return }"), "it can reopen a closed window")
    let front = try #require(window.firstIndex(of: "window.orderFrontRegardless()"))
    let key = try #require(window.firstIndex(of: "window.makeKey()"))
    let active = try #require(window.firstIndex(of: "NSApp.activate(ignoringOtherApps: true)"))
    #expect(front < key && key < active, "the window is not in sight before activation is asked for: \(window)")
}

/// The helper hands activation over only when the user ended it: its window's
/// close and its Quit. Glint's `SIGTERM` and Glint's exit `exit(0)` past it —
/// Glint ended the helper, and is going somewhere of its own.
@Test func theHelperHandsOverOnlyWhenTheUserEndedIt() throws {
    let lines = try code(helper)
    #expect(lines.filter { $0.contains("handOverToGlint()") }.count == 3,
            "the hand-over is called from somewhere else, or not from both: \(lines.filter { $0.contains("handOverToGlint()") })")
    let close = functionBody("windowWillClose", in: lines)
    #expect(depth(of: "handOverToGlint()", in: close) == 1, "closing the window does not hand over")
    let hand = try #require(close.firstIndex { $0.line.contains("handOverToGlint()") })
    let quit = try #require(close.firstIndex { $0.line.contains("NSApp.terminate(nil)") })
    #expect(hand < quit, "the helper quits before it hands over")
    #expect(depth(of: "handOverToGlint()", in: functionBody("applicationWillTerminate", in: lines)) == 1,
            "Quit does not hand over")
    #expect(!functionBody("endOnSIGTERM", in: lines).contains { $0.line.contains("handOverToGlint") })
    #expect(!functionBody("watchParent", in: lines).contains { $0.line.contains("handOverToGlint") })
    let over = functionBody("handOverToGlint", in: lines).map { $0.line.trimmingCharacters(in: .whitespaces) }
    #expect(over.contains("NSApp.yieldActivation(to: glint)"), "activation is asked for but never yielded")
    #expect(over.contains("_ = glint.activate(from: .current, options: [])"))
}

/// Try it's App wiring: the section's launch installs the Coordinator's
/// event hook, and what it hears ticks the checklist; the step's appearance
/// starts a fresh attempt; `Open the practice email` opens the helper at
/// the frame beside the window. Without the hook the checklist never ticks
/// (D30), with every name still in the file.
@Test func tryItHearsTheCoordinatorAndStartsAfresh() throws {
    let section = "App/Companion/OnboardingSteps.swift"
    let lines = try code(section)
    let launch = functionBody("launch", in: lines)
    let hook = "services.coordinator.onTryItEvent = { [weak self] event in self?.heard(event) }"
    #expect(depth(of: hook, in: launch) == 1, "the section does not hear the Coordinator's Try it events")
    let heard = functionBody("heard", in: lines)
    #expect(depth(of: "for item in state.progress.handle(event) {", in: heard) == 1,
            "what is heard does not reach the checklist")
    let appeared = functionBody("tryItAppeared", in: lines)
    #expect(depth(of: "state.progress.restart()", in: appeared) == 1,
            "Try it's appearance does not start a fresh attempt")
    let change = functionBody("routeDidChange", in: lines)
    let told = "case .onboarding(.tryIt): tryItAppeared()"
    #expect(change.contains { $0.line.trimmingCharacters(in: .whitespaces) == told }, "Try it's appearance is not told")
    #expect(functionBody("openPracticeEmail", in: lines).contains {
        $0.line.trimmingCharacters(in: .whitespaces) == "practice.open(frame: practiceFrame())"
    }, "Open the practice email does not open the helper beside the window")
    #expect(try code("App/Coordinator.swift").contains { $0.contains("var onTryItEvent: ((TryItEvent) -> Void)?") },
            "the Coordinator's hook is not where the section installs it")
}

/// Every `kill(` is `SIGTERM`, in a function that first checks the process
/// it holds has not terminated and still carries the helper's bundle id: a
/// pid the helper gave up may be another process's by now.
@Test func theLauncherSignalsOnlyARunningHelper() throws {
    let lines = try code(launcher)
    let kills = lines.indices.filter { lines[$0].contains("kill(") }
    #expect(kills.count >= 2, "\(launcher) signals from \(kills.count) places; expected the end and the stale ones")
    for index in kills {
        #expect(lines[index].contains("SIGTERM"), "a signal other than SIGTERM: \(lines[index])")
        let declaration = try #require(lines[..<index].lastIndex { $0.contains("func ") },
                                       "no function around \(lines[index])")
        let name = try #require(lines[declaration].split(separator: "func ").last?.split(separator: "(").first,
                                "no name in \(lines[declaration])")
        let body = functionBody(String(name), in: Array(lines[declaration...])).map(\.line)
        let kill = try #require(body.firstIndex { $0.contains("kill(") }, "\(name) does not hold its kill")
        let before = body[..<kill]
        #expect(before.contains { $0.contains("!") && $0.contains(".isTerminated") },
                "\(name) signals without checking the helper is still running")
        #expect(before.contains { $0.contains("bundleIdentifier == GlintBundleID.practice") },
                "\(name) signals without checking the process is still the helper")
    }
}

/// The helper is built where the launcher looks for it — `Glint Practice.app`
/// in Glint's `Contents/Helpers` — as an agent app with the helper's bundle
/// id, and its generated Info.plist is ignored like the others.
@Test func theHelperIsBuiltWhereTheLauncherLooks() throws {
    let project = try source("project.yml")
    let start = try #require(project.range(of: "\n  GlintPractice:\n"), "project.yml has no GlintPractice target")
    let block = String(project[start.upperBound...].split(separator: "\n\n").first ?? "")
    for needed in ["productName: Glint Practice", "PRODUCT_NAME: Glint Practice", "LSUIElement: true",
                   "PRODUCT_BUNDLE_IDENTIFIER: \(GlintBundleID.practice)", "ENABLE_HARDENED_RUNTIME: YES",
                   "path: Practice/Info.plist"]
    {
        #expect(block.contains(needed), "the GlintPractice target does not say `\(needed)`")
    }
    let embedding = try #require(project.range(of: "- target: GlintPractice"), "Glint does not embed the helper")
    let dependency = String(project[embedding.lowerBound...].prefix(200))
    for needed in ["embed: true", "codeSign: true", "destination: wrapper", "subpath: Contents/Helpers"] {
        #expect(dependency.contains(needed), "the helper's embedding does not say `\(needed)`")
    }
    #expect(try code(launcher).contains { $0.contains("\"Contents/Helpers/Glint Practice.app\"") },
            "the launcher looks for the helper somewhere else")
    #expect(try source(".gitignore").contains("\nPractice/Info.plist\n"), "the helper's Info.plist is not ignored")
}

// MARK: - The shipping rules

/// Every Swift file Glint ships, repository-relative: the practice helper,
/// the app it is embedded in, and each package's sources.
private func shippingSwiftFiles() -> [String] {
    let tops = ["Practice", "App"] + ["GlintCore", "GlintAccess", "GlintEngines", "GlintUI"].map { "Packages/\($0)/Sources" }
    var paths: [String] = []
    for top in tops {
        guard let walk = FileManager.default.enumerator(at: root.appendingPathComponent(top), includingPropertiesForKeys: nil)
        else { continue }
        for case let file as URL in walk where file.pathExtension == "swift" {
            paths.append(String(file.path.dropFirst(root.path.count + 1)))
        }
    }
    return paths.sorted()
}

/// The code of one line of Swift outside a `"""` literal, and whether the
/// line opens one. String literals are blanked, so `"Done!"` is no force
/// unwrap; the code of an interpolation, `\(…)`, is kept, a literal inside
/// it blanked. The line ends at the first `//` outside a literal, so a
/// trailing comment is cut and `"https://…"` starts none, and at an opening
/// `"""`, whose content starts on the next line.
private func codeOf(_ line: String) -> (code: String, opensBlock: Bool) {
    let characters = Array(line)
    var kept = ""
    var quoted = false
    var escaped = false
    var depth = 0
    var nested = false
    var index = 0
    while index < characters.count {
        let character = characters[index]
        index += 1
        if nested {
            if character == "\"" { nested = false }
            continue
        }
        if depth > 0 {
            if character == "\"" {
                nested = true
                continue
            }
            if character == "(" { depth += 1 }
            if character == ")" {
                depth -= 1
                if depth == 0 { continue }
            }
            kept.append(character)
            continue
        }
        if quoted {
            if escaped {
                escaped = false
                if character == "(" { depth = 1 }
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                quoted = false
            }
            continue
        }
        let next = index < characters.count ? characters[index] : nil
        if character == "/", next == "/" { return (kept, false) }
        if character == "\"" {
            if next == "\"", index + 1 < characters.count, characters[index + 1] == "\"" { return (kept, true) }
            quoted = true
        } else {
            kept.append(character)
        }
    }
    return (kept, false)
}

/// What CLAUDE.md forbids in shipping code, on the code of a Swift source:
/// `try!`, `as!`, and a postfix `!` — a force unwrap or an implicitly
/// unwrapped type, a `!` right after a name, a number, `)`, `]` or `>` and
/// not before `=`. Comment lines are skipped and each other line read as
/// `codeOf` gives it — string literals blanked first, then the trailing
/// comment cut, so a `//` inside a literal hides nothing after it (the
/// shared `codeLines` cuts at any `//`) — and the lines inside a `"""`
/// literal skipped up to its closing fence. Each as `(the line, the form)`.
private func forcedForms(inSwift source: String) -> [(line: String, form: String)] {
    var found: [(line: String, form: String)] = []
    var inBlock = false
    for line in source.components(separatedBy: .newlines) {
        var rest = Substring(line)
        if inBlock {
            // Inside a `"""` literal only its closing fence counts; the code after it is read.
            guard let fence = rest.range(of: "\"\"\"") else { continue }
            rest = rest[fence.upperBound...]
            inBlock = false
        } else if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
            continue
        }
        let (code, opensBlock) = codeOf(String(rest))
        inBlock = opensBlock
        let characters = Array(code)
        for (index, character) in characters.enumerated() where character == "!" && index > 0 {
            let before = characters[index - 1]
            let after: Character? = index + 1 < characters.count ? characters[index + 1] : nil
            guard before.isLetter || before.isNumber || "_)]>".contains(before), after != "=" else { continue }
            var start = index
            while start > 0, characters[start - 1].isLetter || characters[start - 1].isNumber || characters[start - 1] == "_" {
                start -= 1
            }
            let word = String(characters[start ..< index])
            let form = word == "try" ? "`try!`" : word == "as" ? "`as!`" : "a postfix `!`"
            found.append((line.trimmingCharacters(in: .whitespaces), form))
        }
    }
    return found
}

/// The helper ships inside Glint, so it keeps the rules CLAUDE.md sets for
/// shipping code with the app — no force unwrap or implicitly unwrapped
/// type, no `try!`, no `as!` — in `Practice` as in `App` and every package's
/// `Sources` (lane O's review, finding 8). SwiftLint's `included:` list was
/// to carry the rule there "once lint runs"; lint never ran, and its job and
/// configs were removed on 2026-12-02 (the job failed CI on formatting
/// alone), so the rule is held here by reading the files.
@Test func theHelperKeepsTheShippingRulesWithTheApp() throws {
    let files = shippingSwiftFiles()
    #expect(files.count > 150, "the shipping files were not read: \(files.count)")
    #expect(files.contains(helper), "\(helper) was not read")
    #expect(files.contains(launcher), "\(launcher) was not read")
    #expect(files.contains { $0.hasPrefix("Packages/GlintEngines/Sources/") }, "the packages' sources were not read")
    for path in files {
        for (line, form) in forcedForms(inSwift: try source(path)) {
            Issue.record("\(path) has \(form): \(line)")
        }
    }
}

/// The detector finds each forced form, and nothing that only looks like
/// one — so a detector that finds nothing cannot pass for a clean tree.
@Test func theForcedFormDetectorFindsEachFormAndNothingElse() {
    let bang = "!"
    let forced = [
        ("let value = try\(bang) decoder.decode(T.self, from: data)", "`try!`"),
        ("let view = item as\(bang) NSView", "`as!`"),
        ("let number = Int(text)\(bang)", "a postfix `!`"),
        ("let count = cache[key]\(bang).count", "a postfix `!`"),
        ("var window: NSWindow\(bang)", "a postfix `!`"),
        ("let list: Array<Int>\(bang) = nil", "a postfix `!`"),
        ("    let first = names.first\(bang) // the first", "a postfix `!`"),
        ("print(\"value: \\(cache[key]\(bang))\")", "a postfix `!`"),
        ("let text = \"\"\"\n    Wow\(bang)\n    \"\"\" + suffix\(bang)", "a postfix `!`"),
        ("let url = URL(string: \"https://glint.app\")\(bang)", "a postfix `!`"),
        ("let s = \"a // b\"; let y = z\(bang)", "a postfix `!`"),
    ]
    for (sample, form) in forced {
        #expect(forcedForms(inSwift: sample).map { $0.form } == [form], "not found once: \(sample)")
    }
    let clean = [
        "if !done, a != b, c !== d { print(\"Done\(bang)\") }",
        "#if !DEBUG",
        "guard !name.isEmpty else { return }",
        "let label = \"try\(bang) as\(bang) value\(bang)\" // and x\(bang)",
        "// let number = Int(text)\(bang)",
        "let quoted = \"a \\\"quote\\\"\(bang)\" + other",
        "print(\"\\(count)\(bang)\")",
        "print(\"\\(name.isEmpty ? \"none\(bang)\" : name)\")",
        "let text = \"\"\"\n    Wow\(bang) try\(bang) it\n    all\(bang)\n    \"\"\"",
        "let url = URL(string: \"https://glint.app\") // or x\(bang)",
    ]
    for sample in clean {
        #expect(forcedForms(inSwift: sample).isEmpty, "flagged: \(sample)")
    }
}
