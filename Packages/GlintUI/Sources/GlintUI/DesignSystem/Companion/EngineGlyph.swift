//  EngineGlyph.swift — a small monochrome glyph Glint draws itself beside an
//  engine's name in the companion window (the owner, 2026-11-24; PLAN §3.7,
//  §10; DESIGN decision 355).
//
//  **Never a provider's logo, nor anything like one.** Anthropic's terms make
//  any use of its marks a matter of written permission and forbid
//  recolouring them, OpenAI's ask permission for theirs (the research,
//  `docs/handoff/research/2026-11-23-dictation-logos-dock/5-provider-logos.md`).
//  So no starburst or asterisk, no radial burst, no "A", no blossom or knot,
//  no slashed X — and no recoloured or simplified version of any of them.
//  The engine's name stays beside the glyph in text, as before; the glyph is
//  hidden from VoiceOver, which reads the name.
//
//  Three candidate sets, each a motif of Glint's own that reads as "this
//  engine" and goes on to the next engine (Grok) without a new idea:
//
//    · `orbits` — the ring of Glint's G, an orbit seen tipped back on the "/"
//      axis, with one bead riding it for each engine in the order Glint took
//      them on: one for Claude Code, two for Codex, three for the next;
//    · `monograms` — a two-letter symbol on a tile, as an element on a
//      periodic table: `Cc`, `Cx`, `Gk`;
//    · `crystals` — the Solitaire crystal, Glint's mark until M10a, once for
//      each engine, side by side across the "/" axis.
//
//  `EngineGlyphSet.standard` is drawn; the others live in the demo's contact
//  sheet only (`GlintUIDemo --render-engine-glyphs`), for the owner's pick
//  (OWNER-CHECKS 655).

import GlintCore
import SwiftUI

/// The three candidate sets.
public enum EngineGlyphSet: String, CaseIterable, Identifiable, Sendable {
    case orbits
    case monograms
    case crystals

    public var id: String { rawValue }

    /// The set the companion window draws: the monograms, the one whose
    /// glyph says which engine it is at 16 pt without being learnt
    /// (decision 355; the owner picks from the sheet, OWNER-CHECKS 655).
    public static let standard: EngineGlyphSet = .monograms
}

/// One engine's glyph in a set: the motif and its one parameter.
public enum EngineGlyphMotif: Equatable, Sendable {
    /// The ring, with this many beads on it.
    case orbit(beads: Int)
    /// The tile, with this symbol on it.
    case monogram(String)
    /// The Solitaire crystal, this many times along the "/" axis.
    case crystals(Int)
}

public enum EngineGlyphs {
    /// Each engine's place in the order Glint took them on: Claude Code
    /// first (M3), Codex second (M4). The next engine is third.
    public static func ordinal(_ engine: EngineID) -> Int {
        switch engine {
        case .claude: 1
        case .chatgpt: 2
        }
    }

    /// The two-letter symbol: the CLI's name, as an element's.
    public static func monogram(_ engine: EngineID) -> String {
        switch engine {
        case .claude: "Cc"
        case .chatgpt: "Cx"
        }
    }

    /// `engine`'s glyph in `set`.
    public static func motif(for engine: EngineID, in set: EngineGlyphSet) -> EngineGlyphMotif {
        motif(ordinal: ordinal(engine), monogram: monogram(engine), in: set)
    }

    /// The glyph for an engine at `ordinal` — the sheet draws the next one,
    /// which has no `EngineID` yet.
    public static func motif(ordinal: Int, monogram: String, in set: EngineGlyphSet) -> EngineGlyphMotif {
        switch set {
        case .orbits: .orbit(beads: ordinal)
        case .monograms: .monogram(monogram)
        case .crystals: .crystals(ordinal)
        }
    }
}

/// The set an engine's glyph is drawn from: `EngineGlyphSet.standard`, always,
/// in the app. Only the demo's contact sheet sets another, to draw the
/// candidates in their real places.
public struct EngineGlyphSetKey: EnvironmentKey {
    public static let defaultValue: EngineGlyphSet = .standard
}

public extension EnvironmentValues {
    var engineGlyphSet: EngineGlyphSet {
        get { self[EngineGlyphSetKey.self] }
        set { self[EngineGlyphSetKey.self] = newValue }
    }
}

/// An engine's glyph, drawn: `size` square, in `ink`, hidden from VoiceOver
/// (the name beside it is what is read).
public struct EngineGlyph: View {
    private enum Source: Equatable {
        case engine(EngineID)
        case motif(EngineGlyphMotif)
    }

    private let source: Source
    private let size: CGFloat
    private let ink: Color
    @Environment(\.engineGlyphSet) private var set

    /// `engine`'s glyph, from the set in force (`engineGlyphSet`).
    public init(_ engine: EngineID, size: CGFloat, ink: Color) {
        source = .engine(engine)
        self.size = size
        self.ink = ink
    }

    /// A glyph by its motif — the contact sheet's next engine.
    public init(motif: EngineGlyphMotif, size: CGFloat, ink: Color) {
        source = .motif(motif)
        self.size = size
        self.ink = ink
    }

    private var motif: EngineGlyphMotif {
        switch source {
        case let .engine(engine): EngineGlyphs.motif(for: engine, in: set)
        case let .motif(motif): motif
        }
    }

