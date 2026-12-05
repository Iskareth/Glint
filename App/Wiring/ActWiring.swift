//  ActWiring.swift — act mode in the popover, the act session and Settings ›
//  Actions' "Connect an action to a tool" (M8 lane C; the design's §0).
//
//  The holder `Coordinator` reaches act mode through. It runs, in order, what
//  the design's §0 says and what the tested values decide — lane A's act
//  session and `ActRules`, lane B's `ActFields`, `ActBinding`,
//  `ActValuesParser`, `ActSanitiser` and `PromptBuilder.actValuesRequest`,
//  and GlintUI's `ActCardModel`, `ActAuto` and `ActConnectFlow` — and decides
//  nothing itself (CLAUDE.md pattern 2; `ActWiringGrepTests` holds it):
//
//    · A CHIP BOUND TO A TOOL starts two things at once (§0): the act process
//      (`ActSession.start`), which needs nothing of the values, and the
//      values turn — a run of the draft kind on the Read-mode engine, never
//      recorded, never detached, a first turn in a fresh conversation
//      (`Coordinator.beginActValues`). The act model never sees the
//      selection or a value; the values turn never sees a tool.
//    · THE VALUES are parsed strictly and sanitised before anyone sees them,
//      then the card shows them, editable, whatever the act process is
//      doing. A cap is refused, never cut.
//    · BEFORE THE CARD the act session can already have moved — Ready,
//      withdrawn, expired — or ended: every event goes to the session
//      model, which keeps it for the card (`ActBeforeCard`) and says an end
//      at once, "may have happened" over anything else, and answers
//      `.stopValues` when no card will follow (the M8 review's COMMIT-1,
//      CARD-4).
//    · AT READY, auto goes only on `ActAuto.verdict == .allow` — which needs
//      `ActReady.autoVerdict == .mayAllow`, the only shape this file maps to
//      `.measured` — and the card's values exactly as sanitised; otherwise the
//      card, saying why.
//    · ⌘⏎ commits only a key-down after the card turned Ready **on screen**,
//      never a repeat, never with marked text (`ActRules.keyMayCommit`), with
//      a token for exactly the card's values (`ActRules.token`). In
//      `expired` it starts the act again with the card's values, and they
//      are committed on the new Ready only if it asks what the last Ready
//      the card drew did (`ActExpiry`, `ActRules.mayRecommit`); with none
//      ever drawn — a Ready before the card was never on screen — the new
//      Ready waits for a ⌘⏎ of its own.
//    · A CLOSE — Esc, `resignKey`, a Space change — sleep or quit cancels the
//      act: before the allow nothing was approved; after it, the act may
//      have happened, and the menu bar says so until it is dismissed in
//      Settings › Connections.
//
//  AN ACT CONVERSATION (the owner's block of 2026-11-12; DESIGN decisions
//  260–269) is the field's words' act, and `ActWiring+Conversation` runs it:
//  a Claude conversation with the connections the words name, its reads
//  unasked, every other call held on a card. The chips above stay compiled
//  and hidden (decision 234).
//
//  **Never logged in the clear:** a value, a field, a reply, a label, a
//  server's or tool's name — each `.private`; refusals by their case name.

import AppKit
import Foundation
import GlintCore
import GlintEngines
import GlintUI
import os

/// Where the auto opt-ins live — outside `actions.json`, bound to a digest
/// of each binding (`ActAutoOptIn`, the design's §0.6). Lane B's
/// `ActAutoOptInStore` is the one there is: in `UserDefaults`, or in memory
/// only in simulated mode (`EngineRegistry.assemble`, D37).
@MainActor
protocol ActOptInStore: AnyObject {
    func optIn(for actionID: String) -> ActAutoOptIn?
    func set(_ optIn: ActAutoOptIn)
    func remove(actionID: String)
    func prune(keeping actionIDs: Set<String>)
}

extension ActAutoOptInStore: ActOptInStore {}

@MainActor
final class ActWiring {
    weak var host: Coordinator?

    /// What Settings › Actions draws of act mode.
    let connect = ActConnectState()
    /// What Settings › Connections draws: the connections, and the note an act
    /// left (`ActWiring+Connections`).
    let connectionsState = ConnectionsState()
    /// The auto opt-ins, given at launch (`Coordinator.init`): never none
    /// while an act can run, and written only by Settings › Actions' save
    /// (`saveBinding`) and the prune after every load of `actions.json`.
    let optIns: any ActOptInStore
    /// Told when the note an act left changes, for the menu bar's headline
    /// (`AppModel.actAttention`). Installed by `AppDelegate`.
    var attentionChanged: (ActAttention?) -> Void = { _ in }

    let log = Logger(subsystem: "com.iskareth.glint", category: "act")

