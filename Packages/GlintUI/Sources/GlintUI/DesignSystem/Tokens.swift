//  Tokens.swift — docs/DESIGN.md §6, implemented once and referenced by name.
//
//  DESIGN §0: "Every token in §6 is implemented once in
//  `Packages/GlintUI/DesignSystem` and referenced by name. No view may contain a
//  raw number that belongs to a token." This file is that implementation. The
//  DESIGN names (`type.prompt`, `shape.capsule`, `color.chip.bg`, …) map onto
//  Swift namespaces that SwiftLint's `type_name` rule will accept:
//
//      type.*      → Tokens.Typography.*
//      shape.*     → Tokens.Shape.*
//      color.*     → Tokens.Palette.*
//      gradient.*  → retired in M10a (strictly monochrome; Tokens.Palette.mark)
//      elevation.* → Tokens.Elevation.*
//      metric.*    → Tokens.Metric.*
//      motion.*    → Tokens.Motion.*   (Motion.swift)
//
//  Colours that DESIGN states as a percentage per appearance are built with
//  `NSColor(name:dynamicProvider:)`, so light, dark and Increase Contrast are
//  resolved by the system at draw time rather than by a view reading a setting.

import AppKit
import SwiftUI

/// The design-token namespace. Nothing here has behaviour; it is the numbers.
public enum Tokens {}

// MARK: - type.*  (DESIGN §6.1)

public extension Tokens {
    /// System text styles only — never a hard-coded font name, so the
    /// accessibility text-size settings apply (DESIGN §6.1).
    ///
    /// The measured macOS 15.7.7 sizes are in the comments; they are recorded,
    /// not hard-coded, because the style is what binds.
    enum Typography {
        /// `.body` (13 pt measured) — prompt field text and placeholder.
        public static let prompt: Font = .body
        /// `.callout` (12 pt) — streamed result, status line, error sentence.
        public static let result: Font = .callout
        /// `.caption` (10 pt, medium) — quick-action chips.
        public static let chip: Font = .caption.weight(.medium)
        /// `.caption2` (10 pt) with the regular weight set explicitly: the style
        /// ships as `.SFNS-Medium` on macOS 15 (DESIGN §6.1).
        public static let context: Font = .caption2.weight(.regular)
        /// `.caption2`, regular — footer key hints.
        public static let footer: Font = .caption2.weight(.regular)
        /// `.caption2` at the style's own default weight — the key glyphs
        /// inside footer hints.
        public static let key: Font = .caption2

        /// Line spacing in the result area (DESIGN §6.1).
        public static let resultLineSpacing: CGFloat = 3

        /// AppKit equivalents, for the two surfaces that are not SwiftUI text:
        /// the prompt field and the result area, both `NSTextView`-backed
        /// (PLAN §4.8).
        @MainActor
        public enum AppKitFont {
            public static var prompt: NSFont { .preferredFont(forTextStyle: .body) }
            public static var result: NSFont { .preferredFont(forTextStyle: .callout) }

            /// `type.chip` as AppKit sees it: `.caption1`'s point size at the
            /// medium weight. It exists so a chip's width can be *measured*
            /// rather than guessed — `Metric.chipWidth(title:)` uses it, and it
            /// is the same face SwiftUI lays `Tokens.Typography.chip` out in
            /// (verified: the widths it produces match the rendered chips to
            /// the point).
            public static var chip: NSFont {
                .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .caption1).pointSize,
                            weight: .medium)
            }

            /// One laid-out line of `type.prompt`, measured from the font
            /// rather than stated as a number — the capsule's field is sized to
            /// its text so the text sits on the capsule's centre line
            /// (DESIGN §6.5).
            public static var promptLineHeight: CGFloat { prompt.boundingRectForFont.height }
        }
    }
}

// MARK: - shape.*  (DESIGN §6.2)

