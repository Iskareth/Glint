//  JSONValueTests.swift — the JSON value the JSON-RPC client carries across
//  actors: that it keeps what the wire said, and writes one honest line.

import Foundation
import Testing
@testable import GlintCore

@Suite("JSONValue: reading")
struct JSONValueReadingTests {
    @Test("a boolean is never a number, and a number is never a boolean")
    func booleansAndNumbers() {
        #expect(JSONValue(parsing: "true") == .bool(true))
        #expect(JSONValue(parsing: "false") == .bool(false))
        #expect(JSONValue(parsing: "1") == .int(1))
        #expect(JSONValue(parsing: "0") == .int(0))
        #expect(JSONValue(parsing: "1")?.boolValue == nil)
        #expect(JSONValue(parsing: "true")?.intValue == nil)
    }

    @Test("an integer is one only when the wire wrote it as one")
    func integersStayIntegers() {
        #expect(JSONValue(parsing: "-42") == .int(-42))
        #expect(JSONValue(parsing: "1.0") == .double(1.0))
        #expect(JSONValue(parsing: "1e2") == .double(100))
        #expect(JSONValue(parsing: "1.5") == .double(1.5))
        #expect(JSONValue(parsing: "1.0")?.intValue == nil)
        #expect(JSONValue(parsing: "1.0")?.doubleValue == 1.0)
        #expect(JSONValue(parsing: "7")?.doubleValue == 7.0)
    }

    @Test("the Int64 edges: max and min are integers; one past max is not, and does not wrap")
    func int64Edges() {
        #expect(JSONValue(parsing: "9223372036854775807") == .int(.max))
        #expect(JSONValue(parsing: "-9223372036854775808") == .int(.min))
        // `JSONSerialization` stores this as an unsigned 64-bit number whose
        // `int64Value` wraps to Int64.min: a wrapped id would answer someone
        // else's request.
        let pastMax = JSONValue(parsing: "9223372036854775808")
        #expect(pastMax?.intValue == nil)
        #expect(pastMax?.doubleValue == 9_223_372_036_854_775_808.0)
        #expect(JSONValue(parsing: "18446744073709551616")?.intValue == nil)
        #expect(JSONValue(parsing: "-9223372036854775809")?.intValue == nil)
    }

    @Test("objects, arrays, strings and null nest as written")
    func nesting() {
        let value = JSONValue(parsing: #"{"a":[1,"two",null,{"b":false}],"c":{},"d":"é😀\n"}"#)
        #expect(value == [
            "a": [1, "two", nil, ["b": false]],
            "c": .object([:]),
            "d": "é😀\n",
        ])
    }

    @Test("an explicit null member is .null; an absent one is nil")
    func nullVersusAbsent() {
        let value = JSONValue(parsing: #"{"present":null}"#)
        #expect(value?["present"] == .null)
        #expect(value?["present"]?.isNull == true)
        #expect(value?["absent"] == nil)
        #expect(JSONValue.string("not an object")["present"] == nil)
    }

    @Test("what is not JSON is nil: broken text, invalid UTF-8, a lone surrogate, runaway nesting")
    func notJSON() {
        #expect(JSONValue(parsing: "{oops") == nil)
        #expect(JSONValue(parsing: "") == nil)
        #expect(JSONValue(parsing: Data([0x22, 0xFF, 0x22])) == nil)
        #expect(JSONValue(parsing: #""\ud800""#) == nil)
        let deep = String(repeating: "[", count: 100_000) + String(repeating: "]", count: 100_000)
        #expect(JSONValue(parsing: deep) == nil)
    }

    @Test("bare values parse: the decoder, not the value, decides a line must be an object")
    func fragments() {
        #expect(JSONValue(parsing: #""text""#) == .string("text"))
        #expect(JSONValue(parsing: "null") == .null)
    }
}

@Suite("JSONValue: writing")
struct JSONValueWritingTests {
    @Test("compact, keys sorted, slashes not escaped")
    func compactAndSorted() {
        let value: JSONValue = ["method": "thread/start", "id": 1, "b": true, "a": nil]
        #expect(value.encoded() == #"{"a":null,"b":true,"id":1,"method":"thread/start"}"#)
    }

