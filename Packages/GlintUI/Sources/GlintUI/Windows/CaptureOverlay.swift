//  CaptureOverlay.swift — the one full-screen window Glint has: the capture
//  overlay that owns the drag (PLAN §3.11; DESIGN §3, §7.1; M5 lane D).
//
//  Why a window at all. A global event monitor *observes* a drag without
//  consuming it, so the app under the pointer would act on the same drag —
//  ⌥-drag copies a file in Finder and makes a column selection in a text
//  editor (PLAN §3.11). An overlay above everything **owns** the drag, the way
//  ⇧⌘4 does, and nothing underneath sees it.
//
//  What it is (DESIGN §3, the never-list's one exception): one panel per
//  screen, user-invoked only — the capture button, or the optional capture
//  shortcut — with **no scrim**: the user's content stays exactly as it is.
//  Before the drag, a one-line hint near the pointer and the overlay's own
//  crosshair guides (the system cursor is unreliable while Glint is not the
//  active app); during it, a 1 px outline, a faint fill and the `W × H`
//  pixel label. It ends cancelled on Esc, a right-click, a drag under 8 × 8
//  points, a Space change or a display change; otherwise drawn.
//
//  **Every overlay window is ordered out before the outcome is reported**, so
//  nothing of Glint's is on screen when the capture runs — and the capture
//  leaves Glint's windows out besides (`CaptureExclusions` [Access]).
//
//  Every overlay window is configured by one function, from one value
//  (`CaptureOverlayConfig.apply(to:)`), which `CaptureOverlayConfigTests`
//  checks without putting a window on screen.

import AppKit
import GlintCore
import os

private let overlayLog = Logger(subsystem: "com.iskareth.glint", category: "ui.capture")

// MARK: - The configuration

/// How every overlay window is set up — one value, applied by one function.
public struct CaptureOverlayConfig: Equatable, Sendable {
    /// Non-activating, so a click on it never activates Glint and the source
    /// app stays frontmost (DESIGN §3); borderless, so it is only its content.
    public var styleMask: NSWindow.StyleMask
    /// Above the menu bar and every app's panels, so the drag can start
    /// anywhere on the screen (INFERRED: `.screenSaver` is the level that
    /// sits over full-screen apps and the menu bar without being the
    /// system's own shielding level).
    public var level: NSWindow.Level
    public var collectionBehavior: NSWindow.CollectionBehavior
    /// The background's alpha: **invisible, but not fully transparent** once
    /// stored. The window's backing store holds 8 bits a sample
    /// (`NSWindow.defaultDepthLimit`), so the alpha must be at least 1/255
    /// there: 0.001 was stored as 0 — measured, `cacheDisplay` drew the
    /// centre as `[0, 0, 0, 0]` — and an alpha-0 pixel is one the window
    /// server may pass a click through (INFERRED). 0.008 is stored as 2 and
    /// darkens what is under it by less than one percent. It is the second
    /// of two guards; the first is `ignoresMouseEvents = false` in `apply`.
    public var backgroundAlpha: CGFloat

    public init(styleMask: NSWindow.StyleMask, level: NSWindow.Level,
                collectionBehavior: NSWindow.CollectionBehavior, backgroundAlpha: CGFloat)
    {
        self.styleMask = styleMask
        self.level = level
        self.collectionBehavior = collectionBehavior
        self.backgroundAlpha = backgroundAlpha
    }

    public static let standard = CaptureOverlayConfig(
        styleMask: [.nonactivatingPanel, .borderless],
        level: .screenSaver,
        collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle],
        backgroundAlpha: 0.008
    )

    /// Configures `panel` as an overlay window. Nothing else sets one up.
    @MainActor
    public func apply(to panel: NSPanel) {
        panel.styleMask = styleMask
        panel.level = level
        panel.collectionBehavior = collectionBehavior
        panel.isOpaque = false
        panel.hasShadow = false
        panel.backgroundColor = NSColor.black.withAlphaComponent(backgroundAlpha)
        // **Load-bearing — never remove.** Set explicitly, false tells the
        // window server to give this window every click over it, transparent
        // pixels included; left at its default, it may hit-test per pixel
        // and pass a click on an alpha-0 pixel to the app underneath — a
        // Finder ⌥-drag would copy, a TextEdit drag would select (INFERRED;
        // OWNER-CHECKS item 78 is the proof). The getter reads false either
        // way (measured, M5 plan §0), so `theExplicitMouseEventsSetStays`
        // holds this line by reading this file. The alpha above is the
        // second guard.
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.animationBehavior = .none
    }
}

/// An overlay window. Key, so Esc reaches it and no key reaches the app
/// underneath while the user draws; never main, never activating.
public final class CaptureOverlayPanel: NSPanel {
    override public var canBecomeKey: Bool { true }
    override public var canBecomeMain: Bool { false }
}