public extension Tokens {
    enum Shape {
        /// 16 pt continuous corner radius.
        public static let popoverRadius: CGFloat = 16
        /// Prompt field: 44 pt tall, 22 pt radius, growing in 20 pt line steps
        /// to 84 pt with the radius unchanged (DESIGN §6.5).
        public static let capsuleHeight: CGFloat = 44
        public static let capsuleRadius: CGFloat = 22
        public static let capsuleLineStep: CGFloat = 20
        public static let capsuleMaxHeight: CGFloat = 84
        /// Quick-action chip.
        public static let chipHeight: CGFloat = 22
        public static let chipRadius: CGFloat = 11
        /// The single action of an error or card layout.
        public static let buttonHeight: CGFloat = 22
        public static let buttonRadius: CGFloat = 6
        /// The context line's chip-shaped controls (the conversation control,
        /// the skills and memory controls; M5's `+ context` until M10a).
        public static let contextToggleHeight: CGFloat = 20
        public static let contextToggleRadius: CGFloat = 10
        /// The screenshot thumbnail in the context line (L1).
        public static let thumbnailRadius: CGFloat = 3
        /// The preview row's image, and an in-panel list's row highlight.
        public static let previewRadius: CGFloat = 6
        public static let listRowRadius: CGFloat = 6
        /// The Streaming footer's Stop control: chip-shaped, within the
        /// footer's 28 pt.
        public static let stopControlHeight: CGFloat = 20
        /// The spark's glass plate (DESIGN §6.2). 24 pt since 2026-10-04 — the
        /// owner: "the icon itself … is a bit too small". It was 18 pt.
        public static let sparkDiameter: CGFloat = 24
        /// The focus ring (M10a, monochrome): 2 pt of luminance, standing
        /// `focusRingGap` clear of the control and following its own shape —
        /// the companion's ring (`Tokens.Obsidian.Focus`), so a white control
        /// (Approve, a switch that is on) is still ringed rather than grown.
        public static let focusRingWidth: CGFloat = Tokens.Obsidian.Focus.width
        /// The clear band between the control's shape and the ring.
        public static let focusRingGap: CGFloat = Tokens.Obsidian.Focus.gap
        /// How far the ring's outer edge lies outside the control's shape.
        public static var focusRingOutset: CGFloat { focusRingGap + focusRingWidth }

        /// 1 px in points for a given screen. `shape.hairline` is defined as
        /// `1 / backingScaleFactor`, so it is a function of the screen, not a
        /// constant.
        public static func hairline(backingScaleFactor: CGFloat) -> CGFloat {
            guard backingScaleFactor > 0 else { return 1 }
            return 1 / backingScaleFactor
        }

        /// The hairline for the screen a view is on, falling back to the main
        /// screen and then to 1 pt.
        @MainActor
        public static var hairlineForMainScreen: CGFloat {
            hairline(backingScaleFactor: NSScreen.main?.backingScaleFactor ?? 1)
        }
    }
}

// MARK: - color.*  (DESIGN §6.3)

public extension Tokens {
    /// **Strictly monochrome** from M10a (owner, 2026-11-16/17; PLAN §4.9):
    /// white, grey and black — semantic system label colours, a luminance
    /// focus ring, a grey text selection, a warning carried by its glyph.
    /// No system accent and no hue (`SignatureBudgetGrepTests`).
    ///
    /// Named `Palette` rather than `Color` so it does not shadow `SwiftUI.Color`
    /// inside this module.
    enum Palette {
        // Text.
        public static let textPrimary = Color(nsColor: .labelColor)
        public static let textSecondary = Color(nsColor: .secondaryLabelColor)

