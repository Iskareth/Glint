//  ImageEncoder.swift — a captured image into bytes, in memory only
//  (PLAN §3.11 c3).
//
//  "Held in memory only and sent as base64 — never written to disk, not even
//  as a temporary file." So the encoder writes into an `NSMutableData` through
//  `CGImageDestinationCreateWithData` and nothing else: no URL, no path, no
//  file API of any kind (`NoImageFilesTests` holds that for every file that
//  names an image type). The result is an `ImageAttachment`, built through its
//  failable initialiser, so whatever comes out is within `ImageLimits` and
//  its bytes are what its format says.
//
//  The plan is `ImageLimits.encodePlan`: PNG first, so text in a screenshot
//  stays sharp; JPEG when PNG is over the byte cap; then JPEG of the image
//  scaled down again. A capture that fits none of them is refused, never cut.

import CoreGraphics
import Foundation
import GlintCore
import ImageIO

public struct ImageEncoder: Sendable {
    /// The byte cap the plan's steps are tried against. Only tests lower it,
    /// to reach the later steps with small images; an `ImageAttachment` holds
    /// to `ImageLimits.maxEncodedBytes` whatever this says.
    public let maxBytes: Int

    public init(maxBytes: Int = ImageLimits.maxEncodedBytes) {
        self.maxBytes = min(maxBytes, ImageLimits.maxEncodedBytes)
    }

    /// An attachment and the step that made it, for the log line.
    public struct Encoded: Sendable {
        public let attachment: ImageAttachment
        public let step: ImageLimits.Step
    }

    /// `image` as an attachment from `origin`, or nil when no step of the
    /// plan fits the cap.
    public func encode(_ image: CGImage, origin: ImageOrigin) -> Encoded? {
        guard let fitted = Self.fitted(image) else { return nil }
        for step in ImageLimits.encodePlan {
            guard let (data, format, width, height) = Self.data(for: step, of: fitted),
                  data.count <= maxBytes,
                  let attachment = ImageAttachment(data: data, format: format, pixelWidth: width,
                                                   pixelHeight: height, origin: origin)
            else { continue }
            return Encoded(attachment: attachment, step: step)
        }
        captureLog.error("""
        no encoding of a \(fitted.width, privacy: .public)×\(fitted.height, privacy: .public) capture \
        fits \(self.maxBytes, privacy: .public) bytes
        """)
        return nil
    }

    // MARK: The steps

    /// The image within `ImageLimits.maxLongEdge`, scaled down if it is not.
    /// The capturer asks the system for a fitted size, so this is a belt.
    static func fitted(_ image: CGImage) -> CGImage? {
        let size = ImageLimits.fit(pixelWidth: image.width, pixelHeight: image.height)
        guard size.width != image.width || size.height != image.height else { return image }
        return scaled(image, width: size.width, height: size.height, opaque: false)
    }

    /// One step's bytes, its format and the pixel size they encode.
    static func data(for step: ImageLimits.Step, of image: CGImage)
        -> (data: Data, format: ImageFormat, width: Int, height: Int)?
    {
        switch step {
        case .png:
            return encode(image, as: .png, quality: nil).map { ($0, .png, image.width, image.height) }
        case let .jpeg(quality):
            return encode(image, as: .jpeg, quality: quality).map { ($0, .jpeg, image.width, image.height) }
        case let .jpegScaled(quality, scale):
            let width = max(1, Int((Double(image.width) * scale).rounded()))
            let height = max(1, Int((Double(image.height) * scale).rounded()))
            guard let smaller = scaled(image, width: width, height: height, opaque: true) else { return nil }
            return encode(smaller, as: .jpeg, quality: quality).map { ($0, .jpeg, width, height) }
        }
    }

    /// ImageIO into memory. The one destination this file creates is
    /// `CGImageDestinationCreateWithData`.
    private static func encode(_ image: CGImage, as format: ImageFormat, quality: Double?) -> Data? {
        let buffer = NSMutableData()
        let type = switch format {
        case .png: "public.png"
        case .jpeg: "public.jpeg"
        }
        guard let destination = CGImageDestinationCreateWithData(buffer as CFMutableData, type as CFString, 1, nil)
        else { return nil }
        var properties: [CFString: Any] = [:]
        if let quality { properties[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return buffer as Data
    }

    /// `image` drawn at `width` × `height` in sRGB. Opaque for JPEG, which has
    /// no alpha to keep.
    private static func scaled(_ image: CGImage, width: Int, height: Int, opaque: Bool) -> CGImage? {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: alpha.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
