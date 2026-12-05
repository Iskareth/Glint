//  AccessibilitySweepTests.swift — a source-reading sweep of every view for
//  what VoiceOver would meet unlabelled (M6b lane A, item 1).
//
//  SwiftUI publishes no accessibility tree to a test process
//  (`EngineSetupTests`' VoiceOver note), so the sweep reads the views'
//  source, as `KitFocusTests.everyUnstyledCompanionControlDrawsTheObsidianRing`
//  and `ChipDisclosureTests` do. Three rules, each with its exceptions named
//  here with a reason:
//
//    1. Every image — `Image(systemName:)`, `Image(nsImage:)`, and in the
//       views and windows the mark (`GlintMark`, `SparkGlyph`, `HeroBadge`)
//       — is hidden from VoiceOver, or sits inside an element that is
//       labelled and takes its children's place: a button or menu with a
//       label, or an element that ignores or combines its children under a
//       label of its own. Otherwise VoiceOver reads an SF Symbol by its name
//       ("chevron up chevron down") or an image as "image".
//    2. Every button whose label is only an image has a label of its own.
//    3. Each popover element DESIGN §10's table names wires the label (or
//       hint) the table gives it, from `Copy.AXLabel`.
//
//  Comments are skipped and string literals blanked before anything is
//  read, so a bracket or a word in either is neither. The sweep reads
//  `Windows/` and `DesignSystem/` but lane A never edits them: anything it
//  finds there is an exception with its reason, for the lead.
//
//  **Every view means App's too** (the M6b review). Rules 1 and 2 also read
//  every Swift file under `App/` — its SwiftUI views are the menu bar's
//  label and menu, the Inspector, the Screenshots window and the companion
//  window's sections — and under `Practice/`, Try it's helper, which today
//  is AppKit only and has none, read so that one added there is not missed.
//  App's paths keep their `App/` prefix. The first sweep read GlintUI only
//  and so missed the Inspector's row glyph, an SF Symbol VoiceOver read by
//  its name beside a headline that already says it. Rule 3 is the popover's
//  table, all of it in GlintUI.

import Foundation
import Testing
@testable import GlintUI

/// `Packages/GlintUI/Tests/GlintUITests/…` → GlintUI's sources.
private let sources = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Sources/GlintUI")

/// What the sweep reads: every view, window and design-system file.
private let scanned = ["Views", "Windows", "DesignSystem"]

/// The repository's root, where App's folders are.
private let repository = sources.deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

/// …and every Swift file of the app and of Try it's helper, by its path
/// under the repository (`App/…`, `Practice/…`).
private let scannedApp = ["App", "Practice"]

// MARK: - The reader

/// One Swift file as code: comment lines dropped (`codeLines`), and every
/// string literal's contents blanked to spaces, its quotes kept.
private struct Code {
    let path: String
    let chars: [Character]

    init(path: String, source: String) {
        self.path = path
        chars = Self.blanked(Array(codeLines(of: source).joined(separator: "\n")))
    }

    static func blanked(_ chars: [Character]) -> [Character] {
        var out: [Character] = []
        var index = 0
        var inString = false
        var multiline = false
        var escaped = false
        func tripleQuote(at position: Int) -> Bool {
            position + 2 < chars.count && chars[position] == "\"" && chars[position + 1] == "\""
                && chars[position + 2] == "\""
        }
        while index < chars.count {
            let character = chars[index]
            if !inString {
                if tripleQuote(at: index) {
                    inString = true; multiline = true
                    out += ["\"", "\"", "\""]; index += 3
                    continue
                }
                if character == "\"" { inString = true; multiline = false }
                out.append(character); index += 1
                continue
            }
            if escaped {
                escaped = false
                out.append(character == "\n" ? "\n" : " "); index += 1
                continue
            }
            if character == "\\" { escaped = true; out.append(" "); index += 1; continue }
            if multiline, tripleQuote(at: index) {
                inString = false
                out += ["\"", "\"", "\""]; index += 3
                continue
            }
            // A one-line string ends at its quote — or at the line's end, where
            // `codeLines` cut a line at a `//` inside it.
            if !multiline, character == "\"" || character == "\n" {
                inString = false
                out.append(character); index += 1
                continue
            }
            out.append(character == "\n" ? "\n" : " "); index += 1
        }
        return out
    }

    var count: Int { chars.count }

    func text(_ range: Range<Int>) -> String { String(chars[range]) }

    static func isWord(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_"
    }

