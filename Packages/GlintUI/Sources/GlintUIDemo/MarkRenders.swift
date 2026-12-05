//  MarkRenders.swift — the mark's contact sheet (M10a, G3·2b lit).
//
//  `swift run GlintUIDemo --render-mark <dir>` (and every `--render`) writes
//  `mark-contact-sheet.png`: the pick as the sketch builds it beside the drawn
//  mark and the 1024 px icon; the icon at every size at its own pixels, and
//  the small ones magnified, with the 64 px both ways (the star free, and the
//  bar running into it); the menu bar's template on a light and a dark bar
//  at 1x and 2x, in its three states; the spark as built — its plate darkened
//  in every appearance, opaque under Increase Contrast — over five backdrops
//  at 1x and 2x. Each piece is also written alone (`mark-*.png`). Opens no
//  window.

import AppKit
import GlintUI
import SwiftUI

@MainActor
enum MarkRenders {
    static func write(into directory: URL) {
        let pieces: [(String, AnyView)] = [
            ("mark-reference-vs-drawn", AnyView(referenceRow)),
            ("mark-app-icon-sizes", AnyView(iconSizes)),
            ("mark-menu-bar", AnyView(menuBars)),
            ("mark-spark", AnyView(sparks)),
        ]
        for (name, view) in pieces {
            IconRenders.render(view, to: directory.appendingPathComponent("\(name).png"), scale: 1)
        }
        IconRenders.render(VStack(alignment: .leading, spacing: 28) {
            ForEach(pieces.indices, id: \.self) { index in pieces[index].1 }
        }
        .padding(32)
        .background(Color(white: 0.5)),
        to: directory.appendingPathComponent("mark-contact-sheet.png"), scale: 1)
        // The 1024 px master alone, at its pixels.
        IconRenders.render(AppIconArtwork(pixels: 1024).frame(width: 1024, height: 1024),
                           to: directory.appendingPathComponent("mark-app-icon-1024.png"), scale: 1)
    }

    // MARK: The pick beside the drawn mark

    /// The sketch's construction and the drawn mark at the 1024 px icon's
    /// size, on black, and the icon itself.
    private static var referenceRow: some View {
        let tile = AppIconSpec.body
        let rect = MarkSurface.appIcon.markRect(on: tile)
        func panel(_ title: String, _ content: some View) -> some View {
            VStack(alignment: .leading, spacing: 8) {
                label(title)
                content
            }
        }
        return HStack(alignment: .top, spacing: 24) {
            panel("The pick: mark3.js's construction (G3·2b lit), ported — the yardstick", ZStack {
                Color.black
                MarkReferenceView().frame(width: rect.width, height: rect.height)
            }
            .frame(width: 1024, height: 1024))
            panel("Drawn: MarkGeometry's curves, LitMark, at the same size", ZStack {
                Color.black
                LitMark(optics: .master).frame(width: rect.width, height: rect.height)
            }
            .frame(width: 1024, height: 1024))
            panel("The app icon, 1024 px", AppIconArtwork(pixels: 1024).frame(width: 1024, height: 1024)
                .background(Color(white: 0.86)))
        }
    }

    // MARK: The icon at every size

    private static var iconSizes: some View {
        let sizes = [512, 256, 128, 64, 32, 16]
        return VStack(alignment: .leading, spacing: 12) {
            label("The app icon at 512, 256, 128, 64, 32 and 16 px, each at its own pixels, on light and dark")
            ForEach([Color(white: 0.92), Color(white: 0.12)], id: \.self) { ground in
                HStack(alignment: .bottom, spacing: 20) {
                    ForEach(sizes, id: \.self) { pixels in
                        AppIconArtwork(pixels: pixels).frame(width: CGFloat(pixels), height: CGFloat(pixels))
                    }
                }
                .padding(16)
                .background(ground)
            }
            label("64, 32 and 16 px magnified ×8, every pixel as rendered")
            HStack(alignment: .bottom, spacing: 20) {
                ForEach([64, 32, 16], id: \.self) { pixels in
                    if let image = cgImage(AppIconArtwork(pixels: pixels)
                        .frame(width: CGFloat(pixels), height: CGFloat(pixels)), scale: 1)
                    {
                        magnified(image, by: 8)
                    }
                }
            }
            .padding(16)
            .background(Color(white: 0.92))
            label("The 64 px icon both ways, magnified ×8: the star free of the bar (as built), and the bar running into the star as the master draws it (OWNER-CHECKS 649)")
            HStack(alignment: .bottom, spacing: 20) {
                ForEach([true, false], id: \.self) { free in
                    if let image = cgImage(sixtyFour(starStandsFree: free), scale: 1) {
                        magnified(image, by: 8)
                    }
                }
            }
            .padding(16)
            .background(Color(white: 0.92))
        }
    }

