//  MemoryWiring.swift — memory in the popover, the engines and Settings ›
//  Memory (M9 lane M, PLAN §3.10).
//
//  The holder `Coordinator` reaches memory through. Every rule it runs is a
//  tested value — the folder's (`MemoryFolderRules` [Core]), the store's and
//  the ledger's (`MemoryStore`, `MemoryLedger` [Core]), retrieval's
//  (`MemoryIndex` [Core]), the popover's (`MemoryRules`, `MemoryCard` [UI])
//  — and this decides nothing: it gathers what they need, runs them off the
//  main actor where they touch the disk, and puts what they answer on
//  screen.
//
//  **What it touches.** With memory off it reads nothing — not even the
//  bookmark — until Settings › Memory opens. With memory on and the folder
//  ready, each popover reads `<folder>/Glint` once, on a thread that refuses
//  to download an iCloud placeholder (`DatalessSafeThread`), and keeps no
//  index on disk. It writes only on ⏎ on ⌘S's card, and removes only on
//  Forget in Settings › Memory; nothing else here creates, changes or
//  deletes a file. The ledger and the tombstones are UUIDs in `UserDefaults`.
//
//  **Never logged:** a note's title, words or file name, the folder's path
//  — each `.private` — nor a file error's `localizedDescription`
//  (`MemoryLogGrepTests`).

import AppKit
import Foundation
import GlintCore
import GlintUI
import os

@MainActor
final class MemoryWiring {
    weak var host: Coordinator?

    let preferences = MemoryPreferences()
    /// What Settings › Memory draws (`MemorySettings`).
    let pane = MemoryPaneState()
    private let files: any VaultFileSystem = PosixVaultFileSystem()
    private let bookmarks: any MemoryBookmarks = FoundationMemoryBookmarks()
    private let log = Logger(subsystem: "com.iskareth.glint", category: "memory")

    /// The folder, as last resolved, and its URL while it is ready.
    private(set) var folder: MemoryFolderState = .notChosen
    private var folderURL: URL?
    private var ledger = MemoryLedger()
    /// What the last read of the folder found; retrieval sees only its notes.
    private var catalog = MemoryCatalog()
    /// The index over the catalog's notes, built on the reading thread — a
    /// few thousand notes take half a second on this Mac, which the main
    /// actor never waits for (ARCHITECTURE §9).
    private var index = MemoryIndex([])
    /// The last read of a ready folder failed — a permission, a vanished
    /// folder: What's sent and Settings › Memory say so rather than "nothing
    /// relevant".
    private var readFailed = false
    private var reading: Task<Void, Never>?
    private var readNumber = 0

    // MARK: The popover session's

    /// The memories the first turn would send, as shown — `Memory · n`.
    private var shown: [MemoryPick] = []
    /// What ⌫ dropped: never picked again this session.
    private var dropped: Set<UUID> = []
    /// Each popover session's number, so a read or a draft that finishes
    /// after its session ended touches nothing.
    private var sessionNumber = 0
    private var hasSelection = false
    private var windowTitle: String?
    private var selectionText = ""
    private var typingPause: Task<Void, Never>?
    /// A draft was asked for this session: when its card goes, the
    /// conversation that carried it is let go (PLAN §3.10), which the book
    /// has reset once a draft that reached its engine ended (`RunBook`).
    private var draftAsked = false
    /// The write ⏎ on the card started, until it finishes.
    private var writing: Task<Void, Never>?
    private var writeCancellation: VaultCancellation?

    /// Memory is on and its folder ready: the only state anything is read
    /// from, sent from or written to the folder in.
    var isOn: Bool { preferences.isEnabled && folder.isReady }

    /// `<folder>/Glint`'s parent as Settings › Privacy's `On this Mac` names
    /// it (`StoredLocation.memories`): the resolved folder while it is
    /// ready; with memory off and the folder not resolved this run, the
    /// path stored beside its bookmark — never the bookmark resolved, nor
    /// the folder read (`MemoryFolderRules.privacyFolder`; the M9 review,
    /// finding M9R-3).
    var privacyFolder: URL? {
        MemoryFolderRules.privacyFolder(state: folder, readyURL: folderURL, storedPath: preferences.folderDisplay)
    }

    /// The chosen folder's name, for `Saves to …/Glint`.
    private var folderName: String {
        folder.path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
    }

    // MARK: - Launch

