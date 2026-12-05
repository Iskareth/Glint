//  AppIconSpec.swift — the classic macOS app-icon grid and its asset catalog.
//
//  The app icon is the one bundled image in Glint, and it is drawn from the
//  same path as every in-app surface (`AppIconArtwork`, `GlintMark`). The PNGs
//  are rendered by `swift run GlintUIDemo --render-app-icon <dir>` and
//  committed under `App/Assets.xcassets/AppIcon.appiconset/`; this file is what
//  that renderer and `AppIconSpecTests` agree on.

import SwiftUI

/// The macOS app-icon grid (Big Sur and later): a 1024 px canvas, a 824 px
/// body inset 100 px a side, a continuous-corner tile in black, and the mark
/// across 76 % of the tile.
public enum AppIconSpec {
    /// The canvas, in pixels at the 512 pt @2x master.
    public static let canvas: CGFloat = 1024
    /// The clear margin around the body on each side, which the body's drop
    /// shadow falls into.
    public static let bodyInset: CGFloat = 100
    /// The tile: `canvas − 2 × bodyInset`.
    public static let body: CGFloat = 824

    /// The tile's corner radius as a fraction of the body, drawn continuous.
    ///
    /// 0.225 is Apple's macOS template radius (185.4 px on the 824 px body) —
    /// INFERRED from the template rather than read from it.
    public static let cornerFraction: CGFloat = 0.225

    /// **The mark's width as a fraction of the tile: 0.76** — 626 px of the
    /// 824 px tile at 1024, the mark 379 px tall, 99 px clear of the tile's
    /// sides. The sketch's own app icon drew its 200-unit box at 0.72 of a
    /// 188-unit tile, which put the ink at 0.74 of it and low on the tile (the
    /// box's centre is not the ink's); here the ink box is centred, and a
    /// little wider, because a mark 1.65 times as wide as it is tall leaves the
    /// tile's height half empty and every small size wants the pixels
    /// (DESIGN decision 343).
    public static let markFraction: CGFloat = 0.76

    /// The mark's width in pixels on the icon rendered at `pixels`: the tile's
    /// side times `markFraction`. 626.2 at 1024, 78.3 at 128, 39.1 at 64,
    /// 19.6 at 32, 9.8 at 16 — what `MarkOptics` reads to pick the optical
    /// size.
    public static func markWidth(pixels: Int) -> CGFloat {
        CGFloat(pixels) * body / canvas * markFraction
    }

    /// The point sizes macOS asks an app icon for, each at @1x and @2x.
    public static let pointSizes = [16, 32, 128, 256, 512]

    /// One image of the set.
    public struct Entry: Sendable, Equatable {
        public let points: Int
        public let scale: Int
        public var pixels: Int { points * scale }
        public var filename: String { AppIconSpec.filename(points: points, scale: scale) }
    }

    /// Ten images: every point size, @1x then @2x.
    public static let entries: [Entry] = pointSizes.flatMap { points in
        [Entry(points: points, scale: 1), Entry(points: points, scale: 2)]
    }

