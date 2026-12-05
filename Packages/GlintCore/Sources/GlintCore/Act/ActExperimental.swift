//  ActExperimental.swift — whether acting with an engine is on (the owner's
//  decisions of 2026-12-01 and 2026-12-02; the build plan's seam and M1).
//
//  Acting with ChatGPT ships in 1.0 as Experimental: **off until the user
//  turns it on** in Settings › Connections, beside the tag "Experimental" and
//  "Less tested than acting with Claude." While it is off no ChatGPT act
//  process ever starts — its session reads this before every spawn — and a
//  ChatGPT user's act request gets one sentence saying so. Claude has no
//  switch: acting with Claude is on, as it always has been.
//
//  ONLY A STORED BOOL `true` IS ON. Anything else — absent, the string
//  "YES" or "true", the integer 1, an array holding `true` — reads as off:
//  every doubt keeps acting with ChatGPT off. The stored object's type is
//  checked, not cast, because on Darwin `NSNumber(value: 1) as? Bool` is
//  `true` and `UserDefaults.bool(forKey:)` reads 1, "YES" and "true" as on.

import CoreFoundation
import Foundation

public enum ActExperimental {
    /// Whether acting with `engine` is on, as `defaults` holds it: always for
    /// Claude; for ChatGPT only when `act.chatgpt.experimental` holds a Bool
    /// whose value is `true`.
    public static func isOn(_ engine: EngineID, in defaults: UserDefaults) -> Bool {
        switch engine {
        case .claude:
            return true
        case .chatgpt:
            // A CFBoolean, and only that: an NSNumber holding 1 is not one
            // (`PreferenceStore`'s own reading of a stored boolean).
            guard let number = defaults.object(forKey: GlintPreferenceKey.actChatGPTExperimentalKey) as? NSNumber,
                  CFGetTypeID(number) == CFBooleanGetTypeID()
            else { return false }
            return number.boolValue
        }
    }

    /// Turns acting with ChatGPT on or off: always a Bool, never anything
    /// `isOn` would have to guess at.
    public static func set(_ on: Bool, in defaults: UserDefaults) {
        defaults.set(on, forKey: GlintPreferenceKey.actChatGPTExperimentalKey)
    }
}
