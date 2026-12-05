//  LaunchSurfaceTests.swift — D18's table, first match wins: Glint's own
//  relaunch, a first run, untrusted, otherwise nothing. A first run comes
//  before untrusted (the lead's decision of 2026-10-10, over D18's written
//  order): a fresh install is always untrusted, and Welcome — with its
//  privacy line — is where a new user starts.

import GlintCore
import Testing
@testable import GlintUI

private let fresh = OnboardingRecord()
private let unfinished = OnboardingRecord(opened: true, completedVersion: nil, lastStepID: "hotkey")
private let finished = OnboardingRecord(opened: true, completedVersion: OnboardingRecord.currentVersion,
                                        lastStepID: "tryIt")

private func decide(_ record: OnboardingRecord, trusted: Bool = true, resume: OnboardingStep? = nil,
                    simulated: Bool = false) -> LaunchDecision
{
    LaunchSurface.decide(record: record, trusted: trusted, resumeStep: resume, simulated: simulated)
}

// MARK: - 1. Glint's own relaunch

@Test func aGlintRelaunchReopensTheStepItShowed() {
    #expect(decide(unfinished, resume: .permissions) == .open(.onboarding(.permissions), .resumedAfterRelaunch))
    #expect(decide(unfinished, resume: .tryIt) == .open(.onboarding(.tryIt), .resumedAfterRelaunch))
    // Even a completed onboarding: About › Show setup again was walking it.
    #expect(decide(finished, resume: .chooseAI) == .open(.onboarding(.chooseAI), .resumedAfterRelaunch))
}

@Test func aSimulatedRelaunchResumesToo() {
    #expect(decide(fresh, resume: .permissions, simulated: true)
        == .open(.onboarding(.permissions), .resumedAfterRelaunch))
    #expect(decide(fresh, resume: .voice, simulated: true) == .open(.onboarding(.voice), .resumedAfterRelaunch))
}

@Test func anUntrustedRelaunchOpensPermissions() {
    #expect(decide(unfinished, trusted: false, resume: .tryIt)
        == .open(.onboarding(.permissions), .resumedAfterRelaunch))
    #expect(decide(fresh, trusted: false, resume: .welcome, simulated: true)
        == .open(.onboarding(.permissions), .resumedAfterRelaunch))
}

// MARK: - 2. A first run

@Test func aFirstRunOpensWelcome() {
    #expect(decide(fresh) == .open(.onboarding(.welcome), .none))
}

/// A fresh install is always untrusted, so with untrusted first every new
/// user met Permissions and reached Welcome — and its privacy line — only by
/// pressing Back (the lead's decision, 2026-10-10).
@Test func aFirstRunOpensWelcomeEvenUntrusted() {
    #expect(decide(fresh, trusted: false) == .open(.onboarding(.welcome), .none))
}

/// Simulated mode writes no onboarding record, so every simulated launch
/// would otherwise be a first run.
@Test func aSimulatedFirstRunOpensNothing() {
    #expect(decide(fresh, simulated: true) == .none)
}

// MARK: - 3. Untrusted

/// Once the window has opened — onboarding started, or finished — an
/// untrusted launch opens Permissions; so does a simulated one, which is
/// never a first run.
@Test func anUntrustedLaunchOpensPermissions() {
    #expect(decide(unfinished, trusted: false) == .open(.onboarding(.permissions), .none))
    #expect(decide(fresh, trusted: false, simulated: true) == .open(.onboarding(.permissions), .none))
}

@Test func losingTheGrantAfterOnboardingSaysSo() {
    #expect(decide(finished, trusted: false) == .open(.onboarding(.permissions), .accessibilityLost))
}

// MARK: - 4. Otherwise nothing

@Test func anOrdinaryLaunchDoesNotResume() {
    #expect(decide(unfinished) == .none, "an unfinished onboarding waits for Finish setting up…")
    #expect(decide(finished) == .none)
    #expect(decide(unfinished, simulated: true) == .none)
}
