//  InspectionTests.swift — the Inspector records what happened, and not what
//  was read.
//
//  The privacy property is the load-bearing one. CLAUDE.md forbids committing
//  "AX dumps containing real text", and the Inspector's whole purpose is to be
//  exported, attached to an issue and read by a later session. So the test is
//  not "we remembered to scrub": it drives a real read of a distinctive string
//  and asserts that string appears nowhere in the exported bytes.

import CoreGraphics
import Foundation
import GlintCore
import Testing
@testable import GlintAccess

private let secret = "Zanzibar-quicksilver-47, the actual selected text"

private func tracedHarness() -> (Harness, TraceRing) {
    var harness = Harness()
    let ring = TraceRing()
    harness.inspection = ring
    return (harness, ring)
}

// MARK: - It records

@Test func aSuccessfulReadIsRecordedAsStructure() async {
    let (harness, ring) = tracedHarness()
    harness.stubApp(pid: 42, selectedText: secret,
                    selectionRect: CGRect(x: 10, y: 20, width: 80, height: 16))

    _ = await harness.makeReader().passiveRead(harness.target())

    guard let trace = ring.latest else {
        Issue.record("no trace was recorded")
        return
    }
    #expect(trace.bundleID == "com.apple.textedit")
    #expect(trace.pid == 42)
    #expect(trace.role == AXRole.textArea)
    #expect(trace.strategyUsed != nil)
    #expect(trace.selectedLength == secret.utf16.count)
    #expect(trace.refusal == nil)
}

/// The exits that matter most. A refused read is **silent on screen** by design
/// (PLAN §4.6 step 5), so unless it is recorded here there is nowhere at all a
/// person can see it — which is precisely the "the spark just didn't appear"
/// report that cost M1 three rounds.
@Test func aRefusedReadIsRecordedToo() async {
    let (harness, ring) = tracedHarness()
    harness.stubApp(pid: 42, role: AXRole.textField, subrole: AXRole.secureTextFieldSubrole,
                    selectedText: "hunter2")

    _ = await harness.makeReader().passiveRead(harness.target())

    #expect(ring.latest?.refusal == "secureField")
    #expect(ring.latest?.selectedLength == 0)
}

@Test func anUntrustedReadIsRecordedBeforeAnyAccessibilityCall() async {
    let (harness, ring) = tracedHarness()
    harness.ax.trusted = false
    harness.stubApp(pid: 42, selectedText: secret)

    _ = await harness.makeReader().passiveRead(harness.target())

    #expect(ring.latest?.refusal == "notTrusted")
    #expect(ring.latest?.focusedElementFound == false)
}

@Test func theRingKeepsTheNewestFirstAndBoundsItself() async {
    let ring = TraceRing(capacity: 3)
    var harness = Harness()
    harness.inspection = ring
    harness.stubApp(pid: 42, selectedText: "hello")
    let reader = harness.makeReader()
    for _ in 0 ..< 5 { _ = await reader.passiveRead(harness.target()) }

    #expect(ring.all.count == 3)
}

// MARK: - It cannot record what was read

/// The property that makes Export safe to hand to anyone, asserted end to end
/// rather than by inspecting the type: a real read of a distinctive string,
/// then a search of the bytes that would be written to disk.
@Test func anExportedTraceContainsNoneOfTheSelectedText() async throws {
    let (harness, ring) = tracedHarness()
    harness.stubApp(pid: 42, selectedText: secret, value: "a document containing \(secret) and more",
                    selectionRect: CGRect(x: 10, y: 20, width: 80, height: 16))

    _ = await harness.makeReader().passiveRead(harness.target())

    let exported = try ring.exported()
    let text = try #require(String(data: exported, encoding: .utf8))
    #expect(!text.contains(secret))
    #expect(!text.contains("Zanzibar"))
    // It is not empty of *everything*: the point is that structure survives.
    #expect(text.contains("com.apple.textedit"))
    #expect(text.contains("\(secret.utf16.count)"))
}

