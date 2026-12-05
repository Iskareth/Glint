//  LibraryRenderTests.swift — Settings › Voice, Settings › Actions and
//  onboarding's Your voice fit the companion window and draw on it (M6a lane
//  L; D3, D27; §2.4 of the M6a plan).
//
//  **Fit** is a layout measure, so it covers the AppKit-backed parts too —
//  the guide field and the preview are `NSTextView`s, the name and the
//  description `NSTextField`s: every screen of the pane, and each question
//  over it, hosted in an `NSHostingController` and asked
//  `sizeThatFits(in: 504 × 10,000)`, is no wider than the content column
//  (`Tokens.Obsidian.Content.width`); the step no wider than onboarding's
//  (`Tokens.Obsidian.Onboarding.contentWidth`). The M5 views asked 680–720.
//
//  **Pixels** prove the pure-SwiftUI parts draw: each screen rendered by
//  `ImageRenderer` at the column's width, composited over the Obsidian
//  stand-in (`ObsidianMeasure`, K1's instrument), lights at least its stated
//  minimum — about half of what it measured on this Mac, rendered at 1×, the
//  density of the display it tests on — in the default and the opaque
//  contexts, and lights nothing past the column's right edge: the column is
//  framed leading in a wider canvas, so anything wider than it would draw
//  into the margin. `ImageRenderer` draws no AppKit-backed view — only a
//  yellow placeholder in its frame, which the ink count leaves out (`lit`) —
//  so the text views and text fields are judged on screen only
//  (OWNER-CHECKS item 149).
//
//  **What comes and goes** — a question over the pane or the step, the
//  step's `Using '{name}'` and its budget refusal, Settings › Actions'
//  reveal-failure line — is
//  measured against the same screen without it, since a floor the rest of
//  the screen meets cannot see it missing (`whatComesAndGoesIsDrawn`).

import AppKit
import Foundation
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - Fixtures

private func voice(_ id: String, _ name: String, summary: String = "For mail",
                   guide: String = "Short sentences.") -> Voice
{
    let data = Data(VoiceDocument.render(name: name, summary: summary, guide: guide).utf8)
    guard case let .success(parsed) = VoiceDocument.parse(data), let id = VoiceID(id) else {
        fatalError("test voice does not parse")
    }
    return parsed.makeVoice(id: id)
}

/// The guide at the cap: 8,000 scalars, the most a voice may hold.
private let guideAtTheCap = String(repeating: "Write short sentences and sign off with a first name. ", count: 160)
    .prefix(VoiceLimits.maxGuideScalars).description
private let work = voice("work", "Work", guide: guideAtTheCap)
private let casual = voice("casual", "Casual", summary: "")
private let longName = voice("long", "A voice with a name long enough to run across most of the column")

private func skillFile(_ name: String, otherEntries: Int? = 0, body: String = "Short sentences.") -> SkillFile {
    let text = VoiceDocument.render(name: name, summary: "A skill", guide: body)
    return SkillFile(path: "/Users/u/.claude/skills/\(name)/SKILL.md", bytes: Data(text.utf8), otherEntries: otherEntries)
}

private let candidates: [SkillCandidate] = [
    SkillCandidate(folderName: "mail", listedPath: "/s/mail/SKILL.md", root: .claudeSkills,
                   state: .inside(skillFile("Mail voice"))),
    SkillCandidate(folderName: "deck", listedPath: "/s/deck/SKILL.md", root: .claudeSynced,
                   state: .inside(skillFile("Decks", otherEntries: 3))),
    SkillCandidate(folderName: "elsewhere", listedPath: "/s/elsewhere/SKILL.md", root: .agentsSkills,
                   state: .outside(path: "/Volumes/Other/elsewhere/SKILL.md")),
    SkillCandidate(folderName: "huge", listedPath: "/s/huge/SKILL.md", root: .agentsSkills,
                   state: .unreadable(.tooLarge)),
]

