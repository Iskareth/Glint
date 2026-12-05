//  MemoryNote.swift — one memory as the file it is in the user's folder (M9
//  lane M, PLAN §3.10; THREAT-MODEL T32, T34).
//
//  One Markdown note per memory, written once and never edited by Glint
//  afterwards (the owner, 2026-10-23: create-only). Its properties are
//  Obsidian's YAML frontmatter, emitted by the tiny writer below and nothing
//  else — double-quoted strings, lists of them, one date — because every
//  string in it has passed `MemoryName` or is a UUID:
//
//      ---
//      glint-id: "0E3F5C2A-6B1D-4F7A-9C2E-1A2B3C4D5E6F"
//      created: 2026-10-23T14:05:00
//      source: "Mail"
//      people:
//        - "[[Ada Lovelace]]"
//      projects: []
//      topics:
//        - "[[Hiring]]"
//      tags:
//        - glint/memory
//      ---
//      Ada wants the Q3 budget review moved to Monday\. …
//
//      People: [[Ada Lovelace]] · Topics: [[Hiring]]
//
//  The body is escaped (`MemoryMarkdown`); the links are repeated in a plain
//  last line so Obsidian's graph joins them whether or not it reads links in
//  properties (groundwork §2, UNVERIFIED — OWNER-CHECKS item 473). Glint
//  creates no note for a person, a project or a topic (the owner,
//  2026-10-23): a link joins a note the user already has, or stays a link
//  Obsidian offers to create.
//
//  **The title is the file name** (`MemoryFileName`), not a property, so a
//  rename in Obsidian renames the memory; `glint-id` is what names it
//  everywhere else (`SendManifest.memoryIDs`, the ledger, the tombstones).
//
//  Reading a note back (`parse`) is for Glint's own notes, which the user may
//  have edited in Obsidian since: unknown properties are ignored, a link
//  that no longer passes `MemoryName` is dropped, and a file holding a hidden
//  character anywhere is **refused**, never cleaned (T15's rule: in Obsidian
//  the user cannot see it either).

import Foundation

public struct MemoryNote: Sendable, Equatable {
    public let id: UUID
    public let created: Date
    /// The app the answer was for — its name only, never the window's title,
    /// which is often an email's subject (groundwork §2). `nil` when the
    /// name would not be a clean one-line string.
    public let source: String?
    public let title: String
    /// The note's words, as the card showed them: plain text, unescaped.
    public let body: String
    public let people: [String]
    public let projects: [String]
    public let topics: [String]

    /// Made only from a draft the card validated (`MemoryDraft.Card`), so
    /// every name in it has passed `MemoryName`.
    init(id: UUID, created: Date, source: String?, title: String, body: String,
         people: [String], projects: [String], topics: [String])
    {
        self.id = id
        self.created = created
        self.source = source.flatMap(Self.cleanSource)
        self.title = title
        self.body = body
        self.people = people
        self.projects = projects
        self.topics = topics
    }

    /// The tag every Glint note carries: a nested tag, valid by Obsidian's
    /// rules (letters, `/`, at least one non-digit).
    public static let tag = "glint/memory"

    // MARK: - Writing

    /// The file's bytes, UTF-8, with `created` in `timeZone`'s local time.
    public func rendered(timeZone: TimeZone) -> Data {
        var lines = ["---"]
        lines.append("glint-id: \(Self.quoted(id.uuidString))")
        lines.append("created: \(MemoryDate.dateTime(created, in: timeZone))")
        if let source { lines.append("source: \(Self.quoted(source))") }
        for (key, names) in [("people", people), ("projects", projects), ("topics", topics)] {
            lines += Self.linkList(key, names)
        }
        lines += ["tags:", "  - \(Self.tag)", "---"]
        var text = lines.joined(separator: "\n") + "\n" + MemoryMarkdown.escaped(body) + "\n"
        if let links = linksLine { text += "\n" + links + "\n" }
        return Data(text.utf8)
    }

