//  ObsidianTokens.swift — docs/DESIGN.md §13, the companion window's look.
//
//  The owner picked direction B, "Obsidian", on 2026-10-10 (M6a plan O1): an
//  always-dark window of smoked glass close to black, crisp white type,
//  uppercase readouts, a timeline of the steps, and no gradient in its chrome.
//  Every number here is transcribed from the two Obsidian mockups he picked
//  from, except the inks D40 raised where the mockup measured below 4.5:1 over
//  the bright end of the glass (`ObsidianContrastTests` pins every role), and
//  the few values the mockups do not draw, each marked where it is stated.
//
//  The popover's tokens (`Tokens.swift`) are untouched: the popover keeps
//  following the system's appearance (O2), and nothing in this file is drawn
//  in it.
//
//  Colours are `ObsidianRGBA` values rather than `Color`s so a test can read
//  the number it guards; a view asks for `.color`. Increase Contrast and Reduce
//  Transparency are not resolved here — `ObsidianSurface` picks the opaque
//  branch from a `DesignContext` (DESIGN §10).

import AppKit
import SwiftUI

/// One sRGB colour as four numbers — the companion's colour token type.
///
/// A `Color` cannot be compared with a number or composited by a test, and
/// every Obsidian contrast figure is a composite: white ink at an alpha, over a
/// tint at an alpha, over the glass. Keeping the four numbers is what lets
/// `ObsidianContrastTests` measure exactly what the views draw.
public struct ObsidianRGBA: Sendable, Equatable {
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

    /// White at an alpha — almost every Obsidian ink.
    public static func white(_ alpha: Double) -> ObsidianRGBA {
        ObsidianRGBA(red: 1, green: 1, blue: 1, alpha: alpha)
    }

    /// Black at an alpha — the rail's and the picker's darkening.
    public static func black(_ alpha: Double) -> ObsidianRGBA {
        ObsidianRGBA(red: 0, green: 0, blue: 0, alpha: alpha)
    }

