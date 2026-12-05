//  AIState.swift — Settings › AI and Choose your AI as plain values (M6a lane
//  I; D23–D26, D45).
//
//  `EngineRegistry` [App] holds the engines' facts — status, installation,
//  models, usage, the sign-in — and `EngineSettings` [App] the section; App
//  has no test target, so what the two surfaces draw from those facts is
//  decided here and drawn by `AIPane` and `ChooseAIStep` (CLAUDE.md pattern
//  2, D2). The App gathers each engine's facts into an `AIEngineFacts`, asks
//  for the pane or the step, and draws the answer.
//
//  `AIState` itself keeps the little the registry does not: which cards the
//  user asked about (D45), whether they picked a tile (D26), where the
//  self-test is (D23), and the memory reading (D24). Nothing here starts a
//  process: which engines are asked for their status is
//  `EngineChoice.paneChecks`, and the App's poll asks only those.

import Foundation
import GlintCore
import Observation

/// What the user did in Settings › AI or Choose your AI. `EngineSettings`
/// [App] does it.
@MainActor
public protocol AIActions: AnyObject {
    /// A tile, or `Use {Engine}`: select the engine — the setting itself,
    /// remembered unless simulated (`EngineRegistry.select`).
    func pick(_ engine: EngineID)
    /// `Check` on the card of the engine that is not selected: ask its status
    /// (D45).
    func check(_ engine: EngineID)
    /// `Check again`: capture the login shell's `PATH` afresh, then look again
    /// (D26).
    func checkAgain(_ engine: EngineID)
    func copyCommand(_ command: SetupGuide.Command)
    /// Opens Terminal and nothing else (PLAN §4.3).
    func openTerminal()
    func requestCode(_ engine: EngineID)
    /// `Sign in to ChatGPT` (or `Sign in with your browser instead`): the
    /// browser sign-in, whose page opens as the answer to this press.
    func requestBrowserSignIn(_ engine: EngineID)
    /// `Open the page again`: the waiting browser sign-in's page, on this
    /// click only (PLAN §11).
    func reopenSignInPage(_ page: BrowserSignInPage)
    /// On the user's click only (PLAN §11).
    func openSignInPage(_ challenge: DeviceCodeChallenge)
    func copyCode(_ challenge: DeviceCodeChallenge)
    func cancelSignIn(_ engine: EngineID)
    func chooseModel(_ model: String, for engine: EngineID)
    func setOfferOther(_ on: Bool)
    func setKeepWarm(_ on: Bool)
    /// It spends a turn, so only this click runs it (D23).
    func runSelfTest()
}

/// One engine's facts, as the registry has them when the pane is drawn.
public struct AIEngineFacts: Sendable, Equatable {
    public let engine: EngineID
    /// The engine's own setup guide (`EngineID.setupGuide` [Engines]); `nil`
    /// for an engine this build has no flow for.
    public let guide: SetupGuide?
    /// The last status the engine reported — or, in a debug build, the
    /// previewed one (`GlintPreviewSetupStatus`) on the selected card.
    public let status: EngineStatus?
    /// From the filesystem alone (`Engine.installation()`); `nil` before the
    /// first look.
    public let installation: EngineInstallation?
    public let isSimulated: Bool
    public let signIn: EngineSetup.DeviceCodeState
    public let usage: UsageSnapshot?
    public let models: [ModelInfo]
    /// The model `Model ▸` marks (`EngineChoice.checkedModel`).
    public let checkedModel: String?

    public init(
        engine: EngineID,
        guide: SetupGuide?,
        status: EngineStatus?,
        installation: EngineInstallation?,
        isSimulated: Bool = false,
        signIn: EngineSetup.DeviceCodeState = .idle,
        usage: UsageSnapshot? = nil,
        models: [ModelInfo] = [],
        checkedModel: String? = nil
    ) {
        self.engine = engine
        self.guide = guide
        self.status = status
        self.installation = installation
        self.isSimulated = isSimulated
        self.signIn = signIn
        self.usage = usage
        self.models = models
        self.checkedModel = checkedModel
    }
}