    /// `People: [[Ada Lovelace]] · Topics: [[Hiring]]` — the kinds that have
    /// links, in that order; nil with none.
    var linksLine: String? {
        let parts = [("People", people), ("Projects", projects), ("Topics", topics)]
            .filter { !$0.1.isEmpty }
            .map { label, names in "\(label): " + names.map { "[[\($0)]]" }.joined(separator: ", ") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func linkList(_ key: String, _ names: [String]) -> [String] {
        guard !names.isEmpty else { return ["\(key): []"] }
        return ["\(key):"] + names.map { "  - " + quoted("[[\($0)]]") }
    }

    /// A YAML double-quoted string. Every string here has already refused
    /// newlines and control characters; `\` and `"` are escaped all the
    /// same, so the writer is safe on its own.
    static func quoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// An app's name, kept only when it is one clean line.
    static func cleanSource(_ name: String) -> String? {
        let trimmed = MemoryName.normalised(name)
        guard !trimmed.isEmpty, trimmed.count <= 80, !InvisibleCharacters.containsHidden(trimmed),
              !trimmed.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }
        return trimmed
    }

    // MARK: - Reading

    /// A note read back from the folder: what retrieval and Settings ›
    /// Memory need of it. The title is the file's, from its name.
    public struct Read: Sendable, Equatable {
        public let id: UUID
        public let created: Date?
        public let source: String?
        /// The words, unescaped, without Glint's links line.
        public let body: String
        public let people: [String]
        public let projects: [String]
        public let topics: [String]
    }

    /// Why a file in the folder is not a note Glint will use.
    public enum ReadProblem: Error, Sendable, Equatable {
        /// Not UTF-8 text.
        case notText
        /// A hidden character anywhere in it (T15).
        case hiddenCharacters
        /// No frontmatter, or one that never closes.
        case noProperties
        /// No `glint-id`, or one that is not a UUID: not a Glint note.
        case noGlintID
    }

    public static func parse(_ data: Data) -> Result<Read, ReadProblem> {
        guard let decoded = String(data: data, encoding: .utf8) else { return .failure(.notText) }
        // Line endings a Git checkout or another editor may have changed; a
        // lone carriage return stays, and is refused below as hidden.
        let text = decoded.replacingOccurrences(of: "\r\n", with: "\n")
        guard !InvisibleCharacters.containsHidden(text) else { return .failure(.hiddenCharacters) }
        var lines = text.components(separatedBy: "\n")
        if lines.first == "\u{FEFF}---" { lines[0] = "---" }
        guard lines.first == "---", let close = lines.dropFirst().firstIndex(of: "---") else {
            return .failure(.noProperties)
        }
        let properties = Properties(Array(lines[1 ..< close]))
        guard let id = properties.scalar("glint-id").flatMap({ UUID(uuidString: $0) }) else {
            return .failure(.noGlintID)
        }
        var body = Array(lines[(close + 1)...])
        while let last = body.last, last.trimmingCharacters(in: .whitespaces).isEmpty { body.removeLast() }
        if let last = body.last, Self.isLinksLine(last) {
            body.removeLast()
        }
        let words = MemoryMarkdown.unescaped(body.joined(separator: "\n"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return .success(Read(
            id: id,
            created: properties.scalar("created").flatMap(MemoryDate.parse),
            source: properties.scalar("source").flatMap(cleanSource),
            body: words,
            people: MemoryName.links(properties.links("people")),
            projects: MemoryName.links(properties.links("projects")),
            topics: MemoryName.links(properties.links("topics"))
        ))
    }

    /// The links line Glint writes last: `People: [[…` and so on.
    static func isLinksLine(_ line: String) -> Bool {
        ["People: [[", "Projects: [[", "Topics: [["].contains { line.hasPrefix($0) }
    }

    /// The few shapes of YAML a Glint note's properties take, read
    /// leniently: Obsidian's property editor may rewrite them, and the user
    /// may add their own, which are ignored.
    struct Properties {
        private var scalars: [String: String] = [:]
        private var lists: [String: [String]] = [:]

        init(_ lines: [String]) {
            var currentList: String?
            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("- "), let key = currentList {
                    lists[key, default: []].append(Self.unquoted(String(trimmed.dropFirst(2))))
                    continue
                }
                currentList = nil
                guard !line.hasPrefix(" "), let colon = line.firstIndex(of: ":") else { continue }
                let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                if value.isEmpty {
                    currentList = key
                    lists[key] = []
                } else if value.hasPrefix("["), value.hasSuffix("]"), !value.hasPrefix("[[") {
                    let inner = value.dropFirst().dropLast()
                    lists[key] = inner.split(separator: ",").map {
                        Self.unquoted($0.trimmingCharacters(in: .whitespaces))
                    }.filter { !$0.isEmpty }
                } else {
                    scalars[key] = Self.unquoted(value)
                }
            }
        }

        func scalar(_ key: String) -> String? { scalars[key] }

        /// A list of links, each `"[[Name]]"`, `[[Name]]` or a bare name.
        func links(_ key: String) -> [String] {
            (lists[key] ?? []).map { item in
                var name = item
                if name.hasPrefix("[["), name.hasSuffix("]]") { name = String(name.dropFirst(2).dropLast(2)) }
                return name
            }
        }

        static func unquoted(_ value: String) -> String {
            guard value.count >= 2 else { return value }
            if value.hasPrefix("\""), value.hasSuffix("\"") {
                return String(value.dropFirst().dropLast())
                    .replacingOccurrences(of: "\\\"", with: "\"")
                    .replacingOccurrences(of: "\\\\", with: "\\")
            }
            if value.hasPrefix("'"), value.hasSuffix("'") {
                return String(value.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
            }
            return value
        }
    }
}

/// A memory's file name: `2026-10-23 Q3 budget with Ada.md`, and the names
/// tried after it when that one is taken.
public enum MemoryFileName {
    public static let fileExtension = "md"
    /// How many names a write tries before it gives up: the title, then
    /// ` 2` to ` 99`.
    public static let maxAttempts = 99

    /// The names to try, in order: `<date> <title>.md`, then `<date>
    /// <title> 2.md` and on. `title` must have passed `MemoryName.title`.
    public static func candidates(title: String, created: Date, timeZone: TimeZone) -> [String] {
        let stem = MemoryDate.day(created, in: timeZone) + " " + title
        return (1 ... maxAttempts).map { attempt in
            attempt == 1 ? "\(stem).\(fileExtension)" : "\(stem) \(attempt).\(fileExtension)"
        }
    }

    /// Whether a file name holds what nobody sees, or breaks a line:
    /// anything `InvisibleCharacters` refuses, a tab, or a line break of any
    /// kind. A note's name is its title — what the `<memory title=…>`
    /// attribute sends and the lists show — and Obsidian's rename or a
    /// collaborator in a shared vault (T32) can put such characters there,
    /// where the check of the file's bytes never looks. So a note under such
    /// a name is refused as one whose words hide characters is
    /// (`MemoryStore.read`; lane M's review, finding 1). The joiners scripts
    /// and emoji need pass, as they do in a body.
    public static func hidesCharacters(_ fileName: String) -> Bool {
        InvisibleCharacters.containsHidden(fileName)
            || fileName.unicodeScalars.contains("\t")
            || fileName.contains(where: \.isNewline)
    }

    /// What Settings › Memory and the in-panel list call a note: its file
    /// name without `.md` and without the date Glint put in front of it.
    public static func title(of fileName: String) -> String {
        var stem = fileName
        if stem.hasSuffix("." + fileExtension) { stem = String(stem.dropLast(fileExtension.count + 1)) }
        if stem.count > 11, MemoryDate.parseDay(String(stem.prefix(10))) != nil,
           stem[stem.index(stem.startIndex, offsetBy: 10)] == " "
        {
            stem = String(stem.dropFirst(11))
        }
        return stem
    }
}

/// Dates as a note writes them: local time, no zone, the forms Obsidian's
/// Date and Date & time properties take.
enum MemoryDate {
    static func day(_ date: Date, in timeZone: TimeZone) -> String {
        let parts = components(date, timeZone)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func dateTime(_ date: Date, in timeZone: TimeZone) -> String {
        let parts = components(date, timeZone)
        return day(date, in: timeZone)
            + String(format: "T%02d:%02d:%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    /// `2026-10-23T14:05:00` or `2026-10-23`, in the current time zone.
    static func parse(_ text: String) -> Date? {
        let pieces = text.split(separator: "T", maxSplits: 1).map(String.init)
        guard let first = pieces.first, var parts = parseDayComponents(first) else { return nil }
        if pieces.count == 2 {
            let time = pieces[1].split(separator: ":").compactMap { Int($0) }
            guard time.count == 3 else { return nil }
            parts.hour = time[0]
            parts.minute = time[1]
            parts.second = time[2]
        }
        return calendar(.current).date(from: parts)
    }

    static func parseDay(_ text: String) -> Date? {
        parseDayComponents(text).flatMap { calendar(.current).date(from: $0) }
    }

    private static func parseDayComponents(_ text: String) -> DateComponents? {
        let numbers = text.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard numbers.count == 3, let year = numbers[0], let month = numbers[1], let day = numbers[2],
              text.count == 10, (1 ... 12).contains(month), (1 ... 31).contains(day)
        else { return nil }
        return DateComponents(year: year, month: month, day: day)
    }

    private static func components(_ date: Date, _ timeZone: TimeZone) -> DateComponents {
        calendar(timeZone).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
