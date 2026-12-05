//  Materials.swift — the vibrancy, the hairline, the focus ring and the spark
//  glyph: the four pieces of chrome every surface is built from (DESIGN §6.2–6.4).

import AppKit
import os
import SwiftUI

/// Flags and numbers only — never a selection, a prompt or a result (CLAUDE.md).
private let materialLog = Logger(subsystem: "com.iskareth.glint", category: "ui.material")

/// `NSVisualEffectView` behind the popover: `.popover` in light, `.hudWindow`
/// in dark, `.behindWindow` blending (DESIGN §6.3).
///
/// Increase Contrast and Reduce Transparency replace it with an opaque
/// `windowBackgroundColor` (DESIGN §10) — handled by the caller, which simply
/// does not install this view.
///
/// **The corner is the view's own `maskImage`, never a SwiftUI `.clipShape`.**
/// `.behindWindow` blending is resolved by the window server against what is
/// behind the window; a SwiftUI clip or shadow over the effect view puts its
/// layer inside an offscreen compositing pass, where that backdrop is not
/// available and the blur renders flat or stale. `maskImage` is the AppKit API
/// for exactly this and the window server honours it, so the corner costs
/// nothing. See `PopoverSurface` for the shadow half of the same rule.
struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let cornerRadius: CGFloat
    /// `elevation.popover`, drawn on this view's own layer from an explicit
    /// `shadowPath` (see `MaterialView`). Nil draws none.
    var shadow: Tokens.Elevation.Shadow?
    var dark: Bool = false

    /// The one view. It carries the material, its rounded mask and the popover's
    /// shadow, so nothing above it in SwiftUI has to apply a filter to it.
    final class MaterialView: NSVisualEffectView {
        var cornerRadius: CGFloat = 0
        var drawsShadow = false
        /// The last line `note(_:)` emitted, so an update that changed nothing
        /// does not repeat it.
        var lastLoggedLine = ""

        override func layout() {
            super.layout()
            guard let layer else { return }
            layer.shadowPath = drawsShadow
                ? CGPath(roundedRect: bounds, cornerWidth: cornerRadius,
                         cornerHeight: cornerRadius, transform: nil)
                : nil
        }
    }

    func makeNSView(context _: Context) -> MaterialView {
        let view = MaterialView()
        apply(to: view)
        return view
    }

    func updateNSView(_ view: MaterialView, context _: Context) {
        apply(to: view)
    }

    private func apply(to view: MaterialView) {
        view.material = material
        view.blendingMode = .behindWindow
        // Never `.followsWindowActiveState`: the popover is a non-activating
        // panel, so it is never "active" in the sense that state means, and the
        // material would grey out the moment it opened (DESIGN §3, §6.3).
        view.state = .active
        view.isEmphasized = false

        // The mask is built **once per radius**. `updateNSView` runs on every
        // model change — every streamed delta, every focus move — and assigning
        // a fresh `NSImage` each time makes the vibrancy view rebuild and
        // redraw its mask, which is one of the ways a `.behindWindow` blur
        // re-resolves visibly ("the glass sometimes works and sometimes
        // doesn't", M1 review item 7).
        let radiusChanged = Self.needsMask(view, cornerRadius: cornerRadius)
        if radiusChanged {
            view.cornerRadius = cornerRadius
            view.maskImage = Self.mask(cornerRadius: cornerRadius)
        }

        // `elevation.popover` on this layer, from a path.
        //
        // A SwiftUI `.shadow` over this view would have to derive a silhouette
        // from it, which composites it offscreen and is where `.behindWindow`
        // blending loses the backdrop it is blurring. An explicit `shadowPath`
        // needs no silhouette: Core Animation blurs the path and draws the
        // material over it. Same shadow, no offscreen pass (DESIGN §6.4).
        view.wantsLayer = true
        let shadowChanged = view.drawsShadow != (shadow != nil)
        view.drawsShadow = shadow != nil
        // Not a `guard … else { return }`: a view with no layer is exactly the
        // case the diagnostic below has to report rather than skip.
        if let layer = view.layer {
            layer.masksToBounds = false
            if let shadow {
                layer.shadowColor = NSColor.black.cgColor
                layer.shadowOpacity = Float(shadow.opacity(dark: dark))
                layer.shadowRadius = shadow.swiftUIRadius
                // AppKit's y grows upwards; `elevation.popover` is y +12 downwards.
                layer.shadowOffset = CGSize(width: 0, height: -shadow.yOffset)
            } else {
                layer.shadowOpacity = 0
            }
        }
        // `layout()` recomputes only the shadow path, which depends on the
        // bounds (AppKit lays out on its own when those change), the radius and
        // whether there is a shadow at all.
        if radiusChanged || shadowChanged { view.needsLayout = true }
        note(view)
    }

    /// Flags only — what the material resolved to, so "the glass didn't work
    /// this time" is answerable from a capture rather than from a screenshot.
    ///
    ///     log stream --predicate 'subsystem == "com.iskareth.glint"' --level debug
    private func note(_ view: MaterialView) {
        let line = """
        surface: material=\(material.rawValue) blending=behindWindow state=active \
        dark=\(dark) radius=\(cornerRadius) mask=\(view.maskImage != nil) \
        layer=\(view.layer != nil) shadowPath=\(view.layer?.shadowPath != nil) \
        window=\(view.window != nil)
        """
        guard line != view.lastLoggedLine else { return }
        view.lastLoggedLine = line
        materialLog.debug("\(line, privacy: .public)")
    }

    /// Whether the view still needs a mask built for it: only when it has none,
    /// or when the radius it was built for has changed. Everything else is a
    /// SwiftUI update, of which there is one per model change.
    static func needsMask(_ view: MaterialView, cornerRadius: CGFloat) -> Bool {
        view.maskImage == nil || view.cornerRadius != cornerRadius
    }

    /// A resizable rounded-rect mask. The cap insets make one image serve every
    /// popover height, and `apply(to:)` only assigns it when the radius changes,
    /// so it is rebuilt neither on a spring tick nor on a SwiftUI update.
    static func mask(cornerRadius: CGFloat) -> NSImage {
        let inset = cornerRadius
        let side = inset * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
            NSColor.black.setFill()
            path.fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
        image.resizingMode = .stretch
        return image
    }
}

