//  ConversationViewTests.swift — the conversation as exchanges on screen,
//  the pin in the corner, Glint's text size and Settings › Appearance
//  (M10a lane P2; DESIGN decisions 323–328; THREAT-MODEL T17).
//
//  The conversation picker's and the sent-prompt row's rules, moved: what
//  was asked is on screen above its answer, the keys act on the latest
//  exchange only, a recalled conversation opens whole and can be applied
//  only as a recalled answer could, and nothing pins without Pin.

import AppKit
import Foundation
@testable import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

private func png() -> Data {
    Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 0x2A, count: 56)
}

private func screenshot(app: String = "FL Studio") -> AttachmentSummary {
    // A test fixture: the inputs are within every limit.
    AttachmentSummary(image: ImageAttachment(data: png(), format: .png, pixelWidth: 640, pixelHeight: 400,
                                             origin: ImageOrigin(appName: app, windowTitle: "Mixer"))!,
                      isSent: false)
}

/// What a turn carrying `attachment` sends, as its manifest says it
/// (`SendSummary.screenshots`): the exchange's record of what went.
private func sends(_ attachment: AttachmentSummary) -> SendSummary {
    SendSummary(source: nil, memoryIDs: [], screenshots: [
        SendManifest.ImageSummary(pixelWidth: attachment.pixelWidth, pixelHeight: attachment.pixelHeight,
                                  appName: attachment.appName, windowTitle: attachment.windowTitle),
    ], continues: nil, isFollowUp: false)
}

// MARK: - What each exchange says

@Suite("The conversation's exchanges")
struct ConversationExchangeTests {
    @Test func theYouLineIsWhatWasSentOnOneLine() {
        let exchange = Exchange(id: 1, prompt: "Make it\n  shorter\tplease", engineNote: " · ChatGPT")
        #expect(ConversationViewRules.youLine(exchange) == "Make it shorter please · ChatGPT")
        #expect(ConversationViewRules.youLine(Exchange(id: 2, prompt: "  \n ")) == nil)
    }

