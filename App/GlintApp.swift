//  GlintApp.swift — the scene graph, which is one menu-bar item and nothing
//  else (PLAN §3.7, DESIGN §1), and the main menu a regular Glint shows while
//  one of its windows is open (`GlintCommands`, DESIGN decision 353).
//
//  There is deliberately no `Window` scene here. The companion window is an
//  `NSWindow` managed by `CompanionWindowController`, because the onboarding
//  Permissions step has to be openable from `Coordinator` — from a hotkey
//  pressed while Glint is untrusted — and `openWindow` is only reachable from
//  inside a view that SwiftUI has instantiated. A menu-bar item's content view
//  does not exist until the menu is opened, so routing through it would make
//  "the hotkey opens the onboarding Permissions step" (ARCHITECTURE §5) depend
//  on the user having first opened a menu.

import AppKit
import GlintAccess
import GlintCore
import GlintUI
import SwiftUI

@main
struct GlintApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent(delegate: delegate)
        } label: {
            MenuBarLabel(model: delegate.model)
        }
        // The menus a regular Glint shows while one of its windows is open
        // (DESIGN decision 353).
        .commands { GlintCommands(delegate: delegate) }
    }
}

/// The menu-bar image. A `View` rather than an inline `Image` so that
/// `@Observable` tracking applies: a scene body is not re-evaluated on an
/// observation change, a view body is.
private struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        Group {
            if let image = MenuBarIcon.image(model.menuBarState) {
                Image(nsImage: image)
            } else {
                // `sparkle` resolves on every macOS Glint supports (DESIGN §1);
                // the fallback exists so a missing symbol is an empty-looking
                // menu bar rather than a crash.
                Image(systemName: "sparkle")
            }
        }
        // `Glint`, and in words the state the image draws (DESIGN §10).
        .accessibilityLabel(Copy.AXLabel.menuBarItem)
        .accessibilityValue(Copy.AXLabel.menuBarValue(model.menuBarState))
    }
}

/// The menu after M6a (D21): a headline when something needs the user, then
/// `Open Glint` (`Finish setting up…` until onboarding is completed), `Pause
/// spark`, `Engine ▸`, `Forget recent answers`, `Check for updates…` and
/// `Quit` — and in simulated mode the replay note and `Next answer ▸`. M7
/// adds an announcement under the headline, the one-time `Check for updates
/// automatically…`, and a found update in `Check for updates…`'s place
/// (`UpdateController`). Which rows, in which order, is `MenuBarMenu` [UI],
/// and whether `Pause spark` is available is `InvocationRules` [Access]
/// (D15); this view draws them and decides nothing. The usage rows, `Run
/// engine self-test`, `Actions ▸`, `Voices…` and `Inspector…` live in
/// Settings now.
private struct MenuBarContent: View {
    let delegate: AppDelegate

    private var model: AppModel { delegate.model }
    private var registry: EngineRegistry { delegate.model.registry }

