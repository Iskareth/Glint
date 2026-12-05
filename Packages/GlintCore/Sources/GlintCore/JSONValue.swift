//  JSONValue.swift — one JSON value, as a Sendable Swift value.
//
//  The JSON-RPC client hands what it decodes across actors — from the
//  connection that read a line to the engine that acts on it — and
//  `[String: Any]` is not `Sendable`. This is the smallest type that is, and
//  that keeps what the wire said exactly: `1` and `1.0` stay different, and a
//  boolean is never a number.
//
//  Both distinctions are load-bearing. A request id is echoed with the JSON
//  type it arrived with (`RequestId` is `string | int64`, codex 0.155.1
//  `RequestId.json`), and the server's own decoder (serde, INFERRED from the
//  schema's `format: int64` / `uint32` fields) rejects `1.0` where an integer
//  is expected — so an integer must be written as one.
//
//  Decoding goes through `JSONSerialization`, like `StreamJSONParser`: it
//  degrades rather than throws, and it refuses pathological nesting rather
//  than recursing into it. Encoding is written out by hand, because
//  `JSONSerialization` raises an Objective-C exception — which Swift cannot
//  catch — on a non-finite number, writes `0.1` as `0.10000000000000001`, and
//  escapes every `/` in a method name. Here a non-finite number is `nil`,
//  numbers print shortest-exact, keys are sorted, and the output is always
//  one line: every control character in a string is escaped, so nothing a
//  string carries can end the line early.
//
//  In GlintCore since M8's seam for lanes B and C (it was GlintEngines'
//  since M4): an act binding's frozen values are JSON literals that
//  `actions.json` stores (`ActField`), the Review card in GlintUI shows, and
//  the act session in GlintEngines sends — one type in three modules, so it
//  lives where all three can name it (ARCHITECTURE §2). Nothing in it
//  changed with the move but `init?(foundation:)`, now public, so
//  `ActionsFile` can read a frozen value from what `JSONSerialization` parsed.

import Foundation

public enum JSONValue: Sendable, Hashable {
    case null
    case bool(Bool)
    /// An integer on the wire: digits with no fraction and no exponent.
    case int(Int64)
    /// Any other number: `1.5`, `1.0`, `1e3`, or an integer too large for
    /// `Int64`.
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])
}

// MARK: - Reading

public extension JSONValue {
    /// Parses one JSON text — an object, an array or a bare value. `nil` for
    /// anything that is not valid JSON, including invalid UTF-8 and a lone
    /// surrogate escape.
    init?(parsing data: Data) {
        guard let parsed = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let value = JSONValue(foundation: parsed)
        else { return nil }
        self = value
    }

    init?(parsing text: String) {
        self.init(parsing: Data(text.utf8))
    }

    /// From what `JSONSerialization` returns. `nil` for anything it would not
    /// return, so a caller cannot smuggle in a non-JSON object.
    init?(foundation any: Any) {
        switch any {
        case is NSNull:
            self = .null
        case let string as String:
            self = .string(string)
        case let number as NSNumber:
            self = JSONValue(number: number)
        case let array as [Any]:
            var values: [JSONValue] = []
            values.reserveCapacity(array.count)
            for element in array {
                guard let value = JSONValue(foundation: element) else { return nil }
                values.append(value)
            }
            self = .array(values)
        case let dictionary as [String: Any]:
            var values: [String: JSONValue] = [:]
            values.reserveCapacity(dictionary.count)
            for (key, element) in dictionary {
                guard let value = JSONValue(foundation: element) else { return nil }
                values[key] = value
            }
            self = .object(values)
        default:
            return nil
        }
    }

    private init(number: NSNumber) {
        // `true` and `1` are both NSNumbers; only the CFBoolean singleton is
        // a boolean. Without this a decoder would read `1` as `true`.
        if CFGetTypeID(number) == CFBooleanGetTypeID() {
            self = .bool(number.boolValue)
            return
        }
        // `JSONSerialization` stores `1` as a signed integer (`q`), an integer
        // above `Int64.max` as an unsigned one (`Q`, whose `int64Value`
        // wraps), and `1.0`, `1e3` or an integer past `UInt64` as a
        // floating-point or decimal number (measured, 2026-10-05).
        if number is NSDecimalNumber || CFNumberIsFloatType(number) {
            self = .double(number.doubleValue)
        } else if String(cString: number.objCType) == "Q" {
            self = number.uint64Value <= UInt64(Int64.max)
                ? .int(Int64(number.uint64Value)) : .double(number.doubleValue)
        } else {
            self = .int(number.int64Value)
        }
    }
}

