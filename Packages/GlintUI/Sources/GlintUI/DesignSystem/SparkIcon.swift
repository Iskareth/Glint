//  SparkIcon.swift — the mark's tokens on the spark and the capsule, the
//  plate's outline, and the gallery that shows them.
//
//  **M10a: G3·2b, flat (the owner, 2026-11-17).** The spark and the capsule
//  draw the mark of `MarkGeometry` in one ink — PLAN §4.9's monochrome M10a,
//  where the new mark is white and the violet→sky signature is retired: white
//  on the spark's plate, which is darkened in every appearance for it
//  (`SparkPlateTint`), and in the capsule white or graphite with the popover's
//  appearance until M10a's glass draws the popover dark (`markOnChrome`). The Solitaire crystal's three layers on chrome (a
//  body, a specular core, dispersion at its long points) went with the crystal;
//  so did the dark field its badge was drawn on (`fieldStops`), which the app
//  icon and the Welcome badge traded for black.
//
//  What stays is everything the spark still needs: the plate's corner and
//  its tint, the mark's size inside the plate and its clearance, the menu-bar
//  fraction, and the thinking shimmer's sweep.
//
//  **Everything here is sized by what a 1x display draws, not by what the
//  vector looks like.** The spark lands wherever the user's text is, and that
//  is often a 1x screen; `SparkIconTests` and `MarkGeometryTests` assert the 1x
//  raster, not the vector, and the mark draws its 1x optical size there
//  (`MarkOptics`).

import AppKit
import SwiftUI

// MARK: - The mark's tokens (DESIGN §6, extended for the spark)

/// The mark's tokens on the spark and in the capsule.
public enum SparkIcon {
    // MARK: The plate

    /// The plate's corner radius as a fraction of its side, drawn with
    /// `RoundedRectangle(style: .continuous)` — a squircle, not a stadium.
    ///
    /// 0.18 since the owner's second look at the M1 badge ("the border radius
    /// is a bit too high now, it's being too circular in the corner"): 4.32 pt
    /// on the 24 pt plate. `.continuous` and `.circular` diverge visibly at
    /// this size — the continuous curve starts bending earlier along each edge,
    /// which is the difference between a soft square and a rounded rectangle.
    ///
    /// `SparkHit` cuts the 30 pt hit area's corners by this same fraction
    /// (`SparkWindow.swift`), so the clickable area follows the drawn one.
    public static let cornerFraction: CGFloat = 0.18

