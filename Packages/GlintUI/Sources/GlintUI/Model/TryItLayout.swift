//  TryItLayout.swift — where the practice email opens (M6a, D29).
//
//  The helper's window opens **beside** the companion window when the screen
//  has room for it — on the trailing side first, then the leading — so the
//  checklist stays readable while the user works in the email. With no room
//  on either side (a 1440 pt laptop with the window centred), it overlaps the
//  companion's **trailing half**, which leaves the checklist's start — the
//  leading half of the window — in view. Either way it is kept inside
//  the screen's visible frame (no menu bar, no Dock), and on whole points, so
//  it sits on the pixel grid at 1× and at 2× alike.
//
//  Everything is in AppKit's global screen coordinates — origin at the
//  bottom-left of the main display, y up — which is what `NSWindow.frame`
//  and `NSScreen.visibleFrame` use and what the helper's `--frame` takes.

import CoreGraphics

public enum TryItLayout {
    /// The practice window's size: room for four short paragraphs at the
    /// system's 13 pt without scrolling.
    public static let size = CGSize(width: 500, height: 360)
    /// Between the companion window and the practice window beside it.
    public static let gap: CGFloat = 20
    /// The room a side needs for the practice window to sit beside the
    /// companion: the gap and the window.
    public static var room: CGFloat { gap + size.width }

    /// The practice window's frame for a companion window at `window` on a
    /// screen whose visible frame is `screen`.
    public static func frame(screen: CGRect, window: CGRect) -> CGRect {
        let width = min(size.width, screen.width).rounded(.down)
        let height = min(size.height, screen.height).rounded(.down)
        let x: CGFloat
        if screen.maxX - window.maxX >= room {
            x = window.maxX + gap
        } else if window.minX - screen.minX >= room {
            x = window.minX - gap - width
        } else {
            x = window.midX
        }
        // Top edges level with each other.
        let y = window.maxY - height
        return clamped(CGRect(x: x, y: y, width: width, height: height), to: screen)
    }

    /// `frame` (of whole-point size) moved, never resized, so all of it is
    /// inside `screen`, on whole points.
    static func clamped(_ frame: CGRect, to screen: CGRect) -> CGRect {
        CGRect(x: snapped(frame.minX, from: screen.minX, to: screen.maxX - frame.width),
               y: snapped(frame.minY, from: screen.minY, to: screen.maxY - frame.height),
               width: frame.width, height: frame.height)
    }

    /// The whole point nearest `value` inside `low…high`; when a fractional
    /// edge leaves no whole point there, the one nearest the range.
    static func snapped(_ value: CGFloat, from low: CGFloat, to high: CGFloat) -> CGFloat {
        let nearest = min(max(value, low), high).rounded()
        if nearest < low { return low.rounded(.up) <= high ? low.rounded(.up) : nearest }
        if nearest > high { return high.rounded(.down) >= low ? high.rounded(.down) : nearest }
        return nearest
    }

    /// The helper's `--frame` argument: `x,y,w,h` in whole points.
    public static func argument(_ frame: CGRect) -> String {
        [frame.minX, frame.minY, frame.width, frame.height].map { String(Int($0.rounded())) }.joined(separator: ",")
    }
}
