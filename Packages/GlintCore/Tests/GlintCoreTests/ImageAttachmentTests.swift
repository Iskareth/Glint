//  ImageAttachmentTests.swift — every screenshot that exists is within the
//  limits, is what its format says, and never prints its bytes (PLAN §3.11).

import Foundation
import Testing
@testable import GlintCore

private let origin = ImageOrigin(appName: "FL Studio", windowTitle: "Mixer")
private let jpegMagic = Data([0xFF, 0xD8, 0xFF, 0xE0])

/// Bytes that start with PNG's signature; nothing decodes them.
private func png(bytes: Int = 64) -> Data {
    Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 0x2A, count: max(0, bytes - 8))
}

private func make(_ data: Data = png(), format: ImageFormat = .png, width: Int = 640,
                  height: Int = 400) -> ImageAttachment?
{
    ImageAttachment(data: data, format: format, pixelWidth: width, pixelHeight: height, origin: origin)
}

@Test func theLongEdgeCapIsInclusive() {
    #expect(make(width: ImageLimits.maxLongEdge, height: 10) != nil)
    #expect(make(width: 10, height: ImageLimits.maxLongEdge) != nil)
    #expect(make(width: ImageLimits.maxLongEdge + 1, height: 10) == nil)
    #expect(make(width: 10, height: ImageLimits.maxLongEdge + 1) == nil)
}

@Test func theByteCapIsInclusive() {
    #expect(make(png(bytes: ImageLimits.maxEncodedBytes)) != nil)
    #expect(make(png(bytes: ImageLimits.maxEncodedBytes + 1)) == nil)
}

@Test func emptyOrSizelessImagesAreRefused() {
    #expect(make(Data()) == nil)
    #expect(make(width: 0) == nil)
    #expect(make(height: -1) == nil)
}

@Test func theBytesMustBeWhatTheFormatSays() {
    #expect(make(jpegMagic + Data(count: 32), format: .jpeg) != nil)
    #expect(make(jpegMagic + Data(count: 32), format: .png) == nil, "JPEG bytes labelled PNG")
    #expect(make(png(), format: .jpeg) == nil, "PNG bytes labelled JPEG")
    #expect(make(Data("GIF89a-not-a-png".utf8)) == nil)
}

@Test func theWireFormsAreBase64() throws {
    let image = try #require(make(jpegMagic + Data(count: 4), format: .jpeg))
    #expect(image.mediaType == "image/jpeg")
    #expect(image.base64 == (jpegMagic + Data(count: 4)).base64EncodedString())
    #expect(image.dataURL == "data:image/jpeg;base64,\(image.base64)")
    #expect(try #require(make()).mediaType == "image/png")
}

@Test func thePlaceholderKeepsTheSizeAndTheAppOnly() throws {
    let image = try #require(make())
    #expect(image.placeholder == ScreenshotPlaceholder(pixelWidth: 640, pixelHeight: 400, appName: "FL Studio"))
}

/// A log line or a failed test's message never carries the image.
@Test func describingAnImageNeverPrintsItsBytes() throws {
    let image = try #require(make(png(bytes: 182_000)))
    let prefix = String(image.base64.prefix(12))
    for text in [image.description, image.debugDescription, String(describing: image), "\(image)"] {
        #expect(!text.contains(prefix), "the base64 prefix")
        #expect(!text.contains("data:"), "a data URL")
        #expect(!text.contains("iVBORw0KGgo"), "PNG's base64 signature")
    }
    #expect(image.description == "screenshot 640×400 png 182 KB")
}

@Test func fitScalesTheLongEdgeDownAndNeverUp() {
    #expect(ImageLimits.fit(pixelWidth: 640, pixelHeight: 400) == (640, 400))
    #expect(ImageLimits.fit(pixelWidth: 1_920, pixelHeight: 1_080) == (1_920, 1_080))
    #expect(ImageLimits.fit(pixelWidth: 3_840, pixelHeight: 2_160) == (1_920, 1_080))
    #expect(ImageLimits.fit(pixelWidth: 1_000, pixelHeight: 5_000) == (384, 1_920))
    #expect(ImageLimits.fit(pixelWidth: 100_000, pixelHeight: 1) == (1_920, 1), "never below one pixel")
    let square = ImageLimits.fit(pixelWidth: 4_000, pixelHeight: 4_000)
    #expect(square.width * square.height <= 3_690_000, "under Claude Sonnet's 3.75 MP")
}

@Test func theEncodePlanIsLosslessFirst() {
    #expect(ImageLimits.encodePlan.first == .png)
    #expect(ImageLimits.encodePlan == [.png, .jpeg(quality: 0.85), .jpegScaled(quality: 0.85, scale: 0.75)])
}
