//  ActValues.swift — the model-filled strings of one act, and how the values
//  turn's reply becomes them (M8 design §0 step 1; S6, P7).
//
//  The values turn is the only model that sees the selection, and it never
//  sees a tool: it runs on the Read-mode process, a first turn in a fresh
//  conversation (`PromptBuilder.actValuesRequest`), and returns exactly one
//  JSON object whose keys are exactly the model-filled fields' names and
//  whose every value is a string — optionally inside one ```json fence with
//  nothing else around it. Anything else is refused, never repaired:
//
//    - a duplicate key, of which `JSONSerialization` would keep one silently
//      (the first, measured on macOS 15.7.7 on 2026-10-28 and 2026-10-29 —
//      jq and Python keep the last) — so the object's top-level keys are
//      scanned off the reply's own bytes first, each decoded and compared
//      byte for byte:
//      `"title"` is `title`, and two keys Swift's own `==` calls equal
//      (canonically equivalent) but whose bytes differ are two keys;
//    - a key missing, one more, or one in another case;
//    - a value that is not a string;
//    - a value over its field's cap, or all of them over 20,000 scalars
//      together (F4, S13, P8).
//
//  The parse never goes through a Swift `[String: Any]`: bridging one merges
//  keys Swift calls equal, which is exactly what the scanner must see.
//
//  The strings then go through the sanitiser (`ActSanitiser`), onto the card,
//  and — after ⌘⏎ or auto — into the card's complete object
//  (`ActBinding.input(with:)`). They are content: `.private` in every log,
//  never on disk.

import Foundation

/// The model-filled strings of one act, by field.
public struct ActValues: Sendable, Equatable {
    public private(set) var strings: [ActFieldPath: String]

    public init(_ strings: [ActFieldPath: String] = [:]) {
        self.strings = strings
    }

    /// One field's value; the card writes through it as the user edits.
    public subscript(path: ActFieldPath) -> String? {
        get { strings[path] }
        set { strings[path] = newValue }
    }

    /// All values together, in Unicode scalars: what the 20,000-scalar cap
    /// counts (S13, P8; GlintEngines' `ActRules.modelFilledScalarCap`).
    public var scalarCount: Int {
        strings.values.reduce(0) { $0 + $1.unicodeScalars.count }
    }
}

/// Why the values turn's reply was refused. Nothing of the reply is kept.
public enum ActValuesRefusal: Error, Sendable, Equatable {
    /// Not exactly one JSON object, optionally in one ```json fence with
    /// nothing else around it.
    case notOneObject
    /// A key appears twice.
    case duplicateKey
    /// The keys are not exactly the binding's model-filled names.
    case wrongKeys
    /// A value is not a string.
    case notAString
    /// Over a field's cap, or over 20,000 scalars together — or a reply too
    /// long to read at all: refused, never cut (F4, S13).
    case overCap
}

public enum ActValuesParser {
    /// The longest reply read at all, in UTF-8 bytes: room for 20,000
    /// scalars written as `\uXXXX` escapes and the keys around them, and no
    /// more.
    public static let maxReplyBytes = 256 * 1024

    /// The values in the values turn's whole reply, for `binding`'s
    /// model-filled fields — or why not.
    public static func parse(_ reply: String, binding: ActBinding) -> Result<ActValues, ActValuesRefusal> {
        guard reply.utf8.count <= maxReplyBytes else { return .failure(.overCap) }
        guard let body = unfenced(reply) else { return .failure(.notOneObject) }
        let bytes = Array(body.utf8)
        // Foundation says whether it is one valid JSON object; it is never
        // asked for the object's keys (see the file header).
        guard let parsed = try? JSONSerialization.jsonObject(with: Data(bytes), options: []),
              parsed is NSDictionary,
              let members = topLevelMembers(bytes)
        else { return .failure(.notOneObject) }

        var seen: Set<[UInt8]> = []
        for member in members where !seen.insert(Array(member.key.utf8)).inserted {
            return .failure(.duplicateKey)
        }

        var byName: [[UInt8]: ActFieldPath] = [:]
        for path in binding.modelFilledPaths {
            guard let name = path.placeholder else { return .failure(.wrongKeys) }
            byName[Array(name.utf8)] = path
        }
        // As many keys as names, none twice, each a name: exactly the names.
        guard members.count == byName.count else { return .failure(.wrongKeys) }
        var values = ActValues()
        for member in members {
            guard let path = byName[Array(member.key.utf8)] else { return .failure(.wrongKeys) }
            guard let text = decodedString(member.value) else { return .failure(.notAString) }
            values[path] = text
        }
        guard ActFields.capsHit(values, binding: binding).isEmpty else { return .failure(.overCap) }
        return .success(values)
    }

