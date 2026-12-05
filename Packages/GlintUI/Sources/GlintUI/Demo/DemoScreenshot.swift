//  DemoScreenshot.swift — a made-up screenshot for the demo harness and the
//  fixtures (M5).
//
//  The popover's screenshot surfaces — the thumbnail, the preview row — need
//  an image to be judged on, and the demo must not take a real capture. This
//  paints one in memory: a window-like card with a few bars, encoded as PNG
//  bytes, which is exactly what `ImageAttachment` [Core] holds. Nothing here
//  touches a file.

import AppKit
import GlintCore

@MainActor
public enum DemoScreenshot {
    /// A 640 × 400 picture of an app window, attributed to `app`.
    public static func attachment(app: String = "FL Studio", title: String? = "beat-04.flp") -> ImageAttachment? {
        guard let data = pngData(width: 640, height: 400) else { return nil }
        return ImageAttachment(data: data, format: .png, pixelWidth: 640, pixelHeight: 400,
                               origin: ImageOrigin(appName: app, windowTitle: title))
    }

    private static func pngData(width: Int, height: Int) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let bounds = NSRect(x: 0, y: 0, width: width, height: height)
        NSColor(calibratedWhite: 0.16, alpha: 1).setFill()
        bounds.fill()
        NSColor(calibratedWhite: 0.24, alpha: 1).setFill()
        NSRect(x: 0, y: height - 36, width: width, height: 36).fill()
        let bars: [(NSColor, CGFloat)] = [(.systemOrange, 0.7), (.systemTeal, 0.45), (.systemPink, 0.85),
                                          (.systemYellow, 0.3), (.systemGreen, 0.6)]
        for (index, bar) in bars.enumerated() {
            bar.0.setFill()
            let y = CGFloat(height - 80 - index * 56)
            NSRect(x: 32, y: y, width: CGFloat(width - 64) * bar.1, height: 28).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
