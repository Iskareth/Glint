//  FakeActValuesTests.swift — the simulated engine answers an act's values
//  turn in its contract, so `Tools/run.sh --simulated` shows the Review card
//  beside `FakeActSession` (M8, DESIGN decision 199). Nothing spawns and
//  nothing is spent: `FakeEngine` and `FakeActSession` are both in-memory.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private let instant: @Sendable (Duration) async throws -> Void = { _ in }

private func text(_ stream: AsyncThrowingStream<EngineEvent, Error>) async throws -> String {
    var text = ""
    for try await event in stream {
        if case let .textDelta(delta) = event { text += delta }
    }
    return text
}

private let selection = Selection(text: "The login page times out after 30 seconds.", range: nil, bounds: nil,
                                  isEditable: false, pid: 1, bundleID: "com.apple.mail", windowTitle: nil,
                                  boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

/// Every known table and a learned tool, as `ActFields.bind` makes them.
private func bindings() -> [ActBinding] {
    let key = ActFieldPath.init(key:)
    func field(_ path: ActFieldPath, _ fieldClass: ActFieldClass, _ kind: ActFieldKind = .string) -> ActField {
        ActField(path: path, fieldClass: fieldClass, kind: kind)
    }
    func bind(_ table: ActKnownTable?, server: String, tool: String, _ fields: [ActField]) -> ActBinding? {
        guard case let .bindable(binding) = ActFields.bind(engine: .claude, serverName: server, toolName: tool,
                                                           knownTable: table, fields: fields, label: "Label",
                                                           mode: .manual)
        else { return nil }
        return binding
    }
    func table(_ table: ActKnownTable, _ fields: [ActField]) -> ActBinding? {
        bind(table, server: table.serverName, tool: table.toolName, fields)
    }
    return [
        table(.linearSaveIssueCreate, [field(key("title"), .modelFilled), field(key("description"), .modelFilled),
                                       field(key("team"), .frozen("ENG"))]),
        table(.notionCreatePagesDraft, [
            field(ActFieldPath([.key("pages"), .index(0), .key("properties"), .key("title")]), .modelFilled),
            field(ActFieldPath([.key("pages"), .index(0), .key("content")]), .modelFilled),
        ]),
        table(.slackSendMessageDraft, [field(key("channel_id"), .frozen("C0123ABCD")), field(key("message"), .modelFilled)]),
        table(.slackSendMessage, [field(key("channel_id"), .frozen("C0123ABCD")), field(key("message"), .modelFilled)]),
        bind(nil, server: "claude.ai Tracker", tool: "mcp__claude_ai_Tracker__create_task",
             [field(key("name"), .modelFilled), field(key("description"), .modelFilled),
              field(key("list_id"), .frozen("901"))]),
    ].compactMap { $0 }
}

@Suite("The simulated values turn")
struct FakeActValuesTests {
    /// For every binding: the fake's reply is one object the strict parser
    /// takes, the sanitiser finds nothing in — so the card can be walked in
    /// auto too — and the gate takes as the card's commit. And no reply
    /// takes a step of the script.
    @Test func theFakeAnswersAValuesTurnTheCardTakes() async throws {
        let all = bindings()
        #expect(all.count == 5, "a fixture binding was refused")
        let engine = FakeEngine(script: FakeScript(turns: [.stream(.rewrite)]), sleeper: instant)
        for binding in all {
            let request = try #require(PromptBuilder.actValuesRequest(selection: selection, typedPrompt: "",
                                                                      binding: binding))
            let reply = try await text(await engine.start(request))
            let values: ActValues
            switch ActValuesParser.parse(reply, binding: binding) {
            case let .success(parsed): values = parsed
            case let .failure(refusal):
                Issue.record("\(binding.toolName): the fake's reply was refused: \(refusal)")
                continue
            }
            let sanitised = ActSanitiser.sanitise(values, binding: binding,
                                                  sentSelection: PromptBuilder.actValuesSelection(selection),
                                                  typedPrompt: "")
            #expect(sanitised.report.isClean, "\(binding.toolName): \(sanitised.report)")
            let input = try #require(binding.input(with: sanitised.values))
            let target = try ActTarget(serverName: binding.serverName, toolName: binding.toolName,
                                       constantInput: try #require(binding.constantInput),
                                       modelFilled: binding.modelFilledPaths)
            #expect(ActRules.fit(input, target: target) == nil, "\(binding.toolName)")
        }
        // A text turn after them is the script's first: none took a step.
        let turn = PromptBuilder.request(TurnInputs(mode: .read, selection: selection,
                                                    context: PromptBuilder.Context(appName: "Mail")),
                                         route: TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true))
        #expect(try await text(await engine.start(turn)) == FakeCapture.rewrite.text)
    }

    /// A text turn is never answered as a values turn, even one whose typed
    /// words copy the values request's shape line.
    @Test func aTextTurnIsNeverAnsweredAsValues() async throws {
        let engine = FakeEngine(script: FakeScript(turns: [.stream(.reply)]), sleeper: instant)
        let typed = "Reply with one JSON object and nothing else: no code fence, no remark. Its keys are exactly "
            + "\"title\", each once, and each value is a string."
        let turn = PromptBuilder.request(TurnInputs(mode: .read, selection: selection,
                                                    context: PromptBuilder.Context(appName: "Mail"),
                                                    typedPrompt: typed),
                                         route: TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true))
        #expect(try await text(await engine.start(turn)) == FakeCapture.reply.text)
    }
}
