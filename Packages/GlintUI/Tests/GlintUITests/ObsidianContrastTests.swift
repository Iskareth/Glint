//  ObsidianContrastTests.swift — every ink in the companion window, measured on
//  every surface it can be drawn on (DESIGN §13, §10; D40).
//
//  The glass is not a colour. `.hudWindow` in dark resolves from `#1B1B1B`
//  over black content to `#B6B6B6` over white (`Tokens.Palette.MaterialSurface`,
//  measured), and the Obsidian smoke — `#0B0B10` at 62 % — is what keeps white
//  type legible across that range. So each ink is composited the way the
//  window composites it — source-over in sRGB, ink over layer tint over smoke
//  over the material's recorded endpoint — and measured at every endpoint:
//  text at ≥ 4.5:1, a glyph, a control's state or the focus ring at ≥ 3:1
//  (DESIGN §10). The opaque branch (Increase Contrast, Reduce Transparency) is
//  measured the same way over its own surfaces.
//
//  Every number composited here is production's — `ObsidianSurface.fill` and
//  `ObsidianSurface.inkLevel` — so a token moved below its floor goes red here,
//  not on the owner's screen. `ObsidianMeasure` is the measuring instrument,
//  shared with this lane's other tests.

import AppKit
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - The instrument

/// Colour arithmetic and pixel counting for the companion's tests: the
/// measuring instrument, never a copy of a token.
enum ObsidianMeasure {
    /// An opaque sRGB colour, 0…1 a channel.
    struct RGB: Sendable, Equatable {
        let red: Double
        let green: Double
        let blue: Double

        /// `#RRGGBB`, for naming a backdrop in a failure or a table.
        var hex: String {
            String(format: "#%02X%02X%02X",
                   Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
        }
    }

    /// WCAG relative luminance.
    static func luminance(_ colour: RGB) -> Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.040_45 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(colour.red) + 0.7152 * linear(colour.green) + 0.0722 * linear(colour.blue)
    }

