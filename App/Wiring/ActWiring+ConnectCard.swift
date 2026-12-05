//  ActWiring+ConnectCard.swift — the popover's Connect card and the connect
//  that waits for the user to come back (the owner's decision of 2026-11-17,
//  PLAN §3.9; DESIGN decisions 290–299; THREAT-MODEL T39).
//
//  It runs GlintUI's tested values and decides nothing itself (CLAUDE.md
//  pattern 2; `ActWiringGrepTests` holds every join):
//
//    · THE CARD (`showConnectCard`, from `Coordinator.send` alone) is drawn
//      and **nothing is sent** — no engine, no act session, no discovery.
//    · CONNECT (`connectPressed`, a press after the card was drawn) closes the
//      popover as an error row's action does, keeps an `ActConnectPending` in
//      memory, and opens claude.ai's connectors page through the one path
//      Settings › Connections uses (`connect(name:)`) — a constant address,
//      never one from a model, a connector or the selection.
//    · THE CONNECT THAT WAITS is memory only, for ten minutes at most, and
//      goes on sleep, quit, a switch away from Claude, Esc, `Ask without`,
//      and an invocation on other text. While it waits, the source app's
//      return runs discovery once, debounced — no polling (`sourceAppActivated`).
//    · CARRYING ON (`invoked`, from `Coordinator.presentPrompt` alone — an
//      explicit invocation) happens only over **the same text in the same
//      app** (`ActConnectPending.onInvocation`): listed, the words are sent as
//      if ⏎ had
//      been pressed; not yet, `Checking for Linear…` while discovery runs,
//      then the same. `send(carryingOn: true)` only ever starts the act or
//      shows the card again, and every write still stops at the preview.
//
//  **Never logged in the clear:** a word, a name, the selection — only case
//  names.

import AppKit
import Foundation
import GlintCore
import GlintEngines
import GlintUI

extension ActWiring {
    /// How long the source app must stay in front before its return runs
    /// discovery: a flick through it on the way elsewhere runs none.
    static let returnDebounce: Duration = .milliseconds(1500)

    // MARK: - The card

    /// The field's words ask to act in a service the account has not connected,
    /// or one that needs signing in again (`Coordinator.send`, the one caller):
    /// the card. Nothing is sent, to any engine — this draws and logs, and that
    /// is all.
    func showConnectCard(typed: String, subject: ActConnectSubject) {
        guard let host, host.session.state == .prompt else { return }
        host.session.showConnectCard(sentPrompt: typed, subject: subject, wayIn: host.keyboardWayIn())
        log.notice("the Connect card is shown; nothing was sent")
    }

    /// The field's words ask to act in a service while acting with ChatGPT is
    /// off (acting with ChatGPT, D13; `Coordinator.send`, the one caller): the
    /// off card — `Ask without acting` and, when Claude is set up, `Use Claude
    /// instead`. **Nothing is sent**, to any engine, and nothing spawns; it
    /// never offers to turn acting on, which only Settings › Connections does.
    func showOffCard(typed: String, engine: EngineID) {
        guard let host, host.session.state == .prompt else { return }
        var claudeIsSetUp = false
        if case .ready = host.registry.statuses[.claude] { claudeIsSetUp = true }
        host.session.showConnectCard(sentPrompt: typed, subject: .actingOff(engine), wayIn: host.keyboardWayIn(),
                                     claudeIsSetUp: claudeIsSetUp)
        log.notice("the off card is shown; nothing was sent")
    }

    /// `Use Claude instead` on the off card: the card goes and its words come
    /// back, for `Coordinator.useClaudeInstead` to put in the field once
    /// Claude is selected. Nothing is sent.
    func useClaudePressed() -> String? {
        guard let host, let card = host.session.connectCardOnScreen, card.phase == .shown,
              card.buttons.contains(.useClaude)
        else { return nil }
        host.session.leaveConnectCard()
        log.notice("Use Claude instead was pressed; the words go back in the field")
        return card.words
    }

    /// `Connect Linear`, pressed after the card was drawn: the popover closes
    /// as an error row's action closes it, the connect waits in memory, and
    /// claude.ai's connectors page opens — the constant, through `connect(name:)`.
    func connectPressed() {
        guard let host, let card = host.session.connectCardOnScreen, card.phase == .shown,
              let selection = host.selection, selection.hasText
        else { return }
        // Read before the close, which lets go of the selection. No context
        // choice is carried: no text around the selection is read (D1, T39).
        let pending = ActConnectPending(subject: card.subject, words: card.words, selectionText: selection.text,
                                        bundleID: selection.bundleID, windowTitle: selection.windowTitle,
                                        since: .now)
        host.dismiss(.errorAction)
        holdPendingConnect(pending)
        connect(name: card.subject.service)
        // Under `Tools/run.sh --simulated` the fake listing connects it, so the
        // carry-on can be walked at no usage; a real session does nothing.
        if let session {
            let service = card.subject.service
            Task { if await session.isSimulated { await session.simulateConnection(service) } }
        }
        log.notice("Connect was pressed; the connect waits in memory")
    }

    /// `Ask without Linear`: the card goes, the connect that waited with it,
    /// and the words come back for an ordinary first turn
    /// (`Coordinator.askWithoutService`).
    func askWithoutPressed() -> String? {
        guard let host, let card = host.session.connectCardOnScreen, card.phase == .shown else { return nil }
        dropPendingConnect(.askedWithout)
        host.session.leaveConnectCard()
        log.notice("Ask without was pressed; the words go as an ordinary question")
        return card.words
    }

