//  OnboardingState.swift — what onboarding's own four screens draw, and what
//  they can ask for (M6a, D2: plain state plus an actions protocol, as M5's
//  Voices window had).
//
//  `OnboardingSteps` [App] keeps one of these, fills it from the app's live
//  state while the window is open, and is its actions. The views read it and
//  call back; they decide nothing. The few rules that turn the app's facts
//  into what a screen says — a CLI's readout, Done's summary, the shortcut
//  item 1 names while the spark is paused — are values here, tested.

import GlintCore
import Observation

/// What Welcome, Permissions, Try it and Done show.
@MainActor
@Observable
public final class OnboardingState {
    // MARK: Welcome

    /// Where this copy of Glint runs from (`InstallLocation`).
    public var installLocation: InstallLocation = .applications

    // MARK: Permissions

    /// `AXIsProcessTrusted()`, as the app last read it.
    public var trusted = false
    /// `PermissionStep`'s `.showGranted`: `Accessibility is on.`
    public var showsGranted = false
    /// `PermissionStep`'s `.showStaleHint`, with `Restart Glint`.
    public var showsStaleHint = false
    /// What opened the window, for the one sentence that says so.
    public var reason: OnboardingReason = .none

    // MARK: Try it

    public var readiness: TryItReadiness = .ready
    public var progress = TryItProgress()
    /// The selected engine, named in the disclosure.
    public var engine: EngineID = .claude
    /// `-simulatedEngines YES`: the disclosure says nothing is spent.
    public var simulated = false
    /// How Glint is opened by key, named by Try it's first line and by item 1
    /// while the spark is paused — ⌃Space by default (decision 251).
    public var invocation: OnboardingInvocation = .chord("⌃Space")

    // MARK: Done

    public var summary = DoneSummary(rows: [], dotStays: false)
    /// `Open Glint when you log in`, checked until the user unchecks it
    /// (LD4); applied only on Done.
    public var openAtLogin = true

    public init() {}

    // MARK: - Rules

    /// Whether Done offers the login item's box: from `/Applications` only
    /// (LD4, D17). Elsewhere it says to move Glint there.
    public nonisolated static func offersOpenAtLogin(_ location: InstallLocation) -> Bool {
        location == .applications
    }

    /// Whether Welcome asks the user to move Glint first: a disk image or a
    /// translocated copy will not be there next time.
    public nonisolated static func asksToMove(_ location: InstallLocation) -> Bool {
        location == .diskImage || location == .translocated
    }

    // MARK: Permissions' rule (D19)

    /// Whether the window's `PermissionStep` is armed with Glint's own
    /// relaunch: only when that relaunch reopened Permissions itself. A
    /// relaunch into another step — the Screenshots window's restart from
    /// Shortcut & spark — arms nothing, or a later Back onto a granted
    /// Permissions would be its first appearance and bounce the user forward.
    public nonisolated static func relaunchArmsPermissions(reason: OnboardingReason,
                                                           openedOn route: CompanionRoute?) -> Bool
    {
        reason == .resumedAfterRelaunch && route == .onboarding(.permissions)
    }

    /// What a change of the grant, heard while Permissions is on screen,
    /// tells `PermissionStep`: a grant is `.grantArrived`; a lost grant is an
    /// untrusted appearance, so the rule waits for the next grant instead of
    /// ignoring it as one it already has.
    public nonisolated static func permissionEvent(trusted: Bool) -> PermissionStep.Event {
        trusted ? .grantArrived : .appeared(trusted: false)
    }

    /// Draws what `PermissionStep` decided. The granted state takes the
    /// stale-grant hint away — the hint never stands beside a grant; the
    /// window's coming forward and the advance are the section's to perform.
    public func draw(_ effect: PermissionStep.Effect) {
        switch effect {
        case .showGranted:
            showsGranted = true
            showsStaleHint = false
        case .showStaleHint:
            showsStaleHint = true
        case .bringForward, .advance:
            break
        }
    }

    // MARK: Done

    /// The record `Done` leaves: opened, and this version of onboarding
    /// completed — so the menu stops offering `Finish setting up…` — with the
    /// last step kept.
    public nonisolated static func completed(_ record: OnboardingRecord) -> OnboardingRecord {
        var record = record
        record.opened = true
        record.completedVersion = OnboardingRecord.currentVersion
        return record
    }
}

