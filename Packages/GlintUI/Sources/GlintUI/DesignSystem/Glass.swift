//  Glass.swift — M10a's glass, its clearness steps and its motion, as values
//  (PLAN §4.9, the M10a bullets; DESIGN decisions 300–309; the approved motion
//  study `docs/handoff/design/glint-motion-study.html`; the glass probe,
//  `GlintUIDemo --glass-probe` on branch `glass-probe`, v3).
//
//  Two things live here because every lane draws from them and none may
//  invent its own:
//
//    · **The glass per clearness step, by the owner's eye** (2026-11-23, after
//      running the probe three times). Every step is the blurred `.regular`
//      glass — never the unblurred `.clear`, which let the text behind the
//      bar read through — under **one even black tint over the whole glass**:
//      28 % Clear, 48 % Balanced, 68 % Frosted. **Nothing is drawn behind
//      text or icons** — no darkening patch, no scrim, no glow, no shadow: the
//      feathered darkening that held white text at 4.5:1 over a white page
//      read to him as a shadow, and raising the even tint to that floor (54 %;
//      56 / 64 / 72 % tried) made the card "way too dark". So over a pure
//      white page white text does not hold 4.5:1 at Clear or Balanced: the
//      contrast each step reaches is *stated* here and tested as stated, not
//      required. His check over real white pages decides whether a light
//      glass with dark text in light mode is needed — asked, never assumed
//      (OWNER-CHECKS 639). Reduce Transparency and Increase Contrast draw the
//      solid surface instead, where both inks are required at 4.5:1.
//    · **The Spotlight timings** (measured from his 2026-11-12 recording) and
//      the loops: the edge light, the Approve shimmer and the working line.
//      **Reduce Motion stops every loop** (D4): the shimmer is a still sheen,
//      the edge light a still faint line — each a value here with a test,
//      never a branch in a view. No glow anywhere.
//
//  Strictly monochrome: black over the glass, the inks white and #C7C7C7.

import AppKit
import Foundation
import GlintCore