/// The screens of Settings › Voice, each as a fresh state.
@MainActor
private func screens() -> [(name: String, state: LibraryState)] {
    func voices() -> VoicesWindowState {
        let state = VoicesWindowState()
        state.show(VoiceCatalog(voices: [work, casual, longName],
                                problems: [VoiceProblem(fileName: "My Voice.md", reason: .badFileName)],
                                folderProblem: nil),
                   enabled: [work.id])
        return state
    }
    func importer(selecting id: String? = nil, scanning: Bool = false) -> VoiceImportState {
        let importer = VoiceImportState()
        if !scanning {
            importer.show(candidates, skippedRoots: ["~/.agents/skills"])
        }
        if let id {
            importer.choose(id)
            importer.previewedID = id
        }
        importer.message = "Glint couldn't write the voice."
        return importer
    }

    var screens: [(String, LibraryState)] = []
    let list = voices()
    list.message = "The voice couldn't be moved to the Trash."
    screens.append(("the list", LibraryState(voices: list)))
    screens.append(("the empty list", LibraryState()))

    let editing = voices()
    editing.selectedID = work.id
    editing.editor = VoiceEditorModel(voice: work)
    editing.message = "Glint couldn't write the voice."
    screens.append(("the editor, its guide at the cap", LibraryState(voices: editing)))

    let over = voices()
    over.editor = VoiceEditorModel()
    over.editor?.guide = guideAtTheCap + "and one more"
    screens.append(("a new voice over the cap", LibraryState(voices: over)))

    let removing = LibraryState(voices: voices())
    removing.voices.selectedID = work.id
    removing.voices.editor = VoiceEditorModel(voice: work)
    removing.askToRemove()
    screens.append(("Remove's question over the editor", removing))

    let leaving = LibraryState(voices: voices())
    leaving.voices.selectedID = work.id
    leaving.voices.editor = VoiceEditorModel(voice: work)
    leaving.voices.editor?.name = "Work, edited"
    _ = leaving.back()
    screens.append(("unsaved changes' question over the editor", leaving))

    for (name, made) in [
        ("the importer scanning", importer(scanning: true)),
        ("the importer's skills", importer()),
        ("a skill's preview", importer(selecting: "/s/mail/SKILL.md")),
        ("an outside skill's preview", importer(selecting: "/s/elsewhere/SKILL.md")),
        ("an unreadable skill's preview", importer(selecting: "/s/huge/SKILL.md")),
    ] {
        let state = LibraryState(voices: voices())
        state.voices.importer = made
        screens.append((name, state))
    }
    let empty = LibraryState()
    empty.voices.importer = VoiceImportState()
    empty.voices.importer?.show([], skippedRoots: [])
    screens.append(("the importer with no skills", empty))
    return screens
}

@MainActor
private final class NoActions: VoicePaneActions {
    func newVoice() {}
    func select(_: VoiceID) {}
    func save(in _: LibraryPlace) {}
    func setOn(_: VoiceID, _: Bool) {}
    func move(_: VoiceID, by _: Int) {}
    func updateSelected() {}
    func remove(_: VoiceID) {}
    func reload() {}
    func openImporter() {}
    func rescan() {}
    func readOutside(_: String) {}
    func importSelected(in _: LibraryPlace) {}
    func closeImporter() {}
    func closeEditor() {}
}

private let refused = ActionsLoadReport(
    source: .file, loaded: 12,
    issues: [ActionsIssue(severity: .error, path: "$.actions[2].effect", problem: .effectNotText),
             ActionsIssue(severity: .warning, path: "$.actions[4].title", problem: .titleOverThreeWords)],
    at: Date(timeIntervalSince1970: 1_800_000_000)
)

@MainActor
private func actionsPane(revealFailure: String? = "Reveal couldn't write actions.json (open, error 13).") -> some View {
    ActionsPane(report: refused,
                runtimeIssues: [ActionsIssue(severity: .warning, path: "$.actions[1].model",
                                             problem: .modelNotOffered(.chatgpt))],
                revealFailure: revealFailure,
                onReveal: {}, onReload: {})
}

