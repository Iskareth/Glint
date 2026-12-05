//  ConnectionsPane.swift — Settings › Connections (typed acts, 2026-11; the act
//  conversation, the build spec §7; DESIGN decision 265).
//
//  A list from the start, connected or not, at most one button per row and no
//  sub-steps — none on a connection that works (DESIGN decision 350): the button
//  opens claude.ai's connectors page, since Glint never signs in, and
//  Refresh reads the answer back. A listed connection discloses its tools, each
//  with what it is by its name and a choice of Always allow, Ask or Never — its
//  default named under it — and a Reset to defaults. Below, the switch for
//  lookups that open web addresses, the note an act left, and what the threat
//  model publishes as a conversation's residue. Plain values in, every press to
//  `ConnectionsActions` [App].

import GlintCore
import SwiftUI

public struct ConnectionsPane: View {
    @Bindable private var state: ConnectionsState

    public init(state: ConnectionsState) {
        self.state = state
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: LibraryLayout.blockSpacing) {
            // ChatGPT's switch, at the top (acting with ChatGPT, §6 and §8).
            // While it is off it stands alone: nothing listed, nothing started.
            if state.showsActingSwitch { actingSwitch }
            if state.showsConnections { connections }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// `Act with ChatGPT`, tagged `Experimental`, and the owner's warning.
    private var actingSwitch: some View {
        ObsidianPanel {
            ObsidianRow(title: Copy.Act.Connections.actWithChatGPT, detail: Copy.Act.Connections.experimentalLine) {
                Toggle(Copy.Act.Connections.actWithChatGPT, isOn: Binding(
                    get: { state.actingOn },
                    set: { state.setActing($0) }
                ))
                .toggleStyle(ObsidianToggleStyle())
            }
        }
    }

    @ViewBuilder
    private var connections: some View {
        if let sentence = state.noteSentence {
            CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: sentence,
                               action: CompanionAction(Copy.Act.dismissNote) { state.actions?.dismissNote() })
        }
        ObsidianSection(title: Copy.Act.Connections.section) {
            VStack(alignment: .leading, spacing: LibraryLayout.lineSpacing * 2) {
                LibraryQuietLine(text: Copy.Act.Connections.intro(state.engine))
                ObsidianPanel {
                    ForEach(Array(state.rows.enumerated()), id: \.element.id) { index, row in
                        ObsidianRow(title: row.name, detail: row.state, separatorAbove: index > 0) {
                            if let button = row.button {
                                Button(button) { state.actions?.connect(name: row.id) }
                                    .buttonStyle(ObsidianButtonStyle(.secondary, on: .panel))
                                    .accessibilityLabel("\(button) \(row.name)")
                            }
                        }
                        if let summary = row.toolsSummary {
                            tools(of: row, summary: summary)
                        }
                    }
                }
                Button(state.refreshing ? Copy.Act.Connections.refreshing : Copy.Act.Connections.refresh) {
                    state.actions?.refresh()
                }
                .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
                .disabled(state.refreshing)
            }
        }
        ObsidianSection(title: Copy.Act.Connections.webReadsSection) {
            ObsidianPanel {
                ObsidianRow(title: Copy.Act.Connections.webReads, detail: Copy.Act.Connections.webReadsDetail) {
                    Toggle(Copy.Act.Connections.webReads, isOn: Binding(
                        get: { state.webReadsUnasked },
                        set: {
                            // Claude's as it was; ChatGPT's its own (§6).
                            if state.engine == .claude { state.actions?.setWebReadsUnasked($0) } else {
                                state.setWebReads($0)
                            }
                        }
                    ))
                    .toggleStyle(ObsidianToggleStyle())
                }
            }
        }
        // An engine with no residue published has no section to head
        // (`showsResidue`).
        if state.showsResidue {
            ObsidianSection(title: Copy.ActConnect.residueTitle) {
                VStack(alignment: .leading, spacing: LibraryLayout.lineSpacing) {
                    LibraryQuietLine(text: Copy.Act.Connections.residueIntro)
                    ForEach(Array(state.residue.enumerated()), id: \.offset) { index, sentence in
                        LibraryQuietLine(text: "\(index + 1). \(sentence)")
                    }
                }
            }
        }
    }

    /// A connection's tools: one row that opens them, then each tool and its
    /// rule, then the way back to the defaults.
    @ViewBuilder
    private func tools(of row: ConnectionRow, summary: String) -> some View {
        let open = state.expanded.contains(row.id)
        ObsidianRow(title: summary, separatorAbove: true) {
            Button(open ? Copy.Act.Connections.hideTools : Copy.Act.Connections.showTools) {
                if open { state.expanded.remove(row.id) } else { state.expanded.insert(row.id) }
            }
            .buttonStyle(ObsidianButtonStyle(.secondary, on: .panel))
            .accessibilityLabel("\(open ? Copy.Act.Connections.hideTools : Copy.Act.Connections.showTools), \(row.name)")
        }
        if open {
            ForEach(row.tools) { tool in
                ObsidianRow(title: tool.name, detail: tool.caption + Copy.separator
                    + Copy.Act.Connections.ruleIsDefault(tool.defaultRule), separatorAbove: true)
                {
                    ObsidianSegmented(
                        selection: Binding(get: { tool.rule }, set: { state.choose($0, for: tool) }),
                        options: ActToolRule.allCases.map { .init($0, title: Copy.Act.Connections.rule($0)) },
                        label: "\(tool.name), \(row.name)"
                    )
                }
            }
            ObsidianRow(title: Copy.Act.Connections.defaultsAre, separatorAbove: true) {
                Button(Copy.Act.Connections.resetRules) {
                    if state.engine == .claude { state.actions?.resetRules(connection: row.id) } else { state.reset(row) }
                }
                    .buttonStyle(ObsidianButtonStyle(.secondary, on: .panel))
                    .disabled(!row.hasOverrides)
                    .accessibilityLabel("\(Copy.Act.Connections.resetRules), \(row.name)")
            }
        }
    }
}
