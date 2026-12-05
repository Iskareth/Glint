//  TextInserter.swift — giving the answer back to the app it came from.
//
//  ARCHITECTURE §7, in order, with the two rules that are never negotiable:
//
//  * **the paste is posted to the recorded pid**, never globally, so it cannot
//    land in Glint's own window or in whatever became frontmost;
//  * **nothing is ever retried.** A retry after the clipboard has been restored
//    pastes the user's *previous* clipboard, which may be a password. An
//    unverifiable or failed insertion is surfaced as a "Paste" button by
//    `Coordinator`; this module returns the outcome and stops.
//
//  Like `SelectionReader` this is an actor on its own serial queue, and it
//  resolves its own `AXUIElement` from `Selection.pid` — handles are never
//  passed between actors (ARCHITECTURE §2.2).

import CoreGraphics
import Dispatch
import Foundation
import GlintCore

/// What happened, in the vocabulary DESIGN §4.2 switches on.
public enum InsertionOutcome: Sendable, Equatable {
    /// Written, and a read-back confirmed it. `Applied`; ⌘Z in the source app
    /// undoes it.
    case verified(InsertionStrategy)
    /// Written, and the read-back ran and did not find it. Not a reason to
    /// have withheld the write (ARCHITECTURE §7 step 7); `Coordinator` keeps
    /// the result and the manual "Paste" path.
    case unverifiable(InsertionStrategy)
    /// Written into an app that offers **nothing to read back**: no value and
    /// no character count, or a value that cannot be the field because it is
    /// empty while text was selected — VS Code's editor (APP-COMPAT §8,
    /// 2026-09-24). There is nothing to verify against and the paste most
    /// likely landed, so `Coordinator` shows a notice rather than a Paste
    /// button, which would paste a second copy (PLAN §4.7, decided
    /// 2026-09-24). Not a success either: nothing confirmed it.
    case uncheckable(InsertionStrategy)
    /// The Copy action: the result is on the clipboard and **nothing** was
    /// written into the source app.
    case copied
    /// **Nothing was written anywhere** — not into the app, not onto the
    /// clipboard. That holds for every `InsertionRefusal` without exception:
    /// each one is either a guard that ran before the first write, or a write
    /// that the OS itself rejected. An outcome where something *may* have
    /// landed and could not be confirmed is `.unverifiable`, never this.
    ///
    /// `Coordinator` can therefore rely on it: no refusal may be reported to
    /// the user as "Glint couldn't confirm the text was pasted", because that
    /// sentence says their document may have changed when it did not.
    case refused(InsertionRefusal)
}

public enum InsertionRefusal: Sendable, Equatable {
    /// The pre-insertion re-read came back **different**. Downgrade to Copy and
    /// say so; never write into something the user has moved.
    case selectionChanged
    /// The user went to a third app, or the source window closed. Nothing is
    /// written to the pasteboard and no paste is posted (DESIGN §4.2).
    case appSwitched
    /// Glint's own panel never resigned key, so the source app never got focus
    /// back and a ⌘V would have gone nowhere useful.
    case panelKeptFocus
    case secureInput
    case excludedApp
    case notTrusted
    case noFocusedElement
    /// The clipboard holds types promised by their owner that cannot be read,
    /// so it could not be put back afterwards. Refusing leaves it untouched.
    case clipboardNotSnapshottable
    /// Something was copied between the snapshot and the write, so the snapshot
    /// no longer describes what is there and restoring it would destroy it —
    /// or the clipboard was already held by Glint's own explicit-copy read, in
    /// which case the two cycles would interleave over one OS resource. Both
    /// are "the clipboard is not ours to take"; neither writes anything.
    case clipboardChangedUnderUs
    case eventPostFailed
    /// `AXUIElementSetAttributeValue` itself threw, so the OS rejected the
    /// write and nothing was changed.
    case axSetFailed
    /// **Insert** asked the app to collapse the selection to a caret and the
    /// app would not: it reports no `AXSelectedTextRange`, or it reported one
    /// and the read-back shows the caret did not move.
    ///
    /// This is a refusal rather than a fallback on purpose. Without the
    /// collapse a ⌘V *replaces* the selection, so "insert beside this" would
    /// silently destroy the text the user chose to keep — and the apps that do
    /// not answer the attribute are Gmail's compose box, the Slack composer and
    /// Notion, which are the headline targets of the M2 matrix.
    case caretUnavailable
    case nothingToWrite
}

/// The one thing this module cannot observe for itself: whether Glint's own
/// panel has given focus back. `Coordinator` [App] implements it against
/// `PopoverPanel.isKeyWindow`; the source app's key window cannot be observed
/// at all, which is why this is a proxy and is written here as one
/// (ARCHITECTURE §7 step 2a).
public protocol FocusHandoff: Sendable {
    func waitForPanelHandoff(timeout: Duration) async -> Bool
}

/// For tests and for the paths where no panel was ever shown.
public struct ImmediateFocusHandoff: FocusHandoff {
    public init() {}
    public func waitForPanelHandoff(timeout _: Duration) async -> Bool { true }
}

