//  CaptureAttributionTests.swift — which app a screenshot shows (DESIGN
//  decision L3 of the M5 plan): the topmost ordinary window under the
//  rectangle's centre, as the image shows it — so never Glint, never an
//  excluded app — else the frontmost app.
//
//  One 1× primary display, 1,920 × 1,080 points: AppKit y = 1080 − Quartz y.

import CoreGraphics
import GlintCore
import Testing
@testable import GlintAccess

private let glintPID: pid_t = 4242
private let primaryMaxY: CGFloat = 1080
/// Centre at AppKit (300, 780) — Quartz (300, 300).
private let drawn = CGRect(x: 200, y: 730, width: 200, height: 100)
private let underTheCentre = CGRect(x: 100, y: 100, width: 600, height: 400) // Quartz

private func window(_ pid: pid_t, _ name: String, _ bundleID: String?, title: String? = nil,
                    layer: Int = 0, bounds: CGRect = underTheCentre, alpha: Double = 1) -> WindowInfo
{
    WindowInfo(ownerPID: pid, ownerName: name, bundleID: bundleID, title: title, layer: layer,
               bounds: bounds, alpha: alpha)
}

private let flStudio = window(500, "FL Studio", "com.image-line.flstudio", title: "Mixer")
private let textEdit = RunningApp(pid: 600, bundleID: "com.apple.TextEdit", name: "TextEdit")

private func source(_ windows: [WindowInfo], frontmost: RunningApp? = textEdit) -> CaptureSource {
    CaptureAttribution.source(of: drawn, primaryFrameMaxY: primaryMaxY, windows: windows,
                              exclusions: CaptureExclusions(), ownPID: glintPID,
                              frontmost: frontmost, unattributedName: "Desktop")
}

@Test func ownerPIDIsReturned() {
    let found = source([flStudio])
    #expect(found.ownerPID == 500)
    #expect(found.origin == ImageOrigin(appName: "FL Studio", windowTitle: "Mixer"))
}

/// The image leaves Glint and the excluded apps out, so attribution looks
/// through them to the window the image does show.
@Test func glintAndExcludedAppsAreSkipped() {
    let windows = [
        window(glintPID, "Glint", "com.iskareth.glint"),
        window(700, "Passwords", "com.apple.Passwords", title: "All Passwords"),
        window(701, "Terminal", "com.apple.Terminal", title: "zsh"),
        window(702, "1Password", "com.1password.1password"),
        flStudio,
    ]
    let found = source(windows)
    #expect(found.ownerPID == 500)
    #expect(found.origin.appName == "FL Studio")

    // A second Glint by pid alone, with no bundle id at all.
    #expect(source([window(glintPID, "Glint", nil), flStudio]).ownerPID == 500)
}

/// Topmost first, ordinary windows only, and only one under the centre.
@Test func theTopmostOrdinaryWindowUnderTheCentreWins() {
    let menu = window(800, "Menu", "com.example.menu", layer: 101)
    let invisible = window(801, "Ghost", "com.example.ghost", alpha: 0)
    let elsewhere = window(802, "Notes", "com.apple.Notes",
                           bounds: CGRect(x: 1000, y: 100, width: 300, height: 300))
    let behind = window(803, "Safari", "com.apple.Safari")
    let found = source([menu, invisible, elsewhere, flStudio, behind])
    #expect(found.ownerPID == 500)
}

/// Nothing ordinary under the centre: the frontmost app, untitled.
@Test func fallsBackToTheFrontmostApp() {
    let found = source([window(802, "Notes", "com.apple.Notes",
                               bounds: CGRect(x: 1000, y: 100, width: 300, height: 300))])
    #expect(found.ownerPID == 600)
    #expect(found.origin == ImageOrigin(appName: "TextEdit", windowTitle: nil))
}

