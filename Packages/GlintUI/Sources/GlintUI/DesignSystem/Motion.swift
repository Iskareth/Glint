//  Motion.swift — docs/DESIGN.md §7, and the Reduce Motion substitute for each.
//
//  One spring for everything that appears or grows. Nothing bounces, nothing
//  overshoots visibly, nothing loops except the thinking shimmer (DESIGN §7).
//
//  Two rules from DESIGN §7.2 are structural and are why this file exists
//  rather than a scatter of `.animation(...)` calls:
//
//    1. `accessibilityDisplayShouldReduceMotion` is read **at animation time**,
//       not cached at launch, and its change notification is observed. That is
//       `AccessibilityPreferences` below.
//    2. Every animated value has a named substitute, so a view asks for
//       `Tokens.Motion.appear(reduceMotion:)` and never branches by itself.

import AppKit
import GlintCore
import SwiftUI

public extension Tokens {
    enum Motion {
        /// `.spring(response: 0.32, dampingFraction: 0.82)`, written in the
        /// newer spelling (`bounce = 1 − dampingFraction`). DESIGN §7: "Use one
        /// spelling project-wide" — this one.
        public static let springDuration: TimeInterval = 0.32
        public static let springBounce: Double = 0.18
        public static var springDampingFraction: Double { 1 - springBounce }

        public static let spring: Animation = .spring(duration: springDuration, bounce: springBounce)

        /// 160 ms ease-out.
        public static let fadeDuration: TimeInterval = 0.16
        public static let fade: Animation = .easeOut(duration: fadeDuration)
        /// 120 ms ease-out — the per-delta reveal in the result area.
        public static let chunkDuration: TimeInterval = 0.12
        public static let chunk: Animation = .easeOut(duration: chunkDuration)
        /// 120 ms ease-out — hover and cross-fades.
        public static let quickDuration: TimeInterval = 0.12
        public static let quick: Animation = .easeOut(duration: quickDuration)
        /// 100 ms ease-out — press.
        public static let pressDuration: TimeInterval = 0.10
        public static let press: Animation = .easeOut(duration: pressDuration)
        /// The chip and button press scale (DESIGN §7.1, chip press).
        public static let pressScale: CGFloat = 0.97

        /// A delay, not an animation: the pointer rest required after a
        /// selection gesture before the spark may appear (DESIGN §7,
        /// PLAN §3.2). A *rest* is no pointer movement exceeding
        /// `sparkDwellTolerance`; anything larger restarts the timer from 0.
        public static let sparkDwell: TimeInterval = 0.300
        public static let sparkDwellTolerance: CGFloat = 2

        /// The spark removes itself after this long without interaction
        /// (PLAN §3.2; the owner, 2026-10-04: "if I haven't interacted with the
        /// Glint icon within the first three seconds … it should disappear" —
        /// it was 6 s). Moving onto the spark holds it; a pointer that was
        /// already resting there when it appeared does not (`SparkLifecycle`).
        public static let sparkAutoDismiss: TimeInterval = 3
        /// A notice surface removes itself after this long (DESIGN §3).
        public static let noticeAutoDismiss: TimeInterval = 2.5
        /// After an apply, the spark is suppressed for this long and for the
        /// replaced range (DESIGN §3).
        public static let postApplySparkSuppression: TimeInterval = 0.8

        // Spark appear / hover (DESIGN §7.1).
        //
        // **The two opacities are drawn by nothing** (M6b): the spark the
        // owner approved on 2026-10-04 appears at full opacity and hovers by
        // scale alone, so under Reduce Motion its hover shows nothing. DESIGN
        // §7.1 records the difference on both rows and OWNER-CHECKS 234 asks
        // him to choose; the tokens stay until he does
        // (`theShippedSparkRestsAtFullOpacity`).
        public static let sparkRestingOpacity: Double = 0.65
        public static let sparkHoverOpacity: Double = 1.0
        public static let sparkAppearScale: CGFloat = 0.6
        public static let sparkHoverScale: CGFloat = 1.06

        // Spark → popover morph (DESIGN §7.1).
        public static let morphSparkFadeDuration: TimeInterval = 0.12
        /// M10a: the bar opens from 105 % (Spotlight's open, the owner's
        /// recording; `Spotlight.openStartScale`), where M1's popover grew
        /// from 92 %.
        public static let panelAppearScale: CGFloat = Spotlight.openStartScale

