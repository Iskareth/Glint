//  SkillScannerTests.swift — the import view's scan of the skill folders
//  (lane B, ENGINES §3.10, THREAT-MODEL T15), in a temporary home with
//  synthetic skills.
//
//  The scanner must never touch a path outside `~/.claude` and `~/.agents`.
//  "Touch" is judged by where the kernel actually went, not by the string the
//  scanner passed: a recording file system resolves the folder part of every
//  path it is handed, so an `lstat` of `~/.claude/skills/x/SKILL.md` through a
//  linked `x` is recorded where it really landed.

import Darwin
import Foundation
import Testing
@testable import GlintCore

/// A home folder and a folder beside it that stands for anywhere outside the
/// skill folders (Documents, a dotfiles checkout), removed when the test ends.
private final class TempHome {
    let base: URL
    let home: URL
    let outside: URL

    init() {
        base = FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-skills-\(UUID().uuidString)", isDirectory: true)
        home = base.appendingPathComponent("home", isDirectory: true)
        outside = base.appendingPathComponent("outside", isDirectory: true)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    func path(_ relative: String, in root: URL? = nil) -> String {
        (root ?? home).appendingPathComponent(relative).path
    }

    func folder(_ relative: String, in root: URL? = nil) {
        try? FileManager.default.createDirectory(atPath: path(relative, in: root), withIntermediateDirectories: true)
    }

    /// A skill folder holding a `SKILL.md` named `name`, and `others` more files.
    func skill(_ relative: String, name: String, others: [String] = [], in root: URL? = nil,
               front: String = "")
    {
        folder(relative, in: root)
        let text = "---\nname: \(name)\ndescription: A synthetic skill\n\(front)---\nWrite like \(name).\n"
        FileManager.default.createFile(atPath: path(relative + "/SKILL.md", in: root), contents: Data(text.utf8))
        for other in others {
            FileManager.default.createFile(atPath: path(relative + "/" + other, in: root), contents: Data("x".utf8))
        }
    }

    func link(_ relative: String, to destination: String) {
        try? FileManager.default.createSymbolicLink(atPath: path(relative), withDestinationPath: destination)
    }
}

/// `realpath(3)`, or nil when nothing is there.
private func canonical(_ path: String) -> String? {
    guard let resolved = realpath(path, nil) else { return nil }
    defer { free(resolved) }
    return String(cString: resolved)
}

/// The real file system, recording where each call really went: the folder
/// part resolved (the kernel follows links there whatever the call), and the
/// last component too for a listing, which follows it.
private final class RecordingSkillFiles: SkillFileSystem, @unchecked Sendable {
    private let real = PosixSkillFileSystem()
    private let lock = NSLock()
    private var calls: [(call: String, path: String, landed: String)] = []

    var landed: [String] { lock.withLock { calls.map(\.landed) } }
    var requested: [(call: String, path: String)] { lock.withLock { calls.map { ($0.call, $0.path) } } }
    var reads: [String] { lock.withLock { calls.filter { $0.call == "read" }.map(\.path) } }

    private func record(_ call: String, _ path: String, followingLast: Bool) {
        let url = URL(fileURLWithPath: path)
        var landed = path
        if followingLast, let whole = canonical(path) {
            landed = whole
        } else if let folder = canonical(url.deletingLastPathComponent().path) {
            landed = folder + "/" + url.lastPathComponent
        }
        lock.withLock { calls.append((call, path, landed)) }
    }

    func kind(at path: String) -> SkillEntryKind? {
        record("lstat", path, followingLast: false)
        return real.kind(at: path)
    }

    func linkDestination(at path: String) -> String? {
        record("readlink", path, followingLast: false)
        return real.linkDestination(at: path)
    }

    func entries(at path: String) -> [String]? {
        record("list", path, followingLast: true)
        return real.entries(at: path)
    }

    func read(at path: String, cap: Int) throws -> Data {
        record("read", path, followingLast: false)
        return try real.read(at: path, cap: cap)
    }

