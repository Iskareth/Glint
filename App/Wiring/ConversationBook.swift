//  ConversationBook.swift — recall, pinned conversations and their history
//  (M5 lane C, PLAN §3.10).
//
//  The recent answers live in memory only — twenty conversations, each until
//  quit or a day of disuse — and a conversation reaches the disk only when
//  the user pins it. Every rule is a tested value: what a conversation's
//  events mean on disk (`ConversationLedger` [Core]), what a recalled answer
//  may do (`ConversationRules` [UI]), what the open session continues, where
//  its turns go and what its control says (`ConversationSession` [UI]), what
//  the history's rows say
//  (`HistoryRows` [UI]), how much of a conversation a continuation replays
//  (`ReplayBudget` [Core]). This holder runs them, hands the ledger's
//  effects to the store in order, and fills the popover's slots: the history
//  section, the conversation control and the in-panel picker.
//
//  Two orders matter here. Writes go to the store one after another, in the
//  order the ledger asked for them, so an older version of a conversation
//  never lands over a newer one. Forget goes at once, not behind them: the
//  store's tombstone drops any write still on its way.

import Foundation
import GlintCore
import GlintUI
import os

@MainActor
final class ConversationBook {
    weak var host: Coordinator?

    private let log = Logger(subsystem: "com.iskareth.glint", category: "conversations")
    private let store: PinnedConversationStore
    private let now: () -> Date
    private var ledger = ConversationLedger()
    /// The last write handed to the store; the next waits for it.
    private var saving: Task<Void, Never>?
    /// The last unlink handed to the store. Never behind a write: the
    /// store's tombstone drops a write that arrives after its Forget.
    private var removing: Task<Void, Never>?
    /// The one timer that expires recent answers a day after their last use.
    private var expiryTimer: Task<Void, Never>?

    // MARK: The open popover session's part

    private var mode: Mode = .ask
    private var showsHistory = false
    /// What the session continues, where its turns go, whether it has sent
    /// — and every rule about them (`ConversationSession` [UI]).
    private var conversation = ConversationSession()
    /// Runs whose turn is still to be kept, with their conversation.
    private var openRuns: [RunID: UUID] = [:]

    init(store: PinnedConversationStore = PinnedConversationStore(), now: @escaping () -> Date = Date.init) {
        self.store = store
        self.now = now
    }

    /// Loads the pinned conversations at launch (`AppDelegate`). Nothing is
    /// created: with nothing pinned there is no folder.
    func launch() {
        let store = store
        Task { @MainActor [weak self] in
            do {
                let loaded = try await store.load()
                guard let self else { return }
                apply(ledger.handle(.loaded(loaded.conversations, unreadable: loaded.unreadable)))
                log.notice("""
                pinned conversations: \(loaded.conversations.count, privacy: .public) read, \
                \(loaded.unreadable.count, privacy: .public) unreadable
                """)
                refreshSurfaces()
            } catch {
                self?.log.error("pinned conversations not read: \(String(describing: error), privacy: .private)")
            }
        }
    }

    // MARK: - A popover session

    /// A popover opened: the history where it belongs (Compose and Ask with
    /// nothing selected), and the picker when pinned conversations exist.
    func onOpen(mode: Mode, hasSelection: Bool) {
        expire()
        self.mode = mode
        showsHistory = ConversationRules.showsHistory(mode: mode, hasSelection: hasSelection)
        conversation = ConversationSession()
        refreshSurfaces()
    }

    /// The earlier turns the next first turn replays, in one message fitted
    /// to `ReplayBudget`: only while a recalled or picked conversation is
    /// being continued and no engine holds it — after the first send the
    /// engine's own conversation carries it, and a follow-up sends nothing
    /// again.
    func earlierForNextTurn() -> EarlierTurns? {
        guard let host, let id = conversation.replayed(engineHoldsConversation: host.conversationEngine != nil),
              let replayed = ledger.conversation(id)
        else { return nil }
        return replayed.earlierTurns()
    }

