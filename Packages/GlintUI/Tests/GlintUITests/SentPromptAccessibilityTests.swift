//  SentPromptAccessibilityTests.swift — the sent-prompt row reads the
//  prompt as it was sent (DESIGN §10; M6b lane A, item 7).
//
//  The row draws one quiet line: whitespace runs, a ⇧⏎ newline included,
//  folded into single spaces, tail-truncated, and ` · ChatGPT` appended when
//  the turn ran on another engine (`sentPromptLine`). VoiceOver read that
//  same line as the row's value — not "the sent prompt, un-truncated" that
//  DESIGN §10 promises, and with the engine note run into the words. The
//  value is now the prompt as sent, line breaks kept, and the note is the
//  row's hint. SwiftUI publishes no accessibility tree to a test process, so
//  the values are tested on the model and the row's wiring by reading its
//  source.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let sentWithBreaks = "Make it shorter\nand warmer,   please"

@MainActor
private func streamed(_ prompt: String, note: String? = nil) -> SessionModel {
    let model = SessionModel()
    model.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: [],
                      insertAvailable: true)
    model.beginStreaming(sentPrompt: prompt, engineNote: note)
    return model
}

/// The value is the prompt as sent: its line breaks and spaces kept, never
/// the folded line the row draws. Mutation: return `sentPromptLine`.
@Test @MainActor func theRowsValueIsThePromptAsSent() {
    let model = streamed(sentWithBreaks, note: " · ChatGPT")
    #expect(model.sentPromptLine == "Make it shorter and warmer, please · ChatGPT", "the drawn line changed")
    #expect(model.sentPromptAccessibilityValue == sentWithBreaks)
}

/// Not truncated: a prompt far longer than the row is read whole.
@Test @MainActor func aLongPromptIsReadWhole() {
    let long = String(repeating: "A sentence that goes on. ", count: 60)
    #expect(streamed(long).sentPromptAccessibilityValue == long)
}

/// The engine note is the hint, in words — `Sent to ChatGPT` — and a turn
/// on the selected engine has none. Mutation: keep the note's separator.
@Test @MainActor func theEngineNoteIsTheRowsHint() {
    #expect(streamed("Shorter", note: Copy.Actions.engineNote(ranOn: .chatgpt, selected: .claude))
        .sentPromptAccessibilityHint == "Sent to ChatGPT")
    #expect(streamed("Shorter", note: Copy.Actions.engineNote(ranOn: .claude, selected: .chatgpt))
        .sentPromptAccessibilityHint == "Sent to Claude")
    #expect(streamed("Shorter").sentPromptAccessibilityHint == nil)
    #expect(Copy.AXLabel.sentPromptHint(engineNote: nil) == nil)
    #expect(Copy.AXLabel.sentPromptHint(engineNote: " · ") == nil)
}

/// Neither exists while the row does not: in Prompt, before a send.
@Test @MainActor func noRowNoValue() {
    let model = SessionModel()
    model.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: [],
                      insertAvailable: true)
    #expect(model.sentPromptAccessibilityValue == nil)
    #expect(model.sentPromptAccessibilityHint == nil)
}

// MARK: - The row's wiring

private let sources = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Sources/GlintUI")

private func code(_ path: String) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: sources.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 50, "\(path) was not read")
    return lines
}

/// The lines of the declaration on the first line containing `opening` — a
/// type, usually — from that line to the brace that closes it, trimmed.
/// Braces in strings count, which none of the views read here has.
func typeBlock(_ opening: String, in lines: [String]) -> [String] {
    guard let start = lines.firstIndex(where: { $0.contains(opening) }) else { return [] }
    var block: [String] = []
    var depth = 0
    var opened = false
    for line in lines[start...] {
        block.append(line.trimmingCharacters(in: .whitespaces))
        depth += line.filter { $0 == "{" }.count - line.filter { $0 == "}" }.count
        opened = opened || line.contains("{")
        if opened, depth <= 0 { break }
    }
    return block
}

/// The row reads its value and hint from what it is given, and the popover
/// gives it the model's — the tested values above, not the drawn line.
/// Mutation: pass `sent` as the value.
@Test func theRowIsGivenThePromptAsSentAndItsHint() throws {
    // M10a lane P1: the sent-prompt row's job is the latest exchange's `YOU`
    // line (`ConversationView`), so the rule moved with it: the prompt as
    // sent is its value — never the folded line it draws — and the other
    // engine its hint.
    let row = typeBlock("struct YouLine", in: try code("Views/Spotlight/ConversationView.swift"))
    #expect(row.contains(".accessibilityLabel(Copy.Conversation.youLabel)"), "\(row)")
    #expect(row.contains(".accessibilityValue(exchange.prompt)"), "\(row)")
    #expect(row.contains(#".accessibilityHint(Copy.AXLabel.sentPromptHint(engineNote: exchange.engineNote) ?? "")"#),
            "\(row)")
    #expect(!row.contains(".accessibilityValue(ConversationViewRules.youLine(exchange)"),
            "the row still reads its folded line")
}
