//  CodexEngine+Session.swift — a Codex process and its threads: the spawn,
//  the pre-flight (the G1 analogue, `CodexPreflight`), a thread per
//  conversation, and what is ended with a process.
//
//  Every op here runs on the chain (ARCHITECTURE §3.4 G7) and checks, after
//  every answer it waits for, that the process it asked is still the live
//  one and that no `shutdown()` has come in between (the stop epoch): what
//  was read before an `await` may be stale after it (CLAUDE.md pattern 5).

import Foundation
import GlintCore

extension CodexEngine {
    /// Why a process was spawned. One spawned for a turn, or by `warm()`, is
    /// the warm process (ENGINES §3.8); one spawned only to answer a status,
    /// the models, the meter or a sign-in is torn down soon after
    /// (`controlIdleTeardown`) and becomes warm the moment a turn uses it.
    enum Purpose: Sendable { case control, conversation }

    /// How far a process's checks have gone (XR-17).
    enum Checked: Sendable, Equatable {
        case none
        /// `initialize` — `codexHome` is Glint's — and no managed policy: all
        /// a control process needs for the account, the models, the meter and
        /// a sign-in, and all it is trusted with.
        case control
        /// Every server check: what a thread, and so a turn, needs first.
        case full
    }

    /// A conversation's thread on the server.
    struct CodexThread: Sendable, Equatable {
        let id: String
        /// The system prompt it was started with, as `developerInstructions`.
        let system: String
        /// The model asked for — `Request.engineDefaultModel` for the
        /// server's own — which a request is compared against.
        let model: String
        /// The model the server reported it on.
        let serverModel: String?
        /// The version the server reported for it (`thread.cliVersion`).
        let cliVersion: String?
    }

    final class Session: ProcessSession {
        let connection: JSONRPCConnection
        let view: CodexProcess
        var purpose: Purpose
        /// How far its checks have gone. Until `.control` nothing but the
        /// pre-flight uses the process; until `.full` nothing but the
        /// account, the models, the meter and a sign-in (XR-17).
        var checked = Checked.none
        /// Every server check passed: a thread may be started on it.
        var verified: Bool { checked == .full }
        /// The account, the models, the meter and a sign-in may be asked.
        var answersControl: Bool { checked != .none }
        /// The server checks have run and nothing has used them yet: the
        /// spawn's, which its first thread need not repeat — only when the
        /// spawn was for that conversation, in the same op. Never on a
        /// control spawn (XR-17). A control process can live for the whole of
        /// Choose your AI (each status re-arms its teardown), so a turn that
        /// later uses it checks again: a config edited meanwhile is caught
        /// (the 2026-10-06 review).
        var serverChecksFresh = false
        /// The conversation's thread, once started and checked.
        var thread: CodexThread?
        /// What this spawn's `config.toml` switched off beyond Glint's own
        /// lists: every version's learned names (`CodexLearnStore.allLearned`).
        let written: CodexLearned
        /// Whether a check on this process may learn (§5.1): not on the one a
        /// learn's restart spawned, whose checks must pass as they are.
        let mayLearn: Bool
        /// Spawned with `--strict-config` (XR-7).
        let strictConfig: Bool
        /// Spawned without it because the one before died at start-up with
        /// it (XR-7): once its checks pass, the version it names keeps it off.
        let droppedStrictConfig: Bool
        /// Bundled skills `skills/list` reported enabled that a learn may
        /// switch off — decided once a thread names the version
        /// (`startThread`). A process with any is never used for a turn.
        var learnableSkills: [String] = []
        /// The version `initialize`'s `userAgent` named, then the one its
        /// last `thread/start` named: what a stop on it is worded by.
        var reportedVersion: String?
        /// `model/list` has been read on it (MD-2: on every spawn).
        var modelsRead = false
        /// Its `account/read` has said a ChatGPT subscription is signed in
        /// (XR-22): until then a thread on it carries only Glint's own
        /// prompt. `account/updated` clears it.
        var accountVerified = false
        /// The rules its passing thread's features were held to, for a
        /// `configWarning`'s re-check (XR-15).
        var featureRules: CodexPreflight.FeatureRules?
        /// Reads the connection's events and hands them to the engine.
        var events: Task<Void, Never>?

        init(generation: Int, view: CodexProcess, connection: JSONRPCConnection, purpose: Purpose,
             written: CodexLearned = .none, mayLearn: Bool = true, strictConfig: Bool = true,
             droppedStrictConfig: Bool = false)
        {
            self.view = view
            self.connection = connection
            self.purpose = purpose
            self.written = written
            self.mayLearn = mayLearn
            self.strictConfig = strictConfig
            self.droppedStrictConfig = droppedStrictConfig
            super.init(generation: generation, process: view)
        }
    }

    // MARK: - Readying a session

    /// A turn's session: the process, passed; then a thread for the request's
    /// system prompt and model — the one there, if it was started for the
    /// same, or a new one (ARCHITECTURE §3.3: a new conversation when either
    /// changes; effort travels with each turn).
    func prepareSession(for request: Request, epoch stopEpoch: Int) async throws {
        let model = request.model == Request.engineDefaultModel ? warmModel : request.model
        let session = try await ensureProcess(.conversation, epoch: stopEpoch)
        if let thread = session.thread, thread.system == request.system, thread.model == model {
            try await recheckAfterAccountUpdated(on: session, epoch: stopEpoch)
            return
        }
        if session.thread != nil {
            await dropThread(of: session)
            try stillCurrent(session, epoch: stopEpoch)
        }
        do {
            try await startThreadLearning(on: session, system: request.system, model: model, epoch: stopEpoch)
        } catch let error as EngineError where error.kind == .notSignedIn {
            // Nothing to keep warm until the user signs in: the process stays
            // only as long as a control process would. After a learn's
            // restart it is the new process.
            if let live = self.session, live.thread == nil {
                live.purpose = .control
                scheduleControlTeardown(live)
            }
            throw error
        }
    }

