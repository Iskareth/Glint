//  ActPopoverTests.swift — the Act state in the popover (M8 lane C;
//  `SessionModel+Act`, `PopoverLayout`'s act rows, the router's act paths,
//  `ActCommitPress`, What's sent's `Writes to`, the menu bar's headline).

import AppKit
import Foundation
@testable import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

@MainActor
@Suite("Act mode: the popover")
struct ActPopoverTests {
    static func prompt() -> SessionModel {
        let session = SessionModel()
        session.beginPrompt(mode: .read, summary: PopoverFixtures.summary(), chips: PopoverFixtures.readChips,
                            skillNames: [], insertAvailable: false)
        session.announcementSink = { _, _ in }
        return session
    }

    static func acting(engineNote: String? = nil) -> SessionModel {
        let session = prompt()
        session.beginAct(sentPrompt: "File in Linear", label: "ENG triage",
                         disclosure: ActDisclosure(label: "ENG triage", tool: "save_issue"), engineNote: engineNote)
        return session
    }

    /// The M8 review's BINDINGS-3: a bound action runs its values turn on
    /// Claude whatever is selected, so with ChatGPT selected its chip says
    /// so before the press — footer, tooltip, VoiceOver hint, from the one
    /// `engineName` — and the sent prompt ends ` · Claude` after it. With
    /// Claude selected it says nothing more than it did.
    @Test func aBoundChipNamesClaudeWhileChatGPTIsSelected() throws {
        let binding = ActCardModelTests.linear()
        let template = try ActionTemplate.parse("Act with the bound tool on {selection}.").get()
        let bound = Action(id: "file-in-linear", title: "File in Linear", modes: [.read, .edit], template: template,
                           actBinding: binding)
        #expect(bound.pin == nil, "a file's bound action with no model key")
        #expect(Copy.Actions.chipEngineName(for: bound, selected: .chatgpt) == "Claude")
        #expect(Copy.Actions.chipEngineName(for: bound, selected: .claude) == nil)
        // A plain action keeps its pin's rule.
        let plain = Action(id: "polish", title: "Polish", modes: [.edit], template: template,
                           pin: EnginePin(engine: .chatgpt, model: nil))
        #expect(Copy.Actions.chipEngineName(for: plain, selected: .claude) == "ChatGPT")
        #expect(Copy.Actions.chipEngineName(for: plain, selected: .chatgpt) == nil)
        let unpinned = Action(id: "shorter", title: "Shorter", modes: [.edit], template: template)
        #expect(Copy.Actions.chipEngineName(for: unpinned, selected: .chatgpt) == nil)

        let chip = ChipItem(id: bound.id, title: bound.title,
                            engineName: Copy.Actions.chipEngineName(for: bound, selected: .chatgpt),
                            actLabel: binding.label)
        let session = SessionModel()
        session.beginPrompt(mode: .read, summary: PopoverFixtures.summary(), chips: [chip], skillNames: [], insertAvailable: false)
        session.focus = .chip(0)
        #expect(session.footerText == "⏎ Run on Claude · writes to ENG triage as you · esc")
        #expect(Copy.chipHelp(chip, mode: .read) == "Writes to ENG triage as you · runs on Claude")

        let acting = Self.acting(engineNote: Copy.Actions.engineNote(ranOn: .claude, selected: .chatgpt))
        #expect(acting.sentPromptLine == "File in Linear · Claude")
        #expect(Self.acting(engineNote: Copy.Actions.engineNote(ranOn: .claude, selected: .claude)).sentPromptLine
            == "File in Linear")
    }

    static var card: ActCardModel { ActCardModelTests.card() }

    @Test func aBoundChipTakesThePopoverToAct() {
        let session = Self.acting()
        #expect(session.state == .act)
        #expect(session.actLine == .writing(Copy.Act.writing(label: "ENG triage")))
        #expect(session.sentPromptLine == "File in Linear")
        #expect(session.capsulePlacement == nil, "an act takes no follow-up")
        #expect(!session.showsChipRow)
        #expect(!session.hasResultArea)
        #expect(!session.canRegenerate, "⌘R never runs an act again")
        #expect(!session.resultIsApplicable)
        #expect(session.footerText == "esc Cancel")
        #expect(session.keyContext.actCard == nil)
    }

    @Test func theCardTakesFocusOnItsFirstEditableField() {
        let session = Self.acting()
        session.showActCard(Self.card)
        #expect(session.actLine == nil)
        #expect(session.focus == .actField(0))
        #expect(session.keyContext.actCard == .waiting)
        #expect(session.focusOrder == [.actField(0), .actField(1)])
        session.moveFocus(forward: true)
        #expect(session.focus == .actField(1))
        session.moveFocus(forward: true)
        #expect(session.focus == .actField(0))
    }

    /// An act that stopped before its card shows the sentence; a card that
    /// arrives after that is not shown.
    @Test func aStopBeforeTheCardKeepsTheCardAway() {
        let session = Self.acting()
        session.stopActBeforeCard(Copy.Act.stopped(.connectorNotReady(vendor: "Linear")))
        #expect(session.actLine == .stopped(Copy.Act.stopped(.connectorNotReady(vendor: "Linear"))))
        session.showActCard(Self.card)
        #expect(session.actCard == nil)
        // Nothing is left to cancel: Esc closes, and ⌘⏎ is nothing.
        #expect(session.footerText == "esc Close")
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn, command: true), in: session.keyContext) == .inert)
    }

    /// Only a model-filled field of an editable card is ever written.
    @Test func onlyAnEditableModelFilledFieldIsWritten() {
        let session = Self.acting()
        session.showActCard(Self.card)
        session.setActFieldText(0, "New title")
        #expect(session.actCard?.fields[0].text == "New title")
        session.setActFieldText(2, "OPS")
        #expect(session.actCard?.fields[2].text == "ENG", "a frozen field is never the user's to change")
        session.setActFieldText(9, "x")
        session.applyActEvent(.ready(.measured))
        session.applyActEvent(.committed(auto: false))
        session.setActFieldText(0, "After the commit")
        #expect(session.actCard?.fields[0].text == "New title", "nothing changes once the allow is written")
    }

    @Test func theCardsStatusMovesWithTheSession() {
        let session = Self.acting()
        session.showActCard(Self.card)
        session.applyActEvent(.ready(.measured))
        #expect(session.keyContext.actCard == .ready)
        #expect(session.footerText == "⌘⏎ Create issue · ⇥ Next field · esc Cancel")
        session.applyActEvent(.committed(auto: false))
        session.applyActEvent(.sent(reply: "Created", tooLongToShow: false))
        #expect(session.actCard?.status == .sent(reply: "Created"))
        #expect(session.footerText == "esc Close")
    }

    /// A new popover leaves nothing of an act behind.
    @Test func aNewPopoverClearsTheAct() {
        let session = Self.acting()
        session.showActCard(Self.card)
        session.beginPrompt(mode: .read, summary: PopoverFixtures.summary(), chips: [], skillNames: [], insertAvailable: false)
        #expect(session.actCard == nil)
        #expect(session.actLine == nil)
        #expect(session.actDisclosure == nil)
    }

    // MARK: Layout

    /// The arithmetic counts the Act state's line and its card, and the card
    /// as drawn is the height counted, line by line.
    @Test func theArithmeticCountsTheActBody() {
        let session = Self.acting()
        let writing = PopoverLayout.rows(for: session)
        #expect(writing.actLineHeight == Tokens.Metric.statusLineHeight)
        #expect(writing.actCardHeight == 0)
        session.resultAreaMaxHeight = 2000
        session.showActCard(Self.card)
        let carded = PopoverLayout.rows(for: session)
        #expect(carded.actLineHeight == 0)
        #expect(carded.actCardHeight == PopoverLayout.actCardHeight(Self.card.lines))
        #expect(PopoverLayout.height(of: carded) > PopoverLayout.height(of: writing))
        session.resultAreaMaxHeight = 200
        #expect(PopoverLayout.rows(for: session).actCardHeight == 200, "the card is capped and scrolls")
    }

    /// Every line, drawn on its own and unframed, fits the height counted
    /// for it — the longest sentence of each kind included — so the frame
    /// `ActCardView` gives it cuts nothing off.
    @Test func eachCardLineFitsTheHeightCounted() {
        var card = Self.card
        card.report = ActSanitiserReport(removedURLs: ["https://a.example/one", "https://b.example/two"],
                                         neutralised: [.init(kind: .mention, original: "@channel")],
                                         strippedCount: 2)
        card.apply(.ready(.showCard(reason: "Your organisation asks before posting to channels with guests, "
                + "and before any message that mentions a customer by name.")))
        card.problem = Copy.Act.stopped(.hiddenCharacters)
        card.autoNote = Copy.Act.autoNote(.sanitiserFoundSomething)
        let session = SessionModel()
        session.actCard = card
        let lines = card.lines + [.status(Copy.Act.stopped(.cliChanged)), .reply("Created ENG-1\nhttps://x.example")]
        for line in lines {
            if case .field = line { continue } // An AppKit editor, framed by the view at its counted height.
            let rendered = NSHostingView(rootView: ActCardRow(model: session, line: line,
                                                              router: PopoverKeyRouter(model: session))
                    .frame(width: Tokens.Metric.contentWidth)).fittingSize.height
            #expect(rendered <= PopoverLayout.actCardLineHeight(line) + 1, "\(line): \(rendered)")
        }
    }

    /// What sanitising did is counted and drawn whole, however long (the review's
    /// S3R-4; DESIGN decision 192): the kept list is the only place a look-alike
    /// shows as punycode, so a long ordinary link must not push one past an ellipsis.
    @Test func whatSanitisingDidIsDrawnWhole() {
        let lookAlike = "https://xn--lnear-6ve.app/x"
        var card = Self.card
        card.report = ActSanitiserReport(
            removedURLs: (1 ... 4).map { "https://evil.example/a/long/path/to/something/\($0)" },
            keptURLs: [.init(target: "https://linear.app/acme/issue/ENG-123/fix-the-login-redirect-on-the-new-sso-flow"),
                       .init(target: lookAlike)],
            neutralised: (1 ... 12).map { .init(kind: .mention, original: "@someone-with-a-long-name-\($0)") },
            markupHeld: 1
        )
        let session = SessionModel()
        session.actCard = card
        let font = Tokens.Typography.AppKitFont.result
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        let width = PopoverLayout.errorSentenceWidth(symbolName: PopoverLayout.actNoteSymbol)
        let sentences = Copy.Act.sanitising(card.report)
        #expect(sentences.count == 4)
        #expect(sentences[1].hasSuffix(lookAlike))
        for sentence in sentences {
            let line = ActCardLine.note(sentence, maxLines: nil)
            #expect(card.lines.contains(line), "\(sentence.prefix(30))")
            let needed = PopoverLayout.textLines(sentence, width: width, maxLines: 10_000)
            let counted = PopoverLayout.actCardLineHeight(line)
            #expect(counted == CGFloat(needed) * Tokens.Metric.errorRowLineHeight, "\(sentence.prefix(30))")
            let drawn = NSHostingView(rootView: ActCardRow(model: session, line: line,
                                                           router: PopoverKeyRouter(model: session))
                    .frame(width: Tokens.Metric.contentWidth)).fittingSize.height
            #expect(drawn <= counted + 1, "\(sentence.prefix(30)): \(drawn) in \(counted)")
            #expect(drawn >= CGFloat(needed) * lineHeight - 1, "\(sentence.prefix(30)): \(drawn) for \(needed)")
        }
        #expect(PopoverLayout.textLines(sentences[1], width: width, maxLines: 10_000) >= 3, "the premise: it overruns two")
    }

    // MARK: The commit's key press

    @Test func aCommitNeedsTheKeyItCameFrom() {
        let session = Self.acting()
        session.showActCard(Self.card)
        session.applyActEvent(.ready(.measured))
        var presses: [ActCommitPress] = []
        session.callbacks.commitAct = { presses.append($0) }
        let router = PopoverKeyRouter(model: session)
        // Performed with no key behind it: dropped.
        router.perform(.commitAct)
        #expect(presses.isEmpty)
        let press = ActCommitPress(downAt: .now, isRepeat: false, hasMarkedText: false)
        router.currentPress = press
        #expect(router.handle(KeyChord(.enterOrReturn, command: true)))
        #expect(presses == [press])
        // ⏎ from a card field is its new line: unclaimed, nothing committed.
        #expect(!router.handleFromActField(1, KeyChord(.enterOrReturn)))
        #expect(session.focus == .actField(1))
        #expect(presses.count == 1)
    }

    /// The key's own time, on the continuous clock: an event stamped before
    /// now is that much earlier; one stamped "later" is now, never later.
    @Test func theKeysTimeIsTheEventsOwn() {
        let now = ContinuousClock.now
        let earlier = ActCommitPress.downAt(eventTimestamp: 100.0, uptime: 100.25, now: now)
        #expect(now - earlier == .milliseconds(250))
        #expect(ActCommitPress.downAt(eventTimestamp: 101.0, uptime: 100.0, now: now) == now)
    }

    // MARK: What's sent and the menu bar

    @Test func whatsSentSaysWhereTheActWrites() {
        let manifest = SendManifest.sample
        let rows = WhatsSent.rows(manifest, act: ActDisclosure(label: "ENG triage", tool: "save_issue"))
        let ids = rows.map(\.id)
        #expect(rows.first { $0.id == "writes" }?.title == "Writes to: ENG triage (save_issue)")
        let action = ids.firstIndex(of: "action")
        let writes = ids.firstIndex(of: "writes")
        #expect(action != nil && writes != nil && action! < writes!)
        #expect(!WhatsSent.rows(manifest).contains { $0.id == "writes" })
    }

    /// An act that may have happened is the menu bar's first reason, and its
    /// headline opens Settings › Connections, where the note and its Dismiss are
    /// since typed acts hid the Actions pane's act sections.
    @Test func anActThatMayHaveHappenedIsTheFirstReason() {
        let facts = MenuBarAttention.Facts(trusted: false, engine: .claude, engineRegistered: true,
                                           engineStatus: nil, chord: .held, sparkPaused: true,
                                           onboardingCompleted: true, act: .mayHaveHappened(label: "ENG triage"))
        #expect(MenuBarAttention.reasons(facts).first == .act(.mayHaveHappened(label: "ENG triage")))
        let headline = MenuBarAttention.headline(facts)
        #expect(headline?.sentence == "An action may have happened — check ENG triage.")
        #expect(headline?.route == .settings(.connections))
        #expect(MenuBarAttention.iconState(facts) == .needsAttention)
        var spilled = facts
        spilled.trusted = true
        spilled.act = ActAttention.spilled
        #expect(MenuBarAttention.headline(spilled)?.sentence == Copy.Act.headlineSpilled)
        spilled.act = nil
        #expect(MenuBarAttention.reasons(spilled).isEmpty)
    }

    /// The M8 review's COMMIT-4 and CARD-9: an act's spill after its "may
    /// have happened", and a second act's note, are added to the note not
    /// dismissed yet — never put in its place — and the headline says "may
    /// have happened" first, naming every act; Settings › Actions names them
    /// all, and the spill beside them.
    @Test func aLaterNoteNeverReplacesOneNotDismissed() {
        let first = ActAttention.note(.mayHaveHappened(label: "ENG triage"), after: nil)
        #expect(first == .mayHaveHappened(label: "ENG triage"))
        let spilled = ActAttention.note(.spilled, after: first)
        #expect(spilled.mayHaveHappenedLabels == ["ENG triage"])
        #expect(spilled.leftAFile)
        let second = ActAttention.note(.mayHaveHappened(label: "#eng"), after: spilled)
        #expect(second.mayHaveHappenedLabels == ["ENG triage", "#eng"])
        #expect(second.leftAFile)
        #expect(ActAttention.note(.mayHaveHappened(label: "ENG triage"), after: second) == second, "each label once")
        // Dismissed, the next note starts afresh.
        #expect(ActAttention.note(.spilled, after: nil) == .spilled)

        var facts = MenuBarAttention.Facts(trusted: true, engine: .claude, engineRegistered: true, engineStatus: nil,
                                           chord: .held, sparkPaused: false, onboardingCompleted: true, act: spilled)
        #expect(MenuBarAttention.headline(facts)?.sentence == "An action may have happened — check ENG triage.")
        facts.act = second
        #expect(MenuBarAttention.headline(facts)?.sentence == "Actions may have happened — check ENG triage and #eng.")
        facts.act = ["A", "B", "C", "D"].reduce(nil) { ActAttention.note(.mayHaveHappened(label: $1), after: $0) }
        #expect(MenuBarAttention.headline(facts)?.sentence == "Actions may have happened — check A, B, C and 1 more.")
        #expect(MenuBarAttention.headline(facts)?.route == .settings(.connections))

        let state = ActConnectState()
        state.note = spilled
        #expect(state.noteSentence == Copy.ActConnect.noteMayHaveHappened(label: "ENG triage") + " "
            + Copy.ActConnect.noteSpilled)
        state.note = second
        #expect(state.noteSentence == "Actions may have happened while the popover was gone. Check ENG triage and "
            + "#eng: Glint couldn't see how they ended. " + Copy.ActConnect.noteSpilled)
        state.note = .spilled
        #expect(state.noteSentence == Copy.ActConnect.noteSpilled)
        state.note = .mayHaveHappened(label: "ENG triage")
        #expect(state.noteSentence == "An action may have happened while the popover was gone. Check ENG triage: "
            + "Glint couldn't see how it ended.")
    }
}
