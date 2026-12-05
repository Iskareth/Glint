//  ActWiring+ChatGPT.swift — what acting with ChatGPT adds to App's act
//  wiring (§6 lane U): the switch that turns it on, and the two values that
//  let one door serve both engines — the request's scope and the rule a
//  card's Always allow or Settings writes.
//
//  Every rule here is GlintCore's or GlintEngines': `ActExperimental` reads
//  and writes the switch (only a stored Bool `true` is on), `ActToolRef`
//  keys a rule in its own engine's store, and `ActConversationRequest` takes
//  each engine's scope. These only carry them, so the pinned doors in
//  `ActWiring+Conversation` and `+Connections` stay single (CLAUDE.md
//  pattern 2; `ActWiringChatGPTGrepTests`).
//
//  **Nothing here is logged**, and nothing names a connector's url or id.

import Foundation
import GlintCore
import GlintEngines
import os

/// Whether acting with ChatGPT is turned on (the owner, 2026-12-01 and
/// 2026-12-02): `ActExperimental` [Core] over `UserDefaults` — the very key
/// ChatGPT's act session reads before every spawn — or, simulated, in memory
/// only (D37), off at every launch. Claude has no switch.
@MainActor
final class ActExperimentalSwitch {
    private let defaults: UserDefaults?
    private nonisolated let writes: Bool
    /// Simulated, the switch itself: behind a lock, so the simulated act
    /// session reads it from its own actor with no hop to this one.
    private nonisolated let memory = ActExperimentalMemory()

    init(writes: Bool) {
        self.writes = writes
        defaults = writes ? .standard : nil
    }

    func isOn(_ engine: EngineID) -> Bool {
        guard let defaults else { return engine == .claude || memory.isOn }
        return ActExperimental.isOn(engine, in: defaults)
    }

    func set(_ on: Bool) {
        if let defaults { ActExperimental.set(on, in: defaults) } else { memory.set(on) }
    }

    /// What `engine`'s act session reads before every spawn, from any thread
    /// and with no hop to the main actor: the very state `isOn(engine)` reads
    /// and `set` writes, read afresh at each call — `UserDefaults`'
    /// `act.chatgpt.experimental` through `ActExperimental`, or the memory
    /// above — never a copy taken now.
    nonisolated func reader(_ engine: EngineID) -> @Sendable () -> Bool {
        let memory = memory
        guard writes else { return { engine == .claude || memory.isOn } }
        return { ActExperimental.isOn(engine, in: .standard) }
    }
}

/// The simulated switch: one Bool behind a lock, read and written from any
/// thread.
final class ActExperimentalMemory: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    var isOn: Bool { state.withLock { $0 } }

    func set(_ on: Bool) {
        state.withLock { $0 = on }
    }
}

/// What a conversation reaches, per engine: Claude's scope exactly as it
/// always was, or ChatGPT's with the selection and words its session
/// sanitises its held calls against (`ActConversationRequest.sentSelection`).
enum ActRequestScope {
    case claude(ActConversationScope)
    case chatgpt(ActChatGPTScope, sentSelection: String, typedPrompt: String)
}

extension ActConversationRequest {
    /// The one request `beginConversation` makes, for either engine: Claude's
    /// through the request's own Claude initialiser, as before.
    init(scope: ActRequestScope, message: String) {
        switch scope {
        case let .claude(claude):
            self.init(scope: claude, message: message)
        case let .chatgpt(chatGPT, sentSelection, typedPrompt):
            self.init(scope: .chatgpt(chatGPT), message: message, sentSelection: sentSelection,
                      typedPrompt: typedPrompt)
        }
    }
}

/// The tool a rule is written for from Settings: Claude's by its full name,
/// exactly as `ActToolRuleStore.set(_:for:)` has always taken it, or a ref
/// of its own engine's (ChatGPT's by connection and tool).
enum ActRuleTarget {
    case claude(String)
    case ref(ActToolRef)
}

extension ActToolRuleStore {
    func set(_ rule: ActToolRule?, for target: ActRuleTarget) {
        switch target {
        case let .claude(tool): set(rule, for: tool)
        case let .ref(ref): set(rule, for: ref)
        }
    }
}
