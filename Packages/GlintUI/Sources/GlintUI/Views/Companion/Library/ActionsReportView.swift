//  ActionsReportView.swift — the actions file's report in Settings › Actions
//  (M6a; DESIGN decision 84, THREAT-MODEL T15).
//
//  The lines the Inspector shows and exports (`Copy.Actions.reportLines`), in
//  a panel: where the actions in effect came from and when the file was read,
//  a refusal that kept the previous set, each issue as `Error · $.actions[2]
//  .effect — effect must be "text".` (or `No problems found.`), and what a
//  run found since. Paths, keys and counts only: nothing here quotes the
//  file, so nothing the user wrote in it — a title, a template, a model id —
//  is shown or carried further.

import SwiftUI

struct ActionsReportView: View {
    let lines: [String]

    var body: some View {
        DesignContextBox { design in
            let panel = Tokens.Obsidian.Panel.self
            ObsidianPanel {
                VStack(alignment: .leading, spacing: LibraryLayout.lineSpacing) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .obsidianType(panel.detailSize, lineHeight: panel.detailLineHeight)
                            .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, panel.padding)
                .padding(.vertical, panel.padding)
            }
        }
    }
}