    /// WCAG contrast ratio.
    static func contrast(_ one: RGB, _ other: RGB) -> Double {
        let first = luminance(one)
        let second = luminance(other)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    /// `top` painted over `below`: source-over in sRGB, as the window server
    /// composites a translucent layer.
    static func over(_ top: ObsidianRGBA, _ below: RGB) -> RGB {
        RGB(
            red: top.red * top.alpha + below.red * (1 - top.alpha),
            green: top.green * top.alpha + below.green * (1 - top.alpha),
            blue: top.blue * top.alpha + below.blue * (1 - top.alpha)
        )
    }

    /// The ratio of `ink` drawn over `backdrop`.
    static func ratio(of ink: ObsidianRGBA, over backdrop: RGB) -> Double {
        contrast(over(ink, backdrop), backdrop)
    }

    /// A SwiftUI colour as sRGB components with its alpha, resolved in the
    /// current drawing appearance.
    @MainActor
    static func rgba(_ colour: Color) -> ObsidianRGBA? {
        guard let srgb = NSColor(colour).usingColorSpace(.sRGB) else { return nil }
        return ObsidianRGBA(red: Double(srgb.redComponent), green: Double(srgb.greenComponent),
                            blue: Double(srgb.blueComponent), alpha: Double(srgb.alphaComponent))
    }

    /// An opaque SwiftUI colour as sRGB.
    @MainActor
    static func rgb(_ colour: Color) -> RGB? {
        rgba(colour).map { RGB(red: $0.red, green: $0.green, blue: $0.blue) }
    }

    /// `.hudWindow`'s recorded endpoints in dark — what the companion's glass
    /// can resolve to, from the darkest to the brightest.
    @MainActor
    static var glassEndpoints: [RGB] {
        let dark = Tokens.Palette.MaterialSurface.dark
        return [dark.overDarkContent, dark.overDimContent, dark.overMidContent, dark.overLightContent]
            .compactMap { rgb($0) }
    }

    /// What `layer` resolves to over one endpoint of the glass: each layer of
    /// its stack painted in turn, an opaque fill replacing everything below.
    static func backdrop(of layer: ObsidianLayer, over endpoint: RGB, design: DesignContext) -> RGB {
        var colour = endpoint
        for each in layer.stack {
            let fill = ObsidianSurface.fill(each, design)
            if let opaque = fill.opaque {
                colour = over(opaque.with(alpha: 1), colour)
            } else if let tint = fill.tint {
                colour = over(tint, colour)
            }
        }
        return colour
    }

    /// The companion's two design contexts: the glass and the opaque branch.
    /// The window is always dark.
    static let glass = DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)
    static let opaque = DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)

    // MARK: Pixels

    /// The Obsidian stand-in backdrop the render tests composite over (§2.4):
    /// the glass's darkest resolved surface, `#0E0E12`.
    static let standIn = RGB(red: 14.0 / 255, green: 14.0 / 255, blue: 18.0 / 255)

    /// Each 8-bit sRGB channel value, linearised: relative luminance is read
    /// for every pixel of every render, and `pow` per channel made the render
    /// tests hold the main actor long enough to starve other main-actor tests.
    private static let linearChannel: [Double] = (0 ... 255).map { value in
        let channel = Double(value) / 255
        return channel <= 0.040_45 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    /// The relative luminance of one 8-bit sRGB pixel.
    static func luminance(red: UInt8, green: UInt8, blue: UInt8) -> Double {
        0.2126 * linearChannel[Int(red)] + 0.7152 * linearChannel[Int(green)] + 0.0722 * linearChannel[Int(blue)]
    }

    /// A rendered view composited over `standIn`: opaque sRGB pixels, rows
    /// counted from the top (`theBitmapReadsFromTheTop` holds that).
    struct Bitmap {
        let width: Int
        let height: Int
        /// Pixels per point.
        let scale: CGFloat
        fileprivate let bytes: [UInt8]

        /// The pixel `x` across and `y` down from the top-leading corner.
        func pixel(_ x: Int, _ y: Int) -> RGB {
            let index = (y * width + x) * 4
            return RGB(red: Double(bytes[index]) / 255, green: Double(bytes[index + 1]) / 255,
                       blue: Double(bytes[index + 2]) / 255)
        }

        /// The pixel's relative luminance.
        func luminanceAt(_ x: Int, _ y: Int) -> Double {
            let index = (y * width + x) * 4
            return ObsidianMeasure.luminance(red: bytes[index], green: bytes[index + 1], blue: bytes[index + 2])
        }

        /// At least `margin` brighter in relative luminance than the stand-in.
        func isLit(_ x: Int, _ y: Int, margin: Double = 0.2) -> Bool {
            luminanceAt(x, y) >= standInLuminance + margin
        }

        /// Pixels at least `margin` brighter than the stand-in.
        func litCount(margin: Double = 0.2) -> Int {
            let threshold = standInLuminance + margin
            var lit = 0
            var index = 0
            while index < bytes.count {
                if ObsidianMeasure.luminance(red: bytes[index], green: bytes[index + 1], blue: bytes[index + 2])
                    >= threshold
                {
                    lit += 1
                }
                index += 4
            }
            return lit
        }
    }

    static let standInLuminance = luminance(standIn)

    /// Rasterises `view` at `scale` and composites it over `standIn`. Nil
    /// when nothing rendered.
    @MainActor
    static func bitmap(_ view: some View, scale: CGFloat = 2) -> Bitmap? {
        // From macOS 26 the panels and the rail are glass, whose inside an
        // off-screen render draws only once the process has hosted a view in
        // a window (`OffscreenGlass`).
        OffscreenGlass.warmUp()
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = scale
        guard let image = renderer.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                  bytesPerRow: image.width * 4, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(red: standIn.red, green: standIn.green, blue: standIn.blue, alpha: 1)
        context.fill(rect)
        context.draw(image, in: rect)
        guard let data = context.data else { return nil }
        let count = image.width * image.height * 4
        let bytes = Array(UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: count), count: count))
        return Bitmap(width: image.width, height: image.height, scale: scale, bytes: bytes)
    }

    /// Rasterises `view` at `scale`, composited over `standIn`, and counts the
    /// pixels at least `margin` brighter in relative luminance than the
    /// stand-in. Nil when nothing rendered.
    @MainActor
    static func litPixels(_ view: some View, scale: CGFloat = 2, margin: Double = 0.2) -> Int? {
        bitmap(view, scale: scale)?.litCount(margin: margin)
    }
}

