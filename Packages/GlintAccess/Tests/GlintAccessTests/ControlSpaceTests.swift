//  ControlSpaceTests.swift — what Glint says about ⌃Space in force, and the
//  exception's own bounds (owner, 2026-11-12; DESIGN decisions 253 and 254).
//  The rules' half — accepted where D38 would refuse — is in
//  `ShortcutRulesTests`.

import AppKit
import Carbon.HIToolbox
import GlintCore
import Testing
@testable import GlintAccess

private let controlSpace = ControlSpace.chord

/// ⌃Space, and nothing else, as the invoke chord.
@Test func theExemptChordIsControlSpaceAsTheInvokeChord() {
    #expect(controlSpace == ChordInput(carbonKeyCode: kVK_Space, modifiers: [.control]))
    #expect(ControlSpace.isExempt(controlSpace, as: .invoke))
    #expect(ControlSpace.isExempt(ChordInput(carbonKeyCode: kVK_Space, modifiers: [.control, .capsLock]), as: .invoke))
    #expect(!ControlSpace.isExempt(controlSpace, as: .capture))
    for modifiers: NSEvent.ModifierFlags in [[.option], [.command], [.shift, .control], [.control, .option],
                                             [.control, .command], []]
    {
        #expect(!ControlSpace.isExempt(ChordInput(carbonKeyCode: kVK_Space, modifiers: modifiers), as: .invoke),
                "\(modifiers)")
    }
    #expect(!ControlSpace.isExempt(ChordInput(carbonKeyCode: kVK_ANSI_K, modifiers: [.control]), as: .invoke))
}

/// macOS lists ⌃Space for its input sources on the owner's Macs: said, with
/// the way to System Settings, never refused — until a press of ⌃Space has
/// reached Glint, which says more than the list (macOS 27.2.1 let it
/// through, decision 280). The slip is always said.
@Test func controlSpaceShadowedByMacOSSaysSo() {
    #expect(ControlSpace.notes(invokeChord: controlSpace, shadowedBySystem: true, seenWorking: false, installedApps: [])
        == [.inputSourceShortcut, .controlSpaceSlip])
    #expect(ControlSpace.notes(invokeChord: controlSpace, shadowedBySystem: false, seenWorking: false, installedApps: [])
        == [.controlSpaceSlip])
    #expect(ControlSpace.notes(invokeChord: controlSpace, shadowedBySystem: true, seenWorking: true, installedApps: [])
        == [.controlSpaceSlip], "a ⌃Space that reached Glint is still said to be macOS's")
}

/// The editors where ⌃Space is code completion are named only when one is
/// installed, in the table's order.
@Test func codeCompletionNamesOnlyInstalledEditors() {
    #expect(ControlSpace.notes(invokeChord: controlSpace, shadowedBySystem: false, seenWorking: false,
                               installedApps: ["com.apple.dt.Xcode", "com.microsoft.VSCode"])
        == [.codeCompletion(names: ["VS Code", "Xcode"]), .controlSpaceSlip])
    #expect(ControlSpace.notes(invokeChord: controlSpace, shadowedBySystem: true, seenWorking: false,
                               installedApps: ["com.jetbrains.goland", "com.example.other"])
        == [.inputSourceShortcut, .codeCompletion(names: ["JetBrains IDEs"]), .controlSpaceSlip])
    #expect(ControlSpace.notes(invokeChord: controlSpace, shadowedBySystem: false, seenWorking: false, installedApps: ["com.example.other"])
        == [.controlSpaceSlip])
    #expect(ControlSpace.editorBundleIDs.contains("com.microsoft.VSCode"))
    #expect(ControlSpace.editorBundleIDs.contains("com.apple.dt.Xcode"))
    #expect(ControlSpace.editorBundleIDs.isSuperset(of: DoubleTapRules.jetBrainsBundleIDs))
}

/// Any other chord in force is said as before: macOS holds it too, or
/// nothing — never the input sources, the editors or the slip.
@Test func anotherChordInForceIsSaidAsBefore() {
    let editors = ControlSpace.editorBundleIDs
    let others = [
        ChordInput(carbonKeyCode: kVK_ANSI_K, modifiers: [.command, .shift]),
        ChordInput(carbonKeyCode: kVK_Space, modifiers: [.control, .option]),
        ChordInput(carbonKeyCode: kVK_Space, modifiers: [.option]),
    ]
    for chord in others {
        #expect(ControlSpace.notes(invokeChord: chord, shadowedBySystem: true, seenWorking: false, installedApps: editors)
            == [.shadowedBySystem], "\(chord)")
        #expect(ControlSpace.notes(invokeChord: chord, shadowedBySystem: true, seenWorking: true, installedApps: editors)
            .isEmpty, "\(chord) reached Glint and is still said to be macOS's")
        #expect(ControlSpace.notes(invokeChord: chord, shadowedBySystem: false, seenWorking: false, installedApps: editors).isEmpty,
                "\(chord)")
    }
    #expect(ControlSpace.notes(invokeChord: nil, shadowedBySystem: true, seenWorking: false, installedApps: editors).isEmpty)
}

/// System Settings › Keyboard, by the legacy id the Keyboard settings
/// extension declares — the form Glint's other System Settings links use.
@Test func theKeyboardSettingsLinkIsTheKeyboardPane() throws {
    #expect(ControlSpace.keyboardSettingsURL == "x-apple.systempreferences:com.apple.preference.keyboard")
    let url = try #require(URL(string: ControlSpace.keyboardSettingsURL))
    #expect(url.scheme == "x-apple.systempreferences")
}
