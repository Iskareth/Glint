//  VoiceDocument.swift — a voice file, read and written (M5 lane B, PLAN §3.5).
//
//  A voice is a Markdown file with SKILL.md-compatible frontmatter: a `name`,
//  a `description`, then the style guide as the body. What reaches the model
//  is the name and the guide, in the system prompt, on every request — the
//  highest-trust place in the envelope (THREAT-MODEL T15). So the file is
//  read by this parser and nothing else, and everything it cannot read
//  exactly is **refused**, never guessed at or cleaned: a guide cut at the cap
//  or a name with a character stripped would send something other than what
//  the user previewed.
//
//  The frontmatter is a small YAML subset, read without a library:
//
//  * line 1 is `---`, and the closing `---` comes within 64 lines and 8 KB;
//  * top-level `key: value` lines, each key once (a duplicate is refused);
//  * values are plain (` #` starts a comment, and indented lines continue
//    them), single-quoted (`''` is a quote), double-quoted with the basic
//    escapes, or a `|` / `>` block with its chomping (`-`, `+`) and
//    indentation indicators;
//  * anything nested under a key — a list, a map — is skipped, and only
//    `name`, `description` and the presence of `allowed-tools` are kept. A
//    flow collection (`[…]`, `{…}`), an anchor, an alias or a tag is refused
//    for `name` and `description`, and skipped elsewhere.
//
//  The guide is the body after the closing `---`, without its leading blank
//  lines and trailing whitespace (`normalizedGuide`). It is held to
//  `VoiceLimits.maxGuideScalars` counted by `VoiceLimits.guideLength` — the
//  editor's live counter runs the same function on the same normalisation, so
//  it can never say a guide fits that this refuses.
//
//  Hidden characters (`InvisibleCharacters`) are refused anywhere in the file,
//  and in the name and description as decoded, since an escape such as
//  `\u200B` can spell one that the raw text does not show.
//
//  `render` writes the other direction: what Settings › Skills saves. It
//  always double-quotes and escapes, so any name parses back as itself.
//
//  Since M9 the file is a skill (PLAN §3.5). Claude Code makes every
//  frontmatter field optional and names a skill with no `name` after its
//  folder; a file in Glint's own folder still needs a name — its file name is
//  an id, not a name — so a skill imported without one gets its folder's,
//  written in by `addingName` and shown in the import preview before it is
//  written. The guide may be 20,000 scalars, the description 1,536
//  characters (`VoiceLimits`).

import Foundation

/// A voice file the parser accepted, before it is given an id — the file's
/// name, which only the store knows.
public struct ParsedVoice: Sendable, Equatable {
    /// One line, 1–64 characters, surrounding whitespace removed.
    public let name: String
    /// The file's `description`: **UI only, never sent**.
    public let summary: String
    /// The body, normalised (`VoiceDocument.normalizedGuide`).
    public let guide: String
    /// The file has an `allowed-tools` key. Glint never grants a tool; the
    /// importer marks such a skill so the user knows it expected some.
    public let asksForTools: Bool

    /// The `Voice` this file is, under `id`. Only a parsed file can become a
    /// `Voice` (its initialiser is internal to GlintCore), so every voice that
    /// reaches `PromptBuilder` has been through these checks.
    public func makeVoice(id: VoiceID) -> Voice {
        Voice(id: id, name: name, summary: summary, guide: guide, asksForTools: asksForTools)
    }
}

/// The part of a voice file a hidden character was found in.
public enum VoicePart: String, Sendable, Equatable, CaseIterable {
    case name, description, guide, frontmatter
}