    var body: some View {
        let rows = MenuBarMenu.rows(facts: model.attentionFacts,
                                    simulated: registry.isSimulated(registry.selected),
                                    updates: model.updates.facts, prototype: PrototypeBuild.isDebug)
        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
            self.row(row)
        }
    }

    @ViewBuilder
    private func row(_ row: MenuBarMenu.Row) -> some View {
        switch row {
        case let .headline(headline):
            // One sentence, a reading, and the one item that opens the window
            // where it is fixed (DESIGN §9.4, §9.5).
            Button(headline.sentence) {}
                .disabled(true)
            Button(headline.action) {
                // `Sign in to ChatGPT…` also starts the browser sign-in once
                // the card is on screen (`EngineSetup.menuSignIn`).
                if let engine = headline.signsIn {
                    delegate.signIn(fromMenu: engine, route: headline.route)
                } else {
                    delegate.showCompanion(headline.route)
                }
            }
            Divider()

        case let .announcement(id, title):
            // The owner's title, signed, capped and inert: `Text(verbatim:)`,
            // so nothing in it is read as Markdown (THREAT-MODEL T10).
            Menu {
                Button(Copy.Updates.showAnnouncement) { delegate.openCompanion(.updates) }
                Button(Copy.Updates.dismissAnnouncement) { model.updateActions?.dismissAnnouncement(id) }
            } label: {
                Text(verbatim: title)
            }
            Divider()

        case let .openGlint(title):
            Button(title) { delegate.openCompanion(.openGlint) }

        case .pauseSpark:
            // Unavailable while pausing would leave no way in — no double
            // tap and no chord macOS lets through — as Settings › General
            // refuses it (D15, decision 280).
            Toggle("Pause spark", isOn: Binding(
                get: { model.sparkPaused },
                set: { delegate.pauseSparkFromMenu($0) }
            ))
            .disabled(!InvocationRules.maySetSparkPaused(!model.sparkPaused, doubleTap: model.doubleTap,
                                                         chord: model.invokeChord))

        case .engine:
            engineMenu

        case .forgetRecentAnswers:
            Divider()
            // M5's recall item, drawn by its lane's own view and nowhere else.
            ConversationsMenuItems(delegate: delegate)

        case .offerAutomaticChecks:
            // Once, after onboarding: About, where the switch is. Opening it
            // answers the offer; nothing here turns checks on.
            Divider()
            Button(Copy.Updates.offerAutomaticChecks) {
                model.updateActions?.takeOffer()
                delegate.openCompanion(.updates)
            }

        case let .checkForUpdates(enabled):
            // Sparkle's window, at the user's request (M7, UpdateController).
            Button(Copy.Updates.checkForUpdates) { model.updateActions?.checkForUpdates() }
                .disabled(!enabled)

        case let .updateAvailable(title):
            // A scheduled check found it and showed nothing: this opens it.
            Button(title) { model.updateActions?.checkForUpdates() }

        case let .updatesUnavailable(sentence):
            // No updater in this build, or one that did not start: said, not
            // offered — a menu item that silently no-ops is worse than one
            // that says why.
            Button(sentence) {}
                .disabled(true)

        case .simulatedNote:
            // The M1 prototype replays recorded captures (`Engine.isSimulated`).
            // Saying so out loud is what stops a replayed answer from being
            // read as a live one during the sign-off.
            Button("Answers are replayed recordings (simulated mode)") {}
                .disabled(true)

        case .nextAnswer:
            // How DESIGN §11 steps 3 and 9 are actually run.
            Menu("Next answer") {
                ForEach(PrototypeScenario.allCases) { scenario in
                    Button(scenario.rawValue) {
                        Task { await model.registry.forceNextTurn(scenario) }
                    }
                }
            }

        case .settingsLight:
            // The settings light's three candidates, switched live on the
            // open window (DESIGN decision 354, OWNER-CHECKS 657).
            Menu(Copy.MainMenu.settingsLight) {
                let current = CompanionGlint.placement(choice: model.settingsLightChoice,
                                                       prototype: PrototypeBuild.isDebug)
                ForEach(CompanionGlint.Placement.allCases) { placement in
                    Button(placement.prototypeTitle + (placement == current ? " ✓" : "")) {
                        delegate.chooseSettingsLight(placement)
                    }
                }
            }

        case .quit:
            Divider()
            Button("Quit Glint") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }

    /// `Engine ▸`: the engines with ✓, `Model ▸`, `Sign in…`.
    private var engineMenu: some View {
        Menu("Engine") {
            // Every row's words are `EngineMenu`'s [UI] (DESIGN §9.5): the
            // selected engine carries a check mark rather than a colour or a
            // glyph, because the menu is a template surface and state must
            // survive tinting (DESIGN §10); an engine this build has no slot
            // for is said, not offered.
            ForEach(EngineMenu.engineRows(registered: registry.registeredEngines, selected: registry.selected)) { row in
                Button(row.title) { delegate.selectEngine(row.engine) }
                    .disabled(!row.isSelectable)
            }

            if let models = registry.availableModels[registry.selected], EngineMenu.offersModelChoice(models) {
                Menu("Model") {
                    ForEach(models) { option in
                        let checked = registry.checkedModel(for: registry.selected) == option.id
                        Button(EngineMenu.modelTitle(option, checked: checked)) {
                            registry.chooseModel(option.id, for: registry.selected)
                        }
                    }
                }
            }

            // Opens the engine's setup — Settings › AI once onboarding is
            // completed, Choose your AI before (D22) — and, for ChatGPT,
            // starts its browser sign-in there (`EngineSetup.menuSignIn`,
            // 2026-11-29); for Claude it starts nothing.
            if let signIn = EngineMenu.signInTitle(selected: registry.selected,
                                                   status: registry.currentStatus)
            {
                Divider()
                Button(signIn) { delegate.signIn(fromMenu: registry.selected) }
            }
        }
    }
}
