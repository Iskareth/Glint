//  CodexEngine+Events.swift — what `codex app-server` says, and what it means
//  for the turn, the meter, the sign-in and the refusal.
//
//  Every event is read against the process it came from: one from a process
//  that is no longer the live one is dropped. A turn's events are read
//  against its thread and its turn on the server: a dropped thread's late
//  delta, or an earlier turn's late completion, never reaches the turn that
//  is live now (m4-architecture §3.5 case d).
//
//  The tripwires are THREAT-MODEL T19 layer 4: whatever only a tool, a hook,
//  an approval or MCP activity produces ends the turn as an invariant
//  failure with no more text, sets the refusal, and ends the process.

import Foundation
import GlintCore

extension CodexEngine {
    func handle(_ event: JSONRPCConnection.Event, generation: Int) {
        guard let session, session.generation == generation else { return }
        switch event {
        case let .notification(notification):
            handle(notification, on: session)
        case let .request(request, _, _):
            // Already refused by the connection, with its typed denial
            // (`CodexProtocol.answer`); that the server asked at all is the
            // tripwire. The method is the schema's word, never content.
            trip(.safety("Codex asked for \(Self.named(request.method)), which Glint refused"), on: session)
        case let .deferred(request, held):
            // Read mode's connection is made with `answering:`, which cannot
            // defer; were a request held all the same, it is refused and
            // trips as any request does.
            held.answer(.methodNotFound)
            trip(.safety("Codex asked for \(Self.named(request.method)), which Glint refused"), on: session)
        case let .drift(drift):
            handleDrift(drift, on: session)
        case let .ignoredResponse(id, reason):
            switch reason {
            case let .late(method):
                EngineLog.codex.notice("""
                a late answer to \(method, privacy: .public) (id \(id.description, privacy: .public)) was ignored
                """)
            case .unknownID:
                EngineLog.codex.error("an answer to an id Glint never used was ignored")
            }
        }
    }

