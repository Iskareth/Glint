//  AppIconRenders.swift — the app icon's PNG set, rendered from the mark.
//
//  `swift run GlintUIDemo --render-app-icon <AppIcon.appiconset>` writes the
//  ten PNGs `AppIconSpec.entries` names and the set's `Contents.json`, and —
//  when the folder sits in an `.xcassets` catalog — the catalog's own
//  `Contents.json`. Run it from `Packages/GlintUI` and commit what it writes:
//
//      (cd Packages/GlintUI && swift run GlintUIDemo \
//          --render-app-icon ../../App/Assets.xcassets/AppIcon.appiconset < /dev/null)
//
//  Every image is `AppIconArtwork` at its own pixel size, rendered at scale 1,
//  so a 32 px image is drawn at 32 px (D7's per-size detail) rather than
//  shrunk from the 1024 master.

import AppKit
import GlintUI
import SwiftUI

@MainActor
enum AppIconRenders {
    /// Writes the icon set into `directory`. False if anything could not be
    /// written, with the reason on standard error.
    static func writeIconSet(into directory: URL) -> Bool {
        var ok = true
        for entry in AppIconSpec.entries {
            let url = directory.appendingPathComponent(entry.filename)
            guard let png = png(AppIconArtwork(pixels: entry.pixels), pixels: entry.pixels) else {
                FileHandle.standardError.write(Data("could not render \(entry.filename)\n".utf8))
                ok = false
                continue
            }
            ok = write(png, to: url) && ok
        }
        ok = write(Data(AppIconSpec.contentsJSON().utf8),
                   to: directory.appendingPathComponent("Contents.json")) && ok
        let catalog = directory.deletingLastPathComponent()
        if catalog.pathExtension == "xcassets" {
            ok = write(Data(AppIconSpec.catalogContentsJSON().utf8),
                       to: catalog.appendingPathComponent("Contents.json")) && ok
        }
        return ok
    }

    /// The previews `--render` adds to the icon renders: every size of the set
    /// side by side at its own pixels, and the full-bleed artwork the `.icon`'s
    /// layers are judged against.
    static func writePreviews(into directory: URL) {
        let sizes = AppIconSpec.entries.map(\.pixels).filter { $0 <= 256 }
        IconRenders.render(HStack(alignment: .bottom, spacing: 12) {
            ForEach(Array(Set(sizes)).sorted(), id: \.self) { pixels in
                AppIconArtwork(pixels: pixels)
            }
        }
        .padding(16)
        .background(Color(white: 0.92)),
        to: directory.appendingPathComponent("app-icon-sizes.png"), scale: 1)
        if let png = png(AppIconArtwork(pixels: 1024, fullBleed: true), pixels: 1024) {
            _ = write(png, to: directory.appendingPathComponent("app-icon-full-bleed.png"))
        }
        // The `.icon`'s SVG layers, generated from the mark — copy them into
        // `App/AppIcon.icon/Assets/` after a change to the mark;
        // `AppIconSpecTests` fails until the committed ones match.
        let layers = directory.appendingPathComponent("app-icon-layers")
        try? FileManager.default.createDirectory(at: layers, withIntermediateDirectories: true)
        for layer in AppIconSpec.IconLayer.allCases {
            _ = write(Data(AppIconSpec.iconLayerSVG(layer).utf8), to: layers.appendingPathComponent(layer.filename))
        }
    }

    /// One image at exactly `pixels` × `pixels`, as PNG data.
    private static func png(_ view: some View, pixels: Int) -> Data? {
        let renderer = ImageRenderer(content: view.frame(width: CGFloat(pixels), height: CGFloat(pixels)))
        renderer.scale = 1
        guard let image = renderer.cgImage,
              image.width == pixels, image.height == pixels
        else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    private static func write(_ data: Data, to url: URL) -> Bool {
        do {
            try data.write(to: url)
            return true
        } catch {
            FileHandle.standardError.write(Data("could not write \(url.path): \(error)\n".utf8))
            return false
        }
    }
}