        /// The popover's **one** opening: the spark → popover morph, and the
        /// no-spark opening the hotkey path gets (DESIGN §7.1, rows 4 and 5).
        ///
        /// It has two owners — the window's alpha 0 → 1, run by
        /// `PopoverPanelController.fadeIn()`, and the panel's scale
        /// `panelAppearScale` → 1, run by SwiftUI — and DESIGN §7.1 says "both
        /// start on the same frame". They must also end on one, so both take
        /// their timing from here rather than branching on Reduce Motion
        /// themselves.
        ///
        /// Reduce Motion's substitute is **not** nil, unlike `appear`: §7.1
        /// asks for a 120 ms cross-fade "at final size and position", so the
        /// animation stays and it is the *scale* that goes —
        /// `Motion.scale(_:reduceMotion:)` returns 1 for the start scale.
        ///
        /// M10a: Spotlight's open — 130 ms on the study's curve, settling from
        /// 105 % while the window's alpha fades in (`Spotlight.openDuration`);
        /// Reduce Motion's 120 ms cross-fade at final size stays.
        public static func opening(reduceMotion: Bool) -> Animation {
            reduceMotion ? quick : .timingCurve(0.2, 0.8, 0.2, 1, duration: Spotlight.openDuration)
        }

        /// The same duration as a number, for the `NSAnimationContext` half.
        public static func openingDuration(reduceMotion: Bool) -> TimeInterval {
            reduceMotion ? quickDuration : Spotlight.openDuration
        }

        // Thinking shimmer (DESIGN §7.1): 1.6 s linear loop, ±8 % luminance,
        // starting ~150 ms after send, running only until the first delta.
        public static let shimmerPeriod: TimeInterval = 1.6
        public static let shimmerAmplitude: Double = 0.08
        public static let shimmerStartDelay: TimeInterval = 0.15

        /// Skip the per-delta reveal above this rate (DESIGN §7.1).
        public static let chunkFadeMaxDeltasPerSecond = 20

        /// No delta within this long of sending — or after the last one — ends
        /// the turn in Error (DESIGN §4.2). Owned by `Coordinator`; named here
        /// because the status line's copy depends on it.
        public static let noDeltaTimeout: TimeInterval = 20

        // MARK: Reduce Motion substitutes

        /// Appear / morph / grow. Reduce Motion: no spring, value set on the
        /// same frame (DESIGN §7.1).
        public static func appear(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : spring
        }

        /// A fade is not motion, so it survives Reduce Motion unchanged
        /// (DESIGN §7.1, spark auto-fade and dismissal rows).
        public static func fade(reduceMotion _: Bool) -> Animation? { fade }

        /// Hover. Reduce Motion keeps the opacity change and drops the scale —
        /// callers use `scale(reduceMotion:)` for that half. This deliberately
        /// ignores its argument, so it is **not** the function for the three
        /// structural cross-fades below.
        public static func quick(reduceMotion _: Bool) -> Animation? { quick }

        /// The three structural cross-fades of DESIGN §7.1 — Prompt →
        /// Streaming, the turn boundary, and the chip row coming back. Their
        /// Reduce Motion substitutes are explicit: "No fades; chips removed,
        /// capsule and window set to their new heights on the same frame" and
        /// "No cross-fade". So unlike `quick(reduceMotion:)` this returns nil.
        public static func crossFade(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : quick
        }

        /// Chip press: background change only under Reduce Motion.
        public static func press(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : press
        }

        /// The scale component of any animation, which Reduce Motion removes
        /// entirely (spark appear, spark hover, panel morph, chip press).
        public static func scale(_ value: CGFloat, reduceMotion: Bool) -> CGFloat {
            reduceMotion ? 1 : value
        }

        /// The chunk reveal. Reduce Motion: text appears at full opacity.
        public static func chunk(reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : chunk
        }
    }
}

// MARK: - Accessibility preferences

/// The three system settings the design reacts to, read live and observed.
///
/// DESIGN §7.2: `accessibilityDisplayShouldReduceMotion` is read at animation
/// time, not cached at launch, and the app observes its change notification.
/// `NSWorkspace` posts one notification for all of them.
///
/// Reduce Transparency is treated exactly as Increase Contrast (DESIGN §10).
@MainActor
@Observable
public final class AccessibilityPreferences {
    public private(set) var reduceMotion: Bool
    public private(set) var increaseContrast: Bool
    public private(set) var reduceTransparency: Bool

    /// Increase Contrast and Reduce Transparency both mean: opaque background,
    /// heavier hairline, opaque controls, flat accent instead of the gradient.
    public var wantsOpaqueChrome: Bool {
        Self.wantsOpaqueChrome(increaseContrast: increaseContrast, reduceTransparency: reduceTransparency)
    }

