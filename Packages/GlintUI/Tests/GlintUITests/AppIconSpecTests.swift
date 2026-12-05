//  AppIconSpecTests.swift — the app icon's grid, its asset catalog and the
//  committed PNGs and `.icon` (M6a, O3, D34; M10a, G3·2b lit).
//
//  The PNGs under `App/Assets.xcassets/AppIcon.appiconset/` are rendered by
//  `swift run GlintUIDemo --render-app-icon` and committed; these tests read
//  them back from the repository, so a set that drifted from `AppIconSpec` or
//  from `AppIconArtwork` — a missing size, a wrong pixel count, a hand-edited
//  `Contents.json`, artwork changed without re-rendering — fails here rather
//  than in actool or on the owner's Dock.

import Foundation
import ImageIO
import SwiftUI
import Testing
@testable import GlintUI

/// The repository root, from this file's own path:
/// `Packages/GlintUI/Tests/GlintUITests/AppIconSpecTests.swift`.
private let repositoryRoot: URL = {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { url.deleteLastPathComponent() }
    return url
}()

private let iconSet = repositoryRoot.appendingPathComponent("App/Assets.xcassets/AppIcon.appiconset")

@Test func theGrid() {
    // Apple's macOS grid: a 1024 canvas, a 824 body inset 100 a side.
    #expect(AppIconSpec.canvas == 1024)
    #expect(AppIconSpec.bodyInset == 100)
    #expect(AppIconSpec.body == 824)
    #expect(AppIconSpec.body == AppIconSpec.canvas - 2 * AppIconSpec.bodyInset)
    // G3·2b's mark across 76 % of the tile (DESIGN decision 343), and what
    // that makes it at every size the optics are stated at.
    #expect(AppIconSpec.markFraction == 0.76)
    for (pixels, width) in [(1024, 626.24), (128, 78.28), (64, 39.14), (32, 19.57), (16, 9.785)] {
        #expect(abs(AppIconSpec.markWidth(pixels: pixels) - width) < 0.005,
                "the \(pixels) px icon's mark is \(AppIconSpec.markWidth(pixels: pixels)) px wide")
    }
    // Apple's template radius: 0.225 of the body, drawn continuous.
    #expect(AppIconSpec.cornerFraction == 0.225)
    #expect(AppIconSpec.tileShape(side: 824).style == .continuous)

    // Ten images: five point sizes, each at @1x and @2x.
    #expect(AppIconSpec.entries.count == 10)
    #expect(AppIconSpec.entries.map(\.points) == [16, 16, 32, 32, 128, 128, 256, 256, 512, 512])
    #expect(AppIconSpec.entries.map(\.scale) == [1, 2, 1, 2, 1, 2, 1, 2, 1, 2])
    #expect(AppIconSpec.entries.map(\.pixels) == [16, 32, 32, 64, 128, 256, 256, 512, 512, 1024])
    #expect(Set(AppIconSpec.entries.map(\.filename)).count == 10)
    #expect(AppIconSpec.filename(points: 16, scale: 1) == "icon_16x16.png")
    #expect(AppIconSpec.filename(points: 512, scale: 2) == "icon_512x512@2x.png")

    // The `.icon`'s full-bleed canvas puts the mark at the same 76 %, centred.
    let layer = AppIconSpec.iconLayerMarkRect
    #expect(abs(layer.width - 1024 * 0.76) < 1e-9 && abs(layer.midX - 512) < 1e-9 && abs(layer.midY - 512) < 1e-9)
}

@Test func contentsJSONGolden() throws {
    // What Xcode itself writes for a macOS app icon set, byte for byte.
    let golden = """
    {
      "images" : [
        {
          "filename" : "icon_16x16.png",
          "idiom" : "mac",
          "scale" : "1x",
          "size" : "16x16"
        },
        {
          "filename" : "icon_16x16@2x.png",
          "idiom" : "mac",
          "scale" : "2x",
          "size" : "16x16"
        },
        {
          "filename" : "icon_32x32.png",
          "idiom" : "mac",
          "scale" : "1x",
          "size" : "32x32"
        },
        {
          "filename" : "icon_32x32@2x.png",
          "idiom" : "mac",
          "scale" : "2x",
          "size" : "32x32"
        },
        {
          "filename" : "icon_128x128.png",
          "idiom" : "mac",
          "scale" : "1x",
          "size" : "128x128"
        },
        {
          "filename" : "icon_128x128@2x.png",
          "idiom" : "mac",
          "scale" : "2x",
          "size" : "128x128"
        },
        {
          "filename" : "icon_256x256.png",
          "idiom" : "mac",
          "scale" : "1x",
          "size" : "256x256"
        },
        {
          "filename" : "icon_256x256@2x.png",
          "idiom" : "mac",
          "scale" : "2x",
          "size" : "256x256"
        },
        {
          "filename" : "icon_512x512.png",
          "idiom" : "mac",
          "scale" : "1x",
          "size" : "512x512"
        },
        {
          "filename" : "icon_512x512@2x.png",
          "idiom" : "mac",
          "scale" : "2x",
          "size" : "512x512"
        }
      ],
      "info" : {
        "author" : "xcode",
        "version" : 1
      }
    }

    """
    #expect(AppIconSpec.contentsJSON() == golden)
    // And it is JSON, not just text that looks like it.
    let parsed = try JSONSerialization.jsonObject(with: Data(AppIconSpec.contentsJSON().utf8))
    let images = try #require((parsed as? [String: Any])?["images"] as? [[String: String]])
    #expect(images.count == 10)
    #expect(images.allSatisfy { $0["idiom"] == "mac" })
    _ = try JSONSerialization.jsonObject(with: Data(AppIconSpec.catalogContentsJSON().utf8))
}

