//  SendSummaryTests.swift — what the popover says is sent is what is sent
//  (M10a; PLAN §3.1 principle 5; THREAT-MODEL A2, T12, T18, T33, §7).
//
//  `SendSummary` feeds the model & effort list's first line, the memory
//  icon's notes, a sent screenshot in its exchange's line and a continued
//  conversation's `n earlier left out` (the owner's 2026-11-23 calls: no tag
//  in the field). Checked as What's sent is (`ManifestTests
//  .manifestMatchesEnvelopeAndInputs`), against the two oracles that know
//  nothing of how a summary is made: the inputs the turn was built from, and
//  the text the request carries, read back out of it. A summary that drifted
//  from the envelope fails the second; one that drifted from the inputs the
//  first. Every case the redesign names: a first turn, a follow-up, a
//  continued conversation, a dropped memory, a removed screenshot, and
//  nothing selected — whose app and window title still go.

import Foundation
import Testing
@testable import GlintCore

private typealias F = TurnFixture

/// Oracle 2: everything the summary says, read back out of the request it
/// describes and nothing else — the `<selection>` frame's words and
/// characters, the `<context>` element's app and title (sent with every first
/// turn, selection or none), a `<memory>` frame per note, an `<image>`
/// element per screenshot, and the `<earlier>` element's conversation and
/// counts. A follow-up's request opens with the follow-up line and carries
/// none of a first turn's frames.
private func expectSummary(_ summary: SendSummary, describes request: Request,
                           sourceLocation: SourceLocation = #_sourceLocation) throws
{
    try expectSummary(summary, user: request.user, imageCount: request.images.count, sourceLocation: sourceLocation)
}

private func expectSummary(_ summary: SendSummary, describes followUp: FollowUp,
                           sourceLocation: SourceLocation = #_sourceLocation) throws
{
    try expectSummary(summary, user: followUp.user, imageCount: followUp.images.count, sourceLocation: sourceLocation)
}

private func expectSummary(_ summary: SendSummary, user: String, imageCount: Int,
                           sourceLocation: SourceLocation) throws
{
    #expect(summary.isFollowUp == user.hasPrefix(PromptBuilder.followUpLine), sourceLocation: sourceLocation)

    let selection = frames("selection", in: user).first.map(unarmed)
    let context = elements("<context ", in: user).first
    if let source = summary.source {
        if source.hasSelection {
            let sent = try #require(selection, "a count with no selection sent", sourceLocation: sourceLocation)
            #expect(source.characters == sent.count, sourceLocation: sourceLocation)
            #expect(source.words == SendManifest.words(in: sent), sourceLocation: sourceLocation)
            if sent.count > PromptBuilder.selectionCharacterCap - 1, !source.truncated {
                Issue.record("a selection at the cap is not said to be truncated", sourceLocation: sourceLocation)
            }
        } else {
            #expect(selection == nil || selection == "", "a selection sent with no count",
                    sourceLocation: sourceLocation)
        }
        // The app and the window, whatever is selected (THREAT-MODEL A2).
        let sentContext = try #require(context, "a source said with no <context> sent",
                                       sourceLocation: sourceLocation)
        #expect(source.appName == (try attribute("app", of: sentContext)), sourceLocation: sourceLocation)
        #expect(source.windowTitle == (try attribute("title", of: sentContext)), sourceLocation: sourceLocation)
    } else {
        // No source: nothing of the selection, the app or the window goes.
        #expect(selection == nil || selection == "", "a selection sent with no source said",
                sourceLocation: sourceLocation)
        #expect(context == nil, "the app and the window sent with no source said: \(context ?? "")",
                sourceLocation: sourceLocation)
    }

    #expect(summary.memoryIDs.count == elements("<memory ", in: user).count, sourceLocation: sourceLocation)
    let images = try elements("<image ", in: user).map {
        SendManifest.ImageSummary(pixelWidth: try number("width", of: $0), pixelHeight: try number("height", of: $0),
                                  appName: try #require(try attribute("app", of: $0)),
                                  windowTitle: try attribute("title", of: $0))
    }
    #expect(summary.screenshots == images, sourceLocation: sourceLocation)
    #expect(summary.screenshots.count == imageCount, sourceLocation: sourceLocation)

    let earlier = try elements("<earlier ", in: user).first.map { element in
        SendSummary.Continues(title: try #require(try attribute("conversation", of: element)),
                              included: try number("turns", of: element),
                              omitted: try number("omitted", of: element),
                              shortened: try attribute("shortened", of: element) != nil)
    }
    #expect(summary.continues == earlier, sourceLocation: sourceLocation)
}

