//  LoginItem.swift — `Open Glint when you log in`, over `SMAppService.mainApp`
//  (M6a, O5, D17). Frozen after the scaffold.
//
//  The owner's decision of 2026-10-10: the system's own service, no package.
//  This is the one file that names it (`CompanionGrepTests
//  .loginItemIsNeverRegisteredAtLaunch`), and it is thin: the rules — the
//  row, `/Applications` only, applying only on Done — are `LaunchAtLogin` and
//  `InstallLocation` [UI], tested there.
//
//  **Nothing here runs at launch.** Registering is the user's choice, made in
//  Settings › General (`ShortcutSettings.setOpenAtLogin`) or by leaving
//  Done's box checked (`OnboardingSteps.finishOnboarding`). The status is
//  never stored either: the user can change it in System Settings at any time,
//  so it is read when a row appears and on activation (D17).

import Foundation
import GlintUI
import ServiceManagement

@MainActor
final class SystemLoginItem: LoginItemService {
    /// Asked for each time rather than kept: constructing this object touches
    /// nothing.
    private var service: SMAppService { .mainApp }

    var status: LoginItemStatus {
        switch service.status {
        case .notRegistered: .notRegistered
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        // A status a later macOS adds is not one this row can promise.
        @unknown default: .notFound
        }
    }

    func register() throws {
        try service.register()
    }

    func unregister() throws {
        try service.unregister()
    }

    /// System Settings › General › Login Items, where a registration waiting
    /// for the user is approved.
    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