    @Test("numbers print exactly: an integer as one, a double shortest-exact")
    func numbers() {
        #expect(JSONValue.int(7).encoded() == "7")
        #expect(JSONValue.int(.min).encoded() == "-9223372036854775808")
        #expect(JSONValue.double(1.0).encoded() == "1.0")
        #expect(JSONValue.double(0.1).encoded() == "0.1")
        #expect(JSONValue.double(-0.5).encoded() == "-0.5")
        #expect(JSONValue.double(1e-7).encoded().flatMap { JSONValue(parsing: $0) } == .double(1e-7))
        #expect(JSONValue.double(1e300).encoded().flatMap { JSONValue(parsing: $0) } == .double(1e300))
    }

    @Test("a NaN or an infinity anywhere makes the whole value unencodable")
    func nonFinite() {
        #expect(JSONValue.double(.nan).encoded() == nil)
        #expect(JSONValue.double(.infinity).encoded() == nil)
        #expect(JSONValue(["ok": 1, "deep": [["x": .double(-.infinity)]]]).encoded() == nil)
    }

    @Test("every control character is escaped, so a string can never end the line")
    func controlCharacters() throws {
        var raw = ""
        for scalar in 0 ..< 0x20 {
            raw.unicodeScalars.append(try #require(Unicode.Scalar(scalar)))
        }
        raw += "\"\\/\u{7F}\u{2028}é"
        let encoded = try #require(JSONValue.string(raw).encoded())
        #expect(!encoded.utf8.contains(0x0A))
        #expect(!encoded.utf8.contains(0x0D))
        #expect(!encoded.utf8.contains { $0 < 0x20 })
        #expect(encoded.hasPrefix(#""\u0000\u0001"#))
        #expect(encoded.contains(#"\b\t\n\u000b\f\r"#))
        // And it reads back as exactly what went in.
        #expect(JSONValue(parsing: encoded) == .string(raw))
    }

    /// A string with nothing to escape goes in whole (a screenshot's data
    /// URL takes that path); one character that needs escaping sends it the
    /// long way. A backslash alone must be enough: unescaped, `C:\dir` is
    /// not JSON, `a\b` reads back as `a` and a backspace, and a trailing one
    /// swallows the closing quote. Keys go through the same writer.
    @Test("a backslash or a quote alone is escaped; a string with neither is written as it is")
    func backslashAndQuoteAlone() throws {
        let written: [(String, String)] = [
            (#"C:\dir"#, #""C:\\dir""#),
            (#"a\b"#, #""a\\b""#),
            (#"end\"#, #""end\\""#),
            (#"\"#, #""\\""#),
            (#"say "hi""#, #""say \"hi\"""#),
            ("é😀 plain/text+=", #""é😀 plain/text+=""#),
            ("data:image/png;base64,iVBORw0KGgo=", #""data:image/png;base64,iVBORw0KGgo=""#),
        ]
        for (raw, expected) in written {
            let encoded = try #require(JSONValue.string(raw).encoded())
            #expect(encoded == expected, "\(raw) was written as \(encoded)")
            #expect(JSONValue(parsing: encoded) == .string(raw), "\(raw) did not read back as itself")
            let foundation = try? JSONSerialization.jsonObject(with: Data(encoded.utf8), options: .fragmentsAllowed)
            #expect(foundation as? String == raw, "JSONSerialization did not read \(raw) back as itself")

            let member = try #require(JSONValue.object([raw: .string(raw)]).encoded())
            #expect(member == "{\(expected):\(expected)}")
            #expect(JSONValue(parsing: member) == .object([raw: .string(raw)]))
        }
    }

    @Test("parse → write → parse is the identity, for every kind of value")
    func roundTrip() throws {
        let text = #"{"a":[1,-2,3.5,"x",true,false,null],"b":{"c":{"d":[]}},"e":"line\nbreak","f":1.0}"#
        let value = try #require(JSONValue(parsing: text))
        let encoded = try #require(value.encoded())
        #expect(JSONValue(parsing: encoded) == value)
    }
}

extension JSONValue {
    /// Lets a test write a nested literal with a non-finite double inside.
    init(_ members: [String: JSONValue]) { self = .object(members) }
}
