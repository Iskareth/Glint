//  ActWiringChatGPTGrepTests.swift — acting with ChatGPT's App wiring, held by
//  reading it (§6 lane U). `App/` has no test target (CLAUDE.md pattern 2):
//  every rule is a tested value — `ActRoute`, `ActCardModel`, `ActAlways`,
//  `KeyMap`, `ConnectionsState` [UI], `ActExperimental`, `ActToolRuleStore`
//  [Core] — and these check that App asks them, per engine, and leaves no
//  Claude-only gate behind a ChatGPT path. The pins on Claude's doors are
//  `ActWiringGrepTests`', `ActReportGrepTests`' and the others', unmodified.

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
        out.append(line)
        if line.prefix(while: { $0 == " " }).count == indent, line.trimmingCharacters(in: .whitespaces).hasPrefix("}") {
            break
        }
    }
    return out
}

/// Every function in `lines`, by its declaration line.
private func functions(in lines: [String]) -> [(signature: String, body: [String])] {
    let openers = ["func ", "private func ", "static func ", "private static func "]
    return lines.filter { line in
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return openers.contains { trimmed.hasPrefix($0) }
    }.map { ($0, body(of: $0, in: lines)) }
}

/// Whether `line` reads the bare `session` — Claude's act session, the
/// computed property — rather than the popover's `host.session` or an
/// engine's `self.session(for:)`.
private func readsBareSession(_ line: String) -> Bool {
    var rest = line
    for owned in ["host.session", "host?.session", "self.session(for:", "self?.session", ".session("] {
        rest = rest.replacingOccurrences(of: owned, with: "")
    }
    return names(rest, "session")
}

@Suite("Acting with ChatGPT's App wiring")
struct ActWiringChatGPTGrepTests {
    static let wiring = "App/Wiring/ActWiring.swift"
    static let conversation = "App/Wiring/ActWiring+Conversation.swift"
    static let connections = "App/Wiring/ActWiring+Connections.swift"
    static let card = "App/Wiring/ActWiring+ConnectCard.swift"
    static let report = "App/Wiring/ActWiring+Report.swift"
    static let registry = "App/EngineRegistry.swift"
    static let chatGPT = "App/Wiring/ActWiring+ChatGPT.swift"

