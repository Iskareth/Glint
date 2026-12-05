//  MemoryCard.swift — ⌘S's card, a sub-state on top of Result (M9 lane M;
//  DESIGN decisions 218–221; THREAT-MODEL T36).
//
//  ⌘S on an answer asks the engine for a draft — a run of its own kind that
//  is never recorded (`RunBook`) — and shows this card between the answer
//  and the field. The answer stays on screen, and stays what ⏎ applies once
//  the card is gone. While the card is up it **owns the keyboard**
//  (`KeyMap.memoryCardAction`): Tab goes nowhere, ⌘⏎ and ⌘R do nothing, Esc
//  drops the card first.
//
//  **The card's text is the follow-up field's.** When the draft arrives, the
//  field's draft is set aside and the field holds the card — the title on the
//  first line, the note below — so the user edits both with everything the
//  field already does (⇧⏎, the IME, Undo, the three-line growth), and ⏎
//  writes exactly what the field holds (`MemoryCardText` [Core]). When the
//  card goes, however it goes, the set-aside draft comes back.
//
//  **Nothing is written without ⏎ on the card** in `editing`. A draft the
//  model could not make (`refused`) offers "Write it yourself" — the same card,
//  empty — and never Try again. With memory off or the folder not ready,
//  ⌘S shows one sentence (`unavailable`) and asks for nothing.

import Foundation
import GlintCore

/// What ⌘S may do on the answer on screen (`SessionModel.rememberOffer`).
public enum RememberOffer: Sendable, Equatable {
    /// Not claimed: no conversation is held to draft from — a recalled
    /// answer, or one whose conversation is gone.
    case none
    /// Ask the engine holding the conversation for a draft.
    case draft
    /// Claimed, and answered with one sentence: memory is off or its folder
    /// is not ready. Nothing is sent.
    case unavailable
}

public struct MemoryCard: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        /// The draft is on its way; Esc stops it.
        case drafting
        /// The field holds the card's text; ⏎ writes it.
        case editing
        /// ⏎ was pressed and the note is being written.
        case saving
        /// The model's draft is not one Glint saves: one sentence, and
        /// ⏎ is "Write it yourself".
        case refused(String)
        /// Memory is off, or its folder not ready: one sentence; Esc closes.
        case unavailable(String)
    }

    public var phase: Phase
    /// The links the note will be written with: the draft's, already
    /// through `MemoryName.links`; none for "Write it yourself".
    public var links: MemoryLinks
    /// The folder's name, for `Saves to …/Glint`.
    public var folderName: String
    /// What ⏎ last found wrong with the text, or why the write failed. The
    /// card stays, its text with it; nothing is retried.
    public var problem: String?
    /// The field's own draft, set aside while the card holds the field.
    var setAside: String

    init(phase: Phase, links: MemoryLinks, folderName: String, setAside: String) {
        self.phase = phase
        self.links = links
        self.folderName = folderName
        self.setAside = setAside
        problem = nil
    }

    /// Whether the field holds the card's text: in `editing` and `saving`.
    public var holdsField: Bool {
        switch phase {
        case .editing, .saving: true
        case .drafting, .refused, .unavailable: false
        }
    }

    /// The card's one sentence, in the phases that have one.
    public var sentence: String? {
        switch phase {
        case .drafting: Copy.Memory.drafting
        case let .refused(sentence), let .unavailable(sentence): sentence
        case .editing, .saving: problem
        }
    }
}
