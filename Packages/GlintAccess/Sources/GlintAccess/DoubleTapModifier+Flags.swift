//  DoubleTapModifier+Flags.swift — the `NSEvent` flag each double-tap choice
//  watches (PLAN §10, D16).
//
//  Here rather than beside the type: `DoubleTapModifier` lives in GlintCore,
//  which imports no AppKit, and this is the one place the choice meets the
//  event stream (`ModifierTapDetector.Configuration.modifier`).

import AppKit
import GlintCore

public extension DoubleTapModifier {
    var flags: NSEvent.ModifierFlags {
        switch self {
        case .control: .control
        case .option: .option
        case .command: .command
        case .shift: .shift
        }
    }
}
