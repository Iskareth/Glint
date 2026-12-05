//  PopoverPanel.swift — the popover window (PLAN §4.8, DESIGN §4.2, §6.4, §8.3).
//
//  The two mistakes this window type invites, both guarded here:
//
//    · `canBecomeKey` must be overridden to `true`. Without it a
//      `.nonactivatingPanel` never gives SwiftUI text fields key input, and the
//      prompt field silently ignores typing.
//    · A borderless transparent panel draws its shadow **inside** its own frame,
//      so the frame is the visible rect expanded by `metric.shadowMargin`
//      (DESIGN §6.4). Every rectangle in DESIGN §8 is the visible rect; the
//      conversion happens once, here. The margin is click-through: `hitTest`
//      returns nil outside the visible rect, so the invisible border never
//      swallows a click meant for the source app.
//
//  The panel becomes key **without activating the app** — `NSApp.activate` is
//  never called from this path (DESIGN §3).

import AppKit
import os
import QuartzCore
import SwiftUI

/// Numbers only — never a selection, a prompt or a result (CLAUDE.md).
///
///     log stream --predicate 'subsystem == "com.iskareth.glint"' --level debug
private let panelLog = Logger(subsystem: "com.iskareth.glint", category: "ui.popover")

public final class PopoverPanel: NSPanel {
    /// Without this the SwiftUI prompt field never receives input.
    override public var canBecomeKey: Bool { true }
    override public var canBecomeMain: Bool { false }

    /// Returns true when the panel claimed the event (DESIGN §4.3).
    var keyHandler: ((NSEvent) -> Bool)?

    /// The other half of DESIGN §4.3: "Everything else reaches the panel's text
    /// field." When focus is on a chip or a context-line control the field
    /// resigns first responder, so an unclaimed key would otherwise reach
    /// `NSWindow.keyDown`, beep and be discarded. Returns true when the key was
    /// re-delivered to the field.
    var unclaimedKeyHandler: ((NSEvent) -> Bool)?

    override public func keyDown(with event: NSEvent) {
        if keyHandler?(event) == true { return }
        if unclaimedKeyHandler?(event) == true { return }
        super.keyDown(with: event)
    }

    override public func performKeyEquivalent(with event: NSEvent) -> Bool {
        if keyHandler?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    /// A key the prompt field would take for itself but the table claims from
    /// it (M5): ↓ from an empty field into the history (DESIGN decision L21).
    /// A key without ⌘ or ⌃ goes straight to the first responder — the field
    /// — and never past `performKeyEquivalent`, and the field routes only ⏎,
    /// Esc and Tab back to the router (`doCommandBy`); ↓ would move a caret
    /// that has nowhere to go. Returns true when the key was claimed.
    var fieldKeyHandler: ((NSEvent) -> Bool)?

    /// A key-down nothing may see: the rest of a held key whose press acted
    /// (`KeyHold`, the M6b review). Asked first, before the field's claim and
    /// before the window hands the key to its first responder — the field,
    /// or this panel's own `keyDown` — so it holds wherever the press moved
    /// the keyboard. Returns true when the key is dropped.
    var dropsKey: ((NSEvent) -> Bool)?

    /// The pointer moved over the panel while the bar watches for it (M10a:
    /// the beads come out). Watching only — the event goes on as before.
    var mouseMovedHandler: (() -> Void)?

    override public func sendEvent(_ event: NSEvent) {
        if event.type == .mouseMoved { mouseMovedHandler?() }
        if event.type == .keyDown {
            if dropsKey?(event) == true { return }
            if fieldKeyHandler?(event) == true { return }
        }
        super.sendEvent(event)
    }
}

/// Holds the hosting view inset by the shadow margin, and makes that margin
/// click-through (DESIGN §6.4).
final class PanelContentView: NSView {
    /// The visible popover rect, in this view's coordinates.
    var visibleRect2: CGRect = .zero
    /// Where the popover takes clicks inside it (M10a): the bar's row and
    /// each piece of glass in Prompt, in the visible rect's own top-left
    /// space (`PopoverLayout.hitRegions`). A click in a gap between them goes
    /// to the app behind. No closure, or a closure that answers nil — the
    /// card once it has grown — takes the whole visible rect.
    var hitRegions: (() -> [CGRect]?)?

    // There was a `wantsUpdateLayer` override here, with a comment claiming it
    // made the panel's content layer-backed for the `NSVisualEffectView`'s
    // sake. It did nothing: `wantsUpdateLayer` only chooses `updateLayer()`
    // over `draw(_:)` for a view that is *already* layer-backed, and this view
    // implements neither. Layer-backing comes from `wantsLayer`, and the
    // material does not need it from an ancestor — its corner is its own
    // `maskImage` and its shadow its own `shadowPath` (see `Materials.swift`),
    // both on the layer `NSVisualEffectView` keeps for itself.

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard visibleRect2.contains(local) else { return nil }
        if let hitRegions, let regions = hitRegions() {
            // Top-left, y down, from the visible rect's top edge.
            let inside = CGPoint(x: local.x - visibleRect2.minX, y: visibleRect2.maxY - local.y)
            guard Self.regions(regions, contain: inside) else { return nil }
        }
        return super.hitTest(point)
    }

    /// Whether a point is in one of the regions, each grown by the focus
    /// ring's outset so a ring drawn just outside a piece still takes its
    /// click.
    static func regions(_ regions: [CGRect], contain point: CGPoint) -> Bool {
        let outset = Tokens.Shape.focusRingOutset
        return regions.contains { $0.insetBy(dx: -outset, dy: -outset).contains(point) }
    }
}

extension NSView {
    /// The first descendant of a type, depth first. The prompt field lives
    /// inside an `NSHostingView`, which publishes no handle to it.
    func firstDescendant<V: NSView>(of type: V.Type) -> V? {
        for subview in subviews {
            if let match = subview as? V { return match }
            if let match = subview.firstDescendant(of: type) { return match }
        }
        return nil
    }
}

// MARK: - Where the opening grows from (DESIGN §7.1)

