//  AccessibilityLabelTests.swift — every VoiceOver string the popover says is
//  pinned, verbatim, and is DESIGN §10's (M6b lane A, item 2).
//
//  SwiftUI publishes no accessibility tree to a test process
//  (`EngineSetupTests`' VoiceOver note), so a label cannot be read off a
//  rendered view here: it is tested as the value `Copy` holds, and the views
//  that use it are held by reading their source (`AccessibilitySweepTests`).
//  Each string is checked twice — against its literal, so a change to the
//  code is a change to this file, and against the row of DESIGN §10's table
//  it belongs in, so the code and the document cannot drift apart. Until M6b
//  most of them were in neither test: `Copy.AXLabel.spark` could have read
//  anything and every test stayed green.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// DESIGN.md §10's label table, by its first cell: each row's cells after
/// the element, `Role | Label | Value / hint`.
private func designAccessibilityTable() throws -> [String: [String]] {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let design = try String(contentsOf: root.appendingPathComponent("docs/DESIGN.md"), encoding: .utf8)
    let start = try #require(design.range(of: "## 10. Accessibility"))
    let end = try #require(design.range(of: "**Keyboard.**", range: start.upperBound ..< design.endIndex))
    var rows: [String: [String]] = [:]
    for line in design[start.upperBound ..< end.lowerBound].components(separatedBy: .newlines)
        where line.hasPrefix("| ") && !line.hasPrefix("| Element") && !line.hasPrefix("|---")
    {
        let cells = line.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        // `| a | b | c | d |` splits into "", a, b, c, d, "".
        guard cells.count >= 6 else { continue }
        rows[cells[1]] = Array(cells[2 ... 4])
    }
    return rows
}

/// The columns of the table after the element.
private enum Column: Int {
    case role = 0, label = 1, valueOrHint = 2
}

/// The row whose element cell is `element` — or, when none is, the one row
/// whose cell starts with it, so a row can be named without its trailing
/// `(M5)`. Nil when two rows start with it: `Spark` is a prefix of `Spark
/// glyph in the capsule`, and a dictionary's order would pick either.
private func row(_ element: String, in table: [String: [String]]) -> [String]? {
    if let exact = table[element] { return exact }
    let matches = table.filter { $0.key.hasPrefix(element) }
    return matches.count == 1 ? matches.first?.value : nil
}

/// DESIGN §10 says `value`, in backticks, in that column of that row.
private func expectDesign(_ table: [String: [String]], _ element: String, _ column: Column, says value: String,
                          sourceLocation: SourceLocation = #_sourceLocation)
{
    guard let cells = row(element, in: table) else {
        Issue.record("DESIGN §10 has no row for \(element)", sourceLocation: sourceLocation)
        return
    }
    #expect(cells[column.rawValue].contains("`\(value)`"),
            "DESIGN §10's \(element) row does not say `\(value)` in its \(column) column: \(cells[column.rawValue])",
            sourceLocation: sourceLocation)
}

/// The literals. Mutation: change any one of them in `Copy.swift`.
@Test func everyPopoverVoiceOverStringIsPinned() {
    #expect(Copy.AXLabel.spark == "Ask Glint about the selected text")
    #expect(Copy.AXLabel.sparkHint == "Opens the Glint prompt")
    #expect(Copy.AXLabel.promptField == "Prompt")
    #expect(Copy.AXLabel.on == "on")
    #expect(Copy.AXLabel.off == "off")
    #expect(Copy.AXLabel.skills == "Skills")
    #expect(Copy.AXLabel.result == "Result")
    #expect(Copy.AXLabel.whatsSent == "What's sent")
    #expect(Copy.AXLabel.stop == "Stop")
    #expect(Copy.AXLabel.list(.skills) == "Skills")
    #expect(Copy.AXLabel.list(.whatsSent) == "What's sent")
    #expect(Copy.AXLabel.list(.conversations) == "Conversations")
    #expect(Copy.AXLabel.list(.history) == "Recent answers")
    #expect(Copy.Voices.guideLabel == "Instructions")
}

/// Each string is the one DESIGN §10's table gives its element. Mutation:
/// change a label in the table, or in `Copy.swift` without the table.
@Test func everyPopoverVoiceOverStringIsDesignsVerbatim() throws {
    let table = try designAccessibilityTable()
    #expect(table.count >= 20, "DESIGN §10's table was not read: \(table.count) rows")
    expectDesign(table, "Spark", .label, says: Copy.AXLabel.spark)
    expectDesign(table, "Spark", .valueOrHint, says: Copy.AXLabel.sparkHint)
    expectDesign(table, "Prompt field", .label, says: Copy.AXLabel.promptField)
    expectDesign(table, "Sent-prompt row", .label, says: Copy.AXLabel.sentPrompt)
    expectDesign(table, "Skills control", .label, says: Copy.AXLabel.skills)
    expectDesign(table, "Result area", .label, says: Copy.AXLabel.result)
    expectDesign(table, "Capture button", .label, says: Copy.AXLabel.captureButton)
    expectDesign(table, "What's sent", .valueOrHint, says: Copy.AXLabel.whatsSent)
    expectDesign(table, "Stop control", .label, says: Copy.AXLabel.stop)
    for kind in [PanelList.Kind.skills, .whatsSent, .conversations, .history] {
        expectDesign(table, "In-panel list", .label, says: Copy.AXLabel.list(kind))
    }
    expectDesign(table, "Settings › Skills: the instructions", .label, says: Copy.Voices.guideLabel)
}

/// The reader finds what it reads: a row by its name, the one row a prefix
/// names, its three cells — and never one of two rows a prefix shares.
@Test func theDesignTableReaderSeesARow() throws {
    let table = try designAccessibilityTable()
    let spark = try #require(row("Spark", in: table))
    #expect(spark.count == 3)
    #expect(spark[Column.role.rawValue] == "button")
    #expect(row("Spark glyph", in: table)?[Column.role.rawValue] == "image, hidden")
    #expect(row("In-panel list", in: table)?[Column.role.rawValue] == "group")
    #expect(row("Sp", in: table) == nil, "a prefix two rows share named one of them")
    #expect(row("No such element", in: table) == nil)
}
