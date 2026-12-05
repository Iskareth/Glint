//  CopyHousekeepingTests.swift — what Settings › Apps, Privacy, About and
//  Advanced say, verbatim, and where Privacy says Glint's files are (M6a lane
//  H; DESIGN §9.1, §9.5).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// `Packages/GlintUI/Tests/GlintUITests/CopyHousekeepingTests.swift` → the
/// repository root.
private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

/// Every fixed string the four panes draw.
private var everyString: [String] {
    typealias H = Copy.Housekeeping
    var strings = [
        H.appsSentence, H.yourApps, H.noUserApps, H.addApp, H.remove, H.addTitle, H.chooseApp, H.anyApp,
        H.anyAppDetail, H.openNow, H.add, H.noOtherOpenApps, H.cancel, H.choosePanelMessage, H.choosePanelPrompt,
        H.builtInTitle, H.builtInNote, H.showApps, H.hideApps,
        H.whatsSentTitle, H.neverSent, H.whatsSentPointer, H.onThisMacTitle, H.revealInFinder, H.nothingHereYet,
        H.recentAnswers, H.recentAnswersForgotten, H.permissionsTitle, H.accessibility, H.accessibilityDetail,
        H.screenRecording, H.screenRecordingDetail, H.allowed, H.notAllowed, H.openSystemSettings,
        H.setUpScreenshots, H.loggingTitle, H.logging,
        H.licence, H.sourceCode, H.updates, H.setup, H.setupDetail,
        H.showSetupAgain, H.noticesTitle, H.showNotice, H.hideNotice,
        H.inspectorTitle, H.inspectorDetail, H.openInspector, H.readingTitle, H.prepareApps, H.prepareAppsDetail,
    ]
    strings += H.sentRows
    strings += ExcludedAppsGroup.Kind.allCases.map(H.groupTitle)
    strings += StoredLocation.allCases.map(H.locationTitle)
    strings += StoredLocation.allCases.compactMap(H.locationAbout)
    strings += StoredLocation.allCases.map(H.revealLabel)
    strings += [ExcludedAppsList.AddResult.alreadyExcluded, .practiceHelper, .noBundleID, .full]
        .compactMap(H.addMessage)
    return strings
}

// MARK: - The brief's words

@Test func theBriefsSentencesAreVerbatim() {
    typealias H = Copy.Housekeeping
    #expect(H.appsSentence == "Glint won't read text there and leaves it out of screenshots.")
    #expect(H.neverSent
        == "Never sent: other windows, your clipboard, anything you didn't draw, notes Glint didn't save.")
    #expect(H.logging == "Glint keeps no log file. Its lines go to the system log under com.iskareth.glint "
        + "and never contain your text.")
    #expect(H.prepareApps == "Prepare browsers and Electron apps for reading")
    // Only what the switch does (review finding 15): it stops the preparation,
    // so the passive read may find nothing there; the shortcut's explicit read
    // still runs its whole chain — menu Copy and ⌘C included — and an
    // exclusion in Apps is what keeps Glint out of an app.
    #expect(H.prepareAppsDetail == "Off: Glint stops preparing Chrome, Edge and Electron apps such as Slack, "
        + "so the spark may not show there; your shortcut can still read them. To keep Glint out of an app, "
        + "exclude it in Apps. Some window managers behave better with it off. Apps already open keep "
        + "Electron's setting until they quit.")
    #expect(!H.prepareAppsDetail.contains("can't read"), "the line promises a read the switch does not stop")
    #expect(H.addMessage(.alreadyExcluded) == "Already excluded.")
    #expect(H.addMessage(.practiceHelper) == "Glint Practice is part of Glint's setup.")
    #expect(H.addMessage(.added("com.example.notes")) == nil)
    #expect(H.openInspector == "Open Inspector")
    #expect(H.showSetupAgain == "Show setup again")
    // M7: About's update row draws `Copy.Updates` (UpdatesStateTests).
    #expect(H.updates == "Updates")
    #expect(H.addApp == "Add app…")
    #expect(H.chooseApp == "Choose an app…")
    #expect(H.revealInFinder == "Reveal in Finder")
    #expect(H.openSystemSettings == "Open System Settings")
    #expect(H.setUpScreenshots == "Set up…")
}

