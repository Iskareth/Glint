//  Placement.swift — docs/DESIGN.md §8, as arithmetic with no windows in it.
//
//  Every rectangle here is in **AppKit screen points** (y up) and every popover
//  rectangle is the **visible** rect, never the window frame: the frame adds
//  `metric.shadowMargin` on each side, and the conversion happens once, at
//  `setFrame` time (DESIGN §6.4). Getting this wrong is invisible on one display
//  and badly wrong on a second, so the whole file is pure and unit-tested
//  against synthetic screens — including a flip and a multi-display case.

import CoreGraphics
import Foundation
import GlintCore

/// One display, reduced to what placement needs. `NSScreen` is not `Sendable`
/// and cannot be constructed in a test, so the math never sees one.
public struct ScreenGeometry: Sendable, Equatable {
    public let frame: CGRect
    /// Read at placement time and never cached (PLAN §4.8).
    public let visibleFrame: CGRect
    public let backingScaleFactor: CGFloat

    public init(frame: CGRect, visibleFrame: CGRect, backingScaleFactor: CGFloat = 2) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.backingScaleFactor = backingScaleFactor
    }
}

/// Which side of the anchor the popover ended up on. Decided once per popover
/// session and never changed while streaming (DESIGN §8.3 item 7).
public enum PopoverEdge: String, Sendable, Equatable {
    case below, above, trailing, leading

    /// Growth extends the pinned edge: top pinned when placed below, bottom
    /// pinned when flipped above.
    public var pinsTop: Bool { self != .above }
}

public enum LayoutDirectionToken: Sendable, Equatable {
    case leftToRight, rightToLeft
}

public struct PopoverPlacement: Sendable, Equatable {
    /// The visible popover rectangle, in AppKit screen points.
    public let visibleRect: CGRect
    public let edge: PopoverEdge
    public let screen: ScreenGeometry
    /// What the caller asked for. Smaller than `visibleRect.height` never
    /// happens; larger means the result area has to scroll (DESIGN §8.3 item 5).
    public let requestedHeight: CGFloat
    /// 50 % of the anchor screen's `visibleFrame` height (DESIGN §6.5).
    public var resultAreaCap: CGFloat {
        Tokens.Metric.resultAreaCap(visibleFrameHeight: screen.visibleFrame.height)
    }

    /// True when the placement could not give the content its full height and
    /// the result area must scroll instead.
    public var isHeightConstrained: Bool { visibleRect.height < requestedHeight - 0.5 }

    /// The window frame this visible rect needs, shadow margin included.
    public var windowFrame: CGRect { Placement.windowFrame(forVisibleRect: visibleRect) }

    public init(visibleRect: CGRect, edge: PopoverEdge, screen: ScreenGeometry, requestedHeight: CGFloat) {
        self.visibleRect = visibleRect
        self.edge = edge
        self.screen = screen
        self.requestedHeight = requestedHeight
    }
}

public enum Placement {
    // MARK: - Window frame ⇄ visible rect (DESIGN §6.4)

    /// A borderless transparent panel draws its shadow inside its own frame, so
    /// the frame is the visible rect expanded by `metric.shadowMargin`.
    /// The placement after the user dragged the popover to `frame` (M10a,
    /// DESIGN decision 318): the popover is where it was put — its size and
    /// the edge that stays still as it grows kept, on the screen it is now
    /// on — or nil when the window is where the placement already says, as
    /// it is after every move the controller made itself.
    public static func moved(_ placement: PopoverPlacement, toWindowFrame frame: CGRect,
                             screens: [ScreenGeometry]) -> PopoverPlacement?
    {
        let rect = visibleRect(forWindowFrame: frame)
        guard abs(rect.minX - placement.visibleRect.minX) > 0.5 || abs(rect.minY - placement.visibleRect.minY) > 0.5
        else { return nil }
        let moved = CGRect(origin: rect.origin, size: placement.visibleRect.size)
        let screen = screens.first { $0.frame.contains(CGPoint(x: moved.midX, y: moved.midY)) } ?? placement.screen
        return PopoverPlacement(visibleRect: moved, edge: placement.edge, screen: screen,
                                requestedHeight: placement.requestedHeight)
    }

