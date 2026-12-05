//  ContextLineTests.swift — DESIGN §9.3 and decision 48.
//
//  The counting rule exists because whitespace splitting reports "1 words" and
//  counts a Japanese paragraph as one word — in exactly the case where the 20 k
//  cap matters most.

import GlintCore
import Testing
@testable import GlintUI

@Test func countsWordsWithTheWordEnumerator() {
    let summary = SelectionSummary.counting(
        text: "The quick brown fox, jumping over the lazy dog's tail.",
        appName: "Mail", windowTitle: nil, wasTruncated: false
    )
    #expect(summary.wordCount == 10)
    #expect(summary.countPhrase == "10 words")
}

@Test func oneWordIsSingular() {
    let summary = SelectionSummary.counting(
        text: "Budget", appName: "Mail", windowTitle: nil, wasTruncated: false
    )
    #expect(summary.countPhrase == "1 word")
}

@Test func thousandsAreGrouped() {
    let summary = SelectionSummary(
        wordCount: 4200, characterCount: 25000, appName: "Mail",
        windowTitle: nil, wasTruncated: false
    )
    #expect(summary.countPhrase == "4,200 words")
}

@Test func scriptsWithoutWordSpacingAreCountedInCharacters() {
    // A paragraph a whitespace split would call one word.
    let japanese = String(repeating: "これは日本語のテキストです", count: 8)
    let summary = SelectionSummary(
        wordCount: 1, characterCount: japanese.count, appName: "Notes",
        windowTitle: nil, wasTruncated: false
    )
    #expect(summary.countsCharactersInsteadOfWords)
    #expect(summary.countPhrase == "\(SelectionSummary.formatted(japanese.count)) characters")
}

@Test func theCappedFormKeepsTheWordCount() {
    let summary = SelectionSummary(
        wordCount: 3400, characterCount: SelectionSummary.selectionCharacterCap,
        appName: "Mail", windowTitle: nil, wasTruncated: true
    )
    #expect(summary.countsSegment == "3,400 words · 20,000 characters · truncated")
    #expect(summary.leadingText == "3,400 words · 20,000 characters · truncated · Mail")
}

@Test func theCappedFormCollapsesWhenCountingCharacters() {
    // The count and the cap are the same number, so it is written once.
    let summary = SelectionSummary(
        wordCount: 12, characterCount: SelectionSummary.selectionCharacterCap,
        appName: "Notes", windowTitle: nil, wasTruncated: true
    )
    #expect(summary.countsSegment == "20,000 characters · truncated")
}

@Test func theWindowTitleIsQuotedAndTrailing() {
    let summary = SelectionSummary(
        wordCount: 142, characterCount: 800, appName: "Mail",
        windowTitle: "Re: Q3 budget", wasTruncated: false
    )
    #expect(summary.leadingText == "142 words · Mail — 'Re: Q3 budget'")
    #expect(summary.titleSegment == " — 'Re: Q3 budget'")

    let untitled = SelectionSummary(
        wordCount: 5, characterCount: 20, appName: "Chrome", windowTitle: nil, wasTruncated: false
    )
    #expect(untitled.leadingText == "5 words · Chrome")
    #expect(untitled.titleSegment == nil)
}

/// The truncated form comes from what the **reader** says it cut
/// (`Selection.wasTruncated`), never from the length: a selection of exactly
/// 20,000 characters read whole is not truncated.
@Test func truncationComesFromSelection() {
    func selection(_ count: Int, wasTruncated: Bool) -> Selection {
        Selection(text: String(repeating: "a", count: count), range: nil, bounds: nil, isEditable: true,
                  pid: 1, bundleID: "com.example.notes", windowTitle: nil, boundsSource: .elementFrame,
                  strategyUsed: .axSelectedText, wasTruncated: wasTruncated)
    }
    let whole = SelectionSummary.of(selection(SelectionSummary.selectionCharacterCap, wasTruncated: false),
                                    appName: "Notes")
    #expect(!whole.wasTruncated)
    #expect(!whole.countsSegment.contains("truncated"))
    let cut = SelectionSummary.of(selection(SelectionSummary.selectionCharacterCap, wasTruncated: true),
                                  appName: "Notes")
    #expect(cut.wasTruncated)
    #expect(cut.countsSegment.hasSuffix("truncated"))
}