/// Where the self-test is (D23).
public enum SelfTestProgress: Sendable, Equatable {
    case idle
    /// One tiny turn on the engine, in its exclusive lane.
    case running(EngineID)
    /// What it measured, or why it did not start (`SelfTestCopy.busy`).
    case finished(SelfTestCopy.Message)
}

/// The self-test's rows in Settings › AI: the control, and its result inline
/// — no alert (D23).
public struct SelfTestRow: Sendable, Equatable {
    public let title: String
    public let detail: String
    public let buttonTitle: String
    /// The button does nothing while a test runs; a second would be a second
    /// turn into the same engine.
    public let isBusy: Bool
    /// `Testing Claude…`, while it runs.
    public let progress: String?
    /// The last result, inline, until the next run starts.
    public let result: SelfTestCopy.Message?
}

/// One engine's card in Settings › AI.
public struct AIPaneCard: Sendable, Equatable, Identifiable {
    public let engine: EngineID
    public let isSelected: Bool
    public let content: Content
    /// `Use ChatGPT` on the engine that is not selected: picking it is the
    /// setting (`EngineRegistry.select`).
    public let useTitle: String?
    /// `Check` on a card showing only its installation: the one click that
    /// asks its status, and may start its process (D45).
    public let checkTitle: String?

    public var id: EngineID { engine }

    public enum Content: Sendable, Equatable {
        /// Its installation only, from the filesystem — the engine nobody
        /// asked about. No status, no models, no usage (D45).
        case closed(title: String, detail: String, readout: EngineReadout)
        /// Its status, its setup and, ready, its models and usage.
        case open(EngineSetup.Card)
    }
}

/// Settings › AI, whole.
public struct AIPaneState: Sendable, Equatable {
    /// The selected engine's card first.
    public let cards: [AIPaneCard]
    public let offerOther: Bool
    public let keepWarm: Bool
    /// `Uses about {n} MB while warm`, or nil for no reading.
    public let memoryLine: String?
    public let selfTest: SelfTestRow
}

/// One tile of Choose your AI: text only, no provider logo (PLAN §3.7, O10).
public struct EngineTileState: Sendable, Equatable, Identifiable {
    public let engine: EngineID
    public let title: String
    public let detail: String
    /// The installation, from the filesystem alone: showing a tile starts
    /// nothing (D26).
    public let readout: EngineReadout
    public let isSelected: Bool

    public var id: EngineID { engine }
}

/// Choose your AI, whole.
public struct ChooseAIState: Sendable, Equatable {
    public let intro: String
    public let tiles: [EngineTileState]
    /// The open cards: the picked engine's, and one whose sign-in is under
    /// way (`EngineChoice.cardIsOpen`), the picked one first.
    public let cards: [EngineSetup.Card]
    /// That the step never holds the user back, while the picked engine's CLI
    /// is not installed: nil otherwise. It says `while it installs`, which is
    /// untrue under a tile reading `Found`, and a card waiting for a sign-in
    /// says what it is waiting for itself.
    public let footnote: String?
}

@MainActor
@Observable
public final class AIState {
    /// The engines the user asked about on this visit — `Check` on Settings ›
    /// AI's other card, or a sign-in code on any card — until the route
    /// changes: a later visit asks nothing again (D45). Their cards stay open,
    /// and checked, on both surfaces.
    public private(set) var asked: Set<EngineID> = []
    /// Whether the user picked a tile in Choose your AI in this run: until
    /// then Glint may move the selection off an engine that is not installed
    /// (`EngineChoice.onboardingSelection`, D26).
    public private(set) var userPicked = false
    public private(set) var selfTest: SelfTestProgress = .idle
    /// The warm processes' physical footprint — Activity Monitor's Memory
    /// column — read when the pane appeared, and the engine it was read for;
    /// nil for no reading (D24, review finding 12).
    public private(set) var footprintBytes: UInt64?
    public private(set) var readingEngine: EngineID?

    public init() {}

    // MARK: - What the user did

    /// A tile picked: the selection is the user's now.
    public func picked() {
        userPicked = true
    }

