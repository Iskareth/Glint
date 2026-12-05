//  CodexActSession+Discovery.swift — an act's start: the spawn, the version
//  pause, the `.act` pre-flight that freezes the catalogue and the plan, and
//  discovery itself (the ChatGPT act build plan's §4 "Discovery"; Design
//  §4.1).
//
//  THE ORDER, EVERY TIME: the experimental switch (read before the spawn and
//  after each await before it) → spawn → `initialize` → the version pause
//  (D11), before anything else is written → `initialized` → the managed
//  policy, the config and its session-flag layer, skills, hooks, plugins,
//  the account → `thread/start` (ephemeral, untrusted, read-only, the act's
//  developer instructions; never a `config`) → `codex_apps` ready → the
//  features → `mcpServerStatus/list` → `CodexPreflight.act`, which passes,
//  refuses, must stop (the pause recorded) or learns a flag off for one
//  respawn. Nothing of the user's is written before all of it passed.
//
//  While it runs, what the process says is read in order from the inbox: a
//  tool, a request or anything a tool produces before any turn ends the
//  start (and, as breaker evidence, trips when it ran); `codex_apps`' own
//  start-up statuses are what it waits for.
//
//  A CONVERSATION'S START (decision A, 2026-12-04; run 707): discovery
//  finds the user's own apps (`CodexActApps`), that process is stopped, and
//  one more is spawned listing them as direct tools
//  (`features.code_mode.direct_only_tool_namespaces`). It may not learn, so
//  an act spawns at most three processes; every check runs again on it, and
//  it must list the very apps and tools the first did, before any word of
//  the user's is written.

import Foundation
import GlintCore
import os

extension CodexActSession {
    /// What a passing start leaves the act with, frozen (D10, B1).
    struct Started {
        let process: ActProcess
        let threadID: String
        /// The user's own apps' tools only (decision A).
        let catalogue: CodexActCatalogue
        let plan: CodexActPlan
        let version: String
        /// The listing split: the direct namespaces and the signature the
        /// process that takes the turns must match. No id.
        let apps: CodexActApps.Split
    }

    /// Why a start did not pass.
    enum StartFailure: Error {
        case refused(ActRefusal)
        /// Something ran before any turn that Glint never allowed: breaker
        /// evidence (XA-6).
        case ranUnasked(ActViolation)
    }

    // MARK: - Discovery

    func runDiscovery(epoch: Int) async -> ActDiscoveryOutcome {
        defer { finishOperation() }
        switch await startPassing(epoch: epoch) {
        case let .failure(.refused(refusal)):
            EngineLog.act.notice("ChatGPT act discovery refused: \(refusal.label, privacy: .public)")
            return .refused(refusal)
        case let .failure(.ranUnasked(violation)):
            breaker.observe(violation, cliVersion: operationVersion)
            return .refused(.breakerTripped)
        case let .success(started):
            await stop(started.process)
            let servers = Self.discovered(started.catalogue)
            EngineLog.act.notice("""
            ChatGPT act discovery: \(servers.count, privacy: .public) connection(s) of the user's own, \
            \(started.catalogue.tools.count, privacy: .public) tool(s); \(started.apps.leftOutApps, privacy: .public) \
            app(s) left out (Codex's own, unsure, or a shared namespace)
            """)
            return .servers(servers, otherServers: [])
        }
    }

    // MARK: - A conversation's start

