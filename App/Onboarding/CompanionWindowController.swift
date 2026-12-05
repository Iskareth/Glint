//  CompanionWindowController.swift — the one window that may activate the app.
//
//  DESIGN §3's first never-rule forbids activating Glint from the spark or
//  popover path. The companion window is the documented exception: it is
//  reached from the menu-bar item or from an error action, both of which are
//  explicit user requests, and onboarding is useless behind another app's
//  window. It opens by itself only in D18's cases (`LaunchSurface` [UI]).
//
//  Since M6a it is **one window holding onboarding and Settings** (PLAN §3.7,
//  O1): a fixed 760×500 Obsidian window set up by `CompanionWindowChrome`
//  [UI], hosting `CompanionRootView` [UI], which picks the shell for the route
//  on screen. Every step and pane inside it is a section's
//  (`CompanionSection`); this controller asks the section that owns a route
//  for its view, asks the section on screen before leaving it — for another
//  route or to close — and shows its question inside the window (D32). When
//  it asks and where the window goes on each answer are
//  `CompanionRootModel`'s rules; this file runs them. It publishes the route
//  on screen (`AppModel.companionRoute`, the one writer), tells every section
//  of each change, and keeps the onboarding record's step through its one
//  writer (`AppModel.recordOnboarding`).
//
//  It carries one obligation that is not about onboarding at all. While a
//  shortcut recorder has focus, every Carbon hot key in the process is
//  unregistered — KeyboardShortcuts 3.1.0 turns its hot keys off whenever
//  `KeyboardShortcuts.isEnabled` is false or its own recorder is recording —
//  and a shortcut Glint does not hold is a shortcut that types into the
//  user's document instead (Hotkey.swift). The recorder gives the keys back
//  when it loses first responder, so this controller makes sure it always
//  does: focus is dropped before the window resigns key and before it closes,
//  and the hot key is re-verified straight after.
//
//  It also says whether the window is on screen (`AppModel
//  .isCompanionWindowOnScreen`), because Choose your AI polls the engine's
//  status only while it is, and it carries out that step's actions: a command
//  copied to the clipboard, Terminal opened, the sign-in page opened and its
//  code copied. None of them runs anything (PLAN §4.3).

import AppKit
import GlintAccess
import GlintCore
import GlintUI
import os
import SwiftUI

