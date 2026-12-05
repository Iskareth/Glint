//  ImageEncoderTests.swift — a capture into bytes, in memory, within
//  `ImageLimits` (PLAN §3.11 c3).
//
//  Synthetic images only: a solid one PNG takes in a few hundred bytes, and a
//  noisy one — seeded, so every run makes the same pixels — that PNG cannot
//  shrink. The byte cap is lowered to reach each step of
//  `ImageLimits.encodePlan` with small images: PNG, then JPEG, then the
//  scaled JPEG, and nothing when none fits.

import CoreGraphics
import Foundation
import GlintCore
import ImageIO
import Testing
@testable import GlintAccess

private let origin = ImageOrigin(appName: "FL Studio", windowTitle: "Mixer")

/// An sRGB image, solid magenta or seeded noise.
private func image(width: Int, height: Int, noise: Bool) -> CGImage? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let pixels = context.data?.assumingMemoryBound(to: UInt8.self)
    else { return nil }
    var state: UInt64 = 0x9E37_79B9_7F4A_7C15
    for index in 0 ..< width * height {
        if noise {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            pixels[index * 4] = UInt8(truncatingIfNeeded: state >> 24)
            pixels[index * 4 + 1] = UInt8(truncatingIfNeeded: state >> 32)
            pixels[index * 4 + 2] = UInt8(truncatingIfNeeded: state >> 40)
        } else {
            pixels[index * 4] = 255
            pixels[index * 4 + 1] = 0
            pixels[index * 4 + 2] = 255
        }
        pixels[index * 4 + 3] = 255
    }
    return context.makeImage()
}

/// What the bytes decode to, read back through ImageIO from memory.
private func decodedSize(_ data: Data) -> (width: Int, height: Int)? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    return (decoded.width, decoded.height)
}

/// Every attachment holds to the limits, and its bytes are the size it claims.
private func expectWithinLimits(_ attachment: ImageAttachment, cap: Int) {
    #expect(attachment.data.count <= cap)
    #expect(attachment.data.count <= ImageLimits.maxEncodedBytes)
    #expect(max(attachment.pixelWidth, attachment.pixelHeight) <= ImageLimits.maxLongEdge)
    let decoded = decodedSize(attachment.data)
    #expect(decoded?.width == attachment.pixelWidth)
    #expect(decoded?.height == attachment.pixelHeight)
    #expect(attachment.origin == origin)
}

@Test func aSolidImageIsPNG() throws {
    let solid = try #require(image(width: 64, height: 48, noise: false))
    let encoded = try #require(ImageEncoder().encode(solid, origin: origin))
    #expect(encoded.step == .png)
    #expect(encoded.attachment.format == .png)
    #expect(encoded.attachment.pixelWidth == 64)
    #expect(encoded.attachment.pixelHeight == 48)
    expectWithinLimits(encoded.attachment, cap: ImageLimits.maxEncodedBytes)
}

/// PNG, then JPEG, then the scaled JPEG — each taken exactly when the one
/// before it is over the cap.
@Test func eachStepIsTakenWhenTheOneBeforeIsOverTheCap() throws {
    let noisy = try #require(image(width: 256, height: 256, noise: true))
    let png = try #require(ImageEncoder.data(for: .png, of: noisy)).data.count
    let jpeg = try #require(ImageEncoder.data(for: .jpeg(quality: 0.85), of: noisy)).data.count
    let scaled = try #require(ImageEncoder.data(for: .jpegScaled(quality: 0.85, scale: 0.75), of: noisy)).data.count
    // The fixture is only useful if each step is smaller than the last.
    try #require(png > jpeg && jpeg > scaled, "png \(png), jpeg \(jpeg), scaled \(scaled)")

    let asPNG = try #require(ImageEncoder(maxBytes: png).encode(noisy, origin: origin))
    #expect(asPNG.step == .png)
    expectWithinLimits(asPNG.attachment, cap: png)

    let asJPEG = try #require(ImageEncoder(maxBytes: png - 1).encode(noisy, origin: origin))
    #expect(asJPEG.step == .jpeg(quality: 0.85))
    #expect(asJPEG.attachment.format == .jpeg)
    #expect(asJPEG.attachment.pixelWidth == 256)
    expectWithinLimits(asJPEG.attachment, cap: png - 1)

    let asScaled = try #require(ImageEncoder(maxBytes: jpeg - 1).encode(noisy, origin: origin))
    #expect(asScaled.step == .jpegScaled(quality: 0.85, scale: 0.75))
    #expect(asScaled.attachment.format == .jpeg)
    #expect(asScaled.attachment.pixelWidth == 192)
    #expect(asScaled.attachment.pixelHeight == 192)
    expectWithinLimits(asScaled.attachment, cap: jpeg - 1)

    // Nothing fits: refused, never cut.
    #expect(ImageEncoder(maxBytes: scaled - 1).encode(noisy, origin: origin) == nil)
}

/// An image over the long-edge limit is scaled to it before any step.
@Test func anOversizeImageIsFittedFirst() throws {
    let wide = try #require(image(width: 2400, height: 1000, noise: false))
    let encoded = try #require(ImageEncoder().encode(wide, origin: origin))
    #expect(encoded.attachment.pixelWidth == 1920)
    #expect(encoded.attachment.pixelHeight == 800)
    expectWithinLimits(encoded.attachment, cap: ImageLimits.maxEncodedBytes)
}

/// A cap above the attachment's own is the attachment's own.
@Test func theCapNeverExceedsTheLimits() {
    #expect(ImageEncoder(maxBytes: .max).maxBytes == ImageLimits.maxEncodedBytes)
    #expect(ImageEncoder().maxBytes == ImageLimits.maxEncodedBytes)
}
