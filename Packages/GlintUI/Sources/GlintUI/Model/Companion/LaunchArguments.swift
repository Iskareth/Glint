//  LaunchArguments.swift — what a relaunch Glint starts carries to the next
//  process (M6a, D18, D31, D37).
//
//  `Restart Glint` — on Permissions, or in the Screenshots window during
//  onboarding — quits and opens Glint again. Two facts must survive it, and
//  both travel as **launch arguments**, read from the process's arguments and
//  never stored:
//
//  - **the onboarding step on screen**, so the restart reopens it instead of
//    dropping the user out of onboarding. Taken from the old process's screen,
//    not from the stored record, because simulated mode writes no record;
//  - **simulated mode**, as `-simulatedEngines YES` — the argument domain
//    `AppDelegate` already reads (`EngineRegistry.simulatedEnginesKey`). A
//    `--simulated` walk promises to spend nothing; a restart that came back
//    real would spawn the real `claude` at its launch warm.
//
//  Never `UserDefaults` writes: a stored resume step would reopen onboarding
//  at every later launch, and a stored simulated flag would turn the owner's
//  next real run into a replay.

public enum LaunchArguments {
    /// Followed by an `OnboardingStep` raw value.
    public static let resumeStepFlag = "-glintResumeStep"
    /// Followed by `YES`: the argument domain `AppDelegate` reads for
    /// `simulatedEngines`. "-" plus that key, exactly
    /// (`CompanionGrepTests.theSimulatedFlagIsTheRegistrysKey`, S2).
    public static let simulatedFlag = "-simulatedEngines"

    /// The step a relaunch asked for, from the process's arguments; nil when
    /// the flag is absent, has no value, or names no step this build knows.
    public static func resumeStep(in arguments: [String]) -> OnboardingStep? {
        guard let flag = arguments.firstIndex(of: resumeStepFlag) else { return nil }
        let value = arguments.index(after: flag)
        guard value < arguments.endIndex else { return nil }
        return OnboardingStep(rawValue: arguments[value])
    }

    /// The onboarding step on screen, which a relaunch should reopen: nil for
    /// Done, for a Settings pane and for a closed window — none of them is a
    /// place onboarding has to resume.
    public static func resumeStep(showing route: CompanionRoute?) -> OnboardingStep? {
        guard case let .onboarding(step) = route else { return nil }
        return step
    }

    /// The arguments for `open --args` (`Relaunch` [App]); empty for an
    /// ordinary relaunch.
    public static func forRelaunch(simulated: Bool, resumeStep: OnboardingStep?) -> [String] {
        (simulated ? [simulatedFlag, "YES"] : []) + (resumeStep.map { [resumeStepFlag, $0.rawValue] } ?? [])
    }
}