    /// Whether any call landed in `folder` or under it.
    func touched(_ folder: URL) -> Bool {
        guard let root = canonical(folder.path) else { return false }
        return landed.contains { $0 == root || $0.hasPrefix(root + "/") }
    }
}

private func state(_ scan: SkillScan, _ folderName: String) -> SkillCandidate.State? {
    scan.candidates.first { $0.folderName == folderName }?.state
}

private func isInside(_ state: SkillCandidate.State?) -> Bool {
    if case .inside = state { return true }
    return false
}

// MARK: - The measured layout

/// The owner's Mac on 2026-10-07: 13 synced skills in one bucket beside its
/// `manifest.json` and `.bucket-*` marker, and two skills under
/// `~/.agents/skills` that `~/.claude/skills` links to by relative path.
private func measuredLayout(_ temp: TempHome) {
    temp.skill(".agents/skills/find-skills", name: "find-skills")
    temp.skill(".agents/skills/remotion-best-practices", name: "remotion", others: ["rules"])
    temp.folder(".claude/skills")
    temp.link(".claude/skills/find-skills", to: "../../.agents/skills/find-skills")
    temp.link(".claude/skills/remotion-best-practices", to: "../../.agents/skills/remotion-best-practices")
    let bucket = ".claude/skills/synced/6f38d2de_0899e4a8"
    FileManager.default.createFile(atPath: temp.path(".claude/skills/synced/.bucket-6f38d2de_0899e4a8"),
                                   contents: Data())
    for index in 1 ... 13 {
        temp.skill("\(bucket)/skill-\(index)", name: "Skill \(index)", others: index.isMultiple(of: 3) ? ["scripts"] : [])
    }
    FileManager.default.createFile(atPath: temp.path("\(bucket)/manifest.json"), contents: Data("{}".utf8))
}

@Test func theMeasuredLayoutGivesFifteenCandidates() {
    let temp = TempHome()
    measuredLayout(temp)
    let files = RecordingSkillFiles()
    let scan = SkillScanner(home: temp.home, files: files).scan()

    #expect(scan.candidates.count == 15)
    #expect(scan.skippedRoots.isEmpty)
    #expect(scan.candidates.allSatisfy { isInside($0.state) })
    // The two linked skills once each, under the root that listed them first.
    let linked = scan.candidates.filter { $0.folderName == "find-skills" }
    #expect(linked.count == 1)
    #expect(linked.first?.root == .claudeSkills)
    // Neither the manifest nor the bucket marker is ever looked at or opened.
    for (_, path) in files.requested {
        #expect(!path.hasSuffix("manifest.json") && !path.contains("/.bucket-"), "\(path)")
    }
    // Only SKILL.md is ever opened.
    #expect(files.reads.count == 15)
    #expect(files.reads.allSatisfy { $0.hasSuffix("/SKILL.md") })
}

@Test func relativeLinksResolveInside() throws {
    let temp = TempHome()
    measuredLayout(temp)
    let scan = SkillScanner(home: temp.home).scan()
    guard case let .inside(file) = state(scan, "find-skills") else {
        Issue.record("the linked skill is not read")
        return
    }
    #expect(file.path == temp.path(".agents/skills/find-skills/SKILL.md"))
    #expect(scan.candidates.first { $0.folderName == "find-skills" }?.listedPath
        == temp.path(".claude/skills/find-skills/SKILL.md"))
    #expect(file.otherEntries == 0)
    #expect(file.isTextOnly)
    guard case let .inside(remotion) = state(scan, "remotion-best-practices") else {
        Issue.record("not read")
        return
    }
    #expect(remotion.otherEntries == 1)
    #expect(!remotion.isTextOnly)
}

// MARK: - Links that lead outside

@Test func twoHopChainOutsideRootsIsNotFollowed() {
    let temp = TempHome()
    temp.skill("c", name: "Outside voice", in: temp.outside)
    temp.folder(".claude/skills")
    temp.folder(".agents/skills")
    // Hop one stays inside; hop two leaves.
    temp.link(".claude/skills/a", to: "../../.agents/skills/b")
    temp.link(".agents/skills/b", to: temp.path("c", in: temp.outside))
    let files = RecordingSkillFiles()
    let scanner = SkillScanner(home: temp.home, files: files)
    let scan = scanner.scan()

    let target = temp.path("c/SKILL.md", in: temp.outside)
    #expect(state(scan, "a") == .outside(path: target))
    // `b` leads to the same place, so it is the same candidate.
    #expect(scan.candidates.count == 1)
    #expect(!files.touched(temp.outside), "\(files.landed)")

    // Read only when the user asks for it.
    guard case let .success(file) = scanner.readOutside(target) else {
        Issue.record("an outside skill the user asks for is read")
        return
    }
    #expect(file.otherEntries == nil)
    #expect((try? file.parsed.get())?.name == "Outside voice")
}

@Test func symlinkedRootIsNotFollowed() {
    let temp = TempHome()
    // A dotfile manager's layout: `~/.agents/skills` is a link elsewhere, and
    // `~/.claude/skills/x` links into it, as the measured links do.
    temp.skill("skills/x", name: "Dotfiles voice", in: temp.outside)
    temp.folder(".agents")
    temp.link(".agents/skills", to: temp.path("skills", in: temp.outside))
    temp.folder(".claude/skills")
    temp.link(".claude/skills/x", to: "../../.agents/skills/x")
    let files = RecordingSkillFiles()
    let scan = SkillScanner(home: temp.home, files: files).scan()

    #expect(scan.skippedRoots == [temp.path(".agents/skills")])
    #expect(state(scan, "x") == .outside(path: temp.path("skills/x/SKILL.md", in: temp.outside)))
    #expect(files.reads.isEmpty)
    #expect(!files.touched(temp.outside), "\(files.landed)")
}