/// The popover has exactly **one** opening, and this is its transform origin.
///
/// DESIGN §7.1 gives it in two rows:
///
///   · *Spark → popover morph* — "transform anchor = the spark's centre
///     expressed in panel coordinates". One window cannot
///     `matchedGeometryEffect` into another (PLAN §4.8), so the morph is two
///     windows agreeing on a point, and this is that point.
///   · *Hotkey opens popover (no spark)* — "the placement rectangle's
///     top-centre".
///
/// The second row is written for the **preferred** placement, which is below
/// the anchor: the popover's top edge is then the one facing the text the user
/// is looking at. It is not written for a popover that flipped above the anchor
/// or was placed beside it, where the edge facing the selection is the opposite
/// one — so the no-spark origin follows `PopoverEdge` rather than staying at
/// `.top`. Otherwise the same hotkey press opens from the near edge in one
/// window and from the far edge in the next, which is half of the inconsistency
/// the M1 gate reported ("sometimes it fades in from the left").
///
/// Pure arithmetic with no windows in it, for the same reason `Placement` is:
/// the cases that get this wrong are a flip above the anchor, a clamp at a
/// screen margin and a second display, and none of the three can be put on
/// screen by a test.
enum MorphOrigin {
    /// - Parameters:
    ///   - sparkFrame: the spark **window's** frame in AppKit screen points, or
    ///     nil on the hotkey path, where no spark was ever shown.
    ///   - visibleRect: the **visible** popover rect (never the window frame —
    ///     DESIGN §6.4), in the same screen points. The hosting view's bounds
    ///     are this rectangle, which is what makes a unit point of it correct.
    ///   - edge: which side of the anchor the popover ended up on (DESIGN §8.3).
    static func anchor(sparkFrame: CGRect?, visibleRect: CGRect, edge: PopoverEdge) -> UnitPoint {
        guard visibleRect.width > 0, visibleRect.height > 0 else { return nearEdge(of: edge) }
        // A spark window that was never placed reports an empty — or, worse, a
        // plausible-looking origin-zero — frame. Anchoring the opening there
        // would put it at the bottom-left corner of a popover that is nowhere
        // near it, so the no-spark opening is the honest fallback.
        guard let sparkFrame, sparkFrame.width > 0, sparkFrame.height > 0 else {
            return nearEdge(of: edge)
        }
        let x = (sparkFrame.midX - visibleRect.minX) / visibleRect.width
        // SwiftUI's unit space has y growing downwards; screen points do not.
        // Both rectangles are in the same space, so the subtraction is
        // translation-invariant and a display at a negative origin needs no
        // special case.
        let y = 1 - (sparkFrame.midY - visibleRect.minY) / visibleRect.height
        return UnitPoint(x: clampedUnit(x), y: clampedUnit(y))
    }

    /// The centre of the popover edge that faces the anchor rectangle — the
    /// single deliberate opening for a popover with no spark to grow out of.
    static func nearEdge(of edge: PopoverEdge) -> UnitPoint {
        switch edge {
        case .below: .top // placed below the anchor: its top edge faces the text
        case .above: .bottom
        case .trailing: .leading
        case .leading: .trailing
        }
    }

    /// The origin is clamped into the panel's own bounds on purpose. A
    /// `scaleEffect` about a point outside the view translates it by
    /// `(1 − scale) × distance`: a spark beyond the trailing edge of a
    /// full-line selection sits ~2.4 panel-widths from the panel's centre, and
    /// an unclamped origin would turn `panelAppearScale` (0.92) into a ~70 pt
    /// slide across the user's text. Clamped, the opening still begins at the
    /// corner nearest the spark and no point of the panel travels further than
    /// `(1 − 0.92) × 380 = 30.4 pt` horizontally — pinned in
    /// `theOpeningTransformNeverTravelsFurtherThanTheClampAllows`.
    private static func clampedUnit(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), 1)
    }
}

/// The opening's two animated facts, owned by the controller and read by the
/// SwiftUI chrome.
///
/// It is a controller-owned `@Observable` rather than `@State` + `onAppear` in
/// the view for the reason `SparkWindow` already documents for the spark's
/// appear spring: `onAppear` fires at a moment SwiftUI chooses, and a state
/// change made inside the initial insertion can be coalesced into the same
/// transaction — in which case nothing animates and the opening is the window's
/// alpha fade alone, at final size. That was the other half of the M1 gate
/// report ("sometimes it's just a fade in"). Flipping the flag from here, one
/// run-loop turn after a forced render of the start frame, makes the opening
/// the same every time.
@MainActor
@Observable
final class PopoverOpenState {
    /// `panelAppearScale` while false, 1 while true (DESIGN §7.1).
    var opened = false
    /// The transform origin the scale runs about.
    var origin: UnitPoint = .top
}

/// Whether the panel is on screen, for the SwiftUI tree inside it
/// (`glintOnScreen`) — the popover's counterpart of the companion window's
/// `isCompanionWindowOnScreen`.
///
/// Set by the controller in every path that orders the panel in or out. The
/// one reader today is the thinking shimmer, whose per-frame clock kept
/// ticking in a panel dismissed mid-Thinking (M6b): the hosting view stays in
/// the hidden panel until the next `show`, and the model's `isThinking` stays
/// true until the next turn begins.
@MainActor
@Observable
final class PopoverVisibility {
    var isOnScreen: Bool

    init(isOnScreen: Bool = false) {
        self.isOnScreen = isOnScreen
    }
}

@MainActor
public final class PopoverPanelController: NSObject, NSWindowDelegate {
    public let panel: PopoverPanel
    public let model: SessionModel
    public let router: PopoverKeyRouter

    /// A click outside, a source-app switch, a Space change or a display
    /// change — the panel says which (`DismissReason`), and `Coordinator`
    /// decides what to do about it. Esc reaches it through the key router.
    public var onDismiss: (DismissReason) -> Void = { _ in }

    /// `resignKey` dismissal is suppressed **only** while the panel is
    /// deliberately ordered out and the session must survive: in `Applying`,
    /// to re-show it on a failed verification (ARCHITECTURE §8), and while a
    /// screenshot is drawn (`hideForCapture`).
    public var suppressesResignKeyDismissal = false

    /// Where the panel was when a capture hid it, so it comes back exactly
    /// there (`reshowAfterCapture`).
    private var captureRect: CGRect?
    private var captureEdge: PopoverEdge?

    private let contentView = PanelContentView()
    private var hostingView: NSHostingView<PopoverChrome>?
    /// Internal rather than private so the tests can place the controller
    /// without ordering a panel in (`ActCardSightingAnchorTests`, G1).
    var placement: PopoverPlacement?
    private var spring = PopoverPanelController.growSpring(value: 0)
    private var displayLink: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    /// Internal rather than private, like `contentHeightChanged`, so
    /// `theControllerLetsTheFieldGiveBackLinesMidTurn` can read what the
    /// controller took without putting a panel on screen.
    private(set) var targetHeight: CGFloat = 0
    private var allowsShrinkOnce = true
    /// The follow-up field's line count when `targetHeight` was taken, so a
    /// mid-turn shrink can be told apart as the field giving lines back
    /// (`PopoverLayout.allowsShrink`).
    private var fieldLinesAtTarget = 1
    /// The first height SwiftUI reports after `show` is the popover's real
    /// size; springing to it from the placeholder would animate an opening
    /// that DESIGN §7.1 gives to the morph instead.
    private var hasMeasuredHeight = false
    private var spaceObserver: (any NSObjectProtocol)?
    private var screenObserver: (any NSObjectProtocol)?
    /// Incremented on every show. `hide()`'s fade consults it on completion, so
    /// a panel re-shown inside the 160 ms fade — the documented failed-paste
    /// recovery, where a warm AX read lands in well under a millisecond — is not
    /// ordered out from under the user along with the only `Paste` button.
    private var showToken = 0
    /// The opening's scale and its origin, reset before the panel is ordered in
    /// and flipped one run-loop turn later (see `PopoverOpenState`).
    ///
    /// Internal rather than private for the same reason as `fadeToken`: it is
    /// the third lifetime interlock in this file — `openTask` is cancelled by
    /// `hide()`, `hideImmediately()`, `invalidate()` and `beginOpening()` — and
    /// `aDismissalNeverLeavesTheOpeningArmed` pins it without putting a panel
    /// on screen.
    let openState = PopoverOpenState()
    /// On screen or not, for the tree inside (`PopoverVisibility`). Internal
    /// so `theShimmerStopsInAHiddenPopover` can read every hide path without
    /// putting a panel on screen.
    let visibility = PopoverVisibility()
    /// The spark frame this opening is morphing out of, kept so the origin can
    /// be recomputed when the first measured height moves the visible rect the
    /// unit point was taken against.
    private var morphSparkFrame: CGRect?
    private var openTask: Task<Void, Never>?
    /// Incremented by **every** transition the opening fade must not outlive —
    /// including `hide()`, which `showToken` deliberately does not touch.
    /// Without it, a dismissal 160 ms into a 320 ms opening (Esc, a click
    /// outside, `resignKey`, or the Applied fade DESIGN §7.1 runs before the
    /// paste is posted) was overtaken by `fadeIn`'s belt: alpha snapped back to
    /// 1 mid-fade and the panel flashed at full opacity before being ordered
    /// out — on the insertion path, over the source app.
    ///
    /// Internal rather than private so `theOpeningFadesBeltIsCancelledByADismissal`
    /// can pin the interlock without putting a panel on screen.
    private(set) var fadeToken = 0

