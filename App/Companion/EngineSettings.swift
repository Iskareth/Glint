//  EngineSettings.swift — the AI section: onboarding's Choose your AI and
//  Settings › AI (M6a lane I; D23–D26, D45).
//
//  The section gathers each engine's facts from `EngineRegistry` into
//  `AIEngineFacts` [UI], asks `AIState` [UI] what the step or the pane shows,
//  draws `ChooseAIStep` or `AIPane` [UI], and does what they report
//  (`AIActions`). Every rule is a value there: which card is open and polled
//  (`EngineChoice.cardIsOpen`, `paneChecks`), when the poll checks
//  (`EngineSetup.nextCheck`), when Choose your AI may move the selection off a
//  missing engine (`EngineChoice.onboardingSelection`), what the self-test
//  and the memory reading say. This file runs them (CLAUDE.md pattern 2).
//
//  **Nothing here starts a process the user did not ask for.** A tile, and
//  Settings › AI's other card, show the installation — a filesystem look
//  (`Engine.installation()`); a status is asked only for the open cards: the
//  selected engine's, one the user asked about with `Check`, one mid-sign-in
//  (D45). Sign-in state comes only from `claude auth status` and Codex
//  `account/read`, through `EngineRegistry.refreshStatus` (PLAN §4.3, §4.4);
//  Glint runs none of the Install or Connect commands, never automates a
//  sign-in and never handles a token (PLAN §5). Text only — no provider
//  logos (PLAN §3.7, §11).
//
//  The self-test spends a little of the user's plan, so it runs only on a
//  click — the pane's button, or an error row's `Run self-test`, which opens
//  the pane first — and its result is a row there, never an alert (D23).

import AppKit
import GlintCore
import GlintEngines
import GlintUI
import os
import SwiftUI

@MainActor
final class EngineSettings: CompanionSection, AIActions {
    let id = CompanionSectionID.ai
    /// Read by the hosts below, which draw from the registry and the model.
    let services: CompanionServices

    /// The section's own state: the cards asked about, the pick, the
    /// self-test, the memory reading.
    let state = AIState()

    /// Runs the open cards' status poll. One for the section's life, so it
    /// remembers when each engine was last checked and which check is still
    /// running across step changes: leaving the step and coming straight back
    /// must not buy an extra check, or a second one beside a check in flight.
    let statusPoller = EngineStatusPoller()

    private let log = Logger(subsystem: "com.iskareth.glint", category: "lifecycle")

    init(services: CompanionServices) {
        self.services = services
    }

    private var registry: EngineRegistry { services.registry }

    // MARK: - CompanionSection

    /// The two stored engine settings, in place before the launch warm reads
    /// them (`CompanionGrepTests.sectionsLaunchBeforeTheWarm`): keep-warm
    /// gates the warm itself (D24), and offer-the-other the first error row
    /// (D25). Restoring changes nothing else.
    func launch() {
        let stored = services.preferences.snapshot
        registry.restoreKeepWarm(stored.keepEnginesWarm)
        services.coordinator.offersOtherEngine = stored.offerOtherEngine
    }

    func content(for route: CompanionRoute) -> AnyView {
        switch route {
        case .onboarding(.chooseAI):
            AnyView(ChooseAIHost(section: self, route: route))
        case .settings(.ai):
            AnyView(AIPaneHost(section: self, route: route))
        default:
            AnyView(EmptyView())
        }
    }

    /// What appearing costs: a filesystem look for every engine, and for the
    /// pane the free usage figures and the memory reading — never another
    /// engine's status (D45). The open cards' status is the poll's.
    ///
    /// Every change — between Choose your AI and Settings › AI too — first
    /// forgets what the user asked about: it belonged to the visit that
    /// ended, and a `Check` made on the pane must not be polled on a step
    /// that does not draw its card. The controller calls this only when the
    /// route really changes (`CompanionWindowController.go(to:)`).
    func routeDidChange(to route: CompanionRoute?, windowOnScreen _: Bool) {
        state.routeChanged()
        switch route {
        case .onboarding(.chooseAI)?:
            Task { await chooseAIAppeared() }
        case .settings(.ai)?:
            Task { await paneAppeared() }
        default:
            break
        }
    }

