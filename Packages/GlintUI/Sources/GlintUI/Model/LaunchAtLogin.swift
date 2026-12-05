//  LaunchAtLogin.swift — `Open Glint when you log in`, as a value (M6a, O5,
//  D17, LD4).
//
//  The login item is `SMAppService.mainApp` (owner, 2026-10-10: no package),
//  behind `LoginItemService`, whose one implementation is App's and is never
//  constructed by a test. **It is never stored**: the system's status is the
//  truth, read when the row appears and on activation, because the user can
//  flip it in System Settings at any time.
//
//  **Only from `/Applications`** (LD4, built literally): a login item
//  registered from a disk image or a translocated copy points at a path that
//  will not be there at the next login, and one from a build folder
//  registers a copy the user does not mean to keep. `~/Applications` is
//  `.elsewhere` here; allowing it too is a one-line change in `assess` the
//  owner was offered (OWNER-CHECKS 108).

import Foundation

public enum LoginItemStatus: Sendable, Equatable {
    case notRegistered, enabled, requiresApproval, notFound
}

/// The login-item boundary (CLAUDE.md: every OS boundary behind a protocol).
@MainActor
public protocol LoginItemService: AnyObject {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
    /// System Settings › General › Login Items.
    func openSystemSettings()
}

public enum InstallLocation: Equatable, Sendable {
    /// Under `/Applications/`.
    case applications
    /// Under `/Volumes/` — run from the disk image.
    case diskImage
    /// Gatekeeper's randomised read-only copy (App Translocation), which an
    /// app downloaded and opened in place runs from.
    case translocated
    /// Anywhere else, `~/Applications` included.
    case elsewhere

    public static func assess(bundlePath: String) -> InstallLocation {
        let path = (bundlePath as NSString).standardizingPath
        if path.contains("/AppTranslocation/") { return .translocated }
        if path.hasPrefix("/Volumes/") { return .diskImage }
        if path.hasPrefix("/Applications/") { return .applications }
        return .elsewhere
    }
}

public enum LaunchAtLogin {
    public enum Action: Sendable, Equatable {
        /// `Open Login Items`, for a registration waiting on the user.
        case openLoginItems
    }

    /// What Settings › General's row shows.
    public struct Row: Equatable, Sendable {
        public let isOn: Bool
        /// Whether the toggle can be used.
        public let isAvailable: Bool
        /// One line under the toggle, when there is something to say.
        public let line: String?
        public let action: Action?

        public init(isOn: Bool, isAvailable: Bool, line: String?, action: Action?) {
            self.isOn = isOn
            self.isAvailable = isAvailable
            self.line = line
            self.action = action
        }
    }

    public static func row(status: LoginItemStatus, location: InstallLocation) -> Row {
        // What the system says is on stays on whatever the location, so the
        // row never claims less than System Settings shows.
        let registered = status == .enabled || status == .requiresApproval
        guard location == .applications else {
            return Row(isOn: registered, isAvailable: false,
                       line: Copy.Companion.loginItemMoveToApplications, action: nil)
        }
        switch status {
        case .notRegistered:
            return Row(isOn: false, isAvailable: true, line: nil, action: nil)
        case .enabled:
            return Row(isOn: true, isAvailable: true, line: nil, action: nil)
        case .requiresApproval:
            return Row(isOn: true, isAvailable: true, line: Copy.Companion.loginItemNeedsApproval,
                       action: .openLoginItems)
        case .notFound:
            return Row(isOn: false, isAvailable: true, line: Copy.Companion.loginItemNotFound, action: nil)
        }
    }

    /// Whether Done registers the login item (LD4): the box was left
    /// checked, Glint runs from `/Applications`, and it is not already on.
    public static func appliesOnDone(checked: Bool, location: InstallLocation, status: LoginItemStatus) -> Bool {
        checked && location == .applications && status != .enabled
    }
}
