//  CaptureOverlayConfigTests.swift — every overlay window is configured by one
//  function from one value, checked on a panel that is never shown.
//
//  The live half — that the overlay really owns the drag, so a Finder ⌥-drag
//  copies nothing and a drag in a text editor selects nothing — is the
//  owner's check (OWNER-CHECKS item 78).

import AppKit
import Foundation
import Testing
@testable import GlintUI

@MainActor
private func configuredPanel() -> CaptureOverlayPanel {
    let config = CaptureOverlayConfig.standard
    let panel = CaptureOverlayPanel(contentRect: CGRect(x: -10000, y: -10000, width: 200, height: 100),
                                    styleMask: [.titled], backing: .buffered, defer: true)
    config.apply(to: panel)
    return panel
}

@MainActor
@Test func theOverlayIsANonActivatingBorderlessKeyPanel() {
    let panel = configuredPanel()
    // `.borderless` is the empty set (raw value 0), so `contains(.borderless)`
    // holds for every mask: the mask is compared whole, and the standard
    // value is pinned as a literal — borderless means nothing but
    // non-activating.
    #expect(CaptureOverlayConfig.standard.styleMask.rawValue == NSWindow.StyleMask.nonactivatingPanel.rawValue)
    #expect(panel.styleMask == CaptureOverlayConfig.standard.styleMask)
    #expect(!panel.styleMask.contains(.titled))
    #expect(panel.canBecomeKey)
    #expect(!panel.canBecomeMain)
    #expect(panel.level == .screenSaver)
    #expect(panel.collectionBehavior == [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle])
    #expect(!panel.hidesOnDeactivate)
    #expect(!panel.isVisible)
}

/// Invisible, but not click-through: no scrim, and a background that is
/// still there once the window stores it.
@MainActor
@Test func theBackgroundIsInvisibleButTakesTheClicks() throws {
    let panel = configuredPanel()
    #expect(panel.isOpaque == false)
    #expect(panel.hasShadow == false)
    let alpha = panel.backgroundColor.alphaComponent
    #expect(alpha > 0 && alpha <= 0.01, "background alpha \(alpha)")
    // The window's backing store holds 8 bits a sample: rounded or
    // truncated, at least 1 of 255 is left. 0.001 left 0.
    #expect((alpha * 255).rounded(.down) >= 1, "background alpha \(alpha) is 0 in 8 bits")
    // Drawn as the window will hold it — the frame view paints the window's
    // background — the centre is not fully transparent. At 0.001 it was
    // `[0, 0, 0, 0]`.
    let frameView = try #require(panel.contentView?.superview)
    let rep = try #require(frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds))
    frameView.cacheDisplay(in: frameView.bounds, to: rep)
    let drawn = try #require(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2))
    #expect(drawn.alphaComponent > 0, "centre drawn at \(drawn), \(rep.bitsPerSample) bits a sample")
    // Asserted, but it does not discriminate: the getter reads false whether
    // or not it was set (measured, M5 plan §0). The next test holds the line.
    #expect(panel.ignoresMouseEvents == false)
}

/// `ignoresMouseEvents = false`, set explicitly, is what gives the overlay
/// every click over it, transparent pixels included (INFERRED; OWNER-CHECKS
/// item 78). Its getter reads false whether or not the line ran, so no panel
/// can show it is gone: the line is held by reading `apply(to:)`'s body,
/// comment lines skipped.
@Test func theExplicitMouseEventsSetStays() throws {
    let source = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // GlintUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // GlintUI
        .appendingPathComponent("Sources/GlintUI/Windows/CaptureOverlay.swift")
    let text = try String(contentsOf: source, encoding: .utf8)
    let lines = text.components(separatedBy: .newlines)
    let start = try #require(lines.firstIndex { $0.contains("public func apply(to panel: NSPanel)") })
    let end = try #require(lines[start...].firstIndex { $0 == "    }" })
    let body = lines[start ... end].filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    let set = body.contains { $0.trimmingCharacters(in: .whitespaces) == "panel.ignoresMouseEvents = false" }
    #expect(set, "CaptureOverlayConfig.apply(to:) no longer sets ignoresMouseEvents = false")
}

