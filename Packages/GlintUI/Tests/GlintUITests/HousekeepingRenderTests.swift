//  HousekeepingRenderTests.swift — Settings › Apps, Privacy, About and
//  Advanced draw, and draw light on the glass (M6a lane H; plan §2.4: render
//  tests prove pixels, not sizes).
//
//  Each pane is rendered on its own — the shell's `ScrollView` draws nothing
//  under `ImageRenderer` — at the content column's 504 pt, composited over the
//  Obsidian stand-in (`#0E0E12`) with K1's instrument (`ObsidianMeasure`,
//  called, never edited), and its lit pixels counted: those at least 0.2
//  brighter in relative luminance than the stand-in. Each state has a stated
//  minimum, about half of what it measured on this Mac at 1×; one state of
//  each pane is measured under Increase Contrast too.
//
//  The states are the ones a pane can be in: Apps with no exclusions, one,
//  two (one of them not installed), the add flow open, a sentence after an
//  add, groups opened; Privacy with nothing on disk and with its files, each
//  grant given alone and both, the answers forgotten; About with its notice
//  closed and open; Advanced with the switch on and off. A pair of states
//  that draws different things must also light different numbers of pixels —
//  the add flow more than without it, an open notice more than a closed one —
//  so a state the view ignores goes red here. Two Apps states draw rows the
//  list never makes (a user's row not removable, built-in rows removable), to
//  show that `ExcludedAppRow.removable` alone decides `Remove`, and opening
//  the groups must add less than their rows' `Remove` buttons would: built-in
//  rows are read-only on screen (D12). `Choose an app…`'s open panel is
//  AppKit's and is judged on screen (the report lists it).
//
//  **At 1×, and each state once.** A render holds the main actor, and the
//  first version — every pane at 2× in both contexts, and every pair rendered
//  afresh — added enough main-actor time that `UsageMeterTests`' consumers,
//  whose `settle` yields wait behind the suite's whole main-actor backlog, ran
//  past their one-minute limit on a loaded Mac (measured: all seven red twice;
//  green with this file skipped, at 58.4 s). This file now renders
//  twenty-six views at 1× and reads every pair from the counts it already
//  has. Nothing here suspends while the process-wide `DesignContextOverride`
//  is set.

import SwiftUI
import Testing
@testable import GlintUI

@MainActor
private final class Recorder: HousekeepingActions {
    var calls: [String] = []
    func beginAddingApp() { calls.append("beginAddingApp") }
    func cancelAddingApp() { calls.append("cancelAddingApp") }
    func chooseApp() { calls.append("chooseApp") }
    func addRunningApp(_ bundleID: String) { calls.append("add \(bundleID)") }
    func removeExcludedApp(_ bundleID: String) { calls.append("remove \(bundleID)") }
    func reveal(_ location: StoredLocation) { calls.append("reveal \(location)") }
    func forgetRecentAnswers() { calls.append("forget") }
    func openAccessibilitySettings() { calls.append("accessibility") }
    func setUpScreenshots() { calls.append("screenshots") }
    func openRepository() { calls.append("repository") }
    func showSetupAgain() { calls.append("setup") }
    func openInspector() { calls.append("inspector") }
    func togglePreparation(_ on: Bool) { calls.append("prepare \(on)") }
    func checkForUpdates() { calls.append("checkForUpdates") }
    func setAutomaticUpdateChecks(_ on: Bool) { calls.append("automaticChecks \(on)") }
    func dismissAnnouncement(_ id: String) { calls.append("dismiss \(id)") }
}

private let builtIns = [
    ExcludedAppsGroup(.passwordManagers, ids: ["com.1password.1password", "com.apple.passwords",
                                               "com.bitwarden.desktop"]),
    ExcludedAppsGroup(.terminals, ids: ["com.apple.terminal", "com.googlecode.iterm2"]),
    ExcludedAppsGroup(.system, ids: ["com.apple.securityagent", "com.apple.loginwindow"]),
    ExcludedAppsGroup(.glint, ids: ["com.iskareth.glint"]),
]

private let names = ["com.apple.passwords": "Passwords", "com.apple.terminal": "Terminal",
                     "com.tinyspeck.slackmacgap": "Slack", "com.iskareth.glint": "Glint"]

/// Settings › Apps with `userIDs` excluded and two apps open.
@MainActor
private func appsState(_ userIDs: Set<String>) -> HousekeepingState {
    let state = HousekeepingState()
    state.showApps(ExcludedAppsList(userIDs: userIDs, builtIns: builtIns), names: names, running: [
        .init(bundleID: "com.apple.Notes", name: "Notes"), .init(bundleID: "com.apple.mail", name: "Mail"),
    ])
    return state
}

