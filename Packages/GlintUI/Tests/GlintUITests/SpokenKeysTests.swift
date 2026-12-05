//  SpokenKeysTests.swift — what ⏎ does, said to VoiceOver (DESIGN §10;
//  M6b lane A, item 6).
//
//  The footer is hidden from VoiceOver, and DESIGN §10 said the keys were
//  "exposed as the buttons' key equivalents instead" — but no popover
//  button has one, and Replace, Insert, Copy and ⌘R have no control at all.
//  So a VoiceOver user in Result never learned what ⏎ would do to their
//  document. The footer is now spoken as words: the result area's help and,
//  below an answer, the field's hint after the mode. It is built from the
//  footer itself (`Copy.footerParts`), so the two cannot say different
//  things, and it is only words: no accessibility action replaces or inserts
//  — the user still presses the key (PLAN §4.10). SwiftUI publishes no
//  accessibility tree to a test process, so the sentences are tested as
//  values and the AppKit calls that set them by reading the source.

import AppKit
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

private func spoken(_ state: PopoverState, _ mode: Mode, focus: FocusTarget = .field, insert: Bool = false,
                    typed: Bool = false, button: String? = nil, canRegenerate: Bool = true) -> String?
{
    Copy.spokenKeys(KeyContext(state: state, mode: mode, focus: focus, insertAvailable: insert,
                               fieldHasText: typed, canRegenerate: canRegenerate, errorButtonTitle: button))
}

/// The footer, read out: each key by name, then what it does — and the
/// sentence changes with the footer. Mutation: speak `⌘⏎` as `Return`.
@Test func theKeysAreSpokenAsTheFooterShowsThem() {
    // Edit: ⏎ replaces the selection.
    #expect(spoken(.result, .edit, insert: true)
        == "Return: Replace. Command-Return: Insert. Command-C: Copy. Escape: Close.")
    // Read: ⏎ copies, and ⌘R regenerates.
    #expect(spoken(.result, .read) == "Return: Copy. Command-R: Regenerate. Escape: Close.")
    // A draft below the answer: ⏎ sends it, ⌘⏎ still inserts the answer.
    #expect(spoken(.result, .edit, insert: true, typed: true) == "Return: Send. Command-Return: Insert. Escape: Close.")
    // An error: an empty field's ⏎ runs the button.
    #expect(spoken(.error, .edit, button: "Try again") == "Return: Try again. Shift-Tab: Back. Escape: Close.")
    // Streaming: Esc stops.
    #expect(spoken(.streaming, .edit) == "Escape: Stop.")
    // A statement is said as one: where the answer will go.
    #expect(spoken(.prompt, .edit) == "Return: Send. Answer will Replace. Escape: Close.")
    // No footer, nothing to say.
    #expect(spoken(.notice, .edit) == nil)
    #expect(spoken(.engineMissing, .edit) == nil)
}

/// Every key any footer names has a spoken name: none is read out as a
/// glyph VoiceOver may say as nothing. The sweep reaches every glyph the
/// footer has. Mutation: drop `⌫` from the names.
@Test func everyFooterKeyHasASpokenName() {
    let rows = [PanelRow(id: "a", title: "A", isDeletable: true), PanelRow(id: "b", title: "B", isEnabled: false)]
    let lists: [PanelList?] = [nil, PanelList(kind: .skills, rows: rows), PanelList(kind: .whatsSent, rows: rows)]
    let focuses: [FocusTarget] = [.field, .result, .button, .chip(0), .skills, .captureButton,
                                  .attachment, .whatsSent, .conversation, .stopButton, .listRow(0), .listRow(1),
                                  .historyRow(0), .historyRow(1)]
    var keys: Set<String> = []
    for state in PopoverState.allCases {
        for mode in Mode.allCases {
            for focus in focuses {
                for list in lists {
                    for flags in 0 ..< 8 {
                        let context = KeyContext(
                            state: state, mode: mode, focus: focus, insertAvailable: flags & 1 != 0,
                            fieldHasText: flags & 2 != 0, hasUnsentAttachment: flags & 4 != 0,
                            list: list, history: PanelList(kind: .history, rows: rows),
                            chips: [ChipItem(id: "c", title: "Polish")]
                        )
                        for case let .key(glyph) in Copy.footerParts(context) ?? [] { keys.insert(glyph) }
                    }
                }
            }
        }
    }
    #expect(keys == ["⏎", "⌘⏎", "⌘C", "⌘R", "⇥", "⇧⇥", "esc", "⌫", "↑↓"], "the sweep found \(keys.sorted())")
    for key in keys {
        #expect(Copy.spokenKeyName(key) != key, "\(key) has no spoken name")
    }
}

