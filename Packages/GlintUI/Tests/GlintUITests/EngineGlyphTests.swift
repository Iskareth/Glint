//  EngineGlyphTests.swift — Glint's own glyph beside an engine's name
//  (DESIGN decision 355).
//
//  What can be held by a test is held here: every set tells the engines
//  apart and goes on to the next one, the default is the decision's, each
//  glyph draws at the sizes the window uses, in one ink, and VoiceOver hears
//  the name, never the glyph. Whether a glyph looks like anyone's logo is the
//  owner's eye on the contact sheet (OWNER-CHECKS 655).

import AppKit
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

@Test func theDefaultSetIsTheDecisions() {
    #expect(EngineGlyphSet.standard == .monograms)
    #expect(EngineGlyphSet.allCases == [.orbits, .monograms, .crystals])
}

/// In every set the engines' glyphs differ, and the next engine's differs
/// from both.
@Test func everySetTellsTheEnginesApart() {
    for set in EngineGlyphSet.allCases {
        let glyphs = EngineID.allCases.map { EngineGlyphs.motif(for: $0, in: set) }
        let next = EngineGlyphs.motif(ordinal: 3, monogram: "Gk", in: set)
        let named: [String] = (glyphs + [next]).map { String(describing: $0) }
        let distinct = Set(named).count
        #expect(distinct == named.count, "\(set) draws two engines alike: \(named)")
    }
    #expect(EngineGlyphs.motif(for: .claude, in: .orbits) == .orbit(beads: 1))
    #expect(EngineGlyphs.motif(for: .chatgpt, in: .orbits) == .orbit(beads: 2))
    #expect(EngineGlyphs.motif(for: .claude, in: .monograms) == .monogram("Cc"))
    #expect(EngineGlyphs.motif(for: .chatgpt, in: .monograms) == .monogram("Cx"))
    #expect(EngineGlyphs.motif(for: .claude, in: .crystals) == .crystals(1))
    #expect(EngineGlyphs.motif(for: .chatgpt, in: .crystals) == .crystals(2))
}

/// The orbit's beads ride the orbit, the first at its top trailing end — the
/// mark's star's corner — and two at both ends of the "/" axis.
@Test func theBeadsRideTheOrbit() {
    let side: CGFloat = 100
    let one = OrbitGlyph.beadCentres(count: 1, side: side)
    #expect(one.count == 1 && one[0].x > side / 2 && one[0].y < side / 2, "the first bead is not top trailing")
    let two = OrbitGlyph.beadCentres(count: 2, side: side)
    let sumX: CGFloat = two[0].x + two[1].x - side
    let sumY: CGFloat = two[0].y + two[1].y - side
    #expect(abs(sumX) < 0.01 && abs(sumY) < 0.01, "two beads are not opposite")
    let offAxis: CGFloat = (two[0].x - side / 2) + (two[0].y - side / 2)
    #expect(abs(offAxis) < 0.01, "two beads are off the \"/\" axis")
    #expect(OrbitGlyph.beadCentres(count: 0, side: side).isEmpty)
}

/// Each glyph of each set draws at the tile's and the card's size, in its one
/// ink, on the Obsidian ground — and hides from VoiceOver.
@MainActor
@Test func everyGlyphDrawsAtTheSizesUsed() {
    let ink = ObsidianRGBA.white(Tokens.Obsidian.Ink.row).color
    for set in EngineGlyphSet.allCases {
        for ordinal in 1 ... 3 {
            let motif = EngineGlyphs.motif(ordinal: ordinal, monogram: ["Cc", "Cx", "Gk"][ordinal - 1], in: set)
            for size in [Tokens.Obsidian.EngineGlyph.tileSize, Tokens.Obsidian.EngineGlyph.cardSize] {
                let lit = AIPixels.lit(EngineGlyph(motif: motif, size: size, ink: ink), design: AIPixels.glass) ?? 0
                // At 2×, a glyph lights at least a tenth of its square.
                let floor = Int(size * size * 4 / 10)
                #expect(lit >= floor, "\(motif) at \(size) pt lights \(lit) pixels, under \(floor)")
            }
        }
    }
}

/// VoiceOver hears the tile as before — the name, what was found, whether it
/// is picked — with no word for the glyph.
@MainActor
@Test func theGlyphAddsNothingToWhatIsRead() {
    let state = AIState.chooseAI(selected: .claude,
                                 engines: [AIEngineFacts(engine: .claude, guide: nil, status: nil, installation: .found),
                                           AIEngineFacts(engine: .chatgpt, guide: nil, status: nil, installation: .found)],
                                 asked: [], now: Date())
    #expect(state.tiles.map(EngineTile.accessibilityLabel) == ["Claude Code CLI, Found, Selected", "Codex CLI, Found"])
}
