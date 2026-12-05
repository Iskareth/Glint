//  PreferenceStore.swift — `GlintPreferences` over `UserDefaults`, through the
//  one key table (`GlintPreferenceKey`; the owner's decision of 2026-10-10: no
//  Defaults package).
//
//  **Reading never trusts what is stored.** The defaults domain is a plist the
//  user — or anything running as the user — can edit, so a value of the wrong
//  type (a string where a switch belongs, a number where a list belongs, a
//  boolean where milliseconds belong) reads as that field's default, and a
//  number out of range is clamped and snapped (`SparkTiming`). A damaged key
//  costs that one setting, never a crash and never another setting.
//
//  **Simulated mode writes no engine state** (D37): keep warm, offer the other
//  engine and the onboarding record are not written while `simulated`, as
//  `EnginePreferences(writes:)` already keeps a replayed run's engine choice
//  out of the live build. UI preferences — the double tap, where the spark
//  shows, its timing, the excluded apps, the preparation switch — are written,
//  as the spark's pause is today: UI work in `--simulated` is real work.

import Foundation

@MainActor
public final class PreferenceStore {
    private let defaults: UserDefaults
    /// Whether this run replays recordings (`Tools/run.sh --simulated`).
    public let simulated: Bool

    public init(defaults: UserDefaults = .standard, simulated: Bool) {
        self.defaults = defaults
        self.simulated = simulated
    }

    // MARK: - Reading

    public var snapshot: GlintPreferences {
        let fallback = GlintPreferences.defaults
        return GlintPreferences(
            doubleTap: doubleTap,
            sparkPlacement: string(.sparkPlacement).flatMap(SparkPlacement.init(rawValue:))
                ?? fallback.sparkPlacement,
            sparkTiming: SparkTiming(
                delayMilliseconds: integer(.sparkDelayMilliseconds) ?? fallback.sparkTiming.delayMilliseconds,
                stayMilliseconds: integer(.sparkStayMilliseconds) ?? fallback.sparkTiming.stayMilliseconds
            ),
            keepEnginesWarm: boolean(.keepEnginesWarm) ?? fallback.keepEnginesWarm,
            offerOtherEngine: boolean(.offerOtherEngine) ?? fallback.offerOtherEngine,
            excludedApps: excludedApps,
            prepareApps: boolean(.prepareApps) ?? fallback.prepareApps,
            onboarding: OnboardingRecord(
                opened: boolean(.onboardingOpened) ?? false,
                completedVersion: integer(.onboardingCompletedVersion),
                lastStepID: string(.onboardingStep)
            ),
            glassClearness: string(.glassClearness).flatMap(GlassClearness.init(rawValue:)) ?? fallback.glassClearness,
            textScale: integer(.textScale).map(TextScale.init(percent:)) ?? fallback.textScale
        )
    }

    /// Absent is the default, off since ⌃Space became the way in (decision
    /// 251); `off` is nil. Anything else Glint never writes — `fn`, a number,
    /// an empty string — is damage, and reads as ⇧, never as off: a damaged
    /// value must not take the user's way in away, and it may have been the
    /// only one.
    private var doubleTap: DoubleTapModifier? {
        guard let object = defaults.object(forKey: GlintPreferenceKey.doubleTap.rawValue) else {
            return GlintPreferences.defaults.doubleTap
        }
        guard let stored = object as? String else { return Self.doubleTapIfDamaged }
        if stored == Self.doubleTapOff { return nil }
        return DoubleTapModifier(rawValue: stored) ?? Self.doubleTapIfDamaged
    }

    /// What a damaged stored double tap reads as: on, and on the key that was
    /// the default before ⌃Space.
    static let doubleTapIfDamaged: DoubleTapModifier = .shift

    private var excludedApps: Set<String> {
        guard let stored = defaults.object(forKey: GlintPreferenceKey.excludedApps.rawValue) as? [Any] else { return [] }
        var ids: Set<String> = []
        for case let id as String in stored {
            let key = id.lowercased()
            guard !key.isEmpty, !ids.contains(key) else { continue }
            guard ids.count < GlintPreferences.maxExcludedApps else { break }
            ids.insert(key)
        }
        return ids
    }

