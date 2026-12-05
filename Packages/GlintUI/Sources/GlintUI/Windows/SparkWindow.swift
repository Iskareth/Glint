//  SparkWindow.swift — the offer to act on the current selection: a 36 pt
//  window holding a 24 pt plate (PLAN §3.2, §4.8, DESIGN §1, §4.2, §6.2, §8.2).
//
//  Everything about this window is a non-intrusiveness rule in disguise:
//
//    · it never becomes key, so the source app keeps the keyboard (DESIGN §3);
//    · it ignores mouse events outside its hit area — the plate grown by
//      `metric.sparkHitTolerance`, 30 pt (`SparkHit`) — so it cannot swallow
//      a click meant for the app underneath;
//    · its surface is a **glass plate** (`SparkGlassPlate`, the popover's own
//      material at the plate's shape, darkened in every appearance for the
//      white mark since M10a; an opaque dark fill under Increase Contrast or
//      Reduce Transparency) with the capsule's glyph inside it
//      (`SparkGlyph`): what is beneath the spark shows through, blurred, and
//      the mark reads over white, black, a colour and a photograph alike (the
//      owner, 2026-10-04);
//    · it removes itself after `autoDismissAfter` — `motion.sparkAutoDismiss`
//      by default, Settings › General's `How long it stays` from M6a — unless
//      the user reaches for it, and that timer is suspended while the pointer
//      is inside the hit area, so a spark the user is pointing at never fades
//      under the pointer (`SparkLifecycle`, DESIGN §7.1).

import AppKit
import GlintCore
import os
import QuartzCore
import SwiftUI

/// Where the spark was asked to appear and where it ended up. The owner's M1
/// report has the spark landing at the far right edge of a Slack window, which
/// is an anchor problem and not a window problem — this is the line that says
/// which. Rectangles only: no selection, prompt or result is ever logged
/// (CLAUDE.md).
///
///     log stream --predicate 'subsystem == "com.iskareth.glint"' --level debug
private let sparkLog = Logger(subsystem: "com.iskareth.glint", category: "ui.spark")

/// Never key, never main, and **never activating**: neither showing the spark
/// nor clicking it may take anything from the source app (DESIGN §3).
///
/// It is an `NSPanel` with `.nonactivatingPanel` for the same reason
/// `PopoverPanel` is, and the distinction is the one this window type exists to
/// get right:
///
///   · `canBecomeKey == false` refuses **keyboard focus**.
///   · `.nonactivatingPanel` refuses **application activation**.
///
/// They are different questions, and only the first was answered here until
/// 2026-09-20. Clicking an ordinary window activates its application even when
/// that window cannot become key and even when the app is `LSUIElement`. So the
/// spark — a 32 pt window whose entire purpose is to be unobtrusive — was
/// making Glint the active application on every click, which is the first entry
/// on DESIGN §3's never-list.
///
/// It also broke insertion, and that is the part worth remembering. The paste
/// path asks "is the source app in front again?" before it posts ⌘V, so it
/// cannot type into the wrong window. With Glint activated and never
/// deactivated, the honest answer was no: the owner's log showed the guard
/// polling 15 times and reporting `wanted pid 52119, saw -1 via no route at
/// all` — every route answered Glint and every one was filtered out as our own
/// pid. Three rounds of review read this file and none caught it, because
/// `canBecomeKey = false` looks exactly like the guard you want; only running
/// it and watching the app activate shows the rest.
public final class SparkWindow: NSPanel {
    override public var canBecomeKey: Bool { false }
    override public var canBecomeMain: Bool { false }
}

/// Clicks land only on the plate: its own 24 pt squircle grown by
/// `metric.sparkHitTolerance` (DESIGN §6.2's `shape.spark` — the hit area is
/// the drawn shape plus 3 pt a side).
///
/// `NSBezierPath` has no continuous-curvature mode, so the hit shape's corners
/// are circular where the drawn plate's are continuous. The two diverge by
/// under 0.1 pt at 30 pt (measured, M6a), and the hit shape contains the plate
/// everywhere, so no click that lands on the plate is ever refused.
final class SparkHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        guard SparkHit.contains(CGPoint(x: local.x - centre.x, y: local.y - centre.y)) else {
            return nil
        }
        return super.hitTest(point)
    }
}

