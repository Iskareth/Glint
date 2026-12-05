//  SkillSource.swift — where an imported skill's copy came from, and what a
//  rescan says of it (M9 lane S; PLAN §3.5's lead default; THREAT-MODEL T15).
//
//  Switching a skill on imports a **verbatim copy**, as M5's voices did: the
//  source folder is never re-read at request time, so a change upstream —
//  a synced skill is re-downloaded about every ten minutes and "can be
//  overwritten by a later sync" (code.claude.com) — cannot change a live
//  skill. What M9 adds is that the import **remembers where it came from**:
//  the root it was listed under, its path there, and the SHA-256 of the
//  bytes read (`skills.sources`: paths and a digest, never the text). A
//  rescan, which runs only when the importer opens and on Rescan, compares
//  that digest and **says** "changed upstream — review to update"; it never
//  follows the source. Updating is the user's: a preview of the new bytes,
//  then an explicit Update that writes them verbatim over the copy.
//
//  A source already imported, unchanged, is shown once — as imported, not
//  offered for a second copy. A voice imported before M9 has no record; one
//  whose name, description and guide are a candidate's is that skill.

import CryptoKit
import Foundation

/// One imported skill's source.
public struct SkillSource: Sendable, Equatable {
    /// The scanned root it was listed under.
    public let root: SkillScanner.Root
    /// Its `SKILL.md` as listed, relative to the root: `mail/SKILL.md`, or a
    /// synced bucket's `<bucket>/<skill>/SKILL.md`. Never absolute, never
    /// climbing out with `..`.
    public let relativePath: String
    /// The SHA-256 of the bytes read there, as 64 lowercase hex digits.
    public let digest: String

    public init(root: SkillScanner.Root, relativePath: String, digest: String) {
        self.root = root
        self.relativePath = relativePath
        self.digest = digest
    }

    /// The source of a candidate the scan read inside the roots, or read on
    /// request: its root, its listed path relative to that root, and the
    /// digest of the bytes read. Nil for one with nothing read, or listed
    /// outside its root's folder.
    public init?(candidate: SkillCandidate, scanner: SkillScanner) {
        guard case let .inside(file) = candidate.state,
              let relative = Self.relative(candidate.listedPath, under: scanner.path(of: candidate.root))
        else { return nil }
        self.init(root: candidate.root, relativePath: relative, digest: file.sourceDigest)
    }

    /// The SHA-256 of `data`, as 64 lowercase hex digits.
    public static func digest(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// `path` relative to `root`, when it is inside it and climbs nowhere.
    static func relative(_ path: String, under root: String) -> String? {
        guard path.hasPrefix(root + "/") else { return nil }
        let relative = String(path.dropFirst(root.count + 1))
        return isPlainRelative(relative) ? relative : nil
    }

    /// A relative path of plain components: no `..` or `.`, nothing empty,
    /// not absolute.
    static func isPlainRelative(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return !parts.isEmpty && parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    static func isDigest(_ text: String) -> Bool {
        text.count == 64 && text.unicodeScalars.allSatisfy { ("0" ... "9").contains($0) || ("a" ... "f").contains($0) }
    }
}

/// `skills.sources` as stored: a property list of strings, one entry per
/// imported skill's id — `root`, `path` and `sha256` — so it reads in
/// `defaults read` as what it is.
public enum SkillSources {
    public static func encode(_ sources: [SkillID: SkillSource]) -> [String: [String: String]] {
        var plist: [String: [String: String]] = [:]
        for (id, source) in sources {
            plist[id.rawValue] = ["root": source.root.rawValue, "path": source.relativePath, "sha256": source.digest]
        }
        return plist
    }

    /// What was stored, every entry checked: an id that is not an id, an
    /// unknown root, a path that is absolute or climbs, or a digest that is
    /// not 64 hex digits is dropped — read as never recorded — rather than
    /// trusted.
    public static func decode(_ value: Any?) -> [SkillID: SkillSource] {
        guard let plist = value as? [String: Any] else { return [:] }
        var sources: [SkillID: SkillSource] = [:]
        for (key, entry) in plist {
            guard let id = SkillID(key), let fields = entry as? [String: String],
                  let rawRoot = fields["root"], let root = SkillScanner.Root(rawValue: rawRoot),
                  let path = fields["path"], SkillSource.isPlainRelative(path),
                  let digest = fields["sha256"], SkillSource.isDigest(digest)
            else { continue }
            sources[id] = SkillSource(root: root, relativePath: path, digest: digest)
        }
        return sources
    }
}

/// What a rescan says of one skill it listed. It is said, never acted on:
/// nothing here reads, writes or follows anything.
public enum SkillUpstream: Sendable, Equatable {
    /// Not imported — or imported as a skill since removed.
    case new
    /// Imported as `id`, and the source holds the bytes it held then: listed
    /// once, as imported, and not offered for a second copy.
    case imported(SkillID)
    /// Imported as `id`, and the source has changed since: "review to
    /// update".
    case changed(SkillID)

    public static func of(_ candidate: SkillCandidate, sources: [SkillID: SkillSource], catalog: VoiceCatalog,
                          scanner: SkillScanner) -> SkillUpstream
    {
        guard let source = SkillSource(candidate: candidate, scanner: scanner) else { return .new }
        let present = Set(catalog.voices.map(\.id))
        // The records of this root and path whose skill is still there, in
        // id order so the answer is the same on every scan.
        let records = sources
            .filter { present.contains($0.key) && $0.value.root == source.root
                && $0.value.relativePath == source.relativePath }
            .sorted { $0.key.rawValue < $1.key.rawValue }
        if let same = records.first(where: { $0.value.digest == source.digest }) { return .imported(same.key) }
        if let older = records.first { return .changed(older.key) }
        // Before M9 an import wrote no record: a skill that says what this
        // one says is it.
        if case let .inside(file) = candidate.state, case let .success(parsed) = file.parsed,
           let voice = catalog.voices.first(where: {
               $0.name == parsed.name && $0.summary == parsed.summary && $0.guide == parsed.guide
           })
        {
            return .imported(voice.id)
        }
        return .new
    }
}
