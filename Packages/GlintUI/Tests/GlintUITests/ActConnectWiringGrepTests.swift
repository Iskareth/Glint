//  ActConnectWiringGrepTests.swift — the Connect card's App wiring, held by
//  reading it (the owner's decision of 2026-11-17, PLAN §3.9; THREAT-MODEL
//  T39). `App/` has no test target (CLAUDE.md), so the joins App must run as
//  written are held here: every rule itself is a tested value in GlintUI
//  (`ActRoute`, `ActConnectCard`, `ActConnectPending`, `KeyMap`), and these
//  check that App asks them, in order, and does nothing around them.
//
//  Comment lines are skipped (`codeLines`, from `AppSplitGrepTests`) — which
//  also cuts a line at its first `//`, so the page's address is read from the
//  raw source.

import Foundation
import Testing

private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

private func raw(_ path: String) throws -> String {
    try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
}

private func source(_ path: String) throws -> [String] {
    let lines = codeLines(of: try raw(path))
    #expect(lines.count > 10, "\(path) was not read")
    return lines
}

/// The lines of the function whose declaration line contains `signature`,
/// up to the closing brace at its indent.
private func body(of signature: String, in lines: [String]) -> [String] {
    guard let start = lines.firstIndex(where: { $0.contains(signature) }) else { return [] }
    let indent = lines[start].prefix { $0 == " " }.count
    var out: [String] = [lines[start]]
    for line in lines[(start + 1)...] {
        let lineIndent = line.prefix { $0 == " " }.count
        if lineIndent == indent, line.trimmingCharacters(in: .whitespaces).hasPrefix("}") {
            out.append(line)
            break
        }
        out.append(line)
    }
    return out
}

/// One `case` of a `switch`: from the line containing `label` to the next
/// `case` at its indent, or the switch's end.
private func branch(_ label: String, in lines: [String]) -> [String] {
    guard let start = lines.firstIndex(where: { $0.contains(label) }) else { return [] }
    let indent = lines[start].prefix { $0 == " " }.count
    var out: [String] = [lines[start]]
    for line in lines[(start + 1)...] {
        let lineIndent = line.prefix { $0 == " " }.count
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if lineIndent <= indent, trimmed.hasPrefix("case ") || trimmed.hasPrefix("}") || trimmed.hasPrefix("default") {
            break
        }
        out.append(line)
    }
    return out
}

/// Every App file, as code lines.
private func appFiles() throws -> [(name: String, lines: [String])] {
    let app = root.appendingPathComponent("App")
    let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?
        .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
    #expect(files.count > 20)
    return try files.map { ($0.lastPathComponent, codeLines(of: try String(contentsOf: $0, encoding: .utf8))) }
}

@Suite("The Connect card's App wiring")
struct ActConnectWiringGrepTests {
    static let card = "App/Wiring/ActWiring+ConnectCard.swift"
    static let wiring = "App/Wiring/ActWiring.swift"
    static let connections = "App/Wiring/ActWiring+Connections.swift"
    static let request = "App/Coordinator+Request.swift"

