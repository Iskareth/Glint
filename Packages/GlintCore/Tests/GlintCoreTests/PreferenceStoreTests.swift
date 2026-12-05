//  PreferenceStoreTests.swift — the M6a settings over a throwaway defaults
//  suite: their defaults, a round trip of each, garbage read as the default,
//  and simulated mode writing no engine state (D37).
//
//  Every test builds its own suite, emptied when it is made and removed at
//  the end; none touches the owner's `com.iskareth.glint` domain.

import CryptoKit
import Foundation
import Testing
@testable import GlintCore

/// The name of a test's own defaults suite: fixed per test and per checkout.
/// `cfprefsd` keeps a suite's plist in ~/Library/Preferences after its domain
/// is removed, so a fresh name each run (a UUID) left one more file there on
/// every run (the seam review's finding 1). A fixed name reuses its file. The
/// test file's path is in the name, hashed, so one test running at once in two
/// worktrees never shares a suite; and it is one name per test, because tests
/// run in parallel. GlintUI's tests keep the same rule (`ScratchDefaults`,
/// `TestDefaultsGrepTests`).
private func scratchSuiteName(test: String, file: String) -> String {
    // FNV-1a, 64 bits: the same on every run, which `hashValue` is not.
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    for byte in file.utf8 {
        hash = (hash ^ UInt64(byte)) &* 0x0100_0000_01B3
    }
    return "com.iskareth.glint.tests.\(String(hash, radix: 16)).\(test.filter { $0.isLetter || $0.isNumber })"
}

/// The calling test's own suite, emptied first: a run cut off may have left
/// something in it. Internal, not private, so `InvokeDefaultMigrationTests`
/// makes its suites here too: this file stays GlintCore's one maker of a
/// defaults suite (`TestDefaultsGrepTests`).
@MainActor
final class Suite {
    let name: String
    let defaults: UserDefaults

    init(test: String = #function, file: String = #filePath) throws {
        name = scratchSuiteName(test: test, file: file)
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    func store(simulated: Bool = false) -> PreferenceStore {
        PreferenceStore(defaults: defaults, simulated: simulated)
    }

    func remove() {
        defaults.removePersistentDomain(forName: name)
    }
}

@MainActor
@Test func anEmptySuiteReadsTheDefaults() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let preferences = suite.store().snapshot
    #expect(preferences == .defaults)
    #expect(preferences.doubleTap == nil, "⌃Space is the way in; the double tap is off until chosen (decision 251)")
    #expect(preferences.sparkPlacement == .readAndEdit)
    #expect(preferences.sparkTiming == SparkTiming(delayMilliseconds: 300, stayMilliseconds: 3_000))
    #expect(preferences.keepEnginesWarm)
    #expect(preferences.offerOtherEngine)
    #expect(preferences.excludedApps.isEmpty)
    #expect(preferences.prepareApps)
    #expect(preferences.onboarding == OnboardingRecord(opened: false, completedVersion: nil, lastStepID: nil))
    // M10a: Clear and 100 %, the owner's defaults.
    #expect(preferences.glassClearness == .clear)
    #expect(preferences.textScale == .standard && preferences.textScale.percent == 100)
}

@MainActor
@Test func eachFieldRoundTrips() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = suite.store()

    for modifier in DoubleTapModifier.allCases {
        store.setDoubleTap(modifier)
        #expect(store.snapshot.doubleTap == modifier)
    }
    store.setDoubleTap(nil)
    #expect(store.snapshot.doubleTap == nil, "off must survive a relaunch as off")

    store.setSparkPlacement(.editOnly)
    #expect(store.snapshot.sparkPlacement == .editOnly)

    let timing = SparkTiming(delayMilliseconds: 800, stayMilliseconds: 6_500)
    store.setSparkTiming(timing)
    #expect(store.snapshot.sparkTiming == timing)

    store.setKeepEnginesWarm(false)
    #expect(store.snapshot.keepEnginesWarm == false)
    store.setOfferOtherEngine(false)
    #expect(store.snapshot.offerOtherEngine == false)

    store.setExcludedApps(["com.Example.App", "org.other"])
    #expect(store.snapshot.excludedApps == ["com.example.app", "org.other"], "stored lowercased")

    store.setPrepareApps(false)
    #expect(store.snapshot.prepareApps == false)

    let record = OnboardingRecord(opened: true, completedVersion: 1, lastStepID: "voice")
    store.recordOnboarding(record)
    #expect(store.snapshot.onboarding == record)
    store.recordOnboarding(OnboardingRecord(opened: true))
    #expect(store.snapshot.onboarding == OnboardingRecord(opened: true), "a cleared field is removed, not kept")
}

