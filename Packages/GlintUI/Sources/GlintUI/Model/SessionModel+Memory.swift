//  SessionModel+Memory.swift — memory's transitions in the popover (M9 lane
//  M): the card over Result, and the memories list. `Coordinator` [App] calls
//  them through `MemoryWiring`; the rules they follow are `MemoryCard`'s and
//  `MemoryRules`'.

import Foundation
import GlintCore

extension SessionModel {
    // MARK: ⌘S's card

    /// ⌘S was pressed with a conversation held: the card opens over the
    /// answer, saying the draft is on its way. Only on a finished answer,
    /// and only one card at a time. Any list closes; the keyboard stays in
    /// the field.
    @discardableResult
    public func beginMemoryDraft(folderName: String) -> Bool {
        guard state == .result, memoryCard == nil else { return false }
        closeList()
        memoryCard = MemoryCard(phase: .drafting, links: .none, folderName: folderName, setAside: "")
        focus = .field
        return true
    }

    /// The draft arrived and passed: the field holds the card's text — the
    /// title, then the note — and its own draft is set aside until the card
    /// goes.
    public func showMemoryDraft(_ draft: MemoryDraft.Draft) {
        guard var card = memoryCard, card.phase == .drafting else { return }
        card.setAside = promptText
        card.phase = .editing
        card.links = draft.links
        memoryCard = card
        promptText = MemoryCardText.compose(draft)
        fieldHasSelection = false
        focus = .field
    }

    /// The draft did not arrive, or is not one Glint saves: one sentence,
    /// and ⏎ is "Write it yourself". Never Try again.
    public func refuseMemoryDraft(_ sentence: String) {
        guard var card = memoryCard, card.phase == .drafting else { return }
        card.phase = .refused(sentence)
        memoryCard = card
        announce(sentence)
    }

    /// "Write it yourself": the same card, empty, with no links.
    public func writeMemoryYourself() {
        guard var card = memoryCard, case .refused = card.phase else { return }
        card.setAside = promptText
        card.phase = .editing
        card.links = .none
        card.problem = nil
        memoryCard = card
        clearField()
        focus = .field
    }

    /// ⌘S with memory off or its folder not ready: one sentence, nothing
    /// sent.
    @discardableResult
    public func showMemoryUnavailable(_ sentence: String, folderName: String) -> Bool {
        guard state == .result, memoryCard == nil else { return false }
        closeList()
        memoryCard = MemoryCard(phase: .unavailable(sentence), links: .none, folderName: folderName, setAside: "")
        focus = .field
        announce(sentence)
        return true
    }

    /// ⏎ on the card: the write is under way.
    public func memorySaving() {
        guard var card = memoryCard, card.phase == .editing else { return }
        card.phase = .saving
        card.problem = nil
        memoryCard = card
    }

    /// ⏎ found the text could not be written, or the write failed: the card
    /// stays, its text with it, and says why. Nothing is retried.
    public func memoryProblem(_ sentence: String) {
        guard var card = memoryCard, card.holdsField else { return }
        card.phase = .editing
        card.problem = sentence
        memoryCard = card
        announce(sentence)
    }

    /// The note was written: the card goes and VoiceOver hears so.
    public func memorySaved() {
        guard closeMemoryCard() else { return }
        announce(Copy.Memory.savedAnnouncement)
    }

    /// The card goes, however it goes — Esc, a write, a new turn — and the
    /// field's own draft comes back. False with no card.
    @discardableResult
    public func closeMemoryCard() -> Bool {
        guard let card = memoryCard else { return false }
        if card.holdsField { promptText = card.setAside }
        fieldHasSelection = false
        memoryCard = nil
        focus = .field
        return true
    }

    /// The card's lines, top to bottom: what the view draws and what
    /// `PopoverLayout` counts, from one value. Nil with no card.
    public var memoryCardLines: [MemoryCardLine]? {
        guard let card = memoryCard, state == .result else { return nil }
        switch card.phase {
        case .drafting, .refused, .unavailable:
            return [.sentence(card.sentence ?? "")]
        case .editing, .saving:
            var lines: [MemoryCardLine] = [
                .heading(Copy.Memory.cardTitle, detail: Copy.Memory.destination(card.folderName)),
                .detail(Copy.Memory.links(card.links)),
            ]
            if let addresses = Copy.Memory.addresses(MemoryMarkdown.addresses(in: promptText)) {
                lines.append(.warning(addresses))
            }
            lines.append(card.problem.map(MemoryCardLine.warning) ?? .detail(Copy.Memory.firstLineIsTitle))
            return lines
        }
    }

    // MARK: The memories list

    /// The memory icon (M10a; the `Memory · n` control before it) was
    /// activated: the list, drawn in the panel. In Prompt, while the memory
    /// control has notes — memories go with a first turn only — and no
    /// longer waiting on the context line M10a's shell removes.
    public func openMemoriesList(_ list: PanelList) {
        guard memoryControl != nil, state == .prompt, !list.rows.isEmpty else { return }
        openList(list)
    }
}

/// One line of ⌘S's card, as it is drawn and counted.
public enum MemoryCardLine: Sendable, Equatable {
    /// The card's heading and where it saves to.
    case heading(String, detail: String)
    /// A quiet line: the links, the rule about the first line.
    case detail(String)
    /// A line to read before ⏎: an address in the note, or a problem.
    case warning(String)
    /// The one sentence of a card with no text: drafting, refused,
    /// unavailable.
    case sentence(String)
}