        /// **A stronger secondary — offered in M6b, drawn by nothing** until
        /// the owner switches the sent-prompt and status rows to it
        /// (OWNER-CHECKS 233; DESIGN §6.3, §10).
        ///
        /// `textSecondary` is `secondaryLabelColor`: black 49.8 % in light,
        /// which reaches only 3.95:1 even on pure white and measures 3.12,
        /// 3.62 and 3.86:1 over the light popover's recorded backdrops
        /// (`MaterialSurface`); white 54.9 % in dark, 4.01:1 at the material's
        /// dim point. This is black 66 % and white 63 %: **4.72:1 at the
        /// darkest light backdrop (`#A4A4A4`) and 4.72:1 at the dark dim point
        /// (`#494949`)**, and 6.80 / 6.12:1 over the opaque background under
        /// Reduce Transparency alone — still quieter than `labelColor`'s
        /// 84.7 %. Under Increase Contrast it is `secondaryLabelColor`, as
        /// `textSecondary` is there. The survey that proposed it estimated
        /// black 64 %, which measures 4.49:1 at `#A4A4A4` — short.
        ///
        /// The dark material's upper range (`#727272`, `#B6B6B6`) is out of
        /// every token's reach — `labelColor` itself is 3.98 and 1.84:1 there
        /// — so it is not a target here.
        /// `theStrongerSecondaryClearsEveryRecordedBackdrop` holds the numbers;
        /// `theStrongerSecondaryIsOfferedNotSwitchedOn` holds that no view
        /// draws it yet.
        public static let textSecondaryStrong = Color(nsColor: nsTextSecondaryStrong)
        public static let nsTextSecondaryStrong = dynamic { appearance in
            switch appearance {
            case .light: NSColor(white: 0, alpha: 0.66)
            case .dark: NSColor(white: 1, alpha: 0.63)
            case .lightHighContrast, .darkHighContrast: .secondaryLabelColor
            }
        }
        /// Footer hints and the context line. Increase Contrast substitutes
        /// `secondaryLabelColor`: `tertiaryLabelColor` is ~26 % alpha and cannot
        /// reach 4.5:1 over any background (DESIGN §10).
        ///
        /// **Reduce Transparency alone substitutes it too** (M6b — the lead's
        /// default for OWNER-CHECKS 126's second question, to confirm or
        /// reverse). DESIGN §10 treats the two settings the same and the
        /// popover's background did; the substitution followed the
        /// high-contrast appearance, which only Increase Contrast produces,
        /// so with Reduce Transparency on its own the faint colour was drawn
        /// over the opaque background at 1.86:1 in light and 2.19:1 in dark.
        /// The setting reaches the provider through
        /// `ReduceTransparencySource`, read when the colour is resolved; a
        /// popover already open when it changes may keep the old colour until
        /// it is reopened (OWNER-CHECKS).
        public static let textTertiary = Color(nsColor: nsTextTertiary)
        public static let nsTextTertiary = dynamic { appearance in
            quietText(appearance, reduceTransparency: ReduceTransparencySource.current)
        }

        /// The quiet roles' colour for an appearance and the Reduce
        /// Transparency setting — `nsTextTertiary`'s rule, as a value.
        static func quietText(_ appearance: AppearanceKind, reduceTransparency: Bool) -> NSColor {
            switch appearance {
            case .light, .dark: reduceTransparency ? .secondaryLabelColor : .tertiaryLabelColor
            case .lightHighContrast, .darkHighContrast: .secondaryLabelColor
            }
        }

        /// 1 px inset stroke on the popover and on the prompt capsule.
        /// Increase Contrast raises it to black 24 % / white 32 % (DESIGN §10).
        public static let hairline = Color(nsColor: nsHairline)
        public static let nsHairline = dynamic { appearance in
            switch appearance {
            case .light: NSColor(white: 0, alpha: 0.08)
            case .dark: NSColor(white: 1, alpha: 0.12)
            case .lightHighContrast: NSColor(white: 0, alpha: 0.24)
            case .darkHighContrast: NSColor(white: 1, alpha: 0.32)
            }
        }

        // Chips. Increase Contrast makes them opaque and adds a border
        // (DESIGN §10).
        public static let chipBackground = Color(nsColor: chipLevel(0.05, 0.08))
        public static let chipBackgroundHover = Color(nsColor: chipLevel(0.08, 0.12))
        public static let chipBackgroundPressed = Color(nsColor: chipLevel(0.11, 0.16))

        // Buttons.
        public static let buttonBackground = Color(nsColor: chipLevel(0.07, 0.10))
        public static let buttonBackgroundHover = Color(nsColor: chipLevel(0.11, 0.15))
        public static let buttonBackgroundPressed = Color(nsColor: chipLevel(0.15, 0.20))

        /// **The focus ring is luminance, not the accent** (M10a; DESIGN
        /// decision 302): white 92 % on dark chrome, black 85 % on light, full
        /// strength under Increase Contrast — the companion's ring
        /// (`Tokens.Obsidian.Focus.ink`), 3:1 against what is around it,
        /// Approve's white included, because it stands `Shape.focusRingGap`
        /// clear of the control (`FocusRingModifier`).
        public static let focus = Color(nsColor: nsFocus)
        public static let nsFocus = dynamic { appearance in
            switch appearance {
            case .dark: NSColor(white: 1, alpha: Tokens.Obsidian.Focus.ink)
            case .light: NSColor(white: 0, alpha: 0.85)
            case .darkHighContrast: NSColor(white: 1, alpha: 1)
            case .lightHighContrast: NSColor(white: 0, alpha: 1)
            }
        }