    /// **The plate's outline**, at the size it is drawn — and the spark
    /// window's hit shape at the size it is hit-tested (the plate plus
    /// `metric.sparkHitTolerance` a side). One shape stated once, so the
    /// clickable area and the drawn area cannot disagree.
    public static func plateShape(side: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: side * cornerFraction, style: .continuous)
    }

    // MARK: The mark inside the plate

    /// The clear field kept between the mark's ink and the inner edge of a
    /// `ringWidthOpaqueChrome` ring around the plate. **This is the primary
    /// number; `markFraction` is derived from it.**
    ///
    /// 1 pt is one device pixel of genuinely empty field at 1x, two at 2x.
    /// `theMarksInkStaysInsideThePlate` binary-searches the largest inset of
    /// the real plate shape that still contains every inked pixel and asserts
    /// the measured clearance against this, so a later tweak that eats it
    /// fails rather than passing quietly.
    public static let minRingClearance: CGFloat = 1

    /// The ring the clearance is measured beyond: the M1 badge's Increase
    /// Contrast ring, 1.5 pt. The plate draws a 1 pt border under Increase
    /// Contrast (`SparkGlassPlate`), so measuring against 1.5 is the stricter
    /// of the two and the clearance holds for either.
    public static let ringWidthOpaqueChrome: CGFloat = 1.5

    /// The mark's width as a fraction of the plate's side: **0.75** — an 18 pt
    /// mark, 10.9 pt tall, on the 24 pt plate (DESIGN decision 344).
    ///
    /// **Derived from `minRingClearance`, measured rather than computed.** The
    /// G is 1.65 times as wide as it is tall, so its closest approach to the
    /// squircle is at the ring's leading and trailing sides, mid-height, and
    /// the plate's corners stay empty. `theMarksInkStaysInsideThePlate`
    /// binary-searches the clear field beyond a 1.5 pt ring on the 24 pt plate
    /// at the 1x optical size, and it has to land between the 1 pt floor and
    /// the 2.5 pt ceiling past which the plate empties out. Measured: 0.67 →
    /// 2.47 pt, 0.71 → 2.03, **0.75 → 1.53**, 0.79 → 1.03. 0.79 sits on the
    /// floor; 0.75 keeps half a point over it and the mark as large as that
    /// allows, because a stroke wants size.
    public static let markFraction: CGFloat = 0.75

    /// The menu-bar mark's width as a fraction of the 18 pt image: **0.94** —
    /// a rectangle 16.9 pt wide and 10.2 pt tall, as wide as the bar's other
    /// glyphs and a little lower, the G being an orbit seen from in front
    /// (DESIGN decision 345). The ink fills its height; grown by its optics,
    /// it is 16.4 pt wide at 1x and 16.8 at 2x.
    ///
    /// **Set by the attention dot, measured not guessed.** The dot is 5 pt in
    /// the top-trailing corner (`MarkGeometry.attentionCorner`), over the G's
    /// open mouth — the only corner of the canvas where it keeps a 1 pt gap
    /// from the ink at this width (1.26 pt at 1x, 1.35 at 2x; the other three
    /// 0.0–0.5) — and `theAttentionDotSitsInTheGsOpenCorner` is the assertion.
    public static let menuBarMarkFraction: CGFloat = 0.94

    // MARK: The mark on chrome

    /// The two surfaces the flat mark is drawn on.
    public enum Chrome: Sendable, Hashable {
        /// The spark's glass plate, darkened in every appearance
        /// (`plateDarkening`, `SparkPlateTint`): the mark is white on it.
        case sparkPlate
        /// The popover's own surface, under the capsule's trailing glyph —
        /// the popover's material in this build, whose light appearance is
        /// light (`Tokens.Palette.MaterialSurface.light`).
        case popover
    }

    /// **The mark's fill on chrome** — the spark's glyph on its plate and the
    /// 16 pt glyph at the trailing edge of the prompt capsule.
    ///
    /// **On the spark's plate: white**, flat, in every appearance and under
    /// Increase Contrast (PLAN §4.9, M10a: "the new mark, G3·2b lit, is
    /// white"), because the plate is dark in every appearance: it lays
    /// `plateDarkening` of black over its material, and its opaque substitute
    /// is `opaquePlate` (`SparkPlateTint`; DESIGN decision 344).
    /// `theWhiteMarkClearsTheFloorOnThePlateAsDrawn` measures the drawn plate
    /// over every surface the material was recorded at, in all four
    /// appearances.
    ///
    /// **In the capsule: white where the popover's chrome is dark, graphite
    /// where it is light.** The capsule has no plate of its own; it sits on
    /// the popover's surface, which in the light appearance is the light
    /// `.popover` material (`#A4A4A4`–`#F2F2F2`) or the light opaque
    /// background, where white measures 1.1–2.5:1. So the capsule's glyph
    /// keeps an appearance-dependent ink, keyed on the popover's own
    /// appearance: `#333333` on light chrome (5.07:1 at the material's
    /// darkest), white on dark. **When M10a's glass draws the popover dark in
    /// every appearance (lane P), the popover's appearance is dark there and
    /// the glyph is white with it**; if that lane keeps a light appearance
    /// over darkened glass, this is the line to change
    /// (`theCapsuleGlyphClearsTheFloorOnThePopover` holds it to the recorded
    /// surfaces).
    ///
    /// Monochrome either way, whatever `DesignContext.signature` holds.
    public static func markOnChrome(_ design: DesignContext, on chrome: Chrome = .sparkPlate) -> AnyShapeStyle {
        AnyShapeStyle(ink(design, on: chrome))
    }

    /// `markOnChrome`'s colour.
    public static func ink(_ design: DesignContext, on chrome: Chrome) -> Color {
        switch chrome {
        case .sparkPlate: Color.white
        case .popover: design.dark ? Color.white : graphiteOnLightChrome
        }
    }

    /// The capsule glyph's ink on light chrome: a neutral `#333333`, 5.07:1
    /// over the light material's darkest recorded surface and 11.3:1 over its
    /// lightest.
    public static let graphiteOnLightChrome = Color(red: 0x33 / 255, green: 0x33 / 255, blue: 0x33 / 255)

    /// **The least black the plate must lay over a white page** for the white
    /// mark to keep 3:1: 0.42 (a `#949494` plate, luminance 0.297, 3.04:1).
    /// The floor `plateDarkening` is held above.
    public static let minimumPlateDarkening: CGFloat = 0.42

    /// **How much black the spark's plate lays over its material**, in every
    /// appearance: **0.54** — the M10a plan's figure for Clear behind white
    /// text over a white page (§3, "about 54 % black"), so the spark is the
    /// dark glass the popover becomes. Over the light `.popover` material it
    /// makes a plate of `#4B4B4B`–`#6F6F6F` (white on it 5.0:1 at the
    /// lightest), over the dark `.hudWindow` `#0C0C0C`–`#545454` (7.6:1);
    /// over a bare white page `#757575` (4.6:1). Until the glass's own
    /// clearness token lands, this is the spark's.
    public static let plateDarkening: CGFloat = 0.54

    /// **The spark's plate under Increase Contrast and Reduce Transparency**:
    /// an opaque `#1C1C1C` in every appearance, where the popover takes the
    /// window background (light in the light appearance, where white would
    /// measure 1.2:1). White on it is 16.9:1.
    public static let opaquePlate = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1C / 255)

    /// **The thinking shimmer's sweep colour** (DESIGN §7.1): the light's far
    /// grey, `#80828C`, a band of the far side's grey travelling across the
    /// capsule's glyph — the light turning away and back — at
    /// `motion.shimmerAmplitude`. On the white glyph it dims, on the graphite
    /// one it lifts, by about the same step (`theCapsuleGlyphShimmers…`).
    ///
    /// M10a moves the working indicator to the light along the popover's edge
    /// (PLAN §4.9); this sweep is what the capsule's glyph draws until that
    /// lands, and it never takes the mark under the 3:1 floor on any surface
    /// the popover's material was recorded at where the still mark clears it
    /// (`theShimmerNeverSpendsTheMarksFloor`).
    public static func shimmerSweep(_: DesignContext) -> Color {
        MarkLight.colour(MarkLight.far)
    }
}

