//  SpotlightBar.swift — the bare bar, its beads, the memory icon and the
//  card's corner (M10a lane P1; the plan's §1 steps 1–3 and 5; DESIGN
//  decisions 305, 314, 315).
//
//  The bar is **the field alone** in glass: no chips, no context line, no
//  tag, no mode glyph — the caret is its focus — with the capture button
//  inside its trailing edge. When the pointer moves, the two icons pinch
//  off its end as beads (model & effort, past conversations); the first
//  letter flows them back (`SpotlightBeads`). Tab reaches them tucked or
//  not, and VoiceOver sees them tucked. While a memory note goes along a
//  small memory bead sits at the far end, typing or not (T33).
//
//  The field is **one** view through every state: the bar's in Prompt and
//  the card's bottom row after ⏎, the same `PromptFieldView` in the same
//  structural slot of `PopoverView`, so the caret and the first responder
//  survive the growth (`theFieldIsTheSameViewBeforeAndAfterTheSend`).

import AppKit
import GlintCore
import SwiftUI

// MARK: - The field and the capture button

/// The field's row: the field and, inside the trailing edge, the capture
/// button. The bar's in Prompt, the card's bottom row after ⏎.
struct SpotlightFieldRow: View {
    @Bindable var model: SessionModel
    let router: PopoverKeyRouter

    private var scale: TextScale { model.textScale }
    private var lineCount: Int { max(1, model.fieldLineCount) }

    var body: some View {
        HStack(spacing: 0) {
            field
            if model.showsCaptureButton {
                BarCaptureButton(isFocused: model.focus == .captureButton,
                                 action: { router.perform(.startCapture) })
                    .padding(.leading, SpotlightMetric.captureGap)
            }
        }
        .padding(.leading, SpotlightMetric.rowLeading)
        .padding(.trailing, SpotlightMetric.rowTrailing)
        .frame(height: SpotlightMetric.barHeight(lines: lineCount, scale: scale))
        .animation(Tokens.Motion.appear(reduceMotion: AccessibilityPreferences.shared.reduceMotion),
                   value: lineCount)
    }

    /// The field reports what it is; the model keeps it. Each write is
    /// guarded because the field also reports while `updateNSView` re-lays
    /// it out (`PromptCapsule`'s rule, unchanged).
    private var field: some View {
        let font = PopoverLayout.scaledFont(Tokens.Typography.AppKitFont.prompt, by: scale)
        let lineHeight = PopoverLayout.scaled(Tokens.Typography.AppKitFont.promptLineHeight, by: scale)
        return PromptFieldView(
            text: $model.promptText,
            placeholder: model.placeholder,
            modeName: model.fieldAccessibilityHint,
            isFocused: model.focus == .field,
            onReturn: { key in
                router.handleFromField(KeyChord(.enterOrReturn, shift: key.shift), isRepeat: key.isRepeat)
            },
            onCancel: { isRepeat in router.handleFromField(KeyChord(.escape), isRepeat: isRepeat) },
            onTab: { forward in router.handleFromField(KeyChord(.tab, shift: !forward)) },
            onLineCountChange: { count in
                guard model.fieldLineCount != count else { return }
                model.fieldLineCount = count
            },
            onSelectionChange: { hasSelection in
                guard model.fieldHasSelection != hasSelection else { return }
                model.fieldHasSelection = hasSelection
            },
            onBecomeFirstResponder: { model.focusField() },
            font: font
        )
        .frame(maxWidth: .infinity)
        // Sized to the lines it lays out, so the text sits on the row's
        // centre at every height (`PromptCapsule`'s rule).
        .frame(height: CGFloat(min(lineCount, Tokens.Metric.maxCapsuleLines)) * lineHeight)
    }
}

/// The capture button inside the bar's trailing edge (O1): a white symbol
/// and nothing behind it — the probe's — with its tooltip, reachable by Tab
/// and pressed with ⏎ or ␣.
struct BarCaptureButton: View {
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Tokens.Palette.glassPrimaryInk)
                .frame(width: SpotlightMetric.captureWidth, height: 30)
                .contentShape(Rectangle())
                .focusRing(RoundedRectangle(cornerRadius: Tokens.Shape.buttonRadius, style: .continuous),
                           isFocused: isFocused)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(Copy.Field.addScreenshot)
        .accessibilityLabel(Copy.AXLabel.captureButton)
    }
}

// MARK: - The bar, its beads and the memory bead

/// The field's slot, in every state that has a field: in Prompt the bar's
/// row — the field at the bar's width, the two bead icons beside its end and
/// the memory icon at the far end — and in the card its bottom row. **One
/// view in one place** of `PopoverView` whatever the state, so the field's
/// text view, its caret and the first responder go down with the growth
/// rather than being rebuilt. The glass under it is `SpotlightMainSurface`.
struct SpotlightBarRow: View {
    @Bindable var model: SessionModel
    let router: PopoverKeyRouter
    let design: DesignContext
    /// Prompt's bar; false for the card's bottom row.
    let isBar: Bool

