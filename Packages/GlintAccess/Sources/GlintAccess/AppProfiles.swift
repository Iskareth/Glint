//  AppProfiles.swift — the committed profile table and how an app is matched.
//
//  Resolution order, and nothing else (ARCHITECTURE §6.1):
//
//    1. exact bundle id against the table below;
//    2. a curated bundle-id → family table (Slack/Discord/Notion/VS Code →
//       electron; Chrome/Arc/Brave/Edge/… → chromium; Safari → webkit);
//    3. default `native`.
//
//  The family is never sniffed from the app bundle at runtime: the answer
//  decides whether the app gets `AXManualAccessibility`,
//  `AXEnhancedUserInterface` or nothing — i.e. whether its selection can be
//  read at all — and a wrong guess is a silently unreadable app.

import Foundation
import GlintCore

public struct AppProfiles: Sendable {
    // The four tables are internal rather than private for one reader:
    // `applying(_:)` (AppOverrides.swift), which builds a narrowed copy of
    // them. They stay `let`, and nothing outside this module sees them.

    /// Exact bundle-id rows, seeded from docs/APP-COMPAT.md §3 and §8.
    let byBundleID: [String: AppProfile]
    /// Family defaults, used when no row matches.
    let byFamily: [AppFamily: AppProfile]
    /// The curated bundle-id → family table (resolution step 2).
    let families: [String: AppFamily]
    /// Extra exclusions from Settings › Apps. A user override may only ever
    /// add exclusions (THREAT-MODEL T14).
    let userExclusions: Set<String>

    public init(
        byBundleID: [String: AppProfile] = AppProfiles.defaultRows,
        byFamily: [AppFamily: AppProfile] = AppProfiles.familyDefaults,
        families: [String: AppFamily] = AppProfiles.familyTable,
        userExclusions: Set<String> = []
    ) {
        self.byBundleID = byBundleID
        self.byFamily = byFamily
        self.families = families
        self.userExclusions = userExclusions
    }

    /// Adds exclusions without touching anything else.
    public func excluding(_ bundleIDs: Set<String>) -> AppProfiles {
        AppProfiles(byBundleID: byBundleID, byFamily: byFamily, families: families,
                    userExclusions: userExclusions.union(bundleIDs.map { $0.lowercased() }))
    }

    public func profile(forBundleID bundleID: String) -> AppProfile {
        let key = bundleID.lowercased()
        let base: AppProfile = if let row = byBundleID[key] {
            row
        } else {
            byFamily[families[key] ?? .native] ?? AppProfiles.nativeDefault
        }
        guard userExclusions.contains(key) else { return base }
        return AppProfile(
            match: base.match, family: base.family, prepare: base.prepare,
            readerChain: base.readerChain, gestureOnlySpark: base.gestureOnlySpark,
            sparkPolicy: .off, insertion: base.insertion,
            reReadBeforeApply: base.reReadBeforeApply, postInsertFixups: base.postInsertFixups,
            restoreDelay: base.restoreDelay, trustsCollapsedRange: false,
            promptHints: base.promptHints, excluded: true
        )
    }

    /// Whether `bundleID`'s collapsed caret is trusted: an empty
    /// `AXSelectedText` over a zero-length range in an editable element means
    /// nothing is selected (`AppProfile.trustsCollapsedRange`, DESIGN decision
    /// L9). The explicit read then posts no ⌘C and presses no menu Copy, and
    /// Compose may read the text around the caret.
    ///
    /// **It may only narrow** (THREAT-MODEL T14). All three must hold: the
    /// app's own bundle id is on `trustedCaretApps`, the row it resolves to
    /// claims it, and the app is not excluded. A row for any other app — a
    /// table edit, a family default, a row keyed under one id whose `match`
    /// names another — cannot add an app, and a user exclusion takes it away.
    /// The id asked about is the target's, never one the row carries.
    public func trustsCollapsedRange(forBundleID bundleID: String) -> Bool {
        let key = bundleID.lowercased()
        guard Self.trustedCaretApps.contains(key) else { return false }
        let profile = profile(forBundleID: key)
        return profile.trustsCollapsedRange && !profile.excluded
    }

    /// The apps whose collapsed caret is trusted, and the only ones that can
    /// be: TextEdit and Notes, the two native text views whose selection was
    /// read through `AXSelectedText` and bounded through `AXBoundsForRange` in
    /// the M2 matrix (APP-COMPAT §3). What they answer for a bare caret — `""`
    /// over `{location, 0}` — is what an `NSTextView` reports and is **not yet
    /// measured** in either; the owner's caret check confirms it (OWNER-CHECKS
    /// item 63). Mail is native too and is **not** here — it was never
    /// measured (APP-COMPAT §3), and "native" is a family, not a measurement;
    /// nor are Chromium, Electron and WebKit, whose web areas report a range
    /// that is stale or collapsed whatever is selected. Lower-case, as every
    /// lookup here is.
    public static let trustedCaretApps: Set<String> = ["com.apple.textedit", "com.apple.notes"]