    private func handle(_ notification: JSONRPCNotification, on session: Session) {
        let params = notification.params ?? .null
        let method = notification.method
        // The live turn's census, for its end's log line: everything its
        // process says while it runs, on any thread, by schema word.
        if let current = core.turn, current.written, current.generation == session.generation {
            let key = CodexProtocol.censusKey(method, params: params)
            if current.heard[key] != nil || current.heard.count < 40 { core.turn?.heard[key, default: 0] += 1 }
        }
        switch method {
        case "item/agentMessage/delta":
            guard let turnID = owningTurn(thread: params.text("threadId"), turn: params.text("turnId"),
                                          on: session)
            else { return }
            guard let delta = params["delta"]?.stringValue else {
                end(turnID, with: .error(stopError(.cliChanged("a text delta arrived without its text"),
                                                   version: session.reportedVersion)))
                return
            }
            if core.turn?.firstDeltaAt == nil { core.turn?.firstDeltaAt = .now }
            core.turn?.continuation.yield(.textDelta(delta))
        case "turn/started":
            _ = owningTurn(thread: params.text("threadId"), turn: params["turn"]?.text("id"), on: session,
                           naming: true)
        case "turn/completed":
            completeTurn(params, on: session)
        case "error":
            // The server's own retry is not an ending; a final error is what
            // a `failed` completion with none of its own failed with.
            guard owningTurn(thread: params.text("threadId"), turn: params.text("turnId"), on: session) != nil,
                  params["willRetry"]?.boolValue == false
            else { return }
            core.turn?.lastError = params["error"]
        case "thread/tokenUsage/updated":
            guard owningTurn(thread: params.text("threadId"), turn: params.text("turnId"), on: session) != nil,
                  let last = params["tokenUsage"]?["last"]
            else { return }
            core.turn?.usage = Usage(inputTokens: last["inputTokens"]?.intValue.map { Int($0) },
                                     outputTokens: last["outputTokens"]?.intValue.map { Int($0) },
                                     cacheReadTokens: last["cachedInputTokens"]?.intValue.map { Int($0) })
        case "item/started", "item/completed":
            let type = params["item"]?["type"]?.stringValue
            if let stop = CodexStop.item(type) {
                // On any thread of this process: every thread on it is Glint's.
                // A tool, or a type Glint has never seen, pauses ChatGPT
                // answers for this Codex (XR-14); a plan, a sleep or a
                // review's marker refuses this turn alone.
                trip(stop, on: session)
                return
            }
            if type == "userMessage" { logImageEcho(method, item: params["item"]) }
        case "thread/status/changed":
            let flags = params["status"]?["activeFlags"]?.arrayValue?.compactMap(\.stringValue) ?? []
            if let flag = flags.first(where: CodexProtocol.waitingFlags.contains) {
                trip(.safety("a thread is \(flag)"), on: session)
            }
        case "remoteControl/status/changed":
            // Remote control is a way for something other than Glint to
            // drive this server; off, it reports `disabled` (the probe).
            if params["status"]?.stringValue != "disabled" {
                trip(.safety("remote control of the Codex server is not disabled"), on: session)
            }
        case "skills/changed":
            // Re-run the skills check: a skill enabled on a live server is a
            // tool the next turn could use (m4-protocol §7.3).
            let cwd = configuration.paths.workingDirectory
            let home = configuration.paths.codexHome
            let generation = session.generation
            Task {
                await self.recheck(CodexProtocol.Method.skillsList, CodexProtocol.cwds(cwd), what: "skills",
                                   generation: generation) { answer, session in
                    Self.skillsRecheck(answer, on: session, cwd: cwd, codexHome: home)
                }
            }
        case "app/list/updated":
            // Re-run the apps check on the conversation's thread — an app
            // enabled on a live server is a connector the next turn could
            // call (m4-protocol §7.3). With no thread there is nothing to
            // ask about: the next thread's own checks read the apps.
            guard let thread = session.thread else { return }
            let generation = session.generation
            Task {
                await self.recheck(CodexProtocol.Method.appInstalled, CodexProtocol.threadOnly(thread.id),
                                   what: "apps", generation: generation) { answer, _ in CodexPreflight.apps(answer) }
            }
        case "thread/settings/updated":
            // Whether one comes, and what it reports, is the owner's log
            // read (ENGINES §4.9 item 7): logged as it arrives, passing or
            // not.
            EngineLog.codex.notice("""
            thread/settings/updated on pid \(session.process.processIdentifier, privacy: .public): \
            \(CodexProtocol.settingsSummary(params["threadSettings"]), privacy: .public)
            """)
            // On any thread of this process: every thread on it is Glint's,
            // and none may leave what `thread/start` set (m4-protocol §7.1).
            if let failure = CodexPreflight.threadSettings(params, cwd: configuration.paths.workingDirectory) {
                switch failure {
                case let .safety(reason): trip(.safety("a thread's settings changed: \(reason)"), on: session)
                default: trip(failure, on: session)
                }
            }
        case "thread/environment/connected":
            EngineLog.codex.notice("""
            thread/environment/connected on pid \(session.process.processIdentifier, privacy: .public): \
            environment \(CodexProtocol.loggable(params.text("environmentId")), privacy: .public)
            """)
            // A thread runs in Glint's folder on this Mac, the environment
            // the probe's threads named `local`; any other is somewhere
            // else a turn could act (m4-protocol §7.4).
            if params.text("environmentId") != CodexProtocol.localEnvironment {
                trip(.safety("a thread was connected to an environment other than this Mac"), on: session)
            }
        case "thread/closed":
            threadClosed(params.text("threadId"), on: session)
        case "account/rateLimits/updated":
            if rateLimits.update(params) {
                usage.publish(rateLimits.snapshot(observedAt: Date()))
            }
        case "account/login/completed":
            signInCompleted(params, generation: session.generation)
        case "account/updated":
            // A different account may see different models, and may not be a
            // subscription: the account is asked again before anything of
            // the user's is written to the process — a new thread, the
            // conversation's own, a follow-up (XR-22) — and the models are
            // read again for the next first turn (MD-2).
            models = nil
            session.modelsRead = false
            session.accountVerified = false
        case "configWarning":
            configWarned(params, on: session)
        default:
            if CodexProtocol.isTripwire(method) {
                trip(.safety("Codex reported \(Self.named(method))"), on: session)
            }
        }
    }

