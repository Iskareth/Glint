//  ActConversationModel.swift — an act conversation as the popover holds it
//  (the owner's block of 2026-11-12; the build spec §6 and §9; DESIGN
//  decisions 260–263).
//
//  A value. App maps each of the act session's events onto one of its rules
//  (GlintUI cannot see GlintEngines), and `SessionModel` keeps it; the view
//  draws it and nothing else. What it holds, for the user message on screen:
//
//    · the PHASE — connecting, working, idle, ended — which the keys and the
//      footer read;
//    · the STEPS — every call of this message: a lookup under way or done, a
//      write that ran, went unread, came back an error — an unread one with
//      every word it sent — was not sent, or may have happened;
//    · the CARDS — each call held for the user, first in first out: the head is
//      on screen, the rest wait ("1 more waiting"). A card leaves the queue at
//      its call's end and becomes a step; one a change replaced is kept,
//      dimmed, until the next card comes;
//    · the ACTIVITY — the one live line while Claude works, "Connecting to
//      Linear…", "Listing teams in Linear…";
//    · a TURN NOTE — Claude stopped after its steps, or the turn ended in an
//      error — and the END, once the conversation is over.
//
//  **"May have happened" outranks everything.** A step that may have happened
//  never becomes anything else; an end that may have happened is never replaced;
//  and at any end every call still out — a card being sent, a write that went
//  unread, under that end every held card too — becomes "may have happened",
//  never "not sent". Nothing here ever says a call was not sent once it was
//  allowed.

import Foundation
import GlintCore

public struct ActConversationModel: Sendable, Equatable {
    /// How the conversation ended, in Glint's words.
    public enum End: Sendable, Equatable {
        /// Closed with nothing out: Esc, the popover's close, the process's end
        /// while idle.
        case closed
        /// Idle past its timeout, closed quietly.
        case idle
        /// A refusal: the sentence, which says nothing was sent.
        case refused(String)
        /// "This may have happened — check Linear." and why.
        case mayHaveHappened(String)
        /// The engine read from a connected app on its own, and the act ended
        /// (acting with ChatGPT's I5; sentence 10): two lines when a call was
        /// out, "may have happened" first, then `sentence`.
        case resourceRead(String, mayHaveHappened: String?)

        var mayHaveHappened: Bool {
            switch self {
            case .mayHaveHappened: true
            case let .resourceRead(_, mayHaveHappened): mayHaveHappened != nil
            case .closed, .idle, .refused: false
            }
        }
    }

    public private(set) var phase: ActConversationPhase = .connecting
    /// The connections the words named, as the user says them: `Linear`.
    public let connections: [String]
    /// The engine the conversation acts with: what its live line names.
    public let engine: EngineID
    /// This message's calls, in the order they began or ended.
    public private(set) var steps: [ActStep] = []
    /// The held calls, first in first out; the head is on screen.
    public private(set) var cards: [ActCardModel] = []
    /// The card a typed change replaced, dimmed until the next one comes.
    public private(set) var superseded: ActCardModel?
    /// The live line while Claude works.
    public private(set) var activity: String?
    /// How the last turn ended, when it was not simply an answer.
    public private(set) var turnNote: String?
    public private(set) var end: End?
    /// The end's row offers "Tell Glint's maker" (lane W, AL-5): a breaker,
    /// or an act stopped because the CLI changed. Set by App from
    /// `EnginePause.offersReport` [Core], only with the end.
    public private(set) var offersReport = false
    /// Writes that went unread for this user message (`ActAlways`).
    public private(set) var unreadThisTurn = 0
    /// A held call of this message was turned down — a change typed, the
    /// card's Cancel, or the card left past its timeout (`ActAlways`): a
    /// selection that steered Claude into one call the user did not let
    /// through steers the next too, so nothing more goes unread until the
    /// user's next message (the act review's AC-DECLINE).
    public private(set) var turnedDownThisTurn = false
    /// The folded lookups are open.
    public var trailOpen = false
    /// The decided cards whose folds are open, by `tool_use_id` (M10a).
    public private(set) var openFolds: Set<String> = []
    /// When the head card has been on screen (M10a; `ActCardSighting`): what
    /// a commit key must come after, with the queue's own stamp.
    public private(set) var sighting = ActCardSighting()