/// **The part of the spark's plate SwiftUI draws** (DESIGN decision 344): over
/// the material, `SparkIcon.plateDarkening` of black in the plate's outline;
/// under Increase Contrast and Reduce Transparency, the opaque
/// `SparkIcon.opaquePlate` in its place. `SparkGlassPlate` lays it over the
/// `NSVisualEffectView`, and the gallery's stand-in over its flat material, so
/// what the tests measure is what the window draws
/// (`theWhiteMarkClearsTheFloorOnThePlateAsDrawn`).
///
/// An overlay above the material, never an opacity or a mask on it, so the
/// blur keeps its backdrop (DESIGN §6.2).
struct SparkPlateTint: View {
    let side: CGFloat
    let design: DesignContext

    var body: some View {
        SparkIcon.plateShape(side: side)
            .fill(design.opaqueChrome ? SparkIcon.opaquePlate : Color.black.opacity(SparkIcon.plateDarkening))
            .frame(width: side, height: side)
    }
}

// MARK: - Looking at it (DESIGN §11 step 6)

/// The spark at its real size over everything DESIGN §11 step 6 asks for —
/// white, paper, a mid grey, a saturated colour, a stand-in for a photograph
/// and black — in light, dark and Increase Contrast, at rest and hovered, with
/// a blow-up of each appearance and the menu-bar silhouette beside them.
///
/// The plate is a **stand-in** (`SparkStandIn`): the material as a flat layer
/// with the plate's own darkening over it, or the opaque plate under Increase
/// Contrast. The real plate is an `NSVisualEffectView`, which `ImageRenderer`
/// cannot draw, and a blur of a backdrop is not something a still can show;
/// the stand-in lands on the recorded surfaces the white mark is measured
/// against (`SparkIcon.markOnChrome`).
///
/// It exists because "reads clearly at 24 pt" is not a claim anyone can make
/// from source. Render it, or open the preview, and look.
public struct SparkIconGallery: View {
    public init() {}

