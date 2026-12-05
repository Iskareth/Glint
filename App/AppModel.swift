//  AppModel.swift — the app-level state the menu bar and the companion window
//  render.
//
//  It holds no session state: that is `Coordinator`'s, and `SessionModel` [UI]
//  is what the popover renders. This is the handful of facts a menu-bar item
//  and an onboarding window need, kept in one observable object so neither has
//  to reach into `AppDelegate`.

import Foundation
import GlintCore
import GlintUI
import Observation

@MainActor
@Observable
final class AppModel {
    /// `AXIsProcessTrusted()`, re-checked on activation and while the
    /// Permissions step is open. Never prompted for outside that step
    /// (ARCHITECTURE §5).
    var isAccessibilityTrusted = false

    /// The prototype menu's `Settings light ▸` choice (DESIGN decision 354),
    /// in memory only: nil until one is picked. Read only through
    /// `CompanionGlint.placement`, which a Release build answers with the
    /// default.
    var settingsLightChoice: CompanionGlint.Placement?

    /// Menu-bar `Pause spark` (PLAN §3.7). The hotkey keeps working while
    /// paused — that is the point of the item.
    ///
    /// `private(set)` is the whole guard. Nothing observes this property and
    /// forwards it to `Coordinator.sparkPaused`, which is assigned in exactly
    /// two places — at launch and in `AppDelegate.setSparkPaused` — so a view
    /// that bound straight to it changed the menu-bar icon and the menu's own
    /// checkbox while `SelectionObserver` kept running and the spark kept
    /// appearing. The onboarding toggle did exactly that. Written this way the
    /// compiler rejects a second writer instead of leaving it to be noticed.
    private(set) var sparkPaused = false

    /// Mirrors what `AppDelegate.setSparkPaused` has already told the
    /// coordinator. It is not the setting: `Coordinator.sparkPaused` is, and
    /// it is what starts and stops the observer. Call it from there and
    /// nowhere else.
    func mirrorSparkPaused(_ paused: Bool) {
        sparkPaused = paused
    }

    /// The keyboard ways in now — the double tap's key, nil when it is off,
    /// and the invoke chord: none, set, or held by macOS, which is no way in
    /// (decision 280) — for the menu bar's `Pause spark`, which is
    /// unavailable while the spark is the last way in (D15,
    /// `InvocationRules.maySetSparkPaused` [Access]). Neither the hot keys
    /// nor KeyboardShortcuts can be observed, so `ShortcutSettings` mirrors
    /// both whenever either can have changed (`refreshShortcuts`): at launch,
    /// after the launch-time clear, on every change in Settings › General or
    /// Shortcut & spark, and on every hotkey change.
    private(set) var doubleTap: DoubleTapModifier?
    private(set) var invokeChord: InvokeChordState = .none

    /// What `ShortcutSettings.refreshShortcuts` read; called from there and
    /// nowhere else.
    func mirrorKeyboardWaysIn(doubleTap: DoubleTapModifier?, chord: InvokeChordState) {
        self.doubleTap = doubleTap
        invokeChord = chord
    }

    /// The route the companion window shows; nil while it is closed.
    /// Published by `CompanionWindowController`, the one writer.
    var companionRoute: CompanionRoute?

    /// What Glint remembers about onboarding (`OnboardingRecord` [Core]):
    /// read once at launch, then changed only through `recordOnboarding`.
    private(set) var onboardingRecord: OnboardingRecord

    /// The one writer of the onboarding record. It mirrors the record here,
    /// so the menu's `Finish setting up…` changes within the run, and hands
    /// it to the store, which writes nothing in simulated mode (D37).
    func recordOnboarding(_ record: OnboardingRecord) {
        guard record != onboardingRecord else { return }
        onboardingRecord = record
        preferences.recordOnboarding(record)
    }

    /// Whether the companion window is on screen: open, not miniaturised and
    /// not entirely covered. Owned by `CompanionWindowController`, from the
    /// window's occlusion state. Choose your AI polls the engine's status only
    /// while this is true — each check spawns a process, and idle CPU is an
    /// acceptance item (PLAN M6b, `EngineSetup.nextCheck`).
    var isCompanionWindowOnScreen = false

