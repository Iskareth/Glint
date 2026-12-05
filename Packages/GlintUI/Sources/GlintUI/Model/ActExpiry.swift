//  ActExpiry.swift — what ⌘⏎ on an expired card is held to (M8 design
//  §0.5; the M8 review's COMMIT-6 and CARD-10, and CR-1; DESIGN decision 191).
//
//  Five minutes without a commit end the act process, Ready or not — the
//  timer runs from the act message, so a model or connector that never made
//  its call expires too — and the card keeps its values. ⌘⏎ there always
//  starts the act again: nothing was approved. What the press may commit on
//  the new Ready is held to the last Ready **the card drew on screen**, kept
//  across a restart that expired before its own. A Ready seen only before
//  the card — the act turns Ready within seconds, and a values turn queued
//  behind a background answer can take longer than the five minutes — was
//  never on screen, so it is not one the user answered: where the card drew
//  none, the press only starts again, and the card turns Ready for a ⌘⏎ of
//  its own. Generic over App's Ready (`ActReady` [Engines], which GlintUI
//  cannot see); App runs it (`ActWiringGrepTests`).

import Foundation

public struct ActExpiry<Ready> {
    /// The last Ready the card drew before an expiry; `nil` while it has
    /// drawn none.
    public private(set) var lastReady: Ready?

    public init() {}

    /// The act expired. `ready` is its Ready, if it had one — `nil` for a
    /// restart that expired before its own — and `drawnOnCard` whether the
    /// card turned Ready for it on screen. Only a Ready the card drew is
    /// kept: nothing else is one the user saw.
    public mutating func expired(ready: Ready?, drawnOnCard: Bool) {
        guard drawnOnCard, let ready else { return }
        lastReady = ready
    }

    /// ⌘⏎ on the expired card: the act starts again either way; `heldTo` is
    /// the Ready the new one must ask exactly what it asked for the press to
    /// commit on it (`ActRules.mayRecommit`) — `nil`: commit nothing, wait
    /// for a ⌘⏎ on the new Ready. The card says which it is
    /// (`ActCardEvent.expired`).
    public var heldTo: Ready? { lastReady }
}

extension ActExpiry: Sendable where Ready: Sendable {}
extension ActExpiry: Equatable where Ready: Equatable {}