    /// What the server echoed of a screenshot in a `userMessage` item, for
    /// the owner's log read (ENGINES §4b I7, OWNER-CHECKS lane E): how many
    /// images, and for each the length of its URL and whether it is a data
    /// URL at all — whole, or something shorter in its place. Lengths and a
    /// yes or no, never the URL. Nothing is logged for an echo without one.
    private func logImageEcho(_ method: String, item: JSONValue?) {
        let images = item?["content"]?.arrayValue?.filter { $0["type"]?.stringValue == "image" } ?? []
        guard !images.isEmpty else { return }
        let shapes = images.map { image -> String in
            guard let url = image["url"]?.stringValue else { return "no url" }
            return "\(url.hasPrefix("data:") ? "a data URL" : "not a data URL") of \(url.utf8.count) bytes"
        }
        EngineLog.codex.notice("""
        userMessage echo (\(Self.named(method), privacy: .public)) with \(images.count, privacy: .public) \
        image(s): \(shapes.joined(separator: ", "), privacy: .public)
        """)
    }

    /// The live turn's id, if an event naming `thread` and `turn` is about
    /// it: written to this process and to that thread, and that turn on the
    /// server.
    ///
    /// The server's id for the turn is learnt from `turn/start`'s answer or
    /// from `turn/started` (`naming`), whichever comes first (m4-architecture
    /// §3.5 case a) — never from any other event. An earlier turn's late
    /// event on the same thread — its token usage, say, sent after its
    /// completion — would otherwise name the new turn after the old one, and
    /// every event of the new turn would then be dropped as another's: the
    /// turn streamed one stale delta and hung (`lateEvents`, reproduced
    /// before this rule).
    func owningTurn(thread: String?, turn: String?, on session: Session, naming: Bool = false) -> Int? {
        guard let thread, let turn, let current = core.turn, current.written,
              current.generation == session.generation, current.threadID == thread
        else { return nil }
        if let known = current.serverTurnID { return known == turn ? current.id : nil }
        guard naming else { return nil }
        adopt(turn, for: current.id)
        return current.id
    }

    /// `turn/completed`: completed or interrupted is `.done` with the usage
    /// heard; failed is the mapped error (G10). A turn whose interrupt Glint
    /// asked for ends `.done` whatever it says (G5) — unless it failed with
    /// tool evidence, which trips first: the Coordinator's no-delta watchdog
    /// interrupts a stalled turn, and a stall is what something trying to
    /// run looks like (the M4 review).
    private func completeTurn(_ params: JSONValue, on session: Session) {
        let turn = params["turn"]
        guard let turnID = owningTurn(thread: params.text("threadId"), turn: turn?.text("id"), on: session),
              let current = core.turn
        else { return }
        let status = turn?["status"]?.stringValue
        let failure = turn?["error"].flatMap { $0.isNull ? nil : $0 } ?? current.lastError
        if status == "failed", CodexErrors.isToolEvidence(failure) {
            trip(.safety("a turn failed with a sandbox error: something tried to run"), on: session)
            return
        }
        if current.interruptRequested {
            completed(turnID, usage: current.usage, on: session)
            return
        }
        switch status {
        case "completed", "interrupted":
            completed(turnID, usage: current.usage, on: session)
        case "failed":
            end(turnID, with: .error(CodexErrors.turnError(failure, rateLimits: rateLimits)))
        default:
            // XR-20: a word for how a turn ended that Glint does not know. A
            // turn that streamed its answer, with no tripwire on the way —
            // one would have ended it already — is delivered as done, and
            // logged for the owner's amber read; one with no text says Codex
            // changed.
            let word = status.map(CodexProtocol.word) ?? "none"
            if current.firstDeltaAt != nil {
                unknownTurnEndings += 1
                EngineLog.codex.error("""
                turn \(turnID, privacy: .public) completed with a status Glint does not know (\(word, privacy: .public)) \
                after its text: delivered as done
                """)
                completed(turnID, usage: current.usage, on: session)
            } else {
                end(turnID, with: .error(stopError(
                    .cliChanged("a turn completed with a status Glint cannot read (\(word))"),
                    version: session.reportedVersion
                )))
            }
        }
    }

    /// A turn that ends `.done`: the Codex it ran on is the last that
    /// completed one — what a later stop's words are picked by (R8).
    private func completed(_ turnID: Int, usage: Usage?, on session: Session) {
        if let version = session.thread?.cliVersion ?? session.reportedVersion {
            configuration.learnStore.recordCompleted(cliVersion: version)
        }
        end(turnID, with: .done(usage))
    }