/// The spark's hit area: the badge's own rounded rectangle grown by
/// `metric.sparkHitTolerance`, as arithmetic about the badge's centre.
///
/// Arithmetic rather than `NSBezierPath.contains` because `hitTest` runs on
/// every mouse event that reaches the window, and because a pure function is
/// unit-testable without a window server.
enum SparkHit {
    /// The side of the hit rectangle: the badge plus the tolerance on each
    /// edge.
    static var side: CGFloat {
        Tokens.Shape.sparkDiameter + 2 * Tokens.Metric.sparkHitTolerance
    }

    /// Is a point, expressed **relative to the badge's centre**, inside?
    static func contains(_ point: CGPoint) -> Bool {
        let half = side / 2
        let radius = side * SparkIcon.cornerFraction
        let x = abs(point.x)
        let y = abs(point.y)
        guard x <= half, y <= half else { return false }
        let straight = half - radius
        guard x > straight, y > straight else { return true }
        let dx = x - straight
        let dy = y - straight
        return dx * dx + dy * dy <= radius * radius
    }
}

@MainActor
public final class SparkWindowController {
    private let window: SparkWindow

    /// The window as built by the production path, for the regression test that
    /// pins it non-activating. Read-only and test-only: nothing in the app may
    /// reach past the controller to the window.
    var windowForTesting: SparkWindow { window }
    private var autoDismissTask: Task<Void, Never>?
    private var appearTask: Task<Void, Never>?
    private let hoverState = SparkHoverState()
    /// When the spark goes, as a tested value (`SparkLifecycle`); this class
    /// only runs the timer it asks for.
    private var life = SparkLifecycle()

    /// How long the spark waits for the user before it goes: Settings ›
    /// General's `How long it stays` (`SparkTiming.stay` [Core], D9), set by
    /// `Coordinator.applySparkTiming` [App]. Read when the timer starts, so a
    /// change reaches the next spark and leaves one on screen alone.
    public var autoDismissAfter: Duration = .seconds(Tokens.Motion.sparkAutoDismiss)

    /// The spark was clicked — open the Prompt (DESIGN §4.1).
    public var onActivate: () -> Void = {}
    /// The spark removed itself — its 3 s ran out, or the user acted elsewhere.
    public var onAutoDismiss: () -> Void = {}

    public private(set) var isVisible = false

    /// The active-Space observer, kept for the controller's lifetime — one
    /// per process, like the controller (`App/Coordinator.swift`).
    private var spaceObserver: (any NSObjectProtocol)?

