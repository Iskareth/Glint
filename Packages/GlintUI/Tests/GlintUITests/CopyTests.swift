//  CopyTests.swift — every string against DESIGN §9.
//
//  DESIGN §11 step 8: "every visible string appears verbatim in §9; any string
//  not in §9 is either added here or removed." These tests are that step, run by
//  `swift test` instead of by eye.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

// MARK: - Placeholders (§9.2)

@Test func placeholdersMatchTheTable() {
    #expect(Copy.placeholder(mode: .read) == "Ask about this text…")
    #expect(Copy.placeholder(mode: .edit) == "How should I change this?")
    #expect(Copy.placeholder(mode: .compose) == "What should I write?")
    #expect(Copy.placeholder(mode: .ask) == "Ask anything…")
    // The follow-up semantic is a change to the result, not a new request.
    for mode in Mode.allCases {
        #expect(Copy.placeholder(mode: mode, isFollowUp: true) == "Ask for a change…")
    }
}

// MARK: - Footers (§9.3)

@Test func promptFooterNamesWhereTheAnswerWillGo() {
    // Principle 5 of DESIGN §2 is judged on exactly these three strings.
    #expect(Copy.footer(state: .prompt, mode: .edit, focus: .field, insertAvailable: false)
        == "⏎ Send · answer will Replace · esc")
    #expect(Copy.footer(state: .prompt, mode: .compose, focus: .field, insertAvailable: false)
        == "⏎ Send · answer will Insert · esc")
    #expect(Copy.footer(state: .prompt, mode: .read, focus: .field, insertAvailable: false)
        == "⏎ Send · answer will Copy · esc")
    #expect(Copy.footer(state: .prompt, mode: .ask, focus: .field, insertAvailable: false)
        == "⏎ Send · answer will Copy · esc")
}

@Test func promptFooterSwitchesWithFocus() {
    #expect(Copy.footer(state: .prompt, mode: .edit, focus: .chip(0), insertAvailable: false)
        == "⏎ Run · ⇥ Next · esc")
    #expect(Copy.footer(state: .prompt, mode: .edit, focus: .skills, insertAvailable: false)
        == "⏎ Choose skills · ⇥ Next · esc")
}

@Test func streamingFooterIsTheStopHint() {
    #expect(Copy.footer(state: .streaming, mode: .edit, focus: .result, insertAvailable: true) == "esc Stop")
}

@Test func resultFootersMatchTheTable() {
    #expect(Copy.footer(state: .result, mode: .edit, focus: .result, insertAvailable: true)
        == "⏎ Replace · ⌘⏎ Insert · ⌘C Copy · esc")
    #expect(Copy.footer(state: .result, mode: .read, focus: .result, insertAvailable: true)
        == "⏎ Copy · ⌘⏎ Insert · ⌘R Regenerate · esc")
    #expect(Copy.footer(state: .result, mode: .read, focus: .result, insertAvailable: false)
        == "⏎ Copy · ⌘R Regenerate · esc")
    #expect(Copy.footer(state: .result, mode: .compose, focus: .result, insertAvailable: true)
        == "⏎ Insert · ⌘C Copy · ⌘R Regenerate · esc")
    #expect(Copy.footer(state: .result, mode: .ask, focus: .result, insertAvailable: false)
        == "⏎ Copy · ⌘R Regenerate · esc")
}

/// Decision 61. The follow-up field holds focus when a turn ends; while it is
/// empty its ⏎ applies the answer, so the footer is the answer's own — the same
/// string as with the answer focused, in every mode.
@Test func anEmptyFollowUpFieldShowsTheAnswersFooter() {
    for mode in Mode.allCases {
        for insertAvailable in [false, true] {
            let field = Copy.footer(state: .result, mode: mode, focus: .field,
                                    insertAvailable: insertAvailable, fieldHasText: false)
            let answer = Copy.footer(state: .result, mode: mode, focus: .result,
                                     insertAvailable: insertAvailable)
            #expect(field == answer, "\(mode), insert \(insertAvailable): \(field ?? "nil")")
        }
    }
    // The documented string, once, so the comparison above is not two empties.
    #expect(Copy.footer(state: .result, mode: .edit, focus: .field, insertAvailable: true, fieldHasText: false)
        == "⏎ Replace · ⌘⏎ Insert · ⌘C Copy · esc")
}