    /// One act at a time — the act session runs one — from its chip to its
    /// last word, which can come after its popover closed.
    private var current: Invocation?
    private var invocationCounter = 0
    /// The act conversation, from the field's words to its stream's end
    /// (`ActWiring+Conversation`): the session's one operation for its life.
    var conversation: Conversation?
    var conversationCounter = 0
    /// When each action last went by auto: ten seconds between two (§0.6).
    private var lastAuto: [String: ContinuousClock.Instant] = [:]
    /// A discovery or learn running for Settings (`ActWiring+Connect`).
    var connectingTask: Task<Void, Never>?
    /// The connect flow's last discovery: what a binding saved from it keeps
    /// out of its act process (`ActDiscoveryOutcome.recipeLists`, PROCESS-1).
    var discovered: ActDiscoveryOutcome?
    /// The discovery running for the field's routes and Settings › Connections, one at
    /// a time. Not `connectingTask`, which leaving Settings › Actions cancels.
    var connectionsTask: Task<Void, Never>?

    // The Connect card (the owner's decision of 2026-11-17;
    // `ActWiring+ConnectCard`). **Memory only**: none of these is ever
    // written anywhere, and each goes with the pending connect.

    /// What `Connect` left while the user signs in at claude.ai: the service,
    /// the words, the selection's text and where it came from.
    var pendingConnect: ActConnectPending?
    /// Drops it ten minutes after `Connect` (`ActConnectPending.lifetime`).
    var pendingConnectExpiry: Task<Void, Never>?
    /// Watches for the source app becoming active again, while one waits.
    var pendingConnectObserver: (any NSObjectProtocol)?
    /// The debounce between that activation and the one discovery it runs.
    var pendingConnectDebounce: Task<Void, Never>?
    /// Which `Checking for Linear…` is current: a discovery that answers after
    /// another invocation, or a close, changes nothing.
    var connectCheckCounter = 0
    /// Whether the connections held are what the last discovery listed: the
    /// Connect card is offered only then (`ActRoute.routable`).
    var listingFreshness = ActListingFreshness()

    // Lane W (`ActWiring+Report`): acting's own state, and the one report a
    // stop's row may offer. **Memory only**: the kept records are the
    // engines', read afresh through `pauseStore`.

    /// The four keys' states (`EnginePauses` [Core]): what the engines keep,
    /// and what an act's stop noted here since launch.
    var pauses = EnginePauses()
    /// What "Tell Glint's maker" carries, while the ended conversation's row
    /// offers it: the engine, the stop's schema word and — for a breaker —
    /// the CLI version its trip kept. Nothing of the user's.
    var pendingReport: PendingReport?
    /// Whose acting state `actMayStart`, `settle` and `actIsTripped` read
    /// (acting with ChatGPT, minor 9): Claude's, except for the synchronous
    /// stretch in which a conversation of another engine begins or ends —
    /// `beginConversation` and `handle`'s `.ended` set it and put Claude's
    /// back on the way out — so a ChatGPT end never notes or clears Claude's
    /// pause, and the chip's and Settings' Claude paths always read Claude's.
    var actStateEngine: EngineID = .claude

    /// Where the connections and the user's tool rules live, assembled with the
    /// act session they belong to (`EngineRegistry.assemble`, D37).
    var connectionsStore: ActConnectionsStore? { host?.registry.actConnections }
    /// Each tool's Always allow, Ask or Never: Settings writes it, and Always
    /// allow on a card once its call has gone (`ActWiring+Conversation`).
    var toolRules: ActToolRuleStore? { host?.registry.actToolRules }

    init(optIns: any ActOptInStore) {
        self.optIns = optIns
        connect.actions = self
        connectionsState.actions = self
    }

    /// Whether a chip's act is still running: the session runs one thing.
    var boundActRunning: Bool { current != nil }

    /// `actions.json` was loaded — at launch, on `Reload actions`, after a
    /// bound action was written: an opt-in whose action is not among the
    /// actions in effect goes, so a later action given the same id starts
    /// manual (`ActAutoOptInStore.prune`). A file refused at launch leaves
    /// the defaults in effect, so its opt-ins go too — auto lost, never
    /// gained.
    func actionsLoaded(_ ids: Set<String>) {
        optIns.prune(keeping: ids)
    }