// MARK: - Where it is said

@MainActor
private func finished(_ mode: Mode, insert: Bool = true) -> SessionModel {
    let model = SessionModel()
    model.beginPrompt(mode: mode, summary: nil, chips: [], skillNames: [],
                      insertAvailable: insert)
    model.beginStreaming(sentPrompt: "Shorter")
    model.appendDelta("Done.")
    model.finishTurn(disclosing: nil)
    return model
}

/// Below an answer the field — where focus is after a turn — says the mode
/// and then what its keys do; above one, in Prompt, the mode alone, as
/// before. Mutation: drop the keys from the hint.
@Test @MainActor func theFieldsHintSaysTheKeysBelowAnAnswer() {
    let model = SessionModel()
    model.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: [], insertAvailable: true)
    #expect(model.fieldAccessibilityHint == "Edit mode")

    let edit = finished(.edit)
    #expect(edit.focus == .field)
    #expect(edit.fieldAccessibilityHint
        == "Edit mode. Return: Replace. Command-Return: Insert. Command-C: Copy. Escape: Close.")
    edit.promptText = "warmer"
    #expect(edit.fieldAccessibilityHint == "Edit mode. Return: Send. Command-Return: Insert. Escape: Close.")

    #expect(finished(.read, insert: false).fieldAccessibilityHint
        == "Read mode. Return: Copy. Command-R: Regenerate. Escape: Close.")
}

/// The field's hint says what its own keys do even while focus is on the
/// answer: it is read when the VoiceOver cursor is on the field, where
/// typing goes.
@Test @MainActor func theFieldsHintIsTheFieldsOwnKeys() {
    let model = finished(.edit)
    model.promptText = "warmer"
    model.focus = .result
    #expect(model.fieldAccessibilityHint == "Edit mode. Return: Send. Command-Return: Insert. Escape: Close.")
}

/// The result area's help is what the keys do now — the footer on screen.
/// Mutation: build it from the mode's default footer.
@Test @MainActor func theResultAreasHelpIsTheFooterOnScreen() {
    let model = finished(.edit)
    #expect(model.spokenKeys == "Return: Replace. Command-Return: Insert. Command-C: Copy. Escape: Close.")
    model.showError(.selectionChanged)
    #expect(model.spokenKeys == Copy.spokenKeys(model.keyContext))
    #expect(model.spokenKeys?.hasPrefix("Return: Copy instead.") == true, "\(model.spokenKeys ?? "nil")")
}

// MARK: - The AppKit calls

/// Every `NSTextView` under `view`.
@MainActor
private func textViews(in view: NSView) -> [NSTextView] {
    (view as? NSTextView).map { [$0] } ?? view.subviews.flatMap { textViews(in: $0) }
}

/// The popover hosted, laid out, and let settle a run-loop turn so an
/// observation change reaches `updateNSView`.
@MainActor
private func settled(_ host: NSView) {
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    host.layoutSubtreeIfNeeded()
}

