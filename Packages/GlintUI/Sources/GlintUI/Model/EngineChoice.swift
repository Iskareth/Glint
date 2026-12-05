//  EngineChoice.swift — which engine is selected, which model a request
//  carries, and when an engine is asked what it offers (ARCHITECTURE §3.6;
//  PLAN §3.6, §7 M4).
//
//  `EngineRegistry` [App] owns the engines and runs these rules. They are
//  values here because App has no test target, and a rule that lives only in
//  its caller is untested however right it looks (CLAUDE.md, "a correct,
//  tested helper that no caller calls"). Nothing here names a provider's
//  model: a request with no choice of its own carries
//  `Request.engineDefaultModel` and the engine resolves it (ARCHITECTURE §2.1
//  rule 2). Every rule is pinned in `EngineChoiceTests`.

import Foundation
import GlintCore

public enum EngineChoice {
    /// The engine selected when nothing usable is remembered: the first
    /// registered one in `EngineID.allCases` order — Claude in every build
    /// that has it.
    public static func restoredSelection(stored: String?, registered: Set<EngineID>) -> EngineID {
        if let stored, let id = EngineID(rawValue: stored), registered.contains(id) {
            return id
        }
        return EngineID.allCases.first(where: registered.contains) ?? .claude
    }

    /// The model a request to an engine carries: the user's choice while it
    /// is still on offer — or while the offer is not known yet, since the
    /// models load lazily (`loadsModels`) and a remembered choice is the
    /// user's until the engine says otherwise — and otherwise the engine's own
    /// default. Never a model name of Glint's: that is provider knowledge, and
    /// a hard-coded one sent to the other engine is a request it cannot serve.
    public static func model(chosen: String?, offered: [ModelInfo]) -> String {
        guard let chosen, !chosen.isEmpty else { return Request.engineDefaultModel }
        if offered.isEmpty || offered.contains(where: { $0.id == chosen }) { return chosen }
        return Request.engineDefaultModel
    }

    /// The efforts the model & effort list offers (M10a; the owner's
    /// 2026-11-05 list): Low — the default, today's — Medium and High. The
    /// CLIs' `xhigh` and `max` are not offered.
    public static let offeredEfforts: [Effort] = [.low, .medium, .high]

    /// The effort a first turn carries on an engine: the user's stored
    /// choice while it is one of `offeredEfforts`, Low otherwise — an absent,
    /// damaged or unoffered value costs the user nothing they did not choose
    /// (effort is usage). Acts never ask: `ActRecipe` fixes theirs.
    public static func effort(chosen: String?) -> Effort {
        guard let chosen, let effort = Effort(rawValue: chosen), offeredEfforts.contains(effort) else { return .low }
        return effort
    }

    /// The model a turn carries when an action may pin one (PLAN §3.4, M5).
    ///
    /// * **A pinned model applies only on its own engine.** `claude:opus`
    ///   run after `Use ChatGPT instead` goes to ChatGPT with ChatGPT's own
    ///   model, never `opus`: a model id is one provider's word, and the
    ///   other cannot serve it.
    /// * **A pinned id the engine does not offer** — once its offer is known
    ///   — gives way to the engine's own default, and says so
    ///   (`pinnedModelUnavailable`), so the App can log it and the Inspector
    ///   can name the action. Not the user's Engine ▸ Model choice: the
    ///   action asked for a model, and the engine's default is the neutral
    ///   answer when it cannot have it.
    /// * **An offer not loaded yet passes the id through**, as `model(chosen:
    ///   offered:)` does for the user's choice: the engine resolves it, and
    ///   refuses what it cannot run.
    ///
    /// With no pinned model it is `model(chosen:offered:)`.
    public static func requestModel(
        pinned: String?,
        pinEngine: EngineID?,
        runningOn: EngineID,
        chosen: String?,
        offered: [ModelInfo]
    ) -> ModelRequest {
        guard let pinned, !pinned.isEmpty, pinEngine == runningOn else {
            return ModelRequest(model: model(chosen: chosen, offered: offered), pinnedModelUnavailable: false)
        }
        if offered.isEmpty || offered.contains(where: { $0.id == pinned }) {
            return ModelRequest(model: pinned, pinnedModelUnavailable: false)
        }
        return ModelRequest(model: Request.engineDefaultModel, pinnedModelUnavailable: true)
    }

