//  Coordinator+Turns.swift — the turns Glint is running and the sessions
//  ending behind them (ARCHITECTURE §4, G6, G7, G12; M5 lane C).
//
//  **Close never stops; only stop stops.** A click elsewhere lets an answer
//  already handed to the engine finish in the background, into recall; Esc
//  and the Stop control interrupt. Every rule about which run goes when, and
//  what a close or a sleep does to each, is `RunBook`'s [UI]; every rule
//  about one run's stream is its `TurnRunLifecycle`'s [UI]. This file sends
//  them events and applies what they answer, in the order they answer it,
//  and decides nothing. The turn-state fields are read and written only here
//  and in Coordinator.swift (`AppSplitGrepTests`).
//
//  Two places where order is the whole point:
//
//    · `dismiss` sends `.closed` **before** `phase = .idle`: the runs leave
//      the screen while the session they belonged to still exists.
//    · `.opening` is sent when `phase` becomes `.panel`, which
//      `presentPrompt` does before `beginPrompt` clears the result store
//      (Coordinator.swift): a run still attached is detached first, then the
//      store may be cleared (`mayClear`).

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

extension Coordinator {
    // MARK: - Exclusive work and quiescence

    /// Runs `work` — the engine self-test on `engine` — in `engine`'s lane:
    /// once nothing runs or waits there and no popover is open, ahead of any
    /// turn asked for after it, so a popover opened meanwhile waits for it
    /// rather than racing it, and its `/clear` can never land under the
    /// user's conversation. Refused (`false`) while a session is open,
    /// because its conversation is the user's.
    func runExclusively(on engine: EngineID, _ work: @escaping @MainActor () async -> Void) -> Bool {
        guard isIdle else { return false }
        exclusiveWaiters[engine, default: []].append(work)
        scheduleQuiescentFlush()
        return true
    }

    /// `runExclusively`, for work that must not be refused: it waits until
    /// no popover session is open, then runs `work` in `engine`'s lane — so
    /// a popover's first turn opened after it waits for it, and it never
    /// lands under the user's conversation. The keep-warm teardown and the
    /// respawn after a sign-in use it (`EngineRegistry.runExclusivelyWhenIdle`,
    /// D24, D26). A refusal — a session opened between the idle flush and the
    /// call — queues it again rather than dropping it; it never falls back to
    /// `whenQuiescent`, which runs beside a popover's first turn.
    func runExclusivelyWhenIdle(on engine: EngineID, _ work: @escaping @MainActor () async -> Void) {
        whenIdle { [weak self] in
            guard let self else { return }
            if !runExclusively(on: engine, work) { runExclusivelyWhenIdle(on: engine, work) }
        }
    }

    /// Runs `action` once no popover session is open **and nothing runs or
    /// waits on `engine`** — no answer finishing in the background, no
    /// reset — which is what retiring an engine the user switched away from
    /// waits for (`EngineRegistry.retireWhenIdle`): a menu switch ends the
    /// old process only after its background answer and its reset.
    ///
    /// `whenIdle` stays what it is — no session open — for
    /// `runExclusivelyWhenIdle`, whose work then waits in the engine's own
    /// lane for whatever runs there.
    func whenQuiescent(engine: EngineID, _ action: @escaping @MainActor () -> Void) {
        quiescentWaiters[engine, default: []].append(action)
        scheduleQuiescentFlush()
    }

    /// Never inline, like `whenIdle`: a waiter may be the self-test, and the
    /// caller may be in the middle of a turn's own bookkeeping. Run from the
    /// main run loop and re-checked there.
    func scheduleQuiescentFlush() {
        guard isIdle, !quiescentFlushScheduled, !(exclusiveWaiters.isEmpty && quiescentWaiters.isEmpty) else { return }
        quiescentFlushScheduled = true
        RunLoop.main.perform(inModes: [.default]) { [self] in
            MainActor.assumeIsolated { flushQuiescentWaiters() }
        }
    }