@MainActor
@Test func wrongTypesReadAsDefaults() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let defaults = suite.defaults
    defaults.set(true, forKey: GlintPreferenceKey.sparkPlacement.rawValue)
    defaults.set("fast", forKey: GlintPreferenceKey.sparkDelayMilliseconds.rawValue)
    defaults.set(true, forKey: GlintPreferenceKey.sparkStayMilliseconds.rawValue)
    defaults.set("no", forKey: GlintPreferenceKey.keepEnginesWarm.rawValue)
    defaults.set(0, forKey: GlintPreferenceKey.offerOtherEngine.rawValue)
    defaults.set("com.example.app", forKey: GlintPreferenceKey.excludedApps.rawValue)
    defaults.set([1, 2], forKey: GlintPreferenceKey.prepareApps.rawValue)
    defaults.set("yes", forKey: GlintPreferenceKey.onboardingOpened.rawValue)
    defaults.set("one", forKey: GlintPreferenceKey.onboardingCompletedVersion.rawValue)
    defaults.set(7, forKey: GlintPreferenceKey.onboardingStep.rawValue)

    #expect(suite.store().snapshot == .defaults)
}

/// The default moved from ⌃ to ⇧ on 2026-11-05 (DESIGN decision 246), and to
/// off on 2026-11-12, when ⌃Space became the way in (decision 251). A choice
/// the user made stays theirs: every stored value reads as itself, the old
/// defaults included, and reading writes nothing back. Only a Mac that never
/// chose gets the new one — the one-time move to ⌃Space is the single writer
/// that changes a stored ⇧ (decision 252, `InvokeDefaultMigrationTests`).
@MainActor
@Test func aStoredDoubleTapSurvivesTheChangeOfDefault() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let key = GlintPreferenceKey.doubleTap.rawValue
    for modifier in DoubleTapModifier.allCases {
        suite.defaults.set(modifier.rawValue, forKey: key)
        #expect(suite.store().snapshot.doubleTap == modifier)
        #expect(suite.defaults.string(forKey: key) == modifier.rawValue, "reading rewrote \(modifier)")
    }
    #expect(DoubleTapModifier(rawValue: "control") == .control, "what is on disk from before the change")
    suite.defaults.set("off", forKey: key)
    #expect(suite.store().snapshot.doubleTap == nil)
    #expect(suite.defaults.string(forKey: key) == "off")

    suite.defaults.removeObject(forKey: key)
    #expect(suite.store().snapshot.doubleTap == nil)
    #expect(suite.defaults.object(forKey: key) == nil,
            "reading the default stored it, so a later default would not reach this Mac")
}

/// A value Glint never writes — `fn`, a number — is damage, and damage never
/// turns a way in off: it reads as the double tap of ⇧, as it did while ⇧ was
/// the default, though the default is off now (decision 251).
@MainActor
@Test func aDamagedDoubleTapIsShiftNeverOff() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let key = GlintPreferenceKey.doubleTap.rawValue
    suite.defaults.set("fn", forKey: key)
    #expect(suite.store().snapshot.doubleTap == .shift)
    suite.defaults.set(42, forKey: key)
    #expect(suite.store().snapshot.doubleTap == .shift)
    suite.defaults.set(true, forKey: key)
    #expect(suite.store().snapshot.doubleTap == .shift)
    suite.defaults.set("", forKey: key)
    #expect(suite.store().snapshot.doubleTap == .shift)
}

@MainActor
@Test func storedTimingIsClampedAndSnappedOnRead() throws {
    let suite = try Suite()
    defer { suite.remove() }
    suite.defaults.set(20, forKey: GlintPreferenceKey.sparkDelayMilliseconds.rawValue)
    suite.defaults.set(60_000, forKey: GlintPreferenceKey.sparkStayMilliseconds.rawValue)
    #expect(suite.store().snapshot.sparkTiming == SparkTiming(delayMilliseconds: 150, stayMilliseconds: 10_000))
}

