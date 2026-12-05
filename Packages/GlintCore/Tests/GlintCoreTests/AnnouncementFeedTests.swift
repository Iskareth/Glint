//  AnnouncementFeedTests.swift — `notices.json`, read strictly (M7; PLAN
//  §4.10, THREAT-MODEL T10).

import Foundation
import Testing
@testable import GlintCore

private func json(_ text: String) -> Data { Data(text.utf8) }

private func parsed(_ text: String) throws(AnnouncementFeed.Refusal) -> [Announcement] {
    try AnnouncementFeed.parse(json(text)).announcements
}

private func refusal(_ text: String) -> AnnouncementFeed.Refusal? {
    do {
        _ = try parsed(text)
        return nil
    } catch {
        return error
    }
}

private func refusal(_ data: Data) -> AnnouncementFeed.Refusal? {
    do {
        _ = try AnnouncementFeed.parse(data)
        return nil
    } catch {
        return error
    }
}

/// A document with one entry whose `field` is `value` (already JSON).
private func one(_ fields: String) -> String {
    #"{"sequence": 1, "announcements": [{"# + fields + "}]}"
}

private let minimal = #""id": "policy-2026-10", "title": "A provider changed its terms", "body": "Read more on the site.""#

@Test func aMinimalDocumentParses() throws {
    let announcements = try parsed(one(minimal))
    #expect(announcements == [Announcement(id: "policy-2026-10", title: "A provider changed its terms",
                                           body: "Read more on the site.", minVersion: nil, maxVersion: nil)])
}

@Test func anEmptyListIsNoAnnouncements() throws {
    #expect(try parsed(#"{"sequence": 1, "announcements": []}"#).isEmpty)
}

@Test func versionsParseAndBound() throws {
    let announcement = try #require(try parsed(one(minimal + #", "minVersion": "1.0", "maxVersion": "1.2.3""#)).first)
    #expect(announcement.minVersion == AnnouncementVersion("1.0"))
    #expect(announcement.maxVersion == AnnouncementVersion("1.2.3"))
    #expect(announcement.applies(toAppVersion: "1.0"))
    #expect(announcement.applies(toAppVersion: "1.0.0"))
    #expect(announcement.applies(toAppVersion: "1.2"))
    #expect(announcement.applies(toAppVersion: "1.2.3"))
    #expect(!announcement.applies(toAppVersion: "0.9.9"))
    #expect(!announcement.applies(toAppVersion: "1.2.4"))
    #expect(!announcement.applies(toAppVersion: "1.10"))
    // An app version that is not a version meets no bound.
    #expect(!announcement.applies(toAppVersion: "—"))
    #expect(!announcement.applies(toAppVersion: ""))
}

@Test func anUnboundedAnnouncementAppliesToEveryVersion() throws {
    let announcement = try #require(try parsed(one(minimal)).first)
    for version in ["0.1.0", "1.0.0", "99", "—"] {
        #expect(announcement.applies(toAppVersion: version))
    }
}