/// A frontmost app the image leaves out is no source either.
@Test func anExcludedFrontmostAppIsNotTheSource() {
    let terminal = RunningApp(pid: 701, bundleID: "com.apple.Terminal", name: "Terminal")
    let found = source([], frontmost: terminal)
    #expect(found.ownerPID == nil)
    #expect(found.origin == ImageOrigin(appName: "Desktop", windowTitle: nil))

    let glint = RunningApp(pid: glintPID, bundleID: "com.iskareth.glint", name: "Glint")
    #expect(source([], frontmost: glint).ownerPID == nil)
    #expect(source([], frontmost: nil).ownerPID == nil)
}

/// An empty title is no title; a window with no owner name is named by its id.
@Test func emptyTitlesAndNamesFallBack() {
    let untitled = window(500, "FL Studio", "com.image-line.flstudio", title: "  ")
    #expect(source([untitled]).origin.windowTitle == nil)
    let nameless = WindowInfo(ownerPID: 510, ownerName: nil, bundleID: "com.example.tool", title: nil,
                              layer: 0, bounds: underTheCentre)
    #expect(source([nameless]).origin.appName == "com.example.tool")
}

/// The centre is converted to the window list's Quartz points: a window that
/// contains the AppKit centre without flipping, and not the Quartz one, is
/// not found.
@Test func theCentreIsFlippedToQuartz() {
    // Contains Quartz (300, 780) — the AppKit centre unflipped — and not (300, 300).
    let unflipped = window(900, "Wrong", "com.example.wrong",
                           bounds: CGRect(x: 100, y: 700, width: 600, height: 200))
    #expect(source([unflipped, flStudio]).ownerPID == 500)
}

// MARK: - The capture-first path's target

private let terminal = RunningApp(pid: 701, bundleID: "com.apple.Terminal", name: "Terminal")
private let glint = RunningApp(pid: glintPID, bundleID: "com.iskareth.glint", name: "Glint")

private func target(shown: RunningApp?, frontmost: RunningApp?,
                    exclusions: CaptureExclusions = CaptureExclusions()) -> RunningApp?
{
    CaptureAttribution.target(shown: shown, frontmost: frontmost, exclusions: exclusions, ownPID: glintPID)
}

/// The popover opens for the app the image shows; with none, for the
/// frontmost app.
@Test func theTargetIsTheShownAppElseTheFrontmost() {
    let fl = RunningApp(pid: 500, bundleID: "com.image-line.flstudio", name: "FL Studio")
    #expect(target(shown: fl, frontmost: textEdit) == fl)
    #expect(target(shown: nil, frontmost: textEdit) == textEdit)
    #expect(target(shown: nil, frontmost: nil) == nil)
}

/// Terminal frontmost and a rectangle drawn over the desktop: attribution
/// names `Desktop` with no pid, and the popover must not open for Terminal
/// instead — an excluded app is never a target, so its name never reaches
/// the context line or the provider. With nothing usable it ends quietly.
@Test func anExcludedFrontmostAppIsNeverTheTarget() {
    let shown = source([], frontmost: terminal)
    #expect(shown.ownerPID == nil)
    #expect(target(shown: nil, frontmost: terminal) == nil)
    // Mixed case, and the profile table's exclusions too.
    let passwords = RunningApp(pid: 702, bundleID: "com.apple.Passwords", name: "Passwords")
    #expect(target(shown: nil, frontmost: passwords) == nil)
    #expect(target(shown: passwords, frontmost: textEdit) == textEdit)
    let extra = CaptureExclusions(extra: ["com.apple.textedit"])
    #expect(target(shown: nil, frontmost: textEdit, exclusions: extra) == nil)
}

/// Glint is never a target, shown or frontmost — by its bundle id, which
/// the reader's list names, and by pid alone, whatever its bundle id.
@Test func glintIsNeverTheTarget() {
    #expect(target(shown: nil, frontmost: glint) == nil)
    #expect(target(shown: glint, frontmost: textEdit) == textEdit)
    let unnamed = RunningApp(pid: glintPID, bundleID: nil, name: "Glint")
    #expect(target(shown: nil, frontmost: unnamed) == nil)
    #expect(target(shown: unnamed, frontmost: textEdit) == textEdit)
}
