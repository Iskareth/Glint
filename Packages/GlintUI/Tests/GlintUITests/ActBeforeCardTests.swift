//  ActBeforeCardTests.swift — what the act session says before the Review
//  card exists (the M8 review's COMMIT-1, CARD-4, CARD-10; DESIGN decisions
//  190 and 193).
//
//  The act process and the values turn run at once (the design's §0), so
//  the act can turn Ready, be withdrawn, expire or end before the values are
//  in. Each interleaving the review found is reproduced here on
//  `SessionModel` (CLAUDE.md pattern 5), against the rule that the card is
//  drawn as the act stands when it comes, and that an end before the card is
//  said at once — "may have happened" over anything else.

import AppKit
import Foundation
@testable import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

@MainActor
@Suite("Act mode: before the card")
struct ActBeforeCardTests {
    static let label = "ENG triage"
    static let commit = KeyChord(.enterOrReturn, command: true)

    static func acting() -> SessionModel { ActPopoverTests.acting() }
    static var card: ActCardModel { ActCardModelTests.card() }

    /// The review's PROBE-UI-1: a last word that may have happened, with no
    /// card yet — the result of a call something else approved. The popover
    /// says so at once, not "Writing the fields…", and nothing is left to
    /// commit or cancel; values that come later make no card.
    @Test func aLastWordBeforeTheCardIsSaidAtOnce() {
        let session = Self.acting()
        #expect(session.applyActEvent(.connecting) == .continues)
        #expect(session.applyActEvent(.mayHaveHappened(.approvedElsewhere)) == .stopValues,
                "the values turn has no card left to fill")
        let sentence = Copy.Act.mayHaveHappened(.approvedElsewhere, label: Self.label)
        #expect(session.actLine == .mayHaveHappened(sentence))
        #expect(session.footerText == "esc Close")
        #expect(KeyMap.action(for: Self.commit, in: session.keyContext) == .inert)
        session.showActCard(Self.card)
        #expect(session.actCard == nil, "a card after the act's last word would offer a commit it cannot have")
        #expect(session.actLine?.text == sentence)
    }

    /// The review's PROBE-UI-2: Glint stopped the act itself — the values
    /// refused — and the cancel's own last word says it may have happened
    /// (a withdrawn request unresolved). "Nothing was sent" is never said
    /// over it.
    @Test func mayHaveHappenedOutranksAStopBeforeTheCard() {
        let session = Self.acting()
        session.stopActBeforeCard(Copy.Act.stopped(.valuesRefused))
        #expect(session.applyActEvent(.mayHaveHappened(.withdrawn)) == .stopValues)
        #expect(session.actLine == .mayHaveHappened(Copy.Act.mayHaveHappened(.withdrawn, label: Self.label)))
        // …and a later stop does not take it back.
        session.stopActBeforeCard(Copy.Act.stopped(.cancelled))
        #expect(session.actLine?.text == Copy.Act.mayHaveHappened(.withdrawn, label: Self.label))
    }

    /// Glint's own stop before the card stands against the act's later
    /// refusal, as `ActWiring`'s `stopped` keeps it on the card.
    @Test func aStopBeforeTheCardStandsAgainstALaterRefusal() {
        let session = Self.acting()
        session.stopActBeforeCard(Copy.Act.stopped(.overCap))
        session.applyActEvent(.stopped(.cancelled))
        #expect(session.actLine == .stopped(Copy.Act.stopped(.overCap)))
        // A refusal before the card, with nothing said yet, is said.
        let other = Self.acting()
        #expect(other.applyActEvent(.stopped(.connectorNotReady(vendor: "Linear"))) == .stopValues)
        #expect(other.actLine == .stopped(Copy.Act.stopped(.connectorNotReady(vendor: "Linear"))))
        #expect(other.footerText == "esc Close")
    }

    /// An allow needs a card, so a call that came back before one was someone
    /// else's, whatever it answered: never "Done", never "Nothing was sent".
    @Test func aResultBeforeTheCardIsNeverDone() {
        for event in [ActCardEvent.sent(reply: "Created", tooLongToShow: false), .vendorError(reply: "No")] {
            let session = Self.acting()
            #expect(session.applyActEvent(event) == .stopValues, "\(event)")
            #expect(session.actLine == .mayHaveHappened(Copy.Act.mayHaveHappened(.otherCall, label: Self.label)),
                    "\(event)")
            session.showActCard(Self.card)
            #expect(session.actCard == nil, "\(event)")
        }
    }

    /// The hook race (the review's PROBE-E): Ready, then the CLI withdrew
    /// its request, both before the values. The card is drawn withdrawing —
    /// never Ready for a request the CLI took back — and ⌘⏎ is nothing.
    @Test func aWithdrawalBeforeTheCardIsNeverDrawnReady() {
        let session = Self.acting()
        session.applyActEvent(.connecting)
        session.applyActEvent(.ready(.measured))
        #expect(session.applyActEvent(.withdrawing) == .continues, "not over: the last word follows")
        #expect(session.actBeforeCard.status == .withdrawing)
        session.showActCard(Self.card)
        #expect(session.actCard?.status == .withdrawing)
        #expect(KeyMap.action(for: Self.commit, in: session.keyContext) == .inert)
        #expect(session.footerText == "esc Close")
        // Its last word, when it comes, lands on the card.
        session.applyActEvent(.stopped(.withdrawn))
        #expect(session.actCard?.status == .refused(Copy.Act.stopped(.withdrawn)))
    }

    /// A Ready before the values is the usual order (F7: the act's init in
    /// about 2.4 s): the card is drawn Ready, with the CLI's reason and the
    /// managed residue its Ready carried.
    @Test func aReadyBeforeTheCardIsKeptForIt() {
        let session = Self.acting()
        session.applyActEvent(.connecting)
        session.applyActEvent(.ready(.showCard(reason: "Your organization requires approval for this tool")))
        #expect(session.actLine?.text == Copy.Act.writing(label: Self.label), "the values are still being written")
        session.showActCard(Self.card)
        #expect(session.actCard?.status == .ready)
        #expect(session.actCard?.cliReason == "Your organization requires approval for this tool")
        #expect(KeyMap.action(for: Self.commit, in: session.keyContext) == .commitAct)
    }

    /// The review's CARD-10: the act expired — five minutes with no commit,
    /// Ready or not — before the values came (a values turn queued behind a
    /// background answer has no deadline while it waits). The card is drawn
    /// expired, where ⌘⏎ starts again, never "Waiting for Linear…" with no
    /// process behind it. No Ready was drawn, whatever came before the card,
    /// so it says what the press does here (the review's CR-1): it starts
    /// again and sends nothing. That the press commits nothing is App's, by
    /// `ActExpiry` (`anExpiryHoldsOnlyAReadyTheCardDrew`,
    /// `ActWiringGrepTests.anExpiredCardAlwaysStartsAgain`): this model has
    /// no commit to make.
    @Test func anExpiryBeforeTheCardDrawsItExpired() {
        let expired = ActCardEvent.expired(restartSends: false)
        for events in [[ActCardEvent.connecting, expired], [.connecting, .ready(.measured), expired]] {
            let session = Self.acting()
            for event in events { session.applyActEvent(event) }
            #expect(session.actLine?.text == Copy.Act.writing(label: Self.label), "\(events)")
            session.showActCard(Self.card)
            #expect(session.actCard?.status == .expired, "\(events)")
            #expect(session.actCard?.statusSentence == Copy.Act.expiredBeforeReady, "\(events)")
            #expect(session.footerText == "⌘⏎ Start again · esc Close", "\(events)")
            #expect(KeyMap.action(for: Self.commit, in: session.keyContext) == .commitAct, "\(events)")
            // ⌘⏎ starts again (App says `.connecting`), and the card turns
            // Ready, which App then holds to a ⌘⏎ of its own.
            session.applyActEvent(.connecting)
            #expect(session.actCard?.status == .waiting, "\(events)")
            session.applyActEvent(.ready(.measured))
            #expect(session.actCard?.status == .ready, "\(events)")
        }
    }

    /// What one act said before its card never reaches the next act's.
    @Test func aNewActStartsWithNothingSaid() {
        let session = Self.acting()
        session.applyActEvent(.ready(.measured))
        session.applyActEvent(.withdrawing)
        session.beginAct(sentPrompt: "File in Linear", label: Self.label,
                         disclosure: ActDisclosure(label: Self.label, tool: "save_issue"), engineNote: nil)
        session.showActCard(Self.card)
        #expect(session.actCard?.status == .waiting)
        let reopened = Self.acting()
        reopened.applyActEvent(.expired(restartSends: false))
        reopened.beginPrompt(mode: .read, summary: PopoverFixtures.summary(), chips: [], skillNames: [], insertAvailable: false)
        #expect(reopened.actBeforeCard == ActBeforeCard(), "a new popover keeps nothing of the last act")
        reopened.beginAct(sentPrompt: "File in Linear", label: Self.label,
                          disclosure: ActDisclosure(label: Self.label, tool: "save_issue"), engineNote: nil)
        reopened.showActCard(Self.card)
        #expect(reopened.actCard?.status == .waiting)
    }

    /// The "may have happened" line names the user's label — up to 60
    /// characters — and why: it is counted whole, and drawn in the height
    /// counted.
    @Test func aMayHaveHappenedLineIsCountedWhole() {
        let label = String(repeating: "Engineering triage ", count: 4).prefix(60)
        let line = ActLine.mayHaveHappened(Copy.Act.mayHaveHappened(.withdrawn, label: String(label)))
        let width = PopoverLayout.errorSentenceWidth(symbolName: PopoverLayout.actWarningSymbol)
        let needed = PopoverLayout.textLines(line.text, width: width, maxLines: 100)
        #expect(needed > Tokens.Metric.errorRowMaxLines, "the case this guards: more than a stop's two lines")
        #expect(needed <= PopoverLayout.actLineMaxLines(line))
        #expect(PopoverLayout.actLineHeight(line) == CGFloat(needed) * Tokens.Metric.errorRowLineHeight)
        let rendered = NSHostingView(rootView: ActLineView(line: line).frame(width: Tokens.Metric.contentWidth))
            .fittingSize.height
        #expect(rendered <= PopoverLayout.actLineHeight(line) + 1, "\(rendered)")
    }

    /// The renders the owner signs off (OWNER-CHECKS item 448) draw what they
    /// are named for: `default: break` in the fixture's switch would draw each
    /// as "Writing the fields…".
    @Test func theSignOffsRendersDrawWhatTheyName() throws {
        let ended = PopoverFixtures.model(for: .actEndedBeforeCard)
        #expect(ended.actCard == nil)
        #expect(ended.actLine == .mayHaveHappened(Copy.Act.mayHaveHappened(.approvedElsewhere, label: Self.label)))

        let whole = try #require(PopoverFixtures.model(for: .actWhole).actCard)
        #expect(whole.status == .ready)
        #expect(whole.cliReason != nil && whole.residue == Copy.Act.residue[6], "the reason beside the managed residue")
        #expect((whole.fields[1].text ?? "").split(separator: "\n").count == 14)
        #expect(whole.report.keptURLs.count == 3)

        let expired = try #require(PopoverFixtures.model(for: .actExpired).actCard)
        #expect(expired.status == .expired && expired.statusSentence == Copy.Act.expired)
        let never = try #require(PopoverFixtures.model(for: .actExpiredBeforeReady).actCard)
        #expect(never.status == .expired && never.statusSentence == Copy.Act.expiredBeforeReady)

        let literal = try #require(PopoverFixtures.model(for: .actLiteral).actCard)
        #expect(literal.status == .ready)
        let frozen = try #require(literal.lines.first { if case .frozen("body", _) = $0 { true } else { false } })
        guard case let .frozen(_, value) = frozen else { return }
        #expect(value.contains("\n\n\n"), "a literal of several paragraphs")
        #expect(PopoverLayout.actCardLineHeight(frozen) > 3 * Tokens.Metric.panelListRowHeight)
    }

    /// COMMIT-6 and CR-1: what ⌘⏎ on an expired card is held to — the last
    /// Ready the card drew on screen, kept across a restart that expired
    /// before its own, and nothing when it drew none. A Ready seen only
    /// before the card counts for nothing: the press then only starts again,
    /// and the new Ready waits for a ⌘⏎ of its own.
    @Test func anExpiryHoldsOnlyAReadyTheCardDrew() {
        var expiry = ActExpiry<String>()
        #expect(expiry.heldTo == nil)
        expiry.expired(ready: nil, drawnOnCard: false)
        #expect(expiry.heldTo == nil, "no Ready at all: a restart commits nothing")
        expiry.expired(ready: "before the card", drawnOnCard: false)
        #expect(expiry.heldTo == nil, "a Ready before the card was never on screen: a restart commits nothing")
        expiry.expired(ready: "first", drawnOnCard: true)
        #expect(expiry.heldTo == "first")
        expiry.expired(ready: nil, drawnOnCard: false)
        #expect(expiry.heldTo == "first", "a restart that expired before its own Ready keeps the one the card drew")
        expiry.expired(ready: "unseen", drawnOnCard: false)
        #expect(expiry.heldTo == "first", "a Ready the card did not draw replaces nothing")
        expiry.expired(ready: "second", drawnOnCard: true)
        #expect(expiry.heldTo == "second")
    }

    /// CR-1: the card's words and footer say what the press on it does, as
    /// App's `ActExpiry` holds it. On a card that drew a Ready it sends on the
    /// new one; on any other it only starts again — and that card may have
    /// only just appeared, so it does not claim to have waited.
    @Test func anExpiredCardSaysWhatThePressDoes() {
        let session = Self.acting()
        session.showActCard(Self.card)
        session.applyActEvent(.ready(.measured))
        session.applyActEvent(.expired(restartSends: true))
        #expect(session.actCard?.status == .expired)
        #expect(session.actCard?.statusSentence == Copy.Act.expired)
        #expect(session.footerText == "⌘⏎ Start again and send · esc Close")
        #expect(Copy.spokenKeys(session.keyContext) == "Command-Return: Start again and send. Escape: Close.")
        // The new Ready, unpressed, expires too: still the same card.
        session.applyActEvent(.connecting)
        session.applyActEvent(.expired(restartSends: true))
        #expect(session.actCard?.statusSentence == Copy.Act.expired)

        let never = Self.acting()
        never.showActCard(Self.card)
        never.applyActEvent(.connecting)
        never.applyActEvent(.expired(restartSends: false))
        #expect(never.actCard?.status == .expired)
        #expect(never.actCard?.statusSentence == Copy.Act.expiredBeforeReady)
        #expect(never.footerText == "⌘⏎ Start again · esc Close")
        #expect(Copy.Act.expiredBeforeReady.hasPrefix("Nothing was sent:"))
        #expect(!Copy.Act.expiredBeforeReady.contains("waited"))
        #expect(Copy.Act.expired.contains("sends these values"))
    }
}
