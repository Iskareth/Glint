//  SpotlightGlass.swift — the glass every piece of the popover is drawn on
//  (M10a lane P1; the plan's §1 step 1 and §4; DESIGN decisions 307, 314).
//
//  Three surfaces, chosen once, as the glass probe chose them:
//
//    · **Liquid Glass** on macOS 26: SwiftUI's `glassEffect(.regular)` —
//      the blurred variant at every clearness step (`GlassDarkening
//      .variant`), never the unblurred `.clear` — inside one
//      `GlassEffectContainer`, so the bar's beads pinch off it and flow back.
//    · **The material** before macOS 26: `NSVisualEffectView` `.hudWindow`,
//      forced active, its corner its own mask (`VisualEffectBackground`), and
//      a faint hairline edge — the beads fade on the view's own alpha.
//    · **Solid** under Reduce Transparency or Increase Contrast: the opaque
//      window background and a 1 pt edge, where both inks hold 4.5:1.
//
//  Over the glass and the material, **one even black tint** for the user's
//  clearness step (28 / 48 / 68 %, `DesignContext.glassTint`), laid over the
//  whole shape and nothing else. **Nothing is drawn behind text or icons** —
//  no scrim, no glow, no shadow (the owner's 2026-11-23 calls).
//
//  **Nothing is ever applied over a surface.** A SwiftUI opacity, blur or clip
//  over glass, or over an `NSVisualEffectView`, renders it offscreen, where
//  the window server's backdrop is gone (`Materials.swift`, measured on the
//  probe). So the surfaces are backgrounds, the fades are the window's alpha
//  (`PopoverPanelController`) and a bead's own alpha, and only content above
//  a surface is ever faded or clipped.

import AppKit
import SwiftUI

/// Which surface draws the glass, from the design context alone.
public enum SpotlightSurface: Sendable, Equatable {
    case liquidGlass
    case material
    case solid

    @MainActor
    public static func current(opaqueChrome: Bool) -> SpotlightSurface {
        if opaqueChrome { return .solid }
        if let override { return override }
        if #available(macOS 26, *) { return .liquidGlass }
        return .material
    }

    /// The tests' and the demo's seam (as `DesignContextOverride` is): the
    /// material path on a Mac that draws Liquid Glass. Opaque chrome still
    /// wins. Nil in the app.
    @MainActor public static var override: SpotlightSurface?
}

/// The surfaces' inks that are not text: the material's faint edge and the
/// solid surface's.
enum SpotlightInk {
    /// The edge of the material: a faint hairline, never a rim (the probe's).
    static let materialEdge = Color.white.opacity(0.10)
}

extension View {
    /// This view on a piece of the popover's glass, in `shape`.
    func spotlightGlass(_ shape: some InsettableShape, design: DesignContext) -> some View {
        background { SpotlightGlassBackground(shape: shape, design: design) }
    }
}

/// One piece of glass: the surface, the even tint over it, and its edge.
struct SpotlightGlassBackground<S: InsettableShape>: View {
    let shape: S
    let design: DesignContext
    /// The material's corner radius (its mask); the glass and the solid
    /// surface take the shape itself.
    var materialRadius: CGFloat?

    var body: some View {
        let surface = SpotlightSurface.current(opaqueChrome: design.opaqueChrome)
        ZStack {
            switch surface {
            case .liquidGlass:
                if #available(macOS 26, *) {
                    Color.clear.glassEffect(.regular, in: shape)
                } else {
                    material
                }
            case .material:
                material
            case .solid:
                shape.fill(Tokens.Palette.opaqueBackground)
            }
            if design.glassTint > 0 {
                // The step's black, evenly, over the whole piece.
                shape.fill(Color.black.opacity(design.glassTint))
            }
            switch surface {
            case .liquidGlass:
                // Glass draws its own edge.
                EmptyView()
            case .material:
                shape.strokeBorder(SpotlightInk.materialEdge, lineWidth: design.hairline)
            case .solid:
                shape.strokeBorder(Tokens.Palette.hairline, lineWidth: design.surfaceStrokeWidth)
            }
            // The empty glass is where the popover is dragged from (DESIGN
            // decision 318): anything drawn over it takes its own clicks.
            GlassDragHandle()
        }
        .allowsHitTesting(true)
    }

    private var material: some View {
        VisualEffectBackground(material: .hudWindow, cornerRadius: materialRadius ?? SpotlightMetric.cardRadius,
                               shadow: nil, dark: true)
    }
}

/// The bar's glass and its beads blend into one shape while they are close
/// (macOS 26): the pinch. Before macOS 26 it is a plain stack.
struct SpotlightGlassContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: SpotlightMetric.glassSpacing) { content() }
        } else {
            content()
        }
    }
}

/// A bead's material before macOS 26: it fades on its **own** alpha, never a
/// SwiftUI opacity over it (the probe's `ProbeMaterial`).
struct BeadMaterial: NSViewRepresentable {
    let diameter: CGFloat
    let shown: Bool

    final class MaterialView: NSVisualEffectView {
        var targetAlpha: CGFloat = -1
        var maskDiameter: CGFloat = -1
    }

    func makeNSView(context _: Context) -> MaterialView {
        let view = MaterialView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        // A non-activating panel is never active: forced, or it greys out.
        view.state = .active
        view.isEmphasized = false
        view.targetAlpha = shown ? 1 : 0
        view.alphaValue = view.targetAlpha
        applyMask(to: view)
        return view
    }

    func updateNSView(_ view: MaterialView, context _: Context) {
        applyMask(to: view)
        let target: CGFloat = shown ? 1 : 0
        guard view.targetAlpha != target else { return }
        view.targetAlpha = target
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            view.animator().alphaValue = target
        }
    }

    private func applyMask(to view: MaterialView) {
        guard view.maskDiameter != diameter else { return }
        view.maskDiameter = diameter
        view.maskImage = VisualEffectBackground.mask(cornerRadius: diameter / 2)
    }
}

/// The empty glass moves the popover (DESIGN decision 318, the owner's
/// 2026-11-05 item): a press on it hands the drag to the window server,
/// which moves the panel under the pointer. The panel stays non-activating
/// and the source app keeps the focus (DESIGN §3); the controller takes the
/// new place as the popover's (`PopoverPanelController.windowDidMove`).
struct GlassDragHandle: NSViewRepresentable {
    final class HandleView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return super.mouseDown(with: event) }
            window.performDrag(with: event)
        }

        // The handle is the glass, not a control: VoiceOver has nothing here.
        override func isAccessibilityElement() -> Bool { false }
    }

    func makeNSView(context _: Context) -> HandleView { HandleView() }
    func updateNSView(_: HandleView, context _: Context) {}
}