    /// Until the user picks a tile, a selected engine that is not installed
    /// gives way to the other when that one is (D26). The pick and the route
    /// are read after the look: a tile picked while it ran is the user's, and
    /// a step left meanwhile moves nothing.
    private func chooseAIAppeared() async {
        await registry.refreshInstallations()
        guard services.model.companionRoute == .onboarding(.chooseAI) else { return }
        guard let switchTo = EngineChoice.onboardingSelection(
            selected: registry.selected, installations: registry.installations, userPicked: state.userPicked
        ) else { return }
        log.notice("Choose your AI: \(switchTo.rawValue, privacy: .public) is installed and the selection is not")
        select(switchTo)
    }

    private func paneAppeared() async {
        await registry.refreshInstallations()
        for engine in paneChecks { registry.refreshUsage(of: engine) }
        await readMemory()
    }

    /// The selected engine's warm processes, read now (D24): the engine is
    /// named with the reading, so a selection made meanwhile shows none.
    private func readMemory() async {
        let engine = registry.selected
        let bytes = await registry.memoryFootprint(of: engine)
        state.read(footprintBytes: bytes, of: engine)
    }

    // MARK: - What the pane asks about (D45)

    /// The engines whose status the step or pane asks for: the selected one,
    /// any the user asked about, any mid-sign-in.
    var paneChecks: Set<EngineID> {
        EngineChoice.paneChecks(selected: registry.selected, explicitlyAsked: state.asked,
                                signingIn: registry.signingIn)
    }

    /// Every engine's facts as the registry has them now. In a debug build the
    /// previewed status stands in for the selected engine's, on its card in
    /// both surfaces (OWNER-CHECKS 8).
    func facts() -> [AIEngineFacts] {
        EngineID.allCases.filter(registry.isRegistered).map { engine in
            var status = registry.statuses[engine]
            var guide = engine.setupGuide
            #if DEBUG
            if engine == registry.selected, let preview = Self.previewSetupStatus, let previewGuide = engine.setupGuide {
                status = preview
                guide = previewGuide
            }
            #endif
            return AIEngineFacts(
                engine: engine, guide: guide, status: status, installation: registry.installations[engine],
                isSimulated: registry.isSimulated(engine), signIn: registry.signIn.state(for: engine),
                usage: registry.usage[engine], models: registry.availableModels[engine] ?? [],
                checkedModel: registry.checkedModel(for: engine)
            )
        }
    }

    // MARK: - The poll

    /// Asks the registry for `engine`'s status for as long as
    /// `EngineSetup.nextCheck` says to: only for an open card
    /// (`paneChecks`), while `route` is on screen in a window that is. The
    /// registry calls `status()`, which for Claude runs `claude auth status`
    /// and nothing else: never a token, a keychain item or a file (PLAN §4.3,
    /// THREAT-MODEL T6). The loop is `EngineStatusPoller` [UI], tested there —
    /// including that a check this task's cancellation interrupts still
    /// finishes, because a cancelled `status()` reports a failure the
    /// registry would publish.
    func pollStatus(of engine: EngineID, on route: CompanionRoute) async {
        #if DEBUG
        // A previewed panel is not the engine's; asking the engine would only
        // spend a process on an answer the card ignores.
        guard Self.previewSetupStatus == nil else { return }
        #endif
        let model = services.model
        let registry = self.registry
        await statusPoller.run(
            engine,
            hasSetupFlow: engine.setupGuide != nil,
            status: { registry.statuses[engine] },
            stepShowing: { model.companionRoute == route },
            windowOnScreen: { model.isCompanionWindowOnScreen },
            cardExpanded: { [weak self] in self?.paneChecks.contains(engine) ?? false },
            check: { await registry.refreshStatus(of: engine) }
        )
    }