    private final class Invocation {
        let number: Int
        /// The action the chip ran — what the values turn was built from —
        /// which auto's opt-in must cover (`ActAutoOptIn.covers`).
        let action: Action
        var actionID: String { action.id }
        let binding: ActBinding
        /// The destination's name and the connector's: what "may have
        /// happened" and a refusal say.
        let label: String
        let serverName: String
        let request: ActRequest
        /// The chip's typed words.
        let typedPrompt: String
        let sentSelection: String
        /// The popover the chip was pressed in is still open: the card is
        /// on screen and ⌘⏎ may reach it.
        var open = true
        /// …and nothing happened elsewhere since — no click, scroll or
        /// selection in another app: auto may still go (§0.6). A scroll in
        /// the source document leaves the card open, and ⌘⏎ live, but
        /// stops auto.
        var live = true
        /// The sanitised values, once the values turn answered.
        var sanitised: ActSanitised?
        /// The values turn's reply is being parsed and sanitised off the
        /// main actor: a second reply is not taken meanwhile.
        var valuesChecking = false
        /// The act's Ready, which a commit's token names: it can come before
        /// the card, and says nothing of what the user saw. `readyShownAt` is
        /// when the card turned Ready on screen — the instant a commit key
        /// must come after — and stays nil until it has.
        var ready: ActReady?
        var readyShownAt: ContinuousClock.Instant?
        /// Auto was asked once the values and the Ready were both in.
        var autoDecided = false
        /// A ⌘⏎ is on its way to the act session: a second is dropped.
        var committing = false
        /// The allow was written.
        var committed = false
        /// The commit on its way, or written, went by auto.
        var commitWasAuto = false
        /// An act process is running for it: from `startProcess` until its
        /// stream ends. An expired card has none until ⌘⏎ starts one again.
        var processRunning = false
        /// Which of its processes is the latest: an earlier one's end changes
        /// nothing.
        var processGeneration = 0
        /// ⌘⏎ on an expired card: the values to commit on the new Ready,
        /// and the Ready the card drew.
        var recommit: (previous: ActReady, values: JSONValue)?
        /// The Ready the card drew before it expired — kept across a restart
        /// that expired before its own — which a restart is held to; none
        /// ever drawn, a restart commits nothing (`ActExpiry`).
        var expiry = ActExpiry<ActReady>()
        /// Glint stopped the act itself — the values refused, failed or over
        /// a cap: its sentence stands, and the cancel's own last word does
        /// not replace it.
        var stopped = false
        var events: Task<Void, Never>?

        init(number: Int, action: Action, binding: ActBinding, request: ActRequest, typedPrompt: String,
             sentSelection: String)
        {
            self.number = number
            self.action = action
            self.binding = binding
            self.request = request
            self.typedPrompt = typedPrompt
            self.sentSelection = sentSelection
            label = binding.label
            serverName = binding.serverName
        }
    }

    var session: (any ActSession)? { host?.registry.actSession }

    /// Each engine's act session: Claude's as `session`; ChatGPT's the
    /// registry's, **only once its switch is offered** (`ActActingSwitch`:
    /// a session registered and its residue sentences published). Until then
    /// App reaches nothing of it — no off card, no discovery, no act — so a
    /// ChatGPT user's words are a question, as before (OWNER-CHECKS 524 and
    /// 757), and registering it changes nothing anyone sees.
    func session(for engine: EngineID) -> (any ActSession)? {
        switch engine {
        case .claude: session
        case .chatgpt:
            ActActingSwitch.isOffered(.chatgpt, hasActSession: host?.registry.chatGPTActSession != nil)
                ? host?.registry.chatGPTActSession : nil
        }
    }

    /// Whether acting with `engine` is on (`ActExperimental` [Core]): Claude
    /// always, ChatGPT only once the user turned it on in Settings ›
    /// Connections. Its session reads the switch again before every spawn.
    func actingIsOn(_ engine: EngineID) -> Bool {
        host?.registry.actExperimental.isOn(engine) ?? false
    }

    // MARK: - The popover