    /// Whether `model` reads an attached screenshot, from what its engine
    /// offers. A model the offer does not list — or an offer not loaded yet
    /// — is taken to read them: the engine refuses an image turn it cannot
    /// take with `.imagesUnsupported` before anything is written (ENGINES
    /// §3.4), and the popover offers `Send without screenshot` (DESIGN
    /// decision L12). `Request.engineDefaultModel` is the model the offer
    /// names its default.
    public static func acceptsImages(model: String, offered: [ModelInfo]) -> Bool {
        let info = model == Request.engineDefaultModel
            ? offered.first(where: \.isDefault)
            : offered.first { $0.id == model }
        return info?.acceptsImages ?? true
    }

    /// The route a follow-up continues on (M5): the engine holding the
    /// conversation, with the model its last turn there carried — a pinned
    /// chip's `opus` too, since the conversation's process runs it — and,
    /// with no turn on that engine to go by, the model a request would carry
    /// (`model(chosen:offered:)`). A last turn on the other engine says
    /// nothing about this one's model: a model id is one provider's word.
    ///
    /// A follow-up carries no model of its own (`FollowUp`); What's sent and
    /// the capture button below an answer go by this. Whether the model reads
    /// images is read from the offer as it is now (`acceptsImages`), which
    /// may have loaded since the last turn was sent.
    public static func conversationRoute(
        on engine: EngineID,
        lastTurn: TurnRoute?,
        chosen: String?,
        offered: [ModelInfo]
    ) -> TurnRoute {
        let carried = lastTurn.flatMap { $0.engine == engine ? $0.model : nil }
            ?? model(chosen: chosen, offered: offered)
        return TurnRoute(engine: engine, model: carried, acceptsImages: acceptsImages(model: carried, offered: offered))
    }

    /// The model `Model ▸` marks with ✓: the one a request would carry, and
    /// when that is the engine's own default, the one the engine lists as its
    /// default. `nil` when the engine names no default — nothing is marked
    /// rather than a guess.
    public static func checkedModel(chosen: String?, offered: [ModelInfo]) -> String? {
        let model = model(chosen: chosen, offered: offered)
        guard model == Request.engineDefaultModel else { return model }
        return offered.first(where: \.isDefault)?.id
    }

    /// Whether a status the registry just received is a reason to ask the
    /// engine for its models — the one load that is not a selection (a
    /// selection always loads).
    ///
    /// * Only a ready engine has models worth listing: Codex lists none before
    ///   sign-in (ENGINES §4.8), so a list taken then is empty.
    /// * A status that **turns** ready from a known other one — a sign-in
    ///   finished in Choose your AI, a login shell that answered at last —
    ///   loads, selected or not: the engine is now usable, and the next time
    ///   it is picked its Model ▸ is already there.
    /// * The first status after launch is not a turn: the launch loads only
    ///   the selected engine's models, and never spawns another engine's
    ///   process to list them (ARCHITECTURE §3.6, "never warm `other`"). For
    ///   the selected one it loads only if that launch load came back empty —
    ///   it ran before the engine could answer.
    /// * Ready to ready loads nothing more, except for the selected engine
    ///   whose list is still empty, which every later check retries — each is
    ///   a user's activation or a step on screen, never a timer.
    public static func loadsModels(
        previous: EngineStatus?,
        now: EngineStatus?,
        isSelected: Bool,
        hasModels: Bool
    ) -> Bool {
        guard case .ready = now else { return false }
        switch previous {
        case .notInstalled, .notSignedIn, .error: return true
        case nil, .ready: return isSelected && !hasModels
        }
    }

    /// The engines a check nobody asked for — launch, app activation, wake —
    /// asks for their status: the selected one, and no other. A status check
    /// is not free for every engine: ChatGPT's starts `codex app-server`,
    /// which stays a minute and writes its stores into Glint's `CODEX_HOME`
    /// (ENGINES §4.8), and at every activation of a user who never picks
    /// ChatGPT that is the process ARCHITECTURE §3.6 keeps off `other`. The
    /// other engine is asked when someone needs its answer: Choose your AI
    /// showing its card (`EngineStatusPoller`), a row that could offer the
    /// switch to it (`SessionRules.checksOtherEngineFirst`), and a selection.
    public static func routineStatusChecks(selected: EngineID, registered: Set<EngineID>) -> [EngineID] {
        registered.contains(selected) ? [selected] : []
    }

    /// Whether the engine a selection moved away from is ended once no
    /// session is open — checked when that moment comes, not when the switch
    /// was made: a user who switched away and straight back has made it
    /// current again, and the current engine's warm process is the one thing
    /// that must not be ended (ARCHITECTURE §3.6).
    ///
    /// Nor while its in-app sign-in is under way (`DeviceCodeState
    /// .isUnderWay` — a code being fetched or on screen): the sign-in runs
    /// in that engine's process, and ending it killed a code the user may be
    /// typing in the browser that moment, for picking the other engine in
    /// `Engine ▸` to keep working (M4 review, finding 10). The engine's own
    /// teardown ends the process once the sign-in is over — Codex keeps a
    /// control process while one is live and lets it go about a minute
    /// after — so nothing is left behind for good.
    public static func retires(_ previous: EngineID, selectedNow: EngineID, signInUnderWay: Bool) -> Bool {
        previous != selectedNow && !signInUnderWay
    }

