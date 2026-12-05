//  LaunchAtLoginTests.swift — the login-item row and the Done rule (O5, D17,
//  LD4). The system adapter is App's and is never constructed here.

import Testing
@testable import GlintUI

@Test func eachInstallLocation() {
    #expect(InstallLocation.assess(bundlePath: "/Applications/Glint.app") == .applications)
    #expect(InstallLocation.assess(bundlePath: "/Applications/Utilities/Glint.app") == .applications)
    #expect(InstallLocation.assess(bundlePath: "/Volumes/Glint 1.0/Glint.app") == .diskImage)
    #expect(InstallLocation.assess(
        bundlePath: "/private/var/folders/ab/cd/T/AppTranslocation/0A1B2C3D/d/Glint.app") == .translocated)
    #expect(InstallLocation.assess(bundlePath: "/Users/tester/Applications/Glint.app") == .elsewhere)
    #expect(InstallLocation.assess(bundlePath: "/Users/tester/Library/Developer/Xcode/DerivedData/Glint/Build/Glint.app")
        == .elsewhere)
    // `/Applications` itself only — not a folder whose name begins the same.
    #expect(InstallLocation.assess(bundlePath: "/ApplicationsBackup/Glint.app") == .elsewhere)
    #expect(InstallLocation.assess(bundlePath: "/Applications/../Users/x/Glint.app") == .elsewhere)
}

@Test func theRowForEachStatusInApplications() {
    #expect(LaunchAtLogin.row(status: .notRegistered, location: .applications)
        == .init(isOn: false, isAvailable: true, line: nil, action: nil))
    #expect(LaunchAtLogin.row(status: .enabled, location: .applications)
        == .init(isOn: true, isAvailable: true, line: nil, action: nil))
    #expect(LaunchAtLogin.row(status: .requiresApproval, location: .applications)
        == .init(isOn: true, isAvailable: true, line: "Allow Glint in System Settings to open it at login.",
                 action: .openLoginItems))
    let notFound = LaunchAtLogin.row(status: .notFound, location: .applications)
    #expect(notFound.isOn == false && notFound.isAvailable && notFound.line != nil && notFound.action == nil)
}

@Test func outsideApplicationsTheRowSaysMoveGlint() {
    for location: InstallLocation in [.diskImage, .translocated, .elsewhere] {
        let row = LaunchAtLogin.row(status: .notRegistered, location: location)
        #expect(!row.isAvailable)
        #expect(row.line == "Move Glint to Applications to open it at login.")
        // What System Settings says is on is never shown as off.
        #expect(LaunchAtLogin.row(status: .enabled, location: location).isOn)
    }
}

@Test func doneRegistersOnlyWhenCheckedInApplicationsAndNotOn() {
    #expect(LaunchAtLogin.appliesOnDone(checked: true, location: .applications, status: .notRegistered))
    #expect(LaunchAtLogin.appliesOnDone(checked: true, location: .applications, status: .notFound))
    #expect(!LaunchAtLogin.appliesOnDone(checked: false, location: .applications, status: .notRegistered))
    #expect(!LaunchAtLogin.appliesOnDone(checked: true, location: .applications, status: .enabled))
    for location: InstallLocation in [.diskImage, .translocated, .elsewhere] {
        #expect(!LaunchAtLogin.appliesOnDone(checked: true, location: location, status: .notRegistered), "\(location)")
    }
}
