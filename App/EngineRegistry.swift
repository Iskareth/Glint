//  EngineRegistry.swift — who owns the engines (ARCHITECTURE §3.6).
//
//  One instance of each engine exists for the lifetime of the app. The registry
//  is an **App** type, not a `GlintEngines` one, because choosing between
//  engines is app policy and `GlintEngines` must stay free of it (ARCHITECTURE
//  §2.1 rule 2): there is no `if engine == .claude` anywhere below, only
//  "current" and "other".
//
//  **M3 registered the real Claude engine; M4 adds ChatGPT** — `CodexEngine`,
//  assembled in `assemble(simulated:)` beside Claude. Everything else
//  — the menu, Choose your AI, the models, the meter, the switch offered on a
//  usage limit — follows from `isRegistered`, so an engine without a slot is
//  named and never offered.
//
//  **The rules are values in GlintUI**, run here: which engine a launch
//  selects and what is remembered (`EnginePreferences`), which model a request
//  carries and when an engine's models are loaded (`EngineChoice`), the meter's
//  consumers (`UsageMeter`) and the in-app sign-in (`DeviceCodeSignIn`). App
//  has no test target; those do (CLAUDE.md, pattern 2).
//
//  **Simulated mode** keeps the M1 assembly — `FakeEngine` in both slots,
//  replaying the M0 captures — for UI work that must cost no subscription
//  usage. It is a launch argument, never a setting a user can stumble into:
//  `Tools/run.sh --simulated`, or `-simulatedEngines YES` on any launch.
//  `Engine.isSimulated` is what the menu bar reads to say so out loud. Since
//  M4 its ChatGPT starts signed out, with a simulated sign-in — the browser
//  or the code — and a usage meter, so every M4 surface can be seen without
//  spending anything;
//  and it writes no preference, so nothing chosen there follows the owner
//  into a live launch (`EnginePreferences.writes`).

import Foundation
import GlintCore
import GlintEngines
import GlintUI
import os

@MainActor
@Observable
final class EngineRegistry {
    /// Which engine the user has selected, remembered across launches as
    /// `engine.selected` (`EnginePreferences`): picked in Settings › AI or on
    /// a Choose your AI tile, or in the menu bar's `Engine ▸` (PLAN §3.7).
    private(set) var selected: EngineID

    /// The last `status()` each engine reported, republished for the menu bar's
    /// needs-attention dot and for Settings › AI.
    private(set) var statuses: [EngineID: EngineStatus] = [:]

    private let engines: [EngineID: any Engine]

    /// Which engines replay a recording instead of talking to a provider.
    ///
    /// `Engine.isSimulated` is actor-isolated, so this is filled in by
    /// `refreshStatus(of:)` rather than read synchronously. The M1 prototype says
    /// so out loud in the menu bar; without it a replayed answer reads exactly
    /// like a live one, which is the confusion that property exists to rule out.
    private(set) var simulatedEngines: Set<EngineID> = []

    /// The in-app sign-in of each engine that has one (Choose your AI's
    /// Connect panel). Here rather than on the window so that every status
    /// check — the poll's, an activation's, a popover's — is numbered and
    /// observed where it begins (`refreshStatus`): a completion judged by a
    /// check that began before it would fail a sign-in that worked.
    let signIn = DeviceCodeSignIn()

    /// The usage meter's newest snapshot per engine (`usage`).
    let meter = UsageMeter()

    /// What runs a closure once no popover session is open and nothing is
    /// running on an engine — `Coordinator.whenQuiescent(engine:)`, installed
    /// by `AppDelegate`. An engine the user switched away from is ended
    /// through it, never under an open conversation nor under an answer still
    /// finishing on it in the background (M5); without it the engine's own
    /// idle teardown is the end.
    var whenQuiescent: (@MainActor (EngineID, @escaping @MainActor () -> Void) -> Void)?

    /// What runs work in an engine's own lane once no popover session is
    /// open — `Coordinator.runExclusivelyWhenIdle`, installed by
    /// `AppDelegate` (M6a). Ending the selected engine's warm process when
    /// keep-warm is turned off (`endWarmProcess`), and replacing it after a
    /// sign-in (`respawnAfterSignIn`), go through here: `shutdown()` is not on
    /// the engine's chain and ends a live turn (ENGINES §3.8), so
    /// `whenQuiescent` is not enough for the selected engine (D24, D26). A
    /// popover's first turn handed over meanwhile waits for the work
    /// (`RunBook`'s exclusive lane) rather than being cut off by it.
    var runExclusivelyWhenIdle: ((EngineID, @escaping @MainActor () async -> Void) -> Void)?

    /// Settings › AI's `Keep engines warm` (D24, default on). Read by the
    /// warm's gate (`WarmPolicy` [UI]) before anything else in `warmCurrent`.
    /// Restored at launch, before the launch warm, by `restoreKeepWarm`;
    /// changed by the user through `setKeepWarm`.
    private(set) var keepWarm = true

