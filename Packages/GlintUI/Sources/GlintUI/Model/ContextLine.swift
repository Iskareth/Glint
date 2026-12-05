//  ContextLine.swift — "142 words · Mail — 'Re: Q3 budget'" (DESIGN §9.3).
//
//  Principle 5 of DESIGN §2 is judged on this string: before the first Return
//  the popover states the selection size, the source app, which extra context is
//  attached and where the answer will go. So the counting rule is not an
//  implementation detail — decision 48 spells it out and it is tested here.

import Foundation
import GlintCore

/// What the context line says about the selection. A value, built by
/// `Coordinator` from a `Selection` [Core]; the view never counts anything.
public struct SelectionSummary: Sendable, Equatable {
    public let wordCount: Int
    public let characterCount: Int
    public let appName: String
    public let windowTitle: String?
    /// The selection was capped at 20 k characters (PLAN §3.3), which the
    /// context line must disclose.
    public let wasTruncated: Bool

    public init(
        wordCount: Int,
        characterCount: Int,
        appName: String,
        windowTitle: String?,
        wasTruncated: Bool
    ) {
        self.wordCount = wordCount
        self.characterCount = characterCount
        self.appName = appName
        self.windowTitle = windowTitle
        self.wasTruncated = wasTruncated
    }

    /// The cap PLAN §3.3 puts on a selection. Named here because the capped
    /// context string repeats the number (DESIGN §9.3).
    public static let selectionCharacterCap = 20000

    /// Counts a selection the way decision 48 requires:
    /// `enumerateSubstrings(options: .byWords)`, never a whitespace split.
    public static func counting(
        text: String,
        appName: String,
        windowTitle: String?,
        wasTruncated: Bool
    ) -> SelectionSummary {
        var words = 0
        let whole = text.startIndex ..< text.endIndex
        text.enumerateSubstrings(in: whole, options: [.byWords, .localized]) { _, _, _, _ in
            words += 1
        }
        return SelectionSummary(
            wordCount: words,
            characterCount: text.count,
            appName: appName,
            windowTitle: windowTitle,
            wasTruncated: wasTruncated
        )
    }

    /// The summary of what the reader returned. Truncation is what the
    /// **reader** says it cut (`Selection.wasTruncated`, M5): a selection of
    /// exactly 20,000 characters read whole is not truncated, and the
    /// context line used to say it was, guessing from the length.
    public static func of(_ selection: Selection, appName: String) -> SelectionSummary {
        counting(
            text: selection.text,
            appName: appName,
            windowTitle: selection.windowTitle,
            wasTruncated: selection.wasTruncated
        )
    }

    /// True for scripts written without word spacing, where a word count would
    /// report a whole Japanese or Chinese paragraph as one word (decision 48).
    public var countsCharactersInsteadOfWords: Bool {
        wordCount * 10 < characterCount
    }

    /// `142 words` · `1 word` · `20,000 characters` — never truncated, because
    /// it is what principle 5 is judged on.
    public var countPhrase: String {
        if countsCharactersInsteadOfWords {
            return "\(Self.formatted(characterCount)) characters"
        }
        return wordCount == 1 ? "1 word" : "\(Self.formatted(wordCount)) words"
    }

    /// The leading part of the context line, un-truncated. The view sheds parts
    /// of it by truncating, never by dropping them from this string
    /// (DESIGN §6.5, context-line layout contract).
    public var leadingText: String {
        var line = countsSegment + appSegment
        if let titleSegment { line += titleSegment }
        return line
    }

    /// `20,000`, not `20 000`: DESIGN §9.3 writes the strings verbatim and v1
    /// ships them in English only, so the grouping is fixed rather than taken
    /// from the user's locale — a localisation pass would change both together.
    static func formatted(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    // The three pieces the view lays out separately so that the title truncates
    // in the middle, the app name at the tail and the counts not at all.

    /// `142 words`, or the capped disclosure of DESIGN §9.3:
    /// `142 words · 20,000 characters · truncated` — the word count stays,
    /// because PLAN §3.2's context line leads with it. In a script counted by
    /// characters the count and the cap are the same number, so it collapses to
    /// `20,000 characters · truncated`.
    public var countsSegment: String {
        guard wasTruncated else { return countPhrase }
        let capped = "\(Self.formatted(characterCount)) characters" + Copy.separator + "truncated"
        return countsCharactersInsteadOfWords ? capped : countPhrase + Copy.separator + capped
    }

    /// ` · Mail`.
    public var appSegment: String { Copy.separator + appName }

    /// ` — 'Re: Q3 budget'`, or nil.
    public var titleSegment: String? {
        Copy.quotedTitle(windowTitle)
    }
}
