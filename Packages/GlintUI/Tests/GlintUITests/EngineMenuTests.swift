//  EngineMenuTests.swift — the menu bar's `Engine ▸` rows (PLAN §3.7;
//  DESIGN §9.5).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@Test func aBuildWithoutChatGPTNamesItAndDoesNotOfferIt() {
    let rows = EngineMenu.engineRows(registered: [.claude], selected: .claude)
    #expect(rows.map(\.title) == ["Claude ✓", "ChatGPT — coming in an update"])
    #expect(rows.map(\.isSelectable) == [true, false])
}

/// M4: once registered, ChatGPT is a choice like Claude, and the mark
/// follows the selection.
@Test func aRegisteredChatGPTIsSelectable() {
    let rows = EngineMenu.engineRows(registered: [.claude, .chatgpt], selected: .chatgpt)
    #expect(rows.map(\.title) == ["Claude", "ChatGPT ✓"])
    #expect(rows.map(\.isSelectable) == [true, true])
}

@Test func aModelRowIsItsDisplayNameMarkedWhenChosen() {
    let model = ModelInfo(id: "gpt-6-astra", displayName: "GPT-6-Astra", isDefault: true)
    #expect(EngineMenu.modelTitle(model, checked: true) == "GPT-6-Astra ✓")
    #expect(EngineMenu.modelTitle(model, checked: false) == "GPT-6-Astra")
}

@Test func theModelMenuAppearsOnlyWithAChoiceToMake() {
    let one = [ModelInfo(id: "a", displayName: "A", isDefault: true)]
    #expect(!EngineMenu.offersModelChoice(nil))
    #expect(!EngineMenu.offersModelChoice([]))
    #expect(!EngineMenu.offersModelChoice(one))
    #expect(EngineMenu.offersModelChoice(one + [ModelInfo(id: "b", displayName: "B", isDefault: false)]))
}

@Test func theSignInItemAppearsOnlyForASelectedEngineThatIsSignedOut() {
    #expect(EngineMenu.signInTitle(selected: .chatgpt, status: .notSignedIn) == "Sign in to ChatGPT…")
    #expect(EngineMenu.signInTitle(selected: .claude, status: .notSignedIn) == "Sign in to Claude…")
    for status in [nil, EngineStatus.notInstalled, .error("x"), .ready(Account(email: nil, plan: nil))] {
        #expect(EngineMenu.signInTitle(selected: .chatgpt, status: status) == nil)
    }
}

/// DESIGN §9.5 records every string the menu shows, verbatim (§11 step 8).
@Test func theMenusRowsAreRecordedInDESIGN() throws {
    let section = try designSection95()
    let strings = [
        "ChatGPT — coming in an update",
        EngineMenu.signInTitle(selected: .chatgpt, status: .notSignedIn) ?? "",
        "Claude ✓",
    ]
    for string in strings {
        #expect(section.contains("`\(string)`"), "DESIGN §9.5 does not record `\(string)`")
    }
}