private let column = Tokens.Obsidian.Content.width
private let stepColumn = Tokens.Obsidian.Onboarding.contentWidth

// MARK: - Fit

/// The width `view` asks for when offered `width` and all the height it
/// wants — measured by AppKit's layout, so the text views count.
@MainActor
private func fittingWidth(_ view: some View, in width: CGFloat) -> CGFloat {
    NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).width
}

/// Every screen of Settings › Voice, and each question over it, fits the
/// 504 pt column; the step fits onboarding's; Settings › Actions fits too.
/// Mutation: restore the M5 window's `.frame(minWidth: 680)` on the pane.
@MainActor
@Test func theVoicePaneFitsTheContentColumn() {
    for (name, state) in screens() {
        let width = fittingWidth(VoicePane(state: state, actions: NoActions()), in: column)
        #expect(width > 0 && width <= column, "\(name) is \(width) pt wide in a \(column) pt column")
    }
    // The step holds the same panels, compact: one of each screen it can
    // show, and the question over its editor.
    let stepScreens: Set = ["the list", "a new voice over the cap", "unsaved changes' question over the editor",
                            "the importer's skills", "a skill's preview", "an outside skill's preview"]
    for (name, state) in screens() where stepScreens.contains(name) {
        let width = fittingWidth(VoiceStep(state: state, actions: NoActions(), onStart: { _ in }), in: stepColumn)
        #expect(width > 0 && width <= stepColumn, "the step with \(name) is \(width) pt wide in \(stepColumn)")
    }
    let actions = fittingWidth(actionsPane(), in: column)
    #expect(actions > 0 && actions <= column, "Settings › Actions is \(actions) pt wide")
}

// MARK: - Pixels

/// The default glass and the opaque branch; the window is always dark.
private let contexts = [
    ("default", DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)),
    ("Increase Contrast", DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)),
]

/// How much of a canvas lies past the column, to catch what overflows it.
private let margin: CGFloat = 120

/// `view` framed leading at `width` in a canvas `margin` wider, rendered at
/// 1× — the display this Mac tests on — and composited over the stand-in:
/// its lit ink — lit pixels that are grey, as every Obsidian ink is white
/// over the near-neutral glass — and every lit pixel past `width`, ink or
/// not. Lit is `ObsidianMeasure`'s: at least 0.2 brighter in relative
/// luminance than the stand-in.
///
/// The ink is counted grey because `ImageRenderer` does not draw nothing for
/// an AppKit-backed view: it draws a yellow placeholder crossed in red
/// (measured: `#FFCC00` and `#FF3B30`, filling the view's frame), which a
/// plain lit count would take for the text views' and text fields' ink.
/// The pixels are read in one pass over the raw bytes, with every constant
/// local: per-pixel calls, bounds-checked buffers and globals held the main
/// actor for seconds in a debug build, long enough to starve the suite's
/// timed main-actor tests.
@MainActor
private func lit(_ view: some View, width: CGFloat) -> (ink: Int, beyond: Int)? {
    inked(view, width: width, keepingMask: false).map { ($0.ink, $0.beyond) }
}

/// What `inked` measured: the ink, the lit pixels past the column, and —
/// when asked for — which pixels are ink, in the bitmap's row order.
private struct Inked {
    let ink: Int
    let beyond: Int
    let mask: [Bool]
}