    /// Where `token` starts, wherever it is not the tail of a longer word.
    func occurrences(of token: String) -> [Int] {
        let needle = Array(token)
        guard let first = needle.first, needle.count <= chars.count else { return [] }
        var found: [Int] = []
        for start in 0 ... chars.count - needle.count where chars[start] == first {
            guard start == 0 || !Self.isWord(chars[start - 1]) else { continue }
            if (1 ..< needle.count).allSatisfy({ chars[start + $0] == needle[$0] }) { found.append(start) }
        }
        return found
    }

    /// The bracket that closes the one opening at `open`.
    func closing(_ open: Int) -> Int? {
        var depth = 0
        for index in open ..< chars.count {
            switch chars[index] {
            case "(", "[", "{": depth += 1
            case ")", "]", "}":
                depth -= 1
                if depth == 0 { return index }
            default: break
            }
        }
        return nil
    }

    /// The bracket that opens the one closing at `close`.
    func opening(_ close: Int) -> Int? {
        var depth = 0
        for index in stride(from: close, through: 0, by: -1) {
            switch chars[index] {
            case ")", "]", "}": depth += 1
            case "(", "[", "{":
                depth -= 1
                if depth == 0 { return index }
            default: break
            }
        }
        return nil
    }

    /// The unclosed brackets around `position`, innermost first.
    func enclosing(_ position: Int) -> [Int] {
        var openers: [Int] = []
        var depth = 0
        for index in stride(from: position - 1, through: 0, by: -1) {
            switch chars[index] {
            case ")", "]", "}": depth += 1
            case "(", "[", "{":
                if depth == 0 { openers.append(index) } else { depth -= 1 }
            default: break
            }
        }
        return openers
    }

    private func skipSpace(_ index: Int, forward: Bool) -> Int {
        var index = index
        while index >= 0, index < chars.count, chars[index].isWhitespace { index += forward ? 1 : -1 }
        return index
    }

    /// The modifier chain after the expression that ends at `close`:
    /// `.font(…)`, `.onHover { … }`, `.accessibilityHidden(true)`, across
    /// lines, past a labelled trailing closure (`} label: { … }`), up to the
    /// first thing that is not a modifier.
    func chain(after close: Int) -> String {
        var index = close + 1
        var modifiers = ""
        while true {
            let next = skipSpace(index, forward: true)
            guard next < chars.count else { break }
            if Self.isWord(chars[next]) {
                // `label: {` — the next trailing closure of the same call.
                var end = next
                while end < chars.count, Self.isWord(chars[end]) { end += 1 }
                let colon = skipSpace(end, forward: true)
                guard colon < chars.count, chars[colon] == ":" else { break }
                let brace = skipSpace(colon + 1, forward: true)
                guard brace < chars.count, chars[brace] == "{", let shut = closing(brace) else { break }
                index = shut + 1
                continue
            }
            guard chars[next] == "." else { break }
            var end = next + 1
            while end < chars.count, Self.isWord(chars[end]) { end += 1 }
            guard end > next + 1 else { break }
            var after = end
            while after < chars.count, chars[after] == " " { after += 1 }
            if after < chars.count, chars[after] == "(", let shut = closing(after) {
                end = shut + 1
                after = end
                while after < chars.count, chars[after] == " " { after += 1 }
            }
            if after < chars.count, chars[after] == "{", let shut = closing(after) { end = shut + 1 }
            modifiers += text(next ..< end)
            index = end
        }
        return modifiers
    }

    /// The name of what owns the bracket at `open`: `Button` for
    /// `Button(action: x) {` and for its `label: {`, `HStack` for
    /// `HStack(spacing: 4) {`, `background` for `.background {`.
    func owner(of open: Int) -> String {
        var index = skipSpace(open - 1, forward: false)
        if index >= 0, chars[index] == ":" {
            // A labelled trailing closure: past the label to the call.
            index = skipSpace(index - 1, forward: false)
            while index >= 0, Self.isWord(chars[index]) { index -= 1 }
            index = skipSpace(index, forward: false)
            if index >= 0, chars[index] == "}", let start = opening(index) { index = skipSpace(start - 1, forward: false) }
        }
        if index >= 0, chars[index] == ")", let start = opening(index) { index = skipSpace(start - 1, forward: false) }
        var start = index
        while start >= 0, Self.isWord(chars[start]) { start -= 1 }
        return index > start ? text(start + 1 ..< index + 1) : ""
    }

