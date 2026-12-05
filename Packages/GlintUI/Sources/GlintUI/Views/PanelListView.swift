//  PanelListView.swift — the in-panel list and the history section (M5).
//
//  DESIGN §3: "No Glint-owned `NSMenu` is ever opened from the popover panel."
//  Every list M5 adds — the voices, What's sent, the conversations to
//  continue — is drawn here, inside the panel, from a `PanelList` value, and
//  so is the history below the field in Compose and Ask. Each row is one line
//  of inert text; a row's content is never interpreted.
//
//  The heights are tokens and `PopoverLayout` counts the same rows, so the
//  panel is placed for the list before SwiftUI lays it out.

import SwiftUI

/// **The room a scrolled list keeps round its rows, so a focused row's ring
/// is drawn inside the scroll view's clip** (the M10a seam review's finding).
/// The ring stands `Shape.focusRingOutset` outside its control (DESIGN
/// decision 302), and a row fills the list's width inside a vertical
/// `ScrollView`, which clips to its bounds: without this, a focused row lost
/// both sides of its ring and the first row its top. The rows' content is
/// padded by it on every side, and the scroll view is that much taller —
/// counted in `PopoverLayout`, so the panel is placed for it.
public enum ScrolledRowRing {
    public static var room: CGFloat { Tokens.Shape.focusRingOutset }

    /// Row `index`'s ring, in the scroll content's coordinates, for rows of
    /// `rowHeight` in a list `width` wide.
    public static func ringRect(row index: Int, rowHeight: CGFloat, width: CGFloat) -> CGRect {
        CGRect(x: room, y: room + CGFloat(index) * rowHeight, width: width - 2 * room, height: rowHeight)
            .insetBy(dx: -Tokens.Shape.focusRingOutset, dy: -Tokens.Shape.focusRingOutset)
    }

    /// The scroll content's size for `rows` rows: what the clip shows once
    /// scrolled from top to bottom.
    public static func contentSize(rows: Int, rowHeight: CGFloat, width: CGFloat) -> CGSize {
        CGSize(width: width, height: CGFloat(rows) * rowHeight + 2 * room)
    }
}

/// The history below the field: `Pinned`, then `Recent`, at most five rows
/// visible (DESIGN decision L21).
struct HistorySectionView: View {
    let history: PanelList
    let focus: FocusTarget
    let onOpen: (Int) -> Void

    private var visibleRowsHeight: CGFloat {
        CGFloat(min(history.rows.count, Tokens.Metric.historyMaxVisibleRows)) * Tokens.Metric.historyRowHeight
    }

    var body: some View {
        let labels = history.groupLabels
        ScrollViewReader { scroller in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(history.rows.enumerated()), id: \.element.id) { index, row in
                        if let label = labels.first(where: { $0.rowIndex == index }) {
                            GroupLabel(text: label.label)
                        }
                        PanelRowView(
                            row: row,
                            height: Tokens.Metric.historyRowHeight,
                            isFocused: focus == .historyRow(index),
                            action: { onOpen(index) }
                        )
                        .id(index)
                    }
                }
                // Inside the clip, so a focused row's ring is drawn whole.
                .padding(ScrolledRowRing.room)
            }
            .scrollIndicators(.never)
            .frame(height: visibleRowsHeight + CGFloat(labels.count) * Tokens.Metric.panelListLabelHeight
                + 2 * ScrolledRowRing.room)
            .onChange(of: focus) { _, new in
                guard case let .historyRow(index) = new else { return }
                scroller.scrollTo(index)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Copy.AXLabel.list(.history))
    }
}

/// A list title or a history group label.
private struct GroupLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: text)
                .font(Tokens.Typography.context)
                .foregroundStyle(Tokens.Palette.textTertiary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(height: Tokens.Metric.panelListLabelHeight)
        .accessibilityAddTraits(.isHeader)
    }
}

/// One row: a check mark when it is the current choice, the title — or the
/// question it asks while confirming — a quieter detail, a status and a
/// trailing glyph. One line, tail-truncated, inert text.
struct PanelRowView: View {
    let row: PanelRow
    let height: CGFloat
    let isFocused: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        DesignContextBox { design in
            let shape = RoundedRectangle(cornerRadius: Tokens.Shape.listRowRadius, style: .continuous)
            Button(action: action) {
                HStack(spacing: Tokens.Metric.glyphGap) {
                    Image(systemName: "checkmark")
                        .font(.system(size: Tokens.Metric.rowGlyphSize))
                        .opacity(row.isChecked ? 1 : 0)
                        .accessibilityHidden(true)
                    if let question = row.pendingConfirmation {
                        Text(verbatim: question)
                            .foregroundStyle(Tokens.Palette.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else {
                        Text(verbatim: row.title)
                            .foregroundStyle(row.isEnabled ? Tokens.Palette.textPrimary : Tokens.Palette.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(1)
                        if let detail = row.detail {
                            Text(verbatim: detail)
                                .foregroundStyle(Tokens.Palette.textTertiary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    Spacer(minLength: 0)
                    if let status = row.status, row.pendingConfirmation == nil {
                        Text(verbatim: status)
                            .foregroundStyle(Tokens.Palette.textTertiary)
                            .lineLimit(1)
                    }
                    if let glyph = row.glyph {
                        Image(systemName: glyph)
                            .font(.system(size: Tokens.Metric.rowGlyphSize))
                            .foregroundStyle(Tokens.Palette.textSecondary)
                            .accessibilityHidden(true)
                    }
                }
                .font(Tokens.Typography.result)
                .padding(.horizontal, Tokens.Metric.chipPadH)
                .frame(height: height)
                .contentShape(Rectangle())
                .background {
                    if isFocused || isHovering {
                        shape.fill(Tokens.Palette.chipBackground)
                    }
                }
                .focusRing(shape, isFocused: isFocused)
            }
            .buttonStyle(.plain)
            .disabled(!row.isEnabled && row.pendingConfirmation == nil)
            .onHover { isHovering = $0 }
            .animation(Tokens.Motion.quick(reduceMotion: design.reduceMotion), value: isHovering)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.pendingConfirmation ?? row.title)
            .accessibilityValue([row.detail, row.status].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(row.isChecked ? [.isButton, .isSelected] : [.isButton])
        }
    }
}