// MARK: - Looking inside

public extension JSONValue {
    /// The member `key` of an object; `nil` if this is not an object or has
    /// no such member. An explicit `null` member is `.null`, not `nil`.
    subscript(key: String) -> JSONValue? {
        guard case let .object(members) = self else { return nil }
        return members[key]
    }

    var stringValue: String? {
        if case let .string(value) = self { value } else { nil }
    }

    var boolValue: Bool? {
        if case let .bool(value) = self { value } else { nil }
    }

    /// An integer, and only an integer: `1.0` is not one (see the file
    /// header).
    var intValue: Int64? {
        if case let .int(value) = self { value } else { nil }
    }

    /// Any number, integer or not.
    var doubleValue: Double? {
        switch self {
        case let .int(value): Double(value)
        case let .double(value): value
        default: nil
        }
    }

    var arrayValue: [JSONValue]? {
        if case let .array(value) = self { value } else { nil }
    }

    var objectValue: [String: JSONValue]? {
        if case let .object(value) = self { value } else { nil }
    }

    var isNull: Bool {
        if case .null = self { true } else { false }
    }
}

// MARK: - Writing

public extension JSONValue {
    /// Compact JSON on one line, keys sorted. `nil` only if a number is NaN
    /// or infinite, which JSON cannot express.
    func encoded() -> String? {
        var output = ""
        guard write(into: &output) else { return nil }
        return output
    }

    private func write(into output: inout String) -> Bool {
        switch self {
        case .null:
            output += "null"
        case let .bool(value):
            output += value ? "true" : "false"
        case let .int(value):
            output += String(value)
        case let .double(value):
            guard value.isFinite else { return false }
            // Swift's description is the shortest text that reads back as the
            // same double, and is valid JSON for every finite value:
            // `1.0`, `0.1`, `1e-05`, `1e+20`.
            output += String(describing: value)
        case let .string(value):
            Self.writeString(value, into: &output)
        case let .array(values):
            output += "["
            for (index, value) in values.enumerated() {
                if index > 0 { output += "," }
                guard value.write(into: &output) else { return false }
            }
            output += "]"
        case let .object(members):
            output += "{"
            for (index, key) in members.keys.sorted().enumerated() {
                if index > 0 { output += "," }
                Self.writeString(key, into: &output)
                output += ":"
                guard let value = members[key], value.write(into: &output) else { return false }
            }
            output += "}"
        }
        return true
    }

    private static func writeString(_ string: String, into output: inout String) {
        output += "\""
        // Nothing to escape — every base64 payload, a screenshot's data URL
        // of several megabytes among them — goes in whole, rather than as
        // millions of single-scalar appends on the engine's actor. The bytes
        // are the same either way.
        if !string.utf8.contains(where: { $0 < 0x20 || $0 == 0x22 || $0 == 0x5C }) {
            output += string
            output += "\""
            return
        }
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": output += "\\\""
            case "\\": output += "\\\\"
            case "\n": output += "\\n"
            case "\r": output += "\\r"
            case "\t": output += "\\t"
            case "\u{08}": output += "\\b"
            case "\u{0C}": output += "\\f"
            default:
                if scalar.value < 0x20 {
                    let hex = String(scalar.value, radix: 16)
                    output += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    output.unicodeScalars.append(scalar)
                }
            }
        }
        output += "\""
    }
}

// MARK: - Literals, so a request's params read like the wire

extension JSONValue: ExpressibleByNilLiteral {
    public init(nilLiteral _: ()) { self = .null }
}

extension JSONValue: ExpressibleByBooleanLiteral {
    public init(booleanLiteral value: Bool) { self = .bool(value) }
}

extension JSONValue: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int64) { self = .int(value) }
}

extension JSONValue: ExpressibleByFloatLiteral {
    public init(floatLiteral value: Double) { self = .double(value) }
}

extension JSONValue: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
}

extension JSONValue: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
}

extension JSONValue: ExpressibleByDictionaryLiteral {
    /// A repeated key keeps its last value, as a JSON reader would.
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        var members: [String: JSONValue] = [:]
        for (key, value) in elements { members[key] = value }
        self = .object(members)
    }
}