    private func flushQuiescentWaiters() {
        quiescentFlushScheduled = false
        guard isIdle else { return }
        // Exclusive work first: retiring the engine then waits for it.
        for engine in EngineID.allCases where runBook.isQuiescent(engine) {
            guard let work = exclusiveWaiters.removeValue(forKey: engine) else { continue }
            for item in work {
                exclusiveQueued[engine, default: []].append(item)
                send(.exclusiveRequested(engine))
            }
        }
        for engine in EngineID.allCases where runBook.isQuiescent(engine) {
            guard let actions = quiescentWaiters.removeValue(forKey: engine) else { continue }
            for action in actions { action() }
        }
    }

    /// A setting the conversation was built on changed — the voice, the
    /// engine (lanes A1, B): the next turn starts a new conversation instead
    /// of continuing one the model was given under the old setting
    /// (DESIGN decision L7).
    func conversationSettingsChanged() {
        conversationEngine = nil
    }

    /// The conversation this popover session is in was forgotten — Forget,
    /// unpin — so the engine holding it still has the forgotten turns in its
    /// context. It is reset in its lane, after the answer the Forget stopped,
    /// and the next turn starts over as a first turn (DESIGN decision 99;
    /// `ConversationSession.forgot`, `RunBook`'s `conversationMoved`).
    ///
    /// Nothing of the forgotten turn is sent again: the session's last turn
    /// goes, with every earlier turn a continued conversation replayed in
    /// it, and the popover stops offering a repeat — ⌘R, and an error row's
    /// `Try again`, `Use {Other} instead` or `Send without screenshot`,
    /// already showing or brought later by the answer the Forget stopped
    /// (`SessionModel.lastTurnWasForgotten`, `SessionRules.replayable`; the
    /// M5 review, findings 0 and 5).
    func sessionConversationForgotten() {
        // ⌘S's card over the forgotten conversation goes too, and its draft
        // with it: a memory of what the user just forgot is not offered
        // (M9). A write ⏎ already started runs to its end.
        memory.conversationForgotten()
        conversationEngine = nil
        lastTurn = nil
        session.lastTurnWasForgotten()
        if let held = runBook.attachedEngine { send(.conversationMoved(from: held)) }
    }

    /// The engine holding this session's conversation after a turn's step
    /// through the book (`SessionRules.conversationHolder`): nobody's, the
    /// turn's `engine`'s, or as it was.
    func moveConversationHold(_ event: SessionRules.ConversationHoldEvent, to engine: any Engine) {
        switch SessionRules.conversationHolder(conversationEngine?.id, after: event) {
        case nil: conversationEngine = nil
        case engine.id?: conversationEngine = engine
        case .some: break
        }
    }

    /// Sleep is about to end every engine process (`AppDelegate`). The
    /// conversations go with them, so the next turn of an open session
    /// starts over as a first turn. Every run — on screen or in the
    /// background, live or waiting — ends as what it is, cut off, never left
    /// to arrive as the engine's `.done`, which would read as a finished
    /// answer ⏎ could apply (`RunBook`, rule 8).
    ///
    /// What's sent follows: below an answer it describes the first turn a
    /// typed prompt is now, and on an error row the first turn `Try again`
    /// now sends (`discloseRetry`; the M5 review, finding 1).
    func enginesWillStop() {
        conversationEngine = nil
        // The act process goes with the sleep (M8, T25).
        act.enginesWillStop()
        send(.enginesWillStop)
        guard phase == .panel else { return }
        switch session.state {
        case .result: refreshDisclosure()
        case .error: discloseRetry()
        case .prompt, .streaming, .engineMissing, .notice, .act: break
        }
    }

    /// Glint is quitting, and every engine process goes with it: every run
    /// ends as sleep ends it (`RunBook` rule 8), recorded as cut off — in a
    /// pinned conversation, written so — before any stream's cancelled task
    /// can end it some other way. The popover goes with the app, so the run
    /// on screen leaves it first and shows nothing.
    func enginesWillStopForQuit() {
        if let id = attachedRun { runs[id]?.leaveScreen() }
        attachedRun = nil
        enginesWillStop()
    }

    // MARK: - A turn

