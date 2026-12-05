//  SpotlightListView.swift — the in-panel lists in the glass probe's look
//  (M10a lane P2; DESIGN decisions 320–322): the model & effort list, past
//  conversations and the memory notes.
//
//  A quiet first line (`PanelList.title`), a rule, the rows — a quiet label
//  and a rule above each section — and a last ungrouped row after a rule of
//  its own (`What's sent ⌘I`). White ink and the quiet grey, **nothing drawn
//  behind any text** (the owner's 2026-11-23 call): no scrim, no glow, no
//  shadow. The row the keyboard is on carries the luminance ring; hover is a
//  faint hairline. Every row is one line of inert text, its height and type
//  scaled with Glint's text size (`SpotlightListLayout`). Drawn in the
//  panel — never an `NSMenu` (DESIGN §3) — and placed by the shell (lane P1).

import GlintCore
import SwiftUI

/// The glass's two inks (`GlassDarkening.primaryInk`, `.secondaryInk`):
/// white and the quiet grey, drawn from the seam's tokens
/// (`Tokens.Palette.glassPrimaryInk`) as card B's are (`CardInk`), so the
/// seam's values are the ones drawn.
enum ConversationInk {
    static var primary: Color { Tokens.Palette.glassPrimaryInk }
    static var secondary: Color { Tokens.Palette.glassSecondaryInk }
    static var primaryNS: NSColor { Tokens.Palette.nsGlassPrimaryInk }
    /// A faint rule between sections: the quiet ink at a fifth.
    static var rule: Color { secondary.opacity(0.22) }
}

public struct SpotlightListView: View {
    private let list: PanelList
    private let focus: FocusTarget
    private let scale: TextScale
    private let onPick: (Int) -> Void
    private let headerLabel: String?

    /// `onPick(index)` is a click on a row: the shell focuses it and
    /// performs `.pickListRow`, as the keys would. `headerLabel` is what
    /// VoiceOver hears for the first line — for the model & effort list,
    /// `ModelEffortList.firstLineLabel(model.sendDisclosure)` — and the line
    /// itself when nil.
    public init(list: PanelList, focus: FocusTarget, scale: TextScale, headerLabel: String? = nil,
                onPick: @escaping (Int) -> Void)
    {
        self.list = list
        self.focus = focus
        self.scale = scale
        self.headerLabel = headerLabel
        self.onPick = onPick
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title = list.title {
                Text(verbatim: title)
                    .font(.system(size: PopoverLayout.scaled(12, by: scale)))
                    .foregroundStyle(ConversationInk.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, minHeight: SpotlightListLayout.header(scale),
                           maxHeight: SpotlightListLayout.header(scale), alignment: .leading)
                    .accessibilityLabel(headerLabel ?? title)
                    .accessibilityAddTraits(.isHeader)
            }
            SpotlightRule()
            ScrollViewReader { scroller in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        rows
                    }
                    // The focused row's ring stands outside the row: room
                    // for it inside the clip on every side (the seam's
                    // `ScrolledRowRing`), the rows where they were.
                    .padding(ScrolledRowRing.room)
                }
                .padding(.horizontal, -ScrolledRowRing.room)
                .scrollIndicators(.never)
                .onChange(of: focus) { _, new in
                    guard case let .listRow(index) = new else { return }
                    scroller.scrollTo(index)
                }
            }
        }
        .padding(.horizontal, SpotlightListLayout.padding)
        .padding(.bottom, SpotlightListLayout.bottomInset)
        .frame(width: SpotlightListLayout.width,
               height: SpotlightListLayout.height(of: list, scale: scale), alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Copy.AXLabel.list(list.kind))
    }

    @ViewBuilder
    private var rows: some View {
        let labels = list.groupLabels
        ForEach(Array(list.rows.enumerated()), id: \.element.id) { index, row in
            if let label = labels.first(where: { $0.rowIndex == index }) {
                if index > 0 { SpotlightRule() }
                Text(verbatim: label.label)
                    .font(.system(size: PopoverLayout.scaled(10.5, by: scale), weight: .semibold))
                    .tracking(0.5)
                    .textCase(.uppercase)
                    .foregroundStyle(ConversationInk.secondary)
                    .frame(maxWidth: .infinity, minHeight: SpotlightListLayout.sectionLabel(scale),
                           maxHeight: SpotlightListLayout.sectionLabel(scale), alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
            }
            if SpotlightListLayout.startsFooter(list, at: index) { SpotlightRule() }
            SpotlightRowView(row: row, height: SpotlightListLayout.height(of: row, scale: scale), scale: scale,
                             isFocused: focus == .listRow(index), hint: rowHint(row),
                             action: { onPick(index) })
                .id(index)
        }
    }

    private func rowHint(_ row: PanelRow) -> String? {
        switch list.kind {
        case .memories: Copy.Lists.memoryRowHint
        case .conversations:
            row.isDeletable ? Copy.Lists.conversationRowHint(isPinned: row.glyph == HistoryRows.pinGlyph) : nil
        default: nil
        }
    }
}