    private var height: CGFloat {
        SpotlightMetric.barHeight(lines: max(1, model.fieldLineCount), scale: model.textScale)
    }

    var body: some View {
        let out = isBar && model.beadsOut
        let memory = isBar && model.showsMemoryIcon
        let width = isBar ? SpotlightMetric.barWidth(beadsOut: out, hasMemoryIcon: memory) : Tokens.Metric.popoverWidth
        SpotlightFieldRow(model: model, router: router)
            .frame(width: width, height: height)
            .frame(width: Tokens.Metric.popoverWidth, height: height, alignment: .topLeading)
            .overlay(alignment: .topLeading) {
                if isBar {
                    ForEach(Array(PopoverIcon.allCases.enumerated()), id: \.element) { index, icon in
                        beadIcon(icon, index: index, out: out, memory: memory)
                    }
                    memoryIcon(shown: memory)
                }
            }
            .animation(SpotlightBeadMotion.animation(out: out, reduceMotion: design.reduceMotion), value: out)
            .animation(Tokens.Motion.quick(reduceMotion: design.reduceMotion), value: memory)
    }

    private var rowCenterY: CGFloat { height - SpotlightMetric.barHeight / 2 }

    /// An icon on its bead: it sharpens from a blur once the bead is out,
    /// and stays in the tree tucked, so Tab and VoiceOver reach it there.
    private func beadIcon(_ icon: PopoverIcon, index: Int, out: Bool, memory: Bool) -> some View {
        SpotlightIconButton(symbol: icon.symbolName, label: SpotlightIconLabel.of(icon),
                            glyph: SpotlightMetric.beadGlyph, isFocused: model.focus == .icon(icon),
                            action: { router.perform(.openIcon(icon)) })
            .frame(width: SpotlightMetric.bead, height: SpotlightMetric.bead)
            .opacity(out ? 1 : 0)
            .blur(radius: out || design.reduceMotion ? 0 : 6)
            .allowsHitTesting(out)
            .position(x: SpotlightMetric.beadCenterX(index, out: true, hasMemoryIcon: memory), y: rowCenterY)
    }

    /// The memory icon (T33): there while a note goes along, typing or not;
    /// a click, ⏎ or ␣ opens the notes, where ⌫ on a row drops one.
    @ViewBuilder
    private func memoryIcon(shown: Bool) -> some View {
        if shown, let disclosure = model.sendDisclosure {
            MemoryIconButton(notes: disclosure.memoryNotes, isFocused: model.focus == .memoryIcon,
                             action: { router.perform(.openMemoryNotes) })
                .frame(width: Tokens.Metric.memoryIconSize, height: Tokens.Metric.memoryIconSize)
                .position(x: SpotlightMetric.memoryCenterX, y: rowCenterY)
                .transition(.opacity)
        }
    }
}

/// The beads' movement (the probe's slide): out over 500 ms with the
/// overshoot of a drop pinching off, back over 350 ms; under Reduce Motion
/// at once, where they materialise or fade in place.
enum SpotlightBeadMotion {
    static func animation(out: Bool, reduceMotion: Bool) -> Animation {
        guard !reduceMotion else { return .easeOut(duration: Tokens.Motion.quickDuration) }
        return out
            ? .timingCurve(0.3, 1.35, 0.45, 1, duration: Tokens.Motion.Spotlight.iconsOutDuration)
            : .timingCurve(0.5, 0, 0.75, 0, duration: Tokens.Motion.Spotlight.firstLetterDuration)
    }
}

/// The glass under the bar and the card: **one shape** that is the bar in
/// Prompt and grows into the card on ⏎, carrying the field down with its
/// bottom edge — with, in Prompt, the two beads and the memory bead on the
/// same container, so the beads pinch off the bar's end. Then the step's
/// even tint over every shape as one silhouette, the edge light, and the
/// empty glass the popover is dragged by.
struct SpotlightMainSurface: View {
    @Bindable var model: SessionModel
    let design: DesignContext
    let isBar: Bool
    let edge: EdgeLightPhase