    /// At launch (`AppDelegate`), with the M5 holders. With memory off,
    /// nothing is touched: not the folder, not even the bookmark.
    func launch() {
        ledger = preferences.ledger
        pane.isEnabled = preferences.isEnabled
        pane.actions = self
        // Off, the folder stays unread — `notChosen` until Settings › Memory
        // opens and resolves it (`paneOpened`). On, only the bookmark is
        // resolved: the notes are read when a popover opens.
        guard preferences.isEnabled else { return }
        resolveFolder()
    }

    /// The stored bookmark, resolved without UI and without mounting, then
    /// checked as a newly chosen folder is — off the main actor, since a
    /// network volume can be slow to answer. A stale bookmark is made again.
    private func resolveFolder(then done: (@MainActor () -> Void)? = nil) {
        guard let data = preferences.folderBookmark else {
            setFolder(.notChosen, url: nil)
            done?()
            return
        }
        let display = preferences.folderDisplay
        let bookmarks = bookmarks
        let files = files
        Task { [weak self] in
            let resolved = await Task.detached { () -> (MemoryFolderState, URL?, Data?) in
                guard let (url, stale) = bookmarks.resolve(data) else {
                    let state = MemoryFolderRules.unresolved(storedPath: display) { volume in
                        FileManager.default.fileExists(atPath: volume)
                    }
                    return (state, nil, nil)
                }
                let state = MemoryFolderRules.assess(path: url.path, facts: files.facts(of: url),
                                                     home: FileManager.default.homeDirectoryForCurrentUser,
                                                     support: SupportDirectory.glint)
                return (state, url, stale ? try? bookmarks.bookmark(url) : nil)
            }.value
            guard let self else { return }
            if let fresh = resolved.2, let url = resolved.1 {
                preferences.setFolder(bookmark: fresh, display: url.path)
            }
            setFolder(resolved.0, url: resolved.1)
            done?()
        }
    }

    private func setFolder(_ state: MemoryFolderState, url: URL?) {
        folder = state
        folderURL = state.isReady ? url : nil
        pane.folder = state
        if !state.isReady {
            catalog = MemoryCatalog()
            index = MemoryIndex([])
        }
        conversationHoldChanged()
    }

    // MARK: - Reading the folder

    /// One read of `<folder>/Glint`, on a thread of its own that refuses to
    /// download a placeholder. A later read supersedes an earlier one.
    private func read(then done: (@MainActor () -> Void)? = nil) {
        // A ready folder is read for Settings › Memory even with memory off
        // — the user opened the pane — but nothing from it is sent unless
        // memory is on (`isOn`, `pick`).
        guard folder.isReady, let folderURL else {
            catalog = MemoryCatalog()
            index = MemoryIndex([])
            pane.catalog = catalog
            done?()
            return
        }
        readNumber += 1
        let number = readNumber
        let ledger = ledger
        let files = files
        // The Mac user's own name names no one in a query: every mail to
        // them has it (`MemoryRelevance`).
        let ownName = NSFullUserName()
        reading?.cancel()
        pane.isReading = true
        reading = Task { [weak self] in
            let result = await DatalessSafeThread.run {
                MemoryStore.read(folder: folderURL, ledger: ledger, files: files).map {
                    ($0, MemoryIndex($0.notes, ownName: ownName))
                }
            }
            guard let self, number == readNumber else { return }
            pane.isReading = false
            switch result {
            case let .success((read, built)):
                catalog = read
                index = built
                readFailed = false
                log.info("""
                memory folder read: \(read.notes.count, privacy: .public) notes, \
                \(read.notSavedHere.count, privacy: .public) not saved here, \
                \(read.refused.count, privacy: .public) refused, over limit \(read.overLimit, privacy: .public)
                """)
            case let .failure(error):
                catalog = MemoryCatalog()
                index = MemoryIndex([])
                readFailed = error != .cancelled
                if readFailed { pane.notice = Copy.Memory.Pane.notRead }
                // The case and its errno, never a path or a name.
                log.error("memory folder not read: \(String(describing: error), privacy: .public)")
            }
            pane.catalog = catalog
            done?()
        }
    }

    // MARK: - The popover

    /// A popover session opened (`Coordinator.presentPrompt`): with memory
    /// on, the folder is read and the memories for what the user sees —
    /// the selection's start and the window's title — are picked and shown,
    /// once. Nothing is picked again for this session, except in Ask or
    /// Compose while nothing is shown (`MemoryRules.requeriesWhileTyping`).
    func sessionOpened() {
        guard let host, let selection = host.selection else { return }
        sessionNumber += 1
        shown = []
        dropped = []
        draftAsked = false
        typingPause?.cancel()
        hasSelection = selection.hasText
        windowTitle = selection.windowTitle
        selectionText = selection.hasText ? selection.text : ""
        conversationHoldChanged()
        guard preferences.isEnabled else { return }
        // What What's sent says until something is shown.
        host.session.memoryDisclosure = MemoryRules.disclosure(memoryOn: true, folder: folder, readFailed: readFailed)
        guard isOn else { return }
        let number = sessionNumber
        read { [weak self] in
            guard let self, number == sessionNumber else { return }
            pick(typed: "")
            if !hasSelection { watchTyping(number) }
        }
    }