    /// The top-level declaration `position` is in: the type a line at the
    /// left margin names (`struct NoticeRow`), or `#Preview`.
    func declaration(of position: Int) -> String {
        let lines = String(chars[0 ..< position]).components(separatedBy: "\n")
        for line in lines.reversed() {
            guard let first = line.first, !first.isWhitespace else { continue }
            if line.hasPrefix("#Preview") { return "#Preview" }
            let words = line.split(whereSeparator: { !Self.isWord($0) }).map(String.init)
            if let kind = words.firstIndex(where: { ["struct", "enum", "class", "extension"].contains($0) }),
               kind + 1 < words.count
            {
                return words[kind + 1]
            }
        }
        return "?"
    }
}

/// Every scanned file: GlintUI's by its path under the sources, App's and
/// the helper's by their path under the repository.
private func scannedCode() throws -> [Code] {
    var files: [Code] = []
    for (root, folders) in [(sources, scanned), (repository, scannedApp)] {
        for folder in folders {
            let walk = try #require(FileManager.default.enumerator(at: root.appendingPathComponent(folder),
                                                                    includingPropertiesForKeys: nil))
            for case let file as URL in walk where file.pathExtension == "swift" {
                let path = String(file.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
                files.append(Code(path: path, source: try String(contentsOf: file, encoding: .utf8)))
            }
        }
    }
    return files.sorted { $0.path < $1.path }
}

// MARK: - Rule 1: images

/// Images VoiceOver would read: everywhere the sweep looks.
private let imageCalls = ["Image(systemName:", "Image(nsImage:"]

/// The mark, drawn as a view: read in the views and the windows. Inside
/// the design system it is the inside of the components below, which hide
/// themselves (`theMarkComponentsHideThemselves`).
private let markCalls = ["GlintMark(", "SparkGlyph(", "HeroBadge("]

/// Components that hide themselves, so a call needs nothing more — unless
/// it asks for the bare, standalone mark, which `SparkGlyph` leaves in the
/// tree.
private let selfHiding = ["SparkGlyph(", "HeroBadge("]

/// An element's chain that takes the place of what it contains, for
/// VoiceOver: hidden, or one element with a label of its own. A `Group` is
/// no element: SwiftUI applies its modifiers to each child, so a label on
/// one labels every image it holds (the menu bar's `MenuBarLabel`, App).
private func coversItsChildren(_ chain: String, owner: String) -> Bool {
    if chain.contains(".accessibilityHidden(true)") { return true }
    let labelled = chain.contains(".accessibilityLabel(")
    let replacesChildren = chain.contains(".accessibilityElement()")
        || chain.contains(".accessibilityElement(children: .ignore)")
        || chain.contains(".accessibilityElement(children: .combine)")
    return labelled && (replacesChildren || ["Button", "Menu", "Toggle", "Link", "Group"].contains(owner))
}

/// Whether the image that starts at `start` is hidden or inside a labelled
/// element.
private func isCovered(_ start: Int, call: String, in code: Code) -> Bool {
    guard let paren = call.firstIndex(of: "(") else { return false }
    let open = start + call.distance(from: call.startIndex, to: paren)
    guard let close = code.closing(open) else { return false }
    let arguments = code.text(open ..< close + 1)
    let own = code.chain(after: close)
    // A path, not a view: the mark drawn into a context.
    if call == "GlintMark(", own.hasPrefix(".path(") { return true }
    if selfHiding.contains(call), !arguments.contains("standalone: true") { return true }
    if own.contains(".accessibilityHidden(true)") { return true }
    for opener in code.enclosing(start) {
        guard let shut = code.closing(opener) else { continue }
        if coversItsChildren(code.chain(after: shut), owner: code.owner(of: opener)) { return true }
    }
    return false
}

/// The images the sweep finds neither hidden nor labelled, as `path
/// Declaration` — one entry per declaration, however many images it has.
private func uncoveredImages(in files: [Code]) -> [String: [String]] {
    var found: [String: [String]] = [:]
    for code in files {
        let readsMarks = ["Views/", "Windows/", "App/", "Practice/"].contains { code.path.hasPrefix($0) }
        for call in imageCalls + (readsMarks ? markCalls : []) {
            for start in code.occurrences(of: call) where !isCovered(start, call: call, in: code) {
                let line = code.text(0 ..< start).filter { $0 == "\n" }.count + 1
                found["\(code.path) \(code.declaration(of: start))", default: []].append("\(call) at code line \(line)")
            }
        }
    }
    return found
}