    @Namespace private var glass

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let out = isBar && model.beadsOut
            let memory = isBar && model.showsMemoryIcon
            let width = isBar ? SpotlightMetric.barWidth(beadsOut: out, hasMemoryIcon: memory)
                : Tokens.Metric.popoverWidth
            let radius = isBar ? SpotlightMetric.barRadius : SpotlightMetric.cardRadius
            let surface = SpotlightSurface.current(opaqueChrome: design.opaqueChrome)
            let rowY = height - SpotlightMetric.barHeight / 2
            ZStack(alignment: .topLeading) {
                surfaces(surface, width: width, height: height, radius: radius, out: out, memory: memory, rowY: rowY)
                frost(surface, width: width, height: height, radius: radius, out: out, memory: memory, rowY: rowY)
                GlassDragHandle()
                    .frame(width: width, height: height)
                EdgeLightView(phase: edge, cornerRadius: radius)
                    .frame(width: width, height: height)
            }
            .frame(width: Tokens.Metric.popoverWidth, height: height, alignment: .topLeading)
            .animation(SpotlightBeadMotion.animation(out: out, reduceMotion: design.reduceMotion), value: out)
        }
    }

    private func beadDiameter(out: Bool, on surface: SpotlightSurface) -> CGFloat {
        out || surface != .liquidGlass ? SpotlightMetric.bead : SpotlightMetric.bead * SpotlightMetric.tuckedScale
    }

    @ViewBuilder
    private func surfaces(_ surface: SpotlightSurface, width: CGFloat, height: CGFloat, radius: CGFloat,
                          out: Bool, memory: Bool, rowY: CGFloat) -> some View
    {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let memorySide = Tokens.Metric.memoryIconSize
        switch surface {
        case .liquidGlass:
            if #available(macOS 26, *) {
                SpotlightGlassContainer {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .frame(width: width, height: height)
                            .glassEffect(.regular, in: shape)
                            .glassEffectID("bar", in: glass)
                            .position(x: width / 2, y: height / 2)
                        if isBar {
                            // Tucked, a bead sits inside the bar's end, where
                            // the container blends it in; out, it stands apart.
                            ForEach(0 ..< 2, id: \.self) { index in
                                let diameter = beadDiameter(out: out, on: surface)
                                Color.clear
                                    .frame(width: diameter, height: diameter)
                                    .glassEffect(.regular, in: Circle())
                                    .glassEffectID("bead\(index)", in: glass)
                                    .position(x: SpotlightMetric.beadCenterX(index, out: out, hasMemoryIcon: memory),
                                              y: rowY)
                            }
                        }
                        if memory {
                            Color.clear
                                .frame(width: memorySide, height: memorySide)
                                .glassEffect(.regular, in: Circle())
                                .glassEffectID("memory", in: glass)
                                .position(x: SpotlightMetric.memoryCenterX, y: rowY)
                        }
                    }
                    .frame(width: Tokens.Metric.popoverWidth, height: height, alignment: .topLeading)
                }
                .allowsHitTesting(false)
            }
        case .material:
            ZStack(alignment: .topLeading) {
                VisualEffectBackground(material: .hudWindow, cornerRadius: radius, shadow: nil, dark: true)
                    .overlay { shape.strokeBorder(SpotlightInk.materialEdge, lineWidth: design.hairline) }
                    .frame(width: width, height: height)
                if isBar {
                    // No glass to blend: a bead fades where it rests, on its
                    // own alpha.
                    ForEach(0 ..< 2, id: \.self) { index in
                        BeadMaterial(diameter: SpotlightMetric.bead, shown: out)
                            .frame(width: SpotlightMetric.bead, height: SpotlightMetric.bead)
                            .position(x: SpotlightMetric.beadCenterX(index, out: true, hasMemoryIcon: memory), y: rowY)
                    }
                    BeadMaterial(diameter: memorySide, shown: memory)
                        .frame(width: memorySide, height: memorySide)
                        .position(x: SpotlightMetric.memoryCenterX, y: rowY)
                }
            }
            .frame(width: Tokens.Metric.popoverWidth, height: height, alignment: .topLeading)
            .allowsHitTesting(false)
        case .solid:
            ZStack(alignment: .topLeading) {
                solid(shape).frame(width: width, height: height)
                if out {
                    ForEach(0 ..< 2, id: \.self) { index in
                        solid(Circle())
                            .frame(width: SpotlightMetric.bead, height: SpotlightMetric.bead)
                            .position(x: SpotlightMetric.beadCenterX(index, out: true, hasMemoryIcon: memory), y: rowY)
                    }
                }
                if memory {
                    solid(Circle())
                        .frame(width: memorySide, height: memorySide)
                        .position(x: SpotlightMetric.memoryCenterX, y: rowY)
                }
            }
            .frame(width: Tokens.Metric.popoverWidth, height: height, alignment: .topLeading)
            .allowsHitTesting(false)
        }
    }

    private func solid(_ shape: some InsettableShape) -> some View {
        shape.fill(Tokens.Palette.opaqueBackground)
            .overlay { shape.strokeBorder(Tokens.Palette.hairline, lineWidth: design.surfaceStrokeWidth) }
    }

    /// The step's black over every shape as one silhouette, so where a bead
    /// overlaps the bar it is not darkened twice (the probe's frost layer):
    /// a layer of its own over the glass, never a modifier on it. None on
    /// the solid surface.
    @ViewBuilder
    private func frost(_ surface: SpotlightSurface, width: CGFloat, height: CGFloat, radius: CGFloat,
                       out: Bool, memory: Bool, rowY: CGFloat) -> some View
    {
        if surface != .solid, design.glassTint > 0 {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.black)
                    .frame(width: width, height: height)
                if isBar, out || surface == .liquidGlass {
                    ForEach(0 ..< 2, id: \.self) { index in
                        let diameter = beadDiameter(out: out, on: surface)
                        Circle()
                            .fill(Color.black)
                            .frame(width: diameter, height: diameter)
                            .position(x: SpotlightMetric.beadCenterX(index, out: out, hasMemoryIcon: memory), y: rowY)
                    }
                }
                if memory {
                    Circle()
                        .fill(Color.black)
                        .frame(width: Tokens.Metric.memoryIconSize, height: Tokens.Metric.memoryIconSize)
                        .position(x: SpotlightMetric.memoryCenterX, y: rowY)
                }
            }
            .frame(width: Tokens.Metric.popoverWidth, height: height, alignment: .topLeading)
            .compositingGroup()
            .opacity(design.glassTint)
            .allowsHitTesting(false)
        }
    }
}