    /// The conversation this session's turns go to, if one began — what ⌘S's
    /// draft is asked about, so a Forget of it stops the draft too (M9).
    var sessionConversation: UUID? { conversation.current }

    /// The popover session ended.
    func sessionEnded() {
        conversation = ConversationSession()
        showsHistory = false
    }

    // MARK: - Runs (Coordinator+Turns)

    /// A turn of this session is about to be asked for: the conversation it
    /// belongs to — the one being continued, or a new one — marked in
    /// flight. After it, the conversation control is the pin toggle.
    func turnStarted(_ prepared: PreparedTurn, run: RunID) -> UUID {
        expire()
        let id = conversation.turnStarted(fresh: UUID())
        let title = ledger.conversation(id)?.title ?? Conversation.defaultTitle(from: prepared.sentPrompt)
        apply(ledger.handle(.turnStarted(id, title: title, at: now())))
        openRuns[run] = id
        refreshSurfaces()
        scheduleExpiry()
        return id
    }

    /// A run ended: its turn is kept (`recorded`), or there was nothing of it
    /// to keep. Once per run, whichever way it ended.
    func runEnded(_ run: TurnRun, recorded: Bool) {
        guard let id = openRuns.removeValue(forKey: run.id) else { return }
        var turn: ConversationTurn?
        if recorded, let outcome = run.lifecycle.outcome {
            turn = ConversationTurn.sent(run.prepared.inputs, isFollowUp: run.prepared.continuesConversation,
                                         engine: run.engineID, model: run.prepared.route.model,
                                         answer: run.lifecycle.answer, outcome: outcome, at: now())
        }
        apply(ledger.handle(.turnFinished(id, turn, at: now())))
        refreshSurfaces()
        scheduleExpiry()
    }

    /// A background answer's conversation, before its engine is reset.
    func persistIfPinned(_ id: UUID) {
        apply(ledger.handle(.persist(id)))
    }

    // MARK: - The history

    /// ⏎ on a history row: the answer opens in Result (DESIGN decision 65),
    /// applying through this invocation's mode — never Replace — and only
    /// when it finished; the conversation is remembered for continuing. A
    /// row still finishing, or one that cannot be read, opens nothing: drawn
    /// disabled, neither its keys nor a click on it reach here (`KeyMap`,
    /// `PopoverKeyRouter`). The ledger is asked again all the same — cheap,
    /// and the drawn row is a picture of the ledger, not the ledger.
    ///
    /// From M10a the **whole conversation** opens — every turn an exchange,
    /// the last one's answer applied only as a recalled answer may be
    /// (`SessionModel.beginRecalledConversation`) — from the history and
    /// from past conversations alike. Opening it pins nothing (T17).
    func openRow(_ rowID: String) {
        guard let host, let id = UUID(uuidString: rowID), !ledger.isInFlight(id),
              let recalled = ledger.conversation(id), let last = recalled.lastTurn
        else { return }
        expire()
        apply(ledger.handle(.used(id, at: now())))
        conversation.continueWith(id)
        let session = host.session
        session.destination = ConversationRules.recallDestination(mode: mode)
        session.beginRecalledConversation(PastConversationsList.recalledTurns(recalled),
                                          applicable: ConversationRules.mayApplyRecalled(last.outcome))
        refreshSurfaces()
        host.refreshDisclosure()
        scheduleExpiry()
    }

    // MARK: - Past conversations (M10a)

    /// The past-conversations icon: Pinned, then Recent, in the panel
    /// (`PastConversationsList` [UI]). ⏎ opens a conversation whole, ⌫ asks
    /// and then unpins — forgetting the file at once — or forgets.
    func openPast() {
        guard let session = host?.session else { return }
        expire()
        session.openList(pastList(keeping: nil))
    }