/// …and once something is typed, ⏎ sends it, so the footer says so — keeping
/// ⌘⏎ Insert in view wherever it is live, and ⌘C Copy where it is not.
@Test func aTypedFollowUpFooterSaysReturnSends() {
    let insertable: [(Mode, Bool)] = [(.edit, false), (.compose, false), (.read, true)]
    for (mode, insertAvailable) in insertable {
        #expect(Copy.footer(state: .result, mode: mode, focus: .field,
                            insertAvailable: insertAvailable, fieldHasText: true)
            == "⏎ Send · ⌘⏎ Insert · esc", "\(mode)")
    }
    let notInsertable: [(Mode, Bool)] = [(.read, false), (.ask, true), (.ask, false)]
    for (mode, insertAvailable) in notInsertable {
        #expect(Copy.footer(state: .result, mode: mode, focus: .field,
                            insertAvailable: insertAvailable, fieldHasText: true)
            == "⏎ Send · ⌘C Copy · esc", "\(mode)")
    }
    // A draft left in the field does not change the answer's footer once focus
    // is on the answer: ⏎ there applies.
    #expect(Copy.footer(state: .result, mode: .edit, focus: .result, insertAvailable: true, fieldHasText: true)
        == "⏎ Replace · ⌘⏎ Insert · ⌘C Copy · esc")
    // Streaming keeps its one hint whatever the field holds.
    #expect(Copy.footer(state: .streaming, mode: .edit, focus: .field, insertAvailable: true, fieldHasText: true)
        == "esc Stop")
}

@Test func errorFooterNamesTheButton() {
    #expect(Copy.footer(state: .error, mode: .edit, focus: .button, insertAvailable: false,
                        errorButtonTitle: "Paste") == "⏎ Paste · ⇥ Prompt · esc")
    // An empty field's ⏎ is the button's action, and the footer names it…
    #expect(Copy.footer(state: .error, mode: .edit, focus: .field, insertAvailable: false,
                        errorButtonTitle: "Paste") == "⏎ Paste · ⇧⇥ Back · esc")
    // …until something is typed.
    #expect(Copy.footer(state: .error, mode: .edit, focus: .field, insertAvailable: false,
                        errorButtonTitle: "Paste", fieldHasText: true) == "⏎ Send · ⇧⇥ Back · esc")
    // On a retained answer ⏎ is still the button's, but Tab goes down to the
    // button, not the field (decision 61), so there is no `⇥ Prompt` to offer.
    #expect(Copy.footer(state: .error, mode: .edit, focus: .result, insertAvailable: false,
                        errorButtonTitle: "Paste") == "⏎ Paste · esc")
}

/// Whatever the Error footer says Tab and ⇧Tab do is where the ring sends
/// focus, from every stop, with and without a retained answer. The footer and
/// the ring are written in two files; this is what keeps them one table.
@MainActor
@Test func theErrorFootersTabHintsAreWhereTabGoes() {
    for scenario in [PopoverFixtures.Scenario.errorWithResult, .errorEmpty] {
        let model = PopoverFixtures.model(for: scenario)
        for start in model.focusOrder {
            for typed in ["", "Shorter"] {
                model.focus = start
                model.promptText = typed
                let footer = model.footerText ?? ""
                let label = "\(scenario.rawValue), focus \(start), field \(typed.debugDescription): \(footer)"
                if footer.contains("⇧⇥ Back") {
                    #expect(FocusRing.next(from: start, in: model.focusOrder, forward: false) == .button, "\(label)")
                }
                if footer.contains("⇥ Prompt") {
                    #expect(!footer.contains("⇧⇥ Prompt"))
                    #expect(FocusRing.next(from: start, in: model.focusOrder) == .field, "\(label)")
                }
            }
        }
    }
}

@Test func theCardAndNoticeHaveNoFooter() {
    #expect(Copy.footer(state: .engineMissing, mode: .ask, focus: .button, insertAvailable: false) == nil)
    #expect(Copy.footer(state: .notice, mode: .ask, focus: .field, insertAvailable: false) == nil)
}

// MARK: - Notices (§9.4)

@Test func noticesMatchTheTable() {
    #expect(Copy.notice(.secureInput(appName: "1Password")) == "Secure input is on in 1Password.")
    #expect(Copy.notice(.excludedApp(appName: "Terminal")) == "Glint is off in Terminal.")
    #expect(Copy.notice(.noSelection) == "No text selected — asking without context.")
    #expect(Copy.notice(.unreadableSelection) == "Couldn't read the selection — asking without it.")
    // Only the secure-input notice has a glyph named in DESIGN §4.2.
    #expect(Copy.noticeSymbol(.secureInput(appName: "x")) == "lock.fill")
}