@MainActor
final class CompanionWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let hotkey: HotkeyController
    /// The five sections, which draw every route (`CompanionSection`).
    private let sections: [any CompanionSection]
    /// The route on screen, the steps walked and the question waiting —
    /// the rules of moving between routes (`CompanionRootModel` [UI]).
    private let root = CompanionRootModel()
    private let chrome = CompanionWindowChrome()
    private var window: NSWindow?
    /// The reason a request waiting behind a question asked with, so a
    /// discard goes there the way it was asked.
    private var pendingReason: OnboardingReason = .none
    private var displayOptionsObserver: (any NSObjectProtocol)?
    /// Told after every route change, the window's opening and closing
    /// included: `AppDelegate` re-times its trust poll (D19).
    var onRouteChange: () -> Void = {}
    // Nonisolated: `openApplication` calls its completion off the main actor.
    private nonisolated static let log = Logger(subsystem: "com.iskareth.glint", category: "onboarding")

    /// The shortcut recorder lives on this window and only takes keystrokes
    /// while the window is key, so this is the one condition under which a
    /// recorder can be holding the hot keys (`HotkeyController`).
    var isRecorderWindowKey: Bool { window?.isKeyWindow ?? false }

    init(model: AppModel, hotkey: HotkeyController, sections: [any CompanionSection]) {
        self.model = model
        self.hotkey = hotkey
        self.sections = sections
        super.init()
    }

    // MARK: - Routes

    /// The section that draws `route`.
    private func section(for route: CompanionRoute) -> (any CompanionSection)? {
        sections.first { $0.id == route.section }
    }

    /// The view of `route`, from the section that owns it.
    private func content(for route: CompanionRoute) -> AnyView {
        section(for: route)?.content(for: route) ?? AnyView(EmptyView())
    }

    /// The steps before the one a relaunch reopens read done on the timeline
    /// (D18): the user was past them when Glint relaunched.
    func seedVisited(_ steps: Set<OnboardingStep>) {
        root.visited.formUnion(steps)
    }

    /// Shows `route`, saying why it opened (`OnboardingReason`): the window
    /// opens on it, or — open already — moves to it once the section on
    /// screen lets it go (D32). Ordered front and activated: the companion is
    /// the one window that may (DESIGN §3).
    func show(_ route: CompanionRoute, reason: OnboardingReason = .none) {
        if model.companionRoute == nil {
            // Closed: nothing to ask about, and the window opens on `route`.
            root.keep()
            pendingReason = .none
            go(to: route, reason: reason)
        } else if root.request(.route(route), confirmation: { self.confirmationBeforeLeaving() }) != nil {
            go(to: route, reason: reason)
        } else {
            // A question waits in the window; the discard goes here.
            pendingReason = reason
        }
        present()
    }

    /// Orders the window front once and asks once for activation, waiting on
    /// neither: macOS treats activation as cooperative, and the Permissions
    /// step advances whether or not Glint becomes active (D19).
    func bringForwardOnce() {
        guard let window, window.isVisible else { return }
        window.orderFrontRegardless()
        NSApp.activate()
    }

    /// Try it, when the user has ended the practice email (`PracticeSession`):
    /// the window in front of whatever macOS put there, whether or not the
    /// activation is granted — so it is at least in sight — and key once it
    /// is. Never reopens a window, and leaves a miniaturised one where the user
    /// put it: `isVisible` is false for both. A window behind another app is
    /// one the user has to look for, the Dock icon (decision 351) or not.
    func comeForward() {
        guard let window, window.isVisible else { return }
        window.orderFrontRegardless()
        window.makeKey()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Whether Glint is the active app with this window key.
    var isFrontAndKey: Bool { NSApp.isActive && window?.isKeyWindow == true }

    /// The window's frame and its screen's visible frame, while it is open:
    /// what Try it places the practice email beside (`TryItLayout` [UI]),
    /// asked of this window by name rather than inferred from the key window.
    func frameOnScreen() -> (window: CGRect, screen: CGRect)? {
        guard let window, window.isVisible, let screen = window.screen else { return nil }
        return (window: window.frame, screen: screen.visibleFrame)
    }

    /// Closes the window, asking the section on screen first (D32).
    func close() {
        guard model.companionRoute != nil else { return }
        guard root.request(.close, confirmation: { self.confirmationBeforeLeaving() }) == .close else { return }
        closeNow()
    }

    private func confirmationBeforeLeaving() -> LeaveConfirmation? {
        section(for: root.route)?.confirmationBeforeLeaving(root.route)
    }

    /// Puts `route` on screen: the root shows it, the route is published, the
    /// record keeps the step (through its one writer), and every section
    /// hears of it. For the screen already showing only the reason changes.
    private func go(to route: CompanionRoute, reason: OnboardingReason) {
        model.onboardingReason = reason
        guard model.companionRoute != route else { return }
        root.show(route)
        model.companionRoute = route
        model.recordOnboarding(CompanionRootModel.record(model.onboardingRecord, showing: route))
        for section in sections {
            section.routeDidChange(to: route, windowOnScreen: true)
        }
        onRouteChange()
    }

    // MARK: - The window's answers

    private func back() {
        guard let previous = OnboardingFlow.previous(before: root.route) else { return }
        show(previous)
    }

    private func next() {
        guard let next = OnboardingFlow.next(after: root.route) else { return }
        show(next)
    }

    private func keep() {
        root.keep()
        pendingReason = .none
    }

    /// The question's discard: the section drops what was unsaved, then the
    /// window goes where it was asked to.
    private func discard() {
        let leaving = root.route
        let reason = pendingReason
        pendingReason = .none
        guard let destination = root.discard() else { return }
        section(for: leaving)?.discardChanges(on: leaving)
        switch destination {
        case let .route(route): go(to: route, reason: reason)
        case .close: closeNow()
        }
    }

    // MARK: - The window

    private func present() {
        let window = window ?? makeWindow()
        let opening = !window.isVisible && !window.isMiniaturized
        // Glint is in the Dock while one of its windows is open (DESIGN
        // decision 351): a regular app before the window is ordered front.
        DockIcon.willPresentWindow()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        // Ordered front, so on screen; the occlusion notification that
        // follows corrects it if something still covers the window.
        model.isCompanionWindowOnScreen = true
        root.isOnScreen = true
        // The settings light's moment, when the window opens (decision 354).
        if opening { root.windowDidOpen() }
    }

    /// A reopen from Finder, the Apps library, Spotlight or the Dock with the
    /// window open already (`ReopenRule.bringForward`): forward where it is,
    /// out of the Dock if it was minimised — never moved to another route.
    func reopenWhereItIs() {
        guard let window, model.companionRoute != nil else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        present()
    }

    /// The window's identifier, by which an open panel finds it (`beginSheet`).
    static let windowIdentifier = NSUserInterfaceItemIdentifier("com.iskareth.glint.companion")

    /// Memory's `Choose folder…` and Apps' `Choose an app…`: an open panel as
    /// a sheet on this window, never a window of its own (decision 358). A
    /// free panel outlived the window that opened it: with Settings closed
    /// under it, the panel kept Glint in the Dock, and once it was cancelled
    /// nothing asked again, so Glint stayed regular with nothing on screen —
    /// and `WindowCloseRule` had not hidden it either, the panel counting as a
    /// window the user works in. A sheet's window cannot close under it. With
    /// the window not on screen — nothing in the product asks then — no panel
    /// is shown.
    static func beginSheet(_ panel: NSOpenPanel,
                           completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void)
    {
        guard let window = NSApp.windows.first(where: { $0.identifier == windowIdentifier && $0.isVisible }) else {
            log.error("an open panel was asked for with the companion window closed")
            return
        }
        panel.beginSheetModal(for: window) { response in
            MainActor.assumeIsolated { completion(response) }
        }
    }

    /// The settings light the window draws (decision 354): the default, or in
    /// a Debug build the one the prototype menu chose.
    func setSettingsLight(_ placement: CompanionGlint.Placement) {
        root.glint = placement
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: Tokens.Obsidian.Window.size),
            styleMask: CompanionWindowChrome.styleMask,
            backing: .buffered,
            defer: false
        )
        window.title = Copy.Shell.windowTitle
        window.identifier = Self.windowIdentifier
        window.isReleasedWhenClosed = false
        window.delegate = self
        chrome.apply(to: window, design: Self.design)
        let rootView = CompanionRootView(
            model: root,
            version: Copy.Shell.railFooter(version: Self.version),
            content: { [weak self] route in self?.content(for: route) ?? AnyView(EmptyView()) },
            onBack: { [weak self] in self?.back() },
            onContinue: { [weak self] in self?.next() },
            onSelectPane: { [weak self] pane in self?.show(.settings(pane)) },
            onKeep: { [weak self] in self?.keep() },
            onDiscard: { [weak self] in self?.discard() }
        )
        chrome.install(NSHostingView(rootView: rootView), in: window)
        window.center()
        // Increase Contrast and Reduce Transparency swap the glass for the
        // opaque root, keeping the content (DESIGN §10, §13).
        displayOptionsObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let window = self.window else { return }
                self.chrome.refresh(window: window, design: Self.design)
            }
        }
        self.window = window
        return window
    }

    /// The window's design context from the system settings: always dark
    /// (O1), opaque under Increase Contrast or Reduce Transparency — by the
    /// one rule the kit inside asks too (`CompanionWindowChrome.design`;
    /// `OpaqueChromeTests` reads this expression).
    private static var design: DesignContext {
        let workspace = NSWorkspace.shared
        return CompanionWindowChrome.design(
            reduceMotion: workspace.accessibilityDisplayShouldReduceMotion,
            increaseContrast: workspace.accessibilityDisplayShouldIncreaseContrast,
            reduceTransparency: workspace.accessibilityDisplayShouldReduceTransparency
        )
    }

    /// The rail's footer: the marketing version, as About shows it.
    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    /// `NSWindow.close()` asks no delegate, so the answer given already —
    /// nothing to ask, or the discard — is final here.
    private func closeNow() {
        releaseRecorderFocus()
        window?.close()
    }

    /// The close button, or any `performClose`: the section on screen is
    /// asked first, and a question keeps the window open until it is
    /// answered (D32).
    func windowShouldClose(_: NSWindow) -> Bool {
        root.request(.close, confirmation: { self.confirmationBeforeLeaving() }) == .close
    }

    func windowDidResignKey(_: Notification) {
        // Leaving the window with the recorder still focused would leave the
        // hot keys unregistered while the user is back in their own app — the
        // exact state in which the shortcut edits their document.
        releaseRecorderFocus()
        hotkey.verify(reason: "companion lost focus", after: .milliseconds(150))
    }

    /// Miniaturised, covered by another window, on a Space the user left, or
    /// the display asleep: in each the window is not on screen, and the status
    /// poll stops until it is again (`EngineSetup.nextCheck`). Coming back
    /// checks at once, so the card is right as soon as the user looks — after
    /// signing in in a Terminal that covered it, say.
    func windowDidChangeOcclusionState(_: Notification) {
        guard let window else { return }
        model.isCompanionWindowOnScreen = window.isVisible && window.occlusionState.contains(.visible)
        // The settings light pauses while nobody can see it (decision 354).
        root.isOnScreen = model.isCompanionWindowOnScreen
    }

    func windowWillClose(_: Notification) {
        root.keep()
        pendingReason = .none
        model.isCompanionWindowOnScreen = false
        model.companionRoute = nil
        model.onboardingReason = .none
        for section in sections {
            section.routeDidChange(to: nil, windowOnScreen: false)
        }
        onRouteChange()
        // A code nothing shows any more is a credential nobody is watching
        // (THREAT-MODEL A3): closing the window ends a sign-in under way.
        // Being covered or miniaturised does not (`EngineSetup.cancelsSignIn`).
        if EngineSetup.cancelsSignIn(.windowClosed) { model.registry.cancelSignIns() }
        releaseRecorderFocus()
        hotkey.verify(reason: "companion closed", after: .milliseconds(150))
        // The app leaves the Dock with its last window, so with no other
        // window of its own left open it gives focus back rather than sit
        // activated with nothing on screen (DESIGN §3). Only then: the
        // Screenshots window and the Inspector are opened from in here, and
        // hiding the app would order them out too, for the next spark to
        // bring back (`WindowCloseRule`).
        if WindowCloseRule.hidesApp(closing: window, among: NSApp.windows) { NSApp.hide(nil) }
        // Out of the Dock a turn later, once this window has gone, if it was
        // the last of Glint's own (decision 351).
        DockIcon.windowDidClose()
        root.isOnScreen = false
        root.windowDidClose()
    }

    /// Ends any in-progress shortcut recording by taking first responder away
    /// from it. A recorder re-registers the hot keys on
    /// `resignFirstResponder`.
    func releaseRecorderFocus() {
        window?.makeFirstResponder(nil)
    }

    // MARK: Choose your AI

    /// The user's explicit Copy, so the command stays on the clipboard for them
    /// to paste: labelled as Glint's, never marked transient (`writeSourced`).
    /// The command is not logged — it is a constant, and the log is not where
    /// anyone needs it.
    static func copy(_ command: String, to pasteboard: any GlintAccess.Pasteboard) {
        _ = pasteboard.writeSourced(command, source: PasteboardMarker.source)
        log.info("copied a setup command to the clipboard")
    }

    /// `Open sign-in page`: the challenge's page, in the user's own browser,
    /// on the user's click — the only caller — and never otherwise (PLAN §11:
    /// Glint does not drive the browser). The allow-list is checked once more
    /// here, the last step before the page opens, whichever check upstream a
    /// later change forgets (`DeviceCodeChallenge.rejection`). Neither the
    /// page nor the code is logged in any form (THREAT-MODEL T6), and the
    /// challenge's own descriptions are redacted should one slip into a line.
    static func openSignInPage(_ challenge: DeviceCodeChallenge) {
        guard challenge.rejection == nil else {
            log.error("did not open a sign-in page off the allow-list")
            return
        }
        NSWorkspace.shared.open(challenge.verificationURL)
        log.info("opened the sign-in page in the browser")
    }

    /// The browser sign-in's page, in the user's own default browser: as the
    /// answer to the press that started the sign-in — once, when Codex
    /// answers it (`DeviceCodeSignIn.requestBrowser`) — and on `Open the page
    /// again`; never otherwise (PLAN §11). Its check runs once more here, the
    /// last step before the page opens (`BrowserSignInPage.rejection`: https,
    /// the allow-list, a loopback `redirect_uri`). Nothing of the link is
    /// logged, copied or stored (THREAT-MODEL T6); the page's own
    /// descriptions are redacted should one slip into a line.
    static func openBrowserSignInPage(_ page: BrowserSignInPage) {
        guard page.rejection == nil else {
            log.error("did not open a browser sign-in page that failed its check")
            return
        }
        guard NSWorkspace.shared.open(page.url) else {
            log.error("the browser did not open the sign-in page")
            return
        }
        log.info("opened the browser sign-in page")
    }

    /// The sign-in code's Copy: transient, so a clipboard manager keeps no
    /// history of it, and concealed, so one that shows the clipboard does not
    /// show it — the code is a credential until it is redeemed (THREAT-MODEL
    /// A3, `EngineSetup.codeClipboardMarkerTypes`). Labelled as Glint's too.
    static func copyCode(of challenge: DeviceCodeChallenge, to pasteboard: any GlintAccess.Pasteboard) {
        _ = pasteboard.writeConcealed(challenge.userCode, source: PasteboardMarker.source)
        log.info("copied the sign-in code to the clipboard")
    }

    /// Opens Terminal and does nothing else: no document, no script, no
    /// arguments, and never a generated `.command` file (PLAN §4.3). The user
    /// pastes the command they copied and presses Return themselves.
    static func openTerminal() {
        guard let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: EngineSetup.terminalBundleIdentifier
        ) else {
            log.error("Terminal could not be found by its bundle identifier")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error {
                log.error("Terminal did not open: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
