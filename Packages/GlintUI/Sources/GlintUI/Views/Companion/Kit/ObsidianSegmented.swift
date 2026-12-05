//  ObsidianSegmented.swift — a choice of a few, side by side (DESIGN §13).
//
//  A 26 pt track with a white 12 % border; 22 pt segments with 10 pt semibold
//  uppercase labels. The selected one is a white 90 % pill with ink-dark text;
//  the others are white 70 % (the panel's quiet ink).
//
//  One focus stop, as a system segmented control is: ← and → move the
//  selection while it has focus, and VoiceOver sees each segment as a button
//  that is selected or not.

import SwiftUI

public struct ObsidianSegmented<Value: Hashable>: View {
    /// One segment: its value and its title, in sentence case (D4).
    public struct Option: Identifiable {
        public let value: Value
        public let title: String
        public var id: Value { value }

        public init(_ value: Value, title: String) {
            self.value = value
            self.title = title
        }
    }

    @Binding private var selection: Value
    private let options: [Option]
    private let label: String

    /// `label` names the control for VoiceOver ("Where the spark shows").
    /// It is required: every control carries an accessibility label (§13.5).
    public init(selection: Binding<Value>, options: [Option], label: String) {
        _selection = selection
        self.options = options
        self.label = label
    }

    public var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.Segmented.self
            let track = RoundedRectangle(cornerRadius: tokens.trackRadius, style: .continuous)
            HStack(spacing: tokens.segmentGap) {
                ForEach(options) { option in
                    segment(option, design: design)
                }
            }
            .padding(tokens.trackPadding)
            .frame(height: tokens.trackHeight)
            .overlay {
                track.strokeBorder(
                    design.opaqueChrome ? Tokens.Obsidian.Opaque.hairline.color : tokens.trackBorder.color,
                    lineWidth: ObsidianSurface.hairlineWidth(design)
                )
            }
            .contentShape(track)
            .obsidianFocusable(track)
            .onMoveCommand { direction in
                switch direction {
                case .left: move(by: -1)
                case .right: move(by: 1)
                default: break
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
        }
    }

    private func segment(_ option: Option, design: DesignContext) -> some View {
        let tokens = Tokens.Obsidian.Segmented.self
        let selected = option.value == selection
        let pill = RoundedRectangle(cornerRadius: tokens.segmentRadius, style: .continuous)
        return Text(option.title)
            .obsidianType(tokens.labelSize, .semibold, tracking: tokens.labelTracking, uppercase: true)
            .foregroundStyle(selected
                ? Tokens.Obsidian.Ink.onLight.color
                : ObsidianSurface.ink(.control, on: .panel, design: design))
            .padding(.horizontal, tokens.segmentPadding)
            .frame(height: tokens.segmentHeight)
            .background {
                if selected { pill.fill(tokens.selectedFill.color) }
            }
            .contentShape(pill)
            .onTapGesture { selection = option.value }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(option.title)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { selection = option.value }
    }

    private func move(by step: Int) {
        if let next = Self.neighbour(of: selection, in: options.map(\.value), step: step) {
            selection = next
        }
    }

    /// The value `step` places along from `current`, stopping at either end;
    /// nil when there is nowhere to go.
    public static func neighbour(of current: Value, in values: [Value], step: Int) -> Value? {
        guard let index = values.firstIndex(of: current) else { return values.first }
        let target = index + step
        guard values.indices.contains(target) else { return nil }
        return values[target]
    }
}