/// M5: a capture that failed is an inline row, like No selection (L11).
@Test func theCaptureFailedNoticeMatchesTheTable() {
    #expect(Copy.notice(.captureFailed) == "Glint couldn't take the screenshot.")
    #expect(Copy.noticeHelp(.captureFailed) == nil)
    #expect(!NoticeKind.captureFailed.holdsWhileHovered)
}

/// M5's screenshot strings (DESIGN §9.3, §10).
@Test func theScreenshotStringsMatchTheTable() {
    #expect(Copy.imageOnlySentPrompt(app: "FL Studio") == "Screenshot of FL Studio")
    #expect(Copy.AXLabel.screenshot(width: 640, height: 400, app: "FL Studio")
        == "Screenshot, 640 by 400, from FL Studio")
    #expect(Copy.AXLabel.removeScreenshot == "Remove")
    #expect(Copy.AXLabel.captureButton == "Take a screenshot")
    #expect(Copy.Skills.none == "No skills")
    #expect(Copy.waitingForLastAnswer == "Waiting for your last answer to finish…")
}

/// `.imagesUnsupported` offers `Send without screenshot` (DESIGN decision
/// L12) — an action that stays in the popover: it neither closes it, as a
/// trip to setup would (taking an unsent screenshot and the draft with it),
/// nor offers the other engine, which is not the problem.
@Test func imagesUnsupportedNeitherDismissesNorOffersTheOtherEngine() {
    for engine in EngineID.allCases {
        for otherReady in [false, true] {
            let row = Copy.error(.engine(kind: .imagesUnsupported, engine: engine, otherEngineReady: otherReady,
                                         providerMessage: nil))
            #expect(row.action == .sendWithoutScreenshot, "\(engine), other ready \(otherReady)")
            #expect(row.actionTitle == "Send without screenshot")
            #expect(row.sentence == "\(Copy.label(engine))'s model can't read images.")
            #expect(!row.action.closesPopover)
            if case .useOtherEngine = row.action { Issue.record("it offered the other engine") }
        }
    }
    #expect(!SessionRules.checksOtherEngineFirst(.imagesUnsupported))
    // The actions that do close the popover are the ones that go to a window.
    #expect(ErrorAction.openScreenshotSetup.closesPopover)
    #expect(ErrorAction.openSetup.closesPopover)
    #expect(!ErrorAction.tryAgain.closesPopover)
}

/// The screenshot was the whole question: there is no turn to send without
/// it, so the row offers what can still answer it — the other engine when it
/// is ready (and its model reads images, `SessionRules.errorSituation`), else
/// setup, as the usage-limit row does (DESIGN §9.4). Never a button that
/// sends nothing (lane A1's report: it sent nothing and moved the caret).
@Test func aScreenshotThatWasTheQuestionOffersWhatCanStillAnswerIt() {
    for engine in EngineID.allCases {
        for otherReady in [false, true] {
            let row = Copy.error(.engine(kind: .imagesUnsupported, engine: engine, otherEngineReady: otherReady,
                                         providerMessage: nil, screenshotWasTheQuestion: true))
            #expect(row.sentence == "\(Copy.label(engine))'s model can't read images.")
            #expect(row.action == (otherReady ? .useOtherEngine(engine.other) : .openSetup),
                    "\(engine), other ready \(otherReady)")
            #expect(row.actionTitle == (otherReady ? "Use \(Copy.label(engine.other)) instead" : "Open setup"))
        }
    }
    // The flag says nothing about any other row.
    for kind in [EngineError.Kind.rateLimit, .timedOut, .invariantFailed, .processDied] {
        #expect(Copy.error(.engine(kind: kind, engine: .claude, otherEngineReady: true, providerMessage: "Limit.",
                                   screenshotWasTheQuestion: true))
            == Copy.error(.engine(kind: kind, engine: .claude, otherEngineReady: true, providerMessage: "Limit.")),
            "\(kind)")
    }
}

