//  MemoryKeyTests.swift — ⌘S, the card's keys and the memories list's (M9
//  lane M; DESIGN decisions 216–219). "Nothing is written without ⏎ on the
//  card" and "⌘S spends nothing it should not" are disk and engine rules:
//  mutation-tested.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let commandS = KeyChord(.character("s"), command: true)

private func result(focus: FocusTarget = .field, offer: RememberOffer = .draft, card: MemoryCard.Phase? = nil,
                    canRegenerate: Bool = true, fieldHasText: Bool = false) -> KeyContext
{
    KeyContext(state: .result, mode: .edit, focus: focus, insertAvailable: true, fieldHasText: fieldHasText,
               canRegenerate: canRegenerate, memoryCard: card, rememberOffer: offer)
}

// MARK: - ⌘S

@Test func commandSIsClaimedOnlyOnAnAnswerWhoseConversationIsHeld() {
    for focus: FocusTarget in [.field, .result, .whatsSent, .conversation] {
        #expect(KeyMap.action(for: commandS, in: result(focus: focus, offer: .draft)) == .remember, "\(focus)")
        #expect(KeyMap.action(for: commandS, in: result(focus: focus, offer: .unavailable)) == .remember,
                "memory off still answers, with a sentence")
        #expect(KeyMap.action(for: commandS, in: result(focus: focus, offer: .none)) == nil,
                "no conversation held: not claimed")
    }
    // Never on a recalled answer, whatever the offer says.
    #expect(KeyMap.action(for: commandS, in: result(canRegenerate: false)) == nil)
    // Never outside Result.
    for state in [PopoverState.prompt, .streaming, .error] {
        let context = KeyContext(state: state, mode: .edit, focus: .field, rememberOffer: .draft)
        #expect(KeyMap.action(for: commandS, in: context) != .remember, "\(state)")
    }
    // ⇧⌘S is not ⌘S.
    #expect(KeyMap.action(for: KeyChord(.character("s"), command: true, shift: true), in: result()) == nil)
}

/// A held ⌘S drafts once: its repeats are claimed and do nothing — and while
/// a draft runs, ⌘S does nothing at all.
@Test func aHeldCommandSDraftsOnceAndNotWhileADraftRuns() {
    #expect(KeyMap.action(for: commandS, in: result(), isRepeat: true) == .inert)
    #expect(!PopoverKeyAction.remember.repeatsWhileHeld)
    for phase: MemoryCard.Phase in [.drafting, .editing, .saving, .refused("x"), .unavailable("x")] {
        #expect(KeyMap.action(for: commandS, in: result(card: phase)) == .inert, "\(phase)")
    }
}

// MARK: - The card

/// Nothing is written without ⏎ on the card while it holds the field —
/// never in another phase, never from another key, and a held ⏎ saves once.
@Test func onlyReturnOnTheEditingCardSaves() {
    let returnKey = KeyChord(.enterOrReturn)
    #expect(KeyMap.action(for: returnKey, in: result(card: .editing)) == .saveMemory)
    #expect(KeyMap.action(for: returnKey, in: result(card: .editing), isRepeat: true) == .inert)
    for phase: MemoryCard.Phase in [.drafting, .saving, .unavailable("x")] {
        #expect(KeyMap.action(for: returnKey, in: result(card: phase)) == .inert, "\(phase)")
    }
    #expect(KeyMap.action(for: returnKey, in: result(card: .refused("x"))) == .writeMemoryYourself)
    for chord in [KeyChord(.space), KeyChord(.tab), KeyChord(.enterOrReturn, command: true),
                  KeyChord(.character("r"), command: true), KeyChord(.character("1"), command: true)]
    {
        for phase: MemoryCard.Phase in [.drafting, .editing, .saving, .refused("x"), .unavailable("x")] {
            let action = KeyMap.action(for: chord, in: result(card: phase))
            #expect(action != .saveMemory && action != .primaryAction && action != .insert && action != .regenerate
                && action != .sendFollowUp, "\(chord) on a \(phase) card: \(String(describing: action))")
        }
    }
    let saving = PopoverKeyAction.saveMemory
    #expect(!saving.repeatsWhileHeld && !PopoverKeyAction.writeMemoryYourself.repeatsWhileHeld)
}