    // MARK: - Settings › AI and Choose your AI (M6a)

    /// Choose your AI's one automatic switch (D26): to the other engine when
    /// the selected one's CLI is **not installed** and the other's **is**,
    /// and only until the user picks a tile. `nil` keeps the selection.
    ///
    /// Only a filesystem answer counts (`EngineInstallation`, which starts no
    /// process): an engine merely signed out is still the user's choice —
    /// its card offers the sign-in — and an installation that could not be
    /// looked up (`.unknown`, a login shell that did not answer) is not
    /// "missing", because the CLI may be on a `PATH` only that shell knows.
    public static func onboardingSelection(
        selected: EngineID,
        installations: [EngineID: EngineInstallation],
        userPicked: Bool
    ) -> EngineID? {
        guard !userPicked else { return nil }
        let other = selected.other
        guard installations[selected] == .notFound, installations[other] == .found else { return nil }
        return other
    }

    /// Whether a status that just arrived replaces the engine's warm process
    /// (D26): only a **transition** into ready from not signed in or not
    /// installed. A process spawned before the sign-in carries no account —
    /// a warm spawn does not check for one (`ClaudeCodeEngine.prepareWarm`
    /// [Engines]) — so the first answer after a sign-in in Terminal or in the
    /// card would fail on it.
    /// The first status after launch, ready to ready, and a failed check that
    /// answers again are not a sign-in, and replace nothing.
    ///
    /// `previous` is the last status that **answered** (`lastAnswer`), not
    /// the last one published: a check that fails between the two — a
    /// `claude auth status` timing out under load while the user signs in in
    /// Terminal, a check failing during the in-app sign-in — must not hide
    /// the sign-in it fell in the middle of (review finding 7).
    public static func respawnsAfterSignIn(previous: EngineStatus?, now: EngineStatus?) -> Bool {
        guard case .ready = now else { return false }
        switch previous {
        case .notSignedIn, .notInstalled: return true
        case nil, .ready, .error: return false
        }
    }

    /// What the next status is compared with to tell a sign-in
    /// (`respawnsAfterSignIn`): the last status that answered. A failed check
    /// (`.error`) says nothing about the account, so the answer before it
    /// stands; every other status replaces it.
    public static func lastAnswer(before answered: EngineStatus?, now: EngineStatus?) -> EngineStatus? {
        switch now {
        case .error?, nil: answered
        case .notInstalled?, .notSignedIn?, .ready?: now
        }
    }

    /// The engines Settings › AI and Choose your AI ask for their status
    /// (D45): the selected one; any the user asked about on this visit —
    /// `Check`, or a sign-in code (`AIState.asked`); and any whose in-app
    /// sign-in still needs its card (`DeviceCodeState.keepsItsCard`: under
    /// way, or finished in the browser and waiting for the check that
    /// confirms it). The same engines whose cards are open (`cardIsOpen`).
    /// **Never another engine just because the pane appeared**: ChatGPT's
    /// check starts `codex app-server` (`routineStatusChecks`), and a Claude
    /// user with Codex installed would start it on every visit.
    public static func paneChecks(
        selected: EngineID,
        explicitlyAsked: Set<EngineID>,
        signingIn: Set<EngineID>
    ) -> Set<EngineID> {
        Set([selected]).union(explicitlyAsked).union(signingIn)
    }

    /// Whether `engine`'s card is open — its status, its setup and, ready,
    /// its models and usage — rather than its installation alone: the
    /// selected engine's, one the user asked about (`expanded`), and **one
    /// whose sign-in still needs it, whichever engine is selected**
    /// (`signInUnderWay`, fed `DeviceCodeState.keepsItsCard`), so picking
    /// Claude in `Engine ▸` mid-sign-in leaves the ChatGPT card showing its
    /// code, and then turning ready once the sign-in is confirmed
    /// (`retires` keeps its process; OWNER-CHECKS 27).
    public static func cardIsOpen(engine: EngineID, selected: EngineID, expanded: Bool, signInUnderWay: Bool) -> Bool {
        engine == selected || expanded || signInUnderWay
    }

