//  ActConnectCardTests.swift — the Connect card and the connect that waits
//  (the owner's decision of 2026-11-17, PLAN §3.9; DESIGN decisions 290–296;
//  THREAT-MODEL T39): its words, its keys, a press only after it was drawn,
//  nothing sent, and the pending connect — memory only, ten minutes, carried
//  on only over the same text.

import AppKit
import Foundation
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

private let linearSubject = ActConnectSubject(service: "Linear", product: nil, kind: .notConnected,
                                              listedAs: ["linear"])
private let jiraSubject = ActConnectSubject(service: "Atlassian", product: "Jira", kind: .notConnected,
                                            listedAs: ["atlassian"])
private let gmailSubject = ActConnectSubject(service: "Gmail", product: nil, kind: .signInAgain, listedAs: ["gmail"])
private let controlSpace = KeyboardWayIn.chord(ChordLabel(modifiers: ["⌃"], key: "Space"))
private let words = "create a linear issue from this"

private func press(_ at: ContinuousClock.Instant, isRepeat: Bool = false, marked: Bool = false) -> ActCommitPress {
    ActCommitPress(downAt: at, isRepeat: isRepeat, hasMarkedText: marked)
}

@MainActor
private func prompt() -> SessionModel {
    let session = SessionModel()
    session.beginPrompt(mode: .read, summary: PopoverFixtures.summary(), chips: PopoverFixtures.readChips,
                        skillNames: [], insertAvailable: false)
    session.announcementSink = { _, _ in }
    session.manifest = SendManifest.sample
    return session
}

@MainActor
private func carded(_ subject: ActConnectSubject = linearSubject, wayIn: KeyboardWayIn? = controlSpace) -> SessionModel {
    let session = prompt()
    session.showConnectCard(sentPrompt: words, subject: subject, wayIn: wayIn)
    return session
}

@Suite("The Connect card")
@MainActor
struct ActConnectCardTests {
    // MARK: Words

