//  LiveAppProfiles.swift — the profile table as Settings leaves it, shared by
//  the reader, the inserter and `Coordinator` [App] (M6a, D10–D12).
//
//  Before M6a the table was a constant built at launch. Now three settings
//  narrow it while Glint runs (`AppOverrides`), so every consumer holds this
//  one object and asks it for the table **once per operation**: a read or an
//  insertion takes `current` at its start and keeps that value to its end,
//  never asking again after an `await` (CLAUDE.md pattern 5) — a read that
//  resolved Chrome against one table and decided its spark against another
//  would be a guard fed two different answers.
//
//  `generation` moves on every change that changes anything, and `snapshot`
//  hands the table and its generation out under one lock, so the reader can
//  tell that what it prepared was decided against an older table
//  (`SelectionReader.prepareIfNeeded`'s reconcile).
//
//  A class with a lock rather than an actor: `AccessKit.profiles` is read
//  synchronously from `Coordinator` and from the capture path, and each
//  answer must be one coherent table.

import Foundation
import GlintCore
import os

public final class LiveAppProfiles: Sendable {
    private struct State {
        let base: AppProfiles
        var overrides: AppOverrides
        var current: AppProfiles
        var generation: UInt64
        var snapshotsTaken: UInt64
    }

    private let state: OSAllocatedUnfairLock<State>

    /// `base` is the committed table; the overrides start at `.none`.
    public init(base: AppProfiles = AppProfiles()) {
        state = OSAllocatedUnfairLock(initialState: State(
            base: base, overrides: .none, current: base.applying(.none), generation: 0, snapshotsTaken: 0
        ))
    }

    /// The table in force now: one snapshot.
    public var current: AppProfiles {
        state.withLock { state in
            state.snapshotsTaken += 1
            return state.current
        }
    }

    /// The table and the generation it belongs to, read together.
    public var snapshot: (profiles: AppProfiles, generation: UInt64) {
        state.withLock { state in
            state.snapshotsTaken += 1
            return (state.current, state.generation)
        }
    }

    /// The overrides in force, for a caller that shows them.
    public var overrides: AppOverrides { state.withLock { $0.overrides } }

    /// How many snapshots have been handed out. Test-only: it is how
    /// `LiveAppProfilesTests.aReadTakesOneSnapshot` counts what a read asked
    /// for without timing anything.
    var snapshotsTaken: UInt64 { state.withLock { $0.snapshotsTaken } }

    // MARK: - Settings

    /// The user's own exclusions — the whole set, lowercased here. Never
    /// the built-in ones, which no setting can remove.
    public func setUserExclusions(_ ids: Set<String>) {
        update { $0.userExclusions = Set(ids.map { $0.lowercased() }) }
    }

    public func setSparkPlacement(_ placement: SparkPlacement) {
        update { $0.sparkPlacement = placement }
    }

    /// The Chromium and Electron preparation (D11). Turning it off changes
    /// what the next preparation decides; `SelectionReader.profilesChanged()`
    /// is what unsets what was already prepared.
    public func setPrepareApps(_ on: Bool) {
        update { $0.prepareApps = on }
    }

    /// Applies a change and moves the generation — only when something
    /// changed, so a setting written again with the same value costs no
    /// reconcile.
    private func update(_ change: @Sendable (inout AppOverrides) -> Void) {
        state.withLock { state in
            var overrides = state.overrides
            change(&overrides)
            guard overrides != state.overrides else { return }
            state.overrides = overrides
            state.current = state.base.applying(overrides)
            state.generation &+= 1
        }
    }
}
