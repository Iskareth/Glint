//  OpaqueChromeTests.swift — the companion window's kit goes opaque with its
//  root (DESIGN §10, §13.7; M6b, lane B).
//
//  The companion window's root decides from `NSWorkspace`: either Increase
//  Contrast or Reduce Transparency swaps the glass for the opaque `#141414`
//  root (`CompanionWindowController`, `CompanionWindowChrome.root(for:)`).
//  The SwiftUI kit inside decided from its environment alone, under a window
//  forced to `.darkAqua` — not the high-contrast appearance — so with
//  Increase Contrast on, `colorSchemeContrast` may still read `.standard`
//  there, and the kit would draw its glass-tuned panels and glows over an
//  opaque root. `DesignContextBox` now asks the system too
//  (`DesignContext.wantsOpaqueChrome`); whether the window actually reads
//  that way on screen stays OWNER-CHECKS item 129.
//
//  **One rule for both** (the M6b review). The root's decision lived in App
//  (`CompanionWindowController.design`, NSWorkspace's two settings ORed by
//  hand) and the kit's in `AccessibilityPreferences.wantsOpaqueChrome`, and
//  the test that claimed to hold them together built both from one Bool, so
//  a root that stopped going opaque under Reduce Transparency stayed green.
//  Now both ask `AccessibilityPreferences.wantsOpaqueChrome(increaseContrast:
//  reduceTransparency:)` — the root through `CompanionWindowChrome.design`,
//  which App calls with NSWorkspace's values (held by reading App's source,
//  as `CompanionGrepTests` holds App's other rules), the kit through
//  `AccessibilityPreferences.shared`.

import Foundation
import SwiftUI
import Testing
@testable import GlintUI

/// The rule itself: either setting makes the chrome opaque, and neither
/// alone is dropped.
@Test func eitherSystemSettingMakesTheChromeOpaque() {
    for increaseContrast in [false, true] {
        for reduceTransparency in [false, true] {
            let opaque = AccessibilityPreferences.wantsOpaqueChrome(
                increaseContrast: increaseContrast, reduceTransparency: reduceTransparency
            )
            #expect(opaque == (increaseContrast || reduceTransparency),
                    "Increase Contrast \(increaseContrast), Reduce Transparency \(reduceTransparency) → \(opaque)")
        }
    }
}

/// The companion window's design context from the system's settings:
/// always dark (O1), Reduce Motion passed through, opaque by the rule.
@MainActor
@Test func theCompanionDesignIsDarkAndOpaqueByTheRule() {
    for reduceMotion in [false, true] {
        for increaseContrast in [false, true] {
            for reduceTransparency in [false, true] {
                let design = CompanionWindowChrome.design(
                    reduceMotion: reduceMotion, increaseContrast: increaseContrast,
                    reduceTransparency: reduceTransparency
                )
                #expect(design.dark, "the companion window is always dark")
                #expect(design.reduceMotion == reduceMotion)
                #expect(design.opaqueChrome == (increaseContrast || reduceTransparency),
                        "Increase Contrast \(increaseContrast), Reduce Transparency \(reduceTransparency)")
            }
        }
    }
}

