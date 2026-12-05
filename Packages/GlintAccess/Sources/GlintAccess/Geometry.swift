//  Geometry.swift — accessibility rectangles into AppKit screen points.
//
//  DESIGN §8.1: AX bounds arrive in Quartz coordinates, top-left origin of the
//  **primary** display. The conversion is
//
//      y_appkit = NSScreen.screens[0].frame.maxY - (y_quartz + height)
//
//  — the primary screen's full frame, never the anchor screen's and never
//  `visibleFrame`. Getting it wrong is invisible on one display and badly wrong
//  on a second one, which is why it is a pure function with a seam in front of
//  the screen list and unit tests with multi-display fixtures.

import AppKit
import CoreGraphics
import Foundation

/// The only thing the flip needs to know about the display arrangement.
///
/// The requirement is `@MainActor` **in the protocol**, not only in the
/// implementation: `NSScreen.screens` is AppKit state, the reader that needs it
/// is an actor on a background serial queue, and the SDK type carries no
/// annotation that would have caught the mistake. Stating it here is what makes
/// the constraint visible to a fake and to the compiler — a caller on the
/// reader's executor now has to `await`, and the read happens on the main actor
/// where it belongs.
public protocol ScreenGeometry: Sendable {
    /// `NSScreen.screens[0].frame.maxY` — the primary display's full frame,
    /// read fresh every time (PLAN §4.8: never cached).
    @MainActor func primaryFrameMaxY() -> CGFloat
}

public struct SystemScreenGeometry: ScreenGeometry {
    public init() {}

    @MainActor public func primaryFrameMaxY() -> CGFloat {
        NSScreen.screens.first?.frame.maxY ?? 0
    }
}

public enum Geometry {
    /// Quartz (top-left origin, primary display) → AppKit screen points.
    public static func flipToAppKit(_ rect: CGRect, primaryFrameMaxY: CGFloat) -> CGRect {
        CGRect(x: rect.origin.x,
               y: primaryFrameMaxY - (rect.origin.y + rect.height),
               width: rect.width,
               height: rect.height)
    }

    /// A zero-**width** rect with a real height is the collapsed caret of
    /// Compose mode and a perfectly good anchor, so it must not be rejected
    /// here. Only rects with no height, a non-finite origin or absurd
    /// dimensions are unusable.
    ///
    /// `rect.width` and `rect.height` are the *standardised* dimensions and are
    /// therefore always positive; a negative size — which is what a confused app
    /// reports — is only visible through `rect.size`, so that is what is checked.
    public static func looksUsable(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.size.width.isFinite && rect.size.height.isFinite
            && rect.size.width >= 0 && rect.size.height > 0
            && rect.size.width < 20000 && rect.size.height < 20000
    }

    /// The last link of the anchor chain (PLAN §4.6 step 7) is the *centre* of
    /// the front window, expressed as a 1×1 rect so the caller cannot mistake
    /// it for a selection rectangle.
    public static func centrePoint(of rect: CGRect) -> CGRect {
        CGRect(x: rect.midX, y: rect.midY, width: 1, height: 1)
    }

    /// A rectangle taller than this covers more than one line of text.
    ///
    /// **Reasoned, not measured.** There is no way to ask an application for
    /// its line height, and `docs/APP-COMPAT.md` records none — so this is a
    /// constant with an argument behind it rather than a number off a spike
    /// run: ordinary UI and web text runs 13–17 pt, which is a 16–20 pt line
    /// box, and 30 pt is roughly 1.5 of the top of that range.
    ///
    /// The two failure modes are deliberately asymmetric. Calling a genuine
    /// single line "multi-line" costs a precise rectangle and falls back to the
    /// mouse-up point, which is beside the text by construction. Calling a
    /// multi-line union "single line" is the owner's M1 report — the spark at
    /// the far right of the window. So the threshold sits low.
    public static let multiLineHeight: CGFloat = 30

    /// Whether a **selection** rectangle describes one run of text, so that its
    /// trailing edge really is the end of the selection.
    ///
    /// `Placement.spark` anchors at `anchor.maxX` (DESIGN §8.2). A selection
    /// spanning several lines answers a **union** rectangle covering all of
    /// them, whose right-hand edge is the widest line's end — in Slack, the
    /// right edge of the message column, which is what put the spark at the far
    /// right of the window (owner report, M1). A single-line rectangle has no
    /// such problem: its trailing edge *is* where the text stops, whatever the
    /// rectangle's width.
    public static func isSingleLine(_ rect: CGRect) -> Bool {
        rect.size.height <= multiLineHeight
    }

