//  AIPane.swift — Settings › AI, on Obsidian (M6a lane I; D23–D25, D45; PLAN
//  §3.7's "engines, models, usage, fallback").
//
//  Two sections in the 504 pt column:
//
//    · **Engines** — the selected engine's card, open: its readout (`READY ·
//      {email} · {plan}`, `NOT SIGNED IN`, `NOT FOUND`, `CHECKING`), Install
//      and Connect where there is something to do, and, ready, `Model` and the
//      usage line over its bar. Then the other engine's card, which shows its
//      installation alone — the filesystem's answer — with `Check` and `Use
//      {Engine}` until the user asks (D45): its status, models and usage load
//      on that click, or on selecting it. A card whose sign-in is under way
//      stays open whichever engine is selected (`EngineChoice.cardIsOpen`).
//    · **Answers** — `When one AI can't answer, offer the other`, `Keep engines
//      warm` with the live `Uses about {n} MB while warm`, and the self-test,
//      whose result shows here, inline (D23).
//
//  It draws `AIPaneState` and reports through `AIActions`; nothing here asks
//  an engine anything. `ObsidianPickerButton` (the model row) is a SwiftUI
//  `Menu` and is judged on screen; the rest is render-tested (`AIRenderTests`).

import GlintCore
import SwiftUI

public struct AIPane: View {
    private let state: AIPaneState
    private let actions: any AIActions

    public init(state: AIPaneState, actions: any AIActions) {
        self.state = state
        self.actions = actions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Obsidian.Section.spacing) {
            ObsidianSection(title: Copy.AI.enginesSection) {
                VStack(alignment: .leading, spacing: AIPaneLayout.cardGap) {
                    ForEach(state.cards) { card in
                        cardView(card)
                    }
                }
            }
            ObsidianSection(title: Copy.AI.answersSection) {
                ObsidianPanel {
                    ObsidianRow(title: Copy.AI.offerOther) {
                        Toggle(Copy.AI.offerOther, isOn: binding(state.offerOther) { [actions] in actions.setOfferOther($0) })
                            .toggleStyle(ObsidianToggleStyle())
                    }
                    ObsidianRow(title: Copy.AI.keepWarm, detail: state.memoryLine, separatorAbove: true) {
                        Toggle(Copy.AI.keepWarm, isOn: binding(state.keepWarm) { [actions] in actions.setKeepWarm($0) })
                            .toggleStyle(ObsidianToggleStyle())
                    }
                    selfTestRows(state.selfTest)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func cardView(_ card: AIPaneCard) -> some View {
        switch card.content {
        case let .open(setup):
            VStack(alignment: .trailing, spacing: AIPaneLayout.actionGap) {
                AIEngineCardView(card: setup, actions: actions)
                if let use = card.useTitle {
                    Button(use) { [actions] in actions.pick(card.engine) }
                        .buttonStyle(ObsidianButtonStyle(.secondary, on: .base))
                }
            }
        case let .closed(title, detail, readout):
            ObsidianPanel {
                VStack(alignment: .leading, spacing: EngineCardLayout.gap) {
                    EngineCardHeader(title: title, detail: detail, readout: readout, engine: card.engine)
                    HStack(spacing: EngineCardLayout.buttonGap) {
                        Spacer(minLength: 0)
                        if let check = card.checkTitle {
                            Button(check) { [actions] in actions.check(card.engine) }
                                .buttonStyle(ObsidianButtonStyle(.secondary))
                        }
                        if let use = card.useTitle {
                            Button(use) { [actions] in actions.pick(card.engine) }
                                .buttonStyle(ObsidianButtonStyle(.secondary))
                        }
                    }
                }
                .padding(Tokens.Obsidian.Panel.padding)
            }
        }
    }

    /// The self-test's row, its progress while it runs, and its result,
    /// inline — never an alert (D23).
    @ViewBuilder
    private func selfTestRows(_ row: SelfTestRow) -> some View {
        ObsidianRow(title: row.title, detail: row.detail, separatorAbove: true) {
            Button(row.buttonTitle) { [actions] in actions.runSelfTest() }
                .buttonStyle(ObsidianButtonStyle(.secondary))
                .disabled(row.isBusy)
        }
        if let progress = row.progress {
            ObsidianRow(title: progress, separatorAbove: true)
        } else if let result = row.result {
            ObsidianRow(title: result.title, detail: result.detail, separatorAbove: true)
        }
    }

    /// A switch that shows the state it was given and reports a flip; the
    /// state comes back from the App once the setting has changed.
    private func binding(_ value: Bool, _ set: @escaping (Bool) -> Void) -> Binding<Bool> {
        Binding(get: { value }, set: { set($0) })
    }
}

enum AIPaneLayout {
    /// Between the two engines' cards.
    static let cardGap: CGFloat = 10
    /// Between an open card and its `Use {Engine}`.
    static let actionGap: CGFloat = 8
}