    /// - Parameter spaceChanges: where `activeSpaceDidChangeNotification`
    ///   arrives — `NSWorkspace`'s own centre; a test passes a private one, so
    ///   posting there reaches no other window in the process.
    public init(spaceChanges: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        let side = Tokens.Metric.sparkWindowSide
        window = SparkWindow(
            contentRect: CGRect(x: 0, y: 0, width: side, height: side),
            // `.nonactivatingPanel` is load-bearing, not decoration: without it
            // a click on the spark activates Glint and the source app loses
            // front, which breaks both DESIGN §3 and the insertion guard.
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        // An `NSPanel` defaults to hiding when the app deactivates. The spark
        // belongs to the *source* app's moment, not to ours, and Glint is
        // never active anyway — so it must stay put.
        window.hidesOnDeactivate = false
        window.isFloatingPanel = true
        window.becomesKeyOnlyIfNeeded = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false // `elevation.spark` is drawn on the glyph's alpha.
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.ignoresMouseEvents = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none

        let hover = hoverState
        let view = SparkHostingView(rootView: SparkView(hover: hover, onTap: { [weak self] in
            self?.activate()
        }))
        view.frame = CGRect(x: 0, y: 0, width: side, height: side)
        window.contentView = view

        hoverState.onChange = { [weak self] isHovering in
            self?.hoverChanged(isHovering)
        }

        // A Space change ends the spark (M6b), as it closes the popover
        // (`PopoverPanelController`, DESIGN §8.3 item 9). Through the
        // lifecycle, never a bare `dismiss()`: `.dismiss` is what calls
        // `onAutoDismiss`, and without it the Coordinator's phase would stay
        // at `.spark` for a spark that has gone.
        spaceObserver = spaceChanges.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleSpaceChange() }
        }
    }

    /// The user moved to another Space — a swipe, a full-screen app,
    /// Mission Control — so the spark goes with the selection it was for.
    func handleSpaceChange() {
        run(life.handle(.spaceChanged))
    }

    /// The interface's layout direction, as a token this module can hold.
    ///
    /// `NSApp.userInterfaceLayoutDirection` follows the user's language, and
    /// that is what decides whether a selection *ends* on its right or its
    /// left — which is the side the spark belongs on (DESIGN §8.2).
    static func interfaceDirection() -> LayoutDirectionToken {
        NSApp.userInterfaceLayoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
    }

    /// Places and shows the spark for an anchor (DESIGN §8.2). The window is
    /// ordered front **without** taking key status.
    /// - Parameter layoutDirection: which side of the selection is its *end*.
    ///   `nil` resolves the interface's own, which is the normal case — it was
    ///   a parameter with a left-to-right default that no call site ever
    ///   supplied, so the mirroring was unreachable and its test passed while
    ///   the behaviour never occurred. Tests pass a direction explicitly.
    public func show(anchor: AnchorRect, layoutDirection: LayoutDirectionToken? = nil) {
        let direction = layoutDirection ?? Self.interfaceDirection()
        let frame = Placement.spark(
            anchor: anchor,
            screens: ScreenGeometry.all(),
            pointer: NSEvent.mouseLocation,
            mainScreen: ScreenGeometry.main(),
            layoutDirection: direction
        )
        sparkLog.debug("""
        spark show anchor=\(anchor.rect.debugDescription, privacy: .public) \
        source=\(String(describing: anchor.source), privacy: .public) \
        frame=\(frame.debugDescription, privacy: .public)
        """)
        window.setFrame(frame, display: false)
        // Armed at alpha 0 and faded in by the window, not by SwiftUI: the
        // plate is glass, and an `.opacity` over an `NSVisualEffectView`
        // composites it offscreen, where the blur loses what is behind the
        // window (Materials.swift). The mark inside still springs in on its own.
        WindowFade.arm(window)

        // The appear spring runs on **every** spark, not just the first. The
        // hosting view is built once and kept, and `onAppear` does not fire
        // again when the window is ordered in — so the animation is driven by
        // `isVisible`, reset here without animating and set on the next turn of
        // the run loop, with a render in between for the spring to start from.
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
            hoverState.isVisible = false
            // `isHovering` has to be reset here too, and it is the flag that
            // never was. A spark can be dismissed while the pointer is inside
            // it — the user rests the pointer on it and then types, scrolls or
            // switches app, all of which the coordinator turns into
            // `dismiss()` — and SwiftUI does not reliably deliver
            // `onHover(false)` for a tracking area whose window is being
            // ordered out. The flag stayed true, so the *next* spark, somewhere
            // else entirely with the pointer nowhere near it, came up at the
            // hover scale and stayed there until the user entered and left it.
            // A pointer genuinely over the new spark gets `onHover(true)` again
            // when the window is ordered in, so nothing is lost.
            //
            // Before `isVisible = true` below, so `hoverChanged`'s
            // `else if isVisible` branch stays inert; `restartAutoDismiss()` at
            // the end of `show` runs unconditionally either way.
            hoverState.isHovering = false
        }
        window.orderFrontRegardless()
        window.displayIfNeeded()
        WindowFade.in(window)
        isVisible = true
        appearTask?.cancel()
        appearTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self, isVisible else { return }
            hoverState.isVisible = true
        }
        run(life.handle(.shown(pointer: NSEvent.mouseLocation)))
    }

    /// The user acted in another app — a key, a click or a scroll — so the
    /// spark goes (PLAN §3.2). `Coordinator` forwards it from
    /// `SelectionObserver`.
    public func attentionMovedAway() {
        run(life.handle(.attentionElsewhere))
    }

    /// The lifecycle's `.shown` without a window: what `show(anchor:)` tells
    /// `SparkLifecycle`, for the tests that drive the controller's own
    /// observers without ordering anything on screen.
    func noteShownForTesting(pointer: CGPoint) {
        isVisible = true
        run(life.handle(.shown(pointer: pointer)))
    }

    /// Fades the spark out over `motion.fade` and orders the window out — the
    /// auto-fade and an ordinary dismissal (DESIGN §7.1).
    public func dismiss() {
        fadeOut(duration: Tokens.Motion.fadeDuration)
    }

    /// The spark → popover morph: opacity → 0 over 120 ms, starting on the same
    /// frame the panel scales in from the spark's centre (DESIGN §7.1). 40 ms
    /// faster than a dismissal, so the two windows read as one object.
    public func dismissForMorph() {
        fadeOut(duration: Tokens.Motion.morphSparkFadeDuration)
    }

    private func fadeOut(duration: TimeInterval) {
        guard isVisible else { return }
        isVisible = false
        life.end()
        autoDismissTask?.cancel()
        autoDismissTask = nil
        appearTask?.cancel()
        appearTask = nil
        // `isVisible` stays true for the glyph until the window has gone: the
        // auto-fade is opacity-only with no scale (DESIGN §7.1), so the glyph
        // must not snap back to its appear state under the fade.
        WindowFade.out(
            window,
            duration: duration,
            cancelled: { [weak self] in self?.isVisible == true },
            completion: { [weak self] in
                guard let self, !isVisible else { return }
                var reset = Transaction()
                reset.disablesAnimations = true
                withTransaction(reset) {
                    self.hoverState.isVisible = false
                    // The window has gone; whatever the pointer was over, it is
                    // not this (see `show`).
                    self.hoverState.isHovering = false
                }
            }
        )
    }

    /// The spark's current frame, so the panel can morph out of it
    /// (DESIGN §7.1).
    public var frame: CGRect { window.frame }

    private func activate() {
        run(life.handle(.activated))
        onActivate()
    }

    private func hoverChanged(_ isHovering: Bool) {
        run(life.handle(isHovering ? .hoverBegan(pointer: NSEvent.mouseLocation) : .hoverEnded))
    }

    /// Does what `SparkLifecycle` decided.
    private func run(_ action: SparkLifecycle.Action) {
        switch action {
        case .startTimer:
            autoDismissTask?.cancel()
            autoDismissTask = Task { @MainActor [weak self, autoDismissAfter] in
                try? await Task.sleep(for: autoDismissAfter)
                guard !Task.isCancelled, let self, isVisible else { return }
                run(life.handle(.timerFired(hovering: hoverState.isHovering,
                                            pointer: NSEvent.mouseLocation)))
            }
        case .cancelTimer:
            autoDismissTask?.cancel()
            autoDismissTask = nil
        case .dismiss:
            dismiss()
            onAutoDismiss()
        case .nothing:
            break
        }
    }
}