        /// **The popover's inks on its glass and its solid surface** (M10a;
        /// the glass probe's, the owner's 2026-11-23 calls): pure white for
        /// body text and every icon, `#C7C7C7` for quiet text — the
        /// placeholder, a list's first line, a card's secondary lines. The
        /// values `GlassDarkening.primaryInk` and `.secondaryInk` state the
        /// contrast of (`GlassTests`); nothing is drawn behind them, no glow
        /// and no shadow. The popover is always dark from M10a
        /// (`PopoverPanelController`), so these are the same in every
        /// appearance. Lane P draws the popover's text in them, and the
        /// lists, the conversation and card B draw from these alone
        /// (`ConversationInk`, `CardInk`): one conversion of the two values.
        public static let glassPrimaryInk = Color(glass: GlassDarkening.primaryInk)
        public static let nsGlassPrimaryInk = NSColor(glass: GlassDarkening.primaryInk)
        public static let glassSecondaryInk = Color(glass: GlassDarkening.secondaryInk)
        public static let nsGlassSecondaryInk = NSColor(glass: GlassDarkening.secondaryInk)

        /// **Monochrome** (M10a; DESIGN decision 303): a warning is carried by
        /// its glyph and weight (lane C adds the ⚠︎), never by orange — the
        /// body text's own colour. `systemRed` stays reserved for destructive
        /// truth, of which v1 has none (DESIGN §6.3).
        public static let warning = Color(nsColor: .labelColor)

        /// **The one selected-text colour** (M10a; DESIGN decision 304): a
        /// grey wash, never the system accent, on every text view Glint draws
        /// — the prompt field, the answer, the act card's fields
        /// (`TextSelectionStyle`). Black 18 % on light, white 26 % on dark;
        /// stronger under Increase Contrast.
        public static let nsTextSelection = dynamic { appearance in
            switch appearance {
            case .light: NSColor(white: 0, alpha: 0.18)
            case .dark: NSColor(white: 1, alpha: 0.26)
            case .lightHighContrast: NSColor(white: 0, alpha: 0.32)
            case .darkHighContrast: NSColor(white: 1, alpha: 0.42)
            }
        }
        public static let textSelection = Color(nsColor: nsTextSelection)

        /// A `shape.hairline` outer contour on the spark glyph only, so the
        /// gradient stays legible over dark content (DESIGN §6.2).
        public static let sparkContour = Color(white: 1, opacity: 0.45)

        /// Opaque substitute for the vibrancy material under Increase Contrast
        /// or Reduce Transparency (DESIGN §10).
        public static let opaqueBackground = Color(nsColor: .windowBackgroundColor)

        /// The opaque chip/button fill under Increase Contrast (DESIGN §10),
        /// the one every chip and button level takes there (`chipLevel`).
        public static let opaqueControlBackground = Color(nsColor: dynamic { opaqueControlFill($0) })

        /// `opaqueControlBackground`'s rule: the system's
        /// `unemphasizedSelectedContentBackgroundColor` — `#DCDCDC` under black
        /// text in the light high-contrast appearance — and, in the dark one,
        /// `darkHighContrastControlFill`. Asked only for the high-contrast
        /// appearances; the plain ones keep their washes.
        static func opaqueControlFill(_ appearance: AppearanceKind) -> NSColor {
            appearance == .darkHighContrast ? darkHighContrastControlFill : .unemphasizedSelectedContentBackgroundColor
        }

