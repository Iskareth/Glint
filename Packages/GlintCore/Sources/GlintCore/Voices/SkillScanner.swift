//  SkillScanner.swift — the skills Glint can import (M5 lane B, PLAN §3.5,
//  ENGINES §3.10, THREAT-MODEL T15; since M9 a copy of one *is* a skill on).
//
//  The import view lists the user's skills so one can be imported. It
//  scans when it opens and again on Rescan — **there is no watcher** (owner,
//  2026-10-07) — over three roots, as measured on the owner's Mac:
//
//      ~/.claude/skills/*/SKILL.md
//      ~/.claude/skills/synced/<bucket>/<skill>/SKILL.md   (synced/<skill>/SKILL.md tolerated)
//      ~/.agents/skills/*/SKILL.md
//
//  `CLAUDE_CONFIG_DIR/skills` is deliberately not one: a new import source is
//  a review trigger (THREAT-MODEL §9).
//
//  It opens nothing but `SKILL.md` — never a skill's `scripts/`, never
//  `manifest.json` or a `.bucket-*` entry — and never runs, links or hands
//  anything to another process. The name is checked where the path ends up,
//  not only where it was listed: a `SKILL.md` that links to a file with
//  another name — `~/.claude/.credentials.json`, a transcript, a token
//  elsewhere — is listed as not a skill and never opened, by the scan or by
//  `readOutside` (PLAN §5: Glint never reads a token), and the folder it
//  points into is not listed. Whatever is opened is the directory entry
//  named `SKILL.md` itself, never a link there (`O_NOFOLLOW`).
//
//  And it never looks outside `~/.claude` and `~/.agents`: a folder
//  elsewhere — Documents, Desktop, a cloud drive — may be guarded by macOS
//  privacy controls, and touching it from a scan would raise a permission
//  prompt nobody asked for (INFERRED; the owner's check).
//  So a path is never handed to the system whole, where the kernel would
//  follow every link in it wherever it leads:
//
//  * **every component is checked**, top down — `lstat` from `~/.claude` (or
//    `~/.agents`) to `SKILL.md`, so each call names a path whose folders are
//    already known to be real ones inside;
//  * **a symlink is resolved hop by hop, lexically**: `readlink`, normalised
//    against the link's own folder, and followed (at most `maxHops` times)
//    only while the target stays inside `~/.claude` or `~/.agents` — after
//    which the whole check runs again on the resolved path;
//  * a link that leads outside is not followed: the skill is listed by its
//    folder's name as "outside the skill folders" and read only if the user
//    clicks it (`readOutside`); a **root** that leads outside — a dotfile
//    manager's `~/.agents/skills` → `~/dotfiles/…` — is not listed into at
//    all, and the import view names it as skipped.
//
//  The measured `~/.claude/skills/find-skills` → `../../.agents/skills/
//  find-skills` resolves inside, and is de-duplicated with the same skill
//  under `~/.agents/skills` by resolved path.
//
//  The file system is a protocol (`SkillFileSystem`) so a test can record
//  every call and show none of them reached a path outside.

import Darwin
import Foundation

/// What `lstat` says is at a path.
public enum SkillEntryKind: Sendable, Equatable {
    case directory, regularFile, symlink
    /// A FIFO, a socket, a device.
    case other
}

/// The four calls the scanner makes, each on one path it names whole.
public protocol SkillFileSystem: Sendable {
    /// `lstat`: what is at `path`, without following a link there; `nil` when
    /// nothing is.
    func kind(at path: String) -> SkillEntryKind?
    /// `readlink`: the link's target as written, relative or absolute.
    func linkDestination(at path: String) -> String?
    /// The names in the folder at `path`.
    func entries(at path: String) -> [String]?
    /// The bytes of the regular file at `path`, at most `cap` of them; opened
    /// with `O_NOFOLLOW` and `O_NONBLOCK`, refused unless `fstat` says it is a
    /// regular file (`PosixOwnerOnlyFileSystem.readRegularFile`).
    func read(at path: String, cap: Int) throws -> Data
}

public struct PosixSkillFileSystem: SkillFileSystem {
    public init() {}

