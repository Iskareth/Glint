//  RecorderGrepTests.swift — the App half of lane G, held by reading the
//  files (M6a, D14, D15, D38, D41).
//
//  `App/` has no test target (CLAUDE.md), so the rules the shortcut recorder
//  and the launch rely on are held here, as `CompanionGrepTests` holds the
//  scaffold's: the hot keys go off, and a key monitor goes in, only in
//  Glint's recorder, and its one way out — taken on every exit — gives both
//  back; the window ends a recording before it checks the hot key again,
//  and the check knows when a recorder may be recording — and that a
//  chord just recorded is no longer being recorded; the monitor
//  swallows what the capture consumes, and a chord is
//  stored only when the rules keep it; every change to the ways in is asked
//  of `InvocationRules` first; the library's recorder is gone; the launch
//  clears a refused chord before it decides the double tap, and stores,
//  configures and says the tap the rule decided, without touching the spark;
//  the clear removes what it reports; the tap's choice re-points the live
//  monitor; `install` clears nothing; the menu's
//  cleared-shortcut fact has one writer; the window's events and General's
//  rows go to `GeneralState`; the practice watches what the real tap
//  watches; the capture shortcut is judged by `ShortcutRules`.
//
//  Comment lines are skipped (`codeLines`). A rule's inputs are read whole —
//  a call or an `if` wrapped over several lines as one squeezed statement
//  (`statement(_:in:ends:)`) — because a check of the names alone stays green
//  when an argument is swapped for a constant (the adversarial review of
//  lane G found seven such mutations at the launch alone).

import Foundation
import Testing

/// The repository root, from this file's own path:
/// `Packages/GlintUI/Tests/GlintUITests/RecorderGrepTests.swift`.
private let checkout = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

private let recorderFile = "App/Companion/ShortcutRecorder.swift"
private let practiceFile = "App/Companion/TapPractice.swift"
private let settingsFile = "App/Companion/ShortcutSettings.swift"
private let hotkeyFile = "App/Hotkey.swift"
private let realTapFile = "Packages/GlintAccess/Sources/GlintAccess/ModifierTap.swift"

/// The code lines of a file this test names, which must have been read.
private func code(_ path: String) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: checkout.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 10, "\(path) was not read: \(lines.count) code lines")
    return lines
}

/// Every Swift file of App and of each package's sources, as
/// repository-relative paths with their code lines.
private func productFiles() -> [(path: String, lines: [String])] {
    let roots = ["App"] + ["GlintCore", "GlintAccess", "GlintEngines", "GlintUI"].map { "Packages/\($0)/Sources" }
    var files: [(String, [String])] = []
    for root in roots {
        let url = checkout.appendingPathComponent(root)
        guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
        for case let file as URL in walk where file.pathExtension == "swift" {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            files.append((String(file.standardizedFileURL.path.dropFirst(checkout.standardizedFileURL.path.count + 1)),
                          codeLines(of: text)))
        }
    }
    return files.sorted { $0.0 < $1.0 }
}

/// The paths among `productFiles()` with a code line containing `needle`.
private func files(containing needle: String) -> [String] {
    productFiles().filter { $0.lines.contains { $0.contains(needle) } }.map(\.path)
}

/// The body of `func name(` in `path` (`functionBody`), which must exist.
private func body(_ name: String, in path: String) throws -> [(line: String, depth: Int)] {
    let found = functionBody(name, in: try code(path))
    #expect(!found.isEmpty, "\(path) has no `func \(name)(`")
    return found
}

// MARK: - Reading a statement whole

/// Where a statement read by `statement(_:in:ends:)` ends.
private enum Ends {
    /// A call: when the first bracket it opens is closed — and on through a
    /// trailing closure that opens on the same line.
    case call
    /// An `if` or a `guard`: when a brace closes back to the statement's
    /// own level — however its condition is wrapped — and on through an
    /// `else` that follows on the same line.
    case block
}

/// `text` with each run of white space one space and none just inside a
/// bracket, so a call wrapped over several lines reads as it would on one.
private func squeezed(_ text: String) -> String {
    var squeezed = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    for (spaced, tight) in [("( ", "("), ("[ ", "["), (" )", ")"), (" ]", "]")] {
        squeezed = squeezed.replacingOccurrences(of: spaced, with: tight)
    }
    return squeezed.trimmingCharacters(in: .whitespaces)
}

/// The statement that starts at `start` on `lines[index]`, squeezed; nil
/// when its brackets never close.
private func read(from start: String.Index, line index: Int, in lines: [String], ends: Ends) -> String? {
    var text = ""
    var depth = 0
    var opened = false
    for offset in lines.indices where offset >= index {
        let characters = offset == index ? lines[index][start...] : Substring(lines[offset])
        var position = characters.startIndex
        while position < characters.endIndex {
            let character = characters[position]
            text.append(character)
            position = characters.index(after: position)
            switch character {
            case "(", "[", "{": depth += 1; opened = true
            case ")", "]", "}": depth -= 1
            default: continue
            }
            guard opened, depth == 0, ends == .call || character == "}" else { continue }
            let rest = characters[position...].trimmingCharacters(in: .whitespaces)
            if !rest.hasPrefix(ends == .call ? "{" : "else") { return squeezed(text) }
        }
        text.append(" ")
    }
    return nil
}

/// Every statement that starts where `opening` appears in `lines`, each read
/// whole and squeezed.
private func statements(_ opening: String, in lines: [String], ends: Ends) -> [String] {
    var found: [String] = []
    for index in lines.indices {
        var from = lines[index].startIndex
        while let range = lines[index].range(of: opening, range: from ..< lines[index].endIndex) {
            if let text = read(from: range.lowerBound, line: index, in: lines, ends: ends) { found.append(text) }
            from = range.upperBound
        }
    }
    return found
}

/// The first statement that starts where `opening` appears in `lines`.
private func statement(_ opening: String, in lines: [String], ends: Ends) -> String? {
    statements(opening, in: lines, ends: ends).first
}

/// The index of the first line of `lines` containing each of `needles`,
/// which must all be there, in this order, with no `case` of a `switch`
/// starting between the first and the last: one path through the code.
private func expectOnePath(_ needles: [String], in lines: [String], _ comment: String) throws {
    var indices: [Int] = []
    for needle in needles {
        indices.append(try #require(lines.firstIndex { $0.contains(needle) }, "\(comment): no \(needle)"))
    }
    #expect(indices == indices.sorted(), "\(comment): out of order")
    guard let first = indices.first, let last = indices.last, first < last else { return }
    let between = lines[(first + 1) ..< last]
    #expect(!between.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("case ") },
            "\(comment): another case starts between \(needles.first ?? "") and \(needles.last ?? "")")
}

// MARK: - The recorder

