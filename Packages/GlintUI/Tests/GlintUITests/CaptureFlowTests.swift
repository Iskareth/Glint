//  CaptureFlowTests.swift — the screenshot's state and the capture's endings
//  as a value (`CaptureFlow`): what `CaptureWiring` [App] runs and cannot
//  test itself (CLAUDE.md pattern 2).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// A PNG's signature is all `ImageAttachment` checks of its bytes.
private func screenshot(_ app: String = "FL Studio") -> ImageAttachment? {
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00])
    return ImageAttachment(data: png, format: .png, pixelWidth: 4, pixelHeight: 4,
                           origin: ImageOrigin(appName: app, windowTitle: nil))
}

/// A capture's ticket, or the test stops.
private func start(_ flow: inout CaptureFlow, _ entry: CaptureFlow.Entry,
                   in context: CaptureFlow.Context) throws -> CaptureFlow.Ticket
{
    let ticket = flow.begin(entry, in: context, acceptsImages: true)
    return try #require(ticket)
}

/// A flow holding one capture from the popover, unsent.
private func flowWithCapture(_ image: ImageAttachment) throws -> CaptureFlow {
    var flow = CaptureFlow()
    let ticket = try start(&flow, .button, in: .panel(.prompt))
    let ending = flow.finish(ticket, with: .captured(image))
    #expect(ending == .reshow(failed: false))
    return flow
}

// MARK: - The attachment

@Test func secondCaptureReplaces() throws {
    let first = try #require(screenshot("FL Studio"))
    let second = try #require(screenshot("DaVinci Resolve"))
    var flow = try flowWithCapture(first)
    #expect(flow.pendingImages == [first])

    let ticket = try start(&flow, .button, in: .panel(.prompt))
    let ending = flow.finish(ticket, with: .captured(second))
    #expect(ending == .reshow(failed: false))
    #expect(flow.pendingImages == [second])
    #expect(flow.attachment == AttachmentSummary(image: second, isSent: false))

    // A sent screenshot is replaced too, and the new one is unsent.
    flow.didSend()
    let third = try #require(screenshot("Logic Pro"))
    let again = try start(&flow, .button, in: .panel(.result))
    _ = flow.finish(again, with: .captured(third))
    #expect(flow.pendingImages == [third])
}

@Test func sentImageIsNotPendingAgain() throws {
    let image = try #require(screenshot())
    var flow = try flowWithCapture(image)
    flow.didSend()
    #expect(flow.pendingImages.isEmpty)
    // The thumbnail remains: the screenshot is part of the conversation.
    #expect(flow.attachment == AttachmentSummary(image: image, isSent: true))
    flow.didSend()
    #expect(flow.pendingImages.isEmpty)
    // A capture that fails or is cancelled leaves it as it was.
    let ticket = try start(&flow, .button, in: .panel(.result))
    _ = flow.finish(ticket, with: .failed)
    #expect(flow.pendingImages.isEmpty)
    #expect(flow.attachment?.isSent == true)
}

@Test func removeOnlyWhileUnsent() throws {
    let image = try #require(screenshot())
    var flow = try flowWithCapture(image)
    let removed = flow.remove()
    #expect(removed)
    #expect(flow.attachment == nil)
    #expect(flow.pendingImages.isEmpty)
    let removedTwice = flow.remove()
    #expect(!removedTwice)

    flow = try flowWithCapture(image)
    flow.didSend()
    let removedSent = flow.remove()
    #expect(!removedSent)
    #expect(flow.attachment == AttachmentSummary(image: image, isSent: true))
}

