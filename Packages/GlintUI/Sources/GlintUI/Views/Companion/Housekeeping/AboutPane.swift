//  AboutPane.swift — Settings › About (M6a lane H).
//
//  The hero badge at 64 pt (K2's, monochrome — D6, DESIGN §6.3), `Glint
//  {version} ({build})` as a readout (D39), the licence line; then the
//  repository, opened only on a click; `Updates` (M7) — what the updater is
//  doing, `Check for updates…`, which opens Sparkle's window at the user's
//  request, and, while the updater runs, the switch that turns automatic
//  checks on (off until the user turns it on; `UpdatesState`); `Show setup
//  again`, which goes where `CompanionRouting` sends `.showSetupAgain`
//  (Welcome); the announcements, when there are any, inert
//  (`AnnouncementList`); and the third-party notices, each opened in place —
//  KeyboardShortcuts' and Sparkle's, whole, with every copyright line
//  (`ThirdPartyNotices`).

import SwiftUI

public struct AboutPane: View {
    private let state: HousekeepingState
    private let actions: any HousekeepingActions

    /// The hero badge's side here: smaller than Welcome's 96 pt.
    static let badgeSide: CGFloat = 64

    public init(state: HousekeepingState, actions: any HousekeepingActions) {
        self.state = state
        self.actions = actions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Obsidian.Section.spacing) {
            header
            ObsidianPanel {
                ObsidianRow(title: Copy.Housekeeping.sourceCode) {
                    Button(Copy.Housekeeping.repositoryTitle) { actions.openRepository() }
                        .buttonStyle(ObsidianButtonStyle(.link, on: .panel))
                }
                ObsidianRow(title: Copy.Housekeeping.updates, detail: state.updates.aboutDetail,
                            separatorAbove: true)
                {
                    Button(Copy.Updates.checkForUpdates) { actions.checkForUpdates() }
                        .buttonStyle(ObsidianButtonStyle(.secondary))
                        .disabled(!state.updates.mayCheck)
                }
                if state.updates.offersSwitch {
                    ObsidianRow(title: Copy.Updates.automaticChecks, separatorAbove: true) {
                        Toggle(Copy.Updates.automaticChecks, isOn: Binding(
                            get: { state.updates.automaticChecks },
                            set: { actions.setAutomaticUpdateChecks($0) }
                        ))
                        .toggleStyle(ObsidianToggleStyle())
                    }
                }
                ObsidianRow(title: Copy.Housekeeping.setup, detail: Copy.Housekeeping.setupDetail,
                            separatorAbove: true)
                {
                    Button(Copy.Housekeeping.showSetupAgain) { actions.showSetupAgain() }
                        .buttonStyle(ObsidianButtonStyle(.secondary))
                }
            }
            if !state.updates.announcements.isEmpty {
                ObsidianSection(title: Copy.Updates.announcementsTitle) {
                    AnnouncementList(announcements: state.updates.announcements) { actions.dismissAnnouncement($0) }
                }
            }
            ObsidianSection(title: Copy.Housekeeping.noticesTitle) {
                ObsidianPanel { noticeRows }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        DesignContextBox { design in
            HStack(alignment: .center, spacing: 16) {
                HeroBadge(side: Self.badgeSide)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    HousekeepingReadout(state.versionReadout, on: .base)
                    Text(Copy.Housekeeping.licence)
                        .obsidianType(Tokens.Obsidian.Panel.titleSize, lineHeight: Tokens.Obsidian.Panel.titleLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.strong, on: .base, design: design))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, Tokens.Obsidian.Section.labelInset)
        }
    }

    @ViewBuilder
    private var noticeRows: some View {
        ForEach(Array(ThirdPartyNotices.all.enumerated()), id: \.element.id) { index, notice in
            let isOpen = state.openNotices.contains(notice.name)
            ObsidianRow(title: Copy.Housekeeping.noticeTitle(notice), detail: notice.licence,
                        separatorAbove: index > 0)
            {
                Button(isOpen ? Copy.Housekeeping.hideNotice : Copy.Housekeeping.showNotice) {
                    if isOpen { state.openNotices.remove(notice.name) } else { state.openNotices.insert(notice.name) }
                }
                .buttonStyle(ObsidianButtonStyle(.link, on: .panel))
            }
            if isOpen {
                NoticeText(text: notice.text)
            }
        }
    }
}

/// A notice, whole, under its row: selectable, so it can be copied.
private struct NoticeText: View {
    let text: String

    var body: some View {
        DesignContextBox { design in
            let panel = Tokens.Obsidian.Panel.self
            Text(text)
                .obsidianType(panel.detailSize, lineHeight: panel.detailLineHeight)
                .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(.horizontal, panel.padding)
                .padding(.bottom, panel.padding)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