/// What onboarding's screens ask the app to do.
@MainActor
public protocol OnboardingActions: AnyObject {
    /// Welcome's own `Continue`.
    func continueFromWelcome()
    /// `Allow Accessibility…`: the system's prompt, the one place it is asked
    /// for.
    func allowAccessibility()
    /// `Open System Settings`, at the Accessibility pane.
    func openAccessibilitySettings()
    /// `Restart Glint`, into this step.
    func restartGlint()
    /// `Set up screenshots…`: the Screenshots window.
    func setUpScreenshots()
    /// `Open the practice email`.
    func openPracticeEmail()
    /// `Turn the spark on`.
    func turnSparkOn()
    /// Try it's `Allow Accessibility`: to Permissions.
    func showPermissions()
    /// Try it's `Set up an AI`: to Choose your AI.
    func showChooseAI()
    /// Done's `Done`.
    func finish()
}

/// How Glint is opened by key, for the sentences that name it.
public enum OnboardingInvocation: Sendable, Equatable {
    /// A double tap of this modifier (D16).
    case doubleTap(DoubleTapModifier)
    /// A chord, as its glyphs: `⌥⌘G`.
    case chord(String)
    /// Neither is set.
    case none

    /// The chord when one is set — ⌃Space by default, the way in since
    /// decision 251 — else the double tap, else neither.
    public static func from(doubleTap: DoubleTapModifier?, chord: String?) -> OnboardingInvocation {
        if let chord, !chord.isEmpty { return .chord(chord) }
        if let doubleTap { return .doubleTap(doubleTap) }
        return .none
    }
}

/// Done's summary: one readout each for the AI, Accessibility, the shortcut
/// and the skills, and whether the menu bar's dot stays.
public struct DoneSummary: Sendable, Equatable {
    public struct Row: Sendable, Equatable {
        public let state: StatusReadoutState
        /// Sentence case; the readout draws it uppercase (D4).
        public let text: String

        public init(state: StatusReadoutState, text: String) {
            self.state = state
            self.text = text
        }
    }

    public let rows: [Row]
    /// The dot shows (`MenuBarAttention.iconState`): Done says it stays
    /// until what is missing is fixed.
    public let dotStays: Bool

    public init(rows: [Row], dotStays: Bool) {
        self.rows = rows
        self.dotStays = dotStays
    }

    /// The summary from the app's facts.
    /// - Parameters:
    ///   - engineStatus: the selected engine's last status; nil while unknown.
    ///   - engineRegistered: whether this build has the selected engine.
    ///   - skills: the names of the skills on, in order; `[]` for none.
    ///   - dotShows: whether the menu bar shows its attention dot.
    public static func make(engine: EngineID, engineRegistered: Bool, engineStatus: EngineStatus?,
                            trusted: Bool, invocation: OnboardingInvocation, skills: [String],
                            dotShows: Bool) -> DoneSummary
    {
        typealias C = Copy.Onboarding
        let ai: Row = if !engineRegistered {
            Row(state: .missing, text: C.summaryNoAI)
        } else {
            switch engineStatus {
            case .ready: Row(state: .detected, text: C.summaryAI(engine, C.aiReady))
            case nil: Row(state: .checking, text: C.summaryAI(engine, C.aiChecking))
            case .notInstalled: Row(state: .missing, text: C.summaryAI(engine, C.aiNotInstalled))
            case .notSignedIn: Row(state: .missing, text: C.summaryAI(engine, C.aiNotSignedIn))
            case .error: Row(state: .missing, text: C.summaryAI(engine, C.aiCouldNotCheck))
            }
        }
        let accessibility = Row(state: trusted ? .detected : .missing, text: C.summaryAccessibility(on: trusted))
        let shortcut = Row(state: invocation == .none ? .missing : .detected, text: C.summaryShortcut(invocation))
        let skillsRow = Row(state: skills.isEmpty ? .missing : .detected, text: C.summarySkills(skills))
        return DoneSummary(rows: [ai, accessibility, shortcut, skillsRow], dotStays: dotShows)
    }
}
