//  ConversationRules.swift — what a recalled answer may do (M5 lane C).
//
//  A recalled answer opens in Result (DESIGN decision 65): ⏎ applies it
//  through this invocation's mode, and never by Replace — the history is
//  shown only with nothing selected, so there is no selection to replace,
//  and an answer written for another selection must not take the place of
//  this one's. One that did not finish can be read and copied, never
//  written into a document as if it were whole.

import Foundation
import GlintCore

public enum ConversationRules {
    /// Where ⏎ sends a recalled answer: Compose inserts it at the caret;
    /// everything else copies. **Never `.replace`.**
    public static func recallDestination(mode: Mode) -> Destination {
        switch mode {
        case .compose: .insert
        case .read, .edit, .ask: .copy
        }
    }

    /// Whether a recalled answer may be written into a document: one that
    /// finished, or that the user stopped. Not one cut off by an error, a
    /// timeout or sleep.
    public static func mayApplyRecalled(_ outcome: TurnOutcome) -> Bool {
        switch outcome {
        case .complete, .stopped: true
        case .incomplete: false
        }
    }

    /// The history is shown in Compose and Ask with nothing selected
    /// (DESIGN decision 74).
    public static func showsHistory(mode: Mode, hasSelection: Bool) -> Bool {
        !hasSelection && (mode == .compose || mode == .ask)
    }

    /// Whether activating the conversation control does anything in
    /// `state` (DESIGN decision 71). Not the unpin while a turn streams:
    /// unpinning is Forget, which stops the running answer and asks first
    /// in the panel, and mid-turn that question was a second list over the
    /// turn — its ⏎ forgetting under a footer that named no ⏎ — that
    /// outlived the turn with focus in the field (the M5 review, finding 7).
    /// It waits for the turn's end, the control drawn disabled until then;
    /// What's sent is the one list a streaming turn can open. Pinning stops
    /// nothing and asks nothing; the picker is Prompt's alone.
    public static func mayActivate(_ control: ConversationControlState.Kind, in state: PopoverState) -> Bool {
        switch control {
        case .pin(isPinned: true): state != .streaming
        case .pin(isPinned: false), .picker: true
        }
    }
}

/// The open popover session's part of the conversations: the one it
/// continues, the one its turns go to, and whether it has sent. Every rule
/// `ConversationBook` [App] used to hold inline is here, so it is tested
/// (CLAUDE.md pattern 2); App keeps one per session and applies what it
/// answers.
public struct ConversationSession: Sendable, Equatable {
    /// A conversation opened from the history or picked in the picker, to
    /// continue: its turns are replayed with the next first turn.
    public private(set) var continuing: UUID?
    /// The conversation this session's turns go to, from its first turn on.
    public private(set) var current: UUID?
    /// A turn of this session has been asked for.
    public private(set) var hasSent = false

    public init() {}

    /// A conversation chosen to continue — opened from the history or
    /// picked; `nil` is `New conversation`.
    public mutating func continueWith(_ id: UUID?) {
        continuing = id
    }

    /// A turn of this session is about to be asked for: the conversation it
    /// goes to — the one its turns already go to, the one being continued,
    /// or `fresh`.
    public mutating func turnStarted(fresh: UUID) -> UUID {
        let id = current ?? continuing ?? fresh
        current = id
        hasSent = true
        return id
    }

    /// The conversation the next first turn replays: the one being
    /// continued, while no engine holds this session's conversation. After
    /// the first send the engine's own conversation carries it, and a
    /// follow-up that replayed it would send it twice.
    public func replayed(engineHoldsConversation: Bool) -> UUID? {
        engineHoldsConversation ? nil : continuing
    }

    /// The conversation the pin toggle acts on.
    public var pinTarget: UUID? { current ?? continuing }

    /// `ids` were forgotten — Forget, unpin, `Forget recent answers`.
    /// Answers whether this session's turns had gone to one of them: then the
    /// engine's conversation holds forgotten turns and must end, so the next
    /// turn starts over as a first turn in a new conversation (DESIGN
    /// decision 99), never a follow-up that could answer from them. One
    /// only being continued was never sent to an engine.
    public mutating func forgot(_ ids: Set<UUID>) -> Bool {
        if let id = continuing, ids.contains(id) { continuing = nil }
        guard let id = current, ids.contains(id) else { return false }
        current = nil
        return true
    }

    /// The one control in the line (DESIGN decisions 64, 71), titled as
    /// what activating it does: in Prompt, what the next turn continues —
    /// `Continues '…'`, saying what replay leaves out — or, with pinned
    /// conversations, `New conversation`, each opening the picker; on a
    /// recalled answer and after a send, the pin toggle, `Pin` or `Pinned`.
    /// What a recalled answer's follow-up replays is said by What's sent.
    public func control(in state: PopoverState, conversation lookup: (UUID) -> Conversation?,
                        pinnedExist: Bool) -> ConversationControlState?
    {
        typealias Words = Copy.Conversations
        if hasSent {
            guard let id = current, let conversation = lookup(id) else { return nil }
            return Self.pinToggle(isPinned: conversation.isPinned)
        }
        if let id = continuing, let conversation = lookup(id) {
            guard state == .prompt else { return Self.pinToggle(isPinned: conversation.isPinned) }
            return ConversationControlState(
                title: Words.continues(title: conversation.title, plan: conversation.earlierTurns()),
                kind: .picker,
                accessibilityLabel: Words.continuesLabel(title: conversation.title)
            )
        }
        guard state == .prompt, pinnedExist else { return nil }
        return ConversationControlState(title: Words.newConversation, kind: .picker,
                                        accessibilityLabel: Words.newConversationLabel)
    }

    private static func pinToggle(isPinned: Bool) -> ConversationControlState {
        typealias Words = Copy.Conversations
        return isPinned
            ? ConversationControlState(title: Words.pinned, kind: .pin(isPinned: true),
                                       accessibilityLabel: Words.pinnedLabel)
            : ConversationControlState(title: Words.pin, kind: .pin(isPinned: false),
                                       accessibilityLabel: Words.pinLabel)
    }
}