    /// Why the companion window opened. The window can arrive unasked — the
    /// hotkey opens the Permissions step while Glint is untrusted
    /// (ARCHITECTURE §5) — and a window that appears without saying what
    /// summoned it reads as a bug. One sentence, one action (DESIGN §9.4).
    var onboardingReason: OnboardingReason = .none

    /// Whether Carbon holds the chord, so a press is consumed. Owned by
    /// `HotkeyController`; mirrored here for the menu bar's dot and headline
    /// (`attentionFacts`). Nothing else of the controller's is mirrored: the
    /// chord's near-miss risk is said where the chord is chosen, read from
    /// the controller by `ShortcutSettings`, and the double tap's health is
    /// no attention state of its own — its one failure, the missing grant,
    /// is reported already.
    var hotkeyHealth: HotkeyController.Health = .unknown

    /// Opens Settings › Voice — or, from onboarding's Your voice, the
    /// importer or a new voice in place (`LibrarySettings.open(start:)`):
    /// installed by `AppDelegate`, called by that step, which can reach this
    /// model but not the delegate.
    var openVoices: (VoicesWindowState.Start?) -> Void = { _ in }

    /// D41: the keyboard way in after Glint cleared a refused invoke chord
    /// at this launch — ⌃Space put back, or the double tap (decision 255) —
    /// which the menu bar's dot and headline say until Settings › General or
    /// Shortcut & spark is shown. Written only by `ShortcutSettings` (lane G).
    var clearedShortcutWayIn: KeyboardWayIn?

    /// What the updater is doing and the announcements (M7): written by
    /// `UpdateController`, drawn by the menu bar and Settings › About.
    let updates = UpdatesState()
    /// `UpdateController`, set by `AppDelegate` at launch: what the menu bar
    /// and About's rows do.
    weak var updateActions: (any UpdatesActions)?

    let registry: EngineRegistry
    private let preferences: PreferenceStore

    init(registry: EngineRegistry, preferences: PreferenceStore) {
        self.registry = registry
        self.preferences = preferences
        onboardingRecord = preferences.snapshot.onboarding
    }

    /// What the menu bar's dot and headline are decided from
    /// (`MenuBarAttention` [UI], D21): the grant, the selected engine and its
    /// status, whether Carbon holds the chord, the pause, whether onboarding
    /// is completed, and a chord Glint cleared at this launch. A chord's
    /// near-miss *risk* is not among them — it is a property of the binding
    /// the user chose, stated where it is chosen.
    var attentionFacts: MenuBarAttention.Facts {
        MenuBarAttention.Facts(
            trusted: isAccessibilityTrusted,
            engine: registry.selected,
            engineRegistered: registry.current != nil,
            engineStatus: registry.currentStatus,
            chord: chordHealth,
            sparkPaused: sparkPaused,
            onboardingCompleted: onboardingRecord.isCompleted,
            clearedShortcutWayIn: clearedShortcutWayIn,
            act: actAttention
        )
    }

    /// What an act left for the user to check (M8; DESIGN decision 197): an
    /// act that may have happened, or a file Glint would not remove. Written
    /// only by `ActWiring`, through `AppDelegate`; dismissed in Settings ›
    /// Actions. Never on disk.
    var actAttention: ActAttention?

    /// `HotkeyController.Health`, as the menu's rules name it.
    private var chordHealth: ChordHealth {
        switch hotkeyHealth {
        case .unknown: .none
        case .registered: .held
        case .notRegistered: .notHeld
        }
    }

    /// DESIGN §1: the menu-bar item has exactly three visual states, and the
    /// attention state is carried by the dot's **shape**, never by colour,
    /// because a template image is tinted by the system. Which one is
    /// `MenuBarAttention`'s.
    var menuBarState: MenuBarIcon.State {
        MenuBarAttention.iconState(attentionFacts)
    }

    /// Plain text, never a provider mark (PLAN §11, DESIGN §9.1).
    func engineLabel(_ id: EngineID) -> String {
        switch id {
        case .claude: "Claude"
        case .chatgpt: "ChatGPT"
        }
    }
}