    /// Runs a turn `Coordinator+Request` prepared. The previous engine's
    /// conversation is ended first when this turn moves it — a menu switch,
    /// then ⌘R — and then the book decides when the turn begins: at once, or
    /// once its engine's answer finishing in the background and its reset
    /// are done, with the status line saying so meanwhile.
    func run(_ prepared: PreparedTurn) {
        let engine = prepared.engine
        // A first turn going to another engine than the one holding the
        // session's conversation moves it: the old one is reset, in its
        // engine's lane. The session's own ending resets only the engine it
        // ends on, so without this the selection stayed in the old engine's
        // context into the next session (G7).
        if let leaving = SessionRules.engineToEnd(previousTurn: runBook.attachedEngine, nextTurn: engine.id,
                                                  continuesConversation: prepared.continuesConversation)
        {
            send(.conversationMoved(from: leaving))
        }
        // Never reached from the keys, which wait for a turn's end (⏎ and ⌘R
        // are inert in Streaming): a run of this session still going leaves
        // the screen and is stopped, as M4 cancelled the previous stream
        // (G12).
        if let previous = attachedRun, let old = runs[previous], !old.lifecycle.isFinished {
            log.notice("a turn began over \(previous.description, privacy: .public); stopping it")
            old.leaveScreen()
            send(.stopRequested(previous))
        }

        // Never reached with a draft on its way (the card owns the keys); if
        // it were, the draft would be stopped before the turn begins.
        stopMemoryDraft()
        // What the turn sends stays on its exchange (M10a): its screenshots,
        // drawn small in its `YOU` line, and a continued conversation's
        // replay. Both from the turn's own inputs, so a repeat shows the
        // image it replays, never one drawn since; the pixels are drawn only
        // where its manifest says a screenshot went.
        session.beginStreaming(sentPrompt: prepared.sentPrompt, engineNote: prepared.engineNote,
                               sends: SendSummary.of(SessionRules.manifest(
                                   of: prepared.inputs, continuesConversation: prepared.continuesConversation,
                                   route: prepared.route)),
                               screenshot: prepared.inputs.images.first.map { AttachmentSummary(image: $0, isSent: true) })
        panel.noteTurnBoundary()
        lastRunNumber += 1
        let id = RunID(lastRunNumber)
        let conversation = conversations.turnStarted(prepared, run: id)
        runs[id] = TurnRun(id: id, prepared: prepared, conversationID: conversation)
        attachedRun = id
        send(.requested(id, engine: engine.id, conversation: conversation))
    }

    /// Esc during Streaming, and the Stop control. The turn ends where it
    /// is: partial text goes to Result, nothing to Error (DESIGN §4.2). One
    /// still waiting for its engine ends at once, never reaching it.
    func interrupt() {
        guard session.state == .streaming, let id = attachedRun, runBook.knows(id) else { return }
        send(.stopRequested(id))
    }

    // MARK: - ⌘S's draft (M9)

    /// ⌘S's draft goes to the engine holding the conversation, as a run of
    /// its own kind (`RunBook.requestedDraft`): it never becomes the last
    /// turn, so ⌘R, Try again and the other engine have nothing of it to
    /// repeat; it is never recorded or written; and a close stops it. False
    /// when there is nothing to draft from — no conversation held, no turn.
    func beginMemoryDraft() -> Bool {
        guard draftRun == nil, session.state == .result, let engine = conversationEngine, let last = lastTurn
        else { return false }
        lastRunNumber += 1
        let id = RunID(lastRunNumber)
        let prepared = PreparedTurn(engine: engine, kind: .followUp(PromptBuilder.memoryDraft()), sentPrompt: "",
                                    inputs: last.inputs, route: last.route, actionID: nil, engineNote: nil)
        let conversation = conversations.sessionConversation ?? UUID()
        runs[id] = TurnRun(id: id, prepared: prepared, conversationID: conversation, isDraft: true)
        draftRun = id
        send(.requestedDraft(id, engine: engine.id, conversation: conversation))
        return true
    }

    /// The card went while its draft was on its way: the draft leaves the
    /// card and is stopped, and nothing of it is kept.
    func stopMemoryDraft() {
        guard let id = draftRun else { return }
        draftRun = nil
        runs[id]?.leaveScreen()
        if runBook.knows(id) { send(.stopRequested(id)) }
    }

    // MARK: - An act's values turn (M8)

