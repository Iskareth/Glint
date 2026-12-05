//  CompanionConfirmation.swift — "keep or discard?", asked inside the window
//  (DESIGN §13, D32).
//
//  Leaving a pane or step with something unsaved, or closing the window over
//  it, asks here rather than in an `NSAlert`: one look, and no modal sheet
//  over the companion. A black 45 % scrim takes the window, and a 360 pt card
//  of near-solid smoke holds the sentence and two buttons — the secondary
//  `discard` and the primary `keep`, which ⏎ runs. Esc keeps too: the safe
//  answer is the one a stray key gives.
//
//  While it asks, nothing beneath is live. The scrim swallows clicks, but a
//  scrim cannot stop keys: a text field under it would keep its focus, take
//  the typing, and take Esc before the card saw it. So:
//
//    · the host puts the card over its content with `companionConfirmation(_:
//      onKeep:onDiscard:)`, which disables that content and hides it from
//      VoiceOver while the question is open — Tab cannot reach it;
//    · the card takes keyboard focus when it appears, so typing goes nowhere;
//    · Esc is a cancel-action key equivalent on the card, which the window
//      offers before any focused field sees the key, and `onExitCommand`
//      answers it as well while the card holds focus. (INFERRED until judged
//      on screen with a text field beneath: OWNER-CHECKS.)
//
//  The sentence and both titles are the caller's (`LeaveConfirmation`, from
//  the lane whose pane asks), so the kit holds no copy of its own.

import SwiftUI

/// What to ask before leaving: the sentence and the two answers' titles.
public struct LeaveConfirmation: Sendable, Equatable {
    public let sentence: String
    public let keepTitle: String
    public let discardTitle: String

    public init(sentence: String, keepTitle: String, discardTitle: String) {
        self.sentence = sentence
        self.keepTitle = keepTitle
        self.discardTitle = discardTitle
    }
}

public struct CompanionConfirmation: View {
    private let confirmation: LeaveConfirmation
    private let onKeep: @MainActor () -> Void
    private let onDiscard: @MainActor () -> Void
    @FocusState private var cardHasFocus: Bool

    public init(
        _ confirmation: LeaveConfirmation,
        onKeep: @escaping @MainActor () -> Void,
        onDiscard: @escaping @MainActor () -> Void
    ) {
        self.confirmation = confirmation
        self.onKeep = onKeep
        self.onDiscard = onDiscard
    }

    public var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.Confirmation.self
            let card = RoundedRectangle(cornerRadius: tokens.radius, style: .continuous)
            let panel = ObsidianSurface.fill(.panel, design)
            ZStack {
                Rectangle()
                    .fill(tokens.scrim.color)
                    .contentShape(Rectangle())
                    // The scrim swallows clicks: the pane under it is not
                    // live while the question is asked.
                    .onTapGesture {}
                    .accessibilityHidden(true)
                // Esc keeps, wherever focus is: a key equivalent, not a
                // focused view's command. Zero-sized and drawn as nothing.
                Button(confirmation.keepTitle) { onKeep() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.plain)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: tokens.spacing) {
                    Text(confirmation.sentence)
                        .obsidianType(tokens.sentenceSize, lineHeight: tokens.sentenceLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: tokens.buttonGap) {
                        Spacer(minLength: 0)
                        Button(confirmation.discardTitle) { onDiscard() }
                            .buttonStyle(ObsidianButtonStyle(.secondary))
                        Button(confirmation.keepTitle) { onKeep() }
                            .buttonStyle(ObsidianButtonStyle(.primary))
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(tokens.padding)
                .frame(width: tokens.width)
                .background {
                    card.fill(design.opaqueChrome ? Tokens.Obsidian.Opaque.panel.color : tokens.card.color)
                    if !design.opaqueChrome, let tint = panel.tint {
                        card.fill(tint.color)
                    }
                }
                .overlay {
                    if let border = panel.border {
                        card.strokeBorder(border.color, lineWidth: ObsidianSurface.hairlineWidth(design))
                    }
                }
                .overlay {
                    if let rim = panel.rim {
                        ObsidianRim(shape: card, colour: rim, width: design.hairline, fade: tokens.radius)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityLabel(confirmation.sentence)
                // The card takes the keyboard while it asks: focus leaves
                // whatever field was editing beneath, so keys reach nothing
                // there. `.edit` makes it focusable without Full Keyboard
                // Access, as a text field is.
                .focusable(interactions: .edit)
                .focused($cardHasFocus)
                .focusEffectDisabled()
                .onAppear { cardHasFocus = true }
            }
            .onExitCommand { onKeep() }
        }
    }
}

public extension View {
    /// Asks `confirmation` over this view, inside the window (D32), while it
    /// is not nil: the card and its scrim on top, and this view disabled and
    /// hidden from VoiceOver beneath, so neither a click, nor Tab, nor typing
    /// reaches it until the question is answered.
    func companionConfirmation(
        _ confirmation: LeaveConfirmation?,
        onKeep: @escaping @MainActor () -> Void,
        onDiscard: @escaping @MainActor () -> Void
    ) -> some View {
        modifier(CompanionConfirmationHost(confirmation: confirmation, onKeep: onKeep, onDiscard: onDiscard))
    }
}

/// The host behind `companionConfirmation(_:onKeep:onDiscard:)`.
struct CompanionConfirmationHost: ViewModifier {
    let confirmation: LeaveConfirmation?
    let onKeep: @MainActor () -> Void
    let onDiscard: @MainActor () -> Void

    func body(content: Content) -> some View {
        let asking = confirmation != nil
        content
            .disabled(asking)
            .accessibilityHidden(asking)
            .overlay {
                if let confirmation {
                    CompanionConfirmation(confirmation, onKeep: onKeep, onDiscard: onDiscard)
                }
            }
    }
}
