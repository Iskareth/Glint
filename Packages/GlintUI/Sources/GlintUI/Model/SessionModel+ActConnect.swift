//  SessionModel+ActConnect.swift — the Connect card in the popover (the
//  owner's decision of 2026-11-17, PLAN §3.9; DESIGN decisions 290–296).
//
//  The words named a service the account has not connected, or one that needs
//  signing in again (`ActRoute.Outcome.notConnected`): the Act state shows
//  the words where a sent prompt would be, and under them the card — its
//  sentence, how to carry on, `Ask without Linear` and `Connect Linear`. **No
//  manifest: nothing is sent**, so there is no What's sent. App's
//  `ActWiring+ConnectCard` calls these; every rule they follow is
//  `ActConnectCard`'s and `KeyMap`'s.

import Foundation
import GlintCore

extension SessionModel {
    /// Prompt → Act with the Connect card, drawn now: a press must come after
    /// this instant (`ActConnectCard.mayPress`). Focus on the primary button,
    /// and VoiceOver hears the sentence and how to carry on.
    public func showConnectCard(sentPrompt words: String, subject: ActConnectSubject, wayIn: KeyboardWayIn?,
                                claudeIsSetUp: Bool = false)
    {
        enterConnectCard(words: words)
        let card = ActConnectCard(subject: subject, words: words, wayIn: wayIn, phase: .shown, shownAt: .now,
                                  claudeIsSetUp: claudeIsSetUp)
        connectCard = card
        actLine = nil
        focus = .connectButton(card.primary)
        announce(Copy.Act.Connect.announcement(card))
    }

    /// Prompt → Act, `Checking for Linear…`: an invocation over the same text
    /// while the service was not listed yet, and discovery runs (free). No
    /// button is live; Esc closes.
    public func checkForConnection(sentPrompt words: String, subject: ActConnectSubject, wayIn: KeyboardWayIn?) {
        enterConnectCard(words: words)
        connectCard = ActConnectCard(subject: subject, words: words, wayIn: wayIn, phase: .checking, shownAt: nil)
        let line = Copy.Act.Connect.checking(subject.service)
        actLine = .writing(line)
        focus = .field
        announce(line, priority: .low)
    }

    /// The card or the check goes, and the popover is in Prompt again, as it
    /// was before ⏎ — the words gone from the field — so App can send the
    /// words on: carried on through `send`, or asked without the service.
    public func leaveConnectCard() {
        guard connectCard != nil else { return }
        connectCard = nil
        actLine = nil
        sentPrompt = nil
        state = .prompt
        focus = .field
    }

    /// Prompt → Act, with nothing of an act's: no conversation, no card, no
    /// manifest. The sent prompt is the words, the field is emptied.
    private func enterConnectCard(words: String) {
        closeMemoryCard()
        closeList()
        state = .act
        sentPrompt = words
        sentPromptEngineNote = nil
        statusLineOverride = nil
        error = nil
        isThinking = false
        canRegenerate = false
        resultIsApplicable = false
        endedUnderStop = false
        actConversation = nil
        boundActCard = nil
        actBeforeCard = ActBeforeCard()
        actDisclosure = nil
        // Nothing is sent: What's sent has nothing to say, and no control
        // opens it.
        manifest = nil
        clearField()
        result.beginTurn()
    }
}