    public init(connections: [String], engine: EngineID = .claude) {
        self.connections = connections
        self.engine = engine
        activity = Copy.Act.Conversation.connecting(connections)
    }

    // MARK: - What is on screen

    /// The card on screen.
    public var head: ActCardModel? { cards.first }

    /// How many more held calls wait behind it.
    public var waiting: Int { max(0, cards.count - 1) }

    /// The live line is drawn: while connecting or working, with no card up.
    public var showsActivity: Bool {
        guard activity != nil, cards.isEmpty else { return false }
        return phase == .connecting || phase == .working
    }

    /// The lookups folded into one line: those that ran, with nothing to show
    /// on a row of their own.
    public var folded: [ActStep] {
        steps.filter { $0.outcome == .lookedUp && $0.addresses.isEmpty }
    }

    /// Every other step, each on a row: a lookup that carried an address —
    /// never folded away, since a lookup is where a selection could carry data
    /// out — and every write.
    public var rows: [ActStep] {
        steps.filter { step in
            switch step.outcome {
            case .looking: false
            case .lookedUp: !step.addresses.isEmpty
            default: true
            }
        }
    }

    /// The connection the trail names: the one folded lookups ran in, or the
    /// first named when they ran in several.
    public var trailConnection: String {
        let names = Set(folded.map(\.connection))
        return names.count == 1 ? names.first ?? "" : connections.joined(separator: " and ")
    }

    // MARK: - The rules App runs, one per event

    /// The pre-flight passed and the first message went: Claude is working.
    public mutating func connected() {
        guard phase == .connecting else { return }
        phase = .working
        activity = Copy.Act.Conversation.working(engine)
    }

    /// A read the rules let run began. A call held as a card is the card's.
    public mutating func looking(_ step: ActStep) {
        guard phase != .ended, !cards.contains(where: { $0.toolUseID == step.id }) else { return }
        if phase == .connecting { phase = .working }
        var step = step
        step.outcome = .looking
        steps.removeAll { $0.id == step.id }
        steps.append(step)
        activity = Copy.Act.Conversation.looking(toolPart: step.toolPart, connection: step.connection)
    }

    /// A call is held for the user: its card joins the queue, and is the
    /// call's one entry from here on — a read in Glint's allow list that
    /// someone else's rule asked about came first as a lookup, which goes
    /// (the review's F2), so its end leaves the queue like any other card's.
    public mutating func enqueue(_ card: ActCardModel) {
        guard phase != .ended, !cards.contains(where: { $0.id == card.id }) else { return }
        if phase == .connecting { phase = .working }
        superseded = nil
        steps.removeAll { $0.id == card.toolUseID && $0.outcome == .looking }
        cards.append(card)
    }

    /// The card on screen, as the user edits it: the head is replaced by a card
    /// of the same request, never by another.
    public mutating func replaceHead(_ card: ActCardModel) {
        guard let head, head.id == card.id else { return }
        cards[0] = card
    }