    /// The list as the ledger now says, keeping the row the keyboard is on
    /// and a question being asked.
    private func pastList(keeping old: PanelList?) -> PanelList {
        let pinned = pinnedItems() + ledger.unreadable.map(HistoryRows.Item.unreadable)
        let recent = ledger.recent.map { HistoryRows.Item($0, inFlight: ledger.isInFlight($0.id)) }
        var list = PastConversationsList.list(pinned: pinned, recent: recent, now: now(),
                                              focusedRowID: old?.focusedRow?.id)
        if let asking = old?.confirmingRow, let text = asking.pendingConfirmation,
           list.rows.contains(where: { $0.id == asking.id })
        {
            list.requestConfirmation(rowID: asking.id, text: text)
        }
        return list
    }

    private func pastQuestion(for row: PanelRow) -> String {
        let id = UUID(uuidString: row.id)
        return PastConversationsList.question(for: row, isPinned: id.map(ledger.isPinned) ?? false,
                                              isUnreadable: id.map(ledger.unreadable.contains) ?? false)
    }

    /// ⌫ on a history row asks first (two steps).
    func forgetRow(_ rowID: String) {
        guard let session = host?.session, var history = session.history,
              let row = history.rows.first(where: { $0.id == rowID })
        else { return }
        history.requestConfirmation(rowID: rowID, text: question(for: row))
        session.history = history
    }

    // MARK: - The conversation control

    /// The picker (Prompt), or the pin toggle (after the first send, and on a
    /// recalled answer). Unpinning asks in the panel, then forgets — never
    /// while a turn streams, when the control is drawn disabled
    /// (`ConversationRules.mayActivate`): only What's sent opens over a
    /// running turn.
    func openControl() {
        guard let session = host?.session, let control = session.conversationControl,
              ConversationRules.mayActivate(control.kind, in: session.state)
        else { return }
        switch control.kind {
        case .picker:
            session.openList(HistoryRows.picker(pinned: pinnedItems(), chosen: conversation.continuing, now: now()))
        case .pin(isPinned: false):
            pin()
        case .pin(isPinned: true):
            askToUnpin()
        }
    }

    /// A row of the conversations list: a conversation to continue, or a new
    /// one.
    func pick(_ rowID: String) {
        guard let session = host?.session, let list = session.list, list.kind == .conversations else { return }
        if PastConversationsList.isPastConversations(list) {
            let row = list.rows.first { $0.id == rowID }
            if case let .open(id) = PastConversationsList.effectOfReturn(rowID: rowID, opens: row?.isEnabled ?? false,
                                                                         confirming: false)
            {
                openRow(id.uuidString)
            }
            return
        }
        guard !Self.isUnpinQuestion(list) else { return }
        if rowID == HistoryRows.newConversationRowID {
            conversation.continueWith(nil)
        } else if let id = UUID(uuidString: rowID), ledger.isPinned(id), !ledger.isInFlight(id) {
            conversation.continueWith(id)
        } else {
            return
        }
        session.closeList()
        refreshSurfaces()
        host?.refreshDisclosure()
    }

    /// ⌫ on a row of the picker or the history asks first.
    func delete(_ rowID: String) {
        guard let session = host?.session else { return }
        if var list = session.list, PastConversationsList.isPastConversations(list),
           let row = list.rows.first(where: { $0.id == rowID }),
           case .ask = PastConversationsList.effectOfDelete(rowID: rowID, isDeletable: row.isDeletable)
        {
            list.requestConfirmation(rowID: rowID, text: pastQuestion(for: row))
            session.list = list
        } else if var list = session.list, list.kind == .conversations, !Self.isUnpinQuestion(list),
           let row = list.rows.first(where: { $0.id == rowID }), row.isDeletable
        {
            list.requestConfirmation(rowID: rowID, text: question(for: row))
            session.list = list
        } else if session.history?.rows.contains(where: { $0.id == rowID }) == true {
            forgetRow(rowID)
        }
    }

