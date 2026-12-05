//  ActCardModelTests.swift — the Review card's model (M8 lane C;
//  `ActCardModel`): made from a binding and the sanitised values, moved by
//  the act session's events, and the rules ⌘⏎ and the fields depend on.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

@MainActor
@Suite("Act mode: the Review card's model")
struct ActCardModelTests {
    static let title = ActFieldPath(key: "title")
    static let description = ActFieldPath(key: "description")

    /// A Linear binding as lane B's rules would make one: two model-filled
    /// strings, the team frozen, the assignee absent, a non-string literal.
    static func linear(mode: ActMode = .manual) -> ActBinding {
        ActBinding(engine: .claude, serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                   knownTable: .linearSaveIssueCreate,
                   fields: [
                       ActField(path: title, fieldClass: .modelFilled, kind: .string),
                       ActField(path: description, fieldClass: .modelFilled, kind: .string),
                       ActField(path: ActFieldPath(key: "team"), fieldClass: .frozen("ENG"), kind: .string),
                       ActField(path: ActFieldPath(key: "priority"), fieldClass: .frozen(.int(2)), kind: .number),
                       ActField(path: ActFieldPath(key: "assignee"), fieldClass: .absent, kind: .string),
                   ],
                   label: "ENG triage", mode: mode)
    }

    static func sanitised(_ report: ActSanitiserReport = ActSanitiserReport()) -> ActSanitised {
        ActSanitised(values: ActValues([title: "Spend is over plan", description: "Two engagements still bill."]),
                     report: report)
    }

    static func card(_ status: ActCardModel.Status = .waiting) -> ActCardModel {
        ActCardModel.make(binding: linear(), sanitised: sanitised(), status: status)
    }

    /// The review's S3R-3, through the real sanitiser: what it lists is not what
    /// a value that is not plain holds. `www.data2` goes unlisted, a dropped cell
    /// and a fence's info string are not links at all, and a decoy on the card
    /// must not read as the whole account.
    @Test func aFindingBesideWhatIsNotPlainLeavesTheWarning() {
        func lines(_ title: String?, _ description: String) -> [String] {
            var values = ActValues([Self.description: description])
            if let title { values[Self.title] = title }
            let report = ActSanitiser.sanitise(values, binding: Self.linear(), sentSelection: "", typedPrompt: "").report
            return Copy.Act.sanitising(report)
        }
        let beside = Copy.Act.heldBesideFindings
        #expect(lines(nil, "see www.data2/p?d=SECRET and evil.example") == ["Removed 1 link: evil.example", beside])
        #expect(lines(nil, "| a |\n|---|\n| shown | HIDDEN |\n\nsee evil.example") == ["Removed 1 link: evil.example", beside])
        #expect(lines(nil, "~~~ HIDDEN\nplain\n~~~\n\nsee evil.example") == ["Removed 1 link: evil.example", beside])
        #expect(lines(nil, "a@b.c and evil.example") == ["Removed 1 link: evil.example", beside])
        #expect(lines(nil, "~~~ HIDDEN\u{200B}") == ["Removed 1 hidden character", beside], "a decoy turns nothing off")
        #expect(lines("a `b` c", "see evil.example") == ["Removed 1 link: evil.example", beside], "across fields")
        // Plain text with a finding says only the finding.
        #expect(lines(nil, "see evil.example") == ["Removed 1 link: evil.example"])
        #expect(lines(nil, "see ENG-1") == ["Made inert: ENG-1"])
    }

