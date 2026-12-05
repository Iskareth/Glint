//  ActWorkingLine.swift — the line while Claude works in an act conversation
//  (M10a lane C; the plan's §1 step 4 and §2's act row; DESIGN decision 332).
//
//  The light running along the popover's edge is the one moving indicator
//  (the shell's); this line is the words: what Claude is doing — `Connecting
//  to Linear…`, `Listing teams in Linear…` — or, while a card waits for the
//  user, `Waiting for your OK`, and once they approved it and it is being
//  sent, what its fold says: `Sending to Linear…`, live. Under it, always,
//  **the reach sentence**: what the
//  conversation's rules let Claude do without asking, said exactly as What's
//  sent says it (`Copy.Context.canUse`), from the reach App built off the
//  process's own tool lists (`ActConversationReach.make`; THREAT-MODEL T37).
//  The words carry the working line's light while Claude works
//  (`Tokens.Motion.Loop.workingLine`): plain text under Reduce Motion, and
//  still while a card waits, because then nothing is working.

import Foundation

public struct ActWorkingLine: Sendable, Equatable {
    /// What Claude is doing.
    public let text: String
    /// Claude is working: the light passes over the words.
    public let isLive: Bool
    /// What the rules let Claude do unasked, as What's sent says it — the
    /// same sentence from the same value (`WhatsSent`'s `writes` row).
    public let reach: String?

    public init(text: String, isLive: Bool, reach: String?) {
        self.text = text
        self.isLive = isLive
        self.reach = reach
    }

    /// The line for `conversation` while it connects or works — a card up or
    /// not — and nil once the turn is over. `disclosure` carries the reach.
    public static func make(conversation: ActConversationModel, disclosure: ActDisclosure?) -> ActWorkingLine? {
        guard conversation.phase == .connecting || conversation.phase == .working else { return nil }
        // What's sent's own sentence, from the same disclosure: the label the
        // conversation began with and the reach App made from its lists.
        let reach = disclosure.flatMap { disclosure in
            disclosure.tool.isEmpty ? Copy.Context.canUse(connections: disclosure.label, reach: disclosure.reach, engine: disclosure.engine) : nil
        }
        if let head = conversation.head {
            // Only a card the user can still answer waits for them. One they
            // approved stays the head, folded to `Sending to Linear…`, until
            // its call ends: the vendor is answering, and the line says what
            // the fold says, live (the M10a review's say-2 / gate-5).
            guard head.status.isEditable else {
                return ActWorkingLine(text: head.typedStatusLine ?? Copy.Act.Conversation.sending(head.vendor),
                                      isLive: true, reach: reach)
            }
            return ActWorkingLine(text: Copy.Cards.waitingForYou, isLive: false, reach: reach)
        }
        // No card up: the live line (`showsActivity`).
        guard conversation.showsActivity, let activity = conversation.activity else { return nil }
        return ActWorkingLine(text: activity, isLive: true, reach: reach)
    }
}
