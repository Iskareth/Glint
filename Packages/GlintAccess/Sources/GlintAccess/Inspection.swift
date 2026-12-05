//  Inspection.swift — what a read did, as a value that cannot hold what it read.
//
//  PLAN §4.8 asks for an Inspector: "front app, AX role, editable?, selection
//  length, bounds source, chosen strategies, last engine timings. Essential for
//  per-app debugging by contributors and AI sessions." M2 is where it earns
//  that, because M2 is the milestone whose work is running Glint against ten
//  real applications and writing down what happened.
//
//  ## Why it is a value, and why it holds no text
//
//  Everything in `ReadTrace` is **structure**: identities, roles, counts,
//  durations, enum cases. There is no `String` on it that came from the user's
//  screen, and that is a property of the type rather than a rule its callers
//  follow. It matters because the Inspector's whole purpose is to be looked at
//  and passed around — exported to a file, pasted into an issue, read by an
//  agent in a later session — and CLAUDE.md forbids committing "AX dumps
//  containing real text". A trace that *could* carry a selection would have to
//  be scrubbed on every one of those paths. This one cannot, so none of them
//  need to remember.
//
//  `selectedLength` is the compromise that keeps it useful: how much was
//  selected is exactly the fact a per-app matrix row needs, and it says nothing
//  about what the text was. Window titles are **excluded for the same reason** —
//  "Re: Q3 budget — Mail" is content, and it is the one field it is tempting to
//  include because it identifies the case so well.

import CoreGraphics
import Foundation
import GlintCore

/// One read, start to finish. Built as the read proceeds and emitted once.
public struct ReadTrace: Sendable, Equatable, Codable {
    // --- what was asked
    public var bundleID: String
    public var appName: String
    public var pid: pid_t
    public var trigger: String
    /// Whether the clipboard strategies were permitted — explicit invocation
    /// only, never a passive read (PLAN §4.6 step 3).
    public var allowedExplicitStrategies: Bool
    /// Whether the 80 ms budget was in force (the passive path).
    public var budgeted: Bool

    // --- what the profile said
    public var family: String
    public var gestureOnlySpark: Bool
    public var prepared: String?

    // --- what the guards said
    /// `nil` when nothing refused. Named, not described, so the Inspector can
    /// show it and a test can assert on it.
    public var refusal: String?

    // --- what the element was
    public var focusedElementFound: Bool
    public var role: String
    public var subrole: String
    public var isEditable: Bool
    /// An input method was composing in the element, so its "selection" was
    /// uncommitted text and nothing was read. Where the app says so at all
    /// (`AXAttribute.textInputMarkedRange`).
    public var inputMethodComposing: Bool

    // --- what the chain did
    /// Every strategy attempted, in order, whether or not it answered.
    public var strategiesTried: [String]
    public var strategyUsed: String?
    /// UTF-16 units. How much, never what.
    public var selectedLength: Int
    public var boundsSource: String?
    /// **Which rule chose the anchor** — the names the debug log already uses.
    ///
    /// Added after the owner's first matrix export (2026-09-23), where two
    /// multi-line selections showed `boundsSource: mouseUpPoint` and read as a
    /// failure to get the selection's bounds. They were the M1 fix working:
    /// a rectangle spanning several lines has the text column's edge as its
    /// right side, so the pointer is the better anchor. `boundsSource` says what
    /// won; this says why, and without it the Inspector misled the first person
    /// who read it.
    public var anchorRule: String?
    public var anchor: CGRect?
    /// **The trusted caret** (DESIGN decision L9): `true` when the app said
    /// nothing is selected at a caret it is trusted on, so menu-Copy and ⌘C
    /// were skipped; `false` when that was asked and the caret was not
    /// trusted; `nil` when no clipboard strategy was about to run, so it was
    /// never asked. Added in M5 so an export shows a skip that otherwise only
    /// the `access.read` log line said (lane A2).
    public var trustedCaret: Bool?

    // --- what it cost
    public var durationMilliseconds: Int
    public var budgetExceeded: Bool

    public init(target: SelectionTarget, allowExplicit: Bool, budgeted: Bool, profile: AppProfile) {
        bundleID = target.bundleID
        appName = target.appName
        pid = target.pid
        trigger = target.trigger.rawValue
        allowedExplicitStrategies = allowExplicit
        self.budgeted = budgeted
        family = profile.family.rawValue
        gestureOnlySpark = profile.gestureOnlySpark
        prepared = nil
        refusal = nil
        focusedElementFound = false
        role = ""
        subrole = ""
        isEditable = false
        inputMethodComposing = false
        strategiesTried = []
        strategyUsed = nil
        selectedLength = 0
        boundsSource = nil
        anchorRule = nil
        anchor = nil
        trustedCaret = nil
        durationMilliseconds = 0
        budgetExceeded = false
    }
}

/// Where traces go. A protocol so `SelectionReader` keeps no opinion about the
/// Inspector, which is an AppKit window in `App/` and must not be reachable
/// from this module (ARCHITECTURE §2.1).
///
/// Every implementation must be cheap and non-blocking: this is called on the
/// reader's actor, inside the 80 ms budget.
public protocol InspectionSink: Sendable {
    func record(_ trace: ReadTrace)
}

/// The default. Costs one branch and keeps the reader free of `if sink != nil`.
public struct NoInspection: InspectionSink {
    public init() {}
    public func record(_: ReadTrace) {}
}

/// Holds the last `capacity` traces in memory, newest first.
///
/// In memory only, and gone with the process — the same rule the last 20
/// results live by (PLAN §4.10). Nothing here is written to disk unless the
/// user asks for it with Export, and what is written is this type, which holds
/// no content to leak.
public final class TraceRing: InspectionSink, @unchecked Sendable {
    private let lock = NSLock()
    private var traces: [ReadTrace] = []
    private let capacity: Int
    /// Raised after each trace, off the reader's actor, so a window can follow
    /// without polling.
    private var onRecord: (@Sendable () -> Void)?

    public init(capacity: Int = 50) {
        self.capacity = capacity
    }

    public func observe(_ handler: @escaping @Sendable () -> Void) {
        lock.withLock { onRecord = handler }
    }

    public var all: [ReadTrace] {
        lock.withLock { traces }
    }

    public var latest: ReadTrace? {
        lock.withLock { traces.first }
    }

    public func record(_ trace: ReadTrace) {
        let handler: (@Sendable () -> Void)? = lock.withLock {
            traces.insert(trace, at: 0)
            if traces.count > capacity { traces.removeLast(traces.count - capacity) }
            return onRecord
        }
        handler?()
    }

    public func clear() {
        lock.withLock { traces.removeAll() }
    }

    /// The export of PLAN §4.8, as bytes. Pretty-printed with sorted keys so
    /// two exports of the same session diff cleanly, which is what makes one
    /// usable as a test fixture.
    public func exported() throws -> Data {
        try Self.encoder.encode(all)
    }

    /// The Inspector's Export (M5): the reads beside the window's other
    /// section, `actions.json`'s report, as the lines it shows — paths, keys
    /// and counts, never a value of the file's (`Copy.Actions.reportLines`
    /// [UI]). An object, `{"actions": […], "reads": […]}`, where the bare
    /// export is the reads' array.
    public func exported(actionsReport: [String]) throws -> Data {
        try Self.encoder.encode(InspectorExport(actions: actionsReport, reads: all))
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

/// What the Inspector's Export writes (`TraceRing.exported(actionsReport:)`).
private struct InspectorExport: Encodable {
    let actions: [String]
    let reads: [ReadTrace]
}