/// Each state a pane can be in, with its stated minimum at 1×.
private enum Sample: CaseIterable {
    case appsEmpty, appsOne, appsTwo, appsNotInstalled, appsAdding, appsSaying, appsGroupsOpen
    /// Rows the list never makes: the user's row not removable, the built-in
    /// rows removable. Against `appsOne` and `appsGroupsOpen` they show that
    /// `ExcludedAppRow.removable`, and only it, decides `Remove` (D12).
    case appsOneFixed, appsGroupsOpenRemovable
    case privacyNothingYet, privacyFiles, privacyGranted, privacyForgotten
    /// One grant each: against `privacyNothingYet` they show that each row
    /// draws its own permission's status.
    case privacyAccessibilityOnly, privacyScreenRecordingOnly
    case about, aboutNoticeOpen, advancedOn, advancedOff
    /// M7: the updater running, with its switch; and with an announcement.
    /// Against `about` (no updater) and `aboutUpdating`, they show the
    /// switch and the announcements draw.
    case aboutUpdating, aboutAnnouncement

    var minimumLit: Int {
        switch self {
        case .appsEmpty: 2080
        case .appsOne: 2100
        case .appsNotInstalled: 2190
        case .appsTwo: 2360
        case .appsAdding: 3100
        case .appsSaying: 2330
        case .appsGroupsOpen: 2950
        case .appsOneFixed: 2000
        case .appsGroupsOpenRemovable: 3460
        case .privacyNothingYet: 9380
        case .privacyGranted: 9330
        case .privacyAccessibilityOnly: 9350
        case .privacyScreenRecordingOnly: 9350
        case .privacyForgotten: 9700
        case .privacyFiles: 10500
        case .about: 2480
        case .aboutNoticeOpen: 10300
        case .aboutUpdating: 3860
        case .aboutAnnouncement: 4950
        case .advancedOn: 3370
        case .advancedOff: 3250
        }
    }

    @MainActor
    func view(_ actions: HousekeepingActions) -> AnyView {
        switch self {
        case .appsEmpty: return AnyView(AppsPane(state: appsState([]), actions: actions))
        case .appsOne: return AnyView(AppsPane(state: appsState(["com.tinyspeck.slackmacgap"]), actions: actions))
        case .appsTwo:
            return AnyView(AppsPane(state: appsState(["com.tinyspeck.slackmacgap", "com.example.gone"]),
                                    actions: actions))
        case .appsNotInstalled:
            return AnyView(AppsPane(state: appsState(["com.example.gone"]), actions: actions))
        case .appsAdding:
            let state = appsState(["com.tinyspeck.slackmacgap"])
            state.isAddingApp = true
            return AnyView(AppsPane(state: state, actions: actions))
        case .appsSaying:
            let state = appsState(["com.tinyspeck.slackmacgap"])
            state.appsMessage = Copy.Housekeeping.addMessage(.practiceHelper)
            return AnyView(AppsPane(state: state, actions: actions))
        case .appsGroupsOpen:
            let state = appsState([])
            state.openGroups = [.passwordManagers, .terminals]
            return AnyView(AppsPane(state: state, actions: actions))
        case .appsOneFixed:
            let state = appsState(["com.tinyspeck.slackmacgap"])
            state.userApps = state.userApps.map { ExcludedAppRow(id: $0.id, name: $0.name, removable: false) }
            return AnyView(AppsPane(state: state, actions: actions))
        case .appsGroupsOpenRemovable:
            let state = appsState([])
            state.openGroups = [.passwordManagers, .terminals]
            state.builtInGroups = state.builtInGroups.map { group in
                ExcludedAppsGroupRows(kind: group.kind, rows: group.rows.map {
                    ExcludedAppRow(id: $0.id, name: $0.name, removable: true)
                })
            }
            return AnyView(AppsPane(state: state, actions: actions))
        case .privacyNothingYet:
            return AnyView(PrivacyPane(state: HousekeepingState(), actions: actions))
        case .privacyFiles:
            let state = HousekeepingState()
            state.locations = StoredLocation.allCases.map { StoredLocationRow($0, exists: true) }
            return AnyView(PrivacyPane(state: state, actions: actions))
        case .privacyGranted:
            let state = HousekeepingState()
            state.accessibilityAllowed = true
            state.screenRecordingAllowed = true
            return AnyView(PrivacyPane(state: state, actions: actions))
        case .privacyForgotten:
            let state = HousekeepingState()
            state.recentAnswersForgotten = true
            return AnyView(PrivacyPane(state: state, actions: actions))
        case .privacyAccessibilityOnly:
            let state = HousekeepingState()
            state.accessibilityAllowed = true
            return AnyView(PrivacyPane(state: state, actions: actions))
        case .privacyScreenRecordingOnly:
            let state = HousekeepingState()
            state.screenRecordingAllowed = true
            return AnyView(PrivacyPane(state: state, actions: actions))
        case .about:
            let state = HousekeepingState()
            state.version = "1.0"
            state.build = "42"
            return AnyView(AboutPane(state: state, actions: actions))
        case .aboutNoticeOpen:
            let state = HousekeepingState()
            state.openNotices = [ThirdPartyNotices.keyboardShortcuts.name]
            return AnyView(AboutPane(state: state, actions: actions))
        case .aboutUpdating, .aboutAnnouncement:
            let state = HousekeepingState()
            state.version = "1.0"
            state.build = "42"
            state.updates.availability = .ready
            state.updates.canCheck = true
            if self == .aboutAnnouncement {
                state.updates.announcements = [announcement(
                    title: "A provider changed its terms",
                    body: "Read [the notice](https://example.com) before you answer: https://example.com/terms"
                )]
            }
            return AnyView(AboutPane(state: state, actions: actions))
        case .advancedOn:
            return AnyView(AdvancedPane(state: HousekeepingState(), actions: actions))
        case .advancedOff:
            let state = HousekeepingState()
            state.prepareApps = false
            return AnyView(AdvancedPane(state: state, actions: actions))
        }
    }
}