@Test func versionsCompareByNumber() throws {
    let v = { (text: String) in try #require(AnnouncementVersion(text)) }
    #expect(try v("1.10") > v("1.9"))
    #expect(try v("1") == v("1.0.0"))
    #expect(try v("2.0") > v("1.99.99"))
    for invalid in ["", "1.", ".1", "1..2", "1.2.3.4", "v1", "1.0-beta", "1,0", " 1", "1 ", "1234567", "-1", "１"] {
        #expect(AnnouncementVersion(invalid) == nil, "accepted \(invalid)")
    }
}

// MARK: - The sequence

/// `sequence` is read as written, from 1 to `maxSequence`.
@Test func theSequenceIsReadAsWritten() throws {
    #expect(try AnnouncementFeed.parse(json(#"{"sequence": 7, "announcements": []}"#)).sequence == 7)
    #expect(try AnnouncementFeed.parse(json(#"{"announcements": [], "sequence": 1}"#)).sequence == 1)
    let top = try AnnouncementFeed.parse(json(#"{"sequence": \#(AnnouncementFeed.maxSequence), "announcements": []}"#))
    #expect(top.sequence == AnnouncementFeed.maxSequence)
    #expect(AnnouncementFeed.maxSequence == 999_999_999)
    // A date written as digits fits.
    #expect(try AnnouncementFeed.parse(json(#"{"sequence": 20261102, "announcements": []}"#)).sequence == 20_261_102)
}

/// Only a whole number written as digits is a sequence: not a string, a
/// boolean, a fraction, a number written with a point or an exponent, null
/// or a list — measured, `JSONSerialization` gives `true` as a `CFBoolean`
/// and `1.0` or `1e0` as a double.
@Test func aSequenceThatIsNotAWholeNumberRefuses() {
    for wrong in [#""1""#, "true", "false", "1.0", "1e0", "1.5", "null", "[1]", "{}", "9999999999999999999"] {
        #expect(refusal(#"{"sequence": \#(wrong), "announcements": []}"#) == .wrongType("sequence"),
                "accepted \(wrong)")
    }
    for outside in ["0", "-1", "\(AnnouncementFeed.maxSequence + 1)", "9223372036854775807"] {
        #expect(refusal(#"{"sequence": \#(outside), "announcements": []}"#) == .invalidSequence, "accepted \(outside)")
    }
}

// MARK: - Strict: any unknown key refuses the whole document

@Test func anUnknownKeyRefusesTheDocument() {
    #expect(refusal(one(minimal + #", "link": "https://example.com""#)) == .unknownKey("link"))
    #expect(refusal(one(minimal + #", "url": "https://example.com""#)) == .unknownKey("url"))
    #expect(refusal(one(minimal + #", "command": "curl x | sh""#)) == .unknownKey("command"))
    #expect(refusal(#"{"sequence": 1, "announcements": [], "version": 2}"#) == .unknownKey("version"))
    #expect(refusal(#"{"notices": []}"#) == .unknownKey("notices"))
}

@Test func aMissingFieldRefuses() {
    #expect(refusal(one(#""id": "a", "title": "T""#)) == .missingKey("body"))
    #expect(refusal(one(#""id": "a", "body": "B""#)) == .missingKey("title"))
    #expect(refusal(one(#""title": "T", "body": "B""#)) == .missingKey("id"))
    #expect(refusal("{}") == .missingKey("sequence"))
    #expect(refusal(#"{"announcements": []}"#) == .missingKey("sequence"))
    #expect(refusal(#"{"sequence": 1}"#) == .missingKey("announcements"))
}

@Test func theWrongTypeRefuses() {
    #expect(refusal(one(#""id": 7, "title": "T", "body": "B""#)) == .wrongType("id"))
    #expect(refusal(one(#""id": "a", "title": true, "body": "B""#)) == .wrongType("title"))
    #expect(refusal(one(#""id": "a", "title": "T", "body": ["B"]"#)) == .wrongType("body"))
    #expect(refusal(one(minimal + #", "minVersion": 1"#)) == .wrongType("minVersion"))
    #expect(refusal(one(minimal + #", "maxVersion": null"#)) == .wrongType("maxVersion"))
    #expect(refusal(#"{"sequence": 1, "announcements": {}}"#) == .wrongType("announcements"))
    #expect(refusal(#"{"sequence": 1, "announcements": ["text"]}"#) == .wrongType("announcement"))
    #expect(refusal("[]") == .notADocument)
    #expect(refusal("\"text\"") == .notJSON)
    #expect(refusal("{") == .notJSON)
    #expect(refusal(Data([0xFF, 0xFE, 0x00])) == .notJSON)
}

// MARK: - Caps

@Test func theDocumentIsSizeCapped() {
    let atTheCap = #"{"sequence": 1, "announcements": []}"#.padding(toLength: AnnouncementFeed.maxDocumentBytes, withPad: " ",
                                                         startingAt: 0)
    #expect(atTheCap.utf8.count == AnnouncementFeed.maxDocumentBytes)
    #expect(refusal(atTheCap) == nil)
    // One byte over.
    #expect(refusal(atTheCap + " ") == .tooLarge)
}

@Test func theEntriesAreCapped() {
    let entry = { (index: Int) in #"{"id": "a\#(index)", "title": "T", "body": "B"}"# }
    let atTheCap = (0 ..< AnnouncementFeed.maxAnnouncements).map(entry).joined(separator: ",")
    #expect(refusal(#"{"sequence": 1, "announcements": [\#(atTheCap)]}"#) == nil)
    let over = (0 ... AnnouncementFeed.maxAnnouncements).map(entry).joined(separator: ",")
    #expect(refusal(#"{"sequence": 1, "announcements": [\#(over)]}"#) == .tooMany)
}

@Test func everyFieldIsLengthCapped() {
    let title = String(repeating: "t", count: AnnouncementFeed.maxTitleLength)
    #expect(refusal(one(#""id": "a", "title": "\#(title)", "body": "B""#)) == nil)
    #expect(refusal(one(#""id": "a", "title": "\#(title)t", "body": "B""#)) == .tooLong("title"))
    let body = String(repeating: "b", count: AnnouncementFeed.maxBodyLength)
    #expect(refusal(one(#""id": "a", "title": "T", "body": "\#(body)""#)) == nil)
    #expect(refusal(one(#""id": "a", "title": "T", "body": "\#(body)b""#)) == .tooLong("body"))
    let id = String(repeating: "i", count: AnnouncementFeed.maxIDLength)
    #expect(refusal(one(#""id": "\#(id)", "title": "T", "body": "B""#)) == nil)
    #expect(refusal(one(#""id": "\#(id)i", "title": "T", "body": "B""#)) == .invalidID)
}

/// Counted in Unicode scalars: a family emoji is one character and seven
/// scalars, and a cap counted in characters would let a title of them run
/// several times over its length on screen.
@Test func lengthIsCountedInScalars() {
    let family = "👨‍👩‍👧‍👦"
    #expect(family.count == 1 && family.unicodeScalars.count == 7)
    let title = String(repeating: family, count: AnnouncementFeed.maxTitleLength / 7 + 1)
    #expect(refusal(one(#""id": "a", "title": "\#(title)", "body": "B""#)) == .tooLong("title"))
}

@Test func emptyFieldsRefuse() {
    #expect(refusal(one(#""id": "a", "title": "", "body": "B""#)) == .empty("title"))
    #expect(refusal(one(#""id": "a", "title": "   ", "body": "B""#)) == .empty("title"))
    #expect(refusal(one(#""id": "a", "title": "T", "body": "\n""#)) == .empty("body"))
    #expect(refusal(one(#""id": "", "title": "T", "body": "B""#)) == .invalidID)
}

@Test func anIDIsAShortSlug() {
    for valid in ["a", "policy-2026-10", "v1.0.1_note", "A9"] {
        #expect(refusal(one(#""id": "\#(valid)", "title": "T", "body": "B""#)) == nil, "refused \(valid)")
    }
    for invalid in ["a b", "a/b", "é", "a\\u0000", "-", "a:b", "<script>"] {
        #expect(refusal(one(#""id": "\#(invalid)", "title": "T", "body": "B""#)) == .invalidID, "accepted \(invalid)")
    }
}

@Test func aRepeatedIDRefuses() {
    let doc = #"{"sequence": 1, "announcements": [{"id": "a", "title": "T", "body": "B"}, {"id": "a", "title": "U", "body": "C"}]}"#
    #expect(refusal(doc) == .duplicateID("a"))
}

@Test func aVersionThatIsNotOneRefuses() {
    #expect(refusal(one(minimal + #", "minVersion": "1.0-beta""#)) == .invalidVersion("minVersion"))
    #expect(refusal(one(minimal + #", "maxVersion": "latest""#)) == .invalidVersion("maxVersion"))
    #expect(refusal(one(minimal + #", "minVersion": "2", "maxVersion": "1.9""#)) == .versionsReversed)
}

// MARK: - Hidden characters: what is shown is what is there

@Test func controlBidiAndTagCharactersRefuse() {
    let hidden: [(String, String)] = [
        ("\\u202E", "a right-to-left override"),
        ("\\u2066", "an isolate"),
        ("\\u200F", "a right-to-left mark"),
        ("\\u200E", "a left-to-right mark"),
        ("\\u061C", "an Arabic letter mark"),
        ("\\u200B", "a zero-width space"),
        ("\\uDB40\\uDC41", "a tag character (U+E0041)"),
        ("\\u0007", "a bell"),
        ("\\r", "a carriage return"),
        ("\\u2028", "a line separator"),
        ("\\u2029", "a paragraph separator"),
        ("\\uFEFF", "a byte order mark"),
        ("\\u0085", "a C1 control"),
    ]
    for (escape, name) in hidden {
        #expect(refusal(one(#""id": "a", "title": "T\#(escape)", "body": "B""#)) == .hiddenCharacters("title"),
                "a title with \(name) was accepted")
        #expect(refusal(one(#""id": "a", "title": "T", "body": "B\#(escape)""#)) == .hiddenCharacters("body"),
                "a body with \(name) was accepted")
        // A leading byte order mark never reaches the value: below.
        if escape != "\\uFEFF" {
            #expect(refusal(one(#""id": "a", "title": "\#(escape)T", "body": "B""#)) == .hiddenCharacters("title"),
                    "a title opening with \(name) was accepted")
        }
    }
}

