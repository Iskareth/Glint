//  CompanionGlint.swift — the settings light: Glint's light, once, at a
//  moment, in the companion window (the owner's idea, 2026-11-24: "something
//  subtle, but makes things look a bit unique"; PLAN §10; DESIGN decision 354).
//
//  The light is the redesign's own, not a new effect: the thinking shimmer's
//  band (`SparkGlyph.sweepStops`, leading to trailing as `MarkGeometry.sweep`
//  runs) on Approve's clock — its delay before the light, its one sweep's
//  length and its eased travel (`Tokens.Motion.Spotlight`). What is new is
//  that it runs **once** and stops: never a loop, nothing between moments.
//
//  Three places it may pass, built behind this one value so the owner can try
//  each live from the Debug prototype menu (`Settings light ▸`, App's
//  `PrototypeMenu`) and pick:
//
//    · (a) `railTitle` — over the rail's `SETTINGS`, when the window opens on
//      Settings;
//    · (b) `selectedRow` — over the chosen rail row, when the user switches
//      panes;
//    · (c) `paneTitle` — over the pane's title, when a pane opens, the window
//      opening on one included.
//
//  Never over body text or a field being typed in; nothing under Reduce Motion
//  (the place is drawn as it always is); paused while the window is hidden,
//  miniaturised or covered (`glintOnScreen`, which the window sets from its
//  occlusion). A Release build draws the default only (`placement`).

import Foundation

public enum CompanionGlint {
    /// Where the light passes (the three candidates).
    public enum Placement: String, CaseIterable, Identifiable, Sendable {
        /// (a) The rail's title, when the window opens on Settings.
        case railTitle
        /// (b) The chosen rail row, when the user switches panes.
        case selectedRow
        /// (c) The pane's title, when a pane opens.
        case paneTitle

        public var id: String { rawValue }

        /// The prototype menu's words for it (DESIGN §9.5).
        public var prototypeTitle: String { Copy.Companion.settingsLight(self) }
    }

    /// The one a Release build draws, and a Debug build until another is
    /// picked: (b), the light crossing the row the user just chose — the rail's
    /// own light bar sending it on, at the moment the user acted, on the glass
    /// rather than over words (decision 354).
    public static let standard: Placement = .selectedRow

    /// The placement to draw: the prototype menu's choice in a Debug build,
    /// the default in any other — whatever was chosen.
    public static func placement(choice: Placement?, prototype: Bool) -> Placement {
        guard prototype, let choice else { return standard }
        return choice
    }

    /// What one pass lights.
    public enum Target: Hashable, Sendable {
        case railTitle
        case row(SettingsPane)
        case paneTitle(SettingsPane)
    }

    /// One pass. Its id is new with every pass, so the same place lit twice
    /// runs twice.
    public struct Pass: Equatable, Sendable {
        public let id: Int
        public let target: Target

        public init(id: Int, target: Target) {
            self.id = id
            self.target = target
        }
    }

    /// What just happened in the window.
    public enum Moment: Equatable, Sendable {
        /// The window opened, on this route.
        case windowOpened(on: CompanionRoute)
        /// The window, open, moved between routes.
        case routeChanged(from: CompanionRoute, to: CompanionRoute)
    }

    /// What `placement` lights at `moment`, or nil: nothing. Only a Settings
    /// pane is ever lit — onboarding has no rail and no pane title.
    public static func target(_ placement: Placement, at moment: Moment) -> Target? {
        switch (placement, moment) {
        case (.railTitle, .windowOpened(on: .settings)):
            return .railTitle
        case let (.selectedRow, .routeChanged(from: .settings(old), to: .settings(new))) where old != new:
            return .row(new)
        case let (.paneTitle, .windowOpened(on: .settings(pane))):
            return .paneTitle(pane)
        case let (.paneTitle, .routeChanged(from: old, to: .settings(pane))) where old != .settings(pane):
            return .paneTitle(pane)
        default:
            return nil
        }
    }

    /// How far through its one pass the light is, `elapsed` seconds after
    /// the moment: 0…1, eased in and out (Approve's smoothstep), or nil while
    /// no light is on screen — before the delay, and for good once it has
    /// passed. Never again: there is no period.
    public static func phase(elapsed: TimeInterval) -> Double? {
        let motion = Tokens.Motion.SettingsLight.self
        let since = elapsed - motion.delay
        guard since >= 0, since < motion.sweep else { return nil }
        let progress = since / motion.sweep
        return progress * progress * (3 - 2 * progress)
    }

    /// How long a pass lasts from its moment: the delay and the one sweep.
    /// After this the clock is gone.
    public static var length: TimeInterval {
        Tokens.Motion.SettingsLight.delay + Tokens.Motion.SettingsLight.sweep
    }

    /// Whether the light moves at all: never under Reduce Motion — the place
    /// is drawn as it always is — and not while the window is off screen.
    public static func isMoving(reduceMotion: Bool, onScreen: Bool) -> Bool {
        !reduceMotion && onScreen
    }
}
