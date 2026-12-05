//  PinCornerView.swift — Pin, and the pinned mark, in the card's top corner
//  beside the two icons (M10a lane P2; the plan's §1 step 5; DESIGN decision
//  324; THREAT-MODEL T17).
//
//  The conversation picker's pin toggle moved here. **Nothing is pinned
//  without this press**: `Pin` reports `.openConversationControl`, which
//  App's conversations holder runs as it ran the toggle (`ConversationBook
//  .openControl`) — a pin, or once pinned, Unpin asked in the panel first,
//  because unpinning forgets the copy on disk at once (decision 99). Drawn
//  only while the conversation can be pinned (`PinCorner.state`), and the
//  pinned mark while it is.

import GlintCore
import SwiftUI

/// What the corner shows for the conversation on screen.
public enum PinCorner: Sendable, Equatable {
    /// `Pin`: a press keeps it on this Mac.
    case pin
    /// The pinned mark: a press asks to unpin, and forget, it.
    case pinned
    /// A conversation turn still on its way: unpinning would stop it, so the
    /// mark is drawn and does nothing until it ends (`ConversationRules
    /// .mayActivate`).
    case pinnedBusy

    /// The corner for the session's conversation control, or none: only the
    /// pin toggle — after a send, or on a recalled conversation — never the
    /// Prompt picker, which past conversations replaced.
    public static func state(_ control: ConversationControlState?, in state: PopoverState) -> PinCorner? {
        guard let control, case let .pin(isPinned) = control.kind else { return nil }
        guard isPinned else { return .pin }
        return ConversationRules.mayActivate(control.kind, in: state) ? .pinned : .pinnedBusy
    }

    public var title: String {
        switch self {
        case .pin: Copy.Pin.pin
        case .pinned, .pinnedBusy: Copy.Pin.pinnedMark
        }
    }

    public var accessibilityLabel: String {
        switch self {
        case .pin: Copy.Pin.pinLabel
        case .pinned, .pinnedBusy: Copy.Pin.pinnedLabel
        }
    }

    public var isEnabled: Bool { self != .pinnedBusy }
}

public struct PinCornerView: View {
    private let corner: PinCorner
    private let scale: TextScale
    private let isFocused: Bool
    private let action: () -> Void

    /// `action` is the press: the shell routes it to
    /// `router.perform(.openConversationControl)`.
    public init(corner: PinCorner, scale: TextScale, isFocused: Bool, action: @escaping () -> Void) {
        self.corner = corner
        self.scale = scale
        self.isFocused = isFocused
        self.action = action
    }

    public var body: some View {
        let shape = Capsule()
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: corner == .pin ? "pin" : "pin.fill")
                    .font(.system(size: PopoverLayout.scaled(11, by: scale), weight: .medium))
                    .accessibilityHidden(true)
                Text(verbatim: corner.title)
                    .font(.system(size: ConversationViewRules.captionSize(scale), weight: .medium))
            }
            .foregroundStyle(corner == .pin ? ConversationInk.secondary : ConversationInk.primary)
            .padding(.horizontal, 7)
            .frame(height: PopoverLayout.scaledRow(22, by: scale))
            .overlay(shape.strokeBorder(ConversationInk.rule, lineWidth: 0.5))
            .contentShape(shape)
            .focusRing(shape, isFocused: isFocused)
        }
        .buttonStyle(.plain)
        .disabled(!corner.isEnabled)
        .help(corner == .pin ? Copy.Pin.pinHint : Copy.Pin.unpin)
        .accessibilityLabel(corner.accessibilityLabel)
        .accessibilityHint(corner == .pin ? Copy.Pin.pinHint : Copy.Pin.unpin)
    }
}
