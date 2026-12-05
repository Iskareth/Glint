//  AnnouncementTests.swift — the six announcements of DESIGN §10, heard
//  through `SessionModel.announcementSink` (M6b lane A, item 8).
//
//  VoiceOver cannot be asked what it spoke, and SwiftUI publishes no
//  accessibility tree to a test process, so every announcement is taken at
//  the one seam all of them pass through — the sink `announce` posts to —
//  with the words and the priority it was given. Until M6b only the error's
//  was checked, and only in the opt-in key-panel suite; the popover's
//  opening announcement did not exist. Whether VoiceOver speaks an
//  announcement from an app that is never active is a question for the
//  owner's VoiceOver pass (OWNER-CHECKS 211), not for this file.

import AppKit
import GlintCore
import Testing
@testable import GlintUI

/// One announcement, as the sink received it.
private struct Said: Equatable, CustomStringConvertible {
    let words: String
    let priority: NSAccessibilityPriorityLevel

    init(_ words: String, _ priority: NSAccessibilityPriorityLevel) {
        self.words = words
        self.priority = priority
    }

    var description: String { "\(words.debugDescription) @\(priority.rawValue)" }
}

/// A model whose announcements land in the returned closure's list.
@MainActor
private func listening() -> (SessionModel, () -> [Said]) {
    let model = SessionModel()
    var heard: [Said] = []
    model.announcementSink = { words, priority in heard.append(Said(words, priority)) }
    return (model, { heard })
}

private let mail = SelectionSummary(wordCount: 142, characterCount: 812, appName: "Mail",
                                    windowTitle: "Re: Q3 budget", wasTruncated: false)
private let slack = SelectionSummary(wordCount: 0, characterCount: 0, appName: "Slack",
                                     windowTitle: "#design", wasTruncated: false)

/// The words of a selection `summary` counts, and the turn's manifest as App
/// sets it beside the popover (`PromptBuilder.manifest`): what the model &
/// effort list's first line, and so the opening, says (M10a).
private let mailWords = Array(repeating: "word", count: 142).joined(separator: " ")

@MainActor
private func open(_ model: SessionModel, _ mode: Mode = .edit, summary: SelectionSummary = mail) {
    model.beginPrompt(mode: mode, summary: summary, chips: [], skillNames: [],
                      insertAvailable: true)
    let text = summary.characterCount > 0 ? mailWords : ""
    let selection = Selection(text: text, range: nil, bounds: nil, isEditable: true, pid: 1, bundleID: "x",
                              windowTitle: summary.windowTitle, boundsSource: .selectionBounds,
                              strategyUsed: .axSelectedText)
    let inputs = TurnInputs(mode: mode, selection: selection,
                            context: .init(appName: summary.appName, windowTitle: summary.windowTitle),
                            typedPrompt: "")
    model.manifest = PromptBuilder.manifest(inputs, route: TurnRoute(engine: .claude, model: "sonnet",
                                                                    acceptsImages: true))
}

// MARK: - The popover opens

/// "Popover opens — the context line, then the placeholder, default
/// priority" (DESIGN §10): once per popover, however often it is asked.
/// Mutation: drop the once-flag, or announce at `.high`.
@Test @MainActor func anOpeningPopoverSaysItsContextLineThenItsPlaceholderOnce() {
    let (model, heard) = listening()
    open(model)
    model.announceOpened()
    model.announceOpened()
    // M10a: what goes, as the model & effort list's first line says it,
    // then the bare field's placeholder.
    #expect(heard() == [Said("Sending 142 words from Mail, and the window's title, 'Re: Q3 budget'. "
            + "Ask about the selection", .medium)])

    // The next popover is a new session, and says itself again.
    open(model, .compose, summary: slack)
    model.announceOpened()
    #expect(heard().count == 2)
    #expect(heard().last == Said("Nothing selected. Sending the app's name, Slack, and the window's title, "
            + "'#design'. Ask anything", .medium))
}

/// The words are the context line as VoiceOver reads it and the field's
/// placeholder, from the two values the popover draws them from.
@Test @MainActor func theOpeningWordsAreTheLineAndThePlaceholderTheyDraw() throws {
    let (model, heard) = listening()
    open(model, .read)
    model.announceOpened()
    let line = try #require(model.sendDisclosure?.firstLineLabel)
    #expect(heard() == [Said("\(line). \(model.placeholder)", .medium)])
    #expect(Copy.Announcement.opened(contextLine: nil, placeholder: "Ask anything…") == "Ask anything…")
}