        /// **An opaque `#464646` — the dark high-contrast chip and button
        /// fill** (the M6b review; the lead's default, for the owner to
        /// confirm or reverse, OWNER-CHECKS 270). DESIGN §10 named the
        /// system's `unemphasizedSelectedContentBackgroundColor`, which
        /// resolves to `#D4D4D4` in the dark high-contrast appearance: a light
        /// grey under white `labelColor`, 1.48:1, and 1.32:1 under a focused
        /// row's detail. `#464646` is `darkAqua`'s own unemphasized grey, a
        /// step lighter than the `#323232` window, so a chip still reads as a
        /// chip inside its 1 pt white 32 % border: white text 9.44:1 over it,
        /// `secondaryLabelColor` 5.59:1 (`theDarkHighContrastFillClearsTheFloor`).
        static let darkHighContrastControlFill = NSColor(
            srgbRed: 0x46 / 255.0, green: 0x46 / 255.0, blue: 0x46 / 255.0, alpha: 1
        )

        // MARK: gradient.signature — retired in M10a

        /// **Retired in M10a** (owner, 2026-11-16/17: strictly monochrome;
        /// PLAN §4.9). The violet → sky signature, its stops, its dispersion
        /// and its tint are gone; the new mark (G3·2b lit) is drawn in white
        /// by lane L. What the glyph draws until then is `mark(dark:)`: flat
        /// opaque white on dark chrome and an opaque graphite (`labelColor`'s
        /// ink at full opacity) on light — opaque, so the glyph's silhouette
        /// stays the mark's (`theCapsuleGlyphIsTheSameMarkAsTheBadge`)
        /// (`SignatureBudgetGrepTests` holds that no hue is left anywhere in
        /// GlintUI).
        public static func mark(dark: Bool) -> Color {
            dark ? Color.white : Color(white: 0.12)
        }

        /// **What the popover's material actually resolves to.** Measured on
        /// this machine (macOS 15.7, Intel) by compositing
        /// `NSVisualEffectView` over a known backdrop offscreen and sampling
        /// the result; `.withinWindow` blending was used so the measurement
        /// needs no window server backdrop, and it is the same material recipe
        /// `.behindWindow` resolves.
        ///
        /// It exists because the obvious stand-ins are wrong in both
        /// directions. `.popover` in light appearance is **never white** — it
        /// runs `#F2F2F2` over white content down to `#A4A4A4` over black — so
        /// a contrast figure computed against white flatters a light mark and
        /// punishes a dark one. `.hudWindow` in dark appearance is **not
        /// black**: `#1B1B1B` over dark content, but `#B6B6B6` over white
        /// content, where nothing in the popover clears 3:1 — its own
        /// `labelColor` body text measures 2.03:1 there. That is a property of
        /// DESIGN §6.3's material choice, not of anything drawn on it.
        ///
        /// **The rows are values, and they were labelled with backdrops that do
        /// not produce them.** Until round five they read "25 % grey" and
        /// "50 % grey"; re-measured independently twice (once by a reviewer,
        /// once here by sweeping the backdrop in 5 % steps), a 50 % grey behind
        /// `.popover` resolves to `#C9C9C9`–`#CCCCCC` rather than the `#D3D3D3`
        /// recorded here, and a 25 % grey behind `.hudWindow` to `#363636`–
        /// `#3E3E3E` rather than `#494949`. Every recorded value is a real
        /// point on the material's response curve — the sweep finds all of them
        /// — so no contrast figure quoted against them is wrong. Only the
        /// labels were, and a label that sends the next reader to the wrong
        /// backdrop is how a measured number turns back into a guess.
        ///
        /// The two **extremes** of each row are the material's own endpoints —
        /// nothing behind the window is darker than black or lighter than
        /// white — and they reproduce across harnesses to within 2/255:
        /// `.popover` `#A3A3A3`–`#A4A4A4` and `#F1F1F1`–`#F2F2F2`,
        /// `.hudWindow` `#141414`–`#1B1B1B` and `#B4B4B4`–`#B6B6B6`. Those are
        /// the four `theMaterialStillResolvesToTheRecordedSurfaces` re-measures
        /// when `GLINT_MATERIAL_TESTS` is set, because they are the four two
        /// harnesses agree on.
        ///
        /// The intermediate rows are sampled points between those endpoints,
        /// and **which backdrop produces one is the part that does not
        /// reproduce**: sweeping the backdrop here puts `#D3D3D3` at about
        /// 61 % grey, `#494949` at 36 % and `#727272` at 61 %, where the
        /// reviewer's harness put them at 57 %, 35 % and 57 %. They are named
        /// for what they are — a mid or dim point of the material's range —
        /// rather than for a backdrop the next reader would fail to reproduce.
        ///
        /// Anything measuring itself against the popover measures against these.
        public enum MaterialSurface {
            /// `.popover`, light appearance: over black content, over a mid
            /// point of its range, over white content.
            public static let light = (
                overDarkContent: Color(red: 0xA4 / 255, green: 0xA4 / 255, blue: 0xA4 / 255),
                overMidContent: Color(red: 0xD3 / 255, green: 0xD3 / 255, blue: 0xD3 / 255),
                overLightContent: Color(red: 0xF2 / 255, green: 0xF2 / 255, blue: 0xF2 / 255)
            )
            /// `.hudWindow`, dark appearance: over black content, over a dim
            /// and a mid point of its range, over white content.
            public static let dark = (
                overDarkContent: Color(red: 0x1B / 255, green: 0x1B / 255, blue: 0x1B / 255),
                overDimContent: Color(red: 0x49 / 255, green: 0x49 / 255, blue: 0x49 / 255),
                overMidContent: Color(red: 0x72 / 255, green: 0x72 / 255, blue: 0x72 / 255),
                overLightContent: Color(red: 0xB6 / 255, green: 0xB6 / 255, blue: 0xB6 / 255)
            )
        }