    /// What `doubleTap` stores for off.
    static let doubleTapOff = "off"

    private func string(_ key: GlintPreferenceKey) -> String? {
        defaults.object(forKey: key.rawValue) as? String
    }

    /// A stored boolean, and only a boolean: `1` written as an integer, or the
    /// string `"YES"`, is the wrong type here, and reads as the default.
    private func boolean(_ key: GlintPreferenceKey) -> Bool? {
        guard let number = defaults.object(forKey: key.rawValue) as? NSNumber,
              CFGetTypeID(number) == CFBooleanGetTypeID()
        else { return nil }
        return number.boolValue
    }

    /// A stored whole number, and not a boolean (which `NSNumber` would
    /// otherwise answer as 0 or 1) nor a fraction.
    private func integer(_ key: GlintPreferenceKey) -> Int? {
        guard let number = defaults.object(forKey: key.rawValue) as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID()
        else { return nil }
        let value = number.doubleValue
        guard value.isFinite, value == value.rounded(), abs(value) < Double(Int32.max) else { return nil }
        return Int(value)
    }

    // MARK: - Writing

    /// nil is off.
    public func setDoubleTap(_ modifier: DoubleTapModifier?) {
        defaults.set(modifier?.rawValue ?? Self.doubleTapOff, forKey: GlintPreferenceKey.doubleTap.rawValue)
    }

    public func setSparkPlacement(_ placement: SparkPlacement) {
        defaults.set(placement.rawValue, forKey: GlintPreferenceKey.sparkPlacement.rawValue)
    }

    /// Already clamped and snapped: a `SparkTiming` cannot hold anything else.
    public func setSparkTiming(_ timing: SparkTiming) {
        defaults.set(timing.delayMilliseconds, forKey: GlintPreferenceKey.sparkDelayMilliseconds.rawValue)
        defaults.set(timing.stayMilliseconds, forKey: GlintPreferenceKey.sparkStayMilliseconds.rawValue)
    }

    /// Engine state: not written while simulated (D37).
    public func setKeepEnginesWarm(_ on: Bool) {
        guard !simulated else { return }
        defaults.set(on, forKey: GlintPreferenceKey.keepEnginesWarm.rawValue)
    }

    /// Engine state: not written while simulated (D37).
    public func setOfferOtherEngine(_ on: Bool) {
        guard !simulated else { return }
        defaults.set(on, forKey: GlintPreferenceKey.offerOtherEngine.rawValue)
    }

    /// Lowercased, sorted so the stored list is stable, and at most
    /// `GlintPreferences.maxExcludedApps`.
    public func setExcludedApps(_ ids: Set<String>) {
        let stored = Set(ids.map { $0.lowercased() }.filter { !$0.isEmpty })
            .sorted()
            .prefix(GlintPreferences.maxExcludedApps)
        defaults.set(Array(stored), forKey: GlintPreferenceKey.excludedApps.rawValue)
    }

    public func setPrepareApps(_ on: Bool) {
        defaults.set(on, forKey: GlintPreferenceKey.prepareApps.rawValue)
    }

    /// Settings › Appearance (M10a): UI preferences, written in simulated
    /// mode too, as the spark's are.
    public func setGlassClearness(_ clearness: GlassClearness) {
        defaults.set(clearness.rawValue, forKey: GlintPreferenceKey.glassClearness.rawValue)
    }

    /// Already on the ladder: a `TextScale` cannot hold anything else.
    public func setTextScale(_ scale: TextScale) {
        defaults.set(scale.percent, forKey: GlintPreferenceKey.textScale.rawValue)
    }

    /// Onboarding state: not written while simulated (D37) — `AppModel` [App]
    /// keeps the run's copy in memory. Its one caller is
    /// `AppModel.recordOnboarding`, the single writer.
    public func recordOnboarding(_ record: OnboardingRecord) {
        guard !simulated else { return }
        defaults.set(record.opened, forKey: GlintPreferenceKey.onboardingOpened.rawValue)
        set(record.completedVersion, for: .onboardingCompletedVersion)
        set(record.lastStepID, for: .onboardingStep)
    }

    // MARK: - Updates and announcements (M7)

