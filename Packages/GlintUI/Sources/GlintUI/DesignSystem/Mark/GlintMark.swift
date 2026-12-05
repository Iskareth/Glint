//  GlintMark.swift — the mark as a SwiftUI `Shape`, and the lit mark.

import SwiftUI

/// Glint's mark, flat: the G3·2b orbit and its star (`MarkGeometry`), fitted to
/// whatever rectangle it is asked for, in one ink.
///
/// One path for every flat surface — the spark's glyph and the capsule's
/// (`SparkGlyph`), the menu bar's template image (`MenuBarIcon`) and the
/// companion's rail — so they cannot drift apart; the lit surfaces
/// (`LitMark`: the app icon, the Welcome badge) fill the same parts. A `Shape`
/// rather than an `Image`: a path has no bundle, no rendering mode and no
/// vendor, and at 16–24 pt it is the difference between a crisp mark and a
/// resampled one.
///
/// **The optical size.** Give it the screen's `displayScale` and it draws the
/// optics for the width it is fitted to (`MarkOptics.forMark(in:scale:)`): a
/// spark on a 1x screen thickens its stroke, the same spark on a Retina screen
/// draws the master. Without one it draws `optics`, the master by default.
public struct GlintMark: Shape {
    public var part: MarkPart
    public var optics: MarkOptics
    /// Device pixels a point, when the optics should follow the size drawn.
    public var displayScale: CGFloat?

    public init(_ part: MarkPart = .ink, optics: MarkOptics = .master) {
        self.part = part
        self.optics = optics
        displayScale = nil
    }

    public init(_ part: MarkPart = .ink, displayScale: CGFloat) {
        self.part = part
        optics = .master
        self.displayScale = displayScale
    }

    /// The optics this shape draws in `rect`.
    public func optics(in rect: CGRect) -> MarkOptics {
        guard let displayScale else { return optics }
        return .forMark(in: rect, scale: displayScale)
    }

    public func path(in rect: CGRect) -> Path {
        MarkGeometry.path(part, in: rect, optics: optics(in: rect))
    }
}

/// **The lit treatment** of G3·2b lit, value for value: the light falls from
/// the far side to the near side, and the star glows.
public enum MarkLight {
    /// The far side's grey, the middle's and the near side's white, down the
    /// ring from its top to its bottom (`MarkGeometry.ringBounds`), the middle
    /// at 0.55: `#80828C` → `#DCDDE2` → `#FFFFFF`, the pick's own values
    /// (mark3.js's LIT). **The two greys are cool** — 12/255 and 6/255 bluer
    /// than red, a steel cast at a hue of about 231° — where PLAN §4.9's M10a
    /// says "strictly monochrome"; the owner keeps the pick's greys or takes
    /// the neutral greys of the same luminance, `#828282` and `#DDDDDD`
    /// (OWNER-CHECKS 649). Kept as picked until he says.
    public static let far = (red: 0x80, green: 0x82, blue: 0x8C)
    public static let mid = (red: 0xDC, green: 0xDD, blue: 0xE2)
    public static let near = (red: 0xFF, green: 0xFF, blue: 0xFF)
    public static let midLocation: CGFloat = 0.55

    /// The glow behind the star: white, 0.55 at the star's centre fading to
    /// nothing at 1.25 × the star's 32 — a 40-unit radius.
    public static let glowOpacity: Double = 0.55
    public static let glowRadius: CGFloat = 1.25 * MarkGeometry.starRadius.vertical

    /// The light's three stops.
    public static var stops: [Gradient.Stop] {
        [.init(color: colour(far), location: 0),
         .init(color: colour(mid), location: midLocation),
         .init(color: colour(near), location: 1)]
    }

    static func colour(_ value: (red: Int, green: Int, blue: Int)) -> Color {
        Color(red: Double(value.red) / 255, green: Double(value.green) / 255, blue: Double(value.blue) / 255)
    }
}

/// The mark with its light: the orbit filled with the light from the far side
/// to the near side, the glow, then the white star in front — the sketch's
/// four layers in the sketch's order. The app icon (`AppIconArtwork`) and the
/// Welcome badge (`HeroBadge`) draw it on black.
///
/// Drawn in a `Canvas`, so the light's gradient is placed in the mark's own
/// coordinates whatever frame the view is given.
public struct LitMark: View {
    /// The optics to draw; nil follows the size drawn and the screen.
    public let optics: MarkOptics?
    /// The star's glow, where the optics draw one (`MarkOptics.glow`: from
    /// the 64 px icon's size up). Off under Increase Contrast and Reduce
    /// Transparency, where Glint's surfaces have no glow.
    public let glow: Bool

    @Environment(\.displayScale) private var displayScale

    public init(optics: MarkOptics? = nil, glow: Bool = true) {
        self.optics = optics
        self.glow = glow
    }

    public var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let optics = self.optics ?? .forMark(in: rect, scale: displayScale)
            Self.draw(in: &context, rect: rect, optics: optics, glow: glow)
        }
        .accessibilityHidden(true)
    }

    /// The four layers into `context`, the mark fitted to `rect`.
    public static func draw(in context: inout GraphicsContext, rect: CGRect, optics: MarkOptics, glow: Bool) {
        guard let fit = MarkGeometry.fitting(rect, optics: optics) else { return }
        let top = CGPoint(x: 0, y: MarkGeometry.ringBounds.top).applying(fit)
        let bottom = CGPoint(x: 0, y: MarkGeometry.ringBounds.bottom).applying(fit)
        context.fill(MarkGeometry.path(.orbit, in: rect, optics: optics),
                     with: .linearGradient(Gradient(stops: MarkLight.stops),
                                           startPoint: CGPoint(x: rect.midX, y: top.y),
                                           endPoint: CGPoint(x: rect.midX, y: bottom.y)))
        if glow, optics.glow {
            let centre = MarkGeometry.starCentre.applying(fit)
            let radius = MarkLight.glowRadius * fit.a
            let disc = Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius,
                                              width: 2 * radius, height: 2 * radius))
            context.fill(disc, with: .radialGradient(
                Gradient(colors: [Color.white.opacity(MarkLight.glowOpacity), Color.white.opacity(0)]),
                center: centre, startRadius: 0, endRadius: radius
            ))
        }
        context.fill(MarkGeometry.path(.star, in: rect, optics: optics), with: .color(.white))
    }
}
