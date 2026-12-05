//  MenuBarIcon.swift — the three menu-bar images of DESIGN §1.
//
//  The menu-bar item is a `MenuBarExtra` in the app target, but its image is
//  pixels and belongs here, for two reasons:
//
//    · **`badge.fill` is not an SF Symbol** — `NSImage(systemSymbolName:)`
//      returns nil for it on macOS 15.7.7 (measured on the dev machine,
//      DESIGN §1). The needs-attention state is therefore the mark composed with
//      a 5 pt filled dot inside one template image, and because a template image
//      is tinted by the system that state is carried by the dot's **shape**,
//      never by colour (DESIGN §10, colour independence).
//    · The glyph is **`GlintMark`, not `sparkle`**: Glint's own mark, as a
//      **template** image, so it is the mark's pure silhouette — no light, no
//      glow — while the spark, the capsule, the Welcome badge and the app icon
//      draw the same path with their own fill. One path, so they cannot drift
//      apart.
//
//      **Confirmed by the owner on 2026-10-10** (M6a, O4: "the menu bar keeps
//      Glint's own mark, as a template image"), and the mark became G3·2b with
//      M10a (2026-11-17): the orbit and its star, in a 16.9 pt rectangle on the 18 pt
//      canvas, drawn at the optical size of the screen it lands on — on a 1x
//      menu bar the stroke thickens and the gap round the star widens
//      (`MarkOptics`). In the attention state a dot of r 2.5 sits in the
//      top-trailing corner, over the G's open mouth.

import AppKit
import SwiftUI

public enum MenuBarIcon {
    /// The only visual states the menu-bar item has (DESIGN §1).
    public enum State: Sendable, Hashable {
        case normal
        /// The spark is paused: the same glyph at 40 % opacity.
        case paused
        /// Something needs the user's attention — no engine, invariants failed
        /// (PLAN M6a).
        case needsAttention
    }

    /// 40 % opacity for the paused state (DESIGN §1).
    public static let pausedOpacity: CGFloat = 0.4

    /// The status-item glyph size. `NSStatusItem` wants roughly 18 pt of art in
    /// a 22 pt bar (DESIGN §1); the mark is 0.94 of its width
    /// (`MarkSurface.menuBar`).
    public static let glyphSize: CGFloat = 18

    /// The canvas every state is drawn on. **One size for all three**, which is
    /// the point: `NSStatusItem` sizes and centres itself on the image, so a
    /// canvas that grew for the attention state made the item 2.5 pt wider and
    /// slid the mark about 1.25 pt down-and-leading — every neighbouring
    /// menu-bar item shuffled and the glyph jiggled, for a state change that is
    /// meant to be "a dot appears". 18 pt also sits properly in a 22 pt bar,
    /// where the old 20.5 pt did not.
    @MainActor
    public static var canvasSize: CGSize { CGSize(width: glyphSize, height: glyphSize) }

    /// Where the attention dot sits inside the canvas, in the same y-down
    /// coordinates the image is drawn in.
    ///
    /// The **top-trailing** corner (`MarkGeometry.attentionCorner`). The G
    /// opens at its top-trailing quarter — the stroke ends at the top terminal
    /// and comes back in as the bar below it — and that corner of the canvas
    /// is the only one where a 5 pt dot keeps a 1 pt gap from the ink: in the
    /// other three the ring reaches to within half a point of the canvas's
    /// edge. A badge conventionally sits at a trailing corner too.
    /// `theAttentionDotSitsInTheGsOpenCorner` measures all four at 1x and 2x
    /// rather than trusting this comment.
    @MainActor
    public static var dotRect: CGRect {
        let dot = Tokens.Metric.menuBarDot
        return CGRect(x: canvasSize.width - dot, y: 0, width: dot, height: dot)
    }

    /// The mark's ink box inside the canvas: `MarkSurface.menuBar`, centred.
    @MainActor
    public static var markRect: CGRect {
        MarkSurface.menuBar.markRect(on: canvasSize.width)
    }

    /// Builds the image for a state, as a **template** image so the system tints
    /// it for light, dark and menu-highlight.
    ///
    /// Drawn flipped, so the mark is written in the same y-down coordinates as
    /// `GlintMark` draws in SwiftUI — otherwise the menu bar would carry a
    /// vertically mirrored mark, its star below the bar and the dot at the
    /// bottom. `SparkIconTests.theMenuBarImageIsDrawnTheRightWayUp` draws the
    /// image itself and catches that (M6a review, finding 18).
    ///
    /// **The optical size is chosen as it is drawn.** AppKit calls the drawing
    /// handler once per representation it needs, with the device scale in the
    /// context's transform, so a 1x menu bar gets the 1x optics (the stroke
    /// thickened, the gap widened) and a Retina one the 2x
    /// (`MarkOptics.forMark(in:scale:)`).
    ///
    /// The three states differ in exactly two ways: the ink's alpha, and
    /// whether the dot is drawn. Nothing else moves.
    @MainActor
    public static func image(_ state: State) -> NSImage? {
        let rect = markRect
        let image = NSImage(size: canvasSize, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let transform = context.userSpaceToDeviceSpaceTransform
            let scale = max(hypot(transform.a, transform.b), 1)
            let optics = MarkOptics.forMark(in: rect, scale: scale)

            // The silhouette: the orbit and the star in one ink (a template
            // keeps no light).
            context.addPath(GlintMark(.ink, optics: optics).path(in: rect).cgPath)
            // Alpha is all a template image keeps, so "paused" is 40 % alpha in
            // the ink itself.
            context.setFillColor(gray: 0, alpha: state == .paused ? pausedOpacity : 1)
            context.fillPath()

            if state == .needsAttention {
                // A filled dot in the same template image: shape, not colour
                // (DESIGN §1, §10). The separation is geometric — see
                // `dotRect` — and `SparkIconTests` asserts the clearance.
                context.setFillColor(gray: 0, alpha: 1)
                context.fillEllipse(in: dotRect)
            }
            return true
        }
        image.isTemplate = MarkSurface.menuBar.isTemplate
        return image
    }
}
