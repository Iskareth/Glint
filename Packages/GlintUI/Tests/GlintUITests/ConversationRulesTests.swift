//  ConversationRulesTests.swift — what a recalled answer may do (M5 lane C).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@Test func recallNeverReplaces() {
    for mode in Mode.allCases {
        #expect(ConversationRules.recallDestination(mode: mode) != .replace, "\(mode)")
        #expect(Destination.allows(ConversationRules.recallDestination(mode: mode), in: mode))
    }
    #expect(ConversationRules.recallDestination(mode: .compose) == .insert)
    #expect(ConversationRules.recallDestination(mode: .ask) == .copy)
}

@Test func onlyAWholeOrStoppedAnswerIsApplied() {
    #expect(ConversationRules.mayApplyRecalled(.complete))
    #expect(ConversationRules.mayApplyRecalled(.stopped))
    #expect(!ConversationRules.mayApplyRecalled(.incomplete(.timedOut)))
    #expect(!ConversationRules.mayApplyRecalled(.incomplete(.processDied)))
}

@Test func theHistoryShowsInComposeAndAskWithNothingSelected() {
    #expect(ConversationRules.showsHistory(mode: .compose, hasSelection: false))
    #expect(ConversationRules.showsHistory(mode: .ask, hasSelection: false))
    #expect(!ConversationRules.showsHistory(mode: .ask, hasSelection: true))
    #expect(!ConversationRules.showsHistory(mode: .edit, hasSelection: true))
    #expect(!ConversationRules.showsHistory(mode: .read, hasSelection: true))
}

/// The ledger [Core] cannot ask `SessionRules` [UI] which turns were
/// refused, so it names the kind itself; this keeps the two in step.
@Test func theLedgerRefusesWhatThePopoverDiscards() {
    let kinds: [EngineError.Kind] = [
        .notInstalled, .notSignedIn, .noPlanAccess, .shellUnavailable, .rateLimit, .overloaded, .billing,
        .authFailed, .invariantFailed, .processDied, .protocolDrift, .cliChanged, .toolInAnswer, .managed, .busy,
        .imagesUnsupported, .emptyResult, .timedOut,
    ]
    for kind in kinds {
        let turn = ConversationTurn(kind: .first, time: Date(), engine: "claude", model: "", app: "Mail", mode: .ask,
                                    selection: "", asked: "q", answer: "some text", outcome: .incomplete(kind))
        #expect(ConversationLedger.records(turn) == !SessionRules.discardsStreamedText(kind), "\(kind)")
    }
}

// MARK: - The open session's part (ConversationSession)

private let t0 = Date(timeIntervalSince1970: 1_791_000_000)

private func conversation(_ id: UUID, title: String = "Reply to Sam", pinned: Bool = false,
                          turns: Int = 1) -> Conversation
{
    let turn = ConversationTurn(kind: .first, time: t0, engine: "claude", model: "", app: "Mail", mode: .ask,
                                selection: "", asked: "Shorter", answer: "Thanks, Sam.", outcome: .complete)
    return Conversation(id: id, title: title, createdAt: t0, updatedAt: t0, isPinned: pinned,
                        turns: Array(repeating: turn, count: turns))
}

/// A session's first turn goes to the conversation it continues, or to a
/// new one; every later turn to the same one.
@Test func turnsGoToTheConversationBeingContinued() {
    let recalled = UUID(), fresh = UUID(), another = UUID()
    var fromHistory = ConversationSession()
    fromHistory.continueWith(recalled)
    let first = fromHistory.turnStarted(fresh: fresh)
    let second = fromHistory.turnStarted(fresh: another)
    #expect(first == recalled)
    #expect(second == recalled)

    var new = ConversationSession()
    let opening = new.turnStarted(fresh: fresh)
    let followUp = new.turnStarted(fresh: another)
    #expect(opening == fresh)
    #expect(followUp == fresh, "a follow-up stays in it")
    #expect(new.hasSent)
}

/// Replay goes with the first turn only: once an engine holds the session's
/// conversation, it carries the earlier turns, and sending them again would
/// send them twice.
@Test func replayGoesOnlyWhileNoEngineHoldsTheConversation() {
    let recalled = UUID()
    var session = ConversationSession()
    #expect(session.replayed(engineHoldsConversation: false) == nil, "nothing is being continued")
    session.continueWith(recalled)
    #expect(session.replayed(engineHoldsConversation: false) == recalled)
    #expect(session.replayed(engineHoldsConversation: true) == nil)
    session.continueWith(nil)
    #expect(session.replayed(engineHoldsConversation: false) == nil, "New conversation picked")
}