    /// The server closed a thread. Glint's own drop already forgot it; the
    /// conversation's, closed under it, ends the conversation — and a turn
    /// written to it.
    private func threadClosed(_ threadID: String?, on session: Session) {
        guard let threadID, session.thread?.id == threadID else { return }
        session.thread = nil
        core.conversation += 1
        if let current = core.turn, current.written, current.threadID == threadID {
            end(current.id, with: .error(EngineError(
                kind: .processDied, message: "The ChatGPT conversation was closed before the answer finished."
            )))
        }
    }

    /// A line the connection could not read. One that asked — under an id
    /// it could not read, or in a batch — is a request nobody could refuse:
    /// a tripwire. Any other leaves the server's state uncertain, and the
    /// server may be waiting on it (`JSONRPCConnection`), so the turn ends
    /// as drift and the process goes. An answer that could not be read fails
    /// its own call, which handles it.
    private func handleDrift(_ drift: JSONRPCDrift, on session: Session) {
        switch drift {
        case .malformedResponse:
            return
        case .batch, .invalidID, .invalidMethod, .ambiguous:
            trip(.safety("Codex sent a request Glint could not read (\(drift.kind))"), on: session)
        case .invalidJSON, .notAnObject, .oversizedLine, .unclassifiable:
            EngineLog.codex.error("protocol drift: \(drift.kind, privacy: .public); ending the process")
            if let id = core.turn?.id, core.turn?.written == true {
                end(id, with: .error(stopError(.cliChanged("Codex sent a line Glint cannot read (\(drift.kind))"),
                                               version: session.reportedVersion)))
            }
            detach(session)
        }
    }

    /// THREAT-MODEL T19 layer 4: something only a tool, a hook, an approval
    /// or MCP produces has happened. The turn ends now, with no more text and
    /// as an invariant failure; every later turn is refused until a respawn
    /// passes; and the process goes at once — its input closed and SIGTERM
    /// sent without the quit grace, because the sooner it stops, the less of
    /// whatever a tool read can reach the model (the turn's own
    /// `turn/interrupt` could only be written behind that close, so the
    /// process's end is the interrupt).
    ///
    /// A tool item, or an item of a type Glint has never seen, also pauses
    /// ChatGPT answers for this Codex version and this Glint build (XR-14,
    /// `CodexPause`): every later thread on that version is refused before
    /// anything of the user's is written, however its checks come out,
    /// until Codex or Glint updates — where the refusal alone re-armed after
    /// `refusalHold`. A trip on a Codex that named no version cannot be
    /// keyed, and is the refusal alone, as before.
    func trip(_ stop: CodexStop, on session: Session) {
        let version = session.thread?.cliVersion ?? session.reportedVersion
        let error = stopError(stop, version: version)
        EngineLog.codex.error("tripwire: \(stop.reason, privacy: .public)")
        if let reason = stop.pauseReason {
            if let version, EnginePause.isCLIVersion(version) {
                configuration.learnStore.setPause(CodexPause(reason: reason, cliVersion: version,
                                                             glintBuild: configuration.glintBuild,
                                                             since: configuration.date()))
                EngineLog.codex.error("""
                paused ChatGPT answers on codex \(CodexProtocol.loggable(version), privacy: .public) until Codex or \
                Glint updates (\(reason.rawValue, privacy: .public))
                """)
            } else {
                EngineLog.codex.error("a pause could not be kept: the Codex named no version")
            }
        }
        core.refusal = error
        refusedAt = configuration.now()
        if let current = core.turn { end(current.id, with: .error(error)) }
        detach(session)
        session.process.send(.terminate)
    }

    /// A method or item type for a log line or a message: the schema's own
    /// words, short, or a stand-in for anything else — a server's string is
    /// not repeated in the clear.
    static func named(_ word: String) -> String { CodexProtocol.word(word) }

    /// The skills check run again on a live process. Any enabled skill
    /// trips, but the bundled ones a process with no thread already reported
    /// and has yet to learn: it is never used for a turn, and its thread
    /// restarts or refuses it (`startThread`). Read when the answer comes,
    /// not when the notification did.
    static func skillsRecheck(_ answer: JSONValue, on session: Session, cwd: URL, codexHome: URL) -> CodexStop? {
        let check = CodexPreflight.skillCheck(answer, cwd: cwd, codexHome: codexHome,
                                              switchedOff: Set(CodexRecipe.disabledSkills + session.written.skills))
        if case let .learnable(names) = check, session.thread == nil, !session.learnableSkills.isEmpty,
           Set(names).isSubset(of: session.learnableSkills)
        {
            return nil
        }
        return check.refusal.map(CodexStop.cliChanged)
    }

