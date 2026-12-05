//  AppOverrides.swift — what Settings may change about the profile table, and
//  the one direction it may change it in (THREAT-MODEL T14, M6a D10–D12).
//
//  Three settings reach the profiles: the apps the user excluded (Settings ›
//  Apps), where the spark shows (Settings › General) and the browser and
//  Electron preparation (Settings › Advanced). Each is **narrow-only** — it can
//  take something away from a profile and never give anything back:
//
//  - an exclusion adds to `excluding(_:)`'s set: no spark, no read, ever;
//  - `.editOnly` turns a profile that resolves to `.readOnlyAndEditable` into
//    `.editableOnly`; a profile already `.editableOnly` or `.off` stays;
//  - `prepareApps: false` turns every preparation into `.none`, and `true`
//    leaves each profile's own — never the reverse: no setting can make an
//    app be sent `AXEnhancedUserInterface` or `AXManualAccessibility` that
//    its row does not ask for.
//
//  Nothing else in a profile moves: its reader chain, its insertion strategy,
//  its restore delay, its trusted caret, its prompt hints. `AppOverridesTests`
//  compares every default row before and after.
//
//  `LiveAppProfiles` holds the overrides in force; this file is only the rule.

import Foundation
import GlintCore

public struct AppOverrides: Sendable, Equatable {
    /// The user's own exclusions, lowercased. The built-in ones are
    /// `GuardRail.alwaysExcluded`, which no setting can touch.
    public var userExclusions: Set<String>
    public var sparkPlacement: SparkPlacement
    /// false: every profile's `prepare` becomes `.none` (D11).
    public var prepareApps: Bool

    public init(userExclusions: Set<String> = [], sparkPlacement: SparkPlacement = .readAndEdit,
                prepareApps: Bool = true)
    {
        self.userExclusions = Set(userExclusions.map { $0.lowercased() })
        self.sparkPlacement = sparkPlacement
        self.prepareApps = prepareApps
    }

    /// No exclusions, the spark in read-only text and editable fields, and
    /// the preparation on: the table exactly as committed.
    public static let none = AppOverrides()
}

public extension AppProfiles {
    /// The table with `overrides` applied — narrowed, never widened.
    ///
    /// Rows and family defaults are rewritten once here rather than at each
    /// lookup, so `profile(forBundleID:)` stays the one resolution path. A
    /// family with no default of its own resolves to `nativeDefault`; it is
    /// given that default explicitly, so the fallback is narrowed too.
    func applying(_ overrides: AppOverrides) -> AppProfiles {
        var narrowedFamilies: [AppFamily: AppProfile] = [:]
        for family in AppFamily.allCases {
            narrowedFamilies[family] = (byFamily[family] ?? AppProfiles.nativeDefault).narrowed(by: overrides)
        }
        return AppProfiles(
            byBundleID: byBundleID.mapValues { $0.narrowed(by: overrides) },
            byFamily: narrowedFamilies,
            families: families,
            userExclusions: userExclusions
        ).excluding(overrides.userExclusions)
    }
}

extension AppProfile {
    /// This row with the placement and the preparation switch applied. The
    /// exclusions are not here: they are `AppProfiles.excluding(_:)`'s.
    func narrowed(by overrides: AppOverrides) -> AppProfile {
        let spark: SparkPolicy = switch (overrides.sparkPlacement, sparkPolicy) {
        case (.editOnly, .readOnlyAndEditable): .editableOnly
        default: sparkPolicy
        }
        let preparation: AXPreparation = overrides.prepareApps ? prepare : .none
        guard spark != sparkPolicy || preparation != prepare else { return self }
        return AppProfile(
            match: match, family: family, prepare: preparation,
            readerChain: readerChain, gestureOnlySpark: gestureOnlySpark,
            sparkPolicy: spark, insertion: insertion,
            reReadBeforeApply: reReadBeforeApply, postInsertFixups: postInsertFixups,
            restoreDelay: restoreDelay, valueIsNotTheField: valueIsNotTheField,
            trustsCollapsedRange: trustsCollapsedRange,
            promptHints: promptHints, excluded: excluded
        )
    }
}