    /// A chip whose action is bound to a tool was pressed (`Coordinator
    /// .runChip`): the Act state, the act process and the values turn, at
    /// once (§0).
    func begin(action: Action, binding: ActBinding, typed: String) {
        guard let host, host.session.state == .prompt, let selection = host.selection, session != nil else { return }
        let label = binding.label
        let tool = Copy.Act.toolPart(binding.toolName, serverName: binding.serverName)
        // ` · Claude` after the chip's title when another engine is selected:
        // the values turn runs on the binding's (M8 review, BINDINGS-3).
        host.session.beginAct(
            sentPrompt: Copy.Actions.sentPrompt(title: action.title, typed: typed), label: label,
            disclosure: ActDisclosure(label: label, tool: tool),
            engineNote: Copy.Actions.engineNote(ranOn: binding.engine, selected: host.registry.selected)
        )
        guard current == nil, conversation == nil else {
            stopBeforeCard(.busy)
            return
        }
        // The act message's constant — lane B's builder — and the target the
        // gate holds the model's call to, with the lists the binding's
        // discovery saw, so the first process keeps them out (`ActTarget
        // (binding:)`, the review's PROCESS-1). No force-unwrap: a binding
        // with no constant is one that cannot run.
        guard let target = try? ActTarget(binding: binding) else {
            stopBeforeCard(.bindingUnusable)
            return
        }
        // The chip's own instruction — the action's prompt, never the fixed
        // one a bound action is written with — and the selection exactly as
        // the values turn sends it, the one text besides the typed words a
        // link on the card may survive from (`ActSanitiser`).
        let language = ActionLanguage.englishName(preferredLanguages: Locale.preferredLanguages)
        let instruction = PromptBuilder.actValuesInstruction(for: action, language: language)
        guard let values = PromptBuilder.actValuesRequest(selection: selection, typedPrompt: typed, binding: binding,
                                                          instruction: instruction)
        else {
            stopBeforeCard(.bindingUnusable)
            return
        }
        guard let engine = host.registry.engine(binding.engine) else {
            stopBeforeCard(.engineNotReady)
            return
        }
        invocationCounter += 1
        let invocation = Invocation(number: invocationCounter, action: action, binding: binding,
                                    request: ActRequest(target: target, destinationLabel: label),
                                    typedPrompt: typed, sentSelection: PromptBuilder.actValuesSelection(selection))
        current = invocation
        // What's sent for the values turn: the selection and the typed words
        // to Claude, nothing else — no skill, memory, context or screenshot
        // (§0 step 1) — and where the act writes.
        host.session.manifest = SendManifest(
            engine: binding.engine, model: values.model, mode: host.mode, appName: host.appName,
            windowTitle: selection.windowTitle, selectionCharacters: selection.hasText ? selection.text.count : 0,
            selectionWords: selection.hasText ? SendManifest.words(in: selection.text) : 0,
            selectionWasTruncated: selection.wasTruncated,
            skillNames: [], memoryIDs: [], actionTitle: action.title, hasTypedPrompt: !typed.isEmpty, images: [],
            earlier: nil
        )
        log.notice("an act began: \(binding.knownTable?.rawValue ?? "learned", privacy: .private)")
        startProcess(invocation)
        guard host.beginActValues(values, on: engine) else {
            stop(invocation, .valuesFailed)
            return
        }
    }

    /// The act process, from its spawn to its last word.
    private func startProcess(_ invocation: Invocation) {
        guard let session else { return }
        invocation.events?.cancel()
        invocation.processRunning = true
        invocation.processGeneration += 1
        let generation = invocation.processGeneration
        invocation.events = Task { @MainActor [weak self] in
            if let stream = await self?.openStream(invocation, on: session) {
                for await event in stream {
                    self?.handle(event, of: invocation)
                }
            }
            self?.processEnded(invocation, generation: generation)
        }
    }

    /// The act's stream.
    private func openStream(_ invocation: Invocation, on session: any ActSession) async -> AsyncStream<ActEvent>? {
        await session.start(invocation.request)
    }

    // MARK: The values

    /// The values turn answered (`Coordinator+Turns`): parsed strictly and
    /// sanitised off the main actor — at the caps a hostile reply takes up to
    /// about 0.6 s in a release build (THREAT-MODEL T21) — then the card, or
    /// one sentence and nothing sent.
    func valuesArrived(_ reply: String) {
        guard let invocation = current, isOnScreen(invocation), !invocation.valuesChecking, !invocation.stopped,
              host?.session.actCard == nil
        else { return }
        let binding = invocation.binding
        invocation.valuesChecking = true
        let sentSelection = invocation.sentSelection
        let typedPrompt = invocation.typedPrompt
        Task { @MainActor [weak self] in
            let checked = await Task.detached(priority: .userInitiated) {
                Self.check(reply, binding: binding, sentSelection: sentSelection, typedPrompt: typedPrompt)
            }.value
            self?.valuesChecked(checked, of: invocation)
        }
    }

    /// `ActValuesParser`, then `ActSanitiser`: a pure function of its inputs,
    /// so it runs on any thread.
    private nonisolated static func check(_ reply: String, binding: ActBinding, sentSelection: String,
                                          typedPrompt: String) -> Result<ActSanitised, ActValuesRefusal>
    {
        switch ActValuesParser.parse(reply, binding: binding) {
        case let .success(parsed):
            let sanitised = ActSanitiser.sanitise(parsed, binding: binding, sentSelection: sentSelection,
                                                  typedPrompt: typedPrompt)
            return sanitised.report.isRefused ? .failure(.overCap) : .success(sanitised)
        case let .failure(refusal):
            return .failure(refusal)
        }
    }