    /// ⏎ on a row asking `Forget '…'?`: forgotten, at once.
    func confirm(_ rowID: String) {
        guard let session = host?.session, let id = UUID(uuidString: rowID) else { return }
        if let list = session.list, PastConversationsList.isPastConversations(list),
           list.confirmingRow?.id == rowID
        {
            // Unpinned and forgotten, or forgotten; the list stays, redrawn.
            forget(id)
            if let open = session.list, PastConversationsList.isPastConversations(open) {
                var next = pastList(keeping: nil)
                next.focus(index: min(list.focusedIndex, next.rows.count - 1))
                session.list = next
            }
        } else if let list = session.list, list.kind == .conversations, list.confirmingRow?.id == rowID {
            let wasUnpin = Self.isUnpinQuestion(list)
            forget(id)
            if wasUnpin || ledger.pinned.isEmpty {
                session.closeList()
            } else {
                session.list = HistoryRows.picker(pinned: pinnedItems(), chosen: conversation.continuing, now: now())
            }
        } else if session.history?.confirmingRow?.id == rowID {
            forget(id)
        }
    }

    /// Esc on a row asking: kept. The unpin question closes with it.
    func cancelConfirmation(_ rowID: String) {
        guard let session = host?.session else { return }
        if var list = session.list, PastConversationsList.isPastConversations(list),
           list.confirmingRow?.id == rowID
        {
            list.cancelConfirmation()
            session.list = list
        } else if var list = session.list, list.kind == .conversations, list.confirmingRow?.id == rowID {
            if Self.isUnpinQuestion(list) {
                session.closeList()
            } else {
                list.cancelConfirmation()
                session.list = list
            }
        } else if var history = session.history, history.confirmingRow?.id == rowID {
            history.cancelConfirmation()
            session.history = history
        }
    }

    /// The menu bar's `Forget recent answers`: every recent conversation
    /// goes, its answer stopped first when it is still finishing; pinned
    /// conversations stay.
    func forgetRecentAnswers() {
        let recent = ledger.recent.map(\.id)
        for id in recent where ledger.isInFlight(id) {
            host?.stopRuns(of: id)
        }
        apply(ledger.handle(.forgetAllRecent))
        if conversation.forgot(Set(recent)) { host?.sessionConversationForgotten() }
        log.notice("forgot \(recent.count, privacy: .public) recent conversations")
        refreshSurfaces()
        scheduleExpiry()
    }

    // MARK: - Pins and Forget

    private func pin() {
        guard let id = conversation.pinTarget else { return }
        apply(ledger.handle(.pinned(id)))
        log.notice("a conversation was pinned")
        refreshSurfaces()
        scheduleExpiry()
    }

    private func askToUnpin() {
        guard let session = host?.session, let id = conversation.pinTarget,
              let pinned = ledger.conversation(id)
        else { return }
        let row = PanelRow(id: id.uuidString, title: pinned.title, glyph: HistoryRows.pinGlyph,
                           pendingConfirmation: Copy.Conversations.forgetQuestion(title: pinned.title))
        session.openList(PanelList(kind: .conversations, rows: [row]))
    }

    /// Forget: an answer still running is stopped first (DESIGN decision
    /// 67), then the conversation goes from memory and, if pinned, from the
    /// disk at once. A session that was in it carries on in a new one, its
    /// engine's conversation reset first (DESIGN decision 99).
    private func forget(_ id: UUID) {
        host?.stopRuns(of: id)
        apply(ledger.handle(.forgotten(id)))
        log.notice("a conversation was forgotten")
        if conversation.forgot([id]) { host?.sessionConversationForgotten() }
        refreshSurfaces()
        host?.refreshDisclosure()
        scheduleExpiry()
    }

    // MARK: - The store