/// The popover's surface: material (or its opaque substitute), a 16 pt
/// continuous corner, a 1 px inset hairline and `elevation.popover`.
///
/// The order is the point of the file. **Nothing is applied as a filter over the
/// vibrancy view**: only the content is clipped, and the material carries its
/// own rounded mask and its own shadow. A `.clipShape`, a `.shadow` or an
/// `.opacity` above an `NSVisualEffectView` composites it offscreen, where the
/// window server's backdrop is not available — the blur then renders flat or
/// stale, which is the "glass sometimes works and sometimes doesn't" of the M1
/// review. The opaque Increase Contrast / Reduce Transparency substitute has no
/// vibrancy to protect, so it takes the ordinary SwiftUI shadow.
public struct PopoverSurface<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        DesignContextBox { design in
            let shape = RoundedRectangle(cornerRadius: Tokens.Shape.popoverRadius, style: .continuous)
            content
                .clipShape(shape)
                .background {
                    if design.opaqueChrome {
                        shape
                            .fill(Tokens.Palette.opaqueBackground)
                            .shadow(
                                color: .black.opacity(Tokens.Elevation.popover.opacity(dark: design.dark)),
                                radius: Tokens.Elevation.popover.swiftUIRadius,
                                x: 0,
                                y: Tokens.Elevation.popover.yOffset
                            )
                    } else {
                        VisualEffectBackground(
                            material: Tokens.Palette.material(dark: design.dark),
                            cornerRadius: Tokens.Shape.popoverRadius,
                            shadow: Tokens.Elevation.popover,
                            dark: design.dark
                        )
                    }
                }
                .overlay {
                    shape.strokeBorder(Tokens.Palette.hairline, lineWidth: design.surfaceStrokeWidth)
                }
        }
    }
}

/// `color.focus`: a 2 pt luminance ring standing `focusRingGap` clear of the
/// focused control and following its own shape (M10a; DESIGN decision 302 —
/// the companion's ring, `Tokens.Obsidian.Focus`). The prompt field never
/// draws it — its caret is its focus indicator — which is why this is a
/// modifier a control opts into.
struct FocusRingModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let isFocused: Bool

    func body(content: Content) -> some View {
        content.overlay {
            if isFocused {
                shape
                    .inset(by: -Tokens.Shape.focusRingOutset)
                    .strokeBorder(Tokens.Palette.focus, lineWidth: Tokens.Shape.focusRingWidth)
            }
        }
    }
}

