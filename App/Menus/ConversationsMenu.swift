//  ConversationsMenu.swift — the menu bar's conversation items (M5 lane C).
//
//  `Forget recent answers`: every recent conversation goes from memory, an
//  answer still finishing stopped first; pinned conversations stay (they are
//  forgotten one by one, from the history or the pin toggle).

import GlintUI
import SwiftUI

struct ConversationsMenuItems: View {
    let delegate: AppDelegate

    var body: some View {
        Button(Copy.Conversations.forgetRecentAnswers) {
            delegate.coordinator.conversations.forgetRecentAnswers()
        }
    }
}