    public func family(forBundleID bundleID: String) -> AppFamily {
        profile(forBundleID: bundleID).family
    }

    // MARK: - The table

    static let nativeDefault = AppProfile(match: nil, family: .native)

    /// Family defaults. Note that **no** family is gesture-only any more: the
    /// 80 ms race of PLAN §4.6 step 4 replaced that rule on 2026-09-20.
    public static let familyDefaults: [AppFamily: AppProfile] = [
        .native: nativeDefault,
        .chromium: AppProfile(match: nil, family: .chromium, prepare: .axEnhancedUserInterface),
        .electron: AppProfile(match: nil, family: .electron, prepare: .axManualAccessibility),
        .webkit: AppProfile(match: nil, family: .webkit, prepare: .none),
    ]

    /// Bundle IDs this table classifies **without any measurement behind
    /// them**, on the assumption that a sibling behaves like the build that was
    /// measured.
    ///
    /// The assumption is reasonable and it is still an assumption, so it is
    /// declared rather than left implicit in a list of fourteen strings. Chrome
    /// was characterised on 2026-09-19 (APP-COMPAT §8); Chrome Canary, Vivaldi
    /// and Opera were not, and Figma and Spotify have never been opened by this
    /// app at all. `MatrixParityTests` requires every entry in `familyTable` to
    /// be either a row in APP-COMPAT §3 or a member of this set, so adding a
    /// bundle ID on a hunch is a visible act.
    public static let inheritedWithoutMeasurement: Set<String> = [
        "com.google.chrome.beta", "com.google.chrome.canary", "com.google.chrome.dev",
        "org.chromium.chromium", "com.brave.browser.beta", "com.brave.browser.nightly",
        "com.microsoft.edgemac.beta", "company.thebrowser.dia",
        "com.vivaldi.vivaldi", "com.operasoftware.opera",
        "com.hnc.discord", "so.notion.desktop", "com.microsoft.vscodeinsiders",
        "com.todesktop.230313mzl4w4u92", "com.figma.desktop", "com.spotify.client",
        "com.apple.safaritechnologypreview",
    ]

    /// Resolution step 2. Lower-cased keys; the lookup lower-cases too.
    public static let familyTable: [String: AppFamily] = {
        var table: [String: AppFamily] = [:]
        for id in [
            "com.google.chrome", "com.google.chrome.beta", "com.google.chrome.canary",
            "com.google.chrome.dev", "org.chromium.chromium", "com.brave.browser",
            "com.brave.browser.beta", "com.brave.browser.nightly", "com.microsoft.edgemac",
            "com.microsoft.edgemac.beta", "company.thebrowser.browser", "company.thebrowser.dia",
            "com.vivaldi.vivaldi", "com.operasoftware.opera",
        ] { table[id] = .chromium }
        for id in [
            "com.tinyspeck.slackmacgap", "com.hnc.discord", "notion.id", "so.notion.desktop",
            "com.microsoft.vscode", "com.microsoft.vscodeinsiders", "com.todesktop.230313mzl4w4u92",
            "com.figma.desktop", "com.spotify.client",
            // The Claude desktop app. Measured 2026-09-23 (APP-COMPAT §8): its
            // bundle carries `Electron Framework.framework`, and two reads made
            // while it resolved as native found no focused element at all —
            // the symptom of an Electron app that was never sent
            // `AXManualAccessibility` and so never built its tree.
            "com.anthropic.claudefordesktop",
        ] { table[id] = .electron }
        for id in ["com.apple.safari", "com.apple.safaritechnologypreview"] { table[id] = .webkit }
        return table
    }()