    private var reduceMotion: Bool { AccessibilityPreferences.shared.reduceMotion }

    public init(model: SessionModel) {
        self.model = model
        router = PopoverKeyRouter(model: model)
        panel = PopoverPanel(
            contentRect: CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: 149),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        // Glint is never the active app — the panel is non-activating by rule
        // (DESIGN §3) — and AppKit shows no tooltip in an inactive app's
        // windows unless told to. Without this the paste notice's explanation
        // (DESIGN §9.4) could never appear.
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // **Always dark from M10a**, as the companion is (the seam review's
        // finding): the glass is dark — an even black tint — and its inks
        // white and #C7C7C7 in either system appearance, so every dynamic
        // token in the panel (the focus ring, the text selection, the label
        // colours, the mark) resolves for dark. A light glass with dark text
        // in light mode is the fallback the owner is asked about, never
        // assumed (2026-11-23; OWNER-CHECKS 639). As in the companion, the
        // opaque surface under Increase Contrast and Reduce Transparency is
        // also asked of the system (`DesignContext.wantsOpaqueChrome`);
        // whether the dynamic tokens' high-contrast dark values reach a
        // window forced to dark aqua is the owner's check on screen
        // (OWNER-CHECKS 129, 639).
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.hasShadow = false // The shadow is drawn inside, on the surface.
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.delegate = self
        panel.contentView = contentView
        panel.keyHandler = { [weak self] event in self?.handle(event) ?? false }
        panel.unclaimedKeyHandler = { [weak self] event in self?.redirectToField(event) ?? false }
        panel.fieldKeyHandler = { [weak self] event in self?.claimFromField(event) ?? false }
        panel.dropsKey = { [weak self] event in self?.dropsHeldKey(event) ?? false }

        // A Space change closes the popover (DESIGN §8.3 item 9, decision 21).
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible else { return }
                self.onDismiss(.spaceChanged)
            }
        }

        // A display change closes it too, for a reason the Space rule does not
        // cover. `placement` holds the screen the popover was placed on, and
        // every later height report re-clamps against that screen's
        // `visibleFrame`. Unplug or sleep an external display and AppKit moves
        // the window, but the placement still describes the display that is
        // gone — so the popover keeps growing against a `visibleFrame` whose
        // origin may be −1920, at a height the surviving screen cannot show.
        // Nothing recovers from it, because every correction is computed from
        // the same stale screen.
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible, let placement = self.placement else { return }
                guard Placement.isStale(placement, among: ScreenGeometry.all()) else { return }
                self.onDismiss(.screensChanged)
            }
        }
    }

    // The observers are unregistered in `invalidate()` rather than in a
    // `deinit`: a nonisolated deinit may not touch main-actor state in Swift 6.
    public func invalidate() {
        stopTicking()
        stopWatchingPointer()
        openTask?.cancel()
        openTask = nil
        visibility.isOnScreen = false
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
            self.spaceObserver = nil
        }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        panel.orderOut(nil)
    }

    // MARK: Showing

    /// Places the panel for an anchor and shows it, morphing out of the spark's
    /// frame when there is one (DESIGN §7.1).
    /// - Parameter takesKey: whether the panel should become key. `true` for
    ///   every state the user types in. **`false` for the notice surface**,
    ///   which DESIGN §4.2 gives no focus at all: a notice is shown *because*
    ///   nothing can proceed, so taking the user's keystrokes for the 2.5 s it
    ///   is on screen would be the precise thing DESIGN §3's never-list
    ///   forbids — press the hotkey with secure input on in Terminal, and the
    ///   next 2.5 s of typing would land in a window that cannot use it.
    public func show(anchor: CGRect, morphingFrom sparkFrame: CGRect? = nil, takesKey: Bool = true) {
        showToken &+= 1
        fadeToken &+= 1
        // The height DESIGN §8.3 has to decide below / above / beside on.
        //
        // This used to be `max(targetHeight, capsuleHeight)` — 44 pt on the
        // first open, because nothing had been laid out yet. Placement then
        // took the "it fits below" branch for a 44 pt popover and `resized`
        // clamped the real 149 pt into whatever was left above the bottom of
        // the screen, so a selection low in a window (a Slack composer, a mail
        // reply) got a popover short by tens of points and never the flip above
        // that §8.3 exists to make. `PopoverLayout` knows the height from the
        // model alone, before any view exists, so the placement is decided on
        // the real number.
        let contentHeight = PopoverLayout.height(
            of: PopoverLayout.rows(for: model),
            hairline: currentHairline
        )
        //
        // `targetHeight` — the last height SwiftUI reported — counts only
        // where it is a floor rather than a leftover, which is what
        // `placementHeight` decides: a session carrying a result area
        // (`reshowError` with no recorded rectangle, over a retained result)
        // keeps it, and everything else starts from the arithmetic. The
        // controller is created once and lives as long as the app
        // (App/Coordinator.swift), so without that a fresh Prompt inherited the
        // ~567 pt of the last Result and was placed above the selection, or
        // beside it, on the previous session's size.
        let measured = targetHeight
        let height = PopoverLayout.placementHeight(
            contentHeight: contentHeight,
            measured: measured,
            hasResultArea: model.hasResultArea
        )
        if !model.hasResultArea {
            // …and the stale value does not linger for `contentHeightChanged`
            // to compare the next measurement against either.
            targetHeight = 0
            allowsShrinkOnce = true
        }
        let placed = Placement.popover(
            anchor: anchor,
            contentHeight: height,
            screens: ScreenGeometry.all(),
            pointer: NSEvent.mouseLocation,
            mainScreen: ScreenGeometry.main()
        )
        placement = placed
        panelLog.debug("""
        show: asked=\(height, privacy: .public) \
        rows=\(contentHeight, privacy: .public) \
        measured=\(measured, privacy: .public) \
        carried=\(self.model.hasResultArea, privacy: .public) \
        granted=\(placed.visibleRect.height, privacy: .public) \
        edge=\(placed.edge.rawValue, privacy: .public) \
        constrained=\(placed.isHeightConstrained, privacy: .public)
        """)
        model.resultAreaMaxHeight = placed.resultAreaCap
        spring = Self.growSpring(value: Double(placed.visibleRect.height))
        hasMeasuredHeight = false
        stopTicking()
        publishSettledHeight()
        morphSparkFrame = sparkFrame
        beginOpening(for: placed)
        // Before the hosting view is built, so its tree starts on screen.
        visibility.isOnScreen = true
        // `apply` first, so the placement `installHosting` frames the view from
        // is the final one; `installHosting` then frames it before it enters
        // the hierarchy. Both halves matter — see `installHosting`.
        apply(placed)
        installHosting()
        // Armed at alpha 0 **before** the order-in, never snapped transparent
        // after it: `orderFrontRegardless()` and `makeKey()` are synchronous
        // window-server calls (see `WindowFade.arm`).
        WindowFade.arm(panel)
        // `orderFrontRegardless()` + `makeKey()`: key without activating the app.
        panel.orderFrontRegardless()
        if takesKey {
            panel.makeKey()
            focusPromptField()
        }
        fadeIn()
        finishOpening()
        watchPointer()
    }

    // MARK: The beads follow the pointer (M10a, the plan's §1 step 2)

    private var pointerMonitors: [Any] = []
    private var pointerOrigin: CGPoint?
    private var pointerWatchStart: CFTimeInterval = 0

    /// The two icons come out beside the bar once the pointer moves — a
    /// movement anywhere, after the bar has settled under the pointer it
    /// opened at (`SpotlightBeads.pointerSettle`). Mouse-moved monitors need
    /// no permission and read only where the pointer is; they are removed
    /// as the popover goes.
    private func watchPointer() {
        stopWatchingPointer()
        guard model.state == .prompt else { return }
        pointerOrigin = NSEvent.mouseLocation
        pointerWatchStart = CACurrentMediaTime()
        let handler: (NSEvent) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }
        // Over other apps' windows: a global monitor, which only watches.
        // Over the panel itself, its own mouse-moved events (`PopoverPanel
        // .mouseMovedHandler`), so no local monitor is installed — only the
        // shortcut recorder may hold one (`RecorderGrepTests`).
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: handler) {
            pointerMonitors.append(global)
        }
        panel.acceptsMouseMovedEvents = true
        panel.mouseMovedHandler = { [weak self] in self?.pointerMoved() }
    }

    private func pointerMoved() {
        guard panel.isVisible, model.state == .prompt, !model.pointerMoved,
              CACurrentMediaTime() - pointerWatchStart >= SpotlightBeads.pointerSettle,
              let origin = pointerOrigin else { return }
        let now = NSEvent.mouseLocation
        guard hypot(now.x - origin.x, now.y - origin.y) >= SpotlightBeads.pointerThreshold else { return }
        model.pointerMoved = true
        // Once out, the rule keeps them so; nothing more to watch.
        stopWatchingPointer()
    }

    private func stopWatchingPointer() {
        for monitor in pointerMonitors { NSEvent.removeMonitor(monitor) }
        pointerMonitors = []
        pointerOrigin = nil
        panel.mouseMovedHandler = nil
    }

    /// Puts the caret in the prompt field the moment the popover opens.
    ///
    /// Without it the panel was key but nothing inside it was first responder,
    /// so the field showed no caret and the user reasonably read that as "click
    /// here first". Typing did in fact work — `redirectToField` catches the
    /// first keystroke and hands it over — but a caret you cannot see is not a
    /// promise anyone will take, and the whole gesture is "select, invoke,
    /// type".
    ///
    /// `layoutSubtreeIfNeeded()` first, because the field is inside an
    /// `NSHostingView` that has only just been installed: SwiftUI builds its
    /// backing views during layout, so the descendant search finds nothing
    /// until it has run. That is why this cannot simply be a line in `show()`.
    private func focusPromptField() {
        guard model.showsCapsule else { return }
        contentView.layoutSubtreeIfNeeded()
        guard let field = contentView.firstDescendant(of: FieldTextView.self) else { return }
        model.focusField()
        panel.makeFirstResponder(field)
    }

    /// DESIGN §7.1: "panel opacity 0 → 1 … with `motion.spring`"; Reduce Motion
    /// cross-fades over 120 ms instead.
    ///
    /// It is the **window's** alpha, not a SwiftUI `.opacity` on the content.
    /// A SwiftUI opacity below 1 groups the whole subtree into one offscreen
    /// pass, which is where the `NSVisualEffectView`'s behind-window backdrop
    /// stops being available — the same rule as the shadow and the corner in
    /// `Materials.swift`. Window alpha is applied by the window server, after
    /// the blur, and leaves the material alone.
    ///
    /// The start of the fade is **not** set here: the panel is already at
    /// alpha 0, armed by `WindowFade.arm` before it was ordered in. Setting it
    /// here instead is the race this file used to have — see `arm`.
    private func fadeIn() {
        let duration = Tokens.Motion.openingDuration(reduceMotion: reduceMotion)
        let token = fadeToken
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        // A belt for the brace: whatever happens to the animation, a visible
        // panel is never left transparent.
        //
        // It is `fadeToken`, not `showToken`: `hide()` does not increment
        // `showToken` — it captures it — so a dismissal that begins inside this
        // window saw the same token and a still-visible panel, and snapped the
        // alpha back to 1 halfway through the fade out. Two owners of one
        // window property need one counter between them.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, fadeToken == token, panel.isVisible else { return }
            panel.alphaValue = 1
        }
    }

    /// Re-shows the panel at a recorded rectangle, re-clamped against the
    /// current `visibleFrame` — the failed-verification path of DESIGN §4.2.
    ///
    /// - Parameter edge: the edge the session was **placed** on, which the
    ///   caller recorded alongside the rectangle. It is not a cosmetic label:
    ///   `PopoverEdge.pinsTop` is what `Placement.resized` reads to decide
    ///   which edge stays still while the height changes.
    ///
    ///   This used to be hard-coded `.below`, with a comment explaining that
    ///   the label made the opening animation begin at the top edge. That was
    ///   true, and it was the wrong lever: a popover flipped `.above` — because
    ///   the selection sat near the bottom of the screen — came back labelled
    ///   `.below`, and the Error state is *taller* than the Result it replaces
    ///   (DESIGN §6.5 adds the result area and its padding), so the first
    ///   height report extended the window **downwards**, off the bottom of the
    ///   screen it had been flipped away from. The opening origin is passed
    ///   separately now, so the two are free to disagree.
    public func reshow(atRecorded visibleRect: CGRect, edge: PopoverEdge = .below) {
        showToken &+= 1
        fadeToken &+= 1
        let screen = ScreenGeometry.containing(visibleRect) ?? ScreenGeometry.main()
        guard let screen else { return }
        let rect = Placement.reclamped(visibleRect, on: screen)
        let placed = PopoverPlacement(
            visibleRect: rect, edge: edge, screen: screen, requestedHeight: rect.height
        )
        placement = placed
        model.resultAreaMaxHeight = placed.resultAreaCap
        spring = Self.growSpring(value: Double(rect.height))
        hasMeasuredHeight = false
        stopTicking()
        publishSettledHeight()
        // No spark: the panel is coming back at a rectangle recorded before the
        // insertion, so the opening begins at its top edge — the same opening a
        // hotkey gets (DESIGN §7.1). Stated here rather than borrowed from the
        // edge, which now carries the growth pin and may be `.above`.
        morphSparkFrame = nil
        beginOpening(for: placed, openingFrom: .below)
        visibility.isOnScreen = true
        apply(placed)
        installHosting()
        WindowFade.arm(panel)
        panel.orderFrontRegardless()
        panel.makeKey()
        fadeIn()
        finishOpening()
    }

    /// Orders the panel out after `motion.fade`. The result is **not** owned by
    /// the panel — `Coordinator` holds it — so ordering out cannot lose it
    /// (ARCHITECTURE §4).
    public func hide() {
        stopTicking()
        // …and neither must the opening's scale: a flip landing after the fade
        // out began would spring a panel that is on its way off screen.
        openTask?.cancel()
        openTask = nil
        // At the start of the fade rather than its end: the tree has nothing
        // left to show, and a re-show inside the fade sets it back (`show`).
        visibility.isOnScreen = false
        // The opening fade's belt must not outlive this; `showToken` is
        // deliberately left alone so a re-show during the fade still cancels
        // the order-out (see `showToken`).
        fadeToken &+= 1
        stopWatchingPointer()
        let token = showToken
        // Close, 90 ms (decision 308): the window's alpha, no movement.
        WindowFade.out(panel, duration: Self.closeDuration(reduceMotion: reduceMotion), cancelled: { [weak self] in
            guard let self else { return false }
            return showToken != token
        })
    }

    /// The close's fade: Spotlight's 90 ms, never longer under Reduce Motion.
    static func closeDuration(reduceMotion: Bool) -> TimeInterval {
        Tokens.Motion.Spotlight.duration(Tokens.Motion.Spotlight.closeDuration, reduceMotion: reduceMotion,
                                         isMovement: false)
    }

    /// The spring the panel's height follows (DESIGN §7.1, decision 35): from
    /// M10a the grow into the card's 240 ms, with no bounce — the study's
    /// grow carries the field down and settles (decision 308).
    static func growSpring(value: Double) -> SpringSolver {
        SpringSolver(value: value, response: Tokens.Motion.Spotlight.growDuration, dampingFraction: 1)
    }

    public func hideImmediately() {
        stopTicking()
        stopWatchingPointer()
        openTask?.cancel()
        openTask = nil
        fadeToken &+= 1
        visibility.isOnScreen = false
        panel.orderOut(nil)
    }

    // MARK: A screenshot drawn from the popover (M5, PLAN §3.11)

    /// Orders the panel out at once for the capture overlay, the way
    /// `Applying` does (ARCHITECTURE §8): the session survives, so the
    /// resign-key a hidden key panel sends is not a dismissal, and the panel
    /// is gone before the overlay draws — Glint's own windows are never in a
    /// screenshot (PLAN §3.11). Where it was is recorded for
    /// `reshowAfterCapture`.
    public func hideForCapture() {
        captureRect = currentVisibleRect
        captureEdge = currentEdge
        suppressesResignKeyDismissal = true
        hideImmediately()
    }

    /// Shows the panel again where the capture found it, and takes key —
    /// whatever the capture's outcome, the popover comes back. Its height is
    /// re-measured from there: a preview row added by the capture grows it
    /// on the pinned edge.
    public func reshowAfterCapture() {
        suppressesResignKeyDismissal = false
        let rect = captureRect
        let edge = captureEdge
        captureRect = nil
        captureEdge = nil
        if let rect {
            reshow(atRecorded: rect, edge: edge ?? .below)
        } else if let placement {
            reshow(atRecorded: placement.visibleRect, edge: placement.edge)
        } else {
            // Never placed — nothing to restore but the window itself, where
            // it is.
            visibility.isOnScreen = true
            panel.orderFrontRegardless()
            panel.makeKey()
        }
    }

    // MARK: The opening (DESIGN §7.1)

    /// Arms the opening: the panel is put at `panelAppearScale` about the
    /// origin `MorphOrigin` computed for this placement, with animations off so
    /// the start frame is a fact rather than a transition from the last one.
    /// - Parameter openingFrom: the edge the opening animation grows from,
    ///   when that is not the placement's own. `reshow` is the only caller that
    ///   needs the two to differ — see its note.
    private func beginOpening(for placed: PopoverPlacement, openingFrom: PopoverEdge? = nil) {
        openTask?.cancel()
        openTask = nil
        let origin = MorphOrigin.anchor(
            sparkFrame: morphSparkFrame, visibleRect: placed.visibleRect,
            edge: openingFrom ?? placed.edge
        )
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
            openState.origin = origin
            openState.opened = false
        }
    }

    /// Runs the opening. The start frame is rendered first — `displayIfNeeded`
    /// — and the flip is scheduled for the next turn of the run loop, so the
    /// spring always has a frame to grow from. `SparkWindow.show` does the same
    /// thing for the spark's appear spring, and for the same reason.
    private func finishOpening() {
        panel.displayIfNeeded()
        openTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self, panel.isVisible else { return }
            openState.opened = true
        }
    }

    /// The first measured height moves the rectangle the origin was taken
    /// against — the top edge is pinned when the popover is below the anchor,
    /// but the **bottom** edge is pinned when it flipped above (DESIGN §8.3
    /// item 7), so a popover that grew by 40 pt there would otherwise open from
    /// a point 40 pt away from the spark. Recomputed only while the opening has
    /// not begun; once `opened` is true the scale is 1 and the origin is inert.
    ///
    /// Patching the origin mid-opening is safe **only** because the origin is
    /// not animatable: `OpeningTransform.animatableData` is the scale alone, so
    /// a new anchor is applied on the frame it arrives on. Were it a
    /// `scaleEffect(_:anchor:)` — whose `AnimatableData` includes the anchor —
    /// the same assignment inside `PopoverChrome`'s animation scope would
    /// interpolate the anchor over `motion.spring`, and a `scaleEffect` about a
    /// moving anchor translates the panel. The transaction below is a belt.
    private func updateMorphOrigin(for placed: PopoverPlacement) {
        guard !openState.opened else { return }
        let origin = MorphOrigin.anchor(
            sparkFrame: morphSparkFrame, visibleRect: placed.visibleRect, edge: placed.edge
        )
        guard origin != openState.origin else { return }
        var silent = Transaction()
        silent.disablesAnimations = true
        withTransaction(silent) { openState.origin = origin }
    }

    /// A turn boundary: the window may shrink to the new content, with the
    /// placement edge still pinned (DESIGN §7.1, §8.3 item 7).
    public func noteTurnBoundary() {
        allowsShrinkOnce = true
    }

    /// One device pixel in points, on the screen this popover is placed on —
    /// falling back to the main screen before a placement exists, which is the
    /// only moment the two can differ harmlessly.
    private var currentHairline: CGFloat {
        guard let placement else { return Tokens.Shape.hairlineForMainScreen }
        return Tokens.Shape.hairline(backingScaleFactor: placement.screen.backingScaleFactor)
    }

    /// The visible rectangle currently on screen, for `Coordinator` to record
    /// before entering `Applying` (DESIGN §4.2).
    public var currentVisibleRect: CGRect? { placement?.visibleRect }

    /// The edge the popover is currently placed on, recorded with the rectangle
    /// so `reshow` can restore the growth pin rather than assume `.below`. A
    /// session flipped `.above` and re-shown as `.below` grows *downwards* off
    /// the screen it was flipped away from — see `reshow`.
    public var currentEdge: PopoverEdge? { placement?.edge }

    // MARK: Height

    /// SwiftUI reported a new content height. Growth runs on a per-frame spring
    /// on the display-refresh tick; `setFrame(_:display:animate:)` is never used
    /// (DESIGN §7.1, decision 35).
    ///
    /// Internal rather than private: the shrink rule is a tested value
    /// (`PopoverLayout.allowsShrink`), but the line count it compares against
    /// is recorded here, and a test of the value alone passed with that record
    /// deleted. With no placement yet it takes the height and touches no window.
    func contentHeightChanged(_ height: CGFloat) {
        guard height > 0 else { return }
        // Whatever this report does to the panel, the session hears where
        // its height now comes to rest (G1).
        defer { publishSettledHeight() }
        let rounded = (height * 2).rounded() / 2
        guard abs(rounded - targetHeight) > 0.5 else { return }

        // The window grows only within a turn: the text under the pointer must
        // not jump (DESIGN §7.1) — unless what shrank is the follow-up field
        // below the answer, which the user is editing (decision 61).
        if rounded < targetHeight, !PopoverLayout.allowsShrink(
            state: model.state, atTurnBoundary: allowsShrinkOnce,
            fieldLines: model.fieldLineCount, fieldLinesAtLastHeight: fieldLinesAtTarget
        ) {
            return
        }
        if rounded > targetHeight { allowsShrinkOnce = false }
        targetHeight = rounded
        fieldLinesAtTarget = model.fieldLineCount

        guard let placed = placement else { return }
        let granted = Placement.resized(placed, toHeight: rounded).visibleRect.height
        if granted < rounded - 0.5 {
            // DESIGN §8.3 item 5: the result area scrolls instead of the window
            // growing. Worth a line — it is the condition under which the
            // popover shows less than it has.
            panelLog.debug("""
            height: wanted=\(rounded, privacy: .public) granted=\(granted, privacy: .public) \
            edge=\(placed.edge.rawValue, privacy: .public)
            """)
        }
        guard hasMeasuredHeight else {
            hasMeasuredHeight = true
            spring.snap(to: Double(rounded))
            let measured = Placement.resized(placed, toHeight: rounded)
            apply(measured)
            updateMorphOrigin(for: measured)
            return
        }
        guard !reduceMotion else {
            spring.snap(to: Double(rounded))
            apply(Placement.resized(placed, toHeight: rounded))
            return
        }
        spring.retarget(Double(rounded))
        startTicking()
    }

    /// The visible popover rect in the content view's own coordinates: the
    /// window frame is that rect expanded by `metric.shadowMargin` on every
    /// side (DESIGN §6.4), and this is the one place the two are converted.
    private func contentRect(for placed: PopoverPlacement) -> CGRect {
        CGRect(
            x: Tokens.Metric.shadowMarginSide,
            y: Tokens.Metric.shadowMarginBottom,
            width: placed.visibleRect.width,
            height: placed.visibleRect.height
        )
    }

    private func apply(_ placed: PopoverPlacement) {
        placement = placed
        let frame = placed.windowFrame
        panel.setFrame(frame, display: false)
        contentView.frame = CGRect(origin: .zero, size: frame.size)
        let visible = contentRect(for: placed)
        contentView.visibleRect2 = visible
        hostingView?.frame = visible
    }

    private func startTicking() {
        guard displayLink == nil else { return }
        lastTick = CACurrentMediaTime()
        let link = contentView.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopTicking() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func tick() {
        guard let placed = placement else { return stopTicking() }
        let now = CACurrentMediaTime()
        let dt = now - lastTick
        lastTick = now
        spring.advance(by: dt)
        apply(Placement.resized(placed, toHeight: CGFloat(spring.value)))
        if spring.isSettled {
            stopTicking()
            publishSettledHeight()
        }
    }

    /// Tells the session where the panel's height comes to rest
    /// (`SessionModel.panelSettledHeight`): while the spring moves, the
    /// height the placement grants what the content last asked for — its
    /// destination, never a frame on the way — and once it is still, the
    /// height it has. A placement pinned near the screen's edge may never
    /// grant all of what is asked, and the conversation is then short for
    /// good, not for the spring's quarter second: card B's on-screen rule
    /// counts the view that rest leaves it as whole, and a sliver on the way
    /// there never (the M10a final review's G1; DESIGN decision 337). Before
    /// the content's first report there is no destination but the placement.
    private func publishSettledHeight() {
        guard let placement else { return }
        let settled = Self.settledHeight(placement, target: targetHeight, springMoving: displayLink != nil)
        if let known = model.panelSettledHeight, abs(known - settled) <= 0.25 { return }
        model.panelSettledHeight = settled
    }

    /// Where a panel at `placement` comes to rest: with its spring moving,
    /// what the placement grants `target` — the content's last request —
    /// and otherwise, or before any request, the height it has.
    static func settledHeight(_ placement: PopoverPlacement, target: CGFloat, springMoving: Bool) -> CGFloat {
        guard springMoving, target > 0 else { return placement.visibleRect.height }
        return Placement.resized(placement, toHeight: target).visibleRect.height
    }

    // MARK: Content

    /// Builds the chrome and puts it on screen **at its final frame**.
    ///
    /// The frame is set before `addSubview`, and that ordering is the fix for
    /// the M1 gate's "sometimes it fades in from the left". The hosting view
    /// used to be added at `.zero` and framed afterwards by `apply`, so any
    /// layout SwiftUI ran in between was done in a 0-pt-wide container: the
    /// root has a fixed `metric.popover.width`, so it was laid out centred on a
    /// zero width — its origin 190 pt to the *left* of where it belongs. The
    /// correction to x = 0 then rode whichever transaction flushed next, and
    /// when that was the transaction carrying the opening's spring it was
    /// animated: a 190 pt slide in from the left, over the user's text. When it
    /// flushed on its own instead, the opening was the window's alpha fade
    /// alone. One ordering, two openings — which is exactly what the owner saw.
    private func installHosting() {
        hostingView?.removeFromSuperview()
        // Nothing points at the dead view while the new one is being built, so
        // a height report arriving in between cannot frame a detached view.
        hostingView = nil
        let chrome = PopoverChrome(
            model: model,
            router: router,
            open: openState,
            onHeightChange: { [weak self] height in self?.contentHeightChanged(height) },
            hairline: currentHairline,
            visibility: visibility
        )
        // The hairline is a property of **this popover's** screen, not of the
        // one holding the key window — `Tokens.Shape.hairlineForMainScreen`
        // answers the second question, and on a 1× external display beside a 2×
        // built-in one it strokes a border at half a device pixel. The
        // placement already captured the right screen.
        let hosting = NSHostingView(rootView: chrome)
        hosting.sizingOptions = []
        // Read from the live placement rather than from an argument captured
        // before the view existed, so the frame is the current one whatever
        // ran while it was being built.
        if let placement { hosting.frame = contentRect(for: placement) }
        // The reference is taken **before** `addSubview`, which is the first
        // call that can make the view lay out and therefore report a height.
        // A report arriving inside `addSubview` runs `contentHeightChanged` →
        // `apply(measured)`, which moves the panel frame, the content view and
        // `visibleRect2` to the measured placement; with `hostingView` still
        // nil its `hostingView?.frame = visible` is a no-op and nothing ever
        // re-asserts it (the next report returns early on the 0.5 pt guard), so
        // the view would keep the frame of the pre-measurement placement. No
        // dead view can be framed by that: the old one was removed and nil'd
        // above.
        hostingView = hosting
        contentView.hitRegions = { [weak self] in
            guard let self else { return [] }
            return PopoverLayout.hitRegions(for: model, rows: PopoverLayout.rows(for: model))
        }
        contentView.addSubview(hosting)
    }

    // MARK: Keys and dismissal

    /// The panel's key handler: `keyDown`, and `performKeyEquivalent`, where
    /// AppKit offers a ⌘ or ⌃ chord before — and, claimed, instead of —
    /// `sendEvent`. So the hold is asked here as well as there; a key-down
    /// that comes through both is the same press asked twice, which changes
    /// nothing (`KeyHold`).
    private func handle(_ event: NSEvent) -> Bool {
        if dropsHeldKey(event) { return true }
        guard let chord = KeyChord(event: event) else { return false }
        // What a ⌘⏎ on the Review card is judged by (M8, `ActCommitPress`):
        // the event's own time and repeat, and whether an input method is
        // composing in the text view the key arrived in.
        let composing = (panel.firstResponder as? NSTextView)?.hasMarkedText() ?? false
        router.currentPress = ActCommitPress(
            downAt: ActCommitPress.downAt(eventTimestamp: event.timestamp,
                                          uptime: ProcessInfo.processInfo.systemUptime, now: .now),
            isRepeat: KeyChord.isRepeat(event), hasMarkedText: composing
        )
        defer { router.currentPress = nil }
        return router.handle(chord, isRepeat: KeyChord.isRepeat(event))
    }

    /// The rest of a held key whose press acted (`KeyHold`): claimed and
    /// dropped before the table or the field sees it. Asked of every
    /// key-down, the ones the table cannot describe too, so that each press
    /// starts a new hold.
    private func dropsHeldKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        return !router.admitsKey(isRepeat: KeyChord.isRepeat(event))
    }

    /// ↓ from an empty field with the history shown — the one key the table
    /// claims that the field would otherwise consume itself (`fieldKeyHandler`).
    /// Anything else, and ↓ in any other state, is left to normal dispatch.
    ///
    /// Asked before the field — and so before an input method — sees the
    /// key, so the table is told what only the field knows: whether a
    /// composition is in progress there. Marked text never reaches
    /// `promptText`, so to the model a field composing its first word is
    /// empty; ↓ then belongs to the input method's candidates, never to the
    /// history (`KeyContext.fieldIsComposing`, the M5 review).
    func claimFromField(_ event: NSEvent) -> Bool {
        guard let chord = KeyChord(event: event), chord == KeyChord(.downArrow) else { return false }
        var context = model.keyContext
        context.fieldIsComposing = contentView.firstDescendant(of: FieldTextView.self)?.hasMarkedText() ?? false
        guard KeyMap.action(for: chord, in: context, isRepeat: KeyChord.isRepeat(event)) == .enterHistory
        else { return false }
        router.perform(.enterHistory)
        return true
    }

    /// DESIGN §4.3: a key the table does not claim reaches the prompt field.
    /// With focus on a chip or a context-line control the field is not first
    /// responder, so typing a letter would reach `NSWindow.keyDown`, beep and be
    /// lost. Focus moves to the field and the keystroke is delivered to it.
    private func redirectToField(_ event: NSEvent) -> Bool {
        guard panel.isVisible, model.showsCapsule, Self.isTextEntry(event),
              let field = contentView.firstDescendant(of: FieldTextView.self)
        else { return false }
        model.focusField()
        if panel.firstResponder !== field {
            panel.makeFirstResponder(field)
        }
        field.keyDown(with: event)
        return true
    }

    /// Text the field could accept: a letter, a digit, punctuation. A ⌘ chord
    /// nothing claimed is left alone rather than forced into the field, and so
    /// are the function and navigation keys, which arrive as private-use
    /// scalars and would move the caret rather than type.
    static func isTextEntry(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.contains(.command), !flags.contains(.control), !flags.contains(.option) else {
            return false
        }
        guard let characters = event.charactersIgnoringModifiers, !characters.isEmpty else { return false }
        return characters.unicodeScalars.contains { scalar in
            !CharacterSet.controlCharacters.contains(scalar) && !(0xF700 ... 0xF8FF).contains(scalar.value)
        }
    }

    /// The user dragged the popover by its glass (M10a, decision 318): it
    /// stays where it was put, growing from there on the edge it was placed
    /// on. A move the controller made itself changes nothing here.
    public func windowDidMove(_: Notification) {
        guard let placement, let moved = Placement.moved(placement, toWindowFrame: panel.frame,
                                                         screens: ScreenGeometry.all()) else { return }
        self.placement = moved
        model.resultAreaMaxHeight = moved.resultAreaCap
        publishSettledHeight()
    }

    public func windowDidResignKey(_: Notification) {
        guard !suppressesResignKeyDismissal, panel.isVisible else { return }
        onDismiss(.resignKey)
    }
}