    /// The rule, as a value: either setting makes the chrome opaque (DESIGN
    /// §10). **The one source for the companion window's root and its kit**
    /// (the M6b review): the root asks it through
    /// `CompanionWindowChrome.design`, which App calls with NSWorkspace's
    /// settings, and the kit through `shared`'s `wantsOpaqueChrome`, which
    /// `DesignContextBox` reads — so the two cannot drift apart, as a root
    /// that ORed the settings by hand in App could.
    public nonisolated static func wantsOpaqueChrome(increaseContrast: Bool, reduceTransparency: Bool) -> Bool {
        increaseContrast || reduceTransparency
    }

    private var observer: (any NSObjectProtocol)?

    /// The live instance. Views take it from the environment; the windows take
    /// it from here.
    public static let shared = AccessibilityPreferences()

    public init(reduceMotion: Bool, increaseContrast: Bool, reduceTransparency: Bool) {
        self.reduceMotion = reduceMotion
        self.increaseContrast = increaseContrast
        self.reduceTransparency = reduceTransparency
    }

    private init() {
        let workspace = NSWorkspace.shared
        reduceMotion = workspace.accessibilityDisplayShouldReduceMotion
        increaseContrast = workspace.accessibilityDisplayShouldIncreaseContrast
        reduceTransparency = workspace.accessibilityDisplayShouldReduceTransparency
        observer = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    // No `deinit` unregistration: only the private initialiser registers an
    // observer and it belongs to `shared`, which lives for the process. The
    // public initialiser is the test and preview seam and observes nothing.

    /// Re-reads the three settings. Called from the change notification, and
    /// available to tests and previews.
    public func refresh() {
        let workspace = NSWorkspace.shared
        reduceMotion = workspace.accessibilityDisplayShouldReduceMotion
        increaseContrast = workspace.accessibilityDisplayShouldIncreaseContrast
        reduceTransparency = workspace.accessibilityDisplayShouldReduceTransparency
    }
}

/// The same three settings as seen from inside a SwiftUI view, plus the
/// appearance.
///
/// SwiftUI already re-renders a view when any of these change, so views read
/// them from the environment rather than from `AccessibilityPreferences` — that
/// class exists for the AppKit halves (the windows, the result text view) where
/// there is no environment to read.
public struct DesignContext: Sendable, Equatable {
    public let reduceMotion: Bool
    /// Increase Contrast or Reduce Transparency: opaque chrome, heavier
    /// hairline, opaque controls, flat accent instead of the gradient
    /// (DESIGN §10).
    public let opaqueChrome: Bool
    public let dark: Bool
    /// One device pixel, in points, **on the screen this view is drawn on**.
    ///
    /// `shape.hairline` is defined as `1 / backingScaleFactor`, so it is a
    /// property of a screen and not a constant — and it was being read from
    /// `NSScreen.main`, which is the screen holding the *key window*. A popover
    /// anchored on a 1× external display while a 2× built-in display was main
    /// therefore stroked its border at 0.5 pt: half a device pixel, which the
    /// compositor renders as a washed-out line or none at all. It also reached
    /// `PopoverLayout.height`, where two dividers of 0.5 pt instead of 1 pt
    /// make the arithmetic disagree with the drawing.
    public let hairline: CGFloat
    /// Glint's own text size (M10a, Settings › Appearance, ⌘−/⌘+/⌘0):
    /// `PopoverLayout.scaled(_:by:)` multiplies the popover's type and the
    /// rows that hold it by its factor. 100 % unless set.
    public let textScale: TextScale
    /// How clear the glass is (M10a): the even black tint over the whole
    /// glass (`GlassDarkening.glassOpacity`). Nothing is drawn behind text or
    /// icons. Opaque chrome overrides it.
    public let glassClearness: GlassClearness

    public init(reduceMotion: Bool, opaqueChrome: Bool, dark: Bool, hairline: CGFloat = 1,
                textScale: TextScale = .standard, glassClearness: GlassClearness = .default)
    {
        self.reduceMotion = reduceMotion
        self.opaqueChrome = opaqueChrome
        self.dark = dark
        self.hairline = hairline
        self.textScale = textScale
        self.glassClearness = glassClearness
    }

    /// The black laid evenly over the whole glass at this step — none under
    /// opaque chrome, whose surface is solid.
    public var glassTint: Double {
        opaqueChrome ? 0 : GlassDarkening.glassOpacity(glassClearness)
    }

