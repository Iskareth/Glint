//  DestinationTests.swift — an action's `output` may only narrow what ⏎ does
//  (the lead's default, 2026-10-07).

import Testing
@testable import GlintCore

/// Which outputs each mode allows: its default and everything narrower.
private let allowed: [Mode: Set<Destination>] = [
    .edit: [.replace, .insert, .copy, .show],
    .compose: [.insert, .copy, .show],
    .read: [.copy, .show],
    .ask: [.copy, .show],
]

@Test func eachModeHasItsDefault() {
    #expect(Destination.default(for: .edit) == .replace)
    #expect(Destination.default(for: .compose) == .insert)
    #expect(Destination.default(for: .read) == .copy)
    #expect(Destination.default(for: .ask) == .copy)
    // The same write `Mode.primaryAction` has always named.
    for mode in Mode.allCases {
        #expect(Destination.default(for: mode).primaryAction == mode.primaryAction)
    }
}

@Test(arguments: Mode.allCases, Destination.allCases)
func allowsOnlyTheDefaultOrNarrower(mode: Mode, output: Destination) {
    let expected = allowed[mode]?.contains(output) == true
    #expect(Destination.allows(output, in: mode) == expected, "\(output) in \(mode)")
}

@Test(arguments: Mode.allCases, Destination.allCases)
func resolveNeverWidens(mode: Mode, output: Destination) {
    let expected = allowed[mode]?.contains(output) == true ? output : Destination.default(for: mode)
    #expect(Destination.resolve(mode: mode, output: output) == expected, "\(output) in \(mode)")
}

@Test func noOutputIsTheModesDefault() {
    for mode in Mode.allCases {
        #expect(Destination.resolve(mode: mode, output: nil) == Destination.default(for: mode))
    }
}

@Test func showWritesNothing() {
    #expect(Destination.show.primaryAction == nil)
    #expect(Destination.replace.primaryAction == .replace)
    #expect(Destination.insert.primaryAction == .insertAtCaret)
    #expect(Destination.copy.primaryAction == .copy)
    #expect(Destination.allCases.map(\.rank) == [3, 2, 1, 0])
}
