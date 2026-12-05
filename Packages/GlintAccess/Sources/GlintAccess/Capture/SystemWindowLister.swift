//  SystemWindowLister.swift — the on-screen windows, for attribution
//  (`CaptureAttribution`).
//
//  `CGWindowListCopyWindowInfo` only: the window server's description of each
//  window — owner, layer, bounds, title — and never its pixels. The image
//  calls of the same family are superseded and raise alerts of their own
//  (PLAN §3.11); nothing in Glint makes one. Thin: the choice of window is
//  `CaptureAttribution`'s, tested against fixtures.

import AppKit
import CoreGraphics
import Foundation

public struct SystemWindowLister: WindowLister {
    public init() {}

    public func onScreenWindows() -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]
        else { return [] }
        var bundleIDs: [pid_t: String?] = [:]
        var names: [pid_t: String?] = [:]
        return list.compactMap { entry in
            guard let pidNumber = entry[kCGWindowOwnerPID as String] as? NSNumber,
                  let boundsDictionary = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary)
            else { return nil }
            let pid = pid_t(pidNumber.int32Value)
            if bundleIDs[pid] == nil {
                let app = NSRunningApplication(processIdentifier: pid)
                bundleIDs[pid] = .some(app?.bundleIdentifier)
                names[pid] = .some(app?.localizedName)
            }
            let ownerName = (names[pid] ?? nil) ?? (entry[kCGWindowOwnerName as String] as? String)
            return WindowInfo(
                ownerPID: pid,
                ownerName: ownerName,
                bundleID: bundleIDs[pid] ?? nil,
                title: entry[kCGWindowName as String] as? String,
                layer: (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
                bounds: bounds,
                alpha: (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            )
        }
    }
}
