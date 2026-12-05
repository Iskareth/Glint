//  ActionAvailabilityTests.swift — which actions a popover offers as chips
//  (DESIGN decision L9, M5 lane A1; D1 from M10a).

import Foundation
import Testing
@testable import GlintCore

private func action(_ id: String, modes: [Mode], prompt: String) -> Action {
    // Fixtures written to parse.
    Action(id: id, title: id, modes: modes, template: try! ActionTemplate.parse(prompt).get())
}

private let continueWriting = action("continue", modes: [.compose], prompt: "Continue where {context} ends.")
private let draft = action("draft", modes: [.compose], prompt: "Draft it.")
private let polish = action("polish", modes: [.edit], prompt: "Polish {selection} as {context} reads.")
private let polishPlain = action("polish-plain", modes: [.edit], prompt: "Polish {selection}.")
private let summarize = action("summarize", modes: [.read], prompt: "Summarize {selection}.")

/// From M10a (D1) no text around a selection or caret is read or sent, so an
/// action built on `{context}` would ask the model about text it was never
/// sent — it is never offered, in any mode. This rule moved here from M5's
/// `continueWritingNeedsSurroundingsInCompose` and
/// `continueWritingGoesWhenContextIsTurnedOff`, whose `+ context` half
/// retired with the toggle (THREAT-MODEL T12). Mutation: drop the
/// `usesContext` check.
@Test func anActionBuiltOnTheSurroundingsIsNeverOffered() {
    #expect(!ActionAvailability.offers(continueWriting, in: .compose))
    #expect(!ActionAvailability.offers(polish, in: .edit))
    #expect(ActionAvailability.offers(draft, in: .compose))
    #expect(ActionAvailability.offers(polishPlain, in: .edit))
}

@Test func anActionIsOfferedOnlyInItsModes() {
    #expect(!ActionAvailability.offers(polishPlain, in: .read))
    #expect(!ActionAvailability.offers(summarize, in: .edit))
    #expect(!ActionAvailability.offers(draft, in: .ask))
}

@Test func theOfferKeepsTheFilesOrder() {
    let actions = [continueWriting, polishPlain, draft, summarize]
    #expect(ActionAvailability.offered(actions, in: .compose).map(\.id) == ["draft"])
    #expect(ActionAvailability.offered([summarize, polishPlain], in: .read).map(\.id) == ["summarize"])
}
