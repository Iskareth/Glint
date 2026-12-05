//  CaptureLiveTests.swift — a real screenshot over the capture bed, with and
//  without the bed excluded (PLAN §3.11 c6, THREAT-MODEL T18).
//
//  **Opt-in: `GLINT_CAPTURE_TESTS=1`**, or `Tools/capture-tests.sh`, which
//  builds `GlintTestBed` and sets it. Never in CI, never run by an agent.
//  Asked for and unable to run — no window server, no bed, no
//  screen-recording grant — they fail with the reason; not asked for, they
//  are silent (CLAUDE.md: a gate asked for and not honoured is a failure).
//
//  **The grant belongs to the process that runs the tests** — the terminal or
//  IDE — never to Glint and never to the test bundle (System Settings ›
//  Privacy & Security › Screen & System Audio Recording).
//
//  What they prove, that nothing headless can: the content filter really
//  leaves an excluded app out of the pixels. The bed shows 300 × 200 points
//  of solid magenta; captured with its bundle id among the exclusions, the
//  image holds no magenta; captured without, it is mostly magenta. This is
//  the one test file besides `NoImageFilesTests` allowed to name the system
//  capture adapter (rule (c)).

import AppKit
import CoreGraphics
import Foundation
import GlintCore
import Testing
@testable import GlintAccess

@Suite(.serialized)
struct CaptureLiveTests {
    private static let bedBundleID = "com.iskareth.glint.testbed"

    /// Runs `body` with a bed showing its magenta area, or records why not.
    @MainActor
    private static func withCaptureBed(_ body: (CGRect, CaptureDisplay) async -> Void) async {
        switch CaptureTestGate.canDriveTheBed() {
        case .notRequested:
            return
        case let .unavailable(reason):
            Issue.record("GLINT_CAPTURE_TESTS=1 but these cannot run — \(reason)")
            return
        case .ready:
            break
        }
        guard SystemScreenCapturer().preflight() else {
            Issue.record("""
            GLINT_CAPTURE_TESTS=1 but the process running these tests may not record the screen. \
            Grant it in System Settings › Privacy & Security › Screen & System Audio Recording — it \
            is the terminal or IDE that launched the tests, never Glint — then quit and reopen it.
            """)
            return
        }
        guard let bed = await TestBed.launch() else {
            Issue.record("GlintTestBed did not start, or never answered")
            return
        }
        defer { bed.quit() }
        guard let frame = await bed.showCaptureBed() else {
            Issue.record("the capture bed never said where it is")
            return
        }
        guard let display = Self.display(containing: CGPoint(x: frame.midX, y: frame.midY)) else {
            Issue.record("no display contains the capture bed at \(frame)")
            return
        }
        // Let the window server draw it before anything looks.
        try? await Task.sleep(for: .milliseconds(500))
        await body(frame, display)
    }

    @MainActor
    private static func display(containing point: CGPoint) -> CaptureDisplay? {
        for screen in NSScreen.screens where screen.frame.contains(point) {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { continue }
            return CaptureDisplay(id: number.uint32Value, frame: screen.frame, scale: screen.backingScaleFactor)
        }
        return nil
    }

    /// The fraction of `image`'s pixels that are magenta, read in sRGB.
    private static func magentaFraction(_ image: CGImage) -> Double {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return 0 }
        var magenta = 0
        for index in 0 ..< width * height {
            let red = pixels[index * 4], green = pixels[index * 4 + 1], blue = pixels[index * 4 + 2]
            if red > 200, green < 70, blue > 200 { magenta += 1 }
        }
        return Double(magenta) / Double(width * height)
    }

    private static func capture(_ frame: CGRect, on display: CaptureDisplay,
                                exclusions: CaptureExclusions) async -> CGImage?
    {
        // Inside the magenta area, clear of the window's edges.
        guard let plan = CapturePlanner.plan(frame.insetBy(dx: 20, dy: 20), on: display) else {
            Issue.record("no plan for \(frame) on display \(display.id)")
            return nil
        }
        let capturer = SingleFlightCapturer(inner: SystemScreenCapturer(), clock: SystemClock(),
                                            timeLimit: .seconds(10))
        let scope = plan.scope(exclusions: exclusions, ownPID: ProcessInfo.processInfo.processIdentifier)
        switch await capturer.capture(plan.request, within: scope) {
        case let .success(image):
            return image
        case let .failure(failure):
            Issue.record("the capture failed: \(failure)")
            return nil
        }
    }

    @MainActor
    @Test func anExcludedAppIsAbsentFromTheImage() async {
        await Self.withCaptureBed { frame, display in
            let exclusions = CaptureExclusions().adding([Self.bedBundleID])
            guard let image = await Self.capture(frame, on: display, exclusions: exclusions) else { return }
            let fraction = Self.magentaFraction(image)
            #expect(fraction < 0.005, "the excluded bed is in the image: \(fraction * 100)% magenta")
        }
    }

    @MainActor
    @Test func anAppNotExcludedIsInTheImage() async {
        await Self.withCaptureBed { frame, display in
            guard let image = await Self.capture(frame, on: display, exclusions: CaptureExclusions()) else {
                return
            }
            let fraction = Self.magentaFraction(image)
            // The secure field covers under 5% of the inset rectangle.
            #expect(fraction > 0.8, "the bed is missing from the image: \(fraction * 100)% magenta")
            // And it encodes in memory within the limits.
            let encoded = ImageEncoder().encode(image, origin: ImageOrigin(appName: "GlintTestBed", windowTitle: nil))
            #expect(encoded != nil)
        }
    }
}