    public func kind(at path: String) -> SkillEntryKind? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        switch info.st_mode & S_IFMT {
        case S_IFDIR: return .directory
        case S_IFREG: return .regularFile
        case S_IFLNK: return .symlink
        default: return .other
        }
    }

    public func linkDestination(at path: String) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        let count = readlink(path, &buffer, buffer.count - 1)
        guard count >= 0 else { return nil }
        return String(decoding: buffer[0 ..< count].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    public func entries(at path: String) -> [String]? {
        try? FileManager.default.contentsOfDirectory(atPath: path)
    }

    public func read(at path: String, cap: Int) throws -> Data {
        try PosixOwnerOnlyFileSystem().readRegularFile(URL(fileURLWithPath: path, isDirectory: false), cap: cap)
    }
}

/// A `SKILL.md` that was read: what the preview shows and an import writes.
public struct SkillFile: Sendable, Equatable {
    /// Where it was read from. Inside the roots, every component of it was
    /// checked and no link is left in it.
    public let path: String
    /// What the preview shows and an import writes, exactly — never a second
    /// read (`VoiceStore.importSkill`): the bytes read, and, for a skill
    /// with no `name` (M9), the frontmatter line Glint adds with its folder's
    /// name (`VoiceDocument.addingName`).
    public let bytes: Data
    /// The bytes read from the skill folder, as they are there: what
    /// `sourceDigest` is of, so a rescan can tell "changed upstream".
    public let sourceBytes: Data
    /// The name Glint added because the skill has none — its folder's — or
    /// nil. The preview says so.
    public let addedName: String?
    public let parsed: Result<ParsedVoice, VoiceRejection>
    /// The skill folder's other entries (`scripts`, `references`, a licence),
    /// hidden names aside; `nil` for a skill read from outside the roots,
    /// whose folder is never listed.
    public let otherEntries: Int?

    /// `folderName` is the folder the skill was listed in — what Claude Code
    /// names a skill that names itself nothing; nil takes the folder `path`
    /// ends in.
    public init(path: String, bytes: Data, otherEntries: Int?, folderName: String? = nil) {
        self.path = path
        sourceBytes = bytes
        let folder = folderName ?? URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent
        (self.bytes, addedName) = VoiceDocument.addingName(folder, to: bytes)
        parsed = VoiceDocument.parse(self.bytes)
        self.otherEntries = otherEntries
    }

    /// The SHA-256 of `sourceBytes`, as 64 lowercase hex digits — what
    /// `skills.sources` keeps of an imported skill's source (`SkillSource`).
    public var sourceDigest: String { SkillSource.digest(of: sourceBytes) }

    public var asksForTools: Bool {
        if case let .success(voice) = parsed { return voice.asksForTools }
        return false
    }

    /// Nothing but its text: no other files and no tools asked for — the kind
    /// of skill a style guide is. Listed first.
    public var isTextOnly: Bool { otherEntries == 0 && !asksForTools }
}

/// Why a skill was listed but not read.
public enum SkillUnreadable: Error, Sendable, Equatable {
    case tooLarge
    case notARegularFile
    /// A `SKILL.md` that links to a file with another name. Never opened.
    case notASkillFile
    /// A chain of links longer than `SkillScanner.maxHops`.
    case tooManyLinks
    case unreadable
}

/// One skill the scan found.
public struct SkillCandidate: Sendable, Equatable, Identifiable {
    public enum State: Sendable, Equatable {
        /// Read: its preview can be shown.
        case inside(SkillFile)
        /// A link led outside the skill folders, to `path`. Not read; the user
        /// may ask for it (`SkillScanner.readOutside`).
        case outside(path: String)
        case unreadable(SkillUnreadable)
    }

    /// The skill's folder name, which is all an unread skill can be called.
    public let folderName: String
    /// `…/<folder>/SKILL.md`, as listed under its root.
    public let listedPath: String
    public let root: SkillScanner.Root
    public var state: State

    public var id: String { listedPath }

    /// The frontmatter's name when the file was read and parses; the folder's
    /// otherwise.
    public var displayName: String {
        if case let .inside(file) = state, case let .success(voice) = file.parsed { return voice.name }
        return folderName
    }

    public init(folderName: String, listedPath: String, root: SkillScanner.Root, state: State) {
        self.folderName = folderName
        self.listedPath = listedPath
        self.root = root
        self.state = state
    }
}

/// What one scan found.
public struct SkillScan: Sendable, Equatable {
    public var candidates: [SkillCandidate] = []
    /// Roots — and synced buckets — not listed into because a link there
    /// leads outside the skill folders, as absolute paths.
    public var skippedRoots: [String] = []