    /// The checked values, back on the main actor — where everything read
    /// before the hop may have changed (CLAUDE.md pattern 5): the act may
    /// have stopped, its popover closed, or another act begun. Shown only on
    /// the card of the invocation they were asked for, still on screen and
    /// still without one.
    private func valuesChecked(_ checked: Result<ActSanitised, ActValuesRefusal>, of invocation: Invocation) {
        invocation.valuesChecking = false
        guard let host, current === invocation, isOnScreen(invocation), !invocation.stopped,
              host.session.actCard == nil
        else { return }
        let binding = invocation.binding
        let sanitised: ActSanitised
        switch checked {
        case let .success(made): sanitised = made
        case let .failure(refusal):
            log.notice("the act's values were refused: \(String(describing: refusal), privacy: .public)")
            stop(invocation, refusal == .overCap ? .overCap : .valuesRefused)
            return
        }
        invocation.sanitised = sanitised
        // The card as the act stands: everything the act session said
        // before it — a Ready, a withdrawal, an expiry — is applied to it
        // (`SessionModel.showActCard`, `ActBeforeCard`; the M8 review's
        // COMMIT-1, CARD-10), so it turns Ready on screen, and auto is asked,
        // only while the act still is Ready.
        host.session.showActCard(ActCardModel.make(binding: binding, sanitised: sanitised))
        guard host.session.actCard?.status == .ready else { return }
        invocation.readyShownAt = .now
        decideAuto(invocation)
    }

    /// The values turn failed, was stopped or was cut off.
    func valuesFailed() {
        guard let invocation = current, host?.session.actCard == nil else { return }
        stop(invocation, .valuesFailed)
    }

    // MARK: The act session's events

    private func handle(_ event: ActEvent, of invocation: Invocation) {
        let onScreen = isOnScreen(invocation)
        switch event {
        case .connecting:
            if onScreen { host?.session.applyActEvent(.connecting) }
        case let .ready(ready):
            invocation.ready = ready
            log.info("the bound call is ready for the card")
            if let recommit = invocation.recommit {
                invocation.recommit = nil
                if onScreen { host?.session.applyActEvent(.ready(Self.shape(ready.autoVerdict))) }
                invocation.readyShownAt = .now
                // The user's ⌘⏎ on the expired card is the say-so — for a
                // request that asks what the one the card drew asked (§0.5), on a
                // card still on screen, whose fields still read what was
                // pressed on: the card stays editable while the act starts
                // again, and an edit since, or a close, leaves it Ready for
                // a ⌘⏎ of its own rather than sending words it no longer
                // shows.
                if onScreen, ActRules.mayRecommit(previous: recommit.previous, next: ready),
                   let card = host?.session.actCard, card.status == .ready,
                   invocation.binding.input(with: card.values) == recommit.values
                {
                    commit(recommit.values, of: invocation, auto: false)
                }
                return
            }
            // Before the card, the session keeps it for the card
            // (`ActBeforeCard`); on a card, it turned Ready on screen now.
            guard onScreen else { return }
            host?.session.applyActEvent(.ready(Self.shape(ready.autoVerdict)))
            guard host?.session.actCard?.status == .ready else { return }
            invocation.readyShownAt = .now
            decideAuto(invocation)
        case .withdrawing:
            // The CLI took its request back: no card is Ready for it, before
            // the card or on it, and auto is not asked after it (the M8
            // review's COMMIT-1, CARD-4). Its last word follows.
            invocation.ready = nil
            invocation.readyShownAt = nil
            invocation.autoDecided = true
            if onScreen { host?.session.applyActEvent(.withdrawing) }
        case let .sent(sent):
            log.notice("act sent")
            if onScreen {
                catchUpWithTheCommit(invocation)
                let outcome = host?.session.applyActEvent(.sent(reply: sent.reply, tooLongToShow: sent.tooLongToShow))
                if outcome == .stopValues { host?.stopActValues() }
            }
            finish(invocation)
        case let .vendorError(reply):
            log.notice("act came back an error from its vendor")
            if onScreen {
                catchUpWithTheCommit(invocation)
                if host?.session.applyActEvent(.vendorError(reply: reply)) == .stopValues { host?.stopActValues() }
            }
            finish(invocation)
        case let .refused(refusal):
            log.notice("act refused: \(refusal.label, privacy: .public)")
            let stop = Self.stop(refusal, vendor: Copy.Act.vendor(invocation.serverName))
            // On the card, or before it as the Act state's line — Glint's
            // own stop, already said, stands.
            if onScreen, !invocation.stopped {
                host?.session.applyActEvent(.stopped(stop))
                host?.stopActValues()
            }
            finish(invocation)
        case let .mayHaveHappened(violation):
            log.error("act may have happened: \(violation.label, privacy: .public)")
            // On the card; before it, at once, over whatever the line said —
            // "Writing the fields…" or Glint's own stop — and the values turn
            // stopped (`SessionModel.applyActEvent`; the M8 review's
            // COMMIT-1, CARD-4). For any reason the act session gives.
            if onScreen,
               host?.session.applyActEvent(.mayHaveHappened(Self.mayHaveHappened(violation))) == .stopValues
            {
                host?.stopActValues()
            }
            // Said in the menu bar too, until dismissed: the popover may be
            // gone, or about to be (DESIGN decision 197).
            note(.mayHaveHappened(label: invocation.label))
            finish(invocation)
        case .expired:
            log.notice("act expired before the commit; nothing approved")
            // What ⌘⏎ starts again is held to: this Ready, if the card drew
            // it, or the one before a restart that expired before its own —
            // never a Ready seen only before the card (`ActExpiry`; the M8
            // review's COMMIT-6, CR-1) — and the card says which. A restart's
            // pending recommit goes with its process, and auto is not asked
            // after an expiry.
            invocation.expiry.expired(ready: invocation.ready, drawnOnCard: invocation.readyShownAt != nil)
            if onScreen { host?.session.applyActEvent(.expired(restartSends: invocation.expiry.heldTo != nil)) }
            invocation.recommit = nil
            invocation.ready = nil
            invocation.readyShownAt = nil
            invocation.autoDecided = true
        case .spilled:
            log.error("act left something on disk Glint would not remove")
            note(.spilled)
        }
    }