    @Test func theCardIsMadeFromTheBindingAndTheValues() {
        let card = Self.card()
        #expect(card.verb == "Create a Linear issue as you")
        #expect(card.label == "ENG triage")
        #expect(card.destination == "ENG")
        #expect(card.provenance == "claude.ai connector · Linear")
        #expect(card.vendor == "Linear")
        #expect(card.commitLabel == "Create issue")
        #expect(card.residue == Copy.Act.residue[0])
        #expect(card.cliReason == nil)
        #expect(card.fields.map(\.name) == ["Title", "Description", "Team", "priority", "Assignee"])
        #expect(card.fields.map(\.text) == ["Spend is over plan", "Two engagements still bill.", "ENG", "2", nil])
        #expect(card.editableFieldIndices == [0, 1])
        #expect(card.notSet == ["Assignee"])
        #expect(card.values == ActValues([Self.title: "Spend is over plan",
                                          Self.description: "Two engagements still bill."]))
    }

    /// A Slack card's destination is its channel; a Notion draft has none to
    /// show; a learned tool shows its first frozen string.
    @Test func theDestinationIsTheFrozenValueTheTableWritesTo() {
        let slack = ActBinding(engine: .claude, serverName: "claude.ai Slack",
                               toolName: "mcp__claude_ai_Slack__slack_send_message", knownTable: .slackSendMessage,
                               fields: [ActField(path: ActFieldPath(key: "channel_id"), fieldClass: .frozen("C1"),
                                                 kind: .string),
                                        ActField(path: ActFieldPath(key: "message"), fieldClass: .modelFilled,
                                                 kind: .string)],
                               label: "#eng", mode: .manual)
        #expect(ActCardModel.destination(slack) == "C1")
        let notion = ActBinding(engine: .claude, serverName: "claude.ai Notion",
                                toolName: "mcp__claude_ai_Notion__notion-create-pages",
                                knownTable: .notionCreatePagesDraft,
                                fields: [ActField(path: ActFieldPath(key: "creation_mode"), fieldClass: .frozen("draft"),
                                                  kind: .string)],
                                label: "Drafts", mode: .manual)
        #expect(ActCardModel.destination(notion) == "")
        let learned = ActBinding(engine: .claude, serverName: "claude.ai ClickUp",
                                 toolName: "mcp__claude_ai_ClickUp__clickup_create_task", knownTable: nil,
                                 fields: [ActField(path: ActFieldPath(key: "count"), fieldClass: .frozen(.int(1)),
                                                   kind: .number),
                                          ActField(path: ActFieldPath(key: "list_id"), fieldClass: .frozen("L9"),
                                                   kind: .string)],
                                 label: "Inbox", mode: .manual)
        #expect(ActCardModel.destination(learned) == "L9")
    }

    // MARK: Events

    @Test func theCardTurnsReadyOnlyFromWaiting() {
        var card = Self.card()
        card.apply(.ready(.measured))
        #expect(card.status == .ready)
        #expect(card.status.mayCommit)
        var sending = Self.card(.sending)
        sending.apply(.ready(.measured))
        #expect(sending.status == .sending, "a Ready never takes a card back from sending")
    }

    /// The allow is applied only to a card that was Ready: a commit cannot
    /// land on a card still waiting — the key was dropped, never queued.
    @Test func aCommitOnlyFollowsReady() {
        var waiting = Self.card()
        waiting.apply(.committed(auto: false))
        #expect(waiting.status == .waiting)
        var expired = Self.card(.expired)
        expired.apply(.committed(auto: false))
        #expect(expired.status == .expired)
        var ready = Self.card(.ready)
        ready.apply(.committed(auto: true))
        #expect(ready.status == .sending)
        #expect(ready.sentWithoutReview)
    }

    /// §0.5: past the allow, an end that is not the vendor's answer may
    /// have happened, whatever it is called.
    @Test func aStopAfterTheAllowMayHaveHappened() {
        var card = Self.card(.sending)
        card.apply(.stopped(.cancelled))
        guard case let .mayHaveHappened(sentence) = card.status else {
            Issue.record("a stop after the allow read \(card.status)")
            return
        }
        #expect(sentence.hasPrefix("This may have happened — check ENG triage."))
        var before = Self.card(.ready)
        before.apply(.stopped(.cancelled))
        #expect(before.status == .refused(Copy.Act.stopped(.cancelled)))
    }

    /// A final card takes nothing more: no later Ready, send or stop can
    /// rewrite what was said — but for "nothing was sent" giving way to a
    /// last word that says it may have happened (below).
    @Test func aFinalCardTakesNothingMore() {
        let finals: [ActCardModel.Status] = [.sent(reply: "ok"), .vendorError(reply: "no"), .refused("x"),
                                             .mayHaveHappened("y")]
        let events: [ActCardEvent] = [.connecting, .ready(.measured), .committed(auto: false), .withdrawing,
                                      .sent(reply: "z", tooLongToShow: false), .vendorError(reply: nil),
                                      .stopped(.noCall), .mayHaveHappened(.noAnswer),
                                      .expired(restartSends: true)]
        for final in finals {
            for event in events {
                if case .refused = final, case .mayHaveHappened = event { continue }
                var card = Self.card(final)
                card.apply(event)
                #expect(card.status == final, "\(final) after \(event)")
            }
        }
    }

    /// "Nothing was sent" is never left standing over a last word that says
    /// it may have happened — a stop Glint made itself can cross one (the M8
    /// review's COMMIT-1) — and nothing takes "may have happened" back.
    @Test func mayHaveHappenedOutranksNothingWasSent() {
        var card = Self.card(.refused(Copy.Act.stopped(.valuesRefused)))
        card.apply(.mayHaveHappened(.withdrawn))
        #expect(card.status == .mayHaveHappened(Copy.Act.mayHaveHappened(.withdrawn, label: "ENG triage")))
        card.apply(.stopped(.cancelled))
        card.apply(.mayHaveHappened(.noAnswer))
        #expect(card.status == .mayHaveHappened(Copy.Act.mayHaveHappened(.withdrawn, label: "ENG triage")))
        // The same rule, asked of the act before there is a card.
        #expect(ActCardModel.Status.refused("x").after(.mayHaveHappened(.otherCall), label: "Ops")
            == .mayHaveHappened(Copy.Act.mayHaveHappened(.otherCall, label: "Ops")))
        #expect(ActCardModel.Status.sent(reply: "ok").after(.mayHaveHappened(.otherCall), label: "Ops")
            == .sent(reply: "ok"))
    }

    @Test func aWithdrawalWaitsForTheLastWord() {
        var card = Self.card(.ready)
        card.apply(.withdrawing)
        #expect(card.status == .withdrawing)
        #expect(!card.status.mayCommit)
        #expect(!card.status.isEditable)
        card.apply(.stopped(.withdrawn))
        #expect(card.status == .refused(Copy.Act.stopped(.withdrawn)))
        var sending = Self.card(.sending)
        sending.apply(.withdrawing)
        #expect(sending.status == .sending, "after the allow a withdrawal is the act's last word's to say")
    }

    @Test func expiryKeepsTheValuesAndStartsAgainOnConnecting() {
        var card = Self.card(.ready)
        card.fields[0].text = "Edited"
        card.apply(.expired(restartSends: true))
        #expect(card.status == .expired)
        #expect(card.status.mayCommit)
        #expect(card.fields[0].text == "Edited")
        card.apply(.connecting)
        #expect(card.status == .waiting)
        card.apply(.ready(.measured))
        #expect(card.status == .ready)
    }

    /// Constraint 4: the CLI's reason is on the card, cleaned, from Ready on.
    /// S19: a managed policy changes the residue to its own sentence.
    @Test func readySetsTheReasonAndTheManagedResidue() {
        var reason = Self.card()
        reason.apply(.ready(.showCard(reason: "\u{1B}[1mAsk\u{1B}[0m first")))
        #expect(reason.cliReason == "Ask first")
        #expect(reason.lines.contains(.warning(Copy.Act.cliReason("Ask first"), maxLines: nil)))
        var managed = Self.card()
        managed.apply(.ready(.managedPolicy(reason: nil)))
        #expect(managed.residue == Copy.Act.residue[6])
        #expect(managed.cliReason == nil, "the measured shape says nothing the residue does not")
    }

    /// Constraint 4 on a managed Mac (the M8 review's CARD-1): an
    /// organisation's own reason is on the card, verbatim and cleaned, beside
    /// residue sentence 7 — the Macs where an organisation asks are the ones
    /// with a managed policy.
    @Test func aManagedReadyShowsTheCLIsReasonBesideItsResidue() {
        var managed = Self.card()
        managed.apply(.ready(.managedPolicy(reason: "\u{1B}[1mYour organization\u{1B}[0m requires approval for this tool")))
        #expect(managed.status == .ready)
        #expect(managed.cliReason == "Your organization requires approval for this tool")
        #expect(managed.residue == Copy.Act.residue[6])
        #expect(managed.lines.contains(.warning(
            Copy.Act.cliReason("Your organization requires approval for this tool"), maxLines: nil)))
        #expect(managed.lines.contains(.note(Copy.Act.residue[6], maxLines: nil)))
        // A reason of nothing but escapes and spaces is no reason.
        var empty = Self.card()
        empty.apply(.ready(.managedPolicy(reason: " \u{1B}[0m ")))
        #expect(empty.cliReason == nil)
    }

    @Test func sentAndVendorErrorKeepTheReplyInert() {
        var sent = Self.card(.sending)
        sent.apply(.sent(reply: "Created ENG-1", tooLongToShow: false))
        #expect(sent.status == .sent(reply: "Created ENG-1"))
        #expect(sent.reply == "Created ENG-1")
        #expect(sent.statusSentence == "Done. Linear answered:")
        var long = Self.card(.sending)
        long.apply(.sent(reply: "<persisted-output>", tooLongToShow: true))
        #expect(long.status == .sent(reply: nil))
        #expect(long.statusSentence == Copy.Act.tooLongToShow)
        var failed = Self.card(.sending)
        failed.apply(.vendorError(reply: "Team not found"))
        #expect(failed.reply == "Team not found")
    }

    @Test func whoMayEditAndWhoMayCommit() {
        let table: [(ActCardModel.Status, editable: Bool, commit: Bool)] = [
            (.waiting, true, false), (.ready, true, true), (.expired, true, true), (.sending, false, false),
            (.withdrawing, false, false), (.sent(reply: nil), false, false), (.vendorError(reply: nil), false, false),
            (.refused("x"), false, false), (.mayHaveHappened("y"), false, false),
        ]
        for row in table {
            #expect(row.0.isEditable == row.editable, "\(row.0)")
            #expect(row.0.mayCommit == row.commit, "\(row.0)")
        }
    }

    /// The user's edits may bring hidden characters in (S7): ⌘⏎ refuses
    /// them, never cleans them.
    @Test func aHiddenCharacterInAFieldRefusesTheCommit() {
        var card = Self.card(.ready)
        #expect(card.commitProblem == nil)
        card.fields[1].text = "hello\u{200B}world"
        #expect(card.commitProblem == .hiddenCharacters)
        // A frozen field is never the user's to edit, and is not asked.
        var frozen = Self.card(.ready)
        frozen.fields[2].text = "E\u{200B}NG"
        #expect(frozen.commitProblem == nil)
    }

    /// The commit asks S1's rule (SR-4): a default-ignorable scalar is refused,
    /// which `InvisibleCharacters` alone would let through, while what scripts
    /// and emoji need is kept.
    @Test func theCommitAsksTheSanitisersRuleForHiddenCharacters() {
        var card = Self.card(.ready)
        for hidden in ["\u{200E}", "\u{00AD}", "\u{3164}", "\u{2061}", "\u{FE0F}"] {
            card.fields[1].text = "hello\(hidden)world"
            #expect(card.commitProblem == .hiddenCharacters, "\(hidden.debugDescription)")
        }
        for kept in ["👨\u{200D}👩\u{200D}👧", "می\u{200C}خواهم", "❤\u{FE0F}"] {
            card.fields[1].text = kept
            #expect(card.commitProblem == nil, "\(kept.debugDescription)")
        }
    }

    /// What the last ⌘⏎ found goes with the status it answered, whichever way
    /// that status moves, and stays while it stands (the merge audit's
    /// PROBLEM-STALE: "Nothing was sent." pinned over "may have happened").
    @Test func aProblemGoesWithTheStatusItAnswered() {
        let sentence = Copy.Act.stopped(.inputRejected)
        let moves: [(ActCardModel.Status, ActCardEvent)] = [
            (.ready, .mayHaveHappened(.approvedElsewhere)),
            (.ready, .withdrawing),
            (.ready, .stopped(.inputRejected)),
            (.ready, .expired(restartSends: true)),
            (.ready, .committed(auto: false)),
            (.refused(sentence), .mayHaveHappened(.approvedElsewhere)),
            (.waiting, .ready(.measured)),
        ]
        for (status, event) in moves {
            var card = Self.card(status)
            card.problem = sentence
            card.apply(event)
            #expect(card.status != status, "\(event) must move \(status) for this row to mean anything")
            #expect(card.problem == nil, "\(event) on \(status)")
            #expect(!card.lines.contains(.warning(sentence, maxLines: 2)), "\(event) on \(status)")
        }
        var stands = Self.card(.ready)
        stands.problem = sentence
        stands.apply(.ready(.measured))
        #expect(stands.problem == sentence)
    }

    /// The lines, in research §2.5's order: the verb, the label and
    /// destination, the provenance, the fields, Not set, what sanitising
    /// did, who is reached, the residue, the status.
    @Test func theLinesFollowTheResearchOrder() {
        var card = Self.card(.waiting)
        card.apply(.ready(.measured))
        #expect(card.lines == [
            .heading("Create a Linear issue as you"),
            .detail("ENG triage · ENG"),
            .detail("claude.ai connector · Linear"),
            .field(index: 0, name: "Title", text: "Spend is over plan", minLines: 2),
            .field(index: 1, name: "Description", text: "Two engagements still bill.", minLines: 5),
            .frozen(name: "Team", value: "ENG"),
            .frozen(name: "priority", value: "2"),
            .detail("Not set: Assignee"),
            .note(Copy.Act.nothingRemoved, maxLines: nil),
            .note(Copy.Act.reach(.linearSaveIssueCreate, serverName: "claude.ai Linear"), maxLines: nil),
            .note(Copy.Act.residue[0], maxLines: nil),
            .status(Copy.Act.ready),
        ])
        var auto = Self.card(.ready)
        auto.apply(.committed(auto: true))
        auto.apply(.sent(reply: "ok", tooLongToShow: false))
        #expect(auto.lines.contains(.detail(Copy.Act.sentWithoutReview)))
        #expect(auto.lines.last == .reply("ok"))
        var manual = Self.card(.ready)
        manual.apply(.committed(auto: false))
        manual.apply(.sent(reply: "ok", tooLongToShow: false))
        #expect(!manual.lines.contains(.detail(Copy.Act.sentWithoutReview)))
    }
}
