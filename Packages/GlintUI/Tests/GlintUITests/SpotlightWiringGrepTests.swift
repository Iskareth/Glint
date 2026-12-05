//  SpotlightWiringGrepTests.swift — App runs lane P2's rules (M10a; CLAUDE.md
//  pattern 2: "a correct, tested helper that no caller calls"). `App/` has
//  no test target, so these read its source: the chips go through
//  `PopoverChips`, the icons and the screenshot key are wired, a turn's
//  screenshot reaches its exchange, a past conversation opens whole, and
//  Settings › Appearance writes the two preferences.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

private func source(_ path: String) throws -> String {
    let lines = codeLines(of: try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 10, "\(path) was not read")
    return lines.joined(separator: "\n")
}

@Suite("App runs lane P2's rules")
struct SpotlightWiringGrepTests {
    /// The popover offers no chips: the rule, and App going through it.
    @Test func appOffersNoChips() throws {
        let made = [ChipItem(id: "polish", title: "Polish")]
        #expect(PopoverChips.offered(made).isEmpty)
        let actions = try source("App/Wiring/ActionsWiring.swift")
        #expect(actions.contains("return PopoverChips.offered("))
    }

    @Test func theIconsAndTheScreenshotKeyAreWired() throws {
        let callbacks = try source("App/Coordinator+Callbacks.swift")
        #expect(callbacks.contains("session.callbacks.openIcon = {"))
        #expect(callbacks.contains("case .modelEffort: modelEffort.openList()"))
        #expect(callbacks.contains("case .pastConversations: conversations.openPast()"))
        #expect(callbacks.contains("session.callbacks.enlargeScreenshot = {"))
        #expect(callbacks.contains("toggleEnlargedScreenshot()"))
        #expect(callbacks.contains("case .modelEffort: modelEffort.pick(id)"))
        let turns = try source("App/Coordinator+Turns.swift")
        #expect(turns.contains("screenshot: prepared.inputs.images.first"),
                "the exchange's screenshot is the turn's own, never one drawn since")
        #expect(turns.contains("sends: SendSummary.of(SessionRules.manifest("),
                "and what the exchange says went is the turn's own manifest")
    }

    /// The whole conversation opens, from the history and the list alike;
    /// the model & effort list's picks reach the registry.
    @Test func aPastConversationOpensWholeAndPicksReachTheRegistry() throws {
        let book = try source("App/Wiring/ConversationBook.swift")
        #expect(book.contains("session.beginRecalledConversation(PastConversationsList.recalledTurns(recalled)"))
        #expect(!book.contains("session.beginRecalledResult("), "never only the last answer")
        #expect(book.contains("func openPast()"))
        let wiring = try source("App/Wiring/ModelEffortWiring.swift")
        #expect(wiring.contains("registry.chooseEffort(effort, for: registry.selected)"))
        #expect(wiring.contains("registry.chooseModel(model, for: registry.selected)"))
        #expect(wiring.contains("disclosure: host.session.sendDisclosure"),
                "the first line is the seam's disclosure of the manifest, nothing else")
        #expect(!wiring.contains("sendSummary"), "never a second first line of the wiring's own")
    }

    @Test func appearanceWritesThePreferences() throws {
        let settings = try source("App/Companion/ShortcutSettings.swift")
        #expect(settings.contains("case .settings(.appearance):"))
        #expect(settings.contains("services.preferences.setGlassClearness(clearness)"))
        #expect(settings.contains("services.preferences.setTextScale(scale)"))
    }

    /// A conversation opens as its turns: what each asked — or the
    /// screenshot it was about — its answer, and whether it may be applied.
    @Test func aConversationOpensAsItsTurns() {
        let id = UUID()
        func turn(_ asked: String, _ outcome: TurnOutcome, screenshot: Bool = false) -> ConversationTurn {
            ConversationTurn(kind: .first, time: Date(timeIntervalSince1970: 0), engine: "claude", model: "sonnet",
                             app: "Mail", mode: .edit, selection: "", asked: asked, answer: "A: \(asked)", outcome: outcome,
                             screenshots: screenshot ? [ScreenshotPlaceholder(pixelWidth: 1, pixelHeight: 1,
                                                                               appName: "Figma")] : [])
        }
        let conversation = Conversation(id: id, title: "T", createdAt: Date(timeIntervalSince1970: 0),
                                        updatedAt: Date(timeIntervalSince1970: 0), turns: [
                                            turn("one", .complete), turn("", .stopped, screenshot: true),
                                            turn("three", .incomplete(.overloaded)),
                                        ])
        let turns = PastConversationsList.recalledTurns(conversation)
        #expect(turns.map(\.prompt) == ["one", Copy.imageOnlySentPrompt(app: "Figma"), "three"])
        #expect(turns.map(\.answer) == ["A: one", "A: ", "A: three"])
        #expect(turns.map(\.finished) == [true, true, false])
    }
}