/// Why a voice file was refused. Carries keys, line numbers and counts — never
/// the file's text.
public enum VoiceRejection: Error, Sendable, Equatable {
    /// Over `VoiceLimits.maxFileBytes`.
    case tooLarge(bytes: Int)
    /// Not UTF-8.
    case notText
    /// Line 1 is not `---`.
    case noFrontmatter
    /// No closing `---` within `VoiceDocument.maxFrontmatterLines` lines and
    /// `maxFrontmatterBytes` bytes.
    case frontmatterNotClosed
    /// A frontmatter line outside the subset; the 1-based line of the file.
    case unreadableLine(Int)
    case duplicateKey(String)
    /// `name` or `description` written as a flow collection.
    case flowValue(key: String)
    /// An anchor, alias, tag or indicator where `name` or `description`'s
    /// text should be, or a block or flow value this parser cannot read.
    case unsupportedValue(key: String)
    case unterminatedQuote(key: String)
    /// A backslash escape outside the basic set, or one naming no character.
    case badEscape(key: String)
    case missingName
    case nameNotOneLine
    case nameTooLong(characters: Int)
    case descriptionTooLong(characters: Int)
    case emptyGuide
    /// Over `VoiceLimits.maxGuideScalars`, counted by `VoiceLimits.guideLength`.
    case guideTooLong(scalars: Int)
    /// `count` hidden scalars (`InvisibleCharacters`) in `part`.
    case hiddenCharacters(VoicePart, count: Int)
}

public enum VoiceDocument {
    /// The frontmatter closes within this many lines after the opening `---`…
    public static let maxFrontmatterLines = 64
    /// …and this many bytes.
    public static let maxFrontmatterBytes = 8_192

    // MARK: - Parsing

    public static func parse(_ data: Data) -> Result<ParsedVoice, VoiceRejection> {
        let front: [String]
        let body: String
        switch split(data) {
        case let .success(parts): (front, body) = parts
        case let .failure(rejection): return .failure(rejection)
        }

        let fields: Frontmatter
        switch Frontmatter.parse(front) {
        case let .success(parsed): fields = parsed
        case let .failure(rejection): return .failure(rejection)
        }

        let rawName = fields.name ?? ""
        let rawSummary = fields.description ?? ""
        let guide = normalizedGuide(body)

        // Hidden characters first: they are the refusal that matters most, and
        // the most specific part is named — an escape can spell one in a name
        // that the raw frontmatter does not show.
        for (part, value) in [(VoicePart.name, rawName), (.description, rawSummary), (.guide, guide),
                              (.frontmatter, front.joined(separator: "\n"))]
        {
            let count = hiddenCount(value)
            if count > 0 { return .failure(.hiddenCharacters(part, count: count)) }
        }

        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .failure(.missingName) }
        guard !name.contains(where: \.isNewline) else { return .failure(.nameNotOneLine) }
        guard name.count <= VoiceLimits.maxNameCharacters else {
            return .failure(.nameTooLong(characters: name.count))
        }
        let summary = rawSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard summary.count <= VoiceLimits.maxSummaryCharacters else {
            return .failure(.descriptionTooLong(characters: summary.count))
        }
        guard !guide.isEmpty else { return .failure(.emptyGuide) }
        let length = VoiceLimits.guideLength(guide)
        // Refused over the cap, never cut (T15).
        guard length <= VoiceLimits.maxGuideScalars else { return .failure(.guideTooLong(scalars: length)) }

