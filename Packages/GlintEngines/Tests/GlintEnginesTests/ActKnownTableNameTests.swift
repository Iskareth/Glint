//  ActKnownTableNameTests.swift — GlintCore's known tables name their tools
//  the way the CLI does, and the act session can take them (M8's seam).
//
//  `ActKnownTable` (GlintCore) spells each tool's full name out; the CLI
//  derives it from the server's display name (`ActNames.prefix(of:)`). A
//  table whose spelling drifted from the derivation would bind a name no
//  `init` ever lists. Each table's server is also a vendor whose URL pattern
//  F7 measured, so a known-table act runs on that pattern, never the
//  wildcard.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("Known tables and the CLI's names")
struct ActKnownTableNameTests {
    @Test func eachTableNamesItsToolAsTheCLIDoes() {
        for table in ActKnownTable.allCases {
            #expect(ActNames.isToolName(table.toolName), "\(table)")
            #expect(table.toolName == ActNames.prefix(of: table.serverName) + table.toolPart, "\(table)")
            #expect(!ActNames.isAmbiguous(table.serverName), "\(table)")
        }
    }

    @Test func eachTableIsOnAMeasuredVendor() {
        for table in ActKnownTable.allCases {
            let vendor = ActRecipe.Vendor(serverName: table.serverName)
            #expect(vendor?.measured == true, "\(table)")
        }
    }

    /// The act session's target takes a table's names as they are; the
    /// constant input here is a stand-in for lane B's builder.
    @Test func anActTargetTakesEachTablesNames() throws {
        for table in ActKnownTable.allCases {
            let target = try ActTarget(serverName: table.serverName, toolName: table.toolName,
                                       constantInput: ["text": "text"], modelFilled: [ActFieldPath(key: "text")])
            #expect(target.toolName == table.toolName)
        }
    }

    /// A learned field's kind is GlintCore's: the binding it becomes needs no
    /// mapping.
    @Test func aLearnedKindIsTheBindingsKind() {
        let learned = ActRules.LearnedField(name: "title", kind: .string)
        let field = ActField(path: ActFieldPath(key: learned.name), fieldClass: .absent, kind: learned.kind)
        #expect(field.kind == .string)
        #expect(ActFieldKind.allCases.map(\.rawValue) == ["string", "number", "boolean", "object", "array", "null"])
    }
}
