//  ActCommitPress.swift — the key press behind a ⌘⏎ on the Review card (M8
//  design §0.5; the act-mode review's S10).
//
//  A commit needs a key-down **after** the card turned Ready — one pressed
//  before is dropped, never queued — that is not the keyboard's auto-repeat
//  and that carries no marked text from an input method. GlintEngines'
//  `ActRules.keyMayCommit` holds that rule; App runs it on this value, which
//  the panel takes from the key event itself (`PopoverPanelController`).
//
//  The time is the event's own, not the moment the handler ran: a ⌘⏎ pressed
//  while the card was still waiting, and handled only after it turned Ready,
//  must still be "before". An event's timestamp is on the uptime clock;
//  the card's Ready is stamped on the continuous one. The two differ only
//  across a system sleep, which no key press spans, so the event's age on
//  the uptime clock is its age on the continuous one.

import Foundation

public struct ActCommitPress: Sendable, Equatable {
    /// When the key went down, on the continuous clock.
    public let downAt: ContinuousClock.Instant
    /// The keyboard's auto-repeat of a key held down.
    public let isRepeat: Bool
    /// An input method was composing in the field the key arrived in.
    public let hasMarkedText: Bool

    public init(downAt: ContinuousClock.Instant, isRepeat: Bool, hasMarkedText: Bool) {
        self.downAt = downAt
        self.isRepeat = isRepeat
        self.hasMarkedText = hasMarkedText
    }

    /// The continuous-clock instant of a key event stamped `eventTimestamp`
    /// (`NSEvent.timestamp`, seconds of uptime), read at uptime `uptime`
    /// (`ProcessInfo.systemUptime`) and continuous instant `now`. An event
    /// stamped in the future — clock skew — is taken as now, never later.
    public static func downAt(eventTimestamp: TimeInterval, uptime: TimeInterval,
                              now: ContinuousClock.Instant) -> ContinuousClock.Instant
    {
        let age = max(0, uptime - eventTimestamp)
        return now - .nanoseconds(Int64((age * 1_000_000_000).rounded()))
    }
}