    /// Exact rows. Each one cites the measurement or the plan line behind it.
    public static let defaultRows: [String: AppProfile] = {
        var rows: [String: AppProfile] = [:]

        // --- Excluded, PLAN §4.6 step 5. The list itself lives on `GuardRail`,
        // which checks it before consulting any of this: these rows turn the
        // spark off as well, but they are a convenience, not the enforcement.
        // A row added below for the same bundle id would overwrite one of these
        // and silently un-exclude the app — which is exactly why the guard does
        // not trust the table (`GuardRail.alwaysExcluded`).
        for id in GuardRail.alwaysExcluded {
            rows[id] = AppProfile(match: id, family: .native, sparkPolicy: .off, excluded: true)
        }

        // --- Slack. Measured 2026-09-20 (APP-COMPAT §8): reads through
        // AXSelectedText and text markers, **reports bounds every time**
        // (falsifying Q6), preserves line breaks (falsifying the flattening
        // half of Q4) and substitutes U+FFFC for emoji and mention chips
        // (confirming the other half). Composer is an editable AXTextArea.
        // Paste only, and a trailing newline would send the message (Q11).
        rows["com.tinyspeck.slackmacgap"] = AppProfile(
            match: "com.tinyspeck.slackmacgap",
            family: .electron,
            // Never sent in the measured run and Slack read anyway; kept
            // because it is cheap and Electron versions differ.
            prepare: .axManualAccessibility,
            insertion: .paste,
            reReadBeforeApply: true,
            postInsertFixups: [.stripTrailingNewline],
            // Formatting is the app's; tone is the skills' (owner,
            // 2026-10-07; M9), so the style half applies only where no skill
            // says otherwise.
            promptHints: "The text is a Slack message. Slack renders only simple markdown (*bold*, _italic_, "
                + "`code`); use no other formatting. Unless a skill says otherwise, keep it short and plain and "
                + "do not open with a greeting line."
        )

        // --- Chromium browsers. Gmail measured 2026-09-19 in Chrome with
        // AXEnhancedUserInterface set: reading pane and compose box both read,
        // bounds from AXBoundsForTextMarkerRange, roles separate read-only from
        // editable. Paste only — a web area reports no AXValue to verify an AX
        // set against.
        for id in AppProfiles.familyTable.filter({ $0.value == .chromium }).keys {
            rows[id] = AppProfile(match: id, family: .chromium,
                                  prepare: .axEnhancedUserInterface,
                                  insertion: .paste)
        }

        // --- Safari and WebKit: no preparation needed (PLAN §4.6 step 2).
        for id in AppProfiles.familyTable.filter({ $0.value == .webkit }).keys {
            rows[id] = AppProfile(match: id, family: .webkit, prepare: .none, insertion: .paste)
        }

        // --- VS Code: paste, never AX set (PLAN §4.7 — it reports success and
        // changes nothing, APP-COMPAT Q8). Its editor's `AXValue` is not the
        // text (APP-COMPAT §8, 2026-09-24) — measured in VS Code only. Insiders
        // and Cursor share the editor and very likely the text area, but a
        // profile fact is a measurement, not a family resemblance.
        for id in ["com.microsoft.vscode", "com.microsoft.vscodeinsiders", "com.todesktop.230313mzl4w4u92"] {
            rows[id] = AppProfile(match: id, family: .electron, prepare: .axManualAccessibility,
                                  insertion: .paste, reReadBeforeApply: true,
                                  valueIsNotTheField: id == "com.microsoft.vscode")
        }

        // --- Notion, Discord: Electron, paste (PLAN §4.7).
        for id in ["notion.id", "so.notion.desktop", "com.hnc.discord"] {
            rows[id] = AppProfile(match: id, family: .electron, prepare: .axManualAccessibility,
                                  insertion: .paste)
        }

        // --- Native text views on the AX-set allow-list (PLAN §4.7:
        // "Mail.app/Notes/TextEdit: AX set allowed"). §4.7 allows the strategy
        // in these three; it does not require it, and the allow-list is
        // narrowed here to the one app where it has been **measured**.
        //
        // TextEdit is that app: replace (AX set) and paste were both exercised
        // end to end and verified by read-back on 2026-09-20 (APP-COMPAT §8).
        //
        // Notes and Mail were never write-tested — APP-COMPAT §8 says so in as
        // many words — and the first time Notes was tried end to end, at M1,
        // the answer could not be written at all. `.axSet` has no fallback by
        // design (see `applyByAXSet`), and `Coordinator`'s "Paste" offer
        // re-enters the same strategy, so an app that refuses an AX set leaves
        // the user with no way to apply the answer at all. `.paste` is the
        // default everywhere (PLAN §4.7) and is the strategy that is measured
        // to work on this machine, so it is what these two get until a spike
        // run says otherwise.
        //
        // TextEdit and Notes also trust their collapsed caret (M5, DESIGN
        // decision L9): `trustedCaretApps` is the allow-list, these rows are
        // its claim, and Mail's row below makes none.
        rows["com.apple.textedit"] = AppProfile(match: "com.apple.textedit", family: .native,
                                                insertion: .axSet, trustsCollapsedRange: true)
        rows["com.apple.notes"] = AppProfile(match: "com.apple.notes", family: .native,
                                             insertion: .paste, trustsCollapsedRange: true)
        rows["com.apple.mail"] = AppProfile(
            match: "com.apple.mail", family: .native, insertion: .paste,
            // The signature block is the system prompt's rule now, and a
            // sign-off is the skills' (owner, 2026-10-07; M9).
            promptHints: "The text is part of an email. Unless a skill says otherwise, match the register of the "
                + "surrounding message."
        )

        return rows
    }()
}
