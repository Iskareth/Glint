//  ActionsSection.swift — the Inspector's `actions.json` report (M5 lane A1,
//  DESIGN decision L17).
//
//  Where the actions in effect came from and how many there are, whether the
//  last load was refused and the set before it kept, and each problem with
//  its JSON path — never a value of the file's (`ActionsLoadReport` [Core]),
//  so it is as safe to show and copy as the reads above it. Below them, what
//  a run found since: a pinned model that gave way to the engine's default.

import GlintCore
import GlintUI
import SwiftUI

struct ActionsSection: View {
    let board: ActionsBoard

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Copy.Actions.inspectorTitle)
                .font(.headline)
            if let report = board.report {
                Text(Copy.Actions.source(report) + Copy.separator + Copy.Actions.readAt(report.at))
                    .font(.callout)
                if report.keptPreviousSet {
                    Text(Copy.Actions.keptPrevious)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                issues(report)
            }
            if let failure = board.revealFailure {
                Text(failure)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    @ViewBuilder
    private func issues(_ report: ActionsLoadReport) -> some View {
        if report.issues.isEmpty, board.runtimeIssues.isEmpty {
            Text(Copy.Actions.noIssues)
                .font(.callout)
                .foregroundStyle(.secondary)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(report.issues.enumerated()), id: \.offset) { _, issue in
                        line(issue)
                    }
                    if !board.runtimeIssues.isEmpty {
                        Text(Copy.Actions.whileRunning)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                        ForEach(Array(board.runtimeIssues.enumerated()), id: \.offset) { _, issue in
                            line(issue)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 120)
        }
    }

    private func line(_ issue: ActionsIssue) -> some View {
        Text(Copy.Actions.issueLine(issue))
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}