/// Images left in the tree on purpose, by file and declaration.
private let imageExceptions: [String: String] = [
    // The picture is built as a `let` and labelled where it is drawn: one
    // element with the screenshot's label once sent, the labelled button
    // while unsent (DESIGN §10's thumbnail row).
    "Views/AttachmentViews.swift AttachmentThumbnail": "labelled where the `picture` is drawn",
    // The M1 gallery's menu-bar row: the demo harness shows it, the app
    // never draws it. In `DesignSystem/`, which lane A does not edit.
    "DesignSystem/SparkIcon.swift SparkIconGallery": "the demo gallery, never drawn by the app",
]

/// Every image is hidden or inside a labelled element, but the exceptions —
/// and every exception is still one. Mutation: drop `.accessibilityHidden`
/// from the capsule's mode glyph. (The notice row's glyph is a survivor
/// that is right to survive: its row combines its children under a label
/// of its own, so the glyph is never read.)
@Test func everyImageIsHiddenOrLabelled() throws {
    let files = try scannedCode()
    #expect(files.filter { !$0.path.hasPrefix("App/") && !$0.path.hasPrefix("Practice/") }.count >= 80,
            "the views were not read: \(files.count) files")
    let app = Set(files.map(\.path).filter { $0.hasPrefix("App/") || $0.hasPrefix("Practice/") })
    #expect(app.count >= 40, "App's files were not read: \(app.count)")
    for view in ["App/GlintApp.swift", "App/Inspector/InspectorView.swift", "Practice/main.swift"] {
        #expect(app.contains(view), "the sweep no longer reads \(view)")
    }
    let found = uncoveredImages(in: files)
    for (place, images) in found where imageExceptions[place] == nil {
        Issue.record("\(place) leaves an image in VoiceOver's tree, unlabelled: \(images)")
    }
    for place in imageExceptions.keys where found[place] == nil {
        Issue.record("\(place) is listed as an exception and has nothing left to excuse")
    }
}

/// The mark components hide themselves, which is what lets a call to one
/// stand bare: `SparkGlyph` unless it is asked for the standalone mark,
/// `HeroBadge` always.
@Test func theMarkComponentsHideThemselves() throws {
    let materials = typeBlock("public struct SparkGlyph", in: codeLines(of: try String(
        contentsOf: sources.appendingPathComponent("DesignSystem/Materials.swift"), encoding: .utf8
    )))
    #expect(materials.contains(".accessibilityHidden(!standalone)"), "SparkGlyph no longer hides itself")
    let badge = typeBlock("public struct HeroBadge", in: codeLines(of: try String(
        contentsOf: sources.appendingPathComponent("DesignSystem/Mark/HeroBadge.swift"), encoding: .utf8
    )))
    #expect(badge.contains(".accessibilityHidden(true)"), "HeroBadge no longer hides itself")
}

/// The reader sees what it names: a hidden glyph, one inside a labelled
/// button, one inside an element combined under a label; and an unlabelled
/// one, a combined one with no label, a string that only looks like an
/// image, and a comment. A labelled `Group` labels its images (the M6b
/// review, for App's menu-bar label); an unlabelled one does not.
@Test func theImageRuleSeesWhatItNames() {
    let source = """
    struct Seen: View {
        var body: some View {
            HStack {
                Image(systemName: "a")
                    .accessibilityHidden(true)
                Button(action: go) {
                    Image(systemName: "b")
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .onHover { isHovering = $0 }
                .accessibilityLabel(Copy.AXLabel.stop)
                HStack(spacing: 2) {
                    Image(systemName: "c")
                    Text(title)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(title)
                Button { go() } label: {
                    Image(systemName: "d")
                }
                .accessibilityLabel(title)
                Group {
                    Image(systemName: "i")
                }
                .accessibilityLabel(title)
            }
        }
    }
    struct Unseen: View {
        var body: some View {
            HStack {
                Image(systemName: "e")
                HStack { Image(systemName: "f") }
                    .accessibilityElement(children: .combine)
                Group { Image(systemName: "j") }
                Text("Image(systemName: \\"g\\")")
                // Image(systemName: "h")
            }
        }
    }
    """
    let code = Code(path: "Views/Probe.swift", source: source)
    #expect(uncoveredImages(in: [code]) == ["Views/Probe.swift Unseen": [
        "Image(systemName: at code line 33", "Image(systemName: at code line 34",
        "Image(systemName: at code line 36",
    ]])
}

// MARK: - Rule 2: buttons that are only an image