/// The glass, and its opaque branch (Increase Contrast). The window is
/// always dark.
private let glass = DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)
private let opaque = DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)

/// `view` at the column's width, at 1×, composited over the stand-in: its
/// lit pixels.
@MainActor
private func lit(_ view: AnyView, in context: DesignContext) -> Int? {
    measure(view, in: context)?.lit
}

/// The same render, with the highest chroma — the largest channel less the
/// smallest — among its lit pixels. The window draws white on near-black
/// glass and no hue anywhere (DESIGN §13.9, decision 125), so a hue drawn by
/// any view — the app icon's prism in the About pane, which `AppIconArtwork`
/// fills from 64 px — shows here whatever names it (M6a review, finding 19).
@MainActor
private func measure(_ view: AnyView, in context: DesignContext) -> (lit: Int, chroma: Double)? {
    DesignContextOverride.current = context
    defer { DesignContextOverride.current = nil }
    guard let bitmap = ObsidianMeasure.bitmap(
        view.frame(width: Tokens.Obsidian.Content.width).fixedSize(horizontal: false, vertical: true),
        scale: 1
    ) else { return nil }
    var chroma = 0.0
    for y in 0 ..< bitmap.height {
        for x in 0 ..< bitmap.width where bitmap.isLit(x, y) {
            let pixel = bitmap.pixel(x, y)
            chroma = max(chroma, max(pixel.red, pixel.green, pixel.blue) - min(pixel.red, pixel.green, pixel.blue))
        }
    }
    return (bitmap.litCount(), chroma)
}

/// The most chroma a lit pixel of a pane may carry: the stand-in's own
/// `#0E0E12` is 4/255, and white antialiased over it carries less; the Welcome
/// badge's bluest ink, the light's far grey, is 12/255 and reads at most
/// 14/255 dithered (`heroIsMonochrome`); since M10a nothing of the mark
/// carries a hue at all.
private let paneChromaLimit = 0.06