    private static let backdrops: [(name: String, dark: Bool)] = [
        ("white", false),
        ("paper", false),
        ("grey", false),
        ("colour", true),
        ("photo", true),
        ("black", true),
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(GalleryAppearance.allCases) { appearance in
                VStack(alignment: .leading, spacing: 8) {
                    Text(appearance.rawValue)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        ForEach(Self.backdrops, id: \.name) { backdrop in
                            row(backdrop: backdrop.name, appearance: appearance)
                        }
                        blowUp(appearance)
                        menuBar(appearance)
                    }
                }
            }
        }
        .padding(20)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, .light)
    }

    /// The spark at 24 pt over a backdrop, at rest and hovered — the hover is
    /// `motion.sparkHoverScale` on the mark alone, as `SparkView` draws it.
    private func row(backdrop: String, appearance: GalleryAppearance) -> some View {
        let context = appearance.context
        return ZStack {
            GalleryBackdrop(name: backdrop)
            HStack(spacing: 8) {
                SparkStandIn(side: Tokens.Shape.sparkDiameter, design: context)
                SparkStandIn(side: Tokens.Shape.sparkDiameter, hovered: true, design: context)
            }
        }
        .frame(width: 78, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .environment(\.colorScheme, context.dark ? .dark : .light)
        .overlay(alignment: .bottom) {
            Text(backdrop).font(.system(size: 8)).foregroundStyle(.secondary).offset(y: 12)
        }
        .padding(.bottom, 12)
    }

    private func blowUp(_ appearance: GalleryAppearance) -> some View {
        let context = appearance.context
        return SparkStandIn(side: Tokens.Shape.sparkDiameter * 3, design: context)
            .environment(\.colorScheme, context.dark ? .dark : .light)
            .padding(8)
            .background(Color(white: context.dark ? 0.35 : 0.85))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .padding(.bottom, 12)
    }

    /// The menu-bar image is a template, so it is shown tinted the way the
    /// system tints it — silhouette only, no field (DESIGN §1).
    private func menuBar(_ appearance: GalleryAppearance) -> some View {
        HStack(spacing: 6) {
            ForEach([MenuBarIcon.State.normal, .paused, .needsAttention], id: \.self) { state in
                if let image = MenuBarIcon.image(state) {
                    Image(nsImage: image)
                        .renderingMode(.template)
                        .foregroundStyle(appearance.context.dark ? Color.white : Color.black)
                }
            }
        }
        .padding(8)
        .background(Color(white: appearance.context.dark ? 0.2 : 0.92))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .padding(.bottom, 12)
    }
}

/// The spark as `SparkView` draws it, with the plate's glass replaced by a
/// flat stand-in a still can show: the material as a flat layer over whatever
/// is behind it (`material(dark:)`), then the plate's own tint
/// (`SparkPlateTint`: `plateDarkening` of black, or the opaque plate under
/// Increase Contrast and Reduce Transparency), its hairline, and `SparkGlyph`
/// at `markFraction`.
public struct SparkStandIn: View {
    let side: CGFloat
    var hovered = false
    let design: DesignContext

    public init(side: CGFloat, hovered: Bool = false, design: DesignContext) {
        self.side = side
        self.hovered = hovered
        self.design = design
    }