    /// Each engine's installation from a filesystem look alone
    /// (`Engine.installation()`, D26, D45): what Choose your AI's tiles and
    /// Settings › AI's other card show, so showing them starts no process.
    /// Looked at again while they are on screen (`refreshInstallation`) and
    /// with every status check, so a tile follows a CLI installed meanwhile
    /// (review finding 11).
    private(set) var installations: [EngineID: EngineInstallation] = [:]

    /// When a dropped gesture last asked each engine for a re-check
    /// (`recheckAfterDroppedGesture`).
    private var lastDroppedGestureRecheck: [EngineID: ContinuousClock.Instant] = [:]

    private let preferences: EnginePreferences
    private let log = Logger(subsystem: "com.iskareth.glint", category: "engines")

    /// Act mode's session (M8): `ClaudeActSession`, one process per act and
    /// never warm — or, simulated, `FakeActSession`, which spawns nothing.
    /// Not an `Engine`: it is never selected, warmed, listed or retired, and
    /// only `ActWiring` reaches it.
    let actSession: any ActSession
    /// Acting with ChatGPT's session (acting with ChatGPT, §6): live,
    /// `CodexActSession`, one `codex app-server` an act on read mode's
    /// `CODEX_HOME` — or, simulated, `FakeActSession` playing a ChatGPT
    /// script, which spawns nothing. Registering it starts nothing; each
    /// reads the switch before every spawn. Reached, as Claude's is, through
    /// `ActWiring` alone, and only once its switch is offered
    /// (`ActWiring.session(for:)`).
    let chatGPTActSession: (any ActSession)?
    /// Whether acting with ChatGPT is turned on (`ActExperimental` [Core]):
    /// in `UserDefaults`, or — simulated — in memory only, so a switch turned
    /// over replayed acts never follows the owner into a live launch (D37).
    /// Built in `assemble` with the session that reads it, so the two read
    /// one state.
    let actExperimental: ActExperimentalSwitch

    /// The auto opt-ins (M8, `ActAutoOptInStore`): kept in `UserDefaults`
    /// under `act.autoOptIns`, or — simulated — in memory only, so an opt-in
    /// given while looking at replayed acts never follows the owner into a
    /// live launch (D37). Assembled here beside the act session it belongs
    /// to; only `ActWiring` reads it.
    let actOptIns: ActAutoOptInStore

    /// The connections as discovery last listed them: in `UserDefaults`, or —
    /// simulated — in memory only, as the opt-ins are. Only `ActWiring` reads
    /// them.
    let actConnections: ActConnectionsStore
    /// Each tool's Always allow, Ask or Never (the owner's block of 2026-11-12),
    /// kept as the connections are. A rule given over a replayed act never
    /// follows the owner into a live launch (D37).
    let actToolRules: ActToolRuleStore

    /// What `EnginePauses` [Core] is read from (lane W): the engines' sticky
    /// pauses and the act breakers in `UserDefaults`, or — simulated — the
    /// simulated act session's breaker alone, in memory (D37). Only
    /// `ActWiring` reads it; the act session trips the breaker it shares.
    let pauseStore: any EnginePauseStore

    /// Told when the selection changed, by whichever way in (`select`): a move
    /// to Claude lists its connections. Installed by `AppDelegate`.
    var selectionChanged: ((EngineID) -> Void)?

    init(engines: [EngineID: any Engine], preferences: EnginePreferences, actSession: any ActSession,
         chatGPTActSession: (any ActSession)?, actExperimental: ActExperimentalSwitch, actOptIns: ActAutoOptInStore,
         actConnections: ActConnectionsStore, actToolRules: ActToolRuleStore, pauseStore: any EnginePauseStore)
    {
        self.engines = engines
        self.preferences = preferences
        self.actSession = actSession
        self.chatGPTActSession = chatGPTActSession
        self.actExperimental = actExperimental
        self.pauseStore = pauseStore
        self.actOptIns = actOptIns
        self.actConnections = actConnections
        self.actToolRules = actToolRules
        let registered = Set(engines.keys)
        selected = preferences.selectedEngine(registered: registered)
        for id in registered {
            if let chosen = preferences.chosenModel(for: id) { chosenModels[id] = chosen }
            chosenEfforts[id] = preferences.chosenEffort(for: id)
        }
    }

    func isSimulated(_ id: EngineID) -> Bool { simulatedEngines.contains(id) }

    /// The launch argument that selects simulated mode. Read from
    /// `UserDefaults`, whose argument domain is where `-simulatedEngines YES`
    /// lands; nothing in Glint ever writes it.
    static let simulatedEnginesKey = "simulatedEngines"

    /// The launch argument that picks the simulated ChatGPT act's script —
    /// `-simulatedActScript resource-read`, by `FakeActSession.ChatGPTScript`'s
    /// names — read only in simulated mode; nothing in Glint ever writes it.
    /// Claude's simulated act plays its one script, as before.
    static let simulatedActScriptKey = "simulatedActScript"

    /// The simulated ChatGPT act's script: the launch argument's, or
    /// `held-write` (OWNER-CHECKS 730) for none or a name no script has.
    static var simulatedChatGPTActScript: FakeActSession.Script {
        UserDefaults.standard.string(forKey: simulatedActScriptKey).flatMap(FakeActSession.Script.chatgpt(named:))
            ?? .chatgpt(.heldWrite)
    }