extension View {
    func focusRing(_ shape: some InsettableShape, isFocused: Bool) -> some View {
        modifier(FocusRingModifier(shape: shape, isFocused: isFocused))
    }
}

/// The three background levels of a pressable control (DESIGN §6.3).
struct ControlPalette: Sendable {
    let normal: Color
    let hover: Color
    let pressed: Color

    static let chip = ControlPalette(
        normal: Tokens.Palette.chipBackground,
        hover: Tokens.Palette.chipBackgroundHover,
        pressed: Tokens.Palette.chipBackgroundPressed
    )
    static let button = ControlPalette(
        normal: Tokens.Palette.buttonBackground,
        hover: Tokens.Palette.buttonBackgroundHover,
        pressed: Tokens.Palette.buttonBackgroundPressed
    )
}

/// Press, hover, focus ring and the `motion.press` scale for a chip or for the
/// single action of an error or card layout.
///
/// A `ButtonStyle` rather than a `DragGesture`: a drag keeps tracking once it
/// begins, so pressing a control, sliding off it and releasing anywhere would
/// still run the action — on a chip, a turn the user cancelled. Press,
/// cancel-on-exit and keyboard activation are what `ButtonStyle` gives for
/// free, and they are what "Native" means in DESIGN §2.
struct PressableControlStyle<S: InsettableShape>: ButtonStyle {
    let shape: S
    let palette: ControlPalette
    let isFocused: Bool
    let isHovering: Bool
    let design: DesignContext
    let height: CGFloat
    var minWidth: CGFloat?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, Tokens.Metric.chipPadH)
            .frame(minWidth: minWidth, minHeight: height)
            .background(shape.fill(background(pressed: configuration.isPressed)))
            .overlay {
                // Increase Contrast: opaque fill plus a 1 pt border (DESIGN §10).
                if let width = design.controlBorderWidth {
                    shape.strokeBorder(Tokens.Palette.hairline, lineWidth: width)
                }
            }
            .focusRing(shape, isFocused: isFocused)
            .scaleEffect(configuration.isPressed
                ? Tokens.Motion.scale(Tokens.Motion.pressScale, reduceMotion: design.reduceMotion)
                : 1)
            .animation(Tokens.Motion.press(reduceMotion: design.reduceMotion), value: configuration.isPressed)
            .animation(Tokens.Motion.quick(reduceMotion: design.reduceMotion), value: isHovering)
    }

    private func background(pressed: Bool) -> Color {
        if pressed { return palette.pressed }
        return isHovering ? palette.hover : palette.normal
    }
}

/// A 1 px `color.hairline` rule — one **device** pixel on the screen it is
/// drawn on, which is why it reads the design context rather than the main
/// screen (`DesignContext.hairline`).
struct HairlineDivider: View {
    var body: some View {
        DesignContextBox { design in
            Rectangle()
                .fill(Tokens.Palette.hairline)
                .frame(height: design.hairline)
        }
    }
}

/// Glint's own spark glyph: `GlintMark`, flat and white, on chrome.
///
/// **Round three, the owner's item 2.** This used to draw the SF Symbol
/// `sparkle`, which meant v1 shipped two different spark marks a second apart.
/// It is the same `GlintMark` path the menu-bar image, the Welcome badge and
/// the app icon draw, so none of them can drift — since M10a the G3·2b orbit
/// (`MarkGeometry`).
///
/// **M10a: one ink** (`SparkIcon.markOnChrome`), strictly monochrome: white on
/// the spark's darkened plate; in the capsule, white where the popover's
/// chrome is dark and graphite where it is light, until M10a's glass draws it
/// dark (`chrome`). The Solitaire crystal's body, specular core and dispersion
/// retired with it.
/// The mark draws the optical size of its width on the screen it is on
/// (`MarkOptics`): on a 1x screen its stroke thickens and its gap widens.
///
/// It sits on the spark's glass plate in `SparkWindow` and at the trailing
/// edge of the prompt capsule. Both go through this view, so there is one
/// place to check. (`standalone` is what this view offers a bare mark laid
/// directly on the user's content; the demo harness is what still shows it.)
public struct SparkGlyph: View {
    /// The glyph's frame — 18 pt in the spark window (`SparkIcon.markFraction`
    /// of the 24 pt plate), 16 pt in the capsule (DESIGN §6.2, §6.5). The mark
    /// fills its width.
    public let size: CGFloat
    /// Draws the `color.spark.contour` hairline and `elevation.spark`, which
    /// the free-standing spark needs and the in-capsule glyph does not
    /// (DESIGN §6.2).
    public let standalone: Bool
    /// Runs the thinking shimmer: a band sweeping across the mark on a 1.6 s
    /// loop (DESIGN §7.1). The caller owns the 150 ms start delay and stops it
    /// at the first delta.
    ///
    /// The phase is taken from a `TimelineView(.animation)` clock rather than
    /// from an animated `@State`: a state value driving a derived modifier
    /// whose endpoints coincide (sin 0 = sin 2π) animates from a value to
    /// itself, which is motionless.
    public let shimmering: Bool
    /// Forces a design context for this glyph alone: `DesignContextOverride`
    /// is process-wide, so
    /// anything that has to show two appearances at once — or a test that has
    /// to render Increase Contrast or Reduce Motion without leaking that choice
    /// into every other test rendering in parallel — cannot use it. Nil in the
    /// app, which reads the live context like every other view.
    public let design: DesignContext?
    /// The surface the glyph sits on, which picks its ink
    /// (`SparkIcon.markOnChrome`): the spark's dark plate, or the popover's
    /// own surface under the capsule.
    public let chrome: SparkIcon.Chrome