    /// The act's last word: the next chip may start one. The stream ends on
    /// its own after a `.spilled` that may follow.
    private func finish(_ invocation: Invocation) {
        guard current === invocation else { return }
        current = nil
    }

    /// The act process's stream ended. An expired card on screen keeps its
    /// invocation, for ⌘⏎ to start again; one whose popover has gone lets the
    /// next chip start an act.
    private func processEnded(_ invocation: Invocation, generation: Int) {
        guard generation == invocation.processGeneration else { return }
        invocation.processRunning = false
        if !invocation.open { finish(invocation) }
    }

    /// The allow was written and the vendor's answer is already here — the
    /// stream can deliver it before `commit`'s own answer returns: the card
    /// turns `sending` first, saying whether auto sent it.
    private func catchUpWithTheCommit(_ invocation: Invocation) {
        guard invocation.committing || invocation.committed, host?.session.actCard?.status == .ready else { return }
        host?.session.applyActEvent(.committed(auto: invocation.commitWasAuto))
    }

    private func isOnScreen(_ invocation: Invocation) -> Bool {
        invocation.open && current === invocation && host?.session.state == .act
    }

    /// The act stopped before there was a card: the sentence, the values
    /// turn and the act process both ended.
    private func stopBeforeCard(_ stop: Copy.Act.Stop) {
        host?.session.stopActBeforeCard(Copy.Act.stopped(stop))
    }

    private func stop(_ invocation: Invocation, _ stop: Copy.Act.Stop) {
        invocation.stopped = true
        if host?.session.actCard == nil {
            stopBeforeCard(stop)
        } else {
            host?.session.applyActEvent(.stopped(stop))
        }
        host?.stopActValues()
        Task { [session] in await session?.cancel() }
    }

    // MARK: Auto (§0.6)

    /// Asked once, when both the values and the Ready are in. An act goes
    /// unread only on `ActAuto.verdict == .allow`, with the values exactly as
    /// sanitised; otherwise the card says why. **The one way to a chip's
    /// unread act.**
    private func decideAuto(_ invocation: Invocation) {
        guard !invocation.autoDecided, let ready = invocation.ready, let sanitised = invocation.sanitised,
              let card = host?.session.actCard, card.status == .ready
        else { return }
        invocation.autoDecided = true
        let binding = invocation.binding
        let since = lastAuto[invocation.actionID].map { ContinuousClock.now - $0 }
        let optIn = optIns.optIn(for: invocation.actionID)
        let verdict = ActAuto.verdict(ActAuto.Facts(
            requestedMode: binding.mode, knownTable: binding.knownTable,
            optInCovers: optIn?.covers(binding, of: invocation.action) ?? false,
            sendConfirmed: optIn?.sendConfirmed ?? false, report: sanitised.report,
            invocationLive: invocation.open && invocation.live, userEdited: card.values != sanitised.values,
            sinceLastAuto: since,
            requestShape: Self.shape(ready.autoVerdict)
        ))
        switch verdict {
        case .allow:
            sendWithoutReview(invocation, values: sanitised.values)
        case let .showCard(why):
            host?.session.setActAutoNote(Copy.Act.autoNote(why))
        }
    }

    /// Auto's one way to commit: the sanitised values, unedited.
    private func sendWithoutReview(_ invocation: Invocation, values: ActValues) {
        guard let input = invocation.binding.input(with: values) else {
            host?.session.showActProblem(Copy.Act.stopped(.inputRejected))
            return
        }
        lastAuto[invocation.actionID] = .now
        log.notice("an act goes by auto")
        commit(input, of: invocation, auto: true)
    }

    // MARK: ⌘⏎