@Test func aLinkedAreaRootIsNotFollowed() {
    let temp = TempHome()
    temp.skill("claude/skills/y", name: "Y", in: temp.outside)
    temp.link(".claude", to: temp.path("claude", in: temp.outside))
    let files = RecordingSkillFiles()
    let scan = SkillScanner(home: temp.home, files: files).scan()
    #expect(scan.skippedRoots.contains(temp.path(".claude/skills")))
    #expect(scan.candidates.isEmpty)
    #expect(!files.touched(temp.outside))
}

@Test func aLinkThatStaysInsideIsFollowedThroughSeveralHops() {
    let temp = TempHome()
    temp.skill(".agents/skills/real", name: "Real")
    temp.folder(".claude/skills")
    temp.link(".agents/skills/hop3", to: "real")
    temp.link(".agents/skills/hop2", to: "hop3")
    temp.link(".claude/skills/start", to: "../../.agents/skills/hop2")
    let scan = SkillScanner(home: temp.home).scan()
    #expect(isInside(state(scan, "start")))
    #expect(scan.candidates.count == 1, "hop2, hop3 and real are the same skill")
}

@Test func moreThanFourHopsIsNotFollowed() {
    let temp = TempHome()
    temp.skill(".agents/skills/real", name: "Real")
    temp.folder(".claude/skills")
    temp.link(".agents/skills/l1", to: "real")
    temp.link(".agents/skills/l2", to: "l1")
    temp.link(".agents/skills/l3", to: "l2")
    temp.link(".agents/skills/l4", to: "l3")
    temp.link(".claude/skills/l5", to: "../../.agents/skills/l4")
    let scan = SkillScanner(home: temp.home).scan()
    #expect(state(scan, "l5") == .unreadable(.tooManyLinks))
}

// MARK: - What is never opened

/// A `SKILL.md` that is a link to some other file — a token, a transcript —
/// is never opened, inside the skill folders or out, by the scan or by
/// `readOutside`: the name a scan may open is `SKILL.md`, at the end of the
/// resolved path as well as the listed one (THREAT-MODEL T15, PLAN §5).
@Test func aSkillLinkedToAnotherFileIsNeverOpened() {
    let temp = TempHome()
    temp.folder(".claude/projects/p")
    FileManager.default.createFile(atPath: temp.path(".claude/.credentials.json"), contents: Data("{\"t\":\"x\"}".utf8))
    FileManager.default.createFile(atPath: temp.path(".claude/projects/p/s.jsonl"), contents: Data("{}\n".utf8))
    FileManager.default.createFile(atPath: temp.path("auth.json", in: temp.outside), contents: Data("{}".utf8))
    temp.folder(".claude/skills/token")
    temp.link(".claude/skills/token/SKILL.md", to: "../../.credentials.json")
    temp.folder(".claude/skills/transcript")
    temp.link(".claude/skills/transcript/SKILL.md", to: temp.path(".claude/projects/p/s.jsonl"))
    temp.folder(".agents/skills/away")
    temp.link(".agents/skills/away/SKILL.md", to: temp.path("auth.json", in: temp.outside))
    temp.skill(".agents/skills/plain", name: "Plain")
    let files = RecordingSkillFiles()
    let scanner = SkillScanner(home: temp.home, files: files)
    let scan = scanner.scan()

    // The one real skill is read, and nothing else is opened.
    #expect(files.reads == [temp.path(".agents/skills/plain/SKILL.md")], "\(files.reads)")
    // Nor are the folders the links point into listed.
    let listed = files.requested.filter { $0.call == "list" }.map(\.path)
    #expect(!listed.contains(temp.path(".claude")), "\(listed)")
    #expect(!listed.contains(temp.path(".claude/projects/p")), "\(listed)")
    #expect(!files.touched(temp.outside), "\(files.landed)")
    // Asked for directly, the outside file is still not opened.
    if case .success = scanner.readOutside(temp.path("auth.json", in: temp.outside)) {
        Issue.record("readOutside opened a file not named SKILL.md")
    }
    #expect(files.reads.count == 1, "\(files.reads)")
    #expect(!files.touched(temp.outside), "\(files.landed)")
    // Each is listed by its folder's name as not a skill — none as a skill
    // outside that a click would read.
    #expect(state(scan, "token") == .unreadable(.notASkillFile))
    #expect(state(scan, "transcript") == .unreadable(.notASkillFile))
    #expect(state(scan, "away") == .unreadable(.notASkillFile))
    #expect(isInside(state(scan, "plain")))
    #expect(scan.candidates.count == 4)
    #expect(scanner.readOutside(temp.path("auth.json", in: temp.outside)) == .failure(.notASkillFile))
}