@Test func committedPNGsHaveTheirSizes() throws {
    // The committed set is the one the spec describes: its `Contents.json`
    // byte for byte, the catalog's own `Contents.json`, and every image it
    // names, read by ImageIO at exactly points × scale pixels.
    let contents = try String(contentsOf: iconSet.appendingPathComponent("Contents.json"), encoding: .utf8)
    #expect(contents == AppIconSpec.contentsJSON(), "the committed Contents.json is not AppIconSpec's")
    let catalog = try String(contentsOf: iconSet.deletingLastPathComponent().appendingPathComponent("Contents.json"),
                             encoding: .utf8)
    #expect(catalog == AppIconSpec.catalogContentsJSON())

    let parsed = try JSONSerialization.jsonObject(with: Data(contents.utf8))
    let images = try #require((parsed as? [String: Any])?["images"] as? [[String: String]])
    #expect(images.count == AppIconSpec.entries.count)
    for (image, entry) in zip(images, AppIconSpec.entries) {
        let name = try #require(image["filename"])
        #expect(name == entry.filename)
        let url = iconSet.appendingPathComponent(name)
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil), "\(name) is missing")
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let width = properties[kCGImagePropertyPixelWidth] as? Int
        let height = properties[kCGImagePropertyPixelHeight] as? Int
        #expect(width == entry.pixels && height == entry.pixels,
                "\(name) is \(width ?? -1) × \(height ?? -1), not \(entry.pixels) px")
    }
    // Nothing else in the set: actool warns about a file no slot names.
    let files = try FileManager.default.contentsOfDirectory(atPath: iconSet.path).filter { !$0.hasPrefix(".") }
    #expect(Set(files) == Set(AppIconSpec.entries.map(\.filename) + ["Contents.json"]),
            "the set holds \(files.sorted())")
}

/// An image drawn into 8-bit premultiplied sRGB, four bytes a pixel.
private func srgbBytes(_ image: CGImage) -> [UInt8]? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    let (width, height) = (image.width, image.height)
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
        guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return true
    }
    return drawn ? bytes : nil
}

/// The set is rendered on macOS 27, and macOS 15 draws its `.continuous`
/// corners up to ~0.9 px elsewhere (below), so on an older macOS, CI's
/// macOS 15 runner among them, the comparison cannot pass and is not run.
/// On macOS 27 and later it always runs: a later macOS that moves the
/// corners again fails here, on the maintainer's Mac, and the set is
/// re-rendered there.
private let iconSetRenderPlatform = 27

@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= iconSetRenderPlatform,
               "the PNG set is rendered on macOS 27; older systems draw its corners elsewhere"))
