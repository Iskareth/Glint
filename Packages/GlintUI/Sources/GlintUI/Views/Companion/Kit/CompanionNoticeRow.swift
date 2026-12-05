//  CompanionNoticeRow.swift — one sentence under a panel, with at most one
//  action (DESIGN §13).
//
//  The mockup's warning line: a 12 pt glyph at white 80 %, then the sentence,
//  11/15 pt at the layer's quiet ink (D40: white 66 % under a panel), then the
//  action as an inline link — 11 pt semibold at white 92 %, underlined at
//  white 30 %. The link is a real button, so the keyboard reaches it and a
//  VoiceOver user hears it as one; when the sentence and the link do not fit
//  on a line, the link goes under the sentence rather than out of the column.

import SwiftUI

/// A button's title and what it does — the kit's one way to take an action.
public struct CompanionAction {
    public let title: String
    public let perform: @MainActor () -> Void

    public init(_ title: String, perform: @escaping @MainActor () -> Void) {
        self.title = title
        self.perform = perform
    }
}

public struct CompanionNoticeRow: View {
    private let glyph: String
    private let sentence: String
    private let action: CompanionAction?
    private let layer: ObsidianLayer

    /// `glyph` is an SF Symbol name; `layer` the surface the line sits on (the
    /// base, under a panel).
    public init(glyph: String, sentence: String, action: CompanionAction? = nil, on layer: ObsidianLayer = .base) {
        self.glyph = glyph
        self.sentence = sentence
        self.action = action
        self.layer = layer
    }

    public var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.WarningLine.self
            HStack(alignment: .firstTextBaseline, spacing: tokens.glyphGap) {
                Image(systemName: glyph)
                    .font(.system(size: tokens.glyphSize))
                    .foregroundStyle(ObsidianSurface.ink(.glyph, on: layer, design: design))
                    .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        sentenceText(design)
                            .fixedSize()
                        link
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        sentenceText(design)
                            .fixedSize(horizontal: false, vertical: true)
                        link
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
        }
    }

    private func sentenceText(_ design: DesignContext) -> some View {
        let tokens = Tokens.Obsidian.WarningLine.self
        return Text(sentence)
            .obsidianType(tokens.size, lineHeight: tokens.lineHeight)
            .foregroundStyle(ObsidianSurface.ink(.detail, on: layer, design: design))
    }

    @ViewBuilder
    private var link: some View {
        if let action {
            Button(action.title) { action.perform() }
                .buttonStyle(ObsidianButtonStyle(.link, on: layer))
                .fixedSize()
        }
    }
}
