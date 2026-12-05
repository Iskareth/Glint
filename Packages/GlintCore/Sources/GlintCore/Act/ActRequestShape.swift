//  ActRequestShape.swift — how an engine asked Glint about a held call, in no
//  engine's words (lane N of acting with ChatGPT, 2026-12-01; the act
//  design's §3).
//
//  Each engine maps its own request into this, in its engine
//  (GlintEngines): Claude's `can_use_tool` through `ActRules.autoVerdict` and
//  `ActRules.requestShape` — App's `ActWiring.shape`, case for case — and
//  ChatGPT's approval request through lane X's adapter. Everything after the
//  gate reads only this: the card (`ActCardModel.held` [UI]), Always allow's
//  guards (`ActAlways` [UI]) and auto's (`ActAuto` [UI]), whose
//  `RequestShape` it is. **Only `measured` lets Glint answer a call unread**,
//  and an engine maps to it only the one shape it measured for Glint's own
//  ask, with no managed policy in force; anything else is the card, with
//  Always allow off (PLAN §3.9 constraint 4).

import Foundation

public enum ActRequestShape: Sendable, Equatable {
    /// Exactly the shape the engine was measured to ask in for Glint's own
    /// rule, on a Mac with no managed policy: Always allow and auto may go,
    /// if every other guard holds.
    case measured
    /// Anything else — an organisation's ask, a request that needs a person,
    /// anything unmeasured: the card, with the engine's reason verbatim.
    case showCard(reason: String)
    /// The engine's managed settings are on this Mac, and their ask cannot be
    /// told from Glint's: the card, with the engine's own reason when it gave
    /// one other than the measured shape (constraint 4; the M8 review's
    /// CARD-1).
    case managedPolicy(reason: String?)
}
