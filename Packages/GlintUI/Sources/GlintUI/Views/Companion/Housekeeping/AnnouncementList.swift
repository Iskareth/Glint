//  AnnouncementList.swift — Settings › About's announcements (M7; PLAN
//  §4.10, THREAT-MODEL T10).
//
//  The owner's words, signed and read strictly (`AnnouncementFeed` [Core]),
//  drawn **inert**: every string goes through `Text(verbatim:)`, never a
//  `LocalizedStringKey` — that path parses Markdown, and `[this](https://…)`
//  would become a link a click opens — nor an `AttributedString`, a `Link`
//  or anything that detects URLs. A URL in a body is text the user can
//  select and copy; Glint opens nothing (`AnnouncementsGrepTests`).
//  `Dismiss` is the one control, and it acts in place.

import GlintCore
import SwiftUI

struct AnnouncementList: View {
    let announcements: [Announcement]
    let dismiss: (String) -> Void

    var body: some View {
        ObsidianPanel {
            ForEach(Array(announcements.enumerated()), id: \.element.id) { index, announcement in
                AnnouncementEntry(announcement: announcement, separatorAbove: index > 0) {
                    dismiss(announcement.id)
                }
            }
        }
    }
}

private struct AnnouncementEntry: View {
    let announcement: Announcement
    let separatorAbove: Bool
    let dismiss: () -> Void

    var body: some View {
        DesignContextBox { design in
            let panel = Tokens.Obsidian.Panel.self
            HStack(alignment: .firstTextBaseline, spacing: panel.accessoryGap) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: announcement.title)
                        .obsidianType(panel.titleSize, lineHeight: panel.titleLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                    Text(verbatim: announcement.body)
                        .obsidianType(panel.detailSize, lineHeight: panel.detailLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                }
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                Spacer(minLength: 0)
                Button(Copy.Updates.dismissAnnouncement, action: dismiss)
                    .buttonStyle(ObsidianButtonStyle(.link, on: .panel))
                    .accessibilityLabel(Copy.Updates.dismissLabel(announcement.title))
            }
            .padding(.horizontal, panel.padding)
            .padding(.vertical, panel.verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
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
