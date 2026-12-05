//  CompanionEmptyState.swift — a step or pane with nothing to show yet
//  (DESIGN §13).
//
//  Not in the mockups. Try it before Accessibility is allowed, or before an AI
//  is set up, says why and offers the one way forward (D44): a 17 pt title at
//  white 95 %, a 13/19 sentence at white 86 % no wider than 400 pt, and the
//  primary button 20 pt below, with no ⏎ on it: the step's `Continue` has that
//  key. Centred in whatever it is given.

import SwiftUI

public struct CompanionEmptyState: View {
    private let title: String
    private let sentence: String
    private let action: CompanionAction?

    public init(title: String, sentence: String, action: CompanionAction? = nil) {
        self.title = title
        self.sentence = sentence
        self.action = action
    }

    public var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.EmptyState.self
            VStack(spacing: tokens.spacing) {
                Text(title)
                    .obsidianType(tokens.titleSize, .semibold)
                    .foregroundStyle(ObsidianSurface.ink(.primary, on: .base, design: design))
                    .accessibilityAddTraits(.isHeader)
                Text(sentence)
                    .obsidianType(tokens.sentenceSize, lineHeight: tokens.sentenceLineHeight)
                    .foregroundStyle(ObsidianSurface.ink(.strong, on: .base, design: design))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: tokens.sentenceWidth)
                    .fixedSize(horizontal: false, vertical: true)
                if let action {
                    Button(action.title) { action.perform() }
                        .buttonStyle(ObsidianButtonStyle(.primary, on: .base, returnGlyph: false))
                        .padding(.top, tokens.actionGap - tokens.spacing)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