    /// `account/updated` on a process whose thread is kept — before the
    /// conversation's next first turn, or a follow-up (`prepareFollowUp`):
    /// the account is asked again before anything of the user's is written
    /// to the process (XR-22), and the models, cleared with it, are read
    /// again (MD-2). Nothing when neither was cleared. A new thread does
    /// both in `startThread`.
    func recheckAfterAccountUpdated(on session: Session, epoch stopEpoch: Int) async throws {
        if !session.accountVerified {
            EngineLog.codex.notice("the account changed since the thread started: asking it again before the turn")
            try await requireSubscription(on: session, epoch: stopEpoch)
        }
        if !session.modelsRead {
            await loadModels(on: session)
            try stillCurrent(session, epoch: stopEpoch)
        }
    }

    /// `startThread`, and the one restart a learn earns (§5.1): the process
    /// that reported something Glint may switch off has been ended unused, a
    /// new one is spawned whose `config.toml` switches it off, and every check
    /// runs again on it — the same checks, which there may not learn again
    /// (`Session.mayLearn`), so they pass as they are or refuse. Returns the
    /// session the thread is on.
    @discardableResult
    func startThreadLearning(on session: Session, system: String, model: String,
                             epoch stopEpoch: Int) async throws -> Session
    {
        do {
            try await startThread(on: session, system: system, model: model, epoch: stopEpoch)
            return session
        } catch let restart as CodexLearnRestart {
            try stillWanted(stopEpoch)
            EngineLog.codex.notice("""
            restarting codex once with what \(CodexProtocol.loggable(restart.version), privacy: .public) \
            taught switched off
            """)
            // A conversation's spawn runs its server checks in this op, for
            // this thread; a control one leaves them to the thread (XR-17).
            let fresh = try await spawn(session.purpose, epoch: stopEpoch, mayLearn: false)
            do {
                try await startThread(on: fresh, system: system, model: model, epoch: stopEpoch)
            } catch is CodexLearnRestart {
                // Never: a process that may not learn refuses instead.
                throw refuse(.cliChanged("Codex reported something new again after Glint switched it off"),
                             session: fresh)
            }
            return fresh
        }
    }

    /// The live process if it may be used for `purpose`, else a new one. A
    /// control process is used for a conversation too: its thread runs every
    /// server check first, as it never ran them (XR-17).
    func ensureProcess(_ purpose: Purpose, epoch stopEpoch: Int) async throws -> Session {
        if let session, session.process.isRunning, session.answersControl {
            if purpose == .conversation, session.purpose == .control {
                session.purpose = .conversation
                scheduleIdleTeardown()
            }
            return session
        }
        if let session {
            // Not running, or never passed: not one to reuse.
            await shutdownSession(session)
        }
        return try await spawn(purpose, epoch: stopEpoch)
    }

    // MARK: - The spawn and the pre-flight