/// The words that carry a number take it from the value that enforces it.
@Test func theNumbersAreTheEnforcedOnes() {
    typealias H = Copy.Housekeeping
    #expect(H.sentRows[2] == "The text you selected, up to 20,000 characters — nothing else of the document.")
    #expect(PromptBuilder.selectionCharacterCap == 20000)
    // D1 (M10a): the Privacy pane no longer offers the text around a
    // selection, which no turn sends.
    #expect(!H.sentRows.contains { $0.contains("either side") || $0.contains("+ context") })
    #expect(H.addMessage(.full) == "Glint keeps at most 200 excluded apps.")
    // `RecallList` counts conversations, and one with follow-ups holds
    // several answers: the sentence names what the number counts (review of
    // 2026-10-15, finding 5).
    #expect(H.recentAnswersDetail(capacity: RecallList.defaultCapacity)
        == "Your last 20 conversations stay in memory only, until Glint quits or a day goes by unused.")
    #expect(H.version("1.0", build: "42") == "Glint 1.0 (42)")
    #expect(H.groupCount(1) == "1 app")
    #expect(H.groupCount(8) == "8 apps")
    #expect(H.permissionReadout(true) == "Allowed")
    #expect(H.permissionReadout(false) == "Not allowed")
    let notice = ThirdPartyNotices.keyboardShortcuts
    #expect(H.noticeTitle(notice) == "KeyboardShortcuts \(notice.version)")
}

/// Privacy restates the popover's What's sent rows, one sentence each, in
/// their order (DESIGN §9.3): route, source, selection, skills and action,
/// memories (M9's seam), screenshot, earlier turns. M5's surroundings row
/// went with D1 in M10a.
@Test func whatGlintSendsFollowsWhatsSentsRows() {
    let rows = Copy.Housekeeping.sentRows
    #expect(rows.count == 7)
    let marks = ["model", "window", "selected", "skills", "Memories", "screenshot", "Earlier turns"]
    for (row, mark) in zip(rows, marks) {
        #expect(row.contains(mark), "'\(row)' is not the \(mark) row")
    }
    #expect(rows.allSatisfy { $0.hasSuffix(".") })
}

// MARK: - DESIGN §9.1

@Test func theStringsAreSentenceCaseWithNoExclamation() {
    // Proper names that keep their capitals mid-sentence.
    let names = ["Glint", "Practice", "Finder", "Chrome", "Edge", "Slack", "Electron", "Inspector", "AI", "MIT",
                 "License", "System", "Settings", "Screen", "Audio", "Recording", "Applications", "Mac", "What's",
                 "Iskareth", "Accessibility", "Show", "Hide", "Open", "Never", "Off", "Codex", "GitHub",
                 // The pane's own name, as `Settings` is.
                 "Apps"]
    for string in everyString {
        #expect(!string.isEmpty)
        #expect(!string.contains("!"), "'\(string)' shouts")
        #expect(!string.hasSuffix(" "), "'\(string)' ends in a space")
        let words = string.split(separator: " ")
        // A word after one that ends a sentence starts the next one.
        for (previous, word) in zip(words, words.dropFirst()) where !previous.hasSuffix(".") {
            let bare = word.trimmingCharacters(in: .punctuationCharacters)
            guard let first = bare.first, first.isUppercase else { continue }
            #expect(names.contains { bare.hasPrefix($0) } || bare.contains("."),
                    "'\(string)' capitalises '\(bare)' mid-sentence")
        }
    }
}

/// A button that opens another window or a panel ends in an ellipsis; one
/// that acts in place does not (DESIGN §9.5, D43).
@Test func theEllipsesMarkWhatOpensSomethingElse() {
    typealias H = Copy.Housekeeping
    #expect(H.addApp.hasSuffix("…"))
    #expect(H.chooseApp.hasSuffix("…"))
    #expect(H.setUpScreenshots.hasSuffix("…"))
    for inPlace in [H.remove, H.add, H.cancel, H.revealInFinder, H.showSetupAgain, H.showNotice] {
        #expect(!inPlace.hasSuffix("…"), "'\(inPlace)' acts in place")
    }
}

@Test func everyRowHasALabelThatNamesItsApp() {
    typealias H = Copy.Housekeeping
    #expect(H.removeLabel("Notes") == "Remove Notes")
    #expect(H.addLabel("Mail") == "Exclude Mail")
    #expect(H.showAppsLabel(.passwordManagers) == "Show password managers")
    #expect(H.hideAppsLabel(.terminals) == "Hide terminals")
    #expect(H.revealLabel(.pinned) == "Reveal pinned conversations in Finder")
    #expect(H.revealLabel(.settings) == "Reveal settings in Finder")
    #expect(H.revealLabel(.codex) == "Reveal Codex's files in Finder")
    #expect(H.revealLabel(.workingFolders) == "Reveal working folders in Finder")
}

// MARK: - Where Glint's files are

/// Privacy reveals the folders and file Glint's stores actually use: each
/// location is its store's own default.
@Test func theStoredLocationsAreTheStoresOwn() async {
    #expect(StoredLocation.voices.urls == [VoiceStore().folder])
    #expect(StoredLocation.actions.urls == [ActionStore().file])
    let pinned = await PinnedConversationStore().folder
    #expect(StoredLocation.pinned.urls == [pinned])
}