/// The buttons whose label is an image and no words, as `path
/// Declaration`, each with whether it has a label of its own.
private func iconOnlyButtons(in files: [Code]) -> [(place: String, labelled: Bool)] {
    var found: [(place: String, labelled: Bool)] = []
    let words = ["Text(", "Label(", ".text(", "label()", "LeadingText("]
    for code in files {
        for start in code.occurrences(of: "Button") {
            var after = start + "Button".count
            guard after < code.count, !Code.isWord(code.chars[after]) else { continue }
            while after < code.count, code.chars[after] == " " { after += 1 }
            guard after < code.count else { continue }
            var content = ""
            var lastClose: Int?
            if code.chars[after] == "(" {
                guard let close = code.closing(after) else { continue }
                let arguments = code.text(after + 1 ..< close).trimmingCharacters(in: .whitespacesAndNewlines)
                // A titled button — `Button(Copy.Voices.save) { … }` — says its title.
                guard arguments.isEmpty || arguments.hasPrefix("action:") else { continue }
                content = arguments
                lastClose = close
                var brace = close + 1
                while brace < code.count, code.chars[brace] == " " { brace += 1 }
                if brace < code.count, code.chars[brace] == "{", let shut = code.closing(brace) {
                    content += code.text(brace ..< shut + 1)
                    lastClose = shut
                }
            } else if code.chars[after] == "{", let shut = code.closing(after) {
                // `Button { action } label: { content }`.
                lastClose = shut
                var label = shut + 1
                while label < code.count, code.chars[label].isWhitespace { label += 1 }
                let tail = code.text(label ..< min(code.count, label + 6))
                if tail.hasPrefix("label"), let brace = code.chars[label ..< code.count].firstIndex(of: "{"),
                   let labelShut = code.closing(brace)
                {
                    content = code.text(brace ..< labelShut + 1)
                    lastClose = labelShut
                }
            } else {
                continue
            }
            let hasImage = (imageCalls + markCalls).contains { content.contains($0) }
            guard hasImage, !words.contains(where: { content.contains($0) }), let lastClose else { continue }
            found.append((place: "\(code.path) \(code.declaration(of: start))",
                          labelled: code.chain(after: lastClose).contains(".accessibilityLabel(")))
        }
    }
    return found
}

/// A button that is only an image says what it does: the capture button is
/// the one there is, and it is labelled. Mutation: drop its label.
@Test func everyButtonThatIsOnlyAnImageHasALabel() throws {
    let found = iconOnlyButtons(in: try scannedCode())
    #expect(found.contains { $0.place == "Views/Spotlight/SpotlightBar.swift BarCaptureButton" },
            "the sweep no longer sees the capture button: \(found)")
    for (place, labelled) in found where !labelled {
        Issue.record("\(place) is a button with only an image and no accessibility label")
    }
}

/// The button reader tells the shapes apart.
@Test func theButtonRuleSeesWhatItNames() {
    let source = """
    struct Probe: View {
        var body: some View {
            Button(action: go) { Image(systemName: "x") }
                .accessibilityLabel(title)
            Button(action: go) { Image(systemName: "y") }
            Button { go() } label: { Image(systemName: "z") }
            Button(action: go) { HStack { Image(systemName: "w"); Text(title) } }
            Button(Copy.Voices.save) { go() }
        }
    }
    """
    let found = iconOnlyButtons(in: [Code(path: "Views/Probe.swift", source: source)])
    #expect(found.map(\.place) == Array(repeating: "Views/Probe.swift Probe", count: 3))
    #expect(found.map(\.labelled) == [true, false, false])
}

// MARK: - Rule 3: DESIGN §10's elements, wired

