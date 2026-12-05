//  OnboardingFlow.swift — the order of onboarding and what its footer offers
//  (PLAN §3.7, M6a D5).
//
//  Welcome → Choose your AI → Permissions → Shortcut & spark → Your voice →
//  Try it → Done. **No step gates Continue**: onboarding "completes even with
//  no engine installed — spark off, menu-bar badge" (PLAN §7 M6a), and Choose
//  your AI "can be skipped and finished later" (PLAN §3.7). A step that is not
//  done says so; it never holds the user there.

public enum OnboardingFooter: Sendable, Equatable {
    /// Back and the primary Continue; ⏎ is Continue.
    case backAndContinue
    /// No footer: Welcome draws its own centred Continue (the mockup), Done
    /// has nothing to go on to, and Settings is not a sequence.
    case none
}

public enum OnboardingFlow {
    /// The screen after `route`: the next step, Done after Try it, and
    /// nothing after Done or from a Settings pane.
    public static func next(after route: CompanionRoute) -> CompanionRoute? {
        switch route {
        case let .onboarding(step):
            let steps = OnboardingStep.allCases
            guard step.index + 1 < steps.count else { return .onboardingDone }
            return .onboarding(steps[step.index + 1])
        case .onboardingDone, .settings:
            return nil
        }
    }

    /// The screen before `route`: the previous step, Try it before Done, and
    /// nothing before Welcome or from a Settings pane.
    public static func previous(before route: CompanionRoute) -> CompanionRoute? {
        switch route {
        case let .onboarding(step):
            guard step.index > 0 else { return nil }
            return .onboarding(OnboardingStep.allCases[step.index - 1])
        case .onboardingDone:
            return OnboardingStep.allCases.last.map { .onboarding($0) }
        case .settings:
            return nil
        }
    }

    public static func footer(for route: CompanionRoute) -> OnboardingFooter {
        switch route {
        case .onboarding(.welcome), .onboardingDone, .settings: .none
        case .onboarding: .backAndContinue
        }
    }

    /// The steps before `step`, which a resumed onboarding marks as completed
    /// on the timeline (D5, D18): the user was past them when Glint
    /// relaunched.
    public static func visitedBefore(_ step: OnboardingStep) -> Set<OnboardingStep> {
        Set(OnboardingStep.allCases.prefix(step.index))
    }

    /// Continue is never disabled — not on Choose your AI without an engine,
    /// not on Permissions without the grant.
    public static let continueIsAlwaysEnabled = true

    /// Whether Continue is enabled on `route`. Whether an engine is ready is
    /// deliberately an input that changes nothing: it is the one fact a step
    /// would be tempted to gate on.
    public static func continueEnabled(on route: CompanionRoute, engineReady: Bool) -> Bool {
        guard footer(for: route) == .backAndContinue || route == .onboarding(.welcome) else { return false }
        return continueIsAlwaysEnabled
    }
}