    /// The production assembly, or — with `simulated` — the M1 one: a
    /// `FakeEngine` in both slots, each carrying the id it stands in for,
    /// driven by the recorded captures of `FakeScript`.
    static func assemble(simulated: Bool) -> EngineRegistry {
        if simulated {
            // The simulated act session's breaker forgets with the process: a
            // trip over a replayed act never follows the owner into a live
            // launch (D37).
            let simulatedBreakers = InMemoryActBreakerStore()
            // Acting with ChatGPT's switch, in memory only (D37): off at every
            // launch, and read by the simulated ChatGPT act from its own actor
            // through a lock, never a hop to the main actor.
            let actExperimental = ActExperimentalSwitch(writes: false)
            return EngineRegistry(
                engines: [
                    .claude: FakeEngine(id: .claude, script: .designPrototype,
                                        usage: FakeUsage(primaryUsed: 0.23, secondaryUsed: 0.61)),
                    // Signed out, so the sign-in can be walked: the menu's
                    // `Sign in to ChatGPT…`, the Connect panel's browser
                    // sign-in or code, and the card turning ready
                    // (FakeSignIn.simulated).
                    .chatgpt: FakeEngine(id: .chatgpt, script: .designPrototype, status: .notSignedIn,
                                         models: FakeEngine.sampleChatGPTModels,
                                         signIn: .simulated,
                                         usage: FakeUsage(primaryUsed: 0.42, secondaryUsed: 0.17)),
                ],
                preferences: EnginePreferences(writes: false),
                // Acts play a script: a conversation looks up Linear's teams,
                // holds a `save_issue`, and "creates" on ⌘⏎ (M8; the owner's
                // block of 2026-11-12). No process, no connector, no usage.
                actSession: FakeActSession(breakers: simulatedBreakers),
                // Acting with ChatGPT plays one of lane C's scripts
                // (`-simulatedActScript`), honouring the switch above; its
                // breaker is ChatGPT's own in the same store. No process, no
                // usage.
                chatGPTActSession: FakeActSession(script: simulatedChatGPTActScript, breakers: simulatedBreakers,
                                                  experimental: actExperimental.reader(.chatgpt)),
                actExperimental: actExperimental,
                actOptIns: ActAutoOptInStore(writes: false),
                actConnections: ActConnectionsStore(writes: false),
                actToolRules: ActToolRuleStore(writes: false),
                pauseStore: BreakerPauseStore(breakers: simulatedBreakers)
            )
        }
        // What earlier act designs kept — remembered places, narrow Always
        // allow rules — goes at a live launch, never read and never converted
        // (the build spec §7). Simulated writes nothing, so removes nothing.
        ActRetiredPreferences.remove(from: .standard)
        // The built-in plugins each Claude Code version was seen to load
        // (ENGINES §4f): one store, so what the read-only engine learns the
        // act session's next spawn turns off too, and the other way round.
        let builtInPlugins = UserDefaultsBuiltInPluginStore()
        // What act mode learns about an unseen Claude Code — the built-ins a
        // respawn removed, what it could not, a `/clear` the model answered,
        // the version an act last completed on — is act mode's own, kept
        // across launches (`ClaudeActLearn`, ENGINES §4.12).
        let actLearned = UserDefaultsClaudeActLearnStore()
        // Acting with Claude's breaker (lane W): kept across launches, so a
        // trip holds after a relaunch and a Claude Code update, until a Glint
        // build raises the breaker generation.
        let actBreakers = UserDefaultsActBreakerStore()
        // Acting with ChatGPT's switch, in `UserDefaults` (`act.chatgpt.experimental`).
        let actExperimental = ActExperimentalSwitch(writes: true)
        return EngineRegistry(engines: productionEngines(builtInPlugins: builtInPlugins),
                              preferences: EnginePreferences(writes: true),
                              actSession: ClaudeActSession(configuration: .init(builtInPlugins: builtInPlugins,
                                                                                actLearned: actLearned,
                                                                                actBreakers: actBreakers)),
                              // Acting with ChatGPT: built here, it starts
                              // nothing. It reads the switch live before every
                              // spawn; it acts on read mode's folders (DC6,
                              // `CodexEngine`'s default) with read mode's learn
                              // store; and it trips its own engine's breaker in
                              // the store above, never Claude's.
                              chatGPTActSession: CodexActSession(configuration: .init(
                                  paths: .applicationSupport, experimental: actExperimental.reader(.chatgpt),
                                  learnStore: codexLearned, actBreakers: actBreakers
                              )),
                              actExperimental: actExperimental,
                              actOptIns: ActAutoOptInStore(writes: true),
                              actConnections: ActConnectionsStore(writes: true),
                              actToolRules: ActToolRuleStore(writes: true),
                              pauseStore: UserDefaultsEnginePauseStore())
    }