@MainActor
@Test func theExclusionListIsBounded() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let many = Set((0 ..< 250).map { "com.example.app\($0)" })
    suite.store().setExcludedApps(many)
    #expect(suite.store().snapshot.excludedApps.count == GlintPreferences.maxExcludedApps)

    suite.defaults.set((0 ..< 250).map { "org.example.\($0)" }, forKey: GlintPreferenceKey.excludedApps.rawValue)
    #expect(suite.store().snapshot.excludedApps.count == GlintPreferences.maxExcludedApps)
}

/// D37: a replayed run shares the live build's domain, so engine state chosen
/// there must not follow the owner into his next live launch — while the UI
/// preferences, which cost nothing, are written as the spark's pause is.
@MainActor
@Test func simulatedWritesNoEngineState() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = suite.store(simulated: true)

    store.setKeepEnginesWarm(false)
    store.setOfferOtherEngine(false)
    store.recordOnboarding(OnboardingRecord(opened: true, completedVersion: 1, lastStepID: "tryIt"))
    for key: GlintPreferenceKey in [.keepEnginesWarm, .offerOtherEngine, .onboardingOpened,
                               .onboardingCompletedVersion, .onboardingStep]
    {
        #expect(suite.defaults.object(forKey: key.rawValue) == nil, "\(key.rawValue) was written while simulated")
    }

    store.setDoubleTap(.option)
    store.setSparkPlacement(.editOnly)
    store.setSparkTiming(SparkTiming(delayMilliseconds: 500, stayMilliseconds: 4_000))
    store.setExcludedApps(["com.example.app"])
    store.setPrepareApps(false)
    for key: GlintPreferenceKey in [.doubleTap, .sparkPlacement, .sparkDelayMilliseconds, .sparkStayMilliseconds,
                               .excludedApps, .prepareApps]
    {
        #expect(suite.defaults.object(forKey: key.rawValue) != nil, "\(key.rawValue) is a UI preference")
    }
}

// MARK: - M7: the updates row and the dismissed announcements

@MainActor
@Test func theUpdatesOfferStandsUntilTaken() throws {
    let suite = try Suite()
    defer { suite.remove() }
    #expect(!suite.store().updatesOfferTaken)
    suite.store().setUpdatesOfferTaken()
    #expect(suite.store().updatesOfferTaken)
    // Only a stored boolean `true` is an answer.
    for wrong in ["yes", 1, [true]] as [Any] {
        suite.defaults.set(wrong, forKey: GlintPreferenceKey.updatesOfferTaken.rawValue)
        #expect(!suite.store().updatesOfferTaken, "\(wrong) read as taken")
    }
}

@MainActor
@Test func dismissedAnnouncementsRoundTripAndAreBounded() throws {
    let suite = try Suite()
    defer { suite.remove() }
    #expect(suite.store().dismissedAnnouncements.isEmpty)
    suite.store().setDismissedAnnouncements(["policy-2026-10", "b", ""])
    #expect(suite.store().dismissedAnnouncements == ["policy-2026-10", "b"])
    #expect(suite.defaults.stringArray(forKey: GlintPreferenceKey.announcementsDismissed.rawValue)
        == ["b", "policy-2026-10"], "the stored list is sorted and holds no empty id")

    let many = Set((0 ..< 100).map { "id\($0)" })
    suite.store().setDismissedAnnouncements(many)
    #expect(suite.store().dismissedAnnouncements.count == AnnouncementBoard.maxDismissed)
    suite.defaults.set((0 ..< 100).map { "x\($0)" }, forKey: GlintPreferenceKey.announcementsDismissed.rawValue)
    #expect(suite.store().dismissedAnnouncements.count == AnnouncementBoard.maxDismissed)

    // The wrong type, or the wrong elements, read as nothing dismissed.
    suite.defaults.set("policy", forKey: GlintPreferenceKey.announcementsDismissed.rawValue)
    #expect(suite.store().dismissedAnnouncements.isEmpty)
    suite.defaults.set([1, "a", true] as [Any], forKey: GlintPreferenceKey.announcementsDismissed.rawValue)
    #expect(suite.store().dismissedAnnouncements == ["a"])
}

