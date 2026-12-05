//  ObsidianSurface.swift — the companion window's layers and the inks drawn on
//  them (DESIGN §13).
//
//  Two questions every Obsidian view asks, answered in one place:
//
//    · what is this layer made of — the glass's material and smoke, a tint
//      over what is beneath, or, under Increase Contrast or Reduce
//      Transparency, an opaque colour that replaces it (DESIGN §10);
//    · what ink does this role take *here* — because the same quiet line is
//      white 66 % on the base and 70 % on a panel, where a lighter backdrop
//      would otherwise take it under 4.5:1 (D40).
//
//  The views draw what these return and `ObsidianContrastTests` measures what
//  these return, composited over the glass's recorded endpoints, so the
//  numbers the tests pass are the numbers on screen.

import AppKit
import SwiftUI

/// A surface of the companion window, bottom to top.
public enum ObsidianLayer: CaseIterable, Sendable {
    /// The window's glass: the material and its smoke.
    case base
    /// Settings' sidebar, darkened over the base.
    case rail
    /// A rounded slab of rows over the base.
    case panel
    /// A control's own well inside a panel (the picker).
    case control
    /// The Welcome bloom at its peak, over the base.
    case hero

    /// The layer this one is painted over, or nil for the glass itself.
    public var beneath: ObsidianLayer? {
        switch self {
        case .base: nil
        case .rail, .panel, .hero: .base
        case .control: .panel
        }
    }

    /// This layer and everything under it, bottom first.
    public var stack: [ObsidianLayer] {
        var layers = [self]
        var current = self
        while let below = current.beneath {
            layers.insert(below, at: 0)
            current = below
        }
        return layers
    }
}

/// What a layer is made of.
public struct ObsidianFill: Sendable, Equatable {
    /// The material behind the window. The base only, and only as glass.
    public let material: NSVisualEffectView.Material?
    /// Painted over whatever is beneath. Nil when the layer adds nothing.
    public let tint: ObsidianRGBA?
    /// Replaces everything beneath: the opaque branch (DESIGN §10).
    public let opaque: ObsidianRGBA?
    /// The layer's inset hairline.
    public let border: ObsidianRGBA?
    /// A 1 px highlight along the layer's top edge.
    public let rim: ObsidianRGBA?

    public init(
        material: NSVisualEffectView.Material? = nil,
        tint: ObsidianRGBA? = nil,
        opaque: ObsidianRGBA? = nil,
        border: ObsidianRGBA? = nil,
        rim: ObsidianRGBA? = nil
    ) {
        self.material = material
        self.tint = tint
        self.opaque = opaque
        self.border = border
        self.rim = rim
    }

    /// What a view paints for the layer itself: the opaque colour, or the
    /// tint, or nothing.
    public var paint: ObsidianRGBA? { opaque ?? tint }
}

/// An ink role — what a piece of text or a glyph *is*, not how bright it is.
/// The brightness comes from the role and the layer it is drawn on.
public enum ObsidianInk: CaseIterable, Sendable {
    /// Titles: a pane's, the Welcome's, an empty state's.
    case primary
    /// A row's title, a link.
    case row
    /// Strong secondary text: the picker's label, the slider's readout, the
    /// Welcome's first paragraph.
    case strong
    /// A readout or a section label.
    case readout
    /// A detail line under a row's title, or a line under a panel.
    case detail
    /// A quiet control label: the `Record` control, an unselected segment.
    case control
    /// The rail's rows, label and glyph.
    case sidebar
    /// The selected rail row and the keycaps' glyphs.
    case selected
    /// A completed step in the timeline.
    case timelineDone
    /// A glyph: the warning line's.
    case glyph
    /// A readout's ring — missing, or dashed while checking.
    case ring
    /// The picker's chevrons.
    case chevron
    /// The switch's knob when off — the one mark that says "off".
    case knob
    /// The focus ring.
    case focus
    /// A control that cannot be used. Exempt from contrast (WCAG 1.4.3).
    case disabled

    /// What a role must reach over its backdrop (DESIGN §10): 4.5:1 for text,
    /// 3:1 for a glyph, a control's state or the focus ring, nothing for a
    /// disabled control.
    public var floor: Double {
        switch self {
        case .primary, .row, .strong, .readout, .detail, .control, .sidebar, .selected, .timelineDone: 4.5
        case .glyph, .ring, .chevron, .knob, .focus: 3
        case .disabled: 0
        }
    }
}