    /// A `0xRRGGBB` literal at an alpha.
    public static func hex(_ rgb: UInt32, alpha: Double = 1) -> ObsidianRGBA {
        ObsidianRGBA(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// The same colour at another alpha.
    public func with(alpha: Double) -> ObsidianRGBA {
        ObsidianRGBA(red: red, green: green, blue: blue, alpha: alpha)
    }

    public var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    public var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

public extension Tokens {
    /// The companion window (DESIGN §13). One namespace per row of §13's
    /// token table, in the table's order.
    enum Obsidian {
        // MARK: Window

        /// A fixed titled window, always dark (D3). The mockups' 760×500 until
        /// the owner's first run found it cramped (2026-11-05, decision 242).
        /// It has to fit a 1280×800 screen with the menu bar and a Dock:
        /// `ObsidianTokenTests` holds that.
        public enum Window {
            public static let size = CGSize(width: 860, height: 620)
            /// The system's titled-window corner on macOS 14 and 15. The window
            /// server draws the corner itself; this is the radius the inset
            /// hairline follows so it lies on it. **INFERRED** from the
            /// standard titled window, judged on screen (DESIGN §13).
            public static let cornerRadius: CGFloat = 10
            /// A 1 px highlight along the top edge.
            public static let topHighlight = ObsidianRGBA.white(0.16)
            /// The inset hairline around the whole window.
            public static let hairline = ObsidianRGBA.white(0.10)
            /// Not movable by its background: dragging there could steal a
            /// drag from a slider or a segmented control (D3). The transparent
            /// titlebar still drags.
            public static let isMovableByWindowBackground = false
        }

        // MARK: Base

        /// The glass every layer sits on: `.hudWindow` behind the window,
        /// always active, under a smoke of the badge field's core.
        public enum Base {
            public static let material: NSVisualEffectView.Material = .hudWindow
            public static let blending: NSVisualEffectView.BlendingMode = .behindWindow
            public static let state: NSVisualEffectView.State = .active
            /// `#0B0B10` at 62 %.
            public static let smoke = ObsidianRGBA.hex(0x0B0B10, alpha: 0.62)
        }

        // MARK: Rail

        /// Settings' sidebar.
        public enum Rail {
            public static let width: CGFloat = 208
            public static let fill = ObsidianRGBA.black(0.20)
            /// The trailing hairline.
            public static let hairline = ObsidianRGBA.white(0.10)
            /// The `SETTINGS` label's origin, from the window's top-leading
            /// corner.
            public static let titleOrigin = CGPoint(x: 24, y: 48)
            public static let titleSize: CGFloat = 10
            public static let titleLineHeight: CGFloat = 12
            public static let titleTracking: CGFloat = 0.8
            /// Rows start here, from the window's top.
            public static let rowsTop: CGFloat = 68
            /// Rows span x 12–196.
            public static let rowInset: CGFloat = 12
            public static let rowHeight: CGFloat = 30
            public static let rowGap: CGFloat = 2
            public static let rowRadius: CGFloat = 6
            public static let rowPadding: CGFloat = 12
            public static let glyphSize: CGFloat = 14
            public static let glyphGap: CGFloat = 10
            public static let labelSize: CGFloat = 13
            /// The selected row: white 6 %, plus a fade from white 8 % to 0 by
            /// 85 % of its width.
            public static let selectedFill = ObsidianRGBA.white(0.06)
            public static let selectedFade = ObsidianRGBA.white(0.08)
            public static let selectedFadeEnd: CGFloat = 0.85
            /// The selected row's light bar: 2×16 at its leading edge, 7 pt
            /// down, with a glow.
            public static let lightBarSize = CGSize(width: 2, height: 16)
            public static let lightBarTop: CGFloat = 7
            public static let lightBar = ObsidianRGBA.white(0.92)
            public static let lightBarGlow = ObsidianRGBA.white(0.55)
            public static let lightBarGlowRadius: CGFloat = 8
            /// The separator before Advanced.
            public static let separator = ObsidianRGBA.white(0.08)
            public static let separatorMargin: CGFloat = 8
            public static let separatorInset: CGFloat = 12
            /// The footer readout's origin: x 24, 18 pt above the bottom.
            public static let footerLeading: CGFloat = 24
            public static let footerBottom: CGFloat = 18
        }

        // MARK: Content

        /// Settings' content column, beside the rail.
        public enum Content {
            public static let x: CGFloat = 232
            /// To 24 pt from the window's edge, the gutter a scroller stands in.
            public static let width: CGFloat = 604
            public static let titleSize: CGFloat = 22
            public static let titleLineHeight: CGFloat = 28
            public static let titleTracking: CGFloat = -0.2
            public static let titleTop: CGFloat = 36
            /// The scrolling body starts here, from the window's top.
            public static let bodyTop: CGFloat = 84
        }

        // MARK: Scroll column

        /// The column both shells scroll (`ObsidianScrollColumn`). Not in the
        /// mockup: its fade was fixed, and showed with nothing to scroll to.
        public enum ScrollColumn {
            /// The visible band's foot fades over this much while there is more
            /// below.
            public static let fadeLength: CGFloat = 36
            /// The least room a shell leaves beside the column for a scroller:
            /// a legacy one is 15 pt wide.
            public static let minimumGutter: CGFloat = 16
        }

        // MARK: Onboarding

        /// Onboarding's content column: no rail, centred. Its foot is the
        /// footer's, 28 pt above the timeline's bar.
        public enum Onboarding {
            public static let contentTop: CGFloat = 48
            public static let contentHeight: CGFloat = 500
            public static let contentWidth: CGFloat = 600
        }

        // MARK: Rhythm

        /// One set of gaps for every onboarding step (decision 243).
        public enum Rhythm {
            /// Between the blocks of a step: what it says, what to do, what else.
            public static let section: CGFloat = 28
            /// Between the things of one block.
            public static let group: CGFloat = 16
            /// Between a sentence and the quiet line that belongs to it.
            public static let line: CGFloat = 8
        }

        // MARK: Section

        public enum Section {
            public static let labelSize: CGFloat = 10
            public static let labelLineHeight: CGFloat = 12
            public static let labelTracking: CGFloat = 0.8
            /// The label sits 2 pt in from the panel's edge.
            public static let labelInset: CGFloat = 2
            /// The label to its panel.
            public static let labelToPanel: CGFloat = 8
            /// Between one section's panel and the next section's label.
            public static let spacing: CGFloat = Rhythm.section
        }

        // MARK: Panel

        public enum Panel {
            public static let radius: CGFloat = 10
            public static let fill = ObsidianRGBA.white(0.04)
            public static let border = ObsidianRGBA.white(0.10)
            /// The inner top rim.
            public static let rim = ObsidianRGBA.white(0.14)
            public static let rowMinHeight: CGFloat = 52
            public static let rowMinHeightWithDetail: CGFloat = 60
            public static let padding: CGFloat = 16
            /// **Not in the mockup**: a row whose text wraps keeps this much
            /// above and below it. A one-line row is held at its minimum
            /// height first.
            public static let verticalPadding: CGFloat = 10
            /// A row's title to its accessory.
            public static let accessoryGap: CGFloat = 16
            public static let separator = ObsidianRGBA.white(0.08)
            public static let separatorInset: CGFloat = 16
            public static let titleSize: CGFloat = 13
            public static let titleLineHeight: CGFloat = 17
            public static let detailSize: CGFloat = 11
            public static let detailLineHeight: CGFloat = 15
        }

        // MARK: Ink

        /// White at these alphas. Where a role is drawn decides which of them
        /// applies — `ObsidianSurface.ink(_:on:design:)` is the one reader.
        public enum Ink {
            public static let primary: Double = 0.95
            public static let row: Double = 0.92
            public static let strong: Double = 0.86
            /// Readouts, section labels and upcoming timeline labels on the
            /// base (D40: section labels .58 → .66, upcoming .62 → .66).
            public static let readout: Double = 0.66
            /// A detail line on a panel (D40: .62 → .70), and anything quiet
            /// drawn on a panel or a control — the `Record` label (D40: .66 →
            /// .70) and the unselected segments.
            public static let detailOnPanel: Double = 0.70
            /// A line under a panel, on the base (D40: .62 → .66).
            public static let lineUnderPanel: Double = 0.66
            public static let sidebar: Double = 0.70
            public static let disabled: Double = 0.30
            /// **Not in the mockup**: a whole control that cannot be used — a
            /// switch, a primary button — is drawn at this opacity.
            public static let disabledControl: Double = 0.40
            /// **Not in the mockup**: quiet ink drawn inside the Welcome bloom.
            /// The mockup keeps every .66 line outside it; this is what such a
            /// line would need there to clear 4.5:1 over the bloom's peak at
            /// the glass's bright end (`ObsidianContrastTests`).
            public static let quietOnHero: Double = 0.78
            /// The selected rail row, and the keycaps' glyphs.
            public static let selected: Double = 1.0
            /// A done step's label in the timeline.
            public static let timelineDone: Double = 0.80
            /// Glyphs: the warning line's.
            public static let glyph: Double = 0.80
            /// The picker's chevrons.
            public static let chevron: Double = 0.62
            /// Ink on the white controls: the primary button, the selected
            /// segment, the switch's knob when on.
            public static let onLight = ObsidianRGBA.hex(0x0B0B10)
        }

        // MARK: Controls

        public enum Switch {
            public static let size = CGSize(width: 36, height: 20)
            public static let radius: CGFloat = 10
            public static let knob: CGFloat = 16
            public static let onFill = ObsidianRGBA.white(0.90)
            public static let onGlow = ObsidianRGBA.white(0.12)
            public static let onGlowRadius: CGFloat = 10
            public static let onKnob = ObsidianRGBA.hex(0x0B0B10)
            public static let onKnobX: CGFloat = 18
            public static let offBorder = ObsidianRGBA.white(0.25)
            public static let offKnob = ObsidianRGBA.white(0.55)
            public static let offKnobX: CGFloat = 2
        }

        public enum Segmented {
            public static let trackHeight: CGFloat = 26
            public static let trackPadding: CGFloat = 2
            public static let trackRadius: CGFloat = 8
            public static let trackBorder = ObsidianRGBA.white(0.12)
            public static let segmentHeight: CGFloat = 22
            public static let segmentRadius: CGFloat = 6
            public static let segmentPadding: CGFloat = 10
            public static let segmentGap: CGFloat = 2
            public static let labelSize: CGFloat = 10
            public static let labelTracking: CGFloat = 0.6
            /// Unselected segments are the panel's quiet ink, `Ink.detailOnPanel`
            /// (.70), drawn through `ObsidianSurface.ink(.control, on: .panel, …)`.
            public static let selectedFill = ObsidianRGBA.white(0.90)
        }

        public enum Picker {
            public static let height: CGFloat = 28
            public static let radius: CGFloat = 7
            public static let fill = ObsidianRGBA.black(0.25)
            public static let border = ObsidianRGBA.white(0.12)
            public static let leadingPadding: CGFloat = 3
            public static let trailingPadding: CGFloat = 8
            public static let keycapGap: CGFloat = 4
            public static let labelGap: CGFloat = 6
            public static let chevronGap: CGFloat = 3
            /// The label is the strong ink (.86) and the chevrons the chevron
            /// ink (.62), drawn through `ObsidianSurface.ink(_:on: .control, …)`.
            public static let labelSize: CGFloat = 12
            public static let chevronSize: CGFloat = 9
        }

        public enum Keycap {
            public static let height: CGFloat = 22
            public static let minWidth: CGFloat = 22
            public static let padding: CGFloat = 5
            public static let radius: CGFloat = 5
            public static let fill = ObsidianRGBA.white(0.06)
            public static let border = ObsidianRGBA.white(0.14)
            public static let innerTop = ObsidianRGBA.white(0.10)
            public static let size: CGFloat = 12
            public static let ink = ObsidianRGBA.white(1)
        }

        public enum Record {
            public static let height: CGFloat = 28
            public static let radius: CGFloat = 7
            public static let padding: CGFloat = 10
            public static let border = ObsidianRGBA.white(0.26)
            public static let dash: [CGFloat] = [3, 2]
            public static let labelSize: CGFloat = 10
            public static let labelTracking: CGFloat = 0.8
            /// Inside a panel (D40: the mockup's .66 measured 4.45:1 there).
            public static let inkOnPanel: Double = 0.70
            public static let glyphSize: CGFloat = 10
            public static let glyphGap: CGFloat = 7
        }

        /// Not in the mockup: the spark's two timing sliders (D9).
        public enum Slider {
            public static let trackHeight: CGFloat = 4
            public static let trackRadius: CGFloat = 2
            public static let track = ObsidianRGBA.white(0.14)
            public static let fill = ObsidianRGBA.white(0.90)
            public static let knob: CGFloat = 16
            public static let knobFill = ObsidianRGBA.white(0.92)
            public static let knobRing = ObsidianRGBA.black(0.40)
            public static let knobRingWidth: CGFloat = 1
            /// The readout is the strong ink (.86) on its panel.
            public static let readoutSize: CGFloat = 12
            /// The readout's column, so `300 MS` and `1000 MS` do not move the
            /// track. Not in the mockup.
            public static let readoutWidth: CGFloat = 56
            public static let readoutGap: CGFloat = 12
        }

        public enum WarningLine {
            public static let size: CGFloat = 11
            public static let lineHeight: CGFloat = 15
            /// The sentence is the layer's detail ink — .66 under a panel, on
            /// the base (D40) — and the glyph the glyph ink (.80), both drawn
            /// through `ObsidianSurface.ink`.
            public static let glyphSize: CGFloat = 12
            public static let glyphGap: CGFloat = 7
            public static let linkSize: CGFloat = 11
            public static let linkInk: Double = 0.92
            public static let underline = ObsidianRGBA.white(0.30)
            /// The line to the panel above it.
            public static let topGap: CGFloat = 8
        }

        /// One corner for the two labelled buttons, primary and secondary:
        /// clearly not a capsule, not sharp either (owner, 2026-11-05).
        public enum ButtonShape {
            public static let radius: CGFloat = 8
        }

        public enum PrimaryButton {
            public static let size = CGSize(width: 168, height: 32)
            public static let radius = ButtonShape.radius
            /// The label's and the glyph's margin from the button's sides.
            public static let padding: CGFloat = 16
            /// A luminance-only vertical fill (D42): white 96 % to `#E4E4EA`
            /// at 92 %.
            public static let fillTop = ObsidianRGBA.white(0.96)
            public static let fillBottom = ObsidianRGBA.hex(0xE4E4EA, alpha: 0.92)
            public static let ink = ObsidianRGBA.hex(0x0B0B10)
            public static let labelSize: CGFloat = 13
            public static let innerTop = ObsidianRGBA.white(1)
            public static let outerRing = ObsidianRGBA.black(0.40)
            public static let glow = ObsidianRGBA.white(0.10)
            public static let glowRadius: CGFloat = 18
            public static let shadow = ObsidianRGBA.black(0.45)
            public static let shadowY: CGFloat = 6
            public static let shadowBlur: CGFloat = 16
            public static let returnGlyphOpacity: Double = 0.55
            public static let returnGlyphSize: CGFloat = 13
            public static let glyphGap: CGFloat = 8
        }

        /// Not in the mockup: the in-pane button that is not the primary
        /// action — keycap material at the picker's height.
        public enum SecondaryButton {
            public static let height: CGFloat = 28
            public static let radius = ButtonShape.radius
            public static let padding: CGFloat = 12
            public static let fill = ObsidianRGBA.white(0.06)
            public static let fillPressed = ObsidianRGBA.white(0.10)
            public static let border = ObsidianRGBA.white(0.14)
            public static let labelSize: CGFloat = 12
        }

        // MARK: Welcome

        /// A hero small enough to leave the screen to what Glint does (decision
        /// 244). The steps' body type lives here too, as Welcome set it first.
        public enum Welcome {
            public static let badgeSide: CGFloat = 64
            /// Two halo rings centred on the badge.
            public static let innerRingDiameter: CGFloat = 148
            public static let innerRing = ObsidianRGBA.white(0.06)
            public static let outerRingDiameter: CGFloat = 208
            public static let outerRing = ObsidianRGBA.white(0.03)
            /// A radial bloom, white 7 % at the badge's centre to 0 at its edge.
            public static let bloomDiameter: CGFloat = 260
            public static let bloom = ObsidianRGBA.white(0.07)
            /// Two ticks beside the badge, on the inner ring's radius.
            public static let sideTickSize = CGSize(width: 9, height: 1)
            public static let sideTick = ObsidianRGBA.white(0.20)
            /// The tick's gap from the badge's edge.
            public static let sideTickGap: CGFloat = 37.5
            public static let titleSize: CGFloat = 30
            public static let titleLineHeight: CGFloat = 36
            public static let titleTracking: CGFloat = -0.5
            /// The badge to the title.
            public static let titleGap: CGFloat = 20
            /// The one line under the title.
            public static let lineSize: CGFloat = 15
            public static let lineLineHeight: CGFloat = 21
            public static let lineGap: CGFloat = 8
            /// The line to the three points.
            public static let pointsGap: CGFloat = 32
            /// Between two points, wide enough for the chevron that orders them.
            public static let pointGap: CGFloat = 28
            public static let pointChevronSize: CGFloat = 11
            public static let pointGlyphSize: CGFloat = 22
            /// The glyph's box, so every point's title sits on one line.
            public static let pointGlyphHeight: CGFloat = 26
            public static let pointTitleSize: CGFloat = 14
            public static let pointTitleLineHeight: CGFloat = 18
            public static let pointTitleGap: CGFloat = 14
            public static let pointDetailSize: CGFloat = 12
            public static let pointDetailLineHeight: CGFloat = 16
            public static let pointDetailGap: CGFloat = 3
            /// The points to the disclosure.
            public static let privacyGap: CGFloat = 24
            public static let privacySize: CGFloat = 12
            public static let privacyLineHeight: CGFloat = 17
            /// A step's body: 13/19.
            public static let bodySize: CGFloat = 13
            public static let bodyLineHeight: CGFloat = 19
        }

        /// A status readout — an engine's state, Done's summary.
        /// Monospaced figures and uppercase (D39).
        public enum Readout {
            public static let size: CGFloat = 10.5
            public static let lineHeight: CGFloat = 14
            public static let tracking: CGFloat = 1.2
            /// The text is the layer's readout ink: .66 on the base, .70 on a
            /// panel (`ObsidianSurface.ink(.readout, …)`).
            public static let dot: CGFloat = 6
            public static let dotGap: CGFloat = 8
            public static let dotLit = ObsidianRGBA.white(0.92)
            public static let dotGlow = ObsidianRGBA.white(0.60)
            public static let dotGlowRadius: CGFloat = 6
            /// The ring of a missing or checking readout, drawn through the
            /// `.ring` role.
            public static let dotRing: Double = 0.66
            /// Between two readouts on one line.
            public static let itemGap: CGFloat = 24
        }

        /// Not in the mockup: the usage meter under a usage line (I lane).
        public enum Usage {
            public static let barHeight: CGFloat = 2
            public static let barRadius: CGFloat = 1
            public static let track = ObsidianRGBA.white(0.14)
            public static let fill = ObsidianRGBA.white(0.85)
        }

        // MARK: Timeline

        /// The steps along the bottom of onboarding (D5).
        public enum Timeline {
            public static let bottom: CGFloat = 24
            public static let gap: CGFloat = 18
            public static let labelSize: CGFloat = 9.5
            public static let labelLineHeight: CGFloat = 12
            public static let labelTracking: CGFloat = 0.7
            public static let barHeight: CGFloat = 2
            public static let barRadius: CGFloat = 1
            public static let barToLabel: CGFloat = 6
            public static let currentBar = ObsidianRGBA.white(0.92)
            public static let currentGlow = ObsidianRGBA.white(0.50)
            public static let currentGlowRadius: CGFloat = 6
            public static let currentLabel: Double = 0.95
            /// A completed step (D5; not in the mockup, which shows only the
            /// current and the upcoming).
            public static let doneBar = ObsidianRGBA.white(0.40)
            public static let doneLabel: Double = 0.80
            public static let upcomingBar = ObsidianRGBA.white(0.14)
            /// D40: .62 → .66.
            public static let upcomingLabel: Double = 0.66
        }

        public enum Ticks {
            public static let length: CGFloat = 8
            public static let inset: CGFloat = 16
            public static let ink = ObsidianRGBA.white(0.18)
            public static let width: CGFloat = 1
        }

        // MARK: Opaque

        /// Increase Contrast or Reduce Transparency: no glass, no glow, bloom
        /// or halo (DESIGN §10).
        public enum Opaque {
            public static let root = ObsidianRGBA.hex(0x141414)
            public static let panel = ObsidianRGBA.hex(0x1E1E1E)
            public static let hairline = ObsidianRGBA.white(0.32)
            /// Under opaque chrome a hairline is 1 pt, as the popover's is.
            public static let hairlineWidth: CGFloat = 1
        }

        // MARK: Focus

        /// **Not in the mockup.** The companion's focus ring is luminance, not
        /// the accent: `controlAccentColor`'s default blue measures about
        /// 2.1:1 over the glass's bright end, under DESIGN §10's 3:1 floor for
        /// a focus indicator (DESIGN §13).
        ///
        /// The ring stands `gap` clear of the control. Drawn against it, a
        /// white ring around a white control — the primary button, a switch
        /// that is on — measured 1.03–1.26:1 and read only as the control
        /// grown 2 pt; with the gap, the ring is bounded by the layer on both
        /// sides (`ObsidianContrastTests`, `ObsidianKitRenderTests`).
        public enum Focus {
            public static let ink: Double = 0.92
            public static let width: CGFloat = 2
            /// The clear band between the control's own shape and the ring.
            public static let gap: CGFloat = 2
            /// How far the ring's outer edge lies outside the control's shape:
            /// the gap, then the ring. Never over a label.
            public static let outset: CGFloat = gap + width
        }

        // MARK: Messages

        /// Not in the mockup: the in-window confirmation (D32).
        public enum Confirmation {
            public static let scrim = ObsidianRGBA.black(0.45)
            public static let width: CGFloat = 360
            public static let radius: CGFloat = 12
            public static let padding: CGFloat = 20
            public static let spacing: CGFloat = 16
            public static let buttonGap: CGFloat = 12
            /// The card: the smoke made nearly solid, so the pane under the
            /// scrim does not read through the sentence.
            public static let card = ObsidianRGBA.hex(0x0B0B10, alpha: 0.92)
            public static let sentenceSize: CGFloat = 13
            public static let sentenceLineHeight: CGFloat = 17
        }

        /// Not in the mockup: a pane or step with nothing to show yet.
        public enum EmptyState {
            public static let titleSize: CGFloat = 17
            public static let sentenceSize: CGFloat = 13
            public static let sentenceLineHeight: CGFloat = 19
            public static let sentenceWidth: CGFloat = 400
            public static let spacing: CGFloat = 8
            public static let actionGap: CGFloat = 20
        }

        // MARK: Type

        /// The system font at a size from the table. DESIGN §6.1's text styles
        /// do not scale on macOS 14–15 either (their sizes are fixed, measured
        /// there), so the companion states its sizes in points, as the mockup
        /// does, and keeps the system face.
        public static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
            .system(size: size, weight: weight)
        }

        /// The extra space between lines that turns a font's own line into
        /// the table's line height (`13/17` → 17 pt lines).
        public static func lineSpacing(size: CGFloat, lineHeight: CGFloat) -> CGFloat {
            let font = NSFont.systemFont(ofSize: size)
            let natural = font.ascender - font.descender + font.leading
            return max(0, lineHeight - natural)
        }
    }
}