/// `lit`, keeping which pixels are ink when `keepingMask`, to compare two
/// renders of one screen pixel by pixel (`inkOnly(in:over:)`).
@MainActor
private func inked(_ view: some View, width: CGFloat, keepingMask: Bool) -> Inked? {
    OffscreenGlass.warmUp()
    let canvas = HStack(alignment: .top, spacing: 0) {
        view.frame(width: width, alignment: .topLeading)
        Color.clear.frame(width: margin, height: 1)
    }
    let renderer = ImageRenderer(content: canvas.environment(\.colorScheme, .dark))
    renderer.scale = 1
    guard let image = renderer.cgImage,
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                  bytesPerRow: image.width * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    let stand = ObsidianMeasure.standIn
    context.setFillColor(red: stand.red, green: stand.green, blue: stand.blue, alpha: 1)
    context.fill(rect)
    context.draw(image, in: rect)
    guard let data = context.data else { return nil }
    let bytes = data.assumingMemoryBound(to: UInt8.self)
    let columns = image.width
    let pixels = image.width * image.height
    let edge = Int(width.rounded(.up))
    // Lit: at least 0.2 brighter in relative luminance than the stand-in
    // (`ObsidianMeasure`'s threshold), on WCAG's weights.
    let threshold = ObsidianMeasure.standInLuminance + 0.2
    // No pixel with every channel at or under 119 can light: all three at
    // 119 is 0.18 in relative luminance. Most of a canvas is the stand-in,
    // passed over on that test alone.
    let dim: UInt8 = 119
    // Ink is grey: white over the stand-in differs across channels by 4/255
    // at most; the placeholder's yellow by 255.
    let greyLimit = 26
    var mask = [Bool](repeating: false, count: keepingMask ? pixels : 0)
    let (ink, beyond) = mask.withUnsafeMutableBufferPointer { marks -> (Int, Int) in
        linear.withUnsafeBufferPointer { table -> (Int, Int) in
            guard let lin = table.baseAddress else { return (0, 0) }
            let mark = keepingMask ? marks.baseAddress : nil
            var ink = 0
            var beyond = 0
            var index = 0
            var pixel = 0
            while pixel < pixels {
                let red = bytes[index], green = bytes[index + 1], blue = bytes[index + 2]
                index += 4
                pixel += 1
                if red <= dim, green <= dim, blue <= dim { continue }
                let luminance = 0.2126 * lin[Int(red)] + 0.7152 * lin[Int(green)] + 0.0722 * lin[Int(blue)]
                if luminance < threshold { continue }
                if (pixel - 1) % columns >= edge { beyond += 1 }
                let high = red > green ? (red > blue ? red : blue) : (green > blue ? green : blue)
                let low = red < green ? (red < blue ? red : blue) : (green < blue ? green : blue)
                if Int(high) - Int(low) < greyLimit {
                    ink += 1
                    mark?[pixel - 1] = true
                }
            }
            return (ink, beyond)
        }
    }
    return Inked(ink: ink, beyond: beyond, mask: mask)
}

/// The ink `shown` lights where `hidden` lights none: two renders of one
/// screen at one size, the second without one thing, so this is that
/// thing's own ink — what the rest of the screen lights cannot count for
/// it. Nil when the two are not the same size.
private func inkOnly(in shown: Inked, over hidden: Inked) -> Int? {
    guard shown.mask.count == hidden.mask.count, !shown.mask.isEmpty else { return nil }
    return shown.mask.withUnsafeBufferPointer { shownMarks in
        hidden.mask.withUnsafeBufferPointer { hiddenMarks in
            var count = 0
            for index in 0 ..< shownMarks.count where shownMarks[index] && !hiddenMarks[index] {
                count += 1
            }
            return count
        }
    }
}

/// Each 8-bit sRGB channel value, linearised, as `ObsidianMeasure` reads it.
private let linear: [Double] = (0 ... 255).map { value in
    let channel = Double(value) / 255
    return channel <= 0.040_45 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
}

/// The least ink each screen lights: about half of what it measured in
/// both contexts, at 1×.
private let minimumInk: [String: Int] = [
    "the list": 3000,
    "the empty list": 1800,
    "the editor, its guide at the cap": 1800,
    "a new voice over the cap": 2100,
    "Remove's question over the editor": 3500,
    "unsaved changes' question over the editor": 3000,
    "the importer scanning": 2800,
    "the importer's skills": 4200,
    "a skill's preview": 3200,
    "an outside skill's preview": 1250,
    "an unreadable skill's preview": 850,
    "the importer with no skills": 2700,
]

