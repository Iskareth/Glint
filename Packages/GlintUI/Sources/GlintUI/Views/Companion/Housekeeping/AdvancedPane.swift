//  AdvancedPane.swift — Settings › Advanced, below the rail's separator (M6a
//  lane H, LD6, D28, D11).
//
//  Two things a contributor or a careful user reaches for, and nobody else
//  needs:
//
//  - **Inspector** — what it shows, and `Open Inspector`, which opens the
//    existing window unchanged (D28): watching another app needs a window
//    that stays out of focus, and the companion activates Glint.
//  - **Reading** — D11's one switch, `Prepare browsers and Electron apps for
//    reading`, on by default. Its line says what turning it off costs and
//    what it does not undo: Electron's flag has no unset, so an app already
//    open keeps it until it quits.

import SwiftUI

public struct AdvancedPane: View {
    private let state: HousekeepingState
    private let actions: any HousekeepingActions

    public init(state: HousekeepingState, actions: any HousekeepingActions) {
        self.state = state
        self.actions = actions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Obsidian.Section.spacing) {
            ObsidianSection(title: Copy.Housekeeping.inspectorTitle) {
                ObsidianPanel {
                    ObsidianRow(title: Copy.Housekeeping.inspectorTitle, detail: Copy.Housekeeping.inspectorDetail) {
                        Button(Copy.Housekeeping.openInspector) { actions.openInspector() }
                            .buttonStyle(ObsidianButtonStyle(.secondary))
                    }
                }
            }
            ObsidianSection(title: Copy.Housekeeping.readingTitle) {
                ObsidianPanel {
                    ObsidianRow(title: Copy.Housekeeping.prepareApps, detail: Copy.Housekeeping.prepareAppsDetail) {
                        Toggle(Copy.Housekeeping.prepareApps, isOn: Binding(
                            get: { state.prepareApps },
                            set: { actions.togglePreparation($0) }
                        ))
                        .toggleStyle(ObsidianToggleStyle())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
