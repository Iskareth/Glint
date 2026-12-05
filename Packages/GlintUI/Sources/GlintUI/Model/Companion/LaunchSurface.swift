//  LaunchSurface.swift — whether the companion window opens by itself at
//  launch, and where (M6a, D18; DESIGN §3).
//
//  Glint is a menu-bar app that stays out of the way: the window opens on its
//  own only when there is something the user must do or was in the middle
//  of. First match wins:
//
//  1. **a relaunch Glint started while an onboarding step was on screen**
//     reopens that step — Permissions instead while untrusted — with the
//     reason `resumedAfterRelaunch`, in simulated mode too;
//  2. **a first run** — the window has never opened and onboarding was never
//     completed — opens Welcome, **whatever the grant**: a fresh install is
//     always untrusted, and Welcome, with its privacy line, is where a new
//     user starts; Permissions is the step after Choose your AI. Except in
//     simulated mode, which writes no onboarding record and so would call
//     every launch a first run;
//  3. **untrusted** opens Permissions, saying `accessibilityLost` once
//     onboarding was completed (the grant went, or a new build is not the one
//     the system knows);
//  4. otherwise nothing opens: an unfinished onboarding waits for the menu's
//     `Finish setting up…`. No nagging.
//
//  Rules 2 and 3 are the other way round in the M6a plan's D18. The lead
//  reversed them on 2026-10-10: with untrusted first, every new user landed
//  on Permissions and met Welcome only by pressing Back.

import GlintCore

public enum LaunchDecision: Equatable, Sendable {
    case none
    case open(CompanionRoute, OnboardingReason)
}

public enum LaunchSurface {
    public static func decide(record: OnboardingRecord, trusted: Bool, resumeStep: OnboardingStep?,
                              simulated: Bool) -> LaunchDecision
    {
        if let resumeStep {
            return .open(.onboarding(trusted ? resumeStep : .permissions), .resumedAfterRelaunch)
        }
        if !record.opened, !record.isCompleted, !simulated {
            return .open(.onboarding(.welcome), .none)
        }
        if !trusted {
            return .open(.onboarding(.permissions), record.isCompleted ? .accessibilityLost : .none)
        }
        return .none
    }
}