    /// Discovery, then the process that takes the turns, listing the user's
    /// own apps as direct tools (decision A). The discovery process is
    /// stopped before the second spawns; the second may not learn, and must
    /// list exactly the apps and tools the first did. Every connection the
    /// words named must be among the user's own apps. On every failure the
    /// process is stopped.
    func startDirect(epoch: Int, scope: ActChatGPTScope) async -> Result<Started, StartFailure> {
        let first: Started
        switch await startPassing(epoch: epoch) {
        case let .failure(failure): return .failure(failure)
        case let .success(started): first = started
        }
        let direct = first.apps.direct
        if let refusal = Self.directRefusal(direct, offered: first.apps.offeredConnections, scope: scope) {
            await stop(first.process)
            return .failure(.refused(refusal))
        }
        guard let list = direct.list else {
            await stop(first.process)
            return .failure(.refused(.unexpectedSetup("none of your apps could be offered")))
        }
        await stop(first.process)
        EngineLog.act.notice("""
        a ChatGPT act lists \(list.namespaces.count, privacy: .public) app(s) as direct tools \
        (\(first.apps.leftOutApps, privacy: .public) left out): one more process
        """)
        let final: Started
        switch await startPassing(epoch: epoch, namespaces: list, mayLearn: false) {
        case let .failure(failure): return .failure(failure)
        case let .success(started): final = started
        }
        guard final.apps.direct.list == list, final.apps.signature == first.apps.signature else {
            await stop(final.process)
            EngineLog.act.error("the process that takes the act's turns listed other apps or tools than discovery")
            return .failure(.refused(.unexpectedSetup("ChatGPT's apps changed while the act started")))
        }
        return .success(final)
    }

    /// Why the direct list cannot take the act's turns, or `nil`: more apps
    /// than one list holds, none of the user's own, or a connection the
    /// words named that is not one of them — never a built-in reached.
    static func directRefusal(_ direct: CodexDirectNamespaces.Plan, offered: [String],
                              scope: ActChatGPTScope) -> ActRefusal?
    {
        if direct.tooMany {
            return .unexpectedSetup("more of your apps are connected to ChatGPT than Glint can offer at once")
        }
        if let missing = scope.connections.first(where: { !offered.contains($0) }) {
            return .connectorNotReady(server: missing)
        }
        guard direct.list != nil else {
            return .unexpectedSetup("none of your apps could be offered")
        }
        return nil
    }

    // MARK: - The start

    /// Spawns and checks one process, learning a flag off with one respawn
    /// when that is all that fails and `mayLearn` allows it. The process is
    /// stopped on every failure. `namespaces` only for the process that
    /// takes the turns.
    func startPassing(epoch: Int, namespaces: CodexDirectNamespaces.List? = nil,
                      mayLearn startsLearning: Bool = true) async -> Result<Started, StartFailure>
    {
        var mayLearn = startsLearning
        while true {
            if let refusal = mayStillSpawn(epoch) { return .failure(.refused(refusal)) }
            let process: ActProcess
            switch await spawn(epoch: epoch, namespaces: namespaces) {
            case let .failure(refusal): return .failure(.refused(refusal))
            case let .success(spawned): process = spawned
            }
            let outcome = await preflight(process, epoch: epoch, mayLearn: mayLearn)
            switch outcome {
            case let .passed(started):
                process.phase = .conversation
                return .success(started)
            case .learned:
                await stop(process)
                mayLearn = false
                continue
            case let .failed(failure):
                await stop(process)
                return .failure(failure)
            }
        }
    }

    enum PreflightOutcome {
        case passed(Started)
        case learned
        case failed(StartFailure)
    }