    /// The allow for card `id` was written (⌘⏎ or Always allow): it is being
    /// sent, and stays on screen until its call ends.
    public mutating func committed(id: String) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[index].apply(.committed(auto: false))
    }

    /// A held call went unread (`ActAlways`): its step, with every word sent,
    /// from the moment the allow was written.
    public mutating func sendingUnread(_ step: ActStep, words: [String]) {
        guard phase != .ended else { return }
        var step = step
        step.outcome = .sendingUnread(words: words)
        steps.removeAll { $0.id == step.id }
        steps.append(step)
        unreadThisTurn += 1
        activity = Copy.Act.Conversation.sendingUnread(step.connection)
    }

    /// Call `id` (its `tool_use_id`) ended. A card leaves the queue and becomes
    /// a step — its card is asked first, so no step of the call's keeps it
    /// waiting (F2); one a change replaced is kept, dimmed. "May have
    /// happened" stands whatever comes after it, and an unread call's words
    /// stay with its answer.
    public mutating func callEnded(id: String, _ outcome: ActStep.Outcome) {
        if Self.turnsDown(outcome) { turnedDownThisTurn = true }
        if let index = cards.firstIndex(where: { $0.toolUseID == id }) {
            let card = cards.remove(at: index)
            steps.removeAll { $0.id == id && $0.outcome == .looking }
            var kept = outcome
            // An allowed call's end is never "not sent".
            if case .notSent = outcome, card.status == .sending { kept = .mayHaveHappened }
            steps.append(ActStep(id: id, connection: card.vendor, toolPart: card.toolPart, outcome: kept, card: card))
            if kept == .notSent(.changed) {
                var dimmed = card
                dimmed.isSuperseded = true
                superseded = dimmed
            }
        } else if let index = steps.firstIndex(where: { $0.id == id }) {
            switch (steps[index].outcome, outcome) {
            case (.mayHaveHappened, _):
                return
            case let (.sendingUnread(words), .sent(reply, tooLong)), let (.sendingUnread(words), .sentUnread(reply, tooLong, _)):
                steps[index].outcome = .sentUnread(reply: reply, tooLongToShow: tooLong, words: words)
            case let (.sendingUnread(words), .vendorError(reply)), let (.sendingUnread(words), .vendorErrorUnread(reply, _)):
                // An error does not say nothing was written: the words stay.
                steps[index].outcome = .vendorErrorUnread(reply: reply, words: words)
            default:
                steps[index].outcome = outcome
            }
        } else {
            steps.append(ActStep(id: id, connection: connections.first ?? "", toolPart: "", outcome: outcome))
        }
        guard phase == .working else { return }
        activity = outcome == .notSent(.changed) ? Copy.Act.Conversation.revising : Copy.Act.Conversation.working(engine)
    }

    /// The ends by which the user turned a held call down: a typed change,
    /// Cancel, or the card's timeout. A withdrawal is the CLI's, and a
    /// refusal at Glint's gate never reached a card.
    static func turnsDown(_ outcome: ActStep.Outcome) -> Bool {
        switch outcome {
        case .notSent(.changed), .notSent(.declined), .notSent(.expired): true
        default: false
        }
    }

    /// The CLI withdrew held request `requestID`: its card goes, nothing sent —
    /// unless its allow was already out, when it may have happened.
    public mutating func holdWithdrawn(requestID: String) {
        guard let card = cards.first(where: { $0.id == requestID }) else { return }
        callEnded(id: card.toolUseID, card.status == .sending ? .mayHaveHappened : .notSent(.withdrawn))
    }

    /// The turn ended; the conversation is idle and takes a reply. `note`
    /// says how, when it was not simply an answer.
    public mutating func turnEnded(note: String?) {
        guard phase != .ended else { return }
        phase = .idle
        activity = nil
        turnNote = note
        superseded = nil
        for index in steps.indices where steps[index].outcome == .looking {
            steps[index].outcome = .lookedUp
        }
    }

    /// The user's reply went: a new message, its steps its own.
    public mutating func followUp() {
        guard phase == .idle else { return }
        phase = .working
        activity = Copy.Act.Conversation.working(engine)
        steps = []
        turnNote = nil
        superseded = nil
        unreadThisTurn = 0
        turnedDownThisTurn = false
        trailOpen = false
        openFolds = []
    }

    // MARK: - Card B (M10a)

    /// The head card's view saw it come on screen, or leave it, at `now`
    /// (`ActCardSightingAnchor`). Only the head is drawn, so only the head is
    /// seen; another card's report of coming on screen is dropped. Returns
    /// whether anything changed.
    @discardableResult
    public mutating func sawCard(_ id: String, onScreen: Bool, at now: ContinuousClock.Instant) -> Bool {
        guard !onScreen || head?.id == id else { return false }
        return sighting.record(card: id, onScreen: onScreen, at: now)
    }

    /// A decided card's fold, opened or closed: a step's by its call, or the
    /// head's while it is being sent.
    public mutating func toggleFold(_ id: String) {
        if openFolds.contains(id) { openFolds.remove(id) } else { openFolds.insert(id) }
        for index in cards.indices where cards[index].toolUseID == id {
            cards[index].foldOpen = openFolds.contains(id)
        }
    }

    /// The conversation is over. Every call still out says how it stands: a
    /// card being sent, or a write that went unread, may have happened; under
    /// an end that may have happened, so may every card held; otherwise a held
    /// card was not sent. An end that may have happened is never replaced.
    public mutating func ended(_ word: End, offersReport report: Bool = false) {
        if let end, end.mayHaveHappened { return }
        // The link goes with a stop's row, never with a plain close.
        offersReport = report && word != .closed && word != .idle
        if end != nil, word.mayHaveHappened {
            // Glint's own close came first, and the session's last word says
            // more: what that close called not sent may have happened.
            for index in steps.indices
                where steps[index].outcome == .notSent(.refused(Copy.Act.Conversation.endedBeforeAnswer))
            {
                steps[index].outcome = .mayHaveHappened
            }
        }
        end = word
        phase = .ended
        activity = nil
        superseded = nil
        for card in cards {
            let outcome: ActStep.Outcome = word.mayHaveHappened || card.status == .sending
                ? .mayHaveHappened : .notSent(.refused(Copy.Act.Conversation.endedBeforeAnswer))
            steps.append(ActStep(id: card.toolUseID, connection: card.vendor, toolPart: card.toolPart,
                                 outcome: outcome, card: card))
        }
        cards = []
        for index in steps.indices {
            switch steps[index].outcome {
            case .sendingUnread: steps[index].outcome = .mayHaveHappened
            case .looking: steps[index].outcome = .lookedUp
            default: break
            }
        }
    }
}