    /// `configWarning` (XR-15): Codex found something in its config it warns
    /// about — under `--strict-config` an error would have stopped it at
    /// start-up, so this is most likely a key it skips. Not a stop of its
    /// own: logged by its shape alone — the summary's length, whether its
    /// path is Glint's file, whether it names a range — and then the config
    /// and, on a thread, the features are checked again, as at the thread's
    /// start. Either failing trips.
    private func configWarned(_ params: JSONValue, on session: Session) {
        let paths = configuration.paths
        let path = params.text("path").map { CodexPath.same($0, paths.configFile) ? "Glint's config.toml" : "another file" }
        EngineLog.codex.notice("""
        configWarning on pid \(session.process.processIdentifier, privacy: .public): a summary of \
        \(params.text("summary")?.count ?? 0, privacy: .public) characters, path \(path ?? "none", privacy: .public), \
        \(params["range"].map { $0.isNull ? "no range" : "a range" } ?? "no range", privacy: .public); checking the \
        config and the features again
        """)
        let generation = session.generation
        let configFile = paths.configFile
        let threadID = session.thread?.id
        let rules = session.featureRules
        Task {
            await self.recheck(CodexProtocol.Method.configRead, CodexProtocol.configRead(cwd: paths.workingDirectory),
                               what: "the config", generation: generation) { answer, _ in
                CodexPreflight.config(answer, configFile: configFile)
            }
            guard let threadID, let rules else { return }
            await self.recheckFeatures(threadID, rules: rules, generation: generation)
        }
    }

    /// The feature check run again on a live thread (XR-15): every page, the
    /// same rules its start was held to. Anything but a pass trips — no learn
    /// runs on a live process; the next spawn's thread learns.
    private func recheckFeatures(_ threadID: String, rules: CodexPreflight.FeatureRules, generation: Int) async {
        defer { rechecksRun += 1 }
        var features: [JSONValue] = []
        var cursor: String?
        repeat {
            guard let session, session.generation == generation, session.verified else { return }
            let outcome = await session.connection.call(
                CodexProtocol.Method.experimentalFeatureList,
                params: CodexProtocol.experimentalFeatures(threadID: threadID, cursor: cursor),
                timeout: configuration.requestTimeout
            )
            guard self.session === session else { return }
            switch outcome {
            case let .success(page):
                guard let data = page["data"]?.arrayValue else {
                    trip(.cliChanged("experimentalFeature/list did not report its features"), on: session)
                    return
                }
                features += data
                cursor = page.text("nextCursor")
            case .failure(.processEnded), .failure(.cancelled):
                return
            case let .failure(failure):
                trip(.cliChanged("""
                the features changed and could not be checked again (\(CodexProtocol.shape(of: failure)))
                """), on: session)
                return
            }
        } while cursor != nil && features.count < 10000
        guard let session, session.generation == generation else { return }
        let check = CodexPreflight.featureCheck(features, rules: rules)
        if let refusal = check.refusal { trip(.cliChanged(refusal), on: session) }
    }

    /// One pre-flight check run again on the live process, because the
    /// server said what it checks has changed: a failure, or no answer, is a
    /// tripwire.
    private func recheck(_ method: String, _ params: JSONValue, what: String, generation: Int,
                         check: (JSONValue, Session) -> CodexStop?) async
    {
        defer { rechecksRun += 1 }
        guard let session, session.generation == generation, session.verified else { return }
        let outcome = await session.connection.call(method, params: params, timeout: configuration.requestTimeout)
        guard self.session === session else { return }
        switch outcome {
        case let .success(answer):
            if let failure = check(answer, session) { trip(failure, on: session) }
        case .failure(.processEnded), .failure(.cancelled):
            break
        case let .failure(failure):
            trip(.cliChanged("\(what) changed and could not be checked again (\(CodexProtocol.shape(of: failure)))"),
                 on: session)
        }
    }
}
