//  ScreenCapture.swift — a screenshot the user drew, as a request, a failure
//  and a plan (PLAN §3.11, M5 lane D).
//
//  The hard rule this folder serves, quoted whole: "a capture happens only
//  when the user draws one — never passively, never on a timer. It is shown in
//  the popover before it is sent, held in memory only and sent as base64 —
//  never written to disk, not even as a temporary file. Glint's own windows
//  and the excluded apps (password managers) are left out of the image,
//  silently. Secure input does **not** block a capture."
//
//  So the system is reached through one protocol, `ScreenCapturer`, whose
//  only real implementation (`SystemScreenCapturer`) is the one file that
//  names ScreenCaptureKit and the screen-recording access calls; App always
//  uses it wrapped in `SingleFlightCapturer`, and every rule — where the drawn
//  rectangle lands on the display, which apps are left out, who is named as
//  the source, how the pixels are encoded — is a value here with tests.

import CoreGraphics
import Foundation
import GlintCore
import os

/// The capture lane's logger. Geometry, sizes, counts and pids are
/// structure; an app name or a window title is content and goes `.private`.
let captureLog = Logger(subsystem: "com.iskareth.glint", category: "access.capture")

// MARK: - What is asked of the system

/// What the configuration needs: the rectangle on its display and the size of
/// the image to make of it.
public struct CaptureRequest: Sendable, Equatable {
    /// Display-local points, origin at the display's **top-left** — what
    /// `SCStreamConfiguration.sourceRect` takes.
    public let sourceRect: CGRect
    /// The output image, in pixels, already within `ImageLimits`.
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(sourceRect: CGRect, pixelWidth: Int, pixelHeight: Int) {
        self.sourceRect = sourceRect
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

/// What the content filter needs: the display, and who is left out of it —
/// the excluded apps and always Glint itself (PLAN §3.11 c4, c6).
public struct CaptureScope: Sendable {
    public let displayID: CGDirectDisplayID
    public let exclusions: CaptureExclusions
    /// Glint's own process: never in a capture, whatever its bundle id says.
    public let ownPID: pid_t
    /// A window of Glint's is on screen that the capture does not order out
    /// itself — the companion window, the Inspector, the Screenshots window,
    /// an alert; the capture orders out only the overlay and, on the
    /// button path, the popover. Read by App at mouse-up.
    public let ownWindowsShown: Bool

    public init(displayID: CGDirectDisplayID, exclusions: CaptureExclusions, ownPID: pid_t,
                ownWindowsShown: Bool = false)
    {
        self.displayID = displayID
        self.exclusions = exclusions
        self.ownPID = ownPID
        self.ownWindowsShown = ownWindowsShown
    }

    /// Whether a capture leaves Glint's own windows out (PLAN §3.11 c4):
    /// the filter names Glint's process when the system lists Glint among
    /// the shareable apps; when it does not, only ordering keeps Glint out,
    /// and that holds only while no window of Glint's but those the capture
    /// orders out is on screen. Otherwise the capture is refused
    /// (`CaptureFailure.ownWindowsShown`) rather than taken with the window
    /// in it (the M5 review, finding 2).
    public func leavesGlintOut(glintListed: Bool) -> Bool {
        glintListed || !ownWindowsShown
    }
}

/// Why no image came back. Carries codes and kinds, never text a system
/// call returned — an error description can name a window.
public enum CaptureFailure: Error, Sendable, Equatable {
    /// The Screen & System Audio Recording permission is not granted.
    case permissionDenied
    /// A capture is already in flight (`SingleFlightCapturer`): captures never
    /// overlap, so a stuck one cannot be joined by a second.
    case busy
    /// The bounded wait ran out with the system call still in flight. The
    /// call is not abandoned: nothing else starts until it returns.
    case timedOut
    /// The display the drag began on is gone, or the system does not list it.
    case displayUnavailable
    /// The rectangle, clamped to its display, is under `CapturePlanner.minimumSide`.
    case tooSmall
    /// The image could not be encoded within `ImageLimits`.
    case encodingFailed
    /// The system did not list Glint among the shareable apps, so the filter
    /// could not name it, and a window of Glint's the capture does not order
    /// out was on screen (`CaptureScope.leavesGlintOut`).
    case ownWindowsShown
    /// Any other error from the system, by its domain's code.
    case system(code: Int)
}

/// The screen, as Glint is allowed to touch it.
///
/// `preflight()` only asks; it never prompts. `requestAccess()` prompts, and
/// is called from one place: the Screenshots setup window's `Allow…` (DESIGN
/// decision 69). Nothing is asked at launch.
public protocol ScreenCapturer: Sendable {
    /// Whether the permission is granted. Never shows anything.
    func preflight() -> Bool
    /// Asks the system for the permission; shows its prompt the first time.
    func requestAccess() -> Bool
    /// One image of `request` within `scope`: a **fresh** look at what is on
    /// screen, filtered, captured. Throws `CaptureFailure`.
    func capture(_ request: CaptureRequest, within scope: CaptureScope) async throws -> CGImage
}

// MARK: - Where the drawn rectangle lands

/// One display as the planner needs it.
public struct CaptureDisplay: Sendable, Equatable {
    public let id: CGDirectDisplayID
    /// The display's frame in AppKit global points: origin at the bottom-left
    /// of the **primary** display, y growing upward — `NSScreen.frame`.
    public let frame: CGRect
    /// Pixels per point (`NSScreen.backingScaleFactor`).
    public let scale: CGFloat

    public init(id: CGDirectDisplayID, frame: CGRect, scale: CGFloat) {
        self.id = id
        self.frame = frame
        self.scale = scale
    }
}

/// A drawn rectangle made ready for the system: on one display, clamped to
/// it, in that display's top-left coordinates, with the pixel size of the
/// image to make.
public struct CapturePlan: Sendable, Equatable {
    public let displayID: CGDirectDisplayID
    /// The rectangle actually captured, in AppKit global points — the drawn
    /// one clamped to its display.
    public let globalRect: CGRect
    public let request: CaptureRequest

    public func scope(exclusions: CaptureExclusions, ownPID: pid_t, ownWindowsShown: Bool = false) -> CaptureScope {
        CaptureScope(displayID: displayID, exclusions: exclusions, ownPID: ownPID, ownWindowsShown: ownWindowsShown)
    }
}

/// AppKit global points to a display-local, top-left `sourceRect`.
public enum CapturePlanner {
    /// The smallest side a capture may have, in points — the overlay's own
    /// threshold for a drag that is really a click (`CaptureDrag`).
    public static let minimumSide: CGFloat = 8

    /// The plan for `rect` on `display`, the display the drag **began** on:
    /// the part of the rectangle that lies on it, never a neighbour's pixels.
    /// `nil` when that part is under 8 × 8 points or the display is unusable.
    ///
    /// The pixel size is the clamped rectangle times the display's scale,
    /// rounded, then fitted to `ImageLimits` — so a 2× capture of 1,200 × 800
    /// points is asked for at 1,920 × 1,280 pixels, never at 2,400 × 1,600.
    public static func plan(_ rect: CGRect, on display: CaptureDisplay) -> CapturePlan? {
        // An empty display leaves nothing to clamp to, and a scale of zero or
        // less no pixels — both end below, as no plan.
        let clamped = rect.standardized.intersection(display.frame)
        guard !clamped.isNull, clamped.width >= minimumSide, clamped.height >= minimumSide else { return nil }
        let local = CGRect(
            x: clamped.minX - display.frame.minX,
            // AppKit's y grows up from the display's bottom edge; the source
            // rectangle's grows down from its top edge.
            y: display.frame.maxY - clamped.maxY,
            width: clamped.width,
            height: clamped.height
        )
        let size = pixelSize(of: clamped.size, scale: display.scale)
        guard size.width > 0, size.height > 0 else { return nil }
        return CapturePlan(
            displayID: display.id,
            globalRect: clamped,
            request: CaptureRequest(sourceRect: local, pixelWidth: size.width, pixelHeight: size.height)
        )
    }

    /// Points times scale, rounded, fitted to `ImageLimits` — the size the
    /// overlay's `W × H` label shows too (`CaptureDrag`, GlintUI).
    public static func pixelSize(of size: CGSize, scale: CGFloat) -> (width: Int, height: Int) {
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        return ImageLimits.fit(pixelWidth: width, pixelHeight: height)
    }
}
