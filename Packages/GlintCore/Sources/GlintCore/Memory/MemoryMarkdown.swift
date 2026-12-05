//  MemoryMarkdown.swift — a note's body, made inert for Obsidian (M9 lane M,
//  PLAN §3.10; THREAT-MODEL T34).
//
//  A memory's body is words the model drafted and the user may have edited on
//  the card. Written into a vault as they are, some of them would come alive
//  the moment Obsidian shows the note: `![](https://…)` fetches a remote image
//  — a tracking pixel that can carry text out in its address — `![[Other]]`
//  pulls another note's content in, HTML renders, a fenced `dataviewjs` or
//  Templater block may run code in a community plugin, `%%…%%` hides text,
//  `#word` adds a tag, `[[Name]]` adds a link Glint did not choose, `^id`
//  makes a block reference, a `> [!note]` callout restyles the page, and an
//  `&#x202E;` entity renders a right-to-left override the source never
//  showed.
//
//  So the body is written with **every character Obsidian might act on
//  backslash-escaped** — CommonMark's own escape, which Obsidian's reading
//  view shows as the plain character (OWNER-CHECKS item 474 confirms it on
//  screen): `\ ` * _ [ ] < > ! # | $ % ^ = ~ { } &`, a `:` that follows a
//  `:` (Dataview's inline `key:: value`), and a `-` or `+` that begins a line
//  (a list, a rule, a stray frontmatter fence). Nothing is removed and
//  nothing is reworded: escaping is a bijection, and `unescaped` is its exact
//  inverse.
//
//  **What is sent is the unescaped text** (decided, `theSentTextIsTheUnescapedNote`):
//  the model reads the words the user saved, not Markdown armour, and
//  `PromptBuilder.enclosed` disarms any frame tag in them as it does in a
//  selection. What is shown on the card is the unescaped text too; the
//  escaping exists only in the file.
//
//  Web addresses stay as text — the user may want them — but are **surfaced**
//  on the card before ⏎ writes (`addresses(in:)`), an `obsidian://` one with
//  them (it can open or change things in the vault when clicked), as PLAN
//  §3.9 constraint 3 surfaces a model-written link before anything acts on
//  it.

import Foundation

public enum MemoryMarkdown {
    /// Escaped wherever they stand.
    public static let alwaysEscaped: Set<Character> = [
        "\\", "`", "*", "_", "[", "]", "<", ">", "!", "#", "|", "$", "%", "^", "=", "~", "{", "}", "&",
    ]

    /// Escaped only at the start of a line.
    public static let escapedAtLineStart: Set<Character> = ["-", "+"]

    /// `text` with every character in `alwaysEscaped` escaped, a `:` after a
    /// `:` escaped, and a `-` or `+` that begins a line escaped.
    public static func escaped(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count + text.count / 8)
        var atLineStart = true
        var previous: Character?
        for character in text {
            if alwaysEscaped.contains(character)
                || (atLineStart && escapedAtLineStart.contains(character))
                || (character == ":" && previous == ":")
            {
                out.append("\\")
            }
            out.append(character)
            atLineStart = character.isNewline
            previous = character
        }
        return out
    }

    /// The exact inverse of `escaped`: a backslash before any character
    /// `escaped` escapes is dropped, and the character kept. A backslash
    /// before anything else — which `escaped` never writes — is kept as it
    /// is, so a note the user edited in Obsidian reads as they wrote it.
    public static func unescaped(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        var pendingBackslash = false
        for character in text {
            if pendingBackslash {
                pendingBackslash = false
                if !isEscapable(character) { out.append("\\") }
                out.append(character)
                continue
            }
            if character == "\\" {
                pendingBackslash = true
                continue
            }
            out.append(character)
        }
        if pendingBackslash { out.append("\\") }
        return out
    }

    /// The web and app addresses in `text`, in order and once each: what the
    /// card surfaces before ⏎ writes the note.
    public static func addresses(in text: String) -> [String] {
        var found: [String] = []
        var seen: Set<String> = []
        guard let pattern = addressPattern else { return [] }
        let range = NSRange(text.startIndex ..< text.endIndex, in: text)
        for match in pattern.matches(in: text, range: range) {
            guard let span = Range(match.range, in: text) else { continue }
            var address = String(text[span])
            // Sentence punctuation after an address is the sentence's.
            while let last = address.last, ".,;:!?)".contains(last) { address.removeLast() }
            guard seen.insert(address).inserted else { continue }
            found.append(address)
        }
        return found
    }

    private static func isEscapable(_ character: Character) -> Bool {
        alwaysEscaped.contains(character) || escapedAtLineStart.contains(character) || character == ":"
    }

    /// A scheme and `://`, or `www.`, up to the next space — `obsidian://`,
    /// `file://` and `https://` alike.
    /// A constant pattern: a failure here is a typo the tests catch
    /// (`theCardSurfacesEveryAddress`).
    private static let addressPattern = try? NSRegularExpression(
        pattern: #"(?i)\b(?:[a-z][a-z0-9+.\-]*://|www\.)[^\s<>"]+"#
    )
}