/// The card owns the keyboard: Tab goes nowhere, so ⏎ can never reach the
/// answer beneath it while the card is up.
@Test func theCardOwnsTheKeyboard() {
    for phase: MemoryCard.Phase in [.drafting, .editing, .saving, .refused("x"), .unavailable("x")] {
        #expect(KeyMap.action(for: KeyChord(.tab), in: result(card: phase)) == .inert)
        #expect(KeyMap.action(for: KeyChord(.tab, shift: true), in: result(card: phase)) == .inert)
        // Even with focus somewhere else than the field, ⏎ is the card's.
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: result(focus: .result, card: phase))
            != .primaryAction)
    }
    // ⇧⏎ is the field's newline while it holds the card, and nothing else.
    #expect(KeyMap.action(for: KeyChord(.enterOrReturn, shift: true), in: result(card: .editing)) == .newline)
    #expect(KeyMap.action(for: KeyChord(.enterOrReturn, shift: true), in: result(card: .drafting)) == .inert)
    // The field's own editing keys stay its own while it holds the card.
    #expect(KeyMap.action(for: KeyChord(.leftArrow), in: result(card: .editing)) == nil)
    #expect(KeyMap.action(for: KeyChord(.character("v"), command: true), in: result(card: .editing)) == nil)
    #expect(KeyMap.action(for: KeyChord(.character("v"), command: true), in: result(card: .drafting)) == .inert)
}

@Test func escDropsTheCardFirst() {
    for phase: MemoryCard.Phase in [.drafting, .editing, .saving, .refused("x"), .unavailable("x")] {
        #expect(KeyMap.action(for: KeyChord(.escape), in: result(card: phase)) == .dropMemoryCard, "\(phase)")
        #expect(KeyMap.action(for: KeyChord(.character("."), command: true), in: result(card: phase))
            == .dropMemoryCard)
    }
    #expect(KeyMap.action(for: KeyChord(.escape), in: result()) == .close)
    #expect(!PopoverKeyAction.dropMemoryCard.repeatsWhileHeld)
}

/// Every footer the card shows names ⏎ exactly where ⏎ acts.
@Test func theCardsFooterNamesWhatReturnDoes() {
    let footers: [(MemoryCard.Phase, String)] = [
        (.drafting, "esc Cancel"),
        (.editing, "⏎ Save · ⇧⏎ New line · esc Discard"),
        (.saving, "esc Close"),
        (.refused("x"), "⏎ Write it yourself · esc Close"),
        (.unavailable("x"), "esc Close"),
    ]
    for (phase, footer) in footers {
        let context = result(card: phase)
        #expect(Copy.footer(context) == footer, "\(phase)")
        let acts = KeyMap.action(for: KeyChord(.enterOrReturn), in: context) != .inert
        #expect(footer.contains("⏎ ") == acts, "\(phase)")
    }
}

// MARK: - The memories list

/// A memory is dropped with ⌫ and never picked: ⏎ and ␣ on a row do
/// nothing, and the footer says ⌫ is the key.
@Test func aMemoryRowIsDroppedNeverPicked() {
    let list = PanelList(kind: .memories, rows: [PanelRow(id: "a", title: "Q3", isChecked: true, isDeletable: true)])
    let context = KeyContext(state: .prompt, mode: .edit, focus: .listRow(0), list: list)
    #expect(KeyMap.action(for: KeyChord(.delete), in: context) == .deleteListRow)
    #expect(KeyMap.action(for: KeyChord(.forwardDelete), in: context) == .deleteListRow)
    #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: context) == .inert)
    #expect(KeyMap.action(for: KeyChord(.space), in: context) == .inert)
    #expect(Copy.footer(context) == "↑↓ Choose · ⌫ Don't send · esc Close")
    #expect(Copy.footer(KeyContext(state: .prompt, mode: .edit, focus: .memory)) == "⏎ Show memories · ⇥ Next · esc")
}