@Test func theSessionEndingDropsTheScreenshot() throws {
    var flow = try flowWithCapture(#require(screenshot()))
    flow.sessionEnded()
    #expect(flow.attachment == nil)
    #expect(flow.pendingImages.isEmpty)
}

// MARK: - Starting

@Test func theButtonStartsOnlyFromPromptResultOrError() {
    for state in PopoverState.allCases {
        let allowed = state == .prompt || state == .result || state == .error
        let entry = CaptureFlow.entry(for: .button, in: .panel(state), acceptsImages: true)
        #expect((entry == .button) == allowed, "\(state)")
    }
    #expect(CaptureFlow.entry(for: .button, in: .idle, acceptsImages: true) == nil)
    #expect(CaptureFlow.entry(for: .button, in: .spark, acceptsImages: true) == nil)
    #expect(CaptureFlow.entry(for: .button, in: .busy, acceptsImages: true) == nil)
}

/// The shortcut is the capture-first path from idle or the spark, the button
/// with the popover open, and nothing while anything else runs.
@Test func theShortcutStartsFromIdleOrTheSpark() {
    #expect(CaptureFlow.entry(for: .shortcut, in: .idle, acceptsImages: true) == .shortcut)
    #expect(CaptureFlow.entry(for: .shortcut, in: .spark, acceptsImages: true) == .shortcut)
    #expect(CaptureFlow.entry(for: .shortcut, in: .panel(.result), acceptsImages: true) == .button)
    #expect(CaptureFlow.entry(for: .shortcut, in: .panel(.streaming), acceptsImages: true) == nil)
    #expect(CaptureFlow.entry(for: .shortcut, in: .panel(.notice), acceptsImages: true) == nil)
    #expect(CaptureFlow.entry(for: .shortcut, in: .busy, acceptsImages: true) == nil)
}

/// One capture at a time, here as in the capturer.
@Test func aSecondCaptureCannotStartWhileOneRuns() throws {
    var flow = CaptureFlow()
    let ticket = try start(&flow, .button, in: .panel(.prompt))
    #expect(flow.isCapturing)
    let second = flow.begin(.button, in: .panel(.prompt), acceptsImages: true)
    #expect(second == nil)
    _ = flow.finish(ticket, with: .cancelled)
    #expect(!flow.isCapturing)
    let next = flow.begin(.button, in: .panel(.prompt), acceptsImages: true)
    #expect(next != nil)
}

// MARK: - Ending

/// The invocation shortcut during a capture ends it at once; the overlay's or
/// the system's word for it afterwards is dropped.
@Test func hotkeyCancels() throws {
    let image = try #require(screenshot())
    var flow = CaptureFlow()
    let ticket = try start(&flow, .button, in: .panel(.result))
    let cancelled = flow.cancel()
    #expect(cancelled == .reshow(failed: false))
    #expect(!flow.isCapturing)
    // The capture the system finished after the press does not attach.
    let late = flow.finish(ticket, with: .captured(image))
    #expect(late == nil)
    #expect(flow.attachment == nil)
    let again = flow.cancel()
    #expect(again == nil)

    // From the shortcut, a cancel shows nothing.
    let shortcut = try start(&flow, .shortcut, in: .idle)
    let quiet = flow.cancel()
    #expect(quiet == .endQuietly)
    let lateShortcut = flow.finish(shortcut, with: .captured(image))
    #expect(lateShortcut == nil)
    #expect(flow.attachment == nil)
}

/// From the popover every outcome shows it again; only a failure adds the row.
@Test func everyButtonOutcomeShowsThePopoverAgain() throws {
    let image = try #require(screenshot())
    var flow = CaptureFlow()
    for (outcome, expected) in [(CaptureFlow.Outcome.captured(image), CaptureFlow.Ending.reshow(failed: false)),
                                (.cancelled, .reshow(failed: false)), (.failed, .reshow(failed: true))]
    {
        let ticket = try start(&flow, .button, in: .panel(.error))
        let ending = flow.finish(ticket, with: outcome)
        #expect(ending == expected)
    }
}

/// The capture-first path opens Ask with a drawn capture, says so when it
/// failed, and shows nothing when it was cancelled.
@Test func theShortcutOpensAskOrEndsQuietly() throws {
    let image = try #require(screenshot())
    var flow = CaptureFlow()
    var ticket = try start(&flow, .shortcut, in: .spark)
    let drawnEnding = flow.finish(ticket, with: .captured(image))
    #expect(drawnEnding == .openAsk(failed: false))
    #expect(flow.pendingImages == [image])

    flow.sessionEnded()
    ticket = try start(&flow, .shortcut, in: .idle)
    let failedEnding = flow.finish(ticket, with: .failed)
    #expect(failedEnding == .openAsk(failed: true))
    #expect(flow.pendingImages.isEmpty)

    ticket = try start(&flow, .shortcut, in: .idle)
    let cancelledEnding = flow.finish(ticket, with: .cancelled)
    #expect(cancelledEnding == .endQuietly)
}

/// A capture still running when the session ends finishes into nothing.
@Test func aCaptureOutlivingItsSessionIsDropped() throws {
    let image = try #require(screenshot())
    var flow = CaptureFlow()
    let ticket = try start(&flow, .button, in: .panel(.prompt))
    flow.sessionEnded()
    let late = flow.finish(ticket, with: .captured(image))
    #expect(late == nil)
    #expect(flow.attachment == nil)
}

@Test func theCaptureFailedRowComesAndGoes() {
    #expect(CaptureFlow.notice(after: true, current: nil) == .captureFailed)
    #expect(CaptureFlow.notice(after: true, current: .noSelection) == .captureFailed)
    #expect(CaptureFlow.notice(after: false, current: .captureFailed) == nil)
    #expect(CaptureFlow.notice(after: false, current: .noSelection) == .noSelection)
    #expect(CaptureFlow.notice(after: false, current: nil) == nil)
}

// MARK: - After the model refused the screenshot

/// DESIGN decision 103. A turn refused `.imagesUnsupported` carried the
/// screenshot, so it was marked sent — and it stays sent: ⏎ in the empty field
/// is then the error row's `Send without screenshot`. Pending again, ⏎ would
/// send the same image to the same model (decision 75) and the one way past
/// the error would need Tab or a click.
@MainActor
@Test func afterARefusedImageTurnReturnSendsWithoutTheScreenshot() throws {
    let image = try #require(screenshot())
    var flow = try flowWithCapture(image)
    // The turn carried it (`AttachmentSummary.turnSendsPending`)…
    #expect(AttachmentSummary.turnSendsPending(turnImages: [image], pending: flow.pendingImages))
    flow.didSend()

    // …and the model could not read it.
    let session = SessionModel()
    session.beginPrompt(mode: .ask, summary: nil, chips: [], skillNames: [],
                        insertAvailable: false, attachment: flow.attachment)
    session.showError(.engine(kind: .imagesUnsupported, engine: .chatgpt, otherEngineReady: true,
                              providerMessage: nil))
    session.focus = .field
    #expect(session.error?.action == .sendWithoutScreenshot)
    #expect(!session.hasUnsentAttachment)
    #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: session.keyContext) == .runErrorAction)
    #expect(session.footerText?.contains("Send without screenshot") == true)
}

// MARK: - After the session

/// The popover's copy of an ended session's screenshot goes only while
/// nothing shows the session model. In any other phase a newer session has
/// set it, or is setting it — and wiping that one would hide a screenshot
/// its next turn still sends.
@Test func theShownScreenshotGoesOnlyWhileNothingShowsIt() {
    #expect(CaptureFlow.mayReleaseShownScreenshot(in: .idle))
    #expect(CaptureFlow.mayReleaseShownScreenshot(in: .spark))
    #expect(!CaptureFlow.mayReleaseShownScreenshot(in: .busy))
    for state in PopoverState.allCases {
        #expect(!CaptureFlow.mayReleaseShownScreenshot(in: .panel(state)), "\(state)")
    }
}

/// The popover's copy of an ended session's screenshot goes only once the
/// popover has faded out — sooner, the fading panel would lose its preview
/// row and its `Screenshot of …` mid-fade — and soon after, so up to 3.5 MB
/// is not kept for nothing (lane D's review finding 1; the lead's note that
/// the App's timer was untested). Mutations: release at once; wait a whole
/// second.
@Test func theShownScreenshotIsReleasedJustAfterTheFade() {
    let fade = Duration.milliseconds(Int((Tokens.Motion.fadeDuration * 1_000).rounded(.up)))
    #expect(CaptureFlow.shownScreenshotReleaseDelay > fade)
    #expect(CaptureFlow.shownScreenshotReleaseDelay <= fade + .milliseconds(250))
}

/// The capture button is hidden when the route's model cannot read images
/// (§16.1.6), and the shortcut that acts as it must not start one either; nor
/// may the capture-first path, whose screenshot could only end in
/// `.imagesUnsupported`.
@Test func nothingStartsForAModelThatCannotReadImages() {
    for entry in [CaptureFlow.Entry.button, .shortcut] {
        for context in [CaptureFlow.Context.idle, .spark, .panel(.prompt), .panel(.result), .panel(.error)] {
            #expect(CaptureFlow.entry(for: entry, in: context, acceptsImages: false) == nil, "\(entry) \(context)")
        }
    }
    var flow = CaptureFlow()
    let refused = flow.begin(.shortcut, in: .idle, acceptsImages: false)
    #expect(refused == nil)
    #expect(!flow.isCapturing)
    let fromPanel = flow.begin(.button, in: .panel(.result), acceptsImages: false)
    #expect(fromPanel == nil)
    #expect(!flow.isCapturing)
}