    /// `2 earlier left out`, and only when something was.
    @Test func aContinuedConversationSaysWhatItLeftOut() {
        #expect(ConversationViewRules.earlierLine(.init(title: "Q3", included: 2, omitted: 2, shortened: false))
            == "2 earlier left out")
        #expect(ConversationViewRules.earlierLine(.init(title: "Q3", included: 2, omitted: 1, shortened: true))
            == "1 earlier left out · last turn shortened")
        #expect(ConversationViewRules.earlierLine(.init(title: "Q3", included: 3, omitted: 0, shortened: false))
            == nil)
        #expect(ConversationViewRules.earlierLine(nil) == nil)
    }

    /// `Latest ↓` only when scrolled away, and only with an earlier
    /// exchange to have scrolled to; earlier ones faded until then.
    @Test func latestIsOfferedOnlyWhenScrolledAway() {
        let away = ConversationViewRules.latestButtonThreshold + 1
        #expect(ConversationViewRules.showsLatestButton(distance: away, exchangeCount: 2))
        #expect(ConversationViewRules.showsLatestButton(distance: -away, exchangeCount: 2))
        #expect(!ConversationViewRules.showsLatestButton(distance: 3, exchangeCount: 2))
        #expect(!ConversationViewRules.showsLatestButton(distance: away, exchangeCount: 1))
        #expect(ConversationViewRules.opacity(isLatest: true, scrolledToEarlier: false) == 1)
        #expect(ConversationViewRules.opacity(isLatest: false, scrolledToEarlier: false)
            == ConversationViewRules.fadedOpacity)
        #expect(ConversationViewRules.opacity(isLatest: false, scrolledToEarlier: true) == 1)
    }

    /// Two turns: the first becomes an earlier exchange with the text it
    /// finished with; the latest's answer is the live store; the keys act on
    /// the latest only. A repeat takes the latest's place, screenshot and all.
    @MainActor
    @Test func everyExchangeStaysAndTheKeysActOnTheLatest() {
        let model = SessionModel()
        model.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: [], insertAvailable: true)
        model.beginStreaming(sentPrompt: "Shorter", sends: sends(screenshot()), screenshot: screenshot())
        model.appendDelta("One.")
        model.finishTurn()
        model.beginStreaming(sentPrompt: "Warmer")
        model.appendDelta("Two!")
        model.finishTurn()
        #expect(model.exchanges.map(\.prompt) == ["Shorter", "Warmer"])
        #expect(model.exchanges[0].answer == "One.")
        #expect(model.exchanges[1].answer == "", "the latest's answer is the live store's")
        #expect(model.result.text == "Two!")
        #expect(model.exchangeScreenshots[model.exchanges[0].id]?.isSent == true)
        #expect(model.exchangeScreenshots[model.exchanges[1].id] == nil)
        for action: PopoverKeyAction in [.primaryAction, .copy, .regenerate, .insert] {
            #expect(model.exchangeActedOn(by: action)?.id == model.exchanges.last?.id, "\(action)")
        }
        let latest = model.exchanges[1].id
        model.repeatingLatest {
            model.beginStreaming(sentPrompt: "Warmer", sends: sends(screenshot()), screenshot: screenshot())
        }
        #expect(model.exchanges.count == 2, "a repeat replaces the latest")
        #expect(model.exchangeScreenshots[model.exchanges[1].id] != nil)
        #expect(model.exchanges[1].id == latest)
    }

    /// T18: what the `YOU` line draws as sent is what the turn's manifest
    /// says went (`Exchange.screenshots`), its pixels only beside it — an
    /// image handed in for a turn whose manifest names none is not drawn,
    /// and the drawn one says the manifest's size, app and window.
    /// Mutation: keep the pixels whatever `sends` says.
    @MainActor
    @Test func aThumbnailIsDrawnOnlyForAScreenshotTheManifestSaysWent() throws {
        let model = SessionModel()
        model.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: [], insertAvailable: true)
        let none = SendSummary(source: nil, memoryIDs: [], screenshots: [], continues: nil, isFollowUp: false)
        model.beginStreaming(sentPrompt: "No image went", sends: none, screenshot: screenshot())
        let first = try #require(model.exchanges.last)
        #expect(first.screenshots.isEmpty)
        #expect(model.exchangeScreenshots[first.id] == nil, "no pixels for a screenshot that did not go")
        #expect(ConversationViewRules.sentScreenshot(of: first, in: model) == nil)
        model.finishTurn()
        model.beginStreaming(sentPrompt: "This one did", sends: sends(screenshot()), screenshot: screenshot())
        let second = try #require(model.exchanges.last)
        let drawn = try #require(ConversationViewRules.sentScreenshot(of: second, in: model))
        #expect(drawn.sent == second.screenshots.first)
        #expect(Copy.SentScreenshot.detail(drawn.sent) == "640 × 400 of FL Studio — 'Mixer'")
        model.toggleEnlargedScreenshot(first.id)
        #expect(model.enlargedScreenshot == nil, "nothing to enlarge where none went")
    }

    /// ␣ or a click shows a sent screenshot larger and small again; the key
    /// reaches the latest one that carried one; none to enlarge, nothing.
    @MainActor
    @Test func aSentScreenshotEnlargesAndShrinks() {
        let model = SessionModel()
        model.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: [], insertAvailable: true)
        model.toggleEnlargedScreenshot()
        #expect(model.enlargedScreenshot == nil)
        model.beginStreaming(sentPrompt: "What is this?", sends: sends(screenshot()), screenshot: screenshot())
        model.finishTurn()
        model.beginStreaming(sentPrompt: "And this?")
        let first = model.exchanges[0].id
        model.toggleEnlargedScreenshot()
        #expect(model.enlargedScreenshot == first)
        model.toggleEnlargedScreenshot(first)
        #expect(model.enlargedScreenshot == nil)
        model.toggleEnlargedScreenshot(model.exchanges[1].id)
        #expect(model.enlargedScreenshot == nil, "an exchange with no screenshot enlarges nothing")
        model.toggleEnlargedScreenshot(first)
        model.beginStreaming(sentPrompt: "Next")
        #expect(model.enlargedScreenshot == nil, "a new exchange shows it small again")
    }

    /// The line `2 earlier left out` is kept from the turn that continued
    /// the conversation — whose manifest said so — after its answer, when the
    /// next turn's manifest is a follow-up's.
    @MainActor
    @Test func whatTheReplayLeftOutStaysAtTheTop() {
        let model = SessionModel()
        model.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: [], insertAvailable: true)
        let route = TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)
        let earlier = EarlierTurns(conversationTitle: "Q3", turns: [
            EarlierTurn(app: "Mail", mode: .edit, windowTitle: nil, selection: "", asked: "a", answered: "b",
                        outcome: .complete, screenshots: []),
        ], omitted: 2, shortened: nil, characters: 2)
        let inputs = TurnInputs(mode: .edit,
                                selection: Selection(text: "", range: nil, bounds: nil, isEditable: true, pid: 1,
                                                     bundleID: "com.apple.mail", windowTitle: nil,
                                                     boundsSource: .selectionBounds, strategyUsed: .axSelectedText),
                                context: .init(appName: "Mail", windowTitle: ""), typedPrompt: "go on",
                                earlier: earlier)
        model.manifest = PromptBuilder.manifest(inputs, route: route)
        model.beginStreaming(sentPrompt: "go on")
        model.manifest = PromptBuilder.manifest(followUp: "", images: [], route: route, mode: .edit, appName: "Mail")
        model.finishTurn()
        #expect(model.sendSummary?.continues == nil)
        #expect(model.exchanges.first?.earlier == SendSummary.Continues(title: "Q3", included: 1, omitted: 2,
                                                                       shortened: false))
        #expect(model.earlierLeftOutLine == "2 earlier left out")
        #expect(ConversationViewRules.earlierLine(model.exchanges.first?.earlier) == "2 earlier left out")
        model.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: [], insertAvailable: true)
        #expect(model.earlierLeftOutLine == nil, "a new popover starts clean")
    }
}

