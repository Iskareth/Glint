//  IconRenders.swift — the icon surfaces as PNGs, for looking at.
//
//  A mark is judged by eye, and every icon round of M1 was settled by
//  rasterising it and looking rather than by reasoning about control points.
//  This keeps that loop in the repo instead of in a scratch file.

import AppKit
import GlintUI
import SwiftUI

@MainActor
enum IconRenders {
    static func write(into directory: URL) {
        // The Welcome badge (D6), large enough to judge its light and at the
        // sizes onboarding draws it.
        render(HeroBadge(side: 240).padding(60).background(Color(white: 0.06)),
               to: directory.appendingPathComponent("hero-large.png"), scale: 2)
        render(HStack(spacing: 24) {
            ForEach([64, 96], id: \.self) { side in
                HeroBadge(side: CGFloat(side))
            }
        }
        .padding(40)
        .background(Color(red: 0x0E / 255, green: 0x0E / 255, blue: 0x12 / 255)),
        to: directory.appendingPathComponent("hero-at-size.png"), scale: 2)

        // The bare silhouette, which is what the menu bar draws, and every
        // surface's mark at its own size and share of its canvas.
        render(HStack(spacing: 16) {
            ForEach([18, 24, 36, 72], id: \.self) { side in
                GlintMark(displayScale: 3).fill(.black).frame(width: CGFloat(side), height: CGFloat(side))
            }
        }
        .padding(20)
        .background(Color.white),
        to: directory.appendingPathComponent("mark-silhouette.png"), scale: 3)
        render(HStack(alignment: .center, spacing: 16) {
            ForEach(MarkSurface.allCases.filter { $0.canvas <= 96 }, id: \.self) { surface in
                let rect = surface.markRect()
                ZStack(alignment: .topLeading) {
                    Rectangle().stroke(Color.black.opacity(0.15), lineWidth: 0.5)
                    GlintMark(displayScale: 3).fill(.black)
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                }
                .frame(width: surface.canvas, height: surface.canvas)
            }
        }
        .padding(20)
        .background(Color.white),
        to: directory.appendingPathComponent("mark-surfaces.png"), scale: 3)

        // The capsule's trailing glyph, at the size the popover draws it and
        // magnified beside it, on the dark glass it is drawn for.
        render(VStack(spacing: 22) {
            ForEach([16, 18, 22, 96], id: \.self) { side in
                SparkGlyph(size: CGFloat(side), standalone: true, shimmering: false)
            }
        }
        .padding(24)
        .background(Color(white: 0.18)),
        to: directory.appendingPathComponent("capsule-glyph.png"), scale: 4)
    }

    static func render(_ view: some View, to url: URL, scale: CGFloat) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else {
            FileHandle.standardError.write(Data("could not render \(url.lastPathComponent)\n".utf8))
            return
        }
        try? png.write(to: url)
    }
}