/// The two answers, read by every Obsidian view.
public enum ObsidianSurface {
    /// What `layer` is made of in this design context.
    public static func fill(_ layer: ObsidianLayer, _ design: DesignContext) -> ObsidianFill {
        typealias O = Tokens.Obsidian
        if design.opaqueChrome {
            switch layer {
            case .base, .rail, .control:
                return ObsidianFill(opaque: O.Opaque.root, border: O.Opaque.hairline)
            case .panel:
                return ObsidianFill(opaque: O.Opaque.panel, border: O.Opaque.hairline)
            case .hero:
                // No glow, bloom or halo (DESIGN §10).
                return ObsidianFill(opaque: O.Opaque.root)
            }
        }
        switch layer {
        case .base:
            return ObsidianFill(material: O.Base.material, tint: O.Base.smoke,
                                border: O.Window.hairline, rim: O.Window.topHighlight)
        case .rail:
            return ObsidianFill(tint: O.Rail.fill, border: O.Rail.hairline)
        case .panel:
            return ObsidianFill(tint: O.Panel.fill, border: O.Panel.border, rim: O.Panel.rim)
        case .control:
            return ObsidianFill(tint: O.Picker.fill, border: O.Picker.border)
        case .hero:
            return ObsidianFill(tint: O.Welcome.bloom)
        }
    }

    /// The ink `role` takes on `layer`, as a number.
    ///
    /// The quiet roles are the ones a layer changes: 66 % on the base and the
    /// rail, 70 % on a panel or a control (D40), and higher on the bloom's
    /// peak, which no mockup line is drawn on. The opaque branch keeps the
    /// glass's values: its surfaces are darker than the glass's bright end, so
    /// every ratio rises (DESIGN §10).
    public static func inkLevel(_ role: ObsidianInk, on layer: ObsidianLayer, design _: DesignContext) -> ObsidianRGBA {
        typealias Ink = Tokens.Obsidian.Ink
        let quiet: Double = switch layer {
        case .base: Ink.readout
        case .rail: Ink.readout
        case .panel, .control: Ink.detailOnPanel
        case .hero: Ink.quietOnHero
        }
        let alpha: Double = switch role {
        case .primary: Ink.primary
        case .row: Ink.row
        case .strong: Ink.strong
        case .readout: quiet
        case .detail: layer == .base ? Ink.lineUnderPanel : quiet
        case .control: layer == .panel || layer == .control ? Tokens.Obsidian.Record.inkOnPanel : quiet
        case .sidebar: max(Ink.sidebar, quiet)
        case .selected: Ink.selected
        case .timelineDone: Ink.timelineDone
        case .glyph: Ink.glyph
        case .ring: Tokens.Obsidian.Readout.dotRing
        case .chevron: Ink.chevron
        case .knob: Tokens.Obsidian.Switch.offKnob.alpha
        case .focus: Tokens.Obsidian.Focus.ink
        case .disabled: Ink.disabled
        }
        return .white(alpha)
    }

    /// The same ink as a `Color`, for drawing.
    public static func ink(_ role: ObsidianInk, on layer: ObsidianLayer, design: DesignContext) -> Color {
        inkLevel(role, on: layer, design: design).color
    }

    /// The hairline's width: one device pixel on glass, 1 pt under opaque
    /// chrome (DESIGN §10).
    public static func hairlineWidth(_ design: DesignContext) -> CGFloat {
        design.opaqueChrome ? Tokens.Obsidian.Opaque.hairlineWidth : design.hairline
    }

    /// The rule between two rows on `layer` — a panel's rows, the rail's
    /// before Advanced: the layer's own white 8 % on glass, and under opaque
    /// chrome the opaque hairline, white 32 %, as every other hairline is
    /// there (DESIGN §13.7). Drawn `hairlineWidth(_:)` tall.
    public static func separator(on layer: ObsidianLayer, design: DesignContext) -> ObsidianRGBA {
        if design.opaqueChrome { return Tokens.Obsidian.Opaque.hairline }
        return layer == .rail ? Tokens.Obsidian.Rail.separator : Tokens.Obsidian.Panel.separator
    }

    /// The tint the macOS 26 glass takes on the rail and the panels: the
    /// smoke at 60 % (the glass research's Obsidian note; D36).
    public static let liquidGlassTint = Tokens.Obsidian.Base.smoke.with(alpha: 0.6)
}

extension View {
    /// The rail's and a panel's macOS 26 glass, behind `#available` and so
    /// compile-only on this Mac (D36): `glassEffect(.regular.tint(…), in:)`,
    /// never under opaque chrome. Judged in the M6b beta.
    @ViewBuilder
    func obsidianLayerGlass(_ shape: some Shape, design: DesignContext) -> some View {
        if #available(macOS 26, *), !design.opaqueChrome {
            glassEffect(.regular.tint(ObsidianSurface.liquidGlassTint.color), in: shape)
        } else {
            self
        }
    }
}