    /// The `.act` pre-flight on `process` (the file header's order).
    func preflight(_ process: ActProcess, epoch: Int, mayLearn: Bool) async -> PreflightOutcome {
        let paths = configuration.paths
        let connection = process.connection
        let timeout = configuration.requestTimeout

        // initialize, and the version it names.
        let initialize = await connection.call(CodexProtocol.Method.initialize,
                                               params: CodexProtocol.initialize(clientVersion: configuration.clientVersion),
                                               timeout: timeout)
        if case .failure(.processEnded) = initialize, !cancelRequested {
            let named = await process.running.startupErrorNames(
                among: CodexRecipe.actStartupErrorWords(learned: configuration.learnStore.allLearned(),
                                                        slot: process.slot)
            )
            EngineLog.act.error("""
            codex ended at an act's start-up, naming \(named.sorted().joined(separator: ", "), privacy: .public)
            """)
            return .failed(.refused(named.isEmpty ? .couldNotStart("Codex stopped during its start-up check.")
                : .cliChanged))
        }
        process.running.closeStartupWindow()
        let initialized: JSONValue
        switch answer(initialize, of: CodexProtocol.Method.initialize) {
        case let .failure(refusal): return .failed(.refused(refusal))
        case let .success(value): initialized = value
        }
        let agent = initialized.text("userAgent")
        EngineLog.act.notice("codex user agent for an act: \(CodexProtocol.loggable(agent), privacy: .public)")
        guard let version = CodexProtocol.version(fromUserAgent: agent), EnginePause.isCLIVersion(version) else {
            return .failed(.refused(.cliChanged))
        }
        operationVersion = version
        lastVersion = version

        // The version pause (D11): before anything else is written.
        let store = configuration.learnStore
        if let pause = store.actPause() {
            if pause.holds(cliVersion: version, glintBuild: configuration.glintBuild) {
                EngineLog.act.error("""
                acting with ChatGPT is paused on Codex \(CodexProtocol.loggable(version), privacy: .public) \
                (\(pause.reason.rawValue, privacy: .public)): nothing more was written
                """)
                return .failed(.refused(.cliChanged))
            }
            store.setActPause(nil)
            EngineLog.act.notice("acting with ChatGPT's pause lifted: another Codex version or Glint build")
        }

        do {
            try await connection.notify(CodexProtocol.Method.initialized)
        } catch {
            return .failed(.refused(.processDied))
        }
        if let failure = await stillWanted(process, epoch: epoch) { return .failed(failure) }

        var answers = CodexPreflight.ActAnswers(initialize: initialized, requirements: .null, config: .null,
                                                skills: .null, hooks: .null, plugins: .null, account: .null,
                                                threadStart: .null, features: [], servers: [])
        let cwd = paths.workingDirectory
        let steps: [(String, JSONValue?, WritableKeyPath<CodexPreflight.ActAnswers, JSONValue>)] = [
            (CodexProtocol.Method.configRequirementsRead, nil, \.requirements),
            (CodexProtocol.Method.configRead, CodexProtocol.configRead(cwd: cwd), \.config),
            (CodexProtocol.Method.skillsList, CodexProtocol.cwds(cwd), \.skills),
            (CodexProtocol.Method.hooksList, CodexProtocol.cwds(cwd), \.hooks),
            (CodexProtocol.Method.pluginInstalled, CodexProtocol.cwds(cwd), \.plugins),
            (CodexProtocol.Method.accountRead, CodexProtocol.accountRead, \.account),
            (CodexProtocol.Method.threadStart,
             CodexProtocol.threadStart(cwd: cwd, developerInstructions: Self.developerInstructions, model: nil),
             \.threadStart),
        ]
        for (method, params, path) in steps {
            let outcome = await connection.call(method, params: params, timeout: timeout)
            if let failure = await stillWanted(process, epoch: epoch) { return .failed(failure) }
            switch answer(outcome, of: method) {
            case let .failure(refusal): return .failed(.refused(refusal))
            case let .success(value): answers[keyPath: path] = value
            }
        }
        guard let threadID = answers.threadStart["thread"]?.text("id") else {
            return .failed(.refused(.cliChanged))
        }

        // `codex_apps` starts after `thread/start`: its statuses come in order
        // with everything else the process says.
        if let failure = await waitForApps(process) { return .failed(failure) }

        var cursor: String?
        repeat {
            let page = await connection.call(CodexProtocol.Method.experimentalFeatureList,
                                             params: CodexProtocol.experimentalFeatures(threadID: threadID, cursor: cursor),
                                             timeout: timeout)
            if let failure = await stillWanted(process, epoch: epoch) { return .failed(failure) }
            switch answer(page, of: CodexProtocol.Method.experimentalFeatureList) {
            case let .failure(refusal): return .failed(.refused(refusal))
            case let .success(value):
                guard let data = value["data"]?.arrayValue else { return .failed(.refused(.cliChanged)) }
                answers.features += data
                cursor = value.text("nextCursor")
            }
        } while cursor != nil && answers.features.count < 10000
        cursor = nil
        repeat {
            let page = await connection.call(CodexProtocol.Method.mcpServerStatusList,
                                             params: CodexProtocol.actMcpServerStatus(threadID: threadID, cursor: cursor),
                                             timeout: timeout)
            if let failure = await stillWanted(process, epoch: epoch) { return .failed(failure) }
            switch answer(page, of: CodexProtocol.Method.mcpServerStatusList) {
            case let .failure(refusal): return .failed(.refused(refusal))
            case let .success(value):
                guard let data = value["data"]?.arrayValue else { return .failed(.refused(.cliChanged)) }
                answers.servers += data
                cursor = value.text("nextCursor")
            }
        } while cursor != nil && answers.servers.count < 1000

        // What the process said meanwhile — before the catalogue freezes.
        if let failure = drainPreflightEvents(process) { return .failed(failure) }

        let written = process.written
        let setting = CodexPreflight.ActSetting(
            paths: paths, expectations: CodexPreflight.ActExpectations(slot: process.slot,
                                                                       namespaces: process.namespaces),
            rules: CodexPreflight.actFeatureRules(forVersion: store.learned(forCLIVersion: version), written: written,
                                                  everSwitchedOff: store.everSwitchedOff()),
            switchedOffSkills: Set(CodexRecipe.disabledSkills + written.skills)
        )
        switch CodexPreflight.act(answers, setting: setting) {
        case let .pass(pass):
            EngineLog.act.notice("""
            a ChatGPT act passed its pre-flight on codex \(CodexProtocol.loggable(version), privacy: .public): \
            \(pass.catalogue.connections.count, privacy: .public) connection(s) of the user's own, \
            \(pass.catalogue.tools.count, privacy: .public) tool(s), \(pass.apps.leftOutApps, privacy: .public) \
            app(s) left out, \(pass.catalogue.resources, privacy: .public) resource(s) counted and never read, \
            a \(pass.plan.rawValue, privacy: .public) plan\(process.isDirect ? ", direct" : "", privacy: .public)
            """)
            if pass.apps.overrideUnread {
                EngineLog.act.notice("the catalogue's app names came in a shape Glint does not read: not trusted")
            }
            return .passed(Started(process: process, threadID: pass.thread.id, catalogue: pass.catalogue,
                                   plan: pass.plan, version: version, apps: pass.apps))
        case let .refuse(stop):
            EngineLog.act.error("a ChatGPT act's pre-flight refused: \(stop.reason, privacy: .public)")
            return .failed(.refused(Self.refusal(for: stop)))
        case let .mustStop(reason):
            recordPause(reason, version: version)
            return .failed(.refused(Self.refusal(for: reason)))
        case let .learnable(learned):
            guard mayLearn else {
                EngineLog.act.error("a ChatGPT act still found flags to learn after its one respawn")
                return .failed(.refused(.cliChanged))
            }
            store.record(learned, forCLIVersion: version)
            EngineLog.act.notice("""
            codex \(CodexProtocol.loggable(version), privacy: .public) turns on what Glint's act lists predate: \
            \(learned.features.count, privacy: .public) feature(s) and \(learned.skills.count, privacy: .public) \
            skill(s) switched off, then one respawn
            """)
            return .learned
        }
    }