    /// What the poll restarts on (`EngineSetup.pollTrigger`): the route
    /// coming on screen, the card opening, a ready status lost.
    func pollTrigger(for engine: EngineID, on route: CompanionRoute) -> EngineSetup.PollTrigger {
        EngineSetup.pollTrigger(status: registry.statuses[engine],
                                stepShowing: services.model.companionRoute == route,
                                windowOnScreen: services.model.isCompanionWindowOnScreen,
                                cardExpanded: paneChecks.contains(engine))
    }

    /// Looks at `engine`'s installation again for as long as
    /// `EngineSetup.nextInstallationLook` says to — every tile, open card or
    /// not, while `route` is on screen in a window that is — so a CLI the
    /// user installs from the card's own commands turns its tile `Found`
    /// without the step being left (review finding 11). The look is the
    /// registry's filesystem one: no status, no provider binary; a tile whose
    /// login shell has not answered is looked at once per appearance, since a
    /// look past the shell's back-off runs the user's profile again.
    func pollInstallation(of engine: EngineID, on route: CompanionRoute) async {
        let model = services.model
        let registry = self.registry
        await statusPoller.lookForInstallation(
            engine,
            installation: { registry.installations[engine] },
            stepShowing: { model.companionRoute == route },
            windowOnScreen: { model.isCompanionWindowOnScreen },
            look: { await registry.refreshInstallation(of: engine) }
        )
    }

    /// What the installation look restarts on
    /// (`EngineSetup.installationLookTrigger`): the route and the window
    /// coming on screen, and an installation the look stopped at — found, or
    /// not known — turning not found.
    func installationTrigger(for engine: EngineID, on route: CompanionRoute) -> EngineSetup.PollTrigger {
        EngineSetup.installationLookTrigger(installation: registry.installations[engine],
                                            stepShowing: services.model.companionRoute == route,
                                            windowOnScreen: services.model.isCompanionWindowOnScreen)
    }

    // MARK: - AIActions

    /// A tile, or `Use {Engine}`: the setting itself, remembered unless
    /// simulated — and the end of any switch an error row made for the open
    /// session, as the menu's pick is (`AppDelegate.selectEngine`).
    func pick(_ engine: EngineID) {
        state.picked()
        select(engine)
    }

    private func select(_ engine: EngineID) {
        services.coordinator.engineChosenInMenu()
        registry.select(engine)
    }

    /// `Check` (D45): the card opens, so the poll asks its status; its usage
    /// is asked for (free, from a running process only); and once it answers
    /// ready, its models load — which a first status alone never does for
    /// the engine that is not selected (`EngineChoice.loadsModels`). The
    /// status is read after the check, not before it.
    func check(_ engine: EngineID) {
        state.ask(engine)
        registry.refreshUsage(of: engine)
        let registry = self.registry
        Task {
            await registry.refreshStatus(of: engine)
            if case .ready = registry.statuses[engine] { await registry.loadModels(for: engine) }
        }
    }

    func checkAgain(_ engine: EngineID) {
        Task { await registry.checkAgain(engine) }
    }

    func copyCommand(_ command: SetupGuide.Command) {
        services.copyCommand(command.text)
    }

    func openTerminal() {
        services.openTerminal()
    }

    /// The in-app sign-in (ChatGPT's Connect panel): the engine's own device
    /// code, started and cancelled through the registry, which keeps the
    /// attempt and numbers every status check against it
    /// (`DeviceCodeSignIn`). Asking for a code is asking about the engine:
    /// its card stays open and checked for the rest of the visit, whichever
    /// engine the user picks meanwhile — through a completion the check must
    /// confirm, and a failure the user is reading (`AIState.ask`, D45).
    func requestCode(_ engine: EngineID) {
        state.ask(engine)
        registry.requestSignIn(engine)
    }

    /// `Sign in to ChatGPT` — the browser sign-in, first since 2026-11-29 —
    /// asked about as a code is, and started through the registry, which
    /// hands its page to the controller's opener once, as it arrives: this
    /// press is what opens it (`DeviceCodeSignIn.requestBrowser`).
    func requestBrowserSignIn(_ engine: EngineID) {
        state.ask(engine)
        registry.requestBrowserSignIn(engine) { [services] page in services.openBrowserSignInPage(page) }
    }

