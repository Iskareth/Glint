//  CompanionRouteTests.swift — the companion window's routes, sections and
//  sidebar, and where each way in lands (M6a, D2, D22).

import AppKit
import GlintCore
import Testing
@testable import GlintUI

private let unfinished = OnboardingRecord(opened: true, completedVersion: nil, lastStepID: "voice")
private let finished = OnboardingRecord(opened: true, completedVersion: OnboardingRecord.currentVersion,
                                        lastStepID: "tryIt")

@Test func theSidebarIsThePlansOrderThenAdvanced() {
    #expect(SettingsPane.sidebar == [.general, .appearance, .ai, .skills, .memory, .connections, .apps, .privacy,
                                     .about, .advanced])
    // M9's seam: Voice became Skills, and Memory follows it. M10a: Appearance
    // after General, Actions hidden (its route kept), Apps renamed.
    #expect(SettingsPane.sidebar.map(\.title) == ["General", "Appearance", "AI", "Skills", "Memory", "Connections",
                                                  "Apps Glint stays out of", "Privacy", "About", "Advanced"])
    #expect(Set(SettingsPane.sidebar) == Set(SettingsPane.allCases.filter { !$0.isHidden }),
            "a pane missing from the sidebar")
    #expect(SettingsPane.allCases.filter(\.isHidden) == [.actions], "only Actions is hidden for 1.0")
    #expect(SettingsPane.allCases.filter(\.separatedAbove) == [.advanced])
}

@Test func onlyAIWearsTheMark() {
    #expect(SettingsPane.allCases.filter { $0.systemImage == nil } == [.ai])
    for pane in SettingsPane.allCases {
        guard let name = pane.systemImage else { continue }
        #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil,
                "\(name) is not an SF Symbol on this macOS")
    }
}

@Test func everyRouteHasExactlyOneSection() {
    let expected: [CompanionRoute: CompanionSectionID] = [
        .settings(.general): .general, .settings(.appearance): .general, .onboarding(.hotkey): .general,
        .settings(.ai): .ai, .onboarding(.chooseAI): .ai,
        .settings(.skills): .library, .settings(.actions): .library, .settings(.connections): .library,
        .onboarding(.voice): .library,
        .settings(.memory): .memory,
        .settings(.apps): .housekeeping, .settings(.privacy): .housekeeping, .settings(.about): .housekeeping,
        .settings(.advanced): .housekeeping,
        .onboarding(.welcome): .onboarding, .onboarding(.permissions): .onboarding, .onboarding(.tryIt): .onboarding,
        .onboardingDone: .onboarding,
    ]
    #expect(CompanionRoute.all.count == expected.count)
    for route in CompanionRoute.all {
        #expect(route.section == expected[route], "\(route)")
    }
    // Every section draws something.
    #expect(Set(CompanionRoute.all.map(\.section)) == Set(CompanionSectionID.allCases))
}

@Test func openGlintFollowsCompletion() {
    #expect(CompanionRouting.route(for: .openGlint, record: finished) == (.settings(.general), .none))
    #expect(CompanionRouting.route(for: .openGlint, record: unfinished) == (.onboarding(.voice), .none))
    // A record that never named a step, or names one this build does not
    // know, resumes at Welcome.
    #expect(CompanionRouting.route(for: .openGlint, record: OnboardingRecord()) == (.onboarding(.welcome), .none))
    let unknown = OnboardingRecord(opened: true, completedVersion: nil, lastStepID: "hotkeyAndSpark")
    #expect(CompanionRouting.route(for: .openGlint, record: unknown) == (.onboarding(.welcome), .none))
}

@Test func setupFollowsCompletion() {
    #expect(CompanionRouting.route(for: .setup, record: finished) == (.settings(.ai), .none))
    #expect(CompanionRouting.route(for: .setup, record: unfinished) == (.onboarding(.chooseAI), .none))
}

@Test func hotkeyUntrustedAlwaysPermissions() {
    for record in [finished, unfinished, OnboardingRecord()] {
        #expect(CompanionRouting.route(for: .hotkeyUntrusted, record: record)
            == (.onboarding(.permissions), .hotkeyNeedsAccessibility))
    }
}

@Test func voicesAndSetupAgainGoWhereTheySay() {
    for record in [finished, unfinished] {
        #expect(CompanionRouting.route(for: .openVoices, record: record) == (.settings(.skills), .none))
        #expect(CompanionRouting.route(for: .showSetupAgain, record: record) == (.onboarding(.welcome), .none))
    }
}

/// The updates row and an announcement's `Show…` open About, whether or not
/// onboarding is completed: the switch and the announcements are there.
@Test func updatesGoToAbout() {
    for record in [finished, unfinished, OnboardingRecord()] {
        #expect(CompanionRouting.route(for: .updates, record: record) == (.settings(.about), .none))
    }
}

@Test func everyEntryIsRoutedBeforeAndAfterCompletion() {
    for entry in CompanionEntry.allCases {
        for record in [finished, unfinished, OnboardingRecord()] {
            let (route, _) = CompanionRouting.route(for: entry, record: record)
            #expect(CompanionRoute.all.contains(route), "\(entry) → \(route)")
        }
    }
}

@Test func theShortcutsHomeFollowsCompletion() {
    #expect(CompanionRouting.shortcutRoute(onboardingCompleted: true) == .settings(.general))
    #expect(CompanionRouting.shortcutRoute(onboardingCompleted: false) == .onboarding(.hotkey))
}