@Test func eitherSourceMakesTheChromeOpaque() {
    for reduceTransparency in [false, true] {
        for increasedContrast in [false, true] {
            for system in [false, true] {
                let opaque = DesignContext.wantsOpaqueChrome(
                    reduceTransparency: reduceTransparency, increasedContrast: increasedContrast, system: system
                )
                #expect(opaque == (reduceTransparency || increasedContrast || system), """
                environment RT \(reduceTransparency), IC \(increasedContrast), system \(system) → \(opaque)
                """)
            }
        }
    }
}

/// The seam itself: for every system setting, the root — built from the
/// design context App builds (`CompanionWindowChrome.design`) — and the kit,
/// reading an environment that reports neither setting, as a forced
/// `.darkAqua` window may, and asking the system through
/// `AccessibilityPreferences` as `DesignContextBox` does, both go opaque
/// exactly when either setting is on. Each side is built from the settings,
/// never from the other's answer, so a drift on either side turns this red.
@MainActor
@Test func theCompanionKitAgreesWithItsRoot() {
    for increaseContrast in [false, true] {
        for reduceTransparency in [false, true] {
            let either = increaseContrast || reduceTransparency
            let root = CompanionWindowChrome.root(for: CompanionWindowChrome.design(
                reduceMotion: false, increaseContrast: increaseContrast, reduceTransparency: reduceTransparency
            ))
            let system = AccessibilityPreferences(
                reduceMotion: false, increaseContrast: increaseContrast, reduceTransparency: reduceTransparency
            )
            let kit = DesignContext.wantsOpaqueChrome(
                reduceTransparency: false, increasedContrast: false, system: system.wantsOpaqueChrome
            )
            #expect((root == .opaque) == either,
                    "Increase Contrast \(increaseContrast), Reduce Transparency \(reduceTransparency): root \(root)")
            #expect(kit == either,
                    "Increase Contrast \(increaseContrast), Reduce Transparency \(reduceTransparency): kit \(kit)")
        }
    }
}

/// The instance property — what `DesignContextBox` reads through
/// `AccessibilityPreferences.shared` — answers what the rule answers.
@MainActor
@Test func thePreferencesAskTheRule() {
    for increaseContrast in [false, true] {
        for reduceTransparency in [false, true] {
            let preferences = AccessibilityPreferences(
                reduceMotion: false, increaseContrast: increaseContrast, reduceTransparency: reduceTransparency
            )
            let rule = AccessibilityPreferences.wantsOpaqueChrome(
                increaseContrast: increaseContrast, reduceTransparency: reduceTransparency
            )
            #expect(preferences.wantsOpaqueChrome == rule,
                    "Increase Contrast \(increaseContrast), Reduce Transparency \(reduceTransparency)")
        }
    }
}

/// App builds the companion window's design context through the rule, with
/// NSWorkspace's own three settings — read as one bracket-balanced
/// expression across its lines, so an argument dropped or swapped is seen —
/// and hands that context to the chrome both when the window is made and
/// when a setting changes. `App/` has no test target (CLAUDE.md).
@Test func theCompanionWindowAsksTheRule() throws {
    let path = "App/Onboarding/CompanionWindowController.swift"
    let lines = codeLines(of: try String(contentsOf: repository.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 100, "\(path) was not read")
    guard let start = lines.firstIndex(where: { $0.contains("static var design: DesignContext") }) else {
        Issue.record("\(path) has no `static var design: DesignContext`")
        return
    }
    let design = functionBody("block", in: ["func block() {"] + lines[(start + 1)...]).map(\.line)
        .joined(separator: " ")
    let call = try #require(balanced(from: "CompanionWindowChrome.design(", in: design),
                            "the design context is not CompanionWindowChrome.design(…): \(design)")
    let expected = "CompanionWindowChrome.design(reduceMotion:workspace.accessibilityDisplayShouldReduceMotion,"
        + "increaseContrast:workspace.accessibilityDisplayShouldIncreaseContrast,"
        + "reduceTransparency:workspace.accessibilityDisplayShouldReduceTransparency)"
    #expect(call.replacingOccurrences(of: " ", with: "") == expected, "App's companion design context: \(call)")
    #expect(design.contains("let workspace = NSWorkspace.shared"), "the settings are not NSWorkspace's: \(design)")
    #expect(!design.contains("DesignContext("), "App builds its own DesignContext again: \(design)")
    #expect(!design.contains("||"), "App decides opaque chrome by hand again: \(design)")

    let code = lines.joined(separator: " ").replacingOccurrences(of: " ", with: "")
    #expect(code.contains("chrome.apply(to:window,design:Self.design)"), "the window is not made with the rule's context")
    #expect(code.contains("self.chrome.refresh(window:window,design:Self.design)"),
            "a settings change does not re-ask the rule")
}

/// The repository root, from this file's own path.
private let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

/// The expression that starts at `opening` in `text`, read to the bracket
/// that closes the first one it opens. Nil when it is absent or unclosed.
private func balanced(from opening: String, in text: String) -> String? {
    guard let range = text.range(of: opening) else { return nil }
    var depth = 0
    var out = ""
    for character in text[range.lowerBound...] {
        out.append(character)
        switch character {
        case "(", "[", "{": depth += 1
        case ")", "]", "}":
            depth -= 1
            if depth == 0 { return out }
        default: break
        }
    }
    return nil
}

/// `DesignContextBox` asks the system as well as its environment.
@Test func theDesignContextBoxAsksTheSystem() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let source = try String(
        contentsOf: root.appendingPathComponent("Packages/GlintUI/Sources/GlintUI/DesignSystem/Motion.swift"),
        encoding: .utf8
    )
    let lines = codeLines(of: source)
    guard let start = lines.firstIndex(where: { $0.contains("public struct DesignContextBox") }) else {
        Issue.record("DesignContextBox was not found")
        return
    }
    let body = functionBody("block", in: ["func block() {"] + lines[(start + 1)...]).map(\.line).joined(separator: " ")
        .replacingOccurrences(of: " ", with: "")
    #expect(body.contains("opaqueChrome:DesignContext.wantsOpaqueChrome("),
            "DesignContextBox decides opaque chrome without DesignContext.wantsOpaqueChrome")
    #expect(body.contains("system:AccessibilityPreferences.shared.wantsOpaqueChrome"),
            "DesignContextBox no longer asks the system whether the chrome is opaque")
    #expect(body.contains("reduceTransparency:reduceTransparency"), "the environment's Reduce Transparency is dropped")
    #expect(body.contains("increasedContrast:contrast==.increased"), "the environment's contrast is dropped")
}
