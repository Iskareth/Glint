//  PullDownRoleTests.swift — the skills and conversation controls keep the
//  button role and say what they open (DESIGN §10; M6b lane A, item 4).
//
//  DESIGN §10 called both pop-up buttons. They are not menus: each opens a
//  list drawn inside the panel (`KeyMap.controlAction`, DESIGN §3) — or, for
//  the conversation control after a send, pins at once or asks to unpin in
//  the panel (`ConversationBook.openControl` [App]). A VoiceOver menu in
//  their place (`accessibilityRepresentation`) would be a second path to Pin
//  — a disk write, PLAN §3.10 — that no test could reach. So they stay
//  buttons, and a hint says what pressing one does. SwiftUI publishes no
//  accessibility tree to a test process: the words are tested as values and
//  the views that say them by reading their source.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// What each kind of the control does when pressed is what its hint says:
/// the picker is the one that opens the conversations, and the footer
/// names the same action (`conversationControlAction`).
@Test func theHintFollowsTheFooter() {
    #expect(Copy.conversationControlAction(ConversationControlState(title: "", kind: .picker, accessibilityLabel: ""))
        == "Choose conversation")
    #expect(Copy.conversationControlAction(ConversationControlState(
        title: "", kind: .pin(isPinned: true), accessibilityLabel: ""
    )) == "Unpin and forget")
}

private let sources = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Sources/GlintUI")

/// The controls that took the context line's place carry their words and
/// stay buttons — no menu, no representation (M10a lane P1): Pin in the
/// card's corner, the conversation control's pin toggle, and the two icons,
/// whose lists are drawn in the panel (the skills control's switches are the
/// model & effort list's Skills section). Mutation: drop Pin's hint.
@Test func theControlsAreButtonsWithHints() throws {
    let pin = codeLines(of: try String(contentsOf: sources.appendingPathComponent("Views/Spotlight/PinCornerView.swift"),
                                       encoding: .utf8))
    let corner = typeBlock("public struct PinCornerView", in: pin)
    let says = { (block: [String], line: String) in block.contains { $0.contains(line) } }
    #expect(says(corner, ".accessibilityLabel(corner.accessibilityLabel)"), "\(corner)")
    #expect(says(corner, ".accessibilityHint(corner == .pin ? Copy.Pin.pinHint : Copy.Pin.unpin)"), "\(corner)")
    #expect(says(corner, "Button(action: action)"), "\(corner)")
    let bar = codeLines(of: try String(contentsOf: sources.appendingPathComponent("Views/Spotlight/SpotlightBar.swift"),
                                       encoding: .utf8))
    let icon = typeBlock("struct SpotlightIconButton", in: bar)
    #expect(says(icon, "Button(action: action)") && says(icon, ".accessibilityLabel(label)"), "\(icon)")
    for menu in ["Menu {", "Menu(", "accessibilityRepresentation", ".isPopUpButton", "NSMenu"] {
        #expect(!(pin + bar).contains { $0.contains(menu) }, "the corner or the bar builds \(menu)")
    }
}