/// The step's screens: its buttons with the voice in use, the compact
/// editor, the importer, and the question over the editor; and the least
/// ink each lights.
@MainActor
private func stepScreens() -> [(name: String, state: LibraryState, minimumInk: Int)] {
    let all = screens()
    func named(_ name: String) -> LibraryState {
        all.first { $0.name == name }?.state ?? LibraryState()
    }
    return [
        ("the step's buttons", named("the list"), 1900),
        ("the step's editor", named("a new voice over the cap"), 3600),
        ("the step's importer", named("the importer's skills"), 6000),
        ("the step's question over its editor", named("unsaved changes' question over the editor"), 2900),
    ]
}

/// Each screen of the pane draws light on the glass and nothing past the
/// column, in both contexts; so do the step and Settings › Actions.
@MainActor
@Test func everyLibraryScreenDrawsWithinTheColumn() {
    // The override is process-wide; this body never suspends, so no other
    // main-actor test renders while it is set.
    defer { DesignContextOverride.current = nil }
    for (contextName, context) in contexts {
        DesignContextOverride.current = context
        for (name, state) in screens() {
            let measured = lit(VoicePane(state: state, actions: NoActions()), width: column)
            #expect(measured != nil, "\(name) did not render (\(contextName))")
            guard let measured else { continue }
            let minimum = minimumInk[name] ?? .max
            #expect(measured.ink >= minimum, "\(name) (\(contextName)) lit \(measured.ink), under \(minimum)")
            #expect(measured.beyond == 0, "\(name) (\(contextName)) drew \(measured.beyond) pixels past the column")
        }
        for (name, state, minimum) in stepScreens() {
            let measured = lit(VoiceStep(state: state, actions: NoActions(), onStart: { _ in }), width: stepColumn)
            #expect(measured != nil, "\(name) did not render (\(contextName))")
            guard let measured else { continue }
            #expect(measured.ink >= minimum, "\(name) (\(contextName)) lit \(measured.ink), under \(minimum)")
            #expect(measured.beyond == 0, "\(name) (\(contextName)) drew \(measured.beyond) pixels past its column")
        }
        if let measured = lit(actionsPane(), width: column) {
            #expect(measured.ink >= 4000, "Settings › Actions (\(contextName)) lit \(measured.ink)")
            #expect(measured.beyond == 0, "Settings › Actions (\(contextName)) drew past the column")
        } else {
            Issue.record("Settings › Actions did not render (\(contextName))")
        }
    }
}

// MARK: - What comes and goes

/// One of the screens above, built afresh, so that two renders of it hold
/// two separate states.
@MainActor
private func screen(_ name: String) -> LibraryState {
    screens().first { $0.name == name }?.state ?? LibraryState()
}

/// What a screen shows only some of the time.
enum LibraryOccasional: String, CaseIterable, Sendable {
    case panesUnsavedQuestion = "the pane's unsaved-changes question"
    case panesRemoveQuestion = "the pane's Remove question"
    case stepsQuestion = "the step's unsaved-changes question"
    case stepsUsingLine = "the step's `Using '{name}'`"
    case stepsRefusal = "the step's budget refusal"
    case revealFailure = "Settings › Actions' reveal-failure line"
}