    /// A new process. A conversation's runs every server check here; a
    /// control process only `initialize` and the managed policy (XR-17).
    ///
    /// `--strict-config` is a comfort flag (XR-7, S2-5): what holds Glint's
    /// config to its word is the live checks — every flag reported off, web
    /// search reported disabled, the skills reported disabled. A spawn
    /// leaves it off when the version the last spawn named has dropped it.
    /// One that dies at start-up, before answering `initialize`, is judged
    /// by whether its stderr named one of Glint's own words
    /// (`CodexStartupDeath.verdict`): with the flag, it is spawned once more
    /// without it, and when that one's server checks all pass, the version
    /// it names keeps it off; without the flag, it refuses in the changed
    /// words. One that named nothing of Glint's — a binary killed at exec,
    /// one built for a newer macOS, a broken shim — is the stop it always
    /// was: "Codex stopped during its start-up check", no second spawn,
    /// nothing recorded.
    private func spawn(_ purpose: Purpose, epoch stopEpoch: Int, mayLearn: Bool = true,
                       afterStrictDeath: Bool = false) async throws -> Session
    {
        try await waitBeforeSpawning(epoch: stopEpoch)
        let located = try await locate()
        try stillWanted(stopEpoch)
        let captured = await shell.environment()
        try stillWanted(stopEpoch)
        let store = configuration.learnStore
        let expected = store.versions().lastSeen
        let strict = !afterStrictDeath
            && !(expected.map { store.comforts(forCLIVersion: $0).contains(.noStrictConfig) } ?? false)
        // Every version's learned names: a spawn does not know its version
        // until `thread/start` names it (`CodexLearnStore.allLearned`).
        let written = store.allLearned()
        do {
            try CodexRecipe.prepare(configuration.paths, learned: written)
        } catch let error as EngineError {
            throw error
        } catch {
            throw EngineError(kind: .processDied, message: "Codex's folders could not be prepared: \(error)")
        }
        let spec = CodexRecipe.spawn(executable: located.url, paths: configuration.paths, captured: captured,
                                     strictConfig: strict)
        let process: any RunningProcess
        do {
            process = try host.launch(spec)
        } catch {
            throw EngineError(kind: .notInstalled, message: "codex could not be started: \(error)")
        }
        let view = CodexProcess(process)
        let connection = JSONRPCConnection(process: process, label: processName, timer: configuration.callTimer,
                                           answering: CodexProtocol.answer)
        let session = installSession { generation in
            Session(generation: generation, view: view, connection: connection, purpose: purpose,
                    written: written, mayLearn: mayLearn, strictConfig: strict,
                    droppedStrictConfig: afterStrictDeath)
        }
        connections[session.generation] = connection
        let generation = session.generation
        // Strong, like the core's reader: the engine lives while its process
        // does. The view's output ends only once every event is handled, so
        // the core hears of the end after the last of them (file header).
        session.events = Task {
            for await event in connection.events {
                self.handle(event, generation: generation)
            }
            view.finishOutput()
        }
        EngineLog.codex.notice("""
        spawned codex (\(located.source.rawValue, privacy: .public)) pid \(process.processIdentifier, privacy: .public) \
        for \(purpose == .control ? "control" : "a conversation", privacy: .public)
        """)
        if !strict {
            EngineLog.codex.notice("codex pid \(process.processIdentifier, privacy: .public) runs without --strict-config")
        }
        do {
            try await runControlChecks(on: session, epoch: stopEpoch)
        } catch is CodexStartupDeath {
            let named = await view.startupErrorNames(among: CodexRecipe.startupErrorWords(learned: written))
            try stillWanted(stopEpoch)
            // Glint's own constants, never the CLI's text.
            let words = named.sorted().joined(separator: ", ")
            switch CodexStartupDeath.verdict(strictConfig: strict, named: named) {
            case .withoutStrictConfig:
                EngineLog.codex.error("""
                codex ended at start-up with --strict-config, before answering initialize, naming \
                \(words, privacy: .public); spawning it once without, and every live check decides
                """)
                return try await spawn(purpose, epoch: stopEpoch, mayLearn: mayLearn, afterStrictDeath: true)
            case .codexChanged:
                throw refuse(.cliChanged("Codex ended at start-up without --strict-config, naming \(words)"),
                             session: session)
            case .stopped:
                EngineLog.codex.error("""
                codex ended at start-up \(strict ? "with" : "without", privacy: .public) --strict-config, \
                before answering initialize, naming nothing of Glint's
                """)
                if let refusal = core.refusal { throw refusal }
                throw EngineError(kind: .processDied, message: "Codex stopped during its start-up check.")
            }
        }
        if strict == false, !afterStrictDeath, let reported = session.reportedVersion, reported != expected {
            // Chosen by the last version seen, and this one is another: it
            // runs without the comfort flag, every live check still holding
            // it; the next spawn takes the flag again.
            EngineLog.codex.notice("""
            codex \(CodexProtocol.loggable(reported), privacy: .public) was spawned without --strict-config, which \
            only \(CodexProtocol.loggable(expected), privacy: .public) dropped; its live checks hold it
            """)
        }
        if purpose == .conversation || afterStrictDeath {
            try await runServerChecks(on: session, epoch: stopEpoch, requirements: false)
            session.serverChecksFresh = purpose == .conversation
        }
        if afterStrictDeath, let version = session.reportedVersion {
            // Every server check passed without the flag: this version keeps
            // it off (XR-7). The thread's checks still run before anything
            // of the user's.
            store.record(.noStrictConfig, forCLIVersion: version)
            EngineLog.codex.notice("""
            codex \(CodexProtocol.loggable(version), privacy: .public) passes its server checks without \
            --strict-config: it is left off on that version
            """)
        }
        core.consecutiveDeaths = 0
        switch purpose {
        case .conversation: scheduleIdleTeardown()
        case .control: scheduleControlTeardown(session)
        }
        return session
    }

    /// `CLILocator` for `codex`, its failures as the kinds the UI routes on.
    func locate() async throws -> CLILocator.Located {
        switch await locator.locate(.codex) {
        case let .success(found):
            return found
        case let .failure(failure):
            switch failure {
            case .loginShellTimedOut, .loginShellFailed:
                // The CLI may be on a PATH only the login shell knows; the
                // shell did not answer, which is not "not installed"
                // (ENGINES §3.2).
                let message = if case let .error(text) = failure.engineStatus { text } else { "\(failure)" }
                throw EngineError(kind: .shellUnavailable, message: message)
            case .notFound, .loginShellNotWired:
                throw EngineError(kind: .notInstalled, message: String(describing: failure))
            }
        }
    }

    /// What every process needs before anything is asked of it (XR-17):
    /// `initialize`, whose `codexHome` must be Glint's, then `initialized`,
    /// then no managed policy. A process that ends before answering
    /// `initialize` throws `CodexStartupDeath`, for `spawn` to read.
    func runControlChecks(on session: Session, epoch stopEpoch: Int) async throws {
        let paths = configuration.paths
        let asked = ContinuousClock.now
        let outcome = await session.connection.call(CodexProtocol.Method.initialize,
                                                    params: CodexProtocol.initialize(clientVersion: configuration.clientVersion),
                                                    timeout: configuration.requestTimeout)
        logCheck(CodexProtocol.Method.initialize, outcome, on: session, since: asked)
        switch outcome {
        case .failure(.processEnded), .failure(.writeFailed):
            // Ended before it said anything: at start-up (XR-7). A shutdown
            // in between is not a death.
            try stillWanted(stopEpoch)
            throw CodexStartupDeath()
        default:
            // It answered, or will never be read as a start-up death: what
            // its stderr said goes, before anything else is written to it.
            session.view.closeStartupWindow()
        }
        let answer = try await interpret(outcome, of: CodexProtocol.Method.initialize, on: session, epoch: stopEpoch)
        if let failure = CodexPreflight.initialize(answer, codexHome: paths.codexHome) {
            throw refuse(failure, session: session)
        }
        // The version Codex names itself by, logged on every spawn (G11):
        // version-pinned, not feature-detected (ENGINES §4.6).
        let agent = answer.text("userAgent")
        EngineLog.codex.notice("codex user agent \(CodexProtocol.loggable(agent), privacy: .public)")
        if let version = CodexProtocol.version(fromUserAgent: agent) {
            session.reportedVersion = version
            configuration.learnStore.recordSeen(cliVersion: version)
        }
        do {
            try await session.connection.notify(CodexProtocol.Method.initialized)
        } catch {
            try stillCurrent(session, epoch: stopEpoch)
            throw EngineError(kind: .processDied, message: "Codex stopped during its start-up check.")
        }
        let requirements = try await check(on: session, CodexProtocol.Method.configRequirementsRead, nil,
                                           epoch: stopEpoch)
        if let failure = CodexPreflight.requirements(requirements) { throw refuse(failure, session: session) }
        if session.checked == .none { session.checked = .control }
    }

