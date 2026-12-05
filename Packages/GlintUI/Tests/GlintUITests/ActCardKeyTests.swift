//  ActCardKeyTests.swift — the Review card's keys (M8 lane C; DESIGN §4.2's
//  Review row, decisions 190–191; `KeyMap.actAction`, `FocusRing`, the
//  footer). Replaces the seam's `ActCardSeamTests`, whose fail-safe —
//  outside the Act state a card field acts on nothing — stays here.
//
//  The rules: ⌘⏎ commits only while the card is `ready` (in `expired` it
//  starts again), claimed and inert otherwise; ⏎ never commits — in a field
//  it is the field's new line; Esc closes, which denies; a held key acts
//  once; no chip, ⌘R, ⌘S or answer write from the card; focus starts on the
//  first editable field and Tab moves among the fields alone; the scrolling
//  keys scroll the card, whose fields have nothing of their own to scroll.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@Suite("Act mode: the Review card's keys")
struct ActCardKeyTests {
    static let statuses: [ActCardModel.Status] = [
        .waiting, .ready, .sending, .withdrawing, .sent(reply: "ok"), .vendorError(reply: nil), .refused("x"),
        .mayHaveHappened("y"), .expired,
    ]

    static func context(_ status: ActCardModel.Status?, focus: FocusTarget = .actField(0),
                        fields: Int = 2) -> KeyContext
    {
        KeyContext(state: .act, mode: .read, focus: focus, actCard: status, actCommitLabel: "Create issue",
                   actFieldCount: fields)
    }

