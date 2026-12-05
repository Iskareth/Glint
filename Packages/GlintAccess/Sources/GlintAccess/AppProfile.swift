//  AppProfile.swift — the single place where "Slack is weird" lives.
//
//  ARCHITECTURE §6.1: a profile is **data, not code**, so that neither the
//  reader nor the inserter carries an app-specific branch. Adding an app means
//  adding a row here and a row in docs/APP-COMPAT.md — never an `if bundleID ==`
//  in a pipeline.
//
//  Every value below is either measured (docs/APP-COMPAT.md §8) or taken from
//  PLAN §4.6/§4.7, and each row says which. M2 re-measures them against the
//  full matrix.

import Foundation
import GlintCore

/// How an app builds its accessibility tree. Never sniffed at runtime: the
/// answer decides whether a selection can be read at all, so it is resolved
/// from a committed table (ARCHITECTURE §6.1).
public enum AppFamily: String, Sendable, CaseIterable {
    case native, chromium, electron, webkit
}

/// PLAN §4.6 step 2, run once per app when it becomes frontmost.
public enum AXPreparation: String, Sendable, Equatable {
    case none
    /// Electron ≥ 23, set on the application element.
    case axManualAccessibility
    /// Chromium; the tree is usable roughly 2 s later, and the flag has known
    /// side effects on window managers, so it is unset on quit (PLAN §4.6
    /// step 2, APP-COMPAT Q2).
    case axEnhancedUserInterface
}

/// PLAN §3.2's per-app spark setting. It never affects the hotkey.
public enum SparkPolicy: String, Sendable, Equatable {
    case readOnlyAndEditable, editableOnly, off
}

/// PLAN §4.7. `paste` is the default everywhere; `axSet` is an allow-list.
public enum InsertionStrategy: String, Sendable, Equatable {
    case paste, axSet, menuPaste
}

/// Per-app repairs applied to the text **before** it is written back.
public enum PostInsertFixup: String, Sendable, Equatable, CaseIterable {
    /// Slack sends the message when a paste ends in a newline (APP-COMPAT Q11).
    case stripTrailingNewline
}

public struct AppProfile: Sendable, Equatable {
    /// Bundle id this row matches, or `nil` for a family default.
    public let match: String?
    public let family: AppFamily
    public let prepare: AXPreparation
    /// Reordering or disabling of PLAN §4.6 steps 3a–3d. `.menuCopy` and
    /// `.commandC` are only ever attempted on the **explicit** path, whatever
    /// this says; a chain that lists them does not make them passive.
    public let readerChain: [ReadStrategy]
    /// Show the spark on the gesture alone and read on click. Since 2026-09-20
    /// the race of PLAN §4.6 step 4 covers the slow-read case for every app, so
    /// this defaults to `false` everywhere; the field stays because a profile
    /// may still need to force it.
    public let gestureOnlySpark: Bool
    public let sparkPolicy: SparkPolicy
    public let insertion: InsertionStrategy
    /// Whether the AX-only re-read before an insertion (ARCHITECTURE §7 step 1)
    /// is available here. `false` states plainly that a selection changed after
    /// reading is undetectable in this app — it does **not** stop the
    /// insertion.
    public let reReadBeforeApply: Bool
    public let postInsertFixups: Set<PostInsertFixup>
    /// Fixed-delay clipboard restore for apps that read the pasteboard lazily.
    /// `nil` means receipt-based restore (the default, PLAN §4.7).
    public let restoreDelay: Duration?
    /// The focused element's `AXValue` is not the text the user is editing, so
    /// nothing read from it can confirm a paste. VS Code's editor answers
    /// accessibility through a hidden text area that is empty whatever is
    /// selected or typed (APP-COMPAT §8, 2026-09-24). Every paste here ends
    /// `.uncheckable`: a notice, never a Paste button that pastes a second copy
    /// (PLAN §4.7). The generic rule — a value empty while text was selected —
    /// catches the same app only when something is selected; Compose on a
    /// blank line has nothing selected, and an empty value there is exactly
    /// what a real, empty draft looks like.
    public let valueIsNotTheField: Bool
    /// The row's claim that this app's collapsed `AXSelectedTextRange` is the
    /// truth: an empty `AXSelectedText` over a zero-length range in an editable
    /// element means **nothing is selected**, and the caret is where the range
    /// says (M5, DESIGN decision L9).
    ///
    /// Two things follow from it: the explicit read skips menu-Copy and ⌘C
    /// there (no keystroke is posted into a document that has nothing
    /// selected, F3 of the M5 plan), and Compose may read the text around the
    /// caret by range. Both are worth having only where the claim is measured,
    /// and both are harmful where it is false — a web area reports a range
    /// that is "stale or collapsed" whatever is selected (`SelectionReader`).
    ///
    /// **A claim, not the decision.** The decision is
    /// `AppProfiles.trustsCollapsedRange(forBundleID:)`, which also needs the
    /// app's own bundle id on `AppProfiles.trustedCaretApps`: a row may only
    /// narrow the allow-list, never add an app to it (THREAT-MODEL T14), so a
    /// row for an unlisted app that says `true` changes nothing.
    public let trustsCollapsedRange: Bool
    /// The app-specific sentence(s) `PromptBuilder` appends to the system
    /// prompt. The **only** home for app-specific prompt text; `Coordinator`
    /// carries it across, because `PromptBuilder` [Core] cannot import this
    /// module (ARCHITECTURE §6.1).
    public let promptHints: String?
    /// No spark, no read, ever. Not profile-overridable in the direction of
    /// permissiveness (THREAT-MODEL T14): a user override may exclude more apps
    /// and never fewer.
    public let excluded: Bool

