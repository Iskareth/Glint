//  Spotlight.swift — the bare bar's and the grown card's geometry, and the
//  rules the shell runs, as values (M10a lane P1; the plan's §1 steps 1–5;
//  DESIGN decisions 314–319).
//
//  The numbers are the glass probe's (`GlintUIDemo --glass-probe` on branch
//  `glass-probe`, v3), which the owner ran three times and approved on
//  2026-11-23: a 48 pt bar with a 24 pt radius, two 48 pt beads 10 pt apart
//  that pinch off its end, a 30 pt memory bead at its far end, lists 284 pt
//  wide 10 pt below it, and the card's 22 pt radius with the icons small in
//  its top corner. Every row that holds text scales with Glint's text size
//  (`PopoverLayout.scaledRow`, decision 306); widths do not.
//
//  The rules here are the ones a view would otherwise hold — when the beads
//  are out, what the edge light does, where a list sits, what the panel
//  takes clicks on — so each is a tested value (CLAUDE.md pattern 2) and the
//  views only run them.

import CoreGraphics
import Foundation
import GlintCore

public enum SpotlightMetric {
    // MARK: The bar

    /// The bar's height with one line in its field, at 100 %.
    public static let barHeight: CGFloat = 48
    public static let barRadius: CGFloat = 24
    /// The field's leading inset, and the capture button's trailing one.
    public static let rowLeading: CGFloat = 14
    public static let rowTrailing: CGFloat = 9
    /// The capture button inside the bar's trailing edge, and its gap.
    public static let captureWidth: CGFloat = 26
    public static let captureGap: CGFloat = 2

    /// The bar's height for `lines` of its field at `scale`: 48 pt, and 20 pt
    /// a line to three, as the capsule grew (DESIGN §6.5).
    public static func barHeight(lines: Int, scale: TextScale = .standard) -> CGFloat {
        let clamped = min(max(lines, 1), Tokens.Metric.maxCapsuleLines)
        return PopoverLayout.scaledRow(barHeight + CGFloat(clamped - 1) * Tokens.Shape.capsuleLineStep, by: scale)
    }

    // MARK: The beads (model & effort, past conversations)

    public static let bead: CGFloat = 48
    public static let beadGap: CGFloat = 10
    /// A bead tucked inside the bar's end is drawn at 70 % (the study).
    public static let tuckedScale: CGFloat = 0.7
    /// Glass shapes closer than this blend into one: smaller than every gap
    /// at rest, so the beads stand apart and bridge only while they move.
    public static let glassSpacing: CGFloat = 8
    /// The beads' glyph and the memory bead's.
    public static let beadGlyph: CGFloat = 16
    public static let memoryGlyph: CGFloat = 12

    /// The bar's width at rest: the popover's, less the memory bead's room
    /// while a note goes along.
    public static func restWidth(hasMemoryIcon: Bool) -> CGFloat {
        Tokens.Metric.popoverWidth - (hasMemoryIcon ? Tokens.Metric.memoryIconReserve : 0)
    }

    /// The bar's width with the beads out: it gives up their room.
    public static func barWidth(beadsOut: Bool, hasMemoryIcon: Bool) -> CGFloat {
        restWidth(hasMemoryIcon: hasMemoryIcon) - (beadsOut ? 2 * (bead + beadGap) : 0)
    }

    /// Bead `index`'s centre, in the bar row's own space: out beside the
    /// bar's end, or tucked inside it.
    public static func beadCenterX(_ index: Int, out: Bool, hasMemoryIcon: Bool) -> CGFloat {
        let collapsed = barWidth(beadsOut: true, hasMemoryIcon: hasMemoryIcon)
        guard out else { return collapsed - bead - 6 + bead / 2 }
        return collapsed + beadGap + CGFloat(index) * (bead + beadGap) + bead / 2
    }

    /// The memory bead's centre: at the popover's far end.
    public static var memoryCenterX: CGFloat {
        Tokens.Metric.popoverWidth - Tokens.Metric.memoryIconSize / 2
    }

    // MARK: The pieces below and above the bar

    /// Between two pieces of glass — the bar, a list, the history, a notice,
    /// the preview — more than `glassSpacing`, so they never blend.
    public static let pieceGap: CGFloat = 10
    public static let pieceRadius: CGFloat = 16
    /// A notice, the preview and the history inside their glass.
    public static let piecePadV: CGFloat = 8
    /// The act footer under the bar: one line, as the card's footer.
    public static var promptFooterHeight: CGFloat { Tokens.Metric.footerHeight }

    // MARK: The card

    public static let cardRadius: CGFloat = 22
    /// The corner: the icons small, and Pin, in a row of their own at the
    /// card's top, so no line of the conversation runs under them.
    public static let miniSize: CGFloat = 26
    public static let miniSpacing: CGFloat = 2
    public static let cornerPad: CGFloat = 3
    public static let cornerTop: CGFloat = 8
    public static let cornerTrailing: CGFloat = 10
    public static var cornerHeight: CGFloat { miniSize + 2 * cornerPad }
    /// The corner row: its top inset and the corner.
    public static var cornerRowHeight: CGFloat { cornerTop + cornerHeight }
    /// With nothing in the corner, the conversation starts this far down.
    public static let cardTopInset: CGFloat = 12
    /// Below the conversation, the field — or, with none, the card's end.
    public static let fieldPadTop: CGFloat = 2
    public static let cardBottomInset: CGFloat = 10
    /// An open list in the card sits under the corner, against its trailing
    /// edge, where the probe put it.
    public static let listInCardGap: CGFloat = 6
}