/// The two text views carry the sentences — the AppKit elements VoiceOver
/// reads, hosted for real — and follow the model as the footer changes.
/// Mutation: set the result area's help in `makeNSView` only.
@Test @MainActor func theTextViewsCarryTheSentences() throws {
    let model = finished(.edit)
    let host = NSHostingView(rootView: AnyView(PopoverView(model: model)))
    host.sizingOptions = []
    host.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: 600)
    settled(host)
    let views = textViews(in: host)
    let result = try #require(views.first { !$0.isEditable }, "no result area was hosted")
    let field = try #require(views.first { $0.isEditable }, "no field was hosted")
    #expect(result.accessibilityHelp() == "Return: Replace. Command-Return: Insert. Command-C: Copy. Escape: Close.")
    #expect(field.accessibilityHelp()
        == "Edit mode. Return: Replace. Command-Return: Insert. Command-C: Copy. Escape: Close.")

    model.promptText = "warmer"
    settled(host)
    #expect(result.accessibilityHelp() == "Return: Send. Command-Return: Insert. Escape: Close.")
    #expect(field.accessibilityHelp() == "Edit mode. Return: Send. Command-Return: Insert. Escape: Close.")
}

private let sources = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Sources/GlintUI")

private func code(_ path: String) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: sources.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 50, "\(path) was not read")
    return lines
}

/// A SwiftUI hint on an `NSViewRepresentable` never reaches VoiceOver
/// (`PromptCapsule`'s note): the text view publishes its own element. So
/// the result area's help is set on the `NSTextView` in `updateNSView`, from
/// what the popover hands it, and the field's hint goes through the
/// field's own `setAccessibilityHelp`. Mutation: drop the call.
@Test func theSentencesAreSetOnTheTextViews() throws {
    let update = functionBody("updateNSView", in: try code("Views/ResultTextView.swift"))
        .map { $0.line.trimmingCharacters(in: .whitespaces) }
    #expect(update.contains("textView.setAccessibilityHelp(accessibilityHelp)"), "\(update)")

    let squeeze = { (lines: [String]) in
        lines.joined(separator: " ").components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
    }
    // M10a lane P1: the answer is the conversation's latest exchange, and
    // the field is the bar's row.
    let conversation = squeeze(try code("Views/Spotlight/ConversationView.swift"))
    let handsOver = conversation.contains("ResultTextView(store: model.result, accessibilityHelp: model.spokenKeys,")
    #expect(handsOver, "the conversation does not hand the result area the spoken keys")
    let bar = try code("Views/Spotlight/SpotlightBar.swift").map { $0.trimmingCharacters(in: .whitespaces) }
    let fieldHint = bar.contains("modeName: model.fieldAccessibilityHint,")
    #expect(fieldHint, "the field's hint is not the model's")
}

/// Spoken, never performed: no popover view offers an accessibility action
/// but the two DESIGN §10 names — the screenshot's `Remove` and the spark's
/// press — so nothing replaces, inserts or copies without the key. Mutation:
/// add an action to the result area.
@Test func noAccessibilityActionApplies() throws {
    let popoverViews = ["Views/PopoverView.swift", "Views/ResultTextView.swift", "Views/Spotlight/SpotlightBar.swift",
                        "Views/PromptFieldView.swift", "Views/Rows.swift", "Views/Spotlight/ConversationView.swift",
                        "Views/Spotlight/SpotlightListView.swift", "Views/Spotlight/PinCornerView.swift",
                        "Views/Spotlight/SpotlightGlass.swift", "Views/Spotlight/EdgeLightView.swift",
                        "Views/PanelListView.swift", "Views/AttachmentViews.swift",
                        "Windows/SparkWindow.swift", "Windows/PopoverPanel.swift"]
    let allowed = [
        ".accessibilityAction(named: Copy.AXLabel.removeScreenshot, onRemove)",
        ".accessibilityAction(.default, onTap)",
    ]
    var found: [String] = []
    for path in popoverViews {
        for line in try code(path) {
            let statement = line.trimmingCharacters(in: .whitespaces)
            let acts = statement.contains("accessibilityAction") || statement.contains("setAccessibilityCustomActions")
                || statement.contains("accessibilityPerformPress") || statement.contains("accessibilityRepresentation")
            if acts {
                found.append(statement)
                #expect(allowed.contains(statement), "\(path) offers an accessibility action: \(statement)")
            }
        }
    }
    #expect(Set(found) == Set(allowed), "the two allowed actions were not both seen: \(found)")
}