/// Which error actions leave the popover, case by case. M4 closed it inline
/// before exactly the ones that go to a window — setup, Settings, the
/// self-test's alert — and the rest stay, where an unsent screenshot and a
/// draft survive them. A self-test that no longer closed would never run:
/// `runExclusively` refuses while a session is open.
@Test func everyErrorActionSaysWhetherItClosesThePopover() {
    let table: [(ErrorAction, Bool)] = [
        (.openSetup, true), (.showInstallHelp, true), (.connect, true),
        (.runSelfTest(.claude), true), (.runSelfTest(.chatgpt), true),
        (.howToUpdate, true), (.openSystemSettings, true), (.openScreenshotSetup, true),
        (.useOtherEngine(.claude), false), (.useOtherEngine(.chatgpt), false),
        (.tryAgain, false), (.copyInstead, false), (.paste, false), (.sendWithoutScreenshot, false),
        // A forgotten turn's row (DESIGN decision 99) closes, as Esc does.
        (.close, true),
    ]
    for (action, closes) in table {
        #expect(action.closesPopover == closes, "\(action)")
    }
}

/// `Send without screenshot` sends the failed turn's own words with its
/// screenshot left out — and nothing when the screenshot was the question:
/// a follow-up never carries the selection, so one sent as a screenshot
/// alone would go out as an empty follow-up, and a first turn would go out
/// as a bare selection with no question (the 2026-10-07 review).
@Test func sendWithoutScreenshotNeedsWordsOfItsOwn() throws {
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00])
    let image = try #require(ImageAttachment(data: png, format: .png, pixelWidth: 4, pixelHeight: 4,
                                             origin: ImageOrigin(appName: "FL Studio", windowTitle: nil)))
    let selection = Selection(text: "Quarterly numbers", range: nil, bounds: nil, isEditable: true, pid: 1,
                              bundleID: "com.apple.mail", windowTitle: nil, boundsSource: .elementFrame,
                              strategyUsed: .axSelectedText)
    func inputs(typed: String) -> TurnInputs {
        TurnInputs(mode: .edit, selection: selection,
                   context: PromptBuilder.Context(appName: "Mail", windowTitle: nil),
                   typedPrompt: typed, images: [image])
    }

    // Words of its own: the same turn, without the image.
    let withWords = try #require(ErrorAction.turnWithoutScreenshot(inputs(typed: "What is wrong here?")))
    #expect(withWords.images.isEmpty)
    #expect(withWords.typedPrompt == "What is wrong here?")
    #expect(withWords.selection == selection)

    // The screenshot alone, over a selection: nothing to send.
    #expect(ErrorAction.turnWithoutScreenshot(inputs(typed: "")) == nil)
    #expect(ErrorAction.turnWithoutScreenshot(inputs(typed: "  \n")) == nil)
}

/// DESIGN §9.4, decided 2026-09-24: the one notice that follows a paste.
@Test func thePasteNoticeMatchesTheTable() {
    let kind = NoticeKind.pasteUnchecked(appName: "Code")
    #expect(Copy.notice(kind) == "Pasted into Code — Glint can't check it there.")
    #expect(Copy.noticeHelp(kind) == "Code doesn't let Glint read back what it pasted, so Glint can't confirm it. "
        + "It most likely worked — if anything looks wrong, ⌘Z in Code undoes it.")
    #expect(Copy.noticeSymbol(kind) == "checkmark.circle.fill")
}

/// The hold follows the explanation: a notice with something to read waits for
/// the pointer, and the secure-input notice still goes in 2.5 s even under it.
@Test func onlyTheNoticeThatExplainsItselfWaitsForThePointer() {
    #expect(NoticeKind.pasteUnchecked(appName: "Code").holdsWhileHovered)
    #expect(!NoticeKind.secureInput(appName: "Terminal").holdsWhileHovered)
    #expect(!NoticeKind.excludedApp(appName: "Terminal").holdsWhileHovered)
}

/// A VoiceOver user cannot reach a notice's hint before it goes, so the
/// explanation is announced with it — and only where there is one.
@Test func thePasteNoticeIsAnnouncedWithItsExplanation() {
    let paste = NoticeKind.pasteUnchecked(appName: "Code")
    #expect(Copy.noticeAnnouncement(paste) == "Pasted into Code — Glint can't check it there. "
        + "Code doesn't let Glint read back what it pasted, so Glint can't confirm it. "
        + "It most likely worked — if anything looks wrong, ⌘Z in Code undoes it.")
    #expect(Copy.noticeAnnouncement(.secureInput(appName: "Terminal")) == "Secure input is on in Terminal.")
}

