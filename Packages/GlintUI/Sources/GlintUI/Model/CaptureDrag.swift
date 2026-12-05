//  CaptureDrag.swift — the overlay's drag as a value: the rectangle, whether
//  it is a capture at all, and its `W × H` label (DESIGN §7.1, M5 lane D).
//
//  AppKit global points throughout. The rectangle is clamped to the screen
//  the drag began on, as the capture is (`CapturePlanner` [Access]), so what
//  the outline shows is what is captured; and the label is the pixel size the
//  image will be sent at — the clamped points times the screen's scale,
//  fitted to `ImageLimits` — so the label, the thumbnail and VoiceOver's
//  `Screenshot, {W} by {H}` all name one size.

import CoreGraphics
import Foundation
import GlintCore

public struct CaptureDrag: Sendable, Equatable {
    /// A drag under this, on either side, is a click: no capture
    /// (`CapturePlanner.minimumSide` [Access] is the same 8 points).
    public static let minimumSide: CGFloat = 8

    public let start: CGPoint
    public private(set) var current: CGPoint
    /// The screen the drag began on, AppKit global points.
    public let screenFrame: CGRect
    /// That screen's pixels per point.
    public let scale: CGFloat

    public init(start: CGPoint, screenFrame: CGRect, scale: CGFloat) {
        self.start = start
        current = start
        self.screenFrame = screenFrame
        self.scale = scale
    }

    public mutating func move(to point: CGPoint) {
        current = point
    }

    /// The rectangle between the two points, whichever way it was drawn,
    /// clamped to the drag's screen. `.null` when nothing of it is on it.
    public var rect: CGRect {
        let drawn = CGRect(x: min(start.x, current.x), y: min(start.y, current.y),
                           width: abs(current.x - start.x), height: abs(current.y - start.y))
        let clamped = drawn.intersection(screenFrame)
        return clamped.isNull ? .null : clamped
    }

    /// Whether letting go now captures: 8 × 8 points or more on the screen.
    public var isLargeEnough: Bool {
        let rect = rect
        return !rect.isNull && rect.width >= Self.minimumSide && rect.height >= Self.minimumSide
    }

    /// The image's size in pixels.
    public var pixelSize: (width: Int, height: Int) {
        let rect = rect
        guard !rect.isNull, scale > 0 else { return (0, 0) }
        return ImageLimits.fit(pixelWidth: Int((rect.width * scale).rounded()),
                               pixelHeight: Int((rect.height * scale).rounded()))
    }

    /// `W × H`, in pixels.
    public var label: String {
        let size = pixelSize
        return Copy.Capture.sizeLabel(width: size.width, height: size.height)
    }
}