// MARK: - As the popover draws it

/// One line of an act conversation below Claude's words, as it is drawn and
/// counted: the view frames each at the height `PopoverLayout.actStepLineHeight`
/// gives it, so the arithmetic that places the panel counts what is drawn.
/// Every word an unread call sent is drawn whole; a vendor's reply is inert and
/// cut at four lines.
public enum ActStepLine: Sendable, Equatable {
    /// A call that ran: ✓.
    case done(String)
    /// An unread call under way.
    case working(String)
    /// A call that was not sent: —.
    case notSent(String)
    /// It may have happened, or came back an error: ⚠.
    case alert(String)
    /// A quiet sentence: how a turn ended, what waits.
    case info(String)
    /// Under a step: a word it sent, or an address it carried, whole.
    case word(String)
    /// Under a step: the vendor's reply, inert, at most four lines.
    case reply(String)
    /// A decided card's one line (M10a, card B; `ActFold`): what ran, or that
    /// it was not sent, or that it may have happened — opening to what the
    /// card held.
    case fold(ActFold)
    /// Under a stop's alert, the one link it may offer (lane W, AL-5): "Tell
    /// Glint's maker". ⏎, ␣ or a click opens a prefilled issue in the
    /// browser; nothing is sent unless the user submits it.
    case report(String)
}

extension ActConversationModel {
    /// The most lines of a vendor's reply a step shows (spec §6).
    public static let replyMaxLines = 4

    /// The folded lookups' line, and — open — one line for each.
    public var trailLines: [String] {
        guard !folded.isEmpty else { return [] }
        let head = Copy.Act.Conversation.trail(connection: trailConnection, count: folded.count)
        guard trailOpen else { return [head] }
        return [head] + folded.map { Copy.Act.Conversation.lookedUp(toolPart: $0.toolPart, connection: $0.connection) }
    }

