//  ActConnectView.swift — Settings › Actions' act sections (M8 lane C;
//  DESIGN decisions 195, 197): the note an act left, "Connect an action to a
//  tool" step by step (`ActConnectFlow`), and the residue, word for word.
//
//  Drawn from `ActConnectState` with K1's kit, in the pane's 504 pt column.
//  Every press goes to `ActConnectActions` [App]; the draft's own edits go to
//  the flow, whose rules decide what each field may be.

import GlintCore
import SwiftUI

/// The note an act left, with `Dismiss` (DESIGN decision 197).
struct ActNoteView: View {
    let state: ActConnectState

    var body: some View {
        if let sentence = state.noteSentence {
            CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: sentence,
                               action: CompanionAction(Copy.Act.dismissNote) { state.actions?.dismissActNote() })
        }
    }
}

/// "Connect an action to a tool".
struct ActConnectSection: View {
    @Bindable var state: ActConnectState

    var body: some View {
        ObsidianSection(title: Copy.ActConnect.section) {
            VStack(alignment: .leading, spacing: LibraryLayout.lineSpacing * 2) {
                if let flow = state.flow {
                    step(flow.step)
                } else {
                    LibraryQuietLine(text: Copy.ActConnect.intro)
                    Button(Copy.ActConnect.start) { state.actions?.beginConnecting() }
                        .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
                }
            }
        }
    }

    @ViewBuilder
    private func step(_ step: ActConnectFlow.Step) -> some View {
        switch step {
        case .discovering:
            LibraryQuietLine(text: Copy.ActConnect.discovering)
            cancelButton
        case let .failed(sentence):
            CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: sentence)
            cancelButton
        case let .connectors(connectors, others):
            if connectors.isEmpty {
                LibraryQuietLine(text: Copy.ActConnect.noConnectors)
            } else {
                ObsidianPanel {
                    ForEach(Array(connectors.enumerated()), id: \.offset) { index, connector in
                        Button { state.actions?.chooseConnector(connector) } label: {
                            ObsidianRow(title: Copy.Act.vendor(connector.name),
                                        detail: Copy.ActConnect.connectorState(connector),
                                        separatorAbove: index > 0) {
                                if connector.bindable { LibraryRowChevron() }
                            }
                        }
                        .buttonStyle(LibraryRowButtonStyle())
                    }
                }
            }
            if let others = Copy.ActConnect.otherServers(others) { LibraryQuietLine(text: others) }
            cancelButton
        case let .tools(connector, tools, notBindable):
            LibraryParagraph(text: Copy.ActConnect.toolsTitle(connector))
            if tools.isEmpty {
                LibraryQuietLine(text: Copy.ActConnect.noTools)
            } else {
                ObsidianPanel {
                    ForEach(Array(tools.enumerated()), id: \.offset) { index, tool in
                        Button { state.actions?.chooseTool(tool, of: connector) } label: {
                            ObsidianRow(title: tool.knownTable.map(Copy.ActConnect.knownTool) ?? tool.shortName,
                                        detail: tool.knownTable == nil
                                            ? Copy.ActConnect.learnedToolDetail : Copy.ActConnect.knownToolDetail,
                                        separatorAbove: index > 0) { LibraryRowChevron() }
                        }
                        .buttonStyle(LibraryRowButtonStyle())
                    }
                }
            }
            if let refused = Copy.ActConnect.notBindable(notBindable) { LibraryQuietLine(text: refused) }
            cancelButton
        case let .learnOffer(_, tool):
            LibraryParagraph(text: Copy.ActConnect.learnCost(tool: tool.shortName))
            LibraryQuietLine(text: Copy.Act.residue[8])
            HStack(spacing: LibraryLayout.buttonGap) {
                Button(Copy.ActConnect.learn) { state.actions?.learnFields() }
                    .buttonStyle(ObsidianButtonStyle(.primary, on: .base, returnGlyph: false))
                cancelButton
            }
        case .learning:
            LibraryQuietLine(text: Copy.ActConnect.learning)
        case let .learnViolation(sentence):
            CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: sentence)
            doneButton
        case let .draft(draft):
            ActDraftView(state: state, draft: draft)
        case .saving:
            LibraryQuietLine(text: Copy.ActConnect.saving)
        case let .saved(title):
            LibraryParagraph(text: Copy.ActConnect.saved(title))
            doneButton
        }
    }

    private var cancelButton: some View {
        Button(Copy.ActConnect.cancel) { state.actions?.endConnecting() }
            .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
    }

    private var doneButton: some View {
        Button(Copy.ActConnect.done) { state.actions?.endConnecting() }
            .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
    }
}

/// The binding being made: each field's choice, the label, the chip's title,
/// the mode.
private struct ActDraftView: View {
    @Bindable var state: ActConnectState
    let draft: ActConnectFlow.Draft

