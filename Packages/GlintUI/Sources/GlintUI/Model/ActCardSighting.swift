//  ActCardSighting.swift — ⌘⏎ counts only once the card has been on screen
//  long enough to read (M10a lane C; the plan's §1 step 6; THREAT-MODEL T24;
//  DESIGN decision 333).
//
//  Until M10a the card was "drawn" when it became the head of the queue
//  (`ActWiring.stampHead`), and a commit key had to come after that instant.
//  In M10a the popover is a scrolling conversation: a card can be the head
//  and still be scrolled out of view, below the edge, or in a panel that is
//  ordered out. So the card's own view says when it is really on screen
//  (`ActCardSightingAnchor`), and this value keeps, per card:
//
//    · SINCE — the instant it came on screen and has stayed there; nil while
//      it is not on screen. Leaving the screen clears it, so a card that
//      flashed past must be seen again, for the whole reading time;
//    · the READING TIME — `readingTime` after SINCE, a key-down counts.
//
//  App asks `commitFrom(drawnAt:sighting:card:)` for the instant a commit key
//  must come after — the later of the queue's stamp and the reading time's
//  end, or nil (nothing commits) while the card is not on screen — and hands
//  it to GlintEngines' `ActRules.keyMayCommit`, which also refuses a repeat
//  and marked text. Approve's click and Always allow go through the same
//  press (`ActCommitPress`), so the rule is the pointer's too. Cancel, a typed
//  change and Esc are not held to it: none of them lets anything through.
//
//  **Not in `KeyMap`**: the keys decide what ⌘⏎ means; this decides whether a
//  press may approve, and App runs it after `KeyMap` said `.commitAct`.

import CoreGraphics
import Foundation

public struct ActCardSighting: Sendable, Equatable {
    /// How long a card must have been on screen, without leaving it, before
    /// ⌘⏎, Approve or Always allow counts: long enough that a ⌘⏎ already on
    /// its way — meant for something else, or held through the card's arrival
    /// — lands on nothing (DESIGN decision 333; OWNER-CHECKS 630).
    public static let readingTime: Duration = .milliseconds(500)

    /// How many points short of the whole card still count as the whole card:
    /// a scroll view's rounding, never a line of text.
    public static let edgeTolerance: CGFloat = 2

    /// The card the sighting is of (`ActCardModel.id`, the held request).
    public private(set) var cardID: String?
    /// When that card came on screen and has stayed there since.
    public private(set) var since: ContinuousClock.Instant?

    public init() {}

    /// Whether a card is on screen: its window is, and as much of it is
    /// visible as can be — all of it, or, for a card taller than the view it
    /// scrolls in, the whole of that view. A card a third scrolled away is not.
    ///
    /// **The view at the height the layout gives it** (`plannedViewportHeight`,
    /// the conversation's `PopoverLayout.conversationViewportHeight`): from
    /// M10a card B scrolls in the conversation, the popover's one compressible
    /// row, which a panel still growing on its spring — or one an open fold
    /// above has not yet grown to — squeezes to a sliver. A card "taller" than
    /// that sliver fills it at once, and the whole-view clause counted a 20 pt
    /// strip as on screen (lane C's gate-1 and gate-2 tests, red on lane P1's
    /// shell when the two merged). A viewport squeezed below its planned
    /// height never lowers what must show: only a card taller than the view
    /// the layout gives it may count by filling it.
    ///
    /// **The plan is the view the panel comes to rest with** (the M10a final
    /// review's G1; DESIGN decision 337): a popover placed low on the screen
    /// pins its top edge and may never grow to the height the layout wants,
    /// so its conversation stays short for good — and a plan it can never
    /// reach left a card taller than that view unapprovable at every scroll
    /// position. `PopoverView` hands the anchor the conversation's height at
    /// the panel's settled height (`PopoverLayout.settledConversationViewport`):
    /// the whole plan while the panel can grow to it, less what the
    /// placement cannot grant when it cannot.
    public static func isOnScreen(visibleHeight: CGFloat, cardHeight: CGFloat, viewportHeight: CGFloat?,
                                  plannedViewportHeight: CGFloat? = nil, windowOnScreen: Bool) -> Bool
    {
        guard windowOnScreen, cardHeight > 0, visibleHeight > 0 else { return false }
        let viewport = viewportHeight.map { max($0, plannedViewportHeight ?? 0) }
        let needed = min(cardHeight, viewport ?? cardHeight)
        return visibleHeight + edgeTolerance >= needed
    }

    /// What card `id`'s view saw at `now`. A card coming on screen starts its
    /// reading time; one leaving clears it; another card's report of leaving
    /// changes nothing. Returns whether anything changed, so a view that says
    /// the same again writes nothing.
    @discardableResult
    public mutating func record(card id: String, onScreen: Bool, at now: ContinuousClock.Instant) -> Bool {
        if onScreen {
            guard cardID != id || since == nil else { return false }
            cardID = id
            since = now
            return true
        }
        guard cardID == id, since != nil else { return false }
        since = nil
        return true
    }

    /// From when a key-down on card `id` may count: its reading time's end, or
    /// nil while it is not on screen.
    public func readableFrom(card id: String) -> ContinuousClock.Instant? {
        guard cardID == id, let since else { return nil }
        return since + Self.readingTime
    }

    /// The instant a commit key on card `id` must come after: the later of the
    /// queue's stamp (`drawnAt`, the card became the head) and the end of its
    /// reading time on screen — nil, so nothing commits, when either is
    /// missing.
    public static func commitFrom(drawnAt: ContinuousClock.Instant?, sighting: ActCardSighting?,
                                  card id: String) -> ContinuousClock.Instant?
    {
        guard let drawnAt, let readable = sighting?.readableFrom(card: id) else { return nil }
        return max(drawnAt, readable)
    }
}
