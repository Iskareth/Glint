//  TryItProgress.swift — Try it's checklist, and whether the step can show it
//  at all (M6a, D30, D44).
//
//  **The checklist hears the Coordinator, not the user's text.** Try it runs
//  in the practice helper, a separate app (D29), so its four items tick from
//  the same events any app's popover produces (`TryItEvent`: bundle ids
//  only), filtered to the helper's id — `.closed` included, which carries the
//  session's target, so a popover closed in Mail never touches Try it:
//
//    1. `Select the second paragraph` — the spark showed, or the popover
//       opened (the shortcut's path has no spark);
//    2. `Pick a rewrite` — a turn started;
//    3. `The answer arrives` — its first words did;
//    4. `Press ⏎ to replace it` — Replace or Insert landed: verified, or the
//       paste notice where nothing can be read back (it landed all the same).
//
//  An event ticks its own item and every item before it: a popover reopened
//  on a recalled answer can be applied with no new turn, and a checklist that
//  waited for one would never finish. **A close before the apply resets the
//  current attempt** — the popover it ticked is gone, so the list starts again
//  at item 1 — and a close is never progress. Once the fourth item is ticked
//  the checklist is complete, and nothing after it changes it: the close that
//  follows every apply included.
//
//  **Readiness** comes from the spark gate's verdict (D44): untrusted asks for
//  Accessibility, no ready engine asks for an AI, and a paused spark still
//  shows the steps — the shortcut works while the spark is paused, and item 1
//  accepts the popover it opens.

import GlintCore

public struct TryItProgress: Sendable, Equatable {
    /// The four items, in order.
    public enum Item: Int, CaseIterable, Sendable {
        case select, pick, answer, apply

        /// The stable id the timing log names (`tryit: {item} at +{s}s`).
        public var id: String {
            switch self {
            case .select: "select"
            case .pick: "pick"
            case .answer: "answer"
            case .apply: "apply"
            }
        }
    }

    public enum ItemState: Sendable, Equatable {
        case done, current, upcoming
    }

    /// The app whose events count: the practice helper's.
    public let bundleID: String
    /// How many items are ticked, from the first.
    public private(set) var ticked = 0

    public init(bundleID: String = GlintBundleID.practice) {
        self.bundleID = bundleID
    }

    public var isComplete: Bool { ticked == Item.allCases.count }

    /// The item being worked on; nil once complete.
    public var current: Item? { Item(rawValue: ticked) }

    public func state(of item: Item) -> ItemState {
        if item.rawValue < ticked { return .done }
        return item.rawValue == ticked ? .current : .upcoming
    }

    /// Hears one Coordinator event. Returns the items it ticked, in order —
    /// empty when it ticked none (another app's event, a repeat, a close, or
    /// anything after completion).
    @discardableResult
    public mutating func handle(_ event: TryItEvent) -> [Item] {
        guard !isComplete else { return [] }
        if case let .closed(closedIn) = event {
            // A popover closed in Mail, or one with no target, is not Try
            // it's: only the helper's own close starts the attempt again.
            if closedIn == bundleID { ticked = 0 }
            return []
        }
        guard event.bundleID == bundleID else { return [] }
        let reached: Item
        switch event {
        case .sparkShown, .popoverOpened: reached = .select
        case .turnStarted: reached = .pick
        case .answerArrived: reached = .answer
        case .applied: reached = .apply
        case .closed: return []
        }
        guard reached.rawValue >= ticked else { return [] }
        let newly = Item.allCases.filter { $0.rawValue >= ticked && $0.rawValue <= reached.rawValue }
        ticked = reached.rawValue + 1
        return newly
    }

    /// A fresh attempt: the step came on screen again with the list
    /// unfinished. A completed list stays completed.
    public mutating func restart() {
        guard !isComplete else { return }
        ticked = 0
    }
}

/// Whether Try it can show its steps, and if not, the one thing that is
/// missing (D44).
public enum TryItReadiness: Sendable, Equatable {
    /// The steps, item 1 reading `Select the second paragraph`.
    case ready
    /// The steps, item 1 naming the shortcut, with `Turn the spark on`.
    case sparkPaused
    /// `Allow Accessibility`, which goes to Permissions.
    case needsAccessibility
    /// `Set up an AI`, which goes to Choose your AI: no engine, or the
    /// selected one not installed or not signed in.
    case needsEngine

    /// The step's answer to the gate's verdict.
    public static func from(_ verdict: SparkGate.Verdict) -> TryItReadiness {
        switch verdict {
        case .allowed: .ready
        case .off(.paused): .sparkPaused
        case .off(.untrusted): .needsAccessibility
        case .off(.noEngine), .off(.engineNotInstalled), .off(.notSignedIn): .needsEngine
        }
    }

    /// From the live facts. The gate puts the pause first, because a paused
    /// spark is off whatever else holds; Try it puts it last, because the
    /// shortcut still works while paused and the steps are only useless when
    /// the grant or the engine is missing. So the gate is asked without the
    /// pause, and the pause counts only when nothing else is missing.
    public static func assess(paused: Bool, trusted: Bool, engineRegistered: Bool,
                              engineStatus: EngineStatus?) -> TryItReadiness
    {
        let readiness = from(SparkGate.verdict(paused: false, trusted: trusted, engineRegistered: engineRegistered,
                                               engineStatus: engineStatus))
        return readiness == .ready && paused ? .sparkPaused : readiness
    }

    /// Whether the steps are shown.
    public var showsSteps: Bool { self == .ready || self == .sparkPaused }
}
