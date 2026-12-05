//  SpotlightKeyTests.swift — M10a's keys, in the one table (`KeyMap`; DESIGN
//  decision 305): ⌘I, the text size by character, the Tab order with the
//  icons and the memory icon last (no tag in the field — the owner's
//  2026-11-23 call), ⏎ and ␣ on the memory icon, ⌫ on a memory row whatever
//  the field holds, ↓ into the history, and every new acting key acting once
//  when held (`KeyHold`).

import AppKit
@testable import GlintCore
import Testing
@testable import GlintUI

private func context(_ state: PopoverState = .prompt, focus: FocusTarget = .field, memoryIcon: Bool = true,
                     fieldHasText: Bool = false, fieldHasSelection: Bool = false, composing: Bool = false,
                     hasWhatsSent: Bool = true, list: PanelList? = nil) -> KeyContext
{
    KeyContext(state: state, mode: .edit, focus: focus, fieldHasText: fieldHasText,
               fieldHasSelection: fieldHasSelection, list: list, fieldIsComposing: composing,
               hasMemoryIcon: memoryIcon, hasWhatsSent: hasWhatsSent, icons: PopoverIcon.allCases)
}

/// A first turn's manifest from Mail, carrying `memoryIDs`.
private func manifest(memoryIDs: [String] = []) -> SendManifest {
    SendManifest(engine: .claude, model: "sonnet", mode: .edit, appName: "Mail", windowTitle: "Re: Q3",
                 selectionCharacters: 40, selectionWords: 8, selectionWasTruncated: false, skillNames: [],
                 memoryIDs: memoryIDs, actionTitle: nil, hasTypedPrompt: true, images: [], earlier: nil)
}

@Suite("M10a's keys")
struct SpotlightKeyTests {
    /// ⌘I opens What's sent wherever there is one — from the field, from the
    /// memory icon, mid-turn — and is claimed and inert with none, so the
    /// field does not beep. Mutation: ⌘I left to the field.
    @Test func commandIOpensWhatsSent() {
        let commandI = KeyChord(.character("i"), command: true)
        for state in [PopoverState.prompt, .streaming, .result, .error] {
            #expect(KeyMap.action(for: commandI, in: context(state)) == .showWhatsSent, "\(state)")
            #expect(KeyMap.action(for: commandI, in: context(state, hasWhatsSent: false)) == .inert, "\(state)")
        }
        #expect(KeyMap.action(for: commandI, in: context(focus: .memoryIcon)) == .showWhatsSent)
    }

    /// ⌘−, ⌘+ and ⌘0 by the character typed: `+` on a layout where it is a
    /// key of its own (Swedish Pro), `=` with or without ⇧ where + is ⇧=.
    /// Mutations: drop `+`; drop `=`; ⌘0 back to nothing.
    @Test func theTextSizeKeysAreMatchedByCharacter() {
        let cases: [(KeyChord, TextScaleChange?)] = [
            (KeyChord(.character("+"), command: true), .larger),
            (KeyChord(.character("+"), command: true, shift: true), .larger),
            (KeyChord(.character("="), command: true), .larger),
            (KeyChord(.character("="), command: true, shift: true), .larger),
            (KeyChord(.character("-"), command: true), .smaller),
            (KeyChord(.character("0"), command: true), .standard),
            (KeyChord(.character("+")), nil),
        ]
        for state in [PopoverState.prompt, .streaming, .result, .error, .act] {
            // A bare `+` is typing — the field's, or in the Act state the
            // card's — and never the size.
            for (chord, change) in cases where chord.command || state != .act {
                let action = KeyMap.action(for: chord, in: context(state))
                #expect(action == change.map(PopoverKeyAction.textSize), "\(state) \(chord)")
            }
        }
    }

