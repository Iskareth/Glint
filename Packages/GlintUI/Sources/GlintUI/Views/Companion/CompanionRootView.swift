//  CompanionRootView.swift — what the companion window hosts (M6a, D2, D8,
//  D32).
//
//  The route picks the shell — onboarding's for a step and Done, Settings'
//  for a pane — and the content inside it is whatever the App's section for
//  that route returns (`CompanionSection` [App]); this view knows no pane and
//  no step. When the route changes, the content changes with K1's step
//  transition: a cross-fade and an 8 pt rise, a cross-fade only under Reduce
//  Motion (`ObsidianMotion`). The shell stays: the rail does not fade when
//  the pane does.
//
//  A question about leaving — unsaved changes on a pane the user is leaving,
//  or closing the window over them — is asked inside the window, over
//  everything, with nothing beneath it live until it is answered
//  (`companionConfirmation`, D32). When it asks, and where the window goes on
//  each answer, is `CompanionRootModel`'s.

import GlintCore
import Observation
import SwiftUI

/// Where the window is asked to go: another route, or closed.
public enum CompanionDestination: Hashable, Sendable {
    case route(CompanionRoute)
    case close
}

/// The window's state, which `CompanionWindowController` [App] writes.
///
/// The rules of moving between routes are here, as values the tests read,
/// because `App/` has no tests (CLAUDE.md pattern 2): which steps the
/// timeline marks done (`show`), when leaving asks first and where the window
/// goes once it is answered (`request`, `keep`, `discard`, D32), and what the
/// onboarding record remembers of a route (`record(_:showing:)`, D18, D22).
@MainActor
@Observable
public final class CompanionRootModel {
    /// The screen on show.
    public var route: CompanionRoute
    /// The onboarding steps the user has been on, which the timeline marks
    /// done (D5). Seeded with the steps before the one a relaunch reopens
    /// (`OnboardingFlow.visitedBefore`).
    public var visited: Set<OnboardingStep>
    /// The in-window question waiting for an answer, if any.
    public var pendingConfirmation: LeaveConfirmation?
    /// Where the window goes once that question is answered with its
    /// discard; the latest destination asked for while it waits.
    public private(set) var pendingDestination: CompanionDestination?

    /// Which settings light the window draws (DESIGN decision 354): the
    /// default, or in a Debug build the prototype menu's pick.
    public var glint: CompanionGlint.Placement = CompanionGlint.standard
    /// The light's pass under way, if any — a new moment replaces it.
    public private(set) var glintPass: CompanionGlint.Pass?
    /// Whether the window is on screen — not closed, miniaturised or covered:
    /// the light's clock stops while it is not. True by default, as
    /// `glintOnScreen` is, for anything drawn outside the window.
    public var isOnScreen = true
    /// Whether the window is open, so a route change is a moment of its own
    /// and not the window's opening.
    public private(set) var isWindowOpen = false
    private var passes = 0

    public init(route: CompanionRoute = .onboarding(.welcome), visited: Set<OnboardingStep> = [],
                pendingConfirmation: LeaveConfirmation? = nil)
    {
        self.route = route
        self.visited = visited
        self.pendingConfirmation = pendingConfirmation
    }

    /// Puts `route` on screen. An onboarding step shown is one the user has
    /// been on, so it reads done once they move on — forward, back or out of
    /// order (D5).
    public func show(_ route: CompanionRoute) {
        let previous = self.route
        self.route = route
        if case let .onboarding(step) = route { visited.insert(step) }
        // A route the open window moves to is the light's moment; one the
        // window opens on is `windowDidOpen`'s.
        if isWindowOpen { light(.routeChanged(from: previous, to: route)) }
    }

    /// The window has opened, on the route it shows: the light's moment.
    public func windowDidOpen() {
        isWindowOpen = true
        light(.windowOpened(on: route))
    }

    /// The window has closed: no pass outlives it.
    public func windowDidClose() {
        isWindowOpen = false
        glintPass = nil
    }

    /// Starts the pass `glint` draws at `moment`, if it draws one there.
    private func light(_ moment: CompanionGlint.Moment) {
        guard let target = CompanionGlint.target(glint, at: moment) else { return }
        passes += 1
        glintPass = CompanionGlint.Pass(id: passes, target: target)
    }

