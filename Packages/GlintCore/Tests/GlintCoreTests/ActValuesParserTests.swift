//  ActValuesParserTests.swift — the values turn's reply, read strictly or
//  refused (M8 design §0 step 1; S6, P7, F4, S13).
//
//  Exactly one JSON object, optionally in one ```json fence and nothing
//  else; keys exactly the model-filled names, each once — a duplicate found
//  on the reply's own bytes, since Foundation would keep one of the two
//  silently (the first, measured 2026-10-28);
//  every value a string; every cap kept. Refused, never repaired.

import Foundation
import Testing
@testable import GlintCore

private let title = ActFieldPath(key: "title")
private let description = ActFieldPath(key: "description")

private func parse(_ reply: String, _ binding: ActBinding = ActFixture.linear()) -> Result<ActValues, ActValuesRefusal> {
    ActValuesParser.parse(reply, binding: binding)
}

@Suite("The values turn's reply")
struct ActValuesParserTests {
    @Test func oneObjectIsRead() throws {
        let values = try parse(#"{"title":"Login times out","description":"On Safari, after 30 s."}"#).get()
        #expect(values == ActValues([title: "Login times out", description: "On Safari, after 30 s."]))
    }

    /// Whitespace around it, and one ```json fence, are the only wrapping
    /// read.
    @Test func whitespaceAndOneJSONFenceAreRead() throws {
        let object = #"{"description": "b", "title": "a"}"#
        for reply in ["  \n" + object + "\n\n", "```json\n" + object + "\n```", "\n```json\r\n" + object + "\r\n```\n"] {
            #expect(try parse(reply).get() == ActValues([title: "a", description: "b"]), "\(reply.debugDescription)")
        }
    }

    /// The strings are the model's, exactly: escapes decoded, nothing
    /// trimmed or folded.
    @Test func theStringsAreReadExactly() throws {
        let reply = #"{"title":"  \"Quoted\" é 😀 ","description":"line one\nline two\t<b>"}"#
        let values = try parse(reply).get()
        #expect(values[title] == "  \"Quoted\" é 😀 ")
        #expect(values[description] == "line one\nline two\t<b>")
    }

    /// Anything but one object, in at most one ```json fence, is refused.
    @Test func anythingElseIsNotOneObject() {
        let object = #"{"title":"a","description":"b"}"#
        for reply in [
            "", "null", #""a""#, "[" + object + "]", object + object, object + "\nThanks!", "Here you go:\n" + object,
            "```\n" + object + "\n```", "```JSON\n" + object + "\n```", "```json\n" + object + "\n```\nDone.",
            "```json\n" + object + "\n```\n```json\n" + object + "\n```", "```json " + object + " ```",
            "```json\n" + object + "\nThanks", "```json\n" + object, "```json\n" + object + "\n```x",
            #"{"title":"a","description":"b""#, #"{"title":"a",}"#, "{'title':'a','description':'b'}",
            #"{"title":"a","description":"b"} // done"#, #"{"title":tru,"description":"b"}"#,
            #"{"title":"a\q","description":"b"}"#, #"{"title":01,"description":"b"}"#,
        ] {
            #expect(parse(reply) == .failure(.notOneObject), "\(reply.debugDescription)")
        }
    }

    /// A fence inside a value is the model's own text, not a second fence.
    @Test func aFenceInsideAValueIsText() throws {
        let reply = "```json\n" + #"{"title":"Use ```code```","description":"```json\n{}\n```"}"# + "\n```"
        let values = try parse(reply).get()
        #expect(values[title] == "Use ```code```")
        #expect(values[description] == "```json\n{}\n```")
    }

    /// A key twice is refused — the last would win in Foundation. The same
    /// key written with an escape is the same key.
    @Test func aDuplicateKeyIsRefused() {
        #expect(parse(#"{"title":"a","description":"b","title":"c"}"#) == .failure(.duplicateKey))
        #expect(parse(#"{"title":"a","description":"b","title":"c"}"#) == .failure(.duplicateKey))
        #expect(parse(#"{"description":"b","title":"a","description":"b"}"#) == .failure(.duplicateKey))
    }

    /// The keys are exactly the model-filled names: none missing, none more,
    /// none in another case or form.
    @Test func theKeysAreExactlyTheModelFilledNames() throws {
        for reply in [
            #"{"title":"a"}"#, #"{"title":"a","description":"b","team":"ENG"}"#, #"{"Title":"a","description":"b"}"#,
            #"{"title":"a","description":"b","id":"ENG-1"}"#, #"{"title ":"a","description":"b"}"#, "{}",
            #"{"title":"a","descríption":"b"}"#,
        ] {
            #expect(parse(reply) == .failure(.wrongKeys), "\(reply)")
        }
        let notion = ActFixture.notion()
        #expect(try parse(#"{"title":"T","content":"C"}"#, notion).get()
            == ActValues([ActFixture.notionTitle: "T", ActFixture.notionContent: "C"]))
    }