// MARK: - The screens

/// One screen the overlay covers.
public struct CaptureScreen: Sendable, Equatable {
    /// AppKit global points (`NSScreen.frame`).
    public let frame: CGRect
    public let displayID: UInt32
    /// Pixels per point.
    public let scale: CGFloat

    public init(frame: CGRect, displayID: UInt32, scale: CGFloat) {
        self.frame = frame
        self.displayID = displayID
        self.scale = scale
    }

    /// Every screen now. Read fresh for each capture, never cached.
    @MainActor
    public static func current() -> [CaptureScreen] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            return CaptureScreen(frame: screen.frame, displayID: number.uint32Value,
                                 scale: screen.backingScaleFactor)
        }
    }
}

// MARK: - The controller

/// Puts the overlay up, reports how it ended — once — and takes it down.
@MainActor
public final class CaptureOverlayController {
    public enum Outcome: Sendable, Equatable {
        /// The drawn rectangle, AppKit global points, clamped to the screen
        /// the drag began on, and that screen.
        case drawn(CGRect, displayID: UInt32)
        case cancelled
    }

    private let config: CaptureOverlayConfig
    /// The overlay windows while it is up.
    public private(set) var panels: [CaptureOverlayPanel] = []
    private var views: [CaptureOverlayView] = []
    private var completion: ((Outcome) -> Void)?
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    public init(config: CaptureOverlayConfig = .standard) {
        self.config = config
    }

    /// Whether the overlay is up.
    public var isActive: Bool { completion != nil }

    /// Puts an overlay over each of `screens` and makes the one under
    /// `pointer` key. `completion` is called exactly once, after every
    /// overlay window has been ordered out.
    public func begin(on screens: [CaptureScreen], pointer: CGPoint,
                      completion: @escaping @MainActor (Outcome) -> Void)
    {
        if isActive { end(.cancelled) }
        guard !screens.isEmpty else {
            completion(.cancelled)
            return
        }
        self.completion = completion
        for screen in screens {
            let panel = CaptureOverlayPanel(contentRect: screen.frame, styleMask: config.styleMask,
                                            backing: .buffered, defer: false)
            config.apply(to: panel)
            panel.setFrame(screen.frame, display: false)
            let view = CaptureOverlayView(screen: screen, controller: self)
            view.frame = CGRect(origin: .zero, size: screen.frame.size)
            view.pointer = screen.frame.contains(pointer) ? pointer : nil
            panel.contentView = view
            panels.append(panel)
            views.append(view)
        }
        for panel in panels { panel.orderFrontRegardless() }
        let keyIndex = screens.firstIndex { $0.frame.contains(pointer) } ?? 0
        panels[keyIndex].makeKey()
        panels[keyIndex].makeFirstResponder(views[keyIndex])
        observe()
        overlayLog.debug("capture overlay up on \(screens.count, privacy: .public) screen(s)")
    }

    /// Ends the overlay as cancelled — the invocation shortcut, or the
    /// session going.
    public func cancel() {
        end(.cancelled)
    }

    // MARK: From the views

    func drawn(_ rect: CGRect, on screen: CaptureScreen) {
        end(.drawn(rect, displayID: screen.displayID))
    }

    func pointerMoved(to point: CGPoint) {
        for view in views {
            view.pointer = view.screen.frame.contains(point) ? point : nil
        }
    }

    // MARK: Ending

    private func end(_ outcome: Outcome) {
        guard let completion else { return }
        self.completion = nil
        for observer in observers { observer.center.removeObserver(observer.token) }
        observers = []
        // Out first, then reported: nothing of the overlay may be on screen
        // when the capture runs.
        for panel in panels { panel.orderOut(nil) }
        for view in views { view.controller = nil }
        panels = []
        views = []
        switch outcome {
        case .cancelled: overlayLog.debug("capture overlay cancelled")
        case .drawn: overlayLog.debug("capture overlay drawn")
        }
        completion(outcome)
    }

    /// A Space change or a display change ends the overlay: the rectangle
    /// would no longer be over what the user was looking at.
    private func observe() {
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append((workspace, workspace.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.end(.cancelled) }
        }))
        let center = NotificationCenter.default
        observers.append((center, center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.end(.cancelled) }
        }))
    }
}

// MARK: - The view

/// One screen's overlay: the guides and hint before the drag, the outline,
/// fill and label during it.
final class CaptureOverlayView: NSView {
    let screen: CaptureScreen
    weak var controller: CaptureOverlayController?

    /// The pointer, AppKit global points, while it is over this screen.
    var pointer: CGPoint? {
        didSet { if pointer != oldValue { needsDisplay = true } }
    }

