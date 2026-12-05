//  OnboardingRecord.swift — what Glint remembers about onboarding (M6a, D18,
//  D22).
//
//  Three facts, and none of them content: whether the window ever opened (a
//  first run opens Welcome by itself, once), which version of onboarding was
//  completed (so a later version that needs the user again can ask), and the
//  id of the last step shown (so `Finish setting up…` resumes where the user
//  left). Simulated mode writes none of it (D37); `AppModel` [App] mirrors it
//  in memory so the menu still changes within a simulated run.

public struct OnboardingRecord: Sendable, Equatable {
    public var opened: Bool
    /// The `currentVersion` the user completed, or nil while unfinished.
    public var completedVersion: Int?
    /// An `OnboardingStep` raw value [UI]. A string here, because the steps
    /// are a UI type and this module knows none of them; an id this build
    /// does not know reads as Welcome (`CompanionRouting` [UI]).
    public var lastStepID: String?

    /// Raised when onboarding gains something an existing user must see.
    public static let currentVersion = 1

    public init(opened: Bool = false, completedVersion: Int? = nil, lastStepID: String? = nil) {
        self.opened = opened
        self.completedVersion = completedVersion
        self.lastStepID = lastStepID
    }

    public var isCompleted: Bool { (completedVersion ?? 0) >= Self.currentVersion }
}