    /// The owner's words, and how to carry on with the way in this user has.
    @Test func theCardSaysWhatTheOwnerAskedFor() {
        #expect(Copy.Act.Connect.sentence(linearSubject) == "Linear isn't connected to your Claude account yet.")
        #expect(Copy.Act.Connect.sentence(gmailSubject) == "Gmail needs you to sign in again at claude.ai.")
        #expect(Copy.Act.Connect.connect(linearSubject) == "Connect Linear")
        #expect(Copy.Act.Connect.connect(gmailSubject) == "Reconnect Gmail")
        #expect(Copy.Act.Connect.askWithout(linearSubject) == "Ask without Linear")
        #expect(Copy.Act.Connect.partOf("Jira", service: "Atlassian") == "Jira comes with the Atlassian connector.")
        #expect(Copy.Act.Connect.howToCarryOn(linearSubject, wayIn: controlSpace)
            == "Connect it at claude.ai, then come back to this text and press ⌃Space to carry on.")
        #expect(Copy.Act.Connect.howToCarryOn(gmailSubject, wayIn: .doubleTap(.control))
            == "Sign in there, then come back to this text and double-tap ⌃ to carry on.")
        #expect(Copy.Act.Connect.howToCarryOn(linearSubject, wayIn: .doubleTapTryingChord(.control,
                                                                                          ChordLabel(modifiers: ["⌃"],
                                                                                                     key: "Space")))
            .contains("double-tap ⌃"), "the way that works now, not the one to try")
        #expect(Copy.Act.Connect.howToCarryOn(linearSubject, wayIn: nil).contains("open Glint"))
        #expect(Copy.Act.Connect.checking("Linear") == "Checking for Linear…")
    }

    /// The card's lines: the sentence, the product it comes with, how to carry on.
    @Test func theCardsLines() {
        let card = ActConnectCard(subject: jiraSubject, words: words, wayIn: controlSpace, phase: .shown, shownAt: .now)
        #expect(card.lines == [
            .heading("Atlassian isn't connected to your Claude account yet."),
            .detail("Jira comes with the Atlassian connector."),
            .detail("Connect it at claude.ai, then come back to this text and press ⌃Space to carry on."),
        ])
        #expect(card.buttons == [.askWithout, .connect])
        var checking = card
        checking.phase = .checking
        #expect(checking.buttons.isEmpty)
    }

    // MARK: The popover

    /// ⏎ on words that name a missing service: the Act state with the card,
    /// the words where a sent prompt is, focus on the primary — and **nothing
    /// to send**: no manifest, no What's sent, no conversation, no field.
    @Test func theCardSendsNothing() {
        let session = carded()
        #expect(session.state == .act)
        #expect(session.sentPromptLine == words)
        #expect(session.manifest == nil, "the card describes no turn")
        #expect(session.actConversation == nil && session.actCard == nil && session.actDisclosure == nil)
        #expect(session.capsulePlacement == nil, "no field: the words are on the card")
        #expect(!session.hasResultArea && !session.showsChipRow)
        #expect(session.focus == .connectButton(.connect))
        #expect(session.focusOrder == [.connectButton(.askWithout), .connectButton(.connect)])
        #expect(!session.canRegenerate && !session.resultIsApplicable)
        #expect(session.promptText.isEmpty)
    }

    @Test func theFooterNamesWhatReturnDoes() {
        let session = carded()
        #expect(session.footerText == "⏎ Connect Linear · ⇥ Next · esc Close")
        session.moveFocus(forward: true)
        #expect(session.focus == .connectButton(.askWithout))
        #expect(session.footerText == "⏎ Ask without Linear · ⇥ Next · esc Close")
        #expect(carded(gmailSubject).footerText == "⏎ Reconnect Gmail · ⇥ Next · esc Close")
        let checking = prompt()
        checking.checkForConnection(sentPrompt: words, subject: linearSubject, wayIn: controlSpace)
        #expect(checking.footerText == "esc Close")
        #expect(checking.actLine == .writing("Checking for Linear…"))
        #expect(checking.showsActLine)
    }

    /// Before ⏎, the footer says the service is not connected.
    @Test func beforeReturnTheFooterSaysItIsNotConnected() {
        let session = prompt()
        session.actConnections = ActRoute.routable([], selected: .claude, listingIsFresh: true)
        session.promptText = words
        #expect(session.keyContext.actRoute == .notConnected(linearSubject))
        #expect(session.footerText == "Linear isn't connected yet · ⏎ Next · esc")
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: session.keyContext) == .send)
        session.actConnections = ActRoute.routable([ActConnection(name: "claude.ai Linear", status: "needs-auth",
                                                                  tools: [])], selected: .claude, listingIsFresh: true)
        #expect(session.footerText == "Linear needs signing in again · ⏎ Next · esc")
        session.actConnections = ActRoute.routable([], selected: .chatgpt, listingIsFresh: true)
        #expect(session.footerText?.hasPrefix("⏎ Send") == true, "another engine: the words are its question")
        session.actConnections = ActRoute.routable([], selected: .claude, listingIsFresh: false)
        #expect(session.footerText?.hasPrefix("⏎ Send") == true, "no fresh listing: no card")
    }

    /// The keys: ⏎ and ␣ press the focused button, only while shown; a held
    /// key acts once; every ⌘ chord and every other key is claimed and inert.
    @Test func theCardOwnsTheKeyboard() {
        let context = carded().keyContext
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: context) == .pressConnectCard(.connect))
        #expect(KeyMap.action(for: KeyChord(.space), in: context) == .pressConnectCard(.connect))
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: context, isRepeat: true) == .inert)
        #expect(KeyMap.action(for: KeyChord(.space), in: context, isRepeat: true) == .inert)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn, shift: true), in: context) == .inert)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn, command: true), in: context) == .inert)
        for character in ["r", "s", "c", "1", "v"] {
            #expect(KeyMap.action(for: KeyChord(.character(Character(character)), command: true), in: context) == .inert)
        }
        #expect(KeyMap.action(for: KeyChord(.character("x")), in: context) == .inert)
        #expect(KeyMap.action(for: KeyChord(.tab), in: context) == .focusNext)
        #expect(KeyMap.action(for: KeyChord(.tab, shift: true), in: context) == .focusPrevious)
        #expect(KeyMap.action(for: KeyChord(.leftArrow), in: context) == .focusPrevious)
        #expect(KeyMap.action(for: KeyChord(.escape), in: context) == .close)
        #expect(!PopoverKeyAction.pressConnectCard(.connect).repeatsWhileHeld)

        var askWithout = context
        askWithout.focus = .connectButton(.askWithout)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: askWithout) == .pressConnectCard(.askWithout))

        // While Glint checks there is nothing to press.
        let checking = prompt()
        checking.checkForConnection(sentPrompt: words, subject: linearSubject, wayIn: nil)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: checking.keyContext) == .inert)
        #expect(KeyMap.action(for: KeyChord(.escape), in: checking.keyContext) == .close)
    }

    /// A press counts only after the card was drawn — a key-down, or a click —
    /// never a repeat, never with marked text, never while it checks.
    @Test func aPressMustComeAfterTheCardWasDrawn() {
        let drawn = ContinuousClock.now
        let card = ActConnectCard(subject: linearSubject, words: words, wayIn: nil, phase: .shown, shownAt: drawn)
        #expect(card.mayPress(press(drawn + .milliseconds(5))))
        #expect(!card.mayPress(press(drawn - .milliseconds(5))), "pressed before it was drawn")
        #expect(!card.mayPress(press(drawn)), "pressed as it was drawn")
        #expect(!card.mayPress(press(drawn + .milliseconds(5), isRepeat: true)))
        #expect(!card.mayPress(press(drawn + .milliseconds(5), marked: true)))
        var checking = card
        checking.phase = .checking
        #expect(!checking.mayPress(press(drawn + .milliseconds(5))))
        let never = ActConnectCard(subject: linearSubject, words: words, wayIn: nil, phase: .shown, shownAt: nil)
        #expect(!never.mayPress(press(drawn)))
    }

    /// The router lets a press through only with a key or a click behind it,
    /// made after the card was drawn.
    @Test func theRouterAsksTheCardFirst() {
        let session = carded()
        var connected = 0
        var askedWithout = 0
        session.callbacks.connectService = { connected += 1 }
        session.callbacks.askWithoutService = { askedWithout += 1 }
        let router = PopoverKeyRouter(model: session)
        // Performed with no key behind it: dropped.
        router.perform(.pressConnectCard(.connect))
        #expect(connected == 0)
        // A key pressed before the card was drawn, handled after: dropped.
        router.currentPress = press(.now - .seconds(1))
        #expect(router.handle(KeyChord(.enterOrReturn)))
        #expect(connected == 0)
        router.currentPress = press(.now + .milliseconds(1))
        #expect(router.handle(KeyChord(.enterOrReturn)))
        #expect(connected == 1)
        router.currentPress = nil
        // A click: its own event's time, after the card.
        router.performClick(.pressConnectCard(.askWithout))
        #expect(askedWithout == 1)
    }

    /// VoiceOver hears the card as it is drawn; the buttons carry their
    /// titles and say what they do.
    @Test func voiceOverHearsTheCard() {
        let session = prompt()
        var heard: [String] = []
        session.announcementSink = { message, _ in heard.append(message) }
        session.showConnectCard(sentPrompt: words, subject: linearSubject, wayIn: controlSpace)
        #expect(heard == ["Linear isn't connected to your Claude account yet. "
                + "Connect it at claude.ai, then come back to this text and press ⌃Space to carry on."])
        session.checkForConnection(sentPrompt: words, subject: linearSubject, wayIn: controlSpace)
        #expect(heard.last == "Checking for Linear…")
        #expect(Copy.Act.Connect.buttonHint(.connect).contains("claude.ai"))
        #expect(!Copy.Act.Connect.buttonHint(.askWithout).isEmpty)
    }

    /// Leaving the card is Prompt again, and a new popover clears it.
    @Test func leavingTheCardIsPromptAgain() {
        let session = carded()
        session.leaveConnectCard()
        #expect(session.state == .prompt && session.connectCard == nil && session.sentPrompt == nil)
        #expect(session.focus == .field)
        let again = carded()
        again.beginPrompt(mode: .read, summary: PopoverFixtures.summary(), chips: [], skillNames: [], insertAvailable: false)
        #expect(again.connectCard == nil)
        let conversation = carded()
        conversation.leaveConnectCard()
        conversation.beginActConversation(sentPrompt: words, connections: ["claude.ai Linear"])
        #expect(conversation.connectCard == nil && conversation.keyContext.connectCard == nil)
    }

    // MARK: Layout

    /// The arithmetic counts the card, line by line and its buttons, and each
    /// line drawn fits the height counted for it.
    @Test func theArithmeticCountsTheCard() {
        let session = carded(jiraSubject)
        let rows = PopoverLayout.rows(for: session)
        guard let card = session.connectCard else {
            Issue.record("no card")
            return
        }
        #expect(rows.actConnectCardHeight == PopoverLayout.actConnectCardHeight(card))
        #expect(rows.actConnectCardHeight > PopoverLayout.actButtonsRowHeight)
        // The card stands under the words' `YOU` line (M10a, the sent-prompt
        // row's place), above its footer.
        #expect(rows.youLine && rows.footer)
        for line in card.lines {
            let rendered = NSHostingView(rootView: ActCardRow(model: session, line: line,
                                                              router: PopoverKeyRouter(model: session))
                    .frame(width: Tokens.Metric.contentWidth)).fittingSize.height
            #expect(rendered <= PopoverLayout.actCardLineHeight(line) + 1, "\(line): \(rendered)")
        }
        let checking = prompt()
        checking.checkForConnection(sentPrompt: words, subject: linearSubject, wayIn: nil)
        #expect(PopoverLayout.rows(for: checking).actConnectCardHeight == 0)
        #expect(PopoverLayout.rows(for: checking).actLineHeight == Tokens.Metric.statusLineHeight)
    }
}

