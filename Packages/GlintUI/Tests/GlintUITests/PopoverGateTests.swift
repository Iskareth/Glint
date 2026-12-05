//  PopoverGateTests.swift — the popover opens its prompt for an unreadable
//  sign-in answer, and the card for an engine that cannot answer (the
//  2026-11-29 fix round's READ-3), and the App asks the rule.
//
//  Before the fix the spark showed for an `auth status` Glint could not read
//  (`SparkGate`, CR-14), and every click led to "Glint needs a connected AI
//  engine. · Open setup", because the Coordinator opened the prompt only on
//  `.ready`. App has no test target (CLAUDE.md), so its call is held by
//  reading `Coordinator+Present.swift`; comment lines are skipped.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// The table. Mutation: send the unreadable sign-in to the card, as before
/// — red; open the prompt for every `.error` — the failed-check rows red.
@Test func thePromptOpensForAnUnreadableSignInAndNotForAFailedCheck() {
    let rows: [(EngineStatus?, Bool)] = [
        (nil, true),
        (.ready(Account(email: nil, plan: nil)), true),
        (.unreadableSignIn(exitStatus: 1), true),
        (.unreadableSignIn(exitStatus: 0), true),
        (.notInstalled, false),
        (.notSignedIn, false),
        (.error("claude auth status did not answer."), false),
        (.error("Your login shell did not answer."), false),
        (.error(""), false),
    ]
    for (status, opens) in rows {
        #expect(PopoverGate.opensPrompt(engineRegistered: true, status: status) == opens, "\(String(describing: status))")
        #expect(!PopoverGate.opensPrompt(engineRegistered: false, status: status), "\(String(describing: status))")
    }
}

/// The sentence the marker is read by is the one the status is built with,
/// and the spark shows for it too: a spark that opens only setup is the
/// promise `SparkGate` exists to keep.
@Test func anUnreadableSignInIsMarkedAndKeepsTheSpark() {
    let status = EngineStatus.unreadableSignIn(exitStatus: 7)
    #expect(status == .error("\(EngineStatus.unreadableSignInSentence) (exit 7)"))
    #expect(status.isUnreadableSignIn)
    #expect(!EngineStatus.error("Glint couldn't check it.").isUnreadableSignIn)
    #expect(!EngineStatus.notSignedIn.isUnreadableSignIn)
    #expect(SparkGate.verdict(paused: false, trusted: true, engineRegistered: true, engineStatus: status) == .allowed)
}

/// The repository root, from this file's own path:
/// `Packages/GlintUI/Tests/GlintUITests/PopoverGateTests.swift`.
private let checkout = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

/// `presentPrompt` decides the card by the rule — on the registry's own
/// engine and status, in its own block — and only by it: nothing else in it
/// reads the status's kind. Mutation: put back `registry.currentStatus.map(
/// Self.isReady) == false` — red.
@Test func presentPromptAsksPopoverGate() throws {
    let path = checkout.appendingPathComponent("App/Coordinator+Present.swift")
    let lines = codeLines(of: try String(contentsOf: path, encoding: .utf8))
    #expect(lines.count > 60, "Coordinator+Present.swift was not read: \(lines.count) code lines")
    let body = functionBody("presentPrompt", in: lines)
    try #require(!body.isEmpty, "Coordinator+Present.swift has no `func presentPrompt(`")
    let text = body.map(\.line).joined(separator: "\n")
    let gate = try #require(body.firstIndex { $0.line.contains("!PopoverGate.opensPrompt(engineRegistered: registry.current != nil,") },
                            "presentPrompt does not ask PopoverGate")
    #expect(body[gate].depth == 1, "the gate is not in presentPrompt's own block")
    #expect(body[gate + 1].line.trimmingCharacters(in: .whitespaces) == "status: registry.currentStatus)",
            "the gate is not given the registry's status: \(body[gate + 1].line)")
    #expect(body[gate].line.contains("let engineIsUnusable ="))
    let card = try #require(body.firstIndex { $0.line.contains("session.showEngineMissing()") },
                            "presentPrompt shows no card")
    #expect(body[card - 1].line.trimmingCharacters(in: .whitespaces) == "if engineIsUnusable {",
            "the card is not shown on the gate's answer")
    #expect(gate < card)
    #expect(!text.contains("isReady"), "presentPrompt reads the status beside the rule")
    #expect(!text.contains("currentStatus.map("), "presentPrompt reads the status beside the rule")
}