    /// An act's values turn goes to the Read-mode engine as a run of the
    /// draft kind (`RunBook.requestedDraft`): never recorded, never written,
    /// never detached — a close stops it — never the last turn, so ⌘R, Try
    /// again and the other engine have nothing of it to repeat; and the
    /// conversation it ran in is reset behind it (§0 step 1). It is the
    /// session's first turn — a chip bound to a tool is offered in Prompt
    /// only — in a conversation of its own, held by no one. False when one
    /// is already on its way or the session has sent anything.
    func beginActValues(_ request: Request, on engine: any Engine) -> Bool {
        guard actValuesRun == nil, draftRun == nil, attachedRun == nil, conversationEngine == nil,
              session.state == .act, let selection
        else { return false }
        lastRunNumber += 1
        let id = RunID(lastRunNumber)
        // The run's record only — the engine is sent `request` — and one that
        // carries no memory, skill or context (`TurnInputs.actValuesRecord`).
        let inputs = TurnInputs.actValuesRecord(mode: mode, selection: selection, appName: appName)
        let route = TurnRoute(engine: engine.id, model: request.model, acceptsImages: false)
        let prepared = PreparedTurn(engine: engine, kind: .first(request), sentPrompt: "", inputs: inputs,
                                    route: route, actionID: nil, engineNote: nil)
        let conversation = UUID()
        runs[id] = TurnRun(id: id, prepared: prepared, conversationID: conversation, isDraft: true)
        actValuesRun = id
        send(.requestedDraft(id, engine: engine.id, conversation: conversation))
        return true
    }

    /// The act stopped while its values were on their way: the run leaves
    /// the screen and is stopped, and nothing of it is kept.
    func stopActValues() {
        guard let id = actValuesRun else { return }
        actValuesRun = nil
        runs[id]?.leaveScreen()
        if runBook.knows(id) { send(.stopRequested(id)) }
    }

    /// Forget on a conversation whose answer is still running stops it
    /// first (DESIGN decision 67).
    func stopRuns(of conversation: UUID) {
        for id in runBook.runs(of: conversation) {
            send(.stopRequested(id))
        }
    }

    // MARK: - The book

    /// Hands `event` to the book and applies what it answers, in order. An
    /// event sent while effects are being applied waits for them.
    func send(_ event: RunBook.Event) {
        pendingBookEvents.append(event)
        guard !applyingBook else { return }
        applyingBook = true
        defer { applyingBook = false }
        while !pendingBookEvents.isEmpty {
            let next = pendingBookEvents.removeFirst()
            for effect in runBook.handle(next) {
                apply(effect)
            }
        }
        // A run the book no longer knows, whose stream is done, is gone.
        runs = runs.filter { id, run in
            runBook.knows(id) || !run.lifecycle.isFinished || run.timeoutInterrupt != nil
        }
    }

    /// Each effect is one action here (`RunBook.Effect`).
    private func apply(_ effect: RunBook.Effect) {
        switch effect {
        case let .begin(id):
            begin(id)
        case let .showWaiting(id):
            guard let run = runs[id], run.isOnScreen else { return }
            log.info("\(id.description, privacy: .public) waits for \(run.engineID.rawValue, privacy: .public)")
            session.statusLineOverride = Copy.waitingForLastAnswer
        case let .detach(id):
            guard let run = runs[id] else { return }
            run.leaveScreen()
            if attachedRun == id { attachedRun = nil }
            log.info("\(id.description, privacy: .public) finishes in the background")
        case let .endQueued(id):
            guard let run = runs[id] else { return }
            log.info("\(id.description, privacy: .public) ended before it was handed over")
            run.cancelTasks()
            if !run.isDraft { conversations.runEnded(run, recorded: false) }
            perform(run.lifecycle.handle(.endedBeforeHandOver), for: run)
        case let .interrupt(id):
            guard let run = runs[id] else { return }
            log.info("\(id.description, privacy: .public) stopped")
            _ = run.lifecycle.handle(.stopRequested)
            // Cancelling the stream's task reaches `interrupt(turnID:)` for
            // this turn and no other (G6); the stream's end is the run's.
            run.task?.cancel()
        case let .record(id):
            // The book never records a draft; this keeps it so here too.
            guard let run = runs[id], !run.isDraft else { return }
            conversations.runEnded(run, recorded: true)
        case let .persistIfPinned(id):
            guard let run = runs[id] else { return }
            conversations.persistIfPinned(run.conversationID)
        case let .endSession(engineID):
            guard let engine = registry.engine(engineID) else {
                send(.resetFinished(engineID))
                return
            }
            log.info("ending the conversation on \(engineID.rawValue, privacy: .public)")
            Task { @MainActor [weak self] in
                await engine.endSession()
                self?.send(.resetFinished(engineID))
            }
        case .mayClear:
            // Every run is off the screen: `beginPrompt`, which follows this
            // synchronously, may clear the result store.
            break
        case .quiescent:
            scheduleQuiescentFlush()
        case let .endForSleep(id):
            guard let run = runs[id] else { return }
            run.cancelTasks()
            // A handed-over run's `record` follows; one still waiting has
            // nothing to keep. A draft has nothing to keep either way.
            if !run.lifecycle.wasHandedOver, !run.isDraft { conversations.runEnded(run, recorded: false) }
            perform(run.lifecycle.handle(.enginesStopped), for: run)
        case let .beginExclusive(engine):
            beginExclusive(on: engine)
        }
    }