/// The 2026-10-08 review, finding 3: Forget (or unpin) on the conversation
/// the popover is in left the engine holding the forgotten turns, and the
/// next send went to it as a follow-up. The session says when its engine's
/// conversation must end; one only continued, never sent to, held nothing.
@Test func forgettingTheConversationASessionIsInEndsItsEngineConversation() {
    let other = UUID(), recalled = UUID()
    var sent = ConversationSession()
    let current = sent.turnStarted(fresh: UUID())
    let forgotOther = sent.forgot([other])
    #expect(!forgotOther)
    let forgotCurrent = sent.forgot([current])
    #expect(forgotCurrent)
    #expect(sent.pinTarget == nil)
    let next = sent.turnStarted(fresh: UUID())
    #expect(next != current, "its next turn starts a new conversation (DESIGN decision 99)")

    var continued = ConversationSession()
    continued.continueWith(recalled)
    let forgotContinued = continued.forgot([recalled])
    #expect(!forgotContinued, "no engine was sent it")
    #expect(continued.replayed(engineHoldsConversation: false) == nil, "nor will one be")
}

/// The control names what activating it does (DESIGN decisions 64, 71; the
/// review's finding 6): in Prompt, what the next turn continues, opening the
/// picker; on a recalled answer and after a send, `Pin` or `Pinned`, which
/// pins or asks to unpin.
@Test func theControlNamesWhatItDoes() {
    typealias Words = Copy.Conversations
    let pinnedID = UUID(), recentID = UUID()
    let known = [pinnedID: conversation(pinnedID, pinned: true), recentID: conversation(recentID)]
    let lookup: (UUID) -> Conversation? = { known[$0] }

    let idle = ConversationSession()
    #expect(idle.control(in: .prompt, conversation: lookup, pinnedExist: false) == nil)
    #expect(idle.control(in: .prompt, conversation: lookup, pinnedExist: true)
        == ConversationControlState(title: Words.newConversation, kind: .picker,
                                    accessibilityLabel: Words.newConversationLabel))

    var picked = ConversationSession()
    picked.continueWith(pinnedID)
    #expect(picked.control(in: .prompt, conversation: lookup, pinnedExist: true)
        == ConversationControlState(
            title: Words.continues(title: "Reply to Sam", plan: known[pinnedID]?.earlierTurns()),
            kind: .picker, accessibilityLabel: Words.continuesLabel(title: "Reply to Sam")
        ))

    // A recalled answer, in Result: the toggle, titled as what it does.
    #expect(picked.control(in: .result, conversation: lookup, pinnedExist: true)
        == ConversationControlState(title: Words.pinned, kind: .pin(isPinned: true),
                                    accessibilityLabel: Words.pinnedLabel))
    var recalled = ConversationSession()
    recalled.continueWith(recentID)
    #expect(recalled.control(in: .result, conversation: lookup, pinnedExist: true)
        == ConversationControlState(title: Words.pin, kind: .pin(isPinned: false), accessibilityLabel: Words.pinLabel))

    // After a send, in any state.
    var sent = ConversationSession()
    sent.continueWith(recentID)
    _ = sent.turnStarted(fresh: UUID())
    for state in [PopoverState.streaming, .result, .error] {
        #expect(sent.control(in: state, conversation: lookup, pinnedExist: true)?.kind == .pin(isPinned: false))
    }
    // A conversation forgotten from under it: no control until the next turn.
    _ = sent.forgot([recentID])
    #expect(sent.control(in: .result, conversation: lookup, pinnedExist: true) == nil)
}

/// Unpinning is Forget, which stops the answer running and asks first in the
/// panel. Mid-turn that question was a second list open over the turn: its
/// ⏎ forgot the conversation and stopped the turn under a footer that named
/// no ⏎, and it outlived the turn with focus in the field (the M5 review,
/// finding 7). So the unpin waits for the turn's end — the control is drawn
/// disabled meanwhile — and only What's sent can open while a turn streams.
/// Pinning stops nothing and asks nothing, and the picker exists only in
/// Prompt. Mutation: allow the unpin in every state.
@MainActor
@Test func theUnpinWaitsForTheTurnsEnd() {
    let unpin = ConversationControlState.Kind.pin(isPinned: true)
    #expect(!ConversationRules.mayActivate(unpin, in: .streaming))
    for state in [PopoverState.result, .error] {
        #expect(ConversationRules.mayActivate(unpin, in: state), "\(state)")
    }
    #expect(ConversationRules.mayActivate(.pin(isPinned: false), in: .streaming))
    #expect(ConversationRules.mayActivate(.picker, in: .prompt))

    // What the popover draws follows the same rule, from the state it is in.
    let model = PopoverFixtures.model(for: .streaming)
    model.conversationControl = ConversationControlState(title: "Pinned", kind: unpin, accessibilityLabel: "x")
    #expect(!model.conversationControlIsEnabled)
    model.finishTurn()
    #expect(model.conversationControlIsEnabled)
}