@MainActor
@Test func everyHousekeepingPaneDrawsLightOnTheGlass() {
    let actions = Recorder()
    var counts: [Sample: Int] = [:]
    for sample in Sample.allCases {
        let measured = measure(sample.view(actions), in: glass)
        #expect(measured != nil, "\(sample) did not render")
        guard let (count, chroma) = measured else { continue }
        counts[sample] = count
        #expect(count >= sample.minimumLit, "\(sample) lit \(count) pixels, under \(sample.minimumLit)")
        #expect(chroma < paneChromaLimit, "\(sample) draws a hue: a lit pixel's chroma is \(chroma)")
    }
    // One state of each pane under Increase Contrast, the opaque branch.
    for sample in [Sample.appsAdding, .privacyFiles, .aboutNoticeOpen, .advancedOn] {
        let measured = measure(sample.view(actions), in: opaque)
        #expect((measured?.lit ?? 0) >= sample.minimumLit,
                "\(sample) lit \(measured?.lit ?? 0) pixels under Increase Contrast, under \(sample.minimumLit)")
        #expect((measured?.chroma ?? 1) < paneChromaLimit,
                "\(sample) draws a hue under Increase Contrast: \(measured?.chroma ?? 1)")
    }
    #expect(actions.calls.isEmpty, "rendering a pane ran an action: \(actions.calls)")

    // A state the view ignores lights what the state without it lights.
    func more(_ with: Sample, than without: Sample, _ what: String) {
        guard let one = counts[with], let other = counts[without] else { return }
        #expect(one > other, "\(what) draws nothing: \(one) and \(other) lit pixels")
    }
    more(.appsAdding, than: .appsOne, "the add flow")
    more(.appsSaying, than: .appsOne, "the add's sentence")
    more(.appsGroupsOpen, than: .appsEmpty, "an open group")
    // `Remove` is drawn where a row is removable, and nowhere else: the
    // built-in rows, which the list makes read-only, draw none (D12), and the
    // user's own draw theirs.
    more(.appsGroupsOpenRemovable, than: .appsGroupsOpen, "Remove on a removable row in a group")
    more(.appsOne, than: .appsOneFixed, "Remove on the user's row")
    // And nothing else draws one on a built-in row: opening the groups adds
    // their apps' titles, and less than half of what the same rows' `Remove`
    // buttons would add.
    if let open = counts[.appsGroupsOpen], let closed = counts[.appsEmpty],
       let removable = counts[.appsGroupsOpenRemovable]
    {
        let rows = appsState([]).builtInGroups.filter { [.passwordManagers, .terminals].contains($0.kind) }
            .flatMap(\.rows)
        let titles = lit(AnyView(VStack(alignment: .leading, spacing: 8) {
            ForEach(rows) { ExcludedAppTitle(row: $0) }
        }), in: glass) ?? 0
        #expect(open - closed < titles + (removable - open) / 2,
                "opening the groups lit \(open - closed) pixels; their titles light \(titles)")
    }
    // Two exclusions draw more than either one alone — not merely more than
    // the dimmer of the two.
    more(.appsTwo, than: .appsOne, "a second exclusion")
    more(.appsTwo, than: .appsNotInstalled, "a second exclusion")
    more(.privacyFiles, than: .privacyNothingYet, "a file on disk")
    // And it is the paths that draw, not only the `Reveal in Finder` buttons
    // that become available with them: what the files add, less what the
    // buttons add, is about half of the 3,300 pixels the seven places'
    // paths measured (1,170 for the first three).
    func reveal(_ enabled: Bool) -> AnyView {
        AnyView(Button(Copy.Housekeeping.revealInFinder) {}
            .buttonStyle(ObsidianButtonStyle(.secondary))
            .disabled(!enabled))
    }
    if let files = counts[.privacyFiles], let none = counts[.privacyNothingYet],
       let on = lit(reveal(true), in: glass), let off = lit(reveal(false), in: glass)
    {
        let paths = files - none - StoredLocation.allCases.count * (on - off)
        #expect(paths >= 1_650, "the paths draw \(paths) lit pixels beyond their buttons")
    }
    more(.privacyForgotten, than: .privacyNothingYet, "the forgotten answers' sentence")
    more(.aboutNoticeOpen, than: .about, "the open notice")
    more(.aboutUpdating, than: .about, "the automatic checks switch")
    more(.aboutAnnouncement, than: .aboutUpdating, "an announcement")
    // The switch on is a lit track; off, a ring.
    more(.advancedOn, than: .advancedOff, "the switch on")
    // A grant lights its readout's dot and changes its words: the counts
    // differ, in no fixed direction. Each permission on its own, so a row
    // that drew the other's status, or none, goes red.
    if let none = counts[.privacyNothingYet] {
        for (sample, what) in [(Sample.privacyGranted, "both grants"),
                               (.privacyAccessibilityOnly, "Accessibility's grant"),
                               (.privacyScreenRecordingOnly, "Screen Recording's grant")]
        {
            guard let granted = counts[sample] else { continue }
            #expect(granted != none, "\(what) draws the same status: \(granted) lit pixels both ways")
        }
    }
}

/// Every pane fits the content column — none asks for more than its 504 pt —
/// in its widest state.
@MainActor
@Test func everyPaneFitsTheColumn() {
    DesignContextOverride.current = glass
    defer { DesignContextOverride.current = nil }
    let column = Tokens.Obsidian.Content.width
    for sample in [Sample.appsAdding, .appsGroupsOpen, .privacyFiles, .aboutNoticeOpen, .aboutAnnouncement,
                   .advancedOn]
    {
        let controller = NSHostingController(rootView: sample.view(Recorder()))
        let fitting = controller.sizeThatFits(in: CGSize(width: column, height: 10000))
        #expect(fitting.width <= column + 0.5, "\(sample) is \(fitting.width) pt wide")
    }
}