    /// The drag, from the mouse-down on this screen to the mouse-up.
    private(set) var drag: CaptureDrag? {
        didSet { needsDisplay = true }
    }

    init(screen: CaptureScreen, controller: CaptureOverlayController) {
        self.screen = screen
        self.controller = controller
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(Copy.Capture.overlayAccessibilityLabel)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    /// The first click on an inactive app's window is delivered, not spent
    /// on activating it — Glint is never the active app while the user draws.
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
        super.updateTrackingAreas()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    // MARK: Events

    override func mouseMoved(with event: NSEvent) {
        controller?.pointerMoved(to: global(event))
    }

    override func mouseDown(with event: NSEvent) {
        let point = global(event)
        drag = CaptureDrag(start: point, screenFrame: screen.frame, scale: screen.scale)
        controller?.pointerMoved(to: point)
    }

    override func mouseDragged(with event: NSEvent) {
        drag?.move(to: global(event))
    }

    override func mouseUp(with event: NSEvent) {
        guard var finished = drag else { return }
        finished.move(to: global(event))
        drag = nil
        if finished.isLargeEnough {
            controller?.drawn(finished.rect, on: screen)
        } else {
            // A click, or a drag under 8 × 8 points: no capture.
            controller?.cancel()
        }
    }

    override func rightMouseDown(with _: NSEvent) {
        controller?.cancel()
    }

    /// Esc cancels. Every other key is swallowed: while the overlay is key no
    /// key reaches the app underneath.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == Self.escapeKeyCode { controller?.cancel() }
    }

    override func cancelOperation(_: Any?) {
        controller?.cancel()
    }

    /// `kVK_Escape`.
    static let escapeKeyCode: UInt16 = 53

    // MARK: Drawing

    override func draw(_: NSRect) {
        if let drag, drag.rect.isNull == false {
            drawSelection(local(drag.rect), label: drag.label)
        } else if let pointer {
            drawGuides(at: local(pointer))
        }
    }

    /// The pointer's guides across the whole screen, and the hint beside it.
    private func drawGuides(at point: CGPoint) {
        let x = point.x.rounded(.down) + 0.5
        let y = point.y.rounded(.down) + 0.5
        for (colour, offset) in [(NSColor.black.withAlphaComponent(0.35), CGFloat(1)),
                                 (NSColor.white.withAlphaComponent(0.75), CGFloat(0))]
        {
            colour.setStroke()
            let path = NSBezierPath()
            path.lineWidth = 1
            path.move(to: CGPoint(x: x + offset, y: bounds.minY))
            path.line(to: CGPoint(x: x + offset, y: bounds.maxY))
            path.move(to: CGPoint(x: bounds.minX, y: y - offset))
            path.line(to: CGPoint(x: bounds.maxX, y: y - offset))
            path.stroke()
        }
        drawPill(Copy.Capture.hint, near: point)
    }

    /// The drawn rectangle: a faint fill, a 1 px outline, and its size.
    private func drawSelection(_ rect: CGRect, label: String) {
        NSColor.white.withAlphaComponent(0.12).setFill()
        rect.fill()
        NSColor.black.withAlphaComponent(0.5).setStroke()
        let outer = NSBezierPath(rect: rect.insetBy(dx: -0.5, dy: -0.5))
        outer.lineWidth = 1
        outer.stroke()
        NSColor.white.setStroke()
        let inner = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
        inner.lineWidth = 1
        inner.stroke()
        drawPill(label, near: CGPoint(x: rect.maxX, y: rect.minY))
    }

    /// A one-line label on a dark pill, below and right of `point`, kept on
    /// the screen.
    private func drawPill(_ text: String, near point: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        let padding = CGSize(width: 8, height: 4)
        var pill = CGRect(x: point.x + 12, y: point.y - 12 - size.height - padding.height * 2,
                          width: size.width + padding.width * 2, height: size.height + padding.height * 2)
        if pill.maxX > bounds.maxX - 4 { pill.origin.x = point.x - 12 - pill.width }
        if pill.minY < bounds.minY + 4 { pill.origin.y = point.y + 12 }
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 5, yRadius: 5).fill()
        string.draw(at: CGPoint(x: pill.minX + padding.width, y: pill.minY + padding.height))
    }

    // MARK: Coordinates

    /// An event's location in AppKit global points.
    private func global(_ event: NSEvent) -> CGPoint {
        guard let window else { return event.locationInWindow }
        return window.convertPoint(toScreen: event.locationInWindow)
    }

    /// A global point or rectangle in this view's coordinates: the view fills
    /// a window placed exactly on its screen.
    private func local(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - screen.frame.minX, y: point.y - screen.frame.minY)
    }

    private func local(_ rect: CGRect) -> CGRect {
        CGRect(origin: local(rect.origin), size: rect.size)
    }
}