/// The engine holding the session's conversation follows the turn through
/// the book: a first turn's request lets go of the old one, and only its
/// hand-over gives the new one to its engine. It was taken at the request —
/// so a continued conversation's first turn that waited behind a background
/// answer and ended by Esc before its hand-over left App believing Claude
/// held a conversation it was never sent: the retyped question went without
/// the earlier turns and was recorded into the continued conversation as if
/// answered from them (the M5 review, finding 6; OWNER-CHECKS item 95's
/// setup). Mutation: hold the conversation from the request.
@Test func aFirstTurnThatNeverReachedItsEngineLeavesTheReplayOffered() {
    var book = RunBook()
    // An answer finishing in the background on Claude…
    _ = book.handle(.requested(RunID(1), engine: .claude, conversation: UUID()))
    _ = book.handle(.handedOver(RunID(1)))
    _ = book.handle(.closed(.resignKey))
    // …and a new popover continuing X.
    _ = book.handle(.opening)
    let continued = UUID()
    var session = ConversationSession()
    session.continueWith(continued)
    var held: EngineID? // App's `conversationEngine`, nil as a popover opens
    #expect(session.replayed(engineHoldsConversation: held != nil) == continued)

    // The first turn is asked for: it waits for the background answer…
    let conversation = session.turnStarted(fresh: UUID())
    held = SessionRules.conversationHolder(held, after: .requested(.claude, continuesConversation: false))
    #expect(book.handle(.requested(RunID(2), engine: .claude, conversation: conversation)) == [.showWaiting(RunID(2))])
    // …and Esc ends it before its hand-over.
    #expect(book.handle(.stopRequested(RunID(2))) == [.endQueued(RunID(2))])
    #expect(book.attachedEngine == nil, "the book holds a conversation it never handed over")

    // No engine was given X, and App agrees with the book: the next first
    // turn replays it again.
    #expect(held == nil, "App holds \(String(describing: held)) for a turn never handed over")
    #expect(session.replayed(engineHoldsConversation: held != nil) == continued)
}

/// …and once a first turn is handed over, its engine holds the conversation,
/// so the next turn typed below the answer is a follow-up that replays
/// nothing. A follow-up's steps change nothing; a run no longer on screen
/// gives the open session nothing; a first turn's request lets go of the
/// conversation it replaces. Mutation: never take the hold at the hand-over.
@Test func aHandedOverFirstTurnHoldsTheConversation() {
    typealias Hold = SessionRules.ConversationHoldEvent
    #expect(SessionRules.conversationHolder(nil, after: Hold.handedOver(.claude, continuesConversation: false,
                                                                         onScreen: true)) == .claude)
    #expect(SessionRules.conversationHolder(.chatgpt, after: Hold.handedOver(.chatgpt, continuesConversation: true,
                                                                             onScreen: true)) == .chatgpt)
    #expect(SessionRules.conversationHolder(nil, after: Hold.handedOver(.claude, continuesConversation: false,
                                                                         onScreen: false)) == nil)
    #expect(SessionRules.conversationHolder(.chatgpt, after: Hold.requested(.chatgpt,
                                                                            continuesConversation: true)) == .chatgpt)
    #expect(SessionRules.conversationHolder(.chatgpt, after: Hold.requested(.claude,
                                                                            continuesConversation: false)) == nil)

    var session = ConversationSession()
    let continued = UUID()
    session.continueWith(continued)
    _ = session.turnStarted(fresh: UUID())
    var held = SessionRules.conversationHolder(nil, after: .requested(.claude, continuesConversation: false))
    held = SessionRules.conversationHolder(held, after: .handedOver(.claude, continuesConversation: false,
                                                                    onScreen: true))
    #expect(session.replayed(engineHoldsConversation: held != nil) == nil, "a follow-up would replay it twice")
}