    /// Whether an **element frame** is plausibly a run of text, so that its
    /// trailing edge is near the text rather than at the edge of a container.
    ///
    /// Two independent ways a frame fails to be one, and both are needed. A
    /// full-height message group fails the line test; a full-width row fails
    /// the width test. The width ratio alone was not enough for the app that
    /// prompted it: Slack's message column is about 79 % of a 1440 pt window
    /// once the sidebar is taken off, so a full-width row passed a 0.9 ratio
    /// and the spark still landed at the right-hand edge.
    ///
    /// A frame that fails this is still a perfectly good *point*; it is only
    /// useless as a rectangle. With no container to compare against, only the
    /// line test is applied.
    public static func looksLikeTextRun(_ rect: CGRect, inWindow window: CGRect?) -> Bool {
        guard isSingleLine(rect) else { return false }
        guard let window, window.size.width > 0 else { return true }
        return rect.size.width < window.size.width * 0.9
    }

    // MARK: - Is a single-line rectangle's trailing edge the end of the text?

    /// Whether the gesture that produced a selection corroborates the trailing
    /// edge of the rectangle the app reported for it.
    ///
    /// `isSingleLine` answers "is this one run of text", which the M1 round-one
    /// fix treated as "so its trailing edge is where the text stops". Notes
    /// falsifies that: a double or triple click selects the whole line
    /// *including its line break*, and the rectangle it answers spans the text
    /// column — one line tall, and empty from the last word to its right-hand
    /// edge (owner report, M1 round 2).
    ///
    /// The pointer is what tells the two apart for free — but only for the one
    /// gesture whose end point *is* the selection's end point. At the mouse-up
    /// of a **drag** the pointer is the boundary the user took the selection
    /// to, and the spark waits 300 ms of pointer rest before it appears
    /// (`motion.sparkDwell`), so the point is fresh, not stale: a pointer
    /// sitting at the rectangle's trailing edge is proof that the text reaches
    /// it. For every other gesture the pointer is somewhere *inside* the
    /// selection and proves nothing about its trailing edge, which is what
    /// `PointerEvidence` says and what this function now requires.
    public enum TrailingEdge: Sendable, Equatable {
        /// The gesture ended at (or past) the rectangle's trailing edge — the
        /// ordinary drag-select. The rectangle is tight there.
        case corroborated
        /// The gesture ended on this line but well short of the trailing edge,
        /// or it was never an endpoint to begin with (a double or triple
        /// click, a selection ending in a line break). Whatever lies between
        /// the pointer and the trailing edge is unaccounted for.
        case short
        /// No pointer at all (a keyboard selection, or the hotkey), or a
        /// pointer that is not on this rectangle and so is not describing this
        /// selection.
        case unrelated
    }

    /// What the pointer at the mouse-up point is evidence **of**.
    ///
    /// Round two of the M1 gate turned on this distinction. `trailingEdge` read
    /// a pointer near `rect.maxX` as "the glyphs reach the edge", and that
    /// inference is only valid for a drag, where the mouse-up point is by
    /// construction the selection's endpoint. Two ordinary ways to make a
    /// selection break it:
    ///
    /// - a **double or triple click** selects the word or the line *around* the
    ///   click, so the click point is not an endpoint at all. Clicking past the
    ///   end of a short Notes line to select it puts the pointer in the blank
    ///   tail of the column, within `trailingTolerance` of a trailing edge that
    ///   is hundreds of points past the last word — the owner's M1 round-2
    ///   report, exactly;
    /// - a selection that **ends in a line break** has an empty trailing region
    ///   by construction, whatever the pointer did: the break is filled out to
    ///   the column's edge, so even a genuine drag endpoint sits in empty space.
    ///
    /// Both collapse to the same statement — this pointer cannot speak for the
    /// trailing edge — so they are one value, and the reader downgrades to it
    /// rather than ever upgrading away from it.
    public enum PointerEvidence: String, Sendable, Equatable {
        /// A drag over a selection that does not end in a line break: the
        /// pointer is the selection's own endpoint.
        case selectionEndpoint
        /// Anything else: the pointer is somewhere inside the selection, and
        /// where the selection *ends* has to be measured rather than inferred.
        case insideTheSelection
    }

