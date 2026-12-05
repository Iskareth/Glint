//  CompanionRoute.swift — every screen the companion window can show, and
//  which App section draws it (M6a, D2, D22).
//
//  One window holds onboarding and Settings (PLAN §3.7, O1). A route names
//  the screen; a section — one App class per stage-2 lane — draws it, so the
//  shells never construct a pane (`CompanionSectionID`). Routing is a value
//  here because `App/` has no tests (CLAUDE.md pattern 2): `AppDelegate`,
//  the menu and the Coordinator only ask `CompanionRouting` where to go.

import GlintCore

/// Settings' sidebar (PLAN §3.7), plus Advanced below a separator (LD6, D28).
///
/// M9's seam renamed Voice to Skills and added Memory after it. A pane's raw
/// value is no stored id — nothing writes it or passes it between processes
/// (an onboarding step's is: `OnboardingStep`) — so `skills` takes the place
/// of `voice` outright.
///
/// M10a's seam adds Appearance after General (the glass's clearness and the
/// text size; lane P draws the pane in the General section), hides Actions
/// from the sidebar for 1.0 with its code and route kept (as decision 234 hid
/// act chips; PLAN §3.4), and renames Apps `Apps Glint stays out of`.
public enum SettingsPane: String, CaseIterable, Identifiable, Sendable {
    case general, appearance, ai, skills, memory, actions, connections, apps, privacy, about, advanced

    public var id: String { rawValue }

    /// The sidebar's order from M10a — General · Appearance · AI · Skills ·
    /// Memory · Connections · Apps Glint stays out of · Privacy · About — then
    /// Advanced. Actions is not in it: hidden for 1.0, its route kept, so a
    /// way in that names it still lands somewhere (`isHidden`).
    public static let sidebar: [SettingsPane] = [
        .general, .appearance, .ai, .skills, .memory, .connections, .apps, .privacy, .about, .advanced,
    ]

    /// Hidden from the sidebar for 1.0, with its code kept (M10a; PLAN §3.4).
    public var isHidden: Bool { self == .actions }

    /// Advanced sits below a separator at the bottom of the sidebar.
    public var separatedAbove: Bool { self == .advanced }

    public var title: String { Copy.Companion.paneTitle(self) }

    /// An SF Symbol name; nil for AI, which wears Glint's own mark (the shell
    /// maps nil to the kit's `.mark`). Every name exists on macOS 14
    /// (`CompanionRouteTests`).
    public var systemImage: String? {
        switch self {
        case .general: "gearshape"
        case .appearance: "circle.lefthalf.filled"
        case .ai: nil
        case .skills: "quote.bubble"
        case .memory: "note.text"
        case .actions: "bolt"
        case .connections: "link"
        case .apps: "square.grid.2x2"
        case .privacy: "hand.raised"
        case .about: "info.circle"
        case .advanced: "wrench.and.screwdriver"
        }
    }
}

/// The six steps of PLAN §3.7. Moved here from `AppModel` [App] in M6a so the
/// routes, the timeline and the onboarding record can name them in tests.
///
/// The raw value is a **stable id**: it is stored (`OnboardingRecord
/// .lastStepID`) and passed between processes (`LaunchArguments`), so it
/// never changes when a title does. The title is `Copy`'s.
public enum OnboardingStep: String, CaseIterable, Identifiable, Sendable {
    case welcome, chooseAI, permissions, hotkey, voice, tryIt

    public var id: String { rawValue }

    /// "Welcome", "Choose your AI", "Permissions", "Shortcut & spark",
    /// "Your voice", "Try it".
    public var title: String { Copy.Companion.stepTitle(self) }

    /// 1…6, as the timeline numbers them.
    public var number: Int { index + 1 }

    /// 0…5.
    public var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// What brought the companion window up, so the step it opens on can say so
/// (DESIGN §9.4: a window that appears unasked has to say what summoned it).
public enum OnboardingReason: Equatable, Sendable {
    /// Opened from the menu — the user asked for it and knows why.
    case none
    /// The shortcut was pressed while Glint is not trusted: the window is the
    /// answer to a key press, and has to look like one.
    case hotkeyNeedsAccessibility
    /// Glint launched untrusted after onboarding was completed: the grant was
    /// removed, or this is a new build the system does not recognise.
    case accessibilityLost
    /// D18: the window reopened a step after Glint's own relaunch
    /// (`Restart Glint`), so Permissions can carry the user on.
    case resumedAfterRelaunch
}

/// One screen of the companion window.
public enum CompanionRoute: Hashable, Sendable {
    case onboarding(OnboardingStep)
    /// The seventh screen, outside the timeline (D5).
    case onboardingDone
    case settings(SettingsPane)

