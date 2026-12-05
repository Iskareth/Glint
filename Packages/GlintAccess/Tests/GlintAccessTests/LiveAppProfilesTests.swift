//  LiveAppProfilesTests.swift — the shared, changing profile table: a change
//  reaches the next reader, the generation moves only on a real change, and a
//  selection read or an insertion takes exactly one snapshot (CLAUDE.md
//  pattern 5).

import Foundation
import GlintCore
import Testing
@testable import GlintAccess

@Test func anUpdateReachesTheNextCurrent() {
    let live = LiveAppProfiles()
    #expect(!live.current.profile(forBundleID: "com.example.app").excluded)

    live.setUserExclusions(["Com.Example.App"])
    #expect(live.current.profile(forBundleID: "com.example.app").excluded)
    #expect(live.overrides.userExclusions == ["com.example.app"])

    live.setSparkPlacement(.editOnly)
    #expect(live.current.profile(forBundleID: "com.apple.TextEdit").sparkPolicy == .editableOnly)

    live.setPrepareApps(false)
    #expect(live.current.profile(forBundleID: "com.google.Chrome").prepare == .none)

    live.setUserExclusions([])
    live.setSparkPlacement(.readAndEdit)
    live.setPrepareApps(true)
    #expect(!live.current.profile(forBundleID: "com.example.app").excluded)
    #expect(live.current.profile(forBundleID: "com.apple.TextEdit").sparkPolicy == .readOnlyAndEditable)
    #expect(live.current.profile(forBundleID: "com.google.Chrome").prepare == .axEnhancedUserInterface)
}

@Test func aChangeBumpsTheGeneration() {
    let live = LiveAppProfiles()
    let start = live.snapshot.generation

    live.setUserExclusions(["com.example.app"])
    let afterExclusion = live.snapshot.generation
    #expect(afterExclusion > start)

    live.setUserExclusions(["COM.EXAMPLE.APP"])
    #expect(live.snapshot.generation == afterExclusion, "the same set, cased differently, is no change")

    live.setSparkPlacement(.readAndEdit)
    live.setPrepareApps(true)
    #expect(live.snapshot.generation == afterExclusion, "a value set to what it already was is no change")

    live.setSparkPlacement(.editOnly)
    let afterPlacement = live.snapshot.generation
    #expect(afterPlacement > afterExclusion)

    live.setPrepareApps(false)
    #expect(live.snapshot.generation > afterPlacement)
}

@Test func theSnapshotsTableAndGenerationBelongTogether() {
    let live = LiveAppProfiles()
    live.setPrepareApps(false)
    let (profiles, generation) = live.snapshot
    #expect(profiles.profile(forBundleID: "com.google.Chrome").prepare == .none)
    live.setPrepareApps(true)
    let (later, laterGeneration) = live.snapshot
    #expect(later.profile(forBundleID: "com.google.Chrome").prepare == .axEnhancedUserInterface)
    #expect(laterGeneration != generation)
}

@Test func concurrentUpdatesDoNotCrash() async {
    let live = LiveAppProfiles()
    await withTaskGroup(of: Void.self) { group in
        for task in 0 ..< 8 {
            group.addTask {
                for index in 0 ..< 400 {
                    switch (task + index) % 4 {
                    case 0: live.setUserExclusions(["com.example.\(index % 7)"])
                    case 1: live.setSparkPlacement(index.isMultiple(of: 2) ? .editOnly : .readAndEdit)
                    case 2: live.setPrepareApps(index.isMultiple(of: 3))
                    default:
                        let (profiles, _) = live.snapshot
                        _ = profiles.profile(forBundleID: "com.google.Chrome")
                    }
                    _ = live.current.profile(forBundleID: "com.example.\(index % 7)")
                }
            }
        }
    }
    #expect(live.snapshot.generation > 0)
}

// MARK: - One snapshot per read and per insertion

private func reader(over live: LiveAppProfiles, _ harness: Harness) -> SelectionReader {
    SelectionReader(ax: harness.ax, liveProfiles: live, guardRail: harness.guardRail,
                    pasteboard: harness.pasteboard, clipboard: harness.clipboard, poster: harness.poster,
                    clock: harness.clock, screens: harness.screens, configuration: harness.readerConfiguration)
}

@Test func aReadTakesOneSnapshot() async {
    let harness = Harness()
    harness.stubApp(pid: 42, selectedText: "the selection")
    let live = LiveAppProfiles()
    let reader = reader(over: live, harness)

    let before = live.snapshotsTaken
    let outcome = await reader.passiveRead(harness.target())
    #expect(outcome.hasReadableText)
    #expect(live.snapshotsTaken - before == 1, "a passive read took \(live.snapshotsTaken - before) snapshots")
}

/// The explicit read at a trusted caret consults the table twice — once for
/// the profile, once for the caret — and must do both on one snapshot.
@Test func anExplicitReadAtATrustedCaretTakesOneSnapshot() async {
    let harness = Harness()
    harness.stubApp(pid: 42, selectedText: "", selectedRange: NSRange(location: 3, length: 0), value: "abc")
    let live = LiveAppProfiles()
    let reader = reader(over: live, harness)

    let before = live.snapshotsTaken
    _ = await reader.explicitRead(harness.target(trigger: .explicit))
    #expect(harness.poster.posts.isEmpty, "the trusted caret should have skipped ⌘C")
    #expect(live.snapshotsTaken - before == 1, "an explicit read took \(live.snapshotsTaken - before) snapshots")
}

@Test func anInsertionTakesOneSnapshot() async {
    var harness = Harness()
    let clock = FakeClock()
    harness.clock = clock
    harness.pasteboard.clock = clock
    let (_, focused, _) = harness.stubApp(pid: 42, selectedText: "the selection", value: "the document so far")
    harness.workspace.frontmost = RunningApp(pid: 42, bundleID: "com.example.editor", name: "Editor")
    harness.poster.onPost = { [pasteboard = harness.pasteboard, focused] keystroke, _ in
        guard keystroke == .commandV, let pasted = pasteboard.readString() else { return }
        let current = focused.values[AXAttribute.value]?.stringValue ?? ""
        focused.values[AXAttribute.value] = .string(current + pasted)
    }
    let selection = Selection(text: "the selection", range: nil, bounds: nil, isEditable: true,
                              pid: 42, bundleID: "com.example.editor", windowTitle: "Untitled",
                              boundsSource: .selectionBounds, strategyUsed: .axSelectedText)

    // The inserter's own table, apart from the reader's: the AX-only re-read
    // before the write is the reader's read, counted by the test above.
    let live = LiveAppProfiles()
    let inserter = TextInserter(ax: harness.ax, reader: harness.makeReader(), liveProfiles: live,
                                guardRail: harness.guardRail, pasteboard: harness.pasteboard,
                                clipboard: harness.clipboard, poster: harness.poster, clock: harness.clock,
                                frontmost: harness.frontmost, configuration: harness.inserterConfiguration)

    let before = live.snapshotsTaken
    let outcome = await inserter.apply("the rewritten text", to: selection, action: .replace)
    #expect(outcome == .verified(.paste))
    #expect(live.snapshotsTaken - before == 1, "an insertion took \(live.snapshotsTaken - before) snapshots")
}
