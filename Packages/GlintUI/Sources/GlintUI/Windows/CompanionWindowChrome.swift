//  CompanionWindowChrome.swift — the companion window's frame and its glass
//  (DESIGN §13, D3).
//
//  One `NSWindow` of a fixed size (`Tokens.Obsidian.Window`), always dark, its title hidden under a
//  transparent titlebar. **AppKit installs the glass**: the window's content
//  view is an `NSVisualEffectView` (`.hudWindow`, `.behindWindow`, `.active`),
//  with a smoke view over it and the SwiftUI hosting view above that. No
//  SwiftUI modifier can reach the effect view, so DESIGN §6.2's rule — never a
//  `.clipShape`, `.shadow` or `.opacity` over an `NSVisualEffectView`, which
//  composites it offscreen where the window server's backdrop is gone
//  (`Materials.swift`) — holds by construction rather than by care.
//
//  Under Increase Contrast or Reduce Transparency the root is an opaque
//  `#141414` view instead (DESIGN §10), and `refresh(window:design:)` swaps the
//  root when either setting changes, moving the hosting view across.
//
//  macOS 26, compile-only here (LD9, D36): the root is an `NSGlassEffectView`
//  tinted `#0B0B10` at 60 %, the hosting view in its `contentView`. It runs
//  nowhere until the M6b beta.
//
//  The window controller (S2's) constructs the window; this file only sets it
//  up, so it can be tested on a window that is never shown.

import AppKit

@MainActor
public struct CompanionWindowChrome {
    /// Titled, closable, minimisable, content under the titlebar — and not
    /// resizable (D3).
    public static let styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]

    /// Which root a design context gets.
    public enum Root: Sendable, Equatable {
        /// `NSVisualEffectView` and the smoke (macOS 14–15).
        case glass
        /// `NSGlassEffectView` (macOS 26).
        case liquidGlass
        /// An opaque `#141414` view: Increase Contrast or Reduce Transparency.
        case opaque
    }

    public init() {}

    /// The window's design context from the system's settings: always dark
    /// (O1), opaque under Increase Contrast or Reduce Transparency by
    /// `AccessibilityPreferences.wantsOpaqueChrome(increaseContrast:reduceTransparency:)`
    /// — the rule the kit inside asks too, so the root and the kit agree
    /// (the M6b review). App calls it with NSWorkspace's values
    /// (`CompanionWindowController`), when the window is made and on every
    /// accessibility change.
    public static func design(reduceMotion: Bool, increaseContrast: Bool, reduceTransparency: Bool) -> DesignContext {
        DesignContext(
            reduceMotion: reduceMotion,
            opaqueChrome: AccessibilityPreferences.wantsOpaqueChrome(
                increaseContrast: increaseContrast, reduceTransparency: reduceTransparency
            ),
            dark: true
        )
    }

    /// The root for a design context on the running system.
    public static func root(for design: DesignContext) -> Root {
        if design.opaqueChrome { return .opaque }
        if #available(macOS 26, *) { return .liquidGlass }
        return .glass
    }

    /// Sets the window's frame, flags and appearance, and installs its root.
    public func apply(to window: NSWindow, design: DesignContext) {
        window.styleMask = Self.styleMask
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = Tokens.Obsidian.Window.isMovableByWindowBackground
        // Always dark (O1) — and from M10a the popover is too
        // (`PopoverPanelController`).
        window.appearance = NSAppearance(named: .darkAqua)
        window.setContentSize(Tokens.Obsidian.Window.size)
        installRoot(in: window, design: design)
    }

    /// Places the SwiftUI hosting view above the glass, filling the window.
    public func install(_ hosting: NSView, in window: NSWindow) {
        guard let root = window.contentView else { return }
        let container = Self.container(in: root)
        hosting.removeFromSuperview()
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
    }

    /// Re-installs the root after an accessibility change, keeping the hosting
    /// view. Does nothing when the root would not change.
    public func refresh(window: NSWindow, design: DesignContext) {
        guard let current = window.contentView, Self.kind(of: current) != Self.root(for: design) else { return }
        let hosting = Self.hostedView(in: window)
        installRoot(in: window, design: design)
        if let hosting { install(hosting, in: window) }
    }

    /// The view the chrome hosts content in, if one is installed.
    public static func hostedView(in window: NSWindow) -> NSView? {
        guard let root = window.contentView else { return nil }
        return container(in: root).subviews.last { !($0 is ObsidianSmokeView) }
    }

    // MARK: - Roots

    private func installRoot(in window: NSWindow, design: DesignContext) {
        let root: NSView
        switch Self.root(for: design) {
        case .opaque:
            root = ObsidianOpaqueRootView()
            window.isOpaque = true
            window.backgroundColor = Tokens.Obsidian.Opaque.root.nsColor
        case .glass:
            root = Self.glassRoot()
            Self.makeTransparent(window)
        case .liquidGlass:
            if #available(macOS 26, *) {
                root = Self.liquidGlassRoot()
            } else {
                root = Self.glassRoot()
            }
            Self.makeTransparent(window)
        }
        window.contentView = root
    }

    /// The glass needs the window's own background out of the way, or the
    /// frame view paints it under the effect view (INFERRED; judged on
    /// screen, DESIGN §13).
    private static func makeTransparent(_ window: NSWindow) {
        window.isOpaque = false
        window.backgroundColor = .clear
    }

    private static func glassRoot() -> NSView {
        let effect = NSVisualEffectView()
        effect.material = Tokens.Obsidian.Base.material
        effect.blendingMode = Tokens.Obsidian.Base.blending
        // Always active: the companion is the one activating window, but the
        // glass must not grey out behind a sheet or while another app is
        // front (DESIGN §6.3's rule for the popover, kept here).
        effect.state = Tokens.Obsidian.Base.state
        effect.isEmphasized = false
        let smoke = ObsidianSmokeView(frame: effect.bounds)
        smoke.autoresizingMask = [.width, .height]
        effect.addSubview(smoke)
        return effect
    }

    @available(macOS 26, *)
    private static func liquidGlassRoot() -> NSView {
        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.tintColor = ObsidianSurface.liquidGlassTint.nsColor
        glass.cornerRadius = Tokens.Obsidian.Window.cornerRadius
        glass.contentView = ObsidianGlassContentView()
        return glass
    }

    /// Where the hosting view goes inside a root.
    private static func container(in root: NSView) -> NSView {
        if #available(macOS 26, *), let glass = root as? NSGlassEffectView, let content = glass.contentView {
            return content
        }
        return root
    }

    private static func kind(of root: NSView) -> Root {
        if root is ObsidianOpaqueRootView { return .opaque }
        if #available(macOS 26, *), root is NSGlassEffectView { return .liquidGlass }
        return .glass
    }
}