    var body: some View {
        VStack(alignment: .leading, spacing: LibraryLayout.lineSpacing * 2) {
            LibraryParagraph(text: Copy.Act.verb(table: draft.knownTable, serverName: draft.serverName,
                                                 toolName: draft.toolName))
            if !draft.rows.isEmpty {
                ObsidianPanel {
                    ForEach(Array(draft.rows.enumerated()), id: \.offset) { index, row in
                        fieldRow(row, index: index)
                    }
                }
            }
            ObsidianPanel {
                ObsidianRow(title: Copy.ActConnect.labelTitle, detail: Copy.ActConnect.labelDetail) { EmptyView() }
                LibraryTextField(label: Copy.ActConnect.labelPlaceholder, text: binding(\.label))
                    .padding(.horizontal, Tokens.Obsidian.Panel.padding)
                ObsidianRow(title: Copy.ActConnect.chipTitle, separatorAbove: true) { EmptyView() }
                LibraryTextField(label: Copy.ActConnect.chipPlaceholder, text: binding(\.title))
                    .padding(.horizontal, Tokens.Obsidian.Panel.padding)
                    .padding(.bottom, Tokens.Obsidian.Panel.padding)
            }
            ObsidianPanel {
                if draft.offersAuto {
                    ObsidianRow(title: Copy.ActConnect.modeTitle) {
                        ObsidianSegmented(selection: binding(\.mode),
                                          options: [.init(.manual, title: "Manual"), .init(.auto, title: "Auto")],
                                          label: Copy.ActConnect.modeTitle)
                    }
                } else {
                    ObsidianRow(title: Copy.ActConnect.manual, detail: Copy.ActConnect.autoOnlyKnown) { EmptyView() }
                }
                if draft.mode == .auto {
                    LibraryQuietLine(text: Copy.Act.residue[5], layer: .panel)
                        .padding(.horizontal, Tokens.Obsidian.Panel.padding)
                        .padding(.bottom, Tokens.Obsidian.Panel.padding)
                }
                if draft.knownTable?.sendsAtOnce == true, draft.mode == .auto {
                    ObsidianRow(title: Copy.ActConnect.sendConfirmation(draft.label), separatorAbove: true) {
                        Toggle("", isOn: binding(\.sendConfirmed))
                            .toggleStyle(ObsidianToggleStyle())
                            .labelsHidden()
                            .accessibilityLabel(Copy.ActConnect.sendConfirmation(draft.label))
                    }
                }
            }
            ForEach(Array(draft.problems.enumerated()), id: \.offset) { _, problem in
                CompanionNoticeRow(glyph: "exclamationmark.triangle", sentence: problem)
            }
            HStack(spacing: LibraryLayout.buttonGap) {
                Button(Copy.ActConnect.save) { state.actions?.saveBinding() }
                    .buttonStyle(ObsidianButtonStyle(.primary, on: .base, returnGlyph: false))
                Button(Copy.ActConnect.cancel) { state.actions?.endConnecting() }
                    .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
            }
        }
    }

    @ViewBuilder
    private func fieldRow(_ row: ActConnectFlow.FieldRow, index: Int) -> some View {
        let name = Copy.Act.fieldName(row.path, table: draft.knownTable)
        if let fixed = row.fixed {
            ObsidianRow(title: name, detail: Copy.ActConnect.fixedValue, separatorAbove: index > 0) {
                Text(verbatim: Copy.Act.literal(fixed))
            }
        } else {
            ObsidianRow(title: name, detail: detail(row.choice), separatorAbove: index > 0) {
                if row.choices.count > 1 {
                    ObsidianSegmented(selection: choiceBinding(index),
                                      options: row.choices.map { .init($0, title: Copy.ActConnect.choice($0)) },
                                      label: name)
                } else {
                    Text(verbatim: Copy.ActConnect.choice(row.choice))
                }
            }
            if row.choice == .value {
                LibraryTextField(label: name, text: valueBinding(index))
                    .padding(.horizontal, Tokens.Obsidian.Panel.padding)
                    .padding(.bottom, Tokens.Obsidian.Panel.padding)
            }
        }
    }

    private func detail(_ choice: ActConnectFlow.Choice) -> String? {
        switch choice {
        case .fromSelection: Copy.ActConnect.fromSelectionDetail
        case .value: Copy.ActConnect.valueDetail
        case .notSent: nil
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<ActConnectFlow.Draft, Value>) -> Binding<Value> {
        Binding(
            get: { draft[keyPath: keyPath] },
            set: { value in state.flow?.editDraft { $0[keyPath: keyPath] = value } }
        )
    }

    private func choiceBinding(_ index: Int) -> Binding<ActConnectFlow.Choice> {
        Binding(
            get: { draft.rows.indices.contains(index) ? draft.rows[index].choice : .notSent },
            set: { value in state.flow?.editDraft { if $0.rows.indices.contains(index) { $0.rows[index].choice = value } } }
        )
    }

    private func valueBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { draft.rows.indices.contains(index) ? draft.rows[index].value : "" },
            set: { value in state.flow?.editDraft { if $0.rows.indices.contains(index) { $0.rows[index].value = value } } }
        )
    }
}

/// The residue, word for word, beside the actions (constraint 5).
struct ActResidueSection: View {
    var body: some View {
        ObsidianSection(title: Copy.ActConnect.residueTitle) {
            VStack(alignment: .leading, spacing: LibraryLayout.lineSpacing) {
                LibraryQuietLine(text: Copy.ActConnect.residueIntro)
                ForEach(Array(Copy.Act.residue.enumerated()), id: \.offset) { index, sentence in
                    LibraryQuietLine(text: "\(index + 1). \(sentence)")
                }
            }
        }
    }
}
