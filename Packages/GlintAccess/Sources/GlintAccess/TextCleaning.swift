//  TextCleaning.swift — what an app reports is not always what is on screen.
//
//  Measured 2026-09-20 in Slack (docs/APP-COMPAT.md §8, quirk Q4):
//
//  * **U+FFFC OBJECT REPLACEMENT CHARACTER is substituted for emoji and
//    mention chips.** Two samples carried eight each, matching their non-ASCII
//    counts. Sent on as-is, the model receives placeholder glyphs where names
//    and emoji were — so they are removed before the text ever leaves this
//    module.
//  * **Line breaks are preserved** — the "Electron flattens text" half of Q4 is
//    FALSE on Slack 2026-09. Two multi-line samples came back intact. So there
//    is no line reconstruction here and there must not be one: inventing breaks
//    would corrupt exactly the structure the app got right.
//
//  The cleaning is unconditional rather than a per-app fixup. A U+FFFC is never
//  meaningful text in any app — it is by definition a placeholder for something
//  that is not text — and a profile flag would mean the first app that does it
//  and has no row yet leaks placeholders into a prompt.

import Foundation

public enum TextCleaning {
    /// PLAN §4.6: "Selections are capped at 20 k characters and the cap is
    /// disclosed in the context line."
    public static let selectionCap = 20_000

    static let objectReplacement: Character = "\u{FFFC}"

    /// Removes object-replacement characters and the one blank each of them
    /// leaves behind, **without touching anything else**.
    ///
    /// A chip sits between spaces ("hi @name how"), so dropping the character
    /// alone would leave a double space, and a chip at the end of a line would
    /// leave a trailing one. Only the blank adjacent to a removed placeholder is
    /// touched: whitespace elsewhere in the selection is the user's and is left
    /// exactly as the app reported it, and `\n` / `\r` are never inserted,
    /// removed or rewritten.
    public static func clean(_ text: String) -> String {
        guard text.contains(objectReplacement) else { return text }
        var result = ""
        result.reserveCapacity(text.count)
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            guard character == objectReplacement else {
                result.append(character)
                index = text.index(after: index)
                continue
            }
            // A run of adjacent placeholders is one removal, not several.
            while index < text.endIndex, text[index] == objectReplacement {
                index = text.index(after: index)
            }
            let before = result.last
            let after = index < text.endIndex ? text[index] : nil
            guard isBlank(before), isBlank(after) else { continue }
            if before == " " || before == "\t" {
                result.removeLast()
            } else if after == " " || after == "\t" {
                // The placeholder opened a line, so the blank that follows it is
                // the one to drop.
                index = text.index(after: index)
            }
        }
        return result
    }

    /// `nil` — the start or the end of the text — counts as blank: a chip at
    /// either boundary has nothing to separate.
    private static func isBlank(_ character: Character?) -> Bool {
        guard let character else { return true }
        return character == " " || character == "\t" || character == "\n" || character == "\r"
    }

    /// The cap of PLAN §4.6, applied in characters (what the context line
    /// quotes) and never mid-grapheme.
    public static func capped(_ text: String, limit: Int = selectionCap) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit))
    }

    /// `clean` then `capped`. What the reader returns.
    public static func prepared(_ text: String, limit: Int = selectionCap) -> String {
        preparedReportingTruncation(text, limit: limit).text
    }

    /// `prepared`, and whether the cap cut anything: the cleaned text was
    /// longer than `limit`. The context line discloses the cut (PLAN §4.6),
    /// and only this function saw the text before it — a selection of
    /// exactly `limit` characters read whole is not truncated.
    public static func preparedReportingTruncation(_ text: String,
                                                   limit: Int = selectionCap) -> (text: String, wasTruncated: Bool)
    {
        let cleaned = clean(text)
        return (capped(cleaned, limit: limit), cleaned.count > limit)
    }

    /// PLAN §4.6 step 5b's content check, offered here so every caller spells
    /// it the same way. It is **not** a guard: it decides routing, not whether
    /// a read was allowed (ARCHITECTURE §6).
    public static func hasContent(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