    private func apply(_ effects: [ConversationLedger.Effect]) {
        for effect in effects {
            switch effect {
            case let .write(conversation):
                let store = store
                let log = log
                let previous = saving
                saving = Task {
                    await previous?.value
                    do {
                        let dropped = try await store.save(conversation)
                        if dropped > 0 {
                            log.notice("a pinned conversation's \(dropped, privacy: .public) oldest turns left its file")
                        }
                    } catch {
                        let failure = String(describing: error)
                        log.error("a pinned conversation was not written: \(failure, privacy: .private)")
                    }
                }
            case let .unlink(id):
                let store = store
                let log = log
                let previous = removing
                removing = Task {
                    await previous?.value
                    do {
                        try await store.forget(id)
                    } catch {
                        let failure = String(describing: error)
                        log.error("a pinned conversation was not removed: \(failure, privacy: .private)")
                    }
                }
            }
        }
    }

    /// Every write and unlink handed to the store has finished: quit waits
    /// for it.
    func finishWriting() async {
        await saving?.value
        await removing?.value
    }

    // MARK: - Expiry

    /// Every access runs it, and so does the one timer.
    private func expire() {
        apply(ledger.handle(.expire(now: now())))
    }

    private func scheduleExpiry() {
        expiryTimer?.cancel()
        guard let due = ledger.recall.nextExpiry() else {
            expiryTimer = nil
            return
        }
        let delay = max(1, due.timeIntervalSince(now()))
        expiryTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            expire()
            refreshSurfaces()
            scheduleExpiry()
        }
    }

    // MARK: - The popover's slots

    /// The history and the conversation control, as the ledger now says.
    private func refreshSurfaces() {
        guard let host, host.phase == .panel else { return }
        let session = host.session
        session.history = showsHistory && session.state == .prompt ? historyList(keeping: session.history) : nil
        session.conversationControl = conversation.control(in: session.state, conversation: ledger.conversation,
                                                           pinnedExist: !ledger.pinned.isEmpty)
        if let list = session.list, PastConversationsList.isPastConversations(list) {
            // Past conversations follow the ledger while open (a turn
            // finishing, a day's expiry); the icon opens it whatever the
            // control says.
            session.list = pastList(keeping: list)
        } else if let list = session.list, list.kind == .conversations, session.conversationControl == nil {
            session.closeList()
        }
    }

    private func pinnedItems() -> [HistoryRows.Item] {
        ledger.pinned.map { HistoryRows.Item($0, inFlight: ledger.isInFlight($0.id)) }
    }

    /// The history, keeping the row the keyboard is on and a question being
    /// asked.
    private func historyList(keeping old: PanelList?) -> PanelList? {
        let pinned = pinnedItems() + ledger.unreadable.map(HistoryRows.Item.unreadable)
        let recent = ledger.recent.map { HistoryRows.Item($0, inFlight: ledger.isInFlight($0.id)) }
        guard var list = HistoryRows.list(pinned: pinned, recent: recent, now: now()) else { return nil }
        if let old {
            if let asking = old.confirmingRow, let text = asking.pendingConfirmation,
               list.rows.contains(where: { $0.id == asking.id })
            {
                list.requestConfirmation(rowID: asking.id, text: text)
            }
            if let focused = old.focusedRow, let index = list.rows.firstIndex(where: { $0.id == focused.id }) {
                list.focus(index: index)
            }
        }
        return list
    }

    /// The unpin question is the conversations list without the picker's
    /// `New conversation` row.
    private static func isUnpinQuestion(_ list: PanelList) -> Bool {
        list.kind == .conversations && !PastConversationsList.isPastConversations(list)
            && !list.rows.contains { $0.id == HistoryRows.newConversationRowID }
    }

    private func question(for row: PanelRow) -> String {
        if let id = UUID(uuidString: row.id), ledger.unreadable.contains(id) {
            return Copy.Conversations.forgetUnreadableQuestion
        }
        return Copy.Conversations.forgetQuestion(title: row.title)
    }
}
