//  ChooseAIStep.swift — onboarding's step 2, on Obsidian (M6a lane I, D26;
//  PLAN §3.7).
//
//  The intro, two text-only tiles side by side — each with its installation,
//  from the filesystem alone — and below them the open card, compact because the
//  tile above names the engine: the picked engine's, with its status, Install and
//  Connect, and the device-code sign-in (`AIState.chooseAI` says which; a card
//  whose sign-in is under way stays open too). While the picked engine's CLI is
//  not installed, the footnote says the step never holds the user back: no step
//  gates Continue (`OnboardingFlow`).
//
//  It draws `ChooseAIState` and reports through `AIActions`; the App's
//  section polls the open card's status (`EngineStatusPoller`) and draws this
//  in the onboarding shell's column.

import GlintCore
import SwiftUI

public struct ChooseAIStep: View {
    private let state: ChooseAIState
    private let actions: any AIActions

    public init(state: ChooseAIState, actions: any AIActions) {
        self.state = state
        self.actions = actions
    }

    public var body: some View {
        DesignContextBox { design in
            VStack(alignment: .leading, spacing: Tokens.Obsidian.Rhythm.section) {
                Text(state.intro)
                    .obsidianType(Tokens.Obsidian.Welcome.bodySize, lineHeight: Tokens.Obsidian.Welcome.bodyLineHeight)
                    .foregroundStyle(ObsidianSurface.ink(.strong, on: .base, design: design))
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: Tokens.Obsidian.Rhythm.group) {
                    HStack(alignment: .top, spacing: ChooseAILayout.tileGap) {
                        ForEach(state.tiles) { tile in
                            EngineTile(tile) { [actions] in actions.pick(tile.engine) }
                        }
                    }
                    ForEach(state.cards, id: \.engine) { card in
                        AIEngineCardView(card: card, actions: actions, compact: true)
                    }
                    if let footnote = state.footnote {
                        Text(footnote)
                            .obsidianType(Tokens.Obsidian.Panel.detailSize,
                                          lineHeight: Tokens.Obsidian.Panel.detailLineHeight)
                            .foregroundStyle(ObsidianSurface.ink(.detail, on: .base, design: design))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

/// An open card, wired to the actions: the one place the card's closures
/// meet `AIActions`, shared by the step and the pane.
struct AIEngineCardView: View {
    let card: EngineSetup.Card
    let actions: any AIActions
    var compact = false

    var body: some View {
        let engine = card.engine
        EngineSetupCard(
            card: card,
            onCopy: { [actions] in actions.copyCommand($0) },
            onOpenTerminal: { [actions] in actions.openTerminal() },
            onCheckAgain: { [actions] in actions.checkAgain(engine) },
            onChooseModel: { [actions] in actions.chooseModel($0, for: engine) },
            onRequestCode: { [actions] in actions.requestCode(engine) },
            onRequestBrowserSignIn: { [actions] in actions.requestBrowserSignIn(engine) },
            onReopenSignInPage: { [actions] in actions.reopenSignInPage($0) },
            onOpenSignInPage: { [actions] in actions.openSignInPage($0) },
            onCopyCode: { [actions] in actions.copyCode($0) },
            onCancelSignIn: { [actions] in actions.cancelSignIn(engine) },
            compact: compact
        )
    }
}

enum ChooseAILayout {
    static let tileGap: CGFloat = 12
}