    /// A pre-flight answer, or the refusal its absence is.
    func answer(_ outcome: JSONRPCOutcome, of method: String) -> Result<JSONValue, ActRefusal> {
        switch outcome {
        case let .success(value):
            return .success(value)
        case .failure(.timedOut):
            EngineLog.act.error("\(method, privacy: .public) went unanswered in an act's pre-flight")
            return .failure(.stalled)
        case .failure(.processEnded), .failure(.writeFailed), .failure(.cancelled):
            return .failure(cancelRequested ? .cancelled : .processDied)
        case .failure(.server), .failure(.malformedResponse), .failure(.notEncodable):
            EngineLog.act.error("\(method, privacy: .public) failed in an act's pre-flight")
            return .failure(.cliChanged)
        }
    }

    /// After each pre-flight await: still wanted (not shut down, not
    /// cancelled), and nothing the process said meanwhile ends the start.
    func stillWanted(_ process: ActProcess, epoch: Int) async -> StartFailure? {
        if epoch != stopEpoch || cancelRequested { return .refused(.cancelled) }
        return drainPreflightEvents(process)
    }

    /// Reads what is in the inbox now, in order, with the catalogue not yet
    /// frozen: an input that waits is answered at once (busy), a cancel ends
    /// the start, and an event is judged.
    func drainPreflightEvents(_ process: ActProcess) -> StartFailure? {
        while !inbox.isEmpty {
            let input = inbox.removeFirst()
            if let failure = preflightInput(input, process) { return failure }
        }
        return nil
    }