    /// Every placeholder the seam left for this lane is gone: no `// U
    /// replaces` arm or comment anywhere in App. Read raw, since the
    /// placeholders were comments.
    @Test func noPlaceholderRemains() throws {
        let app = root.appendingPathComponent("App")
        let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        #expect(files.count > 20)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(!text.contains("U replaces"), "\(file.lastPathComponent) keeps a placeholder")
        }
        // The refusals and the evidence say their own stops.
        let stop = body(of: "static func stop(_ refusal: ActRefusal, vendor: String)", in: try source(Self.wiring))
        for arm in ["case .actingOff: .actingOff(.chatgpt)", "case .approvalWithheld: .approvalWithheld",
                    "case .fileFromMac: .fileFromMac"]
        {
            #expect(stop.contains { $0.contains(arm) }, "\(arm): \(stop)")
        }
        let may = body(of: "static func mayHaveHappened(_ violation: ActViolation)", in: try source(Self.wiring))
        #expect(may.contains { $0.contains("case .progressWithoutAllow: .approvedElsewhere") }, "\(may)")
        #expect(may.contains { $0.contains("case .ranWithoutApproval: .otherCall") }, "\(may)")
    }

    /// The lead's wire-up (D6): the real assembly registers **`CodexActSession`**,
    /// built with the live switch reader, read mode's learn store and folders,
    /// and the one breaker store Claude's session trips its own engine's
    /// record in; the simulated one a **ChatGPT `FakeActSession`** reading the
    /// same in-memory switch. The switch is built in `assemble` with the
    /// session that reads it, never as a default argument, and the init only
    /// keeps it. Mutation: register no session, or give either one a switch
    /// reader of its own — red.
    @Test func theRegistryRegistersChatGPTsActSession() throws {
        let file = try source(Self.registry)
        let assemble = body(of: "static func assemble(simulated:", in: file)
        #expect(!assemble.isEmpty)
        // Simulated: the switch in memory, a ChatGPT script reading it, the
        // breaker in the simulated store.
        let memorySwitch = assemble.firstIndex { $0.contains("let actExperimental = ActExperimentalSwitch(writes: false)") }
        let fake = assemble.firstIndex {
            $0.contains("chatGPTActSession: FakeActSession(script: simulatedChatGPTActScript, breakers: simulatedBreakers,")
        }
        let simulatedEnd = assemble.firstIndex { $0.contains("actToolRules: ActToolRuleStore(writes: false)") }
        #expect(memorySwitch != nil && fake != nil && simulatedEnd != nil, "\(assemble)")
        if let memorySwitch, let fake, let simulatedEnd {
            #expect(memorySwitch < fake && fake < simulatedEnd)
            #expect(assemble[fake + 1].contains("experimental: actExperimental.reader(.chatgpt)),"), "\(assemble[fake + 1])")
        }
        #expect(body(of: "static var simulatedChatGPTActScript", in: file)
            .contains { $0.contains("FakeActSession.Script.chatgpt(named:)") })
        // Live: the switch in `UserDefaults`, `CodexActSession` reading it,
        // read mode's store and folders, the shared breaker store.
        let liveSwitch = assemble.firstIndex { $0.contains("let actExperimental = ActExperimentalSwitch(writes: true)") }
        let codex = assemble.firstIndex { $0.contains("chatGPTActSession: CodexActSession(configuration: .init(") }
        #expect(liveSwitch != nil && codex != nil, "\(assemble)")
        if let liveSwitch, let codex, let simulatedEnd {
            #expect(simulatedEnd < liveSwitch && liveSwitch < codex)
            let arguments = assemble[(codex + 1)...].prefix(2).joined(separator: " ")
            for argument in ["paths: .applicationSupport", "experimental: actExperimental.reader(.chatgpt)",
                             "learnStore: codexLearned", "actBreakers: actBreakers"]
            {
                #expect(arguments.contains(argument), "\(argument): \(arguments)")
            }
        }
        #expect(assemble.filter { $0.contains("actExperimental: actExperimental,") }.count == 2, "\(assemble)")
        #expect(assemble.filter { $0.contains("let actBreakers = UserDefaultsActBreakerStore()") }.count == 1)
        // Read mode's learn store is the act's: one, made in one place.
        #expect(file.filter { $0.contains("UserDefaultsCodexLearnStore(") }.count == 1)
        #expect(file.contains { $0.contains("private static let codexLearned = UserDefaultsCodexLearnStore()") })
        let engines = body(of: "private static func productionEngines(builtInPlugins:", in: file)
        #expect(engines.contains { $0.contains(".chatgpt: CodexEngine(configuration: .init(learnStore: codexLearned)),") },
                "\(engines)")
        // The init keeps what `assemble` built.
        let initialiser = body(of: "init(engines:", in: file)
        #expect(initialiser.contains { $0.contains("self.actExperimental = actExperimental") }, "\(initialiser)")
        #expect(!initialiser.contains { $0.contains("ActExperimentalSwitch(") }, "built in the init")
        #expect(!initialiser.prefix(3).contains { $0.contains("= nil") }, "a session left to a default")
        // The reader reads the very state `isOn` reads, afresh at each call,
        // from any thread: `UserDefaults` through `ActExperimental`, or the
        // locked memory — never the main actor.
        let chatGPT = try source(Self.chatGPT)
        let reader = body(of: "nonisolated func reader(_ engine: EngineID) -> @Sendable () -> Bool", in: chatGPT)
        #expect(reader.contains { $0.contains("guard writes else { return { engine == .claude || memory.isOn } }") },
                "\(reader)")
        #expect(reader.contains { $0.contains("return { ActExperimental.isOn(engine, in: .standard) }") }, "\(reader)")
        #expect(!reader.contains { $0.contains("MainActor") })
        let isOn = body(of: "func isOn(_ engine: EngineID) -> Bool", in: chatGPT)
        #expect(isOn.contains { $0.contains("guard let defaults else { return engine == .claude || memory.isOn }") })
        #expect(body(of: "func set(_ on: Bool)", in: chatGPT).contains { $0.contains("memory.set(on)") })
        #expect(chatGPT.contains { $0.contains("private let state = OSAllocatedUnfairLock(initialState: false)") })
    }

    /// Registered is not offered: App reaches ChatGPT's act session only
    /// once its switch is offered (`ActActingSwitch.isOffered`, which needs
    /// its residue sentences), so until then a ChatGPT user's words get no
    /// off card and no act, and no discovery runs (OWNER-CHECKS 524, 757).
    /// Mutation: return the registry's session unconditionally — red.
    @Test func chatGPTsSessionIsReachedOnlyOnceItsSwitchIsOffered() throws {
        let wiring = try source(Self.wiring)
        let reach = body(of: "func session(for engine: EngineID) -> (any ActSession)?", in: wiring)
        let arm = reach.firstIndex { $0.contains("case .chatgpt:") }
        #expect(arm != nil, "\(reach)")
        if let arm {
            #expect(reach[arm + 1].contains(
                "ActActingSwitch.isOffered(.chatgpt, hasActSession: host?.registry.chatGPTActSession != nil)"
            ), "\(reach)")
            #expect(reach[arm + 2].contains("? host?.registry.chatGPTActSession : nil"), "\(reach)")
        }
        #expect(reach.filter { $0.contains("registry.chatGPTActSession") }.count == 2, "\(reach)")
        // Nothing else in App reaches the registry's ChatGPT session.
        let app = root.appendingPathComponent("App")
        let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        #expect(files.count > 20)
        for file in files where file.lastPathComponent != "ActWiring.swift" && file.lastPathComponent != "EngineRegistry.swift" {
            let lines = codeLines(of: try String(contentsOf: file, encoding: .utf8))
            #expect(!lines.contains { $0.contains("chatGPTActSession") }, "\(file.lastPathComponent) reaches it")
        }
    }

    /// A listing or a refusal is its own engine's: one that lands after a
    /// switch to the other engine never marks the selected engine's listing
    /// fresh, nor stale (review A's minor; `ActListingFreshness`). Mutation:
    /// put back `listed(engine: host.registry.selected)` or a bare
    /// `refused()` — red.
    @Test func aListingIsItsOwnEnginesFreshness() throws {
        let listed = body(of: "private func connectionsListed(", in: try source(Self.connections))
        let writers = listed.filter { $0.contains("listingFreshness.") }
        #expect(writers.count == 2, "\(listed)")
        for writer in writers {
            #expect(writer.contains("(engine: engine, selected: host.registry.selected)"), "\(writer)")
        }
        #expect(!listed.contains { $0.contains("listed(engine: host.registry.selected)") })
        #expect(!listed.contains { $0.contains("listingFreshness.refused()") })
    }

    /// A conversation begins only with the selected engine's own act session
    /// **and** acting with it on — Claude always — and that gate comes before
    /// anything is drawn or asked; its acting state is the engine's own for
    /// the begin alone. Mutation: drop `actingIsOn(engine)` — red.
    @Test func noClaudeOnlyGateIsLeftAndNoChatGPTActGoesUnswitched() throws {
        let lines = try source(Self.conversation)
        let begin = body(of: "func beginConversation(", in: lines)
        let gate = begin.firstIndex { $0.contains("guard let session = self.session(for: engine), actingIsOn(engine) else") }
        let drawn = begin.firstIndex { $0.contains("host.session.beginActConversation(") }
        let state = begin.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "actStateEngine = engine" }
        let back = begin.firstIndex { $0.contains("defer { actStateEngine = .claude }") }
        let asked = begin.firstIndex { $0.contains("guard actMayStart() else {") }
        #expect(gate != nil && drawn != nil && state != nil && back != nil && asked != nil, "\(begin)")
        if let gate, let drawn, let state, let back, let asked {
            #expect(gate < drawn && drawn < state && state < back && back < asked)
        }
        // No guard that turns ChatGPT away by name is left in the begin.
        #expect(!begin.contains { $0.contains("guard") && $0.contains("selected == .claude") }, "\(begin)")
        // ChatGPT's scope is built from ChatGPT's own connections and rules.
        #expect(begin.contains { $0.contains("let listed = connectionsStore?.connections(engine) ?? []") })
        #expect(begin.contains { $0.contains("let chatGPTRules = rules.rules(.chatgpt)") })
        #expect(begin.contains { $0.contains("ActConversationReach.make(connections: named, rules: chatGPTRules)") })
        // Every gate in App asks the switch where it reads ChatGPT's session.
        let wiring = try source(Self.wiring)
        #expect(body(of: "func actingIsOn(", in: wiring).contains { $0.contains("actExperimental.isOn(engine)") })
    }

    /// Every answer, reply, cancel and decline goes to **the conversation's
    /// own engine's** session: no function of the conversation reads the bare
    /// `session` — Claude's — without first taking its engine's. Mutation:
    /// put `Task { [session] in await session?.cancel() }` back without its
    /// local — red.
    @Test func everyAnswerGoesToTheConversationsEngine() throws {
        let lines = try source(Self.conversation)
        var checked = 0
        for (signature, body) in functions(in: lines) where body.contains(where: readsBareSession) {
            checked += 1
            let taken = body.contains { $0.contains("self.session(for: conversation.engine)") }
                || body.contains { $0.contains("guard let session = self.session(for: engine)") }
            #expect(taken, "\(signature) reads Claude's session: \(body)")
        }
        #expect(checked >= 6, "only \(checked) functions read a session — the scan is not seeing them")
        // The end settles and reads its own engine's acting state.
        let handle = body(of: "private func handle(", in: lines)
        let state = handle.firstIndex { $0.contains("actStateEngine = conversation.engine") }
        let back = handle.firstIndex { $0.contains("defer { actStateEngine = .claude }") }
        let settled = handle.firstIndex { $0.contains("let offersReport = settle(end)") }
        #expect(state != nil && back != nil && settled != nil, "\(handle)")
        if let state, let back, let settled { #expect(state < back && back < settled) }
        // A resource-read end with a call out reaches the menu bar too (I5).
        #expect(handle.contains {
            $0.contains("case let .mayHaveHappened(violation), let .endedOnResourceRead(violation?):")
        }, "\(handle)")
        // The report keys its pause on that engine, never Claude's alone.
        let report = try source(Self.report)
        #expect(!report.contains { $0.contains("EnginePauseKey(.claude, .acts)") || $0.contains("claudeAct") })
        #expect(report.contains { $0.contains("EnginePauseKey(actStateEngine, .acts)") })
    }

    /// Settings › Connections: ChatGPT's discovery runs **only while acting
    /// with it is on** — asked before the spawn and again after the status
    /// check — through its own session; its listing goes to its own cache and
    /// prunes its own rules. Mutation (M1's App half): drop either
    /// `actingIsOn(.chatgpt)` — red.
    @Test func chatGPTDiscoveryRunsOnlyWhileOn() throws {
        let lines = try source(Self.connections)
        let discover = body(of: "func discoverConnections(", in: lines)
        let branch = discover.firstIndex { $0.contains("if host?.registry.selected == .chatgpt {") }
        let claude = discover.firstIndex { $0.contains("host.registry.selected == .claude") }
        #expect(branch != nil && claude != nil, "\(discover)")
        if let branch, let claude { #expect(branch < claude) }
        let chatGPT = body(of: "private func discoverChatGPTConnections(", in: lines)
        let gate = chatGPT.firstIndex { $0.contains("actingIsOn(.chatgpt), connectionsTask == nil") }
        let session = chatGPT.firstIndex { $0.contains("let session = session(for: .chatgpt)") }
        let again = chatGPT.firstIndex { $0.contains("self?.actingIsOn(.chatgpt) == true") }
        let spawned = chatGPT.firstIndex { $0.contains("session.discover()") }
        #expect(gate != nil && session != nil && again != nil && spawned != nil, "\(chatGPT)")
        if let gate, let session, let again, let spawned { #expect(gate < session && session < again && again < spawned) }
        #expect(chatGPT.contains { $0.contains("self?.connectionsListed(outcome, engine: .chatgpt)") })
        let listed = body(of: "private func connectionsListed(", in: lines)
        #expect(listed.contains { $0.contains("connectionsStore?.connections(engine)") }, "\(listed)")
        #expect(listed.contains { $0.contains("engine: engine)") }, "\(listed)")
        #expect(listed.contains { $0.contains("case .chatgpt: toolRules?.pruneAllows(.chatgpt, stillConnected: still)") })
        // While off, the pane lists nothing, and the route is the off card's.
        let publish = body(of: "func publishConnections()", in: lines)
        #expect(publish.contains { $0.contains("connectionsState.connections = engine == .claude || actingIsOn(engine)") })
        let routable = body(of: "var routableConnections", in: lines).joined(separator: "\n")
        #expect(routable.contains("hasActSession: session(for: .chatgpt) != nil"), "\(routable)")
        #expect(routable.contains("experimental: actingIsOn(.chatgpt)"), "\(routable)")
    }

    /// The switch writes only where it is offered, and turning it off ends
    /// what ChatGPT's session was doing; sleep and quit reach ChatGPT's
    /// session as they reach Claude's.
    @Test func theSwitchAndTheEndsReachChatGPTsSession() throws {
        let acting = body(of: "func setActing(", in: try source(Self.connections))
        let offered = acting.firstIndex { $0.contains("ActActingSwitch.isOffered(.chatgpt,") }
        let written = acting.firstIndex { $0.contains("host.registry.actExperimental.set(on)") }
        let cancelled = acting.firstIndex { $0.contains("await chatGPT?.cancel()") }
        #expect(offered != nil && written != nil && cancelled != nil, "\(acting)")
        if let offered, let written, let cancelled { #expect(offered < written && written < cancelled) }
        let wiring = try source(Self.wiring)
        #expect(body(of: "func enginesWillStop(", in: wiring).contains { $0.contains("await chatGPT?.cancel()") })
        #expect(body(of: "func shutdown()", in: wiring).contains { $0.contains("await session(for: .chatgpt)?.shutdown()") })
        // Rules: Settings has one writer for both engines, ChatGPT's only
        // while acting with it is on.
        let lines = try source(Self.connections)
        #expect(body(of: "func setRule(_ rule: ActToolRule?, for ref: ActToolRef)", in: lines)
            .contains { $0.contains("guard ref.engine == .chatgpt, actingIsOn(.chatgpt) else { return }") })
        #expect(body(of: "func setRule(tool: String, rule: ActToolRule?)", in: lines)
            .contains { $0.contains("setRule(rule, target: .claude(tool))") })
    }

    /// The off card is drawn from `send`'s `.actingOff` alone and **sends
    /// nothing**: no engine, no act session, no discovery. `Use Claude
    /// instead` selects Claude as the menu does and puts the words back.
    @Test func theOffCardSendsNothing() throws {
        let send = body(of: "func send(_ text:", in: try source("App/Coordinator+Request.swift"))
        #expect(send.contains { $0.contains("case let .actingOff(engine):") })
        #expect(send.contains { $0.contains("act.showOffCard(typed: prompt, engine: engine)") })
        let card = body(of: "func showOffCard(", in: try source(Self.card))
        #expect(card.contains { $0.contains("subject: .actingOff(engine)") }, "\(card)")
        for word in ["discover", "startConversation", "session?.", "await", "beginTurn", "send(", "decide(",
                     "simulateConnection", "Task", "connect(name", "actExperimental"]
        {
            #expect(!card.contains { $0.contains(word) }, "the off card does `\(word)`: \(card)")
        }
        let use = body(of: "func useClaudeInstead()", in: try source("App/Coordinator+Act.swift"))
        let words = use.firstIndex { $0.contains("guard let words = act.useClaudePressed() else { return }") }
        let menu = use.firstIndex { $0.contains("engineChosenInMenu()") }
        let selected = use.firstIndex { $0.contains("registry.select(.claude)") }
        let back = use.firstIndex { $0.contains("session.promptText = words") }
        #expect(words != nil && menu != nil && selected != nil && back != nil, "\(use)")
        if let words, let menu, let selected, let back { #expect(words < menu && menu < selected && selected < back) }
        #expect(!use.contains { $0.contains("beginTurn") || $0.contains("send(") || $0.contains("ActRoute") })
        #expect(try source("App/Coordinator+Callbacks.swift").contains {
            $0.contains("session.callbacks.useClaudeInstead = { [weak self] in self?.useClaudeInstead() }")
        })
    }
}