    /// ⌘⏎ on the card (`PopoverCallbacks.commitAct`): a conversation's head
    /// card's, or a chip's card's.
    func commitPressed(_ press: ActCommitPress) {
        if conversation != nil {
            conversationCommitPressed(press)
            return
        }
        guard let invocation = current, isOnScreen(invocation), let card = host?.session.actCard,
              card.status.mayCommit, !invocation.committing
        else { return }
        if let problem = card.commitProblem {
            host?.session.showActProblem(Copy.Act.stopped(problem))
            return
        }
        guard let input = invocation.binding.input(with: card.values) else {
            host?.session.showActProblem(Copy.Act.stopped(.inputRejected))
            return
        }
        if card.status == .expired {
            // A new process, the card's values kept: committed on its Ready
            // only if that asks what the last Ready the card drew asked
            // (§0.5); where the card never drew one, nothing is committed and
            // the card turns Ready for a ⌘⏎ of its own (`ActExpiry`; the M8
            // review's COMMIT-6, CARD-10, CR-1). The press must still be a
            // press: no repeat, no composition.
            guard !press.isRepeat, !press.hasMarkedText else { return }
            invocation.recommit = invocation.expiry.heldTo.map { ($0, input) }
            host?.session.applyActEvent(.connecting)
            startProcess(invocation)
            return
        }
        let key = ActRules.CommitKey(downAt: press.downAt, isRepeat: press.isRepeat,
                                     hasMarkedText: press.hasMarkedText)
        guard ActRules.keyMayCommit(key, readyAt: invocation.readyShownAt) else {
            log.notice("a commit key before the card was ready, a repeat or a composition: dropped")
            return
        }
        commit(input, of: invocation, auto: false)
    }

    /// The allow, for exactly `input`, to the Ready waiting now.
    private func commit(_ input: JSONValue, of invocation: Invocation, auto: Bool) {
        guard let ready = invocation.ready, let token = ActRules.token(for: ready, values: input), let session else {
            return
        }
        invocation.committing = true
        invocation.commitWasAuto = auto
        Task { @MainActor [weak self] in
            let answer = await session.commit(token, values: input)
            guard let self else { return }
            invocation.committing = false
            switch answer {
            case .allowed:
                invocation.committed = true
                if isOnScreen(invocation) { host?.session.applyActEvent(.committed(auto: auto)) }
            case .notReady:
                // The act ended meanwhile; its last word says how.
                break
            case .stale:
                if isOnScreen(invocation) { host?.session.showActProblem(Copy.Act.stopped(.callDiffered)) }
            case let .rejected(refusal):
                log.notice("the card's values were rejected: \(refusal.label, privacy: .public)")
                if isOnScreen(invocation) {
                    host?.session.showActProblem(Copy.Act.stopped(Self.stop(refusal, vendor: "")))
                }
            }
        }
    }

    // MARK: Ending

    /// The popover closed — Esc, `resignKey`, a Space change — or the
    /// session otherwise ended: the act is cancelled. Before the allow
    /// nothing was approved; after it, its last word is "may have happened",
    /// which the menu bar keeps.
    func sessionEnded() {
        conversationSessionEnded()
        chipSessionEnded()
    }

    /// A chip's act, as its popover closes or the Mac sleeps: cancelled, or
    /// over here when no process is left to say a last word.
    private func chipSessionEnded() {
        guard let invocation = current, invocation.open else { return }
        invocation.open = false
        invocation.live = false
        // An expired card had no process left to end: nothing will say a
        // last word, so the act is over here.
        guard invocation.processRunning else {
            finish(invocation)
            return
        }
        Task { [session] in await session?.cancel() }
    }

    /// Something happened outside the popover — a click, a key, a selection
    /// elsewhere: the invocation is no longer live, for auto (§0.6).
    func activityElsewhere() {
        current?.live = false
        conversation?.live = false
    }

    /// The Mac is going to sleep, and every act process goes with it (T25). A
    /// conversation is cancelled with its popover still open — sleep does not
    /// close it — so its end is drawn there (`conversationWillSleep`; the
    /// review's F4); a chip's act ends as a close ends it.
    func enginesWillStop() {
        conversationWillSleep()
        chipSessionEnded()
        // A connect waiting for the user goes with the sleep: memory only, for
        // minutes, and a wake is no one coming back (2026-11-17).
        dropPendingConnect(.sleep)
        Task { [session] in await session?.cancel() }
        // ChatGPT's act processes go with the sleep too (T25).
        Task { [chatGPT = session(for: .chatgpt)] in await chatGPT?.cancel() }
    }

    /// Quit: nothing spawns after it.
    func shutdown() async {
        dropPendingConnect(.quit)
        current?.open = false
        current?.live = false
        conversation?.open = false
        conversation?.live = false
        await session?.shutdown()
        await session(for: .chatgpt)?.shutdown()
    }

    // MARK: The note an act left