    /// The process-level pre-flight a thread needs: the managed policy —
    /// unless the control checks have just read it in the same op — the
    /// effective config and its layers, the skills, the hooks and the
    /// plugins. A failure refuses: nothing is sent, the process goes, and
    /// the refusal lasts until a respawn passes.
    func runServerChecks(on session: Session, epoch stopEpoch: Int, requirements readAgain: Bool = true) async throws {
        let paths = configuration.paths
        if readAgain {
            let requirements = try await check(on: session, CodexProtocol.Method.configRequirementsRead, nil,
                                               epoch: stopEpoch)
            if let failure = CodexPreflight.requirements(requirements) { throw refuse(failure, session: session) }
        }

        let config = try await check(on: session, CodexProtocol.Method.configRead,
                                     CodexProtocol.configRead(cwd: paths.workingDirectory), epoch: stopEpoch)
        if let failure = CodexPreflight.config(config, configFile: paths.configFile) {
            throw refuse(failure, session: session)
        }
        let unknownLayers = CodexPreflight.unknownLayerTypes(config)
        if !unknownLayers.isEmpty {
            // Tolerated because each said it holds nothing (XR-10); named for
            // the owner's read.
            EngineLog.codex.notice("""
            config/read on pid \(session.process.processIdentifier, privacy: .public): empty config layers of a \
            type Glint does not know (\(unknownLayers.joined(separator: ", "), privacy: .public))
            """)
        }
        let skills = try await check(on: session, CodexProtocol.Method.skillsList,
                                     CodexProtocol.cwds(paths.workingDirectory), epoch: stopEpoch)
        // A bundled skill Glint's list predates is learnable once a thread
        // names the version (XR-5); any other enabled skill refuses (XR-6).
        let switchedOffSkills = Set(CodexRecipe.disabledSkills + session.written.skills)
        switch CodexPreflight.skillCheck(skills, cwd: paths.workingDirectory, codexHome: paths.codexHome,
                                         switchedOff: switchedOffSkills)
        {
        case .passed:
            session.learnableSkills = []
        case let .learnable(names):
            session.learnableSkills = names
            EngineLog.codex.notice("""
            skills/list on pid \(session.process.processIdentifier, privacy: .public): \(names.count, privacy: .public) \
            bundled skills enabled that Glint's list predates (\(names.map(CodexProtocol.word).joined(separator: ", "), privacy: .public))
            """)
        case let .refused(failure):
            throw refuse(.cliChanged(failure), session: session)
        }

        let hooks = try await check(on: session, CodexProtocol.Method.hooksList,
                                    CodexProtocol.cwds(paths.workingDirectory), epoch: stopEpoch)
        if let failure = CodexPreflight.hooks(hooks, cwd: paths.workingDirectory) {
            throw refuse(failure, session: session)
        }

        let plugins = try await check(on: session, CodexProtocol.Method.pluginInstalled,
                                      CodexProtocol.cwds(paths.workingDirectory), epoch: stopEpoch)
        if let failure = CodexPreflight.plugins(plugins) { throw refuse(failure, session: session) }
        session.checked = .full
    }

    /// One pre-flight call's answer — or why there is none, as what the
    /// turn waiting on the pre-flight ends with.
    private func check(on session: Session, _ method: String, _ params: JSONValue?,
                       epoch stopEpoch: Int) async throws -> JSONValue
    {
        let asked = ContinuousClock.now
        let outcome = await session.connection.call(method, params: params, timeout: configuration.requestTimeout)
        logCheck(method, outcome, on: session, since: asked)
        return try await interpret(outcome, of: method, on: session, epoch: stopEpoch)
    }

    /// Against `requestTimeout` (ENGINES §4.9 item 6). The method is Glint's
    /// own constant.
    private func logCheck(_ method: String, _ outcome: JSONRPCOutcome, on session: Session,
                          since asked: ContinuousClock.Instant)
    {
        EngineLog.codex.notice("""
        pre-flight \(method, privacy: .public) on pid \(session.process.processIdentifier, privacy: .public): \
        \(CodexProtocol.shape(of: outcome), privacy: .public) after \
        \(EngineLog.milliseconds(since: asked), privacy: .public) ms
        """)
    }