/// The hot keys go off, and a monitor that can swallow keys goes in, in one
/// file: Glint's recorder. TapPractice's monitors are the only other local
/// ones, and each hands every event back.
@Test func onlyTheRecorderTurnsTheHotKeysOffOrSwallowsKeys() throws {
    #expect(files(containing: "KeyboardShortcuts.isEnabled = false") == [recorderFile])
    #expect(Set(files(containing: "addLocalMonitorForEvents(")) == [practiceFile, recorderFile])

    let practice = statements("NSEvent.addLocalMonitorForEvents(", in: try code(practiceFile), ends: .call)
    #expect(practice.count == 2, "the practice's monitors were not read: \(practice)")
    for monitor in practice {
        #expect(monitor.hasSuffix("return event }") && !monitor.contains("return nil"),
                "a practice monitor keeps an event: \(monitor)")
    }
}

/// While it records, every key-down reaches the recorder and is swallowed
/// when `ShortcutCapture` consumes it: the monitor watches key-downs and
/// keeps what `handle` keeps, and `handle` keeps what the decision consumes —
/// so ⏎ never presses Continue and ⌘W never closes the window.
@Test func theRecorderSwallowsWhatTheCaptureConsumes() throws {
    let recorder = try code(recorderFile)
    let monitor = try #require(statement("NSEvent.addLocalMonitorForEvents(", in: recorder, ends: .call))
    #expect(monitor.hasPrefix("""
    NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseUp, .rightMouseUp]) {
    """), "the recorder's monitor does not watch what it must: \(monitor)")
    #expect(monitor.contains("let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }"),
            "the monitor does not ask handle: \(monitor)")
    #expect(monitor.hasSuffix("return consumed ? nil : event }"), "the monitor does not swallow what handle keeps")

    let handle = try body("handle", in: recorderFile)
    let lines = handle.map(\.line)
    #expect(statement("decision = capture.handle(.keyDown(", in: lines, ends: .call) == """
    decision = capture.handle(.keyDown(carbonKeyCode: Int(event.keyCode), modifiers: event.modifierFlags), now: .now)
    """)
    try expectOnePath(["apply(decision, event: event)", "return decision.consumesEvent"], in: lines,
                      "handle does not keep what the capture consumes")
    #expect(depth(of: "return decision.consumesEvent", in: handle) == 1)
}

/// A chord is stored only when the rules keep it — judged with what macOS
/// and Glint's other chord hold (D38) — and ⌫ clears one only when the ways
/// in allow it (D15). Nothing else in the recorder stores or clears.
@Test func theRecorderStoresOnlyWhatTheRulesKeep() throws {
    let recorder = try code(recorderFile)
    #expect(recorder.filter { $0.contains("KeyboardShortcuts.setShortcut(") }.count == 2,
            "the recorder stores or clears a chord somewhere else too")

    let apply = try body("apply", in: recorderFile).map(\.line)
    #expect(statement("let assessment = ShortcutRules.assess(", in: apply, ends: .call) == """
    let assessment = ShortcutRules.assess(shortcut.chordInput, as: recorder.role, \
    translate: KeyboardLayout.translate, isTakenBySystem: shortcut.isTakenBySystem, \
    otherGlintChord: KeyboardShortcuts.getShortcut(for: recorder.otherName)?.chordInput, \
    installedApps: recorder.installedApps())
    """)
    try expectOnePath(["case .chord:", "let assessment = ShortcutRules.assess(", "guard assessment.keeps else {",
                       "KeyboardShortcuts.setShortcut(shortcut, for: recorder.name)"],
                      in: apply, "a chord is stored without the rules' verdict")
    let refusal = try #require(statement("guard assessment.keeps else {", in: apply, ends: .block))
    #expect(refusal.hasSuffix("return }"), "a refused chord goes on to be stored: \(refusal)")

    try expectOnePath(["case .clear:", "guard recorder.mayClear() else {",
                       "KeyboardShortcuts.setShortcut(nil, for: recorder.name)"],
                      in: apply, "⌫ clears without asking the ways in")
    #expect(statement("guard recorder.mayClear() else {", in: apply, ends: .block)
        == "guard recorder.mayClear() else { commit(.clearRefused) return }")
}

/// One `endRecording()` gives the hot keys back and removes the monitor, and
/// every way out of a recording takes it: a commit, a cancel, losing first
/// responder, leaving the window.
@Test func everyWayOutEndsTheRecording() throws {
    let ending = try body("endRecording", in: recorderFile).map(\.line)
    #expect(ending.contains { $0.contains("KeyboardShortcuts.isEnabled = true") },
            "endRecording does not give the hot keys back")
    #expect(ending.contains { $0.contains("NSEvent.removeMonitor(") }, "endRecording does not remove the monitor")
    for exit in ["commit", "cancel", "resignFirstResponder", "viewWillMove"] {
        let exitBody = try body(exit, in: recorderFile)
        #expect(depth(of: "endRecording()", in: exitBody) == 1, "\(exit) does not end the recording in its own block")
    }
    // The monitor is never removed, nor the hot keys given back, anywhere
    // else — so the one way out is the way out.
    let recorder = try code(recorderFile)
    #expect(recorder.filter { $0.contains("removeMonitor(") }.count == 1)
    #expect(recorder.filter { $0.contains("KeyboardShortcuts.isEnabled = true") }.count == 1)
}

/// The recorder's safety steps that live outside its file: the window takes
/// first responder away from it — which ends a recording — when the window
/// resigns key, when it closes and when it is closed through `closeNow`,
/// each before the hot key is checked again; the check skips its probe only
/// while the window that holds the recorder is key; and `Try again` ends a
/// recording before it repairs. Without the first, recording went on with
/// every Carbon hot key off after the user clicked into another app; without
/// the second, a check could turn the hot keys back on under a recording,
/// so the chord being recorded fired Glint (the M6a review's finding 6).
@Test func theWindowEndsARecordingBeforeTheHotKeyIsChecked() throws {
    let window = "App/Onboarding/CompanionWindowController.swift"
    for (name, verify) in [
        ("windowDidResignKey", #"hotkey.verify(reason: "companion lost focus", after: .milliseconds(150))"#),
        ("windowWillClose", #"hotkey.verify(reason: "companion closed", after: .milliseconds(150))"#),
    ] {
        let found = try body(name, in: window)
        #expect(depth(of: "releaseRecorderFocus()", in: found) == 1,
                "\(name) does not end a recording in its own block")
        #expect(depth(of: verify, in: found) == 1, "\(name) does not check the hot key again: \(found.map(\.line))")
        try expectOnePath(["releaseRecorderFocus()", verify], in: found.map(\.line),
                          "\(name) checks the hot key before it ends a recording")
    }
    let closeNow = try body("closeNow", in: window)
    #expect(depth(of: "releaseRecorderFocus()", in: closeNow) == 1)
    try expectOnePath(["releaseRecorderFocus()", "window?.close()"], in: closeNow.map(\.line),
                      "closeNow closes before it ends a recording")
    #expect(try body("releaseRecorderFocus", in: window).map { $0.line.trimmingCharacters(in: .whitespaces) } == [
        "func releaseRecorderFocus() {", "window?.makeFirstResponder(nil)", "}",
    ], "releaseRecorderFocus does not take first responder away")
    #expect(try code(window).contains {
        $0.trimmingCharacters(in: .whitespaces) == "var isRecorderWindowKey: Bool { window?.isKeyWindow ?? false }"
    }, "the recorder's window being key is not what the check asks")

    let delegate = "App/AppDelegate.swift"
    let launch = try body("applicationDidFinishLaunching", in: delegate)
    #expect(depth(of: "hotkey.recorderMayBeActive = { [weak self] in self?.companion.isRecorderWindowKey ?? false }",
                  in: launch) == 1, "the hot key's check is not told when a recorder may be recording")
    #expect(try code(delegate).contains {
        $0.trimmingCharacters(in: .whitespaces)
            == "releaseRecorderFocus: { [weak self] in self?.companion.releaseRecorderFocus() },"
    }, "the sections' releaseRecorderFocus is not the window's")

    let retry = try body("retryShortcutRegistration", in: settingsFile)
    try expectOnePath(["services.releaseRecorderFocus()", "services.hotkey.retryRegistration()"],
                      in: retry.map(\.line), "Try again repairs before it ends a recording")
    #expect(depth(of: "services.releaseRecorderFocus()", in: retry) == 1)
}

/// A chord just recorded is checked at once, past the recorder's skip: the
/// recording has provably ended — `commit` gave the hot keys back before it
/// told the section — but the window is still key, so the ordinary check
/// skipped its probe and General went on saying `Glint isn't receiving this
/// shortcut` under the chord Carbon now holds, with the menu's dot, until
/// the window lost focus (the M6a review's finding 9). The skip is
/// `HotkeyCheck.skip` [Access]; `performVerification` asks it with the live
/// facts, and only the recorder's own `.stored` says the recording ended.
@Test func aRecordedChordIsCheckedAtOnce() throws {
    let recorded = try body("invokeRecorded", in: settingsFile).map(\.line)
    let stored = try #require(recorded.firstIndex { $0.contains("case let .stored(assessment):") })
    let next = recorded[(stored + 1)...].firstIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix("case ") }
        ?? recorded.endIndex
    let storedLines = recorded[(stored + 1) ..< next].map { $0.trimmingCharacters(in: .whitespaces) }
    #expect(storedLines.contains(#"services.hotkey.verify(reason: "shortcut recorded", recordingEnded: true)"#),
            "a recorded chord is not checked past the recorder's skip: \(storedLines)")
    let ended = productFiles().flatMap { file in
        file.lines.filter { $0.contains("recordingEnded: true") }
            .map { "\(file.path): \($0.trimmingCharacters(in: .whitespaces))" }
    }
    #expect(ended == [#"\#(settingsFile): services.hotkey.verify(reason: "shortcut recorded", recordingEnded: true)"#],
            "something but a stored recording says the recording ended: \(ended)")

    let verify = try body("verify", in: hotkeyFile)
    let declaration = "func verify(reason: String, after delay: Duration? = nil, recordingEnded: Bool = false)"
    #expect(verify.first?.line.contains(declaration) == true,
            "verify does not take recordingEnded: \(verify.first?.line ?? "")")
    let performs = verify.filter { $0.line.contains("performVerification(") }
    #expect(performs.count == 2 && performs.allSatisfy {
        $0.line.contains("performVerification(reason: reason, recordingEnded: recordingEnded)")
    }, "verify drops recordingEnded on a path: \(performs.map(\.line))")

    let perform = try body("performVerification", in: hotkeyFile)
    let skip = try #require(statement("if let skip = HotkeyCheck.skip(", in: perform.map(\.line), ends: .call),
                            "performVerification does not ask HotkeyCheck whether to skip")
    #expect(skip == """
    if let skip = HotkeyCheck.skip(menuIsTracking: menuIsTracking, recorderMayBeActive: recorderMayBeActive(), \
    recordingEnded: recordingEnded)
    """)
    #expect(depth(of: "if let skip = HotkeyCheck.skip(", in: perform) == 1)
    #expect(!perform.contains { $0.line.contains("if menuIsTracking || recorderMayBeActive()") },
            "performVerification skips past HotkeyCheck")
}

/// The double tap's choice reaches the live monitor: `configureDoubleTap`
/// re-points the monitor's detector at the chosen modifier in its own block,
/// before `refreshTap` starts or stops it — and `refreshTap` starts it only
/// when the tap is wanted and trusted. Without the re-point, picking ⌥, ⌘ or
/// ⇧ changed the picker, the stored setting and the log, and the monitor
/// went on watching ⌃ (the M6a review's finding 5; `TapReconfigureTests`
/// holds what `reconfigure` does).
@Test func configureDoubleTapRepointsTheMonitor() throws {
    let configure = try body("configureDoubleTap", in: hotkeyFile)
    let lines = configure.map(\.line)
    #expect(statement("if let modifier {", in: lines, ends: .block)
        == "if let modifier { tap.reconfigure(ModifierTapDetector.Configuration(modifier: modifier.flags)) }",
        "the monitor is not re-pointed at the chosen modifier")
    for needed in ["doubleTapModifier = modifier", "tapEnabled = modifier != nil", "if let modifier {"] {
        #expect(depth(of: needed, in: configure) == 1, "configureDoubleTap does not `\(needed)` in its own block")
    }
    try expectOnePath(["tapEnabled = modifier != nil", "tap.reconfigure(", "refreshTap("], in: lines,
                      "the monitor is started or stopped before it is re-pointed")
    #expect(depth(of: "refreshTap(", in: configure) == 1)

    let refresh = try body("refreshTap", in: hotkeyFile)
    #expect(depth(of: "let wanted: TapHealth = !tapEnabled ? .off : (isTrusted ? .listening : .needsAccessibility)",
                  in: refresh) == 1, "the tap's wanted state is not the setting and the grant")
    #expect(statement("if wanted == .listening {", in: refresh.map(\.line), ends: .block)
        == "if wanted == .listening { tap.start() } else { tap.stop() }",
        "the monitor is not started and stopped with the wanted state")
    #expect(depth(of: "tap.onDoubleTap = onPress", in: try body("install", in: hotkeyFile)) == 1,
            "a double tap opens nothing")
}

/// The library's recorder — a system search field that cannot record a
/// double tap — is used nowhere (D14).
@Test func theLibrarysRecorderIsGone() {
    #expect(files(containing: "KeyboardShortcuts.Recorder(").isEmpty)
    #expect(files(containing: "shortcutValidation(").isEmpty)
}

// MARK: - The ways in (D15)

/// Every change of the user's to the ways in — the double tap's picker, the
/// spark's toggle, ⌫ on the invoke chord — asks `InvocationRules` what it
/// would leave, from what is in force, and makes the change only when the
/// answer keeps it.
@Test func theWaysInAreAskedBeforeEveryChangeToThem() throws {
    let changes: [(function: String, verdict: String, changes: [String])] = [
        ("chooseDoubleTap",
         """
         let verdict = InvocationRules.mayChange(to: waysIn(doubleTap: modifier, chord: chord, \
         sparkOn: !services.model.sparkPaused))
         """,
         ["services.preferences.chooseDoubleTap(modifier, chord: chord)",
          "services.hotkey.configureDoubleTap(modifier)"]),
        ("setSparkShown",
         """
         let verdict = InvocationRules.mayChange(to: waysIn(doubleTap: services.hotkey.doubleTapModifier, \
         chord: services.hotkey.invokeChordState, sparkOn: shown))
         """,
         ["services.setSparkPaused(!shown)"]),
    ]
    for (function, verdict, made) in changes {
        let found = try body(function, in: settingsFile)
        let lines = found.map(\.line)
        #expect(statement("let verdict = InvocationRules.mayChange(", in: lines, ends: .call) == verdict,
                "\(function) asks about something other than the change")
        #expect(depth(of: "guard verdict.keeps else {", in: found) == 1, "\(function) does not stop at a refusal")
        #expect(statement("guard verdict.keeps else {", in: lines, ends: .block)
            == "guard verdict.keeps else { state.waysIn = verdict return }")
        for change in made {
            try expectOnePath(["guard verdict.keeps else {", change], in: lines, "\(function) changes before it asks")
            #expect(depth(of: change, in: found) == 1, "\(function) makes \(change) inside another block")
        }
    }

    let clear = try body("mayClearInvokeChord", in: settingsFile).map(\.line)
    #expect(statement("let verdict = InvocationRules.mayChange(", in: clear, ends: .call) == """
    let verdict = InvocationRules.mayChange(to: waysIn(doubleTap: services.hotkey.doubleTapModifier, \
    chord: .none, sparkOn: !services.model.sparkPaused))
    """)
    #expect(clear.contains { $0.contains("return verdict.keeps") })

    // The tap's choice is judged with the chord as Glint has seen it — one
    // no press of which has arrived is no way in (decision 280) — and stored
    // with that same chord's mark.
    let choose = try body("chooseDoubleTap", in: settingsFile)
    #expect(depth(of: "let chord = services.hotkey.invokeChordState", in: choose) == 1)
    try expectOnePath(["let chord = services.hotkey.invokeChordState", "let verdict = InvocationRules.mayChange("],
                      in: choose.map(\.line), "the tap is judged before the chord is read")

    let settings = try code(settingsFile)
    #expect(settings.contains { $0.contains("mayClear: { [weak self] in self?.mayClearInvokeChord() ?? false }") },
            "the invoke recorder's ⌫ does not ask the ways in")
    #expect(!settings.contains { $0.contains("hasInvokeChord") }, "a chord never received counts as a way in again")
    #expect(settings.contains {
        $0.contains("InvocationRules.WaysIn(doubleTap: doubleTap, chord: chord, sparkOn: sparkOn)")
    })
    // A chord counts once a press of it has reached Glint — the store's
    // answer — and never by macOS's list, which macOS 27.2.1 showed says
    // nothing about who gets the press (decision 280).
    let hotkey = try code(hotkeyFile)
    #expect(statement("var invokeChordState: InvokeChordState {", in: hotkey, ends: .block) == """
    var invokeChordState: InvokeChordState { let shortcut = shortcut \
    return InvokeChordState(stored: shortcut != nil, \
    seenWorking: shortcut.map { chordSeenWorking($0.seenWorkingID) } ?? false) }
    """, "the chord's state is not whether a press of it has arrived")
    let launch = try body("launch", in: settingsFile).map(\.line)
    #expect(statement("services.hotkey.chordSeenWorking = {", in: launch, ends: .call) == """
    services.hotkey.chordSeenWorking = { [preferences = services.preferences] id in \
    preferences.isChordSeenWorking(id) }
    """, "the hot key asks something other than the store whether a chord has worked")
}

// MARK: - The launch (D41, decisions 252 and 255)

/// `ShortcutSettings.launch`, in its own block and in this order: hand the
/// hot key the store's answer and the press's report, the one-time move to
/// ⌃Space, then clear a refused chord, decide what comes back from what the
/// clear did and what is left, run the stand-in step over it with the chord as
/// Glint has seen it (decision 280), store what changed, configure the tap,
/// then say a cleared chord by the way in that works now. Without the
/// configuration the setting resets at every launch (M5's in-memory tap);
/// configured first, the clear could leave no way in; the move after the
/// clear would store ⌃Space where nothing judged it; a tap restored but not
/// stored is gone at the next launch, with nothing left to clear; without the
/// step the owner's Mac — ⌃Space stored, the tap off — keeps no keyboard way
/// in wherever macOS takes ⌃Space. It never writes the spark's on/off, which
/// AppDelegate restores after the observer starts.
@Test func theLaunchMovesThenClearsThenDecidesThenConfiguresTheTap() throws {
    let launch = try body("launch", in: settingsFile)
    let lines = launch.map(\.line)
    let steps = [
        "services.hotkey.chordSeenWorking = {",
        "services.hotkey.chordReceived = { [weak self] in self?.chordReceived() }",
        "let controlSpaceID = KeyboardShortcuts.Shortcut.controlSpace.seenWorkingID",
        "let moved = services.preferences.migrateInvokeDefaultOnce(",
        "let cleared = services.hotkey.clearRefusedStoredChords()",
        "let stored = services.preferences.standInTapState",
        "let restore = InvocationRules.restoreAfterLaunchClear(",
        "switch restore {",
        "let chord = services.hotkey.invokeChordState",
        "standIn = StandInTap.step(chord: chord, standIn)",
        "if standIn != stored {",
        "let tap = standIn.doubleTap",
        "services.hotkey.configureDoubleTap(tap)",
        "if let invoke = cleared.invoke {",
        "if let capture = cleared.capture {",
    ]
    var last = -1
    for step in steps {
        let index = try #require(lines.firstIndex { $0.contains(step) }, "launch() has no \(step)")
        #expect(depth(of: step, in: launch) == 1, "\(step) is not in launch()'s own block")
        #expect(index > last, "\(step) runs out of order")
        last = index
    }

    #expect(statement("services.preferences.migrateInvokeDefaultOnce(", in: lines, ends: .call) == """
    services.preferences.migrateInvokeDefaultOnce(\
    invokeChordStored: KeyboardShortcuts.getShortcut(for: .invokeGlint) != nil, \
    defaultChordID: controlSpaceID, \
    storeDefaultChord: { [hotkey = services.hotkey] in hotkey.storeDefaultChord() })
    """)
    #expect(statement("InvocationRules.restoreAfterLaunchClear(", in: lines, ends: .call) == """
    InvocationRules.restoreAfterLaunchClear(storedTap: stored.doubleTap, clearedInvokeChord: cleared.invoke?.input, \
    invokeChordRemains: KeyboardShortcuts.getShortcut(for: .invokeGlint) != nil, \
    controlSpaceRefused: ShortcutRules.clearedAtLaunch(ControlSpace.chord, as: .invoke, \
    translate: KeyboardLayout.translate) != nil, \
    controlSpaceSeenWorking: services.preferences.isChordSeenWorking(controlSpaceID))
    """)
    let decide = try #require(statement("switch restore {", in: lines, ends: .block))
    #expect(decide.contains("case .controlSpace where services.hotkey.storeDefaultChord(): break"),
            "⌃Space is not stored when it comes back: \(decide)")
    #expect(decide.contains("""
    case .controlSpaceWithStandIn where services.hotkey.storeDefaultChord(): \
    standIn = StandInTap.State(doubleTap: InvocationRules.fallbackDoubleTap, mark: .glint)
    """), "an unproven ⌃Space comes back with no way in, or with a tap Glint never takes back: \(decide)")
    #expect(decide.contains("""
    case .controlSpace, .controlSpaceWithStandIn: standIn.doubleTap = InvocationRules.fallbackDoubleTap
    """), "a ⌃Space that could not be stored leaves no way in: \(decide)")
    #expect(decide.contains("case let .doubleTap(modifier): standIn.doubleTap = modifier"),
            "the restored tap is dropped: \(decide)")
    let stores = try #require(statement("if standIn != stored {", in: lines, ends: .block))
    #expect(stores.contains("services.preferences.storeStandInTap(standIn)"), "a restored tap is not stored: \(stores)")
    let invoke = try #require(statement("if let invoke = cleared.invoke {", in: lines, ends: .block))
    #expect(invoke.contains("""
    let wayIn = KeyboardAccess.wayInNow(chord: services.hotkey.shortcut?.label, \
    chordWorking: chord == .working, doubleTap: tap)
    """), "the way in named is not the one that works now: \(invoke)")
    #expect(invoke.contains("services.model.clearedShortcutWayIn = wayIn"), "the menu is not told: \(invoke)")
    #expect(invoke.contains("""
    state.cleared.append(ClearedShortcut(role: .invoke, chord: invoke.label, reason: invoke.reason, \
    restored: restore == nil ? nil : wayIn))
    """), "General is not told what was cleared and what came back: \(invoke)")
    let capture = try #require(statement("if let capture = cleared.capture {", in: lines, ends: .block))
    #expect(capture.contains("""
    state.cleared.append(ClearedShortcut(role: .capture, chord: capture.label, reason: capture.reason, \
    restored: nil))
    """), "General is not told the capture chord was cleared: \(capture)")

    #expect(lines.filter { $0.contains("setDoubleTap(") || $0.contains("storeStandInTap(") }.count == 1,
            "launch() stores the tap twice")
    #expect(lines.filter { $0.contains("configureDoubleTap(") }.count == 1, "launch() configures the tap twice")
    #expect(!lines.contains { $0.contains("setSparkPaused") }, "launch() writes the spark's on/off")
}

/// ⌃Space is written by the move and the clear's repair alone, both through
/// `storeDefaultChord`, which says whether KeyboardShortcuts holds it — so
/// the move never turns ⇧ off over a chord that was not stored.
@Test func onlyTheMoveAndTheRepairStoreControlSpace() throws {
    let writers = productFiles().filter { file in
        file.path.hasPrefix("App/") && file.lines.contains { $0.contains("setShortcut(.controlSpace") }
    }.map(\.path)
    #expect(writers == [hotkeyFile])
    let store = try body("storeDefaultChord", in: hotkeyFile).map(\.line)
    #expect(store.contains { $0.contains("KeyboardShortcuts.setShortcut(.controlSpace, for: .invokeGlint)") })
    #expect(store.contains {
        $0.contains("let stored = KeyboardShortcuts.getShortcut(for: .invokeGlint) == .controlSpace")
    }, "storeDefaultChord does not check what it stored")
    func calls(_ line: String) -> Bool {
        line.contains("storeDefaultChord()") && !line.contains("func storeDefaultChord()")
    }
    let callers = productFiles().filter { file in file.path.hasPrefix("App/") && file.lines.contains(where: calls) }
        .map(\.path)
    #expect(callers == [settingsFile])
    // The move's closure, and the clear's restore — free or held by macOS.
    #expect(try code(settingsFile).filter(calls).count == 3,
            "⌃Space is stored somewhere besides the move and the repair")
}

/// The chord's press asks the step's practice first, and the practice's rule
/// is `GeneralState.practiceTakesChordPress` (decision 256): ⌃Space pressed
/// on Shortcut & spark ticks there, and opens Glint everywhere else.
@Test func theChordAsksThePracticeBeforeOpening() throws {
    let install = try body("install", in: hotkeyFile).map(\.line)
    let handler = try #require(statement("KeyboardShortcuts.onKeyDown(for: .invokeGlint) {", in: install,
                                         ends: .block))
    let asked = try #require(handler.range(of: "if self?.practiceTakesChordPress() == true {"),
                             "the press does not ask the practice: \(handler)")
    let opened = try #require(handler.range(of: "onPress()"), "the press opens nothing: \(handler)")
    #expect(asked.upperBound <= opened.lowerBound, "the press opens Glint before asking the practice")
    #expect(handler.contains("return } onPress()"), "a practice press goes on to open Glint: \(handler)")

    let launch = try body("launch", in: settingsFile).map(\.line)
    #expect(launch.contains {
        $0.contains("services.hotkey.practiceTakesChordPress = { [weak self] in self?.chordPracticed() ?? false }")
    })
    let practised = try body("chordPracticed", in: settingsFile).map(\.line)
    #expect(statement("guard GeneralState.practiceTakesChordPress(", in: practised, ends: .block) == """
    guard GeneralState.practiceTakesChordPress(stepOnScreen: route == .onboarding(.hotkey), \
    companionIsFront: services.companionIsFront()) else { return false }
    """)
    #expect(practised.contains { $0.contains("state.practiceDone = true") })
}

/// A chord the launch reports as cleared is cleared: each stored chord is
/// asked of the rules, and one they refuse is removed before it is reported
/// (D41). A report without the removal would leave the chord to `install`.
@Test func theLaunchClearRemovesWhatItReports() throws {
    let both = try body("clearRefusedStoredChords", in: hotkeyFile).map(\.line)
    #expect(both.contains { $0.contains("cleared.invoke = clearIfRefused(.invokeGlint,") })
    #expect(both.contains { $0.contains("cleared.capture = clearIfRefused(.captureScreenshot,") })

    let one = try body("clearIfRefused", in: hotkeyFile)
    let lines = one.map(\.line)
    #expect(statement("guard let shortcut = ", in: lines, ends: .block) == """
    guard let shortcut = KeyboardShortcuts.getShortcut(for: name), \
    let reason = ShortcutRules.clearedAtLaunch(shortcut.chordInput, as: chord, \
    translate: KeyboardLayout.translate) \
    else { return nil }
    """)
    #expect(both.contains { $0.contains("cleared.invoke = clearIfRefused(.invokeGlint, as: .invoke)") },
            "the invoke chord is judged as another chord")
    #expect(both.contains { $0.contains("cleared.capture = clearIfRefused(.captureScreenshot, as: .capture)") },
            "the capture chord is judged as the invoke chord, and would keep ⌃Space's exception")
    try expectOnePath(["guard let shortcut = ", "KeyboardShortcuts.setShortcut(nil, for: name)",
                       "return ClearedChords.Chord(input: shortcut.chordInput, label: label, reason: reason)"],
                      in: lines, "a chord is reported cleared and left stored")
    #expect(depth(of: "KeyboardShortcuts.setShortcut(nil, for: name)", in: one) == 1)
}

/// The window's events reach General's state: being shown takes the menu's
/// headline away and marks the cleared chords seen, a close takes what the
/// window said — through `GeneralState`, whose rule is tested (D41) — and
/// leaving the step removes the practice's monitors.
@Test func theWindowsEventsReachTheGeneralState() throws {
    let route = try body("routeDidChange", in: settingsFile)
    let lines = route.map(\.line)
    let shownTest = "if route == .settings(.general) || route == .onboarding(.hotkey) {"
    #expect(depth(of: shownTest, in: route) == 1)
    let shown = try #require(statement(shownTest, in: lines, ends: .block), "routeDidChange asks nothing of the route")
    #expect(shown.contains("services.model.clearedShortcutWayIn = nil"), "the menu's headline outlives General: \(shown)")
    #expect(shown.contains("state.shortcutViewShown()"), "General's being shown does not reach the state: \(shown)")

    #expect(depth(of: "if route == nil {", in: route) == 1)
    let closed = try #require(statement("if route == nil {", in: lines, ends: .block), "the close is not asked")
    #expect(closed.contains("state.windowClosed()"), "the window's close does not reach the state: \(closed)")

    #expect(depth(of: "restartPractice()", in: route) == 1, "a route change leaves the practice as it was")
    let restart = try body("restartPractice", in: settingsFile).map(\.line)
    #expect(statement("guard route == .onboarding(.hotkey) else {", in: restart, ends: .block)
        == "guard route == .onboarding(.hotkey) else { practice.stop() return }",
        "leaving the step does not remove the practice's monitors")
    // What is practised is `GeneralState.lesson` (decision 280): the chord
    // until the user keeps macOS's shortcut, never a tap before the grant.
    try expectOnePath(["let lesson = state.lesson", "practisedLesson = lesson", "if case let .doubleTap(tap) = lesson {"],
                      in: restart, "the practice is started for something other than the lesson")
    let tapPractice = try #require(statement("if case let .doubleTap(tap) = lesson {", in: restart, ends: .block),
                                   "the tap is practised whatever the step teaches")
    #expect(tapPractice == "if case let .doubleTap(tap) = lesson { practice.start(tap) } else { practice.stop() }",
            "the step practises something it does not teach: \(tapPractice)")
    let follow = try body("practiceFollowsTheLesson", in: settingsFile).map(\.line)
    #expect(statement("guard route == .onboarding(.hotkey), state.lesson != practisedLesson else {", in: follow,
                      ends: .block) != nil, "a new lesson is not practised afresh")
    #expect(follow.contains { $0.contains("restartPractice()") })

    let settings = try code(settingsFile)
    for call in ["state.shortcutViewShown()", "state.windowClosed()"] {
        #expect(settings.filter { $0.contains(call) }.count == 1, "\(call) is called somewhere else too")
    }
    #expect(!lines.contains { $0.contains("state.cleared = ") }, "routeDidChange clears the chords itself")
}

/// What General's rows say about the ways in and about a chord Carbon does
/// not hold is `GeneralState`'s to decide (`GeneralStateTests`):
/// `refreshShortcuts` hands it what is in force and decides nothing.
@Test func theRefreshHandsTheRowsToTheState() throws {
    let refresh = try body("refreshShortcuts", in: settingsFile)
    let lines = refresh.map(\.line)
    #expect(depth(of: "state.updateRegistration(notReceived: hotkey.health == .notRegistered)", in: refresh) == 1,
            "the fault row is not handed Carbon's answer")
    #expect(depth(of: "state.updateWaysIn(", in: refresh) == 1)
    #expect(statement("state.updateWaysIn(", in: lines, ends: .call) == """
    state.updateWaysIn(InvocationRules.mayChange(to: waysIn(doubleTap: hotkey.doubleTapModifier, \
    chord: chord, sparkOn: !model.sparkPaused)))
    """)
    #expect(depth(of: "let chord = hotkey.invokeChordState", in: refresh) == 1,
            "the rows are judged from a chord state that is not whether a press arrived")
    #expect(!lines.contains { $0.contains("state.waysIn") }, "refreshShortcuts decides the ways-in row itself")
    #expect(!(try code(settingsFile)).contains { $0.contains("registrationRetried") }, "App keeps Try again's state")
}

/// `install` registers what is left and clears nothing: the clear is the
/// launch's, before it.
@Test func installClearsNothing() throws {
    let install = try body("install", in: hotkeyFile)
    #expect(install.contains { $0.line.contains("KeyboardShortcuts.onKeyDown(for: .invokeGlint)") },
            "the wrong install was read")
    #expect(!install.contains { $0.line.contains("clearRefusedStoredChords(") })
    #expect(!install.contains { $0.line.contains("clearDestructiveStoredShortcut") })
    #expect(!install.contains { $0.line.contains("setShortcut(nil") })
}

/// The menu's "Glint cleared your keyboard shortcut" fact has one writer in
/// App, as the spark's setting does: General, which sets it at launch and
/// clears it when it is shown. (GlintUI's `MenuBarAttention.Facts` only
/// carries it.)
@Test func oneWriterOfTheClearedShortcutFact() throws {
    let assignment = try Regex(#"clearedShortcutWayIn\s*=(?!=)"#)
    let writers = productFiles().filter { file in
        file.path.hasPrefix("App/") && file.lines.contains { $0.contains(assignment) }
    }.map(\.path)
    #expect(writers == [settingsFile])
    let settings = try code(settingsFile)
    #expect(settings.filter { $0.contains(assignment) }.count == 3,
            "set at launch, renamed to the way in that works now, cleared when shown")
    // Renamed only while it stands, and only to a way in: a refresh never
    // raises the dot itself, and names ⌃Space only once a press of it has
    // arrived (decision 280).
    let refresh = try body("refreshShortcuts", in: settingsFile).map(\.line)
    #expect(statement("if model.clearedShortcutWayIn != nil,", in: refresh, ends: .block) == """
    if model.clearedShortcutWayIn != nil, let wayIn, wayIn != model.clearedShortcutWayIn { \
    model.clearedShortcutWayIn = wayIn }
    """)
    #expect(statement("let wayIn = KeyboardAccess.wayInNow(", in: refresh, ends: .call) == """
    let wayIn = KeyboardAccess.wayInNow(chord: invoke?.label, chordWorking: chord == .working, \
    doubleTap: hotkey.doubleTapModifier)
    """)
}

// MARK: - A chord counts once a press has arrived (decision 280)

/// The only evidence that a chord works is a press of it reaching Glint —
/// with the same macOS setting, macOS 15.7 took ⌃Space and macOS 27.2.1 let
/// it through, and `isTakenBySystem` said "taken" on both. So the hot key's
/// own handler reports every press first, before the practice and the
/// invocation; the report is remembered, in one place, before the stand-in
/// is judged again; and nothing else writes it.
@Test func onlyAPressReachingGlintProvesTheChord() throws {
    let install = try body("install", in: hotkeyFile).map(\.line)
    let handler = try #require(statement("KeyboardShortcuts.onKeyDown(for: .invokeGlint) {", in: install,
                                         ends: .block))
    #expect(handler.hasPrefix("KeyboardShortcuts.onKeyDown(for: .invokeGlint) { [weak self] in self?.chordReceived() "),
            "the press is not reported first: \(handler)")
    #expect(handler.components(separatedBy: "chordReceived()").count == 2, "the press is reported twice: \(handler)")

    let received = try body("chordReceived", in: settingsFile)
    let lines = received.map(\.line)
    try expectOnePath(["guard let shortcut = services.hotkey.shortcut else { return }",
                       "let id = shortcut.seenWorkingID",
                       "guard !services.preferences.isChordSeenWorking(id) else { return }",
                       "services.preferences.recordChordSeenWorking(id)",
                       "repairStandInTap()",
                       "refreshShortcuts()"],
                      in: lines, "a press is remembered, or the stand-in judged, out of order")
    for call in ["services.preferences.recordChordSeenWorking(id)", "repairStandInTap()"] {
        #expect(depth(of: call, in: received) == 1, "\(call) is not in chordReceived's own block")
    }
    // One writer of the record, and one caller of the report: the handler.
    #expect(files(containing: "recordChordSeenWorking(").filter { $0.hasPrefix("App/") } == [settingsFile])
    #expect(try code(settingsFile).filter { $0.contains("recordChordSeenWorking(") }.count == 1)
    let reporters = productFiles().filter { file in
        file.path.hasPrefix("App/") && file.lines.contains { $0.contains("chordReceived()") && !$0.contains("func ") }
    }.map(\.path)
    #expect(reporters == [settingsFile, hotkeyFile].sorted(), "something else reports a press: \(reporters)")
    #expect(try code(settingsFile).filter { $0.contains("chordReceived()") && !$0.contains("func ") }
        == ["        services.hotkey.chordReceived = { [weak self] in self?.chordReceived() }"])
    // macOS's list never decides whether the chord counts.
    for file in [settingsFile, hotkeyFile] {
        #expect(!(try code(file)).contains { $0.contains("InvokeChordState(") && $0.contains("isTakenBySystem") },
                "\(file) counts a chord by macOS's list")
    }
}

/// Every change the hot key reports judges the stand-in first, from the
/// chord as Glint has seen it, and configures the live tap only after the
/// store has it — so the check that raises re-reads the new state.
@Test func everyHotkeyChangeJudgesTheStandInFirst() throws {
    let change = try body("hotkeyDidChange", in: settingsFile).map(\.line)
    try expectOnePath(["repairStandInTap()", "refreshShortcuts()"], in: change,
                      "the rows are drawn before the stand-in is judged")
    let repair = try body("repairStandInTap", in: settingsFile)
    try expectOnePath(["let chord = services.hotkey.invokeChordState",
                       "guard let repaired = services.preferences.applyStandInTap(chord: chord) else { return }",
                       "services.hotkey.configureDoubleTap(repaired.doubleTap)"],
                      in: repair.map(\.line), "the stand-in is configured before it is stored")
    #expect(depth(of: "services.hotkey.configureDoubleTap(repaired.doubleTap)", in: repair) == 1)

    // The user's own tap is stored with its mark before the live tap raises
    // a check, so the stand-in never takes it back.
    let choose = try body("chooseDoubleTap", in: settingsFile).map(\.line)
    try expectOnePath(["services.preferences.chooseDoubleTap(modifier, chord: chord)",
                       "services.hotkey.configureDoubleTap(modifier)"],
                      in: choose, "the user's tap is configured before its mark is stored")
    #expect(!choose.contains { $0.contains("setDoubleTap(") }, "the user's tap is stored without its mark")

    // The no: kept for good, stored before it is configured.
    let keep = try body("keepMacOSShortcut", in: settingsFile).map(\.line)
    try expectOnePath(["let kept = services.preferences.keepMacOSShortcut()",
                       "services.hotkey.configureDoubleTap(kept.doubleTap)", "refreshShortcuts()"],
                      in: keep, "the no is not kept, or not configured")
}

/// The offer to free ⌃Space follows macOS's list, a press and the user's no
/// — and nothing else — and the step's re-check runs only while the step is
/// on screen and an offer could be made, waiting `askDelay` before the step
/// shows it.
@Test func theOfferAndTheRecheckFollowTheirRules() throws {
    let refresh = try body("refreshShortcuts", in: settingsFile).map(\.line)
    #expect(statement("state.updateControlSpaceAsk(", in: refresh, ends: .call) == """
    state.updateControlSpaceAsk(\
    controlSpace: invoke.map { ControlSpace.isExempt($0.chordInput, as: .invoke) } ?? false, \
    heldByMacOS: hotkey.chordHeldBySystem, seenWorking: chord == .working, declined: mark == .declined)
    """)
    #expect(refresh.contains { $0.contains("let mark = services.preferences.standInTapMark") })
    #expect(refresh.contains { $0.contains("state.tapIsStandIn = mark == .glint") })
    #expect(refresh.contains { $0.contains("state.keepsMacOSShortcut = mark == .declined") })
    for call in ["practiceFollowsTheLesson()", "updateRecheck()"] {
        #expect(refresh.last { $0.trimmingCharacters(in: .whitespaces).hasPrefix("func ") == false
            && $0.contains(call) } != nil, "refreshShortcuts does not \(call)")
    }

    let recheck = try body("updateRecheck", in: settingsFile)
    let lines = recheck.map(\.line)
    #expect(statement("guard route == .onboarding(.hotkey), state.controlSpaceAsk != nil else {", in: lines,
                      ends: .block) == """
    guard route == .onboarding(.hotkey), state.controlSpaceAsk != nil else { \
    recheck?.cancel() recheck = nil return }
    """, "the re-check runs away from the step, or with no offer to make")
    try expectOnePath(["try? await Task.sleep(for: Self.recheckInterval)",
                       "guard services.model.isCompanionWindowOnScreen else { continue }",
                       "waited += Self.recheckInterval",
                       "if waited >= GeneralState.askDelay, !state.stepWaitedForPress { state.stepWaitedForPress = true }",
                       "services.hotkey.recheckHeldBySystem(reason: \"Shortcut & spark's re-check\")"],
                      in: lines, "the re-check reads macOS's list, or counts the wait, off screen")
    // The only timer in the section, and it is this one.
    #expect(try code(settingsFile).filter { $0.contains("Task.sleep") }.count == 1)
    let route = try body("routeDidChange", in: settingsFile)
    #expect(depth(of: "updateRecheck()", in: route) == 1, "leaving the step leaves the re-check running")

    // macOS's list re-checked alone, and the full check only on a change.
    let light = try body("recheckHeldBySystem", in: hotkeyFile).map(\.line)
    #expect(statement("guard (shortcut?.isTakenBySystem ?? false) != chordHeldBySystem else {", in: light,
                      ends: .block) == "guard (shortcut?.isTakenBySystem ?? false) != chordHeldBySystem else { return }")
    #expect(light.contains { $0.contains("verify(reason: reason)") })
}

/// The hot key is registered again once macOS's list lets go of the chord
/// (decision 281) — never while a recorder may be recording, so after the
/// skip, and before the probe that judges it; the list is read whatever
/// Carbon says, and its change is a change.
@Test func theHotKeyIsRegisteredAgainWhenMacOSLetsGo() throws {
    let verification = try body("performVerification", in: hotkeyFile)
    let lines = verification.map(\.line)
    try expectOnePath(["if let skip = HotkeyCheck.skip(",
                       "let held = shortcut.isTakenBySystem",
                       "if KeyboardAccess.registersAgain(heldBefore: registerWhenReleased, heldNow: held) {",
                       "switch CarbonHotkeyProbe.check(shortcut) {"],
                      in: lines, "the hot key is registered again before the skip, or after the probe")
    let again = try #require(statement("if KeyboardAccess.registersAgain(", in: lines, ends: .block))
    #expect(again.contains("registerWhenReleased = false") && again.contains("reassert(shortcut)"),
            "the release does not register the hot key again: \(again)")

    let update = try body("update", in: hotkeyFile)
    let updates = update.map(\.line)
    #expect(depth(of: "let held = shortcut?.isTakenBySystem ?? false", in: update) == 1,
            "macOS's list is read only when Carbon holds the chord")
    #expect(updates.contains { $0.contains("|| held != chordHeldBySystem") }, "a change of macOS's list is no change")
    #expect(updates.contains { $0.contains("if held { registerWhenReleased = true }") })
    #expect(updates.contains { $0.contains("chordHeldBySystem = held") })
}

/// Try it asks for the chord — a press of it is what proves it — unless the
/// user kept macOS's shortcut: then the tap.
@Test func tryItNamesTheChordUnlessTheUserKeptMacOSs() throws {
    let refresh = try body("refresh", in: "App/Companion/OnboardingSteps.swift").map(\.line)
    #expect(refresh.contains { $0.contains("let keptMacOSShortcut = services.preferences.standInTapMark == .declined") })
    #expect(statement("let invocation = OnboardingInvocation.from(", in: refresh, ends: .call) == """
    let invocation = OnboardingInvocation.from(doubleTap: services.preferences.snapshot.doubleTap, \
    chord: keptMacOSShortcut ? nil : services.hotkey.shortcut?.label.text)
    """)
}

// MARK: - The practice

/// The practice feeds its detector what the real double tap's monitor feeds
/// it — the modifiers as `.flags`, and every key and click as `.otherInput`,
/// which makes two capitals two chords rather than a pair — and asks the same
/// last question of what no monitor watches, so its ✓ promises only what the
/// real tap will do (`ModifierTapMonitor.start`, `.feed`).
@Test func thePracticeWatchesWhatTheRealTapWatches() throws {
    /// Each monitor's events, by what it feeds the detector.
    func feeds(_ monitors: [String]) -> [String: Set<String>] {
        var feeds: [String: Set<String>] = [:]
        for monitor in monitors {
            guard let open = monitor.range(of: "matching: ["),
                  let close = monitor[open.upperBound...].firstIndex(of: "]") else { continue }
            let events = monitor[open.upperBound ..< close].split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            let feed = monitor.contains("feed(.otherInput)") ? ".otherInput"
                : monitor.contains("feed(.flags(") ? ".flags" : "nothing"
            feeds[feed, default: []].formUnion(events)
        }
        return feeds
    }
    let real = feeds(statements("NSEvent.addGlobalMonitorForEvents(", in: try code(realTapFile), ends: .call))
    #expect(real == [".flags": [".flagsChanged"],
                     ".otherInput": [".keyDown", ".leftMouseDown", ".rightMouseDown", ".otherMouseDown"]],
            "the real tap's monitors were not read as they are: \(real)")
    let practice = feeds(statements("NSEvent.addLocalMonitorForEvents(", in: try code(practiceFile), ends: .call))
    #expect(practice == real, "the practice watches something other than the real tap")

    for file in [realTapFile, practiceFile] {
        #expect(try code(file).contains { $0.contains("detector.pairWasBare(now: now, surroundings: surroundings)") },
                "\(file) fires on a pair with a scroll in it")
    }
}

// MARK: - The capture shortcut

/// The capture shortcut is judged by the shortcut rules, so a ⌘-only chord
/// is never registered, even before the launch clear (D38, D41).
@Test func theCaptureShortcutIsJudgedByTheRules() throws {
    let capture = try code("App/CaptureShortcut.swift")
    #expect(capture.contains { $0.contains("ShortcutRules.assess(") })
    #expect(capture.contains { $0.contains("assessment.keeps") })
    #expect(!capture.contains { $0.contains("HotkeyRisk.score") })
}