    /// The run's turn goes to its engine. The hand-over is the first thing
    /// the task does, with nothing awaited before it: a close that comes
    /// before it ends the run (`endQueued`, which cancels this task); one
    /// that comes after lets it finish in the background.
    private func begin(_ id: RunID) {
        guard let run = runs[id] else { return }
        if run.isOnScreen { session.statusLineOverride = nil }
        run.task = Task { @MainActor [weak self, run] in
            guard let self, !Task.isCancelled, runBook.state(of: run.id) == .begun else { return }
            log.info("\(run.id.description, privacy: .public) handed to \(run.engineID.rawValue, privacy: .public)")
            send(.handedOver(run.id))
            // Try it's second item (D30): a turn of the session on screen
            // reached its engine. The app's bundle id only. Not ⌘S's draft,
            // which moves no conversation either.
            if run.isOnScreen, !run.isDraft, let target { onTryItEvent?(.turnStarted(bundleID: target.bundleID)) }
            // Only now does a first turn's engine hold the conversation
            // (`SessionRules.conversationHolder`, finding 6).
            if !run.isDraft {
                moveConversationHold(.handedOver(run.engineID,
                                                 continuesConversation: run.prepared.continuesConversation,
                                                 onScreen: run.isOnScreen), to: run.engine)
            }
            // The 20 s deadline starts at the hand-over, not at the send: a
            // turn that waited for its engine was not the engine's until now.
            perform(run.lifecycle.handle(.handedOver(at: .now)), for: run)
            armWatchdog(run)
            let stream: AsyncThrowingStream<EngineEvent, Error>
            switch run.prepared.kind {
            case let .followUp(followUp): stream = await run.engine.followUp(followUp)
            case let .first(request): stream = await run.engine.start(request)
            }
            await consume(stream, run)
            // The meter after every turn the engine was handed, however it
            // ended — on screen or in the background.
            registry.refreshUsage(of: run.engineID)
        }
    }

    private func consume(_ stream: AsyncThrowingStream<EngineEvent, Error>, _ run: TurnRun) async {
        do {
            for try await event in stream {
                switch event {
                case let .textDelta(delta):
                    perform(run.lifecycle.handle(.delta(delta, at: .now)), for: run)
                case .done:
                    perform(run.lifecycle.handle(.done), for: run)
                case let .error(error):
                    await report(error, of: run)
                }
                if run.lifecycle.isFinished { return }
            }
            // A stream that ends without `.done` is still a finished turn: G5
            // allows a missing final `result` after an interrupt. One whose
            // task was cancelled ends as what cancelled it: a stop, a passed
            // deadline, or — asked for by nothing — cut off
            // (`TurnRunLifecycle`).
            perform(run.lifecycle.handle(Task.isCancelled ? .cancelled : .streamEnded), for: run)
        } catch is CancellationError {
            perform(run.lifecycle.handle(.cancelled), for: run)
        } catch {
            let failure = String(describing: error)
            log.error("\(run.id.description, privacy: .public)'s stream failed: \(failure, privacy: .private)")
            perform(run.lifecycle.handle(.failedToStream), for: run)
        }
    }