    /// `Open the page again`: the waiting browser sign-in's page, in the
    /// user's browser, on this click and never otherwise (PLAN §11).
    func reopenSignInPage(_ page: BrowserSignInPage) {
        services.openBrowserSignInPage(page)
    }

    /// The menu's `Sign in to {Engine}…` — `Engine ▸`'s or the headline's —
    /// once the window has been asked to show the engine's setup: the
    /// browser sign-in starts only when the value says so
    /// (`EngineSetup.menuSignIn`): for an engine that signs in inside Glint,
    /// with its card now on screen. Read after `show`, which moves the window
    /// at once unless a question about unsaved changes waits (D32).
    func signInFromMenu(_ engine: EngineID) {
        guard EngineSetup.menuSignIn(guide: engine.setupGuide, routeOnScreen: services.model.companionRoute)
            == .browser
        else { return }
        requestBrowserSignIn(engine)
    }

    /// `Open sign-in page`: the controller opens the challenge's page in the
    /// user's browser, on this click and never otherwise (PLAN §11).
    func openSignInPage(_ challenge: DeviceCodeChallenge) {
        services.openSignInPage(challenge)
    }

    /// The sign-in code's Copy: the controller writes it transient and
    /// concealed (`EngineSetup.codeClipboardMarkerTypes`).
    func copyCode(_ challenge: DeviceCodeChallenge) {
        services.copySignInCode(challenge)
    }

    func cancelSignIn(_ engine: EngineID) {
        registry.cancelSignIn(engine)
    }

    func chooseModel(_ model: String, for engine: EngineID) {
        registry.chooseModel(model, for: engine)
    }

    /// `engines.offerOther` (D25), not stored while simulated (D37).
    func setOfferOther(_ on: Bool) {
        services.preferences.setOfferOtherEngine(on)
        services.coordinator.offersOtherEngine = on
    }

    /// `engines.keepWarm` (D24), not stored while simulated (D37). On, the
    /// memory is read again once the warm is done; off, the reading goes with
    /// the process.
    func setKeepWarm(_ on: Bool) {
        services.preferences.setKeepEnginesWarm(on)
        let warming = registry.setKeepWarm(on)
        if on {
            Task {
                await warming?.value
                await readMemory()
            }
        } else {
            state.warmProcessEnding()
        }
    }

    func runSelfTest() {
        startSelfTest(on: registry.selected)
    }

    // MARK: - The self-test (D23)

    /// The popover error row's `Run self-test` (`ErrorAction.runSelfTest`):
    /// on `id`, the engine that ran the failed turn. The row has already
    /// closed the popover; Settings › AI opens, and the test starts there,
    /// its result inline. That engine may not be the selected one — after
    /// the row's own switch it is not — so its card is asked about once the
    /// pane is shown (the route change forgets what was asked), and opens
    /// with the status the test refreshes (`AIState.selfTestRequested`,
    /// review finding 13).
    func runSelfTest(on id: EngineID) {
        services.show(.settings(.ai))
        state.selfTestRequested(on: id, selected: registry.selected)
        startSelfTest(on: id)
    }

    /// One tiny turn on `id` (PLAN §3.6, M3), exclusive with popover sessions
    /// through the coordinator rather than checked once here: it runs in the
    /// engine's lane, so a popover opened meanwhile waits for it before its
    /// first turn is sent, and its reset can never land under the user's
    /// conversation. Refused while a session is open — that conversation may
    /// be the user's — and the refusal is said inline. No alert, and nothing
    /// waits for the popover to close (D23).
    private func startSelfTest(on id: EngineID) {
        let registry = self.registry
        guard let engine = registry.engine(id), state.beginSelfTest(on: id) else { return }
        let started = services.coordinator.runExclusively(on: id) { [weak self] in
            let report = await EngineSelfTest.run(on: engine, model: registry.model(for: id))
            await registry.refreshStatus(of: id)
            self?.log.notice("""
            self-test: \(String(describing: report.outcome), privacy: .public) \
            firstToken=\(String(describing: report.firstToken), privacy: .public) \
            total=\(String(describing: report.total), privacy: .public) \
            simulated=\(report.simulated, privacy: .public)
            """)
            self?.state.selfTestFinished(SelfTestCopy.message(for: report, engine: id))
        }
        if !started { state.selfTestRefused() }
    }