/// The SwiftUI side of the panel: the popover plus its one opening.
///
/// There is exactly one opening (DESIGN §7.1) and it always grows out of
/// `open.origin` — the spark when there is one, the popover edge facing the
/// selection when there is not. Nothing here decides which: `MorphOrigin` does,
/// and `PopoverPanelController` drives the flip, so the view has no way to fall
/// back to a different opening of its own.
struct PopoverChrome: View {
    let model: SessionModel
    let router: PopoverKeyRouter
    let open: PopoverOpenState
    let onHeightChange: (CGFloat) -> Void
    /// One device pixel on **this popover's** screen, published to the subtree
    /// so every hairline in it is drawn for the right display. Carried as a
    /// property rather than applied by the caller so the hosting view's type
    /// stays `NSHostingView<PopoverChrome>`, which the controller holds.
    ///
    /// `nil` means nobody said, and falls back to the main screen — the same
    /// rule as the environment key. A default of 1 here made the chrome draw
    /// 1 pt rules on a 2× display while a bare `PopoverView` drew 0.5 pt ones,
    /// which `theOpeningNeverChangesWhatThePopoverMeasures` caught as a 1 pt
    /// disagreement over two dividers.
    var hairline: CGFloat?
    /// Whether the panel is on screen, published to the subtree as
    /// `glintOnScreen` — the thinking shimmer pauses its clock on it (M6b).
    /// The controller passes its own; a chrome built outside a panel (the
    /// tests, the demo) is on screen.
    var visibility = PopoverVisibility(isOnScreen: true)