    /// What turning `Keep engines warm` from `old` to `new` does (D24): on,
    /// the selected engine warms now; off, its warm process ends in its
    /// exclusive lane once no popover is open (`EngineRegistry`
    /// [App]). The same value twice does nothing.
    public static func keepWarmChange(from old: Bool, to new: Bool) -> KeepWarmChange? {
        guard old != new else { return nil }
        return new ? .warmNow : .endWarmProcess
    }

    /// Whether the keep-warm teardown ends the selected engine's process when
    /// its moment comes in the exclusive lane (D24): only while the setting is
    /// still off — turned back on meanwhile, the process stays — and **never
    /// while the engine's in-app sign-in is under way** (`DeviceCodeState
    /// .isUnderWay`). The sign-in runs in that process, and ending it killed
    /// a code the user may be typing in the browser, as `retires` says for a
    /// switch (review finding 10). Nothing is left behind: the engine's own
    /// control teardown ends the process about a minute after the sign-in is
    /// over, and a sign-in that completes replaces it (`respawnsAfterSignIn`),
    /// whose warm keep-warm then declines.
    public static func endsWarmProcess(keepWarm: Bool, signInUnderWay: Bool) -> Bool {
        !keepWarm && !signInUnderWay
    }
}

/// What a change of `Keep engines warm` asks of the registry
/// (`EngineChoice.keepWarmChange`).
public enum KeepWarmChange: Sendable, Equatable {
    /// Warm the selected engine now (`WarmTrigger.settingChanged`).
    case warmNow
    /// End the selected engine's warm process in its exclusive lane, so a
    /// turn handed over meanwhile waits for it rather than being cut off
    /// (ENGINES §3.8: `shutdown()` is not on the engine's chain).
    case endWarmProcess
}

/// The model a turn carries (`EngineChoice.requestModel`), and whether an
/// action's pinned model had to give way to the engine's default.
public struct ModelRequest: Sendable, Equatable {
    /// One of the engine's model ids, or `Request.engineDefaultModel`.
    public let model: String
    /// The action pinned a model its engine does not offer.
    public let pinnedModelUnavailable: Bool

    public init(model: String, pinnedModelUnavailable: Bool) {
        self.model = model
        self.pinnedModelUnavailable = pinnedModelUnavailable
    }
}

/// The two engine preferences, kept in `UserDefaults`: which engine is
/// selected, and each engine's model. Preferences, never content — nothing a
/// user selected or typed is written here (PLAN §4.10).
///
/// `writes` is false in simulated mode (`Tools/run.sh --simulated`): a run
/// that replays recordings shares the live build's defaults domain, and a
/// choice made there — ChatGPT selected, a replayed engine's model — would
/// otherwise become the live build's at its next launch, sending the owner's
/// first real answer to an engine he picked to look at a card. Reading is
/// harmless, so a simulated run still starts on the live selection.
@MainActor
public struct EnginePreferences {
    public static let selectedKey = "engine.selected"

    public static func modelKey(_ id: EngineID) -> String { "model.\(id.rawValue)" }

    /// An engine's effort (M10a): `effort.claude`, `effort.chatgpt` — the
    /// key table's (`GlintPreferenceKey.effort` [Core]).
    public static func effortKey(_ id: EngineID) -> String { GlintPreferenceKey.effort(id) }

    private let defaults: UserDefaults
    public let writes: Bool

    public init(defaults: UserDefaults = .standard, writes: Bool) {
        self.defaults = defaults
        self.writes = writes
    }

    public func selectedEngine(registered: Set<EngineID>) -> EngineID {
        EngineChoice.restoredSelection(stored: defaults.string(forKey: Self.selectedKey), registered: registered)
    }

    public func setSelected(_ id: EngineID) {
        guard writes else { return }
        defaults.set(id.rawValue, forKey: Self.selectedKey)
    }

    /// `nil` when none was chosen, or when the stored one is blank.
    public func chosenModel(for id: EngineID) -> String? {
        guard let stored = defaults.string(forKey: Self.modelKey(id)), !stored.isEmpty else { return nil }
        return stored
    }

    public func setChosenModel(_ model: String, for id: EngineID) {
        guard writes else { return }
        defaults.set(model, forKey: Self.modelKey(id))
    }

    /// The effort chosen for `id`, Low until one is (`EngineChoice.effort`).
    public func chosenEffort(for id: EngineID) -> Effort {
        EngineChoice.effort(chosen: defaults.string(forKey: Self.effortKey(id)))
    }

    /// Engine state, like the model: not written in simulated mode (D37).
    public func setChosenEffort(_ effort: Effort, for id: EngineID) {
        guard writes else { return }
        defaults.set(effort.rawValue, forKey: Self.effortKey(id))
    }
}