    /// What Glint learned about each Codex version (`CodexLearn`), in
    /// `UserDefaults`: one store for ChatGPT's read mode and acting with it,
    /// which learn the same facts about the same binary (DC6), so its lock
    /// makes each read-and-rewrite one step for both. Made on first use, by
    /// the live assembly only.
    private static let codexLearned = UserDefaultsCodexLearnStore()

    /// The real engines, one per provider this build speaks to.
    ///
    /// **ChatGPT is registered by one line here** — `CodexEngine`, built in
    /// M4 — and nothing else in the App names an engine type: the menu,
    /// Choose your AI, the models, the meter and the switch offered on a
    /// usage limit all follow from `isRegistered(.chatgpt)`.
    private static func productionEngines(builtInPlugins: any BuiltInPluginStore) -> [EngineID: any Engine] {
        [
            // The thinking-setting verdict is kept per CLI version across
            // launches, so finding out how the CLI answers `/config
            // thinking=false` — which may cost one model turn until ENGINES
            // §4a L3 is measured — happens once per version, not once per
            // launch. The built-in plugins learned are kept the same way, so a
            // version's extra built-in costs one free respawn, not one a launch.
            // So is everything else read mode learns about an unseen Claude
            // Code — leftover tools, comfort flags it refused, the versions
            // seen, the pause after a tool in a plain answer (`ClaudeLearn`).
            .claude: ClaudeCodeEngine(configuration: .init(thinkingVerdicts: UserDefaultsThinkingVerdictStore(),
                                                           builtInPlugins: builtInPlugins,
                                                           learnStore: UserDefaultsClaudeLearnStore())),
            // Codex in its own app-owned CODEX_HOME and HOME (PLAN §4.4,
            // layout (b)); nothing of the user's own Codex setup loads. What
            // an unseen Codex version taught Glint to switch off is kept per
            // version across launches, so it costs one restart, not one a
            // launch (`CodexLearn`). The store and the folders are acting
            // with ChatGPT's too (`assemble`).
            .chatgpt: CodexEngine(configuration: .init(learnStore: codexLearned)),
        ]
    }

    // MARK: - Models

    /// What each engine offers (`listModels()`), loaded lazily: the selected
    /// engine's at launch and on every selection, and any engine's when its
    /// status turns ready (`EngineChoice.loadsModels`). Never another engine's
    /// at launch — listing ChatGPT's models spawns `codex app-server`, as
    /// asking its status does (`refreshRoutineStatuses`).
    private(set) var availableModels: [EngineID: [ModelInfo]] = [:]

    /// The user's model choice per engine, remembered across launches
    /// (`EnginePreferences`). A preference, not content (PLAN §4.10). Chosen
    /// on the engine card in Settings › AI, or in the menu bar's `Engine ▸
    /// Model`.
    private var chosenModels: [EngineID: String] = [:]

    /// The model load running for each engine; a second asks wait for it.
    private var modelLoads: [EngineID: Task<Void, Never>] = [:]

    /// The model a request to `id` carries: the user's choice while it is on
    /// offer, otherwise `Request.engineDefaultModel` — the engine's own
    /// default, which the engine resolves. No model name lives in the App.
    func model(for id: EngineID) -> String {
        EngineChoice.model(chosen: chosenModels[id], offered: availableModels[id] ?? [])
    }

    /// The model `Model ▸` marks with ✓.
    func checkedModel(for id: EngineID) -> String? {
        EngineChoice.checkedModel(chosen: chosenModels[id], offered: availableModels[id] ?? [])
    }

    /// The user's effort per engine (M10a), remembered across launches
    /// (`EnginePreferences`); Low until chosen. A preference, not content.
    private var chosenEfforts: [EngineID: Effort] = [:]

    /// The effort a first turn to `id` carries.
    func effort(for id: EngineID) -> Effort {
        chosenEfforts[id] ?? .low
    }

    /// The model & effort list's choice (M10a; lane P draws the list). It
    /// applies from the next conversation: the engine's warm process is
    /// spawned with it from now on, and a live one on another effort is
    /// respawned on its chain before the next first turn — never under a
    /// follow-up (`Engine.preferEffort`).
    func chooseEffort(_ effort: Effort, for id: EngineID) {
        chosenEfforts[id] = effort
        preferences.setChosenEffort(effort, for: id)
        guard let engine = engines[id] else { return }
        Task { await engine.preferEffort(effort) }
    }

    func chooseModel(_ model: String, for id: EngineID) {
        chosenModels[id] = model
        preferences.setChosenModel(model, for: id)
        guard let engine = engines[id] else { return }
        Task { await engine.preferModel(model) }
    }

    /// Asks `id` what it offers and tells it the user's choice — or, when
    /// that is no longer offered, that the engine's own default stands — so
    /// its next `warm()` spawns the right model.
    func loadModels(for id: EngineID) async {
        if let running = modelLoads[id] {
            await running.value
            return
        }
        guard let engine = engines[id] else { return }
        let load = Task { @MainActor in
            availableModels[id] = await engine.listModels()
            await engine.preferModel(model(for: id))
            modelLoads[id] = nil
        }
        modelLoads[id] = load
        await load.value
    }