func committedPNGsAreTheArtwork() throws {
    // What holds the shipped pixels to the artwork: each committed PNG is
    // `AppIconArtwork(pixels:)` rendered at its own pixels and scale 1, the
    // way `--render-app-icon` draws it, compared byte for byte in 8-bit
    // premultiplied sRGB. The renderer is not bit-stable from run to run — a
    // fresh render measured against the set on 2026-10-10 differed by 1 LSB in
    // at most 18 of the 1024 px image's 4.2 million channels and in none at
    // 128 px and below — so a channel may be off by `noise`, and nothing more.
    // A reading above it is the artwork having moved: re-run
    // `--render-app-icon` and commit the set; never widen `noise` to absorb it.
    // The platform moves it too: the set was re-rendered on macOS 27
    // (2026-11-16, M1 Pro) because its `.continuous` corners are drawn up to
    // ~0.9 px from where macOS 15 drew them at 1024 px — every channel over
    // `noise` was in the four corner arcs, the straight edges, the field's
    // colours and the crystal unchanged. The Intel macOS 15 baseline is gone.
    let noise = 2
    var fresh: [Int: [UInt8]] = [:]
    for entry in AppIconSpec.entries {
        let url = iconSet.appendingPathComponent(entry.filename)
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil), "\(entry.filename) is missing")
        let committed = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil).flatMap(srgbBytes),
                                     "\(entry.filename) could not be read")
        if fresh[entry.pixels] == nil {
            let side = CGFloat(entry.pixels)
            let renderer = ImageRenderer(content: AppIconArtwork(pixels: entry.pixels).frame(width: side, height: side))
            renderer.scale = 1
            fresh[entry.pixels] = try #require(renderer.cgImage.flatMap(srgbBytes),
                                               "AppIconArtwork(pixels: \(entry.pixels)) did not render")
        }
        let drawn = try #require(fresh[entry.pixels])
        try #require(drawn.count == committed.count,
                     "\(entry.filename) holds \(committed.count / 4) pixels, the artwork \(drawn.count / 4)")
        var worst = 0
        var over = 0
        var first: Int?
        for index in drawn.indices {
            let delta = abs(Int(drawn[index]) - Int(committed[index]))
            worst = max(worst, delta)
            if delta > noise {
                over += 1
                if first == nil { first = index }
            }
        }
        let at = first.map { "(\($0 / 4 % entry.pixels), \($0 / 4 / entry.pixels))" } ?? "nowhere"
        #expect(over == 0, """
        \(entry.filename) is not AppIconArtwork(pixels: \(entry.pixels)): \(over) channels differ by more than \(noise) \
        (worst \(worst), first at \(at)) — re-run --render-app-icon and commit the set
        """)
    }
}

@Test func theIconLayersAreTheMarksGeometry() throws {
    // What holds the `.icon` to the mark: each committed layer is exactly
    // `AppIconSpec.iconLayerSVG` — the mark's geometry through `SVGPathData` on
    // the 1024 full-bleed canvas — and `icon.json` names both layers.
    let icon = repositoryRoot.appendingPathComponent("App/AppIcon.icon")
    for layer in AppIconSpec.IconLayer.allCases {
        let svg = try String(contentsOf: icon.appendingPathComponent("Assets/\(layer.filename)"), encoding: .utf8)
        #expect(svg == AppIconSpec.iconLayerSVG(layer),
                "\(layer.filename) is not AppIconSpec.iconLayerSVG(.\(layer)) — re-run --render and copy app-icon-layers/")
    }
    // The generated layers are the mark: the orbit and the star at 76 % of
    // the canvas, on the canvas's own view box, and the glow round the star.
    for (layer, part) in [(AppIconSpec.IconLayer.orbit, MarkPart.orbit), (.star, .star)] {
        let data = SVGPathData.svg(GlintMark(part).path(in: AppIconSpec.iconLayerMarkRect).cgPath)
        let svg = AppIconSpec.iconLayerSVG(layer)
        #expect(svg.contains("d=\"\(data)\""), "\(layer.filename) does not draw the mark's \(part)")
    }
    for layer in AppIconSpec.IconLayer.allCases {
        #expect(AppIconSpec.iconLayerSVG(layer).contains("viewBox=\"0 0 1024 1024\""), "\(layer.filename) is not on the 1024 canvas")
    }
    // The orbit's light runs straight down the ring, far grey to white, and
    // the glow is centred on the star at 1.25 × its height.
    let orbit = AppIconSpec.iconLayerSVG(.orbit)
    let fit = try #require(MarkGeometry.fitting(AppIconSpec.iconLayerMarkRect))
    let top = SVGPathData.number(MarkGeometry.ringBounds.top * fit.a + fit.ty, precision: 2)
    let bottom = SVGPathData.number(MarkGeometry.ringBounds.bottom * fit.a + fit.ty, precision: 2)
    #expect(orbit.contains("x1=\"512\" y1=\"\(top)\" x2=\"512\" y2=\"\(bottom)\""))
    #expect(orbit.contains("stop-color=\"#80828C\"") && orbit.contains("stop-color=\"#DCDDE2\"")
        && orbit.contains("stop-color=\"#FFFFFF\""))
    let centre = MarkGeometry.starCentre.applying(fit)
    let glow = AppIconSpec.iconLayerSVG(.glow)
    #expect(glow.contains("cx=\"\(SVGPathData.number(centre.x, precision: 2))\" cy=\"\(SVGPathData.number(centre.y, precision: 2))\""))
    #expect(glow.contains("r=\"\(SVGPathData.number(40 * fit.a, precision: 2))\""))

    // The `.icon`'s ground is black, and it names the three layers.
    let json = try Data(contentsOf: icon.appendingPathComponent("icon.json"))
    let parsed = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
    let groups = try #require(parsed["groups"] as? [[String: Any]])
    let names = groups.flatMap { ($0["layers"] as? [[String: Any]]) ?? [] }.compactMap { $0["image-name"] as? String }
    #expect(Set(names) == Set(AppIconSpec.IconLayer.allCases.map(\.filename)))
    let fill = try #require(parsed["fill"] as? [String: Any])
    #expect(fill["solid"] as? String == "extended-srgb:0.00000,0.00000,0.00000,1.00000", "the .icon's ground is \(fill)")
    // Listed top first: the star over the glow over the orbit.
    #expect(names == ["star.svg", "glow.svg", "orbit.svg"])
}