    /// The popover closed (`Coordinator.dismiss`): Esc ends a connect that
    /// waits; any other close leaves it for the way back.
    func popoverDismissed(_ reason: DismissReason) {
        guard reason == .escape else { return }
        dropPendingConnect(.escape)
    }

    // MARK: - Carrying on

    /// An explicit invocation opened the popover (`Coordinator.presentPrompt`,
    /// the one caller): over other text, in another app, or ten minutes on,
    /// the connect goes; over the same text in the same app it carries on — at
    /// once if the service is listed, after `Checking for Linear…` if not.
    func invoked() {
        guard let host, let pending = pendingConnect else { return }
        guard host.registry.selected == .claude else {
            dropPendingConnect(.engineChanged)
            return
        }
        let now = ContinuousClock.now
        let text = host.selection?.hasText == true ? host.selection?.text : nil
        switch pending.onInvocation(selectionText: text, bundleID: host.selection?.bundleID,
                                    listed: routableConnections.connections, at: now)
        {
        case .drop:
            let reason: ActConnectPending.Dropped = pending.isExpired(at: now) ? .expired
                : text == pending.selectionText ? .otherApp : .otherText
            dropPendingConnect(reason)
        case .carryOn:
            // The card with a button, or engine setup's: nothing to carry on in.
            guard host.session.state == .prompt else { return }
            carryOn(pending)
        case .check:
            guard host.session.state == .prompt else { return }
            check(pending)
        }
    }

    /// The words, as if ⏎ had been pressed on them: the act, or the card again.
    /// Done once the card is not what is on screen.
    private func carryOn(_ pending: ActConnectPending) {
        guard let host else { return }
        log.notice("an invocation over the same text carries a connect on")
        host.send(pending.words, carryingOn: true)
        if host.session.connectCardOnScreen == nil { dropPendingConnect(.carriedOn) }
    }

    /// `Checking for Linear…` while discovery runs (free, `/clear` only), then
    /// the words — only if this check, this connect and this popover are all
    /// still the ones on screen after the await (CLAUDE.md pattern 5).
    private func check(_ pending: ActConnectPending) {
        guard let host else { return }
        connectCheckCounter += 1
        let number = connectCheckCounter
        let since = pending.since
        host.session.checkForConnection(sentPrompt: pending.words, subject: pending.subject,
                                        wayIn: host.keyboardWayIn())
        log.notice("an invocation over the same text checks for the connection first")
        Task { @MainActor [weak self] in
            await self?.discoverAndWait()
            guard let self, let host = self.host, self.connectCheckCounter == number, host.phase == .panel,
                  host.session.connectCardOnScreen?.phase == .checking
            else { return }
            host.session.leaveConnectCard()
            guard let current = self.pendingConnect, current.since == since else {
                // The wait ended meanwhile — sleep, a switch away from Claude:
                // nothing goes, and the words are back in the field.
                host.session.promptText = pending.words
                return
            }
            self.carryOn(current)
        }
    }

    /// Discovery, joined if one is running: one at a time on the act session,
    /// as every discovery is (`discoverConnections`).
    private func discoverAndWait() async {
        if connectionsTask == nil { discoverConnections() }
        await connectionsTask?.value
    }

    // MARK: - The connect that waits

    /// Holds `pending` — in memory, nowhere else — with its expiry and the
    /// watch for the source app's return, in place of any earlier one.
    private func holdPendingConnect(_ pending: ActConnectPending) {
        dropPendingConnect(.replaced)
        pendingConnect = pending
        let since = pending.since
        pendingConnectExpiry = Task { @MainActor [weak self] in
            do { try await TaskSleep.sleepThrowing(for: ActConnectPending.lifetime) } catch { return }
            guard let self, self.pendingConnect?.since == since else { return }
            self.dropPendingConnect(.expired)
        }
        pendingConnectObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            MainActor.assumeIsolated { self?.sourceAppActivated(bundleID) }
        }
    }

    /// An app became active. The source app's return, once it has stayed in
    /// front for the debounce, runs discovery once (`discoversOnActivation`).
    private func sourceAppActivated(_ bundleID: String?) {
        guard let pending = pendingConnect, let bundleID, bundleID == pending.bundleID else { return }
        pendingConnectDebounce?.cancel()
        let since = pending.since
        pendingConnectDebounce = Task { @MainActor [weak self] in
            do { try await TaskSleep.sleepThrowing(for: Self.returnDebounce) } catch { return }
            guard let self, var current = self.pendingConnect, current.since == since,
                  NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID,
                  current.discoversOnActivation(bundleID: bundleID, at: .now)
            else { return }
            self.pendingConnect = current
            self.log.notice("the source app is back with a connect waiting; one discovery follows")
            self.discoverConnections()
        }
    }

    /// The connect that waited goes — and with it its expiry, its watch and
    /// its debounce. Its words and text are gone from memory.
    func dropPendingConnect(_ reason: ActConnectPending.Dropped) {
        pendingConnectExpiry?.cancel()
        pendingConnectExpiry = nil
        pendingConnectDebounce?.cancel()
        pendingConnectDebounce = nil
        if let observer = pendingConnectObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        pendingConnectObserver = nil
        guard pendingConnect != nil else { return }
        pendingConnect = nil
        log.notice("a pending connect was dropped: \(reason.rawValue, privacy: .public)")
    }
}