        return .success(ParsedVoice(name: name, summary: summary, guide: guide,
                                    asksForTools: fields.keys.contains("allowed-tools")))
    }

    /// The file's frontmatter lines and its body: the byte cap, a leading
    /// byte-order mark dropped, UTF-8, LF line endings, and the fences —
    /// line 1 and a closer within `maxFrontmatterLines` and
    /// `maxFrontmatterBytes`.
    private static func split(_ data: Data) -> Result<(front: [String], body: String), VoiceRejection> {
        guard data.count <= VoiceLimits.maxFileBytes else { return .failure(.tooLarge(bytes: data.count)) }
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        let bytes = data.starts(with: bom) ? data.dropFirst(bom.count) : data[...]
        guard let decoded = String(bytes: bytes, encoding: .utf8) else { return .failure(.notText) }
        let text = decoded.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        guard let first = lines.first, isFence(first) else { return .failure(.noFrontmatter) }
        var closer: Int?
        var frontBytes = 0
        for index in 1 ..< lines.count {
            if isFence(lines[index]) {
                closer = index
                break
            }
            frontBytes += lines[index].utf8.count + 1
            if index > maxFrontmatterLines || frontBytes > maxFrontmatterBytes {
                return .failure(.frontmatterNotClosed)
            }
        }
        guard let closer else { return .failure(.frontmatterNotClosed) }
        return .success((Array(lines[1 ..< closer]), lines[(closer + 1)...].joined(separator: "\n")))
    }

    /// The guide a body holds: line endings as LF, leading blank lines and
    /// trailing whitespace removed — and nothing else, so the indentation of
    /// the first line that has text is kept. The editor's counter counts
    /// exactly this, the way the parser does.
    public static func normalizedGuide(_ body: String) -> String {
        var lines = body.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        while let first = lines.first, first.unicodeScalars.allSatisfy(isInlineSpace) {
            lines.removeFirst()
        }
        let joined = lines.joined(separator: "\n")
        let scalars = joined.unicodeScalars
        guard let last = scalars.lastIndex(where: { !isInlineSpace($0) && $0 != "\n" }) else { return "" }
        return String(scalars[...last])
    }

    /// How many hidden scalars `text` holds. A byte-order mark at the very
    /// start of a *value* counts too: `InvisibleCharacters` allows one at
    /// index 0 because that is where a file's own sits, and a value's start
    /// is not a file's.
    static func hiddenCount(_ text: String) -> Int {
        let leadingMark = text.unicodeScalars.first?.value == 0xFEFF ? 1 : 0
        return InvisibleCharacters.scan(text).count + leadingMark
    }

    private static func isFence(_ line: String) -> Bool {
        trimmingTrailingSpace(line) == "---"
    }

    static func isInlineSpace(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t"
    }

    static func trimmingTrailingSpace(_ text: some StringProtocol) -> String {
        let scalars = String(text).unicodeScalars
        guard let last = scalars.lastIndex(where: { !isInlineSpace($0) }) else { return "" }
        return String(scalars[...last])
    }

    static func trimmingLeadingSpace(_ text: some StringProtocol) -> String {
        let scalars = String(text).unicodeScalars
        guard let first = scalars.firstIndex(where: { !isInlineSpace($0) }) else { return "" }
        return String(scalars[first...])
    }

    // MARK: - A name for a skill that has none

    /// `data` with the `name` its frontmatter lacks — the skill's folder
    /// name, as Claude Code defaults it (M9, PLAN §3.5) — and the name
    /// added; `data` itself and nil when the file names itself, or is
    /// refused for anything but a missing `name` key (an empty `name:` is a
    /// name the file gave, and stays refused).
    ///
    /// No frontmatter at all: one is added, holding only the name, before
    /// the file's own bytes — after a byte-order mark, which stays first.
    /// Frontmatter with no `name` key: one line is added after its opening
    /// fence. Nothing else moves, so the import preview shows the file as it
    /// is plus what Glint added, and an import writes exactly that (T15:
    /// the bytes written are the bytes previewed). The name is written as
    /// `render` writes one, double-quoted and escaped, and the parser then
    /// checks it like any other: a hidden character in a folder's name is
    /// refused, never cleaned.
    public static func addingName(_ folderName: String, to data: Data) -> (data: Data, addedName: String?) {
        let line = Data("name: \(quoted(folderName))\n".utf8)
        let bom = Data([0xEF, 0xBB, 0xBF])
        let hasBOM = data.starts(with: bom)
        let lead = hasBOM ? bom : Data()
        let rest = Data(data.dropFirst(hasBOM ? bom.count : 0))
        switch parse(data) {
        case .failure(.noFrontmatter):
            return (lead + Data("---\n".utf8) + line + Data("---\n\n".utf8) + rest, folderName)
        case .failure(.missingName):
            guard !hasNameKey(data), let fenceEnd = rest.firstIndex(of: 0x0A) else { return (data, nil) }
            let afterFence = rest.index(after: fenceEnd)
            return (lead + rest[..<afterFence] + line + rest[afterFence...], folderName)
        default:
            return (data, nil)
        }
    }

    /// Whether the frontmatter has a top-level `name` key, whatever its
    /// value — the difference between a name left out and one left empty.
    private static func hasNameKey(_ data: Data) -> Bool {
        guard case let .success(parts) = split(data), case let .success(fields) = Frontmatter.parse(parts.front)
        else { return false }
        return fields.keys.contains("name")
    }

    // MARK: - Rendering

    /// The file Settings › Voice saves. Both values are double-quoted and
    /// escaped whatever they hold, so a name such as `a: b # c` or one that
    /// opens with `---` parses back as itself (`render` → `parse` round-trips
    /// for a name and description without surrounding whitespace and a guide
    /// already normalised).
    public static func render(name: String, summary: String, guide: String) -> String {
        "---\nname: \(quoted(name))\ndescription: \(quoted(summary))\n---\n\n\(normalizedGuide(guide))\n"
    }

    static func quoted(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            case "\r": out += "\\r"
            default:
                if scalar.value < 0x20 || (0x7F ... 0x9F).contains(scalar.value) {
                    out += "\\u" + String(format: "%04X", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}

// MARK: - The frontmatter subset

/// The keys a voice file's frontmatter holds, and the two values Glint keeps.
struct Frontmatter {
    var name: String?
    var description: String?
    var keys: Set<String> = []

    /// The keys whose values are text Glint uses; the rest are skipped.
    private static let textKeys: Set<String> = ["name", "description"]

    static func parse(_ lines: [String]) -> Result<Frontmatter, VoiceRejection> {
        var result = Frontmatter()
        var index = 0
        while index < lines.count {
            let line = lines[index]
            // The file's own line number: the opening fence is line 1.
            let fileLine = index + 2
            if isBlankOrComment(line) || isIndented(line) || isSequenceItem(line) {
                // Nested under the key above it — a list or a map — or a
                // comment: skipped.
                index += 1
                continue
            }
            guard let (key, rest) = splitKey(line) else { return .failure(.unreadableLine(fileLine)) }
            guard result.keys.insert(key).inserted else { return .failure(.duplicateKey(key)) }
            index += 1
            let reader = ValueReader(key: key, strict: textKeys.contains(key), lines: lines)
            switch reader.read(rest, at: &index) {
            case let .failure(rejection):
                return .failure(rejection)
            case let .success(value):
                if key == "name" { result.name = value }
                if key == "description" { result.description = value }
            }
        }
        return .success(result)
    }

    static func isBlankOrComment(_ line: String) -> Bool {
        let content = VoiceDocument.trimmingLeadingSpace(line)
        return content.isEmpty || content.hasPrefix("#")
    }

    static func isIndented(_ line: String) -> Bool {
        line.hasPrefix(" ") || line.hasPrefix("\t")
    }

    static func isSequenceItem(_ line: String) -> Bool {
        line == "-" || line.hasPrefix("- ") || line.hasPrefix("-\t")
    }

    /// `key: rest` — the first colon followed by a space, a tab or the line's
    /// end. Keys are plain words (`[A-Za-z0-9_.-]`, not starting with `-` or
    /// `.`); a quoted or complex key is outside the subset.
    static func splitKey(_ line: String) -> (String, Substring)? {
        var index = line.startIndex
        while let colon = line[index...].firstIndex(of: ":") {
            let after = line.index(after: colon)
            if after == line.endIndex || line[after] == " " || line[after] == "\t" {
                let key = String(line[..<colon])
                guard isKey(key) else { return nil }
                return (key, line[after...])
            }
            index = after
        }
        return nil
    }

    private static func isKey(_ key: String) -> Bool {
        guard let first = key.unicodeScalars.first, first != "-", first != "." else { return false }
        return key.unicodeScalars.allSatisfy { scalar in
            ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar) || ("0" ... "9").contains(scalar)
                || scalar == "_" || scalar == "-" || scalar == "."
        }
    }
}

/// Reads one key's value, consuming the lines it continues onto.
struct ValueReader {
    let key: String
    /// `name` and `description`: their text is used, so anything this subset
    /// cannot read exactly is refused rather than skipped.
    let strict: Bool
    let lines: [String]

    /// `nil` when nothing is written inline: a null, or a list or map nested
    /// below (skipped by the caller line by line).
    func read(_ rest: Substring, at index: inout Int) -> Result<String?, VoiceRejection> {
        let inline = Substring(VoiceDocument.trimmingLeadingSpace(rest))
        guard let lead = inline.first else { return .success(nil) }
        switch lead {
        case "#":
            return .success(nil)
        case "\"", "'":
            return readQuoted(inline, double: lead == "\"", at: &index).map { Optional($0) }
        case "[", "{":
            if strict { return .failure(.flowValue(key: key)) }
            return skipFlow(inline, at: &index).map { _ in String?.none }
        case "|", ">":
            return readBlock(inline, at: &index).map { Optional($0) }
        case "&", "*", "!", "%", "@", "`":
            return strict ? .failure(.unsupportedValue(key: key)) : .success(nil)
        default:
            let indicators = ["- ", "? ", ": ", "-\t"]
            if strict, inline == "-" || inline == "?" || indicators.contains(where: { inline.hasPrefix($0) }) {
                return .failure(.unsupportedValue(key: key))
            }
            return .success(readPlain(inline, at: &index))
        }
    }

    // MARK: Plain

    /// A plain scalar: the rest of the line up to a ` #` comment, then any
    /// indented lines that continue it — each line break folded to a space,
    /// each blank line to a line break.
    private func readPlain(_ inline: Substring, at index: inout Int) -> String {
        let (head, commented) = Self.cutComment(inline)
        var value = head
        guard !commented else { return value }
        var breaks = 0
        while index < lines.count {
            let line = lines[index]
            let content = VoiceDocument.trimmingLeadingSpace(line)
            if content.isEmpty {
                breaks += 1
                index += 1
                continue
            }
            // A line at the margin is the next key; a comment ends the value.
            guard Frontmatter.isIndented(line), !content.hasPrefix("#") else { break }
            let (piece, endsInComment) = Self.cutComment(Substring(content))
            value += breaks > 0 ? String(repeating: "\n", count: breaks) : " "
            value += piece
            breaks = 0
            index += 1
            if endsInComment { break }
        }
        return value
    }

    /// The text before a comment — a `#` after a space or tab — without
    /// trailing space, and whether a comment was cut.
    static func cutComment(_ text: Substring) -> (String, Bool) {
        var previous: Character?
        for position in text.indices {
            if text[position] == "#", previous == " " || previous == "\t" {
                return (VoiceDocument.trimmingTrailingSpace(text[..<position]), true)
            }
            previous = text[position]
        }
        return (VoiceDocument.trimmingTrailingSpace(text), false)
    }

    // MARK: Quoted

    /// A single- or double-quoted scalar, on one line or folded across
    /// several, then whatever may follow its closing quote: space and a
    /// comment, or nothing.
    private func readQuoted(_ inline: Substring, double: Bool, at index: inout Int) -> Result<String, VoiceRejection> {
        var segments: [String] = []
        var current = String(inline.dropFirst())
        while true {
            if let (content, after) = Self.splitAtClosingQuote(current, double: double) {
                segments.append(content)
                let trailing = VoiceDocument.trimmingLeadingSpace(after)
                let spaced = after.first == " " || after.first == "\t"
                guard trailing.isEmpty || (spaced && trailing.hasPrefix("#")) else {
                    return .failure(.unsupportedValue(key: key))
                }
                break
            }
            segments.append(current)
            guard index < lines.count else { return .failure(.unterminatedQuote(key: key)) }
            current = lines[index]
            index += 1
        }
        return fold(segments, double: double)
    }

    /// The text before the closing quote and the text after it, or nil when
    /// the line does not close the scalar. In double quotes a backslash
    /// escapes the next character; in single quotes `''` is a quote.
    private static func splitAtClosingQuote(_ line: String, double: Bool) -> (String, Substring)? {
        let scalars = Array(line.unicodeScalars)
        var position = 0
        while position < scalars.count {
            let scalar = scalars[position]
            if double {
                if scalar == "\\" {
                    position += 2
                    continue
                }
                if scalar == "\"" { return split(scalars, at: position) }
            } else if scalar == "'" {
                if position + 1 < scalars.count, scalars[position + 1] == "'" {
                    position += 2
                    continue
                }
                return split(scalars, at: position)
            }
            position += 1
        }
        return nil
    }

    private static func split(_ scalars: [Unicode.Scalar], at position: Int) -> (String, Substring) {
        var content = String.UnicodeScalarView()
        content.append(contentsOf: scalars[..<position])
        var after = String.UnicodeScalarView()
        after.append(contentsOf: scalars[(position + 1)...])
        return (String(content), Substring(String(after)))
    }

    /// YAML's flow folding: a line break between two lines is a space, each
    /// blank line between them a line break, and the space around a break is
    /// dropped. In double quotes a backslash ending a line joins it to the
    /// next with nothing between; escapes are decoded line by line, after the
    /// folding's trimming, so an escaped space or tab is kept.
    private func fold(_ segments: [String], double: Bool) -> Result<String, VoiceRejection> {
        var value = ""
        var breaks = 0
        var joinTight = false
        for (position, segment) in segments.enumerated() {
            let isFirst = position == 0
            let isLast = position == segments.count - 1
            var piece = isFirst ? segment : VoiceDocument.trimmingLeadingSpace(segment)
            var escapedBreak = false
            if !isLast {
                if double, Self.endsWithEscape(piece) {
                    piece.unicodeScalars.removeLast()
                    escapedBreak = true
                } else {
                    piece = VoiceDocument.trimmingTrailingSpace(piece)
                }
                if !isFirst, piece.isEmpty, !escapedBreak {
                    breaks += 1
                    continue
                }
            }
            let decoded: String
            if double {
                guard let text = Self.decodeEscapes(piece) else { return .failure(.badEscape(key: key)) }
                decoded = text
            } else {
                decoded = piece.replacingOccurrences(of: "''", with: "'")
            }
            // After an escaped line break the next line joins with nothing
            // between.
            if !isFirst, !joinTight {
                value += breaks > 0 ? String(repeating: "\n", count: breaks) : " "
            }
            value += decoded
            breaks = 0
            joinTight = escapedBreak
        }
        return .success(value)
    }

    /// An odd run of backslashes at the end: the last one escapes the line
    /// break.
    private static func endsWithEscape(_ text: String) -> Bool {
        var count = 0
        for scalar in text.unicodeScalars.reversed() {
            guard scalar == "\\" else { break }
            count += 1
        }
        return count % 2 == 1
    }

    /// YAML's double-quoted escapes: `\0 \a \b \t \n \v \f \r \e \  \" \/ \\
    /// \N \_ \L \P \xHH \uHHHH \UHHHHHHHH`, a literal tab after the backslash
    /// too. Any other escape, or one naming no scalar, is `nil`.
    private static let simpleEscapes: [Unicode.Scalar: UInt32] = [
        "0": 0x00, "a": 0x07, "b": 0x08, "t": 0x09, "\t": 0x09, "n": 0x0A, "v": 0x0B, "f": 0x0C,
        "r": 0x0D, "e": 0x1B, " ": 0x20, "\"": 0x22, "/": 0x2F, "\\": 0x5C, "N": 0x85, "_": 0xA0,
        "L": 0x2028, "P": 0x2029,
    ]

    static func decodeEscapes(_ text: String) -> String? {
        var out = String.UnicodeScalarView()
        var scalars = text.unicodeScalars.makeIterator()
        while let scalar = scalars.next() {
            guard scalar == "\\" else {
                out.append(scalar)
                continue
            }
            guard let escape = scalars.next() else { return nil }
            if let value = simpleEscapes[escape], let decoded = Unicode.Scalar(value) {
                out.append(decoded)
                continue
            }
            let digits: Int
            switch escape {
            case "x": digits = 2
            case "u": digits = 4
            case "U": digits = 8
            default: return nil
            }
            var hex = ""
            for _ in 0 ..< digits {
                guard let digit = scalars.next(), digit.properties.isASCIIHexDigit else { return nil }
                hex.unicodeScalars.append(digit)
            }
            guard let value = UInt32(hex, radix: 16), let decoded = Unicode.Scalar(value) else { return nil }
            out.append(decoded)
        }
        return String(out)
    }

    // MARK: Flow collections (skipped)

    /// Skips a `[…]` or `{…}` value of a key Glint does not use, across as
    /// many lines as it takes to close.
    private func skipFlow(_ inline: Substring, at index: inout Int) -> Result<Void, VoiceRejection> {
        var depth = 0
        var quote: Character?
        var text = String(inline)
        while true {
            for character in text {
                if let open = quote {
                    if character == open { quote = nil }
                    continue
                }
                switch character {
                case "\"", "'": quote = character
                case "[", "{": depth += 1
                case "]", "}": depth -= 1
                default: break
                }
            }
            if depth <= 0 { return .success(()) }
            guard index < lines.count else { return .failure(.unsupportedValue(key: key)) }
            text = lines[index]
            index += 1
        }
    }

    // MARK: Blocks

    private enum Chomping { case strip, clip, keep }

    /// A `|` (literal) or `>` (folded) block: its header's indicators, then
    /// every following line that is blank or indented at least as far as the
    /// first line with text (or the explicit indentation indicator).
    private func readBlock(_ header: Substring, at index: inout Int) -> Result<String, VoiceRejection> {
        let literal = header.first == "|"
        var chomping = Chomping.clip
        var explicitIndent: Int?
        var rest = header.dropFirst()
        var seenChomp = false
        while let indicator = rest.first, indicator != " ", indicator != "\t", indicator != "#" {
            switch indicator {
            case "-", "+":
                guard !seenChomp else { return .failure(.unsupportedValue(key: key)) }
                seenChomp = true
                chomping = indicator == "-" ? .strip : .keep
            case "1" ... "9":
                guard explicitIndent == nil, let digit = indicator.wholeNumberValue else {
                    return .failure(.unsupportedValue(key: key))
                }
                explicitIndent = digit
            default:
                return .failure(.unsupportedValue(key: key))
            }
            rest = rest.dropFirst()
        }
        let comment = VoiceDocument.trimmingLeadingSpace(rest)
        guard comment.isEmpty || (comment.hasPrefix("#") && rest.first != "#") else {
            return .failure(.unsupportedValue(key: key))
        }

        var raw: [String] = []
        var indent = explicitIndent
        while index < lines.count {
            let line = lines[index]
            let spaces = line.prefix { $0 == " " }.count
            if line.allSatisfy({ $0 == " " }) {
                raw.append(line)
                index += 1
                continue
            }
            if indent == nil {
                guard spaces >= 1 else { break }
                indent = spaces
            }
            guard let required = indent, spaces >= required else { break }
            raw.append(line)
            index += 1
        }
        let margin = indent ?? 0
        var content = raw.map { $0.count > margin ? String($0.dropFirst(margin)) : "" }
        var trailing = 0
        while content.last == "" {
            content.removeLast()
            trailing += 1
        }
        let joined = literal ? content.joined(separator: "\n") : Self.foldBlock(content)
        switch chomping {
        case .strip:
            return .success(joined)
        case .clip:
            return .success(joined.isEmpty ? "" : joined + "\n")
        case .keep:
            return .success(joined + String(repeating: "\n", count: (joined.isEmpty ? 0 : 1) + trailing))
        }
    }

    /// A folded block's lines: a break between two lines of text is a space;
    /// a blank line is a break; lines indented further, and the breaks
    /// around them, are kept as they are.
    private static func foldBlock(_ lines: [String]) -> String {
        var value = ""
        var previousWasMoreIndented: Bool?
        var blanks = 0
        for line in lines {
            if line.isEmpty {
                blanks += 1
                continue
            }
            let moreIndented = line.hasPrefix(" ") || line.hasPrefix("\t")
            if let previous = previousWasMoreIndented {
                let folds = !previous && !moreIndented
                if blanks > 0 {
                    value += String(repeating: "\n", count: folds ? blanks : blanks + 1)
                } else {
                    value += folds ? " " : "\n"
                }
            } else {
                value += String(repeating: "\n", count: blanks)
            }
            value += line
            blanks = 0
            previousWasMoreIndented = moreIndented
        }
        return value
    }
}
