//  FakeMemoryDraftTests.swift — the fake answers ⌘S's draft in its contract,
//  so `Tools/run.sh --simulated` shows the card (M9 lane M). Nothing spawns
//  and nothing is spent.

import Foundation
import Testing
@testable import GlintCore
@testable import GlintEngines

private let instant: @Sendable (Duration) async throws -> Void = { _ in }

private func text(_ stream: AsyncThrowingStream<EngineEvent, Error>) async throws -> String {
    var text = ""
    for try await event in stream {
        if case let .textDelta(delta) = event { text += delta }
    }
    return text
}

@Test func theFakeAnswersADraftInTheContractAndKeepsItsScript() async throws {
    let engine = FakeEngine(script: FakeScript(turns: [.stream(.rewrite), .stream(.reply)]), sleeper: instant)
    let request = PromptBuilder.request(
        TurnInputs(mode: .edit, selection: Selection(text: "x", range: nil, bounds: nil, isEditable: true, pid: 1,
                                                     bundleID: "com.apple.mail", windowTitle: nil,
                                                     boundsSource: .selectionBounds, strategyUsed: .axSelectedText),
                   context: PromptBuilder.Context(appName: "Mail")),
        route: TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)
    )
    #expect(try await text(await engine.start(request)) == FakeCapture.rewrite.text)
    let draft = try await text(await engine.followUp(PromptBuilder.memoryDraft()))
    #expect(draft == FakeCapture.memoryDraft.text)
    let parsed = try MemoryDraft.parse(draft).get()
    #expect(parsed.title == "Revised section timing")
    // The draft took no step of the script: the next turn is its second.
    #expect(try await text(await engine.followUp(PromptBuilder.followUp(prompt: "Shorter"))) == FakeCapture.reply.text)
}
