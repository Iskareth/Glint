//  Earlier.swift — the earlier turns of a conversation being continued, and
//  the budget that fits them into one message (PLAN §3.10, owner 2026-10-07).
//
//  Neither CLI keeps a session (`--no-session-persistence`, ephemeral Codex
//  threads), so continuing a recalled or pinned conversation means sending
//  its earlier turns again. They go in **one** message, inside an `<earlier>`
//  frame that says they are data (`PromptBuilder.earlierLine`), never as a
//  re-enactment the model could take for its own words. The owner's budget is
//  "about 30,000 characters, a tunable": the newest whole turns that fit, and
//  the popover says when earlier ones were left out (DESIGN decision L2).

import Foundation

/// How an earlier turn ended.
public enum EarlierOutcome: String, Sendable, Codable {
    case complete
    /// The user stopped it; its answer is what had arrived.
    case stopped
    /// It failed or was cut off; its answer is what had arrived.
    case incomplete
}

/// One earlier turn, as replay sends it. Lane C maps its stored turn to this.
public struct EarlierTurn: Sendable, Equatable {
    public var app: String
    public var mode: Mode
    public var windowTitle: String?
    /// The selection as it was sent. `""` when there was none.
    public var selection: String
    /// What was asked: the typed prompt, or `{Action}: {typed}` for a chip.
    public var asked: String
    public var answered: String
    public var outcome: EarlierOutcome
    /// Placeholders only — the images themselves are never kept.
    public var screenshots: [ScreenshotPlaceholder]

    public init(app: String, mode: Mode, windowTitle: String? = nil, selection: String, asked: String,
                answered: String, outcome: EarlierOutcome, screenshots: [ScreenshotPlaceholder] = [])
    {
        self.app = app
        self.mode = mode
        self.windowTitle = windowTitle
        self.selection = selection
        self.asked = asked
        self.answered = answered
        self.outcome = outcome
        self.screenshots = screenshots
    }

    /// Its size for the budget: the characters of its three texts.
    var size: Int { selection.count + asked.count + answered.count }
}

/// The earlier turns one message carries, fitted to the budget. Only
/// `ReplayBudget.plan` makes one (the initialiser is internal), so no message
/// can carry an earlier block over its budget.
public struct EarlierTurns: Sendable, Equatable {
    /// Which part of the newest turn was cut to fit, the last step used.
    public enum Shortening: String, Sendable {
        case selection
        case answer
        case asked
    }

    /// The conversation's title, for the `<earlier conversation>` attribute
    /// and the popover's `Continues '{title}'` line.
    public let conversationTitle: String
    /// Oldest first, newest last.
    public let turns: [EarlierTurn]
    /// How many older turns were left out.
    public let omitted: Int
    /// Set when the newest turn alone was over the budget and was cut.
    public let shortened: Shortening?
    /// The characters the included turns carry, after any cut.
    public let characters: Int

    init(conversationTitle: String, turns: [EarlierTurn], omitted: Int, shortened: Shortening?, characters: Int) {
        self.conversationTitle = conversationTitle
        self.turns = turns
        self.omitted = omitted
        self.shortened = shortened
        self.characters = characters
    }
}

public enum ReplayBudget {
    /// Owner, 2026-10-07: "about 30,000 characters, a tunable".
    public static let defaultMaxCharacters = 30_000

    /// The newest whole turns whose texts total at most `maxCharacters`, as a
    /// contiguous run ending with the newest; `nil` for no turns.
    ///
    /// The newest turn is always included, and the result never exceeds the
    /// budget: a newest turn over it on its own is cut — its selection first,
    /// keeping the head (a selection cut to nothing is left out); then its
    /// answer, keeping the end; then what was asked, keeping the head, since
    /// in Ask a pasted prompt is the only text and can be long. Each step
    /// cuts only as far as needed, and `shortened` names the last one used.
    /// Nothing older is sent with a cut turn.
    public static func plan(_ turns: [EarlierTurn], title: String,
                            maxCharacters: Int = defaultMaxCharacters) -> EarlierTurns?
    {
        guard let newest = turns.last else { return nil }
        let budget = max(0, maxCharacters)

        guard newest.size <= budget else {
            let (cut, shortened) = shorten(newest, to: budget)
            return EarlierTurns(conversationTitle: title, turns: [cut], omitted: turns.count - 1,
                                shortened: shortened, characters: cut.size)
        }

        var included: [EarlierTurn] = []
        var total = 0
        for turn in turns.reversed() {
            guard total + turn.size <= budget else { break }
            total += turn.size
            included.append(turn)
        }
        return EarlierTurns(conversationTitle: title, turns: included.reversed(),
                            omitted: turns.count - included.count, shortened: nil, characters: total)
    }

    /// `turn` cut to `budget` characters, in the rule's order.
    private static func shorten(_ turn: EarlierTurn, to budget: Int) -> (EarlierTurn, EarlierTurns.Shortening) {
        var cut = turn
        var excess = cut.size - budget

        let fromSelection = min(excess, cut.selection.count)
        cut.selection = String(cut.selection.prefix(cut.selection.count - fromSelection))
        excess -= fromSelection
        guard excess > 0 else { return (cut, .selection) }

        let fromAnswer = min(excess, cut.answered.count)
        cut.answered = String(cut.answered.suffix(cut.answered.count - fromAnswer))
        excess -= fromAnswer
        guard excess > 0 else { return (cut, .answer) }

        cut.asked = String(cut.asked.prefix(max(0, cut.asked.count - excess)))
        return (cut, .asked)
    }
}