@Suite("What the popover says is sent")
struct SendSummaryTests {
    /// A first turn with everything the popover says: over the cap, a memory, a
    /// screenshot, a continued conversation. Oracle 1 is the inputs, oracle 2
    /// the request. Mutations: count what was selected rather than what is
    /// sent; drop the window title; say the memories the control shows
    /// rather than the turn's.
    @Test func aFirstTurnsTagsAreTheRequests() throws {
        let selected = String(repeating: "one ", count: 5_100)
        let image = F.image(app: "FL Studio", title: "Mixer", width: 1_280, height: 800)
        let inputs = TurnInputs(mode: .edit, selection: F.selection(selected), context: F.mail,
                                typedPrompt: "warmer", images: [image], earlier: F.continuation,
                                memories: [F.memory()])
        let route = TurnRoute(engine: .chatgpt, model: "gpt-5.5", acceptsImages: true)
        let summary = SendSummary.of(PromptBuilder.manifest(inputs, route: route))

        // Oracle 1: the inputs.
        let source = try #require(summary.source)
        #expect(source.characters == PromptBuilder.selectionCharacterCap)
        #expect(source.words == 5_000, "the words of what is sent, not of what was selected")
        #expect(source.truncated)
        #expect(source.appName == "Mail" && source.windowTitle == "Re: Q3 budget")
        #expect(summary.memoryIDs == [F.memory().id])
        #expect(summary.screenshots.count == 1)
        #expect(summary.continues == .init(title: "Reply to Sam", included: 2, omitted: 1, shortened: false))
        #expect(!summary.isFollowUp)

        // Oracle 2: the envelope.
        try expectSummary(summary, describes: PromptBuilder.request(inputs, route: route))
    }

    /// Nothing selected — Ask, Compose at a caret: no count, but the app and
    /// the window title still go in `<context>`, so they are said (the
    /// review's finding; THREAT-MODEL A2). With and without a title.
    /// Mutation: no source with nothing selected (the seam's first rule) —
    /// the oracle finds a `<context>` sent with nothing said for it.
    @Test func nothingSelectedStillSaysTheAppAndTheWindow() throws {
        for mode in [Mode.ask, .compose] {
            for title in ["Downloads", nil] {
                let inputs = TurnInputs(mode: mode, selection: F.selection("", title: title),
                                        context: .init(appName: "Finder", windowTitle: title),
                                        typedPrompt: "What day is it in Tokyo?")
                let summary = SendSummary.of(PromptBuilder.manifest(inputs, route: F.claude))
                // Oracle 2 first, so the envelope alone catches a source left
                // unsaid.
                try expectSummary(summary, describes: PromptBuilder.request(inputs, route: F.claude))
                let source = try #require(summary.source, "\(mode)")
                #expect(!source.hasSelection && source.words == 0, "\(mode)")
                #expect(source.appName == "Finder" && source.windowTitle == title, "\(mode)")
                #expect(!summary.isEmpty, "\(mode)")
            }
        }
    }