    /// `Check` on the other card, or a sign-in started on any: its card
    /// stays open, and checked, for the rest of the visit — through a sign-in
    /// that fails, whose sentence and `Get a new code` the user is reading,
    /// and after the user picks the other engine meanwhile.
    public func ask(_ engine: EngineID) {
        asked.insert(engine)
    }

    /// The route changed — to another step or pane, between Choose your AI
    /// and Settings › AI too, or the window closed: what the user asked about
    /// belonged to the visit that ended. The next asks only about the
    /// selected engine again, and a card asked about here is never checked
    /// where it is not drawn.
    public func routeChanged() {
        asked = []
    }

    /// An error row's `Run self-test` on `engine` (D23): the engine that ran
    /// the failed turn, which after the row's own switch is not the selected
    /// one. Its card opens for the visit, as `Check` would open it, so the
    /// status the test refreshes is drawn — and a result that says "Its card
    /// above shows how to sign in." has a card above that shows it (review
    /// finding 13). The selected engine's card is open already. Asked
    /// **after** the route change that opens the pane, which forgets what was
    /// asked (`routeChanged`).
    public func selfTestRequested(on engine: EngineID, selected: EngineID) {
        guard engine != selected else { return }
        ask(engine)
    }

    // MARK: - The memory reading (D24)

    public func read(footprintBytes: UInt64?, of engine: EngineID) {
        self.footprintBytes = footprintBytes
        readingEngine = engine
    }

    /// `Keep engines warm` turned off: the warm process is about to end, so
    /// the last reading no longer describes anything.
    public func warmProcessEnding() {
        footprintBytes = nil
    }

    /// The line beside `Keep engines warm`: the reading, when it was taken of
    /// the engine selected now — another engine's figure is not this one's.
    public func memoryLine(selected: EngineID) -> String? {
        readingEngine == selected ? Self.memoryLine(footprintBytes) : nil
    }

    /// `Uses about {n} MB while warm`: the physical footprint, the figure
    /// Activity Monitor's Memory column and `top`'s MEM show (measured: a
    /// 94.7 MiB footprint read `95M` in `top`; review finding 12), in whole
    /// megabytes of 2²⁰ bytes (Activity Monitor's unit, INFERRED; the owner
    /// compares them, U6), never under 1. No reading — nothing warm, or
    /// nothing that could be read — shows no number at all, never a guess.
    public nonisolated static func memoryLine(_ bytes: UInt64?) -> String? {
        guard let bytes, bytes > 0 else { return nil }
        let megabytes = max(1, Int((Double(bytes) / 1_048_576).rounded()))
        return Copy.AI.memory(megabytes: megabytes)
    }

    /// The sum of what each warm process reported (`SystemMemoryFootprint`
    /// [Engines], one `proc_pid_rusage` per pid). A process that is gone reports
    /// nothing and adds nothing; with nothing reported there is no reading.
    public nonisolated static func footprintTotal(_ sizes: [UInt64?]) -> UInt64? {
        let reported = sizes.compactMap { $0 }
        return reported.isEmpty ? nil : reported.reduce(0, +)
    }

    // MARK: - The self-test (D23)

    public var isSelfTestRunning: Bool {
        if case .running = selfTest { true } else { false }
    }

    /// A click on `Run self-test`. False — and nothing changes — while one is
    /// running.
    public func beginSelfTest(on engine: EngineID) -> Bool {
        guard !isSelfTestRunning else { return false }
        selfTest = .running(engine)
        return true
    }

    /// The coordinator refused it: a popover is open, and its conversation
    /// may be the user's (`Coordinator.runExclusively`).
    public func selfTestRefused() {
        selfTest = .finished(SelfTestCopy.busy)
    }

    public func selfTestFinished(_ message: SelfTestCopy.Message) {
        selfTest = .finished(message)
    }

    public var selfTestRow: SelfTestRow {
        let running: EngineID? = if case let .running(engine) = selfTest { engine } else { nil }
        let result: SelfTestCopy.Message? = if case let .finished(message) = selfTest { message } else { nil }
        return SelfTestRow(title: Copy.AI.selfTest, detail: Copy.AI.selfTestCost, buttonTitle: Copy.AI.runSelfTest,
                           isBusy: running != nil, progress: running.map(Copy.AI.selfTestRunning), result: result)
    }