    public static func windowFrame(forVisibleRect rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX - Tokens.Metric.shadowMarginSide,
            y: rect.minY - Tokens.Metric.shadowMarginBottom,
            width: rect.width + 2 * Tokens.Metric.shadowMarginSide,
            height: rect.height + Tokens.Metric.shadowMarginTop + Tokens.Metric.shadowMarginBottom
        )
    }

    /// The inverse, for hit-testing and for reading a frame back.
    public static func visibleRect(forWindowFrame frame: CGRect) -> CGRect {
        CGRect(
            x: frame.minX + Tokens.Metric.shadowMarginSide,
            y: frame.minY + Tokens.Metric.shadowMarginBottom,
            width: frame.width - 2 * Tokens.Metric.shadowMarginSide,
            height: frame.height - Tokens.Metric.shadowMarginTop - Tokens.Metric.shadowMarginBottom
        )
    }

    // MARK: - Target screen (DESIGN §8.3 item 1)

    /// The `NSScreen` whose `frame` contains the anchor's centre; else the
    /// screen under the pointer; else the main screen.
    public static func targetScreen(
        anchor: CGRect,
        screens: [ScreenGeometry],
        pointer: CGPoint?,
        mainScreen: ScreenGeometry?
    ) -> ScreenGeometry? {
        guard !screens.isEmpty else { return mainScreen }
        let centre = CGPoint(x: anchor.midX, y: anchor.midY)
        if let hit = screens.first(where: { $0.frame.contains(centre) }) { return hit }
        if let pointer, let hit = screens.first(where: { $0.frame.contains(pointer) }) { return hit }
        return mainScreen ?? screens[0]
    }

    // MARK: - Popover (DESIGN §8.3)

    /// Places the popover for an anchor and a content height.
    ///
    /// Order: below → flipped above → trailing → leading → below, clamped, with
    /// the result area shrinking to the available height.
    public static func popover(
        anchor: CGRect,
        contentHeight: CGFloat,
        screens: [ScreenGeometry],
        pointer: CGPoint? = nil,
        mainScreen: ScreenGeometry? = nil,
        width: CGFloat = Tokens.Metric.popoverWidth
    ) -> PopoverPlacement {
        let fallbackScreen = ScreenGeometry(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875)
        )
        let screen = targetScreen(
            anchor: anchor, screens: screens, pointer: pointer, mainScreen: mainScreen
        ) ?? fallbackScreen

        let margin = Tokens.Metric.screenMargin
        let gap = Tokens.Metric.anchorGap
        let visible = screen.visibleFrame.insetBy(dx: margin, dy: margin)

        let spaceBelow = (anchor.minY - gap) - visible.minY
        let spaceAbove = visible.maxY - (anchor.maxY + gap)

        // 2 and 3: below, flipped above.
        if contentHeight <= spaceBelow {
            let rect = CGRect(
                x: clampedX(centredOn: anchor.midX, width: width, in: visible),
                y: anchor.minY - gap - contentHeight,
                width: width, height: contentHeight
            )
            return PopoverPlacement(visibleRect: rect, edge: .below, screen: screen, requestedHeight: contentHeight)
        }
        if contentHeight <= spaceAbove, spaceAbove > spaceBelow {
            let rect = CGRect(
                x: clampedX(centredOn: anchor.midX, width: width, in: visible),
                y: anchor.maxY + gap,
                width: width, height: contentHeight
            )
            return PopoverPlacement(visibleRect: rect, edge: .above, screen: screen, requestedHeight: contentHeight)
        }

        // 4: the sides, vertically aligned to the anchor's top and clamped.
        let sideHeight = min(contentHeight, visible.height)
        let sideY = clampedY(topAt: anchor.maxY, height: sideHeight, in: visible)
        if anchor.maxX + gap + width <= visible.maxX {
            let rect = CGRect(x: anchor.maxX + gap, y: sideY, width: width, height: sideHeight)
            return PopoverPlacement(visibleRect: rect, edge: .trailing, screen: screen, requestedHeight: contentHeight)
        }
        if anchor.minX - gap - width >= visible.minX {
            let rect = CGRect(x: anchor.minX - gap - width, y: sideY, width: width, height: sideHeight)
            return PopoverPlacement(visibleRect: rect, edge: .leading, screen: screen, requestedHeight: contentHeight)
        }

        // 5: keep it below, clamp to the margins, let the result area shrink.
        let grantedHeight = max(0, min(contentHeight, max(spaceBelow, 0)))
        let rect = CGRect(
            x: clampedX(centredOn: anchor.midX, width: width, in: visible),
            y: max(visible.minY, anchor.minY - gap - grantedHeight),
            width: width, height: grantedHeight
        )
        return PopoverPlacement(visibleRect: rect, edge: .below, screen: screen, requestedHeight: contentHeight)
    }

    /// Re-targets an existing placement to a new content height without moving
    /// the pinned edge (DESIGN §8.3 item 7): growth extends the pinned edge and,
    /// when growth hits the margin, the result area scrolls instead of the
    /// window moving. The same edge stays pinned when a new turn shrinks it.
    /// Whether a placement describes a display that is no longer attached.
    ///
    /// A popover's whole geometry hangs off `placement.screen`: every height
    /// report re-clamps against that screen's `visibleFrame`, and the x is kept
    /// from the placement rather than recomputed. So when the display goes —
    /// unplugged, or asleep — AppKit relocates the *window* and leaves the
    /// *placement* describing somewhere that does not exist, and the popover
    /// then corrects itself toward a `visibleFrame` whose origin may be −1920.
    /// Nothing recovers, because every correction uses the same stale screen.
    ///
    /// Compared on the frame rather than on the whole value: `visibleFrame`
    /// changes on its own when the menu bar auto-hides or the Dock moves, and
    /// that is not a display disappearing.
    ///
    /// Pure, and takes the screen list, so the rule can be tested without
    /// unplugging a monitor.
    public static func isStale(_ placement: PopoverPlacement,
                               among screens: [ScreenGeometry]) -> Bool
    {
        !screens.contains { $0.frame == placement.screen.frame }
    }

    public static func resized(_ placement: PopoverPlacement, toHeight height: CGFloat) -> PopoverPlacement {
        let margin = Tokens.Metric.screenMargin
        let visible = placement.screen.visibleFrame.insetBy(dx: margin, dy: margin)
        let rect = placement.visibleRect

        if placement.edge.pinsTop {
            let top = rect.maxY
            let granted = max(0, min(height, top - visible.minY))
            return PopoverPlacement(
                visibleRect: CGRect(x: rect.minX, y: top - granted, width: rect.width, height: granted),
                edge: placement.edge, screen: placement.screen, requestedHeight: height
            )
        } else {
            let bottom = rect.minY
            let granted = max(0, min(height, visible.maxY - bottom))
            return PopoverPlacement(
                visibleRect: CGRect(x: rect.minX, y: bottom, width: rect.width, height: granted),
                edge: placement.edge, screen: placement.screen, requestedHeight: height
            )
        }
    }

    /// Re-clamps a recorded rectangle against the current `visibleFrame` — what
    /// re-showing the panel in Error after a failed verification needs
    /// (DESIGN §4.2).
    public static func reclamped(_ rect: CGRect, on screen: ScreenGeometry) -> CGRect {
        let visible = screen.visibleFrame.insetBy(
            dx: Tokens.Metric.screenMargin, dy: Tokens.Metric.screenMargin
        )
        let width = min(rect.width, visible.width)
        let height = min(rect.height, visible.height)
        let x = min(max(rect.minX, visible.minX), max(visible.maxX - width, visible.minX))
        let y = min(max(rect.minY, visible.minY), max(visible.maxY - height, visible.minY))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    // MARK: - Spark (DESIGN §8.2)

    /// The 32×32 spark **window** frame for an anchor.
    ///
    /// Preferred: the trailing-bottom corner of the anchor rectangle, offset
    /// +6 pt trailing and 4 pt down, so the glyph sits clear of the text and of
    /// the caret. From a mouse-up point: 8 pt down-trailing of that point.
    /// Clamped with 12 pt margins, flipping to the leading side when clamping
    /// would put it over the anchor. In right-to-left layouts it mirrors.
    public static func spark(
        anchor: AnchorRect,
        screens: [ScreenGeometry],
        pointer: CGPoint? = nil,
        mainScreen: ScreenGeometry? = nil,
        layoutDirection: LayoutDirectionToken = .leftToRight
    ) -> CGRect {
        let fallbackScreen = ScreenGeometry(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875)
        )
        let screen = targetScreen(
            anchor: anchor.rect, screens: screens, pointer: pointer, mainScreen: mainScreen
        ) ?? fallbackScreen
        let mirrored = layoutDirection == .rightToLeft
        let side = Tokens.Metric.sparkWindowSide
        let rect = anchor.rect

        let centre: CGPoint
        if anchor.source == .mouseUpPoint {
            let offset = Tokens.Metric.sparkMousePointOffset
            centre = CGPoint(
                x: mirrored ? rect.minX - offset : rect.maxX + offset,
                y: rect.minY - offset
            )
        } else {
            let dx = Tokens.Metric.sparkOffsetX
            let dy = Tokens.Metric.sparkOffsetY
            centre = CGPoint(
                x: mirrored ? rect.minX - dx : rect.maxX + dx,
                y: rect.minY - dy
            )
        }

        var frame = CGRect(
            x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side
        )

        let visible = screen.visibleFrame.insetBy(
            dx: Tokens.Metric.screenMargin, dy: Tokens.Metric.screenMargin
        )
        let clamped = clamp(frame, into: visible)
        // When clamping would drag the spark over the anchor rectangle, flip it
        // to the leading side instead of covering the user's text (DESIGN §3).
        if clamped != frame, clamped.intersects(rect) {
            // The flip clears the glyph itself, not just the window: the 32 pt
            // window is a hit target and may overlap, the 18 pt glyph may not
            // sit over the user's text (DESIGN §3, §8.2).
            let clearance = Tokens.Metric.sparkOffsetX + Tokens.Shape.sparkDiameter / 2
            let flippedCentreX = mirrored
                ? rect.maxX + clearance
                : rect.minX - clearance
            frame = CGRect(
                x: flippedCentreX - side / 2, y: frame.minY, width: side, height: side
            )
            return clamp(frame, into: visible)
        }
        return clamped
    }

    // MARK: - Helpers

    /// Horizontal clamp of DESIGN §8.3 item 6, expressed against the already
    /// inset rectangle.
    static func clampedX(centredOn midX: CGFloat, width: CGFloat, in visible: CGRect) -> CGFloat {
        let ideal = midX - width / 2
        let maxX = max(visible.maxX - width, visible.minX)
        return min(max(ideal, visible.minX), maxX)
    }

    static func clampedY(topAt top: CGFloat, height: CGFloat, in visible: CGRect) -> CGFloat {
        let ideal = top - height
        let maxY = max(visible.maxY - height, visible.minY)
        return min(max(ideal, visible.minY), maxY)
    }

    static func clamp(_ rect: CGRect, into visible: CGRect) -> CGRect {
        let x = min(max(rect.minX, visible.minX), max(visible.maxX - rect.width, visible.minX))
        let y = min(max(rect.minY, visible.minY), max(visible.maxY - rect.height, visible.minY))
        return CGRect(x: x, y: y, width: rect.width, height: rect.height)
    }
}
