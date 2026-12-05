//  ChipDisclosureTests.swift — a chip says where it sends its answer and
//  which engine runs it before it runs, to every user (DESIGN decision 76;
//  the M5 review, finding 10).
//
//  The footer said it only while the chip had keyboard focus, and DESIGN §10
//  hides the footer from VoiceOver: a pointer click or a VoiceOver activation
//  ran `Polish` pinned to ChatGPT — by an `actions.json` of unknown origin —
//  with no word before the selection went. The chip's tooltip and its
//  VoiceOver hint now carry the same words as its footer, from one value.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let pinned = ChipItem(id: "polish", title: "Polish", engineName: "ChatGPT")
private let narrowed = ChipItem(id: "explain", title: "Explain", destination: .copy)
private let both = ChipItem(id: "explain", title: "Explain", destination: .copy, engineName: "ChatGPT")
private let plain = ChipItem(id: "shorter", title: "Shorter")

/// The VoiceOver hint: what the footer says (`Command {n}` went with ⌘1–⌘5
/// in M10a). A chip that runs as the mode would has none. Mutation: drop the
/// engine from the hint.
@Test func aChipsHintSaysItsEngineAndDestination() {
    #expect(Copy.AXLabel.chipHint(pinned, index: 0, mode: .edit) == "Runs on ChatGPT")
    #expect(Copy.AXLabel.chipHint(narrowed, index: 1, mode: .edit) == "Answer will Copy")
    #expect(Copy.AXLabel.chipHint(both, index: 0, mode: .edit) == "Runs on ChatGPT, answer will Copy")
    #expect(Copy.AXLabel.chipHint(plain, index: 2, mode: .edit) == nil)
    // Past the fifth there is no command, and the disclosure still goes.
    #expect(Copy.AXLabel.chipHint(both, index: 5, mode: .edit) == "Runs on ChatGPT, answer will Copy")
    #expect(Copy.AXLabel.chipHint(plain, index: 5, mode: .edit) == nil)
    // A destination that is the mode's own narrows nothing, as the footer.
    #expect(Copy.AXLabel.chipHint(narrowed, index: 0, mode: .read) == nil)
}

/// The tooltip a pointer user sees before the click: the same words, or none
/// for a chip that runs as the mode would. Mutation: drop the destination.
@Test func aChipsTooltipSaysItsEngineAndDestination() {
    #expect(Copy.chipHelp(pinned, mode: .edit) == "Runs on ChatGPT")
    #expect(Copy.chipHelp(narrowed, mode: .edit) == "Answer will Copy")
    #expect(Copy.chipHelp(both, mode: .edit) == "Runs on ChatGPT · answer will Copy")
    #expect(Copy.chipHelp(ChipItem(id: "n", title: "Note", destination: .show), mode: .compose)
        == "Answer is shown only")
    #expect(Copy.chipHelp(plain, mode: .edit) == nil)
    #expect(Copy.chipHelp(narrowed, mode: .read) == nil)
}

/// One value says it everywhere: the footer, the hint and the tooltip name
/// the same engine and the same destination for every chip, in every mode.
@Test func theFooterTheHintAndTheTooltipAgree() {
    let chips = [pinned, narrowed, both, plain, ChipItem(id: "n", title: "Note", destination: .show)]
    for mode in Mode.allCases {
        for chip in chips {
            let disclosure = Copy.ChipDisclosure(chip: chip, mode: mode)
            let footer = Copy.footer(KeyContext(state: .prompt, mode: mode, focus: .chip(0), chips: [chip])) ?? ""
            let hint = Copy.AXLabel.chipHint(chip, index: 0, mode: mode)?.lowercased() ?? ""
            let help = Copy.chipHelp(chip, mode: mode) ?? ""
            if let engine = disclosure.engineName {
                #expect(footer.contains("Run on \(engine)") && hint.contains("runs on \(engine.lowercased())")
                    && help.contains("Runs on \(engine)"), "\(mode) \(chip.title)")
            }
            if let destination = disclosure.narrowedDestination {
                let statement = Copy.destinationStatement(destination)
                #expect(footer.contains(statement) && hint.contains(statement.lowercased())
                    && help.lowercased().contains(statement.lowercased()), "\(mode) \(chip.title)")
            }
            if disclosure.isEmpty {
                #expect(footer == "⏎ Run · ⇥ Next · esc" && hint.isEmpty && help.isEmpty, "\(mode) \(chip.title)")
            }
        }
    }
}

// `theChipViewSaysItsDisclosure` went with `ChipRow` (M10a lane P1; DESIGN
// decision 327: the popover offers no chips, and App hands it none —
// `SpotlightWiringGrepTests.appOffersNoChips`). The disclosure itself stays
// a tested value for the chips' code kept for after 1.0.