    // MARK: - Settings › AI

    public func pane(
        selected: EngineID,
        engines: [AIEngineFacts],
        offerOther: Bool,
        keepWarm: Bool,
        now: Date
    ) -> AIPaneState {
        let ordered = engines.filter { $0.engine == selected } + engines.filter { $0.engine != selected }
        return AIPaneState(
            cards: ordered.map { Self.card(for: $0, selected: selected, asked: asked, now: now) },
            offerOther: offerOther,
            keepWarm: keepWarm,
            memoryLine: memoryLine(selected: selected),
            selfTest: selfTestRow
        )
    }

    /// One engine's card: open — status, setup, models, usage — where
    /// `EngineChoice.cardIsOpen` says, and otherwise its installation alone,
    /// whatever status the registry may already hold for it: the other
    /// engine shows no status until the user asks (D45).
    public nonisolated static func card(for facts: AIEngineFacts, selected: EngineID, asked: Set<EngineID>,
                            now: Date) -> AIPaneCard
    {
        let engine = facts.engine
        let isSelected = engine == selected
        let open = EngineChoice.cardIsOpen(engine: engine, selected: selected, expanded: asked.contains(engine),
                                           signInUnderWay: facts.signIn.keepsItsCard)
        let content: AIPaneCard.Content = if open {
            .open(EngineSetup.card(
                for: engine, guide: facts.guide, status: facts.status, isSimulated: facts.isSimulated,
                signIn: facts.signIn, usageLine: UsageCopy.line(facts.usage, engine: engine, now: now),
                usageFraction: UsageCopy.fraction(facts.usage), models: facts.models,
                checkedModel: facts.checkedModel
            ))
        } else {
            .closed(title: engine.displayName, detail: EngineSetup.detail(for: engine),
                    readout: EngineSetup.installationReadout(facts.installation))
        }
        return AIPaneCard(engine: engine, isSelected: isSelected, content: content,
                          useTitle: isSelected ? nil : Copy.AI.use(engine),
                          checkTitle: open ? nil : Copy.AI.check)
    }

    // MARK: - Choose your AI

    /// The step: a tile per engine with its installation, and the open
    /// cards — the picked engine's, one the user asked a sign-in code on
    /// during this visit (`asked`), and one whose sign-in still needs its
    /// card — the same cards the poll checks (`EngineChoice.paneChecks`).
    /// Picking a tile is how a card opens here; the step offers no `Check`
    /// (D26).
    public nonisolated static func chooseAI(selected: EngineID, engines: [AIEngineFacts], asked: Set<EngineID>,
                                            now: Date) -> ChooseAIState
    {
        let tiles = engines.map { facts in
            EngineTileState(engine: facts.engine, title: facts.engine.displayName,
                            detail: EngineSetup.detail(for: facts.engine),
                            readout: EngineSetup.installationReadout(facts.installation),
                            isSelected: facts.engine == selected)
        }
        let ordered = engines.filter { $0.engine == selected } + engines.filter { $0.engine != selected }
        let cards = ordered
            .filter { EngineChoice.cardIsOpen(engine: $0.engine, selected: selected,
                                              expanded: asked.contains($0.engine),
                                              signInUnderWay: $0.signIn.keepsItsCard) }
            .map { facts in
                EngineSetup.card(for: facts.engine, guide: facts.guide, status: facts.status,
                                 isSimulated: facts.isSimulated, signIn: facts.signIn,
                                 usageLine: UsageCopy.line(facts.usage, engine: facts.engine, now: now),
                                 usageFraction: UsageCopy.fraction(facts.usage))
            }
        let isMissing = engines.first(where: { $0.engine == selected })?.status == .notInstalled
        return ChooseAIState(intro: EngineSetup.intro, tiles: tiles, cards: cards,
                             footnote: isMissing ? Copy.AI.chooseFootnote : nil)
    }
}