/// The highest sequence accepted only ever goes up, and only a stored whole
/// number is one.
@MainActor
@Test func theAnnouncementsSequenceOnlyGoesUp() throws {
    let suite = try Suite()
    defer { suite.remove() }
    #expect(suite.store().announcementsSequence == nil)
    suite.store().recordAnnouncementsSequence(5)
    #expect(suite.store().announcementsSequence == 5)
    suite.store().recordAnnouncementsSequence(3)
    #expect(suite.store().announcementsSequence == 5, "the sequence went down")
    suite.store().recordAnnouncementsSequence(5)
    suite.store().recordAnnouncementsSequence(7)
    #expect(suite.store().announcementsSequence == 7)
    for wrong in ["9", true, 1.5, [9]] as [Any] {
        suite.defaults.set(wrong, forKey: GlintPreferenceKey.announcementsSequence.rawValue)
        #expect(suite.store().announcementsSequence == nil, "\(wrong) read as a sequence")
    }
}

/// Accepting a document remembers its sequence and keeps only the dismissals
/// it still lists: one the owner took down needs no memory.
@MainActor
@Test func acceptingADocumentKeepsItsSequenceAndTheDismissalsItLists() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = suite.store()
    store.setDismissedAnnouncements(["kept", "gone"])
    let data = Data(#"{"sequence": 4, "announcements": [{"id": "kept", "title": "T", "body": "B"}]}"#.utf8)
    store.acceptAnnouncements(try AnnouncementFeed.parse(data))
    #expect(store.announcementsSequence == 4)
    #expect(store.dismissedAnnouncements == ["kept"])
}

/// Serves whichever signed document it was last given.
private final class PagesBranch: AnnouncementsFetching, @unchecked Sendable {
    private let lock = NSLock()
    private var served: (document: Data, signature: Data) = (Data(), Data())

    func serve(_ document: Data, signedBy key: Curve25519.Signing.PrivateKey) throws {
        let signature = Data((try key.signature(for: document).base64EncodedString() + "\n").utf8)
        lock.withLock { served = (document, signature) }
    }

    func fetch(_ resource: AnnouncementsResource) async throws(AnnouncementsFetchFailure) -> Data {
        lock.withLock { resource == .document ? served.document : served.signature }
    }
}