    @Environment(\.displayScale) private var displayScale

    public init(
        size: CGFloat,
        standalone: Bool = false,
        shimmering: Bool = false,
        design: DesignContext? = nil,
        on chrome: SparkIcon.Chrome = .sparkPlate
    ) {
        self.size = size
        self.standalone = standalone
        self.shimmering = shimmering
        self.design = design
        self.chrome = chrome
    }

    public var body: some View {
        DesignContextBox { live in
            let design = self.design ?? live
            let mark = GlintMark(displayScale: displayScale)
            ZStack {
                if standalone {
                    // A `shape.hairline` outer contour, so the glyph reads over
                    // light content as `elevation.spark` carries it over dark
                    // (DESIGN §6.2). Not a hue, so §6.3's monochrome rule holds.
                    // A scaled copy of the mark behind the mark is the contour.
                    let hairline = design.hairline
                    mark
                        .fill(Tokens.Palette.sparkContour)
                        .frame(width: size, height: size)
                        .scaleEffect((size + 2 * hairline) / size)
                }
                // The mark, then the sweep: two fills of **one path**, which is
                // what clips the sweep to the mark, so no layer needs a mask.
                ZStack {
                    mark.fill(SparkIcon.markOnChrome(design, on: chrome))
                    // Reduce Motion: no shimmer; the glyph is static at full
                    // opacity and `Thinking…` carries the state (§7.1).
                    if shimmering, !design.reduceMotion {
                        MarkShimmer(sweep: SparkIcon.shimmerSweep(design))
                    }
                }
                .frame(width: size, height: size)
            }
            .frame(width: size, height: size)
            .shadow(
                color: standalone
                    ? .black.opacity(Tokens.Elevation.spark.opacity(dark: design.dark))
                    : .clear,
                radius: Tokens.Elevation.spark.swiftUIRadius,
                x: 0,
                y: Tokens.Elevation.spark.yOffset
            )
            .accessibilityHidden(!standalone)
        }
    }

    /// 0…1 once per `motion.shimmerPeriod`, from the timeline's own clock — so
    /// the loop is real and independent of any view's state.
    nonisolated static func phase(at date: Date) -> Double {
        let periods = date.timeIntervalSinceReferenceDate / Tokens.Motion.shimmerPeriod
        return periods - periods.rounded(.down)
    }

    /// The band's three stops for a phase. The centre travels from before the
    /// leading edge to past the trailing one, so the highlight enters and
    /// leaves rather than appearing in the middle.
    nonisolated static func sweepStops(phase: Double) -> [Gradient.Stop] {
        let halfWidth = 0.3
        let centre = -halfWidth + phase * (1 + 2 * halfWidth)
        func clamped(_ value: Double) -> CGFloat { CGFloat(min(max(value, 0), 1)) }
        return [
            .init(color: .clear, location: clamped(centre - halfWidth)),
            .init(color: .white, location: clamped(centre)),
            .init(color: .clear, location: clamped(centre + halfWidth)),
        ]
    }
}