    /// Picks the memories for the session's query and shows them — only in
    /// Prompt, before anything was sent.
    private func pick(typed: String) {
        guard let host, host.session.state == .prompt, isOn else { return }
        let query = MemoryQuery.text(selection: selectionText, windowTitle: windowTitle, typed: typed)
        shown = index.pick(for: query, excluding: dropped)
        showMemories()
    }

    private func showMemories() {
        guard let host else { return }
        host.session.memoryControl = MemoryRules.control(for: shown)
        host.session.memoryDisclosure = shown.isEmpty
            ? MemoryRules.disclosure(memoryOn: preferences.isEnabled, folder: folder, readFailed: readFailed) : nil
        if host.session.list?.kind == .memories {
            if shown.isEmpty { host.session.closeList() } else { host.session.list = MemoryRules.list(shown) }
        }
        host.refreshDisclosure()
    }

    /// In Ask or Compose, with nothing selected, the typed words are the
    /// query: picked again 400 ms after typing pauses, until something is
    /// shown — never after (`MemoryRules.requeriesWhileTyping`).
    private func watchTyping(_ number: Int) {
        guard let host else { return }
        withObservationTracking {
            _ = host.session.promptText
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.typingChanged(number) }
        }
    }

    private func typingChanged(_ number: Int) {
        guard number == sessionNumber, let host, host.session.state == .prompt else { return }
        guard MemoryRules.requeriesWhileTyping(shown: shown, dropped: dropped, hasSelection: hasSelection) else {
            return
        }
        watchTyping(number)
        typingPause?.cancel()
        typingPause = Task { [weak self] in
            do { try await TaskSleep.sleepThrowing(for: .milliseconds(400)) } catch { return }
            guard let self, number == sessionNumber, let host = self.host else { return }
            guard MemoryRules.requeriesWhileTyping(shown: shown, dropped: dropped, hasSelection: hasSelection)
            else { return }
            pick(typed: host.session.promptText)
        }
    }

    /// What a first turn carries (`Coordinator+Request.makeTurnInputs`): the
    /// memories shown, while nothing has been sent; none otherwise.
    func memoriesForFirstTurn() -> [MemoryRef] {
        guard let host, isOn else { return [] }
        return MemoryRules.firstTurnMemories(shown, state: host.session.state)
    }

    /// What of a turn's memories a repeat may send again, read at the press
    /// (`SessionRules.inputsForRegenerate`): memory still on, the folder
    /// ready, and not forgotten since.
    func stillSendable(_ memories: [MemoryRef]) -> [MemoryRef] {
        let ledger = ledger
        return MemoryRules.stillSendable(memories, memoryOn: preferences.isEnabled, folderReady: folder.isReady) {
            ledger.standing(of: $0) == .saved
        }
    }

    /// The `Memory · n` control: its list, in the panel.
    func openList() {
        guard let host, !shown.isEmpty else { return }
        host.session.openMemoriesList(MemoryRules.list(shown))
    }

    /// ⌫ on a memory's row: it does not go, and nothing takes its place.
    func drop(_ rowID: String) {
        guard let host, host.session.state == .prompt,
              let memory = shown.first(where: { $0.id.uuidString == rowID })
        else { return }
        dropped.insert(memory.id)
        shown = MemoryRules.dropping(rowID, from: shown)
        showMemories()
    }

    /// The popover session ended. A write ⏎ started runs to its end: the
    /// key press was the user's say-so.
    func sessionEnded() {
        sessionNumber += 1
        shown = []
        dropped = []
        draftAsked = false
        typingPause?.cancel()
        typingPause = nil
    }

    /// The engine holding the conversation changed, or memory's settings
    /// did: what ⌘S does now.
    func conversationHoldChanged() {
        guard let host else { return }
        host.session.rememberOffer = MemoryRules.offer(
            conversationHeld: host.conversationEngine != nil, recalled: !host.session.canRegenerate,
            memoryOn: preferences.isEnabled, folderReady: folder.isReady
        )
    }

    // MARK: - ⌘S

    /// The conversation the card is about was forgotten
    /// (`Coordinator.sessionConversationForgotten`): the card goes, and a
    /// draft still on its way is stopped. A write ⏎ started runs on.
    func conversationForgotten() {
        guard let host, host.session.memoryCard != nil else { return }
        host.stopMemoryDraft()
        host.session.closeMemoryCard()
        draftAsked = false
    }

    /// ⌘S on an answer: with memory off or the folder not ready, one sentence
    /// and nothing sent; otherwise the card, and a draft from the engine
    /// holding the conversation — a run never recorded (`RunBook`).
    func remember() {
        guard let host, host.session.state == .result, host.session.memoryCard == nil else { return }
        conversationHoldChanged()
        switch host.session.rememberOffer {
        case .none:
            return
        case .unavailable:
            host.session.showMemoryUnavailable(MemoryRules.unavailableSentence(memoryOn: preferences.isEnabled),
                                               folderName: folderName)
        case .draft:
            guard host.session.beginMemoryDraft(folderName: folderName) else { return }
            draftAsked = true
            guard host.beginMemoryDraft() else {
                host.session.refuseMemoryDraft(Copy.Memory.draftFailed)
                return
            }
            log.notice("a memory draft was asked for")
        }
    }

    /// The draft's stream ended with an answer (`Coordinator+Turns`): the
    /// card shows it, or the sentence of its refusal.
    func draftArrived(_ reply: String) {
        guard let host, host.session.memoryCard?.phase == .drafting else { return }
        switch MemoryRules.card(for: reply) {
        case let .success(draft):
            host.session.showMemoryDraft(draft)
        case let .failure(refused):
            log.notice("a memory draft was refused: not in the contract")
            host.session.refuseMemoryDraft(refused.sentence)
        }
    }

    /// The draft's stream failed, was stopped or was cut off.
    func draftFailed() {
        guard let host, host.session.memoryCard?.phase == .drafting else { return }
        host.session.refuseMemoryDraft(Copy.Memory.draftFailed)
    }

    /// "Write it yourself".
    func writeYourself() {
        host?.session.writeMemoryYourself()
    }

    /// Esc on the card: it goes — a draft still on its way is stopped — and a
    /// write already under way runs to its end: ⏎ was the user's say-so,
    /// and the note is then saved (the footer says `esc Close`, not Cancel).
    func dropCard() {
        guard let host, host.session.memoryCard != nil else { return }
        host.stopMemoryDraft()
        cardClosed()
    }

    /// ⏎ on the card: the field's text, validated, written create-only into
    /// `<folder>/Glint` — off the main actor — and recorded in the ledger.
    /// A refusal or a failure keeps the card and says why; nothing is
    /// retried.
    func save(_ text: String) {
        guard let host, let card = host.session.memoryCard, card.phase == .editing else { return }
        guard isOn, let folderURL else {
            host.session.memoryProblem(Copy.Memory.folderNotReady)
            return
        }
        let note: MemoryNote
        switch MemoryCardText.note(text, links: card.links, source: host.appName) {
        case let .success(made): note = made
        case let .failure(problem):
            host.session.memoryProblem(Copy.Memory.problem(problem))
            return
        }
        host.session.memorySaving()
        let cancellation = VaultCancellation()
        writeCancellation = cancellation
        let files = files
        let session = sessionNumber
        writing = Task { [weak self] in
            let result = await Task.detached {
                MemoryStore.write(note, folder: folderURL, files: files, cancellation: cancellation)
            }.value
            self?.writeFinished(result, id: note.id, session: session)
        }
    }

    private func writeFinished(_ result: Result<String, VaultFileError>, id: UUID, session: Int) {
        writing = nil
        writeCancellation = nil
        switch result {
        case .success:
            ledger.recordWritten(id)
            preferences.save(ledger)
            log.notice("a memory was saved")
            if session == sessionNumber, let host, host.session.memoryCard?.phase == .saving {
                host.session.memorySaved()
                cardClosed()
            }
            read()
        case let .failure(error):
            log.error("a memory was not saved: \(String(describing: error), privacy: .public)")
            if session == sessionNumber, let host, host.session.memoryCard?.holdsField == true {
                host.session.memoryProblem(Copy.Memory.writeFailed(error))
            }
        }
    }

    /// The card went: the field's draft is back, and the conversation that
    /// carried a draft is let go here too — the book already reset it in its
    /// engine's lane when a draft that reached the engine ended (`RunBook`),
    /// so the next turn starts afresh rather than continue one with the
    /// draft request in it (PLAN §3.10; the M9 review, finding 2).
    private func cardClosed() {
        guard let host else { return }
        host.session.closeMemoryCard()
        if draftAsked {
            draftAsked = false
            host.conversationSettingsChanged()
        }
        conversationHoldChanged()
        host.refreshDisclosure()
    }

    /// At quit (`Coordinator.shutdown`): a write ⏎ started gets two seconds to
    /// finish — a coordinated write a file provider holds is then cancelled,
    /// and the note is not written.
    func finishWriting() async {
        guard let writing else { return }
        let cancellation = writeCancellation
        let deadline = Task {
            try? await TaskSleep.sleepThrowing(for: .seconds(2))
            cancellation?.cancel()
        }
        await writing.value
        deadline.cancel()
    }

    // MARK: - Settings › Memory

    /// Settings › Memory opened: the folder resolved and read again.
    func paneOpened() {
        pane.isEnabled = preferences.isEnabled
        pane.notice = nil
        resolveFolder { [weak self] in self?.read() }
    }
}

