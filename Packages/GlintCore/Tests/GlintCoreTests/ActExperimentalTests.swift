//  ActExperimentalTests.swift — acting with ChatGPT is off until the user
//  turns it on (the owner, 2026-12-01 and 2026-12-02; the build plan's seam
//  and M1), and its keys keep the table's rules.
//
//  Each test's defaults domain is `PreferenceStoreTests`' `Suite`: a fixed
//  name per test and per checkout, GlintCore's one maker of a defaults suite
//  (`TestDefaultsGrepTests`).

import Foundation
import Testing
@testable import GlintCore

@Suite("Acting with ChatGPT is Experimental, and off until turned on")
@MainActor
struct ActExperimentalTests {
    private static let key = GlintPreferenceKey.actChatGPTExperimentalKey

    /// Only a stored Bool `true` is on. Every other value — the words a hand
    /// edit might write, a number, a collection holding `true` — is off.
    /// Mutation (M1's last): read the key with `bool(forKey:)` — the integer
    /// 1 and the strings "YES" and "true" then read as on, and this goes red.
    @Test func onlyAStoredTrueIsOn() throws {
        let suite = try Suite()
        defer { suite.remove() }
        let defaults = suite.defaults
        #expect(!ActExperimental.isOn(.chatgpt, in: defaults), "absent is off")
        let off: [(Any, String)] = [
            (false, "false"), ("YES", "the string YES"), ("true", "the string true"), ("1", "the string 1"),
            (1, "the integer 1"), (0, "the integer 0"), (NSNumber(value: 1), "an NSNumber holding 1"),
            (1.0, "the double 1.0"), (Int64(1), "a 64-bit 1"), ([true], "an array holding true"),
            (["on": true], "a dictionary holding true"), (Data([1]), "a byte 1"), (Date(), "a date"),
        ]
        for (value, what) in off {
            defaults.set(value, forKey: Self.key)
            #expect(!ActExperimental.isOn(.chatgpt, in: defaults), "\(what) read as on")
        }
        defaults.set(true, forKey: Self.key)
        #expect(ActExperimental.isOn(.chatgpt, in: defaults), "a stored true")
        defaults.set(NSNumber(value: true), forKey: Self.key)
        #expect(ActExperimental.isOn(.chatgpt, in: defaults), "an NSNumber made from true is a Bool")
        defaults.removeObject(forKey: Self.key)
        #expect(!ActExperimental.isOn(.chatgpt, in: defaults), "removed is off again")
    }

    /// The premise of the rule above: on Darwin the easy readings take a
    /// number or a word for a Bool, which is why the type is checked.
    @Test func theEasyReadingsWouldTakeANumberForOn() throws {
        let suite = try Suite()
        defer { suite.remove() }
        suite.defaults.set(1, forKey: Self.key)
        #expect(suite.defaults.bool(forKey: Self.key))
        #expect(suite.defaults.object(forKey: Self.key) as? Bool == true)
        suite.defaults.set("YES", forKey: Self.key)
        #expect(suite.defaults.bool(forKey: Self.key))
    }

    /// Turning it on and off writes a Bool, which reads back as itself.
    @Test func theSwitchWritesABool() throws {
        let suite = try Suite()
        defer { suite.remove() }
        ActExperimental.set(true, in: suite.defaults)
        #expect(ActExperimental.isOn(.chatgpt, in: suite.defaults))
        let stored = try #require(suite.defaults.object(forKey: Self.key))
        #expect(CFGetTypeID(stored as AnyObject) == CFBooleanGetTypeID())
        ActExperimental.set(false, in: suite.defaults)
        #expect(!ActExperimental.isOn(.chatgpt, in: suite.defaults))
        #expect(suite.defaults.object(forKey: Self.key) != nil, "off is written, not removed")
    }

    /// Claude has no switch: acting with Claude is on whatever ChatGPT's key
    /// holds, as it always has been.
    @Test func claudeIsAlwaysOn() throws {
        let suite = try Suite()
        defer { suite.remove() }
        #expect(ActExperimental.isOn(.claude, in: suite.defaults))
        for value: Any in [false, true, 0, "NO"] {
            suite.defaults.set(value, forKey: Self.key)
            #expect(ActExperimental.isOn(.claude, in: suite.defaults))
        }
    }

    /// The switch's key is ChatGPT's own, as its other act keys are: not a
    /// case of the table (so the table's count stands), not retired, and not
    /// sounding like content — `ActPreferenceKeysPerEngineTests`' rule, kept
    /// here rather than by editing that test.
    @Test func theSwitchsKeyIsChatGPTsOwnAndNoCase() {
        #expect(Self.key == "act.chatgpt.experimental")
        #expect(!GlintPreferenceKey.allCases.map(\.rawValue).contains(Self.key))
        #expect(!GlintPreferenceKey.retired.contains(Self.key))
        for word in ["prompt", "selection", "result", "answer", "history", "text", "image"] {
            #expect(!Self.key.lowercased().contains(word), "\(Self.key) sounds like content")
        }
        #expect(![GlintPreferenceKey.actToolRulesKey(.chatgpt), GlintPreferenceKey.actConnectionsKey(.chatgpt),
                  GlintPreferenceKey.actWebReadsUnaskedKey(.chatgpt)].contains(Self.key))
    }

    /// ChatGPT acting's version pause is a case, beside the read pause and
    /// the breaker it sits with, in their family's spelling.
    @Test func theActPauseIsACaseInItsFamily() {
        #expect(GlintPreferenceKey.codexActPause.rawValue == "engines.chatgpt.actPause")
        #expect(GlintPreferenceKey.codexActPause != .codexPause)
        #expect(GlintPreferenceKey.codexActPause.rawValue != GlintPreferenceKey.chatgptActBreaker.rawValue)
        #expect(!GlintPreferenceKey.retired.contains(GlintPreferenceKey.codexActPause.rawValue))
    }
}