    private func interpret(_ outcome: JSONRPCOutcome, of method: String, on session: Session,
                           epoch stopEpoch: Int) async throws -> JSONValue
    {
        try stillCurrent(session, epoch: stopEpoch)
        switch outcome {
        case let .success(answer):
            return answer
        case .failure(.timedOut):
            // Not left running: a late answer must not be read as anything.
            await shutdownSession(session)
            throw EngineError(kind: .processDied, message: "Codex did not answer its start-up check (\(method)).")
        case let .failure(.server(error)):
            // A check the server will not answer is a check that has not
            // passed: nothing is sent (G1). Glint asks as the schema says, so
            // a refusal means the protocol moved.
            throw refuse(.cliChanged("\(method) could not be checked (error \(error.code))"), session: session)
        case let .failure(.malformedResponse(problem)):
            throw refuse(.cliChanged("\(method) was answered in a shape Glint cannot read (\(problem.rawValue))"),
                         session: session)
        case .failure(.notEncodable):
            throw EngineError(kind: .protocolDrift, message: "\(method) could not be encoded.")
        case .failure(.processEnded), .failure(.writeFailed), .failure(.cancelled):
            if let refusal = core.refusal { throw refusal }
            throw EngineError(kind: .processDied, message: "Codex stopped during its start-up check.")
        }
    }

    /// After every answer the pre-flight waits for: the process it asked is
    /// still the live one, and nothing has stopped the engine since.
    func stillCurrent(_ session: Session, epoch stopEpoch: Int) throws {
        try stillWanted(stopEpoch)
        guard self.session === session, !session.ended else {
            // Ended under the pre-flight: by a refusal — a tripwire on the
            // way — whose error is the answer, or by its own death.
            if let refusal = core.refusal { throw refusal }
            throw EngineError(kind: .processDied, message: "Codex stopped during its start-up check.")
        }
    }

    /// A check failed: G1's refusal (ARCHITECTURE §3.5 step 4). Nothing of
    /// the user's reaches the process — the turn waiting on the pre-flight
    /// is ended with this error by the core — the process goes, and every
    /// later turn is refused until a respawn passes. The words are the
    /// stop's (`CodexStop`), against the version the process named.
    func refuse(_ stop: CodexStop, session: Session) -> EngineError {
        let error = stopError(stop, version: session.reportedVersion)
        // One value, so the line reads as OWNER-CHECKS item 37 names it.
        let said = "\(stop.reason) (\(error.kind))"
        EngineLog.codex.error("pre-flight failed: \(said, privacy: .public)")
        core.refusal = error
        refusedAt = configuration.now()
        detach(session)
        return error
    }

    /// The error a stop on a Codex reporting `version` ends with: a safety
    /// refusal on a version other than the last that completed a turn is
    /// worded as Codex having changed (`CodexStop.versionChanged`, R8).
    func stopError(_ stop: CodexStop, version: String?) -> EngineError {
        let changed = CodexStop.versionChanged(version,
                                               lastCompleted: configuration.learnStore.versions().lastCompleted)
        return stop.engineError(versionChanged: changed)
    }

    /// The pause a Codex reporting `version` is held by (XR-14), if any. One
    /// recorded for another version or another Glint build is lifted here,
    /// and logged — but only where `mayLift`: by the version `thread/start`
    /// named. The check before `thread/start` reads the version from
    /// `initialize`'s user agent, a string of another shape, and only ever
    /// holds (lane C's review, R3): a user agent that named a version other
    /// than the paused one must not lift the pause before the thread itself
    /// has said which Codex it is.
    func pausedStop(for version: String?, mayLift: Bool) -> CodexStop? {
        let store = configuration.learnStore
        guard let pause = store.pause() else { return nil }
        if pause.holds(cliVersion: version, glintBuild: configuration.glintBuild) { return pause.stop }
        guard mayLift else { return nil }
        store.setPause(nil)
        EngineLog.codex.notice("""
        lifted the pause on ChatGPT answers (\(pause.reason.rawValue, privacy: .public) on codex \
        \(CodexProtocol.loggable(pause.cliVersion), privacy: .public)): Codex or Glint has updated
        """)
        return nil
    }

    // MARK: - Threads

    /// A new thread for a conversation, and the checks only a thread can
    /// answer: what `thread/start` reports it set, the enabled features as
    /// that thread's config computes them, its MCP servers and its apps —
    /// then the account (XR-22: it gates only `turn/start`, so a signed-out
    /// Codex still reaches every other check). The server checks run again
    /// first unless this conversation's own spawn has just run them
    /// (`serverChecksFresh`) — config is re-read per thread
    /// (`experimentalFeature/list`'s "refreshed config"), so a file edited
    /// since the spawn is caught here.
    ///
    /// Until this process has read a signed-in account, a thread on it
    /// carries only Glint's own prompt — nothing of the user's reaches a
    /// signed-out process — and so does one with a skill to learn (S2-16).
    /// When the request's prompt is another, that checking thread is dropped
    /// once the account passes, and the conversation's thread is started
    /// with it and checked again.
    func startThread(on session: Session, system: String, model: String, epoch stopEpoch: Int) async throws {
        if !session.serverChecksFresh {
            try await runServerChecks(on: session, epoch: stopEpoch)
        }
        session.serverChecksFresh = false
        // MD-2: the list is read on every spawn — the effort mapping and the
        // model asked for need this process's own.
        if !session.modelsRead {
            await loadModels(on: session)
            try stillCurrent(session, epoch: stopEpoch)
        }
        if let version = session.reportedVersion, let paused = pausedStop(for: version, mayLift: false) {
            throw refuse(paused, session: session)
        }
        let asked = askedModel(model)
        let own = PromptBuilder.systemPrompt()
        let checksFirst = !session.accountVerified || !session.learnableSkills.isEmpty
        let checked = try await openThread(on: session, instructions: checksFirst ? own : system, model: asked,
                                           epoch: stopEpoch)
        do {
            try await requireSubscription(on: session, epoch: stopEpoch)
        } catch {
            if self.session === session { await unsubscribe(checked.id, on: session) }
            throw error
        }
        var thread = checked
        if checksFirst, system != own {
            await unsubscribe(checked.id, on: session)
            try stillCurrent(session, epoch: stopEpoch)
            thread = try await openThread(on: session, instructions: system, model: asked, epoch: stopEpoch)
        }
        session.thread = CodexThread(id: thread.id, system: system, model: model, serverModel: thread.model,
                                     cliVersion: thread.cliVersion)
        // A new thread is a new conversation (ENGINES §3.6).
        core.conversation += 1
    }