/// Whether the window a view tree is drawn in is on screen — the popover
/// panel's `PopoverVisibility`, published by `PopoverChrome`.
///
/// A popover dismissed mid-Thinking keeps its hosting view in the hidden
/// panel until the next `show`, and nothing clears the model's `isThinking`
/// until the next turn begins, so the shimmer's per-frame clock went on
/// ticking in a window nobody could see (M6b). `MarkShimmer` pauses its
/// clock on this. The default is true: anything drawn outside a popover —
/// previews, the demo harness, the tests — is on screen as far as it knows.
public struct GlintOnScreenKey: EnvironmentKey {
    public static let defaultValue = true
}

public extension EnvironmentValues {
    var glintOnScreen: Bool {
        get { self[GlintOnScreenKey.self] }
        set { self[GlintOnScreenKey.self] = newValue }
    }
}

/// The thinking shimmer of DESIGN §7.1, drawn on `GlintMark`: a band of `sweep`
/// at `motion.shimmerAmplitude` travelling across the mark once per
/// `motion.shimmerPeriod`.
///
/// **The sweep follows the eye**: leading to trailing across the G
/// (`MarkGeometry.sweep`), the way the light runs along the popover's edge in
/// M10a.
///
/// **`sweep` is a parameter and not `.white`**: the band is the light's far
/// grey (`SparkIcon.shimmerSweep(_:)`), the light turning away and back, which
/// dims a white glyph and lifts a graphite one.
///
/// The phase comes from a `TimelineView(.animation)` clock rather than from an
/// animated `@State`: a state value driving a derived modifier whose endpoints
/// coincide (sin 0 = sin 2π) animates from a value to itself, which is
/// motionless. **Reduce Motion is the caller's gate**, because the substitute is
/// not a slower shimmer but no shimmer at all (§7.1).
struct MarkShimmer: View {
    /// The colour the band is made of.
    let sweep: Color

    /// Whether the window drawing this is on screen (`glintOnScreen`).
    @Environment(\.glintOnScreen) private var onScreen
    @Environment(\.displayScale) private var displayScale

    /// The clock stops while the window is off screen (M6b): a popover
    /// dismissed mid-Thinking keeps this view, and `isThinking`, until its
    /// next session, and a per-frame clock in a hidden window is idle CPU
    /// spent on nothing.
    static func isPaused(onScreen: Bool) -> Bool {
        !onScreen
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: Self.isPaused(onScreen: onScreen))) { context in
            GlintMark(displayScale: displayScale)
                .fill(sweep)
                .opacity(Tokens.Motion.shimmerAmplitude)
                .mask {
                    LinearGradient(
                        stops: SparkGlyph.sweepStops(phase: SparkGlyph.phase(at: context.date)),
                        startPoint: MarkGeometry.sweep.start,
                        endPoint: MarkGeometry.sweep.end
                    )
                }
        }
    }
}

/// The light passing over an act conversation's live line (the owner's motion
/// study, approved 2026-11-12; DESIGN decision 261): `text` in the quiet ink,
/// with a band of the strong ink travelling across its words once per
/// `period`. The second loop the popover draws, beside the thinking shimmer,
/// and held to the same rules: its clock stops while the window is off screen
/// (`MarkShimmer.isPaused`), and **Reduce Motion is the caller's gate** — the
/// substitute is the words, still.
struct TextGlint: View {
    let text: String

    /// The study's 1.9 s sweep.
    static let period: TimeInterval = 1.9

    @Environment(\.glintOnScreen) private var onScreen

    /// Where the band's centre is, from before the first letter to past the
    /// last, at `date`.
    static func phase(at date: Date) -> Double {
        let cycle = date.timeIntervalSinceReferenceDate / period
        return -0.3 + 1.6 * (cycle - cycle.rounded(.down))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: MarkShimmer.isPaused(onScreen: onScreen))) { context in
            let centre = Self.phase(at: context.date)
            Text(verbatim: text)
                .font(Tokens.Typography.result)
                .foregroundStyle(Tokens.Palette.textPrimary)
                .mask {
                    LinearGradient(stops: [
                        .init(color: .clear, location: max(0, centre - 0.15)),
                        .init(color: .black, location: min(1, max(0, centre))),
                        .init(color: .clear, location: min(1, centre + 0.15)),
                    ], startPoint: .leading, endPoint: .trailing)
                }
        }
    }
}