    /// Whether an engine exists for `id` at all, and the menu says so
    /// instead of offering a choice that does nothing.
    func isRegistered(_ id: EngineID) -> Bool { engines[id] != nil }

    var registeredEngines: Set<EngineID> { Set(engines.keys) }

    /// The selected engine: where a typed prompt goes, and the one engine
    /// kept warm (ARCHITECTURE §3.6). A turn routed elsewhere — a session's
    /// fallback, an action pinned to another engine (PLAN §3.4, lane A1) —
    /// asks for its engine by id, through `engine(_:)`.
    var current: (any Engine)? { engines[selected] }

    /// The engine to offer on a usage-limit or auth error (PLAN §3.6).
    var other: (any Engine)? { engines[otherID] }

    var otherID: EngineID { selected.other }

    func engine(_ id: EngineID) -> (any Engine)? { engines[id] }

    var currentStatus: EngineStatus? { statuses[selected] }

    /// DESIGN §9.4 offers the engine switch "only when the other engine reports
    /// `ready`" — the plan offers the switch, it does not guarantee the other
    /// engine is usable (decision 58).
    var otherEngineIsReady: Bool {
        if case .ready = statuses[otherID] { return true }
        return false
    }

    // MARK: - Lifecycle

    /// Switching engines is the registry's job and only the registry's
    /// (ARCHITECTURE §3.6). This is the **setting** — the menu's `Engine ▸`
    /// pick: it moves the pointer, remembers it, readies the new engine — its
    /// status, its models, its warm process — and ends the old engine's warm
    /// process once no popover session is open. Never under an open
    /// conversation: the session may still be on the old engine (a follow-up
    /// goes to the engine holding it), and its turn would end as a process
    /// that died. An error row's `Use ChatGPT instead` does not come here: it
    /// lasts one session and changes nothing stored (`Coordinator
    /// .switchEngine`, `SessionRules.fallback`).
    func select(_ id: EngineID) {
        guard engines[id] != nil, id != selected else { return }
        let previous = selected
        selected = id
        preferences.setSelected(id)
        selectionChanged?(id)
        Task {
            await refreshStatus(of: id)
            await loadModels(for: id)
            await warmCurrent(because: .selected)
        }
        retireWhenIdle(previous)
    }

    /// Ends `previous`'s warm process at the next idle moment, if it is still
    /// not the selected engine then and is not signing in
    /// (`EngineChoice.retires`). A process the user may never use again is
    /// memory spent for nothing; the engine spawns again if it is selected
    /// again. One signing in is left to its own teardown, which ends it once
    /// the sign-in is over.
    private func retireWhenIdle(_ previous: EngineID) {
        guard let whenQuiescent else {
            log.notice("no idle hook; the previous engine is left to its idle teardown")
            return
        }
        whenQuiescent(previous) { [weak self] in
            guard let self, let engine = engines[previous] else { return }
            let signingIn = signIn.state(for: previous).isUnderWay
            guard EngineChoice.retires(previous, selectedNow: selected, signInUnderWay: signingIn) else {
                if signingIn {
                    log.notice("the previous engine is signing in; it is left to its own teardown")
                }
                return
            }
            Task { await engine.shutdown() }
        }
    }

    /// The system prompt a warm process should be spawned with — the active
    /// voice's (lane B), so the first turn with that voice needs no reset;
    /// `nil` until one is preferred, when an engine keeps Glint's default.
    /// Held here and handed to the engine by `warmCurrent`, right before the
    /// warm it is for, as the model is: only `warm()` reads it, and only the
    /// engine `warmCurrent` warms needs it — the selected one, which a menu
    /// switch warms afresh (`select`). A turn routed elsewhere carries its own
    /// system prompt in its request.
    private(set) var preferredSystemPrompt: String?

    /// Stores the warm system prompt **synchronously**, so the order is the
    /// order asked: a warm asked for after this — the launch's, a wake's, a
    /// menu switch's — carries it, whatever task runs first (lane B's seam
    /// request). It changes nothing live (`Engine.preferSystemPrompt`).
    func preferSystemPrompt(_ system: String) {
        preferredSystemPrompt = system
    }

    /// Warmed on `current` only, and never on `other` — a warm process the user
    /// may never use is memory spent for nothing (ARCHITECTURE §3.6).
    /// Idempotent and invisible (G4). The model and the preferred system
    /// prompt are read as it is called, with no `await` before, and handed
    /// over on the engine's actor right before the warm
    /// (`Engine.warm(model:system:)`).
    ///
    /// `trigger` says who asked (M6a, D24), and **the gate comes first**,
    /// synchronously: with `Keep engines warm` off only the user reaching for
    /// an answer — a spark, a popover — warms (`WarmPolicy` [UI]); launch,
    /// wake, a selection, a sign-in and the setting itself do not
    /// (`WarmGateGrepTests`). The launch's call stays the bare
    /// `warmCurrent()` (`LaunchOrderGrepTests`).
    func warmCurrent(because trigger: WarmTrigger = .launch) async {
        guard WarmPolicy.shouldWarm(trigger, keepWarm: keepWarm) else {
            log.notice("not warming (\(String(describing: trigger), privacy: .public)): keep engines warm is off")
            return
        }
        guard let current else { return }
        let system = preferredSystemPrompt
        let length = system.map { "\($0.count) characters" } ?? "none"
        log.notice("""
        warming \(self.selected.rawValue, privacy: .public) (\(String(describing: trigger), privacy: .public)): \
        preferred system prompt \(length, privacy: .public)
        """)
        await current.warm(model: model(for: selected), effort: effort(for: selected), system: system)
    }