    /// The model a thread asks for: none for the server's default, the
    /// request's otherwise — or, by `model/list`, none when the list is
    /// empty, and a retired model's successor (`CodexModel.substitute`).
    private func askedModel(_ model: String) -> String? {
        guard model != Request.engineDefaultModel else { return nil }
        let asked = CodexModel.substitute(model, in: models, now: configuration.date())
        if asked != model {
            EngineLog.codex.notice("""
            the model asked for is \(self.models?.isEmpty == true ? "not listed: the list is empty" : "retired", privacy: .public); \
            asking for \(asked.map { CodexProtocol.loggable($0) } ?? "Codex's default", privacy: .public)
            """)
        }
        return asked
    }

    /// One `thread/start` with `instructions` and every check only a thread
    /// answers; a learn, or the refusal. A thread that passes lifts the
    /// refusal (ARCHITECTURE §3.5) and is the last passing version, before
    /// the account is asked: a signed-out Codex that passes every safety
    /// check is not one to keep refusing.
    private func openThread(on session: Session, instructions: String, model asked: String?,
                            epoch stopEpoch: Int) async throws -> CodexPreflight.StartedThread
    {
        let paths = configuration.paths
        let started = try await check(on: session, CodexProtocol.Method.threadStart,
                                      CodexProtocol.threadStart(cwd: paths.workingDirectory,
                                                                developerInstructions: instructions,
                                                                model: asked),
                                      epoch: stopEpoch)
        let thread: CodexPreflight.StartedThread
        switch CodexPreflight.threadStart(started, cwd: paths.workingDirectory, model: asked, listed: models) {
        case let .success(passed): thread = passed
        case let .failure(failure): throw refuse(failure.stop, session: session)
        }
        if let version = thread.cliVersion { session.reportedVersion = version }
        EngineLog.codex.notice("""
        thread \(CodexProtocol.loggable(thread.id), privacy: .public) on codex \
        \(CodexProtocol.loggable(thread.cliVersion), privacy: .public), \
        model \(CodexProtocol.loggable(thread.model), privacy: .public) \
        (\(thread.modelEcho.rawValue, privacy: .public) to the one asked)
        """)
        if thread.modelEcho == .other {
            // XR-23: never refused; the owner's amber read.
            EngineLog.codex.error("thread/start reported a model the list does not tie to the one asked for")
        }
        if !CodexRecipe.isTested(cliVersion: thread.cliVersion) {
            EngineLog.codex.notice("""
            codex \(CodexProtocol.loggable(thread.cliVersion), privacy: .public) is not the tested \
            \(CodexRecipe.testedVersion, privacy: .public): the pre-flight's lists are that version's; \
            what this one turns on is switched off where Glint may, and anything else is refused
            """)
        }
        if let paused = pausedStop(for: thread.cliVersion, mayLift: true) { throw refuse(paused, session: session) }
        let store = configuration.learnStore
        let forVersion = thread.cliVersion.flatMap { EnginePause.isCLIVersion($0) ? store.learned(forCLIVersion: $0) : nil }
            ?? .none
        let rules = CodexPreflight.FeatureRules.read(forVersion: forVersion, written: session.written,
                                                     everSwitchedOff: store.everSwitchedOff())
        let features = try await checkThread(thread.id, on: session, rules: rules, epoch: stopEpoch)
        var learnableFeatures: [String] = []
        if case let .learnable(names) = features.outcome { learnableFeatures = names }
        let toLearn = CodexLearned(features: learnableFeatures, skills: session.learnableSkills)
        if !toLearn.isEmpty {
            throw learnOrRefuse(toLearn, reason: features.refusal ?? "a Codex skill is enabled",
                                version: thread.cliVersion, on: session)
        }
        let adaptation = CodexAdaptation(cliVersion: thread.cliVersion, learnedOff: forVersion,
                                         keptAtDefault: features.keptAtDefault, removedByStage: features.removedByStage,
                                         restarted: !session.mayLearn, goneSinceLearned: features.goneSinceLearned)
        lastAdaptation = adaptation
        if !adaptation.isQuiet {
            // Schema words only (`CodexProtocol.word`): what the owner's amber
            // read needs, and nothing a server could put in a name.
            func list(_ names: [String]) -> String {
                names.isEmpty ? "none" : names.map(CodexProtocol.word).joined(separator: ", ")
            }
            EngineLog.codex.notice("""
            codex \(CodexProtocol.loggable(thread.cliVersion), privacy: .public) adapted: switched off \
            \(list(forVersion.features), privacy: .public); bundled skills switched off \
            \(list(forVersion.skills), privacy: .public); left at Codex's default \
            \(list(adaptation.keptAtDefault), privacy: .public); allowed at stage removed \
            \(list(adaptation.removedByStage), privacy: .public)
            """)
        }
        if !adaptation.goneSinceLearned.isEmpty {
            // R5: one line of its own, so the watch can read it as amber.
            EngineLog.codex.notice("""
            codex \(CodexProtocol.loggable(thread.cliVersion), privacy: .public) no longer has \
            \(adaptation.goneSinceLearned.joined(separator: ", "), privacy: .public), which Glint switched off on an \
            earlier Codex: reported, not refused
            """)
        }
        session.featureRules = rules
        if let version = thread.cliVersion { store.recordPassing(cliVersion: version) }
        // A process that passed every check lifts the refusal (ARCHITECTURE
        // §3.5).
        core.refusal = nil
        refusedAt = nil
        return thread
    }