public actor TextInserter {
    public struct Configuration: Sendable {
        /// After the panel reports `resignKey`, before anything is posted.
        /// M2-tunable; it becomes an `AppProfile` field only if measurement
        /// shows an app needs its own (ARCHITECTURE §7 step 2a).
        public var settleDelay: Duration = .milliseconds(60)
        /// The app-switch guard: polled every `pollInterval`, capped at
        /// `frontmostCap` (ARCHITECTURE §7 step 2b).
        public var pollInterval: Duration = .milliseconds(20)
        public var frontmostCap: Duration = .milliseconds(300)
        /// A second bound on the same loop, in polls rather than time. Each
        /// poll is a synchronous accessibility call that carries no messaging
        /// timeout (`FrontmostResolver`), so `frontmostCap` alone bounds only
        /// the *sleeping* and the user's real wait after pressing Return is
        /// unbounded. Sized to the cap divided by the interval, plus one.
        public var frontmostPollCap: Int = 16
        public var handoffTimeout: Duration = .milliseconds(500)
        /// Receipt-based restore: settle after the last read, and the hard cap
        /// (PLAN §4.7).
        public var receiptSettle: Duration = .milliseconds(200)
        public var receiptCap: Duration = .seconds(8)
        /// How long to let an app apply an AX set before reading it back.
        public var axSetSettle: Duration = .milliseconds(150)
        /// How long a caret move may take to show up in a read-back.
        ///
        /// Measured need, not caution: the owner's capture on 2026-09-24 showed
        /// Insert refused in Gmail's compose box and the Slack composer with
        /// "the caret did not move where it was put" — the move was *accepted*,
        /// and read back once, immediately. Both are Chromium underneath, which
        /// updates its accessibility tree after the change rather than during
        /// it. Notes, which answers synchronously, was unaffected.
        public var caretSettle: Duration = .milliseconds(150)
        /// How long a pasted answer may take to appear in the field's value
        /// before the paste is called unverifiable. The same Chromium lag, on
        /// the paste: Replace landed in Gmail and was still reported
        /// unconfirmed, behind a Paste button that would have pasted it twice.
        public var verifySettle: Duration = .milliseconds(300)
        public var messagingTimeout: Double = 0.3
        /// Menu items examined while looking for Edit ▸ Paste (`.menuPaste`).
        public var menuScanCap: Int = 400

        public init() {}
    }

    private let ax: any AXClient
    private let reader: SelectionReader
    /// The profile table as Settings leaves it. An insertion takes one
    /// snapshot at its start and keeps it through every `await` that follows
    /// (CLAUDE.md pattern 5).
    private let liveProfiles: LiveAppProfiles
    private let guardRail: GuardRail
    private let pasteboard: any Pasteboard
    private let clipboard: ClipboardLock
    private let poster: any EventPoster
    private let clock: any Clock
    private let frontmost: FrontmostResolver
    private let configuration: Configuration

    private nonisolated let executorQueue = DispatchSerialQueue(
        label: "com.iskareth.glint.text-inserter", qos: .userInitiated
    )

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        executorQueue.asUnownedSerialExecutor()
    }

    public init(
        ax: any AXClient,
        reader: SelectionReader,
        liveProfiles: LiveAppProfiles,
        guardRail: GuardRail,
        pasteboard: any Pasteboard,
        clipboard: ClipboardLock,
        poster: any EventPoster,
        clock: any Clock,
        frontmost: FrontmostResolver,
        configuration: Configuration = Configuration()
    ) {
        self.ax = ax
        self.reader = reader
        self.liveProfiles = liveProfiles
        self.guardRail = guardRail
        self.pasteboard = pasteboard
        self.clipboard = clipboard
        self.poster = poster
        self.clock = clock
        self.frontmost = frontmost
        self.configuration = configuration
    }

    /// An inserter over a fixed table, which no setting changes — the test
    /// harnesses' shape before M6a, kept so they build unchanged.
    public init(
        ax: any AXClient,
        reader: SelectionReader,
        profiles: AppProfiles,
        guardRail: GuardRail,
        pasteboard: any Pasteboard,
        clipboard: ClipboardLock,
        poster: any EventPoster,
        clock: any Clock,
        frontmost: FrontmostResolver,
        configuration: Configuration = Configuration()
    ) {
        self.init(ax: ax, reader: reader, liveProfiles: LiveAppProfiles(base: profiles), guardRail: guardRail,
                  pasteboard: pasteboard, clipboard: clipboard, poster: poster, clock: clock,
                  frontmost: frontmost, configuration: configuration)
    }

    /// The Copy action. The result goes to the clipboard normally — no
    /// transient markers, no snapshot, nothing to restore — because the user
    /// asked for it to stay there (ARCHITECTURE §7, "Copy only").
    public func copyToClipboard(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        _ = pasteboard.writePlain(text)
        return true
    }

    /// Replace the selection, or insert at the caret.
    ///
    /// `insertBelow` prefixes a newline (ARCHITECTURE §7, "Insert below"). The
    /// `.copy` action never reaches here: `Coordinator` calls
    /// `copyToClipboard` for it.
    public func apply(
        _ text: String,
        to selection: Selection,
        action: PrimaryAction,
        insertBelow: Bool = false,
        handoff: any FocusHandoff = ImmediateFocusHandoff()
    ) async -> InsertionOutcome {
        guard action != .copy else {
            return copyToClipboard(text) ? .copied : .refused(.nothingToWrite)
        }
        // The one snapshot this insertion takes: everything below, across
        // every `await`, is decided against this profile.
        let profile = liveProfiles.current.profile(forBundleID: selection.bundleID)
        let fixed = profile.fixUp(text)
        let payload: String = if insertBelow {
            "\n" + fixed
        } else if action == .insertAtCaret,
                  Self.needsSeparatingSpace(after: selection.text, before: fixed)
        {
            // The owner, 2026-09-24: inserting beside a selection "should add a
            // space between the selected text + what is now chosen to paste in
            // behind it". Without one, "see you then" + "Sounds good." lands as
            // "see you thenSounds good.".
            " " + fixed
        } else {
            fixed
        }
        guard !payload.isEmpty else { return .refused(.nothingToWrite) }

        AccessLog.insert.debug("""
        insertion begins in \(selection.bundleID, privacy: .public) pid=\(selection.pid, privacy: .public) \
        action=\(String(describing: action), privacy: .public) below=\(insertBelow, privacy: .public) \
        strategy=\(profile.insertion.rawValue, privacy: .public) \
        payload=\(payload.count, privacy: .public) chars
        """)

        let target = SelectionTarget(pid: selection.pid, bundleID: selection.bundleID,
                                     appName: selection.bundleID, trigger: .explicit)
        if let refusal = guardRail.beforeAnyRead(target: target, profile: profile,
                                                 isTrusted: ax.isTrusted())
        {
            AccessLog.insert.info("""
            insertion refused by guard 5a in \(selection.bundleID, privacy: .public): \
            \(String(describing: refusal), privacy: .public)
            """)
            return .refused(Self.refusal(for: refusal))
        }

        // 1. Re-read, AX-only. A re-read that CHANGED refuses; a re-read that
        //    could not be made does not — the default strategy is paste, and a
        //    blanket "no AX read → Copy" rule would turn Replace off in Slack
        //    and in Gmail-in-Chromium, which is the opposite of what the plan
        //    asks for (ARCHITECTURE §7 step 1).
        if profile.reReadBeforeApply, selection.hasText {
            let outcome = await reader.axOnlyRead(target)
            if case let .text(current) = outcome, current.text != selection.text {
                AccessLog.insert.info("""
                insertion refused: the selection changed after it was read \
                (\(selection.text.count, privacy: .public) → \(current.text.count, privacy: .public) chars)
                """)
                return .refused(.selectionChanged)
            }
        }

        // 2a. Yield focus, by proxy: Glint cannot observe the source app's key
        //     window, only its own panel's resignKey.
        guard await handoff.waitForPanelHandoff(timeout: configuration.handoffTimeout) else {
            AccessLog.insert.info("""
            insertion refused: Glint's panel still held key after \
            \(String(describing: self.configuration.handoffTimeout), privacy: .public)
            """)
            return .refused(.panelKeptFocus)
        }
        try? await clock.sleep(for: configuration.settleDelay)

        // 2b. The app-switch guard. A different question from 2a, and it does
        //     not stand in for it.
        guard await waitForFrontmost(pid: selection.pid) else {
            AccessLog.insert.info("insertion refused: the source app did not come back")
            return .refused(.appSwitched)
        }

        // The inserter resolves its own element, inside its own actor, and
        // compares it against what `Selection` recorded before writing.
        let app = ax.application(pid: selection.pid)
        ax.setMessagingTimeout(configuration.messagingTimeout, on: app)
        guard let focused = ax.element(AXAttribute.focusedUIElement, of: app) else {
            AccessLog.insert.info("""
            insertion refused: \(selection.bundleID, privacy: .public) reports no focused element
            """)
            return .refused(.noFocusedElement)
        }
        ax.setMessagingTimeout(configuration.messagingTimeout, on: focused)
        let role = ax.string(AXAttribute.role, of: focused) ?? ""
        let subrole = ax.string(AXAttribute.subrole, of: focused) ?? ""
        AccessLog.insert.debug("""
        insertion target in \(selection.bundleID, privacy: .public): \
        role=\(role.isEmpty ? "(none)" : role, privacy: .public) \
        subrole=\(subrole.isEmpty ? "(none)" : subrole, privacy: .public)
        """)
        if guardRail.afterFocus(role: role, subrole: subrole) != nil {
            AccessLog.insert.info("insertion refused: the focused element is a secure field")
            return .refused(.secureInput)
        }
        if let recorded = selection.range,
           let current = ax.value(AXAttribute.selectedTextRange, of: focused)?.rangeValue
        {
            // **Tolerance, not equality — and not overlap.** The hypothesis is
            // that an app normalises its own range when its window regains key,
            // and that Electron reports an off-by-one `AXSelectedTextRange`;
            // both would give a range a unit or two from the recorded one while
            // describing the same selection, and a strict equality test threw
            // the user's answer away for it. Both are **unconfirmed** —
            // APP-COMPAT §6 marks Q5 `UNCONFIRMED` and neither has been
            // measured here — so the tolerance is deliberately two units and
            // no more (`describeSameSelection`).
            //
            // This is not a second copy of the content re-read above: that one
            // does not fire when the AX-only read answers `.empty`, or in a
            // profile with `reReadBeforeApply == false`, so this is the only
            // guard left on those paths and it has to refuse a ⌘A.
            let same = Self.describeSameSelection(recorded, current)
            AccessLog.insert.debug("""
            range check in \(selection.bundleID, privacy: .public): \
            recorded=\(recorded.location, privacy: .public)+\(recorded.length, privacy: .public) \
            current=\(current.location, privacy: .public)+\(current.length, privacy: .public) \
            same=\(same, privacy: .public)
            """)
            guard same else {
                AccessLog.insert.info("insertion refused: the selected range moved after it was read")
                return .refused(.selectionChanged)
            }
        }

        // Whether the focused field should be holding the selection the user
        // made. Insert-below from Read mode is the exception: its selection is
        // in read-only content, and the answer goes to the caret of whatever
        // field has focus, which holds no selection of the user's to protect.
        let fieldHoldsTheSelection = selection.hasText && !insertBelow
        switch profile.insertion {
        case .axSet:
            return await applyByAXSet(payload, focused: focused, action: action,
                                      fieldHoldsTheSelection: fieldHoldsTheSelection)
        case .paste, .menuPaste:
            return await applyByPaste(payload, selection: selection, profile: profile,
                                      app: app, focused: focused, action: action,
                                      fieldHoldsTheSelection: fieldHoldsTheSelection)
        }
    }

    // MARK: - AX set (allow-list only)

    /// Counted as success **only** when the read-back matches — the text is
    /// found in the field's value, or `AXSelectedText` reads back as exactly
    /// what was written. Google Docs, VS Code and Pages report success without
    /// changing anything (APP-COMPAT Q8), so "the API said yes" is never the
    /// answer on its own.
    ///
    /// What a read-back that does not match is **not** is a refusal.
    /// `InsertionOutcome.refused` promises "nothing was written anywhere", and
    /// once `AXUIElementSetAttributeValue` has returned success that promise
    /// cannot be made: the app may have applied the write and normalised it —
    /// an AppKit text view substituting a curly apostrophe for a straight one
    /// is enough, because `occurrences(of:)` is an exact substring match. So a
    /// disagreeing read-back ends at `.unverifiable(.axSet)`: not success, and
    /// still the "Paste" button path of §7 step 8, but no longer a claim that
    /// the user's document is untouched. (Whether `setAccessibilitySelectedText`
    /// routes through NSTextView's substitution machinery is **reasoned, not
    /// measured** — the structural point does not depend on it.)
    ///
    /// It deliberately does **not** fall back to a paste. The strategy is per
    /// app and it is data (`AppProfile.insertion`); a fallback chain inside one
    /// invocation would be the branch that `AppProfile` exists to prevent.
    private func applyByAXSet(_ text: String, focused: AXHandle, action: PrimaryAction,
                              fieldHoldsTheSelection: Bool) async -> InsertionOutcome
    {
        // Read and logged, never used as a gate. `Tools/spike-ax.swift` —
        // the implementation that actually verified TextEdit's Replace on
        // 2026-09-20 — prints `AXUIElementIsAttributeSettable` as a field and
        // writes regardless, judging the outcome purely by read-back, and
        // APP-COMPAT §3 carries `unreliable` as a value for the editable-
        // detection column precisely because apps answer this attribute
        // inconsistently. Gating on it made a false `no` unapplyable: `.axSet`
        // has no fallback and `Coordinator`'s "Paste" offer re-enters this same
        // strategy, so TextEdit — the one app where Replace is measured to work
        // — would have had no way to apply an answer at all.
        let settable = ax.isSettable(AXAttribute.selectedText, of: focused)
        AccessLog.insert.debug("""
        AX set: AXSelectedText reports settable=\(settable, privacy: .public); \
        the write is attempted either way and judged by read-back
        """)
        let before = ax.string(AXAttribute.value, of: focused)
        let target = ax.value(AXAttribute.selectedTextRange, of: focused)?.rangeValue
        // Setting `AXSelectedText` over a standing selection replaces it, the
        // same as a ⌘V does — so Insert collapses first here too. It used to
        // happen on the paste path only, and ⌘⏎ in TextEdit replaced.
        if action == .insertAtCaret,
           let refusal = await collapseToEnd(of: target, in: focused,
                                             fieldHoldsTheSelection: fieldHoldsTheSelection)
        {
            return .refused(refusal)
        }
        do {
            try ax.setAttribute(AXAttribute.selectedText, of: focused, to: .string(text))
        } catch {
            // The OS rejected the write, so no text was written. An Insert has
            // already moved the caret, though, and `.refused` promises the
            // user's selection is as they left it — so it is put back.
            AccessLog.insert.error("AX set failed: \(String(describing: error), privacy: .public)")
            if action == .insertAtCaret { restoreSelection(target, in: focused) }
            return .refused(.axSetFailed)
        }
        // Give the app a beat to apply the change before reading it back.
        try? await clock.sleep(for: configuration.axSetSettle)

        if let after = ax.string(AXAttribute.value, of: focused) {
            let verdict = ReadBack(before: before, payload: text, target: target, action: action).judge(after)
            AccessLog.insert.info("""
            AX set read-back (\(String(describing: action), privacy: .public)): \
            \(verdict.rawValue, privacy: .public); value length \
            \(before?.utf16.count ?? 0, privacy: .public) → \(after.utf16.count, privacy: .public)
            """)
            if verdict.isVerified { return .verified(.axSet) }
            // Evidence of harm, not merely absence of proof: the second
            // reading below must not overrule it.
            if verdict == .replacedSelection { return .unverifiable(.axSet) }
        }
        // The attribute that was written, read straight back. This is the
        // read-back match CLAUDE.md and THREAT-MODEL T14 ask for, and it is the
        // one signal that survives a value the app normalised.
        if let selected = ax.string(AXAttribute.selectedText, of: focused), selected == text {
            return .verified(.axSet)
        }
        // **No character-count branch here.** `AXNumberOfCharacters` is a count,
        // not a read-back of the written text, and T14 does not allow a profile
        // or a strategy to remove the read-back requirement. Most apps collapse
        // the caret behind the written text, so an empty `AXSelectedText` is
        // not evidence of failure either way.
        AccessLog.insert.info("AX set could not be verified; the answer stays behind a Paste button")
        return .unverifiable(.axSet)
    }

    /// Did the field's character count move **by the amount a successful write
    /// would have moved it**?
    ///
    /// `AXNumberOfCharacters` is a **count** — structure, not content — and it
    /// is the one read-back a web area usually answers when `AXValue` does not.
    /// It is a **reasoned** fallback, not a measured one: no paste into Gmail
    /// or Slack has ever been run (APP-COMPAT §8 lists a paste into Slack under
    /// "Still to run", and Gmail's write path was never exercised at all), so
    /// what this covers is an app class, not an observation.
    ///
    /// `expectedDelta` is what makes it evidence rather than a coincidence. A
    /// bare "the count changed" accepts movement in either direction of any
    /// size, and the realistic trigger — a composer that clears or re-renders
    /// on focus change, which is exactly the app class this exists for — then
    /// reports a paste that never landed as `.verified`, `Coordinator`
    /// announces "Replaced", and the answer is discarded with no way back.
    /// `nil` means the range was never recorded (the web-area case, where
    /// nothing better exists) and the loose test is all there is.
    private func characterCountChanged(_ focused: AXHandle, from before: Int?,
                                       expectedDelta: Int?) -> Bool?
    {
        guard let before,
              let after = ax.value(AXAttribute.numberOfCharacters, of: focused)?.intValue
        else { return nil }
        let moved = after - before
        // Info, like the value read-back: every write should leave one line
        // in a `log stream` capture. A paste verified here used to leave none,
        // which is indistinguishable from a paste never attempted.
        AccessLog.insert.info("""
        character-count read-back: \(before, privacy: .public) → \(after, privacy: .public) \
        (moved \(moved, privacy: .public), expected \
        \(expectedDelta.map(String.init) ?? "unknown", privacy: .public))
        """)
        guard let expectedDelta else { return moved != 0 }
        return moved == expectedDelta
    }

    // MARK: - Paste (the default)

    private func applyByPaste(
        _ text: String,
        selection: Selection,
        profile: AppProfile,
        app: AXHandle,
        focused: AXHandle,
        action: PrimaryAction,
        fieldHoldsTheSelection: Bool
    ) async -> InsertionOutcome {
        // 3. Take the clipboard for the whole cycle. `SelectionReader`'s
        //    explicit copy runs the same snapshot → write → restore over the
        //    same OS resource from a different executor; without this they can
        //    interleave, and the reader would snapshot the answer this cycle is
        //    still waiting on a receipt for.
        guard clipboard.acquire() else {
            AccessLog.insert.info("insertion refused: another clipboard cycle is in flight")
            return .refused(.clipboardChangedUnderUs)
        }
        defer { clipboard.release() }

        //    Snapshot, and refuse rather than warn: a type that could not be
        //    snapshotted cannot be put back, and this path clears the
        //    pasteboard a few lines down. Nothing has been written yet, so
        //    returning here leaves the clipboard untouched.
        let snapshot = pasteboard.capture()
        guard snapshot.isRestorable else {
            AccessLog.insert.info("insertion refused: the clipboard holds types that cannot be restored")
            return .refused(.clipboardNotSnapshottable)
        }

        let before = ax.string(AXAttribute.value, of: focused)
        // The selection the paste acts on: swapped out by a Replace, collapsed
        // to its end by an Insert. Read once, here, for both the caret move and
        // the read-back's prediction.
        let target = ax.value(AXAttribute.selectedTextRange, of: focused)?.rangeValue
        let charactersBefore = ax.value(AXAttribute.numberOfCharacters, of: focused)?.intValue
        // What a successful write would do to `AXNumberOfCharacters`, in the
        // UTF-16 units that attribute counts. A replace swaps the recorded
        // range for the payload; an insert at the caret adds the payload and
        // removes nothing, because the selection was collapsed first. `nil`
        // where no range was ever recorded — the marker-chain and clipboard
        // strategies report none — and the count test then has to fall back to
        // "it moved at all".
        let expectedDelta: Int? = switch action {
        case .replace: selection.range.map { text.utf16.count - $0.length }
        case .insertAtCaret: text.utf16.count
        case .copy: nil
        }

        // Nothing above this point has written anything, and everything below
        // it has. The app-switch guard of step 2b ran before the app-element
        // resolution, the focused-element lookup, the role and subrole reads,
        // the range read, `capture()` — which round-trips to the owning app for
        // every flavour — and the `AXValue` read above, a window measured at
        // 183–304 ms on a first touch (APP-COMPAT §8). So it is asked again
        // here, immediately before the first write of any kind: the caret move
        // is an AX write into another application and `writeTransient` clears
        // the user's clipboard. Refusing after either would leave a collapsed
        // selection or a cleared clipboard behind a message saying nothing was
        // done — which is why `Tools/spike-ax.swift` orders it this way too.
        guard frontmost.resolvePIDOnCurrentExecutor()?.pid == selection.pid
        else {
            AccessLog.insert.info("insertion refused: the source app left before anything was written")
            return .refused(.appSwitched)
        }
        // The snapshot was taken a few accessibility calls ago. Anything copied
        // since is what is on the pasteboard now, and clearing it would destroy
        // that and put the older snapshot back in its place.
        guard pasteboard.changeCount() == snapshot.changeCount else {
            AccessLog.insert.info("""
            insertion refused: the clipboard changed after the snapshot \
            (\(snapshot.changeCount, privacy: .public) → \(self.pasteboard.changeCount(), privacy: .public))
            """)
            return .refused(.clipboardChangedUnderUs)
        }

        // Insert at caret: collapse the selection to its end first, then paste.
        // Nothing has been written yet, so a refusal here leaves the clipboard
        // and the document untouched — see `collapseToEnd(of:in:)`.
        if action == .insertAtCaret,
           let refusal = await collapseToEnd(of: target, in: focused,
                                             fieldHoldsTheSelection: fieldHoldsTheSelection)
        {
            return .refused(refusal)
        }
        // From here an Insert has moved the caret, and every refusal below
        // puts it back: `.refused` promises the user's selection is as they
        // left it, and the Paste the error offers re-runs this whole path
        // against the recorded range.
        let collapsed: NSRange? = action == .insertAtCaret ? target : nil

        // The clipboard, once more: the caret poll above can take up to
        // `caretSettle` against a slow app, and anything copied in that time is
        // what `writeTransient` would destroy.
        guard pasteboard.changeCount() == snapshot.changeCount else {
            AccessLog.insert.info("insertion refused: the clipboard changed while the caret settled")
            restoreSelection(collapsed, in: focused)
            return .refused(.clipboardChangedUnderUs)
        }

        // 4. Write, tagged transient. Through a promise so reads are counted —
        //    **except** where the profile carries a fixed restore delay, which
        //    is set exactly for the apps that do not service promises. Handing
        //    one of those a promise means waiting blind for a receipt that
        //    cannot arrive and then restoring, which is the hazard the delay
        //    exists to avoid. `Tools/spike-ax.swift` switches the same way on
        //    its `--restore fixed=Nms` flag.
        let write = pasteboard.writeTransient(text, source: PasteboardMarker.source,
                                              eager: profile.restoreDelay != nil)
        // From here until the restore, the user's clipboard is Glint's. Recorded
        // on the actor so `restorePendingNow()` can discharge it if the process
        // is told to quit mid-wait.
        pendingRestore = (snapshot, write.changeCount)

        // Checked once more immediately before the keystroke: the caret move
        // and the pasteboard write can themselves take a moment against a slow
        // app, and `postToPid` delivers to the recorded pid whatever is in
        // front now.
        guard frontmost.resolvePIDOnCurrentExecutor()?.pid == selection.pid
        else {
            AccessLog.insert.info("insertion refused: the source app left before the ⌘V was posted")
            restoreNow(snapshot, ownedChangeCount: write.changeCount)
            restoreSelection(collapsed, in: focused)
            return .refused(.appSwitched)
        }

        // 5. Paste, to the source process. Never a global event.
        let posted: Bool = switch profile.insertion {
        case .menuPaste: pressPasteMenuItem(app: app)
        default: poster.post(.commandV, toPID: selection.pid)
        }
        guard posted else {
            AccessLog.insert.error("""
            insertion refused: the \(profile.insertion.rawValue, privacy: .public) paste could not be posted
            """)
            restoreNow(snapshot, ownedChangeCount: write.changeCount)
            restoreSelection(collapsed, in: focused)
            return .refused(.eventPostFailed)
        }
        AccessLog.insert.debug("""
        \(profile.insertion.rawValue, privacy: .public) posted to pid \
        \(selection.pid, privacy: .public); waiting for a read receipt
        """)

        // 6. Restore on receipt — 200 ms after the last read, 8 s cap, and only
        //    while Glint still owns the pasteboard. Per-app fixed delay as the
        //    fallback for the apps that read it lazily (APP-COMPAT Q10).
        await waitBeforeRestore(receipts: write.receipts, fixedDelay: profile.restoreDelay)
        let restore = restoreNow(snapshot, ownedChangeCount: write.changeCount)
        if restore.succeeded {
            AccessLog.insert.debug("""
            clipboard restored after a paste: \(String(describing: restore), privacy: .public)
            """)
        } else {
            AccessLog.insert.error("""
            clipboard not restored after a paste: \(String(describing: restore), privacy: .public)
            """)
        }

        // 7. Verify where the app allows it. Where it does not, the result is
        //    unverifiable — which is the "Paste" button path, not a failure.
        //
        //    Two readings, **in order of strength and never one overriding the
        //    other**. `AXValue` is a read-back of the text itself, so when it
        //    is readable its answer is the answer: a field whose value does not
        //    contain the payload did not take the write, and a character count
        //    that happens to have moved is weaker evidence that must not turn
        //    that negative into "Applied" (THREAT-MODEL T14 — an AX write
        //    counts as success only when the read-back matches). The count is
        //    consulted only where `AXValue` is absent, which is a web area, and
        //    that is a **reasoned** fallback: APP-COMPAT §8 lists a paste into
        //    Slack under "Still to run" and no Gmail paste has ever been run.
        if profile.valueIsNotTheField {
            AccessLog.insert.info("""
            paste into \(selection.bundleID, privacy: .public) \
            (\(String(describing: action), privacy: .public)) cannot be checked: its profile \
            records that the value is not the field
            """)
            return .uncheckable(profile.insertion)
        } else if let before, before.normalisedForReadBack().isEmpty, selection.hasText {
            // A value that was empty while the user had text selected is not
            // the field the paste went into, so nothing it says afterwards
            // proves anything — decided here rather than after the 300 ms
            // `verifySettle` poll, which could only ever end the same way.
            AccessLog.insert.info("""
            paste into \(selection.bundleID, privacy: .public) \
            (\(String(describing: action), privacy: .public)) cannot be checked: its value was \
            empty while text was selected, so the value is not the field
            """)
            return .uncheckable(profile.insertion)
        } else if ax.string(AXAttribute.value, of: focused) != nil {
            let readBack = ReadBack(before: before, payload: text, target: target, action: action)
            let seen = await pasteAppears(judgedBy: readBack, in: focused)
            AccessLog.insert.info("""
            paste read-back in \(selection.bundleID, privacy: .public) \
            (\(String(describing: action), privacy: .public)): \(seen.verdict.rawValue, privacy: .public) \
            after \(seen.reads, privacy: .public) read(s); value length \
            \(before?.utf16.count ?? 0, privacy: .public) → \(seen.lastLength, privacy: .public)
            """)
            if seen.verdict.isVerified { return .verified(profile.insertion) }
            if seen.verdict == .replacedSelection {
                // The one outcome that is harm rather than doubt: ⌘⏎ ate the
                // text it was meant to sit beside. ⌘Z in the app brings it back.
                AccessLog.insert.error("""
                insert in \(selection.bundleID, privacy: .public) landed on the selection instead of \
                beside it, although the caret read back where it was put
                """)
            }
        } else if before == nil, charactersBefore == nil {
            // Both asked before the paste, not after: a value or a count that
            // was there and then went is a field that changed under the paste,
            // which is something to report, not an app with nothing to offer.
            AccessLog.insert.info("""
            paste into \(selection.bundleID, privacy: .public) \
            (\(String(describing: action), privacy: .public)) cannot be checked: the app offers \
            neither a value nor a character count
            """)
            return .uncheckable(profile.insertion)
        } else if characterCountChanged(focused, from: charactersBefore,
                                        expectedDelta: expectedDelta) == true
        {
            return .verified(profile.insertion)
        }
        AccessLog.insert.info("""
        paste into \(selection.bundleID, privacy: .public) \
        (\(String(describing: action), privacy: .public)) could not be verified; \
        the answer stays behind a Paste button
        """)
        return .unverifiable(profile.insertion)
        // 8. Never auto-retry. There is deliberately no loop around any of this.
    }

    /// Whether an answer inserted beside `selected` needs a space in front.
    ///
    /// Yes when the selection ends in a visible character and the answer starts
    /// with one. No when either side already has whitespace, and no when the
    /// answer opens with closing punctuation, which belongs against the word
    /// before it.
    ///
    /// **Straight quotes are not closing punctuation.** `"` and `'` open a
    /// quotation as often as they close one, and an answer that begins with
    /// one is almost always opening: `She wrote` + `"Sounds good."` must not
    /// land as `She wrote"Sounds good."`. The curly closers `’` and `”` are
    /// unambiguous and stay.
    static func needsSeparatingSpace(after selected: String, before answer: String) -> Bool {
        guard let last = selected.last, let first = answer.first else { return false }
        if last.isWhitespace || first.isWhitespace { return false }
        return !closingPunctuation.contains(first)
    }

    static let closingPunctuation: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]", "}", "…", "’", "”"]

    /// Collapses `range` to its end so the write that follows lands beside the
    /// selection rather than over it. Returns `nil` once the caret reads back
    /// where it was put; otherwise the refusal, with nothing but the caret move
    /// written.
    ///
    /// **Every step of this is load-bearing, and it used to be none of them.**
    /// It was one `if let` over the range with a `try?` on the set, so an app
    /// that reports no `AXSelectedTextRange` fell straight through to a paste
    /// with the selection still standing — and a ⌘V onto a standing selection
    /// *replaces* it. ⌘⏎ means "insert beside what I chose", so Insert
    /// silently ate the user's text. Then it lived on the paste path alone, and
    /// an AX set over a standing selection does the same — TextEdit's ⌘⏎.
    /// Then VS Code answered with a range that was not the selection at all,
    /// and every check passed on it.
    ///
    /// Refusing is the correct answer and not a lesser one: `Coordinator` keeps
    /// the answer on screen behind Copy (PLAN §4.7, "if it cannot be verified,
    /// the result stays in the popover").
    /// - Parameter fieldHoldsTheSelection: whether the focused field should be
    ///   holding a selection the user made — false for Compose, where there is
    ///   none, and for Insert-below from Read mode, where it is in read-only
    ///   content elsewhere.
    private func collapseToEnd(of range: NSRange?, in focused: AXHandle,
                               fieldHoldsTheSelection: Bool) async -> InsertionRefusal?
    {
        guard let range else {
            AccessLog.insert.info("insert refused: the app reports no selected-text range to collapse")
            return .caretUnavailable
        }
        // An empty range cannot describe a selection that has text in it, so
        // collapsing it proves nothing about where the paste will land. VS
        // Code's editor answers through a hidden, empty text area — value "",
        // range 0+0 — while the real selection lives in the editor: 0+0
        // collapsed to 0+0, read back as landed, and the ⌘V replaced what the
        // user had selected (owner, 2026-09-24). Compose, with nothing
        // selected, is the one case where an empty range is the truth.
        guard range.length > 0 || !fieldHoldsTheSelection else {
            AccessLog.insert.info("""
            insert refused: the app reports an empty selected-text range for a selection that has \
            text, so its range is not the selection
            """)
            return .caretUnavailable
        }
        // `NSNotFound` with a length is a range an app can report and no
        // selection can have; adding its halves would trap.
        let (end, overflowed) = range.location.addingReportingOverflow(range.length)
        guard range.location >= 0, range.length >= 0, !overflowed, end != NSNotFound else {
            AccessLog.insert.info("insert refused: the app reports a selected-text range no selection can have")
            return .caretUnavailable
        }
        let caret = NSRange(location: end, length: 0)
        do {
            try ax.setAttribute(AXAttribute.selectedTextRange, of: focused, to: .range(caret))
        } catch {
            AccessLog.insert.info("insert refused: the app rejected the caret move")
            return .caretUnavailable
        }
        // Read back until it lands or `caretSettle` runs out — see
        // `Configuration.caretSettle` for the capture that made this a loop.
        // Still a refusal if it never lands: a write onto a standing selection
        // replaces it, which is what Insert exists not to do.
        let landed = await caretLands(at: caret, in: focused)
        AccessLog.insert.info("""
        insert collapsed the selection \(range.location, privacy: .public)+\(range.length, privacy: .public) \
        to \(caret.location, privacy: .public)+0: \(landed.ok ? "landed" : "did not land", privacy: .public) \
        after \(landed.reads, privacy: .public) read(s)
        """)
        guard landed.ok else {
            // Positions only — never text (CLAUDE.md). This is the line that
            // tells "the app was slow" from "the app puts the caret one
            // character off" (APP-COMPAT Q5): the first ends in a match on a
            // later poll, the second in a steady mismatch by one.
            AccessLog.insert.info("""
            insert refused: the caret did not move where it was put — wanted \
            \(caret.location, privacy: .public)+\(caret.length, privacy: .public), last read \
            \(landed.last.map { "\($0.location)+\($0.length)" } ?? "nothing", privacy: .public) \
            after \(landed.reads, privacy: .public) read(s)
            """)
            return .caretUnavailable
        }
        return nil
    }

    /// Puts back the selection an Insert collapsed, before a refusal that
    /// promises the user's selection is as they left it. Best effort: the write
    /// that failed may be a sign the app is going away, and a restore that also
    /// fails is logged, not retried.
    private func restoreSelection(_ original: NSRange?, in focused: AXHandle) {
        guard let original else { return }
        do {
            try ax.setAttribute(AXAttribute.selectedTextRange, of: focused, to: .range(original))
        } catch {
            AccessLog.insert.error("the collapsed selection could not be put back after a refusal")
        }
    }

    /// Polls the caret until it reads back where it was put, or `caretSettle`
    /// runs out. Returns the last reading so a refusal can say what it saw.
    private func caretLands(at caret: NSRange, in focused: AXHandle)
        async -> (ok: Bool, last: NSRange?, reads: Int)
    {
        let deadline = clock.now().advanced(by: configuration.caretSettle)
        var reads = 0
        var last: NSRange?
        while true {
            last = ax.value(AXAttribute.selectedTextRange, of: focused)?.rangeValue
            reads += 1
            if let last, last.location == caret.location, last.length == 0 {
                return (true, last, reads)
            }
            guard clock.now() < deadline else { return (false, last, reads) }
            try? await clock.sleep(for: configuration.pollInterval)
        }
    }

    /// Polls the field's value until `readBack` gives a verdict that will not
    /// change, or `verifySettle` runs out — Chromium applies a paste after
    /// accepting it. See `ReadBack` for what counts as landed, and why spacing
    /// is forgiven and different words are not.
    private func pasteAppears(judgedBy readBack: ReadBack, in focused: AXHandle)
        async -> (verdict: ReadBack.Verdict, reads: Int, lastLength: Int)
    {
        let deadline = clock.now().advanced(by: configuration.verifySettle)
        var reads = 0
        while true {
            let after = ax.string(AXAttribute.value, of: focused)
            reads += 1
            let verdict = readBack.judge(after)
            let length = after?.utf16.count ?? 0
            guard verdict.mayStillChange, clock.now() < deadline else { return (verdict, reads, length) }
            try? await clock.sleep(for: configuration.pollInterval)
        }
    }

    /// Edit ▸ Paste, found by its ⌘V equivalent rather than by an English
    /// title — see `AXClient.menuItem(commandKey:in:cap:)`.
    private func pressPasteMenuItem(app: AXHandle) -> Bool {
        guard let item = ax.menuItem(commandKey: "v", in: app, cap: configuration.menuScanCap) else {
            AccessLog.insert.info("no ⌘V menu item found; the .menuPaste strategy has nothing to press")
            return false
        }
        return (try? ax.press(item)) != nil
    }

    // MARK: - Waiting

    /// ARCHITECTURE §7 step 2b. Returns false if the recorded pid is not
    /// frontmost within the cap — the user moved to a third app, or the source
    /// window closed.
    ///
    /// Bounded by a deadline **and** a poll count. Each poll is a synchronous
    /// accessibility call against the system-wide element, and no messaging
    /// timeout may be set there (`FrontmostResolver`), so the clock deadline
    /// bounds only the sleeping between polls: against a wedged app the loop's
    /// real duration is whatever the AX default allows, and the user is waiting
    /// on it with no upper bound and nothing surfacing the delay. Expiry means
    /// "unknown", which `resolvePID`'s own contract says must not be read as
    /// "unchanged" — so it refuses.
    /// Glint's own pid is never an acceptable answer to "is the source app back
    /// in front?" — see `FrontmostResolver.resolvePIDOnCurrentExecutor()`
    /// for why the routes can produce it and what it cost.
    private func waitForFrontmost(pid: pid_t) async -> Bool {
        let deadline = clock.now().advanced(by: configuration.frontmostCap)
        var polls = 0
        var seen: pid_t = -1
        var route: FrontmostResolver.Route?
        while true {
            let answer = frontmost.resolvePIDOnCurrentExecutor()
            seen = answer?.pid ?? -1
            route = answer?.route
            if let answer, answer.pid == pid {
                AccessLog.insert.debug("""
                the source app is in front again after \(polls, privacy: .public) poll(s), \
                via \(answer.route.rawValue, privacy: .public)
                """)
                return true
            }
            polls += 1
            guard polls < configuration.frontmostPollCap, clock.now() < deadline else {
                AccessLog.insert.info("""
                frontmost guard gave up after \(polls, privacy: .public) poll(s): wanted pid \
                \(pid, privacy: .public), saw \(seen, privacy: .public) via \
                \(route?.rawValue ?? "no route at all", privacy: .public)
                """)
                return false
            }
            try? await clock.sleep(for: configuration.pollInterval)
        }
    }

    /// Receipt-based restore, with the per-app fixed delay as a **floor and a
    /// fallback** — never a replacement.
    ///
    /// ARCHITECTURE §7 step 6 and PLAN §4.7 both say "restore 200 ms after the
    /// last read receipt, capped at 8 s… per-app fixed delay as the fallback
    /// for lazy readers", and THREAT-MODEL T4 repeats it as "a per-app fixed
    /// delay only as a profile fallback". Short-circuiting on the delay before
    /// receipts are looked at even once inverts that: an app that reads *later*
    /// than the fixed delay gets the restored clipboard, which is the "paste
    /// the user's previous clipboard" hazard the receipt mechanism exists to
    /// prevent, reached through the knob added to prevent it.
    ///
    /// In practice a profile with a fixed delay is written eagerly and reports
    /// no receipts at all (see `applyByPaste` step 4), so the delay is the
    /// whole answer there. The floor below keeps the rule true for any
    /// `Pasteboard` implementation that does report receipts alongside one.
    ///
    /// With no receipt at all the wait runs to the 8 s cap, which is what
    /// PLAN §4.7 asks for: restoring early is what pastes the user's previous
    /// clipboard into their document.
    ///
    /// **The floor is the load-bearing part.** M2 is the milestone that measures
    /// the matrix and adds `restoreDelay` rows for the lazy Electron readers of
    /// APP-COMPAT Q10 — so M2 is when a row gets written with a small value, or
    /// zero, as the natural first guess when tuning. That clears the user's
    /// clipboard, posts the paste and restores before the app has read, and the
    /// app then pastes the *previous* clipboard into the user's document:
    /// THREAT-MODEL T4, "e.g. a password copied from a password manager".
    /// Nothing else would catch it, because the profile is data and data is not
    /// reviewed like code.
    private func waitBeforeRestore(receipts: (any ReadReceipts)?, fixedDelay: Duration?) async {
        // Floor **and** ceiling. The floor stops a profile restoring before the
        // app has read; the ceiling stops one holding the user's clipboard
        // indefinitely, which the no-receipt branch below would otherwise do
        // for exactly as long as a mistyped row asked for. `receiptCap` is the
        // longest Glint may ever keep it, and a profile is data.
        let floored = fixedDelay.map {
            min(max($0, configuration.receiptSettle), configuration.receiptCap)
        }
        let earliest = floored.map { clock.now().advanced(by: $0) }
        guard let receipts else {
            // No promise was made, so no receipt can ever arrive: the fixed
            // delay is the answer, and the 200 ms settle is the default when
            // the implementation simply cannot count reads.
            try? await clock.sleep(for: floored ?? configuration.receiptSettle)
            return
        }
        let deadline = clock.now().advanced(by: configuration.receiptCap)
        while clock.now() < deadline {
            if let last = receipts.lastReadAt,
               clock.now() >= last.advanced(by: configuration.receiptSettle),
               earliest.map({ clock.now() >= $0 }) ?? true
            {
                return
            }
            try? await clock.sleep(for: configuration.pollInterval)
        }
        AccessLog.insert.info("no pasteboard read receipt arrived before the cap; restoring anyway")
    }

    /// The snapshot that is owed back to the user, while a paste is waiting for
    /// its read receipt.
    ///
    /// Between `writeTransient` and the restore, the user's clipboard is gone
    /// and Glint's answer is in its place — for up to `receiptCap`, eight
    /// seconds, with the panel hidden and nothing on screen to say so. Quit
    /// Glint in that window and the process dies holding it: the answer stays
    /// on the board as an orphaned promise and the user's own clipboard is
    /// simply gone. Nothing else in the app can put it back, because the
    /// snapshot only ever existed as a local in `applyByPaste`.
    private var pendingRestore: (snapshot: PasteboardSnapshot, ownedChangeCount: Int)?

    /// Puts the user's clipboard back **now**, abandoning the receipt wait.
    ///
    /// Called from `Coordinator.shutdown()`, which runs inside
    /// `applicationShouldTerminate`'s `.terminateLater` window — so there is
    /// time to do this, but only if someone asks. Restoring early risks the app
    /// pasting the restored contents (PLAN §4.7, and it is why the wait exists
    /// at all); losing the clipboard outright is worse and certain, while the
    /// early paste needs the target app to read lazily *and* the user to quit
    /// inside the same window.
    ///
    /// It is not an auto-retry: it runs once, and only because the process is
    /// going away.
    @discardableResult
    public func restorePendingNow() -> PasteboardRestore? {
        guard let pending = pendingRestore else { return nil }
        pendingRestore = nil
        let restore = pasteboard.restore(pending.snapshot, ownedChangeCount: pending.ownedChangeCount)
        AccessLog.insert.notice("""
        restoring the clipboard on shutdown: \(String(describing: restore), privacy: .public)
        """)
        return restore
    }

    /// Every restore in this file goes through here, so the debt is discharged
    /// in the same statement it is paid — otherwise a later
    /// `restorePendingNow()` would put the snapshot back a second time, over
    /// whatever the user had copied since.
    ///
    /// It does **not** guard against the reverse order, where the shutdown
    /// restore runs first and the suspended paste then resumes into its own.
    /// That looks like it needs a guard and does not: `ownedChangeCount` is
    /// already the answer. The shutdown restore writes, which bumps the change
    /// count, so the resuming paste no longer owns the board and
    /// `Pasteboard.restore` skips it as a foreign owner. A guard here was
    /// written, and then removed when no mutation could make a test notice it —
    /// the same lesson as the modifier-flag mask in `ModifierTap`: a line that
    /// reads as protection while protecting nothing is worse than no line,
    /// because the next reader trusts it.
    @discardableResult
    private func restoreNow(_ snapshot: PasteboardSnapshot, ownedChangeCount: Int) -> PasteboardRestore {
        pendingRestore = nil
        return pasteboard.restore(snapshot, ownedChangeCount: ownedChangeCount)
    }

    /// Whether two `AXSelectedTextRange` readings describe the same selection.
    ///
    /// Not equality, and not overlap either. **Both boundaries** must be within
    /// two UTF-16 units of the recorded ones. That covers a caret against a
    /// caret, where an intersection is empty by construction, and it covers a
    /// range reported a unit or two off — the hypothesis being an app that
    /// normalises its own range when its window regains key, and Electron's
    /// off-by-one `AXSelectedTextRange`. Both are **unconfirmed**:
    /// APP-COMPAT §6 marks Q5 `UNCONFIRMED` and neither has been measured on
    /// this machine.
    ///
    /// An overlap test was what this had, and any overlap is far too loose: a
    /// recorded selection of thirteen characters sits entirely inside a ⌘A of
    /// five thousand, so "the same selection" would be true while the user had
    /// selected their whole document. The content re-read of step 1 is not a
    /// backstop for that — it does not fire when the AX-only read returns
    /// `.empty`, which is the normal outcome in a web area whose marker chain
    /// answers nothing at that instant, and in any profile with
    /// `reReadBeforeApply == false`.
    static func describeSameSelection(_ recorded: NSRange, _ current: NSRange) -> Bool {
        if recorded == current { return true }
        // An app can report `NSNotFound` with a length, and adding the halves
        // of that traps. Checked here because this is the first place an
        // Apply meets the app's range — before `collapseToEnd` and `ReadBack`,
        // whose own guards the commit that added them (892db14) claimed made
        // Glint safe from it. A range no selection can have is not the same
        // selection.
        for range in [recorded, current] {
            let (_, overflowed) = range.location.addingReportingOverflow(range.length)
            if range.location < 0 || range.length < 0 || range.location == NSNotFound || overflowed {
                return false
            }
        }
        let starts = abs(recorded.location - current.location)
        let ends = abs((recorded.location + recorded.length) - (current.location + current.length))
        return starts <= 2 && ends <= 2
    }

    private static func refusal(for readRefusal: ReadRefusal) -> InsertionRefusal {
        switch readRefusal {
        case .secureInput, .secureField: .secureInput
        case .excludedApp, .ownWindow: .excludedApp
        case .notTrusted: .notTrusted
        }
    }
}

extension String {
    /// Every run of whitespace — including the non-breaking and narrow spaces a
    /// rich editor substitutes, and every kind of line break — collapsed to one
    /// ordinary space, trimmed. For read-back comparison only, never for
    /// anything written.
    func normalisedForReadBack() -> String {
        var result = ""
        var pendingSpace = false
        for scalar in unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) || scalar == "\u{00A0}" || scalar == "\u{202F}" {
                pendingSpace = !result.isEmpty
                continue
            }
            if pendingSpace { result.append(" "); pendingSpace = false }
            result.unicodeScalars.append(scalar)
        }
        return result
    }

    /// Non-overlapping occurrences. Used for read-back verification, where
    /// containment alone cannot tell a write that landed from text that was
    /// already in the field.
    func occurrences(of needle: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        var count = 0
        var index = startIndex
        while let found = range(of: needle, range: index ..< endIndex) {
            count += 1
            index = found.upperBound
        }
        return count
    }
}