    /// The 64 px icon's tile and mark with its own optics, the star standing
    /// free or not — the tile without the rim and the shadows, the same for
    /// both, so the two differ only where the bar meets the star.
    private static func sixtyFour(starStandsFree: Bool) -> some View {
        let pixels: CGFloat = 64
        let tile = pixels * AppIconSpec.body / AppIconSpec.canvas
        let rect = MarkSurface.appIcon.markRect(on: tile)
        let built = MarkOptics.forAppIcon(pixels: 64)
        let optics = MarkOptics(growth: built.growth, gap: built.gap, starStandsFree: starStandsFree, glow: built.glow)
        return ZStack {
            AppIconSpec.tileShape(side: tile).fill(Color.black)
            LitMark(optics: optics).frame(width: rect.width, height: rect.height)
        }
        .frame(width: tile, height: tile)
        .frame(width: pixels, height: pixels)
    }

    // MARK: The menu bar

    private static var menuBars: some View {
        VStack(alignment: .leading, spacing: 12) {
            label("The menu bar's template, normal · paused · needs attention, on a light and a dark bar, at 1x and 2x (left: actual size; right: magnified)")
            ForEach([false, true], id: \.self) { dark in
                HStack(alignment: .center, spacing: 32) {
                    ForEach([1, 2], id: \.self) { scale in
                        let images = [MenuBarIcon.State.normal, .paused, .needsAttention].compactMap {
                            templatePixels($0, scale: scale, ink: dark ? .white : NSColor(white: 0, alpha: 0.85))
                        }
                        HStack(spacing: 10) {
                            ForEach(images.indices, id: \.self) { index in
                                Image(decorative: images[index], scale: 1)
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: CGFloat(24 * scale))
                        .background(Color(white: dark ? 0.16 : 0.96))
                        HStack(spacing: 10) {
                            ForEach(images.indices, id: \.self) { index in
                                magnified(images[index], by: scale == 1 ? 8 : 4)
                            }
                        }
                        .padding(10)
                        .background(Color(white: dark ? 0.16 : 0.96))
                    }
                }
            }
        }
    }

    /// The template image drawn into a bitmap at `scale` and tinted the way
    /// the system tints it.
    private static func templatePixels(_ state: MenuBarIcon.State, scale: Int, ink: NSColor) -> CGImage? {
        guard let image = MenuBarIcon.image(state) else { return nil }
        let size = image.size
        let width = Int(size.width) * scale
        let height = Int(size.height) * scale
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: CGRect(origin: .zero, size: size))
        ink.set()
        CGRect(origin: .zero, size: size).fill(using: .sourceIn)
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }

    // MARK: The spark

    private static var sparks: some View {
        let grounds: [(String, AnyView)] = [
            ("white page", AnyView(Color.white)),
            ("paper", AnyView(Color(red: 0.98, green: 0.97, blue: 0.94))),
            ("mid grey", AnyView(Color(white: 0.5))),
            ("dark", AnyView(Color(white: 0.1))),
            ("black", AnyView(Color.black)),
        ]
        let appearances: [(String, DesignContext)] = [
            ("Light", DesignContext(reduceMotion: false, opaqueChrome: false, dark: false)),
            ("Dark", DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)),
            ("Increase Contrast, light", DesignContext(reduceMotion: false, opaqueChrome: true, dark: false)),
            ("Increase Contrast, dark", DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)),
        ]
        return VStack(alignment: .leading, spacing: 12) {
            label("""
            The spark as built: the white mark on the plate — the material as a flat stand-in (no blur), \
            darkened 54 % in every appearance, or the opaque #1C1C1C under Increase Contrast — at 1x and 2x, magnified
            """)
            ForEach(appearances.indices, id: \.self) { row in
                HStack(spacing: 16) {
                    Text(appearances[row].0).font(.system(size: 13)).foregroundStyle(.white).frame(width: 110, alignment: .leading)
                    ForEach(grounds.indices, id: \.self) { index in
                        VStack(spacing: 6) {
                            HStack(spacing: 12) {
                                ForEach([1, 2], id: \.self) { scale in
                                    if let image = cgImage(sparkOn(grounds[index].1, design: appearances[row].1),
                                                           scale: CGFloat(scale))
                                    {
                                        magnified(image, by: scale == 1 ? 4 : 2)
                                    }
                                }
                            }
                            Text(grounds[index].0).font(.system(size: 13)).foregroundStyle(.white)
                        }
                    }
                }
            }
        }
    }

    /// The spark as `SparkView` draws it, its glass replaced by the gallery's
    /// stand-in (`SparkStandIn`: the material as a flat layer, the plate's own
    /// darkening or opaque fill, the hairline, the white glyph).
    private static func sparkOn(_ ground: some View, design: DesignContext) -> some View {
        let side = Tokens.Shape.sparkDiameter
        return SparkStandIn(side: side, design: design)
            .environment(\.colorScheme, design.dark ? .dark : .light)
            .padding(6)
            .background(ground)
    }

    // MARK: Helpers

    private static func label(_ text: String) -> some View {
        Text(text).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
    }

    private static func cgImage(_ view: some View, scale: CGFloat) -> CGImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.cgImage
    }

    private static func magnified(_ image: CGImage, by factor: CGFloat) -> some View {
        Image(decorative: image, scale: 1)
            .interpolation(.none)
            .resizable()
            .frame(width: CGFloat(image.width) * factor, height: CGFloat(image.height) * factor)
    }
}