// MARK: - The chrome's views

/// The smoke over the glass, with the window's inset hairline and its top
/// highlight. A sibling of the hosting view, under it, so nothing SwiftUI does
/// can clip it or the effect view below.
final class ObsidianSmokeView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        updateLayer()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    /// Clicks go to the content above; the smoke is paint.
    override func hitTest(_: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        guard let layer else { return }
        let window = Tokens.Obsidian.Window.self
        layer.backgroundColor = Tokens.Obsidian.Base.smoke.nsColor.cgColor
        layer.cornerRadius = window.cornerRadius
        layer.masksToBounds = true
        layer.borderColor = window.hairline.nsColor.cgColor
        layer.borderWidth = 1 / max(self.window?.backingScaleFactor ?? 1, 1)
        let highlight = layer.sublayers?.first { $0.name == Self.highlightName } ?? {
            let line = CALayer()
            line.name = Self.highlightName
            layer.addSublayer(line)
            return line
        }()
        highlight.backgroundColor = window.topHighlight.nsColor.cgColor
        highlight.frame = CGRect(x: 0, y: bounds.height - layer.borderWidth,
                                 width: bounds.width, height: layer.borderWidth)
    }

    override func layout() {
        super.layout()
        needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    private static let highlightName = "obsidian.topHighlight"
}

/// The opaque root under Increase Contrast or Reduce Transparency: `#141414`
/// with a 1 pt white 32 % hairline, and no highlight (DESIGN §10).
final class ObsidianOpaqueRootView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        updateLayer()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }
    override var isOpaque: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        layer.backgroundColor = Tokens.Obsidian.Opaque.root.nsColor.cgColor
        layer.cornerRadius = Tokens.Obsidian.Window.cornerRadius
        layer.borderColor = Tokens.Obsidian.Opaque.hairline.nsColor.cgColor
        layer.borderWidth = Tokens.Obsidian.Opaque.hairlineWidth
    }
}

/// The content of the macOS 26 glass root.
final class ObsidianGlassContentView: NSView {}
