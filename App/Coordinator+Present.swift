//  Coordinator+Present.swift — a popover session begins (M5).
//
//  Every way into the popover ends here: a read that opened it
//  (`Coordinator+Open`), and lane D's capture-first path, which opens Ask with
//  a screenshot and reads no text at all (DESIGN decision L10) — its selection
//  is the target's own `emptySelection()` [Access], the `Selection` of an
//  invocation whose read never ran, and the screenshot is set on the capture
//  holder before this is called. What it shows
//  is what each lane's holder says — the chips, the voice, the screenshot,
//  the history — so nothing here changes when a lane fills its holder.
//
//  It computes nothing about the selection. From M10a (D1) nothing of the
//  document beyond the selection is read or sent, so there is no text around
//  it to say anything about. Frozen in stage 2.

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

extension Coordinator {
    /// Opens the popover in Prompt for `selection`, at `anchor`.
    ///
    /// - Parameters:
    ///   - notice: the inline row Ask opens with, if any (No selection).
    ///   - editableFocus: whether the source app reports an editable focused
    ///     element — what makes `⌘⏎ Insert` exist in Read (PLAN §3.3).
    ///   - morphingFrom: the spark's frame, when the popover grows out of it.
    ///   - onShown: run once the panel is on screen, before the engine is
    ///     warmed — so a timing taken there is the popover's, never the
    ///     warm-up's (the capture-first path's `screenshot shown`; the M5
    ///     review, finding 3).
    func presentPrompt(
        target: SelectionTarget,
        selection: Selection,
        mode: Mode,
        notice: NoticeKind?,
        editableFocus: Bool,
        anchor: AnchorRect,
        morphingFrom sparkFrame: CGRect?,
        onShown: (() -> Void)? = nil
    ) async {
        self.target = target
        self.selection = selection
        self.mode = mode
        appName = target.appName
        lastTurn = nil
        conversationEngine = nil
        fallback = nil
        // Before `beginPrompt`, which clears the result store: this
        // transition opens the session, and `phase`'s didSet detaches a run
        // still on screen first (`RunBook.opensSession` — the tested rule for
        // every way into `.panel`, so it stays there, not called here).
        phase = .panel
        // Glint's own text size and the glass's clearness, as kept (M10a;
        // the panel publishes both to every design context).
        session.textScale = loadTextScale()
        session.glassClearness = loadGlassClearness()

        session.beginPrompt(
            mode: mode,
            // The reader's own truncation flag, never a guess from the length
            // (`SelectionSummary.of`).
            summary: SelectionSummary.of(selection, appName: target.appName),
            chips: actions.chips(for: mode),
            skillNames: voices.activeSkillNames,
            insertAvailable: mode == .read ? editableFocus : (mode == .edit || mode == .compose),
            notice: notice,
            destination: Destination.default(for: mode),
            voicesExist: voices.voicesExist,
            // A screenshot this invocation began with (L10); none otherwise.
            attachment: capture.pendingImages.first.map { AttachmentSummary(image: $0, isSent: false) }
        )
        conversations.onOpen(mode: mode, hasSelection: selection.hasText)
        // M9: the memories for what is on screen, picked once.
        memory.sessionOpened()
        refreshDisclosure()

        // "Popover opened while `current` is not ready" → DESIGN §4.2's card
        // layout, one sentence and one button, no prompt field (ARCHITECTURE
        // §3.6). A status nobody has asked for yet is not an alarm, and nor is
        // a sign-in answer Glint cannot read: the turn's own checks decide
        // (`PopoverGate`, READ-3).
        let engineIsUnusable = !PopoverGate.opensPrompt(engineRegistered: registry.current != nil,
                                                        status: registry.currentStatus)
        if engineIsUnusable {
            session.showEngineMissing()
        } else {
            // An explicit invocation — the shortcut, the double tap, a spark's
            // click, the capture-first path — is a Connect card's way back
            // (2026-11-17): over the same text a connect that waits carries
            // on, and over any other it goes (`ActWiring.invoked`). Before the
            // panel is shown, so it opens on what it will show.
            act.invoked()
        }

        logAnchor(anchor, selection: selection, what: "popover")
        panel.show(anchor: anchor.rect, morphingFrom: sparkFrame)
        // DESIGN §10's "Popover opens": the context line, then the
        // placeholder — once, never on a follow-up, silent on the card.
        session.announceOpened()
        onShown?()
        // Try it hears the popover open — the shortcut's way in has no spark
        // (D30). The app's bundle id only.
        onTryItEvent?(.popoverOpened(bundleID: target.bundleID))

        // Awaited last: on a cold engine this is a spawn and its `/clear`,
        // queued behind anything already in the engine's lane. A popover
        // warms even with keep-warm off (`WarmPolicy`, D24).
        if session.state != .engineMissing {
            await registry.warmCurrent(because: .popover)
        }
    }
}