    #if DEBUG
    /// Shows one panel on the selected engine's card whatever the engine says,
    /// in Choose your AI and Settings › AI, for the owner's final pass
    /// (docs/OWNER-CHECKS.md): the Install panel cannot otherwise be seen on a
    /// Mac that has the CLI, and the Connect panel only by signing out.
    /// `defaults write com.iskareth.glint GlintPreviewSetupStatus notInstalled`
    /// (or `notSignedIn`, `ready`, `error`), then relaunch; the buttons work,
    /// and nothing is polled while it is set. Debug builds only.
    static var previewSetupStatus: EngineStatus? {
        switch UserDefaults.standard.string(forKey: "GlintPreviewSetupStatus") {
        case "notInstalled": .notInstalled
        case "notSignedIn": .notSignedIn
        case "ready": .ready(Account(email: "you@example.com", plan: "max"))
        case "error": .error("claude auth status did not answer.")
        default: nil
        }
    }
    #endif
}

// MARK: - The hosts

/// Choose your AI: the step, and a poll for each card it opens. Leaving the
/// step ends a sign-in under way — unless the window now shows Settings › AI,
/// which draws the same card (`EngineSetup.leavingCancelsSignIn`); being
/// covered — by the browser the sign-in page opened in — does not
/// (`EngineSetup.cancelsSignIn`). Closing the window is the controller's to
/// report.
private struct ChooseAIHost: View {
    let section: EngineSettings
    let route: CompanionRoute

    var body: some View {
        ChooseAIStep(state: AIState.chooseAI(selected: section.services.registry.selected,
                                             engines: section.facts(), asked: section.state.asked, now: Date()),
                     actions: section)
            .background { AIPolls(section: section, route: route) }
            .onDisappear {
                if EngineSetup.leavingCancelsSignIn(nowShowing: section.services.model.companionRoute) {
                    section.services.registry.cancelSignIns()
                }
            }
    }
}

/// Settings › AI: the pane, and a poll for each card it opens.
private struct AIPaneHost: View {
    let section: EngineSettings
    let route: CompanionRoute

    var body: some View {
        let registry = section.services.registry
        AIPane(state: section.state.pane(selected: registry.selected, engines: section.facts(),
                                         offerOther: section.services.coordinator.offersOtherEngine,
                                         keepWarm: registry.keepWarm, now: Date()),
               actions: section)
            .background { AIPolls(section: section, route: route) }
            .onDisappear {
                if EngineSetup.leavingCancelsSignIn(nowShowing: section.services.model.companionRoute) {
                    registry.cancelSignIns()
                }
            }
    }
}

/// One poll per engine, each restarted by its trigger (`.task(id:)`):
/// cancelled the moment the route, the window or the card goes, and started
/// again when it comes back — it keeps running beside a sign-in, because the
/// card turns ready from the status, not from the sign-in's own report. And
/// one installation look per engine, on its own trigger, for the tiles
/// (review finding 11).
private struct AIPolls: View {
    let section: EngineSettings
    let route: CompanionRoute

    var body: some View {
        ZStack {
            ForEach(EngineID.allCases) { engine in
                Color.clear
                    .task(id: section.pollTrigger(for: engine, on: route)) {
                        await section.pollStatus(of: engine, on: route)
                    }
                Color.clear
                    .task(id: section.installationTrigger(for: engine, on: route)) {
                        await section.pollInstallation(of: engine, on: route)
                    }
            }
        }
        .accessibilityHidden(true)
    }
}