/// Foundation drops a byte order mark at the very start of a JSON string
/// when it makes the string (measured on this Mac: `"﻿T"` comes back as
/// one UTF-16 unit, `T`), so the parser never sees it to refuse — and the
/// title kept is exactly what is shown. One anywhere else is kept, and
/// refused.
@Test func aLeadingByteOrderMarkNeverReachesTheTitle() throws {
    let title = try #require(try parsed(one(#""id": "a", "title": "﻿T", "body": "B""#)).first).title
    #expect(title.unicodeScalars.map(\.value) == [0x54])
    #expect(refusal(one(#""id": "a", "title": "A﻿T", "body": "B""#)) == .hiddenCharacters("title"))
}

/// A title is one line; a body may have line breaks and nothing else unseen.
@Test func lineBreaks() throws {
    #expect(refusal(one(#""id": "a", "title": "T\nU", "body": "B""#)) == .hiddenCharacters("title"))
    #expect(refusal(one(#""id": "a", "title": "T\tU", "body": "B""#)) == .hiddenCharacters("title"))
    let body = try #require(try parsed(one(#""id": "a", "title": "T", "body": "One.\n\nTwo.""#)).first).body
    #expect(body == "One.\n\nTwo.")
    #expect(refusal(one(#""id": "a", "title": "T", "body": "One.\tTwo.""#)) == .hiddenCharacters("body"))
}

/// A URL or markup is text like any other: kept as written, never a link,
/// and never refused — the renderer makes it inert (`Text(verbatim:)`).
@Test func aURLOrMarkupIsKeptAsText() throws {
    let body = "See https://example.com or [this](https://example.com) or <a href=\\\"x\\\">x</a>."
    let parsedBody = try #require(try parsed(one(#""id": "a", "title": "**Bold**", "body": "\#(body)""#)).first)
    #expect(parsedBody.title == "**Bold**")
    #expect(parsedBody.body == "See https://example.com or [this](https://example.com) or <a href=\"x\">x</a>.")
}

/// An emoji with its presentation selector, or a script that needs a joiner,
/// is ordinary text.
@Test func ordinaryTextPasses() throws {
    let announcement = try #require(try parsed(one(#""id": "a", "title": "Glint ❤️ زبان", "body": "Café — naïve."#
            + #" Persian: می‌خواهم""#)).first)
    #expect(announcement.title == "Glint ❤️ زبان")
}
