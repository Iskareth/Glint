//  AnnouncementFeed.swift — `notices.json`, read strictly (M7; PLAN §4.10,
//  THREAT-MODEL T10).
//
//  The document is fetched by an app that holds the Accessibility grant, and
//  onboarding already teaches its user to paste a command into Terminal. So
//  it is read as narrowly as it can be written:
//
//      { "sequence": 3,
//        "announcements": [ { "id": "…", "title": "…", "body": "…",
//                             "minVersion": "1.0", "maxVersion": "1.2" } ] }
//
//  - **Any key it does not name refuses the whole document** — a `link`, a
//    `url`, a `command`, a `version` beside `announcements`. There is no
//    field for a link: a URL can only be text in a body.
//  - **`sequence`** is a whole number, written as digits, from 1 to
//    `maxSequence`, which the owner raises each time he publishes; a Mac
//    never accepts a lower one than it has accepted (`AnnouncementsLoader`),
//    so an old signed document cannot be served again.
//  - Every field is a string, length-capped in Unicode scalars (a cap in
//    characters lets one emoji of seven scalars count as one); at most
//    `maxAnnouncements` entries; the document at most `maxDocumentBytes`,
//    which the fetcher also enforces while it receives
//    (`URLSessionAnnouncementsFetcher`).
//  - **Nothing unseen**: control, bidirectional and tag characters refuse the
//    document (`InvisibleCharacters`, plus the marks and separators it lets
//    through elsewhere — LRM, RLM, ALM, U+2028, U+2029 — and a byte order
//    mark anywhere). A title is one line; a body may break lines with LF and
//    nothing else.
//  - It is parsed only after its signature verified (`AnnouncementsLoader`),
//    so these rules are the second gate, not the first.
//
//  A refusal refuses the document whole: an announcement Glint shows is one
//  the owner signed and every rule here passed.

import Foundation

public enum AnnouncementFeed {
    public static let maxDocumentBytes = 16 * 1024
    public static let maxAnnouncements = 8
    public static let maxIDLength = 64
    public static let maxTitleLength = 80
    public static let maxBodyLength = 800
    /// Nine digits: a counter, or a date written `20261102`.
    public static let maxSequence = 999_999_999

    public enum Refusal: Error, Equatable, Sendable {
        case tooLarge
        case notJSON
        /// The top level is not an object.
        case notADocument
        case unknownKey(String)
        case missingKey(String)
        case wrongType(String)
        case tooMany
        case empty(String)
        case tooLong(String)
        case hiddenCharacters(String)
        case invalidID
        case duplicateID(String)
        case invalidVersion(String)
        /// `minVersion` above `maxVersion`.
        case versionsReversed
        /// A `sequence` below 1 or above `maxSequence`.
        case invalidSequence
    }

    private static let documentKeys: Set<String> = ["sequence", "announcements"]
    private static let entryKeys: Set<String> = ["id", "title", "body", "minVersion", "maxVersion"]
    /// An id is a slug: ASCII letters, digits, `-`, `.` and `_`, opening with
    /// a letter or a digit.
    private static let idCharacters = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._")

