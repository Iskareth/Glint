//  ImageAttachment.swift — a screenshot the user drew, as it travels to an
//  engine (PLAN §3.11).
//
//  The hard rule this type serves: a capture is "held in memory only and sent
//  as base64 — never written to disk, not even as a temporary file". So it is
//  a value holding encoded bytes and nothing that names a file: no URL, no
//  path, and no `Codable` conformance, so no encoder can write one out by
//  accident. A pinned conversation keeps a `ScreenshotPlaceholder` instead —
//  the size and the app, never the image (owner, 2026-10-07).
//
//  Printing one never prints the image: `description` is a size and a byte
//  count, so a log line or a failed test's message cannot carry the pixels.

import Foundation

/// How the bytes are encoded. PNG first, JPEG when PNG is over the byte cap
/// (`ImageLimits.encodePlan`).
public enum ImageFormat: String, Sendable, CaseIterable {
    case png
    case jpeg

    /// The media type both providers name it by.
    public var mediaType: String {
        switch self {
        case .png: "image/png"
        case .jpeg: "image/jpeg"
        }
    }

    /// The signature an encoded file of this format starts with. An
    /// attachment whose bytes do not start with it is refused: a mislabelled
    /// image is a Glint bug, and a provider would reject or misread it.
    var magic: [UInt8] {
        switch self {
        case .png: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        case .jpeg: [0xFF, 0xD8, 0xFF]
        }
    }

    func matches(_ data: Data) -> Bool {
        data.count >= magic.count && data.prefix(magic.count).elementsEqual(magic)
    }
}

/// Where a screenshot was taken: the app whose window was under the drawn
/// rectangle, and its title. The question is answered about that app, not
/// about the one Glint was invoked in (DESIGN decision L3), so this travels
/// to the model in the `<image>` element.
public struct ImageOrigin: Sendable, Equatable {
    public let appName: String
    /// `nil` when the window has no title or the system did not say.
    public let windowTitle: String?

    public init(appName: String, windowTitle: String?) {
        self.appName = appName
        self.windowTitle = windowTitle
    }
}

/// One screenshot, encoded and in memory. Only the failable initialiser makes
/// one, so every attachment that exists is within `ImageLimits` and its bytes
/// are what its format says.
public struct ImageAttachment: Sendable, Equatable, Identifiable, CustomStringConvertible,
    CustomDebugStringConvertible
{
    public let id: UUID
    public let data: Data
    public let format: ImageFormat
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let origin: ImageOrigin

    /// `nil` unless the pixel size is positive with its long edge within
    /// `ImageLimits.maxLongEdge`, the bytes are non-empty and within
    /// `ImageLimits.maxEncodedBytes`, and they start with `format`'s
    /// signature.
    public init?(data: Data, format: ImageFormat, pixelWidth: Int, pixelHeight: Int, origin: ImageOrigin) {
        guard pixelWidth > 0, pixelHeight > 0,
              max(pixelWidth, pixelHeight) <= ImageLimits.maxLongEdge,
              !data.isEmpty, data.count <= ImageLimits.maxEncodedBytes,
              format.matches(data)
        else { return nil }
        id = UUID()
        self.data = data
        self.format = format
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.origin = origin
    }

    public var mediaType: String { format.mediaType }

    /// The bytes as base64, the form both engines send (lane E).
    public var base64: String { data.base64EncodedString() }

    /// `data:<media type>;base64,<bytes>` — Codex's `image` input takes one.
    public var dataURL: String { "data:\(mediaType);base64,\(base64)" }

    /// What a pinned conversation keeps of it: the size and the app, never
    /// the image.
    public var placeholder: ScreenshotPlaceholder {
        ScreenshotPlaceholder(pixelWidth: pixelWidth, pixelHeight: pixelHeight, appName: origin.appName)
    }

    /// `screenshot 640×400 png 182 KB` — never the bytes, their base64 or a
    /// data URL. The app name is left out too: it is shown to the user, but
    /// a log line has no need of it.
    public var description: String {
        let kilobytes = (data.count + 999) / 1000
        return "screenshot \(pixelWidth)×\(pixelHeight) \(format.rawValue) \(kilobytes) KB"
    }

    public var debugDescription: String { description }
}

/// The bounds every attachment is held to. The capture is scaled and encoded
/// to fit them in memory (lane D's `ImageEncoder`), and `ImageAttachment`
/// refuses anything outside them.
public enum ImageLimits {
    /// The longest edge, in pixels: a 1,920 × 1,920 image is 3.69 MP, under
    /// Claude Sonnet's 3.75 MP, and inside OpenAI's 2,048-pixel box (INFERRED
    /// from the providers' documentation, ENGINES §4b).
    public static let maxLongEdge = 1_920

    /// The encoded size: as base64 about 4.67 MB, so Codex's echo of the turn
    /// stays under its 8 MiB inbound line cap (lane E checks the sum).
    public static let maxEncodedBytes = 3_500_000

    /// `pixelWidth` × `pixelHeight` scaled down, keeping the aspect ratio, so
    /// the long edge is at most `maxLongEdge`. Never scaled up, and never
    /// below one pixel on either edge.
    public static func fit(pixelWidth: Int, pixelHeight: Int) -> (width: Int, height: Int) {
        let width = max(0, pixelWidth)
        let height = max(0, pixelHeight)
        let long = max(width, height)
        guard long > maxLongEdge else { return (width, height) }
        let scale = Double(maxLongEdge) / Double(long)
        func scaled(_ edge: Int) -> Int {
            edge == long ? maxLongEdge : max(1, min(maxLongEdge, Int((Double(edge) * scale).rounded())))
        }
        return (scaled(width), scaled(height))
    }

    /// One encoding attempt.
    public enum Step: Equatable, Sendable {
        case png
        case jpeg(quality: Double)
        /// JPEG of the fitted image scaled again by `scale`.
        case jpegScaled(quality: Double, scale: Double)
    }

    /// Tried in order until one fits `maxEncodedBytes`: lossless first, so
    /// text in a screenshot stays sharp wherever it can.
    public static let encodePlan: [Step] = [.png, .jpeg(quality: 0.85), .jpegScaled(quality: 0.85, scale: 0.75)]
}

/// What a pinned conversation keeps of a screenshot: its size and the app it
/// showed. The image itself is never kept (owner, 2026-10-07), so a replayed
/// turn says `screenshot="not kept"`.
public struct ScreenshotPlaceholder: Sendable, Equatable, Codable {
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let appName: String

    public init(pixelWidth: Int, pixelHeight: Int, appName: String) {
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.appName = appName
    }
}