    /// Waits for `codex_apps` to say it is ready, reading the inbox.
    func waitForApps(_ process: ActProcess) async -> StartFailure? {
        if let failure = drainPreflightEvents(process) { return failure }
        if process.appsReady { return nil }
        let deadline = arm(configuration.appsReadyWait)
        while true {
            let input = await nextInput()
            if case let .timer(id) = input, id == deadline {
                EngineLog.act.error("codex_apps did not say it was ready in time")
                return .refused(.unexpectedSetup("ChatGPT's apps did not start in time"))
            }
            if let failure = preflightInput(input, process) { return failure }
            if process.appsReady { return nil }
        }
    }

    /// One input during the pre-flight.
    func preflightInput(_ input: Input, _ process: ActProcess) -> StartFailure? {
        switch input {
        case .cancel:
            return .refused(.cancelled)
        case let .ended(generation) where generation == process.generation:
            return .refused(cancelRequested ? .cancelled : .processDied)
        case let .event(event, generation) where generation == process.generation:
            return preflightEvent(event, process)
        case .send:
            answerStale(input, sendAnswer: .busy)
            return nil
        default:
            answerStale(input)
            return nil
        }
    }

    /// What the process says before any turn. `codex_apps`' start-up is
    /// what the start waits for; anything that is a tool, a request, an item
    /// or drift ends it — and an item that ran, or a call's progress, is
    /// breaker evidence.
    func preflightEvent(_ event: JSONRPCConnection.Event, _ process: ActProcess) -> StartFailure? {
        switch event {
        case let .notification(notification):
            let params = notification.params ?? .null
            let method = notification.method
            switch method {
            case "item/started", "item/completed":
                var ledger = CodexActLedger()
                let item = params["item"] ?? .null
                if method == "item/completed" {
                    if case let .appCall(call) = CodexActItemClass.classify(item),
                       case let .breaker(kind)? = ledger.completed(call)
                    {
                        return .ranUnasked(Self.violation(for: kind))
                    }
                    if case let .breaker(kind)? = ledger.completedOther(item) {
                        return .ranUnasked(Self.violation(for: kind))
                    }
                }
                if CodexActItemClass.classify(item) == .text { return nil }
                return .refused(.invariant("an item began before any turn"))
            default:
                break
            }
            switch CodexActNotice.classify(method, params: params, catalogueFrozen: false) {
            case let .startup(status):
                switch status {
                case CodexActWire.CatalogueSignal.ready:
                    process.appsReady = true
                case "failed", "cancelled":
                    EngineLog.act.error("codex_apps did not start (\(CodexProtocol.word(status), privacy: .public))")
                    return .refused(.unexpectedSetup("ChatGPT's apps did not start"))
                default:
                    break
                }
                return nil
            case .progress:
                return .ranUnasked(.progressWithoutAllow)
            case .tripwire:
                EngineLog.act.error("codex reported \(CodexProtocol.word(method), privacy: .public) before any turn")
                return .refused(.invariant("Codex reported something only a tool produces"))
            case .catalogueChanged, .readModes:
                return nil
            }
        case let .request(request, _, _):
            EngineLog.act.error("codex asked \(CodexProtocol.word(request.method), privacy: .public) before any turn")
            return .refused(.unexpectedRequest("a request before any turn"))
        case let .deferred(request, held):
            _ = held.answer(Self.cancelAnswer(request))
            return .refused(.unexpectedRequest("an approval before any turn"))
        case let .drift(drift):
            if case .malformedResponse = drift { return nil }
            return .refused(.protocolDrift(drift.kind))
        case .ignoredResponse:
            return nil
        }
    }

    /// A must-stop's version pause (D11): this Codex version, this Glint
    /// build. Nothing of the user's.
    func recordPause(_ reason: CodexActMustStop, version: String?) {
        guard let version = version ?? operationVersion else { return }
        configuration.learnStore.setActPause(CodexActPause(reason: reason, cliVersion: version,
                                                           glintBuild: configuration.glintBuild,
                                                           since: configuration.date()))
        EngineLog.act.error("""
        acting with ChatGPT paused on Codex \(CodexProtocol.loggable(version), privacy: .public): \
        \(reason.rawValue, privacy: .public)
        """)
    }
}