    /// An engine's error. The run's end goes to the book at once — its lane
    /// is free and the turn kept — and the row waits, briefly, for the other
    /// engine's status when the row can offer the switch
    /// (`SessionRules.checksOtherEngineFirst`): launch and activation no
    /// longer check it, and an unknown status offers `Open setup` where `Use
    /// ChatGPT instead` belongs. Within a budget, and only then is the row
    /// shown — still this run, still streaming and still on screen.
    private func report(_ error: EngineError, of run: TurnRun) async {
        let actions = run.lifecycle.handle(.error(error))
        // A draft's failure is the card's one sentence, never an error row
        // offering the other engine (M9).
        if run.isDraft {
            perform(actions, for: run)
            return
        }
        let ends = actions.filter { if case .finished = $0 { true } else { false } }
        let shown = actions.filter { if case .finished = $0 { false } else { true } }
        perform(ends, for: run)
        let screenshotOnly = SessionRules.screenshotWasTheQuestion(run.prepared.inputs)
        // With `offer the other AI` off the row never offers it, so its
        // status is not worth waiting for (D25).
        if offersOtherEngine, case let .fail(failure)? = shown.first,
           SessionRules.checksOtherEngineFirst(failure.kind, screenshotWasTheQuestion: screenshotOnly)
        {
            await registry.refreshStatus(of: run.engineID.other, within: Self.otherEngineCheckBudget)
            guard run.isOnScreen, phase == .panel, session.state == .streaming else { return }
        }
        perform(shown, for: run)
    }

    /// What a run's lifecycle asked for. The popover's actions come only
    /// while the run is on screen (`TurnRunLifecycle`).
    private func perform(_ actions: [TurnRunLifecycle.Action], for run: TurnRun) {
        if run.isDraft {
            performDraft(actions, for: run)
            return
        }
        for action in actions {
            switch action {
            case let .append(text):
                session.appendDelta(text)
                // Try it's third item (D30): the run on screen's first words,
                // once per run. The app's bundle id only, never the words.
                if answerAnnouncedRun != run.id, let target {
                    answerAnnouncedRun = run.id
                    onTryItEvent?(.answerArrived(bundleID: target.bundleID))
                }
            case .finish:
                finishOnScreen()
            case let .fail(error):
                failOnScreen(error, of: run)
            case .interruptForTimeout:
                interruptForTimeout(run)
            case let .finished(outcome):
                run.watchdog?.cancel()
                run.watchdog = nil
                // A passed deadline's interrupt holds the lane until it
                // returns (`TurnRun.timeoutInterrupt`).
                guard run.timeoutInterrupt == nil else {
                    run.heldOutcome = outcome
                    return
                }
                send(.ended(run.id, outcome))
            }
        }
    }

    /// ⌘S's draft: its words go to the card, whole, once the stream ends —
    /// never into the answer on screen, which stays what ⏎ applies.
    private func performDraft(_ actions: [TurnRunLifecycle.Action], for run: TurnRun) {
        for action in actions {
            switch action {
            case .append:
                break
            case .finish:
                if draftRun == run.id { memory.draftArrived(run.lifecycle.answer) }
                // An act's values: the whole reply, once, to be parsed
                // strictly (M8).
                if actValuesRun == run.id { act.valuesArrived(run.lifecycle.answer) }
            case .fail:
                if draftRun == run.id { memory.draftFailed() }
                if actValuesRun == run.id { act.valuesFailed() }
            case .interruptForTimeout:
                interruptForTimeout(run)
            case let .finished(outcome):
                run.watchdog?.cancel()
                run.watchdog = nil
                if draftRun == run.id { draftRun = nil }
                if actValuesRun == run.id { actValuesRun = nil }
                guard run.timeoutInterrupt == nil else {
                    run.heldOutcome = outcome
                    return
                }
                send(.ended(run.id, outcome))
            }
        }
    }