    /// The account check: a ChatGPT subscription is signed in, or the error
    /// that says why not — signed out, the card's sign-in case; another kind
    /// of account, which Glint never uses; or an answer it cannot read,
    /// which refuses.
    func requireSubscription(on session: Session, epoch stopEpoch: Int) async throws {
        let account = try await check(on: session, CodexProtocol.Method.accountRead, CodexProtocol.accountRead,
                                      epoch: stopEpoch)
        switch CodexPreflight.account(account) {
        case .signedIn:
            session.accountVerified = true
        case .notSignedIn:
            throw EngineError(kind: .notSignedIn, message: "Codex is not signed in to ChatGPT.")
        case let .notSubscription(type):
            throw EngineError(kind: .invariantFailed, message: CodexPreflight.notSubscriptionMessage(type))
        case .unreadable:
            throw refuse(.cliChanged("account/read was answered in a shape Glint cannot read"), session: session)
        }
    }

    /// A check found only what a learn may switch off (`CodexLearn`): it is
    /// remembered for the thread's version and the process is ended unused,
    /// for one restart (`startThreadLearning`) — or, where no learn may run,
    /// it is the refusal it was before learning existed. Never without a
    /// version the thread named, never on the process a learn restarted, and
    /// never again on a version whose restart still found something new.
    private func learnOrRefuse(_ learned: CodexLearned, reason: String, version: String?,
                               on session: Session) -> Error
    {
        guard let version, EnginePause.isCLIVersion(version) else {
            return refuse(.cliChanged(reason), session: session)
        }
        guard session.mayLearn, !exhaustedLearnVersions.contains(version) else {
            if !session.mayLearn { exhaustedLearnVersions.insert(version) }
            return refuse(.cliChanged(reason), session: session)
        }
        configuration.learnStore.record(learned, forCLIVersion: version)
        EngineLog.codex.notice("""
        codex \(CodexProtocol.loggable(version), privacy: .public) turns on what Glint's lists predate; \
        switching off \(learned.features.count, privacy: .public) features \
        (\(learned.features.map(CodexProtocol.word).joined(separator: ", "), privacy: .public)) and \
        \(learned.skills.count, privacy: .public) bundled skills \
        (\(learned.skills.map(CodexProtocol.word).joined(separator: ", "), privacy: .public)), then one restart
        """)
        detach(session)
        return CodexLearnRestart(version: version)
    }

    /// The checks only a thread answers, each read whole — every page. The
    /// feature check is returned when it passed or found only what a learn
    /// may switch off; the MCP servers and apps must pass either way.
    private func checkThread(_ threadID: String, on session: Session, rules: CodexPreflight.FeatureRules,
                             epoch stopEpoch: Int) async throws -> CodexPreflight.FeatureCheck
    {
        let features = try await readFeatures(threadID, on: session, epoch: stopEpoch)
        let featureCheck = CodexPreflight.featureCheck(features, rules: rules)
        if case let .refused(failure) = featureCheck.outcome { throw refuse(.cliChanged(failure), session: session) }
        // What the thread runs with, for the owner's log read: the nine
        // removed-stage flags are allowed by stage alone (ENGINES §4.9
        // item 2).
        let reported = CodexPreflight.enabledFeatures(features)
        EngineLog.codex.notice("""
        thread \(CodexProtocol.loggable(threadID), privacy: .public) on pid \
        \(session.process.processIdentifier, privacy: .public): \(features.count, privacy: .public) features \
        reported, \(reported.enabled.count, privacy: .public) enabled \
        (\(reported.enabled.joined(separator: ", "), privacy: .public)); at stage removed: \
        \(reported.removed.isEmpty ? "none" : reported.removed.joined(separator: ", "), privacy: .public)
        """)

        var cursor: String?
        repeat {
            let page = try await check(on: session, CodexProtocol.Method.mcpServerStatusList,
                                       CodexProtocol.mcpServerStatus(threadID: threadID, cursor: cursor),
                                       epoch: stopEpoch)
            if let failure = CodexPreflight.mcpServers(page) { throw refuse(failure, session: session) }
            cursor = page.text("nextCursor")
        } while cursor != nil

        let apps = try await check(on: session, CodexProtocol.Method.appInstalled,
                                   CodexProtocol.threadOnly(threadID), epoch: stopEpoch)
        if let failure = CodexPreflight.apps(apps) { throw refuse(failure, session: session) }
        return featureCheck
    }

    /// `experimentalFeature/list {threadId}`, every page.
    private func readFeatures(_ threadID: String, on session: Session, epoch stopEpoch: Int) async throws
        -> [JSONValue]
    {
        var features: [JSONValue] = []
        var cursor: String?
        repeat {
            let page = try await check(on: session, CodexProtocol.Method.experimentalFeatureList,
                                       CodexProtocol.experimentalFeatures(threadID: threadID, cursor: cursor),
                                       epoch: stopEpoch)
            guard let data = page["data"]?.arrayValue else {
                throw refuse(.cliChanged("experimentalFeature/list did not report its features"), session: session)
            }
            features += data
            cursor = page.text("nextCursor")
        } while cursor != nil && features.count < 10000
        return features
    }

    /// Drops the conversation's thread: Glint forgets it at once — nothing
    /// more is written to it, and its late events are ignored — and the
    /// server is asked to unload it. A server that does not answer is not
    /// left running.
    func dropThread(of session: Session) async {
        guard let thread = session.thread else { return }
        session.thread = nil
        core.conversation += 1
        await unsubscribe(thread.id, on: session)
    }

