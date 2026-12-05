//  MatrixParityTests.swift — the profile table against the document it claims
//  to come from.
//
//  `AppProfiles` says its rows are "seeded from docs/APP-COMPAT.md §3 and §8",
//  and APP-COMPAT §1 rule 3 says the other half out loud: "`AppProfiles` in
//  `Packages/GlintAccess` (M2) is generated from this table. If a cell here is
//  wrong, the app misbehaves for every user."
//
//  Neither was true. Seeding was by hand, there is no generator, and nothing
//  compared the two — so they drifted in both directions. The code classified
//  fourteen Chromium bundle IDs and nine Electron ones against two documented
//  apps, including Figma and Spotify, which this app has never opened. The
//  document carried Messages, Pages and Word, none of which had a profile, so
//  all three resolved to the native default that nobody had reviewed for them —
//  and Pages is one of PLAN §4.7's three named suspects for an AX set that
//  "can report success and change nothing".
//
//  **A generator is still the wrong answer**: the table is prose and the
//  profiles carry judgement it cannot express — the AX-set allow-list is
//  narrowed to the one app it was measured in, which no cell says. So the loop
//  is closed with a test instead, and the document gained the one column that
//  makes a mechanical comparison possible at all: the bundle ID.
//
//  The document is read from disk rather than copied into a fixture. A fixture
//  is a second copy, and a second copy of the source of truth goes stale
//  exactly when it matters.

import Foundation
import Testing
@testable import GlintAccess

/// One §3 row, reduced to the two cells this file compares.
private struct MatrixRow {
    let label: String
    let bundleID: String
    let kind: String
}

private func matrixRows() throws -> [MatrixRow] {
    // Up from Tests/GlintAccessTests/ to the repository root.
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let url = root.appendingPathComponent("docs/APP-COMPAT.md")
    let text = try String(contentsOf: url, encoding: .utf8)

    var rows: [MatrixRow] = []
    var inMatrix = false
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
        if line.hasPrefix("| App | Bundle ID | Kind |") {
            inMatrix = true
            continue
        }
        guard inMatrix else { continue }
        if line.hasPrefix("|---") { continue }
        guard line.hasPrefix("| ") else { break }
        let cells = line.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard cells.count > 3 else { continue }
        let bundleID = cells[2].trimmingCharacters(in: CharacterSet(charactersIn: "`"))
        rows.append(MatrixRow(label: cells[1], bundleID: bundleID.lowercased(), kind: cells[3]))
    }
    return rows
}

/// §3's `Kind` cell in the vocabulary `AppFamily` uses.
private func family(forKind kind: String) -> AppFamily? {
    switch kind.lowercased() {
    case "chromium": .chromium
    case "electron": .electron
    case "webkit": .webkit
    case "native appkit": .native
    default: nil
    }
}

@Test func theMatrixIsReadableAndCoversThePriorityApps() throws {
    let rows = try matrixRows()
    #expect(rows.count >= 14, "only \(rows.count) rows parsed — has §3's shape changed?")
    // PLAN §8's priority order. If one of these loses its row, the matrix has
    // stopped describing the thing the milestone is accepted against.
    for required in ["com.google.chrome", "com.tinyspeck.slackmacgap", "com.apple.mail",
                     "com.apple.notes", "com.apple.safari", "notion.id", "com.microsoft.vscode"]
    {
        #expect(rows.contains { $0.bundleID == required }, "§3 has no row for \(required)")
    }
}

/// Every app the document characterises must resolve to a profile whose family
/// agrees with it. A `Kind` of Electron against a profile that resolves
/// `.native` means no `AXManualAccessibility` is ever set for that app, and the
/// symptom is an empty selection with nothing in the log to explain it.
@Test func everyMatrixRowResolvesToAProfileOfItsDocumentedKind() throws {
    let profiles = AppProfiles()
    for row in try matrixRows() {
        guard let expected = family(forKind: row.kind) else {
            Issue.record("§3 row '\(row.label)' has an unrecognised Kind '\(row.kind)'")
            continue
        }
        let resolved = profiles.family(forBundleID: row.bundleID)
        #expect(resolved == expected,
                "'\(row.label)' (\(row.bundleID)) is \(row.kind) in §3 but resolves \(resolved)")
    }
}

