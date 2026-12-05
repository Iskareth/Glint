//  CompanionChromeTests.swift — the companion window's frame and glass, set
//  up on a window that is never shown (DESIGN §13, D3).
//
//  What can be checked offscreen is the structure: the flags, the appearance,
//  the size, and that the glass is AppKit's root with the hosting view inside
//  it — the arrangement that keeps every SwiftUI filter off the effect view.
//  Whether the glass actually blurs the desktop is the owner's on-screen check.

import AppKit
import SwiftUI
import Testing
@testable import GlintUI

private let glass = DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)
private let opaque = DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)

/// A window as a controller would make it, then dressed by the chrome. It is
/// never ordered front.
@MainActor
private func dressedWindow(_ design: DesignContext) -> (NSWindow, NSView) {
    let window = NSWindow(contentRect: CGRect(x: -10000, y: -10000, width: 300, height: 200),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let chrome = CompanionWindowChrome()
    chrome.apply(to: window, design: design)
    let hosting = NSHostingView(rootView: Color.clear)
    chrome.install(hosting, in: window)
    return (window, hosting)
}

@MainActor
@Test func theChromeIsAFixedDarkTitledWindow() {
    let (window, _) = dressedWindow(glass)
    #expect(window.styleMask == [.titled, .closable, .miniaturizable, .fullSizeContentView])
    #expect(!window.styleMask.contains(.resizable), "the companion window is fixed (D3)")
    #expect(window.isMovableByWindowBackground == false)
    #expect(window.titlebarAppearsTransparent)
    #expect(window.titleVisibility == .hidden)
    #expect(window.titlebarSeparatorStyle == .none)
    #expect(window.appearance?.name == .darkAqua)
    let content = window.contentRect(forFrameRect: window.frame).size
    #expect(content == Tokens.Obsidian.Window.size, "content is \(content)")
    #expect(!window.isVisible)
}

@MainActor
@Test func theRootIsTheGlassAndTheHostingViewSitsInIt() throws {
    let (window, hosting) = dressedWindow(glass)
    let root = try #require(window.contentView)
    #expect(root !== hosting, "the hosting view is the root: SwiftUI could reach the glass")
    #expect(hosting.isDescendant(of: root))
    #expect(CompanionWindowChrome.hostedView(in: window) === hosting)
    if #available(macOS 26, *) {
        #expect(root is NSGlassEffectView)
    } else {
        let effect = try #require(root as? NSVisualEffectView, "the root is \(type(of: root))")
        #expect(effect.material == .hudWindow)
        #expect(effect.blendingMode == .behindWindow)
        #expect(effect.state == .active)
        // The smoke is between the glass and the content.
        let smoke = try #require(effect.subviews.first { $0 is ObsidianSmokeView }, "no smoke over the glass")
        let smokeIndex = try #require(effect.subviews.firstIndex(of: smoke))
        let hostingIndex = try #require(effect.subviews.firstIndex(of: hosting))
        #expect(smokeIndex < hostingIndex, "the smoke is drawn over the content")
        let smokeColour = try #require(smoke.layer?.backgroundColor.flatMap { NSColor(cgColor: $0) })
        #expect(abs(smokeColour.alphaComponent - Tokens.Obsidian.Base.smoke.alpha) < 0.001)
    }
}

@MainActor
@Test func opaqueChromeGivesAnOpaqueRoot() throws {
    let (window, hosting) = dressedWindow(opaque)
    let root = try #require(window.contentView)
    #expect(!(root is NSVisualEffectView), "Increase Contrast still has glass")
    #expect(root.isOpaque)
    #expect(window.isOpaque)
    #expect(hosting.isDescendant(of: root))
    let colour = try #require(root.layer?.backgroundColor.flatMap { NSColor(cgColor: $0) }?.usingColorSpace(.sRGB))
    #expect(abs(colour.redComponent - 0x14 / 255.0) < 0.002)
    #expect(colour.alphaComponent == 1)
}

@MainActor
@Test func refreshSwapsTheRootAndKeepsTheContent() throws {
    let (window, hosting) = dressedWindow(glass)
    let chrome = CompanionWindowChrome()
    chrome.refresh(window: window, design: opaque)
    #expect(window.contentView is ObsidianOpaqueRootView)
    #expect(try hosting.isDescendant(of: #require(window.contentView)))
    let opaqueRoot = window.contentView
    // Nothing changed, nothing swapped.
    chrome.refresh(window: window, design: opaque)
    #expect(window.contentView === opaqueRoot)
    chrome.refresh(window: window, design: glass)
    #expect(!(window.contentView is ObsidianOpaqueRootView))
    #expect(CompanionWindowChrome.hostedView(in: window) === hosting)
}
