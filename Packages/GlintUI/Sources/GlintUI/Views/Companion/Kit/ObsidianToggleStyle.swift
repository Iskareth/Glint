//  ObsidianToggleStyle.swift — the companion's switch (DESIGN §13).
//
//  36×20, radius 10, a 16 pt knob. On: white 90 % with a soft white glow and
//  an ink knob at the trailing end. Off: a white 25 % ring and a white 55 %
//  knob at the leading end — the knob, not the ring, is what carries "off" at
//  ≥ 3:1 (`ObsidianContrastTests`, the `.knob` role).
//
//  The style draws the switch only; the toggle's label is kept for VoiceOver
//  (`accessibilityRepresentation`), so a row can say what the switch does in
//  its own title and the switch still announces itself as that setting.
//  Space toggles it with keyboard focus; the knob slides on `motion.spring`,
//  and under Reduce Motion it moves on the same frame.

import SwiftUI

public struct ObsidianToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        ObsidianSwitch(configuration: configuration)
    }
}

struct ObsidianSwitch: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        DesignContextBox { design in
            let switchTokens = Tokens.Obsidian.Switch.self
            let shape = RoundedRectangle(cornerRadius: switchTokens.radius, style: .continuous)
            let isOn = configuration.isOn
            Button {
                configuration.isOn.toggle()
            } label: {
                ZStack(alignment: .topLeading) {
                    if isOn {
                        shape
                            .fill(switchTokens.onFill.color)
                            .shadow(color: design.opaqueChrome ? .clear : switchTokens.onGlow.color,
                                    radius: switchTokens.onGlowRadius / 2)
                    } else {
                        shape.strokeBorder(
                            design.opaqueChrome ? Tokens.Obsidian.Opaque.hairline.color : switchTokens.offBorder.color,
                            lineWidth: ObsidianSurface.hairlineWidth(design)
                        )
                    }
                    Circle()
                        .fill(isOn ? switchTokens.onKnob.color
                            : ObsidianSurface.ink(.knob, on: .panel, design: design))
                        .frame(width: switchTokens.knob, height: switchTokens.knob)
                        .offset(x: isOn ? switchTokens.onKnobX : switchTokens.offKnobX,
                                y: (switchTokens.size.height - switchTokens.knob) / 2)
                }
                .frame(width: switchTokens.size.width, height: switchTokens.size.height)
                .contentShape(shape)
                .animation(Tokens.Motion.appear(reduceMotion: design.reduceMotion), value: isOn)
            }
            .buttonStyle(.plain)
            .modifier(SwitchFocus(shape: shape))
            .opacity(isEnabled ? 1 : Tokens.Obsidian.Ink.disabledControl)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
            }
        }
    }
}

/// The switch's focus: the ring follows the track.
private struct SwitchFocus<S: InsettableShape>: ViewModifier {
    let shape: S
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .focusEffectDisabled()
            .obsidianFocusRing(shape, isFocused: focused)
    }
}
