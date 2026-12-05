//  PrototypeMenu.swift — the M1 sign-off's way of reaching the states a happy
//  path never shows. Since M3 it appears only in simulated mode
//  (`Tools/run.sh --simulated`), where it is still the cheapest way to see
//  every error card on the real panel; it goes when simulated mode does.
//
//  DESIGN §11 is the review checklist for the M1 gate, and three of its steps
//  cannot be run without it: step 3 ("every state in §4.2 can be reached"),
//  step 9 ("force an empty result and a stalled turn and confirm both end in
//  Error, not Result") and the usage-limit card of §9.4, whose two-line tail
//  truncation the reviewer is asked to judge. `GlintUIDemo` shows those states
//  rendered; this shows them **happening**, on the real panel, with the real
//  key handling and the real window growth.
//
//  Since M10a it also switches the companion window's settings light between
//  its three candidates, live (`Settings light ▸`, Debug builds only; DESIGN
//  decision 354, OWNER-CHECKS 657).
//
//  It reaches for `FakeEngine` by name, which is engine-implementation
//  knowledge in App. That is acceptable here and nowhere else: `FakeEngine` is
//  not a provider (the rule in PLAN §11 is that provider-specific code stays
//  inside its engine), the cast is guarded by `Engine.isSimulated`, and the
//  whole file goes away with the fake.

import GlintCore
import GlintEngines

/// Whether this is a Debug build — a prototype's — read where the compiler
/// decides it. `Settings light ▸` and its choice exist only here (DESIGN
/// decision 354): a Release build draws the default light, whatever the
/// menu chose (`CompanionGlint.placement`).
enum PrototypeBuild {
    static var isDebug: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }
}

/// One forced outcome for the next turn.
enum PrototypeScenario: String, CaseIterable, Identifiable, Sendable {
    case normal = "Normal answer"
    case interrupted = "Interrupted part-way"
    case empty = "Empty result"
    case stalls = "Stalls (times out after 20 s)"
    case usageLimit = "Usage limit reached"
    case notSignedIn = "Not signed in"
    case invariantsFailed = "Engine invariants failed"
    /// The row of a Claude Code that changed in a way this Glint does not
    /// know (DESIGN decisions 283–284): in this Debug build, with no updater,
    /// its action is the other engine or `Close` (OWNER-CHECKS 577).
    case cliChanged = "Claude Code changed"
    case processDied = "Engine died mid-stream"

    var id: String { rawValue }

    var turn: FakeTurn {
        switch self {
        case .normal:
            .stream(.rewrite)
        case .interrupted:
            // Stops after 5 of the capture's 11 deltas, so there is partial
            // text to keep (DESIGN §4.2, transition (c)).
            .interruptedAfter(.rewrite, deltas: 5)
        case .empty:
            .empty
        case .stalls:
            // Longer than the 20 s no-delta deadline, so `Coordinator`
            // synthesises `.timedOut` — which is the point of the scenario.
            .stalls(.rewrite, afterDeltas: 3, silence: .seconds(30))
        case .usageLimit:
            .failure(FakeEngine.sampleError(.rateLimit))
        case .notSignedIn:
            .failure(FakeEngine.sampleError(.notSignedIn))
        case .invariantsFailed:
            .failure(FakeEngine.sampleError(.invariantFailed))
        case .cliChanged:
            .failure(FakeEngine.sampleError(.cliChanged))
        case .processDied:
            .failure(FakeEngine.sampleError(.processDied))
        }
    }
}

extension EngineRegistry {
    /// Forces what the **next** turn does, whatever the script says. A no-op
    /// against a real engine, which is why it is safe to leave wired up to a
    /// menu that only appears while `isSimulated(selected)` is true.
    func forceNextTurn(_ scenario: PrototypeScenario) async {
        guard let fake = current as? FakeEngine else { return }
        await fake.setNextTurn(scenario.turn)
    }
}