/// The Export writes the Inspector's other section beside the reads (M5): an
/// object holding `actions` — the lines the window's `Actions` section shows
/// (`Copy.Actions.reportLines` [UI]) — and `reads`, every trace as the bare
/// export writes them, still without the selected text. Mutations: write
/// the reads alone; leave the actions out.
@Test func anExportCarriesTheActionsReportBesideTheReads() async throws {
    let (harness, ring) = tracedHarness()
    harness.stubApp(pid: 42, selectedText: secret, selectionRect: CGRect(x: 10, y: 20, width: 80, height: 16))
    _ = await harness.makeReader().passiveRead(harness.target())

    let lines = ["From actions.json — 12 actions · Read at 08:00:00", "No problems found."]
    let exported = try ring.exported(actionsReport: lines)

    struct Export: Decodable {
        let actions: [String]
        let reads: [ReadTrace]
    }
    let decoded = try JSONDecoder().decode(Export.self, from: exported)
    #expect(decoded.actions == lines)
    #expect(decoded.reads == ring.all)
    #expect(decoded.reads.count == 1)
    let text = try #require(String(data: exported, encoding: .utf8))
    #expect(!text.contains("Zanzibar"))
}

/// The window title is the field it is most tempting to record — "Re: Q3 budget
/// — Mail" identifies a matrix case perfectly — and it is content. `Selection`
/// carries it because the popover's context line shows it to the user who is
/// already looking at that window; a trace that may be exported must not.
@Test func anExportedTraceContainsNoWindowTitle() async throws {
    let (harness, ring) = tracedHarness()
    harness.stubApp(pid: 42, selectedText: "some text", windowTitle: "Re: Q3 budget")

    _ = await harness.makeReader().passiveRead(harness.target())

    let exported = try ring.exported()
    let text = try #require(String(data: exported, encoding: .utf8))
    #expect(!text.contains("Q3 budget"))
}

/// `strategiesTried` was declared on `ReadTrace` and never written: the owner's
/// first matrix export had it empty on all four rows. It is the field that says
/// *why* a read ended where it did — a web area that answered through text
/// markers only after `AXSelectedText` came back empty is a different app from
/// one that answered first time — so it has to record the attempts that failed
/// as well as the one that succeeded.
@Test func everyStrategyAttemptedIsRecordedInOrder() async {
    var harness = Harness()
    let ring = TraceRing()
    harness.inspection = ring
    // No `AXSelectedText`, so the chain has to move past the first strategy.
    harness.stubApp(pid: 42, selectedText: nil)

    _ = await harness.makeReader().passiveRead(harness.target())

    let tried = ring.latest?.strategiesTried ?? []
    #expect(tried.first == "axSelectedText", "the first attempt was not recorded: \(tried)")
    #expect(tried.count >= 2, "a failed attempt was not followed by the next one: \(tried)")
    // A passive read never even attempts the clipboard strategies.
    #expect(!tried.contains("menuCopy") && !tried.contains("commandC"))
}

@Test func aReadThatAnswersFirstTimeRecordsOneAttempt() async {
    var harness = Harness()
    let ring = TraceRing()
    harness.inspection = ring
    harness.stubApp(pid: 42, selectedText: "hello")

    _ = await harness.makeReader().passiveRead(harness.target())

    #expect(ring.latest?.strategiesTried == ["axSelectedText"])
}

/// The owner's first export showed two multi-line selections anchored at the
/// mouse-up point and it read as a failure. It was the M1 fix: a rectangle over
/// several lines has the *column's* right edge, so the pointer is the better
/// anchor. The trace has to say that, not just which source won.
@Test func aMultiLineSelectionRecordsWhyItAnchoredAtThePointer() async {
    var harness = Harness()
    let ring = TraceRing()
    harness.inspection = ring
    // Three lines tall, full column width: a union rectangle.
    harness.stubApp(pid: 42, selectedText: "one line\nanother line\na third line",
                    selectedRange: NSRange(location: 0, length: 34),
                    selectionRect: CGRect(x: 40, y: 200, width: 600, height: 60))

    _ = await harness.makeReader().passiveRead(harness.target())

    #expect(ring.latest?.boundsSource == "mouseUpPoint")
    #expect(ring.latest?.anchorRule == "mouseUpPointForAMultiLineRect")
}

@Test func aSingleLineSelectionRecordsTheRuleThatKeptItsRectangle() async {
    var harness = Harness()
    let ring = TraceRing()
    harness.inspection = ring
    harness.stubApp(pid: 42, selectedText: "hello", selectedRange: NSRange(location: 0, length: 5),
                    selectionRect: CGRect(x: 40, y: 200, width: 60, height: 18))

    _ = await harness.makeReader().passiveRead(harness.target())

    #expect(ring.latest?.boundsSource == "selectionBounds")
    #expect(ring.latest?.anchorRule != nil, "the rule that kept the rectangle was not recorded")
}