    // MARK: - The fence

    /// The reply without the whitespace around it and without its one
    /// ```json fence, if it has one — `nil` for a fence of any other kind or
    /// anything outside the one. (A second fence inside cannot be one JSON
    /// object around it; a ``` inside a string value is the model's text.)
    static func unfenced(_ reply: String) -> String? {
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return trimmed }
        let lines = trimmed.components(separatedBy: "\n").map { line in
            line.hasSuffix("\r") ? String(line.dropLast()) : line
        }
        guard lines.count >= 3,
              lines.first?.trimmingCharacters(in: .whitespaces) == "```json",
              lines.last?.trimmingCharacters(in: .whitespaces) == "```"
        else { return nil }
        return lines.dropFirst().dropLast().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - The scanner

    /// One top-level member: its key, decoded, and its value's raw bytes.
    struct Member {
        let key: String
        let value: ArraySlice<UInt8>
        let isString: Bool
    }

    /// The top-level members of the one object `bytes` holds, in order —
    /// `nil` if `bytes` is not one object with nothing after it. Called only
    /// on text Foundation has already read as one valid object, so it tracks
    /// strings and nesting and nothing more.
    static func topLevelMembers(_ bytes: [UInt8]) -> [Member]? {
        var index = 0
        func skipSpace() {
            while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) {
                index += 1
            }
        }
        skipSpace()
        guard index < bytes.count, bytes[index] == UInt8(ascii: "{") else { return nil }
        index += 1
        skipSpace()
        var members: [Member] = []
        if index < bytes.count, bytes[index] == UInt8(ascii: "}") {
            index += 1
        } else {
            while true {
                guard index < bytes.count, bytes[index] == UInt8(ascii: "\""),
                      let keyEnd = stringEnd(bytes, from: index),
                      let key = decodedString(bytes[index ..< keyEnd])
                else { return nil }
                index = keyEnd
                skipSpace()
                guard index < bytes.count, bytes[index] == UInt8(ascii: ":") else { return nil }
                index += 1
                skipSpace()
                guard index < bytes.count else { return nil }
                let isString = bytes[index] == UInt8(ascii: "\"")
                guard let valueEnd = isString ? stringEnd(bytes, from: index) : valueEnd(bytes, from: index) else {
                    return nil
                }
                members.append(Member(key: key, value: bytes[index ..< valueEnd], isString: isString))
                index = valueEnd
                skipSpace()
                guard index < bytes.count else { return nil }
                if bytes[index] == UInt8(ascii: ",") {
                    index += 1
                    skipSpace()
                    continue
                }
                guard bytes[index] == UInt8(ascii: "}") else { return nil }
                index += 1
                break
            }
        }
        skipSpace()
        return index == bytes.count ? members : nil
    }

    /// The index just past the string that opens at `start`.
    static func stringEnd(_ bytes: [UInt8], from start: Int) -> Int? {
        var index = start + 1
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: "\\"): index += 2
            case UInt8(ascii: "\""): return index + 1
            default: index += 1
            }
        }
        return nil
    }

    /// The index where the non-string value at `start` ends: the `,` or `}`
    /// that closes it at the object's own depth.
    static func valueEnd(_ bytes: [UInt8], from start: Int) -> Int? {
        var depth = 0
        var index = start
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: "\""):
                guard let end = stringEnd(bytes, from: index) else { return nil }
                index = end
                continue
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                depth += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                if depth == 0 { return index }
                depth -= 1
            case UInt8(ascii: ","):
                if depth == 0 { return index }
            default:
                break
            }
            index += 1
        }
        return nil
    }

    /// A JSON string token, decoded by Foundation as a lone fragment — never
    /// inside a dictionary.
    static func decodedString(_ token: ArraySlice<UInt8>) -> String? {
        (try? JSONSerialization.jsonObject(with: Data(token), options: [.fragmentsAllowed])) as? String
    }
}
