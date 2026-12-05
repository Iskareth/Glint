//  Tokens+Companion.swift — the companion window's M10a tokens: the settings
//  light (DESIGN decision 354) and the engine glyphs (decision 355).
//
//  A file of their own, beside `Tokens.swift` and `Glass.swift`, which the
//  popover's lane owns. Every timing here is the redesign's own, named, so
//  the settings light is the light the popover already draws, once.

import SwiftUI

public extension Tokens.Motion {
    /// The settings light: one pass, never a loop (`CompanionGlint`).
    enum SettingsLight {
        /// From the moment to the light: Approve's delay, so the pane's own
        /// change has settled before anything passes over it.
        public static let delay: TimeInterval = Spotlight.approveShimmerDelay
        /// The one sweep: Approve's, once — its period × its sweep's share.
        public static let sweep: TimeInterval = Spotlight.approveShimmerPeriod * Spotlight.approveShimmerSweepFraction
    }
}

public extension Tokens.Obsidian {
    /// What the settings light is made of (decision 354). The band is the
    /// thinking shimmer's (`SparkGlyph.sweepStops`): clear, the light, clear.
    enum SettingsLight {
        /// Over words drawn well below full white — the rail's `SETTINGS`
        /// (.66): the light itself, white, through the glyphs only.
        public static let sheen = ObsidianRGBA.white(1)
        /// Over glass — the chosen row, on top of its own white 6 %, and the
        /// line of a pane's title, whose words are white already: white at
        /// this peak, inside the place's shape. The light bar's glow is
        /// white 55 %; this is under a fifth of it.
        public static let wash = ObsidianRGBA.white(0.10)
    }

    /// The engine glyphs (decision 355): the size each place draws them at.
    enum EngineGlyph {
        /// Beside the title on Choose your AI's tiles.
        public static let tileSize: CGFloat = 18
        /// Beside the title on Settings › AI's cards.
        public static let cardSize: CGFloat = 16
        /// Between the glyph and the name.
        public static let gap: CGFloat = 8
    }
}