// MARK: - The beads, as a rule

/// When the two icons are out beside the bar (the plan's §1 steps 2 and 3):
/// once the pointer moves, until the first letter is typed — and always
/// while the keyboard is on one of them or a list one of them opened is up.
/// Only in Prompt; in the card they sit in its corner.
public enum SpotlightBeads {
    public static func areOut(
        state: PopoverState,
        pointerMoved: Bool,
        fieldHasText: Bool,
        focus: FocusTarget,
        listKind: PanelList.Kind?
    ) -> Bool {
        guard state == .prompt else { return false }
        if case .icon = focus { return true }
        if let listKind, listKind == .modelEffort || listKind == .conversations { return true }
        return pointerMoved && !fieldHasText
    }

    /// How far the pointer must move, in points, before it counts.
    public static let pointerThreshold: CGFloat = 2
    /// The bar settles under the pointer it opened at before a movement
    /// counts (the probe's 250 ms).
    public static let pointerSettle: TimeInterval = 0.25
}

// MARK: - The edge light, as a rule

/// The light along the bar's or the card's edge (DESIGN decision 308): one
/// faint sweep when the popover opens, a turn every 2.2 s while Claude works
/// — the one moving indicator — a still faint line under Reduce Motion, and
/// nothing at all while the panel is hidden (M6b) or Claude is idle.
public enum EdgeLightPhase: Sendable, Equatable {
    case off
    /// The open's one sweep, 500 ms.
    case sweep
    /// Turning while Claude works.
    case turning
    /// Reduce Motion while Claude works: a faint line that does not move.
    case still

    public static func make(working: Bool, sweeping: Bool, reduceMotion: Bool, onScreen: Bool) -> EdgeLightPhase {
        guard onScreen else { return .off }
        if working { return reduceMotion ? .still : .turning }
        if sweeping, !reduceMotion { return .sweep }
        return .off
    }

    /// The per-frame clock runs only while the light turns (`MotionBudgetGrepTests`).
    public var isMoving: Bool { self == .turning }
}

// MARK: - The panel's clickable pieces

public extension PopoverLayout {
    /// Where the popover takes clicks, in the visible rect's own space (top
    /// left, y down): the bar's row and every piece of glass in Prompt —
    /// never the transparent gaps between them or beside a list, which
    /// belong to the app behind (DESIGN §6.4) — and **nil, the whole visible
    /// rect**, once it has grown into the card, or in the notice and card
    /// layouts. The card is one glass as tall as the panel was placed:
    /// counted here, an answer is the 20 pt it is before it has been laid
    /// out, so the region stopped above the lower answer, the footer's Stop,
    /// the field and card B's Approve, which took no click (the lane P1
    /// review's K2).
    @MainActor
    static func hitRegions(for model: SessionModel, rows: Rows) -> [CGRect]? {
        let width = Tokens.Metric.popoverWidth
        guard model.state == .prompt, rows.capsuleLines > 0 else { return nil }
        let metric = SpotlightMetric.self
        let scale = rows.textScale
        var regions: [CGRect] = []
        var y: CGFloat = 0
        if rows.noticeRow {
            let piece = noticePieceHeight(scale)
            regions.append(CGRect(x: 0, y: y, width: width, height: piece))
            y += piece + metric.pieceGap
        }
        if rows.previewRowHeight > 0 {
            let piece = rows.previewRowHeight + 2 * metric.piecePadV
            regions.append(CGRect(x: 0, y: y, width: width, height: piece))
            y += piece + metric.pieceGap
        }
        let bar = metric.barHeight(lines: rows.capsuleLines, scale: scale)
        regions.append(CGRect(x: 0, y: y, width: width, height: bar))
        y += bar
        if rows.listHeight > 0 {
            y += metric.pieceGap
            regions.append(CGRect(x: width - SpotlightListLayout.width, y: y,
                                  width: SpotlightListLayout.width, height: rows.listHeight))
            y += rows.listHeight
        }
        if rows.historyRows > 0 {
            y += metric.pieceGap
            let piece = historyPieceHeight(rows)
            regions.append(CGRect(x: 0, y: y, width: width, height: piece))
            y += piece
        }
        if rows.promptFooter {
            y += metric.pieceGap
            regions.append(CGRect(x: 0, y: y, width: width, height: metric.promptFooterHeight))
        }
        return regions
    }

    /// A notice in Prompt, inside its own glass.
    static func noticePieceHeight(_ scale: TextScale) -> CGFloat {
        scaledRow(Tokens.Metric.noticeRowHeight, by: scale) + 2 * SpotlightMetric.piecePadV
    }

    /// The history below the bar, inside its own glass.
    static func historyPieceHeight(_ rows: Rows) -> CGFloat {
        let metric = Tokens.Metric.self
        return 2 * SpotlightMetric.piecePadV
            + CGFloat(rows.historyGroupLabels) * metric.panelListLabelHeight
            + CGFloat(min(rows.historyRows, metric.historyMaxVisibleRows)) * metric.historyRowHeight
            + 2 * ScrolledRowRing.room
    }
}