        // MARK: material

        /// `NSVisualEffectView` material per appearance (DESIGN §6.3).
        public static func material(dark: Bool) -> NSVisualEffectView.Material {
            dark ? .hudWindow : .popover
        }

        // MARK: helpers

        /// The four appearances a token may be stated for.
        public enum AppearanceKind: Sendable {
            case light, dark, lightHighContrast, darkHighContrast
        }

        /// Reduce Transparency as a colour provider reads it.
        ///
        /// Increase Contrast reaches a provider as an appearance; Reduce
        /// Transparency does not — it is a workspace setting with no
        /// appearance of its own — so a token that follows it asks here, at
        /// draw time, as DESIGN §7.2 asks every accessibility setting to be
        /// read. `override` is the seam the contrast audit sets, scoped to
        /// the resolutions it makes (a task-local, so tests running in
        /// parallel never see each other's value), so the audit never
        /// depends on this Mac's System Settings. Nil in the app.
        public enum ReduceTransparencySource {
            @TaskLocal public static var override: Bool?

            /// The override, or the system's setting.
            public static var current: Bool {
                override ?? NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            }
        }

        /// Wraps `NSColor(name:dynamicProvider:)` so a token is written once as
        /// "what it is in each appearance" and resolved by the system at draw
        /// time. Increase Contrast arrives here as an appearance, which is why
        /// no view reads `accessibilityDisplayShouldIncreaseContrast` to pick a
        /// colour.
        public static func dynamic(
            _ provider: @escaping @Sendable (AppearanceKind) -> NSColor
        ) -> NSColor {
            NSColor(name: nil) { appearance in
                let match = appearance.bestMatch(from: [
                    .aqua, .darkAqua,
                    .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
                ])
                switch match {
                case .darkAqua: return provider(.dark)
                case .accessibilityHighContrastAqua: return provider(.lightHighContrast)
                case .accessibilityHighContrastDarkAqua: return provider(.darkHighContrast)
                default: return provider(.light)
                }
            }
        }

        /// A black-on-light / white-on-dark wash at the stated alphas, opaque
        /// under Increase Contrast (DESIGN §10) — one fill for every level
        /// there, rest, hover and pressed: `opaqueControlFill`.
        static func chipLevel(_ lightAlpha: CGFloat, _ darkAlpha: CGFloat) -> NSColor {
            dynamic { appearance in
                switch appearance {
                case .light: NSColor(white: 0, alpha: lightAlpha)
                case .dark: NSColor(white: 1, alpha: darkAlpha)
                case .lightHighContrast, .darkHighContrast: opaqueControlFill(appearance)
                }
            }
        }
    }
}

// MARK: - elevation.*  (DESIGN §6.4)

public extension Tokens {
    enum Elevation {
        public struct Shadow: Sendable, Equatable {
            public let yOffset: CGFloat
            public let blur: CGFloat
            public let lightAlpha: CGFloat
            public let darkAlpha: CGFloat