    /// The document `data` holds — its sequence and its announcements, in
    /// its order — or why it is refused.
    public static func parse(_ data: Data) throws(Refusal) -> AnnouncementDocument {
        guard data.count <= maxDocumentBytes else { throw .tooLarge }
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw .notJSON
        }
        guard let document = object as? [String: Any] else { throw .notADocument }
        if let unknown = document.keys.sorted().first(where: { !documentKeys.contains($0) }) {
            throw .unknownKey(unknown)
        }
        let sequence = try sequence(in: document)
        guard let value = document["announcements"] else { throw .missingKey("announcements") }
        guard let entries = value as? [Any] else { throw .wrongType("announcements") }
        guard entries.count <= maxAnnouncements else { throw .tooMany }
        var announcements: [Announcement] = []
        var ids: Set<String> = []
        for entry in entries {
            guard let fields = entry as? [String: Any] else { throw .wrongType("announcement") }
            let announcement = try announcement(from: fields)
            guard ids.insert(announcement.id).inserted else { throw .duplicateID(announcement.id) }
            announcements.append(announcement)
        }
        return AnnouncementDocument(sequence: sequence, announcements: announcements)
    }

    /// `sequence`, as written: `JSONSerialization` makes every JSON number and
    /// both booleans an `NSNumber`, and only a number written as digits that
    /// fits in 64 bits is a signed integer, `objCType` `q` — measured on this
    /// Mac, `true` and `false` are `c`, `1.0`, `1e0` and `1.5` are `d`, and
    /// `9999999999999999999` is `Q`. So the one type check refuses them all.
    private static func sequence(in document: [String: Any]) throws(Refusal) -> Int {
        guard let value = document["sequence"] else { throw .missingKey("sequence") }
        guard let number = value as? NSNumber, String(cString: number.objCType) == "q" else {
            throw .wrongType("sequence")
        }
        guard (1 ... Int64(maxSequence)).contains(number.int64Value) else { throw .invalidSequence }
        return Int(number.int64Value)
    }

    private static func announcement(from fields: [String: Any]) throws(Refusal) -> Announcement {
        if let unknown = fields.keys.sorted().first(where: { !entryKeys.contains($0) }) {
            throw .unknownKey(unknown)
        }
        let id = try string("id", in: fields)
        guard (1 ... maxIDLength).contains(id.unicodeScalars.count), id.allSatisfy(idCharacters.contains),
              let first = id.first, first.isLetter || first.isNumber
        else {
            throw .invalidID
        }
        let title = try text("title", in: fields, cap: maxTitleLength, oneLine: true)
        let body = try text("body", in: fields, cap: maxBodyLength, oneLine: false)
        let minVersion = try version("minVersion", in: fields)
        let maxVersion = try version("maxVersion", in: fields)
        if let minVersion, let maxVersion, minVersion > maxVersion { throw .versionsReversed }
        return Announcement(id: id, title: title, body: body, minVersion: minVersion, maxVersion: maxVersion)
    }

    private static func string(_ key: String, in fields: [String: Any]) throws(Refusal) -> String {
        guard let value = fields[key] else { throw .missingKey(key) }
        // `JSONSerialization` gives an `NSNumber` for a number or a boolean
        // and `NSNull` for null, neither of which casts to a String.
        guard let string = value as? String else { throw .wrongType(key) }
        return string
    }

    private static func text(_ key: String, in fields: [String: Any], cap: Int, oneLine: Bool) throws(Refusal)
        -> String
    {
        let value = try string(key, in: fields)
        guard !hasHiddenCharacters(value, allowingLineFeeds: !oneLine) else { throw .hiddenCharacters(key) }
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw .empty(key) }
        guard value.unicodeScalars.count <= cap else { throw .tooLong(key) }
        return value
    }

    private static func version(_ key: String, in fields: [String: Any]) throws(Refusal) -> AnnouncementVersion? {
        guard fields[key] != nil else { return nil }
        let value = try string(key, in: fields)
        guard let version = AnnouncementVersion(value) else { throw .invalidVersion(key) }
        return version
    }

    /// `InvisibleCharacters`' refusals, and the marks and separators it lets
    /// through for other files: the directional marks (U+200E LRM, U+200F
    /// RLM, U+061C ALM), which reorder what is shown, the line and paragraph
    /// separators (U+2028, U+2029), a byte order mark even at the start, and
    /// — in a title — any line break or tab.
    static func hasHiddenCharacters(_ text: String, allowingLineFeeds: Bool) -> Bool {
        if InvisibleCharacters.containsHidden(text) { return true }
        return text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x200E, 0x200F, 0x061C, 0x2028, 0x2029, 0xFEFF: true
            case 0x09: true
            case 0x0A: !allowingLineFeeds
            default: false
            }
        }
    }
}