// MARK: - A conversation opened whole (§3.10)

/// What a reply to `turns` replays, leaving `omitted` of them out.
private func continuing(omitted: Int) -> SendManifest {
    let earlier = EarlierTurns(conversationTitle: "Q3", turns: [
        EarlierTurn(app: "Mail", mode: .edit, windowTitle: nil, selection: "", asked: "a", answered: "b",
                    outcome: .complete, screenshots: []),
    ], omitted: omitted, shortened: nil, characters: 2)
    let inputs = TurnInputs(mode: .ask,
                            selection: Selection(text: "", range: nil, bounds: nil, isEditable: true, pid: 1,
                                                 bundleID: "com.apple.mail", windowTitle: nil,
                                                 boundsSource: .selectionBounds, strategyUsed: .axSelectedText),
                            context: .init(appName: "Mail", windowTitle: ""), typedPrompt: "go on", earlier: earlier)
    return PromptBuilder.manifest(inputs, route: TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true))
}

@Suite("A past conversation, opened whole")
struct RecalledConversationTests {
    /// Every turn is an exchange, the last one's answer in the store, as a
    /// recalled answer's was: ⏎ applies only what may be applied, there is
    /// nothing to regenerate, and the keys act on the latest. Mutation: open
    /// only the last turn (`beginRecalledResult` alone).
    @MainActor
    @Test func everyTurnIsOnScreenAndTheLastIsTheRecalledAnswer() {
        let model = SessionModel()
        model.beginPrompt(mode: .ask, summary: nil, chips: [], skillNames: [], insertAvailable: false)
        model.beginRecalledConversation([
            RecalledTurn(prompt: "Plan a trip", answer: "Go to Lund.", finished: true),
            RecalledTurn(prompt: "Shorter", answer: "Lund.", finished: true),
            RecalledTurn(prompt: "In Swedish", answer: "Lund", finished: false),
        ], applicable: false)
        #expect(model.state == .result)
        #expect(model.exchanges.map(\.prompt) == ["Plan a trip", "Shorter", "In Swedish"])
        #expect(model.exchanges.map(\.answer) == ["Go to Lund.", "Lund.", ""])
        #expect(model.exchanges.allSatisfy { $0.isRecalled })
        #expect(model.exchanges.last?.outcome == .failed)
        #expect(model.result.text == "Lund")
        #expect(model.sentPrompt == "In Swedish")
        #expect(!model.canRegenerate)
        #expect(!model.resultIsApplicable, "one that did not finish is view-only, as a recalled answer is")
        #expect(model.exchangeActedOn(by: .primaryAction)?.prompt == "In Swedish")
        #expect(model.exchangeScreenshots.isEmpty)
    }