    /// 0.92 → 1.0 under `motion.spring`; Reduce Motion cross-fades at final
    /// size instead (DESIGN §7.1), which `Motion.scale` expresses by returning
    /// 1 for the start scale as well.
    private func openScale(_ design: DesignContext) -> CGFloat {
        Tokens.Motion.scale(Tokens.Motion.panelAppearScale, reduceMotion: design.reduceMotion)
    }

    /// Scale only. The other half of the morph — opacity 0 → 1 — is the
    /// **window's** alpha, run by `PopoverPanelController.fadeIn()`: a SwiftUI
    /// `.opacity` here would composite the vibrancy view offscreen for the whole
    /// of the opening and is one of the ways the glass came out flat. A
    /// transform effect is a layer transform and does no such thing.
    ///
    /// The animation is attached with the `animation(_:body:)` overload
    /// (macOS 14+, the deployment target) rather than `.animation(_:value:)`.
    /// That is not a style choice. `.animation(_:value:)` is *subtree*-scoped:
    /// when `open.opened` flips, the spring is applied to every animatable
    /// change that lands in the same update — and the M1 gate's "sometimes it
    /// fades in from the left" was precisely a layout correction riding that
    /// transaction. The correction is gone, but the vehicle is not: the first
    /// measured height reaches AppKit as `hostingView.frame = visible`, which
    /// re-lays out this subtree on the next update, and the flip is scheduled
    /// one run-loop hop later, so the two can coincide. `animation(_:body:)`
    /// animates only what the closure's own modifiers produce, which is the
    /// opening and nothing else.
    var body: some View {
        // Published **outside** the box, so the context the box builds already
        // carries it.
        DesignContextBox { design in
            PopoverView(model: model, router: router, onHeightChange: onHeightChange)
                .animation(Tokens.Motion.opening(reduceMotion: design.reduceMotion)) { content in
                    content.modifier(OpeningTransform(
                        scale: open.opened ? 1 : openScale(design), anchor: open.origin
                    ))
                }
        }
        .environment(\.glintHairline, hairline)
        .environment(\.glintOnScreen, visibility.isOnScreen)
        // Glint's own text size and the glass's clearness, as kept (M10a):
        // every `DesignContextBox` below reads them (the seam review's
        // finding — they were never live in the app).
        .glintDesign(textScale: model.textScale, glassClearness: model.glassClearness)
    }
}

