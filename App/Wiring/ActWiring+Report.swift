//  ActWiring+Report.swift — acting's own state and "Tell Glint's maker" (lane
//  W of the owner's rule of 2026-11-26; the resilience design's §5.5, §5.8
//  without routing, AL-5).
//
//  This file runs tested values and decides nothing itself (CLAUDE.md
//  pattern 2): `EnginePauses` [Core] says whether acting with Claude may
//  start — never while its breaker holds, which only a Glint build with a
//  raised breaker generation lifts — and which stops offer a report
//  (`EnginePause.offersReport`); `MakerReport` [Core] builds the page from
//  four checked fields. The act session trips the breaker itself
//  (`ActBreakerGuard` [Engines]) and refuses to spawn while it holds; the
//  check here only keeps the popover from showing a connecting line first.
//
//  NOTHING ROUTES. The owner declined automatic routing (O14, O12): acting
//  stays with the engine it began on, and a stop's row offers the report,
//  never another engine.
//
//  EACH ENGINE ITS OWN (acting with ChatGPT, minor 9): every read and note
//  here is keyed on `actStateEngine` — Claude's, except while a ChatGPT
//  conversation begins or ends — so a ChatGPT end never notes or clears
//  Claude's pause, and a ChatGPT report names ChatGPT.
//
//  NOTHING IS SENT. The report opens GitHub's new-issue page in the user's
//  browser on a key or a click, prefilled with the engine, the CLI version,
//  the Glint build and the stop's schema word; only the user's own Submit
//  files it. Nothing of it is logged but that it opened.

import AppKit
import Foundation
import GlintCore
import GlintEngines
import GlintUI

extension ActWiring {
    /// What a stop's "Tell Glint's maker" carries, until the next act.
    struct PendingReport: Equatable {
        let engine: EngineID
        /// The stop's schema word: `breaker.resultWithoutAllow`, `cliShape`.
        let stop: String
        /// The version a trip kept; otherwise the act session's last, asked
        /// when the link is pressed.
        let cliVersion: String?
    }

    /// Acting's key for the engine whose state is read (`actStateEngine`).
    private var actKey: EnginePauseKey { EnginePauseKey(actStateEngine, .acts) }

    /// That engine's acting state, read afresh from what the engines keep.
    private func refreshedState() -> EnginePause {
        if let store = host?.registry.pauseStore { pauses.reload(from: store) }
        return pauses.state(actKey)
    }

    /// Whether acting with that engine is tripped, as the store says now.
    var actIsTripped: Bool {
        if case .tripped = refreshedState() { return true }
        return false
    }

    /// Whether an act may start (`EnginePause.mayStartTurn`). When it may
    /// not, the breaker's report is pending for the row that says so.
    func actMayStart() -> Bool {
        let state = refreshedState()
        guard !state.mayStartTurn else {
            pendingReport = nil
            return true
        }
        pendingReport = Self.report(for: state, refusal: nil, engine: actStateEngine)
        log.error("an act was refused: acting's breaker holds")
        return false
    }

    /// A conversation ended with `end`: what it leaves of acting's state — a
    /// stop because the CLI changed is noted, in memory only; anything else
    /// clears what was noted — and whether its row offers a report.
    func settle(_ end: ActConversationEnd) -> Bool {
        var refusal: ActRefusal?
        if case let .refused(refused) = end, refused.isCLIChange {
            pauses.note(.cliChanged, cliVersion: nil, for: actKey)
            refusal = refused
        } else {
            pauses.ran(actKey)
        }
        let state = refreshedState()
        guard state.offersReport(in: .acts) else {
            pendingReport = nil
            return false
        }
        pendingReport = Self.report(for: state, refusal: refusal, engine: actStateEngine)
        return true
    }

    /// The report a state's row carries, for its own engine: a trip's own
    /// version and word, or the refusal's schema word.
    private static func report(for state: EnginePause, refusal: ActRefusal?, engine: EngineID) -> PendingReport {
        if case let .tripped(trip) = state {
            return PendingReport(engine: engine, stop: state.word, cliVersion: trip.cliVersion)
        }
        return PendingReport(engine: engine, stop: refusal?.label ?? state.word, cliVersion: nil)
    }

    /// "Tell Glint's maker", pressed: the prefilled issue in the browser.
    /// Nothing is sent; the page is GitHub's, and the user decides.
    func tellMaker() {
        guard let pending = pendingReport else { return }
        let session = self.session(for: pending.engine)
        Task { @MainActor [weak self] in
            var version = pending.cliVersion
            if version == nil { version = await session?.lastCLIVersion() }
            let report = MakerReport(engine: pending.engine, cliVersion: version, glintBuild: GlintBuild.current,
                                     stop: pending.stop)
            guard let url = report.url else {
                self?.log.error("the maker report could not be made")
                return
            }
            NSWorkspace.shared.open(url)
            self?.log.notice("opened the maker report in the browser")
        }
    }
}
