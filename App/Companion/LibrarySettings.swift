//  LibrarySettings.swift — the Library section: Settings › Skills and ›
//  Actions, and onboarding's Your skills (M6a lane L; D2, D27).
//
//  Settings › Skills holds what the Voices window held until M6a, laid out for
//  the companion window's 504 pt column (`VoicePane` [UI]): the voices, a
//  voice's editor in their place, and the importer as an in-pane flow. Your
//  voice holds the same editor and importer, compact, under its two buttons
//  (`VoiceStep` [UI]); what is imported or saved there becomes the voice in
//  use. Both run on one `VoicesPaneController` and one `LibraryState`.
//
//  Leaving either with unsaved changes — another pane or step, or closing
//  the window — is asked inside the window (`confirmationBeforeLeaving`,
//  `VoiceLeaveRules` [UI]); the window's discard drops the edit
//  (`discardChanges`). When the route on screen changes, `LibraryVisit` [UI]
//  says what to do: leaving the voices starts the next visit at the list,
//  arriving shows the catalogue as Glint last read it. Nothing here decides;
//  the rules are GlintUI's.
//
//  Settings › Actions holds what the menu bar's `Actions ▸` held (D21) and the
//  report the Inspector shows (`ActionsPane` [UI]): the file's status,
//  `Reveal actions file` and `Reload actions` (`ActionsWiring`), and every
//  issue, by path and key. Settings › Connections holds the connections an act
//  can name (`ConnectionsPane` [UI], `ActWiring+Connections`).

import AppKit
import GlintCore
import GlintUI
import SwiftUI

@MainActor
final class LibrarySettings: CompanionSection {
    let id = CompanionSectionID.library
    private let services: CompanionServices

    /// The voices' pane and step. Built lazily: it costs nothing until a
    /// voices route is asked for.
    private lazy var voices = VoicesPaneController(library: services.coordinator.voices.library)
    /// The route on screen as this section last heard it, nil while the
    /// window is closed.
    private var routeOnScreen: CompanionRoute?

    init(services: CompanionServices) {
        self.services = services
    }

    func content(for route: CompanionRoute) -> AnyView {
        switch route {
        case .onboarding(.voice):
            AnyView(VoiceStep(state: voices.state, actions: voices) { [weak self] start in
                self?.services.model.openVoices(start)
            })
        case .settings(.skills):
            AnyView(VoicePane(state: voices.state, actions: voices))
        case .settings(.actions):
            AnyView(ActionsPaneHost(wiring: services.coordinator.actions))
        case .settings(.connections):
            AnyView(ConnectionsPane(state: services.coordinator.act.connectionsState))
        default:
            AnyView(EmptyView())
        }
    }

    /// The voices' way in (D22): the popover's voice list without a
    /// `start`, onboarding's two buttons with one, through
    /// `AppModel.openVoices`. A `start` — `Import from a skill…` or `Write
    /// one…` — opens the voices on screen at it, in place, so the user stays
    /// on the step. Those buttons are its only callers, and they are drawn
    /// only where the voices are on screen; anything else goes where
    /// `CompanionRouting` sends the voices: Settings › Skills.
    func open(start: VoicesWindowState.Start?) {
        if let start, LibraryState.holdsVoices(services.model.companionRoute) {
            voices.start(start)
            return
        }
        services.show(CompanionRouting.route(for: .openVoices, record: services.model.onboardingRecord).0)
    }

    func confirmationBeforeLeaving(_ route: CompanionRoute) -> LeaveConfirmation? {
        guard LibraryState.holdsVoices(route) else { return nil }
        return voices.state.confirmationBeforeLeaving()
    }

    func discardChanges(on route: CompanionRoute) {
        guard LibraryState.holdsVoices(route) else { return }
        voices.discardChanges()
    }

    func routeDidChange(to route: CompanionRoute?, windowOnScreen _: Bool) {
        // Leaving Settings › Actions ends "Connect an action to a tool"
        // where it stood (M8): nothing half-made is kept.
        if routeOnScreen == .settings(.actions), route != .settings(.actions) {
            services.coordinator.act.endConnecting()
        }
        // Settings › Connections lists afresh as it opens (free; DESIGN
        // decision 234), and shows what it knows meanwhile.
        if route == .settings(.connections), routeOnScreen != route {
            services.coordinator.act.discoverConnections()
        }
        let change = LibraryVisit.change(from: routeOnScreen, to: route)
        routeOnScreen = route
        if change.resets { voices.reset() }
        if change.refreshes { voices.refresh() }
    }

    /// Glint came forward: a voice picked in the popover meanwhile shows as
    /// the one in use.
    func appDidBecomeActive() {
        guard LibraryState.holdsVoices(routeOnScreen) else { return }
        voices.refresh()
    }
}

// MARK: - Settings › Actions

/// Reads the actions' board, which `ActionsWiring` alone writes, so the pane
/// follows a Reload or a Reveal as it happens.
private struct ActionsPaneHost: View {
    let wiring: ActionsWiring

    var body: some View {
        ActionsPane(
            report: wiring.board.report,
            runtimeIssues: wiring.board.runtimeIssues,
            revealFailure: wiring.board.revealFailure,
            // Act mode's sections are Settings › Connections' now (DESIGN
            // decision 234); "Connect an action to a tool" is hidden, its code
            // kept.
            act: nil,
            onReveal: { wiring.reveal() },
            onReload: { wiring.reload() }
        )
    }
}