    /// Added to the note not dismissed yet, never put in its place
    /// (`ActAttention.note(_:after:)`; the M8 review's COMMIT-4, CARD-9): a
    /// spill after a "may have happened", or a second act's note, keeps the
    /// first act's label until Dismiss.
    func note(_ attention: ActAttention) {
        let kept = ActAttention.note(attention, after: connect.note)
        connect.note = kept
        connectionsState.note = kept
        attentionChanged(kept)
    }

    /// An act-recipe process outside an act left something on disk Glint
    /// would not remove — a learn whose example call may have run, or what
    /// the launch sweep found (the review's PROCESS-5, PROCESS-6): the note
    /// an act's `.spilled` raises.
    func noteLeftOnDisk() {
        log.error("an act-recipe process left something on disk Glint would not remove")
        note(.spilled)
    }

    /// At launch, before any act: what a run Glint could not end — a crash,
    /// a force quit — left behind is removed under the act's own rules, and
    /// anything it would not remove is said (`ActSession.sweepLeftovers`). The
    /// connections as last listed are in place at once, so the first sentence
    /// routes; a new listing follows the sweep, which holds the session's slot.
    func launch() {
        guard let session else { return }
        publishConnections()
        Task { @MainActor [weak self] in
            if await session.sweepLeftovers() == .kept { self?.noteLeftOnDisk() }
            self?.discoverConnections()
        }
    }

    // MARK: Mapping GlintEngines' answers into GlintUI's words

    /// `ActRules.AutoVerdict` as `ActAuto` reads it: `.mayAllow` is the only
    /// verdict that becomes `.measured`.
    static func shape(_ verdict: ActRules.AutoVerdict) -> ActAuto.RequestShape {
        switch verdict {
        case .mayAllow: .measured
        case let .showCard(reason): .showCard(reason: reason)
        case let .managedPolicy(reason): .managedPolicy(reason: reason)
        }
    }

    static func stop(_ refusal: ActRefusal, vendor: String) -> Copy.Act.Stop {
        // Claude Code changed in a way this Glint does not know — a
        // capability gone, an answer of a shape act mode was not built
        // against — says so, whatever the case (`ActRefusal.isCLIChange`
        // [Engines]; the owner, 2026-11-17).
        if refusal.isCLIChange { return .cliChanged }
        return switch refusal {
        case .busy: .busy
        case .couldNotStart: .couldNotStart
        case let .connectorNotReady(server): .connectorNotReady(vendor: Copy.Act.vendor(server))
        case let .reconnect(server, _): .reconnect(vendor: Copy.Act.vendor(server))
        case let .connectorStatus(server, _): .connectorNotReady(vendor: Copy.Act.vendor(server))
        case .toolMissing: .toolMissing(vendor: vendor)
        case .cliChanged, .cliShape: .cliChanged
        case .notAnAccountConnector, .collision, .unexpectedSetup, .invariant, .protocolDrift, .unexpectedRequest,
             .modeChanged:
            .setupDiffered
        case .stalled: .stalled
        case .wrongCall, .deviation, .parallelCalls: .callDiffered
        case .noCall: .noCall
        case .cancelled: .cancelled
        case .withdrawn: .withdrawn
        case .processDied: .processDied
        case .inputRejected: .inputRejected
        case .breakerTripped: .breakerTripped
        // ChatGPT's act refusals (acting with ChatGPT): none is said on
        // Claude. Only ChatGPT's act session reads the Experimental switch,
        // so an act it would not start is ChatGPT's.
        case .actingOff: .actingOff(.chatgpt)
        case .approvalWithheld: .approvalWithheld
        case .fileFromMac: .fileFromMac
        }
    }

    static func mayHaveHappened(_ violation: ActViolation) -> Copy.Act.MayHaveHappened {
        switch violation {
        // A `non_execution_kind` Glint has not measured (CA-13) trips the
        // breaker as a result without an allow does, and reads as it does
        // where no breaker sentence is drawn: the hidden bound act's card. A
        // conversation that tripped says the breaker's sentence instead
        // (`conversationEnd`, keyed on `tripsBreaker`).
        case .resultWithoutAllow, .unansweredCall, .unknownNonExecutionKind: .approvedElsewhere
        case .foreignResult: .otherCall
        case .secondCallAfterAllow: .secondCall
        case .withdrawnUnresolved, .withdrawnAfterAllow: .withdrawn
        case .endedAfterAllow: .endedBeforeAnswer
        case .noResultAfterAllow: .noAnswer
        // XA-6's evidence, which only ChatGPT's act session says: an app call
        // reported progress Glint never allowed — approved somewhere else —
        // or something ran Glint never approved.
        case .progressWithoutAllow: .approvedElsewhere
        case .ranWithoutApproval: .otherCall
        }
    }
}