    /// A conversation opened whole and replied to: the reply replays its
    /// turns, and what that replay left out is said atop the conversation —
    /// before ⏎, as what the reply would leave out, and after, kept from the
    /// exchange that replayed. Mutation: read only the first exchange's
    /// replay (the seam's first rule), which a recalled conversation never
    /// has.
    @MainActor
    @Test func aReplyToAnOpenedConversationSaysWhatItsReplayLeftOut() {
        let model = SessionModel()
        model.beginPrompt(mode: .ask, summary: nil, chips: [], skillNames: [], insertAvailable: false)
        model.beginRecalledConversation([
            RecalledTurn(prompt: "Plan a trip", answer: "Go to Lund.", finished: true),
            RecalledTurn(prompt: "Shorter", answer: "Lund.", finished: true),
        ], applicable: true)
        #expect(model.earlierLeftOutLine == nil, "nothing replayed, nothing to say")
        model.manifest = continuing(omitted: 2)
        #expect(model.earlierLeftOutLine == "2 earlier left out", "what ⏎ would leave out, before it")
        model.beginStreaming(sentPrompt: "go on")
        model.manifest = PromptBuilder.manifest(followUp: "", images: [], route: TurnRoute(engine: .claude,
                                                model: "sonnet", acceptsImages: true), mode: .ask, appName: "Mail")
        model.finishTurn()
        #expect(model.exchanges.count == 3)
        #expect(model.exchanges.first?.earlier == nil && model.exchanges.last?.earlier != nil)
        #expect(model.earlierLeftOutLine == "2 earlier left out", "kept from the exchange that replayed")
        model.beginStreaming(sentPrompt: "and again")
        model.finishTurn()
        #expect(model.earlierLeftOutLine == "2 earlier left out", "a follow-up keeps it")
    }

    @MainActor
    @Test func nothingToOpenChangesNothing() {
        let model = SessionModel()
        model.beginPrompt(mode: .ask, summary: nil, chips: [], skillNames: [], insertAvailable: false)
        model.beginRecalledConversation([], applicable: true)
        #expect(model.state == .prompt)
        #expect(model.exchanges.isEmpty)
    }
}

// MARK: - Pin in the corner (T17)

@Suite("Pin in the card's corner")
struct PinCornerTests {
    /// The corner shows Pin or the pinned mark for the pin toggle only —
    /// never for the Prompt picker — and the mark does nothing while a turn
    /// streams (unpinning forgets, which would stop it).
    @Test func theCornerFollowsThePinToggle() {
        let pin = ConversationControlState(title: "Pin", kind: .pin(isPinned: false), accessibilityLabel: "")
        let pinned = ConversationControlState(title: "Pinned", kind: .pin(isPinned: true), accessibilityLabel: "")
        let picker = ConversationControlState(title: "New conversation", kind: .picker, accessibilityLabel: "")
        #expect(PinCorner.state(pin, in: .result) == .pin)
        #expect(PinCorner.state(pin, in: .streaming) == .pin)
        #expect(PinCorner.state(pinned, in: .result) == .pinned)
        #expect(PinCorner.state(pinned, in: .streaming) == .pinnedBusy)
        #expect(PinCorner.state(picker, in: .prompt) == nil)
        #expect(PinCorner.state(nil, in: .result) == nil)
        #expect(PinCorner.pinnedBusy.isEnabled == false)
        #expect(PinCorner.pin.title == Copy.Pin.pin)
        #expect(PinCorner.pinned.title == Copy.Pin.pinnedMark)
    }

    /// Nothing pins without the press: opening a conversation whole, every
    /// turn, a finished answer — none of them leaves the session pinned or
    /// asks for a pin. Only `.openConversationControl` — Pin's press — does.
    @MainActor
    @Test func nothingPinsWithoutPin() {
        var pins = 0
        let model = SessionModel(callbacks: PopoverCallbacks(openConversationControl: { pins += 1 }))
        let router = PopoverKeyRouter(model: model)
        model.beginPrompt(mode: .ask, summary: nil, chips: [], skillNames: [], insertAvailable: false)
        model.beginRecalledConversation([RecalledTurn(prompt: "a", answer: "b", finished: true)], applicable: true)
        model.beginStreaming(sentPrompt: "c")
        model.appendDelta("d")
        model.finishTurn()
        model.toggleEnlargedScreenshot()
        #expect(pins == 0)
        router.perform(.openConversationControl)
        #expect(pins == 1)
    }
}

