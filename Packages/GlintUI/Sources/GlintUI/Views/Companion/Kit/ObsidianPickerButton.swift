//  ObsidianPickerButton.swift — a picker that opens its choices as a menu
//  (DESIGN §13).
//
//  `ObsidianPickerLabel` inside a SwiftUI `Menu`, drawn through the button
//  menu style so the label keeps its own look (`.menuStyle(.button)` with a
//  plain button style, macOS 14). A `Menu` is AppKit-backed: `ImageRenderer`
//  cannot draw it, so this view is **judged on screen only** and its label is
//  what the render tests cover. The menu itself is the system's: its
//  appearance follows the window, which is always dark.
//
//  **Focus** (DESIGN §13.5; M6a review, finding 17): the `Menu` tracks its
//  own focus, turns the system's focus effect off and draws the companion's
//  ring around the label's well, as every kit control does — the system's
//  accent ring is 2.13:1 over the bright end of the glass, under the 3:1
//  floor. Whether an AppKit-backed `Menu` still draws a ring of its own
//  beside it is judged on screen (OWNER-CHECKS 205); `KitFocusTests` holds
//  the source.

import SwiftUI

public struct ObsidianPickerButton<MenuContent: View>: View {
    private let keycaps: [String]
    private let label: String
    /// The setting's name — `Double-tap key`, `Model` — which VoiceOver reads
    /// as the picker's label; the visible `label`, the current choice, is
    /// its value (DESIGN §10). Without it the model picker said `Sonnet,
    /// pop-up button` and never what it chose.
    private let accessibilityTitle: String
    private let menu: MenuContent
    @FocusState private var focused: Bool

    public init(keycaps: [String], label: String, accessibilityTitle: String,
                @ViewBuilder menu: () -> MenuContent)
    {
        self.keycaps = keycaps
        self.label = label
        self.accessibilityTitle = accessibilityTitle
        self.menu = menu()
    }

    public var body: some View {
        Menu {
            menu
        } label: {
            ObsidianPickerLabel(keycaps: keycaps, label: label)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .focused($focused)
        .focusEffectDisabled()
        .obsidianFocusRing(ObsidianPickerLabel.shape, isFocused: focused)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(label)
    }
}
