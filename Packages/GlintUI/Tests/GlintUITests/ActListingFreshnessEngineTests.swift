//  ActListingFreshnessEngineTests.swift — a discovery's listing or refusal is
//  its own engine's (acting with ChatGPT, the wire-up; review A's minor). With
//  two engines' sessions able to list, one can land after the user switched
//  to the other: it must never mark the selected engine's older listing
//  fresh, which would let the Connect card say "isn't connected" from it, nor
//  make a fresh one stale. Claude's own rule is `ActConnectRouteTests`'
//  `aListingIsFreshOnlyAfterADiscoveryListed`, unmodified.

import GlintCore
import GlintUI
import Testing

@Suite("Acting with ChatGPT: a listing is its own engine's")
struct ActListingFreshnessEngineTests {
    /// ChatGPT's discovery lands after a switch to Claude: Claude's listing,
    /// stale since the switch, stays stale.
    @Test func anotherEnginesListingNeverMakesTheSelectedOneFresh() {
        var freshness = ActListingFreshness()
        freshness.selected(.chatgpt)
        freshness.listed(engine: .chatgpt, selected: .chatgpt)
        #expect(freshness.isFresh, "ChatGPT's own listing")
        freshness.selected(.claude)
        #expect(!freshness.isFresh, "a switch makes it stale")
        freshness.listed(engine: .chatgpt, selected: .claude)
        #expect(!freshness.isFresh, "ChatGPT's late listing marked Claude's fresh")
        freshness.selected(.claude)
        #expect(!freshness.isFresh, "and publishing again does not either")
        freshness.listed(engine: .claude, selected: .claude)
        #expect(freshness.isFresh, "Claude's own listing")
    }

    /// ChatGPT's refusal lands while Claude's listing is fresh: it stays
    /// fresh.
    @Test func anotherEnginesRefusalNeverMakesTheSelectedOneStale() {
        var freshness = ActListingFreshness()
        freshness.selected(.claude)
        freshness.listed(engine: .claude, selected: .claude)
        freshness.refused(engine: .chatgpt, selected: .claude)
        #expect(freshness.isFresh, "ChatGPT's late refusal cleared Claude's fresh listing")
        freshness.refused(engine: .claude, selected: .claude)
        #expect(!freshness.isFresh, "Claude's own refusal")
    }

    /// The selected engine's own listing and refusal do what they always did.
    @Test func theSelectedEnginesOwnAreAsBefore() {
        for engine in EngineID.allCases {
            var freshness = ActListingFreshness()
            var before = ActListingFreshness()
            freshness.selected(engine)
            before.selected(engine)
            freshness.listed(engine: engine, selected: engine)
            before.listed(engine: engine)
            #expect(freshness == before)
            freshness.refused(engine: engine, selected: engine)
            before.refused()
            #expect(freshness == before)
        }
    }
}