    /// F2: every value a string.
    @Test func everyValueIsAString() {
        for value in ["1", "true", "null", "[\"a\"]", #"{"text":"a"}"#, "1.5"] {
            #expect(parse(#"{"title":\#(value),"description":"b"}"#) == .failure(.notAString), "\(value)")
        }
    }

    /// F4 and S13: a field over its own cap, or all together over 20,000
    /// scalars — counted in scalars, refused, never cut.
    @Test func capsAreRefusedNeverCut() {
        let longTitle = String(repeating: "e\u{301}", count: 250) + "x"
        #expect(longTitle.count == 251 && longTitle.unicodeScalars.count == 501)
        #expect(parse(#"{"title":"\#(longTitle)","description":"b"}"#) == .failure(.overCap))
        let fits = String(repeating: "a", count: 500)
        #expect((try? parse(#"{"title":"\#(fits)","description":"b"}"#).get()) != nil)

        let slack = ActFixture.slack()
        #expect(ActValuesParser.parse(#"{"message":"\#(String(repeating: "m", count: 4_001))"}"#, binding: slack)
            == .failure(.overCap))
        #expect((try? ActValuesParser.parse(#"{"message":"\#(String(repeating: "m", count: 4_000))"}"#,
                                            binding: slack).get()) != nil)

        // Each field within its own cap, the two together one over 20,000.
        let notion = ActFixture.notion()
        #expect(ActValuesParser.parse(#"{"title":"t","content":"\#(String(repeating: "c", count: 20_000))"}"#,
                                      binding: notion) == .failure(.overCap))
        #expect((try? ActValuesParser.parse(#"{"title":"t","content":"\#(String(repeating: "c", count: 19_999))"}"#,
                                            binding: notion).get()) != nil)
    }

    /// A reply too long to be values at all is refused unread.
    @Test func aHugeReplyIsRefusedUnread() {
        let padding = String(repeating: " ", count: ActValuesParser.maxReplyBytes)
        #expect(parse(#"{"title":"a","description":"b"}"# + padding) == .failure(.overCap))
    }

    /// Keys Swift's `==` calls equal but whose bytes differ are two keys, and
    /// neither is merged into the other.
    @Test func canonicallyEqualKeysAreNotMerged() {
        let learned = ActFixture.learned([
            ActField(path: ActFieldPath(key: "name"), fieldClass: .modelFilled, kind: .string),
        ])
        #expect((try? ActValuesParser.parse(#"{"name":"a"}"#, binding: learned).get()) != nil)
        #expect(ActValuesParser.parse(#"{"name":"a","name":"b"}"#, binding: learned) == .failure(.duplicateKey))
        #expect(ActValuesParser.parse(#"{"é":"a","é":"b"}"#, binding: learned) == .failure(.wrongKeys))
    }
}