    public init(candidates: [SkillCandidate] = [], skippedRoots: [String] = []) {
        self.candidates = candidates
        self.skippedRoots = skippedRoots
    }
}

public struct SkillScanner: Sendable {
    public enum Root: String, Sendable, CaseIterable {
        /// `~/.claude/skills/*/SKILL.md`
        case claudeSkills
        /// `~/.claude/skills/synced/<bucket>/<skill>/SKILL.md`
        case claudeSynced
        /// `~/.agents/skills/*/SKILL.md`
        case agentsSkills
    }

    /// The most links one path is followed through.
    public static let maxHops = 4

    /// The only name a scan opens — where the path ends up, links resolved.
    public static let skillFileName = "SKILL.md"

    /// The home folder, standardised, without a trailing slash.
    public let home: String
    private let files: any SkillFileSystem
    /// `~/.claude` and `~/.agents`, as components: the only places a scan
    /// names a path in.
    private let areas: [[String]]

    public init(home: URL, files: any SkillFileSystem = PosixSkillFileSystem()) {
        let components = Self.components(of: home.standardizedFileURL.path)
        self.home = Self.string(components)
        self.files = files
        areas = [components + [".claude"], components + [".agents"]]
    }

    /// The root's folder, as an absolute path.
    public func path(of root: Root) -> String {
        Self.string(components(of: root))
    }

    private func components(of root: Root) -> [String] {
        switch root {
        case .claudeSkills: areas[0] + ["skills"]
        case .claudeSynced: areas[0] + ["skills", "synced"]
        case .agentsSkills: areas[1] + ["skills"]
        }
    }

    /// `~/…` for a path under the home folder, for the import view.
    public func displayPath(_ path: String) -> String {
        guard path == home || path.hasPrefix(home + "/") else { return path }
        return "~" + path.dropFirst(home.count)
    }

    // MARK: - Scanning

    /// Every skill under the three roots, de-duplicated by resolved path, in
    /// root order and then by name.
    public func scan() -> SkillScan {
        var scan = SkillScan()
        var seen: Set<String> = []
        for root in Root.allCases {
            let rootPath = components(of: root)
            guard let names = list(rootPath, skipped: &scan.skippedRoots) else { continue }
            for name in names {
                // `synced` is a root of its own, not a skill.
                if root == .claudeSkills, name == "synced" { continue }
                let folder = rootPath + [name]
                guard root == .claudeSynced else {
                    consider(folder, root: root, into: &scan, seen: &seen)
                    continue
                }
                // A synced entry is a bucket of skills — or, tolerated, a skill.
                switch resolve(folder) {
                case .outside, .tooManyLinks:
                    scan.skippedRoots.append(Self.string(folder))
                case .resolved(_, .directory):
                    if consider(folder, root: root, into: &scan, seen: &seen) { continue }
                    for skill in list(folder, skipped: &scan.skippedRoots) ?? [] {
                        consider(folder + [skill], root: root, into: &scan, seen: &seen)
                    }
                default:
                    continue
                }
            }
        }
        return scan
    }

    /// The `SKILL.md` of a skill the scan listed as outside, read because the
    /// user asked for it. Its folder is not listed. `folderName` is the
    /// folder it was listed in, which names it if it names itself nothing.
    public func readOutside(_ path: String, folderName: String? = nil) -> Result<SkillFile, SkillUnreadable> {
        guard Self.components(of: path).last == Self.skillFileName else { return .failure(.notASkillFile) }
        return read(path, otherEntries: nil, folderName: folderName)
    }

    /// The names in a folder inside the roots, sorted, without hidden ones,
    /// `manifest.json` or a `.bucket-*` marker — or nil, naming the folder as
    /// skipped when a link on its path leads outside.
    private func list(_ folder: [String], skipped: inout [String]) -> [String]? {
        switch resolve(folder) {
        case let .resolved(real, .directory):
            return (files.entries(at: Self.string(real)) ?? [])
                .filter { !$0.hasPrefix(".") && $0 != "manifest.json" }
                .sorted()
        case .outside, .tooManyLinks:
            skipped.append(Self.string(folder))
            return nil
        default:
            return nil
        }
    }