    /// ⌘⏎ commits only in `ready` and `expired`; everywhere else it is
    /// claimed and does nothing — dropped, never queued.
    @Test func commandReturnCommitsOnlyWhenTheCardMayCommit() {
        let commit = KeyChord(.enterOrReturn, command: true)
        for status in Self.statuses {
            for focus in [FocusTarget.actField(0), .actField(1), .whatsSent, .field] {
                let action = KeyMap.action(for: commit, in: Self.context(status, focus: focus))
                #expect(action == (status.mayCommit ? .commitAct : .inert), "\(status) \(focus)")
            }
        }
        // With no card yet — the fields being written — nothing commits.
        #expect(KeyMap.action(for: commit, in: Self.context(nil)) == .inert)
        // ⇧⌘⏎ is ⌘⏎ too: still only a commit where one may be.
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn, command: true, shift: true),
                              in: Self.context(.waiting)) == .inert)
    }

    /// ⏎ never commits: in a field it is the field's new line — unclaimed,
    /// typed by the field — and anywhere else nothing.
    @Test func returnNeverCommits() {
        for status in Self.statuses + [nil] {
            for shift in [false, true] {
                let chord = KeyChord(.enterOrReturn, shift: shift)
                #expect(KeyMap.action(for: chord, in: Self.context(status)) == .newline, "\(String(describing: status))")
                #expect(KeyMap.action(for: chord, in: Self.context(status, focus: .field)) == .inert)
            }
        }
    }

    /// A held ⌘⏎ commits once: its repeats are claimed and inert, and the
    /// commit is an action that never repeats.
    @Test func aHeldCommandReturnNeverCommitsAgain() {
        let commit = KeyChord(.enterOrReturn, command: true)
        #expect(KeyMap.action(for: commit, in: Self.context(.ready), isRepeat: true) == .inert)
        #expect(!PopoverKeyAction.commitAct.repeatsWhileHeld)
        // A held ⏎ in a field types one new line: its repeats are claimed
        // and inert, as everywhere since M6b.
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: Self.context(.ready), isRepeat: true) == .inert)
    }

    @Test func escapeClosesWhichDenies() {
        for status in Self.statuses + [nil] {
            #expect(KeyMap.action(for: KeyChord(.escape), in: Self.context(status)) == .close)
            #expect(KeyMap.action(for: KeyChord(.character("."), command: true), in: Self.context(status)) == .close)
        }
        // A list open over the card closes first, as everywhere.
        var listed = Self.context(.ready, focus: .listRow(0))
        listed.list = PanelList(kind: .whatsSent, rows: [PanelRow(id: "a", title: "A", isEnabled: false)])
        #expect(KeyMap.action(for: KeyChord(.escape), in: listed) == .closeList)
    }

    /// Nothing of the other states reaches through the card: no chip, no
    /// ⌘R, no ⌘S, no Insert, no Copy of an answer.
    @Test func noOtherStatesKeyActsOnTheCard() {
        let chords = [KeyChord(.character("1"), command: true), KeyChord(.character("r"), command: true),
                      KeyChord(.character("s"), command: true), KeyChord(.character("i"), command: true)]
        for status in Self.statuses {
            for chord in chords {
                #expect(KeyMap.action(for: chord, in: Self.context(status)) == .inert, "\(status) \(chord)")
            }
            // ⌘C away from a field copies nothing; in one it is the field's.
            #expect(KeyMap.action(for: KeyChord(.character("c"), command: true),
                                  in: Self.context(status, focus: .whatsSent)) == .inert)
            #expect(KeyMap.action(for: KeyChord(.character("c"), command: true), in: Self.context(status))
                == .copyField)
        }
    }

    /// The review's CR-3: Page Up, Page Down, Home and End scroll the card in
    /// every status, from a field too; ↑ and ↓ away from one, where they would
    /// otherwise move a caret. A held one goes on scrolling, and none is a
    /// press that spends its hold. Nowhere is one of them a commit.
    @Test func theScrollingKeysScrollTheCard() {
        let everywhere: [(KeyChord, ScrollCommand)] = [(KeyChord(.pageUp), .pageUp), (KeyChord(.pageDown), .pageDown),
                                                       (KeyChord(.home), .top), (KeyChord(.end), .bottom)]
        for status in Self.statuses + [nil] {
            for focus in [FocusTarget.actField(0), .whatsSent, .field] {
                for (chord, command) in everywhere {
                    let context = Self.context(status, focus: focus)
                    #expect(KeyMap.action(for: chord, in: context) == .scroll(command), "\(status as Any) \(focus)")
                    #expect(KeyMap.action(for: chord, in: context, isRepeat: true) == .scroll(command))
                }
            }
            for focus in [FocusTarget.whatsSent, .field] {
                let context = Self.context(status, focus: focus)
                #expect(KeyMap.action(for: KeyChord(.upArrow), in: context) == .scroll(.lineUp))
                #expect(KeyMap.action(for: KeyChord(.downArrow), in: context) == .scroll(.lineDown))
            }
            #expect(KeyMap.action(for: KeyChord(.upArrow), in: Self.context(status)) == nil, "the field's caret")
            #expect(KeyMap.action(for: KeyChord(.downArrow), in: Self.context(status)) == nil, "the field's caret")
        }
        #expect(PopoverKeyAction.scroll(.pageDown).repeatsWhileHeld)
    }

    /// A field's editing keys are its own; away from a field nothing types,
    /// nothing beeps.
    @Test func aFieldsOwnKeysAreItsOwn() {
        let editing = [KeyChord(.character("a")), KeyChord(.space), KeyChord(.delete), KeyChord(.leftArrow),
                       KeyChord(.character("v"), command: true),
                       KeyChord(.character("z"), command: true), KeyChord(.character("x"), command: true)]
        for chord in editing {
            #expect(KeyMap.action(for: chord, in: Self.context(.ready)) == nil, "\(chord)")
            #expect(KeyMap.action(for: chord, in: Self.context(.ready, focus: .field)) == .inert, "\(chord)")
        }
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: Self.context(.ready, focus: .whatsSent))
            == .showWhatsSent)
        #expect(KeyMap.action(for: KeyChord(.tab), in: Self.context(.ready)) == .focusNext)
        #expect(KeyMap.action(for: KeyChord(.tab, shift: true), in: Self.context(.ready)) == .focusPrevious)
    }

    // MARK: An act conversation's keys (the build spec §6; DESIGN decision 263)

    static func chat(_ phase: ActConversationPhase, card: ActCardModel.Status? = nil, focus: FocusTarget = .field,
                     text: Bool = true, buttons: [ActCardButton] = [], selection: Bool = false,
                     result: Bool = true) -> KeyContext
    {
        KeyContext(state: .act, mode: .read, focus: focus, hasResultArea: result, fieldHasText: text,
                   fieldHasSelection: selection, actCard: card, actCommitLabel: "Approve", actFieldCount: 2,
                   actPhase: phase, actButtons: buttons)
    }

    static let phases: [ActConversationPhase] = [.connecting, .working, .idle, .ended]

    /// ⏎ in the field is what the conversation stands at: a change while a card
    /// is Ready, the reply while idle, nothing while Claude works or a card is
    /// being sent — and nothing at all with nothing typed. **Never a commit.**
    @Test func returnInTheFieldIsWhatTheConversationStandsAt() {
        let ret = KeyChord(.enterOrReturn)
        for phase in [ActConversationPhase.connecting, .working] {
            #expect(KeyMap.action(for: ret, in: Self.chat(phase)) == .inert, "\(phase)")
        }
        #expect(KeyMap.action(for: ret, in: Self.chat(.working, card: .ready)) == .actTypedChange)
        #expect(KeyMap.action(for: ret, in: Self.chat(.working, card: .sending)) == .inert)
        #expect(KeyMap.action(for: ret, in: Self.chat(.idle)) == .actFollowUp)
        #expect(KeyMap.action(for: ret, in: Self.chat(.ended)) == .inert)
        for phase in Self.phases {
            for card in [nil, ActCardModel.Status.ready, .sending] {
                #expect(KeyMap.action(for: ret, in: Self.chat(phase, card: card, text: false)) == .inert)
                #expect(KeyMap.action(for: ret, in: Self.chat(phase, card: card)) != .commitAct)
                #expect(KeyMap.action(for: KeyChord(.enterOrReturn, shift: true), in: Self.chat(phase, card: card))
                    == .newline)
                // A card's own field keeps its new line.
                #expect(KeyMap.action(for: ret, in: Self.chat(phase, card: card, focus: .actField(0))) == .newline)
            }
        }
    }

    /// ⌘⏎ approves a Ready card and nothing else, from wherever the keyboard is.
    @Test func commandReturnApprovesOnlyAReadyCard() {
        let commit = KeyChord(.enterOrReturn, command: true)
        for phase in Self.phases {
            for card in [nil, ActCardModel.Status.ready, .sending] {
                for focus in [FocusTarget.field, .actField(0), .result] {
                    let action = KeyMap.action(for: commit, in: Self.chat(phase, card: card, focus: focus))
                    let commits = card == .ready && phase != .ended
                    #expect(action == (commits ? .commitAct : .inert), "\(phase) \(card as Any) \(focus)")
                }
            }
        }
        #expect(KeyMap.action(for: commit, in: Self.chat(.working, card: .ready), isRepeat: true) == .inert)
    }

    /// Esc ends the conversation in every phase; the popover closes.
    @Test func escapeEndsTheConversation() {
        for phase in Self.phases {
            #expect(KeyMap.action(for: KeyChord(.escape), in: Self.chat(phase)) == .close)
            #expect(KeyMap.action(for: KeyChord(.escape), in: Self.chat(phase, card: .ready)) == .close)
        }
    }

    /// ⏎ and ␣ press a card's focused button — Cancel declines and the
    /// conversation goes on — only while the card is Ready and the button is
    /// there; a repeat presses nothing.
    @Test func aCardsButtonIsPressedByReturnAndSpace() {
        let all = ActCardButton.allCases
        for key in [KeyChord(.enterOrReturn), KeyChord(.space)] {
            let ready = { (button: ActCardButton) in Self.chat(.working, card: .ready, focus: .actButton(button),
                                                               buttons: all) }
            #expect(KeyMap.action(for: key, in: ready(.cancel)) == .declineAct)
            #expect(KeyMap.action(for: key, in: ready(.alwaysAllow)) == .alwaysAllowAct)
            #expect(KeyMap.action(for: key, in: ready(.approve)) == .commitAct)
            #expect(KeyMap.action(for: key, in: Self.chat(.working, card: .sending, focus: .actButton(.approve),
                                                          buttons: all)) == .inert)
            #expect(KeyMap.action(for: key, in: Self.chat(.working, card: .ready, focus: .actButton(.alwaysAllow),
                                                          buttons: [.cancel, .approve])) == .inert,
                    "a button not offered")
            #expect(KeyMap.action(for: key, in: ready(.approve), isRepeat: true) == .inert)
        }
        #expect(!PopoverKeyAction.declineAct.repeatsWhileHeld)
        #expect(!PopoverKeyAction.actFollowUp.repeatsWhileHeld)
        #expect(!PopoverKeyAction.actTypedChange.repeatsWhileHeld)
        #expect(!PopoverKeyAction.alwaysAllowAct.repeatsWhileHeld)
    }

    /// A held ⏎ asks once.
    @Test func aHeldReturnActsOnce() {
        let ret = KeyChord(.enterOrReturn)
        #expect(KeyMap.action(for: ret, in: Self.chat(.working, card: .ready), isRepeat: true) == .inert)
        #expect(KeyMap.action(for: ret, in: Self.chat(.idle), isRepeat: true) == .inert)
    }

    /// ⌘C copies a selection in a field, otherwise Claude's words; ⌘R and ⌘S
    /// and a chip's ⌘1 are inert; typing reaches the field from anywhere.
    @Test func theFieldsOwnKeysAreItsOwn() {
        let copy = KeyChord(.character("c"), command: true)
        #expect(KeyMap.action(for: copy, in: Self.chat(.idle, selection: true)) == .copyField)
        #expect(KeyMap.action(for: copy, in: Self.chat(.idle)) == .copy)
        #expect(KeyMap.action(for: copy, in: Self.chat(.idle, focus: .result)) == .copy)
        #expect(KeyMap.action(for: copy, in: Self.chat(.connecting, result: false)) == .inert)
        #expect(KeyMap.action(for: copy, in: Self.chat(.working, card: .ready, focus: .actField(0))) == .copyField)
        for chord in [KeyChord(.character("1"), command: true), KeyChord(.character("r"), command: true),
                      KeyChord(.character("s"), command: true)]
        {
            #expect(KeyMap.action(for: chord, in: Self.chat(.idle)) == .inert, "\(chord)")
        }
        for chord in [KeyChord(.character("a")), KeyChord(.space), KeyChord(.delete), KeyChord(.leftArrow),
                      KeyChord(.upArrow), KeyChord(.character("v"), command: true)]
        {
            #expect(KeyMap.action(for: chord, in: Self.chat(.working)) == nil, "\(chord)")
        }
        #expect(KeyMap.action(for: KeyChord(.character("a")), in: Self.chat(.idle, focus: .result)) == nil)
        #expect(KeyMap.action(for: KeyChord(.tab), in: Self.chat(.idle)) == .focusNext)
    }

    /// The ring: the field, Claude's words, the card's editors, its buttons,
    /// What's sent.
    @Test func aConversationsRingIsFieldWordsEditorsButtons() {
        let order = FocusRing.order(state: .act, actFields: [2, 1], actButtons: [.cancel, .alwaysAllow, .approve],
                                    hasActField: true, chipCount: 0,
                                    hasResultArea: true, hasWhatsSent: true)
        #expect(order == [.field, .result, .actField(2), .actField(1), .actButton(.cancel), .actButton(.alwaysAllow),
                          .actButton(.approve), .whatsSent])
    }

    /// The footer is the spec's table.
    @Test func aConversationsFooterIsTheTable() {
        #expect(Copy.footer(Self.chat(.connecting)) == "esc End")
        #expect(Copy.footer(Self.chat(.working)) == "esc End")
        #expect(Copy.footer(Self.chat(.working, card: .ready)) == "⌘⏎ Approve · ⏎ Change · esc End")
        #expect(Copy.footer(Self.chat(.working, card: .ready, text: false)) == "⌘⏎ Approve · esc End")
        #expect(Copy.footer(Self.chat(.working, card: .ready, focus: .actField(0))) == "⌘⏎ Approve · esc End")
        #expect(Copy.footer(Self.chat(.working, card: .sending)) == "esc End")
        #expect(Copy.footer(Self.chat(.idle)) == "⏎ Reply · esc Close")
        #expect(Copy.footer(Self.chat(.idle, text: false)) == "esc Close")
        #expect(Copy.footer(Self.chat(.ended, text: false)) == "esc Close")
        #expect(Copy.footer(Self.chat(.working, card: .ready, focus: .actButton(.cancel), buttons: [.cancel, .approve]))
            == "⏎ Cancel · ⇥ Next · esc End")
        var scoped = Self.chat(.idle)
        scoped.actScopeNote = "This conversation has Linear only"
        #expect(Copy.footer(scoped) == "This conversation has Linear only · esc Close")
        #expect(Copy.spokenKeys(Self.chat(.working, card: .ready))
            == "Command-Return: Approve. Return: Change. Escape: End.")
    }

    /// The footer's ⏎ and the table's are the same answer, across every context
    /// a conversation can be in.
    @Test func aConversationsFooterNamesReturnExactlyWhenItActs() {
        for phase in Self.phases {
            for card in [nil, ActCardModel.Status.ready, .sending] {
                for focus in [FocusTarget.field, .actField(0), .result, .actButton(.approve)] {
                    for text in [true, false] {
                        let context = Self.chat(phase, card: card, focus: focus, text: text,
                                                buttons: card == .ready ? ActCardButton.allCases : [])
                        let footer = Copy.footer(context) ?? ""
                        let names = footer.hasPrefix("⏎ ") || footer.contains(" ⏎ ")
                        let action = KeyMap.action(for: KeyChord(.enterOrReturn), in: context)
                        let acts = action != nil && action != .inert && action != .newline
                        #expect(names == acts, "\(phase) \(card as Any) \(focus) \(text): \(footer)")
                    }
                }
            }
        }
    }

    /// The seam's fail-safe, kept: outside the Act state a card field —
    /// which no ring offers — acts on nothing, and never on the answer.
    @Test func outsideTheActStateACardFieldActsOnNothing() {
        let chords = [KeyChord(.enterOrReturn), KeyChord(.enterOrReturn, command: true), KeyChord(.space),
                      KeyChord(.tab), KeyChord(.character("a")), KeyChord(.character("r"), command: true),
                      KeyChord(.character("1"), command: true), KeyChord(.delete)]
        for state in [PopoverState.prompt, .streaming, .result, .error] {
            let context = KeyContext(state: state, mode: .edit, focus: .actField(0), fieldHasText: true,
                                     actCard: .ready)
            for chord in chords {
                #expect(KeyMap.action(for: chord, in: context) == .inert, "\(state) \(chord)")
            }
        }
    }

    /// Outside the Act state a card's status changes no key.
    @Test func outsideTheActStateTheCardStatusChangesNoKey() {
        let chords = [KeyChord(.enterOrReturn), KeyChord(.enterOrReturn, command: true), KeyChord(.escape),
                      KeyChord(.tab), KeyChord(.character("c"), command: true)]
        for state in [PopoverState.prompt, .result, .error] {
            for focus in [FocusTarget.field, .result] {
                let without = KeyContext(state: state, mode: .edit, focus: focus)
                let with = KeyContext(state: state, mode: .edit, focus: focus, actCard: .ready)
                for chord in chords {
                    #expect(KeyMap.action(for: chord, in: without) == KeyMap.action(for: chord, in: with))
                }
            }
        }
    }

    /// The Act state's ring is the card's model-filled fields, then What's
    /// sent — no button, so no default one; no other ring has a card field.
    @Test func onlyTheActStatesRingHasCardFields() {
        let act = FocusRing.order(state: .act, actFields: [1, 3], chipCount: 3, hasResultArea: true, hasCaptureButton: true,
                                  hasWhatsSent: true, hasConversation: true, hasHistory: true)
        #expect(act == [.actField(1), .actField(3), .whatsSent])
        for state in PopoverState.allCases where state != .act {
            let order = FocusRing.order(state: state, actFields: [0, 1], chipCount: 3, hasResultArea: true, hasCaptureButton: true,
                                        hasWhatsSent: true, hasConversation: true, hasHistory: true)
            #expect(!order.contains { if case .actField = $0 { true } else { false } }, "\(state)")
        }
    }

    /// The footer names ⌘⏎ exactly where it acts, by what it does, and never
    /// names ⏎.
    @Test func theFooterNamesTheCommitOnlyWhereItActs() {
        for status in Self.statuses {
            let footer = Copy.footer(Self.context(status)) ?? ""
            #expect(footer.contains("⌘⏎") == status.mayCommit, "\(status): \(footer)")
            #expect(!footer.hasPrefix("⏎") && !footer.contains(" ⏎"), "\(status): \(footer)")
        }
        #expect(Copy.footer(Self.context(.ready)) == "⌘⏎ Create issue · ⇥ Next field · esc Cancel")
        #expect(Copy.footer(Self.context(.ready, fields: 1)) == "⌘⏎ Create issue · esc Cancel")
        #expect(Copy.footer(Self.context(.waiting)) == "⇥ Next field · esc Cancel")
        #expect(Copy.footer(Self.context(.expired)) == "⌘⏎ Start again · esc Close")
        #expect(Copy.footer(Self.context(.sending)) == "esc Close")
        #expect(Copy.footer(Self.context(nil)) == "esc Cancel")
        #expect(Copy.spokenKeys(Self.context(.ready))
            == "Command-Return: Create issue. Tab: Next field. Escape: Cancel.")
    }
}