    private func finishOnScreen() {
        guard session.state == .streaming else { return }
        // What's sent under the answer is the turn typed below it — a
        // follow-up's shape while the conversation is held — from the moment
        // the answer is done (stage-3 review finding 2).
        session.finishTurn(disclosing: nextTurnManifest())
        refreshInsertAvailability()
    }

    private func failOnScreen(_ error: EngineError, of run: TurnRun) {
        guard session.state == .streaming else { return }
        // These end the conversation with the process: there is nothing left
        // for a follow-up to continue, so the next one starts over.
        if SessionRules.endsConversation(error.kind) {
            conversationEngine = nil
        }
        // A refused turn's text goes before the error row arrives: it came
        // from a turn an engine stopped for a tool, an approval request or
        // MCP activity (THREAT-MODEL T19), and Codex streams before it can
        // know. Nothing of it may be applied, copied or followed up on.
        // Asked of the error, not its kind: a refusal's words need not be a
        // refusal's kind (`EngineError.isRefusal`, WORDS-OLDER).
        if SessionRules.discardsStreamedText(error) {
            session.discardResult()
        }
        log.error("turn failed: \(String(describing: error.kind), privacy: .public)")
        // Labelled with the engine that ran the turn, which a follow-up after
        // a menu switch makes a different one from the selected engine. Only
        // the usage-limit card renders the provider's own text (DESIGN §9.4,
        // decision 58); `Copy` trims it. Every other kind takes its sentence
        // from `Kind` alone. An image the model could not read also turns on
        // the run's own turn — a screenshot that was the whole question has
        // nothing to send without it — and on whether the other engine's
        // model would read it (`SessionRules.errorSituation`).
        session.showError(SessionRules.errorSituation(
            for: error, turnEngine: run.engineID, selected: registry.selected, statuses: registry.statuses,
            failedTurn: run.prepared.inputs,
            otherEngineReadsImages: firstTurnReadsImages(on: run.engineID.other, actionID: run.prepared.actionID),
            offersOtherEngine: offersOtherEngine,
            canCheckForUpdates: updates?.availability == .ready
        ))
        // What's sent on the row is the turn `Try again` sends — a first
        // turn, over the selection, when the error took the conversation
        // with it — never the follow-up the list described as it went
        // (DESIGN §9.3; the M5 review, finding 1).
        discloseRetry()
    }