/// `On this Mac` names everything Glint keeps on disk (PLAN §4.10; the
/// lead's decision from lane H's review, finding 6): the settings, the
/// voices, `actions.json`, the pinned conversations, the system prompt that
/// carries the voice, Codex's own files — its `CODEX_HOME` and the `HOME`
/// Glint gives it — and the two empty working folders. The engines' places
/// are GlintCore's names, which the recipes use too (`EngineFoldersTests`
/// [Engines]).
@Test func everythingGlintKeepsOnDiskIsNamed() throws {
    #expect(StoredLocation.allCases.map(\.title) == [
        "Settings", "Skills", "Actions", "Pinned conversations", "Memories", "System prompt", "Codex",
        "Working folders", "Updates", "Network storage",
    ])
    // Memories are in the folder the user chose: nowhere until one is, then
    // its `Glint` folder (M9).
    #expect(StoredLocation.memories.urls.isEmpty)
    let vault = URL(fileURLWithPath: "/Users/someone/Vault", isDirectory: true)
    #expect(StoredLocation.memories.urls(memoryFolder: vault) == [vault.appendingPathComponent("Glint", isDirectory: true)])
    let row = StoredLocation.memories.row(exists: { _ in true }, memoryFolder: vault)
    #expect(row.exists && row.detail.hasSuffix("/Users/someone/Vault/Glint"))
    #expect(!StoredLocation.memories.row(exists: { _ in true }).exists, "no folder, nothing there")
    // Memory off since launch, the folder chosen before and not resolved
    // this run: named from the path stored with its bookmark, Reveal on it
    // (the M9 review, finding M9R-3).
    let unresolved = MemoryFolderRules.privacyFolder(state: .notChosen, readyURL: nil, storedPath: vault.path)
    let notes = vault.appendingPathComponent("Glint", isDirectory: true)
    let off = StoredLocation.memories.row(exists: { $0 == notes }, memoryFolder: unresolved)
    #expect(off.exists && off.canReveal && off.detail.hasSuffix("/Users/someone/Vault/Glint"), "\(off.detail)")
    #expect(StoredLocation.memories.revealed(exists: { $0 == notes }, memoryFolder: unresolved) == [notes])
    let never = MemoryFolderRules.privacyFolder(state: .notChosen, readyURL: nil, storedPath: nil)
    #expect(StoredLocation.memories.row(exists: { _ in true }, memoryFolder: never).detail.hasSuffix("Nothing here yet"))
    let support = SupportDirectory.self
    #expect(StoredLocation.systemPrompt.urls == [
        support.subfolder(support.promptsFolder).appendingPathComponent(support.systemPromptFile, isDirectory: false),
    ])
    #expect(StoredLocation.codex.urls == [support.subfolder(support.codexHome), support.subfolder(support.codexRoot)])
    #expect(StoredLocation.workingFolders.urls
        == [support.subfolder(support.claudeWorkingFolder), support.subfolder(support.codexWorkingFolder)])

    // The settings are `UserDefaults`' file for Glint's own bundle id — the
    // app is not sandboxed, so it is in the user's Preferences.
    let settings = try #require(StoredLocation.settings.urls.first)
    #expect(StoredLocation.settings.urls.count == 1)
    #expect(settings.path.hasSuffix("/Library/Preferences/\(GlintBundleID.app).plist"))
    let project = try String(contentsOf: repository.appendingPathComponent("project.yml"), encoding: .utf8)
    #expect(project.contains("PRODUCT_BUNDLE_IDENTIFIER: \(GlintBundleID.app)\n"),
            "Glint's bundle id is not the settings' domain")
    #expect(project.contains("ENABLE_APP_SANDBOX: NO"), "a sandboxed Glint keeps its settings in its container")
}

/// What each place holds, where its title does not say it — plain, short,
/// and Codex's in the lead's words.
@Test func eachPlaceSaysWhatItHolds() {
    typealias H = Copy.Housekeeping
    #expect(H.locationAbout(.settings) == "Your choices and shortcuts, and the updater's own, never your text.")
    #expect(H.locationAbout(.updates)
        == "A downloaded update until it installs, and macOS's cache of the updater's requests.")
    #expect(H.locationAbout(.networkStorage)
        == "What macOS keeps for the updater's requests to GitHub. Glint lets it keep no cookies.")
    #expect(H.locationAbout(.systemPrompt) == "The instructions Glint gives the AI, the skills you turned on among them.")
    #expect(H.locationAbout(.codex) == "Codex keeps its own files here, including its sign-in. Glint never reads them.")
    #expect(H.locationAbout(.workingFolders)
        == "Empty working folders the AI tools start in, so no project's settings reach them.")
    for plain in [StoredLocation.voices, .actions, .pinned] {
        #expect(H.locationAbout(plain) == nil, "\(plain)'s title says what it holds")
    }
}

