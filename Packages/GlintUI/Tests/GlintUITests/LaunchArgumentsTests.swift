//  LaunchArgumentsTests.swift — what Glint's own relaunch carries (D18, D31,
//  D37): the step on screen, and simulated mode, so `Restart Glint` in a
//  `--simulated` walk spends nothing and keeps the walk's place.

import Testing
@testable import GlintUI

@Test func aSimulatedRelaunchStaysSimulated() {
    #expect(LaunchArguments.forRelaunch(simulated: true, resumeStep: .permissions)
        == ["-simulatedEngines", "YES", "-glintResumeStep", "permissions"])
    #expect(LaunchArguments.forRelaunch(simulated: true, resumeStep: nil) == ["-simulatedEngines", "YES"])
}

@Test func anOrdinaryRelaunchCarriesNothing() {
    #expect(LaunchArguments.forRelaunch(simulated: false, resumeStep: nil) == [])
    #expect(LaunchArguments.forRelaunch(simulated: false, resumeStep: .tryIt) == ["-glintResumeStep", "tryIt"])
}

@Test func theStepRoundTrips() {
    for step in OnboardingStep.allCases {
        for simulated in [false, true] {
            let arguments = ["/Applications/Glint.app/Contents/MacOS/Glint"]
                + LaunchArguments.forRelaunch(simulated: simulated, resumeStep: step)
            #expect(LaunchArguments.resumeStep(in: arguments) == step)
        }
    }
    #expect(LaunchArguments.resumeStep(in: ["/path/Glint"]) == nil)
    #expect(LaunchArguments.resumeStep(in: ["/path/Glint", "-glintResumeStep"]) == nil, "a flag with no value")
    #expect(LaunchArguments.resumeStep(in: ["/path/Glint", "-glintResumeStep", "hotkeyAndSpark"]) == nil)
    #expect(LaunchArguments.resumeStep(in: ["/path/Glint", "-simulatedEngines", "YES"]) == nil)
}

@Test func onlyAnOnboardingStepOnScreenIsResumed() {
    #expect(LaunchArguments.resumeStep(showing: nil) == nil)
    #expect(LaunchArguments.resumeStep(showing: .onboardingDone) == nil)
    for pane in SettingsPane.allCases {
        #expect(LaunchArguments.resumeStep(showing: .settings(pane)) == nil)
    }
    for step in OnboardingStep.allCases {
        #expect(LaunchArguments.resumeStep(showing: .onboarding(step)) == step)
    }
}

@Test func theFlagsAreTheArgumentDomainsSpelling() {
    #expect(LaunchArguments.simulatedFlag == "-simulatedEngines")
    #expect(LaunchArguments.resumeStepFlag == "-glintResumeStep")
}
