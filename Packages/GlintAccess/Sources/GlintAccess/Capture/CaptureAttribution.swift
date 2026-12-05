//  CaptureAttribution.swift — which app a screenshot shows (DESIGN decision
//  L3 of the M5 plan).
//
//  "How do I make this sound less bassy?" drawn over an FL Studio panel is
//  answered about FL Studio, not about the app Glint was invoked in: the
//  capture's app and window title travel to the model in its `<image>`
//  element, and the context line names them. So the source is the window
//  that is actually under the rectangle — the topmost ordinary window at its
//  centre, as the image shows it, which means skipping Glint's own windows
//  and the excluded apps, both of which the image leaves out (PLAN §3.11 c4,
//  c6).
//
//  The window list comes through `WindowLister`; its one real implementation
//  (`SystemWindowLister`) reads `CGWindowListCopyWindowInfo` and never asks
//  for a window's pixels.

import CoreGraphics
import Foundation
import GlintCore

/// One on-screen window, as the window server describes it.
public struct WindowInfo: Sendable, Equatable {
    public let ownerPID: pid_t
    /// The owning app's name, as the system shows it.
    public let ownerName: String?
    /// The owning app's bundle id, when it has one.
    public let bundleID: String?
    /// The window's title. Empty or absent for many windows, and absent for
    /// every window without the screen-recording permission.
    public let title: String?
    /// The window server's layer: 0 is an ordinary app window; menus, the
    /// menu bar, the Dock and overlays sit above it.
    public let layer: Int
    /// Quartz global points: origin at the **top-left** of the primary
    /// display, y growing downward (`kCGWindowBounds`).
    public let bounds: CGRect
    public let alpha: Double

    public init(ownerPID: pid_t, ownerName: String?, bundleID: String?, title: String?,
                layer: Int, bounds: CGRect, alpha: Double = 1)
    {
        self.ownerPID = ownerPID
        self.ownerName = ownerName
        self.bundleID = bundleID
        self.title = title
        self.layer = layer
        self.bounds = bounds
        self.alpha = alpha
    }
}

/// The on-screen windows, **front to back** — the order
/// `CGWindowListCopyWindowInfo` returns them in.
public protocol WindowLister: Sendable {
    func onScreenWindows() -> [WindowInfo]
}

/// Where a screenshot came from: what the model and the context line are
/// told, and the process it belongs to — which the capture-first path opens
/// its popover for (DESIGN decision L10).
public struct CaptureSource: Sendable, Equatable {
    public let origin: ImageOrigin
    /// `kCGWindowOwnerPID` of the window found, or the frontmost app's pid
    /// when nothing was found; `nil` only when neither could be named.
    public let ownerPID: pid_t?

    public init(origin: ImageOrigin, ownerPID: pid_t?) {
        self.origin = origin
        self.ownerPID = ownerPID
    }
}

public enum CaptureAttribution {
    /// The source of a capture of `rect`.
    ///
    /// - Parameters:
    ///   - rect: the captured rectangle, in AppKit global points.
    ///   - primaryFrameMaxY: the primary display's `frame.maxY`, which turns
    ///     AppKit points into the window list's Quartz points.
    ///   - windows: the on-screen windows, front to back.
    ///   - frontmost: the frontmost app, the fallback when no window is found.
    ///   - unattributedName: what the source is called when even that fails.
    public static func source(
        of rect: CGRect,
        primaryFrameMaxY: CGFloat,
        windows: [WindowInfo],
        exclusions: CaptureExclusions,
        ownPID: pid_t,
        frontmost: RunningApp?,
        unattributedName: String
    ) -> CaptureSource {
        let centre = CGPoint(x: rect.midX, y: primaryFrameMaxY - rect.midY)
        let found = windows.first { window in
            window.layer == 0
                && window.alpha > 0
                && window.ownerPID != ownPID
                && !exclusions.excludes(bundleID: window.bundleID)
                && window.bounds.contains(centre)
        }
        if let found {
            let name = nonEmpty(found.ownerName) ?? nonEmpty(found.bundleID) ?? unattributedName
            return CaptureSource(origin: ImageOrigin(appName: name, windowTitle: nonEmpty(found.title)),
                                 ownerPID: found.ownerPID)
        }
        // Nothing ordinary under the centre — the desktop, or only windows
        // the image leaves out. The frontmost app is the best guess at what
        // the user was working in, unless the image leaves it out too.
        if let frontmost, frontmost.pid != ownPID, !exclusions.excludes(bundleID: frontmost.bundleID) {
            return CaptureSource(origin: ImageOrigin(appName: frontmost.displayName, windowTitle: nil),
                                 ownerPID: frontmost.pid)
        }
        return CaptureSource(origin: ImageOrigin(appName: unattributedName, windowTitle: nil), ownerPID: nil)
    }

    /// The app the capture-first path opens its popover for (DESIGN
    /// decision 104): the app the image shows (`shown`, the running app
    /// of `CaptureSource.ownerPID`), else the frontmost one — but never Glint
    /// and never an app the reader excludes, the same list the image leaves
    /// out. An excluded app is never a target (`GuardRail`): its name would
    /// reach the context line and the provider, and ⏎ could write into it.
    /// `CaptureSource.ownerPID` is nil exactly when attribution refused the
    /// frontmost app for this reason, so the fallback must refuse it too.
    /// Nil when neither is usable: the path ends quietly.
    public static func target(shown: RunningApp?, frontmost: RunningApp?,
                              exclusions: CaptureExclusions, ownPID: pid_t) -> RunningApp?
    {
        [shown, frontmost].lazy.compactMap { $0 }.first { app in
            app.pid != ownPID && !exclusions.excludes(bundleID: app.bundleID)
        }
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
