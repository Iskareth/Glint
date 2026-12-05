//  TruncationFlagTests.swift — the reader says when it cut a selection at
//  its cap, so the context line discloses the cut without guessing from the
//  length of what is left (PLAN §4.6).

import Foundation
import GlintCore
import Testing
@testable import GlintAccess

@Test func overTheCapIsTruncatedAndAtTheCapIsNot() {
    let atCap = String(repeating: "a", count: TextCleaning.selectionCap)
    let over = TextCleaning.preparedReportingTruncation(atCap + "b")
    #expect(over.wasTruncated)
    #expect(over.text == atCap)
    let whole = TextCleaning.preparedReportingTruncation(atCap)
    #expect(!whole.wasTruncated)
    #expect(whole.text == atCap)
    #expect(TextCleaning.prepared(atCap + "b") == atCap, "the text is what it always was")
}

/// What is removed as a placeholder is not a cut: the cap counts the
/// cleaned text.
@Test func placeholdersRemovedAreNotATruncation() {
    let text = String(repeating: "a", count: TextCleaning.selectionCap) + "\u{FFFC}"
    #expect(!TextCleaning.preparedReportingTruncation(text).wasTruncated)
}

/// The envelope's backstop and the reader's cap are the same number.
@Test func theReaderAndTheEnvelopeCapAgree() {
    #expect(TextCleaning.selectionCap == PromptBuilder.selectionCharacterCap)
}

@Test(arguments: [(20_001, true), (20_000, false)])
func theReaderCarriesTheFlagIntoTheSelection(length: Int, truncated: Bool) async {
    let harness = Harness()
    harness.stubApp(pid: 42, selectedText: String(repeating: "a", count: length),
                    selectedRange: NSRange(location: 0, length: length))
    let outcome = await harness.makeReader().passiveRead(harness.target())
    guard case let .text(selection) = outcome else {
        Issue.record("expected text, got \(outcome)")
        return
    }
    #expect(selection.wasTruncated == truncated)
    #expect(selection.text.count == min(length, TextCleaning.selectionCap))
}