/// A rule: one faint hairline in the probe's 9 pt.
struct SpotlightRule: View {
    var body: some View {
        Rectangle()
            .fill(ConversationInk.rule)
            .frame(height: 1)
            .frame(height: SpotlightListLayout.ruleHeight)
            .accessibilityHidden(true)
    }
}

/// One row: a check mark when it is on, the title — or the question it asks
/// while confirming — a quiet detail, a status, the trailing glyph and hint.
/// One line, tail-truncated, inert text; nothing behind it.
struct SpotlightRowView: View {
    let row: PanelRow
    let height: CGFloat
    let scale: TextScale
    let isFocused: Bool
    /// VoiceOver's hint for the row.
    let hint: String?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Shape.listRowRadius, style: .continuous)
        Button(action: action) {
            HStack(spacing: 8) {
                if !SpotlightListLayout.isTwoLine(row) {
                    Image(systemName: "checkmark")
                        .font(.system(size: PopoverLayout.scaled(Tokens.Metric.rowGlyphSize, by: scale),
                                      weight: .semibold))
                        .foregroundStyle(ConversationInk.primary)
                        .opacity(row.isChecked ? 1 : 0)
                        .accessibilityHidden(true)
                }
                if let question = row.pendingConfirmation {
                    // Read whole: what ⏎ will forget is never cut
                    // (`SpotlightListLayout.height(of:scale:)` measures it).
                    Text(verbatim: question)
                        .font(.system(size: PopoverLayout.scaled(SpotlightListLayout.questionSize, by: scale)))
                        .foregroundStyle(ConversationInk.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: SpotlightListLayout.sentenceWidth, alignment: .leading)
                } else if SpotlightListLayout.isTwoLine(row) {
                    Text(verbatim: row.title)
                        .font(.system(size: PopoverLayout.scaled(SpotlightListLayout.sentenceSize, by: scale)))
                        .foregroundStyle(ConversationInk.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: SpotlightListLayout.sentenceWidth, alignment: .leading)
                } else {
                    Text(verbatim: row.title)
                        .foregroundStyle(row.isEnabled ? ConversationInk.primary : ConversationInk.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(1)
                    if let detail = row.detail {
                        Text(verbatim: detail)
                            .font(.system(size: PopoverLayout.scaled(12, by: scale)))
                            .foregroundStyle(ConversationInk.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                // A sentence already fills its measured width; a spacer's
                // gap after it would push every row 8 pt past the list's
                // content and its ring past the scroll view's room.
                if !SpotlightListLayout.isTwoLine(row) { Spacer(minLength: 0) }
                if let status = row.status, row.pendingConfirmation == nil {
                    Text(verbatim: status)
                        .font(.system(size: PopoverLayout.scaled(12, by: scale)))
                        .foregroundStyle(ConversationInk.secondary)
                        .lineLimit(1)
                }
                if let glyph = row.glyph, row.pendingConfirmation == nil {
                    Image(systemName: glyph)
                        .font(.system(size: PopoverLayout.scaled(Tokens.Metric.rowGlyphSize, by: scale)))
                        .foregroundStyle(ConversationInk.secondary)
                        .accessibilityHidden(true)
                }
                if let hint = row.hint, row.pendingConfirmation == nil {
                    Text(verbatim: hint)
                        .font(.system(size: PopoverLayout.scaled(12, by: scale)))
                        .foregroundStyle(ConversationInk.secondary)
                        .lineLimit(1)
                        .accessibilityHidden(true)
                }
            }
            .font(.system(size: PopoverLayout.scaled(13, by: scale)))
            .padding(.horizontal, 4)
            .frame(height: height)
            .contentShape(Rectangle())
            .overlay {
                // Hover is a faint outline, never a fill behind the text.
                if isHovering, !isFocused { shape.strokeBorder(ConversationInk.rule, lineWidth: 1) }
            }
            .focusRing(shape, isFocused: isFocused)
        }
        .buttonStyle(.plain)
        .disabled(!row.isEnabled && row.pendingConfirmation == nil)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.pendingConfirmation ?? row.title)
        .accessibilityValue([row.detail, row.status].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(hint ?? "")
        .accessibilityAddTraits(row.isChecked ? [.isButton, .isSelected] : [.isButton])
    }
}