// MARK: - Settings › Memory's actions

extension MemoryWiring: MemoryPaneActions {
    func setMemoryEnabled(_ on: Bool) {
        guard folder != .notChosen else { return }
        preferences.setEnabled(on)
        pane.isEnabled = on
        log.notice("memory turned \(on ? "on" : "off", privacy: .public)")
        conversationHoldChanged()
        read()
    }

    func chooseMemoryFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        panel.message = Copy.Memory.Pane.choosePanelMessage
        panel.prompt = Copy.Memory.Pane.choosePanelPrompt
        // A sheet on Settings, so Settings cannot close under it (decision 358).
        CompanionWindowController.beginSheet(panel) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.chose(url)
        }
    }

    /// A folder from the Open panel: checked, and kept only when it can hold
    /// memories. Choosing one is the user's say-so to turn memory on.
    private func chose(_ url: URL) {
        let files = files
        let bookmarks = bookmarks
        Task { [weak self] in
            let checked = await Task.detached { () -> (MemoryFolderState, Data?) in
                let state = MemoryFolderRules.assess(path: url.path, facts: files.facts(of: url),
                                                     home: FileManager.default.homeDirectoryForCurrentUser,
                                                     support: SupportDirectory.glint)
                return (state, state.isReady ? try? bookmarks.bookmark(url) : nil)
            }.value
            guard let self else { return }
            guard checked.0.isReady, let bookmark = checked.1 else {
                pane.notice = Copy.Memory.Pane.folderState(checked.0) ?? Copy.Memory.folderNotReady
                log.notice("a memory folder was not chosen: \(String(describing: checked.0), privacy: .private)")
                return
            }
            preferences.setFolder(bookmark: bookmark, display: url.path)
            preferences.setEnabled(true)
            pane.isEnabled = true
            pane.notice = nil
            setFolder(checked.0, url: url)
            log.notice("a memory folder was chosen")
            read()
        }
    }

    func revealMemoryFolder() {
        guard let folderURL else { return }
        let notes = folderURL.appendingPathComponent(PosixVaultFileSystem.notesFolderName, isDirectory: true)
        let target = FileManager.default.fileExists(atPath: notes.path) ? notes : folderURL
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }

    func useMemory(_ id: UUID) {
        guard ledger.use(id) else { return }
        preferences.save(ledger)
        log.notice("a memory not saved on this Mac is used")
        read()
    }

    func askToForgetMemory(_ id: UUID) {
        pane.notice = nil
        pane.confirmingForget = id
    }

    func cancelForgetMemory() {
        pane.confirmingForget = nil
    }

    /// Forget: the tombstone first — the note is never used again, whatever
    /// the file system answers — then the unlink, after the note is read
    /// again and found to be the one; never the Trash.
    func confirmForgetMemory(_ id: UUID) {
        pane.confirmingForget = nil
        guard let note = catalog.notes.first(where: { $0.id == id }) else { return }
        ledger.forget(id)
        preferences.save(ledger)
        // Gone from this session's memories too, if it was shown.
        if shown.contains(where: { $0.id == id }) {
            shown.removeAll { $0.id == id }
            dropped.insert(id)
            showMemories()
        }
        guard let folderURL else { return }
        let files = files
        let fileName = note.fileName
        Task { [weak self] in
            let outcome = await Task.detached {
                MemoryStore.forget(id, fileName: fileName, folder: folderURL, files: files,
                                   cancellation: VaultCancellation())
            }.value
            guard let self else { return }
            log.notice("a memory was forgotten: \(String(describing: outcome), privacy: .public)")
            pane.notice = Copy.Memory.Pane.forgetOutcome(outcome)
            read()
        }
    }

    func rereadMemories() {
        resolveFolder { [weak self] in self?.read() }
    }
}