    /// The mark's ink. **Flat white on dark chrome, `labelColor` on light**
    /// since M10a retired the violet → sky signature (strictly monochrome;
    /// `Tokens.Palette.mark`). The API stays for the glyph's drawing
    /// (`SparkIcon.markOnChrome`), which lane L redraws.
    public var signature: AnyShapeStyle {
        AnyShapeStyle(Tokens.Palette.mark(dark: dark))
    }

    /// The 1 pt `color.hairline` border a chip or a button gains under
    /// opaque chrome, or none (DESIGN §10).
    public var controlBorderWidth: CGFloat? {
        opaqueChrome ? 1 : nil
    }

    /// The popover's inset stroke: 1 pt under opaque chrome, one device
    /// pixel on the glass (DESIGN §10, §6.2).
    public var surfaceStrokeWidth: CGFloat {
        opaqueChrome ? 1 : hairline
    }

    /// Whether a view's chrome goes opaque: Reduce Transparency or Increase
    /// Contrast as SwiftUI's environment reports them, **or** as the system
    /// reports them (`AccessibilityPreferences.wantsOpaqueChrome`).
    ///
    /// The second source is the companion window's (M6b). Its root decides
    /// from `NSWorkspace` and goes opaque under either setting
    /// (`CompanionWindowChrome.design`, by the rule `system` comes from:
    /// `AccessibilityPreferences.wantsOpaqueChrome(increaseContrast:reduceTransparency:)`),
    /// while the kit inside decided from the environment alone — and the window is forced to `.darkAqua`, which is
    /// not the high-contrast appearance, so `colorSchemeContrast` may not say
    /// `.increased` there with Increase Contrast on (unverified on screen;
    /// OWNER-CHECKS 129). The kit would then draw glass-tuned panels over an
    /// opaque root. Asking the system as well makes the two agree. The
    /// popover is forced to `.darkAqua` too from M10a (`PopoverPanelController`),
    /// so the same holds there.
    public static func wantsOpaqueChrome(
        reduceTransparency: Bool,
        increasedContrast: Bool,
        system: Bool
    ) -> Bool {
        reduceTransparency || increasedContrast || system
    }
}

/// One device pixel in points, for the screen the view tree is placed on.
///
/// Set by the window controllers from the placement's own screen, because a
/// view cannot ask which display it is on — `NSScreen.main` answers a different
/// question (which screen has the key window) and was the bug this replaces.
/// The default suits a single 1× display and the previews.
/// `nil` means **nobody said**, which is not the same as 1.
///
/// A default of 1 looked harmless and was not: on a 2× display the main screen
/// gives 0.5, so every view outside a popover — previews, the demo harness, the
/// tests — started drawing 1 pt rules while `PopoverLayout`'s arithmetic still
/// used 0.5, and the two disagreed by a pixel per divider. Falling back to the
/// main screen keeps the old behaviour exactly wherever the value is not set,
/// and the only place that sets it is the panel, from its own placement.
public struct GlintHairlineKey: EnvironmentKey {
    public static let defaultValue: CGFloat? = nil
}

public extension EnvironmentValues {
    var glintHairline: CGFloat? {
        get { self[GlintHairlineKey.self] }
        set { self[GlintHairlineKey.self] = newValue }
    }
}

/// Glint's own text size, as kept (M10a; Settings › Appearance, ⌘−/⌘+/⌘0),
/// published by the popover's root (`PopoverChrome`) so every
/// `DesignContextBox` below it carries it. 100 % where nobody said.
public struct GlintTextScaleKey: EnvironmentKey {
    public static let defaultValue: TextScale = .standard
}

/// How clear the glass is, as kept (M10a; Settings › Appearance), published
/// the same way. Clear where nobody said.
public struct GlintGlassClearnessKey: EnvironmentKey {
    public static let defaultValue: GlassClearness = .default
}

public extension EnvironmentValues {
    var glintTextScale: TextScale {
        get { self[GlintTextScaleKey.self] }
        set { self[GlintTextScaleKey.self] = newValue }
    }