    /// The card is drawn from `send` alone, on the route's own answer, and
    /// **nothing is sent for it**: `send` returns before any turn, and the
    /// card's own function draws and logs — no engine, no act session, no
    /// discovery, no route asked again.
    @Test func theCardSendsNothing() throws {
        var shown: [String] = []
        for file in try appFiles() {
            shown += file.lines.filter { $0.contains("act.showConnectCard(") }.map { _ in file.name }
        }
        #expect(shown == ["Coordinator+Request.swift"], "\(shown)")
        let send = body(of: "func send(_ text:", in: try source(Self.request))
        let notConnected = branch("case let .notConnected(subject):", in: send)
        #expect(notConnected.contains { $0.contains("act.showConnectCard(typed: prompt, subject: subject)") },
                "\(notConnected)")
        #expect(notConnected.contains { $0.trimmingCharacters(in: .whitespaces) == "return" }, "\(notConnected)")
        let card = body(of: "func showConnectCard(", in: try source(Self.card))
        #expect(card.contains { $0.contains("host.session.showConnectCard(sentPrompt: typed, subject: subject") })
        for word in ["discover", "startConversation", "session?.", "await", "beginTurn", "send(", "registry",
                     "decide(", "simulateConnection", "Task", "connect(name"]
        {
            #expect(!card.contains { $0.contains(word) }, "the card's function does `\(word)`: \(card)")
        }
        #expect(card.count < 10, "the card's function grew: \(card)")
    }

    /// `Connect` opens the one constant page — claude.ai's connectors — through
    /// the one path Settings › Connections uses, never an address from a model,
    /// a connector or the selection.
    @Test func connectOpensTheConstantPage() throws {
        let declared = try raw(Self.connections).components(separatedBy: .newlines)
            .filter { $0.contains("static let connectorsPage") }
        #expect(declared.map { $0.trimmingCharacters(in: .whitespaces) }
            == [#"private static let connectorsPage = "https://claude.ai/settings/connectors""#], "\(declared)")
        var opens: [String] = []
        for file in try appFiles() where file.name.hasPrefix("ActWiring") {
            opens += file.lines.filter { $0.contains("NSWorkspace.shared.open(") }.map { "\(file.name): \($0)" }
        }
        // Lane W's one other page: "Tell Glint's maker" opens `MakerReport`'s
        // prefilled issue, and nothing else (`ActReportGrepTests`).
        let report = opens.filter { $0.hasPrefix("ActWiring+Report.swift: ") }
        #expect(report.count == 1, "\(opens)")
        let others = opens.filter { !$0.hasPrefix("ActWiring+Report.swift: ") }
        #expect(others.count == 1 && others.first?.contains("ActWiring+Connections.swift") == true, "\(opens)")
        let connect = body(of: "func connect(name", in: try source(Self.connections))
        #expect(connect.contains { $0.contains("guard let page = URL(string: Self.connectorsPage)") }, "\(connect)")
        #expect(connect.contains { $0.contains("NSWorkspace.shared.open(page)") }, "\(connect)")
        #expect(connect.count <= 5, "\(connect)")
        let pressed = body(of: "func connectPressed(", in: try source(Self.card))
        #expect(pressed.contains { $0.contains("connect(name: card.subject.service)") }, "\(pressed)")
        let cardFile = try source(Self.card)
        for word in ["URL(", "NSWorkspace.shared.open", "openURL", "http"] {
            #expect(!cardFile.contains { $0.contains(word) }, "the card's wiring names \(word)")
        }
        // The popover closes as an error row's action closes it.
        #expect(pressed.contains { $0.contains("host.dismiss(.errorAction)") })
    }

    /// Carrying on happens only on an explicit invocation — `presentPrompt`,
    /// which only the shortcut, the double tap, a spark's click and the
    /// capture-first path reach — over the same text, as
    /// `ActConnectPending.onInvocation` says; and `send` carrying on only ever
    /// starts the act or shows the card again.
    @Test func carryOnOnlyOnAnExplicitInvocationOverTheSameText() throws {
        var invoked: [String] = []
        var sends: [String] = []
        for file in try appFiles() {
            invoked += file.lines.filter { $0.contains("act.invoked()") }.map { _ in file.name }
            sends += file.lines.filter { $0.contains("carryingOn: true") }
                .map { "\(file.name): \($0.trimmingCharacters(in: .whitespaces))" }
        }
        #expect(invoked == ["Coordinator+Present.swift"], "\(invoked)")
        let present = body(of: "func presentPrompt(", in: try source("App/Coordinator+Present.swift"))
        let call = present.firstIndex { $0.contains("act.invoked()") }
        let shown = present.firstIndex { $0.contains("panel.show(") }
        let missing = present.firstIndex { $0.contains("session.showEngineMissing()") }
        #expect(call != nil && shown != nil && missing != nil)
        if let call, let shown, let missing { #expect(missing < call && call < shown) }

        let lines = try source(Self.card)
        let invokedBody = body(of: "func invoked()", in: lines)
        let rule = invokedBody.firstIndex { $0.contains("pending.onInvocation(selectionText: text,") }
        let carry = invokedBody.firstIndex { $0.contains("carryOn(pending)") }
        let check = invokedBody.firstIndex { $0.contains("check(pending)") }
        #expect(rule != nil && carry != nil && check != nil, "\(invokedBody)")
        if let rule, let carry, let check { #expect(rule < carry && rule < check) }
        #expect(branch("case .drop:", in: invokedBody).contains { $0.contains("dropPendingConnect(") })
        #expect(branch("case .carryOn:", in: invokedBody).contains { $0.contains("carryOn(pending)") })
        #expect(branch("case .check:", in: invokedBody).contains { $0.contains("check(pending)") })
        // The text it is judged by is the selection's own.
        #expect(invokedBody.contains { $0.contains("host.selection?.text") })

        // The words go only from `carryOn`, and only as a carry-on.
        #expect(sends == ["ActWiring+ConnectCard.swift: host.send(pending.words, carryingOn: true)"], "\(sends)")
        let carryOn = body(of: "private func carryOn(", in: lines)
        #expect(carryOn.contains { $0.contains("host.send(pending.words, carryingOn: true)") })
        var others: [String] = []
        for file in try appFiles() where file.name.hasPrefix("ActWiring") {
            others += file.lines.filter { $0.contains("host.send(") || $0.contains("host?.send(") }
        }
        #expect(others.count == 1, "\(others)")

        // After the check's await: this check, this connect, this popover.
        let checkBody = body(of: "private func check(", in: lines)
        let awaited = checkBody.firstIndex { $0.contains("await self?.discoverAndWait()") }
        let carried = checkBody.firstIndex { $0.contains("self.carryOn(current)") }
        #expect(awaited != nil && carried != nil, "\(checkBody)")
        if let awaited, let carried {
            let guarded = checkBody[awaited ..< carried].joined()
            for condition in ["self.connectCheckCounter == number", "current.since == since", "host.phase == .panel",
                              "host.session.connectCardOnScreen?.phase == .checking"]
            {
                #expect(guarded.contains(condition), "the check does not ask \(condition)")
            }
        }

        // `send`: a carry-on that does not route never becomes a question.
        let send = body(of: "func send(_ text:", in: try source(Self.request))
        let guardLine = send.firstIndex { $0.contains("guard !carryingOn else {") }
        let turn = send.firstIndex { $0.contains("beginTurn(") }
        #expect(guardLine != nil && turn != nil, "\(send)")
        if let guardLine, let turn { #expect(guardLine < turn) }
    }

    /// Carrying on keeps where the user was (the slim review's carry-on
    /// findings): the app's bundle id is judged by the rule. M8's `+ context`
    /// half retired with D1 (M10a, T39): nothing about the text around the
    /// selection is carried or applied, since none is read.
    @Test func carryOnKeepsTheAppAndCarriesNoContextChoice() throws {
        let lines = try source(Self.card)
        let invokedBody = body(of: "func invoked()", in: lines).joined(separator: "\n")
        #expect(invokedBody.contains("pending.onInvocation(selectionText: text, bundleID: host.selection?.bundleID,"),
                "\(invokedBody)")
        let pressed = body(of: "func connectPressed(", in: lines).joined(separator: "\n")
        #expect(pressed.contains("bundleID: selection.bundleID"))
        let carryOn = body(of: "private func carryOn(", in: lines)
        #expect(carryOn.contains { $0.contains("host.send(pending.words, carryingOn: true)") }, "\(carryOn)")
        #expect(!lines.contains { $0.contains("includeContext") || $0.contains("contextOnCarryOn") })
        // A window title is kept, never matched on.
        #expect(!lines.contains { $0.contains("windowTitle ==") || $0.contains("== pending.windowTitle") })
    }

    /// The card only on a listing the last discovery made: a listing marks it
    /// fresh, a refusal and an engine change stale, and the route is told.
    @Test func theCardNeedsAFreshListing() throws {
        let lines = try source(Self.connections)
        let listed = body(of: "private func connectionsListed(", in: lines)
        #expect(branch("case let .servers(servers, _)?:", in: listed)
            .contains { $0.contains("listingFreshness.listed(engine: engine, selected: host.registry.selected)") },
            "\(listed)")
        let refused = branch("case let .refused(refusal)?:", in: listed)
        #expect(refused.contains { $0.contains("listingFreshness.refused(engine: engine, selected: host.registry.selected)") },
                "\(refused)")
        #expect(refused.contains { $0.contains("publishConnections()") }, "\(refused)")
        let publish = body(of: "func publishConnections()", in: lines)
        let selected = publish.firstIndex { $0.contains("listingFreshness.selected(host.registry.selected)") }
        let routed = publish.firstIndex { $0.contains("host?.session.actConnections = routableConnections") }
        #expect(selected != nil && routed != nil, "\(publish)")
        if let selected, let routed { #expect(selected < routed) }
        let routable = body(of: "var routableConnections", in: lines).joined(separator: "\n")
        #expect(routable.contains("listingIsFresh: listingFreshness.isFresh"), "\(routable)")
        var writers: [String] = []
        for file in try appFiles() {
            writers += file.lines.filter { $0.contains("listingFreshness.") && !$0.contains("listingFreshness.isFresh") }
                .map { "\(file.name): \($0.trimmingCharacters(in: .whitespaces))" }
        }
        #expect(writers.count == 3, "\(writers)")
    }

    /// The connect that waits is memory only: no store, no file, no encoder
    /// near it; it is set in the card's wiring alone; and every end the owner
    /// named drops it — Esc, sleep, quit, a switch away from Claude, `Ask
    /// without`, other text, ten minutes.
    @Test func thePendingConnectIsMemoryOnlyAndEnds() throws {
        for path in [Self.card, Self.wiring] {
            for line in try source(path) {
                for word in ["UserDefaults", "FileManager", ".write(", "JSONEncoder", "PropertyListEncoder",
                             "Keychain", "SecItem", "encode(", "NSKeyedArchiver", "Data("]
                {
                    #expect(!line.contains(word), "\(path) names \(word): \(line)")
                }
            }
        }
        var writers: [String] = []
        for file in try appFiles() {
            writers += file.lines.filter { names($0, "pendingConnect") && $0.contains("pendingConnect =") }
                .map { "\(file.name): \($0.trimmingCharacters(in: .whitespaces))" }
        }
        #expect(Set(writers) == [
            "ActWiring+ConnectCard.swift: pendingConnect = pending",
            "ActWiring+ConnectCard.swift: self.pendingConnect = current",
            "ActWiring+ConnectCard.swift: pendingConnect = nil",
        ], "\(writers)")

        let wiring = try source(Self.wiring)
        #expect(body(of: "func enginesWillStop(", in: wiring).contains { $0.contains("dropPendingConnect(.sleep)") })
        #expect(body(of: "func shutdown()", in: wiring).contains { $0.contains("dropPendingConnect(.quit)") })
        #expect(body(of: "func publishConnections()", in: try source(Self.connections))
            .contains { $0.contains("if host?.registry.selected != .claude { dropPendingConnect(.engineChanged) }") })
        let card = try source(Self.card)
        let dismissed = body(of: "func popoverDismissed(", in: card)
        #expect(dismissed.contains { $0.contains("guard reason == .escape else { return }") })
        #expect(dismissed.contains { $0.contains("dropPendingConnect(.escape)") })
        #expect(body(of: "func dismiss(_ reason:", in: try source("App/Coordinator+Turns.swift"))
            .contains { $0.contains("act.popoverDismissed(reason)") })
        #expect(body(of: "func askWithoutPressed(", in: card).contains { $0.contains("dropPendingConnect(.askedWithout)") })
        let hold = body(of: "private func holdPendingConnect(", in: card)
        let sleep = hold.firstIndex { $0.contains("TaskSleep.sleepThrowing(for: ActConnectPending.lifetime)") }
        let expire = hold.firstIndex { $0.contains("self.dropPendingConnect(.expired)") }
        #expect(sleep != nil && expire != nil, "\(hold)")
        if let sleep, let expire { #expect(sleep < expire) }
        // A drop takes the watch and the timers with it.
        let drop = body(of: "func dropPendingConnect(", in: card).joined(separator: "\n")
        for part in ["pendingConnectExpiry?.cancel()", "pendingConnectDebounce?.cancel()",
                     "NSWorkspace.shared.notificationCenter.removeObserver(observer)", "pendingConnect = nil"]
        {
            #expect(drop.contains(part), "a drop does not do \(part)")
        }
    }

    /// The source app's return runs discovery once, after a debounce, by the
    /// rule — and nothing in the card's wiring loops or polls.
    @Test func theReturnDiscoversOnceWithNoPolling() throws {
        let lines = try source(Self.card)
        let activated = body(of: "private func sourceAppActivated(", in: lines)
        let debounce = activated.firstIndex { $0.contains("TaskSleep.sleepThrowing(for: Self.returnDebounce)") }
        let rule = activated.firstIndex { $0.contains("current.discoversOnActivation(bundleID: bundleID, at: .now)") }
        let discovery = activated.firstIndex { $0.contains("self.discoverConnections()") }
        #expect(debounce != nil && rule != nil && discovery != nil, "\(activated)")
        if let debounce, let rule, let discovery { #expect(debounce < rule && rule < discovery) }
        for line in lines {
            for word in ["while ", "repeat ", "Timer", "for await"] {
                #expect(!line.contains(word), "the card's wiring loops: \(line)")
            }
        }
        #expect(lines.contains { $0.contains("NSWorkspace.didActivateApplicationNotification") })
    }

    /// The card's two presses are wired as the router hands them over, and
    /// `Ask without` is an ordinary first turn of the card's words, never
    /// routed again.
    @Test func thePressesAreWiredThrough() throws {
        let callbacks = try source("App/Coordinator+Callbacks.swift")
        #expect(callbacks.contains { $0.contains("session.callbacks.connectService = { [weak self] in self?.act.connectPressed() }") })
        #expect(callbacks.contains { $0.contains("session.callbacks.askWithoutService = { [weak self] in self?.askWithoutService() }") })
        let ask = body(of: "func askWithoutService()", in: try source("App/Coordinator+Act.swift"))
        let words = ask.firstIndex { $0.contains("act.askWithoutPressed()") }
        let turn = ask.firstIndex { $0.contains("beginTurn(typedPrompt: words, sentPrompt: words") }
        #expect(words != nil && turn != nil, "\(ask)")
        if let words, let turn { #expect(words < turn) }
        #expect(!ask.contains { $0.contains("send(") || $0.contains("ActRoute") }, "\(ask)")
        // The way in the card names comes from the hot keys' own rule.
        #expect(try source("App/AppDelegate.swift").contains { $0.contains("KeyboardAccess.wayInNow(chord:") })
    }

    /// Nothing of the card is logged in the clear: its one public value is a
    /// case name.
    @Test func nothingOfTheCardIsLoggedInTheClear() throws {
        var publics: [String] = []
        for line in try source(Self.card) where line.contains("privacy: .public") {
            publics.append(line.trimmingCharacters(in: .whitespaces))
        }
        #expect(publics == [#"log.notice("a pending connect was dropped: \(reason.rawValue, privacy: .public)")"#],
                "\(publics)")
        for line in try source(Self.card) where line.contains("log.") {
            for word in ["words", "selection", "service", "subject", "text", "bundleID"] {
                #expect(!line.contains("\\(\(word)"), "a log line interpolates \(word): \(line)")
            }
        }
    }
}