/// Only the paste notice explains itself: the others have nothing to add.
@Test func noOtherNoticeCarriesAnExplanation() {
    let others: [NoticeKind] = [.secureInput(appName: "x"), .excludedApp(appName: "x"),
                                .noSelection, .unreadableSelection]
    for kind in others {
        #expect(Copy.noticeHelp(kind) == nil, "\(kind) grew a hover explanation")
    }
}

// MARK: - Errors (§9.4)

private func engineError(
    _ kind: EngineError.Kind,
    _ engine: EngineID,
    otherReady: Bool = false,
    message: String? = nil
) -> ErrorPresentation {
    Copy.error(.engine(kind: kind, engine: engine, otherEngineReady: otherReady, providerMessage: message))
}

@Test func engineErrorsMapToOneSentenceAndOneAction() {
    let notInstalled = engineError(.notInstalled, .claude)
    #expect(notInstalled.sentence == "The Claude Code CLI isn't installed.")
    #expect(notInstalled.actionTitle == "Show me how")

    let codexMissing = engineError(.notInstalled, .chatgpt)
    #expect(codexMissing.sentence == "The Codex CLI isn't installed.")

    // Not "isn't installed": the shell that knows the PATH did not answer.
    let shell = engineError(.shellUnavailable, .claude)
    #expect(shell.sentence == "Your login shell didn't answer, so Glint couldn't find the Claude Code CLI.")
    #expect(shell.actionTitle == "Open setup")
    #expect(shell.action == .openSetup)

    let signedOut = engineError(.notSignedIn, .chatgpt)
    #expect(signedOut.sentence == "You're not signed in to ChatGPT.")
    #expect(signedOut.actionTitle == "Connect")

    let invariants = engineError(.invariantFailed, .claude)
    #expect(invariants.sentence == "Claude engine needs attention.")
    #expect(invariants.actionTitle == "Run self-test")
    // It tests the engine the row names, not whichever one is selected.
    #expect(invariants.action == .runSelfTest(.claude))
    #expect(engineError(.busy, .chatgpt).action == .runSelfTest(.chatgpt))

    let drift = engineError(.protocolDrift, .chatgpt)
    #expect(drift.sentence == "ChatGPT engine needs an update.")
    #expect(drift.actionTitle == "How to update")

    // The safety refusal keeps its words; a CLI that changed has its own
    // row (`aChangedCLISaysSoAndOffersWhatWorks`).
    #expect(engineError(.cliChanged, .claude).sentence != invariants.sentence)

    let died = engineError(.processDied, .claude)
    #expect(died.sentence == "The engine stopped before finishing.")
    #expect(died.actionTitle == "Try again")

    let empty = engineError(.emptyResult, .claude)
    #expect(empty.sentence == "The engine returned nothing.")

    let stalled = engineError(.timedOut, .claude)
    #expect(stalled.sentence == "The engine didn't respond.")
}