/// Hover and visibility, shared between the controller and the SwiftUI glyph.
@MainActor
@Observable
final class SparkHoverState {
    var isHovering = false {
        didSet {
            guard isHovering != oldValue else { return }
            onChange?(isHovering)
        }
    }

    var isVisible = false
    @ObservationIgnored var onChange: ((Bool) -> Void)?
}

/// The spark: a **glass plate** with the mark inside (PLAN §3.2, the owner,
/// 2026-10-04: "a glass effect … so in case there is something beneath the icon,
/// then it gets blurred a little bit … instead of having this black background").
///
/// **Only the mark moves.** The plate is an `NSVisualEffectView` blending behind
/// the window, and a SwiftUI `.opacity`, `.scaleEffect` or `.shadow` over it
/// would composite it offscreen, where the window server's backdrop is not
/// available and the blur goes flat — the M1 popover's "glass sometimes works and
/// sometimes doesn't" (Materials.swift). So the plate appears and leaves with the
/// window's alpha (`WindowFade.in` / `out`), and the mark carries the spring —
/// scale 0.6 → 1 on appear, 1.06 on hover (DESIGN §7.1).
///
/// The mark is `SparkGlyph`, the capsule's own glyph, white on the plate's
/// darkened glass (`SparkIcon.markOnChrome`, `SparkPlateTint`).
///
/// The appear animation is driven by `hover.isVisible`, not by `onAppear`: the
/// controller builds this view once and only orders its window in and out,
/// which fires `onAppear` exactly once per process — so a `@State` flag would
/// latch after the first spark and every later one would pop in at full size.
struct SparkView: View {
    @Bindable var hover: SparkHoverState
    let onTap: () -> Void

    private var appeared: Bool { hover.isVisible }