@Test func aLocationWithNothingAtItHasNothingToReveal() {
    let missing = StoredLocationRow(.actions, exists: false)
    #expect(!missing.canReveal)
    #expect(missing.detail == "Nothing here yet")
    let present = StoredLocationRow(.voices, exists: true)
    #expect(present.canReveal)
    #expect(present.detail == StoredLocation.voices.displayPath)
    #expect(present.detail.hasPrefix("~/"), "the path is not shown as the user's own: \(present.detail)")
    #expect(present.detail.hasSuffix("/Glint/voices"))
}

/// A place of two folders is there when either is, and `Reveal in Finder`
/// selects those that are, never one that is not.
@Test func aPlaceOfTwoFoldersIsThereWhenEitherIs() throws {
    let root = try #require(StoredLocation.codex.urls.last)
    let onlyRoot: (URL) -> Bool = { $0 == root }
    #expect(StoredLocation.codex.row(exists: onlyRoot).canReveal)
    #expect(StoredLocation.codex.revealed(exists: onlyRoot) == [root])
    #expect(!StoredLocation.workingFolders.row(exists: onlyRoot).canReveal)
    #expect(StoredLocation.workingFolders.revealed(exists: onlyRoot).isEmpty)
    #expect(StoredLocation.workingFolders.revealed { _ in true } == StoredLocation.workingFolders.urls)
}

/// A place that says what it holds says it whether or not anything is there
/// yet, with the path — or `Nothing here yet` — on the line under it; one
/// that names two folders shows the first's path and the second's name.
@Test func aPlaceSaysWhatItHoldsAboveItsPath() {
    let codex = StoredLocationRow(.codex, exists: true)
    #expect(codex.detail == "Codex keeps its own files here, including its sign-in. Glint never reads them.\n"
        + "~/Library/Application Support/Glint/codex-home, codex-root")
    let none = StoredLocationRow(.settings, exists: false)
    #expect(none.detail == "Your choices and shortcuts, and the updater's own, never your text.\nNothing here yet")
    #expect(!none.canReveal)
    #expect(StoredLocation.workingFolders.displayPath == "~/Library/Application Support/Glint/claude-cwd, codex-cwd")
    #expect(StoredLocation.settings.displayPath == "~/Library/Preferences/\(GlintBundleID.app).plist")
}

@Test func theRepositoryIsGlints() {
    #expect(HousekeepingState.repository?.absoluteString == "https://github.com/Iskareth/glint")
    #expect(Copy.Housekeeping.repositoryTitle == "github.com/Iskareth/glint")
}

/// M7: the updater's places, where Sparkle and Foundation put them for
/// Glint's bundle id. Sparkle's downloads are
/// `<Caches>/<bundle id>/org.sparkle-project.Sparkle` (its
/// `SPULocalCacheDirectory` at 2.10.0), beside Foundation's `Cache.db`, so
/// the row reveals the bundle's caches folder, which holds both; the HTTP
/// store is `<Library>/HTTPStorages/<bundle id>` with `<bundle id>.binarycookies`
/// beside it — both measured with Foundation's default session on this Mac
/// (ARCHITECTURE §9).
@Test func theUpdatersPlacesAreSparklesAndFoundations() throws {
    let caches = try #require(StoredLocation.updates.urls.first)
    #expect(StoredLocation.updates.urls.count == 1)
    #expect(caches.path.hasSuffix("/Library/Caches/\(GlintBundleID.app)"))
    #expect(StoredLocation.updates.displayPath == "~/Library/Caches/\(GlintBundleID.app)")
    let storages = StoredLocation.networkStorage.urls.map(\.path)
    #expect(storages.count == 2)
    #expect(storages.first?.hasSuffix("/Library/HTTPStorages/\(GlintBundleID.app)") == true)
    #expect(storages.last?.hasSuffix("/Library/HTTPStorages/\(GlintBundleID.app).binarycookies") == true)
    #expect(StoredLocation.networkStorage.displayPath
        == "~/Library/HTTPStorages/\(GlintBundleID.app), \(GlintBundleID.app).binarycookies")
    #expect(Copy.Housekeeping.revealLabel(.updates) == "Reveal updates in Finder")
    #expect(Copy.Housekeeping.revealLabel(.networkStorage) == "Reveal network storage in Finder")
    // Never the user's own Library somewhere else: the same Library the
    // settings' file is in.
    let library = try #require(StoredLocation.settings.urls.first).deletingLastPathComponent().deletingLastPathComponent()
    #expect(caches.deletingLastPathComponent().deletingLastPathComponent() == library)
}