/// The two icons' names, as VoiceOver and the tooltip say them.
enum SpotlightIconLabel {
    static func of(_ icon: PopoverIcon) -> String {
        switch icon {
        case .modelEffort: Copy.ModelEffort.title
        case .pastConversations: Copy.PastConversations.iconLabel
        }
    }
}

/// A white SF Symbol and nothing behind it: the step's tint keeps it at 3:1
/// over a white page. No shadow, no glow; the luminance ring when Tab is on
/// it (decision 302).
struct SpotlightIconButton: View {
    let symbol: String
    let label: String
    let glyph: CGFloat
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: glyph, weight: .medium))
                .foregroundStyle(Tokens.Palette.glassPrimaryInk)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Circle())
                .focusRing(Circle(), isFocused: isFocused)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The memory icon's button: its notes named for VoiceOver, in the order
/// they are sent.
struct MemoryIconButton: View {
    let notes: [MemoryControlState.Note]
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: Copy.MemoryIcon.symbolName)
                .font(.system(size: SpotlightMetric.memoryGlyph, weight: .medium))
                .foregroundStyle(Tokens.Palette.glassPrimaryInk)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Circle())
                .focusRing(Circle(), isFocused: isFocused)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(Copy.MemoryIcon.help(count: notes.count))
        .accessibilityLabel(Copy.MemoryIcon.label(count: notes.count))
        .accessibilityValue(Copy.MemoryIcon.value(notes))
        .accessibilityHint(Copy.MemoryIcon.hint)
    }
}

// MARK: - The card's corner

/// The card's top corner: the two icons small, Pin beside them (and the
/// pinned mark once pinned), and the memory icon while a note goes along —
/// in a row of their own, so no line of the conversation runs under them.
struct CardCornerRow: View {
    @Bindable var model: SessionModel
    let router: PopoverKeyRouter

    var body: some View {
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            if !model.icons.isEmpty {
                HStack(spacing: SpotlightMetric.miniSpacing) {
                    ForEach(model.icons, id: \.self) { icon in
                        SpotlightIconButton(symbol: icon.symbolName, label: SpotlightIconLabel.of(icon), glyph: 13,
                                            isFocused: model.focus == .icon(icon),
                                            action: { router.perform(.openIcon(icon)) })
                            .frame(width: SpotlightMetric.miniSize, height: SpotlightMetric.miniSize)
                    }
                }
                .padding(SpotlightMetric.cornerPad)
                .overlay(Capsule().strokeBorder(Tokens.Palette.glassSecondaryInk.opacity(0.35), lineWidth: 0.5))
            }
            if let corner = model.pinCorner {
                PinCornerView(corner: corner, scale: model.textScale, isFocused: model.focus == .conversation,
                              action: { router.perform(.openConversationControl) })
            }
            if model.showsMemoryIcon, let disclosure = model.sendDisclosure {
                MemoryIconButton(notes: disclosure.memoryNotes, isFocused: model.focus == .memoryIcon,
                                 action: { router.perform(.openMemoryNotes) })
                    .frame(width: SpotlightMetric.miniSize, height: SpotlightMetric.miniSize)
            }
        }
        .frame(height: SpotlightMetric.cornerHeight)
        .padding(.top, SpotlightMetric.cornerTop)
        .padding(.trailing, SpotlightMetric.cornerTrailing)
        .frame(width: Tokens.Metric.popoverWidth, height: SpotlightMetric.cornerRowHeight, alignment: .topTrailing)
    }
}