// MARK: - Text size (decision 306)

@Suite("Glint's text size in the lists and the conversation")
struct SpotlightTextScaleTests {
    private static let extremes = [TextScale.smallest, .standard, .largest]

    /// At 80 % and 160 % every row still holds its line: the row grows with
    /// the font by the same function, rounded up.
    @MainActor
    @Test func everyRowHoldsItsTextAtTheExtremes() {
        for scale in Self.extremes {
            let caption = NSFont.systemFont(ofSize: ConversationViewRules.captionSize(scale))
            let line = ceil(caption.ascender - caption.descender + caption.leading)
            #expect(ConversationViewRules.youRowHeight(scale) >= line, "\(scale.percent) %")
            #expect(ConversationViewRules.footerHeight(scale) >= line)
            #expect(ConversationViewRules.earlierLineHeight(scale) >= line)
            let rowFont = NSFont.systemFont(ofSize: PopoverLayout.scaled(13, by: scale))
            #expect(SpotlightListLayout.row(scale) >= ceil(rowFont.ascender - rowFont.descender + rowFont.leading))
            // A sentence or a question holds at least two lines of its type,
            // and every line of an unpin question — what ⏎ forgets is never
            // cut, however long the title.
            let sentence = NSFont.systemFont(ofSize: PopoverLayout.scaled(SpotlightListLayout.questionSize, by: scale))
            let lineHeight = ceil(sentence.ascender - sentence.descender + sentence.leading)
            #expect(PopoverLayout.scaledRow(SpotlightListLayout.twoLineRowHeight, by: scale) >= 2 * lineHeight)
            let question = Copy.PastConversations.unpinConfirmation(String(repeating: "Quarterly budget ", count: 4))
            let asking = PanelRow(id: "q", title: "x", pendingConfirmation: question)
            let wrapped = (question as NSString).boundingRect(
                with: CGSize(width: SpotlightListLayout.sentenceWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: sentence]
            ).height
            #expect(SpotlightListLayout.height(of: asking, scale: scale) >= ceil(wrapped), "\(scale.percent) %")
            #expect(wrapped > 2 * lineHeight, "the fixture needs more than two lines")
            let answer = ConversationViewRules.answerFont(scale)
            #expect(answer.pointSize == PopoverLayout.scaled(Tokens.Typography.AppKitFont.result.pointSize, by: scale))
        }
        #expect(ConversationViewRules.youRowHeight(.largest) > ConversationViewRules.youRowHeight(.smallest))
        #expect(ConversationViewRules.youRowHeight(.standard) == Tokens.Metric.sentPromptRowHeight,
                "100 % lays out to the point as before")
    }

    /// The list's height is its rows', sections' and rules' — the same rows
    /// the view draws — and grows with the size; past nine rows it scrolls.
    @MainActor
    @Test func aListIsAsTallAsWhatItDraws() {
        let list = ModelEffortList.list(.init(disclosure: nil, models: [
            ModelInfo(id: "a", displayName: "A", isDefault: true), ModelInfo(id: "b", displayName: "B", isDefault: false),
        ], checkedModel: "a", effort: .low, skills: nil))
        // Model (2) + Effort (3 + 2 sentences, each on two lines) + What's
        // sent = 8 rows, two sections, the second under a rule, the footer
        // under one.
        #expect(list.rows.count == 8)
        #expect(list.rows.filter(SpotlightListLayout.isTwoLine).count == 2)
        for scale in Self.extremes {
            let sentences = list.rows.filter(SpotlightListLayout.isTwoLine)
                .reduce(CGFloat(0)) { $0 + SpotlightListLayout.height(of: $1, scale: scale) }
            // The seam's ring room inside the scroll view's clip, top and
            // bottom (`ScrolledRowRing`), is drawn and counted.
            let expected = SpotlightListLayout.header(scale) + SpotlightListLayout.ruleHeight
                + 6 * SpotlightListLayout.row(scale) + sentences
                + 2 * SpotlightListLayout.sectionLabel(scale)
                + SpotlightListLayout.ruleHeight + SpotlightListLayout.ruleHeight
                + 2 * ScrolledRowRing.room + SpotlightListLayout.bottomInset
            #expect(SpotlightListLayout.height(of: list, scale: scale) == expected, "\(scale.percent) %")
        }
        #expect(SpotlightListLayout.height(of: list, scale: .largest)
            > SpotlightListLayout.height(of: list, scale: .smallest))
        let long = PanelList(kind: .conversations, rows: (0 ..< 30).map { PanelRow(id: "\($0)", title: "\($0)") })
        #expect(SpotlightListLayout.height(of: long, scale: .standard)
            == SpotlightListLayout.header(.standard) + SpotlightListLayout.ruleHeight
            + CGFloat(SpotlightListLayout.maxVisibleRows) * SpotlightListLayout.row(.standard)
            + 2 * ScrolledRowRing.room + SpotlightListLayout.bottomInset)
    }

    /// A sentence or a question is as wide as the list's content, never
    /// wider: a wider row would push every row, and the focused one's ring,
    /// past the room the scroll view keeps for it (decision 313). Mutation:
    /// the spacer back after a sentence.
    @MainActor
    @Test func aSentenceRowFitsTheListsContentWidth() {
        let content = SpotlightListLayout.width - 2 * SpotlightListLayout.padding
        let rows = [
            PanelRow(id: "s", title: Copy.ModelEffort.actsFixed, isEnabled: false, group: "Effort"),
            PanelRow(id: "q", title: "Q3", pendingConfirmation: Copy.PastConversations.unpinConfirmation("Q3 budget")),
            PanelRow(id: "r", title: "Sonnet", isChecked: true, group: "Model"),
        ]
        for row in rows {
            let view = NSHostingView(rootView: SpotlightRowView(row: row, height: 40, scale: .standard,
                                                                isFocused: false, hint: nil, action: {}))
            let width = view.fittingSize.width
            #expect(width <= content, "\(row.id): \(Double(width)) > \(Double(content))")
        }
    }

    /// The answer's own text is scaled and inked by the store: the font at
    /// the size, the ink the conversation puts on it.
    @MainActor
    @Test func theAnswerIsDrawnAtTheSizeAndInTheInk() throws {
        let store = ResultTextStore(text: "Hello")
        store.textScale = .largest
        store.ink = .white
        let font = try #require(store.attributes()[.font] as? NSFont)
        #expect(font.pointSize == PopoverLayout.scaled(Tokens.Typography.AppKitFont.result.pointSize, by: .largest))
        #expect(store.attributes()[.foregroundColor] as? NSColor == .white)
        let standard = try #require(ResultTextStore.attributes()[.font] as? NSFont)
        #expect(standard.pointSize == Tokens.Typography.AppKitFont.result.pointSize)
    }
}