/// The card layout has no context line, no field and no placeholder: its
/// one sentence and its button say everything, and the button has focus.
/// Mutation: drop the state guard.
@Test @MainActor func anEngineMissingCardOpensSilently() {
    let (model, heard) = listening()
    open(model)
    model.showEngineMissing()
    model.announceOpened()
    #expect(heard().isEmpty, "the card announced \(heard())")
}

/// A follow-up is not an opening: the turns of one popover never say it
/// again, whatever calls it.
@Test @MainActor func aFollowUpNeverSaysTheOpeningAgain() {
    let (model, heard) = listening()
    open(model)
    model.announceOpened()
    model.beginStreaming(sentPrompt: "Shorter")
    model.appendDelta("Done.")
    model.finishTurn(disclosing: nil)
    model.announceOpened()
    model.beginStreaming(sentPrompt: "Warmer")
    model.announceOpened()
    #expect(heard().filter { $0.priority == .medium }.count == 1, "\(heard())")
}

// MARK: - A turn

/// "First delta arrives → `Responding`, priority low" — once, however many
/// deltas follow. Mutation: post it at `.high`, or on every delta.
@Test @MainActor func respondingIsSaidOnceAtLowPriorityOnTheFirstDelta() {
    let (model, heard) = listening()
    open(model)
    model.beginStreaming(sentPrompt: "Shorter")
    #expect(heard().isEmpty, "a turn that has not answered said \(heard())")
    model.appendDelta("One. ")
    model.appendDelta("Two. ")
    model.appendDelta("Three.")
    #expect(heard() == [Said(Copy.Announcement.responding, .low)])
}

/// `Result ready` once per turn, at high priority — a second turn says it
/// once more, never twice. Mutation: drop it from `finishTurn`.
@Test @MainActor func resultReadyIsSaidOncePerTurn() {
    let (model, heard) = listening()
    open(model)
    model.beginStreaming(sentPrompt: "Shorter")
    model.appendDelta("Done.")
    model.finishTurn(disclosing: nil)
    #expect(heard() == [Said(Copy.Announcement.responding, .low), Said(Copy.Announcement.resultReady, .high)])

    model.beginStreaming(sentPrompt: "Warmer")
    model.appendDelta("Done, warmer.")
    model.finishTurn(disclosing: nil)
    #expect(heard().filter { $0.words == Copy.Announcement.resultReady }.count == 2)
    #expect(heard().last == Said(Copy.Announcement.resultReady, .high))
}

/// An error says its one sentence, at high priority.
@Test @MainActor func anErrorSaysItsSentence() {
    let (model, heard) = listening()
    open(model)
    model.showError(.selectionChanged)
    #expect(heard() == [Said(Copy.error(.selectionChanged).sentence, .high)])
}

/// A notice says its line — and the paste notice its explanation after it,
/// the ⌘Z recovery a VoiceOver user cannot reach any other way (§9.4).
@Test @MainActor func aNoticeSaysItsLineAndItsExplanation() {
    let (model, heard) = listening()
    model.showNotice(.pasteUnchecked(appName: "Code"))
    model.showNotice(.secureInput(appName: "Terminal"))
    #expect(heard() == [
        Said(Copy.notice(.pasteUnchecked(appName: "Code")) + " "
            + (Copy.noticeHelp(.pasteUnchecked(appName: "Code")) ?? ""), .high),
        Said("Secure input is on in Terminal.", .high),
    ])
}

// MARK: - Applied

/// `Replaced` / `Inserted` after a verified insertion, `Copied` after the
/// Copy branch and ⌘C (DESIGN §10): the write that completed names the
/// word, in the package, so the App only says which write it was.
/// Mutation: swap two words.
@Test @MainActor func eachAppliedWriteSaysItsWord() {
    let (model, heard) = listening()
    model.announceApplied(.replace)
    model.announceApplied(.insertAtCaret)
    model.announceApplied(.copy)
    #expect(heard() == [
        Said(Copy.Announcement.replaced, .high),
        Said(Copy.Announcement.inserted, .high),
        Said(Copy.Announcement.copied, .high),
    ])
}