    public var body: some View {
        Group {
            switch motif {
            case let .orbit(beads):
                OrbitGlyph(beads: beads).fill(ink)
            case let .monogram(symbol):
                ZStack {
                    RoundedRectangle(cornerRadius: size * MonogramGlyph.cornerFraction, style: .continuous)
                        .strokeBorder(ink, lineWidth: size * MonogramGlyph.strokeFraction)
                    Text(verbatim: symbol)
                        .font(.system(size: size * MonogramGlyph.typeFraction, weight: .semibold, design: .rounded))
                        .tracking(-size * 0.01)
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .fixedSize()
                }
            case let .crystals(count):
                CrystalGlyph(count: count).fill(ink)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - The orbits

/// Glint's ring as the G draws it — an orbit seen tipped back, its long axis
/// on the "/" axis, the mark's own — with `beads` beads riding it. The first
/// sits at the top trailing end of the long axis, where the mark's star
/// stands; the others share the orbit evenly from there, so two lie at both
/// ends of the "/" axis.
struct OrbitGlyph: Shape {
    let beads: Int

    /// The orbit's half-axes and stroke, in widths of the square.
    static let longRadius: CGFloat = 0.40
    static let shortRadius: CGFloat = 0.25
    static let strokeFraction: CGFloat = 0.08
    static let beadFraction: CGFloat = 0.125
    /// The long axis's angle: the "/" axis, up and to the trailing side (y
    /// grows down).
    static let tilt: Double = -.pi / 4

    /// The beads' centres in a square of side `side` from the origin.
    static func beadCentres(count: Int, side: CGFloat) -> [CGPoint] {
        guard count > 0 else { return [] }
        return (0 ..< count).map { index in
            point(at: Double(index) * 2 * .pi / Double(count), side: side)
        }
    }

    /// The point of the orbit at parameter `t` (0 is the top trailing end).
    static func point(at t: Double, side: CGFloat) -> CGPoint {
        let x = Double(longRadius * side) * cos(t)
        let y = Double(shortRadius * side) * sin(t)
        return CGPoint(x: Double(side) / 2 + x * cos(tilt) - y * sin(tilt),
                       y: Double(side) / 2 + x * sin(tilt) + y * cos(tilt))
    }

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        var orbit = Path()
        let steps = 96
        for step in 0 ... steps {
            let point = Self.point(at: Double(step) / Double(steps) * 2 * .pi, side: side)
            if step == 0 { orbit.move(to: point) } else { orbit.addLine(to: point) }
        }
        orbit.closeSubpath()
        let ring = orbit.strokedPath(StrokeStyle(lineWidth: side * Self.strokeFraction, lineJoin: .round))
        var dots = Path()
        let bead = side * Self.beadFraction
        for centre in Self.beadCentres(count: beads, side: side) {
            dots.addEllipse(in: CGRect(x: centre.x - bead, y: centre.y - bead, width: 2 * bead, height: 2 * bead))
        }
        return ring.union(dots).applying(CGAffineTransform(translationX: origin.x, y: origin.y))
    }
}

// MARK: - The monograms

/// The tile: the spark's plate (decision 344) drawn as an outline — Glint's
/// mark sits on the plate, an engine's symbol on this — with the symbol in
/// the system's rounded face.
enum MonogramGlyph {
    static let cornerFraction: CGFloat = 0.28
    static let strokeFraction: CGFloat = 0.07
    static let typeFraction: CGFloat = 0.46
}

// MARK: - The crystals

/// The Solitaire crystal (decision 128) — a lozenge on the "/" axis, its long
/// tips up and to the trailing side and down and to the leading — once for
/// each engine in the order Glint took them on, side by side across the axis:
/// one crystal, two, three.
struct CrystalGlyph: Shape {
    let count: Int

    /// A crystal's half-length along the axis, in widths.
    static let halfLength: CGFloat = 0.40
    /// Its half-width across the axis, alone and in a row.
    static let halfWidth: CGFloat = 0.15
    static let rowHalfWidth: CGFloat = 0.10
    /// Centre to centre across the axis, in a row.
    static let spacing: CGFloat = 0.25

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        let n = max(1, count)
        // Along "/" (up and trailing) and across it.
        let along = CGVector(dx: 1 / 2.squareRoot(), dy: -1 / 2.squareRoot())
        let across = CGVector(dx: 1 / 2.squareRoot(), dy: 1 / 2.squareRoot())
        let half = Self.halfLength * side
        let width = (n == 1 ? Self.halfWidth : Self.rowHalfWidth) * side
        var crystals = Path()
        for index in 0 ..< n {
            let offset = (CGFloat(index) - CGFloat(n - 1) / 2) * Self.spacing * side
            let mid = CGPoint(x: centre.x + across.dx * offset, y: centre.y + across.dy * offset)
            crystals.addLines([
                CGPoint(x: mid.x + along.dx * half, y: mid.y + along.dy * half),
                CGPoint(x: mid.x + across.dx * width, y: mid.y + across.dy * width),
                CGPoint(x: mid.x - along.dx * half, y: mid.y - along.dy * half),
                CGPoint(x: mid.x - across.dx * width, y: mid.y - across.dy * width),
            ])
            crystals.closeSubpath()
        }
        return crystals
    }
}
