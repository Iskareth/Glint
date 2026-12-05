//  MemoryFolderTests.swift — which folders may hold memories, and what
//  Settings › Memory says of the one chosen (M9 lane M, THREAT-MODEL T31,
//  T35). The refusals decide where Glint writes: mutation-tested.

import Foundation
import Testing
@testable import GlintCore

private let home = URL(fileURLWithPath: "/Users/someone", isDirectory: true)
private let support = home.appendingPathComponent("Library/Application Support/Glint", isDirectory: true)

private func facts(_ path: String, exists: Bool = true, symlink: Bool = false, directory: Bool = true,
                   owned: Bool = true, exclusive: Bool = true, ubiquitous: Bool = false) -> MemoryFolderFacts
{
    MemoryFolderFacts(exists: exists, isSymlink: symlink, isDirectory: directory, ownedByUser: owned,
                      createsExclusively: exclusive, isUbiquitous: ubiquitous, resolvedPath: path)
}

private func assess(_ path: String, _ facts: MemoryFolderFacts) -> MemoryFolderState {
    MemoryFolderRules.assess(path: path, facts: facts, home: home, support: support)
}

@Test func anOrdinaryVaultIsReady() {
    let vault = "/Users/someone/Documents/Vault"
    #expect(assess(vault, facts(vault)) == .ready(path: vault, sync: .notDetected))
}

@Test(arguments: [
    "/Users/someone/Library/Application Support/Glint",
    "/Users/someone/Library/Application Support/Glint/pinned",
    "/Users/someone/.claude", "/Users/someone/.claude/skills/x",
    "/Users/someone/.codex", "/Users/someone/.agents/skills",
])
func glintsOwnAndTheToolsFoldersAreRefused(_ path: String) {
    let state = assess(path, facts(path))
    #expect(state == .refused(path: path, .insideGlint) || state == .refused(path: path, .insideToolConfiguration),
            "\(path) was \(state)")
}

/// Glint writes to `<chosen>/Glint`, not to the folder chosen — so the
/// folder that holds Glint's own is refused too: chosen, its `Glint/` would
/// be Glint's Application Support folder, and notes, temporaries and the
/// sweep would land beside `claude-cwd` and `actions.json` (the M9 review,
/// finding 3, which saw a note written there). Its neighbours stay usable.
@Test func theFolderThatHoldsGlintsOwnIsRefused() {
    let parent = "/Users/someone/Library/Application Support"
    #expect(assess(parent, facts(parent)) == .refused(path: parent, .insideGlint))
    let shown = "/Users/someone/Documents/Looks fine"
    #expect(assess(shown, facts(parent)) == .refused(path: shown, .insideGlint), "through a link")
    for path in ["/Users/someone/Library", "/Users/someone/Library/Application Support/Obsidian",
                 "/Users/someone"]
    {
        #expect(assess(path, facts(path)).isReady, "\(path)")
    }
}

/// Inside, by whole components: a sibling whose name starts the same is not
/// inside.
@Test func insideMeansWholeComponents() {
    for path in ["/Users/someone/.claudette", "/Users/someone/Library/Application Support/Glint Notes"] {
        #expect(assess(path, facts(path)).isReady, "\(path)")
    }
    #expect(MemoryFolderRules.isInside(URL(fileURLWithPath: "/a/b/c"), URL(fileURLWithPath: "/a/b")))
    #expect(!MemoryFolderRules.isInside(URL(fileURLWithPath: "/a/bc"), URL(fileURLWithPath: "/a/b")))
}

/// The resolved path is what is compared: a folder that only looks like the
/// user's, through a link, is still refused.
@Test func theRefusalComparesTheResolvedPath() {
    let shown = "/Users/someone/Documents/Shortcut"
    let state = assess(shown, facts("/Users/someone/.claude/skills"))
    #expect(state == .refused(path: shown, .insideToolConfiguration))
}

@Test func aLinkAFileAnotherUsersFolderAndAReplacingVolumeAreRefused() {
    let path = "/Users/someone/Vault"
    #expect(assess(path, facts(path, symlink: true)) == .refused(path: path, .symlink))
    #expect(assess(path, facts(path, directory: false)) == .refused(path: path, .notAFolder))
    #expect(assess(path, facts(path, owned: false)) == .refused(path: path, .notOwned))
    #expect(assess(path, facts(path, exclusive: false)) == .refused(path: path, .cannotCreateExclusively))
    #expect(assess(path, facts(path, exists: false)) == .missing(path: path))
}