/// The other direction: code may not classify an app the document has never
/// heard of, unless it is declared an unmeasured sibling.
///
/// This is the half that had drifted furthest. `familyTable` named Figma and
/// Spotify as Electron apps Glint would send `AXManualAccessibility` to on
/// first focus, with no row, no test surface and no measurement anywhere.
@Test func everyClassifiedBundleIDIsEitherDocumentedOrDeclaredUnmeasured() throws {
    let documented = Set(try matrixRows().map(\.bundleID))
    for (bundleID, family) in AppProfiles.familyTable {
        let known = documented.contains(bundleID)
            || AppProfiles.inheritedWithoutMeasurement.contains(bundleID)
        #expect(known, """
        \(bundleID) is classified \(family) in familyTable but has no §3 row and is not \
        declared in inheritedWithoutMeasurement — add the row, or say it is an assumption
        """)
    }
}

/// A profile that departs from its family's defaults is a **behavioural claim
/// about one app**, which is a much stronger thing to assert than a family, so
/// it must have a measurement behind it.
///
/// The two that exist are the shape of the rule: Slack strips a trailing
/// newline because one would send the message (APP-COMPAT Q11), and TextEdit is
/// the only app on the AX-set allow-list because it is the only one the set was
/// measured in. Both cite a row. A third appearing without one would be someone
/// guessing about an app's insertion behaviour, which is how a paste ends up in
/// the wrong place or a message sends itself.
///
/// Family-wide rows are deliberately exempt: `defaultRows` builds those *from*
/// `familyTable`, so they carry no more claim than the family does and
/// `everyClassifiedBundleIDIsEitherDocumentedOrDeclaredUnmeasured` already
/// covers them.
@Test func everyProfileThatDepartsFromItsFamilyHasAMatrixRow() throws {
    let documented = Set(try matrixRows().map(\.bundleID))
    let families = AppProfiles.familyDefaults

    for (bundleID, profile) in AppProfiles.defaultRows
        where !GuardRail.alwaysExcluded.contains(bundleID)
    {
        guard let base = families[profile.family] else { continue }
        let departs = profile.insertion != base.insertion
            || !profile.postInsertFixups.isEmpty
            || profile.restoreDelay != base.restoreDelay
            || profile.reReadBeforeApply != base.reReadBeforeApply
            || profile.valueIsNotTheField != base.valueIsNotTheField
            || profile.trustsCollapsedRange != base.trustsCollapsedRange
        guard departs else { continue }
        #expect(documented.contains(bundleID), """
        \(bundleID) carries app-specific behaviour \
        (insertion: \(profile.insertion), fixups: \(profile.postInsertFixups), \
        trusted caret: \(profile.trustsCollapsedRange)) \
        but has no row in APP-COMPAT §3 to justify it
        """)
    }
}

/// The trusted caret skips menu-Copy and ⌘C and reads around a caret
/// (DESIGN decision L9): a claim about how an app reports its selection, so
/// every app on its allow-list is an app the matrix documents.
@Test func everyTrustedCaretAppHasAMatrixRow() throws {
    let documented = Set(try matrixRows().map(\.bundleID))
    for id in AppProfiles.trustedCaretApps {
        #expect(documented.contains(id), "\(id) trusts its caret with no row in APP-COMPAT §3")
        #expect(!AppProfiles.inheritedWithoutMeasurement.contains(id), "\(id)")
    }
}

/// `inheritedWithoutMeasurement` must stay a list of assumptions, not a place
/// to hide a documented app.
@Test func nothingIsBothDocumentedAndDeclaredUnmeasured() throws {
    let documented = Set(try matrixRows().map(\.bundleID))
    let overlap = documented.intersection(AppProfiles.inheritedWithoutMeasurement)
    #expect(overlap.isEmpty, "\(overlap) are documented in §3 and still listed as unmeasured")
}
