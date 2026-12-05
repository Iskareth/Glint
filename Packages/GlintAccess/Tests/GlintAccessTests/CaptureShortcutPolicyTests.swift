//  CaptureShortcutPolicyTests.swift — the optional capture shortcut is
//  registered only when enabled, safe and distinct (owner decision O1).

import AppKit
import Testing
@testable import GlintAccess

/// ⌃K: the system's key bindings delete to the end of the paragraph with it,
/// over the selection, whenever Glint misses it (DESIGN decision L13).
private let destructive = ShortcutRisk(
    fallThrough: ShortcutSlip(modifiers: [.control], effect: .edits(selector: "deleteToEndOfParagraph:")),
    slips: []
)

@Test func offByDefault() {
    #expect(CaptureShortcutPolicy.defaultEnabled == false)
    #expect(!CaptureShortcutPolicy.isActive(enabled: CaptureShortcutPolicy.defaultEnabled, risk: .none,
                                            equalsInvoke: false))
}

@Test func destructiveRefused() {
    #expect(destructive.isDestructive)
    #expect(!CaptureShortcutPolicy.isActive(enabled: true, risk: destructive, equalsInvoke: false))
    #expect(CaptureShortcutPolicy.isActive(enabled: true, risk: .none, equalsInvoke: false))
}

@Test func theInvokeShortcutIsRefused() {
    #expect(!CaptureShortcutPolicy.isActive(enabled: true, risk: .none, equalsInvoke: true))
}