/// The opening's transform: `panelAppearScale` → 1 about the origin
/// `MorphOrigin` chose (DESIGN §7.1).
///
/// A `GeometryEffect` rather than `scaleEffect(_:anchor:)` for one reason:
/// `animatableData` is the **scale alone**, so the anchor is applied on the
/// frame it changes on and can never be interpolated. `ScaleEffect`'s animatable
/// data carries its anchor, and the anchor does move during an opening —
/// `PopoverPanelController.updateMorphOrigin` re-takes it when the first
/// measured height moves the rectangle the unit point was computed against.
/// Animated, that is a scale about a travelling point, which translates the
/// panel by `(1 − scale) × distance`: a second opening, sliding, over the user's
/// text. Making the anchor non-animatable removes the possibility rather than
/// relying on a transaction to suppress it each time.
///
/// Under Reduce Motion the scale is 1 at both ends (`Motion.scale`), so the
/// transform is the identity and the opening is the window's 120 ms cross-fade
/// alone — DESIGN §7.1's substitute.
struct OpeningTransform: GeometryEffect {
    var scale: CGFloat
    /// Deliberately **outside** `animatableData`.
    var anchor: UnitPoint

    var animatableData: CGFloat {
        get { scale }
        set { scale = newValue }
    }

    /// Scale about `anchor`: `translate(a) · scale · translate(−a)`, in the
    /// view's own space — top-left origin, y down, which is the space
    /// `UnitPoint` is expressed in (`MorphOrigin` has already flipped y out of
    /// AppKit's). The anchor is the transform's fixed point, and at scale 1 the
    /// whole thing is the identity.
    func effectValue(size: CGSize) -> ProjectionTransform {
        let x = anchor.x * size.width
        let y = anchor.y * size.height
        let transform = CGAffineTransform(translationX: x, y: y)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -x, y: -y)
        return ProjectionTransform(transform)
    }
}