    var body: some View {
        DesignContextBox { design in
            ZStack {
                SparkGlassPlate(side: Tokens.Shape.sparkDiameter)
                SparkGlyph(size: Tokens.Shape.sparkDiameter * SparkIcon.markFraction)
                    .opacity(appeared ? 1 : 0)
                    .scaleEffect(scale(reduceMotion: design.reduceMotion))
                    .animation(appearAnimation(reduceMotion: design.reduceMotion), value: hover.isVisible)
                    .animation(Tokens.Motion.quick(reduceMotion: design.reduceMotion), value: hover.isHovering)
            }
            .frame(
                width: Tokens.Metric.sparkWindowSide,
                height: Tokens.Metric.sparkWindowSide
            )
            .contentShape(
                Self.hitShape.inset(by: (Tokens.Metric.sparkWindowSide - SparkHit.side) / 2)
            )
            .onHover { hover.isHovering = $0 }
            .onTapGesture(perform: onTap)
            .accessibilityElement()
            .accessibilityLabel(Copy.AXLabel.spark)
            .accessibilityHint(Copy.AXLabel.sparkHint)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, onTap)
        }
    }

    /// SwiftUI's half of the spark's hit area: the plate's own outline at the
    /// hit area's 30 pt (`SparkHit.side`), centred in the 36 pt window by the
    /// inset above. The window's `hitTest` is the other half
    /// (`SparkHit.contains`); the two outlines differ by under 0.1 pt
    /// (DESIGN §6.2).
    static var hitShape: RoundedRectangle {
        SparkIcon.plateShape(side: SparkHit.side)
    }

    private func scale(reduceMotion: Bool) -> CGFloat {
        guard appeared else {
            return Tokens.Motion.scale(Tokens.Motion.sparkAppearScale, reduceMotion: reduceMotion)
        }
        guard hover.isHovering else { return 1 }
        return Tokens.Motion.scale(Tokens.Motion.sparkHoverScale, reduceMotion: reduceMotion)
    }

    /// Reduce Motion: the mark fades in over 120 ms with no scale (DESIGN §7.1).
    private func appearAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? Tokens.Motion.quick : Tokens.Motion.spring
    }
}

/// The spark's plate: the popover's own material at the badge's shape, with
/// its hairline and `elevation.spark` drawn on the material's layer — the same
/// three pieces, in the same order, as `PopoverSurface`, so the spark and the
/// popover it opens are one kind of glass — and **darkened** in every
/// appearance (`SparkPlateTint`: `SparkIcon.plateDarkening` of black over the
/// material), because the mark on it is white (DESIGN decision 344).
///
/// Increase Contrast and Reduce Transparency get an opaque substitute, as the
/// popover does (DESIGN §10) — but a dark one, `SparkIcon.opaquePlate`, where
/// the popover's is the window background: white on the light window
/// background would measure 1.2:1.
struct SparkGlassPlate: View {
    let side: CGFloat

    /// The plate's outline: `SparkIcon.plateShape`, stated there once, so the
    /// plate drawn and the area hit-tested cannot disagree (K2).
    var shape: RoundedRectangle { SparkIcon.plateShape(side: side) }

    /// The material's mask radius — the plate's own corner. The mask is
    /// AppKit's (`VisualEffectBackground`), whose corner is circular where the
    /// hairline drawn over it is continuous; at 4.32 pt the two differ by a
    /// fraction of a pixel, and the radius is the outline's either way.
    var materialCornerRadius: CGFloat { shape.cornerSize.width }

    var body: some View {
        DesignContextBox { design in
            let shape = self.shape
            Group {
                if design.opaqueChrome {
                    SparkPlateTint(side: side, design: design)
                        .overlay { shape.strokeBorder(Tokens.Palette.hairline, lineWidth: 1) }
                        .shadow(
                            color: .black.opacity(Tokens.Elevation.spark.opacity(dark: design.dark)),
                            radius: Tokens.Elevation.spark.swiftUIRadius,
                            x: 0,
                            y: Tokens.Elevation.spark.yOffset
                        )
                } else {
                    VisualEffectBackground(
                        material: Tokens.Palette.material(dark: design.dark),
                        cornerRadius: materialCornerRadius,
                        shadow: Tokens.Elevation.spark,
                        dark: design.dark
                    )
                    .overlay { SparkPlateTint(side: side, design: design) }
                    .overlay { shape.strokeBorder(Tokens.Palette.hairline, lineWidth: design.hairline) }
                }
            }
            .frame(width: side, height: side)
        }
    }
}