// MARK: - Every role on every layer

/// The roles a contrast floor binds: every one but `.disabled`, which WCAG
/// 1.4.3 exempts.
private let measuredRoles = ObsidianInk.allCases.filter { $0.floor > 0 }

@MainActor
@Test func everyInkClearsItsFloorOnEveryLayerOfTheGlass() {
    let endpoints = ObsidianMeasure.glassEndpoints
    #expect(endpoints.count == 4, "the four recorded .hudWindow endpoints were not read")
    for endpoint in endpoints {
        for layer in ObsidianLayer.allCases {
            let backdrop = ObsidianMeasure.backdrop(of: layer, over: endpoint, design: ObsidianMeasure.glass)
            for role in measuredRoles {
                let ink = ObsidianSurface.inkLevel(role, on: layer, design: ObsidianMeasure.glass)
                let ratio = ObsidianMeasure.ratio(of: ink, over: backdrop)
                #expect(ratio >= role.floor, """
                \(role) on \(layer) over \(endpoint.hex) (backdrop \(backdrop.hex)): \
                white \(ink.alpha) measures \(String(format: "%.2f", ratio)):1, under \(role.floor):1
                """)
            }
        }
    }
}

@MainActor
@Test func everyInkClearsItsFloorOnEveryOpaqueLayer() {
    // The opaque branch replaces the glass, so one endpoint stands for all.
    let endpoint = ObsidianMeasure.RGB(red: 1, green: 1, blue: 1)
    for layer in ObsidianLayer.allCases {
        let backdrop = ObsidianMeasure.backdrop(of: layer, over: endpoint, design: ObsidianMeasure.opaque)
        #expect(backdrop != endpoint, "\(layer) is not opaque under opaque chrome")
        for role in measuredRoles {
            let ink = ObsidianSurface.inkLevel(role, on: layer, design: ObsidianMeasure.opaque)
            let ratio = ObsidianMeasure.ratio(of: ink, over: backdrop)
            #expect(ratio >= role.floor, """
            \(role) on opaque \(layer) (\(backdrop.hex)): \(String(format: "%.2f", ratio)):1, under \(role.floor):1
            """)
        }
    }
}

/// The bright end is where every Obsidian ratio is decided: the smoke is what
/// carries white type over a white window behind the glass. Pinned on its own
/// so the reason a smoke change goes red is named.
@MainActor
@Test func theSmokeCarriesTheQuietInkAtTheGlassesBrightEnd() throws {
    let brightest = try #require(ObsidianMeasure.glassEndpoints.last)
    let base = ObsidianMeasure.backdrop(of: .base, over: brightest, design: ObsidianMeasure.glass)
    let readout = ObsidianSurface.inkLevel(.readout, on: .base, design: ObsidianMeasure.glass)
    #expect(ObsidianMeasure.ratio(of: readout, over: base) >= 4.5,
            "white \(readout.alpha) on the base over \(brightest.hex) is under 4.5:1")
}

// MARK: - Ink on the light controls

/// The primary button, the selected segment and the switch's knob carry ink
/// on a white fill, not on a layer.
@MainActor
@Test func theInkOnTheWhiteControlsClearsItsFloor() {
    typealias O = Tokens.Obsidian
    for endpoint in ObsidianMeasure.glassEndpoints {
        let base = ObsidianMeasure.backdrop(of: .base, over: endpoint, design: ObsidianMeasure.glass)
        let panel = ObsidianMeasure.backdrop(of: .panel, over: endpoint, design: ObsidianMeasure.glass)
        // The button's label, over the lighter and the darker end of its fill.
        for fill in [O.PrimaryButton.fillTop, O.PrimaryButton.fillBottom] {
            let surface = ObsidianMeasure.over(fill, base)
            #expect(ObsidianMeasure.ratio(of: O.PrimaryButton.ink, over: surface) >= 4.5)
        }
        // The selected segment's label.
        let segment = ObsidianMeasure.over(O.Segmented.selectedFill, panel)
        #expect(ObsidianMeasure.ratio(of: O.Ink.onLight, over: segment) >= 4.5)
        // The switch's knob, when on, against its track: a state, 3:1.
        let track = ObsidianMeasure.over(O.Switch.onFill, panel)
        #expect(ObsidianMeasure.ratio(of: O.Switch.onKnob, over: track) >= 3)
    }
}

// MARK: - The focus ring beside the white controls

/// The ring stands `Focus.gap` clear of its control
/// (`theFocusRingStandsClearOfItsControl` renders it), so what lies beside it
/// is the layer — and, around the primary button and a switch that is on,
/// their white glow spilling into the gap. Measured with each glow at its full
/// alpha, more than the blur leaves there, on the layers either control sits
/// on. Against the controls' own white the ring measured 1.03–1.26:1, which
/// is why it does not touch them.
@MainActor
@Test func theFocusRingClearsTheGlowInItsGap() {
    typealias O = Tokens.Obsidian
    for endpoint in ObsidianMeasure.glassEndpoints {
        for layer in [ObsidianLayer.base, .panel] {
            let backdrop = ObsidianMeasure.backdrop(of: layer, over: endpoint, design: ObsidianMeasure.glass)
            let ring = ObsidianSurface.inkLevel(.focus, on: layer, design: ObsidianMeasure.glass)
            for (control, glow) in [("primary button", O.PrimaryButton.glow), ("switch", O.Switch.onGlow)] {
                let gap = ObsidianMeasure.over(glow, backdrop)
                let ratio = ObsidianMeasure.ratio(of: ring, over: gap)
                #expect(ratio >= 3, """
                the focus ring beside a focused \(control) on \(layer) over \(endpoint.hex): \
                \(String(format: "%.2f", ratio)):1 against its glow, under 3:1
                """)
            }
        }
    }
}

// MARK: - Welcome

/// The Welcome's quiet line (white 66 %) is drawn on the base, not on the bloom:
/// the disclosure sits below the three points, well past the bloom's edge, and
/// the points' own quiet lines are on their panels. Measured here at the nearest
/// the disclosure can start, over the bloom as it has faded there.
@MainActor
@Test func theWelcomesQuietLinesClearTheBloom() {
    typealias W = Tokens.Obsidian.Welcome
    let distance = W.badgeSide / 2 + W.titleGap + W.titleLineHeight + W.lineGap + W.lineLineHeight
        + W.pointsGap + W.pointGlyphHeight + W.privacyGap
    let radius = W.bloomDiameter / 2
    let fade = max(0, 1 - Double(distance / radius))
    let bloom = W.bloom.with(alpha: W.bloom.alpha * fade)
    for endpoint in ObsidianMeasure.glassEndpoints {
        let base = ObsidianMeasure.backdrop(of: .base, over: endpoint, design: ObsidianMeasure.glass)
        let lit = ObsidianMeasure.over(bloom, base)
        let readout = ObsidianSurface.inkLevel(.readout, on: .base, design: ObsidianMeasure.glass).alpha
        for ink in [readout] {
            let ratio = ObsidianMeasure.ratio(of: .white(ink), over: lit)
            #expect(ratio >= 4.5, """
            white \(ink) \(distance) pt from the badge's centre over \(endpoint.hex): \
            \(String(format: "%.2f", ratio)):1
            """)
        }
    }
}
