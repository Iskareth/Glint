//  TryItEvent.swift — what Try it's checklist hears from the Coordinator
//  (M6a, D30).
//
//  **Bundle ids only, never content.** Try it runs in the practice helper, a
//  separate app (D29), so its checklist learns of a spark, a popover, a turn,
//  an answer and an apply the way any app's would — from the Coordinator —
//  and filters to `GlintBundleID.practice`. Nothing here can carry the
//  sample, the instruction or the rewrite: the cases have no field for them
//  (`CompanionGrepTests.tryItEventsCarryNoContent`, S2).

public enum TryItEvent: Sendable, Equatable {
    case sparkShown(bundleID: String)
    /// The popover opened — the shortcut's path has no spark.
    case popoverOpened(bundleID: String)
    case turnStarted(bundleID: String)
    /// The first words of the answer arrived.
    case answerArrived(bundleID: String)
    /// Replace or Insert landed: verified, or the paste notice where nothing
    /// can be read back.
    case applied(bundleID: String, verified: Bool)
    /// The popover closed; the session's target, or nil when it had none.
    case closed(bundleID: String?)

    /// The app the event happened in.
    public var bundleID: String? {
        switch self {
        case let .sparkShown(id), let .popoverOpened(id), let .turnStarted(id), let .answerArrived(id),
             let .applied(id, _):
            id
        case let .closed(id):
            id
        }
    }
}