    /// **The material as a flat layer**: a grey at an alpha that lands on the
    /// recorded surfaces (`Tokens.Palette.MaterialSurface`) at both ends of its
    /// range — over black content and over white — composited in sRGB. The
    /// light `.popover` resolves `#A4A4A4` over black and `#F2F2F2` over white,
    /// so it is a `0.927` grey at 0.694; the dark `.hudWindow` `#1B1B1B` and
    /// `#B6B6B6`, a `0.270` grey at 0.392. It has no blur — a still cannot
    /// show one — and lands within 10/255 of the recorded mid points. A
    /// stand-in for renders only; nothing in the app reads it.
    static func material(dark: Bool) -> Color {
        dark ? Color(white: 0.270).opacity(0.392) : Color(white: 0.927).opacity(0.694)
    }

    public var body: some View {
        let shape = SparkIcon.plateShape(side: side)
        return ZStack {
            if !design.opaqueChrome {
                shape.fill(Self.material(dark: design.dark))
            }
            SparkPlateTint(side: side, design: design)
            shape.strokeBorder(Tokens.Palette.hairline, lineWidth: 1)
            SparkGlyph(size: side * SparkIcon.markFraction, design: design)
                .scaleEffect(hovered ? Tokens.Motion.sparkHoverScale : 1)
        }
        .frame(width: side, height: side)
    }
}

/// The three appearances the M1 gate has to see (DESIGN §11 step 6).
enum GalleryAppearance: String, CaseIterable, Identifiable {
    case light = "Light"
    case dark = "Dark"
    case increaseContrast = "Increase Contrast"

    var id: String { rawValue }

    var context: DesignContext {
        switch self {
        case .light: DesignContext(reduceMotion: false, opaqueChrome: false, dark: false)
        case .dark: DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)
        case .increaseContrast: DesignContext(reduceMotion: false, opaqueChrome: true, dark: false)
        }
    }
}

/// The five backgrounds of DESIGN §11 step 6, including a stand-in for a
/// photograph: high-frequency, mixed luminance, no flat field anywhere.
struct GalleryBackdrop: View {
    let name: String

    var body: some View {
        switch name {
        case "white": Color.white
        case "paper": Color(red: 0.98, green: 0.97, blue: 0.94)
        case "grey": Color(white: 0.5)
        case "black": Color.black
        case "colour":
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.35, blue: 0.85),
                         Color(red: 0.55, green: 0.15, blue: 0.55)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        default: PhotoBackdrop()
        }
    }
}

/// A deterministic stand-in for a photograph. No asset to ship, no licence to
/// check, and the same pixels every time it is rendered, so two reviews compare.
struct PhotoBackdrop: View {
    var body: some View {
        Canvas { context, size in
            var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
            func random() -> Double {
                seed ^= seed << 13
                seed ^= seed >> 7
                seed ^= seed << 17
                return Double(seed % 100_000) / 100_000
            }
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .color(Color(red: 0.35, green: 0.32, blue: 0.28))
            )
            for _ in 0 ..< 260 {
                let side = 3 + random() * 16
                let rect = CGRect(
                    x: random() * size.width - side / 2,
                    y: random() * size.height - side / 2,
                    width: side,
                    height: side
                )
                let colour = Color(
                    red: random(), green: random() * 0.8 + 0.1, blue: random() * 0.9
                )
                context.fill(Path(ellipseIn: rect), with: .color(colour.opacity(0.75)))
            }
        }
    }
}

// MARK: - Previews

#Preview("Spark — every background and appearance") {
    SparkIconGallery()
}

#Preview("The mark alone") {
    VStack(spacing: 24) {
        ForEach([18, 36, 72, 144], id: \.self) { size in
            HStack(spacing: 24) {
                GlintMark(displayScale: 2)
                    .fill(Color(nsColor: .labelColor))
                    .frame(width: CGFloat(size), height: CGFloat(size))
                LitMark()
                    .frame(width: CGFloat(size), height: CGFloat(size))
                    .background(Color.black)
            }
        }
        HeroBadge()
    }
    .padding(40)
}