    /// Every step on a row of its own, in order, with what it carried. A step
    /// that had a card is its fold (M10a): one line, and — open — the vendor's
    /// reply under it.
    public var stepLines: [ActStepLine] {
        rows.flatMap { Self.lines(of: $0, open: openFolds.contains($0.id)) }
    }

    /// `step`'s lines: a carded step folded into one line, which carries the
    /// sentence a row would have said; the rest — the vendor's reply — only
    /// while it is open. A step with no card is drawn as before.
    static func lines(of step: ActStep, open: Bool) -> [ActStepLine] {
        let lines = lines(of: step)
        guard let card = step.card, let first = lines.first else { return lines }
        let fold = ActFold(id: step.id, badge: ActBadge.letters(for: step.connection), text: first.text,
                           kind: ActFold.kind(step.outcome), isOpen: open, details: ActFold.details(of: card))
        return [.fold(fold)] + (open ? Array(lines.dropFirst()) : [])
    }

    /// Below the card: how many more wait, how the turn ended, and the end.
    public var closingLines: [ActStepLine] {
        var lines: [ActStepLine] = []
        if waiting > 0 { lines.append(.info(Copy.Act.Conversation.moreWaiting(waiting))) }
        if let turnNote { lines.append(.info(turnNote)) }
        if let end {
            let sentence = Copy.Act.Conversation.ended(end)
            switch end {
            case .closed, .idle: lines.append(.info(sentence))
            case .refused, .mayHaveHappened: lines.append(.alert(sentence))
            case let .resourceRead(_, mayHaveHappened):
                // Two lines: what may have happened, then why it ended.
                if let mayHaveHappened { lines.append(.alert(mayHaveHappened)) }
                lines.append(.alert(sentence))
            }
            if offersReport { lines.append(.report(Copy.Resilience.tellMaker)) }
        }
        return lines
    }

    static func lines(of step: ActStep) -> [ActStepLine] {
        // A step's own sentence, as a row says it; `lines(of:open:)` folds it.
        let conversation = Copy.Act.Conversation.self
        func answer(_ reply: String?, _ tooLong: Bool) -> [ActStepLine] {
            if let reply, !reply.isEmpty { return [.reply(reply)] }
            return tooLong ? [.word(conversation.tooLongToShow)] : []
        }
        switch step.outcome {
        case .looking:
            return []
        case .lookedUp:
            let line = ActStepLine.done(conversation.lookedUp(toolPart: step.toolPart, connection: step.connection))
            return [line] + (step.addresses.isEmpty ? [] : [.word(conversation.carried(step.addresses))])
        case let .sent(reply, tooLong):
            return [.done(conversation.sent(toolPart: step.toolPart, connection: step.connection))]
                + answer(reply, tooLong)
        case let .sentUnread(reply, tooLong, words):
            return [.done(conversation.sentUnread(toolPart: step.toolPart, connection: step.connection))]
                + words.map(ActStepLine.word) + answer(reply, tooLong)
        case let .sendingUnread(words):
            return [.working(conversation.sendingUnread(toolPart: step.toolPart, connection: step.connection))]
                + words.map(ActStepLine.word)
        case let .vendorError(reply):
            return [.alert(conversation.vendorError(toolPart: step.toolPart, connection: step.connection))]
                + answer(reply, false)
        case let .vendorErrorUnread(reply, words):
            return [.alert(conversation.vendorError(toolPart: step.toolPart, connection: step.connection))]
                + words.map(ActStepLine.word) + answer(reply, false)
        case let .notSent(why):
            return [.notSent(conversation.notSent(why))]
        case .mayHaveHappened:
            return [.alert(conversation.mayHaveHappened(step.connection))]
        }
    }
}

extension ActStepLine {
    /// The line's words.
    public var text: String {
        switch self {
        case let .done(text), let .working(text), let .notSent(text), let .alert(text), let .info(text),
             let .word(text), let .reply(text), let .report(text):
            text
        case let .fold(fold):
            fold.text
        }
    }
}
