//  SelectionTarget.swift — what is known at detect time, before any read.
//
//  ARCHITECTURE §5 step 3: "There is a `Selection` for every invocation,
//  including the ones with no selection… The fields that are not about the
//  selected text — pid, bundleID, windowTitle, isEditable and whatever the
//  anchor is resolved from — are captured at **detect** time in every mode, so
//  they are always present."
//
//  This is that capture. It stays in GlintAccess rather than GlintCore because
//  it is named in no other module's public API: `SelectionObserver` produces
//  it, `SelectionReader` consumes it, and `Coordinator` (which may import this
//  module) passes it between them. `AXValueBox` is placed the same way, for the
//  same reason (ARCHITECTURE §2.2).

import CoreGraphics
import Foundation
import GlintCore

/// What started this invocation. It changes what the reader is allowed to do:
/// the pasteboard strategies (PLAN §4.6 steps 3c and 3d) are
/// explicit-invocation only.
public enum InvocationTrigger: String, Sendable, Equatable {
    /// A completed mouse-drag or multi-click selection, or ⇧+arrow. Passive:
    /// AX reads only, never the pasteboard.
    case gesture
    /// The spark was clicked, or the hotkey was pressed. Explicit: the full
    /// chain is available.
    case explicit
}

public struct SelectionTarget: Sendable, Equatable {
    public let pid: pid_t
    public let bundleID: String
    public let appName: String
    /// AppKit screen points (`NSEvent.mouseLocation`), recorded on every drag.
    /// Link two of the anchor chain (PLAN §4.6 step 7).
    public let mouseUpPoint: CGPoint?
    /// What `mouseUpPoint` is evidence of, which only the gesture knows:
    /// `SelectionObserver` has the click count and the drag distance, and the
    /// anchor chain — which decides whether the pointer may certify a
    /// rectangle's trailing edge — has neither.
    ///
    /// **Defaulted to `.insideTheSelection`, the claim that asserts nothing.**
    /// A target built by a caller that does not know what the gesture was must
    /// not thereby claim to be a drag endpoint: the cost of the conservative
    /// answer is one `AXBoundsForRange` probe, and the cost of the permissive
    /// one is the spark 500 pt out in an empty column (owner report, M1
    /// round 2).
    public let pointerEvidence: Geometry.PointerEvidence
    public let trigger: InvocationTrigger

    public init(pid: pid_t, bundleID: String, appName: String,
                mouseUpPoint: CGPoint? = nil,
                pointerEvidence: Geometry.PointerEvidence = .insideTheSelection,
                trigger: InvocationTrigger)
    {
        self.pid = pid
        self.bundleID = bundleID
        self.appName = appName
        self.mouseUpPoint = mouseUpPoint
        self.pointerEvidence = pointerEvidence
        self.trigger = trigger
    }

    public init(app: RunningApp, mouseUpPoint: CGPoint? = nil,
                pointerEvidence: Geometry.PointerEvidence = .insideTheSelection,
                trigger: InvocationTrigger)
    {
        self.init(pid: app.pid, bundleID: app.bundleIdentifier, appName: app.displayName,
                  mouseUpPoint: mouseUpPoint, pointerEvidence: pointerEvidence, trigger: trigger)
    }

    /// The `Selection` for an invocation whose read never ran, or never
    /// finished: detect-time facts only, `text: ""`, `strategyUsed: .none`.
    /// The anchor still resolves — from the mouse-up point when there is one —
    /// which is what lets the spark appear over an unread selection.
    /// The same target, asked for explicitly — a spark click or the hotkey —
    /// which is what lets the reader use the clipboard strategies at all
    /// (PLAN §4.6 step 3).
    ///
    /// **Everything the gesture recorded is carried over, `pointerEvidence`
    /// included.** It lives on the value rather than on `SelectionObserver`
    /// because the observer is `@MainActor`, optional, and switched off while
    /// the spark is paused — so the one caller that needed it, `sparkClicked`,
    /// could not reach it and rebuilt the target from a literal instead,
    /// dropping the evidence. A drag whose endpoint was known then arrived at
    /// the explicit read as an anonymous point, and paid for an anchor probe
    /// the gesture had already answered.
    public func promotedToExplicit() -> SelectionTarget {
        SelectionTarget(pid: pid, bundleID: bundleID, appName: appName,
                        mouseUpPoint: mouseUpPoint,
                        pointerEvidence: pointerEvidence, trigger: .explicit)
    }

    public func emptySelection(bounds: CGRect? = nil,
                               boundsSource: BoundsSource? = nil,
                               windowTitle: String? = nil,
                               isEditable: Bool = false) -> Selection
    {
        let anchor = bounds ?? mouseUpPoint.map(Geometry.point)
        let source: BoundsSource = boundsSource
            ?? (bounds != nil ? .elementFrame : (mouseUpPoint != nil ? .mouseUpPoint : .windowCentre))
        return Selection(text: "", range: nil, bounds: anchor, isEditable: isEditable,
                         pid: pid, bundleID: bundleID, windowTitle: windowTitle,
                         boundsSource: source, strategyUsed: .none)
    }
}