    /// How far short of the trailing edge the pointer may sit and still
    /// corroborate it.
    ///
    /// Scaled by the line height rather than fixed, so it means the same thing
    /// in 11 pt body text and a 40 pt heading, with a floor for the small
    /// sizes. A drag lands within half a character of the boundary it selects
    /// to, and word-granularity drag (what a drag after a double click does in
    /// an `NSTextView`) can leave the pointer a word behind — roughly one and a
    /// half line heights. Below that gap nobody would call the spark "a long
    /// way from any text"; above it the rectangle has to be checked.
    public static func trailingTolerance(for rect: CGRect) -> CGFloat {
        max(24, rect.size.height * 1.5)
    }

    /// `evidence` is deliberately not defaulted: every caller has to say what
    /// its pointer is, because the answer that costs the owner a misplaced
    /// spark is the one this function used to assume.
    public static func trailingEdge(of rect: CGRect, pointer: CGPoint?,
                                    evidence: PointerEvidence) -> TrailingEdge
    {
        guard let pointer, pointer.x.isFinite, pointer.y.isFinite else { return .unrelated }
        let tolerance = trailingTolerance(for: rect)
        // Half a line above and below: a click anywhere in the line box is on
        // the line, and the reported box is sometimes tighter than the one the
        // user aims at. A full line each way would reach the neighbours.
        let band = rect.insetBy(dx: 0, dy: -rect.size.height / 2)
        guard pointer.y >= band.minY, pointer.y <= band.maxY else { return .unrelated }
        guard pointer.x >= rect.minX - tolerance else { return .unrelated }
        // `.short` rather than `.unrelated` for a pointer that cannot
        // corroborate: it is still on this line and still where the user's
        // attention is, so it remains the honest last resort — which is the
        // Slack placement the owner asked for by name. What it may no longer do
        // is certify a trailing edge nobody measured.
        guard evidence == .selectionEndpoint else { return .short }
        if pointer.x >= rect.maxX - tolerance { return .corroborated }
        return .short
    }

    /// Whether a rectangle measured for part of a selection describes the same
    /// line as the selection's own rectangle.
    ///
    /// The guard on the trailing-glyph probe: an app that answers the bounds of
    /// a trailing line break with the *next* line's rectangle, or with the
    /// extra line fragment below the text, is rejected here rather than
    /// trimming the anchor to a line the user did not select.
    public static func isOnSameLine(_ probe: CGRect, as rect: CGRect) -> Bool {
        let band = rect.insetBy(dx: 0, dy: -rect.size.height / 2)
        return probe.midY >= band.minY && probe.midY <= band.maxY
    }

    /// A single-line selection rectangle, trimmed to where its glyphs actually
    /// stop — or `nil` when the measurement is not usable.
    ///
    /// Returning the rectangle **unchanged** when the glyphs reach its trailing
    /// edge is the point of the `nil`/`rect` distinction: a probe that answers
    /// is authoritative either way, so "the text does reach the edge" is a
    /// result, not a failure, and the caller must not then fall back to the
    /// pointer.
    public static func trimmedToGlyphEnd(_ rect: CGRect, glyphEndX: CGFloat) -> CGRect? {
        guard glyphEndX.isFinite, glyphEndX > rect.minX else { return nil }
        guard glyphEndX < rect.maxX else { return rect }
        return CGRect(x: rect.minX, y: rect.minY,
                      width: glyphEndX - rect.minX, height: rect.size.height)
    }

    /// The bottom-leading corner of a rectangle as a 1×1 rect.
    ///
    /// Where a multi-line selection degrades to when there is no mouse-up point
    /// either: inside the text column and on the selection's last line, rather
    /// than at the trailing edge of a union rectangle. AppKit y grows upward,
    /// so `minY` is the bottom.
    public static func bottomLeadingPoint(of rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: rect.minY, width: 1, height: 1)
    }

    /// The mouse-up point, already in AppKit points (`NSEvent.mouseLocation`),
    /// as a 1×1 rect.
    public static func point(_ point: CGPoint) -> CGRect {
        CGRect(x: point.x, y: point.y, width: 1, height: 1)
    }
}
