//  LibraryState.swift — Settings › Skills and onboarding's Your skills, as one
//  state (M6a, D27).
//
//  The Voices window retired in M6a: its editor and importer live in the
//  companion window, laid out for its 504 pt content column (D3). The pane is
//  master–detail, one screen at a time — the voices, then a voice's editor
//  in their place (`‹ Voices` back), or the importer: the skills a scan
//  found, then one skill's inert preview (`‹ Skills` back). Which screen is
//  on show is `mode`, read from what is open, so it cannot disagree with it.
//  Onboarding's step holds the same editor and importer under its own two
//  buttons (`LibraryPlace.step`).
//
//  Two kinds of question are asked about leaving, both inside the window
//  (D32): the window's — another pane or step, or closing — through
//  `confirmationBeforeLeaving()`, which `LibrarySettings` [App] returns to
//  the window; and the pane's own — `‹ Voices` or another choice over an
//  editor with unsaved changes, and `Remove` — through `question`, drawn
//  over the pane. Both are `VoiceLeaveRules`'.
//
//  What the App does when the route on screen changes is `LibraryVisit`'s,
//  and what follows a Save or an Import is `LibraryPlace`'s: rules as
//  values, so `App/` only runs them (CLAUDE.md pattern 2).

import Foundation
import GlintCore
import Observation

/// The screen Settings › Skills shows.
public enum LibraryMode: Equatable, Sendable {
    /// The voices, `New`, `Import…` and `Reload`.
    case list
    /// A voice's editor — nil for a new voice — in the list's place.
    case editor(VoiceID?)
    /// The skills a scan found, in the list's place.
    case importer
    /// One skill's preview, in the skills' place.
    case preview(String)
}

/// Where the skills are edited: Settings › Skills, or onboarding's step.
public enum LibraryPlace: Equatable, Sendable {
    case pane
    case step

    /// What follows a Save or an Import of `id` here.
    public enum After: Equatable, Sendable {
        /// The skill's editor, as the pane shows it: it is turned on with its
        /// switch, a new one starting off.
        case editor(VoiceID)
        /// The skill is turned on — last in the order, held to the budget —
        /// and the step goes back to its buttons, saying so: `Using
        /// '{name}'`.
        case useAndReturn(VoiceID)
    }

    /// Onboarding's step is where the user sets up their skills, so what they
    /// make there is turned on; Settings leaves it to the switch.
    public func afterMaking(_ id: VoiceID) -> After {
        switch self {
        case .pane: .editor(id)
        case .step: .useAndReturn(id)
        }
    }

    /// The step's compact panels: no description, no switch and no `Remove`
    /// — the step makes a skill and turns it on — and no `‹ Your skills`,
    /// since there is no list to go back to.
    public var isCompact: Bool { self == .step }
}

/// What answering the pane's question with its discard runs.
public enum LibraryCommand: Equatable, Sendable {
    /// The choice that waited for the unsaved changes.
    case run(VoicesWindowState.PendingChoice)
    /// `Move to Trash`.
    case remove(VoiceID)

    @MainActor
    public func run(on actions: any VoicePaneActions) {
        switch self {
        case let .run(choice): choice.run(on: actions)
        case let .remove(id): actions.remove(id)
        }
    }
}

@MainActor
@Observable
public final class LibraryState {
    /// The voices, the editor and the importer.
    public let voices: VoicesWindowState

    public init(voices: VoicesWindowState = VoicesWindowState()) {
        self.voices = voices
    }

    /// The routes that hold the voices: Settings › Skills (M5's Settings ›
    /// Voice, renamed by M9's seam) and Your skills.
    public nonisolated static func holdsVoices(_ route: CompanionRoute?) -> Bool {
        route == .settings(.skills) || route == .onboarding(.voice)
    }

    /// The screen on show, from what is open: the importer over everything,
    /// then the editor, else the list.
    public var mode: LibraryMode {
        if let importer = voices.importer {
            return importer.selectedID.map(LibraryMode.preview) ?? .importer
        }
        if let editor = voices.editor { return .editor(editor.voiceID) }
        return .list
    }

    // MARK: - The window's departures

    /// What the window asks before it leaves the voices — for another pane
    /// or step, or to close (`CompanionSection.confirmationBeforeLeaving`).
    public func confirmationBeforeLeaving() -> LeaveConfirmation? {
        voices.leavingAsks
    }

    /// The window's question was answered with its discard: what was
    /// unsaved goes, and with it anything the pane was asking.
    public func discardChanges() {
        voices.editor = nil
        voices.selectedID = nil
        voices.pendingChoice = nil
        voices.confirmingRemoval = nil
    }

    /// The voices left the screen: the next visit starts at the list, with
    /// nothing open and nothing asked (`LibraryVisit`).
    public func reset() {
        discardChanges()
        voices.importer = nil
        voices.message = nil
    }

    // MARK: - The pane's own questions

    /// `‹ Voices` from the editor or the importer: the choice to run now,
    /// or nil while the pane asks about unsaved changes first.
    public func back() -> VoicesWindowState.PendingChoice? {
        voices.choose(.list)
    }

    /// `‹ Skills` from a preview.
    public func backToSkills() {
        voices.importer?.closePreview()
    }

    /// `Remove` on the editor's voice: asked every time.
    public func askToRemove() {
        voices.confirmingRemoval = voices.selectedVoice
    }

    /// The question over the pane, if any: `Remove`'s, or the unsaved
    /// changes a choice waits behind.
    public var question: LeaveConfirmation? {
        if let voice = voices.confirmingRemoval { return VoiceLeaveRules.removal(name: voice.name) }
        guard voices.pendingChoice != nil else { return nil }
        return voices.leavingAsks
    }

    /// The question's keep: nothing changes, and nothing waits.
    public func keep() {
        voices.pendingChoice = nil
        voices.confirmingRemoval = nil
    }

    /// The question's discard: what to run now.
    public func discard() -> LibraryCommand? {
        if let voice = voices.confirmingRemoval {
            voices.confirmingRemoval = nil
            return .remove(voice.id)
        }
        return voices.discardConfirmed().map(LibraryCommand.run)
    }

    // MARK: - Onboarding's step

    /// `Using '{name}'` under the step's buttons, when skills are on
    /// (`Copy.Library.using`).
    public var usingNames: [String] { voices.enabledVoices.map(\.name) }
}

/// What `LibrarySettings` [App] does when the route on screen changes
/// (`CompanionSection.routeDidChange`).
public enum LibraryVisit {
    public struct Change: Equatable, Sendable {
        /// Leaving the voices: the next visit starts at the list, the scan
        /// stopped (`LibraryState.reset`).
        public let resets: Bool
        /// Arriving at the voices: the catalogue as Glint last read it, and
        /// the voice in use — which the popover may have changed meanwhile.
        public let refreshes: Bool

        public init(resets: Bool, refreshes: Bool) {
            self.resets = resets
            self.refreshes = refreshes
        }
    }

    /// From `previous` to `route` — nil is the window closed. The same route
    /// again is no change.
    public static func change(from previous: CompanionRoute?, to route: CompanionRoute?) -> Change {
        guard previous != route else { return Change(resets: false, refreshes: false) }
        return Change(resets: LibraryState.holdsVoices(previous), refreshes: LibraryState.holdsVoices(route))
    }
}