    /// The key the owner's Swedish Pro layout types + with is read as `+`,
    /// whatever its key code: the chord is built from the character.
    @MainActor
    @Test func aPlusKeyOfItsOwnIsPlus() throws {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: 0, context: nil,
            characters: "+", charactersIgnoringModifiers: "+", isARepeat: false, keyCode: 27
        ))
        let chord = try #require(KeyChord(event: event))
        #expect(chord == KeyChord(.character("+"), command: true))
        #expect(KeyMap.action(for: chord, in: context()) == .textSize(.larger))
    }

    /// The Tab order is the field, then the two icons, with the memory icon
    /// last — as the model builds it, the memory icon there only while a
    /// note goes along. Mutation: the memory icon left out of `focusOrder`.
    @MainActor
    @Test func theModelTabsFieldIconsAndTheMemoryIconLast() {
        let model = PopoverFixtures.model(for: .prompt)
        model.manifest = manifest()
        #expect(!model.showsMemoryIcon)
        #expect(!model.focusOrder.contains(.memoryIcon))
        model.manifest = manifest(memoryIDs: ["n1"])
        model.memoryControl = MemoryControlState(notes: [.init(id: "n1", title: "Ada")])
        #expect(model.showsMemoryIcon)
        let order = model.focusOrder
        #expect(Array(order.prefix(3)) == [.field, .icon(.modelEffort), .icon(.pastConversations)], "\(order)")
        #expect(order.last == .memoryIcon, "\(order)")
        // ⇧⇥ from the field reaches it through the router.
        model.focus = .field
        PopoverKeyRouter(model: model).handle(KeyChord(.tab, shift: true))
        #expect(model.focus == .memoryIcon)
    }

    /// The memory icon's place is the probe's: a 30 pt bead 10 pt beyond the
    /// bar's end, the bar 40 pt narrower while it is there.
    @Test func theMemoryIconsPlaceIsTheProbes() {
        #expect(Tokens.Metric.memoryIconSize == 30 && Tokens.Metric.memoryIconGap == 10)
        #expect(Tokens.Metric.memoryIconReserve == 40)
        #expect(Copy.MemoryIcon.symbolName == "note.text")
        #expect(PopoverIcon.modelEffort.symbolName == "slider.horizontal.3")
        #expect(PopoverIcon.pastConversations.symbolName == "clock.arrow.circlepath")
    }

    /// No tag, so nothing at the field's start: ← with the caret there is the
    /// field's own, and ⇧⇥ a plain ring step, in every state (the review's
    /// dead ← is moot: the rule went with the tags).
    @Test func theFieldsStartHasNoKeysOfItsOwn() {
        for state in [PopoverState.prompt, .result, .error] {
            #expect(KeyMap.action(for: KeyChord(.leftArrow), in: context(state)) == nil, "\(state)")
            #expect(KeyMap.action(for: KeyChord(.tab, shift: true), in: context(state)) == .focusPrevious, "\(state)")
        }
    }

    /// The memory icon's keys: ⏎ and ␣ open its notes; ⌫ on the icon drops
    /// nothing — a note is dropped by name, from its row; Tab follows the
    /// ring; typing reaches the field; a ⌘ chord is the state's. Mutations:
    /// ⌫ on the icon acting; ⏎ with no note going opening an empty list.
    @Test func theMemoryIconsKeysOpenItsNotes() {
        func on(_ chord: KeyChord, _ state: PopoverState = .prompt, memoryIcon: Bool = true) -> PopoverKeyAction? {
            KeyMap.action(for: chord, in: context(state, focus: .memoryIcon, memoryIcon: memoryIcon))
        }
        for state in [PopoverState.prompt, .result, .error] {
            #expect(on(KeyChord(.enterOrReturn), state) == .openMemoryNotes, "\(state)")
            #expect(on(KeyChord(.space), state) == .openMemoryNotes, "\(state)")
        }
        #expect(on(KeyChord(.enterOrReturn), memoryIcon: false) == .inert)
        #expect(on(KeyChord(.enterOrReturn, shift: true)) == .inert)
        #expect(on(KeyChord(.delete)) == .inert)
        #expect(on(KeyChord(.forwardDelete)) == .inert)
        #expect(on(KeyChord(.leftArrow)) == .inert)
        #expect(on(KeyChord(.tab)) == .focusNext)
        #expect(on(KeyChord(.tab, shift: true)) == .focusPrevious)
        #expect(on(KeyChord(.character("a"))) == nil, "typing reaches the field")
        #expect(on(KeyChord(.character("c"), command: true)) == .copy)
    }

    /// A click on the memory icon — the view performs `.openMemoryNotes`, as
    /// every icon's click goes through `perform` — opens the notes, as ⏎ and
    /// an activation of its stop do. Mutation: the activation does nothing.
    @MainActor
    @Test func aClickOnTheMemoryIconOpensTheNotes() {
        let model = PopoverFixtures.model(for: .prompt)
        model.manifest = manifest(memoryIDs: ["n1"])
        model.memoryControl = MemoryControlState(notes: [.init(id: "n1", title: "Ada")])
        var opened = 0
        model.callbacks.openMemories = { opened += 1 }
        let router = PopoverKeyRouter(model: model)
        model.focus = .memoryIcon
        router.perform(.openMemoryNotes)
        router.perform(.activateFocused)
        router.handle(KeyChord(.enterOrReturn))
        #expect(opened == 3)
    }

    /// ⌫ on a row of the memory list drops that note **whatever the field
    /// holds** (T33). Mutation: let a typed field take ⌫.
    @Test func deleteOnAMemoryRowDropsItWhateverTheFieldHolds() {
        let notes = PanelList(kind: .memories, rows: [
            PanelRow(id: "a", title: "Q3 budget", isChecked: true, isEnabled: true, isDeletable: true),
        ])
        for typed in [false, true] {
            let action = KeyMap.action(for: KeyChord(.delete), in: context(focus: .listRow(0), fieldHasText: typed,
                                                                         list: notes))
            #expect(action == .deleteListRow, "field holds text: \(typed)")
        }
    }

    /// An icon's ⏎ and ␣ open its list; ←/→ move between the two.
    @Test func anIconOpensItsList() {
        for icon in PopoverIcon.allCases {
            #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: context(focus: .icon(icon))) == .openIcon(icon))
            #expect(KeyMap.action(for: KeyChord(.space), in: context(focus: .icon(icon))) == .openIcon(icon))
        }
        #expect(KeyMap.action(for: KeyChord(.rightArrow), in: context(focus: .icon(.modelEffort)))
            == .moveWithinGroup(forward: true))
    }

    /// ↓ from the empty field still enters the history (decision L21).
    @Test func downFromTheEmptyFieldStillEntersTheHistory() {
        let history = PanelList(kind: .history, rows: [PanelRow(id: "a", title: "Earlier")])
        let ctx = KeyContext(state: .prompt, mode: .compose, focus: .field, history: history, hasMemoryIcon: true)
        #expect(KeyMap.action(for: KeyChord(.downArrow), in: ctx) == .enterHistory)
    }

    /// A held key acts once (`KeyHold`): every new acting key's repeat is a
    /// claimed `.inert`. Mutation: let `.textSize` repeat.
    @Test func everyNewActingKeyActsOnceWhenHeld() {
        let held: [(KeyChord, KeyContext)] = [
            (KeyChord(.character("+"), command: true), context()),
            (KeyChord(.character("i"), command: true), context()),
            (KeyChord(.space), context(focus: .memoryIcon)),
            (KeyChord(.enterOrReturn), context(focus: .memoryIcon)),
            (KeyChord(.enterOrReturn), context(focus: .icon(.pastConversations))),
        ]
        for (chord, ctx) in held {
            let press = KeyMap.action(for: chord, in: ctx)
            #expect(press != nil && press != .inert, "\(chord): the premise")
            #expect(KeyMap.action(for: chord, in: ctx, isRepeat: true) == .inert, "\(chord) acted again when held")
        }
        for action in [PopoverKeyAction.textSize(.larger), .openMemoryNotes, .enlargeScreenshot,
                       .openIcon(.modelEffort)]
        {
            #expect(!action.repeatsWhileHeld, "\(action)")
        }
    }

    /// ⌘+ through the router: the model's size moves a step, VoiceOver hears
    /// it, and App is told to keep it. Mutation: the router forgets to tell
    /// App.
    @MainActor
    @Test func theRouterChangesTheSizeSaysItAndKeepsIt() {
        let model = PopoverFixtures.model(for: .prompt)
        var heard: [String] = []
        var kept: [TextScale] = []
        model.announcementSink = { message, _ in heard.append(message) }
        model.callbacks.setTextScale = { kept.append($0) }
        let router = PopoverKeyRouter(model: model)
        router.handle(KeyChord(.character("+"), command: true))
        #expect(model.textScale.percent == 110)
        router.handle(KeyChord(.character("-"), command: true))
        router.handle(KeyChord(.character("-"), command: true))
        #expect(model.textScale.percent == 90)
        router.handle(KeyChord(.character("0"), command: true))
        #expect(model.textScale == .standard)
        #expect(kept.map(\.percent) == [110, 100, 90, 100])
        #expect(heard == ["Text size 110 %", "Text size 100 %", "Text size 90 %", "Text size 100 %"])
    }
}