// MARK: - NSEvent → KeyChord

public extension KeyChord {
    /// Translates a key event into the vocabulary of DESIGN §4.3. Returns nil
    /// for events the table cannot describe, which are therefore not claimed.
    init?(event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let command = flags.contains(.command)
        let shift = flags.contains(.shift)

        // Function keys arrive as private-use scalars; the rest as characters.
        let characters = event.charactersIgnoringModifiers ?? ""
        let scalar = characters.unicodeScalars.first

        let key: Key
        switch Int(event.keyCode) {
        case 36, 76:
            // ⌥⏎ and ⌃⏎ are not in DESIGN §4.3, so they are the field's — the
            // standard key bindings make them its line break — and they must
            // not be read as ⏎. This chord has no ⌥ or ⌃ to carry, and ⌃⏎ is
            // offered to the panel's `performKeyEquivalent` before the field
            // sees it: read as ⏎ below an empty follow-up field it was
            // Replace, on a key meant to start a second line (PLAN §4.10).
            // With ⌘ held it is still ⌘⏎, which the user pressed on purpose.
            guard command || flags.isDisjoint(with: [.option, .control]) else { return nil }
            key = .enterOrReturn
        case 53: key = .escape
        case 48: key = .tab
        case 49: key = .space
        // ⌫ and ⌦ alone (M5): ⌥⌫ and ⌘⌫ are the field's word and line
        // deletions, never a claim on a screenshot or a row.
        case 51, 117:
            guard flags.isDisjoint(with: [.option, .control, .command]) else { return nil }
            key = Int(event.keyCode) == 51 ? .delete : .forwardDelete
        case 126: key = .upArrow
        case 125: key = .downArrow
        case 123: key = .leftArrow
        case 124: key = .rightArrow
        case 116: key = .pageUp
        case 121: key = .pageDown
        case 115: key = .home
        case 119: key = .end
        default:
            guard let scalar, let character = Character(String(scalar)).lowercased().first else { return nil }
            key = .character(character)
        }
        self.init(key, command: command, shift: shift)
    }

    /// Whether a key event is the keyboard's auto-repeat of a key held down.
    /// Carried beside the chord, never in it — a chord is compared whole, and
    /// a held ↓ must still match `KeyChord(.downArrow)` — to
    /// `PopoverKeyRouter.handle(_:isRepeat:)`, where the repeat of a key
    /// whose press acts is inert (M6b, `PopoverKeyAction.repeatsWhileHeld`).
    /// Read from key events only: `isARepeat` raises on any other kind.
    static func isRepeat(_ event: NSEvent) -> Bool {
        (event.type == .keyDown || event.type == .keyUp) && event.isARepeat
    }
}