    /// Sleep and quit (PLAN §4.3, ENGINES §3.8): every warm process is ended,
    /// any live turn interrupted first. On wake only `current` is warmed again,
    /// and its next spawn re-runs the `init` checks before anything is sent.
    func shutdownAll() async {
        for engine in engines.values {
            await engine.shutdown()
        }
    }

    // MARK: - Keep engines warm (D24)

    /// The stored setting, at launch: in place before the launch warm, which
    /// it gates, and changing nothing else — there is nothing warm yet to end
    /// and the launch warms by itself (`EngineSettings.launch`).
    func restoreKeepWarm(_ on: Bool) {
        keepWarm = on
    }

    /// The user's switch (`EngineChoice.keepWarmChange`): on, the selected
    /// engine warms now — the returned task, which the pane waits on to read
    /// the memory again; off, its warm process ends in its exclusive lane
    /// (`endWarmProcess`). The engine that is not selected is already left to
    /// `retireWhenIdle`.
    @discardableResult
    func setKeepWarm(_ on: Bool) -> Task<Void, Never>? {
        let change = EngineChoice.keepWarmChange(from: keepWarm, to: on)
        keepWarm = on
        switch change {
        case .warmNow?:
            return Task { await warmCurrent(because: .settingChanged) }
        case .endWarmProcess?:
            endWarmProcess()
            return nil
        case nil:
            return nil
        }
    }

    /// Ends the selected engine's warm process once no popover is open, in
    /// its exclusive lane, so a turn handed over meanwhile waits rather than
    /// being cut off (ENGINES §3.8). What decides is read when the moment
    /// comes (`EngineChoice.endsWarmProcess`): turned back on meanwhile, the
    /// process — maybe warmed afresh since — stays; and an in-app sign-in
    /// under way on it is never ended — the code the user may be typing in
    /// the browser lives in that process (review finding 10). The engine's
    /// own control teardown ends it once the sign-in is over, and a sign-in
    /// that completes replaces it (`respawnAfterSignIn`), whose warm keep-warm
    /// then declines.
    private func endWarmProcess() {
        let id = selected
        guard let runExclusivelyWhenIdle else {
            log.notice("no exclusive lane; the warm process is left to its idle teardown")
            return
        }
        runExclusivelyWhenIdle(id) { [weak self] in
            guard let self, let engine = engines[id] else { return }
            let signingIn = signIn.state(for: id).isUnderWay
            guard EngineChoice.endsWarmProcess(keepWarm: keepWarm, signInUnderWay: signingIn) else {
                if signingIn {
                    log.notice("\(id.rawValue, privacy: .public) is signing in; its process is left to its own teardown")
                }
                return
            }
            log.notice("keep engines warm is off: ending \(id.rawValue, privacy: .public)'s warm process")
            await engine.shutdown()
        }
    }

    /// What the engine's warm processes hold right now: the sum of each pid's
    /// physical footprint — Activity Monitor's Memory column
    /// (`SystemMemoryFootprint` [Engines], `proc_pid_rusage`; review finding
    /// 12) — read when Settings › AI appears and never on a timer. nil when
    /// nothing is running or nothing could be read — no number is shown then
    /// (`AIState.footprintTotal` [UI], D24, U6).
    func memoryFootprint(of id: EngineID, reader: any MemoryFootprintReader = SystemMemoryFootprint()) async -> UInt64? {
        guard let engine = engines[id] else { return nil }
        let pids = await engine.residentProcessIdentifiers()
        return AIState.footprintTotal(pids.map { reader.footprintBytes(of: $0) })
    }

    // MARK: - Settings › AI and Choose your AI

    /// The engines whose in-app sign-in still needs its card — under way, or
    /// finished in the browser and waiting for the status check that turns
    /// it ready (`DeviceCodeState.keepsItsCard`): their cards stay open, and
    /// keep being checked, whichever engine is selected
    /// (`EngineChoice.paneChecks`, `cardIsOpen`; D45). Retiring an engine
    /// asks `isUnderWay` instead (`retireWhenIdle`).
    var signingIn: Set<EngineID> {
        Set(EngineID.allCases.filter { signIn.state(for: $0).keepsItsCard })
    }

    /// `Check again` (D26): the login shell's environment captured afresh —
    /// the `PATH` a CLI npm or nvm installed since launch is on — then the
    /// installation and the status looked at again.
    func checkAgain(_ id: EngineID) async {
        guard let engine = engines[id] else { return }
        await engine.refreshEnvironment()
        installations[id] = await engine.installation()
        await refreshStatus(of: id)
    }