/// Each popover element of DESIGN §10's table, the declaration that draws
/// it, and the line that gives it its words. Where the words are not
/// `Copy.AXLabel`'s, the table says whose they are: a chip's title, the
/// context line's own string, lane C's conversation label, the status line,
/// the error's sentence and its button's title, the notice's line — each
/// tested where it is made.
private let wiring: [(path: String, declaration: String, line: String)] = [
    ("Windows/SparkWindow.swift", "struct SparkView", ".accessibilityLabel(Copy.AXLabel.spark)"),
    ("Windows/SparkWindow.swift", "struct SparkView", ".accessibilityHint(Copy.AXLabel.sparkHint)"),
    ("Views/PromptFieldView.swift", "struct PromptFieldView", "textView.setAccessibilityLabel(Copy.AXLabel.promptField)"),
    // M10a lane P1: what was asked is the latest exchange's `YOU` line (the
    // sent-prompt row's job), the status line the conversation's, the answer
    // the conversation's live result area; the context line, its controls,
    // the chips, the old list and the footer row went with the redesign
    // (decisions 301, 305, 327).
    ("Views/Spotlight/ConversationView.swift", "struct YouLine", ".accessibilityLabel(Copy.Conversation.youLabel)"),
    ("Views/Spotlight/ConversationView.swift", "public struct ConversationStatusLine", ".accessibilityLabel(text)"),
    ("Views/Spotlight/ConversationView.swift", "public struct ConversationView", ".accessibilityLabel(Copy.AXLabel.result)"),
    ("Views/ResultTextView.swift", "struct ResultTextView", "textView.setAccessibilityLabel(Copy.AXLabel.result)"),
    ("Views/Spotlight/ConversationView.swift", "struct ConversationFooter", ".accessibilityHidden(true)"),
    ("Views/Rows.swift", "struct StatusLine", ".accessibilityLabel(text)"),
    ("Views/Rows.swift", "struct ErrorRow", ".accessibilityLabel(presentation.sentence)"),
    ("Views/Rows.swift", "struct ActionButtonRow", ".accessibilityLabel(title)"),
    ("Views/Rows.swift", "struct NoticeRow", ".accessibilityLabel(Copy.notice(kind))"),
    ("Views/Spotlight/SpotlightBar.swift", "struct BarCaptureButton", ".accessibilityLabel(Copy.AXLabel.captureButton)"),
    ("Views/Spotlight/SpotlightBar.swift", "struct SpotlightIconButton", ".accessibilityLabel(label)"),
    ("Views/Spotlight/SpotlightBar.swift", "struct MemoryIconButton",
     ".accessibilityLabel(Copy.MemoryIcon.label(count: notes.count))"),
    ("Views/Spotlight/PinCornerView.swift", "public struct PinCornerView", ".accessibilityLabel(corner.accessibilityLabel)"),
    // The thumbnail's label is `AttachmentSummary.accessibilityLabel`, which
    // is `Copy.AXLabel.screenshot` (`theThumbnailsLabelIsCopys`).
    ("Views/AttachmentViews.swift", "struct AttachmentThumbnail", ".accessibilityLabel(attachment.accessibilityLabel)"),
    ("Views/AttachmentViews.swift", "struct AttachmentThumbnail",
     ".accessibilityAction(named: Copy.AXLabel.removeScreenshot, onRemove)"),
    // M10a: with no context line the preview is the unsent screenshot's one
    // element, and it can be removed from VoiceOver (T18).
    ("Views/AttachmentViews.swift", "struct AttachmentPreviewRow", ".accessibilityLabel(attachment.accessibilityLabel)"),
    ("Views/AttachmentViews.swift", "struct AttachmentPreviewRow",
     ".accessibilityAction(named: Copy.AXLabel.removeScreenshot, onRemove)"),
    ("Views/PanelListView.swift", "struct HistorySectionView", ".accessibilityLabel(Copy.AXLabel.list(.history))"),
    ("Views/PanelListView.swift", "struct PanelRowView", ".accessibilityLabel(row.pendingConfirmation ?? row.title)"),
    ("Views/Spotlight/ConversationView.swift", "struct ConversationStop", ".accessibilityLabel(Copy.AXLabel.stop)"),
]

/// Each element DESIGN §10 names is wired with the words the table gives
/// it. Mutation: label the Stop control with a literal.
@Test func eachPopoverElementWiresItsWords() throws {
    for entry in wiring {
        let lines = codeLines(of: try String(contentsOf: sources.appendingPathComponent(entry.path), encoding: .utf8))
        let block = typeBlock(entry.declaration, in: lines)
        #expect(!block.isEmpty, "\(entry.path) has no \(entry.declaration)")
        #expect(block.contains(entry.line), "\(entry.path) \(entry.declaration) does not say \(entry.line)")
    }
}

/// The thumbnail's label is `Copy.AXLabel.screenshot`'s words.
@Test func theThumbnailsLabelIsCopys() throws {
    let lines = codeLines(of: try String(contentsOf: sources.appendingPathComponent("Model/AttachmentSummary.swift"),
                                         encoding: .utf8))
    let label = functionBody("accessibilityLabel", in: lines.map {
        $0.replacingOccurrences(of: "var accessibilityLabel:", with: "func accessibilityLabel(")
    }).map { $0.line.trimmingCharacters(in: .whitespaces) }
    #expect(label.contains("Copy.AXLabel.screenshot(width: pixelWidth, height: pixelHeight, app: appName)"), "\(label)")
}