    /// `thread/unsubscribe` for a thread Glint no longer uses.
    func unsubscribe(_ threadID: String, on session: Session) async {
        let asked = ContinuousClock.now
        let outcome = await session.connection.call(CodexProtocol.Method.threadUnsubscribe,
                                                    params: CodexProtocol.threadOnly(threadID),
                                                    timeout: configuration.requestTimeout)
        EngineLog.codex.notice("""
        thread/unsubscribe on pid \(session.process.processIdentifier, privacy: .public): \
        \(CodexProtocol.shape(of: outcome), privacy: .public) after \
        \(EngineLog.milliseconds(since: asked), privacy: .public) ms
        """)
        switch outcome {
        case .success:
            break
        case .failure(.timedOut):
            if self.session === session {
                EngineLog.codex.error("thread/unsubscribe went unanswered; ending the process")
                await shutdownSession(session)
            }
        case let .failure(failure):
            EngineLog.codex.notice("thread/unsubscribe failed: \(CodexProtocol.shape(of: failure), privacy: .public)")
        }
    }

    // MARK: - What the process says, and its end

    /// The core reads the view, which carries no data: the connection reads
    /// the real stdout (file header).
    func receive(_: Data, generation _: Int) {}

    /// The connection flushed its own last line before its events ended.
    func drainOutput(of _: Session) {}

    /// The process of `generation` has gone: whatever still waits on its
    /// connection fails now, not at its timeout; a sign-in on it is over; a
    /// wait for a turn's server id lets go.
    func failPendingRequests(of generation: Int, endedByGlint _: Bool) {
        if let connection = connections.removeValue(forKey: generation) {
            // ENGINES §4.9 item 8: the probe saw no `jsonrpc` member in the
            // pre-flight's answers; this says whether any line of a whole
            // process — its turns and sign-ins — carried one. Counted up to
            // now: Glint reads nothing of a process after this.
            let counts = connection.lineCounts.snapshot
            EngineLog.codex.notice("""
            codex pid \(connection.processIdentifier, privacy: .public) is done: \
            \(counts.read, privacy: .public) lines read, \(counts.withJSONRPCMember, privacy: .public) \
            with a jsonrpc member
            """)
            Task { await connection.close() }
        }
        releaseAllServerTurnWaiters()
        if let attempt = signIn, attempt.generation == generation {
            // Typed, so the card says DESIGN §9.5's own sentence.
            endSignIn(attempt.id, with: .stopped)
        }
    }

    // MARK: - Control processes

    /// The core's hook after a turn: the warm teardown, unless the process
    /// the turn leaves is still a control one — a turn that found Codex
    /// signed out (`prepareSession`), or one that ended before its op made
    /// the process warm. That one goes on the control timeout, as any
    /// control process does (ENGINES §4.6).
    func scheduleTeardownAfterTurn() {
        if let session, session.purpose == .control {
            scheduleControlTeardown(session)
        } else {
            scheduleIdleTeardown()
        }
    }

    /// A control process goes once nothing has used it for a while; a turn
    /// cancels this (the core's `begin`), and a sign-in pins it.
    func scheduleControlTeardown(_ session: Session) {
        guard session.purpose == .control else { return }
        core.idleTask?.cancel()
        let delay = configuration.controlIdleTeardown
        let generation = session.generation
        core.idleTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.controlIdleExpired(generation)
        }
    }

    private func controlIdleExpired(_ generation: Int) async {
        guard let session, session.generation == generation, session.purpose == .control, core.turn == nil
        else { return }
        if signIn != nil {
            scheduleControlTeardown(session)
            return
        }
        // A notice, so `log show` without `--info` has it: when it comes is
        // the owner's reading of `controlIdleTeardown` (ENGINES §4.9 item 6).
        EngineLog.codex.notice("""
        tearing down the control codex (pid \(session.process.processIdentifier, privacy: .public)) \
        after its idle timeout
        """)
        await shutdown()
    }
}

/// The process as the shared core sees it: the real one for everything but
/// its output, which carries nothing and ends only when the engine says the
/// connection's last event has been handled (`CodexEngine` file header). The
/// connection is the real stdout's one reader — an `AsyncStream` has one.
final class CodexProcess: RunningProcess, @unchecked Sendable {
    let real: any RunningProcess
    let output: AsyncStream<Data>
    private let gate: AsyncStream<Data>.Continuation

    init(_ real: any RunningProcess) {
        self.real = real
        (output, gate) = AsyncStream<Data>.makeStream()
    }

    /// The connection's events have ended and been handled.
    func finishOutput() { gate.finish() }

    var processIdentifier: Int32 { real.processIdentifier }
    var isRunning: Bool { real.isRunning }
    /// Never used by the engine — the connection writes, to the real process
    /// — but a view forwards everything it does not withhold, to the real
    /// process's one writer, so nothing written here could overtake the
    /// connection's lines.
    func enqueue(_ line: String, completion: @escaping @Sendable (WriteOutcome) -> Void) {
        real.enqueue(line, completion: completion)
    }

    func write(_ text: String) throws { try real.write(text) }
    func closeInput() { real.closeInput() }
    func send(_ signal: ProcessSignal) { real.send(signal) }
    func killGroup() { real.killGroup() }
    func exitStatus() async -> Int32 { await real.exitStatus() }
    func startupErrorNames(among words: [String]) async -> Set<String> {
        await real.startupErrorNames(among: words)
    }

    func closeStartupWindow() { real.closeStartupWindow() }
}