/// A tool used in a plain answer, and a CLI an organisation manages, each
/// say so in their own words (the resilience design's §5.7) — never "needs
/// attention · Run self-test", never `Try again`, never the updater. The
/// other engine when it is ready, else `Close`: no automatic routing (the
/// owner declined it, 2026-11-26). Mutation: return `.invariantFailed`'s row
/// for either kind — its sentence and action go red.
@Test func aToolInAnAnswerAndAManagedCLIHaveTheirOwnRows() {
    let tool = Copy.error(.engine(kind: .toolInAnswer, engine: .chatgpt, otherEngineReady: true, providerMessage: nil,
                                  canCheckForUpdates: true))
    #expect(tool.sentence
        == "Codex used a tool in a plain answer, so Glint has paused ChatGPT answers until Codex or Glint updates.")
    #expect(tool.actionTitle == "Use Claude instead")
    #expect(tool.action == .useOtherEngine(.claude))
    let toolAlone = Copy.error(.engine(kind: .toolInAnswer, engine: .claude, otherEngineReady: false,
                                       providerMessage: nil))
    #expect(toolAlone.sentence == """
    Claude Code used a tool in a plain answer, so Glint has paused Claude answers until Claude Code or Glint updates.
    """)
    #expect(toolAlone.actionTitle == "Close")
    #expect(toolAlone.action == .close)

    let managed = Copy.error(.engine(kind: .managed, engine: .chatgpt, otherEngineReady: true, providerMessage: nil))
    #expect(managed.sentence == "Your organisation manages Codex on this Mac, so Glint can't use ChatGPT here.")
    #expect(managed.action == .useOtherEngine(.claude))
    #expect(Copy.error(.engine(kind: .managed, engine: .chatgpt, otherEngineReady: false, providerMessage: nil)).action
        == .close)
    for kind in [EngineError.Kind.toolInAnswer, .managed] {
        for ready in [true, false] {
            let row = Copy.error(.engine(kind: kind, engine: .chatgpt, otherEngineReady: ready, providerMessage: nil))
            #expect(row.action != .tryAgain && row.action != .runSelfTest(.chatgpt) && row.action != .howToUpdate)
        }
    }
}

/// A Claude Code that changed in a way this Glint does not know says so, in
/// its own name, and that a Glint update is on its way — never "needs
/// attention" or "How to update", which sent the user to the wrong program
/// (the owner, 2026-11-17; DESIGN decisions 283–284). The action: `Check for
/// updates` where the updater runs; elsewhere the other engine when it is
/// ready, else `Close`. Mutation: offer `Check for updates` whatever the
/// build — the second and third rows go red; drop the sentence's second half
/// — the first does.
@Test func aChangedCLISaysSoAndOffersWhatWorks() {
    let sentence = "Claude Code changed in a way this version of Glint doesn't know yet. A Glint update is on its way."
    let updater = Copy.error(.engine(kind: .cliChanged, engine: .claude, otherEngineReady: true, providerMessage: nil,
                                     canCheckForUpdates: true))
    #expect(updater.sentence == sentence)
    #expect(updater.actionTitle == "Check for updates")
    #expect(updater.action == .checkForUpdates)
    #expect(updater.action.closesPopover && !updater.action.repeatsLastTurn)

    let beta = Copy.error(.engine(kind: .cliChanged, engine: .claude, otherEngineReady: true, providerMessage: nil))
    #expect(beta.sentence == sentence)
    #expect(beta.actionTitle == "Use ChatGPT instead")
    #expect(beta.action == .useOtherEngine(.chatgpt))

    let alone = Copy.error(.engine(kind: .cliChanged, engine: .claude, otherEngineReady: false, providerMessage: nil))
    #expect(alone.sentence == sentence)
    #expect(alone.actionTitle == "Close")
    #expect(alone.action == .close)

    #expect(Copy.error(.engine(kind: .cliChanged, engine: .chatgpt, otherEngineReady: false, providerMessage: nil))
        .sentence == "Codex changed in a way this version of Glint doesn't know yet. A Glint update is on its way.")
    // Only `.cliChanged` reads the updater: no other row changes with it.
    for kind in [EngineError.Kind.invariantFailed, .protocolDrift, .processDied, .rateLimit] {
        let with = Copy.error(.engine(kind: kind, engine: .claude, otherEngineReady: false, providerMessage: nil,
                                      canCheckForUpdates: true))
        #expect(with == engineError(kind, .claude), "\(kind)")
    }
}

@Test func theOtherEngineIsOfferedOnlyWhenItIsReady() {
    let offered = Copy.error(.engine(
        kind: .rateLimit, engine: .claude, otherEngineReady: true,
        providerMessage: "You've hit your limit."
    ))
    #expect(offered.actionTitle == "Use ChatGPT instead")
    #expect(offered.action == .useOtherEngine(.chatgpt))

    let notOffered = Copy.error(.engine(
        kind: .rateLimit, engine: .claude, otherEngineReady: false,
        providerMessage: "You've hit your limit."
    ))
    #expect(notOffered.actionTitle == "Open setup")
    // The sentence is unchanged whether or not the switch is offered.
    #expect(notOffered.sentence == offered.sentence)
}

@Test func theProvidersMessageIsTrimmedToOneSentenceAndOneHundredAndFortyCharacters() {
    let two = Copy.trimmedProviderMessage("You've reached your usage limit. It resets at 6 PM.")
    #expect(two == "You've reached your usage limit.")

    let long = String(repeating: "word ", count: 80)
    let trimmed = Copy.trimmedProviderMessage(long)
    #expect(trimmed.count <= Copy.providerMessageLimit)
    #expect(trimmed.hasSuffix("…"))

    // Newlines collapse rather than producing a multi-line popover.
    #expect(Copy.trimmedProviderMessage("Limit\nreached.") == "Limit reached.")
    // Nothing at all still yields one sentence, never an empty row.
    #expect(!Copy.trimmedProviderMessage(nil).isEmpty)
    #expect(!Copy.trimmedProviderMessage("   ").isEmpty)
}

@Test func theInsertionFailuresHaveTheirOwnSentences() {
    #expect(Copy.error(.selectionChanged).sentence == "The text changed, so Glint didn't replace it.")
    #expect(Copy.error(.selectionChanged).action == .copyInstead)
    #expect(Copy.error(.pasteUnverified).sentence == "Glint couldn't confirm the text was pasted.")
    #expect(Copy.error(.pasteUnverified).action == .paste)
    #expect(Copy.error(.sourceAppDidNotReturn(appName: "Mail")).sentence
        == "Glint didn't paste — Mail didn't come back.")
    #expect(Copy.error(.accessibilityPermissionMissing).sentence
        == "Glint needs Accessibility access to read your selection.")
    #expect(Copy.error(.noEngineConfigured).sentence == "Glint needs a connected AI engine.")
}

@Test func announcementsAreTheSixInTheTable() {
    #expect(Copy.Announcement.responding == "Responding")
    #expect(Copy.Announcement.resultReady == "Result ready")
    #expect(Copy.Announcement.replaced == "Replaced")
    #expect(Copy.Announcement.inserted == "Inserted")
    #expect(Copy.Announcement.copied == "Copied")
}

/// ⌘1–⌘5 left the chips in M10a, so no chip's hint names a command key.
@Test func chipHintsNameNoCommandKeyFromM10a() {
    for index in 0 ... 5 {
        #expect(Copy.AXLabel.chipHint(index: index) == nil)
    }
}

// MARK: - Footer runs (§9.3, "Key glyphs use `type.key`")

@Test func theFooterPartsFlattenToTheFooterString() {
    // The two cannot drift: the string is the parts, joined.
    for state in PopoverState.allCases {
        for mode in Mode.allCases {
            for focus in [FocusTarget.field, .chip(0), .skills, .result, .button] {
                for insertAvailable in [false, true] {
                    for fieldHasText in [false, true] {
                        let string = Copy.footer(state: state, mode: mode, focus: focus,
                                                 insertAvailable: insertAvailable,
                                                 errorButtonTitle: "Paste", fieldHasText: fieldHasText)
                        let parts = Copy.footerParts(state: state, mode: mode, focus: focus,
                                                     insertAvailable: insertAvailable,
                                                     errorButtonTitle: "Paste", fieldHasText: fieldHasText)
                        #expect(parts?.map(\.string).joined() == string,
                                "\(state)/\(mode)/\(focus)/\(fieldHasText) parts do not flatten to the footer")
                    }
                }
            }
        }
    }
}

@Test func onlyKeyGlyphsAreMarkedAsKeys() {
    let parts = Copy.footerParts(state: .result, mode: .edit, focus: .result, insertAvailable: true)
    let keys = parts?.compactMap { part -> String? in
        if case let .key(glyph) = part { return glyph }
        return nil
    }
    #expect(keys == ["⏎", "⌘⏎", "⌘C", "esc"])

    // `answer will Replace` is a statement, not a key hint — it carries no glyph.
    let prompt = Copy.footerParts(state: .prompt, mode: .edit, focus: .field, insertAvailable: false)
    let promptKeys = prompt?.compactMap { part -> String? in
        if case let .key(glyph) = part { return glyph }
        return nil
    }
    #expect(promptKeys == ["⏎", "esc"])
    #expect(prompt?.contains(.text("answer will Replace")) == true)

    // `esc` stands alone in Streaming with `Stop` as its label.
    #expect(Copy.footerParts(state: .streaming, mode: .edit, focus: .result, insertAvailable: false)
        == [.key("esc"), .text(" Stop")])

    // The typed follow-up's footer: `⌘⏎` is a key, `Send` and `Insert` are not.
    let typed = Copy.footerParts(state: .result, mode: .edit, focus: .field,
                                 insertAvailable: true, fieldHasText: true)
    #expect(typed == [.key("⏎"), .text(" Send"), .text(" · "), .key("⌘⏎"), .text(" Insert"),
                      .text(" · "), .key("esc")])
}

@Test func theSentPromptRowHasItsOwnLabel() {
    // Not `Prompt`, which is the field below it (DESIGN §10).
    #expect(Copy.AXLabel.sentPrompt == "Sent prompt")
    #expect(Copy.AXLabel.sentPrompt != Copy.AXLabel.promptField)
}
