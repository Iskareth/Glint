//  CompanionSection.swift — the seam between the companion window and the
//  five lanes that fill it (M6a, D2). Frozen after the scaffold.
//
//  One window holds onboarding and Settings (PLAN §3.7, O1). Its shells never
//  construct a pane or a step: they ask a **section** — one App class per
//  lane, General & shortcuts, AI, Library, Housekeeping and Onboarding — for
//  the view of each route it owns (`CompanionRoute.section` [UI] says which),
//  and ask the section on screen before they leave it. So a lane changes its
//  own views and its own section, and never a shell.
//
//  Everything a section needs from the app arrives in `CompanionServices`, so
//  no section reaches into `AppDelegate`: the two settings with one writer
//  each — the spark's pause (`AppDelegate.setSparkPaused`) and the onboarding
//  record (`AppModel.recordOnboarding`) — are closures here, and nothing else
//  writes them (`CompanionGrepTests`).

import AppKit
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import SwiftUI

@MainActor
protocol CompanionSection: AnyObject {
    var id: CompanionSectionID { get }

    /// At app launch, in `applicationDidFinishLaunching`'s own block: after
    /// the M5 holders have launched, before `coordinator.start()`, before the
    /// hotkey is installed and before the launch warm — so what a section
    /// applies from the stored settings is in place before anything reads
    /// it (`CompanionGrepTests.sectionsLaunchBeforeTheWarm`). Synchronous.
    func launch()

    /// The view for `route`. Asked only for routes whose `section == id`.
    func content(for route: CompanionRoute) -> AnyView

    /// Asked before the window leaves `route` — for another route, or to close:
    /// what to ask inside the window (D32), or nil to leave quietly.
    func confirmationBeforeLeaving(_ route: CompanionRoute) -> LeaveConfirmation?

    /// The user answered that confirmation with its discard: drop what was
    /// unsaved on `route`. The window leaves straight after.
    func discardChanges(on route: CompanionRoute)

    /// The route on screen changed, or the window opened or closed: every
    /// section hears every change. `windowOnScreen` is true from the window's
    /// opening until it closes — then `route` is nil and it is false. It is
    /// not the occlusion state: `AppModel.isCompanionWindowOnScreen` is that,
    /// and the polls read it.
    func routeDidChange(to route: CompanionRoute?, windowOnScreen: Bool)

    /// Glint came to the front (`applicationDidBecomeActive`).
    func appDidBecomeActive()

    /// The Accessibility grant arrived or went (`AppDelegate.refreshTrust`).
    func trustDidChange(_ trusted: Bool)

    /// The shortcut's health, risk or double tap changed — from AppDelegate's
    /// single `hotkey.onChange`.
    func hotkeyDidChange()
}

/// A section implements only what it needs.
extension CompanionSection {
    func launch() {}
    func confirmationBeforeLeaving(_: CompanionRoute) -> LeaveConfirmation? { nil }
    func discardChanges(on _: CompanionRoute) {}
    func routeDidChange(to _: CompanionRoute?, windowOnScreen _: Bool) {}
    func appDidBecomeActive() {}
    func trustDidChange(_: Bool) {}
    func hotkeyDidChange() {}
}

/// What the sections may use. Built once by `AppDelegate`, which owns every
/// object here; the closures are its, the window's and the menu's.
@MainActor
struct CompanionServices {
    let access: AccessKit
    let registry: EngineRegistry
    let coordinator: Coordinator
    let model: AppModel
    let hotkey: HotkeyController
    let preferences: PreferenceStore
    /// `SMAppService.mainApp`, behind its protocol. Registered or unregistered
    /// only by `ShortcutSettings.setOpenAtLogin` and
    /// `OnboardingSteps.finishOnboarding`, never at launch
    /// (`CompanionGrepTests.loginItemIsNeverRegisteredAtLaunch`).
    let loginItem: any LoginItemService

    /// `AppDelegate.setSparkPaused` — still the one writer of the spark's
    /// setting.
    let setSparkPaused: (Bool) -> Void
    /// `AppModel.recordOnboarding` — the one writer of the onboarding record,
    /// which mirrors it in memory and stores it unless simulated (D37).
    let recordOnboarding: (OnboardingRecord) -> Void

    /// Shows a route in the window, asking the section on screen first.
    let show: (CompanionRoute) -> Void
    /// Closes the window, asking the section on screen first.
    let closeWindow: () -> Void
    /// Orders the window front once and asks for activation once, waiting on
    /// neither (D19).
    let bringForward: () -> Void
    /// Brings the window forward and makes it key, over whatever macOS put in
    /// front: Try it, when the user has ended the practice email (DESIGN
    /// decision 245).
    let comeForward: () -> Void
    /// Whether Glint is the active app with the window key.
    let companionIsFront: () -> Bool
    /// The companion window's frame and its screen's visible frame, nil
    /// while it is closed: Try it opens the practice email beside it
    /// (`TryItLayout`).
    let companionFrame: () -> (window: CGRect, screen: CGRect)?
    /// Takes first responder away from a shortcut recorder, which hands the
    /// hot keys back (`CompanionWindowController`).
    let releaseRecorderFocus: () -> Void

    let showInspector: () -> Void
    let showScreenshotSetup: () -> Void
    /// `Relaunch.now(because: .accessibility)`: Glint quits and opens again,
    /// carrying the onboarding step on screen and, for a simulated Glint,
    /// simulated mode (D18).
    let relaunch: () -> Void

    /// Choose your AI's Copy: the command on the clipboard, labelled as
    /// Glint's.
    let copyCommand: (String) -> Void
    /// Opens Terminal and does nothing else (PLAN §4.3).
    let openTerminal: () -> Void
    /// `Open sign-in page`, on the user's click only (PLAN §11).
    let openSignInPage: (DeviceCodeChallenge) -> Void
    /// The browser sign-in's page: as the answer to the press that started
    /// it, once, and on `Open the page again` (PLAN §11, 2026-11-29).
    let openBrowserSignInPage: (BrowserSignInPage) -> Void
    /// The sign-in code's Copy: transient and concealed.
    let copySignInCode: (DeviceCodeChallenge) -> Void

    /// `-simulatedEngines YES`: replayed answers, and no engine or onboarding
    /// state written (D37).
    let isSimulated: Bool
}