@Test(.timeLimit(.minutes(1))) func aFIFOSkillIsSkippedWithoutBlocking() {
    let temp = TempHome()
    temp.folder(".agents/skills/fifo")
    #expect(mkfifo(temp.path(".agents/skills/fifo/SKILL.md"), 0o600) == 0)
    temp.skill(".agents/skills/plain", name: "Plain")
    let files = RecordingSkillFiles()
    let scan = SkillScanner(home: temp.home, files: files).scan()
    #expect(scan.candidates.map(\.folderName) == ["plain"])
    #expect(!files.reads.contains { $0.contains("/fifo/") })
}

@Test func aToleratedSyncedSkillWithoutABucketIsFound() {
    let temp = TempHome()
    temp.skill(".claude/skills/synced/loose", name: "Loose")
    let scan = SkillScanner(home: temp.home).scan()
    #expect(scan.candidates.map(\.folderName) == ["loose"])
    #expect(scan.candidates.first?.root == .claudeSynced)
}

@Test func toolsAndOtherFilesAreMarked() {
    let temp = TempHome()
    temp.skill(".agents/skills/tooled", name: "Tooled", front: "allowed-tools: Bash\n")
    temp.skill(".agents/skills/scripted", name: "Scripted", others: ["scripts", ".DS_Store", "README.md"])
    let scan = SkillScanner(home: temp.home).scan()
    guard case let .inside(tooled) = state(scan, "tooled"), case let .inside(scripted) = state(scan, "scripted") else {
        Issue.record("not read")
        return
    }
    #expect(tooled.asksForTools && !tooled.isTextOnly)
    #expect(scripted.otherEntries == 2, "hidden names are not counted")
}

@Test func aSkillOverTheReadCapIsListedUnread() {
    let temp = TempHome()
    temp.folder(".agents/skills/huge")
    FileManager.default.createFile(atPath: temp.path(".agents/skills/huge/SKILL.md"),
                                   contents: Data(count: VoiceLimits.maxFileBytes + 1))
    let scan = SkillScanner(home: temp.home).scan()
    #expect(state(scan, "huge") == .unreadable(.tooLarge))
}

// MARK: - A scan changes nothing

/// Every entry under `root`: its path, kind, size and modification time.
private func snapshot(_ root: URL) -> [String] {
    guard let walker = FileManager.default.enumerator(atPath: root.path) else { return [] }
    var entries: [String] = []
    while let relative = walker.nextObject() as? String {
        var info = stat()
        _ = lstat(root.appendingPathComponent(relative).path, &info)
        entries.append("\(relative) \(info.st_mode) \(info.st_size) \(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec)")
    }
    return entries.sorted()
}

/// T15's watcher test, for a scan: it writes nothing — in the skill folders,
/// outside them, or in Glint's voices — and the voices, and so the active
/// one, are as they were. `SkillFileSystem` has no write call at all.
@Test func scanWritesNothingAndLeavesActiveVoice() throws {
    let temp = TempHome()
    measuredLayout(temp)
    let voices = temp.base.appendingPathComponent("support/voices", isDirectory: true)
    let store = VoiceStore(folder: voices)
    _ = try store.save(name: "Active", summary: "", guide: "Stay as you are.", as: nil)
    let before = (snapshot(temp.base), store.load())

    _ = SkillScanner(home: temp.home).scan()
    _ = SkillScanner(home: temp.home).scan()

    #expect(snapshot(temp.base) == before.0)
    #expect(store.load() == before.1)
}

@Test func displayPathsAreHomeRelative() {
    let scanner = SkillScanner(home: URL(fileURLWithPath: "/Users/someone"))
    #expect(scanner.displayPath("/Users/someone/.claude/skills/x/SKILL.md") == "~/.claude/skills/x/SKILL.md")
    #expect(scanner.displayPath("/Users/someoneelse/x") == "/Users/someoneelse/x")
    #expect(scanner.path(of: .claudeSynced) == "/Users/someone/.claude/skills/synced")
}

@Test func linksAreNormalisedByName() {
    #expect(SkillScanner.normalize("../../.agents/skills/x", from: ["h", ".claude", "skills"])
        == ["h", ".agents", "skills", "x"])
    #expect(SkillScanner.normalize("/abs/./path/../x", from: ["ignored"]) == ["abs", "x"])
    #expect(SkillScanner.normalize("../../../../..", from: ["a", "b"]) == [])
}
