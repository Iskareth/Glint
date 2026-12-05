//  ObsidianRow.swift — one row of a panel (DESIGN §13).
//
//  A 13/17 title at white 92 %, an optional 11/15 detail line under it at
//  white 70 % (D40: the mockup's .62 measured 4.1:1 on a panel), and an
//  accessory at the trailing edge — a switch, a picker, a segmented control.
//  At least 46 pt tall, 50 with a detail line; 14 pt in from the panel's
//  edges.
//
//  The separator is the row's own, along its top edge and 14 pt in from the
//  leading side, exactly as the mockup draws it, so a panel needs no list
//  machinery to put rules between its rows.

import SwiftUI

public struct ObsidianRow<Accessory: View>: View {
    private let title: String
    private let detail: String?
    private let separatorAbove: Bool
    private let accessory: Accessory

    public init(
        title: String,
        detail: String? = nil,
        separatorAbove: Bool = false,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.detail = detail
        self.separatorAbove = separatorAbove
        self.accessory = accessory()
    }

    public var body: some View {
        DesignContextBox { design in
            let panel = Tokens.Obsidian.Panel.self
            HStack(spacing: panel.accessoryGap) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .obsidianType(panel.titleSize, lineHeight: panel.titleLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                    if let detail {
                        Text(detail)
                            .obsidianType(panel.detailSize, lineHeight: panel.detailLineHeight)
                            .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                accessory
            }
            .padding(.horizontal, panel.padding)
            .padding(.vertical, panel.verticalPadding)
            .frame(minHeight: detail == nil ? panel.rowMinHeight : panel.rowMinHeightWithDetail)
            .overlay(alignment: .top) {
                if separatorAbove {
                    Rectangle()
                        .fill(ObsidianSurface.separator(on: .panel, design: design).color)
                        .frame(height: ObsidianSurface.hairlineWidth(design))
                        .padding(.leading, panel.separatorInset)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }
}

public extension ObsidianRow where Accessory == EmptyView {
    init(title: String, detail: String? = nil, separatorAbove: Bool = false) {
        self.init(title: title, detail: detail, separatorAbove: separatorAbove) { EmptyView() }
    }
}