    public init(
        match: String?,
        family: AppFamily,
        prepare: AXPreparation = .none,
        readerChain: [ReadStrategy] = AppProfile.defaultChain,
        gestureOnlySpark: Bool = false,
        sparkPolicy: SparkPolicy = .readOnlyAndEditable,
        insertion: InsertionStrategy = .paste,
        reReadBeforeApply: Bool = true,
        postInsertFixups: Set<PostInsertFixup> = [],
        restoreDelay: Duration? = nil,
        valueIsNotTheField: Bool = false,
        trustsCollapsedRange: Bool = false,
        promptHints: String? = nil,
        excluded: Bool = false
    ) {
        self.match = match
        self.family = family
        self.prepare = prepare
        self.readerChain = readerChain
        self.gestureOnlySpark = gestureOnlySpark
        self.sparkPolicy = sparkPolicy
        self.insertion = insertion
        self.reReadBeforeApply = reReadBeforeApply
        self.postInsertFixups = postInsertFixups
        self.restoreDelay = restoreDelay
        self.valueIsNotTheField = valueIsNotTheField
        self.trustsCollapsedRange = trustsCollapsedRange
        self.promptHints = promptHints
        self.excluded = excluded
    }

    /// PLAN §4.6 step 3 in its printed order.
    public static let defaultChain: [ReadStrategy] = [.axSelectedText, .textMarkerRange, .menuCopy, .commandC]

    /// Whether the downward search for an `AXWebArea` — breadth-first from the
    /// focused window, up to the descent cap, two accessibility calls per node
    /// — may run for this app.
    ///
    /// It only ever finds anything in an app that renders text in a web view,
    /// where the focused element can be chrome or the window itself while the
    /// selection lives in the page (a mouse-selected paragraph in the Gmail
    /// reading pane, a message row in Slack). In a native app there is no
    /// `AXWebArea` to find and the descent is a guaranteed miss paid at full
    /// price, inside an 80 ms budget — so `.native` is the one family that
    /// never descends.
    ///
    /// **Electron used to be excluded here** on the assumption that it always
    /// reports its `AXWebArea` at or above focus, which the cheap upward walk
    /// catches. `Tools/spike-ax.swift` makes no such assumption — it descends
    /// for every app (`readFocus(descend:)` defaults to true) — and it is the
    /// tool that reads Slack correctly. The app must not be less thorough than
    /// the spike it was ported from.
    ///
    /// Derived from the profile rather than sniffed in the pipeline, so "which
    /// apps descend" stays data (ARCHITECTURE §6.1).
    public var allowsWebAreaDescent: Bool {
        family != .native && readerChain.contains(.textMarkerRange)
    }

    /// The passive part of this profile's chain. Menu-Copy and ⌘C touch the
    /// pasteboard and are **explicit-invocation only** — spark click or hotkey
    /// (PLAN §4.6 step 3, §5). This is enforced here, once, rather than at each
    /// call site.
    /// The strategies a **passive** read may use: the two that read
    /// accessibility attributes, never the two that touch the clipboard
    /// (PLAN §4.6 step 3, and a CLAUDE.md hard rule).
    ///
    /// `SelectionReader.read` iterates this on the passive path, so the
    /// restriction is structural. It was not: until 2026-09-22 nothing read
    /// this property at all, the rule lived in two `guard` statements at the
    /// call sites, and the test that claimed to cover it was asserting the
    /// shape of a value the production code never consulted.
    public var passiveChain: [ReadStrategy] {
        readerChain.filter { $0 == .axSelectedText || $0 == .textMarkerRange }
    }

    /// Whether the spark may appear for a selection with this editability.
    public func allowsSpark(isEditable: Bool) -> Bool {
        switch sparkPolicy {
        case .readOnlyAndEditable: true
        case .editableOnly: isEditable
        case .off: false
        }
    }

    /// The text actually written back, after this profile's repairs.
    public func fixUp(_ text: String) -> String {
        var result = text
        if postInsertFixups.contains(.stripTrailingNewline) {
            while result.hasSuffix("\n") || result.hasSuffix("\r") {
                result.removeLast()
            }
        }
        return result
    }
}