@Test func iCloudAndTheFileProvidersAreDetectedAsSyncing() {
    for path in ["/Users/someone/Library/Mobile Documents/iCloud~md~obsidian/Documents/Vault",
                 "/Users/someone/Library/CloudStorage/Dropbox/Vault"]
    {
        #expect(assess(path, facts(path)) == .ready(path: path, sync: .detected), "\(path)")
    }
    let documents = "/Users/someone/Documents/Vault"
    #expect(assess(documents, facts(documents, ubiquitous: true)) == .ready(path: documents, sync: .detected))
}

@Test func aBookmarkThatDoesNotResolveIsNotConnectedOrLost() {
    let external = "/Volumes/Backup/Vault"
    #expect(MemoryFolderRules.unresolved(storedPath: external, volumeExists: { _ in false })
        == .notConnected(path: external))
    #expect(MemoryFolderRules.unresolved(storedPath: external, volumeExists: { _ in true }) == .lost(path: external))
    #expect(MemoryFolderRules.unresolved(storedPath: "/Users/someone/Gone", volumeExists: { _ in false })
        == .lost(path: "/Users/someone/Gone"))
    #expect(MemoryFolderRules.unresolved(storedPath: nil, volumeExists: { _ in true }) == .lost(path: nil))
}

@Test func onlyAReadyFolderIsEverUsed() {
    let states: [MemoryFolderState] = [
        .notChosen, .missing(path: "/x"), .notConnected(path: "/x"), .lost(path: nil),
        .refused(path: "/x", .symlink), .ready(path: "/x", sync: .detected),
    ]
    #expect(states.filter(\.isReady) == [.ready(path: "/x", sync: .detected)])
}

/// Settings › Privacy names the folder memories went to (DESIGN decision
/// 227; the M9 review, finding M9R-3): while it is ready, the resolved one;
/// with memory off and the folder not resolved this run — `notChosen`,
/// though a folder was chosen — the path stored beside the bookmark, which
/// names it without resolving the bookmark or reading the folder; nothing
/// with no folder ever chosen, and nothing for a folder Settings › Memory
/// found missing, disconnected, lost or refused. Mutation: `notChosen`
/// names nothing.
@Test func privacyNamesTheChosenFolderEvenWithMemoryOff() {
    let vault = "/Users/someone/Documents/Vault"
    let stored = URL(fileURLWithPath: vault, isDirectory: true)
    // Memory off since launch, a folder chosen before: named.
    #expect(MemoryFolderRules.privacyFolder(state: .notChosen, readyURL: nil, storedPath: vault) == stored)
    // Never chosen: nothing; a stored path that is not one, nothing.
    #expect(MemoryFolderRules.privacyFolder(state: .notChosen, readyURL: nil, storedPath: nil) == nil)
    #expect(MemoryFolderRules.privacyFolder(state: .notChosen, readyURL: nil, storedPath: "") == nil)
    #expect(MemoryFolderRules.privacyFolder(state: .notChosen, readyURL: nil, storedPath: "Vault") == nil)
    // Ready: the resolved folder, wherever the bookmark followed it.
    let moved = URL(fileURLWithPath: "/Users/someone/Moved", isDirectory: true)
    #expect(MemoryFolderRules.privacyFolder(state: .ready(path: moved.path, sync: .notDetected), readyURL: moved,
                                            storedPath: vault) == moved)
    // Resolved and not ready: Settings › Memory says why; Privacy names none.
    for state: MemoryFolderState in [.missing(path: vault), .notConnected(path: vault), .lost(path: vault),
                                     .refused(path: vault, .symlink)]
    {
        #expect(MemoryFolderRules.privacyFolder(state: state, readyURL: nil, storedPath: vault) == nil, "\(state)")
    }
}

/// A real bookmark of a real folder: plain, and it resolves to the folder.
@Test func aBookmarkIsPlainAndResolves() throws {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("glint-bookmark-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let bookmarks = FoundationMemoryBookmarks()
    let data = try bookmarks.bookmark(folder)
    let resolved = try #require(bookmarks.resolve(data))
    #expect(resolved.url.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path)
    #expect(bookmarks.resolve(Data("not a bookmark".utf8)) == nil)
}