    /// Asks to leave the route on screen for `destination`, and answers where
    /// to go now — or nil while a question about leaving waits in the window
    /// (D32). `confirmation` is the section's `confirmationBeforeLeaving`, and
    /// is asked only when the window would really leave: the route already on
    /// screen is not a departure. While a question waits, a newer request
    /// replaces where the discard goes, and is not asked again.
    public func request(_ destination: CompanionDestination,
                        confirmation: () -> LeaveConfirmation?) -> CompanionDestination?
    {
        if destination == .route(route) { return destination }
        if pendingConfirmation != nil {
            pendingDestination = destination
            return nil
        }
        if let question = confirmation() {
            pendingConfirmation = question
            pendingDestination = destination
            return nil
        }
        return destination
    }

    /// The question's keep: the window stays where it is, and nothing waits.
    public func keep() {
        pendingConfirmation = nil
        pendingDestination = nil
    }

    /// The question's discard: where the window goes now — the caller drops
    /// the unsaved changes first (`CompanionSection.discardChanges` [App]).
    public func discard() -> CompanionDestination? {
        let destination = pendingDestination
        pendingConfirmation = nil
        pendingDestination = nil
        return destination
    }

    /// What the onboarding record remembers once `route` is on screen: the
    /// window has opened, so the next launch is no first run (D18), and an
    /// onboarding step is where `Finish setting up…` resumes (D22). Done and a
    /// Settings pane leave the step as it was — completing is
    /// `finishOnboarding`'s, never a route's.
    public nonisolated static func record(_ record: OnboardingRecord, showing route: CompanionRoute)
        -> OnboardingRecord
    {
        var record = record
        record.opened = true
        if case let .onboarding(step) = route { record.lastStepID = step.rawValue }
        return record
    }
}

public struct CompanionRootView: View {
    private let model: CompanionRootModel
    private let version: String
    private let content: (CompanionRoute) -> AnyView
    private let onBack: () -> Void
    private let onContinue: () -> Void
    private let onSelectPane: (SettingsPane) -> Void
    private let onKeep: @MainActor () -> Void
    private let onDiscard: @MainActor () -> Void

    /// - Parameters:
    ///   - version: the rail's footer readout.
    ///   - content: the view for a route, from its section.
    ///   - onBack, onContinue: onboarding's footer.
    ///   - onSelectPane: a rail row was chosen; the window decides whether to
    ///     go there.
    ///   - onKeep, onDiscard: the answers to `pendingConfirmation`.
    public init(model: CompanionRootModel, version: String, content: @escaping (CompanionRoute) -> AnyView,
                onBack: @escaping () -> Void, onContinue: @escaping () -> Void,
                onSelectPane: @escaping (SettingsPane) -> Void,
                onKeep: @escaping @MainActor () -> Void, onDiscard: @escaping @MainActor () -> Void)
    {
        self.model = model
        self.version = version
        self.content = content
        self.onBack = onBack
        self.onContinue = onContinue
        self.onSelectPane = onSelectPane
        self.onKeep = onKeep
        self.onDiscard = onDiscard
    }

    public var body: some View {
        DesignContextBox { design in
            shell(design: design)
                .animation(ObsidianMotion.stepAnimation(reduceMotion: design.reduceMotion), value: model.route)
                .companionConfirmation(model.pendingConfirmation, onKeep: onKeep, onDiscard: onDiscard)
                // The settings light's clock stops while nobody can see it.
                .environment(\.glintOnScreen, model.isOnScreen)
        }
        .frame(width: Tokens.Obsidian.Window.size.width, height: Tokens.Obsidian.Window.size.height)
    }

    @ViewBuilder
    private func shell(design: DesignContext) -> some View {
        let route = model.route
        switch route {
        case let .settings(pane):
            SettingsShell(selection: Binding(get: { pane }, set: { onSelectPane($0) }), version: version,
                          light: model.glintPass) {
                routed(route, design: design)
            }
        case .onboarding, .onboardingDone:
            OnboardingShell(route: route, visited: model.visited, onBack: onBack, onContinue: onContinue) {
                routed(route, design: design)
            }
        }
    }

    /// The route's content, as its own view: a new route is a new view, so it
    /// comes in with the step transition and the old one goes out with it.
    private func routed(_ route: CompanionRoute, design: DesignContext) -> some View {
        content(route)
            .id(route)
            .transition(ObsidianMotion.stepTransition(reduceMotion: design.reduceMotion))
    }
}