    /// Records the skill in `folder`, if it has a `SKILL.md`; returns whether
    /// it had one.
    @discardableResult
    private func consider(_ folder: [String], root: Root, into scan: inout SkillScan,
                          seen: inout Set<String>) -> Bool
    {
        let listed = folder + [Self.skillFileName]
        let name = folder.last ?? ""
        func add(_ state: SkillCandidate.State) {
            scan.candidates.append(SkillCandidate(folderName: name, listedPath: Self.string(listed), root: root,
                                                  state: state))
        }
        switch resolve(listed) {
        case .missing, .notADirectory:
            return false
        case .tooManyLinks:
            add(.unreadable(.tooManyLinks))
        case let .outside(target):
            // Offered for `readOutside` only if it, too, is a SKILL.md.
            guard target.last == Self.skillFileName else {
                add(.unreadable(.notASkillFile))
                return true
            }
            let path = Self.string(target)
            if seen.insert(path).inserted { add(.outside(path: path)) }
        case let .resolved(real, kind):
            // A FIFO, a socket or a folder named SKILL.md is not a skill:
            // skipped without being opened.
            guard kind == .regularFile else { return kind != .directory }
            // A link to a file with another name: not opened, and its folder
            // not listed.
            guard real.last == Self.skillFileName else {
                add(.unreadable(.notASkillFile))
                return true
            }
            let path = Self.string(real)
            guard seen.insert(path).inserted else { return true }
            let others = files.entries(at: Self.string(Array(real.dropLast())))
                .map { names in names.filter { !$0.hasPrefix(".") && $0 != Self.skillFileName }.count }
            switch read(path, otherEntries: others ?? 0, folderName: name) {
            case let .success(file): add(.inside(file))
            case let .failure(reason): add(.unreadable(reason))
            }
        }
        return true
    }

    private func read(_ path: String, otherEntries: Int?, folderName: String?) -> Result<SkillFile, SkillUnreadable> {
        do {
            let bytes = try files.read(at: path, cap: VoiceLimits.maxFileBytes)
            return .success(SkillFile(path: path, bytes: bytes, otherEntries: otherEntries, folderName: folderName))
        } catch let error as OwnerOnlyFileError {
            switch error {
            case .tooLarge: return .failure(.tooLarge)
            case .notARegularFile, .symlink: return .failure(.notARegularFile)
            default: return .failure(.unreadable)
            }
        } catch {
            return .failure(.unreadable)
        }
    }

    // MARK: - The component check and the hop rule

    enum Resolution: Equatable {
        /// Every component checked; no link left on the path; what is at its end.
        case resolved([String], SkillEntryKind)
        /// A link led to this path, outside `~/.claude` and `~/.agents`;
        /// nothing there was touched.
        case outside([String])
        case missing
        /// A component before the last is not a folder.
        case notADirectory
        case tooManyLinks
    }

    /// Walks `start` from its area's root down, one `lstat` per component.
    /// At a link the walk stops, the link is resolved lexically, and the walk
    /// starts again on the resolved path — **only once that path is known to
    /// be inside**: the check that opens every walk is the hop rule for every
    /// hop, the first and the fourth alike (`start` itself is always a root's
    /// path, so it passes).
    func resolve(_ start: [String]) -> Resolution {
        var path = start
        var hops = 0
        walk: while true {
            guard let area = areas.first(where: { path.starts(with: $0) }) else { return .outside(path) }
            var index = area.count - 1
            while index < path.count {
                let prefix = Array(path[...index])
                guard let kind = files.kind(at: Self.string(prefix)) else { return .missing }
                if kind == .symlink {
                    guard hops < Self.maxHops else { return .tooManyLinks }
                    guard let destination = files.linkDestination(at: Self.string(prefix)) else { return .missing }
                    hops += 1
                    path = Self.normalize(destination, from: Array(prefix.dropLast())) + path[(index + 1)...]
                    continue walk
                }
                if index == path.count - 1 { return .resolved(path, kind) }
                guard kind == .directory else { return .notADirectory }
                index += 1
            }
            return .missing
        }
    }

    /// `destination` read against `folder`: `.` and `..` resolved by name,
    /// never by asking the file system (so nothing outside is touched to
    /// find out where a link points). Sound because `folder` has just been
    /// walked — every component of it a real folder, no link.
    static func normalize(_ destination: String, from folder: [String]) -> [String] {
        var parts = destination.hasPrefix("/") ? [] : folder
        for component in destination.split(separator: "/", omittingEmptySubsequences: true) {
            switch component {
            case ".": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(String(component))
            }
        }
        return parts
    }

    static func components(of path: String) -> [String] {
        path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }

    static func string(_ components: [String]) -> String {
        "/" + components.joined(separator: "/")
    }
}