    /// The tile at a body side.
    public static func tileShape(side: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: side * cornerFraction, style: .continuous)
    }

    /// `icon_16x16.png`, `icon_16x16@2x.png`, … — the iconset convention.
    public static func filename(points: Int, scale: Int) -> String {
        "icon_\(points)x\(points)\(scale == 1 ? "" : "@\(scale)x").png"
    }

    /// The `AppIcon.appiconset/Contents.json` Xcode itself would write for
    /// these ten images, byte for byte (two-space indent, `" : "`, a trailing
    /// newline).
    public static func contentsJSON() -> String {
        let images = entries.map { entry in
            """
                {
                  "filename" : "\(entry.filename)",
                  "idiom" : "mac",
                  "scale" : "\(entry.scale)x",
                  "size" : "\(entry.points)x\(entry.points)"
                }
            """
        }
        return """
        {
          "images" : [
        \(images.joined(separator: ",\n"))
          ],
          "info" : {
            "author" : "xcode",
            "version" : 1
          }
        }

        """
    }

    /// The asset catalog's own `Contents.json`, which holds nothing but the
    /// catalog's version.
    public static func catalogContentsJSON() -> String {
        """
        {
          "info" : {
            "author" : "xcode",
            "version" : 1
          }
        }

        """
    }

    /// The mark's ink box on a full-bleed 1024 canvas — where the `.icon`'s
    /// layers draw it. Icon Composer's canvas is the tile itself (the system
    /// applies the shape and the margin), so the mark is `markFraction` of the
    /// whole canvas's width, centred.
    public static var iconLayerMarkRect: CGRect {
        let width = canvas * markFraction
        let box = MarkGeometry.inkBox
        let height = box.width > 0 ? width * box.height / box.width : 0
        return CGRect(x: (canvas - width) / 2, y: (canvas - height) / 2, width: width, height: height)
    }

    /// The `.icon`'s three SVG layers (`App/AppIcon.icon/Assets/`), bottom to
    /// top; the black ground is the `.icon`'s own fill.
    public enum IconLayer: String, CaseIterable, Sendable {
        /// The G with its gap, lit from the far side to the near side.
        case orbit
        /// The star's glow.
        case glow
        /// The white star.
        case star

        public var filename: String { "\(rawValue).svg" }
    }

    /// One `.icon` layer as a whole SVG document: the master mark at
    /// `iconLayerMarkRect` on the 1024 canvas, its path data from
    /// `SVGPathData`. `App/AppIcon.icon/Assets/` holds exactly these bytes
    /// (`AppIconSpecTests`); `swift run GlintUIDemo --render <dir>` writes them
    /// to `<dir>/app-icon-layers/` to copy from after a change to the mark.
    public static func iconLayerSVG(_ layer: IconLayer) -> String {
        let rect = iconLayerMarkRect
        func number(_ value: CGFloat) -> String { SVGPathData.number(value, precision: 2) }
        let fit = MarkGeometry.fitting(rect) ?? .identity
        switch layer {
        case .orbit:
            let data = SVGPathData.svg(GlintMark(.orbit).path(in: rect).cgPath)
            let top = CGPoint(x: 0, y: MarkGeometry.ringBounds.top).applying(fit).y
            let bottom = CGPoint(x: 0, y: MarkGeometry.ringBounds.bottom).applying(fit).y
            return """
            <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
              <!-- Glint's mark (G3·2b lit): the G at 76 % of the full-bleed canvas, lit from the far side
                   to the near side. Generated by AppIconSpec.iconLayerSVG(.orbit). -->
              <defs>
                <linearGradient id="light" gradientUnits="userSpaceOnUse" \
            x1="512" y1="\(number(top))" x2="512" y2="\(number(bottom))">
                  <stop offset="0" stop-color="\(hex(MarkLight.far))"/>
                  <stop offset="\(number(MarkLight.midLocation))" stop-color="\(hex(MarkLight.mid))"/>
                  <stop offset="1" stop-color="\(hex(MarkLight.near))"/>
                </linearGradient>
              </defs>
              <path fill="url(#light)" d="\(data)"/>
            </svg>

            """
        case .glow:
            let centre = MarkGeometry.starCentre.applying(fit)
            let radius = MarkLight.glowRadius * fit.a
            return """
            <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
              <!-- The star's glow: white at 0.55 fading to nothing over 1.25 × the star's height.
                   Generated by AppIconSpec.iconLayerSVG(.glow). -->
              <defs>
                <radialGradient id="glow">
                  <stop offset="0" stop-color="#FFFFFF" stop-opacity="\(number(MarkLight.glowOpacity))"/>
                  <stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/>
                </radialGradient>
              </defs>
              <circle cx="\(number(centre.x))" cy="\(number(centre.y))" r="\(number(radius))" fill="url(#glow)"/>
            </svg>

            """
        case .star:
            let data = SVGPathData.svg(GlintMark(.star).path(in: rect).cgPath)
            return """
            <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
              <!-- The star, white, in front of the G where it ends. Generated by AppIconSpec.iconLayerSVG(.star). -->
              <path fill="#FFFFFF" d="\(data)"/>
            </svg>

            """
        }
    }

    /// `#RRGGBB`, upper case.
    static func hex(_ rgb: (red: Int, green: Int, blue: Int)) -> String {
        let digits = Array("0123456789ABCDEF")
        return "#" + [rgb.red, rgb.green, rgb.blue].map { value in
            let byte = min(max(value, 0), 255)
            return String(digits[byte >> 4]) + String(digits[byte & 0xF])
        }.joined()
    }
}
