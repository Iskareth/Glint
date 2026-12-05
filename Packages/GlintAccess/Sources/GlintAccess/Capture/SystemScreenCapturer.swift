//  SystemScreenCapturer.swift — the one file that names ScreenCaptureKit and
//  the screen-recording access calls (PLAN §3.11, M5 lane D).
//
//  Stateless and thin on purpose: every decision is made elsewhere and
//  tested — the rectangle and its size (`CapturePlanner`), who is left out
//  (`CaptureExclusions`), one at a time and bounded (`SingleFlightCapturer`,
//  which App always wraps this in), the encoding (`ImageEncoder`). What is
//  left is four steps:
//
//  1. a **fresh** `SCShareableContent`, fetched at mouse-up — never a cached
//     one, so an excluded app that opened a window a moment ago is still
//     found and left out;
//  2. `SCContentFilter(display:excludingApplications:exceptingWindows:[])`,
//     the only capture API generation that takes a filter (PLAN §3.11), with
//     the apps `CaptureExclusions.excludedPIDs` names — Glint always among them
//     where the system lists it; where it does not, Glint is out only by
//     ordering, and a capture with a window of Glint's on screen that is not
//     ordered out is refused (`CaptureScope.leavesGlintOut`);
//  3. the configuration: the source rectangle, the fitted size, no cursor,
//     sRGB, `.best`;
//  4. `SCScreenshotManager.captureImage(contentFilter:configuration:)`.
//
//  Never constructed by an ungated test (`NoImageFilesTests` rule (c)); the
//  gated pixel test (`CaptureLiveTests`, `GLINT_CAPTURE_TESTS=1`) is the only
//  one that runs it.

import CoreGraphics
import Foundation
import ScreenCaptureKit

public struct SystemScreenCapturer: ScreenCapturer {
    public init() {}

    public func preflight() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    public func requestAccess() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public func capture(_ request: CaptureRequest, within scope: CaptureScope) async throws -> CGImage {
        guard preflight() else { throw CaptureFailure.permissionDenied }
        let content: SCShareableContent
        do {
            // Every app, not only those with a window on screen now: an
            // excluded app that shows one between this fetch and the capture
            // is still left out.
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            throw Self.failure(error)
        }
        guard let display = content.displays.first(where: { $0.displayID == scope.displayID }) else {
            throw CaptureFailure.displayUnavailable
        }
        let excludedPIDs = scope.exclusions.excludedPIDs(
            from: content.applications.map { (bundleID: $0.bundleIdentifier, pid: $0.processID) },
            ownPID: scope.ownPID
        )
        let excluded = content.applications.filter { excludedPIDs.contains($0.processID) }
        let glintListed = content.applications.contains { $0.processID == scope.ownPID }
        // Unlisted, the filter cannot name Glint, and only ordering keeps its
        // windows out of the image: the overlay and, on the button path, the
        // popover are ordered out, nothing else is — so with the Voices
        // window, the Inspector, a setup or onboarding window or an alert on
        // screen the capture is refused rather than taken with it in the
        // image (`CaptureScope.leavesGlintOut`; the M5 review, finding 2).
        guard scope.leavesGlintOut(glintListed: glintListed) else {
            captureLog.error("capture refused: Glint is not among the shareable apps and shows a window of its own")
            throw CaptureFailure.ownWindowsShown
        }
        if !glintListed {
            // Worth a line in the owner's log read (OWNER-CHECKS item 76).
            captureLog.notice("capture: Glint is not among the shareable apps; its windows are out by ordering only")
        }
        captureLog.debug("""
        capture: \(excluded.count, privacy: .public) of \(content.applications.count, privacy: .public) apps \
        left out, \(request.pixelWidth, privacy: .public)×\(request.pixelHeight, privacy: .public) px
        """)

        let filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = request.sourceRect
        configuration.width = request.pixelWidth
        configuration.height = request.pixelHeight
        configuration.showsCursor = false
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.captureResolution = .best
        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        } catch {
            throw Self.failure(error)
        }
    }

    /// The system's error as a kind and a code — never its text.
    private static func failure(_ error: any Error) -> CaptureFailure {
        let nsError = error as NSError
        if nsError.domain == SCStreamErrorDomain, nsError.code == SCStreamError.Code.userDeclined.rawValue {
            return .permissionDenied
        }
        return .system(code: nsError.code)
    }
}
