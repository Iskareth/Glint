//  NoSurroundingsTests.swift — D1 (M10a, owner 2026-11-18; THREAT-MODEL
//  T12): Glint reads no document text beyond the selection.
//
//  M5 to M9 read up to 2,000 characters either side of a selection, or of a
//  caret in TextEdit and Notes, by range (`SelectionReader.surroundings`,
//  `kAXStringForRangeParameterizedAttribute`). The owner chose to stop
//  reading them: what travels with a question is the selection, the app's
//  name and the window title. These hold that the reader asks no app for a
//  string by range — at a selection in Edit, at a trusted caret in Compose,
//  or anywhere in its source — and never for the field's whole value.
//
//  What stays: the trusted caret (`AppProfiles.trustsCollapsedRange`) still
//  keeps an explicit read off menu-Copy and ⌘C at a caret with nothing
//  selected (`SelectionReader.read`); its tests are in `SelectionReaderTests`.

import Foundation
import GlintCore
import Testing
@testable import GlintAccess

private let document = "Dear Sam, The quick brown fox jumps over the lazy dog. Best, Alex"

/// A reader over TextEdit's focused text area holding `document`, with
/// `range` selected.
private func fixture(selecting range: NSRange) -> (Harness, SelectionTarget, FakeElement) {
    var harness = Harness()
    harness.clock = FakeClock()
    let selected = (document as NSString).substring(with: range)
    let stub = harness.stubApp(pid: 42, selectedText: selected, selectedRange: range)
    stub.focused.document(document)
    let target = harness.target(bundleID: "com.apple.textedit", appName: "TextEdit", trigger: .explicit)
    return (harness, target, stub.focused)
}

/// Mutation: the M5 call put back in `explicitRead` (or `read`).
@Test func aReadAtASelectionAsksForNoTextAroundIt() async {
    let range = (document as NSString).range(of: "brown fox")
    let (harness, target, focused) = fixture(selecting: range)
    let read = await harness.makeReader().explicitRead(target)
    #expect(read.selection.text == "brown fox", "the read must reach the text for this to mean anything")
    #expect(focused.stringRangesAsked.isEmpty, "a string by range was asked for: \(focused.stringRangesAsked)")
    #expect(!harness.ax.attributeReads.contains(axStringForRange))
    #expect(!harness.ax.attributeReads.contains(AXAttribute.value), "the field's whole value was read")
}

/// A caret in an app whose caret Glint trusts — where Compose used to read
/// the text around it — reads nothing around it either.
@Test func aReadAtATrustedCaretAsksForNoTextAroundIt() async {
    let (harness, target, focused) = fixture(selecting: NSRange(location: 10, length: 0))
    _ = await harness.makeReader().explicitRead(target)
    #expect(focused.stringRangesAsked.isEmpty, "a string by range was asked for: \(focused.stringRangesAsked)")
    #expect(!harness.ax.attributeReads.contains(axStringForRange))
    #expect(!harness.ax.attributeReads.contains(AXAttribute.value), "the field's whole value was read")
}

/// The source, as written: no GlintAccess file names the range attribute or
/// declares a surroundings read, so no caller in App can reach one.
/// Mutation: `SelectionReader+Surroundings.swift` restored.
@Test func noReaderSourceReadsTextByRange() throws {
    let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/GlintAccess")
    let files = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "swift" }
    #expect(files.count > 20, "the sources were not found at \(sources.path)")
    for file in files {
        let code = try String(contentsOf: file, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        for banned in ["kAXStringForRangeParameterizedAttribute", "stringForRange", "func surroundings(",
                       "SurroundingText"]
        {
            #expect(!code.contains(banned), "\(file.lastPathComponent) names \(banned)")
        }
    }
}