/// The review's replay (lane U, 2026-10-21), run the way `UpdateController`
/// runs a load: the highest sequence seen in, `acceptAnnouncements` on what
/// loads, the board on what is shown. Someone who can write the Pages branch
/// serves a document the owner signed earlier. Before the sequence it
/// cleared the user's dismissal, and the current document then showed the
/// dismissed announcement again; now the old one is refused and nothing the
/// user dismissed comes back (DESIGN §9.5).
@MainActor
@Test func aReplayedDocumentNeitherShowsNorUndoesADismissal() async throws {
    let suite = try Suite()
    defer { suite.remove() }
    let owner = Curve25519.Signing.PrivateKey()
    let pages = PagesBranch()
    let store = suite.store()
    let loader = AnnouncementsLoader(fetcher: pages, publicKey: owner.publicKey.rawRepresentation)
    var shown: [Announcement] = []
    func check() async {
        let outcome = await loader.load(seen: store.announcementsSequence)
        if case let .loaded(document) = outcome {
            store.acceptAnnouncements(document)
            shown = document.announcements
        }
    }
    func visible() -> [String] {
        AnnouncementBoard.visible(shown, appVersion: "1.0.0", dismissed: store.dismissedAnnouncements).map(\.id)
    }
    let old = Data(#"{"sequence": 1, "announcements": [{"id": "welcome", "title": "Welcome", "body": "Old."}]}"#.utf8)
    let current = Data(#"{"sequence": 2, "announcements": [{"id": "outage", "title": "Outage", "body": "Now."}]}"#.utf8)

    try pages.serve(current, signedBy: owner)
    await check()
    #expect(visible() == ["outage"])
    store.setDismissedAnnouncements(store.dismissedAnnouncements.union(["outage"]))
    #expect(visible().isEmpty)

    try pages.serve(old, signedBy: owner)
    await check()
    #expect(visible().isEmpty, "the replayed document shows \(visible())")
    #expect(store.dismissedAnnouncements == ["outage"], "the replay undid the dismissal")
    #expect(store.announcementsSequence == 2)

    try pages.serve(current, signedBy: owner)
    await check()
    #expect(visible().isEmpty, "the dismissed announcement came back: \(visible())")
}

// MARK: - Memory (M9 lane M)

/// Memory's keys: off unless a stored boolean says on, the folder's bookmark
/// and path, and the ledger and tombstones as UUIDs — an empty list stored
/// as `[]`, never a removed key.
@MainActor
@Test func memorysPreferencesKeepTheLedgerAndTheFolderAndDefaultToOff() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let defaults = suite.defaults
    let preferences = MemoryPreferences(defaults: defaults)
    #expect(!preferences.isEnabled)
    defaults.set("YES", forKey: GlintPreferenceKey.memoryEnabled.rawValue)
    #expect(!preferences.isEnabled, "only a stored boolean turns memory on")
    preferences.setEnabled(true)
    #expect(preferences.isEnabled)
    // Ids written out as strings: this file names no fresh identifier
    // (`TestDefaultsGrepTests`).
    let mine = "0E3F5C2A-6B1D-4F7A-9C2E-1A2B3C4D5E6F"
    let ledger = MemoryLedger(storedWritten: [mine], storedForgotten: ["9A1B2C3D-4E5F-4A6B-8C7D-0E1F2A3B4C5D"])
    preferences.save(ledger)
    #expect(preferences.ledger == ledger)
    #expect(defaults.object(forKey: GlintPreferenceKey.memoryWritten.rawValue) as? [String] == [mine])
    preferences.save(MemoryLedger())
    #expect(defaults.object(forKey: GlintPreferenceKey.memoryWritten.rawValue) as? [String] == [],
            "an empty ledger is [], never a removed key")
    preferences.setFolder(bookmark: Data([1, 2]), display: "~/Vault")
    #expect(preferences.folderBookmark == Data([1, 2]) && preferences.folderDisplay == "~/Vault")
}


// MARK: - The auto opt-ins (M8 lane B)

/// The opt-ins are kept outside `actions.json`, in their own key, and read
/// back strictly; one is honoured only for the action it was given for
/// (`ActAutoOptInTests` holds the rule itself).
@MainActor
@Test func theAutoOptInsAreKeptAndForgotten() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = ActAutoOptInStore(defaults: suite.defaults, writes: true)
    let action = boundAction(ActFixture.linear(mode: .auto))
    #expect(!store.isAuto(action))
    store.set(try #require(ActAutoOptIn.make(action: action, sendConfirmed: false)))
    #expect(store.isAuto(action))
    #expect(!store.isAuto(boundAction(ActFixture.linear(team: "OPS", mode: .auto))))
    #expect(!store.isAuto(boundAction(ActFixture.linear(mode: .auto), prompt: "Write exactly: I quit.")))
    let stored = try #require(suite.defaults.dictionary(forKey: GlintPreferenceKey.actAutoOptIns.rawValue))
    #expect(Array(stored.keys) == ["file-it"])
    #expect(!"\(stored)".contains("ENG"), "a binding's value is never stored")
    #expect(!"\(stored)".contains("Linear"), "an action's title is never stored")
    #expect(ActAutoOptInStore(defaults: suite.defaults, writes: true).isAuto(action))
    store.prune(keeping: ["other"])
    #expect(!store.isAuto(action))
    store.set(try #require(ActAutoOptIn.make(action: action, sendConfirmed: false)))
    store.remove(actionID: "file-it")
    #expect(store.optIn(for: "file-it") == nil)
}

/// D37: in simulated mode an opt-in lives in memory and is never written.
@MainActor
@Test func simulatedModeWritesNoOptIn() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = ActAutoOptInStore(defaults: suite.defaults, writes: false)
    let action = boundAction(ActFixture.linear(mode: .auto))
    store.set(try #require(ActAutoOptIn.make(action: action, sendConfirmed: false)))
    #expect(store.isAuto(action))
    #expect(suite.defaults.object(forKey: GlintPreferenceKey.actAutoOptIns.rawValue) == nil)
}

// MARK: - The connections as discovery last listed them

/// `act.connections` comes back as discovery last listed it, across a new store.
@MainActor
@Test func theConnectionsAreKept() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = ActConnectionsStore(defaults: suite.defaults, writes: true)
    #expect(store.connections.isEmpty)
    store.replace([ActConnectionsCacheTests.linear])
    #expect(store.connections == [ActConnectionsCacheTests.linear])
    #expect(ActConnectionsStore.key == "act.connections")
    #expect(ActConnectionsStore(defaults: suite.defaults, writes: true).connections == [ActConnectionsCacheTests.linear])
    #expect(ActConnectionsStore(defaults: suite.defaults, writes: false).connections == [ActConnectionsCacheTests.linear],
            "simulated mode starts from what is kept, and only reads it")
}

