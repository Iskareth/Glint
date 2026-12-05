//  ActTitle.swift — a held call's preview, named (typed acts, 2026-11; the act
//  conversation, the build spec §5; DESIGN decision 262).
//
//  The title is a question Glint makes from names it holds, never the model's
//  prose: four rows for the tools the owner uses most, which bind nothing, and
//  otherwise the tool's own name. The where-line says the connection, the place
//  and that it goes as the user. The place is a display: every leaf is on the
//  card as well, this one among them — drawn first of the fixed lines.
//
//  **The place comes only from where the call goes** (the review's AC-WHERE;
//  DESIGN decision 270): a known connection's destination keys — Linear's
//  `team` or `teamId`, Slack's `channel_id`, a key directly under Notion's
//  `parent` — and exactly one of them. Never a key that merely sounds like a
//  place: a page's `Project` property, a `project` beside the team, a
//  `channel` beside `channel_id` — any of which Claude, or a selection
//  steering it, can write and sort first. Otherwise the connection alone.

import Foundation
import GlintCore

public enum ActTitle {
    /// `Create a Linear issue?`, `Use create_event in Google Calendar?`. A
    /// `save_issue` holding an `id` updates: on Linear that key turns create
    /// into update (F5).
    public static func title(toolPart: String, connection: String, hasID: Bool) -> String {
        switch (toolPart, connection) {
        case ("save_issue", "Linear"): hasID ? "Update a Linear issue?" : "Create a Linear issue?"
        case ("notion-create-pages", "Notion"): "Create a Notion page?"
        case ("slack_send_message", "Slack"): "Send a Slack message?"
        case ("slack_send_message_draft", "Slack"): "Draft a Slack message?"
        default: "Use \(toolPart) in \(connection)?"
        }
    }

    /// The place the where-line names: the call's one destination leaf
    /// (`destinations`), as text, when it is one short line or a number — or
    /// nil, and the where-line names the connection alone: for a connection
    /// Glint knows no destination of, for a call that names none, and for one
    /// that names two (`team` and `teamId`: which the vendor takes is not
    /// Glint's to say). The card draws every destination leaf first of its
    /// fixed lines whatever this says.
    public static func place(in binding: ActBinding) -> String? {
        let found = destinations(in: binding)
        guard found.count == 1, let value = binding.fields.first(where: { $0.path == found[0] })?.frozenValue,
              isShortValue(value)
        else { return nil }
        return Copy.Act.literal(value)
    }

    /// `Linear · ENG · as you`.
    public static func whereLine(connection: String, place: String?) -> String {
        [connection, place, "as you"].compactMap { $0 }.joined(separator: Copy.separator)
    }

    // MARK: Where a call goes

    /// The fixed leaves at the call's destination keys (`isDestination`), in
    /// the binding's order.
    public static func destinations(in binding: ActBinding) -> [ActFieldPath] {
        binding.fields.compactMap { field in
            field.frozenValue != nil && isDestination(field.path, serverName: binding.serverName) ? field.path : nil
        }
    }

    /// Whether `path` is where a call to `serverName` goes, by that
    /// connection's own keys, exactly — the fields the known tables send to
    /// (`ActKnownTable`): Linear's top-level `team` or `teamId`, Slack's
    /// top-level `channel_id`, and any key directly under Notion's top-level
    /// `parent` but its `type` (`parent.page_id`, `parent.data_source_id`).
    /// Nothing else, and nothing under any other connection, is a destination.
    public static func isDestination(_ path: ActFieldPath, serverName: String) -> Bool {
        let keys = path.components.map { component -> String? in
            if case let .key(name) = component { name } else { nil }
        }
        switch serverName {
        case ActKnownTable.linearSaveIssueCreate.serverName:
            return keys == ["team"] || keys == ["teamId"]
        case ActKnownTable.slackSendMessage.serverName:
            return keys == ["channel_id"]
        case ActKnownTable.notionCreatePagesDraft.serverName:
            guard keys.count == 2, keys[0] == "parent", let key = keys[1] else { return false }
            return key != "type"
        default:
            return false
        }
    }

    /// The longest place, in Unicode scalars. A longer value is words.
    static let longestValueScalars = 128

    /// One short line: not empty, no line break, at most `longestValueScalars`.
    static func isOneShortLine(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.count <= longestValueScalars && !text.contains(where: \.isNewline)
    }

    /// A value the where-line can name: one short line, or a number.
    static func isShortValue(_ value: JSONValue) -> Bool {
        switch value {
        case let .string(text): isOneShortLine(text)
        case .int: true
        default: false
        }
    }

    /// The words of a key, lower-cased: split at `_`, `-`, `.` and spaces, and
    /// where case turns from lower to upper (`teamId` → team, id) — GlintCore's
    /// own split of a field's name.
    static func keyWords(of name: String) -> [String] {
        var words: [String] = []
        var current: [Character] = []
        let characters = Array(name)
        func flush() {
            if !current.isEmpty { words.append(String(current).lowercased()) }
            current = []
        }
        for (index, character) in characters.enumerated() {
            if "_-. ".contains(character) {
                flush()
                continue
            }
            if character.isUppercase, let previous = current.last {
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                if previous.isLowercase || previous.isNumber || (previous.isUppercase && next?.isLowercase == true) {
                    flush()
                }
            }
            current.append(character)
        }
        flush()
        return words
    }
}