            public func opacity(dark: Bool) -> CGFloat { dark ? darkAlpha : lightAlpha }
            /// SwiftUI's `.shadow(radius:)` is half the blur of the design
            /// convention used in DESIGN §6.4.
            public var swiftUIRadius: CGFloat { blur / 2 }
        }

        /// y +12, blur 32, black α 0.18 light / 0.42 dark.
        public static let popover = Shadow(yOffset: 12, blur: 32, lightAlpha: 0.18, darkAlpha: 0.42)
        /// y +1, blur 4, black α 0.16 — sized to fit the 7 pt margin the 32×32
        /// spark window leaves around an 18 pt glyph (DESIGN §6.4).
        public static let spark = Shadow(yOffset: 1, blur: 4, lightAlpha: 0.16, darkAlpha: 0.16)
    }
}

// MARK: - metric.*  (DESIGN §6.5, §8)

public extension Tokens {
    enum Metric {
        // Popover.
        /// The **visible** popover rect's width. All of DESIGN §8 is written
        /// against the visible rect; the window frame adds `shadowMargin`.
        public static let popoverWidth: CGFloat = 380
        public static let popoverInset: CGFloat = 14
        /// 380 − 2 × 14.
        public static var contentWidth: CGFloat { popoverWidth - 2 * popoverInset }

        // Capsule and chips.
        public static let chipPadH: CGFloat = 10
        public static let chipMinWidth: CGFloat = 44
        public static let chipGap: CGFloat = 6
        /// A warning or notice glyph to its sentence.
        public static let glyphGap: CGFloat = 8
        /// The trailing spark glyph in the capsule.
        public static let capsuleSparkGlyphSize: CGFloat = 16
        /// The 13 pt glyph of a notice or error row.
        public static let rowGlyphSize: CGFloat = 13

        // Shadow margin (DESIGN §6.4): the window frame is the visible rect
        // expanded by this. Click-through — the panel's `hitTest` returns nil
        // outside the visible rect.
        public static let shadowMarginSide: CGFloat = 36
        public static let shadowMarginTop: CGFloat = 36
        public static let shadowMarginBottom: CGFloat = 48

        // Menu bar and spark.
        public static let menuBarDot: CGFloat = 5
        public static let sparkHitTolerance: CGFloat = 3
        /// The plate plus room for `elevation.spark` on every side (6 pt), which
        /// also holds the 3 pt hit tolerance.
        public static let sparkWindowSide: CGFloat = 36
        /// Offset from the anchor's trailing-bottom corner (DESIGN §8.2).
        public static let sparkOffsetX: CGFloat = 6
        public static let sparkOffsetY: CGFloat = 4
        /// Offset when the anchor came from the mouse-up point (DESIGN §8.2).
        public static let sparkMousePointOffset: CGFloat = 8

        // Placement (DESIGN §8.3).
        /// Anchor rectangle to the visible popover rect, on whichever side.
        public static let anchorGap: CGFloat = 8
        /// The margin kept from every edge of `visibleFrame`.
        public static let screenMargin: CGFloat = 12
        /// The result area caps at 50 % of the anchor screen's `visibleFrame`.
        public static let resultAreaScreenFraction: CGFloat = 0.5

        // Rows and paddings (DESIGN §6.5, top → bottom).
        public static let topInset: CGFloat = 10
        public static let bottomInset: CGFloat = 10
        public static let noticeRowHeight: CGFloat = 20
        public static let noticeRowPadTop: CGFloat = 6
        /// The quiet one-line row that says what was asked, above the answer
        /// (decision 61). The height and the gap of the rows it sits among —
        /// the context line's 20 pt, and the 6 pt the capsule had there.
        public static let sentPromptRowHeight: CGFloat = 20
        public static let chipRowPadTop: CGFloat = 8
        public static let statusLineHeight: CGFloat = 16
        public static let statusLinePadTop: CGFloat = 10
        public static let resultAreaPadTop: CGFloat = 10
        public static let errorRowLineHeight: CGFloat = 20
        public static let errorRowPadTop: CGFloat = 10
        public static let errorRowMaxLines = 2
        public static let cardMessageRowHeight: CGFloat = 20
        public static let buttonRowHeight: CGFloat = 22
        public static let buttonRowPadTop: CGFloat = 12
        public static let footerHeight: CGFloat = 28
        /// The fade mask at the trailing edge of an overflowing chip row.
        public static let chipOverflowFade: CGFloat = 12
        /// At most five chips are visible; ⌘1–⌘5 address them in display order.
        public static let maxVisibleChips = 5
        /// The capsule grows to three lines and then the field scrolls
        /// internally (DESIGN §6.5).
        public static let maxCapsuleLines = 3