/// An sRGB colour with alpha, as the arithmetic below needs it — `Color`
/// cannot be composited by a test.
public struct GlassRGBA: Sendable, Equatable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static func grey(_ level: Double, alpha: Double = 1) -> GlassRGBA {
        GlassRGBA(red: level, green: level, blue: level, alpha: alpha)
    }

    public static func hex(_ rgb: UInt32, alpha: Double = 1) -> GlassRGBA {
        GlassRGBA(red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255, alpha: alpha)
    }

    /// `self` drawn over an opaque `below`, in sRGB — how AppKit and
    /// SwiftUI composite by default. The result is opaque.
    public func over(_ below: GlassRGBA) -> GlassRGBA {
        GlassRGBA(red: red * alpha + below.red * (1 - alpha),
                  green: green * alpha + below.green * (1 - alpha),
                  blue: blue * alpha + below.blue * (1 - alpha))
    }

    /// WCAG 2's relative luminance of an opaque colour.
    public var relativeLuminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.040_45 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG 2's contrast ratio between two opaque colours.
    public static func contrast(_ one: GlassRGBA, _ other: GlassRGBA) -> Double {
        let (a, b) = (one.relativeLuminance, other.relativeLuminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// The glass per clearness step: what is laid over the whole of it, the
/// inks drawn on it, and the contrast those reach. The name is the seam's
/// first (a darkening behind text), kept so the lanes building on it keep
/// compiling; since the owner's 2026-11-23 calls nothing is drawn behind
/// text, and this is the even tint.
public enum GlassDarkening {
    /// The tint laid evenly over the whole glass, bar and beads alike: black
    /// (the probe's frost).
    public static let tint = GlassRGBA.hex(0x000000)

    /// How much of `tint` lies over the glass at each step — **28, 48 and 68
    /// %**, the owner's by eye (2026-11-23; the probe's v2 and v3 tints).
    public static func glassOpacity(_ clearness: GlassClearness) -> Double {
        switch clearness {
        case .clear: 0.28
        case .balanced: 0.48
        case .frosted: 0.68
        }
    }

    /// The glass every step draws: the blurred `.regular`, never the
    /// unblurred `.clear` (2026-11-23). On macOS 26 that is `glassEffect
    /// (.regular)`; macOS 14–15 keep the blurred material.
    public static func variant(_ clearness: GlassClearness) -> GlassVariant { .regular }

    /// Body text and every icon on the glass: pure white (the probe's).
    public static let primaryInk = GlassRGBA.grey(1)
    /// Quiet text on the glass — the placeholder, a list's first line, a
    /// card's secondary lines: **#C7C7C7** (the probe's).
    public static let secondaryInk = GlassRGBA.hex(0xC7C7C7)

    /// The backdrops each step's contrast is stated over: a white page, a mid
    /// grey, black. Blur averages what is behind the glass, so a flat backdrop
    /// is its worst case. The glass's own effect is not counted (it cannot be
    /// measured off screen), so a figure holds even if the glass passed the
    /// page through untouched.
    public static let worstBackdrops: [GlassRGBA] = [.hex(0xFFFFFF), .hex(0x777777), .hex(0x000000)]

    /// The floor (DESIGN §10, WCAG AA for body text) — **required on the
    /// solid surface only** (Reduce Transparency, Increase Contrast). On the
    /// glass it is stated, not required (the owner's 2026-11-23 call).
    public static let minimumContrast: Double = 4.5

    /// What text sits on: the backdrop with the step's tint over it, evenly.
    /// No darkening of its own: nothing is drawn behind text or icons.
    public static func surface(over backdrop: GlassRGBA, clearness: GlassClearness) -> GlassRGBA {
        GlassRGBA(red: tint.red, green: tint.green, blue: tint.blue, alpha: glassOpacity(clearness)).over(backdrop)
    }

    /// The contrast `ink` reaches over `backdrop` through `clearness`'s glass.
    public static func contrast(_ ink: GlassRGBA, over backdrop: GlassRGBA, clearness: GlassClearness) -> Double {
        let surface = surface(over: backdrop, clearness: clearness)
        return GlassRGBA.contrast(ink.over(surface), surface)
    }

    /// The worst contrast either ink reaches over any worst backdrop: what a
    /// step is stated to reach (DESIGN decision 307's table).
    public static func worstContrast(_ clearness: GlassClearness) -> Double {
        var worst = Double.infinity
        for backdrop in worstBackdrops {
            for ink in [primaryInk, secondaryInk] {
                worst = min(worst, contrast(ink, over: backdrop, clearness: clearness))
            }
        }
        return worst
    }
}

/// The glass a clearness step draws (`GlassDarkening.variant`). One case:
/// the unblurred `.clear` is never drawn (the owner, 2026-11-23). Not
/// `Glass`, which would shadow the macOS 26 SDK's type
/// (`noGlintUITypeTakesASystemGlassName`).
public enum GlassVariant: Sendable, Equatable {
    /// The blurred glass: `Glass.regular` on macOS 26, the blurred material
    /// before.
    case regular
}

/// The edge light's look (the probe's): one thin line, no blur and no glow,
/// kept faint — the sweep peaks at `sweepPeak`, the working light holds
/// `streamOpacity`, and Reduce Motion's still line sits at `stillOpacity`.
public enum EdgeLight {
    public static let width: CGFloat = 1
    public static let sweepPeak: Double = 0.35
    public static let streamOpacity: Double = 0.30
    public static let stillOpacity: Double = 0.22
}

// MARK: - Motion (M10a)

public extension Tokens.Motion {
    /// The Spotlight timings, from the owner's recording of Spotlight on
    /// macOS 26, frame by frame (PLAN §4.9's M10a bullet; the study's notes).
    enum Spotlight {
        /// Open: the bar fades in while settling from `openStartScale` to 1.
        public static let openDuration: TimeInterval = 0.130
        public static let openStartScale: CGFloat = 1.05
        /// The mouse moves: the bar's end pulls back and the two icons pinch
        /// off as beads and sharpen from a blur.
        public static let iconsOutDuration: TimeInterval = 0.500
        /// The first letter: the beads flow back into the bar.
        public static let firstLetterDuration: TimeInterval = 0.350
        /// ⏎: the bar grows down into the conversation, carrying the field
        /// with its bottom edge (Spotlight's own grow is 170 ms; Glint's card
        /// carries the field).
        public static let growDuration: TimeInterval = 0.240
        /// Close: a fade with a blur on the content only, no movement.
        public static let closeDuration: TimeInterval = 0.090

        /// The light along the edge as the bar opens: once, this long —
        /// brief and faint (the owner, 2026-11-23; the probe's 0.5 s, where
        /// the study had 0.76 s).
        public static let edgeSweepDuration: TimeInterval = 0.500
        /// The light along the edge while Claude works: one turn this long,
        /// looping.
        public static let edgeLightPeriod: TimeInterval = 2.2
        /// Approve's word: a sweep this long, every `approveShimmerPeriod`,
        /// starting `approveShimmerDelay` after the card is drawn.
        public static let approveShimmerPeriod: TimeInterval = 3.6
        public static let approveShimmerSweepFraction: Double = 0.38
        public static let approveShimmerDelay: TimeInterval = 0.35
        /// The working line's light: one pass this long, looping.
        public static let workingLinePeriod: TimeInterval = 1.9

        /// Each duration Reduce Motion leaves: the open and the close become
        /// cross-fades at most 120 ms long and the scale goes
        /// (`openScale(reduceMotion:)`); the movements — the icons, the
        /// first letter, the grow — are set on the same frame.
        public static func duration(_ base: TimeInterval, reduceMotion: Bool, isMovement: Bool) -> TimeInterval {
            guard reduceMotion else { return base }
            return isMovement ? 0 : min(base, Tokens.Motion.quickDuration)
        }

        /// The open's starting scale: 1 under Reduce Motion.
        public static func openScale(reduceMotion: Bool) -> CGFloat {
            reduceMotion ? 1 : openStartScale
        }
    }

    /// The three loops M10a draws, and what each is under Reduce Motion —
    /// **stopped, every one** (the owner's D4, 2026-11-18): the edge light a
    /// faint still line, Approve's word a still sheen, the working line plain
    /// text — no glow (2026-11-23). Each also pauses while its window is hidden
    /// (`Tools/idle-sample.sh` measures it).
    enum Loop: CaseIterable, Sendable {
        /// The light along the edge while Claude works.
        case edgeLight
        /// The light across Approve's word.
        case approveShimmer
        /// The working line's light.
        case workingLine

        /// One period of the loop as drawn, or nil: no loop at all.
        public func period(reduceMotion: Bool) -> TimeInterval? {
            guard !reduceMotion else { return nil }
            switch self {
            case .edgeLight: return Spotlight.edgeLightPeriod
            case .approveShimmer: return Spotlight.approveShimmerPeriod
            case .workingLine: return Spotlight.workingLinePeriod
            }
        }

        /// What is drawn in its place under Reduce Motion: the light where it
        /// would rest, still.
        public var stillSubstitute: StillSubstitute {
            switch self {
            case .edgeLight: .stillLine
            case .approveShimmer: .sheen
            case .workingLine: .plainText
            }
        }

        public enum StillSubstitute: Sendable, Equatable {
            /// The edge light as a faint line that does not move
            /// (`EdgeLight.stillOpacity`) — no glow anywhere (2026-11-23).
            case stillLine
            /// Approve's word with a still sheen across it.
            case sheen
            /// The working line as plain text.
            case plainText
        }
    }
}

// MARK: - The selected text (M10a)

/// **One selected-text colour on every text view Glint draws** (DESIGN
/// decision 304): the prompt field, the answer, the act card's fields. A grey
/// wash (`Tokens.Palette.nsTextSelection`), never the system accent — the
/// popover is strictly monochrome — and the text keeps its own colour.
/// Each text view calls this once, where it is made.
public enum TextSelectionStyle {
    public static var attributes: [NSAttributedString.Key: Any] {
        [.backgroundColor: Tokens.Palette.nsTextSelection]
    }

    @MainActor
    public static func apply(to textView: NSTextView) {
        textView.selectedTextAttributes = attributes
    }
}