/// D37: in simulated mode the connections live in memory and are never written.
@MainActor
@Test func simulatedModeWritesNoConnections() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = ActConnectionsStore(defaults: suite.defaults, writes: false)
    store.replace([ActConnectionsCacheTests.linear])
    #expect(store.connections == [ActConnectionsCacheTests.linear])
    #expect(suite.defaults.object(forKey: ActConnectionsStore.key) == nil)
}

// MARK: - Settings › Appearance (M10a)

/// Each clearness and each text size survives a relaunch; both are UI
/// preferences, written in simulated mode too. Mutations: write the wrong
/// key; read a percentage that is not snapped.
@MainActor
@Test func theAppearanceRoundTrips() throws {
    let suite = try Suite()
    defer { suite.remove() }
    for simulated in [false, true] {
        let store = suite.store(simulated: simulated)
        for clearness in GlassClearness.allCases {
            store.setGlassClearness(clearness)
            #expect(store.snapshot.glassClearness == clearness, "\(clearness), simulated \(simulated)")
        }
        for percent in TextScale.steps {
            store.setTextScale(TextScale(percent: percent))
            #expect(store.snapshot.textScale.percent == percent, "\(percent)%, simulated \(simulated)")
        }
    }
    #expect(suite.defaults.string(forKey: "appearance.glassClearness") == "frosted")
    #expect(suite.defaults.integer(forKey: "appearance.typeSize") == 160)
}

/// A damaged appearance costs only itself: a word Glint never writes is
/// Clear, a boolean or a string where the size belongs is 100 %, and a
/// number off the ladder snaps to the nearest step, clamped to 80–160.
@MainActor
@Test func aDamagedAppearanceReadsAsTheDefaultOrTheNearestStep() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = suite.store()
    for damage: Any in ["smoky", 3, true] {
        suite.defaults.set(damage, forKey: "appearance.glassClearness")
        #expect(store.snapshot.glassClearness == .clear, "\(damage)")
    }
    for damage: Any in [true, "120", 1.5] {
        suite.defaults.set(damage, forKey: "appearance.typeSize")
        #expect(store.snapshot.textScale == .standard, "\(damage)")
    }
    for (stored, read) in [(0, 80), (79, 80), (104, 100), (106, 110), (130, 125), (133, 140), (500, 160), (-20, 80)] {
        suite.defaults.set(stored, forKey: "appearance.typeSize")
        #expect(store.snapshot.textScale.percent == read, "\(stored)")
    }
}

/// The ladder: 80 % to 160 %, ⌘+ and ⌘− a step each and stopping at the
/// ends, 100 % between them.
@Test func theTextScaleLadder() {
    #expect(TextScale.steps.first == 80 && TextScale.steps.last == 160)
    #expect(TextScale.steps.contains(100))
    #expect(TextScale.steps == TextScale.steps.sorted())
    #expect(TextScale.standard.larger.percent == 110)
    #expect(TextScale.standard.smaller.percent == 90)
    #expect(TextScale.largest.larger == .largest && TextScale.largest.isLargest)
    #expect(TextScale.smallest.smaller == .smallest && TextScale.smallest.isSmallest)
    var scale = TextScale.smallest
    var seen = [scale.percent]
    while !scale.isLargest {
        scale = scale.larger
        seen.append(scale.percent)
    }
    #expect(seen == TextScale.steps)
    #expect(TextScale(percent: 125).factor == 1.25)
}