    /// A follow-up sends only the words and any screenshot, so the summary
    /// says the screenshot alone — no source, memory or continued
    /// conversation, which would say the selection goes again. Mutation: a
    /// follow-up summarised as a first turn.
    @Test func aFollowUpTagsOnlyItsScreenshot() throws {
        let image = F.image()
        for images in [[image], []] {
            let manifest = PromptBuilder.manifest(followUp: "warmer", images: images, route: F.claude, mode: .edit,
                                                  appName: "Mail")
            let summary = SendSummary.of(manifest)
            #expect(summary.isFollowUp)
            #expect(summary.source == nil && summary.memoryIDs.isEmpty && summary.continues == nil)
            #expect(summary.screenshots.count == images.count)
            try expectSummary(summary, describes: PromptBuilder.followUp(prompt: "warmer", images: images))
        }
    }

    /// A dropped memory is in no summary and no frame: the turn is built
    /// without it, and the summary is that turn's. Mutation: the summary keeps the
    /// memories shown before the drop.
    @Test func aDroppedMemoryIsNeitherTaggedNorSent() throws {
        let kept = F.memory()
        let dropped = F.memory(id: "9A1B2C3D-0000-4000-8000-000000000002", title: "Dropped", text: "QX-DROPPED")
        let before = TurnInputs(mode: .edit, selection: F.selection("See you then."), context: F.mail,
                                typedPrompt: "Shorter", memories: [kept, dropped])
        var after = before
        after.memories = [kept]
        let summary = SendSummary.of(PromptBuilder.manifest(after, route: F.claude))
        #expect(summary.memoryIDs == [kept.id])
        let request = PromptBuilder.request(after, route: F.claude)
        #expect(!request.user.contains("QX-DROPPED"))
        try expectSummary(summary, describes: request)
        #expect(SendSummary.of(PromptBuilder.manifest(before, route: F.claude)).memoryIDs.count == 2)
    }

    /// A removed screenshot is in no summary and no image: the same, for T18.
    @Test func aRemovedScreenshotIsNeitherTaggedNorSent() throws {
        var inputs = TurnInputs(mode: .read, selection: F.selection("Login fails."), context: F.mail,
                                typedPrompt: "What is wrong?", images: [F.image()])
        #expect(SendSummary.of(PromptBuilder.manifest(inputs, route: F.claude)).screenshots.count == 1)
        inputs.images = []
        let summary = SendSummary.of(PromptBuilder.manifest(inputs, route: F.claude))
        #expect(summary.screenshots.isEmpty)
        let request = PromptBuilder.request(inputs, route: F.claude)
        #expect(request.images.isEmpty)
        try expectSummary(summary, describes: request)
    }

    /// A continued conversation is named and what was left out counted, as
    /// the `<earlier>` element does. Mutation: the included count in
    /// place of the omitted one.
    @Test func aContinuedConversationIsTagged() throws {
        let inputs = TurnInputs(mode: .edit, selection: F.selection("See you then."), context: F.mail,
                                typedPrompt: "warmer", earlier: F.continuation)
        let summary = SendSummary.of(PromptBuilder.manifest(inputs, route: F.claude))
        let continues = try #require(summary.continues)
        #expect(continues.title == "Reply to Sam")
        #expect(continues.omitted == 1 && continues.included == 2)
        try expectSummary(summary, describes: PromptBuilder.request(inputs, route: F.claude))
    }

    /// Counts and names only: no word of the selection, a note or the
    /// typed words is in the value, which the popover draws and VoiceOver
    /// reads.
    @Test func theTagsHoldNoContent() {
        let inputs = TurnInputs(mode: .edit, selection: F.selection("QX-SELECTED words"), context: F.mail,
                                typedPrompt: "QX-TYPED", memories: [F.memory(title: "QX-TITLE", text: "QX-NOTE")])
        let described = String(describing: SendSummary.of(PromptBuilder.manifest(inputs, route: F.claude)))
        for content in ["QX-SELECTED", "QX-TYPED", "QX-TITLE", "QX-NOTE"] {
            #expect(!described.contains(content), "the summary holds \(content)")
        }
    }
}
