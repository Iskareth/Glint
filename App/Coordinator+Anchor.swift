//  Coordinator+Anchor.swift — where the spark and the popover are anchored
//  (DESIGN §8.1, PLAN §4.6 step 7). Split out of Coordinator.swift
//  unchanged (M5).

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

extension Coordinator {
    /// The anchor chain of DESIGN §8.1 and PLAN §4.6 step 7, in its order:
    /// **selection bounds → mouse-up point → focused element frame → front
    /// window centre**.
    ///
    /// The order is the whole point and it used to be wrong here: any non-`nil`
    /// `bounds` was passed through whatever its `boundsSource` said, so an
    /// `.elementFrame` — the frame of the focused *element*, not of the text —
    /// outranked the mouse-up point it is documented to lose to. `Placement`
    /// then put the spark at the trailing-bottom corner of that element, which
    /// in a wide list row is the far right edge of the window, nowhere near the
    /// selected text. The old code also read `NSEvent.mouseLocation` at
    /// placement time instead of the mouse-up point recorded when the gesture
    /// ended, and labelled it `.windowCentre` — so `Placement` applied the
    /// selection-corner offset to a point, and the Inspector and
    /// docs/APP-COMPAT.md rows, which are keyed on this enum, recorded a source
    /// that was not the one used. The ordering is fixed above; the labelling is
    /// fixed at the last link, which now says `.mouseUpPoint` because that is
    /// what it is. Every link builds its point with `Geometry.point(_:)`, so
    /// "a point" has one representation in this chain and not two.
    func anchorRect(for selection: Selection, target: SelectionTarget?) -> AnchorRect {
        if let bounds = selection.bounds, selection.boundsSource == .selectionBounds {
            return AnchorRect(rect: bounds, source: .selectionBounds)
        }
        if let point = target?.mouseUpPoint {
            return AnchorRect(rect: Geometry.point(point), source: .mouseUpPoint)
        }
        // `SelectionTarget.emptySelection()` resolves the same point into
        // `bounds` when a read never ran, so honour it at the same rank.
        if let bounds = selection.bounds, selection.boundsSource == .mouseUpPoint {
            return AnchorRect(rect: bounds, source: .mouseUpPoint)
        }
        if let bounds = selection.bounds {
            return AnchorRect(rect: bounds, source: selection.boundsSource)
        }
        // Last resort: the pointer, **labelled as the pointer**. This is the
        // common branch on the hotkey path — `beginFromHotkey` records no
        // mouse-up point and many apps report no bounds — so calling it
        // `.windowCentre` mattered twice. `Placement.spark` branches on
        // `.mouseUpPoint` to use `sparkMousePointOffset` (8 pt from the
        // pointer, PLAN §3.2) instead of the trailing-bottom corner offsets of
        // a selection rectangle, and `logAnchor` plus the docs/APP-COMPAT.md
        // rows are keyed on this enum, so the capture the owner is asked to
        // take named a source that was not the one used.
        //
        // DESIGN §8.1's fourth link really is the front window centre, and
        // nothing here computes one: the front window's frame is an
        // accessibility read, which this synchronous function cannot make.
        // Until it is resolved on the way in (M2, where `Placement` is
        // measured per app), the honest label for the pointer is `.mouseUpPoint`
        // and the chain is three links long, not four.
        //
        // `Placement` clamps it to the screen that contains it (DESIGN §8.3).
        let point = NSEvent.mouseLocation
        return AnchorRect(rect: Geometry.point(point), source: .mouseUpPoint)
    }

    /// Logged on every placement so a mis-placed spark can be read out of a
    /// capture instead of guessed at. Geometry and the app's bundle id, never
    /// the selected text (CLAUDE.md).
    func logAnchor(_ anchor: AnchorRect, selection: Selection, what: String) {
        let rect = anchor.rect
        let geometry = "\(Self.rounded(rect.minX)),\(Self.rounded(rect.minY))"
            + " \(Self.rounded(rect.width))×\(Self.rounded(rect.height))"
        log.debug("""
        \(what, privacy: .public) anchor in \(selection.bundleID, privacy: .public): \
        source=\(String(describing: anchor.source), privacy: .public) \
        rect=\(geometry, privacy: .public) \
        reported=\(String(describing: selection.boundsSource), privacy: .public) \
        strategy=\(String(describing: selection.strategyUsed), privacy: .public)
        """)
    }

    /// `Int(_:)` traps on a NaN or out-of-range `CGFloat`, and AX is a source of
    /// both. A log line may never be the thing that crashes the app.
    private static func rounded(_ value: CGFloat) -> String {
        guard let whole = Int(exactly: value.rounded()) else { return "?" }
        return String(whole)
    }
}