        // M5 rows (DESIGN §6.5).
        /// The screenshot's thumbnail at the head of the context line: 16 pt
        /// high, at most 40 pt wide, its aspect kept (L1).
        public static let thumbnailHeight: CGFloat = 16
        public static let thumbnailMaxWidth: CGFloat = 40
        /// The unsent screenshot's preview, directly above the capsule:
        /// aspect-fit to the content width, at most 96 pt high (L1).
        public static let previewRowMaxHeight: CGFloat = 96
        /// The preview to the capsule below it. Above the preview is the gap
        /// the capsule itself would have had.
        public static let previewRowGap: CGFloat = 6
        /// The in-panel list, directly below the context line.
        public static let panelListPadTop: CGFloat = 6
        public static let panelListRowHeight: CGFloat = 22
        /// A list's title, and the history's group labels.
        public static let panelListLabelHeight: CGFloat = 16
        /// At most this many list rows are visible; more scroll.
        public static let panelListMaxVisibleRows = 6
        /// The history section, below the chips in Prompt (L21).
        public static let historyRowHeight: CGFloat = 22
        public static let historyMaxVisibleRows = 5
        /// The memory icon at the field's right end (M10a; T33): a 30 pt glass
        /// bead `memoryIconGap` beyond the bar's end, there while a note goes
        /// along — the glass probe's geometry. The bar gives up
        /// `memoryIconReserve` of its width for it.
        public static let memoryIconSize: CGFloat = 30
        public static let memoryIconGap: CGFloat = 10
        public static var memoryIconReserve: CGFloat { memoryIconSize + memoryIconGap }

        /// The result area's internal inset, so the streamed text never touches
        /// its own edge or the focus ring drawn on it.
        ///
        /// DESIGN §6.5 gives the result area no internal padding token, and
        /// DESIGN §6.3 drew its focus ring on `shape.popover` at 2 pt inset
        /// 1 pt — 3 pt of chrome the text has to clear (M10a's ring stands
        /// outside the control instead, `Shape.focusRingOutset`). `metric.glyphGap` is the document's smallest
        /// "an element to its text" gap (the notice and error rows use it), so
        /// the result area takes the same gap. **This is a derived value, not a
        /// token DESIGN states**: it wants a `metric.result.inset` row in §6.5
        /// at the M1 gate.
        public static var resultAreaInset: CGFloat { glyphGap }

        /// Chip width = max(minWidth, title width + 2 × padH) (DESIGN §6.5).
        public static func chipWidth(titleWidth: CGFloat) -> CGFloat {
            max(chipMinWidth, titleWidth + 2 * chipPadH)
        }

        /// The same rule, measured from the title rather than handed a width.
        ///
        /// The chip row's overflow affordance has to know where each chip
        /// starts and ends before SwiftUI has laid anything out (ChipRow), so
        /// the width is computed from `Typography.AppKitFont.chip`. Rounded up,
        /// because SwiftUI lays a text run out on whole points.
        @MainActor
        public static func chipWidth(title: String) -> CGFloat {
            let measured = (title as NSString)
                .size(withAttributes: [.font: Tokens.Typography.AppKitFont.chip])
                .width
            return chipWidth(titleWidth: measured.rounded(.up))
        }

        /// The capsule's height for a line count, clamped to three lines
        /// (44 → 64 → 84 pt, radius unchanged — DESIGN §6.5).
        public static func capsuleHeight(lines: Int) -> CGFloat {
            let clamped = min(max(lines, 1), maxCapsuleLines)
            return Shape.capsuleHeight + CGFloat(clamped - 1) * Shape.capsuleLineStep
        }

        /// The result area's cap for a screen (DESIGN §6.5, PLAN §4.8).
        public static func resultAreaCap(visibleFrameHeight: CGFloat) -> CGFloat {
            visibleFrameHeight * resultAreaScreenFraction
        }
    }
}