    /// The App section that draws this route: each stage-2 lane owns one.
    public var section: CompanionSectionID {
        switch self {
        // Appearance is drawn by the General & shortcuts section (lane P).
        case .settings(.general), .settings(.appearance), .onboarding(.hotkey): .general
        case .settings(.ai), .onboarding(.chooseAI): .ai
        case .settings(.skills), .settings(.actions), .settings(.connections), .onboarding(.voice): .library
        case .settings(.memory): .memory
        case .settings(.apps), .settings(.privacy), .settings(.about), .settings(.advanced): .housekeeping
        case .onboarding(.welcome), .onboarding(.permissions), .onboarding(.tryIt), .onboardingDone: .onboarding
        }
    }

    /// Every route there is, for the tests that cover them all.
    public static var all: [CompanionRoute] {
        OnboardingStep.allCases.map { .onboarding($0) } + [.onboardingDone] + SettingsPane.allCases.map { .settings($0) }
    }
}

/// The App sections (D2): General & shortcuts, AI, Library (skills and
/// actions), Memory (M9), Housekeeping (apps, privacy, about, advanced),
/// Onboarding.
public enum CompanionSectionID: CaseIterable, Sendable {
    case general, ai, library, memory, housekeeping, onboarding
}

/// The ways into the window that are not a click inside it.
public enum CompanionEntry: Sendable, CaseIterable {
    /// The menu's `Open Glint` / `Finish setting up…`.
    case openGlint
    /// `Sign in…`, a headline's setup action, the popover's `Open setup`.
    case setup
    /// The shortcut pressed while Glint is not trusted.
    case hotkeyUntrusted
    /// The popover's or a step's way to the voices.
    case openVoices
    /// About › `Show setup again`.
    case showSetupAgain
    /// The menu bar's `Check for updates automatically…` and an
    /// announcement's `Show…` (M7): Settings › About, where the switch and
    /// the announcements are.
    case updates
    /// The main menu's `About Glint`, shown while Glint is in the Dock
    /// (DESIGN decision 353): Settings › About, never AppKit's standard About
    /// panel — a window no rule counts would keep the Dock icon after the
    /// last of Glint's own closed (`DockPresence`).
    case about
}

public enum CompanionRouting {
    /// Where an entry goes, before and after onboarding is completed (D22):
    ///
    /// - `Open Glint` → Settings › General once completed; before, the step
    ///   the record last showed (Welcome when unknown);
    /// - setup → Settings › AI once completed; Choose your AI before;
    /// - the shortcut while untrusted → Permissions, always;
    /// - voices → Settings › Skills;
    /// - `Show setup again` → Welcome;
    /// - updates → Settings › About, before onboarding is completed too: the
    ///   switch and the announcements are there and nowhere else;
    /// - the main menu's `About Glint` → Settings › About, before onboarding
    ///   is completed too.
    public static func route(for entry: CompanionEntry,
                             record: OnboardingRecord) -> (CompanionRoute, OnboardingReason)
    {
        switch entry {
        case .openGlint:
            if record.isCompleted { return (.settings(.general), .none) }
            let step = record.lastStepID.flatMap(OnboardingStep.init(rawValue:)) ?? .welcome
            return (.onboarding(step), .none)
        case .setup:
            return (setupRoute(onboardingCompleted: record.isCompleted), .none)
        case .hotkeyUntrusted:
            return (.onboarding(.permissions), .hotkeyNeedsAccessibility)
        case .openVoices:
            return (.settings(.skills), .none)
        case .showSetupAgain:
            return (.onboarding(.welcome), .none)
        case .updates, .about:
            return (.settings(.about), .none)
        }
    }

    /// Where an engine is set up: Settings › AI once onboarding is completed,
    /// Choose your AI before.
    public static func setupRoute(onboardingCompleted: Bool) -> CompanionRoute {
        onboardingCompleted ? .settings(.ai) : .onboarding(.chooseAI)
    }

    /// Where the shortcut's settings live: Settings › General once onboarding
    /// is completed, step 4 before (a headline's `Fix…` and `Choose a
    /// shortcut…`).
    public static func shortcutRoute(onboardingCompleted: Bool) -> CompanionRoute {
        onboardingCompleted ? .settings(.general) : .onboarding(.hotkey)
    }
}