    /// Whether the menu bar's one-time `Check for updates automatically…`
    /// row was taken: opened, or the switch in About used. Only a stored
    /// `true` is taken.
    public var updatesOfferTaken: Bool {
        boolean(.updatesOfferTaken) ?? false
    }

    public func setUpdatesOfferTaken() {
        defaults.set(true, forKey: GlintPreferenceKey.updatesOfferTaken.rawValue)
    }

    /// The announcement ids the user dismissed: strings only, at most
    /// `AnnouncementBoard.maxDismissed`, anything else in the list skipped.
    public var dismissedAnnouncements: Set<String> {
        guard let stored = defaults.object(forKey: GlintPreferenceKey.announcementsDismissed.rawValue) as? [Any]
        else { return [] }
        var ids: Set<String> = []
        for case let id as String in stored where !id.isEmpty {
            guard ids.count < AnnouncementBoard.maxDismissed else { break }
            ids.insert(id)
        }
        return ids
    }

    /// Sorted, so the stored list is stable, and capped.
    public func setDismissedAnnouncements(_ ids: Set<String>) {
        let stored = ids.filter { !$0.isEmpty }.sorted().prefix(AnnouncementBoard.maxDismissed)
        defaults.set(Array(stored), forKey: GlintPreferenceKey.announcementsDismissed.rawValue)
    }

    /// The highest `sequence` of a signed announcements document this Mac
    /// accepted, or nil before the first (or when what is stored is not a
    /// whole number).
    public var announcementsSequence: Int? {
        integer(.announcementsSequence)
    }

    /// Kept only when it is higher than what is stored: the number never goes
    /// down.
    public func recordAnnouncementsSequence(_ sequence: Int) {
        if let stored = announcementsSequence, stored >= sequence { return }
        defaults.set(sequence, forKey: GlintPreferenceKey.announcementsSequence.rawValue)
    }

    /// A signed document the loader accepted: its sequence remembered, and
    /// only the dismissals it still lists kept (`AnnouncementBoard`).
    public func acceptAnnouncements(_ document: AnnouncementDocument) {
        recordAnnouncementsSequence(document.sequence)
        setDismissedAnnouncements(AnnouncementBoard.dismissedKept(dismissedAnnouncements, after: document.announcements))
    }

    // MARK: - ⌃Space (decision 252)

    /// Whether the one-time move to ⌃Space has run. Only a stored `true` is.
    public var invokeDefaultMigrated: Bool {
        boolean(.invokeDefaultMigrated) ?? false
    }

    /// The one-time move to ⌃Space (`InvokeDefaultMigration`): once, behind
    /// its own flag, a Mac with no invoke chord gets ⌃Space through
    /// `storeDefaultChord` — KeyboardShortcuts' write, which says whether it
    /// stored — and its stored ⇧ gives way; a Mac with a chord keeps both.
    /// Until a ⌃Space press has reached Glint the old default's ⇧ gives way
    /// to the double tap of ⌃, marked as Glint's (decision 280). Written in
    /// simulated mode too: the chord and the tap are UI preferences (D37).
    ///
    /// - Parameters:
    ///   - invokeChordStored: KeyboardShortcuts holds an invoke chord now.
    ///   - defaultChordID: ⌃Space's id (`KeyboardAccess.chordID`), to ask
    ///     whether it has been seen working.
    @discardableResult
    public func migrateInvokeDefaultOnce(invokeChordStored: Bool, defaultChordID: String,
                                         storeDefaultChord: () -> Bool) -> InvokeDefaultMigration.Outcome
    {
        guard !invokeDefaultMigrated else { return .alreadyRun }
        guard !invokeChordStored else {
            markInvokeDefaultMigrated()
            return .chordKept
        }
        let stored = storeDefaultChord()
        let chord = InvokeChordState(stored: stored, seenWorking: isChordSeenWorking(defaultChordID))
        let change = InvokeDefaultMigration.tapChange(storedDoubleTap: string(.doubleTap), defaultChord: chord)
        switch change {
        case .keep: break
        case .turnOff: setDoubleTap(nil)
        case .turnOnShift: setDoubleTap(.shift)
        case .standInTap:
            setStandInTapMark(.glint)
            setDoubleTap(KeyboardAccess.fallbackTap)
        }
        guard stored else { return .defaultChordNotStored }
        markInvokeDefaultMigrated()
        if change == .standInTap { return .defaultChordStoredWithStandIn }
        return .defaultChordStored(tapTurnedOff: change == .turnOff)
    }

