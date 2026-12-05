//  MemoryName.swift — what a memory's title and its links may be (M9 lane M,
//  PLAN §3.10; THREAT-MODEL T35, T36).
//
//  Two kinds of name reach the disk. A **title** becomes the note's file name
//  (`MemoryFileName`), so it is a single path component the model or the
//  user wrote; a **link** (a person, a project, a topic) becomes a
//  `[[wikilink]]` in the note's properties and in its last line. Neither is
//  ever a path: the rules below refuse every character Obsidian reads as link
//  syntax (`[ ] # ^ |`), every one macOS or a sync service treats as a
//  separator or a wildcard (`\ / : * " < > ? %`), control characters and
//  newlines, a leading `.` (a hidden file, `..`), `-` or `!` (an Obsidian
//  embed's `!`), and anything `InvisibleCharacters.scan` finds — in Obsidian
//  the user could not see it either.
//
//  **A title is capped in UTF-8 bytes as well as characters.** APFS allows a
//  255-byte name; the note's is `YYYY-MM-DD <title>[ n].md` and its fresh
//  name while it is written is shorter than that (`VaultFileSystem`), so 150
//  bytes leaves the date, a clash suffix and `.md` well inside the limit —
//  80 characters of Swedish or Japanese can be more than 150 bytes, and such a
//  title is refused with a sentence, never cut.
//
//  Validation refuses; it never repairs. What it does do, before checking, is
//  what any text field does: NFC-normalise and trim the ends. A model's draft
//  has its hidden characters **stripped** first (`strippingHidden`), so the
//  card shows exactly what will be written; a file read back is refused
//  instead (`MemoryNote.parse`).

import Foundation

public enum MemoryName {
    /// At most this many characters in a title (the draft contract says so
    /// too, `MemoryDraft.instruction`).
    public static let titleMaxCharacters = 80
    /// And at most this many UTF-8 bytes: the file name's budget (file
    /// header).
    public static let titleMaxBytes = 150
    /// At most this many characters in a link's name.
    public static let linkMaxCharacters = 60
    /// Each kind of link keeps at most this many names.
    public static let maxLinksPerKind = 5

    /// Characters no title or link may hold: Obsidian's link syntax and the
    /// separators and wildcards of macOS and the sync services.
    public static let forbiddenCharacters: Set<Character> = [
        "[", "]", "#", "^", "|", "\\", "/", ":", "*", "\"", "<", ">", "?", "%",
    ]

    /// What may not lead a name: a hidden file (and `..`), an option-like
    /// dash, an Obsidian embed's `!`.
    public static let forbiddenLeading: Set<Character> = [".", "-", "!"]

    /// Why a name was refused. Each is one sentence on the card
    /// (`Copy.Memory` [UI]); none carries the name, which is content.
    public enum Problem: Error, Sendable, Equatable {
        case empty
        case tooLong
        /// Over `titleMaxBytes` of UTF-8: long in a script that takes more
        /// than a byte a letter.
        case tooManyBytes
        case noLetter
        /// A line break or a tab: a name is one line.
        case newline
        case forbiddenCharacter
        case forbiddenLeading
        case hiddenCharacters
    }

    /// The title as it will be written, or why it cannot be.
    public static func title(_ raw: String) -> Result<String, Problem> {
        let name = normalised(raw)
        if let problem = problem(name, maxCharacters: titleMaxCharacters) { return .failure(problem) }
        guard name.utf8.count <= titleMaxBytes else { return .failure(.tooManyBytes) }
        return .success(name)
    }

    /// A link's name as it will be written, or why it cannot be.
    public static func link(_ raw: String) -> Result<String, Problem> {
        let name = normalised(raw)
        if let problem = problem(name, maxCharacters: linkMaxCharacters) { return .failure(problem) }
        // A link's name is not a file name, but Obsidian creates a note by
        // that name when the link is followed: the same byte budget.
        guard name.utf8.count <= titleMaxBytes else { return .failure(.tooManyBytes) }
        return .success(name)
    }

    /// The names of one kind of link, as they will be written: each checked,
    /// a refused one left out, a repeat dropped whatever its case, at most
    /// `maxLinksPerKind`, in the order given.
    public static func links(_ raw: [String]) -> [String] {
        var kept: [String] = []
        var seen: Set<String> = []
        for candidate in raw {
            guard case let .success(name) = link(candidate) else { continue }
            let key = name.lowercased()
            guard seen.insert(key).inserted else { continue }
            kept.append(name)
            if kept.count == maxLinksPerKind { break }
        }
        return kept
    }

    /// `text` without the scalars `InvisibleCharacters.scan` finds — what a
    /// model's draft is given before the card shows it, so the card is the
    /// note. Never used on a file read back, which is refused instead.
    public static func strippingHidden(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        var previous: Unicode.Scalar?
        for (index, scalar) in text.unicodeScalars.enumerated() {
            if !InvisibleCharacters.isHidden(scalar, at: index, after: previous) { kept.append(scalar) }
            previous = scalar
        }
        return String(kept)
    }

    // MARK: - The rules

    static func normalised(_ raw: String) -> String {
        raw.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespaces)
    }

    private static func problem(_ name: String, maxCharacters: Int) -> Problem? {
        guard !name.isEmpty else { return .empty }
        // Hidden characters first: a name made of nothing else is not
        // "empty" to the user who sees a blank and is not told why.
        if InvisibleCharacters.containsHidden(name) { return .hiddenCharacters }
        // What `InvisibleCharacters` lets through of the control characters
        // — a tab and a line feed — is no more welcome in one line.
        if name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            || name.contains(where: \.isNewline)
        {
            return .newline
        }
        guard name.count <= maxCharacters else { return .tooLong }
        if let first = name.first, forbiddenLeading.contains(first) { return .forbiddenLeading }
        if name.contains(where: forbiddenCharacters.contains) { return .forbiddenCharacter }
        guard name.contains(where: \.isLetter) else { return .noLetter }
        return nil
    }
}