    /// The check nobody asked for — launch, app activation, wake: the
    /// selected engine's, and no other's (`EngineChoice.routineStatusChecks`).
    /// ChatGPT's check starts `codex app-server`, so asking it at every
    /// activation would keep a process and its stores going for a user who
    /// never picks it. The other engine is asked when its answer is needed:
    /// Choose your AI showing its card, an error row that could offer the
    /// switch (`Coordinator`), a selection.
    func refreshRoutineStatuses() async {
        for id in EngineChoice.routineStatusChecks(selected: selected, registered: registeredEngines) {
            await refreshStatus(of: id)
        }
    }

    /// `refreshStatus(of:)`, waited for at most `budget` — for a caller with
    /// something on screen, or about to be. The check itself runs on and
    /// publishes its answer whenever it comes; the caller goes on with what
    /// is known. Not a task group: a group waits for all its children, and a
    /// check that has started always finishes (ARCHITECTURE §3.6). The wait
    /// also ends with the caller's cancellation, rather than spinning on a
    /// sleep that no longer sleeps.
    func refreshStatus(of id: EngineID, within budget: Duration) async {
        let refresh = RefreshMark()
        Task {
            await refreshStatus(of: id)
            refresh.done = true
        }
        let deadline = ContinuousClock.now.advanced(by: budget)
        while !refresh.done, !Task.isCancelled, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    /// The last status each engine **answered**, a failed check left out
    /// (`EngineChoice.lastAnswer`): what a status turning ready is compared
    /// with to tell a sign-in (`respawnsAfterSignIn`), so a check that failed
    /// in the middle of one does not hide it. `statuses` keeps what is shown.
    private var answeredStatuses: [EngineID: EngineStatus] = [:]

    /// The status check running for each engine. Activation refreshes every
    /// engine at the moment the setup poll makes its first check, so without
    /// this two `claude auth status` processes started together; a second
    /// request now waits for the check already running and shares its answer.
    private var statusChecks: [EngineID: Task<Void, Never>] = [:]

    /// Asks `id` for its status and publishes the answer. Every check begins
    /// here, so the in-app sign-in sees each answer with the moment its check
    /// began (`DeviceCodeSignIn.beginStatusCheck`); a status that turns ready
    /// from not signed in or not installed — the last status that answered,
    /// past any failed check (`answeredStatuses`) — replaces the engine's warm
    /// process (`EngineChoice.respawnsAfterSignIn`, D26) and then loads its
    /// models;
    /// and any other status that turns ready loads them at once
    /// (`EngineChoice.loadsModels`).
    func refreshStatus(of id: EngineID) async {
        if let running = statusChecks[id] {
            await running.value
            return
        }
        guard let engine = engines[id] else { return }
        let check = Task { @MainActor in
            let begun = signIn.beginStatusCheck()
            let status = await engine.status()
            // The filesystem's answer beside the provider's, published with
            // it, so a tile never says `Not found` over a card that a check
            // just turned `Not signed in` or `Ready` (review finding 11).
            // Free: it runs no provider binary (`Engine.installation()`).
            let installation = await engine.installation()
            let simulated = await engine.isSimulated
            // Read after the awaits, right before the status is replaced: the
            // transition is between what was known and what arrived — for a
            // sign-in, what last answered, past any check that failed.
            let previous = statuses[id]
            let answered = answeredStatuses[id]
            statuses[id] = status
            installations[id] = installation
            answeredStatuses[id] = EngineChoice.lastAnswer(before: answered, now: status)
            if simulated { simulatedEngines.insert(id) } else { simulatedEngines.remove(id) }
            statusChecks[id] = nil
            signIn.observe(status, from: begun, for: id)
            if EngineChoice.respawnsAfterSignIn(previous: answered, now: status) {
                respawnAfterSignIn(id)
            } else if EngineChoice.loadsModels(previous: previous, now: status, isSelected: id == selected,
                                               hasModels: !(availableModels[id] ?? []).isEmpty)
            {
                Task { await loadModels(for: id) }
            }
        }
        statusChecks[id] = check
        await check.value
    }

    /// A sign-in finished — in Terminal, in the card, anywhere — so the
    /// process spawned before it, which carries no account, is replaced
    /// (D26): ended, and for the selected engine warmed again
    /// (`.signedIn`, which keep-warm may decline). **In the engine's
    /// exclusive lane** (`runExclusivelyWhenIdle`): a popover's first turn
    /// handed over meanwhile waits for the respawn instead of being cut off by
    /// `shutdown()`, which is not on the engine's chain (ENGINES §3.8). Never
    /// `whenQuiescent` plus a detached `shutdown()`, which could end a turn
    /// handed over in between (`RespawnGrepTests`).
    ///
    /// The models load after the respawn, not beside it: listing ChatGPT's
    /// asks the process the respawn ends. `selected` is read after the
    /// shutdown, when the warm is decided — a selection made while it waited
    /// is the one warmed.
    private func respawnAfterSignIn(_ id: EngineID) {
        guard let runExclusivelyWhenIdle else {
            log.notice("no exclusive lane; \(id.rawValue, privacy: .public) keeps its process after the sign-in")
            Task { await loadModels(for: id) }
            return
        }
        log.notice("\(id.rawValue, privacy: .public) signed in; its process is replaced in its exclusive lane")
        runExclusivelyWhenIdle(id) { [weak self] in
            guard let self, let engine = engines[id] else { return }
            await engine.shutdown()
            if id == selected { await warmCurrent(because: .signedIn) }
            Task { await self.loadModels(for: id) }
        }
    }

    /// A gesture the spark gate dropped because the selected engine is not
    /// installed or not signed in (D20): its status is checked again — a
    /// sign-in in Terminal brings the spark back — at most once per interval
    /// per engine (`SparkGate.recheckDue` [UI]; ChatGPT's check starts `codex
    /// app-server`, so its interval is long). The time is recorded before the
    /// check starts, so the gestures that follow inside the interval ask
    /// nothing.
    func recheckAfterDroppedGesture() {
        let engine = selected
        let now = ContinuousClock.now
        guard SparkGate.recheckDue(last: lastDroppedGestureRecheck[engine], now: now, engine: engine) else { return }
        lastDroppedGestureRecheck[engine] = now
        log.notice("re-checking \(engine.rawValue, privacy: .public) after a gesture the spark gate dropped")
        Task { await refreshStatus(of: engine) }
    }

    /// Every registered engine's installation, from the filesystem and the
    /// login shell's `PATH` alone: no provider binary runs
    /// (`Engine.installation()`, ENGINES §3.2). The one process a look can
    /// start is the login shell, asked again past its back-off when its last
    /// capture failed.
    func refreshInstallations() async {
        for id in engines.keys { await refreshInstallation(of: id) }
    }

    /// One engine's installation, looked at again — the tiles' look while
    /// Choose your AI or Settings › AI is on screen (`EngineSettings
    /// .pollInstallation`, review finding 11), so a CLI installed meanwhile
    /// turns its tile `Found`. The look alone: no status, no provider binary.
    func refreshInstallation(of id: EngineID) async {
        guard let engine = engines[id] else { return }
        installations[id] = await engine.installation()
    }

    // MARK: - Sign-in (Choose your AI)

    /// The user's `Sign in with a code instead` / `Get a new code`. The
    /// engine's own sign-in (`Engine.beginSignIn`) — for Codex, the official
    /// binary's device code, the fallback since 2026-11-29; Glint shows the
    /// page and the code and never sees a password or a token (PLAN §4.4, §5).
    func requestSignIn(_ id: EngineID) {
        guard let engine = engines[id] else { return }
        signIn.request(id) { await engine.beginSignIn(.deviceCode) }
    }

    /// The user's `Sign in to ChatGPT` — on the card or in the menu — or
    /// `Sign in with your browser instead`: the engine's own browser sign-in,
    /// first since 2026-11-29. Its page goes to `open` once, as it arrives
    /// for this press (`DeviceCodeSignIn.requestBrowser`); Codex receives the
    /// result on this Mac, and Glint never sees a password or a token (PLAN
    /// §4.4, §5).
    func requestBrowserSignIn(_ id: EngineID, open: @escaping DeviceCodeSignIn.Open) {
        guard let engine = engines[id] else { return }
        signIn.requestBrowser(id, start: { await engine.beginSignIn(.browser) }, open: open)
    }

    /// The user's `Cancel`, or the step going away (`EngineSetup
    /// .cancelsSignIn`). Does nothing when no sign-in is under way.
    func cancelSignIn(_ id: EngineID) {
        guard let engine = engines[id] else { return }
        signIn.cancel(id) { await engine.cancelSignIn() }
    }

    func cancelSignIns() {
        for id in EngineID.allCases { cancelSignIn(id) }
    }

    // MARK: - Usage (the M4 meter)

    /// The newest snapshot each engine reported.
    var usage: [EngineID: UsageSnapshot] { meter.snapshots }

    /// One consumer per engine of its `usageUpdates`, started at launch and
    /// again on activation for any whose stream has ended (`UsageMeter`): a
    /// running one is left alone, and none is restarted from inside its own
    /// ending. Starting one spawns nothing — the meter only listens.
    func listenForUsage() {
        for (id, engine) in engines {
            meter.listen(id) { engine.usageUpdates }
        }
    }

    /// Asks `id` for a fresh figure — after each of its turns. Free: an engine
    /// reads it only from a process already running, and never spawns one for
    /// the meter (`Engine.refreshUsage`).
    func refreshUsage(of id: EngineID) {
        guard let engine = engines[id] else { return }
        Task { await engine.refreshUsage() }
    }

    /// Every engine's fresh figure — on activation, when the user may be about
    /// to look at the menu.
    func refreshAllUsage() {
        for id in engines.keys { refreshUsage(of: id) }
    }
}

/// Whether a status check a caller gave a budget to has finished.
@MainActor
private final class RefreshMark {
    var done = false
}