@Suite("The connect that waits")
struct ActConnectPendingTests {
    private static let since = ContinuousClock.now
    private static let notes = "com.apple.Notes"
    private static func pending() -> ActConnectPending {
        ActConnectPending(subject: linearSubject, words: words, selectionText: "The two engagements are still billing.",
                          bundleID: notes, windowTitle: "Q3", since: since)
    }

    private static let connected = [ActConnection(name: "claude.ai Linear", status: "connected", tools: [])]

    /// Memory only: the type cannot be encoded or decoded, so nothing can
    /// write it — to `UserDefaults`, a file or anywhere else.
    @Test func thePendingConnectCannotBeWritten() {
        let type: Any.Type = ActConnectPending.self
        #expect(!(type is any Encodable.Type))
        #expect(!(type is any Decodable.Type))
        let subject: Any.Type = ActConnectSubject.self
        #expect(!(subject is any Encodable.Type))
    }

    /// Ten minutes, and not a moment more.
    @Test func itExpiresAfterTenMinutes() {
        #expect(ActConnectPending.lifetime == .seconds(600))
        let pending = Self.pending()
        #expect(!pending.isExpired(at: Self.since + .seconds(599)))
        #expect(pending.isExpired(at: Self.since + .seconds(600)))
        #expect(pending.onInvocation(selectionText: pending.selectionText, bundleID: Self.notes, listed: Self.connected,
                                     at: Self.since + .seconds(601)) == .drop)
    }

    /// Only an invocation over the same text carries on; any other drops it.
    @Test func itCarriesOnOnlyOverTheSameText() {
        let pending = Self.pending()
        let now = Self.since + .seconds(30)
        func on(_ text: String?, _ listed: [ActConnection]) -> ActConnectPending.OnInvocation {
            pending.onInvocation(selectionText: text, bundleID: Self.notes, listed: listed, at: now)
        }
        #expect(on(pending.selectionText, Self.connected) == .carryOn)
        #expect(on(pending.selectionText, []) == .check)
        #expect(on(pending.selectionText, [ActConnection(name: "claude.ai Linear", status: "needs-auth", tools: [])])
            == .check, "listed but not connected: check")
        #expect(on(pending.selectionText, [ActConnection(name: "claude.ai Linear", status: "pending", tools: [])])
            == .carryOn)
        for other in ["Something else.", "the two engagements are still billing.", "The two engagements are still billing",
                      ""]
        {
            #expect(on(other, Self.connected) == .drop, "\(other)")
        }
        #expect(on(nil, Self.connected) == .drop)
        // Another service connected is not this one.
        #expect(on(pending.selectionText, [ActConnection(name: "claude.ai Asana", status: "connected", tools: [])])
            == .check)
    }

    /// …and only in the same app, by its bundle id — never the window's title,
    /// which changes with an unread count or a tab's name.
    @Test func itCarriesOnOnlyInTheSameApp() {
        let pending = Self.pending()
        let now = Self.since + .seconds(30)
        #expect(pending.onInvocation(selectionText: pending.selectionText, bundleID: "com.apple.mail",
                                     listed: Self.connected, at: now) == .drop)
        #expect(pending.onInvocation(selectionText: pending.selectionText, bundleID: nil,
                                     listed: Self.connected, at: now) == .drop)
        #expect(pending.onInvocation(selectionText: pending.selectionText, bundleID: Self.notes,
                                     listed: Self.connected, at: now) == .carryOn)
    }

    /// The carried context choice went with D1 (M10a; THREAT-MODEL T39): no
    /// text around the selection is read or sent, so there is no choice to
    /// keep and the pending connect holds none — the words, the selection's
    /// text, where it came from and when. Replaces M8's
    /// `theContextChoiceIsKept`. Mutation: an `includeContext` re-added.
    @Test func thePendingConnectCarriesNoContextChoice() {
        let fields = Mirror(reflecting: Self.pending()).children.compactMap(\.label)
        #expect(fields == ["subject", "words", "selectionText", "bundleID", "windowTitle", "since",
                           "discoveredOnReturn"])
    }

    /// The source app's return runs discovery once, and only that app's.
    @Test func theSourceAppsReturnDiscoversOnce() {
        var pending = Self.pending()
        let now = Self.since + .seconds(20)
        let otherApp = pending.discoversOnActivation(bundleID: "com.google.Chrome", at: now)
        let noApp = pending.discoversOnActivation(bundleID: nil, at: now)
        let first = pending.discoversOnActivation(bundleID: "com.apple.Notes", at: now)
        let second = pending.discoversOnActivation(bundleID: "com.apple.Notes", at: now + .seconds(5))
        #expect(!otherApp && !noApp)
        #expect(first)
        #expect(!second, "once")
        var expired = Self.pending()
        let late = expired.discoversOnActivation(bundleID: "com.apple.Notes", at: Self.since + .seconds(700))
        #expect(!late)
    }
}