    /// "Read mode needs one more signal": `⌘⏎ Insert` exists only while the
    /// source app reports an editable focused element. Asked exactly twice per
    /// session — when the popover opens and when a result completes — and
    /// **never polled**, so nothing touches the source app while the user is
    /// typing (ARCHITECTURE §5 step 4).
    private func refreshInsertAvailability() {
        guard mode == .read, let pid = target?.pid else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let available = await access.reader.editableFocusAvailable(pid: pid)
            guard session.state == .result else { return }
            session.insertAvailable = available
        }
    }

    /// The 20 s no-delta deadline, the run's own whether it is on screen or
    /// not (`TurnRunLifecycle`). An engine cannot detect a stalled stream for
    /// itself (G5), so it is checked here every second.
    private func armWatchdog(_ run: TurnRun) {
        run.watchdog?.cancel()
        run.watchdog = Task { @MainActor [weak self, run] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, !run.lifecycle.isFinished else { return }
                let actions = run.lifecycle.handle(.tick(.now))
                guard !actions.isEmpty else { continue }
                perform(actions, for: run)
                return
            }
        }
    }

    /// The deadline passed: the engine's interrupt ladder, then the stream's
    /// task cancelled, and only then is the run's end handed to the book.
    /// `interrupt()` names no turn, so the lane stays this run's until it has
    /// returned — the next turn on the engine cannot begin under it.
    private func interruptForTimeout(_ run: TurnRun) {
        log.notice("\(run.id.description, privacy: .public): no delta within the deadline; interrupting")
        run.timeoutInterrupt = Task { @MainActor [weak self, run] in
            await run.engine.interrupt()
            run.task?.cancel()
            await run.task?.value
            run.timeoutInterrupt = nil
            guard let self, let outcome = run.heldOutcome else { return }
            run.heldOutcome = nil
            send(.ended(run.id, outcome))
        }
    }

    /// The exclusive work queued for `engine`, in its lane's turn.
    private func beginExclusive(on engine: EngineID) {
        guard var queued = exclusiveQueued[engine], !queued.isEmpty else {
            send(.exclusiveFinished(engine))
            return
        }
        let work = queued.removeFirst()
        exclusiveQueued[engine] = queued.isEmpty ? nil : queued
        Task { @MainActor [weak self] in
            await work()
            self?.send(.exclusiveFinished(engine))
        }
    }

    // MARK: - Ending

    /// A new popover session is about to clear the result store
    /// (`presentPrompt`, through `phase`). A run still on screen from an
    /// earlier one — none, when that one was closed as it should be — leaves
    /// it first, then the book detaches what is live and ends what waits,
    /// and only then may the store be cleared (`RunBook` rule 3).
    func sessionOpening() {
        if let id = attachedRun { runs[id]?.leaveScreen() }
        attachedRun = nil
        if let id = draftRun { runs[id]?.leaveScreen() }
        draftRun = nil
        if let id = actValuesRun { runs[id]?.leaveScreen() }
        actValuesRun = nil
        send(.opening)
    }

    /// The popover closes, and why (`DismissReason`). Ignored in `Applying`,
    /// whose panel is ordered out on purpose, and while a screenshot is
    /// drawn, whose panel is too (`.capturing`).
    ///
    /// The close goes to the book first and synchronously — before the panel
    /// hides and before `phase = .idle` — so the runs leave the screen while
    /// their session still exists: a handed-over answer finishes in the
    /// background, a turn still waiting ends (DESIGN decision 66).
    func dismiss(_ reason: DismissReason) {
        guard phase != .applying, phase != .capturing else { return }
        log.debug("dismissed: \(reason.rawValue, privacy: .public)")
        // Try it hears a popover or a notice close, with the session's app —
        // a close before the apply resets its current item (D30).
        if phase == .panel || phase == .notice { onTryItEvent?(.closed(bundleID: target?.bundleID)) }
        // Esc ends a connect that waits for the user (2026-11-17).
        act.popoverDismissed(reason)
        endRunsOfSession(reason)
        panel.hide()
        spark.dismiss()
        endSessionAndIdle()
    }

    /// The session's runs leave the screen and the book closes the session.
    /// `nil`: the session ended by applying its answer, which is not a close
    /// but ends it all the same.
    private func endRunsOfSession(_ reason: DismissReason?) {
        if let id = attachedRun { runs[id]?.leaveScreen() }
        attachedRun = nil
        // ⌘S's draft goes with its session: the book stops it (`RunBook`).
        if let id = draftRun { runs[id]?.leaveScreen() }
        draftRun = nil
        // So does an act's values turn (M8).
        if let id = actValuesRun { runs[id]?.leaveScreen() }
        actValuesRun = nil
        guard runBook.hasAttachedSession else { return }
        send(.closed(reason))
    }

    /// The session ends — closed, copied, inserted, replaced. Its runs are
    /// the book's to finish or end (`endRunsOfSession`); its conversation is
    /// reset in its engine's lane, after any answer still finishing there
    /// (G7: a `/clear` written into a live turn queues behind it as an
    /// ordinary user message and the reset silently does not happen).
    func endSessionAndIdle() {
        endRunsOfSession(nil)
        noticeDismissal?.cancel()
        noticeDismissal = nil
        noticeLife.end()
        conversationEngine = nil
        fallback = nil
        selection = nil
        target = nil
        lastTurn = nil
        recordedRect = nil
        recordedEdge = nil
        pendingApply = nil
        // Each lane's part of the session goes with it: the screenshot, the
        // text read around the selection, the conversation being continued.
        capture.sessionEnded()
        context.sessionEnded()
        conversations.sessionEnded()
        memory.sessionEnded()
        // An act still waiting for ⌘⏎ is denied; one past it may have
        // happened, and the menu bar keeps that (M8).
        act.sessionEnded()
        // Last: whatever the idle transition releases (`whenIdle`,
        // `whenQuiescent`) comes after this session's own ending is queued.
        phase = .idle
    }
}
