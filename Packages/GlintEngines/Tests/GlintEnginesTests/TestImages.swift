//  TestImages.swift — screenshots for the engines' tests, made in memory.
//
//  Synthetic bytes behind a real signature: `ImageAttachment` checks the
//  signature and the limits, and nothing in the engines or the fakes decodes
//  the pixels. The filler is pseudo-random, so its base64 holds every
//  character of the alphabet — `/` and `+` included, which a JSON encoder
//  may escape — and the same seed gives the same bytes on every run. Never
//  a capture of anything: no screen is read and nothing is written to disk.

import Foundation
import GlintCore
import Testing

enum TestImages {
    static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    static let jpegSignature: [UInt8] = [0xFF, 0xD8, 0xFF]

    /// `bytes` bytes in all, the signature first.
    static func data(_ format: ImageFormat, bytes: Int, seed: UInt64 = 0x5EED) -> Data {
        let signature = format == .png ? pngSignature : jpegSignature
        var state = seed
        var data = Data(signature)
        data.reserveCapacity(max(bytes, signature.count))
        while data.count < bytes {
            // A 64-bit LCG (Knuth's MMIX constants): fast, and the same on every run.
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            data.append(UInt8(truncatingIfNeeded: state >> 33))
        }
        return data
    }

    static func attachment(_ format: ImageFormat = .png, bytes: Int = 64, width: Int = 640, height: Int = 400,
                           app: String = "FL Studio", title: String? = nil,
                           seed: UInt64 = 0x5EED) throws -> ImageAttachment
    {
        try #require(ImageAttachment(data: data(format, bytes: bytes, seed: seed), format: format,
                                     pixelWidth: width, pixelHeight: height,
                                     origin: ImageOrigin(appName: app, windowTitle: title)))
    }

    /// The largest attachment Glint makes: `ImageLimits.maxEncodedBytes` of
    /// encoded bytes, its long edge at `ImageLimits.maxLongEdge`.
    static func atTheCap(_ format: ImageFormat = .png) throws -> ImageAttachment {
        try attachment(format, bytes: ImageLimits.maxEncodedBytes, width: ImageLimits.maxLongEdge,
                       height: ImageLimits.maxLongEdge * 10 / 16)
    }
}