    private func markInvokeDefaultMigrated() {
        defaults.set(true, forKey: GlintPreferenceKey.invokeDefaultMigrated.rawValue)
    }

    // MARK: - A chord seen working, and the tap that stands in (decision 280)

    /// The invoke chord a press of which has reached Glint, as its id
    /// (`KeyboardAccess.chordID`); nil before any.
    public var chordSeenWorking: String? {
        string(.chordSeenWorking)
    }

    /// Whether a press of the chord with this id has reached Glint. Anything
    /// else stored — another chord, a number, damage — is no: an unproven
    /// chord only keeps a stand-in tap on, never takes a way in away.
    public func isChordSeenWorking(_ id: String) -> Bool {
        chordSeenWorking == id
    }

    /// A press of the chord with this id has reached Glint. Called only from
    /// the hot key's own handler (`ShortcutSettings.chordReceived` [App]).
    public func recordChordSeenWorking(_ id: String) {
        defaults.set(id, forKey: GlintPreferenceKey.chordSeenWorking.rawValue)
    }

    /// Why the double tap is on while the invoke chord is unproven
    /// (`StandInTap`). Anything Glint never writes reads as no mark: then an
    /// unproven chord turns the tap of ⌃ on — never off — so damage can only
    /// add a way in.
    public var standInTapMark: StandInTapMark? {
        string(.standInTap).flatMap(StandInTapMark.init(rawValue:))
    }

    public func setStandInTapMark(_ mark: StandInTapMark?) {
        set(mark?.rawValue, for: .standInTap)
    }

    /// The stored tap and its mark, as `StandInTap` reads them.
    public var standInTapState: StandInTap.State {
        StandInTap.State(doubleTap: doubleTap, mark: standInTapMark)
    }

    /// `StandInTap.step` over what is stored, with the invoke chord as it is
    /// now: writes what changed and returns the new state, or nil when
    /// nothing did. The caller configures the live tap
    /// (`ShortcutSettings` [App]).
    @discardableResult
    public func applyStandInTap(chord: InvokeChordState) -> StandInTap.State? {
        let before = standInTapState
        let after = StandInTap.step(chord: chord, before)
        guard after != before else { return nil }
        store(after, over: before)
        return after
    }

    /// The launch's decision — the move, the clear's restore and the step
    /// over both (`ShortcutSettings.launch` [App]) — stored in one go: what
    /// changed, the mark before the tap.
    public func storeStandInTap(_ state: StandInTap.State) {
        store(state, over: standInTapState)
    }

    /// The user's own choice of tap — the picker, or a double tap recorded
    /// in the recorder: stored with its mark, which says the tap is theirs
    /// while the chord is unproven (`StandInTap.markAfterUserChoice`). The
    /// mark is written first, so nothing that hears of the new tap can take
    /// it for one Glint may undo.
    public func chooseDoubleTap(_ modifier: DoubleTapModifier?, chord: InvokeChordState) {
        setStandInTapMark(StandInTap.markAfterUserChoice(chord: chord, mark: standInTapMark))
        setDoubleTap(modifier)
    }

    /// The user's no — keep macOS's shortcut (`StandInTap.decline`): stored,
    /// and returned for the caller to configure.
    @discardableResult
    public func keepMacOSShortcut() -> StandInTap.State {
        let before = standInTapState
        let after = StandInTap.decline(before)
        store(after, over: before)
        return after
    }

    /// The mark before the tap, as `chooseDoubleTap` writes them.
    private func store(_ state: StandInTap.State, over before: StandInTap.State) {
        if state.mark != before.mark { setStandInTapMark(state.mark) }
        if state.doubleTap != before.doubleTap { setDoubleTap(state.doubleTap) }
    }

    private func set(_ value: (some Any)?, for key: GlintPreferenceKey) {
        if let value {
            defaults.set(value, forKey: key.rawValue)
        } else {
            defaults.removeObject(forKey: key.rawValue)
        }
    }
}
