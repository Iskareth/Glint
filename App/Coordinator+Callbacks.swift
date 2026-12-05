//  Coordinator+Callbacks.swift — what the popover's intents are routed to
//  (ARCHITECTURE §2.1 rule 4).
//
//  Since M5 most of them go to the lane holder that owns them: the voice list
//  to the voices, the history and the conversation control to the
//  conversations, What's sent to the context, the screenshot to the capture.
//  Frozen in stage 2: a lane fills its holder and never edits this routing.

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

extension Coordinator {
    // MARK: - Callbacks from the view

    func installCallbacks() {
        session.callbacks = PopoverCallbacks(
            send: { [weak self] text in self?.send(text) },
            sendFollowUp: { [weak self] text in self?.sendFollowUp(text) },
            runChip: { [weak self] chip, typed in self?.runChip(chip, typed: typed) },
            primaryAction: { [weak self] in self?.runPrimaryAction() },
            insert: { [weak self] in self?.runInsert() },
            copy: { [weak self] in self?.copyWithinState() },
            regenerate: { [weak self] in self?.regenerate() },
            interrupt: { [weak self] in self?.interrupt() },
            dismiss: { [weak self] reason in self?.dismiss(reason) },
            // M10a: the skills control's job is the model & effort list's
            // Skills section; an error row's `Choose skills` opens it there.
            chooseSkills: { [weak self] in self?.modelEffort.openList(focusingSkills: true) },
            runErrorAction: { [weak self] action in self?.runErrorAction(action) },
            hoverNotice: { [weak self] hovering in self?.noticeHoverChanged(hovering) },
            startCapture: { [weak self] in self?.startCapture() },
            removeAttachment: { [weak self] in
                self?.capture.removeAttachment()
                self?.refreshDisclosure()
            },
            showWhatsSent: { [weak self] in self?.context.showWhatsSent() },
            openConversationControl: { [weak self] in self?.conversations.openControl() },
            openHistoryRow: { [weak self] id in self?.conversations.openRow(id) },
            forgetHistoryRow: { [weak self] id in self?.conversations.forgetRow(id) },
            pickListRow: { [weak self] kind, id in self?.pickListRow(kind, id) },
            deleteListRow: { [weak self] kind, id in self?.deleteListRow(kind, id) },
            confirmRow: { [weak self] kind, id in self?.confirmRow(kind, id) },
            cancelConfirmation: { [weak self] kind, id in self?.cancelConfirmation(kind, id) },
            // The model has closed the list already; no lane keeps state for it.
            closeList: {},
            // M9: memory's control, ⌘S and its card are the memory lane's.
            openMemories: { [weak self] in self?.memory.openList() },
            remember: { [weak self] in self?.memory.remember() },
            saveMemory: { [weak self] text in self?.memory.save(text) },
            dropMemoryCard: { [weak self] in self?.memory.dropCard() },
            writeMemoryYourself: { [weak self] in self?.memory.writeYourself() },
            // M8: ⌘⏎ on the Review card is act mode's (lane C).
            commitAct: { [weak self] press in self?.commitAct(press) },
            // An act conversation (DESIGN decision 263): a change typed while a
            // card is Ready, which is denied and revised and never approves
            // anything; Always allow, judged as ⌘⏎ is; the card's Cancel; and
            // the reply while it is idle.
            typedActChange: { [weak self] text in self?.act.typedChange(text) },
            alwaysAllowAct: { [weak self] press in self?.act.alwaysAllowPressed(press) },
            declineAct: { [weak self] in self?.act.declinePressed() },
            actFollowUp: { [weak self] text in self?.act.followUp(text) }
        )
        // The Connect card (the owner's decision of 2026-11-17): `Connect`
        // opens claude.ai's connectors page and closes the popover; `Ask
        // without` sends the card's words as an ordinary question. Each only
        // for a press made after the card was drawn (`ActConnectCard.mayPress`).
        session.callbacks.connectService = { [weak self] in self?.act.connectPressed() }
        // M10a: ⌘−/⌘+/⌘0 changed the text size; the model has already said it.
        session.callbacks.setTextScale = { [weak self] scale in self?.keepTextScale(scale) }
        // M10a lane P2: the two icons open their lists in the panel, and ␣ on
        // a sent screenshot shows it larger (or small again).
        session.callbacks.openIcon = { [weak self] icon in self?.openIcon(icon) }
        session.callbacks.enlargeScreenshot = { [weak self] in self?.session.toggleEnlargedScreenshot() }
        session.callbacks.askWithoutService = { [weak self] in self?.askWithoutService() }
        // The off card's `Use Claude instead` (acting with ChatGPT, D13).
        session.callbacks.useClaudeInstead = { [weak self] in self?.useClaudeInstead() }
        // Lane W: "Tell Glint's maker" under an act's stop opens the
        // prefilled issue in the browser; nothing is sent.
        session.callbacks.tellMaker = { [weak self] in self?.act.tellMaker() }
    }

    // MARK: - The two icons (M10a)

    /// Model & effort, or past conversations: each an in-panel list, never
    /// an `NSMenu` (DESIGN §3).
    private func openIcon(_ icon: PopoverIcon) {
        switch icon {
        case .modelEffort: modelEffort.openList()
        case .pastConversations: conversations.openPast()
        }
    }

    // MARK: - In-panel lists, by kind

    /// The skills list is the skills holder's; the conversations list and the history
    /// are the conversations'; What's sent has nothing to pick. The memories
    /// list is lane M's (M9). The model & effort list is its holder's (M10a).
    private func pickListRow(_ kind: PanelList.Kind, _ id: String) {
        switch kind {
        case .skills: voices.pick(id)
        case .conversations, .history: conversations.pick(id)
        case .modelEffort: modelEffort.pick(id)
        case .whatsSent, .memories: break
        }
    }

    /// Only conversations and history rows can be forgotten from the panel;
    /// a skill is removed in Settings › Skills (DESIGN decision L16). ⌫ on a
    /// memory's row drops it from this turn — it forgets nothing (M9).
    private func deleteListRow(_ kind: PanelList.Kind, _ id: String) {
        switch kind {
        case .conversations, .history: conversations.delete(id)
        case .memories: memory.drop(id)
        case .skills, .whatsSent, .modelEffort: break
        }
    }

    private func confirmRow(_ kind: PanelList.Kind, _ id: String) {
        switch kind {
        case .conversations, .history: conversations.confirm(id)
        case .skills, .whatsSent, .memories, .modelEffort: break
        }
    }

    private func cancelConfirmation(_ kind: PanelList.Kind, _ id: String) {
        switch kind {
        case .conversations, .history: conversations.cancelConfirmation(id)
        case .skills, .whatsSent, .memories, .modelEffort: break
        }
    }
}