/// What a screen shows only some of the time is drawn when it shows: the
/// question over the pane — unsaved changes and `Remove` — and over the
/// step; the step's `Using '{name}'`; the step's sentence when the budget
/// would not turn on a skill it made (measured 1,597, the M9 review's
/// finding S1, where it measured 0); and Settings › Actions' line saying
/// why a Reveal wrote nothing. Each is measured against the same screen
/// without it — the question kept, no voice in use, no failure — so the
/// ink the rest of the screen lights cannot stand in for it: a question's
/// scrim dims the screen beneath, which can light more without the
/// question than with it (measured: 8,172 against 6,077 for the pane's
/// unsaved changes). A question is drawn over the screen at its size, so
/// its own ink is what it lights that the screen without it does not,
/// pixel by pixel (`inkOnly`); a line adds to the screen, so its ink is
/// what the screen gains. Each floor is about half of what it measured at
/// 1×; the default context only, as both measured alike and the kit's own
/// tests cover the opaque card. One case at a time, so the main actor is
/// free between them. Mutations: each view passes no question, or leaves
/// the line out.
@MainActor
@Test(arguments: LibraryOccasional.allCases)
func whatComesAndGoesIsDrawn(_ occasional: LibraryOccasional) {
    defer { DesignContextOverride.current = nil }
    DesignContextOverride.current = contexts[0].1
    let name = occasional.rawValue
    let pane = { (state: LibraryState) in AnyView(VoicePane(state: state, actions: NoActions())) }
    let step = { (state: LibraryState) in AnyView(VoiceStep(state: state, actions: NoActions(), onStart: { _ in })) }

    let question: (view: (LibraryState) -> AnyView, width: CGFloat, screen: String, floor: Int)
    switch occasional {
    case .panesUnsavedQuestion:
        question = (pane, column, "unsaved changes' question over the editor", 2900)
    case .panesRemoveQuestion:
        question = (pane, column, "Remove's question over the editor", 3500)
    case .stepsQuestion:
        question = (step, stepColumn, "unsaved changes' question over the editor", 2900)
    case .stepsUsingLine:
        let using = screen("the list")
        let usingNone = screen("the list")
        usingNone.voices.enabledIDs = []
        #expect(using.usingNames == ["Work"] && usingNone.usingNames.isEmpty, "the states do not differ")
        guard let shown = lit(step(using), width: stepColumn), let hidden = lit(step(usingNone), width: stepColumn)
        else {
            Issue.record("the step did not render")
            return
        }
        #expect(shown.ink - hidden.ink >= 90, "\(name) lit \(shown.ink - hidden.ink), under 90")
        return
    case .stepsRefusal:
        // A skill the step made but the budget would not turn on: the
        // sentence `made(_:in:)` [App] sets once the editor or importer has
        // closed, on the step's buttons (the M9 review, finding S1).
        let refused = screen("the list")
        refused.voices.message = Copy.Skills.paneRefused(.tooLongTogether(scalars: 31_000, limit: 30_000))
        let quiet = screen("the list")
        quiet.voices.message = nil
        #expect(refused.mode == .list && quiet.mode == .list, "the step is not on its buttons")
        guard let shown = lit(step(refused), width: stepColumn), let hidden = lit(step(quiet), width: stepColumn)
        else {
            Issue.record("the step did not render")
            return
        }
        #expect(shown.ink - hidden.ink >= 800, "\(name) lit \(shown.ink - hidden.ink), under 800")
        #expect(shown.beyond == 0, "\(name) drew \(shown.beyond) pixels past its column")
        return
    case .revealFailure:
        guard let shown = lit(actionsPane(), width: column),
              let hidden = lit(actionsPane(revealFailure: nil), width: column)
        else {
            Issue.record("Settings › Actions did not render")
            return
        }
        #expect(shown.ink - hidden.ink >= 290, "\(name) lit \(shown.ink - hidden.ink), under 290")
        return
    }

    let asking = screen(question.screen)
    let quiet = screen(question.screen)
    quiet.keep()
    #expect(asking.question != nil && quiet.question == nil, "\(name): the states do not differ")
    guard let shown = inked(question.view(asking), width: question.width, keepingMask: true),
          let hidden = inked(question.view(quiet), width: question.width, keepingMask: true)
    else {
        Issue.record("\(name) did not render")
        return
    }
    let own = inkOnly(in: shown, over: hidden)
    #expect(own != nil, "\(name): the question changed the screen's size")
    #expect((own ?? 0) >= question.floor, "\(name) lit \(own ?? 0) of its own, under \(question.floor)")
    #expect(shown.beyond == 0, "\(name) drew \(shown.beyond) pixels past its column")
}
