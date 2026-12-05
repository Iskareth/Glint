//  OnboardingFlowTests.swift — the steps, their order, their footer, and the
//  rule that no step holds the user (PLAN §3.7, §7 M6a; D5).

import GlintCore
import Testing
@testable import GlintUI

@Test func theStepsArePlansOrderWithShortcutAndSpark() {
    #expect(OnboardingStep.allCases == [.welcome, .chooseAI, .permissions, .hotkey, .voice, .tryIt])
    #expect(OnboardingStep.allCases.map(\.title)
        == ["Welcome", "Choose your AI", "Permissions", "Shortcut & spark", "Your skills", "Try it"])
    #expect(OnboardingStep.allCases.map(\.number) == [1, 2, 3, 4, 5, 6])
    for step in OnboardingStep.allCases {
        #expect(step.index == step.number - 1)
    }
}

/// The raw value is stored and passed between processes, so it is an id and
/// never a title: a title change must not orphan a stored step.
@Test func theStepIdsAreStable() {
    #expect(OnboardingStep.allCases.map(\.rawValue) == ["welcome", "chooseAI", "permissions", "hotkey", "voice", "tryIt"])
    #expect(OnboardingStep.allCases.map(\.id) == OnboardingStep.allCases.map(\.rawValue))
}

@Test func nextWalksTheStepsThenDone() {
    #expect(OnboardingFlow.next(after: .onboarding(.welcome)) == .onboarding(.chooseAI))
    #expect(OnboardingFlow.next(after: .onboarding(.voice)) == .onboarding(.tryIt))
    #expect(OnboardingFlow.next(after: .onboarding(.tryIt)) == .onboardingDone)
    #expect(OnboardingFlow.next(after: .onboardingDone) == nil)
    for pane in SettingsPane.allCases {
        #expect(OnboardingFlow.next(after: .settings(pane)) == nil)
    }
}

@Test func previousWalksBack() {
    #expect(OnboardingFlow.previous(before: .onboarding(.welcome)) == nil)
    #expect(OnboardingFlow.previous(before: .onboarding(.chooseAI)) == .onboarding(.welcome))
    #expect(OnboardingFlow.previous(before: .onboardingDone) == .onboarding(.tryIt))
    for step in OnboardingStep.allCases.dropFirst() {
        let route = CompanionRoute.onboarding(step)
        #expect(OnboardingFlow.previous(before: OnboardingFlow.next(after: route) ?? route) == route)
    }
    #expect(OnboardingFlow.previous(before: .settings(.general)) == nil)
}

@Test func welcomeAndDoneHaveNoFooter() {
    #expect(OnboardingFlow.footer(for: .onboarding(.welcome)) == .none)
    #expect(OnboardingFlow.footer(for: .onboardingDone) == .none)
    for step in OnboardingStep.allCases where step != .welcome {
        #expect(OnboardingFlow.footer(for: .onboarding(step)) == .backAndContinue, "\(step)")
    }
    for pane in SettingsPane.allCases {
        #expect(OnboardingFlow.footer(for: .settings(pane)) == .none)
    }
}

/// PLAN §7 M6a: onboarding "completes even with no engine installed". Choose
/// your AI without an engine, Permissions without the grant — Continue is on.
@Test func noStepGatesContinue() {
    #expect(OnboardingFlow.continueIsAlwaysEnabled)
    for step in OnboardingStep.allCases {
        for engineReady in [false, true] {
            #expect(OnboardingFlow.continueEnabled(on: .onboarding(step), engineReady: engineReady),
                    "\(step) gates Continue (engine ready: \(engineReady))")
        }
    }
}

@Test func visitedBeforeIsEveryEarlierStep() {
    #expect(OnboardingFlow.visitedBefore(.welcome).isEmpty)
    #expect(OnboardingFlow.visitedBefore(.voice) == [.welcome, .chooseAI, .permissions, .hotkey])
    #expect(OnboardingFlow.visitedBefore(.tryIt) == Set(OnboardingStep.allCases.dropLast()))
}