// MARK: - Settings › Appearance (decision 328)

@MainActor
private final class AppearanceRecorder: AppearanceActions {
    var clearness: [GlassClearness] = []
    var scales: [TextScale] = []
    func setGlassClearness(_ clearness: GlassClearness) { self.clearness.append(clearness) }
    func setTextScale(_ scale: TextScale) { scales.append(scale) }
}

@Suite("Settings › Appearance")
struct AppearanceStateTests {
    @MainActor
    @Test func eachChoiceIsKeptOnceAndTheLadderStopsAtItsEnds() {
        let recorder = AppearanceRecorder()
        let state = AppearanceState()
        state.actions = recorder
        #expect(state.clearness == .clear, "Clear by default")
        state.choose(.clear)
        #expect(recorder.clearness.isEmpty, "the step already kept is not written again")
        state.choose(.frosted)
        #expect(recorder.clearness == [.frosted])

        state.load(clearness: .balanced, textScale: .largest)
        #expect(!state.canGrow)
        #expect(state.change(.larger) == false)
        #expect(state.change(.smaller))
        #expect(recorder.scales == [TextScale(percent: 140)])
        #expect(state.change(.standard))
        #expect(state.textScale == .standard)
        state.load(clearness: .clear, textScale: .smallest)
        #expect(!state.canShrink)
        #expect(state.change(.smaller) == false)
        #expect(recorder.scales.count == 2)
    }
}