    var glintGlassClearness: GlassClearness {
        get { self[GlintGlassClearnessKey.self] }
        set { self[GlintGlassClearnessKey.self] = newValue }
    }
}

public extension View {
    /// Publishes the text size and the glass's clearness to the subtree, for
    /// every `DesignContextBox` in it (`DesignContext.textScale`,
    /// `.glassClearness`). The popover's root applies it from the session
    /// (`PopoverChrome`).
    func glintDesign(textScale: TextScale, glassClearness: GlassClearness) -> some View {
        environment(\.glintTextScale, textScale).environment(\.glintGlassClearness, glassClearness)
    }
}

/// Forces a design context regardless of the system settings.
///
/// `accessibilityReduceMotion`, `accessibilityReduceTransparency` and
/// `colorSchemeContrast` are read-only environment values: SwiftUI takes them
/// from the system and a preview cannot inject them. The M1 sign-off has to
/// *look* at the Increase Contrast and Reduce Motion renderings, and the tests
/// have to render them, so this is the one seam that makes them reachable
/// without changing the reviewer's System Settings.
///
/// It is nil in the shipping app; only the demo harness and the tests set it.
public enum DesignContextOverride {
    @MainActor public static var current: DesignContext?
}

/// Reads the live design context inside a view body, so no view branches on an
/// accessibility setting itself.
public struct DesignContextBox<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    @Environment(\.glintHairline) private var hairline
    @Environment(\.glintTextScale) private var textScale
    @Environment(\.glintGlassClearness) private var glassClearness

    private let content: (DesignContext) -> Content

    public init(@ViewBuilder content: @escaping (DesignContext) -> Content) {
        self.content = content
    }

    public var body: some View {
        content(DesignContextOverride.current ?? DesignContext(
            reduceMotion: reduceMotion,
            // The system's answer too, read through the observable so a
            // change re-renders the box (`wantsOpaqueChrome`, M6b).
            opaqueChrome: DesignContext.wantsOpaqueChrome(
                reduceTransparency: reduceTransparency,
                increasedContrast: contrast == .increased,
                system: AccessibilityPreferences.shared.wantsOpaqueChrome
            ),
            dark: scheme == .dark,
            hairline: hairline ?? Tokens.Shape.hairlineForMainScreen,
            textScale: textScale,
            glassClearness: glassClearness
        ))
    }
}

// MARK: - Spring solver

/// The spring `motion.spring` describes, as arithmetic rather than as a
/// SwiftUI `Animation`.
///
/// DESIGN §7.1 (and decision 35) requires the panel's height to be driven by a
/// **per-frame** spring on a display-refresh tick: `setFrame(_:display:animate:)`
/// takes no timing parameters and blocks the main run loop for the whole resize,
/// which would stall delta parsing and typing. So the panel controller owns the
/// spring state and evaluates it each tick — this struct is that evaluation, and
/// being pure it is unit-tested.
public struct SpringSolver: Sendable, Equatable {
    /// `response` in the older SwiftUI spelling: the spring's natural period.
    public let response: Double
    /// `dampingFraction`: 1 is critically damped, below 1 overshoots.
    public let dampingFraction: Double

    public private(set) var value: Double
    public private(set) var velocity: Double
    public private(set) var target: Double

    /// Within this distance *and* this speed of the target, the spring is
    /// finished and the caller can stop ticking.
    public let epsilon: Double

    public init(
        value: Double,
        target: Double? = nil,
        response: Double = Tokens.Motion.springDuration,
        dampingFraction: Double = Tokens.Motion.springDampingFraction,
        epsilon: Double = 0.1
    ) {
        self.value = value
        self.target = target ?? value
        velocity = 0
        self.response = max(response, 0.0001)
        self.dampingFraction = max(dampingFraction, 0.0001)
        self.epsilon = epsilon
    }

    public var isSettled: Bool {
        abs(target - value) <= epsilon && abs(velocity) <= epsilon
    }

    /// Re-targets without losing the current velocity, which is what makes a
    /// stream of coalesced deltas look like one continuous growth.
    public mutating func retarget(_ newTarget: Double) {
        target = newTarget
    }

    /// Snaps to the target and stops — the Reduce Motion path, and the path a
    /// controller takes when the window must be exact (a placement change).
    public mutating func snap(to newTarget: Double) {
        target = newTarget
        value = newTarget
        velocity = 0
    }

    /// Advances by `dt` seconds. Semi-implicit Euler, substepped so a dropped
    /// frame cannot make the spring explode.
    public mutating func advance(by dt: Double) {
        guard dt > 0 else { return }
        let omega = 2 * Double.pi / response
        let maxStep = 1.0 / 240.0
        var remaining = min(dt, 0.25)
        while remaining > 0 {
            let step = min(maxStep, remaining)
            remaining -= step
            let displacement = value - target
            let acceleration = -(omega * omega) * displacement - 2 * dampingFraction * omega * velocity
            velocity += acceleration * step
            value += velocity * step
        }
        if isSettled {
            value = target
            velocity = 0
        }
    }
}
